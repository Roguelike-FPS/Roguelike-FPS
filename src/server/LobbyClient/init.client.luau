--!strict
-- 로비 장소 클라이언트 진입점 (서형 담당). 경기 장소 클라이언트는 src/client (희재 담당).
local LobbyNetwork = require(script.LobbyNetwork)
local LobbyUi = require(script.LobbyUi)

LobbyUi.mount(LobbyNetwork.new())
