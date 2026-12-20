return function(ctx, t)
	local Matchmaker = require((ctx.Server :: any).Lobby.Matchmaker)
	local MatchRecord = require((ctx.Server :: any).Common.MatchRecord)
	local FakeScheduler = require((ctx.Fakes :: any).FakeScheduler)
	local FakeStore = require((ctx.Fakes :: any).FakeStore)

	local function setup(storeOverride: any?)
		local S = FakeScheduler.new(100)
		local store = storeOverride or FakeStore.new(S.now)
		local n = 0
		local m = 0
		local mm = Matchmaker.new({
			store = store,
			jobId = "jobMM",
			now = S.now,
			newServerId = function()
				n += 1
				return "s" .. n
			end,
			newMatchId = function()
				m += 1
				return "m" .. m
			end,
			pickMap = function()
				return "Map2"
			end,
		})
		return S, store, mm
	end
	local function q(store, id: number, job: string, at: number)
		store:queuePut({ userId = id, jobId = job, joinedAt = at }, 60)
	end

	t.test("두 명 → 경기 하나, 기록과 우편함, 대기열 비움", function()
		local _, store, mm = setup()
		q(store, 1, "jobX", 1)
		q(store, 2, "jobY", 2)
		t.eq(mm:tick(), 1)
		local rec = MatchRecord.validate(store:get("Match", "s1"))
		t.ok(rec, "기록이 유효해야 함")
		t.eq(rec.mode, "Random")
		t.eq(rec.mapId, "Map2")
		t.eq(rec.players.A, 1)
		t.eq(rec.players.B, 2)
		t.eq(rec.serverId, "s1")
		t.eq(rec.createdAt, 100)
		t.eq(store:inboxTake("jobX")[1].serverId, "s1")
		t.eq(store:inboxTake("jobY")[1].userId, 2)
		t.eq(#store:queueOldest(50), 0)
	end)
	t.test("네 명 → 경기 둘", function()
		local _, store, mm = setup()
		for i = 1, 4 do
			q(store, i, "j", i)
		end
		t.eq(mm:tick(), 2)
		t.eq(store:get("Match", "s2").players.A, 3)
	end)
	t.test("담당이 아니면 아무것도 안 한다", function()
		local _, store, mm = setup()
		store:tryLock("matchmaker", "other", 10)
		q(store, 1, "j", 1)
		q(store, 2, "j", 2)
		t.eq(mm:tick(), 0)
		t.eq(#store:queueOldest(50), 2)
	end)
	t.test("[RF3] 다른 경기가 이미 점유한 사람은 건너뛴다", function()
		local _, store, mm = setup()
		q(store, 1, "j", 1)
		q(store, 2, "j", 2)
		q(store, 3, "j", 3)
		store:queueClaim(2, "foreign")
		t.eq(mm:tick(), 1)
		local rec = store:get("Match", "s1")
		t.eq(rec.players.A, 1)
		t.eq(rec.players.B, 3)
	end)
	t.test("[RF3] 둘째 점유 실패 시 첫째를 풀어 주고 기록을 안 만든다", function()
		local S = FakeScheduler.new(100)
		local inner = FakeStore.new(S.now)
		local wrapper = setmetatable({}, { __index = inner })
		function wrapper.queueClaim(_self, userId, matchId)
			if userId == 2 then
				return false -- 그 사이 다른 담당이 가져감
			end
			return inner:queueClaim(userId, matchId)
		end
		local _, store, mm = setup(wrapper)
		q(store, 1, "j", 1)
		q(store, 2, "j", 2)
		t.eq(mm:tick(), 0)
		t.eq(store:get("Match", "s1"), nil)
		t.eq(inner:queueClaim(1, "x"), true, "1은 다시 점유 가능해야 함")
	end)
	t.test("[RF1] 짝짓기 전에 취소한 사람은 매칭되지 않는다", function()
		local _, store, mm = setup()
		q(store, 1, "j", 1)
		q(store, 2, "j", 2)
		store:queueRemoveIfUnclaimed(2)
		t.eq(mm:tick(), 0)
	end)
	t.test("갱신 안 된 항목은 만료되어 매칭되지 않는다", function()
		local S, store, mm = setup()
		q(store, 1, "j", 1)
		q(store, 2, "j", 2)
		S.advance(61)
		t.eq(mm:tick(), 0)
	end)
end
