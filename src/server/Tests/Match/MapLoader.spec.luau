return function(ctx, t)
	local MapLoader = require((ctx.Server :: any).Match.MapLoader)

	local function makeMaps(names: { string })
		local maps = Instance.new("Folder")
		maps.Name = "Maps"
		for _, name in names do
			local m = Instance.new("Model")
			m.Name = name
			m.Parent = maps
		end
		return maps
	end
	local function spawnPart(parent: Instance, name: string, pos: Vector3)
		local p = Instance.new("Part")
		p.Name = name
		p.Position = pos
		p.Parent = parent
		return p
	end

	t.test("있는 맵은 그대로 (복제본)", function()
		local maps = makeMaps({ "Map1", "Map2" })
		local m, id = MapLoader.load(maps, "Map2", Random.new(1))
		t.eq(id, "Map2")
		t.eq(m.Name, "Map2")
		t.ok(m ~= maps.Map2, "복제본이어야 함")
		t.eq(m.Parent, nil)
		m:Destroy()
		maps:Destroy()
	end)
	t.test("없는 맵은 있는 것 중 랜덤", function()
		local maps = makeMaps({ "Map1", "Map2" })
		for seed = 1, 10 do
			local m, id = MapLoader.load(maps, "Nope", Random.new(seed))
			t.ok(id == "Map1" or id == "Map2", "있는 맵 중 하나: " .. id)
			m:Destroy()
		end
		maps:Destroy()
	end)
	t.test("목록표에 없는 폴더 모델은 랜덤 후보가 아니다", function()
		local maps = makeMaps({ "Extra", "Map3" })
		local m, id = MapLoader.load(maps, "Map1", Random.new(3))
		t.eq(id, "Map3")
		m:Destroy()
		maps:Destroy()
	end)
	t.test("맵이 하나도 없으면 오류", function()
		local maps = makeMaps({})
		local ok, err = pcall(MapLoader.load, maps, "Map1", Random.new(1))
		t.eq(ok, false)
		t.ok(string.find(tostring(err), "Maps 폴더가 비었음", 1, true) ~= nil, tostring(err))
		maps:Destroy()
	end)
	t.test("스폰 위치 + 3, 서로를 바라봄", function()
		local map = Instance.new("Model")
		local inner = Instance.new("Folder")
		inner.Parent = map
		spawnPart(inner, "SpawnA", Vector3.new(10, 0, 0))
		spawnPart(map, "SpawnB", Vector3.new(-10, 0, 0))
		local a, b = MapLoader.spawnCFrames(map)
		t.eq(a.Position, Vector3.new(10, 3, 0))
		t.eq(b.Position, Vector3.new(-10, 3, 0))
		t.ok(a.LookVector:Dot(Vector3.new(-1, 0, 0)) > 0.99, "A는 B 쪽")
		t.ok(b.LookVector:Dot(Vector3.new(1, 0, 0)) > 0.99, "B는 A 쪽")
		map:Destroy()
	end)
	t.test("스폰이 없으면 기본 위치", function()
		local map = Instance.new("Model")
		local a, b = MapLoader.spawnCFrames(map)
		t.eq(a.Position, Vector3.new(-40, 5, 0))
		t.eq(b.Position, Vector3.new(40, 5, 0))
		map:Destroy()
	end)
	t.test("목록표와 폴더 비교", function()
		local maps = makeMaps({ "Map1", "Map2", "Extra" })
		local d = MapLoader.check(maps)
		t.eq(table.concat(d.missing, ","), "Map3")
		t.eq(table.concat(d.extra, ","), "Extra")
		maps:Destroy()
	end)
end
