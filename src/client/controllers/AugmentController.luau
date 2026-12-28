--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Interfaces = require(Shared:WaitForChild("Interfaces"))
local Types = require(Shared:WaitForChild("Types"))

local AugmentController = {}

function AugmentController.new(playerId: Types.PlayerId, network: Interfaces.ClientNetwork)
	local state: Types.MatchState? = nil
	local offer: Types.AugmentOffer? = nil
	local selectedOfferId: string? = nil
	local owned: { Types.OwnedAugment } = {}
	local stats: Types.PlayerStats? = nil

	local disconnectMatch = network.match.state.subscribe(function(nextState)
		state = nextState
		if nextState.phase ~= "AugmentSelection" then
			offer = nil
			selectedOfferId = nil
		end
		if nextState.phase == "Waiting" or nextState.phase == "MatchEnd" then
			owned = {}
			stats = nil
		end
	end)
	local disconnectOffer = network.augment.offer.subscribe(function(nextOffer)
		local current = state
		if selectedOfferId == nextOffer.id or (current and current.round and nextOffer.roundNumber < current.round.number) then
			return
		end
		offer = nextOffer
	end)
	local disconnectPlayer = network.player.subscribe(function(player)
		if player.playerId == playerId then
			owned = player.augments
			stats = table.clone(player.stats)
		end
	end)

	local function availableOffer(): Types.AugmentOffer?
		local current = state
		local pending = offer
		if not current or current.phase ~= "AugmentSelection" or not current.round
			or current.round.loser ~= playerId or math.max(current.round.score.A, current.round.score.B) >= 3
			or not pending or pending.roundNumber ~= current.round.number
			or (current.round.remainingTime ~= nil and current.round.remainingTime <= 0)
			or selectedOfferId == pending.id then
			return nil
		end
		return pending
	end

	return {
		getOwned = function()
			return owned
		end,
		getPlayerStats = function()
			return if stats then table.clone(stats) else nil
		end,
		getOffer = availableOffer,
		select = function(id: string): boolean
			local pending = availableOffer()
			if not pending then
				return false
			end
			for _, choice in pending.choices do
				if choice.id == id then
					selectedOfferId = pending.id
					network.augment.select.send({ offerId = pending.id, augmentId = id })
					return true
				end
			end
			return false
		end,
		destroy = function()
			disconnectMatch()
			disconnectOffer()
			disconnectPlayer()
		end,
	}
end

return AugmentController
