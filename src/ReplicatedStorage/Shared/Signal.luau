--!nonstrict
-- Minimal pure-Luau signal (no BindableEvent) so server services can be unit-tested.
export type Connection = { Disconnect: (self: Connection) -> () }
export type Signal<T...> = {
	Connect: (self: Signal<T...>, fn: (T...) -> ()) -> Connection,
	Fire: (self: Signal<T...>, T...) -> (),
	DisconnectAll: (self: Signal<T...>) -> (),
}

local Signal = {}
Signal.__index = Signal

function Signal.new<T...>(): Signal<T...>
	return setmetatable({ _handlers = {} }, Signal) :: any
end

function Signal:Connect(fn)
	local handlers = self._handlers
	local entry = { fn = fn, live = true }
	table.insert(handlers, entry)
	return {
		Disconnect = function()
			entry.live = false
			local i = table.find(handlers, entry)
			if i then
				table.remove(handlers, i)
			end
		end,
	}
end

function Signal:Fire(...)
	for _, entry in table.clone(self._handlers) do
		if entry.live then
			local ok, err = pcall(entry.fn, ...)
			if not ok then
				warn("[Signal] handler error: " .. tostring(err))
			end
		end
	end
end

function Signal:DisconnectAll()
	table.clear(self._handlers)
end

return Signal
