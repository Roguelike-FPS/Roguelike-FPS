--!strict
-- 경기 맵: ServerStorage.Maps에서 기록의 맵을 복제하고 스폰 위치를 찾는다.
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local MapCatalog = require(Paths.Shared:WaitForChild("MapCatalog"))

local SPAWN_LIFT = Vector3.new(0, 3, 0)
local DEFAULT_A = Vector3.new(-40, 5, 0)
local DEFAULT_B = Vector3.new(40, 5, 0)

local MapLoader = {}

local function modelIn(maps: Instance, id: string): Model?
	local m = maps:FindFirstChild(id)
	return if m and m:IsA("Model") then m else nil
end

-- 기록의 맵이 없으면 목록표 맵 중 폴더에 실제 있는 것에서 랜덤으로 고른다.
function MapLoader.load(maps: Instance, mapId: string, rng: Random): (Model, string)
	local found = modelIn(maps, mapId)
	if found then
		return found:Clone(), mapId
	end
	local candidates: { string } = {}
	for _, info in MapCatalog.all() do
		if modelIn(maps, info.id) then
			table.insert(candidates, info.id)
		end
	end
	if #candidates == 0 then
		error("[Match] Maps 폴더가 비었음")
	end
	local id = candidates[rng:NextInteger(1, #candidates)]
	warn("[Match] 맵", mapId, "없음 →", id, "로 대체")
	return (modelIn(maps, id) :: Model):Clone(), id
end

local function spawnPosition(map: Instance, name: string, default: Vector3): Vector3
	local part = map:FindFirstChild(name, true)
	if part and part:IsA("BasePart") then
		return part.Position + SPAWN_LIFT
	end
	return default
end

function MapLoader.spawnCFrames(map: Instance): (CFrame, CFrame)
	local a = spawnPosition(map, "SpawnA", DEFAULT_A)
	local b = spawnPosition(map, "SpawnB", DEFAULT_B)
	local function facing(from: Vector3, to: Vector3): CFrame
		local target = Vector3.new(to.X, from.Y, to.Z)
		if (target - from).Magnitude < 1e-3 then
			return CFrame.new(from)
		end
		return CFrame.lookAt(from, target)
	end
	return facing(a, b), facing(b, a)
end

function MapLoader.check(maps: Instance): { missing: { string }, extra: { string } }
	local names: { string } = {}
	for _, c in maps:GetChildren() do
		if c:IsA("Model") then
			table.insert(names, c.Name)
		end
	end
	return MapCatalog.diff(names)
end

return MapLoader
