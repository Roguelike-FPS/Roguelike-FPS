--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Interfaces = require(Shared:WaitForChild("Interfaces"))
local Types = require(Shared:WaitForChild("Types"))

local MovementController = {}

local SLIDE_DURATION = 0.8
local SLIDE_COOLDOWN = 0.7
local SLIDE_SPEED_MULTIPLIER = 1.8
local DIRECTION_UPDATE_INTERVAL = 0.1
local RENDER_STEP = "DuelMovement"

local function grounded(humanoid: Humanoid): boolean
	return humanoid.FloorMaterial ~= Enum.Material.Air
end

function MovementController.new(
	player: Player,
	movement: Interfaces.ClientCommand<Types.MovementRequest>,
	playerState: Interfaces.ClientEvent<Types.PlayerState>,
	onSlideChanged: (boolean) -> ()
)
	local humanoid: Humanoid? = nil
	local baseSpeed = 16
	local jumpPower = 50
	local slideRemaining = 0
	local cooldownRemaining = 0
	local slideDirection = Vector3.zero
	local lastState: Types.MovementState? = nil
	local lastDirection = Vector3.zero
	local updateElapsed = 0
	local destroyed = false
	local enabled = true

	local function stopSlide()
		if slideRemaining > 0 then
			cooldownRemaining = SLIDE_COOLDOWN
			onSlideChanged(false)
		end
		slideRemaining = 0
		if humanoid then
			humanoid.WalkSpeed = if enabled then baseSpeed else 0
		end
	end

	local function applyStats()
		if humanoid then
			if slideRemaining == 0 then
				humanoid.WalkSpeed = if enabled then baseSpeed else 0
			end
			humanoid.UseJumpPower = true
			humanoid.JumpPower = if enabled then jumpPower else 0
		end
	end

	local function reset()
		stopSlide()
		cooldownRemaining = 0
		slideDirection = Vector3.zero
		lastState = nil
		lastDirection = Vector3.zero
		updateElapsed = 0
		applyStats()
	end

	local function bindCharacter(character: Model)
		local nextHumanoid = character:WaitForChild("Humanoid")
		if destroyed or player.Character ~= character or not nextHumanoid:IsA("Humanoid") then
			return
		end
		stopSlide()
		humanoid = nextHumanoid
		reset()
	end

	local disconnectPlayer = playerState.subscribe(function(state)
		if state.playerId ~= player.UserId then
			return
		end
		baseSpeed = math.max(0, state.stats.moveSpeed)
		jumpPower = math.max(0, state.stats.jumpPower)
		if baseSpeed == 0 then
			stopSlide()
		end
		applyStats()
	end)

	local characterAdded = player.CharacterAdded:Connect(bindCharacter)
	local characterRemoving = player.CharacterRemoving:Connect(function()
		stopSlide()
		humanoid = nil
	end)

	local context = Instance.new("InputContext")
	context.Name = "DuelMovementInput"
	local slideAction = Instance.new("InputAction")
	slideAction.Name = "Slide"
	slideAction.Type = Enum.InputActionType.Bool
	slideAction.Parent = context
	for _, key in { Enum.KeyCode.LeftControl, Enum.KeyCode.C } do
		local binding = Instance.new("InputBinding")
		binding.KeyCode = key
		binding.Parent = slideAction
	end
	context.Parent = player:WaitForChild("PlayerScripts")

	local slidePressed = slideAction.Pressed:Connect(function()
		local current = humanoid
		if not enabled or not current or current.Health <= 0 or not grounded(current)
			or current.MoveDirection.Magnitude < 0.1 or baseSpeed == 0
			or slideRemaining > 0 or cooldownRemaining > 0
			or UserInputService:GetFocusedTextBox() then
			return
		end
		slideDirection = current.MoveDirection.Unit
		slideRemaining = SLIDE_DURATION
		onSlideChanged(true)
	end)

	local function publish(state: Types.MovementState, direction: Vector3, dt: number)
		updateElapsed += dt
		local changed = (direction - lastDirection).Magnitude > 0.05
		if state == lastState and (not changed or updateElapsed < DIRECTION_UPDATE_INTERVAL) then
			return
		end
		lastState = state
		lastDirection = direction
		updateElapsed = 0
		movement.send({ state = state, direction = direction })
	end

	RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Input.Value + 1, function(dt)
		local current = humanoid
		if not current or current.Health <= 0 then
			stopSlide()
			return
		end
		if not enabled then
			current:Move(Vector3.zero, false)
			current.Jump = false
			return
		end
		cooldownRemaining = math.max(0, cooldownRemaining - dt)
		local onGround = grounded(current)
		if slideRemaining > 0 then
			if slideRemaining <= dt or not onGround or current.Jump then
				stopSlide()
			else
				slideRemaining -= dt
				current.WalkSpeed = baseSpeed * (1 + (SLIDE_SPEED_MULTIPLIER - 1) * slideRemaining / SLIDE_DURATION)
				current:Move(slideDirection, false)
				publish("Sliding", slideDirection, dt)
				return
			end
		end

		local direction = current.MoveDirection
		local state: Types.MovementState = if not onGround then "Jumping"
			elseif direction.Magnitude > 0.05 then "Moving" else "Idle"
		publish(state, direction, dt)
	end)

	if player.Character then
		task.spawn(bindCharacter, player.Character)
	end

	return {
		reset = reset,
		setEnabled = function(value: boolean)
			if enabled == value then
				return
			end
			enabled = value
			context.Enabled = value
			stopSlide()
			applyStats()
			if value then
				lastState = nil
			else
				publish("Idle", Vector3.zero, 0)
			end
		end,
		destroy = function()
			destroyed = true
			enabled = true
			stopSlide()
			applyStats()
			RunService:UnbindFromRenderStep(RENDER_STEP)
			disconnectPlayer()
			slidePressed:Disconnect()
			characterAdded:Disconnect()
			characterRemoving:Disconnect()
			context:Destroy()
		end,
	}
end

return MovementController
