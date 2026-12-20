--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Interfaces = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Interfaces"))
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))

local CombatHud = {}

function CombatHud.new(playerGui: PlayerGui, weapon: Interfaces.ClientEvent<Types.WeaponState>, hit: Interfaces.ClientEvent<Types.HitResult>)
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

	local marker = Instance.new("TextLabel")
	marker.Name = "HitMarker"
	marker.AnchorPoint = crosshair.AnchorPoint
	marker.Position = crosshair.Position
	marker.Size = crosshair.Size
	marker.BackgroundTransparency = 1
	marker.Text = "×"
	marker.Font = Enum.Font.GothamBold
	marker.TextSize = 32
	marker.TextColor3 = Color3.fromRGB(255, 124, 105)
	marker.TextStrokeTransparency = 0.35
	marker.Visible = false
	marker.ZIndex = 2
	marker.Parent = gui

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
	local hideTask: thread? = nil
	local function reset()
		if hideTask then
			task.cancel(hideTask)
			hideTask = nil
		end
		marker.Visible = false
	end
	local disconnectHit = hit.subscribe(function(result)
		if result.targetId == nil or result.damage <= 0 then
			return
		end
		reset()
		marker.Visible = true
		hideTask = task.delay(0.2, function()
			hideTask = nil
			marker.Visible = false
		end)
	end)
	return {
		reset = reset,
		destroy = function()
			disconnect()
			disconnectHit()
			reset()
			gui:Destroy()
		end,
	}
end

return CombatHud
