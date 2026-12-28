return function(ctx, t)
	local ArmPose = require((ctx.Server :: any).Match.ArmPose)
	local REST = Vector3.new(1, 2, 0)
	local SHOULDER = Vector3.new(1, 4, 0)
	local UP = Vector3.yAxis
	local FORWARD = Vector3.new(0, 0, -1)
	local RAISED = SHOULDER + FORWARD * 1.2 - UP * 0.22

	local function grip(shots: any, now: number, roundTrip: number): Vector3
		return ArmPose.grip(REST, SHOULDER, UP, shots, now, roundTrip)
	end

	t.test("쏜 적이 없으면 내린 손", function()
		t.eq(grip({}, 10, 0), REST)
	end)
	t.test("방금 쐈으면 어깨에서 쏜 방향으로 뻗은 손", function()
		t.eq((grip({ { at = 10, direction = FORWARD } }, 10.3, 0.1) - RAISED).Magnitude < 1e-4, true)
	end)
	t.test("팔은 서서히 내려온다: 중간 시각에는 든 손과 내린 손의 가운데", function()
		local middle = grip({ { at = 10, direction = FORWARD } }, 10.39, 0.1)
		t.ok((middle - REST:Lerp(RAISED, 0.5)).Magnitude < 1e-3, tostring(middle))
	end)
	t.test("팔을 내릴 시간이 지났으면 내린 손", function()
		t.eq(grip({ { at = 10, direction = FORWARD } }, 10.5, 0.1), REST)
	end)
	t.test("클라이언트가 아직 받지 못한 발사는 자세에 반영하지 않는다", function()
		t.eq(grip({ { at = 10, direction = FORWARD } }, 10.3, 0.4), REST)
	end)
	t.test("지연이 크면 그 전 발사의 자세를 쓴다", function()
		local shots = { { at = 9.7, direction = FORWARD }, { at = 10, direction = Vector3.xAxis } }
		t.eq((grip(shots, 10.3, 0.4) - RAISED).Magnitude < 1e-4, true)
	end)
end
