--!strict
-- 경기 장소 흐름: 기록 확인 → 두 명 도착 → 맵 → 라운드(RoundFlow) → 결과 → 로비 복귀.
-- StudioTest(기록 없는 Studio): 한 명이면 혼자 연습, 두 명이면 실제와 같은 경기를 하고 끝나면 다시 시작한다.
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local FlowConfig = require(Paths.Common.FlowConfig)
local MatchRecord = require(Paths.Common.MatchRecord)
local StoreTypes = require(Paths.Common.Store.StoreTypes)
local MatchConfig = require(script.Parent.MatchConfig)
local RoundFlow = require(script.Parent.RoundFlow)
local Types = require(Paths.Shared:WaitForChild("Types"))
local MapCatalog = require(Paths.Shared:WaitForChild("MapCatalog"))

export type Side = "A" | "B"
export type EndReason = "Surrender" | "Left" | "RoundsWon" | "Cancelled"
export type Mode = "Record" | "Invalid" | "StudioTest"

export type Deps = {
	store: StoreTypes.Store,
	privateServerId: string,
	isStudio: boolean,
	now: () -> number,
	delay: (seconds: number, fn: () -> ()) -> (),
	loadMap: (mapId: string) -> string?,
	-- 새 캐릭터·체력·탄약을 준비하고 모두 끝나면 onReady를 부른다.
	prepare: (players: { A: Player?, B: Player? }, onReady: () -> ()) -> (),
	openCombat: () -> (),
	closeCombat: () -> (),
	selectAugment: (loserUserId: number, roundNumber: number, onDone: () -> ()) -> (),
	-- 경기가 끝나면 보유 증강을 모두 지운다.
	resetAugments: () -> (),
	sendState: (state: Types.MatchState) -> (),
	sendToLobby: (players: { Player }) -> (),
}

export type MatchFlow = {
	start: (self: MatchFlow) -> (),
	playerJoined: (self: MatchFlow, player: Player) -> (),
	playerAdded: (self: MatchFlow, player: Player) -> (),
	playerRemoving: (self: MatchFlow, player: Player) -> (),
	died: (self: MatchFlow, userId: number) -> (),
	surrender: (self: MatchFlow, player: Player) -> (),
	finish: (self: MatchFlow, winnerUserId: number?, reason: EndReason) -> (),
	mode: (self: MatchFlow) -> Mode,
	phase: (self: MatchFlow) -> Types.MatchPhase,
	opponentOf: (self: MatchFlow, userId: number) -> number?,
}

local MatchFlow = {}

