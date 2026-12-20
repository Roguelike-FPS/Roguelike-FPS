--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Interfaces = require(Shared:WaitForChild("Interfaces"))
local Types = require(Shared:WaitForChild("Types"))

local MockPlayerStats = {}

-- Local Studio fixture: mirror positive Mock health to the local Humanoid.
-- Death remains a PlayerState response, so Mock does not kill or spawn real characters.
function MockPlayerStats.start(player: Player, playerState: Interfaces.ClientEvent<Types.PlayerState>)
	local latest: Types.PlayerStats? = nil
	local destroyed = false

	local function apply(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 5)
		local stats = latest
		if destroyed or player.Character ~= character or not stats or not humanoid or not humanoid:IsA("Humanoid") then
			return
		end
		if stats.health > 0 and humanoid.Health > 0 then
			humanoid.MaxHealth = stats.maxHealth
			humanoid.Health = stats.health
		end
	end

	local disconnect = playerState.subscribe(function(state)
		if state.playerId == player.UserId then
			latest = table.clone(state.stats)
			if player.Character then
				task.spawn(apply, player.Character)
			end
			print("[MockStats]", state.stats.health, state.stats.maxHealth, state.stats.moveSpeed, state.stats.jumpPower)
		end
	end)
	local added = player.CharacterAdded:Connect(apply)
	return function()
		destroyed = true
		disconnect()
		added:Disconnect()
	end
end

return MockPlayerStats
