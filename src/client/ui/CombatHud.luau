--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Interfaces = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Interfaces"))
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))

local CombatHud = {}

function CombatHud.new(playerGui: PlayerGui, weapon: Interfaces.ClientEvent<Types.WeaponState>)
	local gui = Instance.new("ScreenGui")
	gui.Name = "CombatHud"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.Parent = playerGui

	local crosshair = Instance.new("TextLabel")
	crosshair.Name = "Crosshair"
	crosshair.AnchorPoint = Vector2.new(0.5, 0.5)
	crosshair.Position = UDim2.fromScale(0.5, 0.5)
	crosshair.Size = UDim2.fromOffset(32, 32)
	crosshair.BackgroundTransparency = 1
	crosshair.Text = "+"
	crosshair.TextColor3 = Color3.new(1, 1, 1)
	crosshair.TextStrokeTransparency = 0.35
	crosshair.TextSize = 24
	crosshair.Parent = gui

	local ammo = Instance.new("TextLabel")
	ammo.Name = "Ammo"
	ammo.AnchorPoint = Vector2.new(1, 1)
	ammo.Position = UDim2.new(1, -24, 1, -24)
	ammo.Size = UDim2.fromOffset(220, 48)
	ammo.BackgroundTransparency = 1
	ammo.TextXAlignment = Enum.TextXAlignment.Right
	ammo.Font = Enum.Font.GothamBold
	ammo.TextColor3 = Color3.new(1, 1, 1)
	ammo.TextStrokeTransparency = 0.3
	ammo.TextSize = 24
	ammo.Text = ""
	ammo.Parent = gui

	local disconnect = weapon.subscribe(function(state)
		ammo.Text = if state.reloading then "장전 중..." else string.format("탄약 %d", state.ammo)
	end)
	return {
		destroy = function()
			disconnect()
			gui:Destroy()
		end,
	}
end

return CombatHud
