return function(ctx, t)
	local MatchFlow = require((ctx.Server :: any).Match.MatchFlow)
	local FakeScheduler = require((ctx.Fakes :: any).FakeScheduler)
	local FakeStore = require((ctx.Fakes :: any).FakeStore)

	local function record(mode: string)
		return {
			matchId = "m1",
			serverId = "srv",
			mode = mode,
			mapId = "Map2",
			players = { A = 1, B = 2 },
			roomCode = if mode == "Custom" then "ABCDEF" else nil,
			createdAt = 0,
		}
	end

	local function setup(opts: { serverId: string?, studio: boolean?, mode: string?, holdAugment: boolean? }?)
		local o = opts or {}
		local S = FakeScheduler.new(1000)
		local store = FakeStore.new(S.now)
		if o.mode ~= "none" then
			store:put("Match", "srv", record(o.mode or "Custom"), 3600)
		end
		local c: any = {
			S = S,
			store = store,
			loaded = {},
			spawned = {},
			prepared = 0,
			states = {},
			lobbySent = {},
			endCount = 0,
			selects = {},
			resets = 0,
			open = false,
		}
		c.p1 = { UserId = 1 } :: any
		c.p2 = { UserId = 2 } :: any
		c.stranger = { UserId = 9 } :: any
		c.f = MatchFlow.new({
			store = store,
			privateServerId = o.serverId or "srv",
			isStudio = o.studio == true,
			now = S.now,
			delay = S.delay,
			loadMap = function(mapId)
				table.insert(c.loaded, mapId)
			end,
			prepare = function(players, onReady)
				c.prepared += 1
				c.spawned = {}
				for side, player in players do
					c.spawned[player] = side
				end
				onReady()
			end,
			openCombat = function()
				c.open = true
			end,
			closeCombat = function()
				c.open = false
			end,
			selectAugment = function(loser, number, onDone)
				table.insert(c.selects, { loser = loser, number = number, done = onDone })
				if not o.holdAugment then
					onDone()
				end
			end,
			resetAugments = function()
				c.resets += 1
			end,
			sendState = function(state)
				table.insert(c.states, state)
				if state.phase == "MatchEnd" then
					c.endCount += 1
				end
			end,
			sendToLobby = function(players)
				table.insert(c.lobbySent, players)
			end,
		})
		c.f:start()
		return c
	end
	local function lastState(c)
		return c.states[#c.states]
	end

	t.test("기록 없는 서버에 온 사람은 로비로", function()
		local c = setup({ serverId = "zzz" })
		c.f:playerAdded(c.p1)
		t.eq(c.lobbySent[1][1], c.p1)
	end)
	t.test("기록에 없는 사람은 로비로", function()
		local c = setup()
		c.f:playerAdded(c.stranger)
		t.eq(c.lobbySent[1][1], c.stranger)
	end)
	t.test("한 명만 오면 아직 Waiting", function()
		local c = setup()
		c.f:playerAdded(c.p1)
		t.eq(#c.loaded, 0)
		t.eq(#c.lobbySent, 0)
	end)
	-- 두 명이 도착해 1라운드 전투까지 간 상태
	local function fighting(opts)
		local c = setup(opts)
		c.f:playerAdded(c.p1)
		c.f:playerAdded(c.p2)
		c.S.advance(3)
		return c
	end
	t.test("두 명 도착 → 기록의 맵, A/B 스폰, 카운트다운 뒤 Fighting", function()
		local c = setup()
		c.f:playerAdded(c.p2)
		c.f:playerAdded(c.p1)
		t.eq(c.loaded[1], "Map2")
		t.eq(c.spawned[c.p1], "A")
		t.eq(c.spawned[c.p2], "B")
		t.eq(lastState(c).phase, "Countdown")
		t.eq(lastState(c).round.number, 1)
		c.S.advance(3)
		t.eq(c.open, true)
		local s = lastState(c)
		t.eq(s.phase, "Fighting")
		t.eq(s.id, "m1")
		t.eq(s.mapId, "Map2")
		t.eq(s.players[1], 1)
		t.eq(s.players[2], 2)
	end)
	t.test("[RF2] 30초 안에 한 명만 오면 취소, 로비로, 커스텀은 복원 기록", function()
		local c = setup()
		c.f:playerAdded(c.p1)
		c.S.advance(29)
		t.eq(#c.lobbySent, 0)
		c.S.advance(1)
		t.eq(c.lobbySent[1][1], c.p1)
		t.eq(c.store:get("Restore", "1").code, "ABCDEF")
		t.eq(c.store:get("Restore", "2").hostId, 1)
		t.eq(c.store:get("Restore", "2").guestId, 2)
		t.eq(c.store:get("Restore", "2").mapId, "Map2")
	end)
	t.test("두 명 다 오면 30초 제한은 무시", function()
		local c = setup()
		c.f:playerAdded(c.p1)
		c.f:playerAdded(c.p2)
		c.S.advance(60)
		t.eq(#c.lobbySent, 0)
		t.eq(lastState(c).phase, "Fighting")
	end)
	t.test("항복 → 상대 승리, 5초 뒤 둘 다 로비", function()
		local c = setup()
		c.f:playerAdded(c.p1)
		c.f:playerAdded(c.p2)
		c.f:surrender(c.p1)
		t.eq(lastState(c).phase, "MatchEnd")
		t.eq(lastState(c).round.winner, 2)
		t.eq(#c.lobbySent, 0)
		c.S.advance(5)
		t.eq(#c.lobbySent[1], 2)
		t.eq(c.store:get("Restore", "1").code, "ABCDEF")
	end)
	t.test("랜덤매칭 경기는 복원 기록을 쓰지 않는다", function()
		local c = setup({ mode = "Random" })
		c.f:playerAdded(c.p1)
		c.f:playerAdded(c.p2)
		c.f:surrender(c.p2)
		c.S.advance(5)
		t.eq(c.store:get("Restore", "1"), nil)
		t.eq(#c.lobbySent[1], 2)
	end)
	t.test("경기 중 퇴장 → 남은 사람 승리, 남은 사람만 로비", function()
		local c = setup()
		c.f:playerAdded(c.p1)
		c.f:playerAdded(c.p2)
		c.f:playerRemoving(c.p2)
		t.eq(lastState(c).round.winner, 1)
		c.S.advance(5)
		t.eq(#c.lobbySent[1], 1)
		t.eq(c.lobbySent[1][1], c.p1)
	end)
	t.test("끝난 경기는 다시 끝나지 않는다", function()
		local c = setup()
		c.f:playerAdded(c.p1)
		c.f:playerAdded(c.p2)
		c.f:surrender(c.p1)
		c.f:surrender(c.p2)
		c.f:playerRemoving(c.p1)
		t.eq(c.endCount, 1)
	end)
	t.test("시작 전 항복은 무시", function()
		local c = setup()
		c.f:playerAdded(c.p1)
		c.f:surrender(c.p1)
		t.eq(c.endCount, 0)
	end)
	t.test("기록에 없는 사람의 항복은 무시", function()
		local c = setup()
		c.f:playerAdded(c.p1)
		c.f:playerAdded(c.p2)
		c.f:surrender(c.stranger)
		t.eq(c.endCount, 0)
	end)
	t.test("Studio 혼자 테스트: 기록 없이 맵 깔고 A로 스폰", function()
		local c = setup({ serverId = "", studio = true, mode = "none" })
		c.f:playerAdded(c.p1)
		t.eq(c.loaded[1], "Map1")
		t.eq(c.spawned[c.p1], "A")
		t.eq(lastState(c).phase, "Fighting")
	end)
	t.test("Studio 혼자 테스트: 항복하면 로비 대신 다시 Fighting", function()
		local c = setup({ serverId = "", studio = true, mode = "none" })
		c.f:playerAdded(c.p1)
		c.f:surrender(c.p1)
		t.eq(lastState(c).phase, "MatchEnd")
		c.S.advance(5)
		t.eq(#c.lobbySent, 0)
		t.eq(lastState(c).phase, "Fighting")
		t.eq(#c.loaded, 1)
	end)
	t.test("게시된 서버(Studio 아님)에서 ID가 비면 로비로", function()
		local c = setup({ serverId = "", studio = false })
		c.f:playerAdded(c.p1)
		t.eq(c.lobbySent[1][1], c.p1)
	end)
	t.test("전투 중 항복 → MatchEnd에 라운드 번호와 실제 점수, 전투 닫힘", function()
		local c = fighting()
		c.f:died(1)
		c.S.advance(5)
		t.eq(lastState(c).phase, "Fighting")
		c.f:surrender(c.p2)
		local s = lastState(c)
		t.eq(s.phase, "MatchEnd")
		t.eq(s.round.number, 2)
		t.eq(s.round.score.B, 1)
		t.eq(s.round.winner, 1)
		t.eq(s.round.loser, 2)
		t.eq(c.open, false)
	end)
	t.test("3승 → MatchEnd, 5초 뒤 둘 다 로비, 새 라운드 없음", function()
		local c = fighting()
		for _ = 1, 3 do
			c.f:died(2)
			c.S.advance(2)
			if lastState(c).phase == "Countdown" then
				c.S.advance(3)
			end
		end
		local s = lastState(c)
		t.eq(s.phase, "MatchEnd")
		t.eq(s.round.winner, 1)
		t.eq(s.round.score.A, 3)
		t.eq(s.round.number, 3)
		t.eq(c.prepared, 3)
		c.S.advance(5)
		t.eq(#c.lobbySent[1], 2)
		c.S.advance(60)
		t.eq(#c.lobbySent, 1)
		t.eq(c.endCount, 1)
	end)
	t.test("카운트다운 중 이탈 = 상대 승리", function()
		local c = setup()
		c.f:playerAdded(c.p1)
		c.f:playerAdded(c.p2)
		c.f:playerRemoving(c.p1)
		t.eq(lastState(c).phase, "MatchEnd")
		t.eq(lastState(c).round.winner, 2)
		c.S.advance(60)
		t.eq(#c.lobbySent, 1)
		t.eq(lastState(c).phase, "MatchEnd")
	end)
	t.test("RoundEnd 중 항복 = 상대 승리", function()
		local c = fighting()
		c.f:died(2)
		c.f:surrender(c.p1)
		t.eq(lastState(c).phase, "MatchEnd")
		t.eq(lastState(c).round.winner, 2)
	end)
	t.test("3승을 확정한 사람이 결과 화면 전에 나가도 그 사람이 승자", function()
		local c = fighting()
		for _ = 1, 2 do
			c.f:died(2)
			c.S.advance(5)
		end
		c.f:died(2)
		c.f:playerRemoving(c.p1)
		t.eq(lastState(c).phase, "MatchEnd")
		t.eq(lastState(c).round.winner, 1)
		c.S.advance(5)
		t.eq(#c.lobbySent[1], 1)
		t.eq(c.lobbySent[1][1], c.p2)
	end)
	t.test("접속했지만 로딩 중이면 30초에 취소하지 않고 기다린다", function()
		local c = setup()
		c.f:playerJoined(c.p1)
		c.f:playerAdded(c.p1)
		c.f:playerJoined(c.p2)
		c.S.advance(60)
		t.eq(#c.lobbySent, 0)
		c.f:playerAdded(c.p2)
		t.eq(lastState(c).phase, "Countdown")
	end)
	t.test("90초까지 로딩이 안 끝나면 취소하고 로딩 중인 사람도 로비로", function()
		local c = setup()
		c.f:playerJoined(c.p1)
		c.f:playerAdded(c.p1)
		c.f:playerJoined(c.p2)
		c.S.advance(89)
		t.eq(#c.lobbySent, 0)
		c.S.advance(1)
		t.eq(#c.lobbySent[1], 2)
		c.f:playerAdded(c.p2)
		t.eq(lastState(c).phase, "MatchEnd")
	end)
	t.test("로딩 중에 나간 사람은 기다리지 않는다", function()
		local c = setup()
		c.f:playerAdded(c.p1)
		c.f:playerJoined(c.p2)
		c.f:playerRemoving(c.p2)
		c.S.advance(30)
		t.eq(c.lobbySent[1][1], c.p1)
	end)
	t.test("기록에 없는 사람은 로딩을 기다리지 않고 바로 로비로, 한 번만", function()
		local c = setup()
		c.f:playerJoined(c.stranger)
		t.eq(c.lobbySent[1][1], c.stranger)
		c.f:playerAdded(c.stranger)
		t.eq(#c.lobbySent, 1)
	end)

	-- 1라운드에서 2번이 지고 증강을 고르는 중
	local function selecting(opts)
		local o = opts or {}
		o.holdAugment = true
		local c = fighting(o)
		c.f:died(2)
		c.S.advance(2)
		return c
	end
	t.test("라운드가 끝나면 패자에게 증강을 묻고, 고르면 2라운드", function()
		local c = selecting()
		t.eq(lastState(c).phase, "AugmentSelection")
		t.eq(#c.selects, 1)
		t.eq(c.selects[1].loser, 2)
		t.eq(c.resets, 0)
		c.selects[1].done()
		t.eq(lastState(c).phase, "Countdown")
		t.eq(lastState(c).round.number, 2)
	end)
	t.test("증강 선택 중 이탈이나 항복 = 상대 승리, 새 라운드 없이 로비로", function()
		for _, case in
			{
				{ act = "leave", who = "p2", winner = 1, lobby = 1 }, -- 패자 이탈
				{ act = "leave", who = "p1", winner = 2, lobby = 1 }, -- 승자 이탈
				{ act = "surrender", who = "p2", winner = 1, lobby = 2 },
				{ act = "surrender", who = "p1", winner = 2, lobby = 2 },
			}
		do
			local c = selecting()
			if case.act == "leave" then
				c.f:playerRemoving(c[case.who])
			else
				c.f:surrender(c[case.who])
			end
			t.eq(lastState(c).phase, "MatchEnd")
			t.eq(lastState(c).round.winner, case.winner)
			t.eq(lastState(c).round.score.A, 1)
			c.selects[1].done()
			c.S.advance(60)
			t.eq(lastState(c).phase, "MatchEnd")
			t.eq(c.prepared, 1)
			t.eq(#c.lobbySent[1], case.lobby)
		end
	end)
	t.test("경기가 끝나면 증강을 한 번 초기화한다", function()
		local c = fighting()
		c.f:surrender(c.p1)
		c.f:playerRemoving(c.p2)
		c.S.advance(60)
		t.eq(c.resets, 1)
	end)

	local function studio()
		return setup({ serverId = "", studio = true, mode = "none" })
	end
	t.test("Studio 두 명: A/B로 나눠 실제 라운드, 항복하면 상대 승리", function()
		local c = studio()
		c.f:playerAdded(c.p1)
		c.f:playerAdded(c.p2)
		t.eq(lastState(c).phase, "Countdown")
		t.eq(#lastState(c).players, 2)
		t.eq(c.spawned[c.p1], "A")
		t.eq(c.spawned[c.p2], "B")
		c.S.advance(3)
		c.f:surrender(c.p1)
		t.eq(lastState(c).round.winner, 2)
	end)
	t.test("Studio 두 명: 끝나면 로비 대신 다른 경기 ID로 새 경기", function()
		local c = studio()
		c.f:playerAdded(c.p1)
		c.f:playerAdded(c.p2)
		c.S.advance(3)
		c.f:died(2)
		local id = lastState(c).id
		c.f:surrender(c.p1)
		c.S.advance(5)
		t.eq(#c.lobbySent, 0)
		t.eq(lastState(c).phase, "Countdown")
		t.eq(lastState(c).round.score.A, 0)
		t.ok(lastState(c).id ~= id, "경기 ID가 같음")
		t.eq(c.resets, 1)
	end)
	t.test("Studio 두 명 중 한 명이 나가면 상대 승리 후 혼자 연습", function()
		local c = studio()
		c.f:playerAdded(c.p1)
		c.f:playerAdded(c.p2)
		c.S.advance(3)
		c.f:playerRemoving(c.p1)
		t.eq(lastState(c).round.winner, 2)
		c.S.advance(5)
		t.eq(lastState(c).phase, "Fighting")
		t.eq(#lastState(c).players, 1)
		t.eq(c.spawned[c.p2], "A")
		t.eq(c.open, true)
	end)
	t.test("Studio 혼자: 죽으면 번호를 올려 다시 Fighting", function()
		local c = studio()
		c.f:playerAdded(c.p1)
		local first = lastState(c).round.number
		c.f:died(1)
		c.S.advance(2)
		t.eq(lastState(c).phase, "Fighting")
		t.eq(lastState(c).round.number, first + 1)
		t.eq(c.prepared, 2)
	end)
end
