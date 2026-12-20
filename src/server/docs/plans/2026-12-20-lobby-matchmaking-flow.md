# 로비 → 매칭 → 경기 서버 → 로비 복귀 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 한 Roblox 게임 안의 로비 장소와 경기 장소를 이어, 랜덤매칭·커스텀 방(코드/초대/방장 맵 선택/재대결)으로 두 사람을 같은 예약 경기 서버에 보내고, 경기(임시 항복 버튼으로 종료)가 끝나면 로비로 돌려보낸다.

**Architecture:** 서버 코드는 모두 `src/server` 안에 둔다: 두 장소 공통은 `Common/`, 로비 장소는 `Lobby/`, 경기 장소는 `Match/`(각각 `init.server.luau`가 진입점), 테스트는 `Tests/`. `lobby.project.json`은 Common+Lobby를, `match.project.json`은 Common+Match를 싣고, 두 파일 모두 Shared·Client는 기존 폴더(`src/shared`, `src/client`) 그대로 가리킨다. 서버 간 공유 상태는 MemoryStore를 감싼 `Store` 계약 하나로만 접근하고, 서비스들은 Store·시계·지연 실행·텔레포트를 주입받아 Studio 단위 테스트에서 가짜로 바꿔 끼운다.

**Tech Stack:** Luau(`--!strict`), Rojo 7.7.1, StyLua 2.6.0, selene 0.33.0, Roblox TeleportService / MemoryStoreService / SocialService, Roblox Studio MCP(`execute_luau`)로 테스트 실행.

**Spec:** `src/server/docs/specs/2026-12-20-lobby-matchmaking-flow-design.md`

## Global Constraints

- 작업 전에 `src/server/AGENTS.md`(서버 작업 지시서)를 읽는다. 아래 세 줄이 그 핵심이다.
- **`src/client/`(경기 장소 클라이언트)는 절대 수정하지 않는다**(희재 담당). 로비 장소는 클라이언트까지 서형 담당 — 로비 클라이언트는 `src/server/LobbyClient/`(lobby.project.json의 Client). 경기 장소의 개발용 조작은 서버 전용(채팅 명령 + 서버가 만든 상태 표시).
- **`src/shared/`는 수정 전 사용자 승인 필수.** 승인 전에는 Shared를 건드리는 단계에서 멈추고 묻는다. 원칙은 추가만(기존 이름·타입 변경·삭제 금지). `stylua`는 `src/server`에만 돌린다.
- 공용 설정 파일(`.gitignore` 등)은 건드리지 않는다. 개인 무시 설정은 `.git/info/exclude`.
- 브랜치 `design/lobby-matchmaking`에서 작업한다. `main`에 직접 커밋·push 금지. push와 PR은 사용자 확인 후.
- 예약 서버 ID는 `HttpService:GenerateGUID(false)`. `TeleportService:ReserveServer`, `TeleportOptions.ShouldReserveServer`, `ReservedServerAccessCode`는 쓰지 않는다(폐지 예정). 이동은 `TeleportService:TeleportAsync` + `TeleportOptions.ReservedServerId` / `ServerInstanceId`.
- 경기 정보·방 정보는 텔레포트 데이터로 믿지 않는다. 공용 저장소(Store)에서 읽는다. 텔레포트 데이터는 쓰지 않는다.
- 장소 ID를 코드에 박지 않는다. `PlaceConfig`만 장소 ID를 안다.
- 시간 값(초) — `src/server/Common/FlowConfig.luau`에 그대로:
  `QUEUE_ENTRY_TTL=60, QUEUE_REFRESH_INTERVAL=20, LEADER_LOCK_TTL=10, MATCHMAKER_INTERVAL=1.5, INBOX_POLL_INTERVAL=1.5, ASSIGNMENT_TTL=60, MATCH_RECORD_TTL=3600, ROOM_REGISTRY_TTL=120, ROOM_REGISTRY_REFRESH=60, PENDING_JOIN_TTL=60, RESTORE_TTL=120, HOST_WAIT=120, ARRIVAL_TIMEOUT=30, TELEPORT_RETRIES=2, FLOODED_WAIT=15, RESULT_SCREEN_TIME=5`
  그 밖에 `ROOM_CODE_LENGTH=6, ROOM_CODE_ALPHABET="ABCDEFGHJKMNPQRSTUVWXYZ23456789", MAX_ROOM_PLAYERS=2, QUEUE_READ_LIMIT=50, HOST_RECHECK_INTERVAL=5` (마지막 둘은 스펙 8절이 구현자에게 맡긴 값을 계획에서 정한 것).
- 스펙과 다른 점(계획 결정): 방 복원 기록은 스펙 4.7의 "코드 → 기록" 대신 **두 사람 각각의 userId → 같은 기록**으로 저장한다. 도착한 로비 서버는 사람만 알고 코드는 모르기 때문(스펙 8절: 키 이름은 구현자 몫).
- 현재 시각은 `DateTime.now().UnixTimestampMillis / 1000`(서버 간 공통 벽시계). 서비스에는 `now: () -> number`로 주입.
- 서비스 코드는 `Player`에서 `UserId`만 읽는다(테스트에서 `{UserId = 1} :: any`로 대체 가능해야 함). 이름·화면 등은 주입된 send 함수가 처리.
- 테스트는 양보(yield)하면 안 된다: 테스트 안에서 `task.wait`, `WaitForChild`, 실제 MemoryStore/Teleport 호출 금지. 지연은 `FakeScheduler`로.
- Store 실제 구현은 어떤 오류에서도 throw하지 않는다(`pcall` 후 `warn`, 실패값 반환).
- 화면 문구는 한국어. 로비 화면은 `LobbyClient/LobbyUi`(서형의 실제 로비 UI, 외관은 나중에 다듬음). 경기 장소 개발용 조작(`Match/DevCommands`)은 서버 전용 임시 도구다 — 파일 첫 줄에 `-- TEMP: 클라이언트 UI가 붙기 전까지 쓰는 서버 전용 테스트 명령`. Studio Play와 게시된 개인 테스트 게임에서만 켠다(`RunService:IsStudio()` 또는 `PlaceConfig`에 적힌 개인 테스트 게임).
- 게이트: `export PATH="$HOME/.rokit/bin:$PATH"; stylua --check src/server && selene src/server` 통과, Studio 테스트 결과 첫 줄이 `N passed, 0 failed`.

## Review Focus

1. 매칭 담당이 짝짓는 바로 그 순간 취소 — 짝이 지어졌으면 취소는 거절(상태 유지), 취소가 먼저면 매칭되지 않음. 한 명만 이동하는 일은 없어야 함. (Task 6·7·8 테스트)
2. 짝지어진 뒤 한 명이 게임을 나가 경기 서버에 오지 않음 — 도착한 사람은 30초 뒤 로비로, 커스텀이면 방 복원 기록이 남는다. (Task 11 테스트)
3. 매칭 담당 잠금이 넘어가는 틈에 두 서버가 같은 사람을 짝지으려 함 — 대기열 항목 "점유(claim)"는 한 번만 성공, 한 사람은 한 경기에만. (Task 6·7 테스트)
4. 커스텀 경기 후 손님이 먼저 로비에 오거나 방장이 끝내 안 옴 — `WaitingForHost` 알림 뒤 120초에 `HostTimeout`, 손님은 일반 로비로. (Task 10 테스트)
5. 버튼 연타·잘못된 요청 — 대기열 중복 등록 없음, 방 안에서 랜덤매칭 불가, 형식이 틀린 방 코드는 `NotFound`로 응답(오류로 죽지 않음). (Task 8·9 테스트)

---

## File Structure

```
lobby.project.json   Rojo 로비 장소: Shared←src/shared, Server{Common, Lobby}, Tests, Client←src/server/LobbyClient
match.project.json   Rojo 경기 장소: Shared←src/shared, Server{Common, Match}, Tests, Client←src/client
src/shared/          (승인 후 추가만) Types·Net·Interfaces 추가 항목, MapCatalog.luau(맵 목록표 Map1~3)
src/server/          → ServerScriptService.Server (Folder)
  AGENTS.md CLAUDE.md          서버 작업 지시서 (Rojo에 안 실림)
  docs/specs docs/plans        설계서·계획서 (Rojo에 안 실림)
  Common/                      두 장소 공통 (ModuleScript만)
    Paths.luau                 Shared·Server·Common 위치 (테스트 복제본이면 복제본)
    FlowConfig.luau            시간·코드 상수
    Remotes.luau               Net 이름 → RemoteEvent (서버가 생성)
    RoomCode.luau              6자리 방 코드 생성·정규화
    PlaceConfig.luau           GameId → {lobby, match} 장소 ID
    MatchRecord.luau           경기 기록 형식·검증
    Teleporter.luau            TeleportAsync 감싸기 (재시도, Flooded 대기)
    ChatCommands.luau          서버 전용 개발용 채팅 명령 등록 + 상태 표시 (TEMP)
    Store/StoreTypes.luau Store/MemoryStoreBackend.luau
  Lobby/                       로비 장소
    init.server.luau           진입: 서비스 생성·연결·루프
    Matchmaking.luau LobbyActivity.luau RoomRules.luau Matchmaker.luau QueueService.luau RoomService.luau
  LobbyClient/                 로비 장소 클라이언트 (서형) → StarterPlayerScripts.Client
    init.client.luau           진입: LobbyNetwork 만들고 LobbyUi에 주입
    LobbyNetwork.luau          Interfaces.ClientNetwork 중 queue·room 부분의 RemoteEvent 구현
    LobbyUi.luau               로비 화면 (랜덤매칭·방·코드 입장·초대·맵·시작·알림)
  Match/                       경기 장소
    init.server.luau           진입
    MapLoader.luau MatchFlow.luau
    DevCommands.luau           경기 명령 (/항복) (TEMP)
  Tests/                       → ServerStorage.Tests (두 장소)
    init.luau                  러너 (그 장소에 없는 영역의 스펙은 SKIP)
    Fakes/FakeScheduler.luau Fakes/FakeStore.luau
    Common/*.spec.luau Lobby/*.spec.luau Match/*.spec.luau
```
삭제: `default.project.json`(두 프로젝트 파일로 대체), `src/server/init.server.luau`(서버 Hello world).
`src/client/`, `src/shared/`의 기존 파일은 건드리지 않는다. 경기 장소의 `ServerStorage.Maps`는 Rojo가 관리하지 않는다.

