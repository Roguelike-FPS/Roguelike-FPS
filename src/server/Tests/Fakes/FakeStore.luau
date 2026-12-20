--!strict
-- 메모리 안에서 Store 약속을 그대로 흉내 낸다. 만료는 주입받은 now()로 판단.
local StoreTypes = require((script.Parent.Parent :: any).Server.Common.Store.StoreTypes)

type Store = StoreTypes.Store
type QueueEntry = StoreTypes.QueueEntry
type Item = { value: any, expiresAt: number }

local FakeStore = {}

function FakeStore.new(now: () -> number): Store
	local queue: { [number]: { entry: QueueEntry, expiresAt: number } } = {}
	local locks: { [string]: { owner: string, expiresAt: number } } = {}
	local inbox: { [string]: { Item } } = {}
	local kv: { [string]: { [string]: Item } } = {}

	local function alive(expiresAt: number): boolean
		return now() < expiresAt
	end
	local function liveQueue(userId: number)
		local item = queue[userId]
		if item and alive(item.expiresAt) then
			return item
		end
		queue[userId] = nil
		return nil
	end
	local function bucket(kind: string)
		kv[kind] = kv[kind] or {}
		return kv[kind]
	end

	local store = {}

	function store.queuePut(_self, entry: QueueEntry, ttl: number)
		local copy = table.clone(entry)
		copy.claimedBy = nil
		queue[entry.userId] = { entry = copy, expiresAt = now() + ttl }
	end

	function store.queueRefresh(_self, userId: number, ttl: number): boolean
		local item = liveQueue(userId)
		if not item or item.entry.claimedBy ~= nil then
			return false
		end
		item.expiresAt = now() + ttl
		return true
	end

	function store.queueOldest(_self, limit: number): { QueueEntry }
		local list = {}
		for userId in queue do
			local item = liveQueue(userId)
			if item then
				table.insert(list, table.clone(item.entry))
			end
		end
		table.sort(list, function(a, b)
			if a.joinedAt ~= b.joinedAt then
				return a.joinedAt < b.joinedAt
			end
			return a.userId < b.userId
		end)
		while #list > limit do
			table.remove(list)
		end
		return list
	end

	function store.queueClaim(_self, userId: number, matchId: string): boolean
		local item = liveQueue(userId)
		if not item or item.entry.claimedBy ~= nil then
			return false
		end
		item.entry.claimedBy = matchId
		return true
	end

	function store.queueUnclaim(_self, userId: number, matchId: string)
		local item = liveQueue(userId)
		if item and item.entry.claimedBy == matchId then
			item.entry.claimedBy = nil
		end
	end

	function store.queueRemoveIfUnclaimed(_self, userId: number): boolean
		local item = liveQueue(userId)
		if item and item.entry.claimedBy ~= nil then
			return false
		end
		queue[userId] = nil
		return true
	end

	function store.queueDelete(_self, userId: number)
		queue[userId] = nil
	end

	function store.tryLock(_self, name: string, owner: string, ttl: number): boolean
		local lock = locks[name]
		if lock and alive(lock.expiresAt) and lock.owner ~= owner then
			return false
		end
		locks[name] = { owner = owner, expiresAt = now() + ttl }
		return true
	end

	function store.inboxPush(_self, jobId: string, assignment, ttl: number)
		inbox[jobId] = inbox[jobId] or {}
		table.insert(inbox[jobId], { value = table.clone(assignment), expiresAt = now() + ttl })
	end

	function store.inboxTake(_self, jobId: string)
		local items = inbox[jobId] or {}
		inbox[jobId] = nil
		local out = {}
		for _, item in items do
			if alive(item.expiresAt) then
				table.insert(out, item.value)
			end
		end
		return out
	end

	function store.put(_self, kind, key: string, value: any, ttl: number)
		bucket(kind)[key] = { value = value, expiresAt = now() + ttl }
	end

	function store.putIfAbsent(self, kind, key: string, value: any, ttl: number): boolean
		if store.get(self, kind, key) ~= nil then
			return false
		end
		store.put(self, kind, key, value, ttl)
		return true
	end

	function store.get(_self, kind, key: string): any?
		local item = bucket(kind)[key]
		if item and alive(item.expiresAt) then
			return item.value
		end
		bucket(kind)[key] = nil
		return nil
	end

	function store.delete(_self, kind, key: string)
		bucket(kind)[key] = nil
	end

	return (store :: any) :: Store
end

return FakeStore
