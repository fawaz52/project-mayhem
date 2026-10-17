--!nonstrict
-- Pure-logic tests. Run: tools/luau tests/run.luau  (from /workspace/mayhem)
local L = "../src/ServerScriptService/Server/Logic/"
local SpawnSelector = require(L .. "SpawnSelector")
local MatchMachine = require(L .. "MatchMachine")
local TeamBalancer = require(L .. "TeamBalancer")
local ScoreLogic = require(L .. "ScoreLogic")
local EliminationLedger = require(L .. "EliminationLedger")
local ScoreboardLogic = require(L .. "ScoreboardLogic")
local MatchIdGenerator = require(L .. "MatchIdGenerator")
local HitboxPlan = require(L .. "HitboxPlan")
local SanPlan = require(L .. "CosmeticSanitizePlan")

local pass, fail = 0, 0
local function check(name, cond)
	if cond then pass += 1 else fail += 1 print("FAIL: " .. name) end
end

-- MatchMachine
local cfg = { MinPlayersToStart = 2, ScoreLimit = 75, EmptyTeamGraceSeconds = 30, DurationSeconds = 420, IntermissionSeconds = 15, CountdownSeconds = 5, ResultsSeconds = 15 }
local m = MatchMachine.new(cfg, 0)
check("lobby idle with 1 player", m:Step(0, 1, 0, 0) == nil and m.State == "Lobby")
check("lobby->intermission", m:Step(1, 2, 0, 0).to == "Intermission")
check("intermission abort", m:Step(2, 1, 0, 0).to == "Lobby")
m:Step(3, 2, 0, 0)
check("intermission waits", m:Step(10, 2, 0, 0) == nil)
check("intermission->countdown", m:Step(18, 2, 0, 0).to == "Countdown")
check("matchId increments", m.MatchId == 1)
check("countdown->active", m:Step(23, 2, 0, 0).to == "Active")
check("active ticks", m:Step(100, 2, 10, 9) == nil)
local t = m:Step(101, 2, 75, 40)
check("target score ends", t.to == "Results" and t.reason == "TargetScore" and t.winner == "Red")
check("results->lobby", m:Step(200, 2, 75, 40).to == "Lobby")
m:Step(201, 2, 0, 0) m:Step(300, 2, 0, 0) m:Step(310, 2, 0, 0)
check("active again", m.State == "Active" and m.MatchId == 2)
t = m:Step(310 + 421, 2, 30, 31)
check("time up winner Blue", t.reason == "TimeUp" and t.winner == "Blue")
local m2 = MatchMachine.new(cfg, 0)
m2:Step(0, 2, 0, 0) m2:Step(20, 2, 0, 0) m2:Step(26, 2, 0, 0)
check("time up draw", m2:Step(500, 2, 5, 5).winner == "Draw")

-- TeamBalancer
local seq = 0
local rng = function(n) seq += 1 return ((seq - 1) % n) + 1 end
local ids = {} for i = 1, 14 do table.insert(ids, "p" .. i) end
local a = TeamBalancer.assignAll(ids, 6, rng)
local c = { Red = 0, Blue = 0, Spectator = 0 }
for _, tm in a do c[tm] += 1 end
check("6v6 cap with 2 spectators", c.Red == 6 and c.Blue == 6 and c.Spectator == 2)
check("late pick smaller", TeamBalancer.pickTeam({ Red = 3, Blue = 2 }, 6) == "Blue")
check("late pick full", TeamBalancer.pickTeam({ Red = 6, Blue = 6 }, 6) == "Spectator")
check("late pick other full", TeamBalancer.pickTeam({ Red = 6, Blue = 2 }, 6) == "Blue")

-- ScoreLogic
local pts = { PointsPerElimination = 1, TeamKillPoints = 0, SuicidePoints = 0 }
check("enemy kill", ScoreLogic.evaluate("a", "Red", "Blue", pts).counted)
check("friendly no score", not ScoreLogic.evaluate("a", "Red", "Red", pts).counted)
check("env no score", not ScoreLogic.evaluate(nil, nil, "Blue", pts).counted)
check("no victim team", not ScoreLogic.evaluate("a", "Red", nil, pts).counted)

