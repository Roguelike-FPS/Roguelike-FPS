--!strict
-- 경기 장소 개발용 채팅 명령. Studio이거나 PlaceConfig의 devCommands가 true일 때만 동작한다.
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local ChatCommands = require(Paths.Common.ChatCommands)

local DevCommands = {}

function DevCommands.install(surrender: (player: Player) -> (), winRound: (player: Player) -> ())
	ChatCommands.register("/항복", function(player: Player)
		surrender(player)
	end, "/surrender")
	ChatCommands.register("/라운드승", function(player: Player)
		winRound(player)
	end, "/winround")
end

return DevCommands