---

### Task 1: 장소 분리 구조, 지시서, 테스트 러너

**Files:**
- Create: `lobby.project.json`, `match.project.json`, `src/server/AGENTS.md`, `src/server/CLAUDE.md`(`@AGENTS.md`), `src/server/Common/Paths.luau`, `src/server/Lobby/init.server.luau`, `src/server/Match/init.server.luau`, `src/server/Tests/init.luau`, `src/server/Tests/Common/Smoke.spec.luau`
- Move: `docs/superpowers/{specs,plans}` → `src/server/docs/{specs,plans}`
- Delete: `default.project.json`, `src/server/init.server.luau`

**Interfaces:**
- Produces:
  - 러너 `require(ServerStorage.Tests:Clone())() -> string` — 첫 줄 `"<N> passed, <M> failed"`, 이후 실패마다 `"FAIL <스펙>: <테스트>: <메시지>"`, 건너뛴 영역이 있으면 `"SKIP <영역> (이 장소에 없음)"`.
  - 스펙 모듈 형태: `return function(ctx: { Shared: Instance, Server: Folder, Fakes: Folder }, t: T)`; `t.test(name, fn)`, `t.eq(actual, expected, label?)`, `t.ok(cond, label?)`. `ctx.Server`에는 `Common`과 그 장소의 `Lobby` 또는 `Match`가 있다.
  - `Paths.Shared`, `Paths.Server`, `Paths.Common` — 서버 모듈은 반드시 `require(script:FindFirstAncestor("Server").Common.Paths)`로 찾는다.

- [ ] **Step 1: 프로젝트 파일·폴더·지시서 작성** — 위 File Structure의 매핑 그대로. 진입 스크립트는 `print("[Lobby] server main")` 한 줄로 시작.
- [ ] **Step 2: 러너와 스모크 테스트 작성** — 러너는 `ReplicatedStorage.Shared`, `ServerScriptService.Server`, 자기 `Fakes`를 `ServerStorage._TestRun`에 복제하고, `Tests/<영역>` 중 `_TestRun.Server`에 같은 이름 폴더가 있는 영역의 `.spec`만 실행한다. Smoke 스펙: `1+1==2`, `Paths.Shared == ctx.Shared`, `Paths.Server == ctx.Server`.
- [ ] **Step 3: 빌드와 린트** — Run: `rojo build lobby.project.json -o build/lobby.rbxl && rojo build match.project.json -o build/match.rbxl && stylua src/server && stylua --check src/server && selene src/server` → Expected: 두 빌드 성공, `0 errors`.
- [ ] **Step 4: Studio 연결과 테스트** — VS Code가 띄운 Rojo 서버(34872)는 건드리지 않는다. `rojo serve lobby.project.json --port 34873`을 백그라운드로 띄우고 사용자에게 개인 테스트 게임(로비 장소)에서 포트 34873으로 Connect를 요청한다. 연결 뒤 예전 동기화로 남은 `ServerScriptService` 아래 여분 객체가 있으면 사용자에게 알리고 정리한다.
  Run (Studio MCP `execute_luau`, Edit): `return require(game.ServerStorage.Tests:Clone())()` → Expected: `2 passed, 0 failed` + `SKIP Lobby`가 아닌 `SKIP Match (이 장소에 없음)`.
- [ ] **Step 5: 커밋** — 경로를 지정해 커밋(`git add -- lobby.project.json match.project.json default.project.json src/server docs`), 메시지 `chore: 로비·경기 장소 분리 구조, 서버 작업 지시서, Studio 테스트 러너`.

---

### Task 2: 공용 약속(DTO) 추가·Remotes·FlowConfig

> **승인 관문:** 이 작업의 Shared 변경(Types·Net·Interfaces 추가, Task 3의 `MapCatalog`)은 사용자 승인 후에만 한다. 승인이 없으면 이 작업에서 멈추고 아래 Produces 목록을 그대로 보여 주며 묻는다. 승인 내용은 원장에 `Task 2: approved shared additions — <날짜, 범위>`로 남긴다.

**Files:**
- Modify (승인 후, 추가만): `src/shared/Types.luau`, `src/shared/Net.luau`, `src/shared/Interfaces.luau`
- Create: `src/server/Common/FlowConfig.luau`, `src/server/Common/Remotes.luau`
- Test: `src/server/Tests/Common/Contracts.spec.luau`

**Interfaces:**
- Produces (Types, 스펙 6절 그대로):
  - `QueueStatus = "Idle" | "Searching" | "Found" | "Teleporting" | "Failed"`, `QueueState = { status: QueueStatus, elapsed: number?, reason: string? }`
  - `Room`에 `mapId: string`, `status: "Open" | "Starting"` 추가 (`id` = 방 코드)
  - `RoomNoticeKind = "JoinFailed" | "Closed" | "WaitingForHost"`, `RoomNoticeReason = "NotFound" | "Full" | "MoveFailed" | "HostLeft" | "HostTimeout"`, `RoomNotice = { kind: RoomNoticeKind, reason: RoomNoticeReason? }`
  - `MapInfo = { id: string, name: string, thumbnail: string }`
- Produces (Net): 요청 `SelectRoomMap: string`, `StartRoom: nil`, `Surrender: nil`; 메시지 `QueueState: Types.QueueState`, `RoomNotice: Types.RoomNotice`; `EventName`과 이름 목록에 다섯 개 추가. Net 모듈은 여전히 얼린 이름 배열을 반환.
- Produces (Interfaces, **추가만** — 기존 `match.join/leave/state`는 그대로 둔다): `match`에 `queue: Event<QueueState>`, `room`에 `selectMap: Command<string>`, `start: Command<nil>`, `notice: Event<RoomNotice>`, `match`에 `surrender: Command<nil>` (클라이언트·서버 양쪽 타입).
- Produces: `FlowConfig` — Global Constraints의 상수 표를 그대로 담은 `table.freeze` 테이블.
- Produces: `Remotes.get(name: Net.EventName): RemoteEvent` — `ReplicatedStorage.Remotes` 폴더와 이벤트를 없으면 만든다(서버 전용 모듈). 알 수 없는 이름은 `error`. 폴더 위치는 희재님과 합의 전 임시값 — 원장에 handoff로 남긴다.

- [ ] **Step 1: 실패하는 테스트 작성** — `src/server/Tests/Common/Contracts.spec.luau`
```lua
return function(ctx, t)
	local Net = require((ctx.Shared :: any).Net)
	local FlowConfig = require((ctx.Server :: any).Common.FlowConfig)
	t.test("새 이벤트 이름이 있다", function()
		local set = {}
		for _, n in Net do set[n] = true end
		for _, n in { "QueueState", "RoomNotice", "SelectRoomMap", "StartRoom", "Surrender" } do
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
		t.eq(FlowConfig.ROOM_CODE_ALPHABET, "ABCDEFGHJKMNPQRSTUVWXYZ23456789")
		t.ok(table.isfrozen(FlowConfig), "얼린 테이블")
	end)
end
```
- [ ] **Step 2: 실행해 실패 확인** — `execute_luau` Edit: `return require(game.ServerStorage.Tests:Clone())()` → Expected: `FAIL Contracts.spec` (FlowConfig 없음 / 이름 없음)
- [ ] **Step 3: (승인 확인 후) Types·Net·Interfaces에 추가, FlowConfig·Remotes 작성** (위 Interfaces 그대로, 기존 줄은 한 글자도 바꾸지 않는다 — `git diff src/shared`에 `-` 줄이 없어야 함)
- [ ] **Step 4: 실행해 통과 확인** — Expected: `5 passed, 0 failed`; 린트 게이트 통과
- [ ] **Step 5: 커밋** — `git commit -m "feat: 로비 흐름용 DTO(QueueState, RoomNotice 등)와 Remotes, FlowConfig"`
- [ ] **Step 6: 인계 메모** — 원장(ledger)에 `Task 2: handoff — Shared 추가분과 RemoteEvent 위치(ReplicatedStorage.Remotes)를 희재님께 알릴 것` 기록. 실행은 멈추지 않는다. 최종 메시지에 다시 알린다.

---

### Task 3: 맵 목록표·방 코드·장소 설정·경기 기록

**Files:**
- Create: `src/shared/MapCatalog.luau`, `src/server/Common/RoomCode.luau`, `src/server/Common/PlaceConfig.luau`, `src/server/Common/MatchRecord.luau`
- Test: `src/server/Tests/Common/MapCatalog.spec.luau`, `src/server/Tests/Common/RoomCode.spec.luau`, `src/server/Tests/Common/PlaceConfig.spec.luau`, `src/server/Tests/Common/MatchRecord.spec.luau`

