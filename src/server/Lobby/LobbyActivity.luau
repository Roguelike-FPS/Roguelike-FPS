--!strict
-- 한 사람은 한 번에 하나만: 대기 중이면 방 불가, 방 안이면 랜덤매칭 불가, 이동 중이면 아무것도 불가.
export type Activity = "Idle" | "Queued" | "InRoom" | "Moving"
export type Action =
	"JoinQueue"
	| "LeaveQueue"
	| "CreateRoom"
	| "JoinRoom"
	| "LeaveRoom"
	| "SelectRoomMap"
	| "StartRoom"

local ALLOWED: { [Activity]: { [Action]: boolean } } = {
	Idle = { JoinQueue = true, CreateRoom = true, JoinRoom = true },
	Queued = { LeaveQueue = true },
	InRoom = { LeaveRoom = true, SelectRoomMap = true, StartRoom = true },
	Moving = {},
}

export type Tracker = {
	get: (self: Tracker, userId: number) -> Activity,
	set: (self: Tracker, userId: number, activity: Activity) -> (),
	clear: (self: Tracker, userId: number) -> (),
}

local LobbyActivity = {}

function LobbyActivity.allows(activity: Activity, action: Action): boolean
	return ALLOWED[activity][action] == true
end

function LobbyActivity.newTracker(): Tracker
	local states: { [number]: Activity } = {}
	local tracker = {}
	function tracker.get(_self: Tracker, userId: number): Activity
		return states[userId] or "Idle"
	end
	function tracker.set(_self: Tracker, userId: number, activity: Activity)
		states[userId] = if activity == "Idle" then nil else activity
	end
	function tracker.clear(_self: Tracker, userId: number)
		states[userId] = nil
	end
	return (tracker :: any) :: Tracker
end

return LobbyActivity
