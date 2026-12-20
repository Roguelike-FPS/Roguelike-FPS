--!strict
-- 6자리 방 코드: 헷갈리는 0/O/1/I/L 제외.
local FlowConfig = require(script.Parent.FlowConfig)

local ALPHABET = FlowConfig.ROOM_CODE_ALPHABET
local LENGTH = FlowConfig.ROOM_CODE_LENGTH

local allowed: { [string]: boolean } = {}
for i = 1, #ALPHABET do
	allowed[string.sub(ALPHABET, i, i)] = true
end

local RoomCode = {}

function RoomCode.generate(rng: Random): string
	local chars = table.create(LENGTH)
	for i = 1, LENGTH do
		local k = rng:NextInteger(1, #ALPHABET)
		chars[i] = string.sub(ALPHABET, k, k)
	end
	return table.concat(chars)
end

function RoomCode.normalize(input: any): string?
	if type(input) ~= "string" then
		return nil
	end
	local code = string.upper((string.gsub(input, "^%s*(.-)%s*$", "%1")))
	if #code ~= LENGTH then
		return nil
	end
	for i = 1, #code do
		if not allowed[string.sub(code, i, i)] then
			return nil
		end
	end
	return code
end

return RoomCode
