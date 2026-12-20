--!strict
local MockNetwork = require(script.Parent.MockNetwork)

-- One mock per client play session. Studio inspection uses the same instance.
local mock = MockNetwork.new()
local sendMovement = mock.network.movement.send
local lastState: string? = nil
mock.network.movement.send = function(request)
	sendMovement(request)
	if request.state ~= lastState then
		lastState = request.state
		print("[MockMovement]", request.state)
	end
end

return mock
