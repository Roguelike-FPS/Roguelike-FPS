--!strict
-- 경기 장소 흐름: 기록 확인 → 두 명 도착 → 맵·스폰 → Fighting → (항복/퇴장/라운드) → 결과 → 로비 복귀.
-- 라운드 진행은 아직 없다. finish가 경기 끝 연결점이다(라운드 설계 후 "RoundsWon"으로 부른다).
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local FlowConfig = require(Paths.Common.FlowConfig)
local MatchRecord = require(Paths.Common.MatchRecord)
local StoreTypes = require(Paths.Common.Store.StoreTypes)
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
	spawn: (player: Player, side: Side) -> (),
	sendState: (state: Types.MatchState) -> (),
	sendToLobby: (players: { Player }) -> (),
}

export type MatchFlow = {
	start: (self: MatchFlow) -> (),
	playerAdded: (self: MatchFlow, player: Player) -> (),
	playerRemoving: (self: MatchFlow, player: Player) -> (),
	surrender: (self: MatchFlow, player: Player) -> (),
	finish: (self: MatchFlow, winnerUserId: number?, reason: EndReason) -> (),
	mode: (self: MatchFlow) -> Mode,
	phase: (self: MatchFlow) -> Types.MatchPhase,
	sideOf: (self: MatchFlow, userId: number) -> Side?,
}

local MatchFlow = {}

function MatchFlow.new(deps: Deps): MatchFlow
	local mode: Mode = "Invalid"
	local record: MatchRecord.MatchRecord? = nil
	local phase: Types.MatchPhase = "Waiting"
	local mapId = MapCatalog.default().id
	local mapLoaded = false
	local present: { [number]: Player } = {}
	local order: { number } = {} -- 도착 순서(StudioTest 표시용)
	local self = {}

	local function playerIds(): { number }
		if record then
			return { record.players.A, record.players.B }
		end
		return table.clone(order)
	end

	local function send(round: Types.RoundState?)
		deps.sendState({
			id = if record then record.matchId else "studio",
			mapId = mapId,
			players = playerIds(),
			phase = phase,
			round = round,
		})
	end

	local function ensureMap(id: string)
		if not mapLoaded then
			mapLoaded = true
			local actual = deps.loadMap(id)
			mapId = if type(actual) == "string" then actual else id
		end
	end

	local function presentList(): { Player }
		local list: { Player } = {}
		for _, userId in playerIds() do
			local p = present[userId]
			if p then
				table.insert(list, p)
			end
		end
		return list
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

	local function beginFighting()
		phase = "Fighting"
		send(nil)
	end

	local function wrapUp()
		if mode == "StudioTest" then
			print("[Match] Studio 테스트: 경기 끝 → 다시 Fighting")
			for _, p in presentList() do
				deps.spawn(p, "A")
			end
			beginFighting()
			return
		end
		writeRestore()
		local list = presentList()
		if #list > 0 then
			deps.sendToLobby(list)
		end
	end

	function self.start(_self)
		if deps.privateServerId ~= "" then
			record = MatchRecord.validate(deps.store:get("Match", deps.privateServerId))
			if record then
				mode = "Record"
				mapId = record.mapId
				deps.delay(FlowConfig.ARRIVAL_TIMEOUT, function()
					if phase == "Waiting" then
						self.finish(self :: any, nil, "Cancelled")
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

	function self.playerAdded(_self, player: Player)
		local userId = player.UserId
		if mode == "Invalid" then
			deps.sendToLobby({ player })
			return
		end
		if mode == "StudioTest" then
			present[userId] = player
			table.insert(order, userId)
			ensureMap(mapId)
			deps.spawn(player, "A")
			beginFighting()
			return
		end
		local r = record :: MatchRecord.MatchRecord
		local side = MatchRecord.sideOf(r, userId)
		if not side or phase ~= "Waiting" then
			deps.sendToLobby({ player })
			return
		end
		present[userId] = player
		local a, b = present[r.players.A], present[r.players.B]
		if a and b then
			ensureMap(r.mapId)
			deps.spawn(a, "A")
			deps.spawn(b, "B")
			beginFighting()
		else
			send(nil)
		end
	end

	function self.playerRemoving(_self, player: Player)
		local userId = player.UserId
		if present[userId] == nil then
			return
		end
		present[userId] = nil
		local r = record
		if r and phase == "Fighting" then
			self.finish(self :: any, MatchRecord.opponentOf(r, userId), "Left")
		end
	end

	function self.surrender(_self, player: Player)
		if phase ~= "Fighting" or present[player.UserId] == nil then
			return
		end
		local r = record
		if r then
			self.finish(self :: any, MatchRecord.opponentOf(r, player.UserId), "Surrender")
		else
			self.finish(self :: any, nil, "Surrender")
		end
	end

	function self.finish(_self, winnerUserId: number?, reason: EndReason)
		if phase == "MatchEnd" then
			return
		end
		phase = "MatchEnd"
		print("[Match] 경기 끝:", reason, "승자", winnerUserId)
		send({ number = 0, score = { A = 0, B = 0 }, winner = winnerUserId })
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

	function self.sideOf(_self, userId: number): Side?
		local r = record
		if r then
			return MatchRecord.sideOf(r, userId)
		end
		return if present[userId] then "A" else nil
	end

	return (self :: any) :: MatchFlow
end

return MatchFlow
