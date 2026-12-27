--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Interfaces = require(Shared:WaitForChild("Interfaces"))
local Types = require(Shared:WaitForChild("Types"))
local Net = require(Shared:WaitForChild("Net"))

export type Request = { name: Net.EventName, payload: unknown }

export type Responses = {
	projectile: (Types.Projectile) -> (),
	impact: (Types.HitResult) -> (),
	hit: (Types.HitResult) -> (),
	weapon: (Types.WeaponState) -> (),
	player: (Types.PlayerState) -> (),
	augmentOffer: (Types.AugmentOffer) -> (),
	match: (Types.MatchState) -> (),
	room: (Types.Room?) -> (),
	inventory: (Types.Inventory) -> (),
}

export type Mock = {
	network: Interfaces.ClientNetwork,
	requests: { Request },
	emit: Responses,
	clearRequests: () -> (),
}

local MockNetwork = {}

local function signal<T>(): (Interfaces.ClientEvent<T>, (T) -> ())
	local listeners: { [number]: (T) -> () } = {}
	local nextId = 0
	return {
		subscribe = function(callback: (T) -> ())
			nextId += 1
			local id = nextId
			listeners[id] = callback
			return function()
				listeners[id] = nil
			end
		end,
	}, function(payload: T)
		for id, callback in table.clone(listeners) do
			if listeners[id] then
				callback(payload)
			end
		end
	end
end

local function command<T>(requests: { Request }, name: Net.EventName): Interfaces.ClientCommand<T>
	return {
		send = function(payload: T)
			table.insert(requests, { name = name, payload = payload })
		end,
	}
end

function MockNetwork.new(): Mock
	local requests: { Request } = {}
	local projectile: Interfaces.ClientEvent<Types.Projectile>, emitProjectile: (Types.Projectile) -> () = signal()
	local impact: Interfaces.ClientEvent<Types.HitResult>, emitImpact: (Types.HitResult) -> () = signal()
	local hit: Interfaces.ClientEvent<Types.HitResult>, emitHit: (Types.HitResult) -> () = signal()
	local weapon: Interfaces.ClientEvent<Types.WeaponState>, emitWeapon: (Types.WeaponState) -> () = signal()
	local player: Interfaces.ClientEvent<Types.PlayerState>, emitPlayer: (Types.PlayerState) -> () = signal()
	local offer: Interfaces.ClientEvent<Types.AugmentOffer>, emitOffer: (Types.AugmentOffer) -> () = signal()
	local match: Interfaces.ClientEvent<Types.MatchState>, emitMatch: (Types.MatchState) -> () = signal()
	local room: Interfaces.ClientEvent<Types.Room?>, emitRoom: (Types.Room?) -> () = signal()
	local inventory: Interfaces.ClientEvent<Types.Inventory>, emitInventory: (Types.Inventory) -> () = signal()

	local network: Interfaces.ClientNetwork = {
		combat = {
			fire = command(requests, "FireShot"),
			reload = command(requests, "Reload"),
			projectile = projectile,
			impact = impact,
			hit = hit,
			weapon = weapon,
		},
		movement = command(requests, "Movement"),
		player = player,
		augment = {
			select = command(requests, "SelectAugment"),
			offer = offer,
		},
		match = {
			join = command(requests, "JoinQueue"),
			leave = command(requests, "LeaveQueue"),
			surrender = command(requests, "Surrender"),
			state = match,
		},
		room = {
			create = command(requests, "CreateRoom"),
			join = command(requests, "JoinRoom"),
			leave = command(requests, "LeaveRoom"),
			state = room,
		},
		inventory = inventory,
	}

	return {
		network = network,
		requests = requests,
		emit = {
			projectile = emitProjectile,
			impact = emitImpact,
			hit = emitHit,
			weapon = emitWeapon,
			player = emitPlayer,
			augmentOffer = emitOffer,
			match = emitMatch,
			room = emitRoom,
			inventory = emitInventory,
		},
		clearRequests = function()
			table.clear(requests)
		end,
	}
end

return MockNetwork
