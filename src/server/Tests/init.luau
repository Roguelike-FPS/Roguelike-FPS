--!strict
-- Studio 테스트 러너. 실행: return require(game.ServerStorage.Tests:Clone())()
-- 스펙: Tests/<Common|Lobby|Match>/ 아래 이름이 .spec으로 끝나는 ModuleScript, return function(ctx, t) ... end
-- 그 장소에 없는 서버 폴더(로비 장소의 Match 등)의 스펙은 건너뛴다.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local function show(v: any): string
	if type(v) == "string" then
		return string.format("%q", v)
	end
	return tostring(v)
end

return function(): string
	local passed, failed = 0, 0
	local failures: { string } = {}

	local old = ServerStorage:FindFirstChild("_TestRun")
	if old then
		old:Destroy()
	end
	local run = Instance.new("Folder")
	run.Name = "_TestRun"
	ReplicatedStorage.Shared:Clone().Parent = run
	-- Rojo가 만든 Server 폴더만 쓴다(같은 이름의 예전 Script가 남아 있을 수 있음).
	local serverFolder: Instance? = nil
	for _, c in ServerScriptService:GetChildren() do
		if c.Name == "Server" and c:IsA("Folder") then
			serverFolder = c
		end
	end
	assert(serverFolder, "ServerScriptService.Server 폴더가 없음 (Rojo 연결 확인)")
	serverFolder:Clone().Parent = run
	local fakes = script:FindFirstChild("Fakes")
	if fakes then
		fakes:Clone().Parent = run
	else
		Instance.new("Folder", run).Name = "Fakes"
	end
	run.Parent = ServerStorage

	local ctx = { Shared = run.Shared, Server = run.Server, Fakes = run.Fakes }

	local specs = {}
	local skipped: { string } = {}
	for _, group in script:GetChildren() do
		if group:IsA("Folder") and group.Name ~= "Fakes" then
			if run.Server:FindFirstChild(group.Name) then
				for _, d in group:GetDescendants() do
					if d:IsA("ModuleScript") and string.sub(d.Name, -5) == ".spec" then
						table.insert(specs, d)
					end
				end
			else
				table.insert(skipped, group.Name)
			end
		end
	end
	table.sort(specs, function(a, b)
		return a.Name < b.Name
	end)

	for _, spec in specs do
		local specName = spec.Name
		local t = {}
		function t.eq(actual: any, expected: any, label: string?)
			if actual ~= expected then
				error(
					string.format(
						"%sexpected %s, got %s",
						if label then label .. ": " else "",
						show(expected),
						show(actual)
					),
					2
				)
			end
		end
		function t.ok(cond: any, label: string?)
			if not cond then
				error(label or "expected truthy", 2)
			end
		end
		function t.test(name: string, fn: () -> ())
			local ok, err = pcall(fn)
			if ok then
				passed += 1
			else
				failed += 1
				table.insert(failures, string.format("FAIL %s: %s: %s", specName, name, tostring(err)))
			end
		end
		local ok, err = pcall(function()
			local fn = (require :: any)(spec)
			fn(ctx, t)
		end)
		if not ok then
			failed += 1
			table.insert(failures, string.format("FAIL %s: <load>: %s", specName, tostring(err)))
		end
	end

	run:Destroy()
	local lines = { string.format("%d passed, %d failed", passed, failed) }
	for _, f in failures do
		table.insert(lines, f)
	end
	if #skipped > 0 then
		table.sort(skipped)
		table.insert(lines, "SKIP " .. table.concat(skipped, ", ") .. " (이 장소에 없음)")
	end
	return table.concat(lines, "\n")
end
