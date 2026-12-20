--!strict
-- 게임(GameId)별 장소 ID. 장소 ID를 아는 곳은 여기 하나뿐이다.
-- devCommands: 개발용 명령을 켤 게임(개인 테스트 게임만 true).
export type Places = { lobby: number, match: number, devCommands: boolean? }

local PLACES: { [number]: Places } = {
	-- Task 12에서 채움: [GameId] = { lobby = 로비 장소 ID, match = 경기 장소 ID, devCommands = true },
}

local PlaceConfig = {}

function PlaceConfig.resolve(tbl: { [number]: Places }, gameId: number): Places?
	return tbl[gameId]
end

function PlaceConfig.current(): Places?
	return PlaceConfig.resolve(PLACES, game.GameId)
end

return PlaceConfig
