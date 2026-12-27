--!strict
-- 실제 캐릭터 다루기: 스폰, 자동 회복 끄기, 사망 감지, 총구 위치, 체력 반영.
-- WalkSpeed·JumpPower는 건드리지 않는다. 클라이언트가 PlayerState를 받아 직접 적용한다(설계서 3절 규칙 7).
local Players = game:GetService("Players")

local ArmPose = require(script.Parent.ArmPose)

local BARREL_LENGTH = 1.5
-- 지연이 큰 사람은 바로 전 발사를 아직 못 봤을 수 있어 몇 발을 기억한다.
local SHOT_MEMORY = 4
local SPAWN_TRIES = 3

local Characters = {}

-- 새 캐릭터가 생기면 이전 기록은 저절로 사라진다.
local recentShots: { [Model]: { ArmPose.Shot } } = setmetatable({}, { __mode = "k" }) :: any

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

-- 기본 캐릭터에는 초당 1%씩 회복하는 Health 스크립트가 들어 있다.
local function disableRegen(character: Model)
	local function strip(child: Instance)
		if child.Name == "Health" and child:IsA("Script") then
			child.Enabled = false
			task.defer(child.Destroy, child)
		end
	end
	character.ChildAdded:Connect(strip)
	for _, child in character:GetChildren() do
		strip(child)
	end
end

-- 새 캐릭터를 만들어 놓는다. 실패하면 false.
function Characters.spawn(player: Player, at: CFrame, onDied: (userId: number) -> ()): boolean
	for attempt = 1, SPAWN_TRIES do
		local ok, err = pcall(function()
			player:LoadCharacterAsync()
		end)
		if player.Parent ~= Players then
			return false
		end
		local character = player.Character
		local humanoid = character and character:WaitForChild("Humanoid", 5)
		if ok and character and humanoid and humanoid:IsA("Humanoid") then
			disableRegen(character)
			character:PivotTo(at)
			humanoid.Died:Once(function()
				if player.Character == character then
					onDied(player.UserId)
				end
			end)
			return true
		end
		warn("[Match] 스폰 실패", player.UserId, attempt, err)
		task.wait(1)
	end
	return false
end

function Characters.setHealth(userId: number, health: number, maxHealth: number)
	local player = Players:GetPlayerByUserId(userId)
	local humanoid = player and humanoidOf(player)
	if humanoid then
		humanoid.MaxHealth = maxHealth
		humanoid.Health = health
	end
end

-- 이번 발사의 몸 중심과 총구. 총구는 클라이언트 AimController와 같은 식(오른손 + 방향 × 1.5)이다.
-- 발사가 확정됐을 때 한 번만 부른다(다음 발사의 팔 자세를 위해 기록한다).
function Characters.muzzle(userId: number, direction: Vector3): (Vector3?, Vector3?)
	local player = Players:GetPlayerByUserId(userId)
	local humanoid = player and humanoidOf(player)
	local root = humanoid and humanoid.RootPart
	if not humanoid or not root or humanoid.Health <= 0 then
		return nil, nil
	end
	local character = root.Parent
	local hand = character and (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm"))
	local grip = root.CFrame:PointToWorldSpace(Vector3.new(0.75, 0.65, -0.25))
	if hand and hand:IsA("BasePart") then
		local attachment = hand:FindFirstChild("RightGripAttachment")
		grip = if attachment and attachment:IsA("Attachment")
			then attachment.WorldPosition
			else hand.CFrame:PointToWorldSpace(Vector3.new(0, -hand.Size.Y * 0.35, 0))
	end
	local upperArm = character and character:FindFirstChild("RightUpperArm")
	local shoulder = upperArm and upperArm:FindFirstChild("RightShoulderRigAttachment")
	if player and character and character:IsA("Model") and shoulder and shoulder:IsA("Attachment") then
		local shots = recentShots[character] or {}
		local now = os.clock()
		grip = ArmPose.grip(grip, shoulder.WorldPosition, root.CFrame.UpVector, shots, now, player:GetNetworkPing())
		table.insert(shots, { at = now, direction = direction })
		if #shots > SHOT_MEMORY then
			table.remove(shots, 1)
		end
		recentShots[character] = shots
	end
	return root.Position, grip + direction * BARREL_LENGTH
end

function Characters.all(): { [number]: Model }
	local result: { [number]: Model } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			result[player.UserId] = player.Character
		end
	end
	return result
end

return Characters
