--!strict
-- 패자 증강: 후보 추첨, 선택 검사, 시간 초과 자동 선택, 한 경기 동안의 보유 목록.
-- 제안은 한 번에 하나뿐이다(라운드마다 패자는 한 명).
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local AugmentCatalog = require(script.Parent.AugmentCatalog)
local MatchConfig = require(script.Parent.MatchConfig)
local Types = require(Paths.Shared:WaitForChild("Types"))

export type Deps = {
	random: () -> number, -- 0 이상 1 미만
	delay: (seconds: number, fn: () -> ()) -> (),
	sendOffer: (userId: number, offer: Types.AugmentOffer) -> (),
}

export type AugmentService = {
	offer: (self: AugmentService, userId: number, roundNumber: number, onDone: () -> ()) -> (),
	select: (self: AugmentService, userId: number, payload: any) -> (),
	owned: (self: AugmentService, userId: number) -> { Types.OwnedAugment },
	reset: (self: AugmentService) -> (),
}

type Pending = { userId: number, offer: Types.AugmentOffer, onDone: () -> () }

local AugmentService = {}

function AugmentService.new(deps: Deps): AugmentService
	local levels: { [number]: { Types.OwnedAugment } } = {}
	local pending: Pending? = nil
	local offerCount = 0
	local self = {}

	local function find(userId: number, id: string): Types.OwnedAugment?
		for _, item in levels[userId] or {} do
			if item.id == id then
				return item
			end
		end
		return nil
	end

	-- 가중치로 하나 뽑아 pool에서 뺀다.
	local function draw(pool: { Types.Augment }): Types.Augment
		local total = 0
		for _, augment in pool do
			total += augment.weight
		end
		local at = deps.random() * total
		for index, augment in pool do
			at -= augment.weight
			if at < 0 then
				return table.remove(pool, index) :: Types.Augment
			end
		end
		return table.remove(pool) :: Types.Augment
	end

	local function accept(current: Pending, choice: Types.OwnedAugment)
		pending = nil
		local item = find(current.userId, choice.id)
		if item then
			item.level = choice.level
		else
			local list = levels[current.userId] or {}
			levels[current.userId] = list
			table.insert(list, { id = choice.id, level = choice.level })
		end
		current.onDone()
	end

	function self.offer(_self, userId: number, roundNumber: number, onDone: () -> ())
		local pool: { Types.Augment } = {}
		for _, augment in AugmentCatalog.all() do
			local item = find(userId, augment.id)
			if not item or item.level < augment.maxLevel then
				table.insert(pool, augment)
			end
		end
		if #pool == 0 then
			pending = nil
			onDone()
			return
		end
		local choices: { Types.OwnedAugment } = {}
		for _ = 1, math.min(MatchConfig.AUGMENT_CHOICES, #pool) do
			local augment = draw(pool)
			local item = find(userId, augment.id)
			table.insert(choices, { id = augment.id, level = if item then item.level + 1 else 1 })
		end
		offerCount += 1
		local current: Pending = {
			userId = userId,
			offer = { id = "offer-" .. tostring(offerCount), roundNumber = roundNumber, choices = choices },
			onDone = onDone,
		}
		pending = current
		deps.sendOffer(userId, current.offer)
		deps.delay(MatchConfig.AUGMENT_SECONDS, function()
			if pending == current then
				accept(current, choices[math.min(#choices, 1 + math.floor(deps.random() * #choices))])
			end
		end)
	end

	function self.select(_self, userId: number, payload: any)
		local current = pending
		if
			not current
			or current.userId ~= userId
			or type(payload) ~= "table"
			or payload.offerId ~= current.offer.id
		then
			return
		end
		for _, choice in current.offer.choices do
			if choice.id == payload.augmentId then
				accept(current, choice)
				return
			end
		end
	end

	function self.owned(_self, userId: number): { Types.OwnedAugment }
		local copy: { Types.OwnedAugment } = {}
		for _, item in levels[userId] or {} do
			table.insert(copy, { id = item.id, level = item.level })
		end
		return copy
	end

	function self.reset(_self)
		pending = nil
		levels = {}
	end

	return (self :: any) :: AugmentService
end

return AugmentService
