--!nonstrict
-- Runner: luau tests/run.luau   (from /workspace/mayhem/bot4)
local specs = { require("./PlayerData_spec"), require("./Schema_spec"), require("./LayoutRules_spec") }
local passed, failed = 0, 0
for _, spec in ipairs(specs) do
	for _, t in ipairs(spec) do
		local ok, err = pcall(t.fn)
		if ok then
			passed += 1
			print("PASS  " .. t.name)
		else
			failed += 1
			print("FAIL  " .. t.name .. "\n      " .. tostring(err))
		end
	end
end
print(("\n%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	error("tests failed", 0)
end
