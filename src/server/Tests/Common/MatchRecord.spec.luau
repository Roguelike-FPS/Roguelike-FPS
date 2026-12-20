return function(ctx, t)
	local MatchRecord = require((ctx.Server :: any).Common.MatchRecord)
	local function good()
		return {
			matchId = "m",
			serverId = "s",
			mode = "Custom",
			mapId = "Map1",
			players = { A = 1, B = 2 },
			roomCode = "ABCDEF",
			createdAt = 10,
		}
	end
	t.test("올바른 기록과 편 찾기", function()
		local r = MatchRecord.validate(good())
		t.ok(r, "유효해야 함")
		t.eq(MatchRecord.sideOf(r :: any, 2), "B")
		t.eq(MatchRecord.sideOf(r :: any, 3), nil)
		t.eq(MatchRecord.opponentOf(r :: any, 1), 2)
		t.eq(MatchRecord.opponentOf(r :: any, 3), nil)
	end)
	t.test("잘못된 모드", function()
		local r = good()
		r.mode = "Ranked"
		t.eq(MatchRecord.validate(r), nil)
	end)
	t.test("Custom인데 방 코드 없음", function()
		local r: any = good()
		r.roomCode = nil
		t.eq(MatchRecord.validate(r), nil)
	end)
	t.test("Random은 방 코드 없어도 됨, 선수 한 명이면 안 됨", function()
		local r: any = good()
		r.mode = "Random"
		r.roomCode = nil
		t.ok(MatchRecord.validate(r), "Random 유효")
		r.players = { A = 1 }
		t.eq(MatchRecord.validate(r), nil)
	end)
	t.test("같은 사람이 양쪽이면 안 됨", function()
		local r = good()
		r.players = { A = 1, B = 1 }
		t.eq(MatchRecord.validate(r), nil)
	end)
	t.test("테이블이 아니면 nil", function()
		t.eq(MatchRecord.validate("nope"), nil)
		t.eq(MatchRecord.validate(nil), nil)
	end)
end
