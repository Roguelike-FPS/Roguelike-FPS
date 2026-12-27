# 인게임 서버 0~2단계 (라운드 · 전투) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 기본총으로 3선승 경기를 끝까지 하고 로비로 돌아가게 한다. 증강(3단계)과 이동 검증(4단계)은 별도 계획.

**Architecture:** `MatchFlow`(도착·종료·로비)가 `RoundFlow`(카운트다운·점수)를 만들고, `CombatService`(체력·탄약)가 `ProjectileSim`(탄환)을 쓴다. 모든 모듈은 시계·전송·Roblox 호출을 주입받고, 실제 연결은 `init.server.luau`에서만 한다.

**Tech Stack:** Luau `--!strict`, Rojo 7.7.1, StyLua 2.6.0, selene 0.33.0, Studio 테스트 러너, `StudioTestService`(2인 자동 테스트)

**Spec:** `src/server/docs/specs/2026-12-28-match-rounds-combat-augments-design.md`

## Global Constraints

- `src/client`, `src/shared`, 공용 설정 파일은 고치지 않는다. 바뀌는 파일은 모두 `src/server/` 안.
- 스펙 3절의 규칙 1~10을 지킨다.
- 값: 3선승, 카운트다운 3초, RoundEnd 2초, MatchEnd 5초(`RESULT_SCREEN_TIME`), 미도착 30초, 로딩 중 최대 90초.
- `BasicGun`: 데미지 25, 간격 0.3, 탄창 8, 장전 1.5, 탄속 280, 반경 0.4, 개수 1, 속성 None. 사거리 300, 간격 허용 0.03. 기본 능력치 100/100/16/50.
- 테스트 안에서 양보 금지. 커밋 메시지에는 내용만 적는다.
- 게이트: `stylua --check src/server`, `selene src/server`, 두 프로젝트 `rojo build`, Studio 테스트 `0 failed`.

## Review Focus

1. 3번째 승리를 얻은 사람이 RoundEnd 2초 사이에 나감 → 그래도 그 사람의 승리 (Task 2)
2. 같은 프레임에 두 탄환이 서로를 죽임 → 1점만 (Task 2, 3)
3. NaN·무한대·문자열·nil 발사 요청 → 무시, 오류 없음 (Task 3)
4. 벽에 붙어서 쏘기, 상대와 겹친 채 쏘기 → 벽은 못 뚫고 상대는 맞음 (Task 4)
5. 장전 도중 라운드가 끝남 → 다음 라운드 탄약에 이전 장전이 끼어들지 않음 (Task 3)

---

### Task 1: RoundFlow

**Files:** Create `Match/MatchConfig.luau`, `Match/RoundFlow.luau`; Test `Tests/Match/RoundFlow.spec.luau`

**Interfaces — Produces:**
```luau
RoundFlow.new({
	players: { A: number, B: number },
	delay: (number, () -> ()) -> (),
	send: (phase: Types.MatchPhase, round: Types.RoundState) -> (),
	prepare: (onReady: () -> ()) -> (), -- 두 명 스폰·체력·탄약
	openCombat: () -> (), closeCombat: () -> (),
	onWon: (winnerUserId: number) -> (),
})
:start()  :died(userId)  :stop()  :state(): Types.RoundState  :decided(): number?
```

- [x] 실패하는 테스트: 1라운드 Countdown 3→2→1 후 Fighting이고 그때 openCombat / 준비가 늦으면 Fighting도 늦음 / 사망 → RoundEnd, 상대 1점, winner·loser, closeCombat / 이어진 사망은 점수 변화 없음 / 2초 뒤 번호 2의 Countdown, 점수 유지, winner 없음 / Countdown 중 사망 = 라운드 패배 / 3:0과 3:2에서 onWon 한 번, 새 라운드 없음 / stop 뒤 아무것도 보내지 않음 / 참가자 아닌 ID 무시
- [x] 실패 확인 → 구현 → 통과 확인 → 커밋

### Task 2: MatchFlow에 라운드 연결

**Files:** Modify `Match/MatchFlow.luau`, `Tests/Match/MatchFlow.spec.luau`

**Interfaces — Consumes:** Task 1. **Produces:** `Deps.spawn`을 없애고 다음을 추가한다.
```luau
prepare: (players: { A: Player?, B: Player? }, onReady: () -> ()) -> ()
openCombat: () -> (), closeCombat: () -> ()
flow:playerJoined(player)  -- 접속(로딩 중일 수 있음)
flow:playerAdded(player)   -- 로딩 완료 = 도착
flow:died(userId)
```