**Interfaces:**
- Produces:
  - `MapCatalog.all(): { Types.MapInfo }` — `{ {id="Map1", name="맵 1", thumbnail=""}, {id="Map2", name="맵 2", thumbnail=""}, {id="Map3", name="맵 3", thumbnail=""} }` 순서 고정
  - `MapCatalog.get(id: string): Types.MapInfo?`, `MapCatalog.default(): Types.MapInfo` (첫 항목), `MapCatalog.random(rng: Random): Types.MapInfo`
  - `MapCatalog.diff(folderNames: { string }): { missing: { string }, extra: { string } }` (목록표 기준 정렬된 결과)
  - `RoomCode.generate(rng: Random): string` — `FlowConfig.ROOM_CODE_LENGTH`자, 알파벳만
  - `RoomCode.normalize(input: any): string?` — 문자열이 아니면 nil, 앞뒤 공백 제거·대문자화 후 길이·알파벳이 맞을 때만 반환
  - `type Places = { lobby: number, match: number, devCommands: boolean? }` (개인 테스트 게임만 `devCommands = true`); `PlaceConfig.resolve(tbl: { [number]: Places }, gameId: number): Places?`; `PlaceConfig.current(): Places?` (모듈 안 `PLACES` 표와 `game.GameId`; 처음엔 빈 표 + "Task 12에서 채움" 주석)
  - `type Mode = "Random" | "Custom"`; `type MatchRecord = { matchId: string, serverId: string, mode: Mode, mapId: string, players: { A: number, B: number }, roomCode: string?, createdAt: number }` — **Custom이면 `players.A`가 방장**
  - `MatchRecord.validate(value: any): MatchRecord?`, `MatchRecord.sideOf(r: MatchRecord, userId: number): ("A" | "B")?`, `MatchRecord.opponentOf(r: MatchRecord, userId: number): number?`

- [ ] **Step 1: 실패하는 테스트 작성** (핵심 단언)
```lua
-- MapCatalog.spec
t.eq(#MapCatalog.all(), 3); t.eq(MapCatalog.all()[1].id, "Map1")
t.eq(MapCatalog.get("Map2").name, "맵 2"); t.eq(MapCatalog.get("Nope"), nil)
t.eq(MapCatalog.default().id, "Map1")
t.ok(MapCatalog.get(MapCatalog.random(Random.new(1)).id) ~= nil)
local d = MapCatalog.diff({ "Map1", "Map3", "Old" })
t.eq(table.concat(d.missing, ","), "Map2"); t.eq(table.concat(d.extra, ","), "Old")
-- RoomCode.spec
local rng = Random.new(7)
for _ = 1, 200 do
	local c = RoomCode.generate(rng)
	t.eq(#c, 6); t.eq(RoomCode.normalize(c), c)
end
t.eq(RoomCode.normalize(" ab2cd3 "), "AB2CD3")
t.eq(RoomCode.normalize("AB0CD3"), nil)   -- 0은 제외 문자
t.eq(RoomCode.normalize("ABCDEFG"), nil); t.eq(RoomCode.normalize(123456), nil)
-- PlaceConfig.spec
local tbl = { [111] = { lobby = 1, match = 2 } }
t.eq(PlaceConfig.resolve(tbl, 111).match, 2); t.eq(PlaceConfig.resolve(tbl, 0), nil)
-- MatchRecord.spec
local good = { matchId = "m", serverId = "s", mode = "Custom", mapId = "Map1",
	players = { A = 1, B = 2 }, roomCode = "ABCDEF", createdAt = 10 }
t.ok(MatchRecord.validate(good)); t.eq(MatchRecord.sideOf(good, 2), "B"); t.eq(MatchRecord.opponentOf(good, 1), 2)
t.eq(MatchRecord.sideOf(good, 3), nil)
t.eq(MatchRecord.validate({ matchId = "m", serverId = "s", mode = "Ranked", mapId = "Map1", players = { A = 1, B = 2 }, createdAt = 1 }), nil)
t.eq(MatchRecord.validate({ matchId = "m", serverId = "s", mode = "Custom", mapId = "Map1", players = { A = 1, B = 2 }, createdAt = 1 }), nil) -- Custom인데 방 코드 없음
t.eq(MatchRecord.validate({ matchId = "m", serverId = "s", mode = "Random", mapId = "Map1", players = { A = 1 }, createdAt = 1 }), nil)
t.eq(MatchRecord.validate("nope"), nil)
```
- [ ] **Step 2: 실행해 실패 확인** — Expected: 네 스펙 모두 `FAIL` (모듈 없음)
- [ ] **Step 3: 네 모듈 구현** (Interfaces 그대로)
- [ ] **Step 4: 실행해 통과 확인** — Expected: `... passed, 0 failed`; 린트 게이트
- [ ] **Step 5: 커밋** — `git commit -m "feat: 맵 목록표, 방 코드, 장소 설정, 경기 기록 형식"`

---

### Task 4: 순수 짝짓기와 "한 사람 한 상태" 규칙

**Files:**
- Create: `src/server/Lobby/Matchmaking.luau`, `src/server/Lobby/LobbyActivity.luau`
- Test: `src/server/Tests/Lobby/Matchmaking.spec.luau`, `src/server/Tests/Lobby/LobbyActivity.spec.luau`

**Interfaces:**
- Produces:
  - `export type QueueEntry = { userId: number, jobId: string, joinedAt: number, claimedBy: string? }`
  - `Matchmaking.pair(entries: { QueueEntry }): ({ { QueueEntry } }, { QueueEntry })` — `claimedBy ~= nil` 제외, 같은 `userId`는 가장 이른 것 하나만, `joinedAt` 오름차순(같으면 `userId` 오름차순)으로 앞에서부터 둘씩. 두 번째 반환값은 짝 못 지은 나머지.
  - `export type Activity = "Idle" | "Queued" | "InRoom" | "Moving"`; `export type Action = "JoinQueue" | "LeaveQueue" | "CreateRoom" | "JoinRoom" | "LeaveRoom" | "SelectRoomMap" | "StartRoom"`
  - `LobbyActivity.allows(activity: Activity, action: Action): boolean` — Idle: JoinQueue·CreateRoom·JoinRoom / Queued: LeaveQueue / InRoom: LeaveRoom·SelectRoomMap·StartRoom / Moving: 없음
  - `LobbyActivity.newTracker(): Tracker`; `Tracker:get(userId: number): Activity`(기본 `"Idle"`), `Tracker:set(userId: number, a: Activity)`, `Tracker:clear(userId: number)`

- [ ] **Step 1: 실패하는 테스트 작성**
```lua
local function e(id, at, claimed) return { userId = id, jobId = "j" .. id, joinedAt = at, claimedBy = claimed } end
t.test("먼저 온 순서로 둘씩", function()
	local pairs_, rest = Matchmaking.pair({ e(3, 30), e(1, 10), e(4, 40), e(2, 20) })
	t.eq(#pairs_, 2); t.eq(pairs_[1][1].userId, 1); t.eq(pairs_[1][2].userId, 2); t.eq(pairs_[2][1].userId, 3); t.eq(#rest, 0)
end)
t.test("홀수면 가장 늦은 사람이 남는다", function()
	local pairs_, rest = Matchmaking.pair({ e(1, 10), e(2, 20), e(3, 30) })
	t.eq(#pairs_, 1); t.eq(rest[1].userId, 3)
end)
t.test("같은 사람끼리는 짝짓지 않는다", function()
	local pairs_ = Matchmaking.pair({ e(1, 10), e(1, 11) })
	t.eq(#pairs_, 0)
end)
t.test("이미 점유된 항목은 건너뛴다", function()
	local pairs_ = Matchmaking.pair({ e(1, 10, "m0"), e(2, 20), e(3, 30) })
	t.eq(#pairs_, 1); t.eq(pairs_[1][1].userId, 2)
end)
t.test("빈 대기열", function() t.eq(#(Matchmaking.pair({})), 0) end)
-- LobbyActivity.spec
t.eq(LobbyActivity.allows("Idle", "JoinQueue"), true)
t.eq(LobbyActivity.allows("Queued", "CreateRoom"), false)
t.eq(LobbyActivity.allows("InRoom", "JoinQueue"), false)
t.eq(LobbyActivity.allows("Idle", "LeaveQueue"), false)
t.eq(LobbyActivity.allows("Moving", "LeaveQueue"), false)
local tr = LobbyActivity.newTracker(); t.eq(tr:get(5), "Idle"); tr:set(5, "Queued"); t.eq(tr:get(5), "Queued"); tr:clear(5); t.eq(tr:get(5), "Idle")
```
- [ ] **Step 2: 실패 확인** → **Step 3: 구현** → **Step 4: 통과 확인** (`0 failed`, 린트) 
- [ ] **Step 5: 커밋** — `git commit -m "feat: 순수 짝짓기와 로비 활동 상태 규칙"`

---

### Task 5: 순수 방 규칙

**Files:**
- Create: `src/server/Lobby/RoomRules.luau`
- Test: `src/server/Tests/Lobby/RoomRules.spec.luau`

**Interfaces:**
- Consumes: `Types.Room` (Task 2)
- Produces:
  - `RoomRules.new(code: string, hostId: number, mapId: string): Types.Room` — `players = {hostId}`, `isPublic = false`, `status = "Open"`
  - `RoomRules.join(room, userId: number): (boolean, ("Full" | "NotOpen" | "Already")?)` — 최대 `MAX_ROOM_PLAYERS`
  - `RoomRules.leave(room, userId: number): "Closed" | "Left" | "Ignored" | "NotMember"` — 방장이면 `"Closed"`, `status == "Starting"`이면 누구든 `"Ignored"`(방 그대로)
  - `RoomRules.selectMap(room, by: number, mapId: string, isKnownMap: (string) -> boolean): (boolean, ("NotHost" | "UnknownMap" | "NotOpen")?)`
  - `RoomRules.canStart(room, by: number): (boolean, ("NotHost" | "NotEnoughPlayers" | "NotOpen")?)`
  - `RoomRules.markStarting(room)`, `RoomRules.reopen(room)` (`status` 변경)
  - `RoomRules.guestOf(room): number?`

