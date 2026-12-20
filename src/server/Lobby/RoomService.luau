--!strict
-- 커스텀 방: 만들기·코드 입장(다른 서버면 그 서버로 이동)·초대 입장·맵 선택·나가기.
-- 방은 방장이 있는 로비 서버에 있고, 등록부(Store "Room": 코드 → {hostId, jobId})로 찾는다.
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local FlowConfig = require(Paths.Common.FlowConfig)
local RoomCode = require(Paths.Common.RoomCode)
local StoreTypes = require(Paths.Common.Store.StoreTypes)
local Types = require(Paths.Shared:WaitForChild("Types"))
local MapCatalog = require(Paths.Shared:WaitForChild("MapCatalog"))
local LobbyActivity = require(script.Parent.LobbyActivity)
local RoomRules = require(script.Parent.RoomRules)

type Room = Types.Room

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
	playerAdded: (self: RoomService, player: Player, joinData: { LaunchData: string? }?) -> (),
	refreshRegistry: (self: RoomService) -> (),
	playerRemoving: (self: RoomService, player: Player) -> (),
	roomOf: (self: RoomService, userId: number) -> Room?,
}

local MAX_CODE_TRIES = 10

local RoomService = {}

function RoomService.new(deps: Deps): RoomService
	local store = deps.store
	local rooms: { [string]: Room } = {}
	local roomOfUser: { [number]: string } = {}
	local self = {}

	local function register(room: Room)
		store:put("Room", room.id, { hostId = room.hostId, jobId = deps.jobId }, FlowConfig.ROOM_REGISTRY_TTL)
	end

	local function broadcast(room: Room)
		for _, userId in room.players do
			local p = deps.getPlayer(userId)
			if p then
				deps.sendRoom(p, table.clone(room))
			end
		end
	end

	local function joinFailed(player: Player, reason: Types.RoomNoticeReason)
		deps.sendNotice(player, { kind = "JoinFailed", reason = reason })
	end

	-- 이 서버에 있는 방에 넣는다.
	local function joinLocal(player: Player, code: string)
		local room = rooms[code]
		if not room then
			joinFailed(player, "NotFound")
			deps.activity:set(player.UserId, "Idle")
			return
		end
		local ok, why = RoomRules.join(room, player.UserId)
		if not ok then
			if why ~= "Already" then
				joinFailed(player, "Full")
				deps.activity:set(player.UserId, "Idle")
			end
			return
		end
		roomOfUser[player.UserId] = code
		deps.activity:set(player.UserId, "InRoom")
		broadcast(room)
	end

	-- 다른 로비 서버의 방으로 이동한다. 도착하면 그 서버가 PendingJoin을 보고 넣어 준다.
	local function moveToRoomServer(player: Player, code: string, jobId: string)
		local userId = player.UserId
		store:put("PendingJoin", tostring(userId), { code = code, jobId = jobId }, FlowConfig.PENDING_JOIN_TTL)
		deps.activity:set(userId, "Moving")
		deps.teleportToServer(player, jobId, function(ok: boolean)
			if not ok then
				store:delete("PendingJoin", tostring(userId))
				deps.activity:set(userId, "Idle")
				joinFailed(player, "MoveFailed")
			end
		end)
	end

	local function closeRoom(room: Room, reason: Types.RoomNoticeReason?)
		rooms[room.id] = nil
		store:delete("Room", room.id)
		for _, userId in room.players do
			roomOfUser[userId] = nil
			deps.activity:set(userId, "Idle")
			local p = deps.getPlayer(userId)
			if p then
				if reason and userId ~= room.hostId then
					deps.sendNotice(p, { kind = "Closed", reason = reason })
				end
				deps.sendRoom(p, nil)
			end
		end
	end

	function self.create(_self, player: Player)
		local userId = player.UserId
		if not LobbyActivity.allows(deps.activity:get(userId), "CreateRoom") then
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
				roomOfUser[userId] = code
				deps.activity:set(userId, "InRoom")
				broadcast(room)
				return
			end
		end
		warn("[Room] 방 코드를 만들지 못함", userId)
	end

	function self.joinByCode(_self, player: Player, raw: any)
		if not LobbyActivity.allows(deps.activity:get(player.UserId), "JoinRoom") then
			return
		end
		local code = RoomCode.normalize(raw)
		if not code then
			joinFailed(player, "NotFound")
			return
		end
		if rooms[code] then
			joinLocal(player, code)
			return
		end
		local reg = store:get("Room", code)
		if type(reg) ~= "table" or type(reg.jobId) ~= "string" or reg.jobId == deps.jobId then
			joinFailed(player, "NotFound")
			return
		end
		moveToRoomServer(player, code, reg.jobId)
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
			deps.activity:set(player.UserId, "Idle")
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

	function self.playerAdded(_self, player: Player, joinData: { LaunchData: string? }?)
		local userId = player.UserId
		local pending = store:get("PendingJoin", tostring(userId))
		if type(pending) == "table" and pending.jobId == deps.jobId and type(pending.code) == "string" then
			store:delete("PendingJoin", tostring(userId))
			joinLocal(player, pending.code)
			return
		end
		local launch = joinData and joinData.LaunchData
		if type(launch) == "string" and launch ~= "" then
			self.joinByCode(self :: any, player, launch)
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
		self.leave(self :: any, player)
		deps.activity:clear(player.UserId)
	end

	function self.roomOf(_self, userId: number): Room?
		local code = roomOfUser[userId]
		return if code then rooms[code] else nil
	end

	return (self :: any) :: RoomService
end

return RoomService
