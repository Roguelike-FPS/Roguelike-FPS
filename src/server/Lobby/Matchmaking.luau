--!strict
-- 순수 짝짓기: 먼저 온 순서로 둘씩. 점유된 항목·같은 사람은 제외.
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local StoreTypes = require(Paths.Common.Store.StoreTypes)

export type QueueEntry = StoreTypes.QueueEntry

local Matchmaking = {}

function Matchmaking.pair(entries: { QueueEntry }): ({ { QueueEntry } }, { QueueEntry })
	local sorted = table.clone(entries)
	table.sort(sorted, function(a, b)
		if a.joinedAt ~= b.joinedAt then
			return a.joinedAt < b.joinedAt
		end
		return a.userId < b.userId
	end)

	local seen: { [number]: boolean } = {}
	local open: { QueueEntry } = {}
	for _, entry in sorted do
		if entry.claimedBy == nil and not seen[entry.userId] then
			seen[entry.userId] = true
			table.insert(open, entry)
		end
	end

	local pairs_: { { QueueEntry } } = {}
	local i = 1
	while i + 1 <= #open do
		table.insert(pairs_, { open[i], open[i + 1] })
		i += 2
	end
	local rest: { QueueEntry } = {}
	if i == #open then
		table.insert(rest, open[i])
	end
	return pairs_, rest
end

return Matchmaking
