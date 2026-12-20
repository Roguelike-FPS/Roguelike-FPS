--!strict
-- 로비 화면. 네트워크는 주입받은 net만 쓴다. (외관은 나중에 다듬는다)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local MapCatalog = require(Shared:WaitForChild("MapCatalog"))
local LobbyNetwork = require(script.Parent.LobbyNetwork)

local LobbyUi = {}

local QUEUE_FAIL_TEXT: { [string]: string } = {
	MoveFailed = "경기장으로 이동하지 못했어요",
	NoConfig = "서버 설정이 없어요",
}

local NOTICE_TEXT: { [string]: string } = {
	NotFound = "방을 찾을 수 없어요",
	Full = "방이 가득 찼어요",
	MoveFailed = "이동하지 못했어요",
	HostLeft = "방장이 나가서 방이 닫혔어요",
	HostTimeout = "방장이 돌아오지 않아 방이 닫혔어요",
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

local function button(text: string, order: number, parent: Instance, color: Color3?): TextButton
	local b = make("TextButton", {
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 36),
		BackgroundColor3 = color or Color3.fromRGB(60, 120, 220),
		TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.GothamBold,
		TextSize = 17,
		Text = text,
		AutoButtonColor = true,
	}, parent)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, b)
	return b
end

local function label(text: string, order: number, parent: Instance): TextLabel
	return make("TextLabel", {
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundTransparency = 1,
		TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.Gotham,
		TextSize = 16,
		TextWrapped = true,
		Text = text,
	}, parent)
end

