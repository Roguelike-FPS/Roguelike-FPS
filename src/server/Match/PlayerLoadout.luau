--!strict
-- 기본 능력치·기본총과 증강을 합친 최종 값. 기본값은 경기 클라이언트 Mock(MockData)과 같다.
-- 항상 기본값에서 처음부터 다시 계산하므로 여러 번 불러도 증강이 쌓이지 않는다.
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local AugmentCatalog = require(script.Parent.AugmentCatalog)
local Types = require(Paths.Shared:WaitForChild("Types"))

export type Loadout = { stats: Types.PlayerStats, weapon: Types.Weapon, augments: { Types.OwnedAugment } }

local PlayerLoadout = {}

function PlayerLoadout.compute(owned: { Types.OwnedAugment }): Loadout
	local bonus: { [string]: number } = {}
	local augments: { Types.OwnedAugment } = {}
	for _, item in owned do
		local augment = AugmentCatalog.get(item.id)
		if augment then
			table.insert(augments, { id = item.id, level = item.level })
			for _, effect in augment.effects do
				bonus[effect.stat] = (bonus[effect.stat] or 0) + effect.amount * item.level
			end
		end
	end
	local maxHealth = 100 + (bonus.maxHealth or 0)
	return {
		stats = {
			health = maxHealth,
			maxHealth = maxHealth,
			moveSpeed = 16 + (bonus.moveSpeed or 0),
			jumpPower = 50 + (bonus.jumpPower or 0),
		},
		weapon = {
			id = "BasicGun",
			damage = 25,
			fireInterval = 0.3 / (1 + (bonus.fireRate or 0)),
			magazineSize = 8,
			reloadTime = 1.5 / (1 + (bonus.reloadSpeed or 0)),
			projectile = { speed = 280, radius = 0.4, count = 1, element = "None" },
		},
		augments = augments,
	}
end

function PlayerLoadout.base(): Loadout
	return PlayerLoadout.compute({})
end

return PlayerLoadout
