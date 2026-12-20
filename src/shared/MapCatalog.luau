--!strict
-- 맵 목록표 (로비 2026-12-20 추가). 경기 장소의 ServerStorage.Maps 안 모델 이름과 id가 같아야 한다.
-- 로비 서버(랜덤 맵·방 맵 검증)와 로비 화면(맵 선택)이 같이 읽는다.
local Types = require(script.Parent.Types)

local maps: { Types.MapInfo } = {
	{ id = "Map1", name = "맵 1", thumbnail = "" },
	{ id = "Map2", name = "맵 2", thumbnail = "" },
	{ id = "Map3", name = "맵 3", thumbnail = "" },
}
-- 항목마다 얼린다(선언 안에서 table.freeze를 쓰면 읽기 전용 타입이 되어 MapInfo와 맞지 않음).
for _, m in maps do
	table.freeze(m)
end
table.freeze(maps)

local MapCatalog = {}

function MapCatalog.all(): { Types.MapInfo }
	return maps
end

function MapCatalog.get(id: string): Types.MapInfo?
	for _, m in maps do
		if m.id == id then
			return m
		end
	end
	return nil
end

function MapCatalog.default(): Types.MapInfo
	return maps[1]
end

function MapCatalog.random(rng: Random): Types.MapInfo
	return maps[rng:NextInteger(1, #maps)]
end

-- 경기 장소 Maps 폴더의 모델 이름 목록과 비교: 목록표에 있는데 폴더에 없는 것, 폴더에만 있는 것.
function MapCatalog.diff(folderNames: { string }): { missing: { string }, extra: { string } }
	local inFolder: { [string]: boolean } = {}
	for _, n in folderNames do
		inFolder[n] = true
	end
	local missing, extra = {}, {}
	for _, m in maps do
		if not inFolder[m.id] then
			table.insert(missing, m.id)
		end
	end
	for _, n in folderNames do
		if MapCatalog.get(n) == nil then
			table.insert(extra, n)
		end
	end
	table.sort(extra)
	return { missing = missing, extra = extra }
end

return MapCatalog
