--!strict
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local CameraController = {}

local NORMAL_FOV = 75
local SLIDE_FOV = 83
local SLIDE_OFFSET = Vector3.new(0, -0.95, 0)
local SHOULDER_OFFSET = Vector3.new(2, 0.65, 0)
local COMBAT_DISTANCE = 9
local MOUSE_SENSITIVITY = 0.003
local PITCH_LIMIT = math.rad(80)
local RENDER_STEP = "DuelCamera"

local function findOpponent(playerId: number): Humanoid?
	local opponent = Players:GetPlayerByUserId(playerId)
	local character = opponent and opponent.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

function CameraController.new(player: Player, resolveSpectator: ((number) -> Humanoid?)?)
	local resolve = resolveSpectator or findOpponent
	local previousMode = player.CameraMode
	local previousMouseIcon = UserInputService.MouseIconEnabled
	local previousMouseBehavior = UserInputService.MouseBehavior
	local previousMinZoom = player.CameraMinZoomDistance
	local previousMaxZoom = player.CameraMaxZoomDistance
	local sliding = false
	local combatMode = true
	local spectatorId: number? = nil
	local offset = Vector3.zero
	local lastHumanoid: Humanoid? = nil
	local yaw, pitch = 0, 0
	local aimingCamera: Camera? = nil
	local obstruction = RaycastParams.new()
	obstruction.FilterType = Enum.RaycastFilterType.Exclude
	obstruction.RespectCanCollide = true
	local initialFov = if workspace.CurrentCamera then workspace.CurrentCamera.FieldOfView else NORMAL_FOV

	local function setZoom(minimum: number, maximum: number)
		-- Raise the current ceiling first when the new minimum is farther out.
		player.CameraMaxZoomDistance = math.max(player.CameraMaxZoomDistance, maximum)
		player.CameraMinZoomDistance = minimum
		player.CameraMaxZoomDistance = maximum
	end

	player.CameraMode = Enum.CameraMode.Classic
	setZoom(COMBAT_DISTANCE, COMBAT_DISTANCE)

	RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Camera.Value - 1, function(dt)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid ~= lastHumanoid then
			if lastHumanoid then
				lastHumanoid.CameraOffset = Vector3.zero
			end
			lastHumanoid = humanoid
			offset = Vector3.zero
			obstruction.FilterDescendantsInstances = if character then { character } else {}
		end
		local blend = 1 - math.exp(-14 * dt)
		local camera = workspace.CurrentCamera
		if camera then
			local root = humanoid and humanoid.RootPart
			if combatMode and root and humanoid and humanoid.Health > 0 then
				if aimingCamera ~= camera then
					local look = camera.CFrame.LookVector
					yaw = math.atan2(-look.X, -look.Z)
					pitch = math.clamp(math.asin(look.Y), -PITCH_LIMIT, PITCH_LIMIT)
					aimingCamera = camera
				end
				camera.CameraType = Enum.CameraType.Scriptable
				local capture = not GuiService.MenuIsOpen and UserInputService:GetFocusedTextBox() == nil
				if capture and UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
					local delta = UserInputService:GetMouseDelta()
					yaw -= delta.X * MOUSE_SENSITIVITY
					pitch = math.clamp(pitch - delta.Y * MOUSE_SENSITIVITY, -PITCH_LIMIT, PITCH_LIMIT)
				end
				UserInputService.MouseBehavior = if capture then Enum.MouseBehavior.LockCenter else Enum.MouseBehavior.Default
				UserInputService.MouseIconEnabled = not capture

				local rotation = CFrame.fromOrientation(pitch, yaw, 0)
				local targetOffset = if sliding then SHOULDER_OFFSET + SLIDE_OFFSET else SHOULDER_OFFSET
				offset = offset:Lerp(targetOffset, blend)
				local pivot = root.Position + Vector3.new(0, 1.5 + offset.Y, 0)
				local travel = rotation.RightVector * offset.X - rotation.LookVector * COMBAT_DISTANCE
				local hit = workspace:Raycast(pivot, travel, obstruction)
				local position = if hit then pivot + travel.Unit * math.max(0, hit.Distance - 0.3) else pivot + travel
				camera.CFrame = CFrame.lookAlong(position, rotation.LookVector)
				camera.Focus = CFrame.new(position + rotation.LookVector * COMBAT_DISTANCE)
				camera.FieldOfView += ((if sliding then SLIDE_FOV else NORMAL_FOV) - camera.FieldOfView) * blend
				return
			end
			if spectatorId then
				local opponent = resolve(spectatorId)
				if opponent and opponent.Parent and opponent.Health > 0 and camera.CameraSubject ~= opponent then
					camera.CameraSubject = opponent
				elseif (not opponent or not opponent.Parent or opponent.Health <= 0) and humanoid and camera.CameraSubject ~= humanoid then
					camera.CameraSubject = humanoid
				end
			elseif humanoid and camera.CameraSubject ~= humanoid then
				camera.CameraSubject = humanoid
			end
			local targetFov = if sliding then SLIDE_FOV else NORMAL_FOV
			camera.FieldOfView += (targetFov - camera.FieldOfView) * blend
		end
	end)

	return {
		setCombatMode = function(value: boolean)
			if combatMode == value then
				return
			end
			combatMode = value
			if value then
				setZoom(COMBAT_DISTANCE, COMBAT_DISTANCE)
			else
				setZoom(math.min(6, previousMaxZoom), previousMaxZoom)
			end
			if not combatMode then
				sliding = false
				aimingCamera = nil
				UserInputService.MouseBehavior = Enum.MouseBehavior.Default
				UserInputService.MouseIconEnabled = true
				local camera = workspace.CurrentCamera
				if camera then
					camera.CameraType = Enum.CameraType.Custom
				end
			end
		end,
		setSpectator = function(playerId: number?)
			spectatorId = playerId
		end,
		reset = function()
			sliding = false
			offset = Vector3.zero
			if lastHumanoid then
				lastHumanoid.CameraOffset = Vector3.zero
			end
			if workspace.CurrentCamera then
				workspace.CurrentCamera.FieldOfView = NORMAL_FOV
			end
		end,
		setSliding = function(value: boolean)
			sliding = value and combatMode
		end,
		destroy = function()
			RunService:UnbindFromRenderStep(RENDER_STEP)
			player.CameraMode = previousMode
			setZoom(previousMinZoom, previousMaxZoom)
			UserInputService.MouseIconEnabled = previousMouseIcon
			UserInputService.MouseBehavior = previousMouseBehavior
			if lastHumanoid then
				lastHumanoid.CameraOffset = Vector3.zero
			end
			local camera = workspace.CurrentCamera
			if camera then
				camera.CameraType = Enum.CameraType.Custom
				camera.FieldOfView = initialFov
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				if humanoid then
					camera.CameraSubject = humanoid
				end
			end
		end,
	}
end

return CameraController
