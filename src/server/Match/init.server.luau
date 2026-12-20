--!strict
-- 경기 장소 서버 진입점: 기록 확인·맵·스폰·경기 흐름·로비 복귀.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local TeleportService = game:GetService("TeleportService")

local Server = script.Parent
local Paths = require(Server.Common.Paths)
local Remotes = require(Paths.Common.Remotes)
local PlaceConfig = require(Paths.Common.PlaceConfig)
local Teleporter = require(Paths.Common.Teleporter)
local MemoryStoreBackend = require(Paths.Common.Store.MemoryStoreBackend)
local Net = require(Paths.Shared:WaitForChild("Net")) :: any

local MapLoader = require(script.MapLoader)
local MatchFlow = require(script.MatchFlow)
local DevCommands = require(script.DevCommands)

local function now(): number
	return DateTime.now().UnixTimestampMillis / 1000
end

Players.CharacterAutoLoads = false

for _, name in Net do
	Remotes.get(name)
end

local places = PlaceConfig.current()
if not places then
	warn("[Match] PlaceConfig 없음 — 경기 후 로비로 보낼 수 없습니다 (Task 12에서 장소 ID 기입)")
end

local maps = ServerStorage:FindFirstChild("Maps")
if maps then
	local d = MapLoader.check(maps)
	if #d.missing > 0 or #d.extra > 0 then
		warn(
			"[Match] 맵 목록표와 Maps 폴더가 다름 — 없음:",
			table.concat(d.missing, ","),
			"남음:",
			table.concat(d.extra, ",")
		)
	end
else
	warn("[Match] ServerStorage.Maps 폴더 없음 — 기본 위치에 스폰합니다")
end

local rng = Random.new()
local spawnA, spawnB = MapLoader.spawnCFrames(Instance.new("Folder"))

local teleporter = Teleporter.new({
	teleportAsync = function(placeId: number, players: { Player }, options: TeleportOptions)
		TeleportService:TeleportAsync(placeId, players, options)
	end,
	delay = function(seconds: number, fn: () -> ())
		task.delay(seconds, fn)
	end,
})

local matchStateRemote = Remotes.get("MatchState")

local flow = MatchFlow.new({
	store = MemoryStoreBackend.new(),
	privateServerId = game.PrivateServerId,
	isStudio = RunService:IsStudio(),
	now = now,
	delay = function(seconds: number, fn: () -> ())
		task.delay(seconds, fn)
	end,
	loadMap = function(mapId: string): string?
		if not maps then
			return nil
		end
		local ok, model, actual = pcall(MapLoader.load, maps, mapId, rng)
		if not ok then
			warn(model)
			return nil
		end
		local old = workspace:FindFirstChild("CurrentMap")
		if old then
			old:Destroy()
		end
		model.Name = "CurrentMap"
		model.Parent = workspace
		spawnA, spawnB = MapLoader.spawnCFrames(model)
		return actual
	end,
	spawn = function(player: Player, side)
		local ok, err = pcall(function()
			player:LoadCharacter()
			local character = player.Character
			if character then
				character:PivotTo(if side == "A" then spawnA else spawnB)
			end
		end)
		if not ok then
			warn("[Match] 스폰 실패", player.UserId, err)
		end
	end,
	sendState = function(state)
		matchStateRemote:FireAllClients(state)
		DevCommands.onState(state)
	end,
	sendToLobby = function(players: { Player })
		if not places then
			for _, p in players do
				p:Kick("로비 설정 없음")
			end
			return
		end
		local lobbyPlace = places.lobby
		task.spawn(function()
			teleporter:toPlace(players, lobbyPlace)
		end)
	end,
})
flow:start()

local function surrender(player: Player)
	flow:surrender(player)
end
DevCommands.install(surrender)
Remotes.get("Surrender").OnServerEvent:Connect(surrender)

TeleportService.TeleportInitFailed:Connect(function(player: Player, result: Enum.TeleportResult)
	teleporter:reportFailure(player, result)
end)
Players.PlayerAdded:Connect(function(player: Player)
	flow:playerAdded(player)
end)
for _, player in Players:GetPlayers() do
	task.spawn(function()
		flow:playerAdded(player)
	end)
end
Players.PlayerRemoving:Connect(function(player: Player)
	teleporter:left(player)
	flow:playerRemoving(player)
end)

print("[Match] server ready, mode =", flow:mode(), "server =", game.PrivateServerId)