-- SpawnSelector
local V = function(x, z) return { X = x, Y = 0, Z = z } end
local markers = {
	{ Id = "near", Position = V(10, 0), Team = "Red" },
	{ Id = "far", Position = V(300, 0), Team = "Red" },
	{ Id = "mid", Position = V(100, 0), Team = "Red" },
	{ Id = "other", Position = V(500, 0), Team = "Blue" },
}
local opts = { MinEnemyDistance = 60, PreferredEnemyDistance = 120, RecentUsePenaltySeconds = 6, TopCandidates = 1, ExposedPenalty = 50 }
local pick = SpawnSelector.select(markers, "Red", { V(0, 0) }, {}, 0, opts, function() return 1 end)
check("rejects near, picks far/mid tie by id", pick ~= nil and pick.Id ~= "near" and pick.Id ~= "other")
check("only team markers", pick.Team == "Red")
local recent = SpawnSelector.select(markers, "Red", { V(0, 0) }, { far = 0 }, 1, opts, function() return 1 end)
check("recent use penalised", recent.Id == "mid")
local em = { { Id = "e1", Position = V(100, 0), Team = "Red" }, { Id = "e2", Position = V(90, 0), Team = "Red" } }
local exposed = SpawnSelector.select(em, "Red", { V(0, 0) }, {}, 0, opts, function() return 1 end, function(mk) return mk.Id == "e1" end)
check("exposed marker rejected", exposed.Id == "e2")
local allNear = { { Id = "n1", Position = V(10, 0), Team = "Red" }, { Id = "n2", Position = V(40, 0), Team = "Red" } }
check("fallback picks furthest", SpawnSelector.select(allNear, "Red", { V(0, 0) }, {}, 0, opts, function() return 1 end).Id == "n2")
check("no markers -> nil", SpawnSelector.select(markers, "Lobby", {}, {}, 0, opts, function() return 1 end) == nil)

-- ===== v1.2.0 =====
local function activeMachine(extra)
	local c = table.clone(cfg)
	for k, v in extra or {} do c[k] = v end
	local mm = MatchMachine.new(c, 0)
	mm:Step(0, 2, 0, 0) mm:Step(20, 2, 0, 0) mm:Step(26, 2, 0, 0)
	return mm
end

-- item 2: synchronous win check
local w = activeMachine()
check("w: Active", w.State == "Active")
check("w: 74 does not win", w:OnScore(30, 74, 10) == nil and w.State == "Active")
local wt = w:OnScore(31, 75, 10)
check("w: first to 75 wins immediately", wt ~= nil and wt.to == "Results" and wt.winner == "Red" and wt.reason == "TargetScore")
check("w: later scores ignored", w:OnScore(31, 75, 75) == nil and w:OnScore(32, 75, 76) == nil and w.State == "Results")
local w2 = activeMachine()
w2:OnScore(30, 75, 74)
check("w: blue 76 after red 75 cannot flip", w2:OnScore(30, 75, 76) == nil)
local w3 = activeMachine()
check("w: blue wins when blue reaches 75 first", w3:OnScore(30, 74, 75).winner == "Blue")
check("w: OnScore outside Active ignored", MatchMachine.new(cfg, 0):OnScore(0, 75, 0) == nil)
local w4 = activeMachine()
check("w: time-up tie = Draw", w4:Step(26 + 421, 2, 5, 5, 1, 1).winner == "Draw")
local w5 = activeMachine({ TimeUpTieResult = "Blue" })
check("w: time-up tie configurable", w5:Step(26 + 421, 2, 5, 5, 1, 1).winner == "Blue")

