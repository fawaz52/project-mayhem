--!nonstrict
--[[
	ShopService.luau (Bot 4; Rojo: ServerScriptService/Server/Services/ShopService). SKELETON, LIVE PURCHASES DISABLED.
	Owns MarketplaceService.ProcessReceipt (only one script may assign it -> nobody else may).
	While Adapter.Commerce.LivePurchasesEnabled == false, or no real product exists, every receipt returns
	NotProcessedYet and nothing is granted or recorded. All products must be COSMETIC (ReceiptProcessor enforces).
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Schema = require(Shared.Data.Schema)
local Adapter = require(Shared.UI.ContractAdapter)
local ReceiptProcessor = require(script.Parent.Parent.Data.ReceiptProcessor)

local ShopService = { Name = "ShopService" }

function ShopService:Init(services)
	self.services = services
end

function ShopService:Start()
	local data = self.services.DataService
	self.processor = ReceiptProcessor.new({
		playerData = data.playerData,
		schema = Schema,
		products = Adapter.Commerce.Products,
		enabled = Adapter.Commerce.LivePurchasesEnabled,
		log = function(_, msg)
			warn("[ShopService] " .. msg)
		end,
	})
	MarketplaceService.ProcessReceipt = function(receiptInfo)
		if self.processor:process(receiptInfo) == "PurchaseGranted" then
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
end

return ShopService
