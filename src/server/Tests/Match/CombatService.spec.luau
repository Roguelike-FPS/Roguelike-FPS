return function(ctx, t)
	local CombatService = require((ctx.Server :: any).Match.CombatService)
	local PlayerLoadout = require((ctx.Server :: any).Match.PlayerLoadout)
	local FakeScheduler = require((ctx.Fakes :: any).FakeScheduler)

	local FORWARD = Vector3.new(0, 0, -1)

	local function setup()
		local S = FakeScheduler.new(100)
		-- hits[shooterId] = targetId: 그 사람이 쏘면 바로 상대가 맞는다. 없으면 허공.
		local c: any = {
			S = S,
			hits = {},
			players = {},
			weapons = { [1] = {}, [2] = {} },
			shots = {},
			impacts = {},
			marks = {},
			deaths = {},
			health = {},
		}
		c.s = CombatService.new({
			now = S.now,
			delay = S.delay,
			cast = function(shooterId, from, delta, _radius)
				local target = c.hits[shooterId]
				return if target and delta.Magnitude > 2
					then { position = from + delta / 2, targetId = target }
					else nil
			end,
			muzzle = function(_userId, direction)
				return Vector3.zero, direction * 1.5
			end,
			setHealth = function(userId, health, maxHealth)
				c.health[userId] = { health, maxHealth }
			end,
			sendPlayer = function(state)
				table.insert(c.players, state)
			end,
			sendWeapon = function(userId, state)
				table.insert(c.weapons[userId], state)
			end,
			sendShot = function(projectile)
				table.insert(c.shots, projectile)
			end,
			sendImpact = function(result)
				table.insert(c.impacts, result)
			end,
			sendHit = function(userId, result)
				table.insert(c.marks, { userId = userId, result = result })
			end,
			onDeath = function(userId)
				table.insert(c.deaths, userId)
				if c.onDeath then
					c.onDeath(userId)
				end
			end,
		})
		c.s:prepare(1, "A", PlayerLoadout.base())
		c.s:prepare(2, "B", PlayerLoadout.base())
		return c
	end
	local function opened()
		local c = setup()
		c.s:open()
		return c
	end
	local function fire(c, userId: number?)
		c.s:fire(userId or 1, { aimDirection = FORWARD })
	end
	local function lastWeapon(c, userId: number)
		return c.weapons[userId][#c.weapons[userId]]
	end

	t.test("준비하면 체력 100과 가득 찬 탄창을 알린다", function()
		local c = setup()
		t.eq(c.players[1].playerId, 1)
		t.eq(c.players[1].team, "A")
		t.eq(c.players[1].stats.health, 100)
		t.eq(c.players[1].stats.moveSpeed, 16)
		t.eq(c.players[1].stats.jumpPower, 50)
		t.eq(c.players[1].weaponId, "BasicGun")
		t.eq(lastWeapon(c, 1).ammo, 8)
		t.eq(lastWeapon(c, 1).reloading, false)
		t.eq(c.health[2][1], 100)
	end)
	t.test("전투가 열리기 전에는 쏠 수 없다", function()
		local c = setup()
		fire(c)
		t.eq(#c.shots, 0)
		t.eq(lastWeapon(c, 1).ammo, 8)
	end)
	t.test("쏘면 탄약이 줄고 탄환을 알린다", function()
		local c = opened()
		fire(c)
		t.eq(lastWeapon(c, 1).ammo, 7)
		t.eq(#c.weapons[2], 1)
		t.eq(c.shots[1].shooterId, 1)
		t.eq(c.shots[1].direction, FORWARD)
		t.eq(c.shots[1].origin, FORWARD * 1.5)
		t.eq(c.shots[1].stats.speed, 280)
	end)
	t.test("탄환 ID는 모두 다르다", function()
		local c = opened()
		fire(c, 1)
		fire(c, 2)
		t.ok(c.shots[1].id ~= c.shots[2].id)
	end)
	t.test("0.2초 뒤는 거절, 0.27초 뒤는 허용", function()
		local c = opened()
		fire(c)
		c.S.advance(0.2)
		fire(c)
		t.eq(#c.shots, 1)
		c.S.advance(0.071)
		fire(c)
		t.eq(#c.shots, 2)
	end)
	t.test("간격 허용치를 계속 써도 평균은 0.3초보다 빨라지지 않는다", function()
		local c = opened()
		for _ = 1, 7 do
			fire(c)
			c.S.advance(0.275)
		end
		t.ok(#c.shots < 7, "7발이 모두 나감")
	end)
	t.test("8발을 쓰면 자동 장전, 1.5초 뒤 가득, 그동안 발사 거절", function()
		local c = opened()
		for _ = 1, 8 do
			fire(c)
			c.S.advance(0.3)
		end
		t.eq(#c.shots, 8)
		t.eq(lastWeapon(c, 1).ammo, 0)
		t.eq(lastWeapon(c, 1).reloading, true)
		fire(c)
		t.eq(#c.shots, 8)
		c.S.advance(1.21)
		t.eq(lastWeapon(c, 1).ammo, 8)
		t.eq(lastWeapon(c, 1).reloading, false)
		fire(c)
		t.eq(#c.shots, 9)
	end)
	t.test("가득 찼거나 이미 장전 중이면 장전 요청 무시", function()
		local c = opened()
		c.s:reload(1)
		t.eq(#c.weapons[1], 1)
		fire(c)
		c.s:reload(1)
		local count = #c.weapons[1]
		c.S.advance(1)
		c.s:reload(1)
		t.eq(#c.weapons[1], count)
		c.S.advance(0.5)
		t.eq(lastWeapon(c, 1).ammo, 8)
	end)
	t.test("형식이 틀린 발사 요청은 오류 없이 무시", function()
		local c = opened()
		local nan = 0 / 0
		for _, payload in
			{
				false,
				"x",
				5,
				{},
				{ aimDirection = "up" },
				{ aimDirection = Vector3.zero },
				{ aimDirection = Vector3.new(nan, 0, 0) },
				{ aimDirection = Vector3.new(math.huge, 0, 0) },
				{ aimDirection = Vector3.new(0, 0, -50) },
			} :: { any }
		do
			c.s:fire(1, payload)
		end
		c.s:fire(1, nil)
		c.s:fire(99, { aimDirection = FORWARD })
		t.eq(#c.shots, 0)
	end)
	t.test("명중하면 25 피해, 히트마커는 쏜 사람에게만", function()
		local c = opened()
		c.hits[1] = 2
		fire(c)
		c.s:step(0.1)
		t.eq(c.impacts[1].targetId, 2)
		t.eq(c.impacts[1].damage, 25)
		t.eq(c.impacts[1].projectileId, c.shots[1].id)
		t.eq(#c.marks, 1)
		t.eq(c.marks[1].userId, 1)
		t.eq(c.players[#c.players].playerId, 2)
		t.eq(c.players[#c.players].stats.health, 75)
		t.eq(c.health[2][1], 75)
	end)
	t.test("빗나가면 대상 없이 데미지 0으로 끝난다", function()
		local c = opened()
		fire(c)
		c.s:step(5)
		t.eq(#c.impacts, 1)
		t.eq(c.impacts[1].targetId, nil)
		t.eq(c.impacts[1].damage, 0)
		t.eq(#c.marks, 0)
	end)
	t.test("4발 맞으면 사망 한 번, 이후 명중은 피해 없음", function()
		local c = opened()
		c.hits[1] = 2
		for _ = 1, 6 do
			fire(c)
			c.s:step(0.1)
			c.S.advance(0.3)
		end
		t.eq(#c.deaths, 1)
		t.eq(c.deaths[1], 2)
		t.eq(c.health[2][1], 0)
		t.eq(#c.marks, 4)
	end)
	t.test("같은 프레임에 서로를 맞혀도 먼저 처리된 쪽만 죽는다", function()
		local c = opened()
		c.onDeath = function()
			c.s:close()
		end
		c.hits[1], c.hits[2] = 2, 1
		for _ = 1, 3 do
			fire(c, 1)
			fire(c, 2)
			c.s:step(0.1)
			c.S.advance(0.3)
		end
		fire(c, 1)
		fire(c, 2)
		c.s:step(0.1)
		t.eq(#c.deaths, 1)
		t.eq(#c.impacts, #c.shots)
	end)
	t.test("죽은 사람은 쏘거나 장전할 수 없다", function()
		local c = opened()
		fire(c, 2)
		c.s:kill(2)
		local count = #c.weapons[2]
		c.S.advance(1)
		fire(c, 2)
		c.s:reload(2)
		t.eq(#c.shots, 1)
		t.eq(#c.weapons[2], count)
	end)
	t.test("장전 중에 죽으면 장전 표시를 바로 끈다", function()
		local c = opened()
		fire(c, 2)
		c.s:reload(2)
		c.s:kill(2)
		t.eq(lastWeapon(c, 2).reloading, false)
	end)
	t.test("낙사 등 외부 사망도 한 번만 알리고 체력 0을 보낸다", function()
		local c = opened()
		c.s:kill(2)
		c.s:kill(2)
		t.eq(#c.deaths, 1)
		t.eq(c.players[#c.players].stats.health, 0)
	end)
	t.test(
		"장전 중 라운드가 끝나면 장전 표시를 끄고, 다음 라운드에 끼어들지 않는다",
		function()
			local c = opened()
			fire(c)
			c.s:reload(1)
			c.S.advance(1)
			c.s:close()
			t.eq(lastWeapon(c, 1).reloading, false)
			c.s:prepare(1, "A", PlayerLoadout.base())
			c.s:prepare(2, "B", PlayerLoadout.base())
			c.s:open()
			fire(c)
			t.eq(lastWeapon(c, 1).ammo, 7)
			c.S.advance(5)
			t.eq(lastWeapon(c, 1).ammo, 7)
		end
	)
	t.test("전투가 닫히면 날아가던 탄환을 끝내고 피해를 주지 않는다", function()
		local c = opened()
		fire(c)
		c.hits[1] = 2
		c.s:close()
		t.eq(#c.impacts, 1)
		c.s:step(1)
		t.eq(#c.impacts, 1)
		t.eq(c.health[2][1], 100)
	end)
	t.test("나간 사람은 더 이상 쏘지 못하고 맞지도 않는다", function()
		local c = opened()
		c.hits[1] = 2
		fire(c)
		c.s:remove(2)
		c.s:step(0.1)
		fire(c, 2)
		t.eq(#c.shots, 1)
		t.eq(#c.deaths, 0)
		t.eq(#c.marks, 0)
	end)
	t.test("증강이 반영된 체력과 보유 목록을 알린다", function()
		local c = setup()
		c.s:prepare(1, "A", PlayerLoadout.compute({ { id = "Health", level = 1 } }))
		local state = c.players[#c.players]
		t.eq(state.stats.health, 120)
		t.eq(state.stats.maxHealth, 120)
		t.eq(#state.augments, 1)
		t.eq(state.augments[1].id, "Health")
		t.eq(state.augments[1].level, 1)
		t.eq(c.health[1][2], 120)
	end)
	t.test("연사 2레벨이면 0.2초 뒤에 또 쏠 수 있다", function()
		local c = setup()
		c.s:prepare(1, "A", PlayerLoadout.compute({ { id = "FireRate", level = 2 } }))
		c.s:open()
		fire(c)
		c.S.advance(0.15)
		fire(c)
		t.eq(#c.shots, 1)
		c.S.advance(0.05)
		fire(c)
		t.eq(#c.shots, 2)
	end)
	t.test("장전 2레벨이면 1초에 장전이 끝난다", function()
		local c = setup()
		c.s:prepare(1, "A", PlayerLoadout.compute({ { id = "ReloadSpeed", level = 2 } }))
		c.s:open()
		fire(c)
		c.s:reload(1)
		c.S.advance(0.9)
		t.eq(lastWeapon(c, 1).reloading, true)
		c.S.advance(0.11)
		t.eq(lastWeapon(c, 1).reloading, false)
		t.eq(lastWeapon(c, 1).ammo, 8)
	end)
	t.test("기본 장비는 매번 새 복사본", function()
		local a = PlayerLoadout.base()
		a.stats.health = 1
		a.weapon.damage = 999
		t.eq(PlayerLoadout.base().stats.health, 100)
		t.eq(PlayerLoadout.base().weapon.damage, 25)
	end)
end
