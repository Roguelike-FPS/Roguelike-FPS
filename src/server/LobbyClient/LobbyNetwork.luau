--!strict
-- 로비 클라이언트 네트워크 구현체: Interfaces의 Client 타입을 RemoteEvent로 구현한다.
-- RemoteEvent 위치: ReplicatedStorage.Remotes (서버 Common/Remotes가 만든다).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Interfaces = require(Shared:WaitForChild("Interfaces"))
local Types = require(Shared:WaitForChild("Types"))

local function remote(name: string): RemoteEvent
	return ReplicatedStorage:WaitForChild("Remotes"):WaitForChild(name) :: RemoteEvent
end

-- 실은 payload 타입은 아래 LobbyNetwork 타입이 정한다(제네릭으로 두면 추론이 unknown이 되어 경고).
local function command(name: string): Interfaces.ClientCommand<any>
	return {
		send = function(payload: any)
			remote(name):FireServer(payload)
		end,
	}
end

local function event(name: string): Interfaces.ClientEvent<any>
	return {
		subscribe = function(callback: (payload: any) -> ())
			local connection = remote(name).OnClientEvent:Connect(callback)
			return function()
				connection:Disconnect()
			end
		end,
	}
end

export type LobbyNetwork = {
	queue: {
		join: Interfaces.ClientCommand<nil>,
		leave: Interfaces.ClientCommand<nil>,
		state: Interfaces.ClientEvent<Types.QueueState>,
	},
	room: {
		create: Interfaces.ClientCommand<boolean>,
		join: Interfaces.ClientCommand<string>,
		leave: Interfaces.ClientCommand<nil>,
		selectMap: Interfaces.ClientCommand<string>,
		start: Interfaces.ClientCommand<nil>,
		state: Interfaces.ClientEvent<Types.Room?>,
		notice: Interfaces.ClientEvent<Types.RoomNotice>,
	},
}

local LobbyNetwork = {}

function LobbyNetwork.new(): LobbyNetwork
	return {
		queue = {
			join = command("JoinQueue"),
			leave = command("LeaveQueue"),
			state = event("QueueState"),
		},
		room = {
			create = command("CreateRoom"),
			join = command("JoinRoom"),
			leave = command("LeaveRoom"),
			selectMap = command("SelectRoomMap"),
			start = command("StartRoom"),
			state = event("RoomState"),
			notice = event("RoomNotice"),
		},
	}
end

return LobbyNetwork
