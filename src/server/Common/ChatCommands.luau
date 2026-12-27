--!strict
-- 개발용 채팅 명령. 전부 서버가 만든다(클라이언트 코드 없음).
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

return ChatCommands
