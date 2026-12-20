--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Interfaces = require(Shared:WaitForChild("Interfaces"))
local MockNetwork = require(script.Parent.MockNetwork)
local MockData = require(script.Parent.MockData)

local MockSmoke = {}

function MockSmoke.run(network: Interfaces.ClientNetwork, mock: MockNetwork.Mock, data: typeof(MockData.new()))
	local responses = 0
	local disconnect = network.combat.hit.subscribe(function(hit)
		assert(hit.damage == data.hit.damage, "Unexpected damage")
		responses += 1
	end)
	local disconnectWeapon = network.combat.weapon.subscribe(function(weapon)
		assert(weapon.ammo == data.weapon.ammo, "Unexpected ammo")
		responses += 1
	end)
	local disconnectOffer = network.augment.offer.subscribe(function(offer)
		assert(#offer.choices == 3, "Expected three augment choices")
		responses += 1
	end)
	local disconnectMatch = network.match.state.subscribe(function(match)
		assert(match.phase == "Fighting", "Unexpected match phase")
		responses += 1
	end)

	network.combat.fire.send({ aimDirection = data.projectile.direction })
	network.combat.reload.send(nil)
	network.augment.select.send({ offerId = data.offer.id, augmentId = data.offer.choices[1].id })
	network.match.join.send(nil)
	assert(#mock.requests == 4 and mock.requests[1].name == "FireShot", "Fire request not recorded")
	assert(mock.requests[2].name == "Reload", "Reload request not recorded")
	assert(mock.requests[3].name == "SelectAugment", "Selection request not recorded")
	assert(mock.requests[4].name == "JoinQueue", "Queue request not recorded")

	mock.emit.hit(data.hit)
	mock.emit.weapon(data.weapon)
	mock.emit.augmentOffer(data.offer)
	mock.emit.match(data.match)
	assert(responses == 4, "Expected four callbacks")

	disconnect()
	disconnectWeapon()
	disconnectOffer()
	disconnectMatch()
	mock.emit.hit(data.hit)
	assert(responses == 4, "Disconnected callback fired again")
	mock.clearRequests()
	assert(#mock.requests == 0, "Request log was not cleared")
	print("[MockSmoke] PASS: 4 requests, 4 responses, disconnect and reset")
end

return MockSmoke