-- item 4: empty team rule, MinPlayers, DevSolo, MaxPlayers
local e = activeMachine()
check("e: empty team starts grace, no end", e:Step(100, 1, 0, 0, 1, 0) == nil)
check("e: 29s still active", e:Step(129, 1, 0, 0, 1, 0) == nil)
local et = e:Step(130, 1, 0, 0, 1, 0)
check("e: ends after 30s, other team wins", et ~= nil and et.reason == "EmptyTeam" and et.winner == "Red" and et.to == "Results")
local e2 = activeMachine()
e2:Step(100, 1, 0, 0, 1, 0)
e2:Step(110, 2, 0, 0, 1, 1) -- team refilled: timer resets
check("e: refill resets grace", e2:Step(139, 1, 0, 0, 1, 0) == nil and e2:Step(168, 1, 0, 0, 1, 0) == nil)
local e3 = activeMachine()
e3:Step(100, 1, 0, 0, 0, 1)
check("e: red empty => Blue wins", e3:Step(131, 1, 0, 0, 0, 1).winner == "Blue")
local e4 = activeMachine()
local bt = e4:Step(100, 0, 0, 0, 0, 0)
check("e: both empty -> Lobby", bt ~= nil and bt.to == "Lobby" and bt.reason == "BothTeamsEmpty")
local d = MatchMachine.new({ MinPlayersToStart = 2, DevSolo = true, ScoreLimit = 75, DurationSeconds = 420, IntermissionSeconds = 15, CountdownSeconds = 5, ResultsSeconds = 15 }, 0)
check("solo: DevSolo starts with 1", d:Step(0, 1, 0, 0, 1, 0).to == "Intermission")
d:Step(20, 1, 0, 0, 1, 0) d:Step(26, 1, 0, 0, 1, 0)
check("solo: empty-team rule disabled", d:Step(200, 1, 0, 0, 1, 0) == nil and d.State == "Active")
check("min players default 2", MatchMachine.new(cfg, 0):Step(0, 1, 0, 0) == nil)
check("teamCap 12 -> 6", TeamBalancer.teamCap(6, 12) == 6)
check("teamCap clamps TeamSize to MaxPlayers", TeamBalancer.teamCap(8, 12) == 6 and TeamBalancer.teamCap(6, 8) == 4)
local seq2 = 0
local rng2 = function(n) seq2 += 1 return ((seq2 - 1) % n) + 1 end
local ids2 = {} for i = 1, 20 do table.insert(ids2, "q" .. i) end
local a2 = TeamBalancer.assignAll(ids2, TeamBalancer.teamCap(6, 12), rng2)
local c2 = { Red = 0, Blue = 0, Spectator = 0 }
for _, tm in a2 do c2[tm] += 1 end
check("MaxPlayers 12 enforced, 8 spectate", c2.Red == 6 and c2.Blue == 6 and c2.Spectator == 8)

-- item 6: idempotent per (victim, deathId)
local led = EliminationLedger.new()
check("ledger first claim", led:Claim("v1", 1))
check("ledger duplicate rejected", not led:Claim("v1", 1))
check("ledger new death ok", led:Claim("v1", 2))
check("ledger other victim same id ok", led:Claim("v2", 1))
check("ledger string/number ids same", not led:Claim("v1", "1"))
led:Reset()
check("ledger reset", led:Claim("v1", 1))
led:Forget("v1")
check("ledger forget", led:Claim("v1", 1))

-- item 7: suicide
local sp = { PointsPerElimination = 1, TeamKillPoints = 0, SuicidePoints = 0 }
local su = ScoreLogic.evaluate("7", "Red", "Red", sp, "7")
check("suicide not counted", not su.counted and su.points == 0 and su.team == nil)
check("suicide reason is Suicide not Friendly", su.reason == "Suicide")
local su2 = ScoreLogic.evaluate("7", "Red", "Red", { PointsPerElimination = 1, TeamKillPoints = 0, SuicidePoints = 5 }, "7")
check("SuicidePoints applied to nobody", not su2.counted and su2.points == 0 and su2.team == nil)
check("friendly kill still Friendly", ScoreLogic.evaluate("7", "Red", "Red", sp, "8").reason == "Friendly")
check("enemy kill with victimId", ScoreLogic.evaluate("7", "Red", "Blue", sp, "8").counted)

-- v1.2.1: killer==nil (environment/self death from combat) is a Suicide and scores nothing, without erroring
local en = ScoreLogic.evaluate(nil, nil, "Blue", sp, "8")
check("killer nil => Suicide, no score", not en.counted and en.points == 0 and en.team == nil and en.reason == "Suicide")
check("killer nil never Friendly/Enemy", ScoreLogic.evaluate(nil, nil, "Red", sp, nil).reason == "Suicide")
check("killer nil + no victim team => NoVictimTeam", ScoreLogic.evaluate(nil, nil, nil, sp, "8").reason == "NoVictimTeam")
check("killer w/o team (unassigned) => Environment, no score", not ScoreLogic.evaluate("9", nil, "Blue", sp, "8").counted)

-- item 8: spawn pass never reuses a marker
local pm = {
	{ Id = "a", Position = V(0, 0), Team = "Red" }, { Id = "b", Position = V(10, 0), Team = "Red" },
	{ Id = "c", Position = V(20, 0), Team = "Red" }, { Id = "x", Position = V(30, 0), Team = "Blue" },
}
local o8 = { MinEnemyDistance = 60, PreferredEnemyDistance = 120, RecentUsePenaltySeconds = 6, TopCandidates = 3, ExposedPenalty = 50 }
local taken, used = {}, {}
local firstRng = function() return 1 end
for _ = 1, 3 do
	local mk = SpawnSelector.select(pm, "Red", {}, {}, 0, o8, firstRng, nil, taken)
	taken[mk.Id] = true
	used[mk.Id] = (used[mk.Id] or 0) + 1
