--!strict
-- 서버 모듈이 Shared·Common 폴더를 찾는 유일한 곳.
-- 테스트 러너가 _TestRun 폴더에 복제했을 때는 복제본을 쓴다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local server = script.Parent.Parent -- ServerScriptService.Server (또는 _TestRun.Server)
local parent = server.Parent
local testShared = if parent and parent.Name == "_TestRun" then parent:FindFirstChild("Shared") else nil

local Paths = {
	Shared = (testShared or ReplicatedStorage:WaitForChild("Shared")) :: Instance,
	Server = server,
	Common = script.Parent,
}

return Paths
