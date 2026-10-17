--!nonstrict
local H = require("./helpers")
local Schema = require("../../src/ReplicatedStorage/Shared/Data/Schema")
local PlayerData = require("../../src/ServerScriptService/Server/Data/PlayerData")
local Receipts = require("../../src/ServerScriptService/Server/Data/ReceiptProcessor")

local tests = {}
local function test(name, fn)
	table.insert(tests, { name = name, fn = fn })
end
local function truthy(v, msg) if not v then error(msg or "expected truthy", 2) end end
local function eq(a, b, msg)
	if a ~= b then
		error(("%s: expected %s, got %s"):format(msg or "eq", tostring(b), tostring(a)), 2)
	end
end
local function truthy(v, msg)
	if not v then
		error(msg or "expected truthy", 2)
	end
end
-- runs body(sched, backend, svc) inside the virtual scheduler
local function sim(body, extra, schema)
	local sched = H.newScheduler()
	local backend = H.newBackend(sched)
	local svc = H.newService(PlayerData, schema or Schema, sched, backend, extra)
	sched.run(function()
		body(sched, backend, svc)
	end)
end

local KEY = "Player_1"

local function v2schema()
	return Schema.derive(2, {
		[1] = function(p)
			p.stats.assists = 0
			p.settings.master = p.settings.volume or p.settings.master
			p.settings.volume = nil
			return p
		end,
	}, function(now, st)
		local d = Schema.defaults(now, st)
		d.schemaVersion = 2
		d.stats.assists = 0
		return d
	end)
end

test("new profile: contract §8 defaults, stored under Player_<id> with our lock", function()
	sim(function(sched, backend, svc)
		local s = svc:load(1)
		eq(s.status, "Active")
		truthy(s.persistable)
		eq(s.data.schemaVersion, 1)
		eq(s.data.credits, 0)
		eq(s.data.loadout.hero, "h1")
		eq(s.data.tutorialDone, false)
		local rec = backend.store[KEY]
		truthy(rec and rec.lock and rec.lock.sessionId == s.sessionId, "lock stored")
		eq(rec.profile.settings.master, 1)
	end)
end)

test("migration v1 -> v2 (fixture schema) preserves data, renames field, fills new defaults, persists", function()
	local S2 = v2schema()
	sim(function(sched, backend, svc)
		local old = Schema.defaults(5, nil)
		old.credits = 777
		old.settings.volume = 0.25
		old.settings.master = nil
		old.inventory.cosmetics.cos_x = true
		backend.store[KEY] = { recordVersion = 1, profile = old }
		local s = svc:load(1)
		eq(s.status, "Active")
		eq(s.migratedFrom, 1)
		eq(s.data.schemaVersion, 2)
		eq(s.data.credits, 777, "credits kept")
		eq(s.data.settings.master, 0.25, "renamed")
		eq(s.data.settings.volume, nil, "old field gone")
		eq(s.data.stats.assists, 0, "new default")
		truthy(s.data.inventory.cosmetics.cos_x, "inventory kept")
		eq(backend.store[KEY].profile.schemaVersion, 2, "persisted at new version")
	end, { starter = nil }, S2)
end)

test("future schemaVersion is refused: guest read-only, stored record untouched, zero writes", function()
	sim(function(sched, backend, svc)
		backend.store[KEY] = { recordVersion = 1, profile = { schemaVersion = 99, credits = 5, futureField = true } }
		local before = H.deepCopy(backend.store[KEY])
		local s = svc:load(1)
		eq(s.status, "Incompatible")
		eq(s.persistable, false)
		eq(svc:mutate(s, function() end), false)
		local ok = svc:save(s, false)
		eq(ok, false)
		svc:release(s)
		truthy(H.deepEqual(backend.store[KEY], before), "store unchanged")
		eq(backend.writes, 0)
	end)
end)

test("unversioned/corrupt record is not overwritten", function()
	sim(function(sched, backend, svc)
		backend.store[KEY] = { recordVersion = 1, profile = { credits = 5 } }
		local before = H.deepCopy(backend.store[KEY])
		local s = svc:load(1)
		eq(s.persistable, false)
		svc:release(s)
		truthy(H.deepEqual(backend.store[KEY], before))
		backend.store["Player_2"] = "garbage"
		local s2 = svc:load(2)
		eq(s2.persistable, false)
		eq(backend.store["Player_2"], "garbage")
	end)
end)

