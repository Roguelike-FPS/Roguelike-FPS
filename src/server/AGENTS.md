# Roguelike-FPS 서버 작업 지시서

작업을 시작하기 전에 이 문서를 먼저 읽는다. 목적은 두 가지다: 다른 담당 영역을 침범하지 않기, 팀원 작업과 충돌하지 않기.

## 담당 및 작업 범위

- 담당자는 서형이며, 서버 전체와 로비 장소(클라이언트 포함)를 담당한다. 경기 장소 클라이언트는 희재 담당이다(`src/client/AGENTS.md`).
- 코드 추가, 수정, 삭제는 이 디렉터리(`src/server/`) 안에서 수행한다.
- **로비 장소는 클라이언트까지 서형 담당**이다(로비 장소는 매칭 후 경기 장소로 보내는 역할만 한다). 로비 클라이언트 코드는 `src/server/LobbyClient/`에 두고 `lobby.project.json`이 `StarterPlayerScripts.Client`로 싣는다. 경기 장소의 클라이언트(`src/client/`)는 희재 담당이다.
- `src/client/`(경기 장소 클라이언트)와, 경기 장소 Studio의 클라이언트 쪽(StarterPlayerScripts, StarterGui, StarterCharacterScripts, LocalScript)에는 **절대 관여하지 않는다**. 읽는 것은 괜찮다.
- `src/shared/`는 팀 공동 계약이다.
  - 기존 DTO·인터페이스·이벤트 이름을 참조만 한다.
  - 추가가 필요하면 **무엇을, 왜, 기존에 영향이 있는지** 목록으로 정리해 사용자에게 먼저 묻고, 승인받은 뒤에만 고친다.
  - 원칙은 "추가만". 기존 이름·타입의 변경과 삭제는 하지 않는다(필요하면 협의 안건으로 올린다).
  - 포매터(StyLua)가 Shared 파일을 다시 정리하지 않도록 `stylua`는 `src/server`에만 돌린다.
- 프로젝트 공용 설정(`lobby.project.json`, `match.project.json`, `.gitignore`, `selene.toml`, `rokit.toml`, `.vscode/`), 맵, 에셋, 게임 설정, 게시는 별도 요청이 있을 때만 바꾼다.
- 개인 작업용 무시 설정은 `.gitignore` 대신 `.git/info/exclude`에 둔다.

## Git 규칙

- `main`에 직접 커밋·push하지 않는다. 브랜치 → push → PR → 검수 → 병합.
- push, PR 생성, 병합 전에는 사용자 확인을 받는다.
- 커밋에는 담당 범위(`src/server/`) 안의 파일만 넣는다. 커밋 전에 `git status`로 범위를 확인한다.

## 개발 원칙

- Luau 코드는 `--!strict`를 사용하고, Shared의 기존 타입을 재사용한다.
- **생성자 주입(DI)**: 서비스는 저장소(Store), 현재 시각, 지연 실행, 텔레포트, 전송 함수를 매개변수로 받는다. 테스트에서는 가짜(`Tests/Fakes`)로 바꿔 끼운다.
- **서버 권위**: 클라이언트가 보내는 것은 모두 "요청"이다. 형식·범위·현재 상태·빈도를 검사하고, 클라이언트가 보낸 승패·데미지·위치는 믿지 않는다. 잘못된 요청에 오류로 죽지 않는다.
- RemoteEvent 생성과 연결은 네트워크 구현체 한 곳(`Common`)에서만 한다. 이름은 `src/shared/Net.luau` 기준. 기능 모듈은 `Interfaces`의 `Server*` 타입에만 의존한다.
- 서버끼리 나누는 상태는 MemoryStore를 감싼 Store 하나로만 다룬다. 텔레포트 데이터는 믿지 않는다.
- 장소 ID는 `Common/PlaceConfig` 한 곳에만 둔다.
- Roblox API는 문서를 확인한 뒤 쓴다. 폐지 API(`TeleportService:ReserveServer`, `ReservedServerAccessCode` 등)는 쓰지 않는다.
- 오류는 `pcall` + `warn`으로 처리하고, 플레이어에게는 실패 상태를 보낸다.
- 화면 문구는 한국어. 로비 UI는 `LobbyClient`에서 만든다. 경기 장소에서 클라이언트 UI가 없을 때의 임시 조작은 **서버 전용**(채팅 명령, 서버가 만든 상태 표시)으로만 한다.

## 서버와 클라이언트의 경계

| 기능 | 서버가 결정 | 클라이언트에 보냄 | 클라이언트에게 받음 |
| --- | --- | --- | --- |
| 매칭·방 (로비 UI 포함, 서형) | 대기열, 짝짓기, 맵 배정, 방 상태, 장소 이동 | QueueState, RoomState, RoomNotice, MatchState | JoinQueue, LeaveQueue, CreateRoom, JoinRoom, LeaveRoom, SelectRoomMap, StartRoom |
| 라운드 | 진행, 승패, 점수, 카운트다운 | MatchState(round) | — |
| 전투 | 탄환 경로, 명중, 데미지, 탄약 | ShotFired, ProjectileImpact, HitConfirmed, WeaponState | FireShot, Reload |
| 이동 | 이동 검증, 능력치 | PlayerState | Movement |
| 증강 | 후보 생성, 확률, 선택 검증, 효과 적용 | AugmentOffer | SelectAugment |
| 아이템 | 보유 정보, 재화, 지급 검증 | InventoryState | — |