- [x] 실패하는 테스트: 두 명 도착 → Countdown 1 → Fighting / MatchEnd에 마지막 번호와 실제 점수 / 3승 → RoundsWon, 5초 뒤 로비 / Countdown·RoundEnd 중 이탈·항복 = 상대 승리 / 3승 확정 후 승자가 나가도 승자 유지 / 접속했지만 로딩 중이면 30초에 취소하지 않고 90초에 취소 / Studio 2인 = A/B로 실제 라운드, 끝나면 새 경기 ID / Studio 1인 사망 → 번호를 올려 다시 Fighting
- [x] 실패 확인 → 구현 → 기존 테스트 포함 통과 → 커밋

### Task 3: CombatService와 ProjectileSim

**Files:** Create `Match/PlayerLoadout.luau`, `Match/ProjectileSim.luau`, `Match/CombatService.luau`; Test 같은 이름의 `.spec.luau`

**Interfaces — Produces:**
```luau
PlayerLoadout.base(): { stats: Types.PlayerStats, weapon: Types.Weapon } -- 매번 새 복사본
ProjectileSim.new({
	cast: (shooterId: number, from: Vector3, delta: Vector3, radius: number) -> { position: Vector3, targetId: number? }?,
	range: number,
	onEnd: (Types.Projectile, position: Vector3, targetId: number?) -> (),
})  :launch(projectile, body: Vector3)  :step(dt)  :clear()
CombatService.new({ now, delay, cast, muzzle: (userId, direction) -> (Vector3?, Vector3?),
	setHealth: (userId, health, maxHealth) -> (), sendPlayer, sendWeapon: (userId, state) -> (),
	sendShot, sendImpact, sendHit: (userId, result) -> (), onDeath: (userId) -> () })
:prepare(userId, team, loadout)  :open()  :close()  :fire(userId, payload: any)  :reload(userId)
:kill(userId)  :remove(userId)  :step(dt)
```

- [x] 실패하는 테스트(Sim): 탄속 × 시간만큼 이동 / 벽에서 끝 / 300에서 끝 / 총구 앞 벽이면 즉시 끝 / clear하면 모두 종료 통지 / onEnd 안에서 clear해도 안전
- [x] 실패하는 테스트(Combat): prepare가 PlayerState·WeaponState 전송 / 닫혀 있으면 발사 무시 / 간격 0.3, 0.27 허용, 0.2 거절 / 탄약 0 → 자동 장전 1.5초 / 장전 중 발사 거절 / 가득 찬 장전 무시 / 잘못된 방향 값 무시 / 4발 명중 → 체력 0, onDeath 한 번 / 히트마커는 발사자에게만 / 라운드 종료 후 이전 장전 무효
- [x] 실패 확인 → 구현 → 통과 → 커밋

### Task 4: WorldCaster

**Files:** Create `Match/WorldCaster.luau`; Test `Tests/Match/WorldCaster.spec.luau` (`WorldModel`에 실제 파트 배치)

**Interfaces — Produces:** `WorldCaster.new(world: WorldRoot, characters: () -> { [number]: Model })` → `cast` (Task 3의 형식)

벽은 중심선 `Raycast`(`RespectCanCollide`), 상대는 `Spherecast` + 겹침 검사. 상대에 닿은 지점까지 벽이 가로막으면 맞지 않은 것으로 한다.

- [x] 실패하는 테스트: 상대 명중 / 벽 뒤 상대는 벽에 맞음 / 얇은 벽 너머로 반경만 닿는 상대는 안 맞음 / 이미 겹친 상대 명중 / 본인·장신구·충돌 꺼진 파트 무시
- [x] 실패 확인 → 구현 → 통과 → 커밋

### Task 5: 실제 연결

**Files:** Create `Match/Characters.luau`; Modify `Match/init.server.luau`, `Match/DevCommands.luau`

- [x] `Characters`: `LoadCharacterAsync` 후 위치 이동, `Health` 스크립트 제거, `Died` 연결, 총구 위치 계산, 체력 반영
- [x] `init`: 새 이벤트 연결, `Presence` 대기, 매 프레임 `step`
- [x] `DevCommands`: 상태 줄 제거, `/라운드승` 추가
- [x] 게이트 통과 → 커밋

### Task 6: Studio 2인 자동 검증

로컬 테스트 장소에서만, 실제 `src/client`를 `UseMock=false`로 실행한다. 저장소에는 넣지 않는다.

- [x] 서버와 클라이언트가 계산한 총구 위치 차이를 잰다. 0.4스터드를 넘으면 계산을 바꾼다. → 연타할 때 약 1.8이라 `ArmPose`를 추가했다. 이후 연타 0.3~0.5, 첫 발은 대부분 0.1 이하.
- [x] 양쪽 조작 가능, 명중 데미지, 벽 차단, 장전 중 발사 거절을 확인
- [x] 3:0과 3:2가 MatchEnd에서 멈추고 두 화면의 점수 문구가 같은지, 진 사람이 다음 라운드에 다시 조작되는지 확인
- [x] 전투 중 한 명 이탈 → 남은 쪽 승리