- [ ] **Step 1: 실패하는 테스트 작성** — 각 함수의 성공 1개 + 거절 사유마다 1개:
```lua
local known = function(id) return id == "Map1" or id == "Map2" end
local r = RoomRules.new("ABCDEF", 1, "Map1")
t.eq(r.status, "Open"); t.eq(#r.players, 1); t.eq(r.isPublic, false)
t.eq(select(2, RoomRules.join(r, 1)), "Already")
t.eq(RoomRules.join(r, 2), true); t.eq(RoomRules.guestOf(r), 2)
t.eq(select(2, RoomRules.join(r, 3)), "Full")
t.eq(select(2, RoomRules.selectMap(r, 2, "Map2", known)), "NotHost")
t.eq(select(2, RoomRules.selectMap(r, 1, "Nope", known)), "UnknownMap")
t.eq(RoomRules.selectMap(r, 1, "Map2", known), true); t.eq(r.mapId, "Map2")
t.eq(select(2, RoomRules.canStart(r, 2)), "NotHost")
t.eq(RoomRules.canStart(r, 1), true)
RoomRules.markStarting(r)
t.eq(select(2, RoomRules.canStart(r, 1)), "NotOpen")
t.eq(select(2, RoomRules.join(r, 9)), "NotOpen")
t.eq(RoomRules.leave(r, 1), "Ignored")   -- 경기로 이동 중엔 방장 퇴장으로 보지 않음
RoomRules.reopen(r); t.eq(r.status, "Open")
t.eq(RoomRules.leave(r, 2), "Left"); t.eq(#r.players, 1)
t.eq(select(2, RoomRules.canStart(r, 1)), "NotEnoughPlayers")
t.eq(RoomRules.leave(r, 7), "NotMember")
t.eq(RoomRules.leave(r, 1), "Closed")
```
(한 덩어리가 아니라 상황별 `t.test`로 나눈다.)
- [ ] **Step 2: 실패 확인** → **Step 3: 구현** → **Step 4: 통과 확인** → **Step 5: 커밋** `git commit -m "feat: 순수 방 규칙"`

---

### Task 6: Store 계약, 가짜 Store, MemoryStore 구현

**Files:**
- Create: `src/server/Common/Store/StoreTypes.luau`, `src/server/Common/Store/MemoryStoreBackend.luau`, `src/server/Tests/Fakes/FakeScheduler.luau`, `src/server/Tests/Fakes/FakeStore.luau`
- Test: `src/server/Tests/Common/StoreContract.spec.luau`

**Interfaces:**
- Consumes: `Matchmaking.QueueEntry` (Task 4)
- Produces (`StoreTypes`):
  - `Assignment = { userId: number, serverId: string, matchId: string }`
  - `Kind = "Match" | "Room" | "PendingJoin" | "Restore"`
  - `RoomRegistration = { hostId: number, jobId: string }`, `PendingJoin = { code: string, jobId: string }`, `RoomRestore = { code: string, hostId: number, guestId: number, mapId: string }`
  - `Store` (메서드는 `:` 호출):
    - `queuePut(entry: QueueEntry, ttl: number)` — 새로 넣거나 덮어씀(`claimedBy` 비움)
    - `queueRefresh(userId: number, ttl: number): boolean` — 있고 점유 안 됐을 때만 만료 연장
    - `queueOldest(limit: number): { QueueEntry }` — 만료 제외, `joinedAt` 오름차순
    - `queueClaim(userId: number, matchId: string): boolean` — 있고·만료 안 됐고·점유 안 됐을 때만 `claimedBy = matchId`. **원자적**
    - `queueUnclaim(userId: number, matchId: string)` — `claimedBy == matchId`일 때만 비움
    - `queueRemoveIfUnclaimed(userId: number): boolean` — 없거나 점유 안 됐으면 지우고 `true`, 점유됐으면 `false`. **원자적**
    - `queueDelete(userId: number)`
    - `tryLock(name: string, owner: string, ttl: number): boolean` — 비었거나 만료됐거나 같은 주인이면 잡고(연장) `true`
    - `inboxPush(jobId: string, a: Assignment, ttl: number)`, `inboxTake(jobId: string): { Assignment }` — 꺼내면서 비움(원자적)
    - `put(kind: Kind, key: string, value: any, ttl: number)`, `putIfAbsent(kind, key, value, ttl): boolean`, `get(kind, key): any?`, `delete(kind, key)`
- Produces: `FakeScheduler.new()` → `{ now: () -> number, delay: (seconds: number, fn: () -> ()) -> (), advance: (seconds: number) -> () }` — `advance`는 시각을 올리며 기한이 된 콜백을 시각 순서대로 실행(콜백 안에서 새로 건 지연도 같은 advance 안에서 기한이 되면 실행)
- Produces: `FakeStore.new(now: () -> number): Store` — 메모리 테이블 + 만료 시각
- Produces: `MemoryStoreBackend.new(): Store` — 정렬 맵 `"LobbyQueue"`(키 `tostring(userId)`, 정렬 키 `joinedAt`), 해시 맵 `"Locks"`, `"Inbox"`, `"Matches"`, `"Rooms"`, `"PendingJoins"`, `"Restores"`. 점유·취소·잠금·우편함은 `UpdateAsync`로. 모든 호출 `pcall`, 실패 시 `warn("[Store]", ...)` 후 실패값(`false` / `nil` / `{}`).

- [ ] **Step 1: 계약 테스트 작성** — `src/server/Tests/Common/StoreContract.spec.luau`는 `FakeStore`에 대해 돈다(실제 구현이 지켜야 할 약속을 고정):
```lua
local S = require((ctx.Fakes :: any).FakeScheduler).new()
local store = require((ctx.Fakes :: any).FakeStore).new(S.now)
local function e(id, at) return { userId = id, jobId = "j", joinedAt = at } end
t.test("점유는 한 번만 성공 (두 매칭 담당 경쟁)", function()
	store:queuePut(e(1, 1), 60)
	t.eq(store:queueClaim(1, "mA"), true); t.eq(store:queueClaim(1, "mB"), false)
end)
t.test("점유된 뒤의 취소는 거절, 점유 전 취소는 성공", function()
	store:queuePut(e(2, 1), 60); t.eq(store:queueRemoveIfUnclaimed(2), true); t.eq(store:queueClaim(2, "m"), false)
	store:queuePut(e(3, 1), 60); store:queueClaim(3, "m"); t.eq(store:queueRemoveIfUnclaimed(3), false)
end)
t.test("만료된 항목은 안 보이고 점유도 안 된다", function()
	store:queuePut(e(4, 1), 60); S.advance(61)
	t.eq(#store:queueOldest(50), 0); t.eq(store:queueClaim(4, "m"), false)
end)
t.test("잠금: 다른 주인은 만료 전까지 못 잡음", function()
	t.eq(store:tryLock("mm", "a", 10), true); t.eq(store:tryLock("mm", "b", 10), false)
	t.eq(store:tryLock("mm", "a", 10), true); S.advance(11); t.eq(store:tryLock("mm", "b", 10), true)
end)
t.test("우편함은 꺼내면 빈다", function()
	store:inboxPush("job1", { userId = 1, serverId = "s", matchId = "m" }, 60)
	t.eq(#store:inboxTake("job1"), 1); t.eq(#store:inboxTake("job1"), 0)
end)
t.test("putIfAbsent", function()
	t.eq(store:putIfAbsent("Room", "ABCDEF", { hostId = 1, jobId = "j" }, 120), true)
	t.eq(store:putIfAbsent("Room", "ABCDEF", { hostId = 2, jobId = "j" }, 120), false)
	t.eq(store:get("Room", "ABCDEF").hostId, 1)
end)
t.test("FakeScheduler는 기한 순서로 실행", function()
	local log = {}
	S.delay(2, function() table.insert(log, "b") end); S.delay(1, function() table.insert(log, "a") end)
	S.advance(2); t.eq(table.concat(log), "ab")
end)
```
(각 테스트가 독립이도록 테스트마다 새 Scheduler/Store를 만든다.)
- [ ] **Step 2: 실패 확인** → **Step 3: StoreTypes·FakeScheduler·FakeStore 구현, MemoryStoreBackend 구현** → **Step 4: 통과 확인**
- [ ] **Step 5: 실제 구현 연기 확인** — Studio Play(Server)에서 `local s = require(game.ServerScriptService.Server.Store.MemoryStoreBackend).new()`로 put/get/queueClaim 두 번을 실행해 `true, false`가 나오는지 본다. MemoryStore 오류(게시 안 됨/권한)면 원장에 `Task 6: Ruling: 실제 Store 확인을 Task 12로 연기`를 남기고 계속.
- [ ] **Step 6: 커밋** — `git commit -m "feat: Store 계약과 가짜·MemoryStore 구현"`

---

### Task 7: 매칭 담당 (Matchmaker.tick)

**Files:**
- Create: `src/server/Lobby/Matchmaker.luau`
- Test: `src/server/Tests/Lobby/Matchmaker.spec.luau`

