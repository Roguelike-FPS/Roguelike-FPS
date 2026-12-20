--!strict
-- 랜덤매칭 대기열: 등록·취소·갱신, 우편함(매칭 담당이 보낸 배정) 확인과 경기 서버 이동.
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local FlowConfig = require(Paths.Common.FlowConfig)
local StoreTypes = require(Paths.Common.Store.StoreTypes)
local Types = require(Paths.Shared:WaitForChild("Types"))
local LobbyActivity = require(script.Parent.LobbyActivity)

export type Deps = {
	store: StoreTypes.Store,
	jobId: string,
	now: () -> number,
	activity: LobbyActivity.Tracker,
	send: (player: Player, state: Types.QueueState) -> (),
	getPlayer: (userId: number) -> Player?,
	teleportToMatch: (player: Player, serverId: string, onDone: (boolean) -> ()) -> (),
}

export type QueueService = {
	join: (self: QueueService, player: Player) -> (),
	leave: (self: QueueService, player: Player) -> (),
	refresh: (self: QueueService) -> (),
	pollInbox: (self: QueueService) -> (),
	playerRemoving: (self: QueueService, player: Player) -> (),
}

local QueueService = {}

function QueueService.new(deps: Deps): QueueService
	local joinedAt: { [number]: number } = {}
	local self = {}

	function self.join(_self, player: Player)
		local userId = player.UserId
		if not LobbyActivity.allows(deps.activity:get(userId), "JoinQueue") then
			return
		end
		local at = deps.now()
		joinedAt[userId] = at
		deps.store:queuePut({ userId = userId, jobId = deps.jobId, joinedAt = at }, FlowConfig.QUEUE_ENTRY_TTL)
		deps.activity:set(userId, "Queued")
		deps.send(player, { status = "Searching", elapsed = 0 })
	end

	function self.leave(_self, player: Player)
		local userId = player.UserId
		if not LobbyActivity.allows(deps.activity:get(userId), "LeaveQueue") then
			return
		end
		if deps.store:queueRemoveIfUnclaimed(userId) then
			joinedAt[userId] = nil
			deps.activity:set(userId, "Idle")
			deps.send(player, { status = "Idle" })
		end
	end

	function self.refresh(_self)
		for userId, at in joinedAt do
			local player = deps.getPlayer(userId)
			if player and deps.activity:get(userId) == "Queued" then
				deps.store:queueRefresh(userId, FlowConfig.QUEUE_ENTRY_TTL)
				deps.send(player, { status = "Searching", elapsed = deps.now() - at })
			end
		end
	end

	function self.pollInbox(_self)
		for _, assignment in deps.store:inboxTake(deps.jobId) do
			local player = deps.getPlayer(assignment.userId)
			if player then
				local userId = assignment.userId
				joinedAt[userId] = nil
				deps.activity:set(userId, "Moving")
				deps.send(player, { status = "Found" })
				deps.send(player, { status = "Teleporting" })
				deps.teleportToMatch(player, assignment.serverId, function(ok: boolean)
					if not ok then
						deps.activity:set(userId, "Idle")
						deps.send(player, { status = "Failed", reason = "MoveFailed" })
					end
				end)
			end
		end
	end

	function self.playerRemoving(_self, player: Player)
		local userId = player.UserId
		joinedAt[userId] = nil
		deps.store:queueDelete(userId)
		deps.activity:clear(userId)
	end

	return (self :: any) :: QueueService
end

return QueueService
