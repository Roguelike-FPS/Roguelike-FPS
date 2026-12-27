--!strict
-- 게임(GameId)별 장소 ID. 장소 ID를 아는 곳은 여기 하나뿐이다.
-- devCommands: 개발용 명령(/항복)을 켤 게임. 출시 전에 팀 게임은 false로 바꾼다.
export type Places = { lobby: number, match: number, devCommands: boolean? }

local PLACES: { [number]: Places } = {
	-- 팀 게임 "Roguelike-FPS"
	[10782352861] = { lobby = 87752875786201, match = 75094963159446, devCommands = true },
	-- 서형 테스트 게임 "로그라이크-FPS-로비"
	[10791299494] = { lobby = 114910027094561, match = 89519240067687, devCommands = true },
}

local PlaceConfig = {}

function PlaceConfig.resolve(tbl: { [number]: Places }, gameId: number): Places?
	return tbl[gameId]
end

function PlaceConfig.current(): Places?
	return PlaceConfig.resolve(PLACES, game.GameId)
end

return PlaceConfig
