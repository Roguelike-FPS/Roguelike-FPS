local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

-- Studio-only composition root while the client is developed independently.
if RunService:IsStudio() then
	local mock = require(script.mocks.MockSession)
	local MockData = require(script.mocks.MockData)
	local MockSmoke = require(script.mocks.MockSmoke)
	local CameraController = require(script.controllers.CameraController)
	local MovementController = require(script.controllers.MovementController)
	local CombatController = require(script.controllers.CombatController)
	local CombatEffects = require(script.services.CombatEffects)
	local CombatHud = require(script.ui.CombatHud)
	local MockCombat = require(script.mocks.MockCombat)
	local player = Players.LocalPlayer
	local data = MockData.new(player.UserId)

	MockSmoke.run(mock.network, mock, data)
	local camera = CameraController.new(player)
	MovementController.new(player, mock.network.movement, mock.network.player, camera.setSliding)
	mock.emit.player(data.player)
	CombatController.new(mock.network.combat)
	CombatEffects.new(player, mock.network.combat)
	CombatHud.new(player:WaitForChild("PlayerGui") :: PlayerGui, mock.network.combat.weapon)
	MockCombat.start(player, mock, data.weapon, data.projectile)
end
