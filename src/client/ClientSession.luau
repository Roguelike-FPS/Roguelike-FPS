--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Interfaces = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Interfaces"))
local CameraController = require(script.Parent.controllers.CameraController)
local MovementController = require(script.Parent.controllers.MovementController)
local CombatController = require(script.Parent.controllers.CombatController)
local MatchController = require(script.Parent.controllers.MatchController)
local AugmentController = require(script.Parent.controllers.AugmentController)
local CombatEffects = require(script.Parent.services.CombatEffects)
local CombatHud = require(script.Parent.ui.CombatHud)

local ClientSession = {}

function ClientSession.new(player: Player, network: Interfaces.ClientNetwork)
	local camera = CameraController.new(player)
	local movement = MovementController.new(player, network.movement, network.player, camera.setSliding)
	local combat = CombatController.new(network.combat)
	local effects = CombatEffects.new(player, network.combat)
	local hud = CombatHud.new(player:WaitForChild("PlayerGui") :: PlayerGui, network.combat.weapon)
	local match = MatchController.new(player.UserId, network, function(enabled)
		movement.setEnabled(enabled)
		combat.setEnabled(enabled)
		camera.setCombatMode(enabled)
	end)
	local augment = AugmentController.new(player.UserId, network)

	return {
		match = match,
		augment = augment,
		destroy = function()
			match.destroy()
			augment.destroy()
			movement.destroy()
			combat.destroy()
			effects.destroy()
			hud.destroy()
			camera.destroy()
		end,
	}
end

return ClientSession
