--!strict
local RunService = game:GetService("RunService")

local AimController = {}
local RENDER_STEP = "DuelAim"
local AIM_RANGE = 300
local BARREL_LENGTH = 1.5
local FIRE_POSE_DURATION = 0.12
local FIRE_POSE_RECOVERY = 0.16
local CARRY_DIRECTION = Vector3.new(-0.15, -0.78, -0.6).Unit

local function handGrip(root: BasePart): Vector3
	local character = root.Parent
	local hand = character and (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm"))
	if hand and hand:IsA("BasePart") then
		local grip = hand:FindFirstChild("RightGripAttachment")
		return if grip and grip:IsA("Attachment")
			then grip.WorldPosition
			else hand.CFrame:PointToWorldSpace(Vector3.new(0, -hand.Size.Y * 0.35, 0))
	end
	return root.CFrame:PointToWorldSpace(Vector3.new(0.75, 0.65, -0.25))
end

function AimController.muzzlePosition(root: BasePart, direction: Vector3): Vector3
	return handGrip(root) + direction * BARREL_LENGTH
end

local function barrelFrame(root: BasePart, direction: Vector3): CFrame
	return CFrame.lookAlong(handGrip(root) + direction * BARREL_LENGTH / 2, direction)
end

function AimController.new(player: Player)
	local enabled = false
	local aimedHumanoid: Humanoid? = nil
	local previousAutoRotate = true
	local shotDirection: Vector3? = nil
	local shotUntil = 0
	local armIK: IKControl? = nil
	local handTarget: Attachment? = nil
	local elbowPole: Attachment? = nil
	local shoulder: Attachment? = nil
	local barrel = Instance.new("Part")
	barrel.Name = "DuelAimBarrel"
	barrel.Size = Vector3.new(0.32, 0.38, BARREL_LENGTH)
	barrel.Color = Color3.fromRGB(48, 53, 64)
	barrel.Anchored = true
	barrel.CanCollide = false
	barrel.CanTouch = false
	barrel.CanQuery = false
	barrel.CastShadow = false

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude

	local function detach()
		if armIK then
			armIK:Destroy()
		end
		if handTarget then
			handTarget:Destroy()
		end
		if elbowPole then
			elbowPole:Destroy()
		end
		armIK, handTarget, elbowPole, shoulder = nil, nil, nil, nil
		if aimedHumanoid then
			aimedHumanoid.AutoRotate = previousAutoRotate
			aimedHumanoid = nil
		end
		barrel.Parent = nil
		shotDirection = nil
	end

	local function bindArm(character: Model, humanoid: Humanoid, root: BasePart)
		local upperArm = character:FindFirstChild("RightUpperArm")
		local hand = character:FindFirstChild("RightHand")
		local shoulderAttachment = upperArm and upperArm:FindFirstChild("RightShoulderRigAttachment")
		if not upperArm or not hand or not shoulderAttachment or not shoulderAttachment:IsA("Attachment") then
			return
		end

		local target = Instance.new("Attachment")
		target.Name = "DuelFireHandTarget"
		target.Parent = root
		local pole = Instance.new("Attachment")
		pole.Name = "DuelFireElbowPole"
		pole.Position = Vector3.new(1.8, -0.8, 0.3)
		pole.Parent = root

		local ik = Instance.new("IKControl")
		ik.Name = "DuelFireArm"
		ik.Type = Enum.IKControlType.Position
		ik.ChainRoot = upperArm
		ik.EndEffector = hand
		ik.Target = target
		ik.Pole = pole
		ik.SmoothTime = 0
		ik.Enabled = false
		ik.Parent = humanoid
		armIK, handTarget, elbowPole, shoulder = ik, target, pole, shoulderAttachment
	end

	local function update(samplingShot: boolean): Vector3?
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = humanoid and humanoid.RootPart
		local camera = workspace.CurrentCamera
		if not enabled or not character or not humanoid or humanoid.Health <= 0 or not root or not camera then
			detach()
			return nil
		end
		if aimedHumanoid ~= humanoid then
			detach()
			aimedHumanoid = humanoid
			previousAutoRotate = humanoid.AutoRotate
			humanoid.AutoRotate = false
			params.FilterDescendantsInstances = { character }
			bindArm(character, humanoid, root)
		end

		local look = camera.CFrame.LookVector
		local facing = Vector3.new(look.X, 0, look.Z)
		if facing.Magnitude > 0.001 then
			root.CFrame = CFrame.lookAlong(root.Position, facing.Unit)
		end
		if not samplingShot then
			local carryDirection = root.CFrame:VectorToWorldSpace(CARRY_DIRECTION)
			local direction = carryDirection
			local shot = shotDirection
			local weight = if shot then math.clamp(1 - (os.clock() - shotUntil) / FIRE_POSE_RECOVERY, 0, 1) else 0
			if armIK and handTarget and shoulder then
				if shot and weight > 0 then
					handTarget.WorldPosition = shoulder.WorldPosition + shot * 1.2 - root.CFrame.UpVector * 0.22
					armIK.Weight = weight
					armIK.Enabled = true
				else
					armIK.Enabled = false
				end
			end
			if shot and weight > 0 then
				local blended = carryDirection:Lerp(shot, weight)
				direction = if blended.Magnitude > 0.001 then blended.Unit else shot
			else
				shotDirection = nil
			end
			barrel.CFrame = barrelFrame(root, direction)
			barrel.Parent = workspace
			return nil
		end
		local cameraOrigin = camera.CFrame.Position
		local hit = workspace:Raycast(cameraOrigin, look * AIM_RANGE, params)
		local target = if hit then hit.Position else cameraOrigin + look * AIM_RANGE
		local offset = target - handGrip(root)
		local direction = if offset:Dot(look) > 0.01 then offset.Unit else look
		return direction
	end

	RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Camera.Value + 1, function()
		update(false)
	end)
	return {
		getDirection = function()
			return update(true)
		end,
		showShot = function(direction: Vector3)
			local root = aimedHumanoid and aimedHumanoid.RootPart
			if enabled and root and direction.Magnitude > 0.001 then
				local axis = direction.Unit
				shotDirection = axis
				shotUntil = os.clock() + FIRE_POSE_DURATION
			end
		end,
		setEnabled = function(value: boolean)
			enabled = value
			if not value then
				detach()
			end
		end,
		destroy = function()
			RunService:UnbindFromRenderStep(RENDER_STEP)
			detach()
			barrel:Destroy()
		end,
	}
end

return AimController
