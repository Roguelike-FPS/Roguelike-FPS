--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Interfaces = require(Shared:WaitForChild("Interfaces"))
local Types = require(Shared:WaitForChild("Types"))

local MatchController = {}

function MatchController.new(playerId: Types.PlayerId, network: Interfaces.ClientNetwork, onCombatEnabled: (boolean) -> ())
	local state: Types.MatchState? = nil
	local room: Types.Room? = nil
	local queued = false
	local combatEnabled = false
	onCombatEnabled(false)

	local disconnectMatch = network.match.state.subscribe(function(nextState)
		state = nextState
		if nextState.phase ~= "Waiting" then
			queued = false
		end
		local active = nextState.phase == "Fighting" and table.find(nextState.players, playerId) ~= nil
		if combatEnabled ~= active then
			combatEnabled = active
			onCombatEnabled(active)
		end
	end)
	local disconnectRoom = network.room.state.subscribe(function(nextRoom)
		room = nextRoom
	end)

	return {
		getState = function()
			return state
		end,
		getRoom = function()
			return room
		end,
		joinQueue = function()
			if queued or (state and state.phase ~= "Waiting") then
				return
			end
			queued = true
			network.match.join.send(nil)
		end,
		cancelQueue = function()
			if not queued then
				return
			end
			queued = false
			network.match.leave.send(nil)
		end,
		destroy = function()
			disconnectMatch()
			disconnectRoom()
			onCombatEnabled(false)
		end,
	}
end

return MatchController
