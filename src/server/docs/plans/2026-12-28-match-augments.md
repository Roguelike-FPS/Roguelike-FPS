# 인게임 서버 3단계 (패자 증강) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 라운드에서 진 사람만 증강 3개 중 1개를 고르고, 고른 능력치로 다음 라운드를 시작한다. 이것으로 1차 목표(로비 → 매칭 → 전투 → 패자 증강 → 3선승 → 로비 복귀)가 한 바퀴 이어진다.

**Architecture:** `RoundFlow`에 증강 선택 단계를 넣고, 추첨·검증·보유 목록은 새 `AugmentService`가 맡는다. 능력치는 `PlayerLoadout`이 `기본값 + 보유 증강`으로 매 라운드 처음부터 계산한다. 실제 연결은 `init.server.luau`에서만 한다.

**Tech Stack:** Luau `--!strict`, Rojo 7.7.1, StyLua 2.6.0, selene 0.33.0, Studio 테스트 러너, `StudioTestService`(2인 자동 테스트)

**Spec:** `src/server/docs/specs/2026-12-28-match-rounds-combat-augments-design.md` 3·4·6절 / 요구 목록: 희재가 준 "서버 개발 작업 목록"

## Global Constraints

- `src/client`, `src/shared`, 공용 설정 파일은 고치지 않는다. 바뀌는 파일은 모두 `src/server/` 안.
- 스펙 3절의 규칙 1~10을 지킨다. 특히 규칙 5: `AugmentSelection` 상태를 먼저, `AugmentOffer`를 나중에.
- 값: 후보 3개, 선택 제한 15초, 최대 레벨 3, `choices.level`은 **선택 후** 레벨.
- 레벨당: `Health` 최대 체력 +20, `MoveSpeed` +2, `JumpPower` +10, `FireRate` 연사속도 +25%, `ReloadSpeed` 장전속도 +25%. 연사·장전은 `기본 시간 / (1 + 0.25 × 레벨)`.
- 테스트 안에서 양보 금지. 커밋 메시지에는 내용만 적는다. 브랜치 `feat/match-augments`, push·PR 전에 사용자 확인.
- 게이트: `stylua --check src/server`, `selene src/server`, 두 프로젝트 `rojo build`, Studio 테스트 `0 failed`.
- Studio 확인은 `local-test/`의 두 장소만 쓴다. 새 장소 파일을 만들지 않는다.

## Review Focus

1. 15초가 지나 자동 선택된 직후 늦은 선택 요청이 도착 → 무시, 증강은 하나만 (Task 2)
2. 승자·제3자·이전 `offerId`·후보에 없는 ID·nil이나 숫자 요청 → 무시, 오류 없음 (Task 2)
3. 선택 중 한 명이 나가거나 항복 → 바로 상대 승리, 남은 15초 타이머가 새 라운드를 열지 않음 (Task 3)
4. 선택 중 승자가 떨어지거나 캐릭터를 재설정 → 점수 변화 없음, 다음 라운드에 정상 스폰 (Task 3)
5. 연사 증강으로 간격이 짧아져도 탄환이 조준점에 맞음(`ArmPose`는 0.3초 간격으로만 측정했음) (Task 5)

---

### Task 1: 증강 표와 능력치 계산

**Files:** Create `Match/AugmentCatalog.luau`; Modify `Match/PlayerLoadout.luau`, `Match/CombatService.luau`; Test `Tests/Match/PlayerLoadout.spec.luau`, `Tests/Match/CombatService.spec.luau`

**Interfaces — Produces:**
```luau
AugmentCatalog.all(): { Types.Augment }          -- 5종, 모두 weight 1, maxLevel 3, rarity "Common"
AugmentCatalog.get(id: string): Types.Augment?
-- effects의 stat 이름: maxHealth, moveSpeed, jumpPower, fireRate, reloadSpeed

type Loadout = { stats: Types.PlayerStats, weapon: Types.Weapon, augments: { Types.OwnedAugment } }
PlayerLoadout.compute(owned: { Types.OwnedAugment }): Loadout   -- 매번 새 복사본, 모르는 ID는 무시
PlayerLoadout.base(): Loadout                                   -- compute({})
```
`CombatService:prepare`의 모양은 그대로다. `PlayerState.augments`에 빈 표 대신 `loadout.augments`를 보낸다.

- [x] 실패하는 테스트(Loadout): 증강 없음 = 100/100/16/50, 간격 0.3, 장전 1.5 / Health 2 → 체력과 최대 체력 140 / MoveSpeed 1 → 18 / JumpPower 1 → 60 / FireRate 2 → 0.2 / ReloadSpeed 2 → 1.0 (소수 비교는 오차 1e-6 허용) / 두 종류를 함께 적용 / 같은 목록으로 두 번 계산해도 같은 값 / 결과를 고쳐도 다음 계산에 영향 없음
- [x] 실패하는 테스트(Combat): Health 1로 준비하면 PlayerState 체력 120, `augments`에 `Health` 레벨 1 / FireRate 2이면 0.2초 뒤 발사 승인 / ReloadSpeed 2이면 1.0초에 장전 완료
- [x] 실패 확인 → 구현 → 기존 테스트 포함 통과 → 커밋

