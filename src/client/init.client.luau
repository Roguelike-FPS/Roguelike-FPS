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
	local mockMatch = MockMatch.start(mock, data, mockCombat.reset)

	-- Studio development controls until the lobby and augment UI are implemented.
	local function selectChoice(index: number)
		local offer = augment.getOffer()
		local choice = offer and offer.choices[index]
		if choice then
			augment.select(choice.id)
		end
	end
	local actions = {
		[Enum.KeyCode.M] = match.joinQueue,
		[Enum.KeyCode.N] = match.cancelQueue,
		[Enum.KeyCode.K] = function() mockMatch.finishRound(true) end,
		[Enum.KeyCode.L] = function() mockMatch.finishRound(false) end,
		[Enum.KeyCode.One] = function() selectChoice(1) end,
		[Enum.KeyCode.Two] = function() selectChoice(2) end,
		[Enum.KeyCode.Three] = function() selectChoice(3) end,
	}
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		local action = actions[input.KeyCode]
		if action and not gameProcessed and not UserInputService:GetFocusedTextBox() then
			action()
		end
	end)
	print("[MockMatch] M: join / N: cancel / K: win / L: lose / 1-3: select augment")
end
