return function(ctx, t)
	local AugmentCatalog = require((ctx.Server :: any).Match.AugmentCatalog)
	local AugmentService = require((ctx.Server :: any).Match.AugmentService)
	local FakeScheduler = require((ctx.Fakes :: any).FakeScheduler)

	-- random을 0으로 고정하면 후보는 표 순서대로 Health, MoveSpeed, JumpPower가 된다.
	local function setup(random: (() -> number)?)
		local S = FakeScheduler.new(0)
		local c: any = { S = S, offers = {}, done = 0 }
		c.s = AugmentService.new({
			random = random or function()
				return 0
			end,
			delay = S.delay,
			sendOffer = function(userId, offer)
				table.insert(c.offers, { userId = userId, offer = offer })
			end,
		})
		function c.offer(userId: number, round: number)
			c.s:offer(userId, round, function()
				c.done += 1
			end)
			local last = c.offers[#c.offers]
			return last and last.offer
		end
		return c
	end

	t.test("패자에게만 서로 다른 후보 3개를 보낸다", function()
		local rng = Random.new(1)
		local c = setup(function()
			return rng:NextNumber()
		end)
		for round = 1, 30 do
			local offer = c.offer(2, round)
			t.eq(#c.offers, round)
			t.eq(c.offers[round].userId, 2)
			t.eq(offer.roundNumber, round)
			t.eq(#offer.choices, 3)
			local seen = {}
			for _, choice in offer.choices do
				t.ok(AugmentCatalog.get(choice.id), "표에 없는 증강")
				t.ok(not seen[choice.id], "후보 중복")
				seen[choice.id] = true
			end
			c.s:reset()
		end
	end)
	t.test("random이 1에 가까워도 후보 3개가 나온다", function()
		local c = setup(function()
			return 0.999999999
		end)
		t.eq(#c.offer(1, 1).choices, 3)
	end)
	t.test("제안 ID는 매번 다르다", function()
		local c = setup()
		local first = c.offer(1, 1)
		c.s:reset()
		t.ok(c.offer(1, 1).id ~= first.id, "제안 ID가 같음")
	end)
	t.test("고르면 1레벨로 얻고 한 번만 끝난다", function()
		local c = setup()
		local offer = c.offer(1, 1)
		t.eq(offer.choices[1].id, "Health")
		t.eq(offer.choices[1].level, 1)
		t.eq(c.done, 0)
		c.s:select(1, { offerId = offer.id, augmentId = "Health" })
		t.eq(c.done, 1)
		local owned = c.s:owned(1)
		t.eq(#owned, 1)
		t.eq(owned[1].id, "Health")
		t.eq(owned[1].level, 1)
		t.eq(#c.s:owned(2), 0)
	end)
	t.test("보유한 증강은 선택 후 레벨로 보이고, 고르면 레벨만 오른다", function()
		local c = setup()
		c.s:select(1, { offerId = c.offer(1, 1).id, augmentId = "Health" })
		local offer = c.offer(1, 2)
		t.eq(offer.choices[1].id, "Health")
		t.eq(offer.choices[1].level, 2)
		t.eq(offer.choices[2].level, 1)
		c.s:select(1, { offerId = offer.id, augmentId = "Health" })
		t.eq(#c.s:owned(1), 1)
		t.eq(c.s:owned(1)[1].level, 2)
	end)
	t.test("최대 레벨 증강은 후보에서 빠진다", function()
		local c = setup()
		for round = 1, 3 do
			c.s:select(1, { offerId = c.offer(1, round).id, augmentId = "Health" })
		end
		t.eq(c.s:owned(1)[1].level, 3)
		for _, choice in c.offer(1, 4).choices do
			t.ok(choice.id ~= "Health", "최대 레벨이 후보에 있음")
		end
	end)
	t.test("고를 것이 없으면 제안 없이 바로 끝난다", function()
		local c = setup()
		for round = 1, 15 do
			local offer = c.offer(1, round)
			c.s:select(1, { offerId = offer.id, augmentId = offer.choices[1].id })
		end
		t.eq(#c.s:owned(1), 5)
		c.offer(1, 16)
		t.eq(#c.offers, 15)
		t.eq(c.done, 16)
	end)
	t.test("같은 제안에 두 번 고를 수 없다", function()
		local c = setup()
		local offer = c.offer(1, 1)
		c.s:select(1, { offerId = offer.id, augmentId = "Health" })
		c.s:select(1, { offerId = offer.id, augmentId = "MoveSpeed" })
		t.eq(#c.s:owned(1), 1)
		t.eq(c.done, 1)
	end)
	t.test("잘못된 요청은 오류 없이 무시하고, 그 뒤 정상 선택은 된다", function()
		local c = setup()
		local old = c.offer(1, 1)
		c.s:reset()
		local offer = c.offer(1, 2)
		for _, payload in
			{
				false,
				5,
				"Health",
				{},
				{ offerId = offer.id },
				{ augmentId = "Health" },
				{ offerId = old.id, augmentId = "Health" },
				{ offerId = offer.id, augmentId = "FireRate" }, -- 후보에 없음
				{ offerId = offer.id, augmentId = "Shotgun" },
				{ offerId = offer.id, augmentId = {} },
				{ offerId = offer.id, augmentId = 0 / 0 },
			} :: { any }
		do
			c.s:select(1, payload)
		end
		c.s:select(1, nil)
		c.s:select(2, { offerId = offer.id, augmentId = "Health" }) -- 승자나 제3자
		t.eq(c.done, 0)
		t.eq(#c.s:owned(1), 0)
		t.eq(#c.s:owned(2), 0)
		c.s:select(1, { offerId = offer.id, augmentId = "JumpPower" })
		t.eq(c.done, 1)
		t.eq(c.s:owned(1)[1].id, "JumpPower")
	end)
	t.test("15초가 지나면 후보 중 하나를 자동으로 고르고, 늦은 요청은 무시", function()
		local c = setup()
		local offer = c.offer(1, 1)
		c.S.advance(14.9)
		t.eq(c.done, 0)
		c.S.advance(0.1)
		t.eq(c.done, 1)
		t.eq(#c.s:owned(1), 1)
		t.eq(c.s:owned(1)[1].id, offer.choices[1].id)
		c.s:select(1, { offerId = offer.id, augmentId = "MoveSpeed" })
		t.eq(#c.s:owned(1), 1)
		t.eq(c.done, 1)
	end)
	t.test("먼저 고르면 이전 타이머가 다음 제안을 건드리지 않는다", function()
		local c = setup()
		c.s:select(1, { offerId = c.offer(1, 1).id, augmentId = "Health" })
		c.S.advance(10)
		c.offer(1, 2)
		c.S.advance(5)
		t.eq(c.done, 1)
		c.S.advance(10)
		t.eq(c.done, 2)
	end)
	t.test("초기화하면 보유 목록이 비고, 진행 중이던 제안도 무효", function()
		local c = setup()
		c.s:select(1, { offerId = c.offer(1, 1).id, augmentId = "Health" })
		local offer = c.offer(2, 2)
		c.s:reset()
		c.S.advance(60)
		c.s:select(2, { offerId = offer.id, augmentId = "Health" })
		t.eq(#c.s:owned(1), 0)
		t.eq(#c.s:owned(2), 0)
		t.eq(c.done, 1)
	end)
	t.test("받은 보유 목록을 고쳐도 원본은 그대로", function()
		local c = setup()
		c.s:select(1, { offerId = c.offer(1, 1).id, augmentId = "Health" })
		c.s:owned(1)[1].level = 9
		t.eq(c.s:owned(1)[1].level, 1)
	end)
end