local function formatElapsed(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", s // 60, s % 60)
end

function LobbyUi.mount(net: LobbyNetwork.LobbyNetwork)
	local localPlayer = Players.LocalPlayer :: Player
	local gui = make("ScreenGui", { Name = "LobbyUi", ResetOnSpawn = false, IgnoreGuiInset = true })
	local panel = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -24),
		Size = UDim2.fromOffset(340, 0),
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

	local status = label("대기 중", 1, panel)
	local notice = label("", 2, panel)
	notice.TextColor3 = Color3.fromRGB(255, 200, 120)

	-- 대기열
	local matchButton = button("랜덤매칭", 10, panel)
	local cancelButton = button("취소", 11, panel, Color3.fromRGB(150, 60, 60))

	-- 방 밖: 만들기 / 코드 입장
	local createButton = button("방 만들기", 20, panel, Color3.fromRGB(70, 150, 90))
	local joinRow =
		make("Frame", { LayoutOrder = 21, Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1 }, panel)
	local codeBox = make("TextBox", {
		Size = UDim2.new(0.65, -4, 1, 0),
		BackgroundColor3 = Color3.fromRGB(40, 42, 50),
		TextColor3 = Color3.new(1, 1, 1),
		PlaceholderText = "방 코드 6자리",
		Text = "",
		Font = Enum.Font.GothamBold,
		TextSize = 17,
		ClearTextOnFocus = false,
	}, joinRow)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, codeBox)
	local joinButton = button("입장", 0, joinRow, Color3.fromRGB(70, 150, 90))
	joinButton.AnchorPoint = Vector2.new(1, 0)
	joinButton.Position = UDim2.fromScale(1, 0)
	joinButton.Size = UDim2.new(0.35, -4, 1, 0)

	-- 방 안
	local roomInfo = label("", 30, panel)
	local mapRow = make("Frame", { LayoutOrder = 31, Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1 }, panel)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, mapRow)
	local maps = MapCatalog.all()
	local mapButtons: { [string]: TextButton } = {}
	for i, info in maps do
		local b = button(info.name, i, mapRow, Color3.fromRGB(70, 70, 90))
		b.Size = UDim2.new(1 / #maps, -6, 1, 0)
		mapButtons[info.id] = b
		b.Activated:Connect(function()
			net.room.selectMap.send(info.id)
		end)
	end
	local startButton = button("시작", 32, panel, Color3.fromRGB(220, 140, 40))
	local inviteButton = button("친구 초대", 33, panel, Color3.fromRGB(90, 90, 160))
	local leaveButton = button("나가기", 34, panel, Color3.fromRGB(150, 60, 60))

	local queue: Types.QueueState = { status = "Idle" }
	local room: Types.Room? = nil
	local searchStartedAt = 0

	local function render()
		local s = queue.status
		local inRoom = room ~= nil
		if inRoom then
			status.Text = "커스텀 방"
		elseif s == "Searching" then
			status.Text = "상대 찾는 중 " .. formatElapsed(os.clock() - searchStartedAt)
		elseif s == "Found" then
			status.Text = "상대를 찾았어요"
		elseif s == "Teleporting" then
			status.Text = "경기장으로 이동 중..."
		elseif s == "Failed" then
			status.Text = "실패: " .. (QUEUE_FAIL_TEXT[queue.reason or ""] or (queue.reason or "알 수 없음"))
		else
			status.Text = "대기 중"
		end
		local idle = not inRoom and (s == "Idle" or s == "Failed")
		matchButton.Visible = idle
		cancelButton.Visible = not inRoom and s == "Searching"
		createButton.Visible = idle
		joinRow.Visible = idle

		roomInfo.Visible = inRoom
		mapRow.Visible = inRoom
		startButton.Visible = false
		inviteButton.Visible = inRoom
		leaveButton.Visible = inRoom
		if room then
			local isHost = room.hostId == localPlayer.UserId
			local roomMapId = room.mapId or MapCatalog.default().id
			local mapInfo = MapCatalog.get(roomMapId)
			roomInfo.Text = string.format(
				"방 코드 %s · %d/2명 · %s%s",
				room.id,
				#room.players,
				if mapInfo then mapInfo.name else roomMapId,
				if room.status == "Starting" then " · 시작 중..." else ""
			)
			for id, b in mapButtons do
				b.BackgroundColor3 = if id == roomMapId
					then Color3.fromRGB(60, 120, 220)
					else Color3.fromRGB(70, 70, 90)
				b.Active = isHost
				b.AutoButtonColor = isHost
			end
			startButton.Visible = isHost and #room.players == 2 and room.status == "Open"
		end
	end

	local function showNotice(text: string, keep: boolean?)
		notice.Text = text
		if keep then
			return
		end
		local shown = text
		task.delay(5, function()
			if notice.Text == shown then
				notice.Text = ""
			end
		end)
	end

	matchButton.Activated:Connect(function()
		net.queue.join.send(nil)
	end)
	cancelButton.Activated:Connect(function()
		net.queue.leave.send(nil)
	end)
	createButton.Activated:Connect(function()
		net.room.create.send(false)
	end)
	joinButton.Activated:Connect(function()
		net.room.join.send(codeBox.Text)
	end)
	leaveButton.Activated:Connect(function()
		net.room.leave.send(nil)
	end)
	startButton.Activated:Connect(function()
		net.room.start.send(nil)
	end)
	inviteButton.Activated:Connect(function()
		local current = room
		if not current then
			return
		end
		local ok, err = pcall(function()
			local options = Instance.new("ExperienceInviteOptions")
			options.LaunchData = current.id
			options.PromptMessage = "같이 1:1 하자!"
			if SocialService:CanSendGameInviteAsync(localPlayer) then
				SocialService:PromptGameInvite(localPlayer, options)
			else
				showNotice("지금은 친구 초대를 할 수 없어요")
			end
		end)
		if not ok then
			warn("[LobbyUi] 초대 실패", err)
			showNotice("친구 초대를 열지 못했어요")
		end
	end)

	net.queue.state.subscribe(function(state: Types.QueueState)
		if state.status == "Searching" then
			searchStartedAt = os.clock() - (state.elapsed or 0)
		end
		queue = state
		render()
	end)
	net.room.state.subscribe(function(state: Types.Room?)
		room = state
		if state and notice.Text == "방장을 기다리는 중..." then
			notice.Text = ""
		end
		render()
	end)
	net.room.notice.subscribe(function(n: Types.RoomNotice)
		if n.kind == "WaitingForHost" then
			showNotice("방장을 기다리는 중...", true)
		else
			showNotice(NOTICE_TEXT[n.reason or ""] or "알 수 없는 오류")
		end
	end)

	render()
	gui.Parent = localPlayer:WaitForChild("PlayerGui")

	task.spawn(function()
		while gui.Parent do
			if queue.status == "Searching" and room == nil then
				render()
			end
			task.wait(0.5)
		end
	end)
end

return LobbyUi