**Interfaces:**
- Consumes: `Store`, `Matchmaking.pair`, `MatchRecord`, `FlowConfig`
- Produces: `Matchmaker.new(deps: { store: Store, jobId: string, now: () -> number, newServerId: () -> string, newMatchId: () -> string, pickMap: () -> string }): Matchmaker`; `Matchmaker:tick(): number` (만든 경기 수)
  - 순서: `tryLock("matchmaker", jobId, LEADER_LOCK_TTL)` 실패 → `0` → `queueOldest(QUEUE_READ_LIMIT)` → `pair` → 짝마다 `matchId = newMatchId()`로 두 사람 `queueClaim`; 둘째가 실패하면 첫째 `queueUnclaim` 후 다음 짝 → 성공하면 `MatchRecord`(mode `"Random"`, `mapId = pickMap()`, `players.A` = 먼저 온 사람, `serverId = newServerId()`, `createdAt = now()`)를 `put("Match", serverId, record, MATCH_RECORD_TTL)` → 두 사람 `inboxPush(entry.jobId, {userId, serverId, matchId}, ASSIGNMENT_TTL)` → 두 사람 `queueDelete`. **기록을 먼저, 우편함은 그다음.**

- [ ] **Step 1: 실패하는 테스트 작성**
```lua
-- 공통 준비: S = FakeScheduler, store = FakeStore(S.now), 카운터로 serverId "s1","s2".. matchId "m1".., pickMap = "Map2"
t.test("두 명 → 경기 하나, 기록과 우편함", function()
	store:queuePut({ userId = 1, jobId = "jobX", joinedAt = 1 }, 60)
	store:queuePut({ userId = 2, jobId = "jobY", joinedAt = 2 }, 60)
	t.eq(mm:tick(), 1)
	local rec = MatchRecord.validate(store:get("Match", "s1"))
	t.ok(rec); t.eq(rec.mode, "Random"); t.eq(rec.mapId, "Map2"); t.eq(rec.players.A, 1); t.eq(rec.players.B, 2)
	t.eq(store:inboxTake("jobX")[1].serverId, "s1"); t.eq(store:inboxTake("jobY")[1].userId, 2)
	t.eq(#store:queueOldest(50), 0)
end)
t.test("담당이 아니면 아무것도 안 한다", function()
	store:tryLock("matchmaker", "other", 10)
	store:queuePut({ userId = 1, jobId = "j", joinedAt = 1 }, 60); store:queuePut({ userId = 2, jobId = "j", joinedAt = 2 }, 60)
	t.eq(mm:tick(), 0); t.eq(#store:queueOldest(50), 2)
end)
t.test("[RF3] 다른 경기가 이미 점유한 사람은 짝짓지 않고 상대는 풀어 준다", function()
	-- 1,2,3 대기, 2는 다른 담당이 이미 점유
	store:queuePut({ userId = 1, jobId = "j", joinedAt = 1 }, 60); store:queuePut({ userId = 2, jobId = "j", joinedAt = 2 }, 60)
	store:queuePut({ userId = 3, jobId = "j", joinedAt = 3 }, 60); store:queueClaim(2, "foreign")
	t.eq(mm:tick(), 1)
	local rec = store:get("Match", "s1"); t.eq(rec.players.A, 1); t.eq(rec.players.B, 3)
end)
t.test("[RF1] 짝짓기 전에 취소한 사람은 매칭되지 않는다", function()
	store:queuePut({ userId = 1, jobId = "j", joinedAt = 1 }, 60); store:queuePut({ userId = 2, jobId = "j", joinedAt = 2 }, 60)
	store:queueRemoveIfUnclaimed(2)
	t.eq(mm:tick(), 0)
end)
t.test("갱신 안 된 항목은 만료되어 매칭되지 않는다", function()
	store:queuePut({ userId = 1, jobId = "j", joinedAt = 1 }, 60); store:queuePut({ userId = 2, jobId = "j", joinedAt = 2 }, 60)
	S.advance(61); t.eq(mm:tick(), 0)
end)
```
(RF3: `Matchmaking.pair`는 점유된 2를 건너뛰므로 1·3이 짝. 둘째 claim 실패 시 unclaim 경로는 FakeStore에 `queueClaim`을 한 번 실패하게 감싼 래퍼로 따로 테스트: `1`이 다시 점유 가능(`queueClaim(1, "x") == true`)해야 함.)
- [ ] **Step 2: 실패 확인** → **Step 3: 구현** → **Step 4: 통과 확인** → **Step 5: 커밋** `git commit -m "feat: 매칭 담당 tick (잠금·점유·기록·우편함)"`

---

### Task 8: 텔레포터, 대기열 서비스, 로비 연결, 로비 UI(대기열)

**Files:**
- Create: `src/server/Common/Teleporter.luau`, `src/server/Lobby/QueueService.luau`, `src/server/LobbyClient/LobbyNetwork.luau`, `src/server/LobbyClient/LobbyUi.luau`
- Modify: `src/server/Lobby/init.server.luau`
- Test: `src/server/Tests/Common/Teleporter.spec.luau`, `src/server/Tests/Lobby/QueueService.spec.luau`

**Interfaces:**
- Consumes: `Store`, `LobbyActivity`, `FlowConfig`, `Remotes`, `PlaceConfig`, `Matchmaker`
- Produces:
  - `Teleporter.new(deps: { teleportAsync: (placeId: number, players: { Player }, options: TeleportOptions) -> (), delay: (number, () -> ()) -> () }): Teleporter`
  - `Teleporter:toReserved(player: Player, placeId: number, serverId: string, onDone: (ok: boolean) -> ())` — `ReservedServerId = serverId`
  - `Teleporter:toServer(player: Player, placeId: number, jobId: string, onDone: (ok: boolean) -> ())` — `ServerInstanceId = jobId`
  - `Teleporter:toPlace(players: { Player }, placeId: number)` — 서버 지정 없이 (재시도만)
  - `Teleporter:reportFailure(player: Player, result: Enum.TeleportResult)` — 진입 스크립트가 `TeleportService.TeleportInitFailed`에서 호출. 진행 중인 시도가 있으면: `Flooded`는 `FLOODED_WAIT` 뒤 재시도(횟수 미차감), 그 외는 재시도 횟수(`TELEPORT_RETRIES`)가 남았으면 즉시 재시도, 아니면 `onDone(false)`. `teleportAsync`가 오류를 던져도 같은 실패로 처리. **성공 = 플레이어가 이 서버를 떠남**: 진입 스크립트가 `Players.PlayerRemoving`에서 `Teleporter:left(player)`를 부르면 `onDone(true)`. 마지막 시도 후 `ARRIVAL_TIMEOUT` 동안 떠나지도, 실패 보고도 없으면 `onDone(false)`. `onDone`은 시도당 정확히 한 번.
  - `Teleporter:left(player: Player)`
  - `QueueService.new(deps: { store: Store, jobId: string, now: () -> number, activity: Tracker, send: (Player, Types.QueueState) -> (), getPlayer: (userId: number) -> Player?, teleportToMatch: (Player, serverId: string, onDone: (boolean) -> ()) -> () }): QueueService`
  - `QueueService:join(player)`, `:leave(player)`, `:refresh()`, `:pollInbox()`, `:playerRemoving(player)`
    - join: `allows(activity, "JoinQueue")` 아니면 무시 → `queuePut({userId, jobId, joinedAt=now()}, QUEUE_ENTRY_TTL)` → `Queued` → `send({status="Searching", elapsed=0})`
    - leave: `Queued`가 아니면 무시 → `queueRemoveIfUnclaimed` true면 `Idle` + `send({status="Idle"})`, false면 그대로(곧 Found)
    - refresh: `Queued`인 각 사람 `queueRefresh(..., QUEUE_ENTRY_TTL)` + `send(Searching, elapsed)`
    - pollInbox: `inboxTake(jobId)`의 각 배정 → `getPlayer` 없으면 버림 → `Moving` + `send(Found)` + `send(Teleporting)` + `teleportToMatch(player, serverId, onDone)`; onDone(false) → `Idle` + `send({status="Failed", reason="MoveFailed"})`
    - playerRemoving: `queueDelete` + `activity:clear`
- 로비 진입 스크립트: Remotes 연결(`JoinQueue`→join, `LeaveQueue`→leave), 루프 `task.spawn`: `QUEUE_REFRESH_INTERVAL`마다 refresh, `INBOX_POLL_INTERVAL`마다 pollInbox, `MATCHMAKER_INTERVAL`마다 `Matchmaker:tick()`. `newServerId = HttpService:GenerateGUID(false)`, `pickMap = MapCatalog.random(rng).id`. `PlaceConfig.current()`가 nil이면 `warn("[Lobby] PlaceConfig 없음 — 매칭 비활성")` 후 대기열 요청은 `Failed`(reason `"NoConfig"`)로 응답. `game.JobId`가 빈 문자열(Studio)이면 `"studio"`로 대체.
- `LobbyNetwork.new(): { queue: { join: ClientCommand<nil>, leave: ClientCommand<nil>, state: ClientEvent<QueueState> }, room: { create, join, leave, selectMap, start, state, notice } }` — `Interfaces`의 Client 타입 그대로, 이벤트 이름은 `Net`, 위치는 `ReplicatedStorage.Remotes`(WaitForChild). `match.join/leave`(JoinQueue/LeaveQueue)를 `queue.join/leave`로 노출. `LobbyUi.mount(net)` — UI는 net만 주입받는다.
- LobbyUi: `[랜덤매칭]`/`[취소]` 버튼과 상태 줄("상대 찾는 중 0:12", "상대를 찾았어요", "이동 중...", "실패: ...").

