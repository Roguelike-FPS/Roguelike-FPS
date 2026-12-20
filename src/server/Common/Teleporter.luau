--!strict
-- TeleportAsync 감싸기: 재시도, Flooded 대기, 성공 판정.
-- 성공 = 플레이어가 이 서버를 떠남(진입 스크립트가 PlayerRemoving에서 left 호출).
-- 실패 = TeleportInitFailed 보고(진입 스크립트가 reportFailure 호출) 또는 호출 오류, 또는 시간 제한.
local FlowConfig = require(script.Parent.FlowConfig)

export type Deps = {
	teleportAsync: (placeId: number, players: { Player }, options: TeleportOptions) -> (),
	delay: (seconds: number, fn: () -> ()) -> (),
}

export type Teleporter = {
	toReserved: (self: Teleporter, player: Player, placeId: number, serverId: string, onDone: (boolean) -> ()) -> (),
	toServer: (self: Teleporter, player: Player, placeId: number, jobId: string, onDone: (boolean) -> ()) -> (),
	toPlace: (self: Teleporter, players: { Player }, placeId: number) -> (),
	reportFailure: (self: Teleporter, player: Player, result: Enum.TeleportResult) -> (),
	left: (self: Teleporter, player: Player) -> (),
}

type Attempt = {
	player: Player,
	placeId: number,
	makeOptions: () -> TeleportOptions,
	retriesLeft: number,
	onDone: (boolean) -> (),
	token: number,
}

local Teleporter = {}

function Teleporter.new(deps: Deps): Teleporter
	local attempts: { [number]: Attempt } = {}
	local nextToken = 0
	local self = {}

	local function finish(userId: number, ok: boolean)
		local a = attempts[userId]
		if a then
			attempts[userId] = nil
			a.onDone(ok)
		end
	end

	local fail: (userId: number, flooded: boolean) -> ()

	local function fire(userId: number)
		local a = attempts[userId]
		if not a then
			return
		end
		nextToken += 1
		local token = nextToken
		a.token = token
		deps.delay(FlowConfig.ARRIVAL_TIMEOUT, function()
			local current = attempts[userId]
			if current and current.token == token then
				finish(userId, false)
			end
		end)
		local ok = pcall(deps.teleportAsync, a.placeId, { a.player }, a.makeOptions())
		if not ok and attempts[userId] and attempts[userId].token == token then
			fail(userId, false)
		end
	end

	fail = function(userId: number, flooded: boolean)
		local a = attempts[userId]
		if not a then
			return
		end
		if flooded then
			a.token = -1 -- 대기 중에는 시간 제한 무효
			deps.delay(FlowConfig.FLOODED_WAIT, function()
				local current = attempts[userId]
				if current and current.token == -1 then
					fire(userId)
				end
			end)
			return
		end
		if a.retriesLeft > 0 then
			a.retriesLeft -= 1
			fire(userId)
		else
			finish(userId, false)
		end
	end

	local function start(player: Player, placeId: number, makeOptions: () -> TeleportOptions, onDone: (boolean) -> ())
		local userId = player.UserId
		finish(userId, false) -- 이전 시도가 남아 있으면 실패로 닫는다
		attempts[userId] = {
			player = player,
			placeId = placeId,
			makeOptions = makeOptions,
			retriesLeft = FlowConfig.TELEPORT_RETRIES,
			onDone = onDone,
			token = 0,
		}
		fire(userId)
	end

	function self.toReserved(_self, player: Player, placeId: number, serverId: string, onDone: (boolean) -> ())
		start(player, placeId, function()
			local options = Instance.new("TeleportOptions")
			options.ReservedServerId = serverId
			return options
		end, onDone)
	end

	function self.toServer(_self, player: Player, placeId: number, jobId: string, onDone: (boolean) -> ())
		start(player, placeId, function()
			local options = Instance.new("TeleportOptions")
			options.ServerInstanceId = jobId
			return options
		end, onDone)
	end

	function self.toPlace(_self, players: { Player }, placeId: number)
		for _, player in players do
			start(player, placeId, function()
				return Instance.new("TeleportOptions")
			end, function() end)
		end
	end

	function self.reportFailure(_self, player: Player, result: Enum.TeleportResult)
		fail(player.UserId, result == Enum.TeleportResult.Flooded)
	end

	function self.left(_self, player: Player)
		finish(player.UserId, true)
	end

	return (self :: any) :: Teleporter
end

return Teleporter
