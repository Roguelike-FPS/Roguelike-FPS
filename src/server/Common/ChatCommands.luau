--!strict
-- 개발용 채팅 명령과 상태 줄. 전부 서버가 만든다(클라이언트 코드 없음).
-- Studio이거나 PlaceConfig의 devCommands가 true일 때만 동작한다.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")

local PlaceConfig = require(script.Parent.PlaceConfig)

local ChatCommands = {}

function ChatCommands.enabled(): boolean
	if RunService:IsStudio() then
		return true
	end
	local places = PlaceConfig.current()
	return places ~= nil and places.devCommands == true
end

local function folder(): Folder
	local f = TextChatService:FindFirstChild("ServerDevCommands")
	if not f then
		f = Instance.new("Folder")
		f.Name = "ServerDevCommands"
		f.Parent = TextChatService
	end
	return f :: Folder
end

function ChatCommands.register(alias: string, handler: (player: Player, args: { string }) -> (), secondary: string?)
	if not ChatCommands.enabled() then
		return
	end
	local command = Instance.new("TextChatCommand")
	command.Name = alias
	command.PrimaryAlias = alias
	command.SecondaryAlias = secondary or ""
	command.Parent = folder()
	command.Triggered:Connect(function(source: TextSource, text: string)
		local player = Players:GetPlayerByUserId(source.UserId)
		if not player then
			return
		end
		local args = string.split(text, " ")
		table.remove(args, 1)
		local ok, err = pcall(handler, player, args)
		if not ok then
			warn("[ChatCommands]", alias, err)
		end
	end)
end

local function setText(gui: Instance, text: string)
	local screen = gui:FindFirstChild("DevStatus")
	if not screen then
		screen = Instance.new("ScreenGui")
		screen.Name = "DevStatus"
		(screen :: ScreenGui).ResetOnSpawn = false
		local label = Instance.new("TextLabel")
		label.Name = "Text"
		label.AnchorPoint = Vector2.new(0.5, 0)
		label.Position = UDim2.new(0.5, 0, 0, 48)
		label.Size = UDim2.fromOffset(360, 36)
		label.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
		label.BackgroundTransparency = 0.3
		label.TextColor3 = Color3.new(1, 1, 1)
		label.Font = Enum.Font.GothamBold
		label.TextSize = 18
		label.Parent = screen
		screen.Parent = gui
	end
	((screen :: Instance):FindFirstChild("Text") :: TextLabel).Text = text
end

function ChatCommands.status(player: Player, text: string)
	if not ChatCommands.enabled() then
		return
	end
	local gui = player:FindFirstChildOfClass("PlayerGui")
	if gui then
		setText(gui, text)
		return
	end
	task.spawn(function()
		local waited = player:WaitForChild("PlayerGui", 10)
		if waited then
			setText(waited, text)
		end
	end)
end

return ChatCommands