- [ ] **Step 1: 실패하는 테스트 작성**
```lua
-- Teleporter.spec: 가짜 teleportAsync가 호출 횟수를 세고, 테스트가 reportFailure를 부른다
t.test("실패 보고 2번까지 재시도, 3번째 실패에 onDone(false)", function()
	tp:toReserved(p, 99, "s1", function(ok) result = ok end)
	tp:reportFailure(p, Enum.TeleportResult.Failure); tp:reportFailure(p, Enum.TeleportResult.Failure)
	t.eq(calls, 3); tp:reportFailure(p, Enum.TeleportResult.Failure); t.eq(result, false)
end)
t.test("Flooded는 15초 뒤 재시도", function()
	tp:toReserved(p, 99, "s1", function() end); tp:reportFailure(p, Enum.TeleportResult.Flooded)
	t.eq(calls, 1); S.advance(15); t.eq(calls, 2)
end)
t.test("떠나면 성공 확정", function() tp:toReserved(p, 99, "s1", function(ok) result = ok end); tp:left(p); t.eq(result, true) end)
-- QueueService.spec (send 기록, teleportToMatch 기록하는 가짜)
t.test("[RF5] 연타해도 대기열 항목은 하나", function()
	qs:join(p1); qs:join(p1); t.eq(#store:queueOldest(50), 1); t.eq(sent[#sent].status, "Searching")
end)
t.test("[RF5] 방 안에 있으면 랜덤매칭 불가", function()
	activity:set(1, "InRoom"); qs:join(p1); t.eq(#store:queueOldest(50), 0)
end)
t.test("취소하면 Idle", function() qs:join(p1); qs:leave(p1); t.eq(activity:get(1), "Idle"); t.eq(sent[#sent].status, "Idle") end)
t.test("[RF1] 점유된 뒤 취소는 거절", function()
	qs:join(p1); store:queueClaim(1, "m"); qs:leave(p1); t.eq(activity:get(1), "Queued")
end)
t.test("우편함 배정 → Found, Teleporting, 이동 요청", function()
	qs:join(p1); store:inboxPush(JOB, { userId = 1, serverId = "s9", matchId = "m" }, 60); qs:pollInbox()
	t.eq(teleports[1].serverId, "s9"); t.eq(activity:get(1), "Moving"); t.eq(sent[#sent].status, "Teleporting")
end)
t.test("이동 실패 → Failed, Idle", function()
	-- 가짜 teleportToMatch가 onDone(false) 호출
	t.eq(sent[#sent].status, "Failed"); t.eq(activity:get(1), "Idle")
end)
t.test("서버에 없는 사람의 배정은 버린다", function()
	store:inboxPush(JOB, { userId = 42, serverId = "s", matchId = "m" }, 60); qs:pollInbox(); t.eq(#teleports, 0)
end)
t.test("나가면 대기열에서 지운다", function() qs:join(p1); qs:playerRemoving(p1); t.eq(#store:queueOldest(50), 0) end)
```
- [ ] **Step 2: 실패 확인** → **Step 3: Teleporter·QueueService·진입 스크립트·LobbyNetwork·LobbyUi 구현** → **Step 4: 통과 확인 + 린트 + 두 빌드**
- [ ] **Step 5: Studio Play 확인** (로비 장소, 혼자): `[랜덤매칭]` → 상태 줄이 "상대 찾는 중"으로 바뀌고 초가 오름, `[취소]` → 대기 없음. 콘솔에 Store 오류가 없어야 함(MemoryStore가 안 되면 Task 6의 연기 판정을 따른다). `ReplicatedStorage.Remotes`에 Net 이름 수만큼 RemoteEvent가 있는지 확인.
- [ ] **Step 6: 커밋** — `git commit -m "feat: 대기열 서비스·텔레포터·로비 진입 스크립트와 로비 UI"`

---

### Task 9: 방 서비스 — 만들기·입장·나가기·맵 선택·초대

**Files:**
- Create: `src/server/Lobby/RoomService.luau`
- Modify: `src/server/Lobby/init.server.luau`, `src/server/LobbyClient/LobbyNetwork.luau`, `src/server/LobbyClient/LobbyUi.luau`
- Test: `src/server/Tests/Lobby/RoomService.spec.luau`

**Interfaces:**
- Consumes: `RoomRules`, `RoomCode`, `MapCatalog`, `LobbyActivity`, `Store`(Kind `"Room"`, `"PendingJoin"`), `FlowConfig`
- Produces: `RoomService.new(deps: { store: Store, jobId: string, now: () -> number, rng: Random, activity: Tracker, getPlayer: (number) -> Player?, sendRoom: (Player, Types.Room?) -> (), sendNotice: (Player, Types.RoomNotice) -> (), teleportToServer: (Player, jobId: string, onDone: (boolean) -> ()) -> (), teleportToMatch: (Player, serverId: string, onDone: (boolean) -> ()) -> (), newServerId: () -> string, newMatchId: () -> string, delay: (number, () -> ()) -> () }): RoomService`
  - `:create(player)` — `allows(…,"CreateRoom")` → 코드 생성, `putIfAbsent("Room", code, {hostId, jobId}, ROOM_REGISTRY_TTL)`가 false면 다시 생성(최대 10번) → `RoomRules.new(code, userId, MapCatalog.default().id)` → `InRoom` → `sendRoom`
  - `:joinByCode(player, raw: any)` — `RoomCode.normalize` nil → `sendNotice({kind="JoinFailed", reason="NotFound"})`. 이 서버의 방이면 `RoomRules.join`(실패 사유 → JoinFailed). 아니면 `get("Room", code)`; 없으면 NotFound; 있으면 `put("PendingJoin", tostring(userId), {code, jobId=등록부 jobId}, PENDING_JOIN_TTL)` → `Moving` → `teleportToServer(player, 등록부 jobId, onDone)`; onDone(false) → `delete PendingJoin` + `Idle` + JoinFailed `MoveFailed`
  - `:leave(player)` — `RoomRules.leave` 결과: `"Closed"` → 손님에게 `sendNotice({kind="Closed", reason="HostLeft"})` + `sendRoom(nil)` + `Idle`, 등록부 `delete`; `"Left"` → 방장에게 `sendRoom(room)`; 떠난 사람 `sendRoom(nil)` + `Idle`
  - `:selectMap(player, mapId: any)` — 문자열 아니면 무시, `RoomRules.selectMap(…, MapCatalog.get(id) ~= nil)` 성공 시 두 사람에게 `sendRoom`
  - `:playerAdded(player, joinData: { LaunchData: string? }?)` — 순서: ① `get("PendingJoin", userId)`가 있고 `jobId`가 이 서버면 `delete` 후 그 코드로 입장 ② 아니면 `LaunchData`가 있으면 `joinByCode(player, LaunchData)` ③ (복원은 Task 10)
  - `:refreshRegistry()` — 이 서버의 `Open` 방마다 `put("Room", code, {hostId, jobId}, ROOM_REGISTRY_TTL)`
  - `:playerRemoving(player)` — `leave`와 같게 처리 후 `activity:clear`
  - `:roomOf(userId: number): Types.Room?`
- 진입 스크립트: `CreateRoom`/`JoinRoom`/`LeaveRoom`/`SelectRoomMap` 연결, `Players.PlayerAdded`에서 `player:GetJoinData()`를 넘김, `ROOM_REGISTRY_REFRESH`마다 refreshRegistry. 같은 `activity` 추적기를 QueueService와 공유.
- LobbyUi: `[방 만들기]`, 코드 입력칸 + `[입장]`, 방 정보 줄(코드·인원·맵), 맵 선택(목록표 순서, 방장만), `[나가기]`, `[친구 초대]`(`SocialService:PromptGameInvite(LocalPlayer, options)`, `ExperienceInviteOptions.LaunchData = 방 코드`), 알림 줄(RoomNotice 한국어 문구). LobbyNetwork에 `room.selectMap/start/notice` 추가.

- [ ] **Step 1: 실패하는 테스트 작성**
```lua
t.test("방 만들기 → 등록부, 방 상태, InRoom", function()
	rs:create(host); local room = rs:roomOf(1)
	t.ok(room); t.eq(#room.id, 6); t.eq(store:get("Room", room.id).jobId, JOB); t.eq(activity:get(1), "InRoom")
	t.eq(roomSent[1].room.id, room.id)
end)
t.test("코드가 이미 쓰이면 다시 뽑는다", function()
	-- 같은 시드 Random으로 첫 코드를 미리 계산해 등록부에 넣어 둔다
	store:putIfAbsent("Room", firstCode, { hostId = 9, jobId = "other" }, 120); rs:create(host)
	t.ok(rs:roomOf(1).id ~= firstCode)
end)
t.test("같은 서버 입장", function() rs:create(host); rs:joinByCode(guest, rs:roomOf(1).id); t.eq(#rs:roomOf(1).players, 2) end)
t.test("[RF5] 형식이 틀린 코드 → NotFound", function()
	rs:joinByCode(guest, "0OO"); t.eq(notices[1].notice.reason, "NotFound")
	rs:joinByCode(guest, 12345); t.eq(notices[2].notice.reason, "NotFound")
end)
t.test("가득 찬 방 → Full", function() --[[ 방장+손님 뒤 세 번째 ]] t.eq(lastNotice.reason, "Full") end)
t.test("다른 서버의 방 → PendingJoin 기록 후 그 서버로 이동", function()
	store:put("Room", "ABCDEF", { hostId = 9, jobId = "jobOther" }, 120); rs:joinByCode(guest, "abcdef")
	t.eq(store:get("PendingJoin", "2").code, "ABCDEF"); t.eq(serverMoves[1].jobId, "jobOther"); t.eq(activity:get(2), "Moving")
end)
t.test("이동 실패 → MoveFailed, Idle, PendingJoin 삭제", function() t.eq(lastNotice.reason, "MoveFailed"); t.eq(store:get("PendingJoin", "2"), nil) end)
t.test("도착: PendingJoin이 이 서버를 가리키면 자동 입장", function()
	rs:create(host); local code = rs:roomOf(1).id
	store:put("PendingJoin", "2", { code = code, jobId = JOB }, 60); rs:playerAdded(guest, nil)
	t.eq(#rs:roomOf(1).players, 2)
end)
t.test("초대 LaunchData의 코드로 입장", function()
	rs:create(host); rs:playerAdded(guest, { LaunchData = rs:roomOf(1).id }); t.eq(#rs:roomOf(1).players, 2)
end)
t.test("손님은 맵을 못 바꾸고 방장은 바꾼다", function()
	rs:selectMap(guest, "Map2"); t.eq(rs:roomOf(1).mapId, "Map1"); rs:selectMap(host, "Map2"); t.eq(rs:roomOf(1).mapId, "Map2")
	rs:selectMap(host, "Nope"); t.eq(rs:roomOf(1).mapId, "Map2")
end)
t.test("방장이 나가면 손님에게 Closed/HostLeft, 등록부 삭제", function()
	rs:leave(host); t.eq(lastNotice.kind, "Closed"); t.eq(lastNotice.reason, "HostLeft"); t.eq(store:get("Room", code), nil); t.eq(activity:get(2), "Idle")
end)
```
- [ ] **Step 2: 실패 확인** → **Step 3: 구현** → **Step 4: 통과 확인 + 린트 + 빌드**
- [ ] **Step 5: Studio Play 확인** (혼자): `[방 만들기]` → 6자리 코드와 "1/2명", 맵 선택으로 Map1→2→3, 없는 코드 입력 → "방을 찾을 수 없어요", `[나가기]` → 대기 없음.
- [ ] **Step 6: 커밋** — `git commit -m "feat: 커스텀 방 만들기·입장·맵 선택·초대"`

