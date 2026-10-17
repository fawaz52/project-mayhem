--!nonstrict
-- Pure match-id generator (no Roblox APIs; inputs injected so it is testable under tools/luau).
-- matchId is a STRING: "<serverPrefix>-<counter>", unique across servers and restarts.
--   * live server : serverPrefix = game.JobId with dashes stripped (32 hex chars)
--   * Studio/empty JobId : "s" .. base36(boot os.time()) .. "x" .. 4 random base36 chars, generated ONCE per server
-- Reward key match:<matchId>:<userId> must satisfy Schema.validId (<=64 chars, [%w_%-%.:]); MAX_LEN keeps room
-- for "match:" (6) + ":" + a 12-char userId.
local MatchIdGenerator = {}
MatchIdGenerator.MAX_LEN = 45

local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"

local function base36(n: number): string
	n = math.max(0, math.floor(n))
	if n == 0 then
		return "0"
	end
	local out = ""
	while n > 0 do
		local d = n % 36
		out = string.sub(B36, d + 1, d + 1) .. out
		n = (n - d) // 36
	end
	return out
end

-- jobId: string? (game.JobId; "" or nil in Studio). osTime: number (os.time()). rand: (n) -> 1..n
function MatchIdGenerator.serverPrefix(jobId: string?, osTime: number, rand: (number) -> number): string
	if type(jobId) == "string" then
		local clean = string.gsub(jobId, "[^%w]", "")
		if #clean > 0 then
			return string.sub(clean, 1, 32)
		end
	end
	local suffix = ""
	for _ = 1, 4 do
		local i = rand(36)
		suffix ..= string.sub(B36, i, i)
	end
	return "s" .. base36(osTime) .. "x" .. suffix
end

function MatchIdGenerator.new(jobId: string?, osTime: number, rand: (number) -> number)
	local self = { Prefix = MatchIdGenerator.serverPrefix(jobId, osTime, rand) }
	-- counter is the per-server match number (MatchMachine.MatchId)
	function self.format(counter: number): string
		local id = ("%s-%d"):format(self.Prefix, math.max(0, math.floor(counter)))
		assert(#id <= MatchIdGenerator.MAX_LEN, "matchId too long")
		return id
	end
	return self
end

return MatchIdGenerator
