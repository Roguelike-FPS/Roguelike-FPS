--!strict
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local CameraController = {}

local NORMAL_FOV = 75
local SLIDE_FOV = 83
local SLIDE_OFFSET = Vector3.new(0, -0.95, 0)
local RENDER_STEP = "DuelCamera"

function CameraController.new(player: Player)
	local previousMode = player.CameraMode
	local previousMouseIcon = UserInputService.MouseIconEnabled
	local previousMinZoom = player.CameraMinZoomDistance
	local sliding = false
	local combatMode = true
	local offset = Vector3.zero
	local lastHumanoid: Humanoid? = nil
	local initialFov = if workspace.CurrentCamera then workspace.CurrentCamera.FieldOfView else NORMAL_FOV

	player.CameraMode = Enum.CameraMode.LockFirstPerson
	UserInputService.MouseIconEnabled = false

	RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Camera.Value - 1, function(dt)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid ~= lastHumanoid then
			if lastHumanoid then
				lastHumanoid.CameraOffset = Vector3.zero
			end
			lastHumanoid = humanoid
			offset = Vector3.zero
		end
		local blend = 1 - math.exp(-14 * dt)
		if humanoid then
			local target = if sliding and humanoid.Health > 0 then SLIDE_OFFSET else Vector3.zero
			offset = offset:Lerp(target, blend)
			humanoid.CameraOffset = offset
		end
		local camera = workspace.CurrentCamera
		if camera then
			local targetFov = if sliding then SLIDE_FOV else NORMAL_FOV
			camera.FieldOfView += (targetFov - camera.FieldOfView) * blend
		end
	end)

	return {
		setCombatMode = function(value: boolean)
			combatMode = value
			player.CameraMode = if value then Enum.CameraMode.LockFirstPerson else Enum.CameraMode.Classic
			player.CameraMinZoomDistance = if value then previousMinZoom else math.min(6, player.CameraMaxZoomDistance)
			UserInputService.MouseIconEnabled = not value
			if not combatMode then
				sliding = false
			end
		end,
		setSliding = function(value: boolean)
			sliding = value and combatMode
		end,
		destroy = function()
			RunService:UnbindFromRenderStep(RENDER_STEP)
			player.CameraMode = previousMode
			player.CameraMinZoomDistance = previousMinZoom
			UserInputService.MouseIconEnabled = previousMouseIcon
			if lastHumanoid then
				lastHumanoid.CameraOffset = Vector3.zero
			end
			if workspace.CurrentCamera then
				workspace.CurrentCamera.FieldOfView = initialFov
			end
		end,
	}
end

return CameraController
