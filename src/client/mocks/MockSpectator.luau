--!strict
local MockSpectator = {}

-- Local stand-in for the opponent in a single-client Studio test.
function MockSpectator.new(player: Player, opponentId: number)
	local model: Model? = nil
	local humanoid: Humanoid? = nil

	return {
		resolve = function(targetId: number): Humanoid?
			if targetId ~= opponentId then
				return nil
			end
			if humanoid and model and model.Parent then
				return humanoid
			end
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			local position = if root and root:IsA("BasePart") then root.Position else Vector3.new(0, 3, 0)
			local opponent = Instance.new("Model")
			opponent.Name = "MockOpponent"
			local body = Instance.new("Part")
			body.Name = "HumanoidRootPart"
			body.Size = Vector3.new(2, 3, 1)
			body.Anchored = true
			body.CanCollide = false
			body.CanQuery = false
			body.CanTouch = false
			body.Color = Color3.fromRGB(180, 78, 78)
			body.Position = position + Vector3.new(10, 0, -12)
			body.Parent = opponent
			local head = body:Clone()
			head.Name = "Head"
			head.Size = Vector3.new(1.5, 1.5, 1.5)
			head.Position = body.Position + Vector3.new(0, 2.25, 0)
			head.Parent = opponent
			local target = Instance.new("Humanoid")
			target.RequiresNeck = false
			target.Parent = opponent
			opponent.PrimaryPart = body
			opponent.Parent = workspace
			model, humanoid = opponent, target
			return target
		end,
	}
end

return MockSpectator
