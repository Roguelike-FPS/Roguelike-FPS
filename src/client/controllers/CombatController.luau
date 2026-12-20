--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Interfaces = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Interfaces"))
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))

local CombatController = {}

function CombatController.new(combat: Interfaces.ClientCombat, getAimDirection: () -> Vector3?)
	local player = Players.LocalPlayer
	local weapon: Types.WeaponState? = nil
	local enabled = true
	local disconnectWeapon = combat.weapon.subscribe(function(state)
		weapon = state
	end)

	local context = Instance.new("InputContext")
	context.Name = "DuelCombatInput"
	local fire = Instance.new("InputAction")
	fire.Name = "Fire"
	fire.Type = Enum.InputActionType.Bool
	fire.Parent = context
	local fireBinding = Instance.new("InputBinding")
	fireBinding.KeyCode = Enum.KeyCode.MouseLeftButton
	fireBinding.Parent = fire
	local reload = Instance.new("InputAction")
	reload.Name = "Reload"
	reload.Type = Enum.InputActionType.Bool
	reload.Parent = context
	local reloadBinding = Instance.new("InputBinding")
	reloadBinding.KeyCode = Enum.KeyCode.R
	reloadBinding.Parent = reload
	context.Parent = player:WaitForChild("PlayerScripts")

	local function canAct(): boolean
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		return enabled and humanoid ~= nil and humanoid.Health > 0 and UserInputService:GetFocusedTextBox() == nil
	end

	local firePressed = fire.Pressed:Connect(function()
		local state = weapon
		if not canAct() or not state or state.reloading or state.ammo <= 0 then
			return
		end
		local direction = getAimDirection()
		if direction then
			combat.fire.send({ aimDirection = direction })
		end
	end)
	local reloadPressed = reload.Pressed:Connect(function()
		if canAct() and weapon and not weapon.reloading then
			combat.reload.send(nil)
		end
	end)

	return {
		setEnabled = function(value: boolean)
			enabled = value
			context.Enabled = value
		end,
		destroy = function()
			disconnectWeapon()
			firePressed:Disconnect()
			reloadPressed:Disconnect()
			context:Destroy()
		end,
	}
end

return CombatController
