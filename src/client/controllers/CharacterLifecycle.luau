--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Interfaces = require(Shared:WaitForChild("Interfaces"))
local Types = require(Shared:WaitForChild("Types"))

local CharacterLifecycle = {}

function CharacterLifecycle.new(
	player: Player,
	playerState: Interfaces.ClientEvent<Types.PlayerState>,
	onChanged: (alive: boolean, died: boolean) -> (),
	onCharacterChanged: () -> ()
)
	local character: Model? = nil
	local humanoid: Humanoid? = nil
	local networkAlive = true
	local reportedDead = false
	local generation = 0
	local healthConnection: RBXScriptConnection? = nil

	local function notify()
		local ready = humanoid ~= nil and humanoid.Parent ~= nil
		local dead = not networkAlive or (ready and (humanoid :: Humanoid).Health <= 0)
		local died = dead and not reportedDead
		reportedDead = dead
		onChanged(ready and not dead, died)
	end

	local function detach()
		generation += 1
		if healthConnection then
			healthConnection:Disconnect()
			healthConnection = nil
		end
		character = nil
		humanoid = nil
	end

	local function bind(nextCharacter: Model)
		detach()
		character = nextCharacter
		onCharacterChanged()
		notify()
		local currentGeneration = generation
		local found = nextCharacter:WaitForChild("Humanoid", 10)
		if currentGeneration ~= generation or player.Character ~= nextCharacter or not found or not found:IsA("Humanoid") then
			return
		end
		humanoid = found
		healthConnection = found.HealthChanged:Connect(notify)
		notify()
	end

	local added = player.CharacterAdded:Connect(bind)
	local removing = player.CharacterRemoving:Connect(function(removed)
		if character == removed then
			detach()
			onCharacterChanged()
			notify()
		end
	end)
	local disconnectPlayer = playerState.subscribe(function(state)
		if state.playerId == player.UserId then
			networkAlive = state.stats.health > 0
			notify()
		end
	end)
	if player.Character then
		task.spawn(bind, player.Character)
	end

	return {
		destroy = function()
			added:Disconnect()
			removing:Disconnect()
			disconnectPlayer()
			detach()
		end,
	}
end

return CharacterLifecycle
