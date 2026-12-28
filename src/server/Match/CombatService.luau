--!strict
-- 전투 판정: 체력·탄약·장전·발사 검사. 체력의 기준은 여기 숫자이고 Humanoid에는 반영만 한다.
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local MatchConfig = require(script.Parent.MatchConfig)
local PlayerLoadout = require(script.Parent.PlayerLoadout)
local ProjectileSim = require(script.Parent.ProjectileSim)
local Types = require(Paths.Shared:WaitForChild("Types"))

export type Deps = {
	now: () -> number,
	delay: (seconds: number, fn: () -> ()) -> (),
	cast: ProjectileSim.Cast,
	-- 몸 중심과 총구 위치. 캐릭터가 없으면 nil.
	muzzle: (userId: number, direction: Vector3) -> (Vector3?, Vector3?),
	setHealth: (userId: number, health: number, maxHealth: number) -> (),
	sendPlayer: (state: Types.PlayerState) -> (),
	sendWeapon: (userId: number, state: Types.WeaponState) -> (),
	sendShot: (projectile: Types.Projectile) -> (),
	sendImpact: (result: Types.HitResult) -> (),
	sendHit: (userId: number, result: Types.HitResult) -> (),
	onDeath: (userId: number) -> (),
}

export type CombatService = {
	prepare: (self: CombatService, userId: number, team: Types.Team, loadout: PlayerLoadout.Loadout) -> (),
	open: (self: CombatService) -> (),
	close: (self: CombatService) -> (),
	fire: (self: CombatService, userId: number, payload: any) -> (),
	reload: (self: CombatService, userId: number) -> (),
	kill: (self: CombatService, userId: number) -> (),
	remove: (self: CombatService, userId: number) -> (),
	step: (self: CombatService, dt: number) -> (),
}

type Fighter = {
	userId: number,
	team: Types.Team,
	stats: Types.PlayerStats,
	weapon: Types.Weapon,
	augments: { Types.OwnedAugment },
	ammo: number,
	reloading: boolean,
	nextFireAt: number,
}

local CombatService = {}

-- 클라이언트가 보낸 조준 방향. 길이가 약 1인 유한한 Vector3만 받는다(NaN은 비교가 모두 거짓).
local function readDirection(payload: any): Vector3?
	if type(payload) ~= "table" or typeof(payload.aimDirection) ~= "Vector3" then
		return nil
	end
	local direction: Vector3 = payload.aimDirection
	local length = direction.Magnitude
	if length > 0.9 and length < 1.1 then
		return direction.Unit
	end
	return nil
end

function CombatService.new(deps: Deps): CombatService
	local fighters: { [number]: Fighter } = {}
	local isOpen = false
	local shotCount = 0
	local self = {}

	local function sendPlayer(f: Fighter)
		deps.sendPlayer({
			playerId = f.userId,
			team = f.team,
			stats = table.clone(f.stats),
			weaponId = f.weapon.id,
			augments = f.augments,
		})
	end

	local function sendWeapon(f: Fighter)
		deps.sendWeapon(f.userId, { weaponId = f.weapon.id, ammo = f.ammo, reloading = f.reloading })
	end

	local function cancelReload(f: Fighter)
		if f.reloading then
			f.reloading = false
			sendWeapon(f)
		end
	end

	local function die(f: Fighter)
		f.stats.health = 0
		cancelReload(f)
		deps.setHealth(f.userId, 0, f.stats.maxHealth)
		sendPlayer(f)
		deps.onDeath(f.userId)
	end

	local sim = ProjectileSim.new({
		cast = deps.cast,
		range = MatchConfig.PROJECTILE_RANGE,
		onEnd = function(projectile, position, targetId)
			local target = if isOpen and targetId then fighters[targetId] else nil
			local shooter = fighters[projectile.shooterId]
			if not target or not shooter or target.stats.health <= 0 then
				deps.sendImpact({ projectileId = projectile.id, position = position, damage = 0 })
				return
			end
			local result: Types.HitResult = {
				projectileId = projectile.id,
				position = position,
				targetId = target.userId,
				damage = shooter.weapon.damage,
			}
			deps.sendImpact(result)
			deps.sendHit(shooter.userId, result)
			local health = target.stats.health - result.damage
			if health <= 0 then
				die(target)
			else
				target.stats.health = health
				deps.setHealth(target.userId, health, target.stats.maxHealth)
				sendPlayer(target)
			end
		end,
	})

	local function canAct(userId: number): Fighter?
		local f = fighters[userId]
		if isOpen and f and f.stats.health > 0 and not f.reloading then
			return f
		end
		return nil
	end

	local function startReload(f: Fighter)
		f.reloading = true
		sendWeapon(f)
		deps.delay(f.weapon.reloadTime, function()
			-- 라운드가 바뀌면 fighters의 표 자체가 새것이라 이전 장전은 여기서 멈춘다.
			if fighters[f.userId] == f and f.reloading then
				f.reloading = false
				f.ammo = f.weapon.magazineSize
				sendWeapon(f)
			end
		end)
	end

	function self.prepare(_self, userId: number, team: Types.Team, loadout: PlayerLoadout.Loadout)
		local f: Fighter = {
			userId = userId,
			team = team,
			stats = table.clone(loadout.stats),
			weapon = loadout.weapon,
			augments = loadout.augments,
			ammo = loadout.weapon.magazineSize,
			reloading = false,
			nextFireAt = 0,
		}
		fighters[userId] = f
		deps.setHealth(userId, f.stats.health, f.stats.maxHealth)
		sendPlayer(f)
		sendWeapon(f)
	end

	function self.open(_self)
		isOpen = true
	end

	function self.close(_self)
		isOpen = false
		sim:clear()
		for _, f in fighters do
			cancelReload(f)
		end
	end

	function self.fire(_self, userId: number, payload: any)
		local f = canAct(userId)
		local direction = readDirection(payload)
		if not f or not direction or f.ammo <= 0 then
			return
		end
		local now = deps.now()
		if now < f.nextFireAt - MatchConfig.FIRE_TOLERANCE then
			return
		end
		local body, muzzle = deps.muzzle(userId, direction)
		if not body or not muzzle then
			return
		end
		-- 허용치만큼 일찍 쏜 시간은 다음 간격에서 돌려받아 평균 연사속도를 지킨다.
		f.nextFireAt = math.max(now, f.nextFireAt) + f.weapon.fireInterval
		f.ammo -= 1
		sendWeapon(f)
		shotCount += 1
		local projectile: Types.Projectile = {
			id = "shot-" .. tostring(shotCount),
			shooterId = userId,
			origin = muzzle,
			direction = direction,
			stats = table.clone(f.weapon.projectile),
		}
		deps.sendShot(projectile)
		sim:launch(projectile, body)
		if f.ammo == 0 and isOpen then
			startReload(f)
		end
	end

	function self.reload(_self, userId: number)
		local f = canAct(userId)
		if f and f.ammo < f.weapon.magazineSize then
			startReload(f)
		end
	end

	function self.kill(_self, userId: number)
		local f = fighters[userId]
		if f and f.stats.health > 0 then
			die(f)
		end
	end

	function self.remove(_self, userId: number)
		fighters[userId] = nil
	end

	function self.step(_self, dt: number)
		sim:step(dt)
	end

	return (self :: any) :: CombatService
end

return CombatService
