--!strict
-- 테스트용 시계와 지연 실행. advance로 시간을 앞당기면 기한이 된 콜백을 시각 순서대로 실행한다.
local FakeScheduler = {}

export type FakeScheduler = {
	now: () -> number,
	delay: (seconds: number, fn: () -> ()) -> (),
	advance: (seconds: number) -> (),
}

function FakeScheduler.new(start: number?): FakeScheduler
	local current = start or 0
	local seq = 0
	local pending: { { at: number, seq: number, fn: () -> () } } = {}

	local function now(): number
		return current
	end

	local function delay(seconds: number, fn: () -> ())
		seq += 1
		table.insert(pending, { at = current + seconds, seq = seq, fn = fn })
	end

	local function advance(seconds: number)
		local target = current + seconds
		while true do
			local bestIndex: number? = nil
			for i, item in pending do
				if item.at <= target then
					local best = if bestIndex then pending[bestIndex] else nil
					if not best or item.at < best.at or (item.at == best.at and item.seq < best.seq) then
						bestIndex = i
					end
				end
			end
			if not bestIndex then
				break
			end
			local item = table.remove(pending, bestIndex) :: any
			current = math.max(current, item.at)
			item.fn()
		end
		current = target
	end

	return { now = now, delay = delay, advance = advance }
end

return FakeScheduler
