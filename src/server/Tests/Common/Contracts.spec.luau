return function(ctx, t)
	local Net = require((ctx.Shared :: any).Net)
	local FlowConfig = require((ctx.Server :: any).Common.FlowConfig)
	local Remotes = require((ctx.Server :: any).Common.Remotes)

	t.test("새 이벤트 이름이 있다", function()
		local set = {}
		for _, n in Net do
			set[n] = true
		end
		for _, n in { "QueueState", "RoomNotice", "SelectRoomMap", "StartRoom", "Surrender" } do
			t.ok(set[n], n)
		end
	end)

	t.test("기존 이벤트 이름이 그대로 있다", function()
		local set = {}
		for _, n in Net do
			set[n] = true
		end
		for _, n in
			{ "FireShot", "JoinQueue", "LeaveQueue", "CreateRoom", "JoinRoom", "LeaveRoom", "RoomState", "MatchState" }
		do
			t.ok(set[n], n)
		end
	end)

	t.test("이벤트 이름 중복 없음", function()
		local seen = {}
		for _, n in Net do
			t.ok(not seen[n], "중복: " .. n)
			seen[n] = true
		end
	end)

	t.test("FlowConfig 값이 스펙과 같다", function()
		t.eq(FlowConfig.ARRIVAL_TIMEOUT, 30)
		t.eq(FlowConfig.QUEUE_ENTRY_TTL, 60)
		t.eq(FlowConfig.LEADER_LOCK_TTL, 10)
		t.eq(FlowConfig.HOST_WAIT, 120)
		t.eq(FlowConfig.MATCHMAKER_INTERVAL, 1.5)
		t.eq(FlowConfig.ROOM_CODE_ALPHABET, "ABCDEFGHJKMNPQRSTUVWXYZ23456789")
		t.ok(table.isfrozen(FlowConfig), "얼린 테이블")
	end)

	t.test("Remotes는 알 수 없는 이름을 거절한다", function()
		t.ok(not pcall(Remotes.get, "Nope"), "error여야 함")
	end)
end
