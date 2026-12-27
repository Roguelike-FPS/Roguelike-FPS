--!strict
-- 탄환 한 구간의 실제 충돌 검사. 벽은 중심선(Raycast), 상대는 반경(Spherecast)으로 본다.
-- 벽까지 반경으로 보면 모서리에 걸리고, Spherecast는 처음부터 겹친 파트를 감지하지 못하기 때문이다.
local ProjectileSim = require(script.Parent.ProjectileSim)

local WorldCaster = {}

-- 캐릭터 바로 아래의 파트만 몸이다(모자 등 장신구는 Accessory 안에 있다).
local function bodyParts(character: Model): { Instance }
	local parts: { Instance } = {}
	for _, child in character:GetChildren() do
		if child:IsA("BasePart") then
			table.insert(parts, child)
		end
	end
	return parts
end

function WorldCaster.new(world: WorldRoot, characters: () -> { [number]: Model }): ProjectileSim.Cast
	return function(shooterId: number, from: Vector3, delta: Vector3, radius: number): ProjectileSim.CastHit?
		local all = characters()
		local everyone: { Instance } = {}
		for _, character in all do
			table.insert(everyone, character)
		end
		local wallParams = RaycastParams.new()
		wallParams.FilterType = Enum.RaycastFilterType.Exclude
		wallParams.FilterDescendantsInstances = everyone
		wallParams.RespectCanCollide = true

		local moving = delta.Magnitude > 1e-4
		local wall = if moving then world:Raycast(from, delta, wallParams) else nil
		local best: ProjectileSim.CastHit? = if wall then { position = wall.Position } else nil
		local bestDistance = if wall then wall.Distance else math.huge

		local function visible(center: Vector3, point: Vector3): boolean
			local offset = point - center
			return offset.Magnitude < 1e-3 or world:Raycast(center, offset, wallParams) == nil
		end

		for userId, character in all do
			local parts = if userId ~= shooterId then bodyParts(character) else {}
			if #parts > 0 then
				local overlap = OverlapParams.new()
				overlap.FilterType = Enum.RaycastFilterType.Include
				overlap.FilterDescendantsInstances = parts
				for _, part in world:GetPartBoundsInRadius(from, radius, overlap) do
					if visible(from, part:GetClosestPointOnSurface(from)) then
						return { position = from, targetId = userId }
					end
				end
				if moving then
					local targetParams = RaycastParams.new()
					targetParams.FilterType = Enum.RaycastFilterType.Include
					targetParams.FilterDescendantsInstances = parts
					local hit = world:Spherecast(from, radius, delta, targetParams)
					if hit and hit.Distance < bestDistance then
						local center = from + delta.Unit * hit.Distance
						if visible(center, hit.Position) then
							local found: ProjectileSim.CastHit = { position = hit.Position, targetId = userId }
							best = found
							bestDistance = hit.Distance
						end
					end
				end
			end
		end
		return best
	end
end

return WorldCaster
