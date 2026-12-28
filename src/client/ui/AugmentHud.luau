--!strict
local Types = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Types"))

local AugmentHud = {}
local labels: { [string]: { string } } = {
	Health = { "최대 체력", "더 많은 피해를 견딥니다" },
	MoveSpeed = { "이동 속도", "더 빠르게 이동합니다" },
	JumpPower = { "점프력", "더 높이 점프합니다" },
	FireRate = { "연사 속도", "발사 간격이 줄어듭니다" },
	ReloadSpeed = { "장전 속도", "장전 시간이 줄어듭니다" },
}

local function label(parent: Instance, name: string, y: number, height: number, size: number)
	local text = Instance.new("TextLabel")
	text.Name = name
	text.BackgroundTransparency = 1
	text.Position = UDim2.fromScale(.04, y)
	text.Size = UDim2.fromScale(.92, height)
	text.Font = Enum.Font.GothamBold
	text.TextColor3 = Color3.fromRGB(245, 247, 255)
	text.TextScaled = true
	text.Text = ""
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = size
	limit.Parent = text
	text.Parent = parent
	return text
end

function AugmentHud.new(gui: ScreenGui, choose: (string, string) -> ())
	local info = label(gui, "Loadout", 0, 1, 16)
	info.AnchorPoint = Vector2.new(0, 1)
	info.Position = UDim2.new(0, 16, 1, -16)
	info.Size = UDim2.new(.62, 0, 0, 56)
	info.TextXAlignment = Enum.TextXAlignment.Left
	info.TextStrokeTransparency = .35
	info.Visible = false

	local panel = Instance.new("Frame")
	panel.Name = "AugmentChoices"
	panel.AnchorPoint = Vector2.new(.5, .5)
	panel.Position = UDim2.fromScale(.5, .52)
	panel.Size = UDim2.fromScale(.94, .48)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(760, 230)
	limit.Parent = panel
	panel.BackgroundTransparency = 1
	panel.Visible = false
	panel.Parent = gui
	local cards = {}
	for i = 1, 3 do
		local button = Instance.new("TextButton")
		button.Name = "Choice" .. i
		button.Text = ""
		button.Size = UDim2.fromScale(.316, 1)
		button.Position = UDim2.fromScale((i - 1) * .342, 0)
		button.BackgroundColor3 = Color3.fromRGB(26, 29, 47)
		button.Modal = true
		button.Parent = panel
		Instance.new("UICorner", button).CornerRadius = UDim.new(0, 12)
		local border = Instance.new("UIStroke")
		border.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		border.Thickness = 2
		border.Color = Color3.fromRGB(171, 149, 255)
		border.Parent = button
		local key = label(button, "Shortcut", .08, .12, 16)
		key.Text = "[ " .. (6+i) .. " ]"
		key.TextColor3 = border.Color
		local title = label(button, "Title", .26, .22, 26)
		local level = label(button, "Level", .54, .14, 18)
		level.TextColor3 = Color3.fromRGB(125, 236, 207)
		local detail = label(button, "Detail", .76, .13, 15)
		local offerId, choiceId = "", ""
		button.Activated:Connect(function()
			if panel.Visible and button.Visible then
				choose(offerId, choiceId)
			end
		end)
		cards[i] = function(offer: Types.AugmentOffer)
			local choice = offer.choices[i]
			button.Visible = choice ~= nil
			if choice then
				offerId, choiceId = offer.id, choice.id
				local entry = labels[choice.id]
				title.Text = if entry then entry[1] else choice.id
				detail.Text = if entry then entry[2] else "증강 선택"
				level.Text = if choice.level == 1 then "신규  ·  Lv.1" else "강화  ·  Lv." .. choice.level
			end
		end
	end

	return function(offer: Types.AugmentOffer?, stats: Types.PlayerStats?, owned: { Types.OwnedAugment })
		panel.Visible = offer ~= nil
		if offer then
			for _, update in cards do
				update(offer)
			end
		end
		info.Visible = stats ~= nil
		if stats then
			local items = {}
			for _, item in owned do
				local entry = labels[item.id]
				table.insert(items, (if entry then entry[1] else item.id) .. " Lv." .. item.level)
			end
			info.Text = string.format("HP %g / %g   ·   이동 %g   ·   점프 %g", stats.health, stats.maxHealth, stats.moveSpeed, stats.jumpPower)
			if #items > 0 then
				info.Text ..= "\n" .. table.concat(items, "   /   ")
			end
		end
	end
end

return AugmentHud
