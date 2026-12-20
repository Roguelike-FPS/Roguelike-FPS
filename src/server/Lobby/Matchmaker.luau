--!strict
-- 매칭 담당 1회 처리. 여러 로비 서버 중 잠금을 잡은 한 서버만 짝을 짓는다.
-- 순서: 잠금 → 대기열 읽기 → 짝짓기 → 두 사람 점유 → 경기 기록 → 우편함 → 대기열에서 삭제.
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local FlowConfig = require(Paths.Common.FlowConfig)
local StoreTypes = require(Paths.Common.Store.StoreTypes)
local Matchmaking = require(script.Parent.Matchmaking)

type Store = StoreTypes.Store

export type Deps = {
	store: Store,
	jobId: string,
	now: () -> number,
	newServerId: () -> string,
	newMatchId: () -> string,
	pickMap: () -> string,
}

export type Matchmaker = {
	tick: (self: Matchmaker) -> number,
}

local LOCK_NAME = "matchmaker"

local Matchmaker = {}

function Matchmaker.new(deps: Deps): Matchmaker
	local self = {}

	function self.tick(_self: Matchmaker): number
		local store = deps.store
		if not store:tryLock(LOCK_NAME, deps.jobId, FlowConfig.LEADER_LOCK_TTL) then
			return 0
		end
		local pairs_ = Matchmaking.pair(store:queueOldest(FlowConfig.QUEUE_READ_LIMIT))
		local made = 0
		for _, pair in pairs_ do
			local first, second = pair[1], pair[2]
			local matchId = deps.newMatchId()
			if store:queueClaim(first.userId, matchId) then
				if store:queueClaim(second.userId, matchId) then
					local serverId = deps.newServerId()
					store:put("Match", serverId, {
						matchId = matchId,
						serverId = serverId,
						mode = "Random",
						mapId = deps.pickMap(),
						players = { A = first.userId, B = second.userId },
						createdAt = deps.now(),
					}, FlowConfig.MATCH_RECORD_TTL)
					for _, entry in pair do
						store:inboxPush(
							entry.jobId,
							{ userId = entry.userId, serverId = serverId, matchId = matchId },
							FlowConfig.ASSIGNMENT_TTL
						)
					end
					for _, entry in pair do
						store:queueDelete(entry.userId)
					end
					made += 1
				else
					store:queueUnclaim(first.userId, matchId)
				end
			end
		end
		return made
	end

	return (self :: any) :: Matchmaker
end

return Matchmaker