---

### Task 10: 방 서비스 — 시작과 경기 후 복원

**Files:**
- Modify: `src/server/Lobby/RoomService.luau`, `src/server/Lobby/init.server.luau`, `src/server/LobbyClient/LobbyNetwork.luau`, `src/server/LobbyClient/LobbyUi.luau`
- Test: `src/server/Tests/Lobby/RoomStartRestore.spec.luau`

**Interfaces:**
- Consumes: Task 9의 RoomService, `MatchRecord`, Store Kind `"Match"`, `"Restore"`
- Produces:
  - `RoomService:start(player)` — `RoomRules.canStart` 실패면 무시 → `markStarting` → 등록부 `delete` → `serverId = newServerId()`, 기록(mode `"Custom"`, `players.A` = 방장, `B` = 손님, `mapId` = 방 맵, `roomCode` = 코드) `put("Match", serverId, …, MATCH_RECORD_TTL)` → 두 사람 `Moving` + `teleportToMatch` 각각.
    - 방장 onDone(false): `reopen` + 등록부 다시 `put` + 방장 `InRoom` + `sendRoom` (손님은 경기 서버 30초 뒤 돌아와 복원 경로로 이 방을 찾는다)
    - 손님 onDone(false): 손님 `InRoom`으로 남기고 방 그대로 둔다(방장은 경기 서버에서 돌아옴)
    - 두 사람 모두 onDone(true)이면 이 서버의 방 제거
  - `playerAdded` ③ 복원: `get("Restore", …)`는 코드로 찾아야 하므로, 경기 서버가 `put("Restore", tostring(userId), RoomRestore, RESTORE_TTL)`로 **두 사람 각각의 userId 키**에 같은 기록을 쓴다(Task 11). 도착 시:
    1. `get("Room", restore.code)`가 있으면: 이 서버면 바로 입장, 다른 서버면 `joinByCode`와 같은 이동 경로
    2. 없고 도착한 사람이 `restore.hostId`면: `RoomRules.new(code, hostId, restore.mapId)`로 다시 만들고 `put("Room", …)`; 이 서버에 손님이 기다리고 있으면 바로 넣는다
    3. 없고 손님이면: `sendNotice({kind="WaitingForHost"})` → `HOST_RECHECK_INTERVAL`(5초)마다(`delay`) 등록부를 다시 확인해 생기면 1번 경로, `HOST_WAIT`가 지나면 `sendNotice({kind="Closed", reason="HostTimeout"})` + `Idle`
    - 복원 기록은 쓰고 나서 지우지 않는다(만료로 정리). 한 번 처리한 userId의 복원 키는 `delete`.
- 진입 스크립트: `StartRoom` 연결. LobbyUi: `[시작]`(방장, 2명일 때), "방장을 기다리는 중..." 알림 문구.

- [ ] **Step 1: 실패하는 테스트 작성**
```lua
t.test("시작 → 등록부 삭제, Custom 기록, 두 사람 이동", function()
	rs:start(host)
	local rec = MatchRecord.validate(store:get("Match", "s1"))
	t.eq(rec.mode, "Custom"); t.eq(rec.players.A, 1); t.eq(rec.roomCode, code); t.eq(rec.mapId, "Map2")
	t.eq(store:get("Room", code), nil); t.eq(#matchMoves, 2); t.eq(rs:roomOf(1).status, "Starting")
end)
t.test("2명이 아니면 시작 안 됨", function() rs:start(host); t.eq(#matchMoves, 0) end)
t.test("이동 중 손님이 서버를 떠나도 방은 닫히지 않는다", function()
	rs:start(host); rs:playerRemoving(guest); t.eq(#notices, 0)
end)
t.test("방장 이동 실패 → 방 다시 열고 등록부 복구", function()
	rs:start(host); matchMoves[1].onDone(false)
	t.eq(rs:roomOf(1).status, "Open"); t.eq(store:get("Room", code).jobId, JOB)
end)
t.test("복원: 방장이 도착하면 같은 코드로 다시 연다", function()
	store:put("Restore", "1", { code = "ABCDEF", hostId = 1, guestId = 2, mapId = "Map3" }, 120)
	rs:playerAdded(host, nil); t.eq(rs:roomOf(1).id, "ABCDEF"); t.eq(rs:roomOf(1).mapId, "Map3")
	t.eq(store:get("Room", "ABCDEF").jobId, JOB)
end)
t.test("복원: 방이 다른 서버에 있으면 손님을 그리로", function()
	store:put("Room", "ABCDEF", { hostId = 1, jobId = "jobH" }, 120)
	store:put("Restore", "2", { code = "ABCDEF", hostId = 1, guestId = 2, mapId = "Map3" }, 120)
	rs:playerAdded(guest, nil); t.eq(serverMoves[1].jobId, "jobH")
end)
t.test("[RF4] 손님이 먼저 오고 방장이 안 오면 120초 뒤 HostTimeout", function()
	store:put("Restore", "2", { code = "ABCDEF", hostId = 1, guestId = 2, mapId = "Map3" }, 120)
	rs:playerAdded(guest, nil); t.eq(notices[1].notice.kind, "WaitingForHost")
	S.advance(121); t.eq(notices[#notices].notice.reason, "HostTimeout"); t.eq(activity:get(2), "Idle")
end)
t.test("[RF4] 손님이 기다리는 중 방장이 다시 열면 들어간다", function()
	-- 손님 대기 시작 → 다른 서버에서 방장이 방을 등록(store:put Room jobH) → S.advance(5) → 이동 요청
	t.eq(serverMoves[1].jobId, "jobH")
end)
```
- [ ] **Step 2: 실패 확인** → **Step 3: 구현** → **Step 4: 통과 확인 + 린트 + 빌드**
- [ ] **Step 5: 커밋** — `git commit -m "feat: 커스텀 방 시작과 경기 후 방 복원"`

---

### Task 11: 경기 장소 — 맵 로더와 경기 흐름, 개발용 채팅 명령

**Files:**
- Create: `src/server/Common/ChatCommands.luau`, `src/server/Match/MapLoader.luau`, `src/server/Match/MatchFlow.luau`, `src/server/Match/DevCommands.luau`
- Modify: `src/server/Match/init.server.luau`
- Test: `src/server/Tests/Match/MapLoader.spec.luau`, `src/server/Tests/Match/MatchFlow.spec.luau`

