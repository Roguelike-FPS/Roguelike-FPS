--!strict
-- Net 이름 → RemoteEvent. 서버 전용: ReplicatedStorage.Remotes 폴더와 이벤트를 없으면 만든다.
-- 폴더 위치(ReplicatedStorage.Remotes)는 희재님과 합의 전 임시값.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Paths = require(script.Parent.Paths)
local Net = require(Paths.Shared:WaitForChild("Net")) :: any

local known: { [string]: boolean } = {}
for _, name in Net do
	known[name] = true
end

local Remotes = {}

function Remotes.folder(): Folder
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Remotes"
		folder.Parent = ReplicatedStorage
	end
	return folder :: Folder
end

function Remotes.get(name: string): RemoteEvent
	if not known[name] then
		error("[Remotes] 알 수 없는 이벤트 이름: " .. tostring(name), 2)
	end
	local folder = Remotes.folder()
	local remote = folder:FindFirstChild(name)
	if not remote then
		remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
	end
	return remote :: RemoteEvent
end

return Remotes
