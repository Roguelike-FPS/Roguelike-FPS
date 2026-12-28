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

local AugmentService = require(script.AugmentService)
local Characters = require(script.Characters)
local CombatService = require(script.CombatService)
local DevCommands = require(script.DevCommands)
local MapLoader = require(script.MapLoader)
local MatchFlow = require(script.MatchFlow)
local PlayerLoadout = require(script.PlayerLoadout)
local WorldCaster = require(script.WorldCaster)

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

local function delay(seconds: number, fn: () -> ())
	task.delay(seconds, fn)
end

local teleporter = Teleporter.new({
	teleportAsync = function(placeId: number, players: { Player }, options: TeleportOptions)
		TeleportService:TeleportAsync(placeId, players, options)
	end,
	delay = delay,
})

local function broadcast(name: string): (payload: any) -> ()
	local remote = Remotes.get(name)
	return function(payload: any)
		remote:FireAllClients(payload)
	end
end

local function sendTo(name: string): (userId: number, payload: any) -> ()
	local remote = Remotes.get(name)
	return function(userId: number, payload: any)
		local player = Players:GetPlayerByUserId(userId)
		if player then
			remote:FireClient(player, payload)
		end
	end
end

local flow: MatchFlow.MatchFlow
local combat = CombatService.new({
	now = os.clock,
	delay = delay,
	cast = WorldCaster.new(workspace, Characters.all),
	muzzle = Characters.muzzle,
	setHealth = Characters.setHealth,
	sendPlayer = broadcast("PlayerState"),
	sendWeapon = sendTo("WeaponState"),
	sendShot = broadcast("ShotFired"),
	sendImpact = broadcast("ProjectileImpact"),
	sendHit = sendTo("HitConfirmed"),
	onDeath = function(userId: number)
		flow:died(userId)
	end,
})

local augments = AugmentService.new({
	random = function()
		return rng:NextNumber()
	end,
	delay = delay,
	sendOffer = sendTo("AugmentOffer"),
})

local function onHumanoidDied(userId: number)
	combat:kill(userId)
end

-- 모두 스폰한 뒤에 onReady를 부른다. 그사이 다른 준비가 시작됐으면 버린다.
type Spawning = { player: Player, team: "A" | "B", at: CFrame }
local prepareCount = 0
local function prepare(players: { A: Player?, B: Player? }, onReady: () -> ())
	prepareCount += 1
	local current = prepareCount
	local list: { Spawning } = {}
	local function add(player: Player?, team: "A" | "B", at: CFrame)
		if player then
			local item: Spawning = { player = player, team = team, at = at }
			table.insert(list, item)
		end
	end
	add(players.A, "A", spawnA)
	add(players.B, "B", spawnB)
	local pending = #list
	local failed: { number } = {}
	for _, item in list do
		task.spawn(function()
			local spawned = Characters.spawn(item.player, item.at, onHumanoidDied)
			if current ~= prepareCount then
				return
			end
			if item.player.Parent == Players then
				local loadout = PlayerLoadout.compute(augments:owned(item.player.UserId))
				combat:prepare(item.player.UserId, item.team, loadout)
				if not spawned then
					table.insert(failed, item.player.UserId)
				end
			end
			pending -= 1
			if pending == 0 then
				onReady()
				-- 끝내 스폰하지 못한 사람은 이 라운드를 진다(경기가 멈추지 않게).
				for _, userId in failed do
					combat:kill(userId)
				end
			end
		end)
	end
end

flow = MatchFlow.new({
	store = MemoryStoreBackend.new(),
	privateServerId = game.PrivateServerId,
	isStudio = RunService:IsStudio(),
	now = now,
	delay = delay,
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
	prepare = prepare,
	openCombat = function()
		combat:open()
	end,
	closeCombat = function()
		combat:close()
	end,
	selectAugment = function(loserUserId: number, roundNumber: number, onDone: () -> ())
		augments:offer(loserUserId, roundNumber, onDone)
	end,
	resetAugments = function()
		augments:reset()
	end,
	sendState = broadcast("MatchState"),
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
DevCommands.install(surrender, function(player: Player)
	local opponent = flow:opponentOf(player.UserId)
	if opponent then
		combat:kill(opponent)
	end
end)
Remotes.get("Surrender").OnServerEvent:Connect(surrender)
Remotes.get("FireShot").OnServerEvent:Connect(function(player: Player, payload: any)
	combat:fire(player.UserId, payload)
end)
Remotes.get("Reload").OnServerEvent:Connect(function(player: Player)
	combat:reload(player.UserId)
end)
Remotes.get("SelectAugment").OnServerEvent:Connect(function(player: Player, payload: any)
	augments:select(player.UserId, payload)
end)
-- 이동 검증은 4단계에서 만든다. 받는 곳이 없으면 요청이 쌓여 경고가 나므로 받아서 버린다.
Remotes.get("Movement").OnServerEvent:Connect(function() end)
RunService.PostSimulation:Connect(function(dt: number)
	combat:step(dt)
end)

TeleportService.TeleportInitFailed:Connect(function(player: Player, result: Enum.TeleportResult)
	teleporter:reportFailure(player, result)
end)
-- 기기 로딩(입장 광고 포함)이 끝난 뒤에 도착한 것으로 본다.
local function onPlayer(player: Player)
	flow:playerJoined(player)
	while player.Parent == Players and player.Presence ~= Enum.PlayerPresence.Connected do
		player:GetPropertyChangedSignal("Presence"):Wait()
	end
	if player.Parent == Players then
		flow:playerAdded(player)
	end
end
Players.PlayerAdded:Connect(onPlayer)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayer, player)
end
Players.PlayerRemoving:Connect(function(player: Player)
	teleporter:left(player)
	combat:remove(player.UserId)
	flow:playerRemoving(player)
end)

print("[Match] server ready, mode =", flow:mode(), "server =", game.PrivateServerId)
