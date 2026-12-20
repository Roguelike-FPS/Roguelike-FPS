--!strict
-- 로비 장소 서버 진입점: 서비스 생성·연결·주기 작업.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")

local Server = script.Parent
local Paths = require(Server.Common.Paths)
local FlowConfig = require(Paths.Common.FlowConfig)
local Remotes = require(Paths.Common.Remotes)
local PlaceConfig = require(Paths.Common.PlaceConfig)
local Teleporter = require(Paths.Common.Teleporter)
local MemoryStoreBackend = require(Paths.Common.Store.MemoryStoreBackend)
local MapCatalog = require(Paths.Shared:WaitForChild("MapCatalog"))
local Net = require(Paths.Shared:WaitForChild("Net")) :: any

local LobbyActivity = require(script.LobbyActivity)
local QueueService = require(script.QueueService)
local Matchmaker = require(script.Matchmaker)
local RoomService = require(script.RoomService)

local function now(): number
	return DateTime.now().UnixTimestampMillis / 1000
end

local jobId = if game.JobId ~= "" then game.JobId else "studio"
local places = PlaceConfig.current()
if not places then
	warn(
		"[Lobby] PlaceConfig 없음 — 대기열은 동작하지만 경기 서버로 이동은 실패합니다 (Task 12에서 장소 ID 기입)"
	)
end

-- 클라이언트가 WaitForChild로 찾을 수 있도록 모든 이벤트를 미리 만든다.
for _, name in Net do
	Remotes.get(name)
end

local store = MemoryStoreBackend.new()
local activity = LobbyActivity.newTracker()
local rng = Random.new()

local teleporter = Teleporter.new({
	teleportAsync = function(placeId: number, players: { Player }, options: TeleportOptions)
		TeleportService:TeleportAsync(placeId, players, options)
	end,
	delay = function(seconds: number, fn: () -> ())
		task.delay(seconds, fn)
	end,
})

local function teleportToMatch(player: Player, serverId: string, onDone: (boolean) -> ())
	if not places then
		onDone(false)
		return
	end
	local matchPlace = places.match
	task.spawn(function()
		teleporter:toReserved(player, matchPlace, serverId, onDone)
	end)
end

local function teleportToServer(player: Player, targetJobId: string, onDone: (boolean) -> ())
	if not places then
		onDone(false)
		return
	end
	local lobbyPlace = places.lobby
	task.spawn(function()
		teleporter:toServer(player, lobbyPlace, targetJobId, onDone)
	end)
end

local queueStateRemote = Remotes.get("QueueState")
local queue = QueueService.new({
	store = store,
	jobId = jobId,
	now = now,
	activity = activity,
	send = function(player: Player, state)
		queueStateRemote:FireClient(player, state)
	end,
	getPlayer = function(userId: number)
		return Players:GetPlayerByUserId(userId)
	end,
	teleportToMatch = teleportToMatch,
})

local matchmaker = Matchmaker.new({
	store = store,
	jobId = jobId,
	now = now,
	newServerId = function()
		return HttpService:GenerateGUID(false)
	end,
	newMatchId = function()
		return HttpService:GenerateGUID(false)
	end,
	pickMap = function()
		return MapCatalog.random(rng).id
	end,
})

local roomStateRemote = Remotes.get("RoomState")
local roomNoticeRemote = Remotes.get("RoomNotice")
local rooms = RoomService.new({
	store = store,
	jobId = jobId,
	now = now,
	rng = rng,
	activity = activity,
	getPlayer = function(userId: number)
		return Players:GetPlayerByUserId(userId)
	end,
	sendRoom = function(player: Player, room)
		roomStateRemote:FireClient(player, room)
	end,
	sendNotice = function(player: Player, notice)
		roomNoticeRemote:FireClient(player, notice)
	end,
	teleportToServer = teleportToServer,
	teleportToMatch = teleportToMatch,
	newServerId = function()
		return HttpService:GenerateGUID(false)
	end,
	newMatchId = function()
		return HttpService:GenerateGUID(false)
	end,
	delay = function(seconds: number, fn: () -> ())
		task.delay(seconds, fn)
	end,
})

Remotes.get("JoinQueue").OnServerEvent:Connect(function(player: Player)
	queue:join(player)
end)
Remotes.get("LeaveQueue").OnServerEvent:Connect(function(player: Player)
	queue:leave(player)
end)
Remotes.get("CreateRoom").OnServerEvent:Connect(function(player: Player)
	rooms:create(player)
end)
Remotes.get("JoinRoom").OnServerEvent:Connect(function(player: Player, code: any)
	rooms:joinByCode(player, code)
end)
Remotes.get("LeaveRoom").OnServerEvent:Connect(function(player: Player)
	rooms:leave(player)
end)
Remotes.get("SelectRoomMap").OnServerEvent:Connect(function(player: Player, mapId: any)
	rooms:selectMap(player, mapId)
end)
Remotes.get("StartRoom").OnServerEvent:Connect(function(player: Player)
	rooms:start(player)
end)

TeleportService.TeleportInitFailed:Connect(function(player: Player, result: Enum.TeleportResult)
	teleporter:reportFailure(player, result)
end)
local function onPlayerAdded(player: Player)
	local ok, joinData = pcall(function()
		return player:GetJoinData()
	end)
	rooms:playerAdded(player, if ok then joinData else nil)
end
Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end
Players.PlayerRemoving:Connect(function(player: Player)
	teleporter:left(player)
	rooms:playerRemoving(player)
	queue:playerRemoving(player)
end)

local function every(seconds: number, label: string, fn: () -> ())
	task.spawn(function()
		while true do
			task.wait(seconds)
			local ok, err = pcall(fn)
			if not ok then
				warn("[Lobby]", label, err)
			end
		end
	end)
end

every(FlowConfig.QUEUE_REFRESH_INTERVAL, "refresh", function()
	queue:refresh()
end)
every(FlowConfig.INBOX_POLL_INTERVAL, "pollInbox", function()
	queue:pollInbox()
end)
every(FlowConfig.ROOM_REGISTRY_REFRESH, "refreshRegistry", function()
	rooms:refreshRegistry()
end)
every(FlowConfig.MATCHMAKER_INTERVAL, "matchmaker", function()
	matchmaker:tick()
end)

print("[Lobby] server ready, job =", jobId)
