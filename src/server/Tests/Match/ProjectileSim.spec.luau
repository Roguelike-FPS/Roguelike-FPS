return function(ctx, t)
	local ProjectileSim = require((ctx.Server :: any).Match.ProjectileSim)

	-- wallX: X가 이 값인 평면에 벽이 있다. targetId: 벽 대신 상대.
	local function setup(wallX: number?, targetId: number?)
		local c: any = { ended = {} }
		c.sim = ProjectileSim.new({
			range = 300,
			cast = function(_shooter, from: Vector3, delta: Vector3, _radius)
				if wallX and from.X <= wallX and from.X + delta.X >= wallX then
					return { position = Vector3.new(wallX, from.Y, from.Z), targetId = targetId }
				end
				return nil
			end,
			onEnd = function(projectile, position, hitId)
				table.insert(c.ended, { id = projectile.id, position = position, targetId = hitId })
				if c.onEnd then
					c.onEnd()
				end
			end,
		})
		return c
	end
	local function shot(id: string, x: number?)
		return {
			id = id,
			shooterId = 1,
			origin = Vector3.new(x or 1, 0, 0),
			direction = Vector3.new(1, 0, 0),
			stats = { speed = 100, radius = 0.4, count = 1, element = "None" },
		} :: any
	end

	t.test("탄속 × 시간만큼 날아가 벽에서 끝난다", function()
		local c = setup(51)
		c.sim:launch(shot("a"), Vector3.zero)
		c.sim:step(0.25)
		t.eq(#c.ended, 0)
		c.sim:step(0.24)
		t.eq(#c.ended, 0)
		c.sim:step(0.02)
		t.eq(#c.ended, 1)
		t.eq(c.ended[1].position, Vector3.new(51, 0, 0))
		t.eq(c.ended[1].targetId, nil)
		c.sim:step(1)
		t.eq(#c.ended, 1)
	end)
	t.test("상대에 맞으면 상대 ID를 알린다", function()
		local c = setup(20, 2)
		c.sim:launch(shot("a"), Vector3.zero)
		c.sim:step(1)
		t.eq(c.ended[1].targetId, 2)
	end)
	t.test("아무것도 안 맞으면 총구에서 300 떨어진 곳에서 끝난다", function()
		local c = setup()
		c.sim:launch(shot("a"), Vector3.zero)
		c.sim:step(2.9)
		t.eq(#c.ended, 0)
		c.sim:step(5)
		t.eq(#c.ended, 1)
		t.ok((c.ended[1].position - Vector3.new(301, 0, 0)).Magnitude < 0.01, tostring(c.ended[1].position))
	end)
	t.test("몸과 총구 사이에 벽이 있으면 쏘자마자 끝난다", function()
		local c = setup(0.5)
		c.sim:launch(shot("a"), Vector3.zero)
		t.eq(#c.ended, 1)
		t.eq(c.ended[1].position.X, 0.5)
	end)
	t.test("clear는 날아가던 탄환을 모두 끝낸다", function()
		local c = setup()
		c.sim:launch(shot("a"), Vector3.zero)
		c.sim:launch(shot("b"), Vector3.zero)
		c.sim:clear()
		t.eq(#c.ended, 2)
		c.sim:step(10)
		t.eq(#c.ended, 2)
	end)
	t.test("종료 통지 안에서 clear해도 탄환마다 한 번만 끝난다", function()
		local c = setup(20)
		c.onEnd = function()
			c.sim:clear()
		end
		c.sim:launch(shot("a"), Vector3.zero)
		c.sim:launch(shot("b"), Vector3.zero)
		c.sim:launch(shot("c"), Vector3.zero)
		c.sim:step(1)
		t.eq(#c.ended, 3)
		local seen = {}
		for _, e in c.ended do
			t.eq(seen[e.id], nil)
			seen[e.id] = true
		end
	end)
end
