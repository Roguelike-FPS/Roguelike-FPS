--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))
local MockNetwork = require(script.Parent.MockNetwork)
local MockData = require(script.Parent.MockData)
local MockAugments = require(script.Parent.MockAugments)

local MockMatch = {}

local WINS_REQUIRED = 3
local COUNTDOWN_SECONDS = 3
local OFFER_SECONDS = 15
local OFFER_ROTATION = {
	{ "Shotgun", "Health", "MoveSpeed" },
	{ "JumpPower", "FireRate", "ReloadSpeed" },
	{ "Health", "MoveSpeed", "JumpPower" },
	{ "FireRate", "ReloadSpeed", "Shotgun" },
}

-- This mock drives the existing client contract for local development.
function MockMatch.start(mock: MockNetwork.Mock, data: typeof(MockData.new()), resetWeapon: () -> ())
	local playerId = data.player.playerId
	local opponentId = data.match.players[2]
	local phase: Types.MatchPhase = "Waiting"
	local score = { A = 0, B = 0 }
	local roundNumber = 0
	local roundWinner: number? = nil
	local roundLoser: number? = nil
	local pendingOffer: Types.AugmentOffer? = nil
	local owned: { Types.OwnedAugment } = {}
	local session = 0
	local queued = false
	local originalJoin = mock.network.match.join.send
	local originalLeave = mock.network.match.leave.send
	local originalSelect = mock.network.augment.select.send

	local function publish(nextPhase: Types.MatchPhase, remainingTime: number?)
		phase = nextPhase
		local round: Types.RoundState? = nil
		if phase ~= "Waiting" then
			round = {
				number = roundNumber,
				score = table.clone(score),
				remainingTime = remainingTime,
				winner = roundWinner,
				loser = roundLoser,
			}
		end
		mock.emit.match({
			id = data.match.id,
			mapId = data.match.mapId,
			players = if phase == "Waiting" then { playerId } else { playerId, opponentId },
			phase = phase,
			round = round,
		})
		print("[MockMatch]", phase, roundNumber, score.A, score.B)
	end

	local function publishPlayer(alive: boolean?)
		local stats = MockAugments.playerStats(data.player.stats, owned)
		local snapshot: { Types.OwnedAugment } = {}
		for _, augment in owned do
			table.insert(snapshot, table.clone(augment))
		end
		if alive == false then
			stats.health = 0
		end
		mock.emit.player({
			playerId = playerId,
			team = "A",
			stats = stats,
			weaponId = data.player.weaponId,
			augments = snapshot,
		})
	end

	local function startRound()
		roundNumber += 1
		roundWinner, roundLoser = nil, nil
		pendingOffer = nil
		publish("Countdown", COUNTDOWN_SECONDS)
		resetWeapon()
		publishPlayer()
		local currentSession = session
		task.spawn(function()
			for remaining = COUNTDOWN_SECONDS - 1, 1, -1 do
				task.wait(1)
				if currentSession ~= session or phase ~= "Countdown" then
					return
				end
				publish("Countdown", remaining)
			end
			task.wait(1)
			if currentSession == session and phase == "Countdown" then
				publish("Fighting")
			end
		end)
	end

	local function returnToRoom()
		session += 1
		queued = false
		pendingOffer = nil
		publish("Waiting")
		table.clear(owned)
		publishPlayer()
		mock.emit.room(data.room)
		print("[MockMatch] Returned to room", data.room.id)
	end

	local function finishRound(localWon: boolean)
		if phase ~= "Fighting" then
			return
		end
		roundWinner = if localWon then playerId else opponentId
		roundLoser = if localWon then opponentId else playerId
		if localWon then
			score.A += 1
		else
			score.B += 1
			publishPlayer(false)
		end
		publish("RoundEnd")
		local currentSession = session
		task.delay(0.8, function()
			if currentSession ~= session or phase ~= "RoundEnd" then
				return
			end
			if score.A >= WINS_REQUIRED or score.B >= WINS_REQUIRED then
				publish("MatchEnd")
				task.delay(1.5, function()
					if currentSession == session and phase == "MatchEnd" then
						returnToRoom()
					end
				end)
			elseif localWon then
				-- The opponent's selection is simulated without sending a local offer.
				publish("AugmentSelection")
				task.delay(1, function()
					if currentSession == session and phase == "AugmentSelection" then
						startRound()
					end
				end)
			else
				local choices: { Types.OwnedAugment } = {}
				local candidates = OFFER_ROTATION[(roundNumber - 1) % #OFFER_ROTATION + 1]
				for _, id in candidates do
					local level = 1
					for _, augment in owned do
						if augment.id == id then
							level = augment.level + 1
						end
					end
					table.insert(choices, { id = id, level = level })
				end
				local offer: Types.AugmentOffer = {
					id = string.format("mock-offer-%d-%d", session, roundNumber),
					roundNumber = roundNumber,
					choices = choices,
				}
				pendingOffer = offer
				publish("AugmentSelection")
				mock.emit.augmentOffer(offer)
				print(string.format("[MockMatch] Select augment: 1 %s / 2 %s / 3 %s", choices[1].id, choices[2].id, choices[3].id))
				task.delay(OFFER_SECONDS, function()
					if currentSession == session and pendingOffer == offer then
						startRound()
					end
				end)
			end
		end)
	end

	mock.network.match.join.send = function(payload)
		originalJoin(payload)
		if phase ~= "Waiting" or queued then
			return
		end
		queued = true
		session += 1
		local currentSession = session
		print("[MockMatch] Queued")
		task.delay(0.5, function()
			if currentSession ~= session or not queued then
				return
			end
			queued = false
			score.A, score.B = 0, 0
			roundNumber = 0
			table.clear(owned)
			mock.emit.room(data.room)
			startRound()
		end)
	end

	mock.network.match.leave.send = function(payload)
		originalLeave(payload)
		if queued then
			returnToRoom()
		end
	end
	mock.network.augment.select.send = function(selection)
		originalSelect(selection)
		local offer = pendingOffer
		if phase ~= "AugmentSelection" or not offer or selection.offerId ~= offer.id then
			return
		end
		for _, candidate in offer.choices do
			if candidate.id == selection.augmentId then
				pendingOffer = nil
				local existing = false
				for _, augment in owned do
					if augment.id == candidate.id then
						augment.level = candidate.level
						existing = true
						break
					end
				end
				if not existing then
					table.insert(owned, table.clone(candidate))
				end
				print("[MockMatch] Selected", candidate.id, candidate.level)
				startRound()
				return
			end
		end
	end

	mock.emit.room(data.room)
	publish("Waiting")
	publishPlayer()

	return {
		finishRound = finishRound,
	}
end

return MockMatch