(표의 이벤트 중 SelectRoomMap, StartRoom, QueueState, RoomNotice는 Shared 추가 승인 대상이다.)

## 장소와 폴더 구조

한 Roblox 게임 안에 **로비 장소**와 **경기 장소(인게임 서버)** 가 있다. 작업할 장소를 Studio로 열고 그 장소의 Rojo 파일로 연결한다.

| | `lobby.project.json` | `match.project.json` |
| --- | --- | --- |
| ReplicatedStorage.Shared | `src/shared` | `src/shared` |
| ServerScriptService.Server | `Common` + `Lobby` | `Common` + `Match` |
| ServerStorage.Tests | `src/server/Tests` | `src/server/Tests` |
| StarterPlayerScripts.Client | `src/server/LobbyClient` (서형) | `src/client` (희재) |

두 장소를 동시에 연결할 때는 Rojo 서버를 포트를 달리해 띄운다(예: 로비 34873, 경기 34874).
경기 장소의 `ServerStorage.Maps`는 Rojo가 관리하지 않는다(Studio에서 맵 작업).

```text
src/server/
├── AGENTS.md     # 이 문서
├── docs/
│   ├── specs/    # 설계서 (YYYY-MM-DD-<주제>-design.md)
│   └── plans/    # 구현 계획서 (YYYY-MM-DD-<주제>.md)
├── Common/       # 두 장소 공통: 경로, 설정값, 장소 ID, 경기 기록, 저장소, 텔레포트, 네트워크 구현체
├── Lobby/        # 로비 장소 서버: init.server.luau(진입) + 대기열, 매칭 담당, 커스텀 방
├── LobbyClient/  # 로비 장소 클라이언트: init.client.luau(진입) + 로비 UI, 네트워크 구현체
├── Match/        # 경기 장소: init.server.luau(진입) + 도착, 맵·스폰, 라운드, 전투 판정, 증강
└── Tests/        # Studio 테스트: Common/, Lobby/, Match/ 스펙과 Fakes/
```

- 서버 모듈은 `require(script:FindFirstAncestor("Server").Common.Paths)`로 Shared·Common을 찾는다(테스트 복제본에서도 동작).
- 설계서·계획서는 `src/server/docs/specs`, `src/server/docs/plans`에 둔다(`docs/superpowers/` 사용 안 함).

## 개발 및 검증 순서

1. 관련 설계서·계획서, Shared 계약, 기존 서버 모듈을 확인한다. Shared에 추가가 필요하면 여기서 멈추고 묻는다.
2. 테스트를 먼저 쓰고(`Tests/<영역>/<이름>.spec.luau`), 실패하는 것을 확인한 뒤 구현한다. 테스트 안에서 `task.wait`, `WaitForChild`, 실제 MemoryStore/Teleport 호출 금지.
3. Studio 테스트: 명령 모음(편집 모드)에서 `return require(game.ServerStorage.Tests:Clone())()` → 첫 줄 `N passed, 0 failed`.
4. 혼자 Play로 확인한다(서버 전용 채팅 명령).
5. 서버 여러 대, 예약 서버 이동, MemoryStore는 Studio에서 완전히 확인할 수 없다. 개인 테스트 게임에 게시한 뒤 두 계정으로 확인하고, **못 해 본 테스트는 결과에 명시**한다.
6. `stylua --check src/server`, `selene src/server`, `rojo build lobby.project.json`, `rojo build match.project.json`, 그리고 Git 변경이 `src/server/` 안에만 있는지 확인한다.

## 1차 목표: 전체 경기 사이클

```text
로비 접속 → 랜덤매칭/커스텀 방 → 경기 서버 이동 → 전투 → 패자 증강 선택
→ 다음 라운드 → 5전 3선승 경기 종료 → 기존 방 복귀
```

## 작업 체크리스트

### 1. 로비·매칭 (우선)

- [ ] 랜덤매칭 등록·취소, 서버 간 짝짓기
- [ ] 커스텀 방: 코드 입장, 친구 초대 입장(LaunchData), 방장 맵 선택
- [ ] 로비 UI: 랜덤매칭·취소, 방 만들기·코드 입장·친구 초대, 맵 선택·시작, 상태·알림 표시
- [ ] 경기 서버(예약 서버) 이동, 실패 시 재시도
- [ ] 경기 후 로비 복귀와 방 복원(재대결)

### 2. 경기 서버

- [ ] 경기 기록 확인, 도착 제한 시간, 맵 배치와 스폰
- [ ] 경기 끝 연결점(임시 항복 버튼), 경기 중 퇴장 = 패배
- [ ] 라운드 진행: Waiting → Countdown → Fighting → RoundEnd → AugmentSelection → MatchEnd, 5전 3선승

### 3. 전투 판정

- [ ] 사격 요청 검증, 탄환 이동·명중, 데미지, 탄약·장전

### 4. 증강

- [ ] 후보 생성·확률, 선택 검증, 효과 적용, 경기 종료 시 초기화

### 5. 네트워크 연동

- [ ] RemoteEvent 위치·이름을 희재와 합의 (희재 체크리스트에도 미합의로 남아 있음)
- [ ] 희재가 Mock에서 실제 구현체로 바꿀 때 통합 테스트

### 6. 나중

- [ ] 채팅, 인벤토리·재화 저장

## 협의가 필요한 열린 항목

- RemoteEvent 위치(예: `ReplicatedStorage.Remotes`)와 이름
- Shared 추가안 (현재 설계서 6절)
