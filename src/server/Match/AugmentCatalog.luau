--!strict
-- 증강 표. ID와 수치는 경기 클라이언트 Mock(MockAugments)과 같다. 밸런스는 여기 숫자만 바꾼다.
-- effects의 stat: maxHealth·moveSpeed·jumpPower는 레벨당 더하고, fireRate·reloadSpeed는 레벨당 빨라지는 비율이다.
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local Types = require(Paths.Shared:WaitForChild("Types"))

local function entry(id: string, name: string, stat: string, amount: number): Types.Augment
	return {
		id = id,
		name = name,
		rarity = "Common",
		maxLevel = 3,
		weight = 1,
		effects = { { stat = stat, amount = amount } },
	}
end

local augments: { Types.Augment } = {
	entry("Health", "최대 체력", "maxHealth", 20),
	entry("MoveSpeed", "이동 속도", "moveSpeed", 2),
	entry("JumpPower", "점프력", "jumpPower", 10),
	entry("FireRate", "연사 속도", "fireRate", 0.25),
	entry("ReloadSpeed", "장전 속도", "reloadSpeed", 0.25),
}
for _, augment in augments do
	table.freeze(augment)
end
table.freeze(augments)

local AugmentCatalog = {}

function AugmentCatalog.all(): { Types.Augment }
	return augments
end

function AugmentCatalog.get(id: string): Types.Augment?
	for _, augment in augments do
		if augment.id == id then
			return augment
		end
	end
	return nil
end

return AugmentCatalog