test("load failure NEVER overwrites existing profile with defaults; later load recovers real data", function()
	sim(function(sched, backend, svc)
		local existing = Schema.defaults(5, nil)
		existing.credits = 500
		backend.store[KEY] = { recordVersion = 1, profile = existing }
		local before = H.deepCopy(backend.store[KEY])
		backend.setFailAll(true)
		local s = svc:load(1)
		eq(s.status, "Failed")
		eq(s.persistable, false)
		eq(s.data.credits, 0, "guest defaults in memory only")
		eq(svc:grantReward(s, "tx1", { credits = 10 }), "NotPersistable")
		eq(svc:save(s, false), false)
		svc:release(s)
		eq(backend.writes, 0, "no writes at all")
		truthy(H.deepEqual(backend.store[KEY], before), "store identical")
		eq(#backend.calls, 4, "exactly loadAttempts attempts")
		backend.setFailAll(false)
		local s2 = svc:load(1)
		eq(s2.status, "Active")
		eq(s2.data.credits, 500, "real data comes back")
	end)
end)

test("transient errors are retried with exponential backoff (1s, 2s)", function()
	sim(function(sched, backend, svc)
		backend.failNext(2)
		local s = svc:load(1)
		eq(s.status, "Active")
		eq(#backend.calls, 3)
		eq(backend.calls[1].t, 0)
		eq(backend.calls[2].t, 1)
		eq(backend.calls[3].t, 3)
		eq(svc.stats.retries, 2)
	end)
end)

test("duplicate reward (same txId) grants once, also across save/release/reload", function()
	sim(function(sched, backend, svc)
		local s = svc:load(1)
		eq(svc:grantReward(s, "match:m1:1", { credits = 100, stats = { matches = 1, wins = 1 } }), "Granted")
		eq(svc:grantReward(s, "match:m1:1", { credits = 100 }), "Duplicate")
		eq(s.data.credits, 100)
		eq(s.data.stats.matches, 1)
		eq(svc:release(s), true)
		local s2 = svc:load(1)
		eq(s2.data.credits, 100)
		eq(svc:grantReward(s2, "match:m1:1", { credits = 100 }), "Duplicate")
		eq(svc:grantReward(s2, "match:m2:1", { credits = 5 }), "Granted")
		eq(s2.data.credits, 105)
	end)
end)

test("invalid rewards rejected (negative, fractional, huge, bad id, non-table)", function()
	sim(function(sched, backend, svc)
		local s = svc:load(1)
		eq(svc:grantReward(s, "a", { credits = -1 }), "Rejected")
		eq(svc:grantReward(s, "a", { credits = 1.5 }), "Rejected")
		eq(svc:grantReward(s, "a", { credits = 1e12 }), "Rejected")
		eq(svc:grantReward(s, "bad id!", { credits = 1 }), "Rejected")
		eq(svc:grantReward(s, "a", 5), "Rejected")
		eq(s.data.credits, 0)
	end)
end)

test("transaction dedup window is bounded (oldest evicted)", function()
	sim(function(sched, backend, svc)
		local s = svc:load(1)
		local n = Schema.LIMITS.MaxTransactionIds
		for i = 1, n + 5 do
			svc:grantReward(s, "t" .. i, { credits = 1 })
		end
		eq(#s.data.transactions.order, n)
		eq(s.data.transactions.ids["t1"], nil)
		truthy(s.data.transactions.ids["t" .. (n + 5)])
	end)
end)

local PRODUCTS = { [111] = { id = "prod_a", grant = { cosmetics = { "cos_a" } } }, [222] = { id = "bad", grant = { credits = 999 } } }
local function mkReceipts(svc, enabled)
	return Receipts.new({ playerData = svc, schema = Schema, products = PRODUCTS, enabled = enabled })
end

test("receipt: grants + persists BEFORE PurchaseGranted; duplicate PurchaseId does not re-grant or re-write", function()
	sim(function(sched, backend, svc)
		local s = svc:load(1)
		local r = mkReceipts(svc, true)
		local rec = { PurchaseId = "P-1", PlayerId = 1, ProductId = 111 }
		eq(r:process(rec), "PurchaseGranted")
		truthy(backend.store[KEY].profile.inventory.cosmetics.cos_a, "durably stored when Granted returned")
		truthy(backend.store[KEY].profile.receipts.ids["P-1"], "purchase id durable")
		local writes = backend.writes
		eq(r:process(rec), "PurchaseGranted")
		eq(backend.writes, writes, "no second write")
		eq(#s.data.receipts.order, 1)
		-- survives restart
		svc:release(s)
		local s2 = svc:load(1)
		local w2 = backend.writes
		eq(r:process(rec), "PurchaseGranted")
		eq(#s2.data.receipts.order, 1)
		eq(backend.writes, w2)
	end)
end)

test("receipt: save failure -> NotProcessedYet; redelivery after recovery -> Granted exactly once", function()
	sim(function(sched, backend, svc)
		local s = svc:load(1)
		local r = mkReceipts(svc, true)
		local rec = { PurchaseId = "P-2", PlayerId = 1, ProductId = 111 }
		backend.setFailAll(true)
		eq(r:process(rec), "NotProcessedYet")
		truthy(s.dirty)
		eq(backend.store[KEY].profile.inventory.cosmetics.cos_a, nil, "nothing durable yet")
		backend.setFailAll(false)
		eq(r:process(rec), "PurchaseGranted")
		truthy(backend.store[KEY].profile.inventory.cosmetics.cos_a)
		eq(#s.data.receipts.order, 1, "recorded once")
	end)
end)

test("receipt: disabled / unknown / non-cosmetic / absent player / unloaded profile -> NotProcessedYet, no mutation", function()
	sim(function(sched, backend, svc)
		local s = svc:load(1)
		eq(mkReceipts(svc, false):process({ PurchaseId = "x", PlayerId = 1, ProductId = 111 }), "NotProcessedYet")
		local r = mkReceipts(svc, true)
		eq(r:process({ PurchaseId = "x", PlayerId = 1, ProductId = 999 }), "NotProcessedYet")
		eq(r:process({ PurchaseId = "x", PlayerId = 1, ProductId = 222 }), "NotProcessedYet") -- credits grant refused: paid content must be cosmetic
		eq(r:process({ PurchaseId = "x", PlayerId = 77, ProductId = 111 }), "NotProcessedYet")
		eq(r:process({ PlayerId = 1, ProductId = 111 }), "NotProcessedYet")
		eq(s.data.credits, 0)
		eq(#s.data.receipts.order, 0)
		-- guest (failed load)
		backend.setFailAll(true)
		local g = svc:load(5)
		backend.setFailAll(false)
		eq(g.persistable, false)
		eq(r:process({ PurchaseId = "y", PlayerId = 5, ProductId = 111 }), "NotProcessedYet")
	end)
end)

test("retry ordering: a queued save never starts until the earlier save finishes its retries", function()
	sim(function(sched, backend, svc)
		local s = svc:load(1)
		local base = #backend.calls
		svc:mutate(s, function(d) d.credits = 1 end)
		backend.failNext(2)
		local done = {}
		sched.spawn(function() done.a = svc:save(s, false) end)
		sched.wait(0) -- let A start
		svc:mutate(s, function(d) d.credits = 2 end)
		sched.spawn(function() done.b = svc:save(s, false) end)
		sched.wait(30)
		eq(done.a, true)
		eq(done.b, true)
		local c = {}
		for i = base + 1, #backend.calls do table.insert(c, backend.calls[i]) end
		eq(#c, 4)
		eq(c[1].t, 0); eq(c[2].t, 1); eq(c[3].t, 3)
		eq(c[3].ok, true)
		truthy(c[4].t >= 3 and c[4].t < 3.2, "B starts only after A succeeded")
		eq(backend.store[KEY].profile.credits, 2, "latest state wins, no stale overwrite")
	end)
end)

test("budget-aware: save waits while request budget is exhausted", function()
	local budget = 0
	sim(function(sched, backend, svc)
		local s = svc:load(1) -- budget 0 -> waits budgetMaxWait then attempts anyway
		eq(s.status, "Active")
		local before = sched.t
		budget = 0
		svc:mutate(s, function(d) d.credits = 3 end)
		sched.spawn(function()
			sched.wait(3)
			budget = 5
		end)
		local t0 = sched.t
		eq(svc:save(s, false), true)
		truthy(backend.calls[#backend.calls].t >= t0 + 3, "waited for budget")
	end, { budget = function() return budget end })
end)

test("session lock: second server cannot load a held profile and never writes", function()
	local sched = H.newScheduler()
	local backend = H.newBackend(sched)
	local A = H.newService(PlayerData, Schema, sched, backend, { jobId = "A" })
	local B = H.newService(PlayerData, Schema, sched, backend, { jobId = "B" })
	sched.run(function()
		local a = A:load(1)
		A:grantReward(a, "t", { credits = 42 })
		A:save(a, false)
		local writes = backend.writes
		local t0 = sched.t
		local b = B:load(1)
		eq(b.status, "Locked")
		eq(b.persistable, false)
		eq(backend.writes, writes, "no write by blocked server")
		truthy(sched.t - t0 >= 4 * 5, "waited lockWaitAttempts")
		A:release(a)
		local b2 = B:load(1)
		eq(b2.status, "Active")
		eq(b2.data.credits, 42)
	end)
end)

test("stale lock takeover; old owner's later save detects LockLost and does not clobber", function()
	local sched = H.newScheduler()
	local backend = H.newBackend(sched)
	local A = H.newService(PlayerData, Schema, sched, backend, { jobId = "A" })
	local B = H.newService(PlayerData, Schema, sched, backend, { jobId = "B" })
	sched.run(function()
		local lostCalled = false
		A.onLockLost = function() lostCalled = true end
		local a = A:load(1)
		sched.wait(1000) -- A hangs, no heartbeat; lock stale (>180s)
		local b = B:load(1)
		eq(b.status, "Active")
		B:grantReward(b, "tb", { credits = 7 })
		B:save(b, false)
		A:mutate(a, function(d) d.credits = 999999 end)
		local ok, why = A:save(a, false)
		eq(ok, false)
		eq(why, "LockLost")
		truthy(lostCalled)
		eq(a.persistable, false)
		eq(backend.store[KEY].profile.credits, 7)
	end)
end)

test("shutdown: all dirty profiles saved + locks released; hung backend respects deadline", function()
	sim(function(sched, backend, svc)
		for id = 1, 3 do
			local s = svc:load(id)
			svc:grantReward(s, "t", { credits = id * 10 })
		end
		local released, pending = svc:shutdown()
		eq(released, 3); eq(pending, 0)
		for id = 1, 3 do
			local rec = backend.store["Player_" .. id]
			eq(rec.profile.credits, id * 10)
			eq(rec.lock, nil, "lock released")
		end
	end)
	sim(function(sched, backend, svc)
		local s = svc:load(1)
		svc:grantReward(s, "t", { credits = 1 })
		backend.setFailAll(true)
		local t0 = sched.t
		local released, pending = svc:shutdown()
		-- B4-04: during shutdown a failing save makes ONE attempt (no backoff) so shutdown finishes immediately, not at the deadline
		eq(pending, 0)
		truthy(sched.t - t0 <= 1, "single attempt, no backoff at shutdown")
		eq(backend.store["Player_1"].profile.credits, 0, "unsaved reward is lost but stored profile not corrupted")
	end, { config = { saveAttempts = 100 } })
end)

test("configurable key prefix isolates test store keys (v1.3.0 CR-3)", function()
	local sched = H.newScheduler()
	local backend = H.newBackend(sched)
	local svc = H.newService(PlayerData, Schema, sched, backend, { keyPrefix = "T_" })
	eq(svc:keyFor(42), "T_42")
	local def = H.newService(PlayerData, Schema, sched, backend)
	eq(def:keyFor(42), "Player_42")
end)

test("store name: attribute > config > default; Studio default is a separate _STUDIO store; bad names ignored", function()
	local d = "PlayerData_v1"
	eq(PlayerData.resolveStoreName(nil, nil, false, d), "PlayerData_v1")
	eq(PlayerData.resolveStoreName(nil, nil, true, d), "PlayerData_v1_STUDIO")
	eq(PlayerData.resolveStoreName(nil, "Cfg", false, d), "Cfg")
	eq(PlayerData.resolveStoreName("Test_A", "Cfg", true, d), "Test_A")
	eq(PlayerData.resolveStoreName("", 5, false, d), "PlayerData_v1")
	eq(PlayerData.resolveStoreName(string.rep("x", 60), nil, false, d), "PlayerData_v1")
end)

test("rewards: only TargetScore/TimeUp pay; Aborted, BothTeamsEmpty, EmptyTeam, unknown reasons pay nothing", function()
	local Progression = require("../../src/ReplicatedStorage/Shared/Data/Progression")
	eq(Progression.paysCredits("TargetScore"), true)
	eq(Progression.paysCredits("TimeUp"), true)
	for _, r in ipairs({ "Aborted", "BothTeamsEmpty", "EmptyTeam", "Weird" }) do eq(Progression.paysCredits(r), false, r) end
	eq(Progression.paysCredits(nil), false)
end)

test("B4-04: in-flight save retry (budget exhausted, long backoff) is cut short by shutdown; total <= 25 s", function()
	sim(function(sched, backend, svc)
		local s = svc:load(1)
		svc:grantReward(s, "t", { credits = 5 })
		backend.setFailAll(true)
		sched.spawn(function() svc:save(s, false) end) -- autosave stuck in retries
		sched.wait(2)
		local t0 = sched.t
		local released, pending = svc:shutdown()
		eq(pending, 0)
		truthy(sched.t - t0 <= 25, "shutdown within deadline, took " .. (sched.t - t0))
		sched.wait(5)
		local lastCall = backend.calls[#backend.calls]
		truthy(sched.t - lastCall.t <= 40, "no endless retry loop")
	end, { budget = function() return 0 end, config = { saveAttempts = 5 } })
end)

test("B4-04: without shutdown the full retry schedule is bounded and ordered (1,2,4,8 s)", function()
	sim(function(sched, backend, svc)
		local s = svc:load(1)
		svc:grantReward(s, "t", { credits = 5 })
		backend.setFailAll(true)
		local t0 = sched.t
		local ok = svc:save(s, false)
		eq(ok, false)
		truthy(sched.t - t0 <= 15.5, "backoff total 1+2+4+8")
		eq(s.dirty, true, "stays dirty for the next autosave")
	end)
end)

test("B4-03: Locked profile is retried and becomes writable once the other lock is released", function()
	sim(function(sched, backend, svc)
		backend.store[KEY] = { recordVersion = 1, lock = { sessionId = "other", jobId = "B", t = sched.now() }, profile = Schema.defaults(0, {}) }
		backend.store[KEY].profile.credits = 42
		sched.spawn(function()
			sched.wait(50)
			backend.store[KEY].lock = nil -- other server released (quick rejoin case)
		end)
		local results = {}
		local s = svc:loadWithRetry(1, { onResult = function(x) table.insert(results, x.status) end })
		eq(s.status, "Active"); eq(s.persistable, true); eq(s.data.credits, 42)
		truthy(#results >= 1, "onResult pushed")
	end)
end)

test("B4-03: DataStore blip: Failed load is retried and never writes defaults over the stored profile", function()
	sim(function(sched, backend, svc)
		local old = Schema.defaults(0, {})
		old.credits = 77
		backend.store[KEY] = { recordVersion = 1, profile = old }
		backend.setFailAll(true)
		sched.spawn(function() sched.wait(40) backend.setFailAll(false) end)
		local s = svc:loadWithRetry(1)
		eq(s.status, "Active"); eq(s.data.credits, 77)
		eq(backend.store[KEY].profile.credits, 77)
	end)
end)

test("B4-03: retry window is bounded; permanent outcomes (Corrupt, Incompatible) are not retried; leaving stops the retry", function()
	sim(function(sched, backend, svc)
		backend.setFailAll(true)
		local t0 = sched.t
		local s = svc:loadWithRetry(1, {})
		eq(s.persistable, false)
		truthy(sched.t - t0 < 300 + 200, "window bounded")
	end)
	sim(function(sched, backend, svc)
		backend.store[KEY] = { recordVersion = 1, profile = "garbage" }
		local before = #backend.calls
		local s = svc:loadWithRetry(1, {})
		eq(s.status, "Failed"); eq(#backend.calls - before, 1, "no retry for Corrupt")
	end)
	sim(function(sched, backend, svc)
		backend.store[KEY] = { recordVersion = 1, profile = { schemaVersion = 99 } }
		local s = svc:loadWithRetry(1, {})
		eq(s.status, "Incompatible")
		eq(backend.store[KEY].profile.schemaVersion, 99, "untouched")
	end)
	sim(function(sched, backend, svc)
		backend.setFailAll(true)
		sched.spawn(function() sched.wait(45) svc:release(svc:getSession(1)) end)
		local s = svc:loadWithRetry(1, {})
		eq(svc:getSession(1), nil, "released guest session not resurrected")
	end)
end)

test("B4-10: recordVersion: future envelope refused untouched; missing version treated as corrupt (read-only guest)", function()
	sim(function(sched, backend, svc)
		backend.store[KEY] = { recordVersion = 2, profile = Schema.defaults(0, {}) }
		local s = svc:load(1)
		eq(s.status, "Incompatible"); eq(s.persistable, false)
		eq(backend.store[KEY].recordVersion, 2)
	end)
	sim(function(sched, backend, svc)
		backend.store[KEY] = { profile = Schema.defaults(0, {}) }
		local s = svc:load(1)
		eq(s.status, "Failed"); eq(s.persistable, false)
		eq(backend.store[KEY].recordVersion, nil)
	end)
end)

test("B4-07: Studio never uses the production store, even when named explicitly", function()
	local d = "PlayerData_v1"
	eq(PlayerData.resolveStoreName("PlayerData_v1", nil, true, d), "PlayerData_v1_STUDIO")
	eq(PlayerData.resolveStoreName(nil, "PlayerData_v1", true, d), "PlayerData_v1_STUDIO")
	eq(PlayerData.resolveStoreName(nil, "PlayerData_v1", false, d), "PlayerData_v1", "live server may use it")
	eq(PlayerData.resolveStoreName("Test_X", nil, true, d), "Test_X", "separate test store allowed in Studio")
end)

test("B4-01 (Bot 4 side): matchId is an opaque non-empty string; reward key stable and idempotent", function()
	local P = require("../../src/ReplicatedStorage/Shared/Data/Progression")
	eq(P.rewardTxId("abc-3", 55), "match:abc-3:55")
	eq(P.rewardTxId(3, 55), "match:3:55", "legacy number tolerated")
	eq(P.rewardTxId("", 55), nil); eq(P.rewardTxId(nil, 55), nil)
	local long = "0123456789abcdef-0123456789abcdef-0123456789abcdef-77"
	local a, b = P.rewardTxId(long, 1234567890123), P.rewardTxId(long, 1234567890123)
	eq(a, b, "deterministic"); truthy(#a <= 64 and Schema.validId(a), "valid id")
	truthy(P.rewardTxId(long .. "x", 1234567890123) ~= a, "different match => different key")
	eq(Schema.validId(P.rewardTxId("has space!", 5)), true)
	-- same match twice and across a retry => one payout; new match id => new payout (counter restart on another server cannot collide)
	sim(function(sched, backend, svc)
		local s = svc:load(1)
		eq(svc:grantReward(s, P.rewardTxId("jobA-1", 1), { credits = 10 }), "Granted")
		eq(svc:grantReward(s, P.rewardTxId("jobA-1", 1), { credits = 10 }), "Duplicate")
		eq(svc:grantReward(s, P.rewardTxId("jobB-1", 1), { credits = 10 }), "Granted", "same counter, other server")
		eq(s.data.credits, 20)
	end)
end)

test("B4-05: settleMatch pays every present team member once; zero-kill/zero-death players get the loss bonus; others nothing", function()
	local P = require("../../src/ReplicatedStorage/Shared/Data/Progression")
	local rw = { CreditsPerElimination = 10, CreditsWinBonus = 50, CreditsLossBonus = 20, CreditsMatchCap = 400 }
	local roster = { { userId = 3, team = "Blue" }, { userId = 1, team = "Red" }, { userId = 2, team = "Red" }, { userId = 9, team = nil } }
	local stats = { { userId = 1, kills = 4, deaths = 1 }, { userId = 77, kills = 5, deaths = 0 } } -- 77 left: no roster entry
	local out = P.settleMatch(roster, stats, "Red", rw)
	eq(#out, 3, "spectator (no team) and leaver not paid")
	eq(out[1].userId, 1); eq(out[1].reward.credits, 90); eq(out[1].reward.stats.wins, 1)
	eq(out[2].userId, 2); eq(out[2].reward.credits, 50, "present, no row: win bonus, 0 kills"); eq(out[2].reward.stats.matches, 1); eq(out[2].reward.stats.deaths, 0)
	eq(out[3].userId, 3); eq(out[3].reward.credits, 20, "loss bonus for idle loser"); eq(out[3].reward.stats.wins, 0)
	local d = P.settleMatch(roster, stats, "Draw", rw)
	for _, r in ipairs(d) do eq(r.won, false) end
end)

return tests
