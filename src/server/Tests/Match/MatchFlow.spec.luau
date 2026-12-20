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

	local function setup(opts: { serverId: string?, studio: boolean?, mode: string? }?)
		local o = opts or {}
		local S = FakeScheduler.new(1000)
		local store = FakeStore.new(S.now)
		if o.mode ~= "none" then
			store:put("Match", "srv", record(o.mode or "Custom"), 3600)
		end
		local c: any = { S = S, store = store, loaded = {}, spawned = {}, states = {}, lobbySent = {}, endCount = 0 }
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
			spawn = function(player, side)
				c.spawned[player] = side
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
	t.test("두 명 도착 → 기록의 맵, A/B 스폰, Fighting", function()
		local c = setup()
		c.f:playerAdded(c.p2)
		c.f:playerAdded(c.p1)
		t.eq(c.loaded[1], "Map2")
		t.eq(c.spawned[c.p1], "A")
		t.eq(c.spawned[c.p2], "B")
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
end
