return function(ctx, t)
	local QueueService = require((ctx.Server :: any).Lobby.QueueService)
	local LobbyActivity = require((ctx.Server :: any).Lobby.LobbyActivity)
	local FakeScheduler = require((ctx.Fakes :: any).FakeScheduler)
	local FakeStore = require((ctx.Fakes :: any).FakeStore)
	local JOB = "jobL"

	local function setup()
		local S = FakeScheduler.new(1000)
		local store = FakeStore.new(S.now)
		local activity = LobbyActivity.newTracker()
		local sent, teleports = {}, {}
		local players = {
			[1] = { UserId = 1 } :: any,
			[2] = { UserId = 2 } :: any,
		}
		local qs = QueueService.new({
			store = store,
			jobId = JOB,
			now = S.now,
			activity = activity,
			send = function(player, state)
				table.insert(sent, { userId = player.UserId, state = state })
			end,
			getPlayer = function(userId)
				return players[userId]
			end,
			teleportToMatch = function(player, serverId, onDone)
				table.insert(teleports, { userId = player.UserId, serverId = serverId, onDone = onDone })
			end,
		})
		return {
			S = S,
			store = store,
			activity = activity,
			sent = sent,
			teleports = teleports,
			qs = qs,
			p1 = players[1],
		}
	end
	local function last(sent)
		return sent[#sent].state
	end

	t.test("등록 → Searching, 대기열 항목", function()
		local c = setup()
		c.qs:join(c.p1)
		t.eq(#c.store:queueOldest(50), 1)
		t.eq(c.store:queueOldest(50)[1].jobId, JOB)
		t.eq(c.activity:get(1), "Queued")
		t.eq(last(c.sent).status, "Searching")
		t.eq(last(c.sent).elapsed, 0)
	end)
	t.test("[RF5] 연타해도 대기열 항목은 하나", function()
		local c = setup()
		c.qs:join(c.p1)
		c.qs:join(c.p1)
		t.eq(#c.store:queueOldest(50), 1)
		t.eq(#c.sent, 1)
	end)
	t.test("[RF5] 방 안에 있으면 랜덤매칭 불가", function()
		local c = setup()
		c.activity:set(1, "InRoom")
		c.qs:join(c.p1)
		t.eq(#c.store:queueOldest(50), 0)
	end)
	t.test("취소하면 Idle", function()
		local c = setup()
		c.qs:join(c.p1)
		c.qs:leave(c.p1)
		t.eq(c.activity:get(1), "Idle")
		t.eq(last(c.sent).status, "Idle")
		t.eq(#c.store:queueOldest(50), 0)
	end)
	t.test("대기 중이 아닌데 취소는 무시", function()
		local c = setup()
		c.qs:leave(c.p1)
		t.eq(#c.sent, 0)
	end)
	t.test("[RF1] 점유된 뒤 취소는 거절(상태 유지)", function()
		local c = setup()
		c.qs:join(c.p1)
		c.store:queueClaim(1, "m")
		c.qs:leave(c.p1)
		t.eq(c.activity:get(1), "Queued")
	end)
	t.test("갱신: 만료 연장과 경과 시간", function()
		local c = setup()
		c.qs:join(c.p1)
		c.S.advance(50)
		c.qs:refresh()
		t.eq(last(c.sent).elapsed, 50)
		c.S.advance(50)
		t.eq(#c.store:queueOldest(50), 1)
	end)
	t.test("우편함 배정 → Found, Teleporting, 이동 요청", function()
		local c = setup()
		c.qs:join(c.p1)
		c.store:inboxPush(JOB, { userId = 1, serverId = "s9", matchId = "m" }, 60)
		c.qs:pollInbox()
		t.eq(c.teleports[1].serverId, "s9")
		t.eq(c.activity:get(1), "Moving")
		t.eq(c.sent[#c.sent - 1].state.status, "Found")
		t.eq(last(c.sent).status, "Teleporting")
	end)
	t.test("이동 실패 → Failed(MoveFailed), Idle", function()
		local c = setup()
		c.qs:join(c.p1)
		c.store:inboxPush(JOB, { userId = 1, serverId = "s9", matchId = "m" }, 60)
		c.qs:pollInbox()
		c.teleports[1].onDone(false)
		t.eq(last(c.sent).status, "Failed")
		t.eq(last(c.sent).reason, "MoveFailed")
		t.eq(c.activity:get(1), "Idle")
	end)
	t.test("서버에 없는 사람의 배정은 버린다", function()
		local c = setup()
		c.store:inboxPush(JOB, { userId = 42, serverId = "s", matchId = "m" }, 60)
		c.qs:pollInbox()
		t.eq(#c.teleports, 0)
	end)
	t.test("나가면 대기열에서 지운다", function()
		local c = setup()
		c.qs:join(c.p1)
		c.qs:playerRemoving(c.p1)
		t.eq(#c.store:queueOldest(50), 0)
		t.eq(c.activity:get(1), "Idle")
	end)
end
