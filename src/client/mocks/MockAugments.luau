--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))

local MockAugments = {}

-- Temporary balance values for Mock responses. The server will own the real values.
function MockAugments.playerStats(base: Types.PlayerStats, owned: { Types.OwnedAugment }): Types.PlayerStats
	local stats = table.clone(base)
	for _, augment in owned do
		if augment.id == "Health" then
			stats.maxHealth += 20 * augment.level
			stats.health += 20 * augment.level
		elseif augment.id == "MoveSpeed" then
			stats.moveSpeed += 2 * augment.level
		elseif augment.id == "JumpPower" then
			stats.jumpPower += 10 * augment.level
		end
	end
	stats.health = math.clamp(stats.health, 0, stats.maxHealth)
	return stats
end

function MockAugments.weaponTiming(base: Types.Weapon, owned: { Types.OwnedAugment }): (number, number)
	local fireMultiplier, reloadMultiplier = 1, 1
	for _, augment in owned do
		if augment.id == "FireRate" then
			fireMultiplier += 0.25 * augment.level
		elseif augment.id == "ReloadSpeed" then
			reloadMultiplier += 0.25 * augment.level
		end
	end
	return base.fireInterval / fireMultiplier, base.reloadTime / reloadMultiplier
end

return MockAugments