**Interfaces:**
- Consumes: `MatchRecord`, `MapCatalog`, Store Kind `"Match"`, `"Restore"`, `FlowConfig`, `Types.MatchState`
- Produces:
  - `MapLoader.load(maps: Folder, mapId: string, rng: Random): (Model, string)` — `maps:FindFirstChild(mapId)`가 Model이면 그것의 Clone, 아니면 `MapCatalog`에서 `maps`에 실제 있는 것 중 랜덤 + `warn`. 두 번째 반환은 실제로 깐 맵 id. 아무 맵도 없으면 `error("[Match] Maps 폴더가 비었음")`.
  - `MapLoader.spawnCFrames(map: Model): (CFrame, CFrame)` — 맵 안 어디든(`FindFirstChild(…, true)`) 있는 `SpawnA`/`SpawnB`(BasePart)의 위치 + (0, 3, 0), 서로를 바라봄. 없으면 `(-40,5,0)`/`(40,5,0)`.
  - `MapLoader.check(maps: Folder): { missing: { string }, extra: { string } }` — `MapCatalog.diff`
  - `MatchFlow.new(deps: { store: Store, privateServerId: string, isStudio: boolean, now: () -> number, delay: (number, () -> ()) -> (), loadMap: (mapId: string) -> (), spawn: (player: Player, side: "A" | "B") -> (), sendState: (Types.MatchState) -> (), sendToLobby: (players: { Player }) -> () }): MatchFlow`
  - `MatchFlow:start()` — `privateServerId ~= ""`면 `MatchRecord.validate(store:get("Match", privateServerId))`; 없으면 `mode = "Invalid"`. `privateServerId == "" and isStudio`면 `mode = "StudioTest"`(맵은 `MapCatalog.default().id`, 혼자). 아니면 `ARRIVAL_TIMEOUT` 지연 걸기.
  - `MatchFlow:playerAdded(player)` — Invalid: 바로 `sendToLobby({player})`. StudioTest: 맵 로드(처음 한 번), `spawn(player, "A")`, `Fighting`. 기록 모드: 기록에 없는 사람이면 `sendToLobby({player})`; 두 명이 다 오면 `loadMap(record.mapId)` → `spawn(A쪽, "A")`, `spawn(B쪽, "B")` → phase `Fighting` → `sendState`.
  - `MatchFlow:playerRemoving(player)` — `Fighting` 중 기록의 사람이면 `finish(상대, "Left")`
  - `MatchFlow:surrender(player)` — `Fighting` 중 기록(또는 StudioTest)의 사람이면 `finish(상대 또는 nil, "Surrender")`
  - `MatchFlow:finish(winnerUserId: number?, reason: "Surrender" | "Left" | "RoundsWon" | "Cancelled")` — **경기 끝 연결점.** 이미 `MatchEnd`면 무시 → phase `MatchEnd`, `sendState`(`round = { number = 0, score = { A = 0, B = 0 }, winner = winnerUserId }`) → `RESULT_SCREEN_TIME` 뒤: Custom이면 `RoomRestore{code, hostId=A, guestId=B, mapId}`를 두 사람 각각의 userId 키로 `put("Restore", …, RESTORE_TTL)`; 남아 있는 사람들 `sendToLobby`. StudioTest면 로비로 보내지 않고 `Fighting`으로 다시 시작(로그만).
  - 도착 제한: `ARRIVAL_TIMEOUT` 시점에 아직 `Waiting`이면 `finish(nil, "Cancelled")`와 같은 경로로 처리하되 결과 화면 지연 없이 바로(복원 기록 + 로비).
  - `MatchState` 보내기: `{ id = record.matchId, mapId, players = {A, B}, phase, round }`.
- 경기 진입 스크립트: `Players.CharacterAutoLoads = false`(spawn이 `LoadCharacter` 후 `PivotTo`), `ServerStorage.Maps`를 `loadMap`에 연결(깐 맵은 `Workspace.CurrentMap`), 시작 시 `MapLoader.check` 결과를 `warn`, `Surrender` Remote 연결, `sendToLobby`는 `Teleporter:toPlace(players, PlaceConfig.current().lobby)`(PlaceConfig 없으면 `player:Kick("로비 설정 없음")`), `TeleportInitFailed` → `Teleporter:reportFailure`.
- `ChatCommands.register(alias: string, handler: (player: Player, args: { string }) -> ())` — 서버가 `TextChatService`에 `TextChatCommand`(PrimaryAlias = alias)를 만들고 `Triggered`의 `TextSource.UserId`로 플레이어를 찾아 부른다. `ChatCommands.status(player, text)` — 서버가 그 플레이어의 `PlayerGui`에 `DevStatus` ScreenGui(TextLabel)를 만들거나 갱신(클라이언트 코드 없음). 개발용이 꺼진 환경이면 아무것도 안 한다.
- DevCommands(경기): `/항복` 명령, 상태 줄("상대를 기다리는 중...", "경기 중", "승리!/패배").

- [ ] **Step 1: 실패하는 테스트 작성**
```lua
-- MapLoader.spec: 테스트 안에서 Folder/Model/Part를 만들어 쓰고 끝에 Destroy
t.test("있는 맵은 그대로", function() local m, id = MapLoader.load(maps, "Map2", Random.new(1)); t.eq(id, "Map2"); t.eq(m.Name, "Map2") end)
t.test("없는 맵은 있는 것 중 랜덤", function() local _, id = MapLoader.load(maps, "Nope", Random.new(1)); t.ok(id == "Map1" or id == "Map2") end)
t.test("스폰 위치 + 3", function() local a = MapLoader.spawnCFrames(map); t.eq(a.Position, Vector3.new(10, 3, 0)) end)
t.test("목록표와 폴더 비교", function() t.eq(table.concat(MapLoader.check(maps).missing, ","), "Map3") end)
-- MatchFlow.spec: 가짜 deps가 호출을 기록, record는 store:put("Match","srv",...)
t.test("기록 없는 서버에 온 사람은 로비로", function() flow(privateServerId="zzz"):start(); f:playerAdded(p1); t.eq(lobbySent[1][1], p1) end)
t.test("기록에 없는 사람은 로비로", function() f:playerAdded(stranger); t.eq(lobbySent[1][1], stranger) end)
t.test("두 명 도착 → 기록의 맵, A/B 스폰, Fighting", function()
	f:playerAdded(p1); f:playerAdded(p2)
	t.eq(loaded[1], "Map2"); t.eq(spawned[p1], "A"); t.eq(spawned[p2], "B"); t.eq(states[#states].phase, "Fighting")
end)
t.test("[RF2] 30초 안에 한 명만 오면 취소, 로비로, 커스텀은 복원 기록", function()
	f:playerAdded(p1); S.advance(30)
	t.eq(lobbySent[1][1], p1); t.eq(store:get("Restore", "1").code, "ABCDEF"); t.eq(store:get("Restore", "2").hostId, 1)
end)
t.test("항복 → 상대 승리, 5초 뒤 둘 다 로비", function()
	f:playerAdded(p1); f:playerAdded(p2); f:surrender(p1)
	t.eq(states[#states].phase, "MatchEnd"); t.eq(states[#states].round.winner, 2)
	t.eq(#lobbySent, 0); S.advance(5); t.eq(#lobbySent[1], 2)
end)
t.test("경기 중 퇴장 → 남은 사람 승리", function() f:playerAdded(p1); f:playerAdded(p2); f:playerRemoving(p2); t.eq(states[#states].round.winner, 1) end)
t.test("끝난 경기는 다시 끝나지 않는다", function() f:surrender(p1); f:surrender(p2); t.eq(endCount, 1) end)
t.test("Studio 혼자 테스트: 기록 없이 맵 깔고 A로 스폰", function()
	-- privateServerId = "", isStudio = true
	f:start(); f:playerAdded(p1); t.eq(loaded[1], "Map1"); t.eq(spawned[p1], "A")
end)
```
- [ ] **Step 2: 실패 확인** → **Step 3: 구현** → **Step 4: 통과 확인 + 린트 + 두 빌드**
- [ ] **Step 5: 커밋** — `git commit -m "feat: 경기 장소 흐름(도착·항복·퇴장·결과·복귀)과 맵 로더"`

---

### Task 12: 장소 준비와 두 계정 실제 확인 (사용자 참여)

**Files:**
- Modify: `src/server/Common/PlaceConfig.luau` (실제 ID 기입)

이 작업은 사용자의 손이 필요한 단계가 있다. 실행자는 해당 단계에서 **멈추고** 사용자에게 요청한 뒤 기다린다.

- [ ] **Step 1: 사용자에게 요청 (멈춤)** — 개인 테스트 게임에서:
  1. **게임 설정** → **장소** → 새 장소 추가(이름 "경기"). 시작 장소는 로비로 둔다.
  2. 두 장소 모두에서 **게임 설정** → **보안** → Studio의 API 서비스 접근 허용.
  3. 게임 ID(GameId)와 두 장소 ID를 알려 줄 것.
- [ ] **Step 2: `PlaceConfig.PLACES`에 `[GameId] = { lobby = …, match = … }` 기입**, 테스트·린트 통과 후 커밋 `git commit -m "chore: 개인 테스트 게임 장소 ID"`
- [ ] **Step 3: 경기 장소 준비** — 사용자가 경기 장소를 Studio로 열면: `rojo serve match.project.json --port 34874` 연결 요청, `ServerStorage.Maps`에 임시 맵 3개를 Studio MCP로 만든다(각 Model `Map1`~`Map3` = 바닥 Part 120×1×120(Anchored, 맵마다 다른 색) + `SpawnA` (−40, 1, 0), `SpawnB` (40, 1, 0) Part(Anchored, CanCollide false, Transparency 0.5)). 경기 장소에서 테스트 실행 → `0 failed`. Studio Play(혼자)로 StudioTest 모드 확인: Map1에 스폰, `/항복` → "패배" 표시 후 다시 경기 중.
- [ ] **Step 4: 게시 요청 (멈춤)** — 사용자가 두 장소를 **파일** → **Roblox에 게시**. (게시는 사용자가 직접)
- [ ] **Step 5: 두 계정 확인 (사용자가 실행, 결과를 원장에 기록)** — Roblox 앱에서 두 계정(또는 팀원과)으로:
  1. 둘 다 `[랜덤매칭]` → 같은 경기 서버, 맵 1~3 중 하나
  2. 한쪽 `/항복` → 승패 표시 5초 뒤 둘 다 로비
  3. 한쪽이 대기 중 `[취소]` → 매칭 안 됨
  4. `[방 만들기]` → 다른 계정이 코드 입력 → 같은 방, 방장이 맵 변경 → 손님 화면에도 반영
  5. `[친구 초대]` → 초대 수락으로 방 입장
  6. `[시작]` → 고른 맵으로 경기 → 항복 → 로비에서 **같은 코드의 방**에 둘이 다시 있음 → 바로 재시작 가능
  7. 경기 중 한쪽이 게임 종료 → 남은 사람 승리 후 로비
  8. 방장이 방을 나감 → 손님에게 "방장이 나갔어요"
- [ ] **Step 6: 결과 기록** — 실패 항목은 superpowers:systematic-debugging으로 원인을 찾고 테스트로 재현한 뒤 고친다.
