--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Interfaces = require(Shared:WaitForChild("Interfaces"))
local Net = require(Shared:WaitForChild("Net"))

local RemoteClientNetwork = {}

export type ResolveRemote = (Net.EventName) -> RemoteEvent

local function command<T>(resolve: ResolveRemote, name: Net.EventName): Interfaces.ClientCommand<T>
	return {
		send = function(payload: T)
			resolve(name):FireServer(payload)
		end,
	}
end

local function event<T>(resolve: ResolveRemote, name: Net.EventName): Interfaces.ClientEvent<T>
	return {
		subscribe = function(callback: (payload: T) -> ())
			local connection = resolve(name).OnClientEvent:Connect(callback)
			return function()
				connection:Disconnect()
			end
		end,
	}
end

-- Inject the server team's RemoteEvent resolver once the transport location is agreed.
function RemoteClientNetwork.new(resolve: ResolveRemote): Interfaces.ClientNetwork
	return {
		combat = {
			fire = command(resolve, "FireShot"),
			reload = command(resolve, "Reload"),
			projectile = event(resolve, "ShotFired"),
			impact = event(resolve, "ProjectileImpact"),
			hit = event(resolve, "HitConfirmed"),
			weapon = event(resolve, "WeaponState"),
		},
		movement = command(resolve, "Movement"),
		player = event(resolve, "PlayerState"),
		augment = { select = command(resolve, "SelectAugment"), offer = event(resolve, "AugmentOffer") },
		match = { join = command(resolve, "JoinQueue"), leave = command(resolve, "LeaveQueue"), state = event(resolve, "MatchState") },
		room = {
			create = command(resolve, "CreateRoom"),
			join = command(resolve, "JoinRoom"),
			leave = command(resolve, "LeaveRoom"),
			state = event(resolve, "RoomState"),
		},
		inventory = event(resolve, "InventoryState"),
	}
end

return RemoteClientNetwork
