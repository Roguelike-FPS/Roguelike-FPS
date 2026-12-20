--!strict
-- RemoteEvent 이름과 요청/응답 타입은 양쪽 담당자가 함께 관리한다.
local Types = require(script.Parent.Types)

export type ClientRequests = {
	FireShot: Types.FireRequest,
	Reload: nil,
	Movement: Types.MovementRequest,
	SelectAugment: Types.AugmentSelection,
	JoinQueue: nil,
	LeaveQueue: nil,
	CreateRoom: boolean,
	JoinRoom: string,
	LeaveRoom: nil,
	-- 로비 흐름 추가 (2026-12-20)
	SelectRoomMap: string,
	StartRoom: nil,
	Surrender: nil, -- 임시: 라운드 설계 후 제거
}

export type ServerMessages = {
	ShotFired: Types.Projectile,
	ProjectileImpact: Types.HitResult,
	HitConfirmed: Types.HitResult,
	WeaponState: Types.WeaponState,
	PlayerState: Types.PlayerState,
	AugmentOffer: Types.AugmentOffer,
	MatchState: Types.MatchState,
	RoomState: Types.Room?,
	InventoryState: Types.Inventory,
	-- 로비 흐름 추가 (2026-12-20)
	QueueState: Types.QueueState,
	RoomNotice: Types.RoomNotice,
}

export type EventName = "FireShot" | "Reload" | "Movement" | "SelectAugment" | "JoinQueue" | "LeaveQueue"
	| "CreateRoom" | "JoinRoom" | "LeaveRoom" | "ShotFired" | "ProjectileImpact" | "HitConfirmed" | "WeaponState" | "PlayerState"
	| "AugmentOffer" | "MatchState" | "RoomState" | "InventoryState"
	| "SelectRoomMap" | "StartRoom" | "Surrender" | "QueueState" | "RoomNotice"

local names: { EventName } = {
	"FireShot", "Reload", "Movement", "SelectAugment", "JoinQueue", "LeaveQueue",
	"CreateRoom", "JoinRoom", "LeaveRoom", "ShotFired", "ProjectileImpact", "HitConfirmed", "WeaponState",
	"PlayerState", "AugmentOffer", "MatchState", "RoomState", "InventoryState",
	"SelectRoomMap", "StartRoom", "Surrender", "QueueState", "RoomNotice",
}

return table.freeze(names)
