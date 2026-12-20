--!strict
-- 경기 장소 개발용: /항복 명령과 서버가 만든 상태 줄. 클라이언트 UI가 생기면 지운다.
local Players = game:GetService("Players")

local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local ChatCommands = require(Paths.Common.ChatCommands)
local Types = require(Paths.Shared:WaitForChild("Types"))

local DevCommands = {}

function DevCommands.install(surrender: (player: Player) -> ())
	ChatCommands.register("/항복", function(player: Player)
		surrender(player)
	end, "/surrender")
end

local function textFor(state: Types.MatchState, userId: number): string
	if state.phase == "Waiting" then
		return "상대를 기다리는 중..."
	elseif state.phase == "MatchEnd" then
		local winner = state.round and state.round.winner
		if winner == nil then
			return "경기 끝"
		end
		return if winner == userId then "승리!" else "패배"
	end
	return "경기 중 (/항복)"
end

function DevCommands.onState(state: Types.MatchState)
	for _, player in Players:GetPlayers() do
		ChatCommands.status(player, textFor(state, player.UserId))
	end
end

return DevCommands
