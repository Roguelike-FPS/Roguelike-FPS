--!strict
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local player = game:GetService("Players").LocalPlayer
local ClientSession = require(script.ClientSession)
local RemoteClientNetwork = require(script.services.RemoteClientNetwork)
local useMock = RunService:IsStudio() and script:GetAttribute("UseMock") ~= false
local mock = if useMock then require(script.mocks.MockSession) else nil
local network = if mock
	then mock.network
	else RemoteClientNetwork.new(function(name)
		local remotes = game:GetService("ReplicatedStorage"):WaitForChild("Remotes")
		return remotes:WaitForChild(name) :: RemoteEvent
	end)
local data = if mock then require(script.mocks.MockData).new(player.UserId) else nil
local spectator = if data then require(script.mocks.MockSpectator).new(player, data.match.players[2]) else nil
if mock and data then
	require(script.mocks.MockSmoke).run(network, mock, data)
end
local client = ClientSession.new(player, network, if spectator then spectator.resolve else nil)
local match, augment = client.match, client.augment
local statusGui = Instance.new("ScreenGui")
statusGui.Name = "MatchHud"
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
sizeLimit.MaxSize = Vector2.new(700, 40)
sizeLimit.Parent = status
status.TextScaled = true
status.Text = "경기 상태 수신 중"
statusGui.Parent = player:WaitForChild("PlayerGui")

local scheduleRefresh: () -> ()
local function choose(offerId: string, id: string)
	local current = augment.getOffer()
	if current and current.id == offerId and augment.select(id) then
		scheduleRefresh()
	end
end
local renderAugments = require(script.ui.AugmentHud).new(statusGui, choose)
local function refresh()
	local state = match.getState()
	local active = state and state.phase ~= "Waiting" and state.phase ~= "MatchEnd"
	renderAugments(augment.getOffer(), if active then augment.getPlayerStats() else nil, augment.getOwned())
	if not state or (mock and state.phase == "Waiting") then
		return
	end
	local round = state.round
	local prefix = if round and round.number > 0
		then string.format("%d라운드  A %d : %d B  ·  ", round.number, round.score.A, round.score.B)
		else ""
	local message = "상대 대기 중"
	if state.phase == "Fighting" then
		message = "전투 중 · 3 기권"
	elseif state.phase == "Countdown" then
		message = "준비 " .. tostring(if round then round.remainingTime or "" else "")
	elseif state.phase == "AugmentSelection" then
		if augment.getOffer() then
			message = "증강 선택 · 클릭 또는 7 / 8 / 9"
		elseif round and round.loser == player.UserId then
			message = "증강 응답 대기"
		else
			message = "상대 증강 선택 중"
		end
		if round and round.remainingTime then
			message ..= " · " .. math.ceil(round.remainingTime) .. "초"
		end
		message ..= " · 3 기권"
	elseif state.phase == "RoundEnd" or state.phase == "MatchEnd" then
		local result = if round and round.winner
			then (if round.winner == player.UserId then "승리" else "패배")
			else "종료"
		message = if state.phase == "MatchEnd" then "경기 " .. result else "라운드 " .. result
	end
	status.Text = prefix .. message
end

scheduleRefresh = function()
	task.defer(refresh)
end
network.match.state.subscribe(scheduleRefresh)
network.augment.offer.subscribe(scheduleRefresh)
network.player.subscribe(scheduleRefresh)
refresh()

local actions: { [Enum.KeyCode]: () -> () } = { [Enum.KeyCode.Three] = match.surrender }
for i, key in { Enum.KeyCode.Seven, Enum.KeyCode.Eight, Enum.KeyCode.Nine } do
	actions[key] = function()
		local offer = augment.getOffer()
		local choice = offer and offer.choices[i]
		if offer and choice then
			choose(offer.id, choice.id)
		end
	end
end

if mock and data and spectator then
	local combat = require(script.mocks.MockCombat).start(
		player,
		mock,
		data.weapon,
		data.weaponDefinition,
		data.match.players[2],
		spectator.resolve
	)
	require(script.mocks.MockPlayerStats).start(player, network.player)
	local fixture = require(script.mocks.MockMatch).start(mock, data, combat.reset, function(message)
		status.Text = message
	end)
	actions[Enum.KeyCode.One] = match.joinQueue
	actions[Enum.KeyCode.Two] = fixture.enter
	actions[Enum.KeyCode.Four] = fixture.leaveMatch
	actions[Enum.KeyCode.N] = match.cancelQueue
	actions[Enum.KeyCode.K] = function()
		fixture.finishRound(true)
	end
	actions[Enum.KeyCode.L] = function()
		fixture.finishRound(false)
	end
else
	print("[Client] Real network connected")
end

UserInputService.InputBegan:Connect(function(input, processed)
	local action = actions[input.KeyCode]
	if action and not processed and not UserInputService:GetFocusedTextBox() then
		action()
	end
end)
