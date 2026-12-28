--!strict
-- 라운드 진행: Countdown → Fighting → RoundEnd → AugmentSelection(패자) → 다음 Countdown … 3선승이면 onWon.
-- 라운드마다 번호를 반드시 올린다. 클라이언트는 번호가 바뀔 때만 탈락 상태를 푼다(설계서 3절 규칙 1).
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local MatchConfig = require(script.Parent.MatchConfig)
local Types = require(Paths.Shared:WaitForChild("Types"))

export type Deps = {
	players: { A: number, B: number },
	delay: (seconds: number, fn: () -> ()) -> (),
	send: (phase: Types.MatchPhase, round: Types.RoundState) -> (),
	prepare: (onReady: () -> ()) -> (),
	openCombat: () -> (),
	closeCombat: () -> (),
	-- 패자의 선택이 끝나면(시간 초과 포함) onDone을 부른다.
	selectAugment: (loserUserId: number, roundNumber: number, onDone: () -> ()) -> (),
	onWon: (winnerUserId: number) -> (),
}

export type RoundFlow = {
	start: (self: RoundFlow) -> (),
	died: (self: RoundFlow, userId: number) -> (),
	stop: (self: RoundFlow) -> (),
	state: (self: RoundFlow) -> Types.RoundState,
	decided: (self: RoundFlow) -> number?,
}

local RoundFlow = {}

function RoundFlow.new(deps: Deps): RoundFlow
	local phase: "Idle" | "Countdown" | "Fighting" | "RoundEnd" | "AugmentSelection" | "Stopped" = "Idle"
	local number = 0
	local score = { A = 0, B = 0 }
	local winner: number? = nil
	local loser: number? = nil
	local remaining: number? = nil
	local ready = false
	local self = {}

	local function snapshot(): Types.RoundState
		return {
			number = number,
			score = { A = score.A, B = score.B },
			remainingTime = remaining,
			winner = winner,
			loser = loser,
		}
	end

	local function decided(): number?
		if score.A >= MatchConfig.WINS_REQUIRED then
			return deps.players.A
		elseif score.B >= MatchConfig.WINS_REQUIRED then
			return deps.players.B
		end
		return nil
	end

	-- 예약한 뒤 단계나 라운드가 바뀌었으면 실행하지 않는다.
	local function later(seconds: number, fn: () -> ())
		local atPhase, atNumber = phase, number
		deps.delay(seconds, function()
			if phase == atPhase and number == atNumber then
				fn()
			end
		end)
	end

	local function beginFighting()
		phase = "Fighting"
		remaining = nil
		deps.openCombat()
		deps.send("Fighting", snapshot())
	end

	local function countdown()
		phase = "Countdown"
		number += 1
		winner, loser = nil, nil
		ready = false
		remaining = MatchConfig.COUNTDOWN_SECONDS
		local finished = false

		local function tick()
			local left = (remaining :: number) - 1
			if left >= 1 then
				remaining = left
				deps.send("Countdown", snapshot())
				later(1, tick)
			elseif ready then
				beginFighting()
			else
				finished = true
			end
		end

		-- 상태를 먼저 보내야 클라이언트가 새 라운드로 초기화한 뒤 스폰 정보를 받는다.
		deps.send("Countdown", snapshot())
		later(1, tick)

		local current = number
		deps.prepare(function()
			if phase ~= "Countdown" or number ~= current or ready then
				return
			end
			ready = true
			if finished then
				beginFighting()
			end
		end)
	end

	-- 끝난 라운드의 번호와 승패를 그대로 둔 채 패자를 기다린다. 남은 시간은 화면 표시용이라 0은 보내지 않는다.
	local function selectAugment(loserUserId: number)
		phase = "AugmentSelection"
		remaining = MatchConfig.AUGMENT_SECONDS
		local current = number

		local function tick()
			local left = (remaining :: number) - 1
			if left >= 1 then
				remaining = left
				deps.send("AugmentSelection", snapshot())
				later(1, tick)
			end
		end

		-- 상태를 먼저, 제안을 나중에 보낸다(설계서 3절 규칙 5).
		deps.send("AugmentSelection", snapshot())
		later(1, tick)
		deps.selectAugment(loserUserId, current, function()
			if phase == "AugmentSelection" and number == current then
				countdown()
			end
		end)
	end

	function self.start(_self)
		if phase == "Idle" then
			countdown()
		end
	end

	function self.died(_self, userId: number)
		if phase ~= "Fighting" and not (phase == "Countdown" and ready) then
			return
		end
		local players = deps.players
		if userId == players.A then
			score.B += 1
			winner = players.B
		elseif userId == players.B then
			score.A += 1
			winner = players.A
		else
			return
		end
		loser = userId
		phase = "RoundEnd"
		remaining = nil
		deps.closeCombat()
		deps.send("RoundEnd", snapshot())
		later(MatchConfig.ROUND_END_TIME, function()
			local champion = decided()
			if champion then
				phase = "Stopped"
				deps.onWon(champion)
			else
				selectAugment(userId)
			end
		end)
	end

	function self.stop(_self)
		if phase ~= "Stopped" then
			phase = "Stopped"
			remaining = nil
			deps.closeCombat()
		end
	end

	function self.state(_self): Types.RoundState
		return snapshot()
	end

	function self.decided(_self): number?
		return decided()
	end

	return (self :: any) :: RoundFlow
end

return RoundFlow
