local RunService = game:GetService("RunService")

-- Studio-only composition root while the client is developed independently.
if RunService:IsStudio() then
	local MockNetwork = require(script.mocks.MockNetwork)
	local MockData = require(script.mocks.MockData)
	local MockSmoke = require(script.mocks.MockSmoke)
	local mock = MockNetwork.new()
	MockSmoke.run(mock.network, mock, MockData.new())
end
