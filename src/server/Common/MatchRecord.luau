--!strict
-- 경기 기록: 예약 경기 서버 ID(serverId) → 누가 어떤 맵에서 싸우는지. Custom이면 players.A가 방장.
export type Mode = "Random" | "Custom"
export type Side = "A" | "B"
export type MatchRecord = {
	matchId: string,
	serverId: string,
	mode: Mode,
	mapId: string,
	players: { A: number, B: number },
	roomCode: string?,
	createdAt: number,
}

local MatchRecord = {}

local function nonEmpty(v: any): boolean
	return type(v) == "string" and v ~= ""
end

function MatchRecord.validate(value: any): MatchRecord?
	if type(value) ~= "table" then
		return nil
	end
	if not (nonEmpty(value.matchId) and nonEmpty(value.serverId) and nonEmpty(value.mapId)) then
		return nil
	end
	if value.mode ~= "Random" and value.mode ~= "Custom" then
		return nil
	end
	local p = value.players
	if type(p) ~= "table" or type(p.A) ~= "number" or type(p.B) ~= "number" or p.A == p.B then
		return nil
	end
	if value.mode == "Custom" and not nonEmpty(value.roomCode) then
		return nil
	end
	if type(value.createdAt) ~= "number" then
		return nil
	end
	return value :: MatchRecord
end

function MatchRecord.sideOf(r: MatchRecord, userId: number): Side?
	if r.players.A == userId then
		return "A"
	elseif r.players.B == userId then
		return "B"
	end
	return nil
end

function MatchRecord.opponentOf(r: MatchRecord, userId: number): number?
	local side = MatchRecord.sideOf(r, userId)
	if side == "A" then
		return r.players.B
	elseif side == "B" then
		return r.players.A
	end
	return nil
end

return MatchRecord
