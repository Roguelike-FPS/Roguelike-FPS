return function(ctx, t)
	local WorldCaster = require((ctx.Server :: any).Match.WorldCaster)
	local ServerStorage = game:GetService("ServerStorage")

	local world: WorldModel
	local chars: { [number]: Model }
	local function part(parent: Instance, name: string, position: Vector3, size: Vector3, collide: boolean): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Size = size
		p.Position = position
		p.CanCollide = collide
		p.Parent = parent
		return p
	end
	-- 실제 캐릭터처럼 팔다리는 충돌이 꺼져 있다.
	local function character(userId: number, x: number)
		local m = Instance.new("Model")
		part(m, "HumanoidRootPart", Vector3.new(x, 3, 0), Vector3.new(2, 2, 1), true)
		part(m, "UpperTorso", Vector3.new(x, 3, 0), Vector3.new(2, 2, 1), true)
		part(m, "LeftUpperLeg", Vector3.new(x, 1, 0), Vector3.new(1, 2, 1), false)
		local hat = Instance.new("Accessory")
		part(hat, "Handle", Vector3.new(x, 8, 0), Vector3.new(4, 4, 4), false)
		hat.Parent = m
		m.Parent = world
		chars[userId] = m
	end
	local function case(name: string, fn: (cast: any) -> ())
		t.test(name, function()
			world = Instance.new("WorldModel")
			world.Parent = ServerStorage
			chars = {}
			character(1, 0)
			character(2, 30)
			local ok, err = pcall(
				fn,
				WorldCaster.new(world, function()
					return chars
				end)
			)
			world:Destroy()
			if not ok then
				error(err, 0)
			end
		end)
	end
	local FROM = Vector3.new(0, 3, 0)
	local FAR = Vector3.new(60, 0, 0)

	case("앞에 있는 상대를 맞힌다(쏜 사람 몸은 무시)", function(cast)
		local hit = cast(1, FROM, FAR, 0.4)
		t.eq(hit.targetId, 2)
		t.ok(math.abs(hit.position.X - 29) < 0.5, tostring(hit.position))
	end)
	case("충돌이 꺼진 다리도 맞는다", function(cast)
		t.eq(cast(1, Vector3.new(0, 0.5, 0), FAR, 0.1).targetId, 2)
	end)
	case("벽 뒤의 상대는 벽이 막는다", function(cast)
		part(world, "Wall", Vector3.new(15, 5, 0), Vector3.new(1, 10, 10), true)
		local hit = cast(1, FROM, FAR, 0.4)
		t.eq(hit.targetId, nil)
		t.ok(math.abs(hit.position.X - 14.5) < 0.05, tostring(hit.position))
	end)
	case("얇은 벽 바로 뒤에 붙은 상대도 맞지 않는다", function(cast)
		part(world, "Thin", Vector3.new(28.9, 5, 0), Vector3.new(0.1, 10, 10), true)
		t.eq(cast(1, FROM, FAR, 0.4).targetId, nil)
	end)
	case("벽과 나란히 날 때 벽 너머로 반경만 닿는 상대는 맞지 않는다", function(cast)
		-- 상대 몸은 z -0.5~0.5. 탄환 중심은 z=0.8, 그 사이 z=0.65에 얇은 벽.
		part(world, "Side", Vector3.new(30, 5, 0.65), Vector3.new(60, 10, 0.1), true)
		t.eq(cast(1, Vector3.new(0, 3, 0.8), FAR, 0.4), nil)
	end)
	case("이미 겹친 상대도 맞는다", function(cast)
		t.eq(cast(1, Vector3.new(30, 3, 0), Vector3.new(0.5, 0, 0), 0.4).targetId, 2)
	end)
	case("장신구에는 맞지 않는다", function(cast)
		t.eq(cast(1, Vector3.new(0, 8.5, 0), FAR, 0.4), nil)
	end)
	case("충돌이 꺼진 장식은 통과한다", function(cast)
		part(world, "Decor", Vector3.new(15, 5, 0), Vector3.new(1, 10, 10), false)
		t.eq(cast(1, FROM, FAR, 0.4).targetId, 2)
	end)
	case("아무것도 없으면 nil, 길이 0도 오류 없음", function(cast)
		t.eq(cast(1, FROM, Vector3.new(0, 0, 60), 0.4), nil)
		t.eq(cast(1, FROM, Vector3.zero, 0.4), nil)
	end)
end
