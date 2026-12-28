--!strict
-- 경기 장소의 규칙 값. 설계서 2026-12-28 4·5절.
return table.freeze({
	WINS_REQUIRED = 3,
	COUNTDOWN_SECONDS = 3,
	ROUND_END_TIME = 2,
	-- 증강 선택 제한 시간과 후보 수. 설계서 6절.
	AUGMENT_SECONDS = 15,
	AUGMENT_CHOICES = 3,
	-- 접속했지만 기기가 아직 로딩 중인 사람을 기다리는 최대 시간(서버 시작 기준)
	LOADING_TIMEOUT = 90,
	PROJECTILE_RANGE = 300,
	FIRE_TOLERANCE = 0.03,
})
