--!strict
-- 로비 화면. 네트워크는 주입받은 net만 쓴다. (외관은 나중에 다듬는다)
local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))
local LobbyNetwork = require(script.Parent.LobbyNetwork)

local LobbyUi = {}

local FAIL_TEXT: { [string]: string } = {
	MoveFailed = "경기장으로 이동하지 못했어요",
	NoConfig = "서버 설정이 없어요",
}

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(className)
	for k, v in props do
		(inst :: any)[k] = v
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function button(text: string, parent: Instance): TextButton
	local b = make("TextButton", {
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundColor3 = Color3.fromRGB(60, 120, 220),
		TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.GothamBold,
		TextSize = 18,
		Text = text,
		AutoButtonColor = true,
	}, parent)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, b)
	return b
end

local function formatElapsed(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", s // 60, s % 60)
end

function LobbyUi.mount(net: LobbyNetwork.LobbyNetwork)
	local gui = make("ScreenGui", { Name = "LobbyUi", ResetOnSpawn = false, IgnoreGuiInset = true })
	local panel = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -24),
		Size = UDim2.fromOffset(320, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Color3.fromRGB(20, 22, 28),
		BackgroundTransparency = 0.15,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(0, 12) }, panel)
	make("UIPadding", {
		PaddingTop = UDim.new(0, 12),
		PaddingBottom = UDim.new(0, 12),
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
	}, panel)
	make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, panel)

	local status = make("TextLabel", {
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundTransparency = 1,
		TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.Gotham,
		TextSize = 18,
		Text = "대기 중",
	}, panel)

	local matchButton = button("랜덤매칭", panel)
	matchButton.LayoutOrder = 2
	local cancelButton = button("취소", panel)
	cancelButton.LayoutOrder = 3
	cancelButton.BackgroundColor3 = Color3.fromRGB(150, 60, 60)

	local current: Types.QueueState = { status = "Idle" }
	local searchStartedAt = 0

	local function render()
		local s = current.status
		if s == "Searching" then
			status.Text = "상대 찾는 중 " .. formatElapsed(os.clock() - searchStartedAt)
		elseif s == "Found" then
			status.Text = "상대를 찾았어요"
		elseif s == "Teleporting" then
			status.Text = "경기장으로 이동 중..."
		elseif s == "Failed" then
			status.Text = "실패: " .. (FAIL_TEXT[current.reason or ""] or (current.reason or "알 수 없음"))
		else
			status.Text = "대기 중"
		end
		matchButton.Visible = s == "Idle" or s == "Failed"
		cancelButton.Visible = s == "Searching"
	end

	matchButton.Activated:Connect(function()
		net.queue.join.send(nil)
	end)
	cancelButton.Activated:Connect(function()
		net.queue.leave.send(nil)
	end)

	net.queue.state.subscribe(function(state: Types.QueueState)
		if state.status == "Searching" then
			searchStartedAt = os.clock() - (state.elapsed or 0)
		end
		current = state
		render()
	end)

	render()
	gui.Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui")

	task.spawn(function()
		while gui.Parent do
			if current.status == "Searching" then
				render()
			end
			task.wait(0.5)
		end
	end)
end

return LobbyUi
