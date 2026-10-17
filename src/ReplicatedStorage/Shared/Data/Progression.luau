--!nonstrict
-- Progression.luau (Bot 4) -- pure match-reward calculation. Credits are EARNED, cosmetic-only currency.
-- The contract's player-data schema (§8) has `credits` but no XP/levels, so no level curve exists yet.
-- All numbers live in Adapter.Rewards (-> Config.Economy once Bot 1 approves) and are PROPOSED.
local Progression = {}

-- stats = {eliminations, assists?, won:boolean}; rewards = Adapter.Rewards. Server-only caller.
function Progression.matchReward(stats, rewards)
	local elim = math.max(0, math.floor(tonumber(stats.eliminations) or 0))
	local credits = elim * rewards.CreditsPerElimination
	credits += stats.won and rewards.CreditsWinBonus or rewards.CreditsLossBonus
	return { credits = math.min(credits, rewards.CreditsMatchCap) }
end

-- Bot 1 ruling: only matches that finish normally pay. Aborted / BothTeamsEmpty / EmptyTeam (forfeit) pay nothing in M1.
-- Whitelist, so an unknown/new reason pays nothing until reviewed.
Progression.PAYING_REASONS = { TargetScore = true, TimeUp = true }
function Progression.paysCredits(reason)
	return Progression.PAYING_REASONS[reason] == true
end

-- Deterministic 32-bit FNV-1a, two seeds => 16 hex chars. Only used to shorten over-long opaque match ids.
local function fnv(s, seed)
	local h = seed
	for i = 1, #s do
		h = bit32.bxor(h, string.byte(s, i))
		h = (h * 16777619) % 4294967296
	end
	return h
end

-- B4-01 (Bot 4 side): matchId is an OPAQUE non-empty string (Bot 1 owns uniqueness: JobId + boot stamp + counter; a number
-- is tolerated and stringified). Key format stays "match:<matchId>:<userId>" (<= 64 chars, [%w_%-.:]). Ids that are too
-- long or contain other characters are replaced by a deterministic hash, so the key is stable across retries/servers' reads.
-- Returns nil for an empty/invalid matchId (=> nothing is paid).
function Progression.rewardTxId(matchId, userId)
	if type(matchId) == "number" then
		matchId = tostring(matchId)
	end
	if type(matchId) ~= "string" or #matchId == 0 or type(userId) ~= "number" or userId ~= math.floor(userId) then
		return nil
	end
	local uid = string.format("%d", userId)
	local id = matchId
	if #id + #uid + 7 > 64 or string.match(id, "^[%w_%-%.:]+$") == nil then
		id = string.format("h%08x%08x", fnv(matchId, 2166136261), fnv(matchId, 5381))
	end
	return "match:" .. id .. ":" .. uid
end

-- B4-05 payout rule (DOCUMENTED DECISION): a player is paid for a normally finished match (TargetScore/TimeUp) iff they
-- were PRESENT on Red or Blue when Results began (roster) AND have a persistable profile (checked by the caller).
-- Kills/deaths default to 0, so a present player with no stat row still gets the loss bonus and matches+1.
-- NOT paid: leavers (no session), Spectators/overflow (no team), guests (no profile), and any non-normal ending.
-- (A present-but-idle player gets the loss bonus, same as an idle player with one death did before: values are provisional CR-6 placeholders.)
-- roster = { {userId, team} }, stats = { {userId, kills, deaths} }. Returns { {userId, reward, won} } sorted by userId.
function Progression.settleMatch(roster, stats, winner, rewards)
	local byId = {}
	for _, s in ipairs(stats or {}) do
		byId[s.userId] = s
	end
	local out = {}
	for _, r in ipairs(roster or {}) do
		if r.team == "Red" or r.team == "Blue" then
			local s = byId[r.userId]
			local kills = s and math.max(0, math.floor(tonumber(s.kills) or 0)) or 0
			local deaths = s and math.max(0, math.floor(tonumber(s.deaths) or 0)) or 0
			local won = winner ~= "Draw" and r.team == winner
			local reward = Progression.matchReward({ eliminations = kills, won = won }, rewards)
			reward.stats = { eliminations = kills, deaths = deaths, matches = 1, wins = won and 1 or 0 }
			table.insert(out, { userId = r.userId, reward = reward, won = won })
		end
	end
	table.sort(out, function(a, b)
		return a.userId < b.userId
	end)
	return out
end

return Progression
