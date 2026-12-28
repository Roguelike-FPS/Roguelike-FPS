--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Interfaces = require(Shared:WaitForChild("Interfaces"))
local Types = require(Shared:WaitForChild("Types"))

local MatchController = {}

function MatchController.new(network: Interfaces.ClientNetwork, onStateChanged: (Types.MatchState) -> ())
	local state: Types.MatchState? = nil
	local room: Types.Room? = nil
	local queued = false

	local disconnectMatch = network.match.state.subscribe(function(nextState)
		state = nextState
		if nextState.phase ~= "Waiting" then
			queued = false
		end
		onStateChanged(nextState)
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
		surrender = function()
			local request = network.match.surrender
			if state and (state.phase == "Fighting" or state.phase == "AugmentSelection") and request then
				request.send(nil)
			end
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
		end,
	}
end

return MatchController
