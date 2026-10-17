--!nonstrict
--[[
	ReceiptProcessor.luau (Bot 4, server) -- developer-product receipt handling SKELETON.

	LIVE PURCHASES ARE DISABLED. `enabled=false` => every receipt returns "NotProcessedYet" without
	granting or recording anything (Roblox redelivers later). Product IDs below are PLACEHOLDERS.

	Doc basis (create.roblox.com MarketplaceService): grant exactly once keyed by receiptInfo.PurchaseId,
	return NotProcessedYet if the player is not in this server or anything fails, and only return
	PurchaseGranted once the grant is DURABLE. Our durability = profile saved (UpdateAsync) before returning.
	All paid content must be cosmetic: the grant table may only contain `cosmetics`.

	Returns plain strings "PurchaseGranted" | "NotProcessedYet"; the Roblox wiring script maps them to
	Enum.ProductPurchaseDecision.
]]

local Receipts = {}
Receipts.__index = Receipts

function Receipts.new(deps)
	return setmetatable({
		_pd = deps.playerData,
		_products = deps.products or {}, -- [productId] = { id=, grant={cosmetics={...}} }
		_enabled = deps.enabled == true,
		_schema = deps.schema,
		_log = deps.log or function() end,
	}, Receipts)
end

local function cosmeticOnly(grant)
	if type(grant) ~= "table" then
		return false
	end
	for k in pairs(grant) do
		if k ~= "cosmetics" then
			return false
		end
	end
	return type(grant.cosmetics) == "table" and #grant.cosmetics > 0
end

-- receipt: { PurchaseId=string, PlayerId=number, ProductId=number, ... } (Roblox receiptInfo)
function Receipts:process(receipt)
	if not self._enabled then
		return "NotProcessedYet"
	end
	if type(receipt) ~= "table" or type(receipt.PurchaseId) ~= "string" or receipt.PurchaseId == "" then
		return "NotProcessedYet"
	end
	local product = self._products[receipt.ProductId]
	if not product or not cosmeticOnly(product.grant) then
		self._log("error", "receipt for unknown/non-cosmetic product " .. tostring(receipt.ProductId))
		return "NotProcessedYet" -- leave unresolved; do NOT consume a purchase we cannot grant
	end
	local session = self._pd:getSession(receipt.PlayerId)
	if not session or not session.persistable then
		return "NotProcessedYet" -- player not here / profile not safely loaded: redelivered later
	end

	local data = session.data
	local pid = receipt.PurchaseId
	if not data.receipts.ids[pid] then
		self._pd:mutate(session, function(d)
			self._pd:_applyGrant(d, product.grant)
			local bucket = d.receipts
			bucket.ids[pid] = self._pd._sched.now()
			table.insert(bucket.order, pid)
			while #bucket.order > self._schema.LIMITS.MaxReceiptIds do
				bucket.ids[table.remove(bucket.order, 1)] = nil
			end
		end)
	end
	-- Durable before Granted. If this (or an earlier) save failed, session.dirty stays true and a
	-- redelivery lands here again, finds the in-memory record, and retries the save.
	if session.dirty then
		local ok = self._pd:save(session, false)
		if not ok then
			return "NotProcessedYet"
		end
	end
	return "PurchaseGranted"
end

return Receipts
