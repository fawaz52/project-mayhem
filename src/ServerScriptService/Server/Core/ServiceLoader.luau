--!nonstrict
-- Service lifecycle: Init(self, services) for all (no cross-service calls that need state), then Start(self) for all.
-- Destroy() is called in reverse order on shutdown (BindToClose).
local ServiceLoader = {}

export type Service = {
	Name: string,
	Init: ((self: any, services: { [string]: any }) -> ())?,
	Start: ((self: any) -> ())?,
	Destroy: ((self: any) -> ())?,
}

function ServiceLoader.load(list: { Service }): { [string]: any }
	local registry = {}
	for _, svc in list do
		assert(registry[svc.Name] == nil, "duplicate service " .. svc.Name)
		registry[svc.Name] = svc
	end
	for _, svc in list do
		if svc.Init then
			local ok, err = pcall(svc.Init, svc, registry)
			if not ok then
				error(("[ServiceLoader] %s.Init failed: %s"):format(svc.Name, tostring(err)))
			end
		end
	end
	for _, svc in list do
		if svc.Start then
			task.spawn(function()
				local ok, err = pcall(svc.Start, svc)
				if not ok then
					warn(("[ServiceLoader] %s.Start failed: %s"):format(svc.Name, tostring(err)))
				end
			end)
		end
	end
	registry.__order = list
	return registry
end

function ServiceLoader.destroy(registry: { [string]: any })
	local order = registry.__order
	for i = #order, 1, -1 do
		local svc = order[i]
		if svc.Destroy then
			pcall(svc.Destroy, svc)
		end
	end
end

return ServiceLoader
