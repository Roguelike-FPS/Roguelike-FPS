return function(ctx, t)
	local RoomService = require((ctx.Server :: any).Lobby.RoomService)
	local LobbyActivity = require((ctx.Server :: any).Lobby.LobbyActivity)
	local RoomCode = require((ctx.Server :: any).Common.RoomCode)
	local FakeScheduler = require((ctx.Fakes :: any).FakeScheduler)
	local FakeStore = require((ctx.Fakes :: any).FakeStore)
	local JOB = "jobL"
	local SEED = 42

	local function setup()
		local S = FakeScheduler.new(1000)
		local store = FakeStore.new(S.now)
		local activity = LobbyActivity.newTracker()
		local c: any =
			{ S = S, store = store, activity = activity, rooms = {}, notices = {}, serverMoves = {}, matchMoves = {} }
		c.players = { [1] = { UserId = 1 } :: any, [2] = { UserId = 2 } :: any, [3] = { UserId = 3 } :: any }
		c.host, c.guest, c.third = c.players[1], c.players[2], c.players[3]
		local n = 0
		c.rs = RoomService.new({
			store = store,
			jobId = JOB,
			now = S.now,
			rng = Random.new(SEED),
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
	local function lastNotice(c)
		return c.notices[#c.notices].notice
	end
	local function lastRoomFor(c, userId)
		for i = #c.rooms, 1, -1 do
			if c.rooms[i].userId == userId then
				return c.rooms[i].room
			end
		end
		return "none"
	end

	t.test("방 만들기 → 등록부, 방 상태, InRoom", function()
		local c = setup()
		c.rs:create(c.host)
		local room = c.rs:roomOf(1)
		t.ok(room, "방이 있어야 함")
		t.eq(#room.id, 6)
		t.eq(room.mapId, "Map1")
		t.eq(c.store:get("Room", room.id).jobId, JOB)
		t.eq(c.store:get("Room", room.id).hostId, 1)
		t.eq(c.activity:get(1), "InRoom")
		t.eq(lastRoomFor(c, 1).id, room.id)
	end)
	t.test("코드가 이미 쓰이면 다시 뽑는다", function()
		local c = setup()
		local firstCode = RoomCode.generate(Random.new(SEED))
		c.store:putIfAbsent("Room", firstCode, { hostId = 9, jobId = "other" }, 120)
		c.rs:create(c.host)
		t.ok(c.rs:roomOf(1).id ~= firstCode, "다른 코드여야 함")
	end)
	t.test("대기 중이면 방을 못 만든다", function()
		local c = setup()
		c.activity:set(1, "Queued")
		c.rs:create(c.host)
		t.eq(c.rs:roomOf(1), nil)
	end)
	t.test("같은 서버 입장 → 두 사람 모두 방 상태 받음", function()
		local c = setup()
		c.rs:create(c.host)
		c.rs:joinByCode(c.guest, string.lower(c.rs:roomOf(1).id))
		t.eq(#c.rs:roomOf(1).players, 2)
		t.eq(c.activity:get(2), "InRoom")
		t.eq(#lastRoomFor(c, 1).players, 2)
		t.eq(lastRoomFor(c, 2).id, c.rs:roomOf(1).id)
	end)
	t.test("[RF5] 형식이 틀린 코드 → NotFound", function()
		local c = setup()
		c.rs:joinByCode(c.guest, "0OO")
		t.eq(c.notices[1].notice.kind, "JoinFailed")
		t.eq(c.notices[1].notice.reason, "NotFound")
		c.rs:joinByCode(c.guest, 12345)
		t.eq(c.notices[2].notice.reason, "NotFound")
	end)
	t.test("없는 코드 → NotFound", function()
		local c = setup()
		c.rs:joinByCode(c.guest, "ZZZZZZ")
		t.eq(lastNotice(c).reason, "NotFound")
		t.eq(c.activity:get(2), "Idle")
	end)
	t.test("가득 찬 방 → Full", function()
		local c = setup()
		c.rs:create(c.host)
		local code = c.rs:roomOf(1).id
		c.rs:joinByCode(c.guest, code)
		c.rs:joinByCode(c.third, code)
		t.eq(lastNotice(c).reason, "Full")
		t.eq(c.activity:get(3), "Idle")
	end)
	t.test("다른 서버의 방 → PendingJoin 기록 후 그 서버로 이동", function()
		local c = setup()
		c.store:put("Room", "ABCDEF", { hostId = 9, jobId = "jobOther" }, 120)
		c.rs:joinByCode(c.guest, "abcdef")
		t.eq(c.store:get("PendingJoin", "2").code, "ABCDEF")
		t.eq(c.serverMoves[1].jobId, "jobOther")
		t.eq(c.activity:get(2), "Moving")
	end)
	t.test("이동 실패 → MoveFailed, Idle, PendingJoin 삭제", function()
		local c = setup()
		c.store:put("Room", "ABCDEF", { hostId = 9, jobId = "jobOther" }, 120)
		c.rs:joinByCode(c.guest, "ABCDEF")
		c.serverMoves[1].onDone(false)
		t.eq(lastNotice(c).reason, "MoveFailed")
		t.eq(c.store:get("PendingJoin", "2"), nil)
		t.eq(c.activity:get(2), "Idle")
	end)
	t.test("도착: PendingJoin이 이 서버를 가리키면 자동 입장", function()
		local c = setup()
		c.rs:create(c.host)
		local code = c.rs:roomOf(1).id
		c.store:put("PendingJoin", "2", { code = code, jobId = JOB }, 60)
		c.rs:playerAdded(c.guest, nil)
		t.eq(#c.rs:roomOf(1).players, 2)
		t.eq(c.store:get("PendingJoin", "2"), nil)
	end)
	t.test("초대 LaunchData의 코드로 입장", function()
		local c = setup()
		c.rs:create(c.host)
		c.rs:playerAdded(c.guest, { LaunchData = c.rs:roomOf(1).id })
		t.eq(#c.rs:roomOf(1).players, 2)
	end)
	t.test("손님은 맵을 못 바꾸고 방장은 바꾼다, 모르는 맵은 무시", function()
		local c = setup()
		c.rs:create(c.host)
		c.rs:joinByCode(c.guest, c.rs:roomOf(1).id)
		c.rs:selectMap(c.guest, "Map2")
		t.eq(c.rs:roomOf(1).mapId, "Map1")
		c.rs:selectMap(c.host, "Map2")
		t.eq(c.rs:roomOf(1).mapId, "Map2")
		t.eq(lastRoomFor(c, 2).mapId, "Map2")
		c.rs:selectMap(c.host, "Nope")
		c.rs:selectMap(c.host, 7)
		t.eq(c.rs:roomOf(1).mapId, "Map2")
	end)
	t.test("손님이 나가면 방장에게 1명 방 상태", function()
		local c = setup()
		c.rs:create(c.host)
		c.rs:joinByCode(c.guest, c.rs:roomOf(1).id)
		c.rs:leave(c.guest)
		t.eq(#lastRoomFor(c, 1).players, 1)
		t.eq(lastRoomFor(c, 2), nil)
		t.eq(c.activity:get(2), "Idle")
	end)
	t.test("방장이 나가면 손님에게 Closed/HostLeft, 등록부 삭제", function()
		local c = setup()
		c.rs:create(c.host)
		local code = c.rs:roomOf(1).id
		c.rs:joinByCode(c.guest, code)
		c.rs:leave(c.host)
		t.eq(lastNotice(c).kind, "Closed")
		t.eq(lastNotice(c).reason, "HostLeft")
		t.eq(c.notices[#c.notices].userId, 2)
		t.eq(c.store:get("Room", code), nil)
		t.eq(c.activity:get(2), "Idle")
		t.eq(c.activity:get(1), "Idle")
		t.eq(c.rs:roomOf(2), nil)
	end)
	t.test("방장이 게임을 나가도 같은 처리", function()
		local c = setup()
		c.rs:create(c.host)
		c.rs:joinByCode(c.guest, c.rs:roomOf(1).id)
		c.rs:playerRemoving(c.host)
		t.eq(lastNotice(c).reason, "HostLeft")
	end)
	t.test("등록부 갱신은 열린 방만", function()
		local c = setup()
		c.rs:create(c.host)
		local code = c.rs:roomOf(1).id
		c.S.advance(100)
		c.rs:refreshRegistry()
		c.S.advance(100)
		t.eq(c.store:get("Room", code).jobId, JOB)
	end)
end
