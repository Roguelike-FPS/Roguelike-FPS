--!strict
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local CameraController = {}

local NORMAL_FOV = 75
local SLIDE_FOV = 83
local SLIDE_OFFSET = Vector3.new(0, -0.95, 0)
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
	local previousMinZoom = player.CameraMinZoomDistance
	local sliding = false
	local combatMode = true
	local spectatorId: number? = nil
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
			player.CameraMode = if value then Enum.CameraMode.LockFirstPerson else Enum.CameraMode.Classic
			player.CameraMinZoomDistance = if value then previousMinZoom else math.min(6, player.CameraMaxZoomDistance)
			UserInputService.MouseIconEnabled = not value
			if not combatMode then
				sliding = false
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
			player.CameraMinZoomDistance = previousMinZoom
			UserInputService.MouseIconEnabled = previousMouseIcon
			if lastHumanoid then
				lastHumanoid.CameraOffset = Vector3.zero
			end
			local camera = workspace.CurrentCamera
			if camera then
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
