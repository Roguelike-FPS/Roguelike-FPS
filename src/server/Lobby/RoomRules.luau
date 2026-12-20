--!strict
-- 순수 방 규칙. 방 상태를 직접 바꾼다.
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local FlowConfig = require(Paths.Common.FlowConfig)
local Types = require(Paths.Shared:WaitForChild("Types"))

-- 서버가 들고 있는 방. Shared의 Types.Room과 같은 모양이고, mapId·status가 늘 채워져 있다
-- (Shared에서는 기존 코드 호환을 위해 선택 항목).
export type Room = {
	id: string,
	hostId: number,
	players: { number },
	isPublic: boolean,
	mapId: string,
	status: Types.RoomStatus,
}

local RoomRules = {}

local function isMember(room: Room, userId: number): boolean
	return table.find(room.players, userId) ~= nil
end

function RoomRules.new(code: string, hostId: number, mapId: string): Room
	return {
		id = code,
		hostId = hostId,
		players = { hostId },
		isPublic = false,
		mapId = mapId,
		status = "Open",
	}
end

function RoomRules.join(room: Room, userId: number): (boolean, ("Full" | "NotOpen" | "Already")?)
	if room.status ~= "Open" then
		return false, "NotOpen"
	end
	if isMember(room, userId) then
		return false, "Already"
	end
	if #room.players >= FlowConfig.MAX_ROOM_PLAYERS then
		return false, "Full"
	end
	table.insert(room.players, userId)
	return true, nil
end

function RoomRules.leave(room: Room, userId: number): "Closed" | "Left" | "Ignored" | "NotMember"
	if not isMember(room, userId) then
		return "NotMember"
	end
	if room.status == "Starting" then
		return "Ignored"
	end
	if userId == room.hostId then
		return "Closed"
	end
	table.remove(room.players, table.find(room.players, userId) :: number)
	return "Left"
end

function RoomRules.selectMap(
	room: Room,
	by: number,
	mapId: string,
	isKnownMap: (string) -> boolean
): (boolean, ("NotHost" | "UnknownMap" | "NotOpen")?)
	if room.status ~= "Open" then
		return false, "NotOpen"
	end
	if by ~= room.hostId then
		return false, "NotHost"
	end
	if not isKnownMap(mapId) then
		return false, "UnknownMap"
	end
	room.mapId = mapId
	return true, nil
end

function RoomRules.canStart(room: Room, by: number): (boolean, ("NotHost" | "NotEnoughPlayers" | "NotOpen")?)
	if room.status ~= "Open" then
		return false, "NotOpen"
	end
	if by ~= room.hostId then
		return false, "NotHost"
	end
	if #room.players < FlowConfig.MAX_ROOM_PLAYERS then
		return false, "NotEnoughPlayers"
	end
	return true, nil
end

function RoomRules.markStarting(room: Room)
	room.status = "Starting"
end

function RoomRules.reopen(room: Room)
	room.status = "Open"
end

function RoomRules.guestOf(room: Room): number?
	for _, id in room.players do
		if id ~= room.hostId then
			return id
		end
	end
	return nil
end

return RoomRules
