--!strict
-- Store의 실제 구현 (MemoryStoreService). 어떤 오류에서도 던지지 않는다: pcall 후 warn, 실패값 반환.
-- 대기열: 정렬 맵 "LobbyQueue"(키 = userId, 정렬 키 = joinedAt). 나머지: 해시 맵.
local MemoryStoreService = game:GetService("MemoryStoreService")

local StoreTypes = require(script.Parent.StoreTypes)

type Store = StoreTypes.Store
type QueueEntry = StoreTypes.QueueEntry

local HASH_NAMES: { [string]: string } = {
	Match = "Matches",
	Room = "Rooms",
	PendingJoin = "PendingJoins",
	Restore = "Restores",
}
-- 점유된 항목·취소 표시의 유지 시간(초). 점유 후 매칭 담당이 곧바로 지운다.
local CLAIM_TTL = 60
local REMOVED_TTL = 5

local function nowSeconds(): number
	return DateTime.now().UnixTimestampMillis / 1000
end

local function try<T>(label: string, fallback: T, fn: () -> T): T
	local ok, result = pcall(fn)
	if not ok then
		warn("[Store]", label, result)
		return fallback
	end
	return result
end

local MemoryStoreBackend = {}

function MemoryStoreBackend.new(): Store
	local queue = MemoryStoreService:GetSortedMap("LobbyQueue")
	local locks = MemoryStoreService:GetHashMap("Locks")
	local inbox = MemoryStoreService:GetHashMap("Inbox")
	local hashes: { [string]: MemoryStoreHashMap } = {}
	for kind, name in HASH_NAMES do
		hashes[kind] = MemoryStoreService:GetHashMap(name)
	end

	local store = {}

	function store.queuePut(_self, entry: QueueEntry, ttl: number)
		try("queuePut", nil, function()
			local value = { userId = entry.userId, jobId = entry.jobId, joinedAt = entry.joinedAt }
			queue:SetAsync(tostring(entry.userId), value, ttl, entry.joinedAt)
			return nil
		end)
	end

	function store.queueRefresh(_self, userId: number, ttl: number): boolean
		return try("queueRefresh", false, function()
			local done = false
			queue:UpdateAsync(tostring(userId), function(old: any, sortKey: any)
				done = false
				if old == nil or old.claimedBy ~= nil or old.removed then
					return nil
				end
				done = true
				return old, sortKey
			end, ttl)
			return done
		end)
	end

	function store.queueOldest(_self, limit: number): { QueueEntry }
		return try("queueOldest", {}, function()
			local items = queue:GetRangeAsync(Enum.SortDirection.Ascending, limit)
			local list: { QueueEntry } = {}
			for _, item in items do
				local v = item.value
				if type(v) == "table" and not v.removed then
					table.insert(
						list,
						{ userId = v.userId, jobId = v.jobId, joinedAt = v.joinedAt, claimedBy = v.claimedBy }
					)
				end
			end
			return list
		end)
	end

	function store.queueClaim(_self, userId: number, matchId: string): boolean
		return try("queueClaim", false, function()
			local done = false
			queue:UpdateAsync(tostring(userId), function(old: any, sortKey: any)
				done = false
				if old == nil or old.claimedBy ~= nil or old.removed then
					return nil
				end
				old.claimedBy = matchId
				done = true
				return old, sortKey
			end, CLAIM_TTL)
			return done
		end)
	end

	function store.queueUnclaim(_self, userId: number, matchId: string)
		try("queueUnclaim", nil, function()
			queue:UpdateAsync(tostring(userId), function(old: any, sortKey: any)
				if old == nil or old.claimedBy ~= matchId then
					return nil
				end
				old.claimedBy = nil
				return old, sortKey
			end, CLAIM_TTL)
			return nil
		end)
	end

	function store.queueRemoveIfUnclaimed(_self, userId: number): boolean
		return try("queueRemoveIfUnclaimed", false, function()
			local claimed = false
			local marked = false
			queue:UpdateAsync(tostring(userId), function(old: any, sortKey: any)
				claimed, marked = false, false
				if old == nil or old.removed then
					return nil
				end
				if old.claimedBy ~= nil then
					claimed = true
					return nil
				end
				old.removed = true
				marked = true
				return old, sortKey
			end, REMOVED_TTL)
			if claimed then
				return false
			end
			if marked then
				queue:RemoveAsync(tostring(userId))
			end
			return true
		end)
	end

	function store.queueDelete(_self, userId: number)
		try("queueDelete", nil, function()
			queue:RemoveAsync(tostring(userId))
			return nil
		end)
	end

	function store.tryLock(_self, name: string, owner: string, ttl: number): boolean
		return try("tryLock", false, function()
			local got = false
			locks:UpdateAsync(name, function(old: any)
				got = false
				if old ~= nil and old.owner ~= owner then
					return nil
				end
				got = true
				return { owner = owner }
			end, ttl)
			return got
		end)
	end

	function store.inboxPush(_self, jobId: string, assignment, ttl: number)
		try("inboxPush", nil, function()
			local item = {
				userId = assignment.userId,
				serverId = assignment.serverId,
				matchId = assignment.matchId,
				expiresAt = nowSeconds() + ttl,
			}
			inbox:UpdateAsync(jobId, function(old: any)
				local list = if type(old) == "table" then old else {}
				table.insert(list, item)
				return list
			end, ttl)
			return nil
		end)
	end

	function store.inboxTake(_self, jobId: string)
		return try("inboxTake", {}, function()
			local taken: { any } = {}
			inbox:UpdateAsync(jobId, function(old: any)
				taken = if type(old) == "table" then old else {}
				if #taken == 0 then
					return nil
				end
				return {}
			end, REMOVED_TTL)
			local out = {}
			local t = nowSeconds()
			for _, item in taken do
				if type(item) == "table" and (item.expiresAt or 0) > t then
					table.insert(out, { userId = item.userId, serverId = item.serverId, matchId = item.matchId })
				end
			end
			return out
		end)
	end

	function store.put(_self, kind, key: string, value: any, ttl: number)
		try("put " .. kind, nil, function()
			hashes[kind]:SetAsync(key, value, ttl)
			return nil
		end)
	end

	function store.putIfAbsent(_self, kind, key: string, value: any, ttl: number): boolean
		return try("putIfAbsent " .. kind, false, function()
			local wrote = false
			hashes[kind]:UpdateAsync(key, function(old: any)
				wrote = false
				if old ~= nil then
					return nil
				end
				wrote = true
				return value
			end, ttl)
			return wrote
		end)
	end

	function store.get(_self, kind, key: string): any?
		return try("get " .. kind, nil, function()
			return hashes[kind]:GetAsync(key)
		end)
	end

	function store.delete(_self, kind, key: string)
		try("delete " .. kind, nil, function()
			hashes[kind]:RemoveAsync(key)
			return nil
		end)
	end

	return (store :: any) :: Store
end

return MemoryStoreBackend
