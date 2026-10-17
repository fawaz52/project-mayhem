--!nonstrict
--[[
	PlayerData.luau (Bot 4, server; OWNERSHIP: Server/Data/**) -- session-locked, versioned, retry-ordered profile store.

	ZERO Roblox requires: everything external is injected through `deps`, so tests run it under a
	plain Luau interpreter with a mock backend and a virtual-time scheduler.

	deps = {
	  backend   = { updateAsync = function(key, transform) -> newValue end },   -- like DataStore:UpdateAsync
	  schema    = ProfileSchema module,
	  starter   = { heroes=..., weapons=..., loadout=... },
	  scheduler = { wait = fn(seconds), spawn = fn(f, ...), now = fn() -> epoch seconds },
	  budget    = fn() -> number|nil   (remaining UpdateAsync budget; nil = unknown)   [optional]
	  jobId     = string, newSessionId = fn() -> string, log = fn(level, msg) [optional]
	  config    = overrides for DEFAULT_CONFIG
	}

	Transform callbacks passed to backend.updateAsync NEVER yield and are written to be re-run safely
	(Roblox may invoke them more than once); all outcome flags are reset at the top of every run.

	Record envelope in the DataStore key (envelope = CR-3, contract §8 shows only the profile):  { recordVersion=1, lock={sessionId,jobId,t}|nil, profile={...} }
]]

local PlayerData = {}
PlayerData.__index = PlayerData

PlayerData.DEFAULT_CONFIG = {
	lockTimeout = 180, -- s: a lock older than this (no heartbeat) may be taken over
	loadAttempts = 4, -- datastore errors tolerated before giving up
	lockWaitAttempts = 6, -- times we re-check a lock held elsewhere
	lockRetryDelay = 4, -- s between lock re-checks
	saveAttempts = 5,
	backoffBase = 1, -- s, doubles each failure
	backoffMax = 16,
	budgetPollInterval = 1,
	budgetMaxWait = 20, -- s we will wait for budget before attempting anyway (then errors are retried normally)
	autosaveInterval = 30,
	heartbeatInterval = 60, -- re-write unchanged profile at least this often to refresh the lock
	shutdownDeadline = 25, -- s (BindToClose allows 30 s total)
	loadRetryInterval = 30, -- s between re-loads of a Locked/Failed profile (B4-03)
	loadRetryWindow = 300, -- s total after which the player stays a read-only guest
}

local function copy(t)
	if type(t) ~= "table" then
		return t
	end
	local o = {}
	for k, v in pairs(t) do
		o[k] = copy(v)
	end
	return o
end

function PlayerData.new(deps)
	local cfg = copy(PlayerData.DEFAULT_CONFIG)
	for k, v in pairs(deps.config or {}) do
		cfg[k] = v
	end
	local self = setmetatable({
		_backend = deps.backend,
		_schema = deps.schema,
		_starter = deps.starter,
		_sched = deps.scheduler,
		_budget = deps.budget,
		_keyPrefix = (type(deps.keyPrefix) == "string" and deps.keyPrefix ~= "") and deps.keyPrefix or "Player_", -- [v1.3.0 CR-3] configurable
		_jobId = deps.jobId or "job",
		_newSessionId = deps.newSessionId,
		_log = deps.log or function() end,
		_cfg = cfg,
		_sessions = {}, -- userId -> session
		_queues = {}, -- key -> {nextTicket, serving}
		_closing = false,
		onLockLost = nil, -- optional callback(session): host should kick the player
		stats = { retries = 0, writes = 0, loadFailures = 0 },
	}, PlayerData)
	return self
end

function PlayerData:keyFor(userId)
	return self._keyPrefix .. tostring(userId) -- contract §8 (default "Player_<UserId>")
end

------------------------------------------------------------------------
-- request plumbing: per-key FIFO queue, budget wait, bounded retry with exponential backoff
------------------------------------------------------------------------
function PlayerData:_backoff(attempt)
	return math.min(self._cfg.backoffBase * 2 ^ (attempt - 1), self._cfg.backoffMax)
end

-- Sleep in short slices so a shutdown (abortOnClose) can cut a long backoff/budget wait short (B4-04).
function PlayerData:_sleep(sec, abortOnClose)
	local left = sec
	while left > 0 do
		if abortOnClose and self._closing then
			return
		end
		local step = math.min(0.25, left)
		self._sched.wait(step)
		left -= step
	end
end

function PlayerData:_waitBudget(abortOnClose)
	if not self._budget then
		return
	end
	local waited = 0
	while waited < self._cfg.budgetMaxWait do
		if abortOnClose and self._closing then
			return
		end
		local b = self._budget()
		if b == nil or b >= 1 then
			return
		end
		self:_sleep(self._cfg.budgetPollInterval, abortOnClose)
		waited += self._cfg.budgetPollInterval
	end
end

-- Runs `job` strictly after all earlier jobs for the same key finished (including their retries).
function PlayerData:_serial(key, job)
	local q = self._queues[key]
	if not q then
		q = { next = 1, serving = 1 }
		self._queues[key] = q
	end
	local ticket = q.next
	q.next += 1
	while q.serving ~= ticket do
		self._sched.wait(0.05)
	end
	local ok, a, b, c = pcall(job)
	q.serving += 1
	if q.serving == q.next then
		self._queues[key] = nil
	end
	if not ok then
		error(a, 0)
	end
	return a, b, c
end

-- fn() -> anything; errors are retried. Returns (true, result) | (false, lastError).
-- abortOnClose (saves only): once shutdown() has started, no budget wait, no backoff and no further attempt after a failure,
-- so the worst-case retry schedule (5 x 20 s budget + 1/2/4/8 s backoff ~ 115 s) can never outlive the 25 s shutdown deadline (B4-04).
function PlayerData:_retry(label, attempts, fn, abortOnClose)
	local lastErr
	for i = 1, attempts do
		self:_waitBudget(abortOnClose)
		local ok, res = pcall(fn)
		if ok then
			return true, res
		end
		lastErr = res
		self.stats.retries += 1
		self._log("warn", ("%s attempt %d/%d failed: %s"):format(label, i, attempts, tostring(res)))
		if abortOnClose and self._closing then
			break
		end
		if i < attempts then
			self:_sleep(self:_backoff(i), abortOnClose)
		end
	end
	return false, lastErr
end

------------------------------------------------------------------------
-- load
------------------------------------------------------------------------
-- Returns session. session.status: "Active" | "Locked" | "Failed" | "Incompatible"
-- Non-Active sessions hold GUEST defaults with persistable=false: they can be shown in UI but
-- NOTHING is ever written for them, so an existing stored profile can never be overwritten by defaults.
function PlayerData:load(userId)
	local existing = self._sessions[userId]
	if existing and (existing.status == "Active" or existing.status == "Loading") then
		return existing
	end
	-- A previous Failed/Locked/Incompatible guest session is simply replaced (this is the retry path).
	local key = self:keyFor(userId)
	local sessionId = self._newSessionId and self._newSessionId() or (self._jobId .. ":" .. tostring(userId) .. ":" .. tostring(self._sched.now()))
	local session = {
		userId = userId,
		key = key,
		sessionId = sessionId,
		status = "Loading",
		persistable = false,
		data = nil,
		dirty = false,
		mutSeq = 0,
		lastWriteAt = 0,
		leaving = false,
		failReason = nil,
	}
	self._sessions[userId] = session

	local schema, sched, cfg = self._schema, self._sched, self._cfg
	local outcome, loaded, migratedFrom

	local function transform(old)
		outcome, loaded, migratedFrom = nil, nil, nil
		local now = sched.now()
		local mine = { sessionId = sessionId, jobId = self._jobId, t = now }
		if old == nil then
			loaded = schema.defaults(now, self._starter)
			outcome = "New"
			return { recordVersion = schema.RECORD_VERSION, lock = mine, profile = loaded }
		end
		if type(old) ~= "table" or type(old.profile) ~= "table" then
			outcome = "Corrupt"
			return nil -- cancel: never overwrite something we cannot understand
		end
		if type(old.recordVersion) ~= "number" then
			outcome = "Corrupt" -- B4-10: envelope without a version is not ours; never overwrite
			return nil
		end
		if old.recordVersion > schema.RECORD_VERSION then
			outcome = "Incompatible:FutureRecordVersion:" .. tostring(old.recordVersion)
			return nil
		end
		local lock = old.lock
		if type(lock) == "table" and lock.sessionId ~= sessionId and type(lock.t) == "number" and (now - lock.t) < cfg.lockTimeout then
			outcome = "Locked"
			return nil
		end
		local ok, p, from = schema.migrate(schema.deepCopy(old.profile), self._starter, now)
		if not ok then
			outcome = "Incompatible:" .. tostring(p)
			return nil -- cancel: future/unknown versions are left untouched
		end
		loaded, migratedFrom = p, from
		outcome = "Loaded"
		return { recordVersion = schema.RECORD_VERSION, lock = mine, profile = p }
	end

	local lockChecks = 0
	while true do
		local ok, err = self:_serial(key, function()
			return self:_retry("load " .. key, cfg.loadAttempts, function()
				return self._backend.updateAsync(key, transform)
			end)
		end)
		if not ok then
			self.stats.loadFailures += 1
			session.status, session.failReason = "Failed", tostring(err)
			break
		end
		if outcome == "New" or outcome == "Loaded" then
			session.status, session.persistable, session.data = "Active", true, loaded
			session.lastWriteAt = sched.now()
			session.migratedFrom = migratedFrom ~= schema.CURRENT_VERSION and migratedFrom or nil
			break
		elseif outcome == "Locked" then
			lockChecks += 1
			if lockChecks >= cfg.lockWaitAttempts then
				session.status, session.failReason = "Locked", "ProfileLockedByAnotherSession"
				break
			end
			sched.wait(cfg.lockRetryDelay)
		else
			-- Corrupt / Incompatible
			session.status = (outcome == "Corrupt") and "Failed" or "Incompatible"
			session.failReason = outcome
			break
		end
	end

	if not session.persistable then
		session.data = schema.defaults(sched.now(), self._starter) -- guest copy, never written
	end
	if session.leaving then
		self:release(session)
	end
	return session
end

-- B4-03: load, then keep re-trying while the session is Locked or Failed (not Corrupt/Incompatible: those are permanent)
-- every cfg.loadRetryInterval s for up to cfg.loadRetryWindow s. Stops when the player left (session released/replaced) or on
-- shutdown. opts.onResult(session) is called after every retry (host pushes ProfileSync). Returns the final session.
function PlayerData:loadWithRetry(userId, opts)
	opts = opts or {}
	local cfg, sched = self._cfg, self._sched
	local session = self:load(userId)
	local waited = 0
	while (session.status == "Locked" or session.status == "Failed") and session.failReason ~= "Corrupt" and waited < cfg.loadRetryWindow and not self._closing do
		sched.wait(cfg.loadRetryInterval)
		waited += cfg.loadRetryInterval
		if self._closing or self._sessions[userId] ~= session or session.leaving then
			return session -- player left (release removed the guest session) or server closing
		end
		session = self:load(userId)
		if opts.onResult then
			opts.onResult(session)
		end
	end
	return session
end

function PlayerData:getSession(userId)
	return self._sessions[userId]
end

------------------------------------------------------------------------
-- mutation helpers
------------------------------------------------------------------------
-- fn(data) mutates in place (no yielding). Returns false if the session cannot persist.
function PlayerData:mutate(session, fn)
	if not session.persistable then
		return false, "NotPersistable"
	end
	fn(session.data)
	session.data.lastSaved = self._sched.now()
	session.mutSeq += 1
	session.dirty = true
	return true
end

local function pushBounded(bucket, id, value, maxN)
	bucket.ids[id] = value
	table.insert(bucket.order, id)
	while #bucket.order > maxN do
		local oldest = table.remove(bucket.order, 1)
		bucket.ids[oldest] = nil
	end
end

function PlayerData:_applyGrant(data, grant)
	local lim = self._schema.LIMITS
	if grant.credits then
		data.credits = math.min(lim.MaxCredits, data.credits + grant.credits)
	end
	for _, id in ipairs(grant.cosmetics or {}) do
		data.inventory.cosmetics[id] = true
	end
	if grant.stats then
		for k, v in pairs(grant.stats) do
			if type(data.stats[k]) == "number" and type(v) == "number" then
				data.stats[k] += v
			end
		end
	end
end

-- Idempotent reward. txId should be deterministic per source, e.g. "match:<matchId>:<userId>".
-- reward = { credits=int>=0, stats={eliminations=,deaths=,matches=,wins=}? }. Returns "Granted" | "Duplicate" | "Rejected" | "NotPersistable".
function PlayerData:grantReward(session, txId, reward)
	local schema = self._schema
	if not session.persistable then
		return "NotPersistable"
	end
	if not schema.validId(txId) or type(reward) ~= "table" then
		return "Rejected"
	end
	for _, f in ipairs({ "credits" }) do
		local v = reward[f]
		if v ~= nil and not (type(v) == "number" and v == math.floor(v) and v >= 0 and v <= schema.LIMITS.MaxCredits) then
			return "Rejected"
		end
	end
	local tx = session.data.transactions
	if tx.ids[txId] then
		return "Duplicate"
	end
	self:mutate(session, function(data)
		self:_applyGrant(data, { credits = reward.credits, stats = reward.stats })
		pushBounded(data.transactions, txId, self._sched.now(), schema.LIMITS.MaxTransactionIds)
	end)
	return "Granted"
end

------------------------------------------------------------------------
-- save / release
------------------------------------------------------------------------
-- Writes the latest snapshot (taken at execution time). release=true also clears the lock.
-- Returns (true) | (false, reason). Failure leaves dirty=true so it is retried later.
function PlayerData:save(session, release)
	if not session.persistable then
		return false, "NotPersistable"
	end
	local schema, sched, cfg = self._schema, self._sched, self._cfg
	local key = session.key
	local outcome, snapSeq
	local function transform(old)
		outcome = nil
		if type(old) ~= "table" or type(old.lock) ~= "table" or old.lock.sessionId ~= session.sessionId then
			outcome = "LockLost"
			return nil
		end
		snapSeq = session.mutSeq
		local snap = schema.deepCopy(session.data)
		snap.lastSaved = sched.now()
		outcome = "Saved"
		return {
			recordVersion = schema.RECORD_VERSION,
			lock = (not release) and { sessionId = session.sessionId, jobId = self._jobId, t = sched.now() } or nil,
			profile = snap,
		}
	end
	local ok, err = self:_serial(key, function()
		if not session.persistable then
			return false, "NotPersistable"
		end
		return self:_retry("save " .. key, cfg.saveAttempts, function()
			return self._backend.updateAsync(key, transform)
		end, true)
	end)
	if ok == false and err == "NotPersistable" then
		return false, err
	end
	if not ok then
		return false, "WriteFailed:" .. tostring(err)
	end
	if outcome == "LockLost" then
		session.persistable, session.status, session.failReason = false, "LockLost", "LockLost"
		self._log("error", "lock lost for " .. key)
		if self.onLockLost then
			self.onLockLost(session)
		end
		return false, "LockLost"
	end
	self.stats.writes += 1
	session.lastWriteAt = sched.now()
	if session.mutSeq == snapSeq then
		session.dirty = false
	end
	return true
end

function PlayerData:release(session)
	if session.status == "Loading" then
		session.leaving = true -- load() will release when it finishes
		return
	end
	local okSave = true
	if session.persistable then
		okSave = self:save(session, true)
	end
	-- Drop from the live table even if the final save failed; the lock will time out and the
	-- last successful (autosave) snapshot remains the stored profile. Never overwritten by defaults.
	if self._sessions[session.userId] == session then
		self._sessions[session.userId] = nil
	end
	session.status, session.persistable = "Released", false
	return okSave
end

------------------------------------------------------------------------
-- autosave + shutdown
------------------------------------------------------------------------
function PlayerData:startAutosave()
	if self._autosaving then
		return
	end
	self._autosaving = true
	self._sched.spawn(function()
		while not self._closing do
			self._sched.wait(self._cfg.autosaveInterval)
			if self._closing then
				break
			end
			local now = self._sched.now()
			for _, s in pairs(self._sessions) do
				if s.persistable and (s.dirty or (now - s.lastWriteAt) >= self._cfg.heartbeatInterval) then
					self._sched.spawn(function()
						self:save(s, false)
					end)
				end
			end
		end
	end)
end

-- BindToClose body: release every session in parallel, bounded by deadline. Returns (releasedCount, pendingCount).
function PlayerData:shutdown()
	self._closing = true
	local pending = 0
	local total = 0
	for _, s in pairs(self._sessions) do
		total += 1
		pending += 1
		self._sched.spawn(function()
			self:release(s)
			pending -= 1
		end)
	end
	local waited = 0
	while pending > 0 and waited < self._cfg.shutdownDeadline do
		self._sched.wait(0.25)
		waited += 0.25
	end
	return total - pending, pending
end

-- CR-3: configurable store name (tests use a separate store). attr override > config > default; Studio default gets a _STUDIO suffix.
function PlayerData.resolveStoreName(attr, configName, isStudio, default)
	local function ok(n)
		return type(n) == "string" and #n > 0 and #n <= 50
	end
	local name = default
	if ok(attr) then
		name = attr
	elseif ok(configName) then
		name = configName
	end
	-- B4-07: Studio must never touch the production store, whether it is the default or set explicitly: force the suffix.
	if isStudio and name == default then
		name = default .. "_STUDIO"
	end
	return name
end

return PlayerData
