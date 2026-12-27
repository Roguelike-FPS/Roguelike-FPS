--!strict
-- 날아가는 탄환. step마다 이동 구간을 cast로 검사하고, 끝난 탄환은 onEnd로 정확히 한 번 알린다.
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local Types = require(Paths.Shared:WaitForChild("Types"))

export type CastHit = { position: Vector3, targetId: number? }
export type Cast = (shooterId: number, from: Vector3, delta: Vector3, radius: number) -> CastHit?

export type Deps = {
	cast: Cast,
	range: number,
	onEnd: (projectile: Types.Projectile, position: Vector3, targetId: number?) -> (),
}

export type ProjectileSim = {
	launch: (self: ProjectileSim, projectile: Types.Projectile, body: Vector3) -> (),
	step: (self: ProjectileSim, dt: number) -> (),
	clear: (self: ProjectileSim) -> (),
}

type Active = { projectile: Types.Projectile, position: Vector3, travelled: number }

local ProjectileSim = {}

function ProjectileSim.new(deps: Deps): ProjectileSim
	local active: { [Active]: boolean } = {}
	local self = {}

	-- onEnd 안에서 clear가 불릴 수 있으므로 먼저 지우고 알린다.
	local function finish(item: Active, position: Vector3, targetId: number?)
		if active[item] then
			active[item] = nil
			deps.onEnd(item.projectile, position, targetId)
		end
	end

	local function advance(item: Active, delta: Vector3): boolean
		local p = item.projectile
		local hit = deps.cast(p.shooterId, item.position, delta, p.stats.radius)
		if hit then
			finish(item, hit.position, hit.targetId)
			return false
		end
		item.position += delta
		return true
	end

	-- body(몸 중심)에서 총구까지 먼저 검사해 벽에 붙어 벽 너머를 쏘지 못하게 한다.
	function self.launch(_self, projectile: Types.Projectile, body: Vector3)
		local item: Active = { projectile = projectile, position = body, travelled = 0 }
		active[item] = true
		advance(item, projectile.origin - body)
	end

	function self.step(_self, dt: number)
		local items: { Active } = {}
		for item in active do
			table.insert(items, item)
		end
		for _, item in items do
			if active[item] then
				local p = item.projectile
				local distance = math.min(p.stats.speed * dt, deps.range - item.travelled)
				if advance(item, p.direction * distance) then
					item.travelled += distance
					if item.travelled >= deps.range then
						finish(item, item.position, nil)
					end
				end
			end
		end
	end

	function self.clear(_self)
		local items: { Active } = {}
		for item in active do
			table.insert(items, item)
		end
		for _, item in items do
			finish(item, item.position, nil)
		end
	end

	return (self :: any) :: ProjectileSim
end

return ProjectileSim
