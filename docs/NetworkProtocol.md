# 네트워크 명세

[개발 명세](../README.md) / [게임 규칙](GDD.md) / [분업표](Responsibility.md) / [개발 순서](Roadmap.md)

**C → S**는 클라이언트 요청, **S → C**는 서버가 보내는 상태 또는 결과다. 아래 표는 [Net.luau](../src/shared/Net.luau)의 이벤트와 [Types.luau](../src/shared/Types.luau)의 타입을 기준으로 한다. 실제 호출은 [Interfaces.luau](../src/shared/Interfaces.luau)를 통해 연결한다.

**서버 연결**은 해당 장소의 서버 진입점에 처리 코드가 있다는 뜻이다. **계약만**은 이벤트가 선언되어 있지만 해당 경기 로직은 아직 서버에 연결되지 않았다는 뜻이다. 둘 다 2인 검증 여부는 [개발 순서](Roadmap.md)에서 별도로 관리한다.

## 로비 · 서버 연결

[로비 서버 진입점](../src/server/Lobby/init.server.luau) 기준

| 방향 | 이벤트 | 데이터 | 의미 |
| --- | --- | --- | --- |
| C → S | `JoinQueue` | nil | 랜덤 매칭 요청 |
| C → S | `LeaveQueue` | nil | 대기열 취소 |
| S → C | `QueueState` | QueueState | 대기 상태, 경과 시간, 실패 사유 |
| C → S | `CreateRoom` | boolean | 방 생성. 현재 서버는 전달한 공개 여부를 사용하지 않음 |
| C → S | `JoinRoom` | string | 6자리 방 코드 |
| C → S | `LeaveRoom` | nil | 로비의 커스텀 방 나가기 |
| C → S | `SelectRoomMap` | string | 방장이 맵 ID 선택 |
| C → S | `StartRoom` | nil | 방장이 경기 시작 요청 |
| S → C | `RoomState` | Room? | 방 전체 상태. nil이면 방에서 벗어남 |
| S → C | `RoomNotice` | RoomNotice | 참가 실패, 방 종료, 방장 대기 등 |

## 경기 · 현재 연결 범위

[경기 서버 진입점](../src/server/Match/init.server.luau)과 [경기 클라이언트 어댑터](../src/client/services/RemoteClientNetwork.luau) 기준

| 방향 | 이벤트 | 데이터 | 용도 | 서버 |
| --- | --- | --- | --- | --- |
| S → C | `MatchState` | MatchState | 경기 ID, 맵, 참가자, 단계, 선택적 라운드 | 서버 연결 |
| C → S | `Surrender` | nil | 임시 항복 요청. 경기 중 3번 키 | 서버 연결 |
| C → S | `Movement` | MovementRequest | 이동 상태와 방향 | 계약만 |
| C → S | `FireShot` | FireRequest | aimDirection으로 발사 요청 | 계약만 |
| C → S | `Reload` | nil | 장전 요청 | 계약만 |
| S → C | `ShotFired` | Projectile | 탄환 ID, 발사자, 원점, 방향, 탄환 능력치 | 계약만 |
| S → C | `ProjectileImpact` | HitResult | 탄환 ID와 충돌 위치, 선택적 대상, 피해량 | 계약만 |
| S → C | `HitConfirmed` | HitResult | 발사자에게 명중 결과 표시 | 계약만 |
| S → C | `WeaponState` | WeaponState | 무기 ID, 잔탄, 장전 여부 | 계약만 |
| S → C | `PlayerState` | PlayerState | 팀, 체력·이동 능력치, 무기 ID, 보유 증강 | 계약만 |
| S → C | `AugmentOffer` | AugmentOffer | 제안 ID, 라운드 번호, 후보 목록 | 계약만 |
| C → S | `SelectAugment` | AugmentSelection | offerId와 augmentId로 선택 요청 | 계약만 |
| S → C | `InventoryState` | Inventory | 보유·장착 아이템과 재화 | 계약만 |

> **경기 퇴장 주의** — 현재 어댑터의 `match.leave`는 `LeaveQueue`다. 경기 중 접속 종료는 서버의 `PlayerRemoving`이 감지한다. 경기에서 로비로 자발적으로 돌아가는 전용 요청은 아직 없다. 3번은 공통 기권 요청이고 4번은 Mock 전용 이탈 시뮬레이션이다.

## 패자 증강 연동 기준

첫 판은 선택 없이 시작한다. 라운드가 끝나면 양쪽에 점수와 winner·loser가 포함된 RoundEnd를 보낸다. 3승이면 바로 MatchEnd로 전환한다. 그 외에는 완료된 라운드 번호와 loser를 유지한 AugmentSelection을 양쪽에 보내고, 패자에게만 같은 roundNumber의 AugmentOffer를 보낸다. 선택 승인 후 PlayerState를 갱신하고 다음 번호의 Countdown과 Fighting을 보낸다. 승자는 별도 입력 없이 대기한다.

## 구현 전에 합의할 데이터

| 문제 | 현재 계약 | 합의할 내용 |
| --- | --- | --- |
| 라운드 시작 | `MatchState.round`는 생략 가능 | 현재는 참가자가 살아 있고 Fighting이면 round 없이도 이동한다. 점수·라운드 번호를 언제부터 항상 보낼지 정한다. |
| 증강 적용 확인 | `AugmentOffer.choices`에는 ID와 레벨만 있음 | 레벨이 선택 전인지 적용 후인지, 이름·등급의 출처, 거절 시 재선택 방법을 정한다. |
| 연사·장전 증강 | `WeaponState`에 최종 연사 간격과 장전 시간이 없음 | 서버 계산값을 어떤 상태에 포함할지 합의한다. |
| 탄환 제거 | `HitResult.targetId`는 생략 가능 | 벽 충돌과 맵 밖 소멸을 어떻게 전달할지, 빗나간 탄환을 언제 제거할지 정한다. |
| 경기 종료 | `RoundState.winner`로 승자 전달 가능 | 일반 승리·항복·접속 종료를 화면에서 구분할 종료 사유와 자발적 퇴장 정책을 정한다. |

새 필드가 필요하면 양쪽이 합의한 뒤 공용 타입, 이벤트, 인터페이스, Mock, 실제 어댑터와 서버 처리 코드를 함께 점검한다.
