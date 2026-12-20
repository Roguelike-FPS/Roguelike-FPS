--!strict
-- 클라이언트와 서버가 함께 사용하는 데이터 계약.

export type PlayerId = number
export type Team = "A" | "B"
export type Element = "None" | "Ice" | "Fire" | "Poison"
export type Rarity = "Common" | "Rare" | "Epic" | "Legendary"

export type PlayerStats = {
	health: number,
	maxHealth: number,
	moveSpeed: number,
	jumpPower: number,
}

export type PlayerState = {
	playerId: PlayerId,
	team: Team?,
	stats: PlayerStats,
	weaponId: string,
	augments: { OwnedAugment },
}

export type Weapon = {
	id: string,
	damage: number,
	fireInterval: number,
	magazineSize: number,
	reloadTime: number,
	projectile: ProjectileStats,
}

export type WeaponState = {
	weaponId: string,
	ammo: number,
	reloading: boolean,
}

export type ProjectileStats = {
	speed: number,
	radius: number,
	count: number,
	element: Element,
}

export type Projectile = {
	id: string,
	shooterId: PlayerId,
	origin: Vector3,
	direction: Vector3,
	stats: ProjectileStats,
}

export type FireRequest = {
	aimDirection: Vector3,
}

export type HitResult = {
	projectileId: string,
	position: Vector3,
	targetId: PlayerId?,
	damage: number,
}

export type MovementState = "Idle" | "Moving" | "Jumping" | "Sliding"

export type MovementRequest = {
	state: MovementState,
	direction: Vector3,
}

export type AugmentEffect = {
	stat: string,
	amount: number,
}

export type Augment = {
	id: string,
	name: string,
	rarity: Rarity,
	maxLevel: number,
	weight: number,
	effects: { AugmentEffect },
}

export type OwnedAugment = {
	id: string,
	level: number,
}

export type AugmentOffer = {
	id: string,
	roundNumber: number,
	choices: { OwnedAugment },
}

export type AugmentSelection = {
	offerId: string,
	augmentId: string,
}

export type MatchPhase = "Waiting" | "Countdown" | "Fighting" | "RoundEnd" | "AugmentSelection" | "MatchEnd"

export type MatchState = {
	id: string,
	mapId: string,
	players: { PlayerId },
	phase: MatchPhase,
	round: RoundState?,
}

export type RoundState = {
	number: number,
	score: { A: number, B: number },
	remainingTime: number?,
	winner: PlayerId?,
	loser: PlayerId?,
}

export type Room = {
	id: string,
	hostId: PlayerId,
	players: { PlayerId },
	isPublic: boolean,
	-- 로비 흐름 추가 (2026-12-20): id는 6자리 방 코드
	mapId: string?,
	status: RoomStatus?,
}

export type Inventory = {
	ownedItems: { string },
	equippedItems: { string },
	currency: number,
}

export type Map = {
	id: string,
	spawnA: Vector3,
	spawnB: Vector3,
	boundsMin: Vector3,
	boundsMax: Vector3,
}

-- 로비 흐름 추가 (2026-12-20)
export type RoomStatus = "Open" | "Starting"

export type QueueStatus = "Idle" | "Searching" | "Found" | "Teleporting" | "Failed"

export type QueueState = {
	status: QueueStatus,
	elapsed: number?,
	reason: string?,
}

export type RoomNoticeKind = "JoinFailed" | "Closed" | "WaitingForHost"

export type RoomNoticeReason = "NotFound" | "Full" | "MoveFailed" | "HostLeft" | "HostTimeout"

export type RoomNotice = {
	kind: RoomNoticeKind,
	reason: RoomNoticeReason?,
}

export type MapInfo = {
	id: string,
	name: string,
	thumbnail: string,
}

return {}
