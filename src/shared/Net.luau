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
}

export type EventName = "FireShot" | "Reload" | "Movement" | "SelectAugment" | "JoinQueue" | "LeaveQueue"
	| "CreateRoom" | "JoinRoom" | "LeaveRoom" | "ShotFired" | "ProjectileImpact" | "HitConfirmed" | "WeaponState" | "PlayerState"
	| "AugmentOffer" | "MatchState" | "RoomState" | "InventoryState"

local names: { EventName } = {
	"FireShot", "Reload", "Movement", "SelectAugment", "JoinQueue", "LeaveQueue",
	"CreateRoom", "JoinRoom", "LeaveRoom", "ShotFired", "ProjectileImpact", "HitConfirmed", "WeaponState",
	"PlayerState", "AugmentOffer", "MatchState", "RoomState", "InventoryState",
}

return table.freeze(names)
