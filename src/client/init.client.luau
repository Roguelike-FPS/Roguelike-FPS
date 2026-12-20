local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

-- Studio-only composition root while the client is developed independently.
if RunService:IsStudio() then
	local mock = require(script.mocks.MockSession)
	local MockData = require(script.mocks.MockData)
	local MockSmoke = require(script.mocks.MockSmoke)
	local MockCombat = require(script.mocks.MockCombat)
	local MockMatch = require(script.mocks.MockMatch)
	local MockSpectator = require(script.mocks.MockSpectator)
	local MockPlayerStats = require(script.mocks.MockPlayerStats)
	local ClientSession = require(script.ClientSession)
	local UserInputService = game:GetService("UserInputService")
	local player = Players.LocalPlayer
	local data = MockData.new(player.UserId)

	MockSmoke.run(mock.network, mock, data)
	local spectator = MockSpectator.new(player, data.match.players[2])
	local client = ClientSession.new(player, mock.network, spectator.resolve)
	local match, augment = client.match, client.augment
	local opponentId = data.match.players[2]
	local mockCombat = MockCombat.start(player, mock, data.weapon, data.weaponDefinition, opponentId, spectator.resolve)
	MockPlayerStats.start(player, mock.network.player)
	local statusGui = Instance.new("ScreenGui")
	statusGui.Name = "MockMatchHud"
	statusGui.ResetOnSpawn = false
	local status = Instance.new("TextLabel")
	status.Name = "Status"
	status.AnchorPoint = Vector2.new(0.5, 0)
	status.Position = UDim2.new(0.5, 0, 0, 24)
	status.Size = UDim2.new(0.9, 0, 0, 40)
	status.BackgroundColor3 = Color3.fromRGB(25, 29, 40)
	status.BackgroundTransparency = 0.15
	status.TextColor3 = Color3.new(1, 1, 1)
	status.Font = Enum.Font.GothamBold
	status.TextSize = 16
	status.Parent = statusGui
	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MaxSize = Vector2.new(440, 40)
	sizeLimit.Parent = status
	local mockMatch = MockMatch.start(mock, data, mockCombat.reset, function(message)
		status.Text = message
	end)
	statusGui.Parent = player:WaitForChild("PlayerGui")

	-- Studio development controls until the lobby and augment UI are implemented.
	local function selectChoice(index: number)
		local offer = augment.getOffer()
		local choice = offer and offer.choices[index]
		if choice then
			augment.select(choice.id)
		end
	end
	local actions = {
		[Enum.KeyCode.One] = match.joinQueue,
		[Enum.KeyCode.Two] = mockMatch.enter,
		[Enum.KeyCode.Three] = mockMatch.surrender,
		[Enum.KeyCode.Four] = mockMatch.leaveMatch,
		[Enum.KeyCode.N] = match.cancelQueue,
		[Enum.KeyCode.K] = function() mockMatch.finishRound(true) end,
		[Enum.KeyCode.L] = function() mockMatch.finishRound(false) end,
		[Enum.KeyCode.Seven] = function() selectChoice(1) end,
		[Enum.KeyCode.Eight] = function() selectChoice(2) end,
		[Enum.KeyCode.Nine] = function() selectChoice(3) end,
	}
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		local action = actions[input.KeyCode]
		if action and not gameProcessed and not UserInputService:GetFocusedTextBox() then
			action()
		end
	end)
	print("[MockMatch] 1: match / 2: enter / 3: surrender / 4: leave / N: cancel / K: win / L: lose / 7-9: select augment")
end