### Task 2: AugmentService

**Files:** Create `Match/AugmentService.luau`; Modify `Match/MatchConfig.luau` (`AUGMENT_SECONDS = 15`, `AUGMENT_CHOICES = 3`); Test `Tests/Match/AugmentService.spec.luau`

**Interfaces — Consumes:** `AugmentCatalog`. **Produces:**
```luau
AugmentService.new({
	random: () -> number,                                   -- 0 이상 1 미만
	delay: (seconds: number, fn: () -> ()) -> (),
	sendOffer: (userId: number, offer: Types.AugmentOffer) -> (),
})
:offer(userId: number, roundNumber: number, onDone: () -> ())
:select(userId: number, payload: any)
:owned(userId: number): { Types.OwnedAugment }              -- 복사본
:reset()                                                    -- 진행 중인 제안과 보유 목록을 모두 지움. onDone은 부르지 않음
```
제안 ID는 서버가 켜져 있는 동안 겹치지 않는 번호(`offer-1`, `offer-2` …)를 쓴다. 후보는 가중치로 뽑되 한 제안 안에서 겹치지 않고 최대 레벨인 것은 뺀다. 후보가 하나도 없으면 제안 없이 바로 `onDone`.

- [x] 실패하는 테스트: 서로 다른 후보 3개를 본인에게만 보냄 / 처음 얻는 것은 level 1, 보유 중이면 +1 / 최대 레벨은 후보에서 빠짐 / 고르면 `owned`에 반영되고 `onDone` 한 번 / 같은 증강을 다시 고르면 항목이 늘지 않고 레벨만 오름 / 두 번째 선택 무시 / Review Focus 2의 잘못된 요청 전부 무시하고 그 뒤 정상 선택은 됨 / 15초에 후보 중 하나를 자동 선택 / 자동 선택 뒤 늦은 요청 무시 / 먼저 고르면 15초 타이머는 아무 일도 안 함 / `reset` 뒤 보유 목록이 비고 이전 타이머도 무효
- [x] 실패 확인 → 구현 → 통과 → 커밋

### Task 3: 라운드에 선택 단계 추가

**Files:** Modify `Match/RoundFlow.luau`, `Match/MatchFlow.luau`; Test `Tests/Match/RoundFlow.spec.luau`, `Tests/Match/MatchFlow.spec.luau`

**Interfaces — Produces:** 두 모듈의 `Deps`에 추가
```luau
-- RoundFlow, MatchFlow
selectAugment: (loserUserId: number, roundNumber: number, onDone: () -> ()) -> ()
-- MatchFlow만: 경기가 끝날 때(finish) 한 번 부른다
resetAugments: () -> ()
```
RoundEnd 2초 뒤 3승이면 지금처럼 `onWon`, 아니면 `AugmentSelection`을 보내고 `selectAugment`를 부른다. `onDone`이 오면 다음 `Countdown`. 단계나 번호가 바뀐 뒤에 온 `onDone`은 무시한다. 테스트의 가짜 `selectAugment`는 기본으로 바로 `onDone`을 불러 기존 테스트의 시간 계산을 유지한다.

- [x] 실패하는 테스트(Round): AugmentSelection에 끝난 라운드의 번호·점수·winner·loser와 `remainingTime` 15 / 상태를 보낸 **다음에** `selectAugment(패자, 번호)` / `onDone` 전에는 100초가 지나도 다음 라운드가 없고 전투는 닫힘 / `onDone` → 번호 +1 Countdown / `onDone` 두 번 불러도 라운드는 하나만 진행 / 선택 중 사망은 점수·단계 변화 없음 / 3승이면 `selectAugment`를 부르지 않음 / `stop` 뒤 `onDone` 무시
- [x] 실패하는 테스트(Match): 1라운드 시작 전에는 `selectAugment`를 부르지 않음 / 선택 중 패자 이탈, 승자 이탈, 항복 → 각각 상대 승리, 5초 뒤 로비, 새 라운드 없음 / 경기가 끝나면 `resetAugments` 한 번 / Studio 2인에서 새 경기가 시작돼도 이전 증강 없음
- [x] 실패 확인 → 구현 → 기존 테스트 포함 통과 → 커밋

### Task 4: 실제 연결

**Files:** Modify `Match/init.server.luau`

- [x] `AugmentService`를 만들어 `selectAugment`·`resetAugments`에 연결하고, `AugmentOffer`는 `sendTo`(본인만)로 보낸다
- [x] `SelectAugment` 이벤트 → `augments:select(player.UserId, payload)`
- [x] 스폰 준비에서 `PlayerLoadout.base()` 대신 `PlayerLoadout.compute(augments:owned(userId))`
- [x] 게이트 통과 → 커밋

### Task 5: Studio 2인 자동 검증

`local-test/bot`의 경기 봇을 고쳐 실제 `src/client`와 함께 돌린다. 봇은 저장소에 넣지 않는다.

