--!nonstrict
-- Test helpers: virtual-time cooperative scheduler + fault-injecting in-memory DataStore mock.
local H = {}

local function deepCopy(v)
	if type(v) ~= "table" then
		return v
	end
	local o = {}
	for k, x in pairs(v) do
		o[k] = deepCopy(x)
	end
	return o
end
H.deepCopy = deepCopy

function H.deepEqual(a, b)
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b
	end
	for k, v in pairs(a) do
		if not H.deepEqual(v, b[k]) then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end

-- Virtual-time scheduler. Everything (wait/spawn) must run inside Sched.run's coroutines.
function H.newScheduler(startEpoch)
	local S = { t = 0, epoch = startEpoch or 1000000, _tasks = {}, _seq = 0, _current = nil }
	function S.now()
		return S.epoch + math.floor(S.t)
	end
	local function schedule(task, wake)
		S._seq += 1
		task.wake, task.seq = wake, S._seq
	end
	function S.spawn(f, ...)
		local args = table.pack(...)
		local task = { co = coroutine.create(function()
			f(table.unpack(args, 1, args.n))
		end) }
		schedule(task, S.t)
		table.insert(S._tasks, task)
		return task
	end
	function S.wait(sec)
		local task = S._current
		assert(task, "wait() outside scheduler")
		schedule(task, S.t + (sec or 0))
		coroutine.yield()
		return sec
	end
	function S.run(main)
		local mainTask = S.spawn(main)
		while not mainTask.done do
			local best, bi
			for i, tk in ipairs(S._tasks) do
				if not best or tk.wake < best.wake or (tk.wake == best.wake and tk.seq < best.seq) then
					best, bi = tk, i
				end
			end
			if not best then
				break
			end
			S.t = math.max(S.t, best.wake)
			S._current = best
			local ok, err = coroutine.resume(best.co)
			S._current = nil
			if not ok then
				error("task error: " .. tostring(err), 0)
			end
			if coroutine.status(best.co) == "dead" then
				best.done = true
				table.remove(S._tasks, bi)
			end
		end
		return S
	end
	return S
end

-- Mock DataStore with the UpdateAsync semantics we rely on: transform gets a COPY of the old value,
-- returning nil cancels the write, errors propagate to the caller.
function H.newBackend(sched)
	local B = { store = {}, calls = {}, writes = 0, _failures = 0, _failAll = false, _failKeys = {} }
	function B.failNext(n)
		B._failures = n
	end
	function B.setFailAll(v)
		B._failAll = v
	end
	function B.updateAsync(key, transform)
		local entry = { key = key, t = sched.t, ok = false }
		table.insert(B.calls, entry)
		if B._failAll or B._failKeys[key] or B._failures > 0 then
			if B._failures > 0 then
				B._failures -= 1
			end
			error("MOCK DataStore error 502 (injected)", 0)
		end
		local old = deepCopy(B.store[key])
		local new = transform(old)
		entry.ok = true
		if new == nil then
			entry.cancelled = true
			return old
		end
		B.store[key] = deepCopy(new)
		B.writes += 1
		return deepCopy(new)
	end
	return B
end

function H.newService(PlayerData, Schema, sched, backend, extra)
	extra = extra or {}
	local deps = {
		backend = backend,
		schema = Schema,
		starter = extra.starter or { heroes = { "h1" }, weapons = { "w_primary", "w_melee" }, loadout = { hero = "h1", primary = "w_primary", melee = "w_melee" } },
		scheduler = sched,
		budget = extra.budget,
		jobId = extra.jobId or "jobA",
		config = extra.config,
		keyPrefix = extra.keyPrefix,
	}
	local n = 0
	deps.newSessionId = function()
		n += 1
		return (extra.jobId or "jobA") .. "-s" .. n
	end
	return PlayerData.new(deps)
end

return H
