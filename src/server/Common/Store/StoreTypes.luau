--!strict
-- 서버끼리 나누는 상태의 유일한 통로. 실제 구현은 MemoryStoreBackend, 테스트는 Tests/Fakes/FakeStore.
-- 모든 메서드는 오류를 던지지 않는다(실패하면 false / nil / {}).
-- QueueEntry는 여기서 정의한다(Common은 Lobby에 의존할 수 없음: 경기 장소에는 Lobby가 없다).
export type QueueEntry = { userId: number, jobId: string, joinedAt: number, claimedBy: string? }
export type Assignment = { userId: number, serverId: string, matchId: string }
export type Kind = "Match" | "Room" | "PendingJoin" | "Restore"
export type RoomRegistration = { hostId: number, jobId: string }
export type PendingJoin = { code: string, jobId: string }
export type RoomRestore = { code: string, hostId: number, guestId: number, mapId: string }

export type Store = {
	queuePut: (self: Store, entry: QueueEntry, ttl: number) -> (),
	queueRefresh: (self: Store, userId: number, ttl: number) -> boolean,
	queueOldest: (self: Store, limit: number) -> { QueueEntry },
	queueClaim: (self: Store, userId: number, matchId: string) -> boolean,
	queueUnclaim: (self: Store, userId: number, matchId: string) -> (),
	queueRemoveIfUnclaimed: (self: Store, userId: number) -> boolean,
	queueDelete: (self: Store, userId: number) -> (),
	tryLock: (self: Store, name: string, owner: string, ttl: number) -> boolean,
	inboxPush: (self: Store, jobId: string, assignment: Assignment, ttl: number) -> (),
	inboxTake: (self: Store, jobId: string) -> { Assignment },
	put: (self: Store, kind: Kind, key: string, value: any, ttl: number) -> (),
	putIfAbsent: (self: Store, kind: Kind, key: string, value: any, ttl: number) -> boolean,
	get: (self: Store, kind: Kind, key: string) -> any?,
	delete: (self: Store, kind: Kind, key: string) -> (),
}

return {}