- [x] 3:2 경기: 1~4라운드 뒤 패자 화면에만 후보 3개, 승자는 "상대 증강 선택 중", 5라운드 뒤에는 후보 없이 MatchEnd
- [x] 고른 증강에 맞게 다음 라운드의 `Humanoid.MaxHealth`, `WalkSpeed`, `JumpPower`, 실제 발사 간격, 장전 시간이 바뀜
- [x] 한 번은 고르지 않고 15초를 넘겨 자동 선택과 다음 라운드 시작을 확인
- [x] 연사 레벨 2(간격 0.2초)로 연타해 탄환이 조준점에서 벗어난 거리를 잰다. 0.5스터드를 넘으면 `ArmPose`를 고친다(실패하는 테스트 먼저) → 최대 0.53. 함께 잰 기본총 간격(0.3초)에서 최대 1.47이 나와 `ArmPose`가 팔을 서서히 내리도록 고쳤다. 이후 최대 0.54.
- [x] 선택 중 한 명이 나가면 남은 쪽 승리, 이어진 새 경기에서 두 사람 모두 기본 능력치
- [x] 로비 장소의 테스트도 다시 통과. 스펙 상태를 "0~3단계 구현"으로, 7절에 `AugmentCatalog`를 추가 → 커밋

### Task 6: 경기 장소 정리 (Studio, 코드 변경 없음)

팀 장소의 내용을 바꾸므로 각각 사용자 확인 뒤에 한다.

- [ ] `ServerScriptService.Server` 안에 `Lobby`가 남아 있는지 본다. `match.project.json`은 `Server` 폴더에 있는 다른 항목을 지우지 않으므로, 로비 프로젝트를 연결했던 적이 있으면 남는다. 남아 있으면 경기 서버에서도 로비 매칭 코드가 실행되니 `Lobby`만 지운다. `Common`과 `Match`는 둔다.
- [ ] Map3: 맵 목록(`src/shared/MapCatalog.luau`)에는 있고 `ServerStorage.Maps`에는 없어서 나는 경고다. 경기는 Map1·Map2 중 하나로 대체되어 진행된다. 사용자가 고른 방법으로 해결한다.
	- **추천:** `ServerStorage.Maps`에 `Map3` 모델(`SpawnA`, `SpawnB` 파트 포함)을 넣는다. 코드 변경 없음.
	- 또는 목록에서 Map3을 뺀다. Shared 변경이라 희재와 합의해야 하고 `Map3`을 쓰는 서버 테스트도 바뀐다.

### Task 7: 팀 게임 두 계정 검증 (사용자)

PR 병합 후 로비·경기 장소를 모두 최신 코드로 게시하고 확인한다. 실제 이동과 서버 간 매칭은 Studio에서 확인할 수 없다.

- [ ] 랜덤매칭 → 두 사람이 같은 경기 서버, 서로 다른 편과 스폰
- [ ] 패자만 증강 선택(7·8·9 키), 다음 라운드에 적용, 3승 뒤 두 사람 모두 로비 도착
- [ ] 전투 중 기권(3 키) → 상대 승리, 두 사람 모두 로비
- [ ] 증강 선택 중 한 명 접속 종료 → 남은 사람 승리, 로비
- [ ] 다시 매칭 → 점수 0:0, 증강 없음, 기본 능력치
- [ ] 커스텀 방 → 경기 후 같은 방 코드·방장·맵으로 복원, 다시 시작 가능

## 요구 목록과 비교

| 목록 | 이 계획 |
| --- | --- |
| 1. 증강 선택 9개, 초기 증강 5종 | Task 1~3 |
| 2. 네트워크 연동 5개 이벤트 | Task 1·3·4. `WeaponState`는 이미 구현됨 |
| 3. 선택 중 전투 차단, 완료 전 진행 방지, 능력치 유지, 기권·이탈 | Task 3·4 |
| 4. 통합 검증, Lobby 스크립트, Map3 | Task 6·7 |
| 5. 추후 작업 | 이 계획에서 제외. 이동 검증은 스펙 4단계로 따로 계획 |

협의 필요 사항에 대한 제안 (Shared 변경 없음):

| 항목 | 제안 |
| --- | --- |
| 연사·장전 변경값 전달 | 보내지 않는다. 서버가 간격과 장전 시간을 계산하고, 클라이언트는 지금처럼 `WeaponState`의 탄약과 장전 여부만 본다. 나중에 장전 게이지를 만들면 그때 필드 추가를 합의한다 |
| 증강 ID·수치 | 클라이언트 Mock과 같은 ID와 수치. 샷건만 후보에서 뺀다 |
| 제한시간 | 15초, 지나면 서버가 자동 선택 |
| 증강 선택 중 기권 | 해결됨. 클라이언트 PR 17번부터 3 키가 증강 선택 중에도 요청을 보낸다 |
| 남은 시간 표시 | 서버가 `remainingTime`을 매초 보낸다. 클라이언트 PR 17번이 화면에 표시한다 |
