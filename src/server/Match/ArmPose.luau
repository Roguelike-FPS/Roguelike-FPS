--!strict
-- 발사 직후 클라이언트 화면의 손 위치 추정.
-- 클라이언트(AimController)는 ShotFired를 받으면 잠깐 팔을 들고, 그 손을 기준으로 다음 조준 방향을 계산한다.
-- 이 자세는 서버에 복제되지 않아서, 내린 손에서 쏘면 연사할 때 약 1.8스터드 빗나간다.
-- 아래 숫자는 AimController의 자세와 같아야 한다.
local ARM_REACH = 1.2
local ARM_DROP = 0.22
-- FIRE_POSE_DURATION 0.12 + FIRE_POSE_RECOVERY 0.16에 자세가 실제로 풀리는 몇 프레임을 더했다.
local RAISED_TIME = 0.34

export type Shot = { at: number, direction: Vector3 }

local ArmPose = {}

-- shots는 오래된 것부터. roundTrip은 왕복 지연(초).
function ArmPose.grip(
	rest: Vector3,
	shoulder: Vector3,
	up: Vector3,
	shots: { Shot },
	now: number,
	roundTrip: number
): Vector3
	for i = #shots, 1, -1 do
		-- 클라이언트가 그 발사를 본 뒤 이번 방향을 계산하기까지 걸린 시간. 음수면 아직 못 본 발사다.
		local elapsed = now - shots[i].at - roundTrip
		if elapsed >= 0 then
			return if elapsed < RAISED_TIME then shoulder + shots[i].direction * ARM_REACH - up * ARM_DROP else rest
		end
	end
	return rest
end

return ArmPose