function MatchFlow.new(deps: Deps): MatchFlow
	local mode: Mode = "Invalid"
	local record: MatchRecord.MatchRecord? = nil
	local matchId = "studio"
	local phase: Types.MatchPhase = "Waiting"
	local mapId = MapCatalog.default().id
	local mapLoaded = false
	local loading: { [number]: Player } = {} -- 접속했지만 기기 로딩 중
	local present: { [number]: Player } = {}
	local order: { number } = {} -- 도착 순서(StudioTest에서 편을 정한다)
	local lobbySent: { [number]: boolean } = {}
	local sides: { A: number, B: number }? = nil
	local rounds: RoundFlow.RoundFlow? = nil
	local soloRound = 0
	local studioMatches = 0
	local self = {}

	local function opponentOf(userId: number): number?
		local s = sides
		if s and s.A == userId then
			return s.B
		elseif s and s.B == userId then
			return s.A
		end
		return nil
	end

	local function playerIds(): { number }
		local s = sides
		if s then
			return { s.A, s.B }
		end
		return { order[1] }
	end

	local function send(round: Types.RoundState?)
		deps.sendState({
			id = matchId,
			mapId = mapId,
			players = playerIds(),
			phase = phase,
			round = round,
		})
	end

	local function toLobby(players: { Player })
		local list: { Player } = {}
		for _, player in players do
			if not lobbySent[player.UserId] then
				lobbySent[player.UserId] = true
				table.insert(list, player)
			end
		end
		if #list > 0 then
			deps.sendToLobby(list)
		end
	end

	local function ensureMap(id: string)
		if not mapLoaded then
			mapLoaded = true
			local actual = deps.loadMap(id)
			mapId = if type(actual) == "string" then actual else id
		end
	end

	local function writeRestore()
		local r = record
		if not r or r.mode ~= "Custom" or not r.roomCode then
			return
		end
		local restore: StoreTypes.RoomRestore = {
			code = r.roomCode :: string,
			hostId = r.players.A,
			guestId = r.players.B,
			mapId = r.mapId,
		}
		for _, userId in { r.players.A, r.players.B } do
			deps.store:put("Restore", tostring(userId), restore, FlowConfig.RESTORE_TTL)
		end
	end

	local function startRounds(pair: { A: number, B: number })
		sides = pair
		local flow = RoundFlow.new({
			players = pair,
			delay = deps.delay,
			send = function(nextPhase, round)
				phase = nextPhase
				send(round)
			end,
			prepare = function(onReady)
				deps.prepare({ A = present[pair.A], B = present[pair.B] }, onReady)
			end,
			openCombat = deps.openCombat,
			closeCombat = deps.closeCombat,
			selectAugment = deps.selectAugment,
			onWon = function(winnerUserId)
				(self :: any):finish(winnerUserId, "RoundsWon")
			end,
		})
		rounds = flow
		flow:start()
	end

	local function startSolo()
		soloRound += 1
		phase = "Fighting"
		send({ number = soloRound, score = { A = 0, B = 0 } })
		local current = soloRound
		deps.prepare({ A = present[order[1]] }, function()
			if soloRound == current and sides == nil and phase == "Fighting" then
				deps.openCombat()
			end
		end)
	end

	local function startStudio()
		deps.closeCombat()
		rounds = nil
		sides = nil
		studioMatches += 1
		matchId = "studio-" .. tostring(studioMatches)
		if #order >= 2 then
			startRounds({ A = order[1], B = order[2] })
		elseif #order == 1 then
			startSolo()
		else
			phase = "Waiting"
		end
	end

	local function wrapUp()
		if mode == "StudioTest" then
			print("[Match] Studio 테스트: 경기 끝 → 다시 시작")
			startStudio()
			return
		end
		writeRestore()
		local list: { Player } = {}
		for _, userId in playerIds() do
			local player = present[userId] or loading[userId]
			if player then
				table.insert(list, player)
			end
		end
		toLobby(list)
	end

	function self.start(_self)
		if deps.privateServerId ~= "" then
			record = MatchRecord.validate(deps.store:get("Match", deps.privateServerId))
			local r = record
			if r then
				mode = "Record"
				matchId = r.matchId
				mapId = r.mapId
				sides = { A = r.players.A, B = r.players.B }
				local function cancel()
					if phase == "Waiting" then
						self.finish(self :: any, nil, "Cancelled")
					end
				end
				deps.delay(FlowConfig.ARRIVAL_TIMEOUT, function()
					if next(loading) == nil then
						cancel()
					else
						deps.delay(MatchConfig.LOADING_TIMEOUT - FlowConfig.ARRIVAL_TIMEOUT, cancel)
					end
				end)
			else
				mode = "Invalid"
				warn("[Match] 경기 기록 없음:", deps.privateServerId)
			end
		elseif deps.isStudio then
			mode = "StudioTest"
		else
			mode = "Invalid"
		end
	end

	-- 이 경기의 참가자이고 아직 시작 전이면 true. 아니면 로비로 보낸다.
	local function admit(player: Player): boolean
		if mode == "StudioTest" then
			return true
		end
		if mode == "Invalid" or opponentOf(player.UserId) == nil or phase ~= "Waiting" then
			toLobby({ player })
			return false
		end
		return true
	end

	function self.playerJoined(_self, player: Player)
		if admit(player) then
			loading[player.UserId] = player
		end
	end

	function self.playerAdded(_self, player: Player)
		local userId = player.UserId
		loading[userId] = nil
		if not admit(player) then
			return
		end
		present[userId] = player
		if mode == "StudioTest" then
			table.insert(order, userId)
			ensureMap(mapId)
			if sides == nil and phase ~= "MatchEnd" then
				startStudio()
			end
			return
		end
		local r = record :: MatchRecord.MatchRecord
		if present[r.players.A] and present[r.players.B] then
			ensureMap(r.mapId)
			startRounds({ A = r.players.A, B = r.players.B })
		else
			send(nil)
		end
	end

	local function inMatch(): boolean
		return phase ~= "Waiting" and phase ~= "MatchEnd"
	end

	function self.playerRemoving(_self, player: Player)
		local userId = player.UserId
		loading[userId] = nil
		lobbySent[userId] = nil
		if present[userId] == nil then
			return
		end
		present[userId] = nil
		local index = table.find(order, userId)
		if index then
			table.remove(order, index)
		end
		local opponent = opponentOf(userId)
		if opponent and inMatch() then
			self.finish(self :: any, opponent, "Left")
		elseif mode == "StudioTest" and sides == nil and phase ~= "MatchEnd" then
			startStudio()
		end
	end

	function self.died(_self, userId: number)
		if rounds then
			rounds:died(userId)
		elseif mode == "StudioTest" and phase == "Fighting" and userId == order[1] then
			local current = soloRound
			deps.closeCombat()
			deps.delay(MatchConfig.ROUND_END_TIME, function()
				if soloRound == current and sides == nil and phase == "Fighting" then
					startSolo()
				end
			end)
		end
	end

	function self.surrender(_self, player: Player)
		local userId = player.UserId
		if not inMatch() or present[userId] == nil then
			return
		end
		local opponent = opponentOf(userId)
		if opponent then
			self.finish(self :: any, opponent, "Surrender")
		elseif sides == nil then
			self.finish(self :: any, nil, "Surrender")
		end
	end

	function self.finish(_self, winnerUserId: number?, reason: EndReason)
		if phase == "MatchEnd" then
			return
		end
		phase = "MatchEnd"
		local round: Types.RoundState = { number = 0, score = { A = 0, B = 0 } }
		local winner = winnerUserId
		if rounds then
			-- 3승을 확정한 뒤 결과 화면 전에 나가거나 항복해도 승자는 바뀌지 않는다.
			winner = rounds:decided() or winnerUserId
			rounds:stop()
			round = rounds:state()
		else
			deps.closeCombat()
		end
		deps.resetAugments()
		round.winner = winner
		round.loser = if winner then opponentOf(winner) else nil
		print("[Match] 경기 끝:", reason, "승자", winner)
		send(round)
		if reason == "Cancelled" then
			wrapUp()
		else
			deps.delay(FlowConfig.RESULT_SCREEN_TIME, wrapUp)
		end
	end

	function self.mode(_self): Mode
		return mode
	end

	function self.phase(_self): Types.MatchPhase
		return phase
	end

	function self.opponentOf(_self, userId: number): number?
		return opponentOf(userId)
	end

	return (self :: any) :: MatchFlow
end

return MatchFlow
