--!strict
-- Pure idempotency ledger: an elimination is credited at most once per (victim, deathId).
local EliminationLedger = {}
EliminationLedger.__index = EliminationLedger

export type Ledger = { Claim: (self: Ledger, victim: string, deathId: number | string) -> boolean, Reset: (self: Ledger) -> (), Forget: (self: Ledger, victim: string) -> () }

function EliminationLedger.new(): Ledger
	return setmetatable({ _seen = {} :: { [string]: { [string]: boolean } } }, EliminationLedger) :: any
end

-- true the first time (victim, deathId) is seen, false for every repeat
function EliminationLedger:Claim(victim: string, deathId: number | string): boolean
	local seen = self._seen
	local perVictim = seen[victim]
	if not perVictim then
		perVictim = {}
		seen[victim] = perVictim
	end
	local key = tostring(deathId)
	if perVictim[key] then
		return false
	end
	perVictim[key] = true
	return true
end

function EliminationLedger:Reset()
	table.clear(self._seen)
end

function EliminationLedger:Forget(victim: string)
	self._seen[victim] = nil
end

return EliminationLedger
