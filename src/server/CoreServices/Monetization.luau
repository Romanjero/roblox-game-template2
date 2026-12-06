--!strict
--!optimize 2

--[[
	Monetization — Leak-Free MarketplaceService Handler
	- Caches GetProductInfoAsync (prevents API throttling)
	- Uses Trove for all connections
	- Uses Blink for Robux overlay toggle & VFX
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CoreShared = ReplicatedStorage:WaitForChild("TemplateCore_Shared")
local Blink = require(CoreShared.Packages.Blink)
local Observers = require(CoreShared.Packages.Observers)
local Trove = require(CoreShared.Packages.Trove)
local DataManager = require(script.Parent.DataManager)

local Monetization = {
	Priority = 80,
	Actions = {} :: { [string]: (player: Player) -> boolean? },
	_infoCache = {} :: { [string]: any },
	_trove = Trove.new(),
}

local function getConfig(): { Products: { [string]: { Id: number } }, Gamepasses: { [string]: { Id: number } } }
	local configs = ReplicatedStorage:FindFirstChild("Storage") or ReplicatedStorage:FindFirstChild("Configs")
	local mod = configs and configs:FindFirstChild("MonetizationSettings")
	if mod and mod:IsA("ModuleScript") then
		local ok, cfg = pcall(require, mod)
		if ok and typeof(cfg) == "table" then
			return cfg
		end
	end
	return { Products = {}, Gamepasses = {} }
end

function Monetization:RegisterAction(key: string, fn: (player: Player) -> boolean?)
	self.Actions[key] = fn
end

function Monetization:GetItemKeyById(id: number): string?
	local cfg = getConfig()
	for key, data in cfg.Products do
		if data.Id == id then
			return key
		end
	end
	for key, data in cfg.Gamepasses do
		if data.Id == id then
			return key
		end
	end
	return nil
end

function Monetization:GetProductInfoCached(id: number, infoType: Enum.InfoType): any
	local cacheKey = tostring(id) .. "_" .. infoType.Name
	if self._infoCache[cacheKey] ~= nil then
		return self._infoCache[cacheKey]
	end
	local ok, res = pcall(function()
		return MarketplaceService:GetProductInfo(id, infoType)
	end)
	if ok and res then
		self._infoCache[cacheKey] = res
		return res
	end
	return nil
end

function Monetization:HasGamepass(player: Player, key: string): boolean
	local cfg = getConfig()
	local item = cfg.Gamepasses[key]
	if not item or item.Id <= 0 then
		return false
	end
	local ok, owns = pcall(function()
		return MarketplaceService:UserOwnsGamePassAsync(player.UserId, item.Id)
	end)
	return ok and owns == true
end

function Monetization:PromptGamepass(player: Player, id: number)
	Blink.Server.ToggleRobuxOverlay(player, true)
	MarketplaceService:PromptGamePassPurchase(player, id)
end

function Monetization:PromptProduct(player: Player, id: number)
	Blink.Server.ToggleRobuxOverlay(player, true)
	MarketplaceService:PromptProductPurchase(player, id)
end

function Monetization:Init()
	self._trove:Add(Observers.observePlayer(function(player: Player)
		local cfg = getConfig()
		for key in cfg.Gamepasses do
			if self:HasGamepass(player, key) then
				local action = self.Actions[key]
				if action then
					task.spawn(action, player)
				end
			end
		end
		return nil
	end))

	self._trove:Connect(MarketplaceService.PromptGamePassPurchaseFinished, function(player: Player, id: number, purchased: boolean)
		Blink.Server.ToggleRobuxOverlay(player, false)
		if not purchased then
			return
		end
		local key = self:GetItemKeyById(id)
		if key then
			local action = self.Actions[key]
			if action then
				action(player)
			end
			local info = self:GetProductInfoCached(id, Enum.InfoType.GamePass)
			if info and typeof(info.PriceInRobux) == "number" then
				DataManager:AddValue(player, "RobuxSpent", info.PriceInRobux)
			end
		end
	end)

	self._trove:Connect(MarketplaceService.PromptProductPurchaseFinished, function(userId: number, _id: number, _purchased: boolean)
		local player = Players:GetPlayerByUserId(userId)
		if player then
			Blink.Server.ToggleRobuxOverlay(player, false)
		end
	end)

	MarketplaceService.ProcessReceipt = function(receiptInfo)
		local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
		if not player then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		local key = self:GetItemKeyById(receiptInfo.ProductId)
		local action = if key then self.Actions[key] else nil
		if action then
			local ok, granted = pcall(action, player)
			if ok and granted ~= false then
				local info = self:GetProductInfoCached(receiptInfo.ProductId, Enum.InfoType.Product)
				if info and typeof(info.PriceInRobux) == "number" then
					DataManager:AddValue(player, "RobuxSpent", info.PriceInRobux)
				end
				return Enum.ProductPurchaseDecision.PurchaseGranted
			end
		end
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
end

function Monetization:Destroy()
	self._trove:Clean()
end

return Monetization
