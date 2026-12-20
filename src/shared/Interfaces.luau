--!strict
-- Features depend on these contracts. RemoteEvent is an implementation detail.
local Types = require(script.Parent.Types)

export type Disconnect = () -> ()

export type ClientCommand<T> = {
	send: (payload: T) -> (),
}

export type ClientEvent<T> = {
	subscribe: (callback: (payload: T) -> ()) -> Disconnect,
}

export type ServerCommand<T> = {
	subscribe: (callback: (player: Player, payload: T) -> ()) -> Disconnect,
}

export type ServerEvent<T> = {
	send: (player: Player, payload: T) -> (),
	broadcast: (payload: T) -> (),
}

export type ClientCombat = {
	fire: ClientCommand<Types.FireRequest>,
	reload: ClientCommand<nil>,
	projectile: ClientEvent<Types.Projectile>,
	impact: ClientEvent<Types.HitResult>,
	hit: ClientEvent<Types.HitResult>,
	weapon: ClientEvent<Types.WeaponState>,
}

export type ServerCombat = {
	fire: ServerCommand<Types.FireRequest>,
	reload: ServerCommand<nil>,
	projectile: ServerEvent<Types.Projectile>,
	impact: ServerEvent<Types.HitResult>,
	hit: ServerEvent<Types.HitResult>,
	weapon: ServerEvent<Types.WeaponState>,
}

export type ClientNetwork = {
	combat: ClientCombat,
	movement: ClientCommand<Types.MovementRequest>,
	player: ClientEvent<Types.PlayerState>,
	augment: {
		select: ClientCommand<Types.AugmentSelection>,
		offer: ClientEvent<Types.AugmentOffer>,
	},
	match: {
		join: ClientCommand<nil>,
		leave: ClientCommand<nil>,
		state: ClientEvent<Types.MatchState>,
		-- 로비 흐름 추가 (2026-12-20)
		queue: ClientEvent<Types.QueueState>?,
		surrender: ClientCommand<nil>?, -- 임시: 라운드 설계 후 제거
	},
	room: {
		create: ClientCommand<boolean>,
		join: ClientCommand<string>,
		leave: ClientCommand<nil>,
		state: ClientEvent<Types.Room?>,
		-- 로비 흐름 추가 (2026-12-20)
		selectMap: ClientCommand<string>?,
		start: ClientCommand<nil>?,
		notice: ClientEvent<Types.RoomNotice>?,
	},
	inventory: ClientEvent<Types.Inventory>,
}

export type ServerNetwork = {
	combat: ServerCombat,
	movement: ServerCommand<Types.MovementRequest>,
	player: ServerEvent<Types.PlayerState>,
	augment: {
		select: ServerCommand<Types.AugmentSelection>,
		offer: ServerEvent<Types.AugmentOffer>,
	},
	match: {
		join: ServerCommand<nil>,
		leave: ServerCommand<nil>,
		state: ServerEvent<Types.MatchState>,
		-- 로비 흐름 추가 (2026-12-20)
		queue: ServerEvent<Types.QueueState>?,
		surrender: ServerCommand<nil>?, -- 임시: 라운드 설계 후 제거
	},
	room: {
		create: ServerCommand<boolean>,
		join: ServerCommand<string>,
		leave: ServerCommand<nil>,
		state: ServerEvent<Types.Room?>,
		-- 로비 흐름 추가 (2026-12-20)
		selectMap: ServerCommand<string>?,
		start: ServerCommand<nil>?,
		notice: ServerEvent<Types.RoomNotice>?,
	},
	inventory: ServerEvent<Types.Inventory>,
}

return {}
