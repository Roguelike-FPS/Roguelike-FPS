--!strict
-- 커스텀 방: 만들기·코드 입장(다른 서버면 그 서버로 이동)·초대 입장·맵 선택·나가기·시작·경기 후 복원.
-- 방은 방장이 있는 로비 서버에 있고, 등록부(Store "Room": 코드 → {hostId, jobId})로 찾는다.
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local FlowConfig = require(Paths.Common.FlowConfig)
local RoomCode = require(Paths.Common.RoomCode)
local MatchRecord = require(Paths.Common.MatchRecord)
local StoreTypes = require(Paths.Common.Store.StoreTypes)
local Types = require(Paths.Shared:WaitForChild("Types"))
local MapCatalog = require(Paths.Shared:WaitForChild("MapCatalog"))
local LobbyActivity = require(script.Parent.LobbyActivity)
local RoomRules = require(script.Parent.RoomRules)

type Room = RoomRules.Room

export type Deps = {
	store: StoreTypes.Store,
	jobId: string,
	now: () -> number,
	rng: Random,
	activity: LobbyActivity.Tracker,
	getPlayer: (userId: number) -> Player?,
	sendRoom: (player: Player, room: Room?) -> (),
	sendNotice: (player: Player, notice: Types.RoomNotice) -> (),
	teleportToServer: (player: Player, jobId: string, onDone: (boolean) -> ()) -> (),
	teleportToMatch: (player: Player, serverId: string, onDone: (boolean) -> ()) -> (),
	newServerId: () -> string,
	newMatchId: () -> string,
	delay: (seconds: number, fn: () -> ()) -> (),
}

export type RoomService = {
	create: (self: RoomService, player: Player) -> (),
	joinByCode: (self: RoomService, player: Player, raw: any) -> (),
	leave: (self: RoomService, player: Player) -> (),
	selectMap: (self: RoomService, player: Player, mapId: any) -> (),
	start: (self: RoomService, player: Player) -> (),
	playerAdded: (self: RoomService, player: Player, joinData: { LaunchData: string? }?) -> (),
	refreshRegistry: (self: RoomService) -> (),
	playerRemoving: (self: RoomService, player: Player) -> (),
	roomOf: (self: RoomService, userId: number) -> Room?,
}

type Waiting = { code: string, deadline: number, token: number }

local MAX_CODE_TRIES = 10

local RoomService = {}

