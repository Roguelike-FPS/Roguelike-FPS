--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Interfaces = require(Shared:WaitForChild("Interfaces"))
local Types = require(Shared:WaitForChild("Types"))
local CameraController = require(script.Parent.controllers.CameraController)
local AimController = require(script.Parent.controllers.AimController)
local MovementController = require(script.Parent.controllers.MovementController)
local CombatController = require(script.Parent.controllers.CombatController)
local CharacterLifecycle = require(script.Parent.controllers.CharacterLifecycle)
local MatchController = require(script.Parent.controllers.MatchController)
local AugmentController = require(script.Parent.controllers.AugmentController)
local CombatEffects = require(script.Parent.services.CombatEffects)
local CombatHud = require(script.Parent.ui.CombatHud)

local ClientSession = {}

function ClientSession.new(player: Player, network: Interfaces.ClientNetwork, resolveSpectator: ((number) -> Humanoid?)?)
	local camera = CameraController.new(player, resolveSpectator)
	local aim = AimController.new(player)
	local disconnectShot = network.combat.projectile.subscribe(function(projectile)
		if projectile.shooterId == player.UserId then
			aim.showShot(projectile.direction)
		end
	end)
	local movement = MovementController.new(player, network.movement, network.player, camera.setSliding)
	local combat = CombatController.new(network.combat, aim.getDirection)
	local effects = CombatEffects.new(player, network.combat)
	local hud = CombatHud.new(player:WaitForChild("PlayerGui") :: PlayerGui, network.combat.weapon, network.combat.hit)
	local state: Types.MatchState? = nil
	local roundKey: string? = nil
	local alive = false
	local eliminated = false

	local function updateControls()
		local current = state
		local inMatch = current ~= nil and table.find(current.players, player.UserId) ~= nil
		local enabled = inMatch and current ~= nil and current.phase == "Fighting" and alive and not eliminated
		movement.setEnabled(enabled)
		combat.setEnabled(enabled)
		camera.setCombatMode(enabled)
		aim.setEnabled(enabled)
		local spectator: number? = nil
		if inMatch and current and current.phase ~= "Countdown" and current.phase ~= "Waiting" and (not alive or eliminated) then
			for _, playerId in current.players do
				if playerId ~= player.UserId then
					spectator = playerId
					break
				end
			end
		end
		camera.setSpectator(spectator)
	end

	local function resetControllers()
		movement.reset()
		camera.reset()
		effects.reset()
		hud.reset()
	end

	local match = MatchController.new(network, function(nextState)
		local key = if nextState.phase == "Waiting" then nil
			elseif nextState.round then nextState.id .. ":" .. tostring(nextState.round.number) else nextState.id
		if key ~= roundKey or (state and state.phase == "MatchEnd" and nextState.phase == "Fighting") then
			roundKey = key
			eliminated = false
			resetControllers()
		end
		state = nextState
		updateControls()
	end)
	local augment = AugmentController.new(player.UserId, network)
	local lifecycle = CharacterLifecycle.new(player, network.player, function(readyAlive, died)
		alive = readyAlive
		if died and roundKey then
			eliminated = true
			resetControllers()
		end
		updateControls()
	end, resetControllers)
	updateControls()

	return {
		match = match,
		augment = augment,
		destroy = function()
			lifecycle.destroy()
			match.destroy()
			augment.destroy()
			movement.destroy()
			combat.destroy()
			disconnectShot()
			aim.destroy()
			effects.destroy()
			hud.destroy()
			camera.destroy()
		end,
	}
end

return ClientSession
