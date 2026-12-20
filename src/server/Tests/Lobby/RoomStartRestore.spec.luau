return function(ctx, t)
	local RoomService = require((ctx.Server :: any).Lobby.RoomService)
	local LobbyActivity = require((ctx.Server :: any).Lobby.LobbyActivity)
	local MatchRecord = require((ctx.Server :: any).Common.MatchRecord)
	local FakeScheduler = require((ctx.Fakes :: any).FakeScheduler)
	local FakeStore = require((ctx.Fakes :: any).FakeStore)
	local JOB = "jobL"
	local RESTORE = { code = "ABCDEF", hostId = 1, guestId = 2, mapId = "Map3" }

	local function setup()
		local S = FakeScheduler.new(1000)
		local store = FakeStore.new(S.now)
		local activity = LobbyActivity.newTracker()
		local c: any =
			{ S = S, store = store, activity = activity, rooms = {}, notices = {}, serverMoves = {}, matchMoves = {} }
		c.players = { [1] = { UserId = 1 } :: any, [2] = { UserId = 2 } :: any }
		c.host, c.guest = c.players[1], c.players[2]
		local n = 0
		c.rs = RoomService.new({
			store = store,
			jobId = JOB,
			now = S.now,
			rng = Random.new(7),
			activity = activity,
			getPlayer = function(id)
				return c.players[id]
			end,
			sendRoom = function(player, room)
				table.insert(c.rooms, { userId = player.UserId, room = room })
			end,
			sendNotice = function(player, notice)
				table.insert(c.notices, { userId = player.UserId, notice = notice })
			end,
			teleportToServer = function(player, jobId, onDone)
				table.insert(c.serverMoves, { userId = player.UserId, jobId = jobId, onDone = onDone })
			end,
			teleportToMatch = function(player, serverId, onDone)
				table.insert(c.matchMoves, { userId = player.UserId, serverId = serverId, onDone = onDone })
			end,
			newServerId = function()
				n += 1
				return "s" .. n
			end,
			newMatchId = function()
				return "m" .. n
			end,
			delay = S.delay,
		})
		return c
	end
	-- 방장+손님이 들어 있고 맵이 Map2인 방
	local function fullRoom()
		local c = setup()
		c.rs:create(c.host)
		c.code = c.rs:roomOf(1).id
		c.rs:joinByCode(c.guest, c.code)
		c.rs:selectMap(c.host, "Map2")
		return c
	end
	local function moveOf(c, userId)
		for _, m in c.matchMoves do
			if m.userId == userId then
				return m
			end
		end
		return nil
	end
	local function lastNotice(c)
		return c.notices[#c.notices].notice
	end

	t.test("시작 → 등록부 삭제, Custom 기록, 두 사람 이동", function()
		local c = fullRoom()
		c.rs:start(c.host)
		local rec = MatchRecord.validate(c.store:get("Match", "s1"))
		t.ok(rec, "유효한 기록")
		t.eq(rec.mode, "Custom")
		t.eq(rec.players.A, 1)
		t.eq(rec.players.B, 2)
		t.eq(rec.roomCode, c.code)
		t.eq(rec.mapId, "Map2")
		t.eq(c.store:get("Room", c.code), nil)
		t.eq(#c.matchMoves, 2)
		t.eq(c.matchMoves[1].serverId, "s1")
		t.eq(c.rs:roomOf(1).status, "Starting")
		t.eq(c.activity:get(1), "Moving")
		t.eq(c.activity:get(2), "Moving")
	end)
	t.test("2명이 아니면 시작 안 됨", function()
		local c = setup()
		c.rs:create(c.host)
		c.rs:start(c.host)
		t.eq(#c.matchMoves, 0)
	end)
	t.test("손님은 시작 못 함, 두 번 눌러도 한 번", function()
		local c = fullRoom()
		c.rs:start(c.guest)
		t.eq(#c.matchMoves, 0)
		c.rs:start(c.host)
		c.rs:start(c.host)
		t.eq(#c.matchMoves, 2)
	end)
	t.test("이동 중 손님이 서버를 떠나도 방은 닫히지 않는다", function()
		local c = fullRoom()
		local before = #c.notices
		c.rs:start(c.host)
		c.players[2] = nil
		c.rs:playerRemoving(c.guest)
		t.eq(#c.notices, before)
		t.ok(c.rs:roomOf(1), "방 유지")
	end)
	t.test("방장 이동 실패 → 방 다시 열고 등록부 복구", function()
		local c = fullRoom()
		c.rs:start(c.host)
		moveOf(c, 1).onDone(false)
		t.eq(c.rs:roomOf(1).status, "Open")
		t.eq(c.store:get("Room", c.code).jobId, JOB)
		t.eq(c.activity:get(1), "InRoom")
	end)
	t.test("방장 실패 + 손님은 떠남 → 방에서 손님을 뺀다", function()
		local c = fullRoom()
		c.rs:start(c.host)
		moveOf(c, 2).onDone(true)
		c.players[2] = nil
		c.rs:playerRemoving(c.guest)
		moveOf(c, 1).onDone(false)
		t.eq(#c.rs:roomOf(1).players, 1)
	end)
	t.test("둘 다 실패 → 두 사람 다 다시 열린 방에", function()
		local c = fullRoom()
		c.rs:start(c.host)
		moveOf(c, 2).onDone(false)
		moveOf(c, 1).onDone(false)
		t.eq(#c.rs:roomOf(1).players, 2)
		t.eq(c.activity:get(2), "InRoom")
	end)
	t.test("방장 성공 + 손님 실패 → 손님 Idle과 알림, 방 정리", function()
		local c = fullRoom()
		c.rs:start(c.host)
		moveOf(c, 1).onDone(true)
		c.players[1] = nil
		c.rs:playerRemoving(c.host)
		moveOf(c, 2).onDone(false)
		t.eq(c.activity:get(2), "Idle")
		t.eq(lastNotice(c).reason, "MoveFailed")
		t.eq(c.rs:roomOf(2), nil)
	end)
	t.test("둘 다 성공 → 이 서버의 방 제거", function()
		local c = fullRoom()
		c.rs:start(c.host)
		moveOf(c, 1).onDone(true)
		moveOf(c, 2).onDone(true)
		t.eq(c.rs:roomOf(1), nil)
		t.eq(c.rs:roomOf(2), nil)
	end)
	t.test("복원: 방장이 도착하면 같은 코드로 다시 연다", function()
		local c = setup()
		c.store:put("Restore", "1", RESTORE, 120)
		c.rs:playerAdded(c.host, nil)
		t.eq(c.rs:roomOf(1).id, "ABCDEF")
		t.eq(c.rs:roomOf(1).mapId, "Map3")
		t.eq(c.store:get("Room", "ABCDEF").jobId, JOB)
		t.eq(c.activity:get(1), "InRoom")
		t.eq(c.store:get("Restore", "1"), nil)
	end)
	t.test("복원: 방이 다른 서버에 있으면 손님을 그리로", function()
		local c = setup()
		c.store:put("Room", "ABCDEF", { hostId = 1, jobId = "jobH" }, 120)
		c.store:put("Restore", "2", RESTORE, 120)
		c.rs:playerAdded(c.guest, nil)
		t.eq(c.serverMoves[1].jobId, "jobH")
		t.eq(c.store:get("PendingJoin", "2").code, "ABCDEF")
	end)
	t.test("복원: 손님이 먼저 와 있는 서버에 방장이 오면 바로 넣는다", function()
		local c = setup()
		c.store:put("Restore", "2", RESTORE, 120)
		c.store:put("Restore", "1", RESTORE, 120)
		c.rs:playerAdded(c.guest, nil)
		c.rs:playerAdded(c.host, nil)
		t.eq(#c.rs:roomOf(1).players, 2)
		t.eq(c.activity:get(2), "InRoom")
	end)
	t.test("[RF4] 손님이 먼저 오고 방장이 안 오면 120초 뒤 HostTimeout", function()
		local c = setup()
		c.store:put("Restore", "2", RESTORE, 120)
		c.rs:playerAdded(c.guest, nil)
		t.eq(c.notices[1].notice.kind, "WaitingForHost")
		c.S.advance(119)
		t.eq(#c.notices, 1)
		c.S.advance(2)
		t.eq(lastNotice(c).kind, "Closed")
		t.eq(lastNotice(c).reason, "HostTimeout")
		t.eq(c.activity:get(2), "Idle")
	end)
	t.test("[RF4] 손님이 기다리는 중 방장이 다른 서버에서 다시 열면 그리로", function()
		local c = setup()
		c.store:put("Restore", "2", RESTORE, 120)
		c.rs:playerAdded(c.guest, nil)
		c.store:put("Room", "ABCDEF", { hostId = 1, jobId = "jobH" }, 120)
		c.S.advance(5)
		t.eq(c.serverMoves[1].jobId, "jobH")
		c.S.advance(200)
		t.eq(#c.notices, 1)
	end)
	t.test("기다리는 중 손님이 나가면 확인을 멈춘다", function()
		local c = setup()
		c.store:put("Restore", "2", RESTORE, 120)
		c.rs:playerAdded(c.guest, nil)
		c.players[2] = nil
		c.rs:playerRemoving(c.guest)
		c.S.advance(200)
		t.eq(#c.notices, 1)
	end)
	t.test("방에 이미 이름이 남아 있는 손님도 다시 들어간다", function()
		local c = fullRoom()
		c.rs:start(c.host)
		moveOf(c, 2).onDone(true)
		c.rs:playerRemoving(c.guest) -- 손님은 경기 서버로, 이름은 Starting 방에 남음
		moveOf(c, 1).onDone(false) -- 방장 실패: 방 다시 열림(손님 정리)
		c.rs:joinByCode(c.guest, c.code)
		t.eq(#c.rs:roomOf(1).players, 2)
		t.eq(c.activity:get(2), "InRoom")
	end)
end