function RoomService.new(deps: Deps): RoomService
	local store = deps.store
	local activity = deps.activity
	local rooms: { [string]: Room } = {}
	local roomOfUser: { [number]: string } = {}
	local waiting: { [number]: Waiting } = {} -- 경기 후 돌아와 방장을 기다리는 손님
	local nextToken = 0
	local self = {}

	local function register(room: Room)
		store:put("Room", room.id, { hostId = room.hostId, jobId = deps.jobId }, FlowConfig.ROOM_REGISTRY_TTL)
	end

	local function broadcast(room: Room)
		for _, userId in room.players do
			local p = deps.getPlayer(userId)
			if p and roomOfUser[userId] == room.id then
				deps.sendRoom(p, table.clone(room))
			end
		end
	end

	local function joinFailed(player: Player, reason: Types.RoomNoticeReason)
		deps.sendNotice(player, { kind = "JoinFailed", reason = reason })
	end

	local function addMember(player: Player, room: Room)
		roomOfUser[player.UserId] = room.id
		waiting[player.UserId] = nil
		activity:set(player.UserId, "InRoom")
	end

	-- 이 서버에 있는 방에 넣는다. 이름이 이미 남아 있으면(경기에서 돌아온 손님) 그대로 들인다.
	local function joinLocal(player: Player, code: string)
		local room = rooms[code]
		if not room then
			joinFailed(player, "NotFound")
			activity:set(player.UserId, "Idle")
			return
		end
		local ok, why = RoomRules.join(room, player.UserId)
		if not ok and why ~= "Already" then
			joinFailed(player, "Full")
			activity:set(player.UserId, "Idle")
			return
		end
		addMember(player, room)
		broadcast(room)
	end

	-- 다른 로비 서버의 방으로 이동한다. 도착하면 그 서버가 PendingJoin을 보고 넣어 준다.
	local function moveToRoomServer(player: Player, code: string, jobId: string)
		local userId = player.UserId
		store:put("PendingJoin", tostring(userId), { code = code, jobId = jobId }, FlowConfig.PENDING_JOIN_TTL)
		activity:set(userId, "Moving")
		deps.teleportToServer(player, jobId, function(ok: boolean)
			if not ok then
				store:delete("PendingJoin", tostring(userId))
				activity:set(userId, "Idle")
				joinFailed(player, "MoveFailed")
			end
		end)
	end

	-- 등록부에서 방을 찾아 들어간다. 찾았으면 true.
	local function joinRegistered(player: Player, code: string): boolean
		if rooms[code] then
			joinLocal(player, code)
			return true
		end
		local reg = store:get("Room", code)
		if type(reg) ~= "table" or type(reg.jobId) ~= "string" or reg.jobId == deps.jobId then
			return false
		end
		moveToRoomServer(player, code, reg.jobId)
		return true
	end

	local function forget(room: Room)
		if rooms[room.id] == room then
			rooms[room.id] = nil
		end
		for _, userId in room.players do
			if roomOfUser[userId] == room.id then
				roomOfUser[userId] = nil
			end
		end
	end

	local function closeRoom(room: Room, reason: Types.RoomNoticeReason?)
		store:delete("Room", room.id)
		for _, userId in room.players do
			if roomOfUser[userId] == room.id then
				activity:set(userId, "Idle")
				local p = deps.getPlayer(userId)
				if p then
					if reason and userId ~= room.hostId then
						deps.sendNotice(p, { kind = "Closed", reason = reason })
					end
					deps.sendRoom(p, nil)
				end
			end
		end
		forget(room)
	end

	function self.create(_self, player: Player)
		local userId = player.UserId
		if not LobbyActivity.allows(activity:get(userId), "CreateRoom") then
			return
		end
		for _ = 1, MAX_CODE_TRIES do
			local code = RoomCode.generate(deps.rng)
			if
				rooms[code] == nil
				and store:putIfAbsent(
					"Room",
					code,
					{ hostId = userId, jobId = deps.jobId },
					FlowConfig.ROOM_REGISTRY_TTL
				)
			then
				local room = RoomRules.new(code, userId, MapCatalog.default().id)
				rooms[code] = room
				addMember(player, room)
				broadcast(room)
				return
			end
		end
		warn("[Room] 방 코드를 만들지 못함", userId)
	end

	function self.joinByCode(_self, player: Player, raw: any)
		if not LobbyActivity.allows(activity:get(player.UserId), "JoinRoom") then
			return
		end
		local code = RoomCode.normalize(raw)
		if not code or not joinRegistered(player, code) then
			joinFailed(player, "NotFound")
		end
	end

	function self.leave(_self, player: Player)
		local code = roomOfUser[player.UserId]
		local room = code and rooms[code]
		if not room then
			return
		end
		local result = RoomRules.leave(room, player.UserId)
		if result == "Closed" then
			closeRoom(room, "HostLeft")
		elseif result == "Left" then
			roomOfUser[player.UserId] = nil
			activity:set(player.UserId, "Idle")
			deps.sendRoom(player, nil)
			broadcast(room)
		end
	end

	function self.selectMap(_self, player: Player, mapId: any)
		if type(mapId) ~= "string" then
			return
		end
		local code = roomOfUser[player.UserId]
		local room = code and rooms[code]
		if not room then
			return
		end
		local ok = RoomRules.selectMap(room, player.UserId, mapId, function(id: string)
			return MapCatalog.get(id) ~= nil
		end)
		if ok then
			broadcast(room)
		end
	end

	function self.start(_self, player: Player)
		local code = roomOfUser[player.UserId]
		local room = code and rooms[code]
		if not room or not RoomRules.canStart(room, player.UserId) then
			return
		end
		local hostId = room.hostId
		local guestId = RoomRules.guestOf(room) :: number
		local host = deps.getPlayer(hostId)
		local guest = deps.getPlayer(guestId)
		if not host or not guest then
			return
		end
		local serverId = deps.newServerId()
		local record: MatchRecord.MatchRecord = {
			matchId = deps.newMatchId(),
			serverId = serverId,
			mode = "Custom",
			mapId = room.mapId,
			players = { A = hostId, B = guestId },
			roomCode = room.id,
			createdAt = deps.now(),
		}
		RoomRules.markStarting(room)
		store:delete("Room", room.id)
		store:put("Match", serverId, record, FlowConfig.MATCH_RECORD_TTL)
		activity:set(hostId, "Moving")
		activity:set(guestId, "Moving")
		broadcast(room)

		local hostOk: boolean? = nil
		local guestOk: boolean? = nil

		local function settle()
			if hostOk == true and guestOk ~= nil then
				-- 방장은 경기 서버로 갔다. 이 서버의 방은 정리한다(복원은 경기 후 등록부로).
				if guestOk == false and roomOfUser[guestId] == room.id then
					activity:set(guestId, "Idle")
					deps.sendRoom(guest, nil)
					joinFailed(guest, "MoveFailed")
				end
				forget(room)
			end
		end

		deps.teleportToMatch(host, serverId, function(ok: boolean)
			hostOk = ok
			if not ok and rooms[room.id] == room then
				-- 방장 실패: 방을 다시 열고, 떠난 사람은 뺀다.
				RoomRules.reopen(room)
				for i = #room.players, 1, -1 do
					local userId = room.players[i]
					if userId ~= hostId and (deps.getPlayer(userId) == nil or roomOfUser[userId] ~= room.id) then
						table.remove(room.players, i)
					end
				end
				register(room)
				activity:set(hostId, "InRoom")
				if guestOk == false then
					activity:set(guestId, "InRoom")
				end
				broadcast(room)
			end
			settle()
		end)
		deps.teleportToMatch(guest, serverId, function(ok: boolean)
			guestOk = ok
			if not ok and hostOk ~= true and roomOfUser[guestId] == room.id then
				activity:set(guestId, "InRoom")
				if hostOk == false then
					broadcast(room)
				end
			end
			settle()
		end)
	end

	-- 경기 후 돌아온 사람: 같은 코드의 방을 찾거나(방장이면) 다시 연다. 손님은 방장을 기다린다.
	local function restore(player: Player, r: StoreTypes.RoomRestore)
		local userId = player.UserId
		local code = r.code
		if joinRegistered(player, code) then
			return
		end
		if userId == r.hostId then
			local mapId = if MapCatalog.get(r.mapId) then r.mapId else MapCatalog.default().id
			local room = RoomRules.new(code, userId, mapId)
			rooms[code] = room
			addMember(player, room)
			register(room)
			local guest = deps.getPlayer(r.guestId)
			local w = waiting[r.guestId]
			if guest and w and w.code == code and activity:get(r.guestId) == "Idle" then
				RoomRules.join(room, r.guestId)
				addMember(guest, room)
			end
			broadcast(room)
			return
		end
		nextToken += 1
		local token = nextToken
		waiting[userId] = { code = code, deadline = deps.now() + FlowConfig.HOST_WAIT, token = token }
		deps.sendNotice(player, { kind = "WaitingForHost" })
		local function check()
			local w = waiting[userId]
			if not w or w.token ~= token then
				return
			end
			local p = deps.getPlayer(userId)
			if not p or activity:get(userId) ~= "Idle" then
				waiting[userId] = nil
				return
			end
			if joinRegistered(p, code) then
				waiting[userId] = nil
				return
			end
			if deps.now() >= w.deadline then
				waiting[userId] = nil
				activity:set(userId, "Idle")
				deps.sendNotice(p, { kind = "Closed", reason = "HostTimeout" })
				return
			end
			deps.delay(FlowConfig.HOST_RECHECK_INTERVAL, check)
		end
		deps.delay(FlowConfig.HOST_RECHECK_INTERVAL, check)
	end

	local function validRestore(value: any): StoreTypes.RoomRestore?
		if
			type(value) == "table"
			and type(value.code) == "string"
			and type(value.hostId) == "number"
			and type(value.guestId) == "number"
			and type(value.mapId) == "string"
		then
			return value
		end
		return nil
	end

	function self.playerAdded(_self, player: Player, joinData: { LaunchData: string? }?)
		local userId = player.UserId
		local key = tostring(userId)
		local pending = store:get("PendingJoin", key)
		if type(pending) == "table" and pending.jobId == deps.jobId and type(pending.code) == "string" then
			store:delete("PendingJoin", key)
			joinLocal(player, pending.code)
			return
		end
		local launch = joinData and joinData.LaunchData
		if type(launch) == "string" and launch ~= "" then
			self.joinByCode(self :: any, player, launch)
			return
		end
		local r = validRestore(store:get("Restore", key))
		if r then
			store:delete("Restore", key)
			restore(player, r)
		end
	end

	function self.refreshRegistry(_self)
		for _, room in rooms do
			if room.status == "Open" then
				register(room)
			end
		end
	end

	function self.playerRemoving(_self, player: Player)
		local userId = player.UserId
		waiting[userId] = nil
		local code = roomOfUser[userId]
		local room = code and rooms[code]
		if room and room.status == "Starting" then
			-- 경기 서버로 떠나는 중: 방은 그대로, 이 사람의 연결만 끊는다.
			roomOfUser[userId] = nil
		else
			self.leave(self :: any, player)
		end
		activity:clear(userId)
	end

	function self.roomOf(_self, userId: number): Room?
		local code = roomOfUser[userId]
		return if code then rooms[code] else nil
	end

	return (self :: any) :: RoomService
end

return RoomService