end
check("3 players, 3 markers => all distinct", used.a == 1 and used.b == 1 and used.c == 1)
local fourth = SpawnSelector.select(pm, "Red", {}, {}, 0, o8, firstRng, nil, taken)
check("markers exhausted => falls back (reuse allowed, not nil)", fourth ~= nil and fourth.Team == "Red")
local without = SpawnSelector.select(pm, "Red", {}, {}, 0, o8, function() return 1 end, nil, nil)
check("no exclusion list still works", without ~= nil)
check("excluded never returns other team marker", SpawnSelector.select(pm, "Blue", {}, {}, 0, o8, firstRng, nil, { x = true }).Id == "x")

-- ScoreboardLogic (v1.3.0 CR-4)
do
	local th = ScoreboardLogic.newThrottle(1)
	check("sb first request sends now", (th:request(10)) == "now")
	local d, delay = th:request(10.2)
	check("sb request inside window defers", d == "later" and math.abs((delay :: number) - 0.8) < 1e-9)
	check("sb further requests while pending", (th:request(10.4)) == "pending" and (th:request(10.6)) == "pending")
	check("sb flush sends one batched update", th:flush(11) == true)
	check("sb flush again sends nothing", th:flush(11.5) == false)
	check("sb after flush window restarts", select(1, th:request(11.2)) == "later")
	th:flush(12)
	check("sb request after full interval sends now", (th:request(13.5)) == "now")
	-- max rate: simulate 100 requests across 5.0s at 50ms spacing, executing scheduled flushes; sends must be <= 6
	local t2, sends, flushAt = ScoreboardLogic.newThrottle(1), 0, nil
	for i = 0, 100 do
		local now = i * 0.05
		if flushAt and now >= flushAt then
			if t2:flush(flushAt) then sends += 1 end
			flushAt = nil
		end
		local dec, dl = t2:request(now)
		if dec == "now" then sends += 1 elseif dec == "later" then flushAt = now + (dl :: number) end
	end
	check("sb <=1 send/sec under spam (got " .. sends .. ")", sends <= 6 and sends >= 5)
	local th3 = ScoreboardLogic.newThrottle(1)
	th3:force(5)
	check("sb force restarts window", select(1, th3:request(5.5)) == "later")

	local rows = ScoreboardLogic.buildRows(
		{ { userId = 3, team = "Blue" }, { userId = 1, team = "Red" }, { userId = 2, team = "Red" }, { userId = 4, team = "Spectator" }, { userId = 5 } },
		{ [1] = { kills = 2, deaths = 1 }, [2] = { kills = 2, deaths = 0 }, [3] = { kills = -4, deaths = 1.9 }, [9] = { kills = 99, deaths = 0 } }
	)
	check("sb rows exclude spectators/nil team/leavers", #rows == 3)
	check("sb rows sorted kills desc then deaths asc", rows[1].userId == 2 and rows[2].userId == 1 and rows[3].userId == 3)
	check("sb rows clamp negatives and floor", rows[3].kills == 0 and rows[3].deaths == 1)
	check("sb rows exact fields", rows[1].team == "Red" and rows[1].kills == 2 and rows[1].deaths == 0 and rows[1].name == nil)
	check("sb zero stats for idle player", ScoreboardLogic.buildRows({ { userId = 7, team = "Blue" } }, {})[1].kills == 0)
end

-- MatchIdGenerator (B4-01)
do
	local rnd = function(n) return 1 end
	local job = "3f2a9c1e-7b4d-4e8a-9c21-0a1b2c3d4e5f"
	local gA = MatchIdGenerator.new(job, 1000, rnd)
	local gB = MatchIdGenerator.new("aaaaaaaa-7b4d-4e8a-9c21-0a1b2c3d4e5f", 1000, rnd)
	check("matchId is string", type(gA.format(1)) == "string")
	check("matchId uses dashless JobId", gA.format(1) == "3f2a9c1e7b4d4e8a9c210a1b2c3d4e5f-1")
	check("same counter differs across servers", gA.format(1) ~= gB.format(1))
	check("counter differs within server", gA.format(1) ~= gA.format(2))
	check("stable per server", gA.format(3) == gA.format(3))
	local studioA = MatchIdGenerator.new("", 1700000000, function(n) return 5 end)
	local studioB = MatchIdGenerator.new("", 1700000000, function(n) return 6 end)
	local studioC = MatchIdGenerator.new(nil, 1700000500, function(n) return 5 end)
	check("studio prefix has boot stamp + suffix", string.match(studioA.Prefix, "^s%w+x%w%w%w%w$") ~= nil)
	check("studio restarts same second differ by random", studioA.format(1) ~= studioB.format(1))
	check("studio restarts at different time differ", studioA.format(1) ~= studioC.format(1))
	check("matches machine counter 0", string.sub(gA.format(0), -2) == "-0")
	local key = ("match:%s:%d"):format(gA.format(9999), 12345678901)
	check("reward key <=64 and valid chars", #key <= 64 and string.match(key, "^[%w_%-%.:]+$") ~= nil)
	local studioKey = ("match:%s:%d"):format(studioA.format(9999), 12345678901)
	check("studio reward key <=64", #studioKey <= 64 and string.match(studioKey, "^[%w_%-%.:]+$") ~= nil)
	check("long JobId truncated within limit", #MatchIdGenerator.new(string.rep("a", 80), 0, rnd).format(5) <= MatchIdGenerator.MAX_LEN)
end

-- HitboxPlan
do
	local hc = { HeadName = "Hitbox_Head", BodyName = "Hitbox_Body" }
	local p1 = HitboxPlan.decide({ Head = true, HumanoidRootPart = true, UpperTorso = true }, hc)
	check("hb: both created, UpperTorso anchor", p1.head and p1.body and p1.headAnchor == "Head" and p1.bodyAnchor == "UpperTorso")
	local p2 = HitboxPlan.decide({ Head = true, HumanoidRootPart = true }, hc)
	check("hb: R6-ish body anchors to root", p2.body and p2.bodyAnchor == "HumanoidRootPart")
	local p3 = HitboxPlan.decide({ Head = true, HumanoidRootPart = true, Hitbox_Head = true, Hitbox_Body = true }, hc)
	check("hb: authored parts skipped", not p3.head and not p3.body)
	local p4 = HitboxPlan.decide({ Head = true, HumanoidRootPart = true, Hitbox_Head = true }, hc)
	check("hb: only missing body created", not p4.head and p4.body)
	check("hb: no root -> nothing", not HitboxPlan.decide({ Head = true }, hc).body and HitboxPlan.decide({ Head = true }, hc).reason ~= nil)
	check("hb: no Head -> no head box", not HitboxPlan.decide({ HumanoidRootPart = true }, hc).head)
	check("hb: size valid", HitboxPlan.validSize(2.2, 2.2, 2.2))
	check("hb: size rejects 0/NaN/inf/neg", not HitboxPlan.validSize(0, 1, 1) and not HitboxPlan.validSize(0/0, 1, 1) and not HitboxPlan.validSize(1, math.huge, 1) and not HitboxPlan.validSize(1, 1, -1))
end

-- CosmeticSanitizePlan
do
	check("san: hitbox untouched", SanPlan.decide({ name = "Hitbox_Head", parentIsChar = true, inAccessoryOrTool = false, isHitbox = true }) == nil)
	local hrp = SanPlan.decide({ name = "HumanoidRootPart", parentIsChar = true, inAccessoryOrTool = false, isHitbox = false })
	check("san: HRP query/touch off, collide+massless untouched", hrp.canQuery == false and hrp.canTouch == false and hrp.canCollide == nil and hrp.massless == nil)
	local limb = SanPlan.decide({ name = "LeftFoot", parentIsChar = true, inAccessoryOrTool = false, isHitbox = false })
	check("san: R15 limb collide/massless untouched", limb.canQuery == false and limb.canCollide == nil and limb.massless == nil)
	local acc = SanPlan.decide({ name = "Handle", parentIsChar = false, inAccessoryOrTool = true, isHitbox = false })
	check("san: accessory off+massless", acc.canQuery == false and acc.canTouch == false and acc.canCollide == false and acc.massless == true)
	local extra = SanPlan.decide({ name = "Cape", parentIsChar = true, inAccessoryOrTool = false, isHitbox = false })
	check("san: extra direct-child part treated cosmetic", extra.canCollide == false and extra.massless == true)
	local fakeRig = SanPlan.decide({ name = "Head", parentIsChar = false, inAccessoryOrTool = false, isHitbox = false })
	check("san: nested Head-named part is not rig", fakeRig.canCollide == false and fakeRig.massless == true)
end

print(("tests: %d passed, %d failed"):format(pass, fail))
if fail > 0 then error("tests failed") end
