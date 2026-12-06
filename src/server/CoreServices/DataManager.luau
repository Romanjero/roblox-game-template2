--!strict
--!optimize 2

--[[
	DataManager — Strict, Leak-Free ProfileStore Wrapper
	- Syncs profile patches to client via Blink
	- Per-player Trove cleanup on leave
	- Sets player:SetAttribute("DataLoaded", true) for deterministic client boot
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CoreShared = ReplicatedStorage:WaitForChild("TemplateCore_Shared")
local Blink = require(CoreShared.Packages.Blink)
local Observers = require(CoreShared.Packages.Observers)
local Signal = require(CoreShared.Packages.Signal)
local Trove = require(CoreShared.Packages.Trove)
local ProfileStore = require(script.Parent.Parent.Packages.ProfileStore)

local function loadProfileSettings(): { DATA_KEY: string, PROFILE_TEMPLATE: { [string]: any } }
	local configs = ReplicatedStorage:FindFirstChild("Storage") or ReplicatedStorage:FindFirstChild("Configs")
	local mod = configs and configs:FindFirstChild("ProfileSettings")
	if mod and mod:IsA("ModuleScript") then
		local ok, cfg = pcall(require, mod)
		if ok and typeof(cfg) == "table" then
			return cfg
		end
	end
	return {
		DATA_KEY = "PlayerData_v1",
		PROFILE_TEMPLATE = {
			Cash = 0,
			Gems = 0,
			RobuxSpent = 0,
			Settings = { Music = true, SFX = true },
		},
	}
end

local settings = loadProfileSettings()

local DataManager = {
	Priority = 100,
	Profiles = {} :: { [Player]: any },
	PlayerStore = ProfileStore.New(settings.DATA_KEY, settings.PROFILE_TEMPLATE),
	ProfileLoaded = Signal.new(),
	ValueChanged = Signal.new(),
	_trove = Trove.new(),
}

function DataManager:GetProfile(player: Player): any
	return self.Profiles[player]
end

function DataManager:GetData(player: Player): { [string]: any }?
	local profile = self.Profiles[player]
	return if profile then profile.Data else nil
end

function DataManager:_syncKey(player: Player, key: string, value: any)
	local ok, encoded = pcall(HttpService.JSONEncode, HttpService, value)
	if ok then
		Blink.Server.ProfilePatch(player, key, encoded)
	end
end

function DataManager:_syncAll(player: Player)
	local data = self:GetData(player)
	if not data then
		return
	end
	local ok, encoded = pcall(HttpService.JSONEncode, HttpService, data)
	if ok then
		Blink.Server.ProfilePatch(player, "__FULL__", encoded)
	end
end

function DataManager:SetValue(player: Player, key: string, value: any)
	local data = self:GetData(player)
	if not data then
		return
	end
	data[key] = value
	self:_syncKey(player, key, value)
	self.ValueChanged:Fire(player, key, value)
end

function DataManager:AddValue(player: Player, key: string, delta: number, _ignoreMulti: boolean?)
	local data = self:GetData(player)
	if not data then
		return
	end
	local current = if typeof(data[key]) == "number" then data[key] else 0
	local nextVal = current + delta
	data[key] = nextVal
	self:_syncKey(player, key, nextVal)
	self.ValueChanged:Fire(player, key, nextVal)
end

function DataManager:ResetProfile(player: Player): boolean
	local profile = self.Profiles[player]
	if not profile then
		return false
	end
	local function deepCopy(t: any): any
		if typeof(t) ~= "table" then
			return t
		end
		local copy = {}
		for k, v in t do
			copy[k] = deepCopy(v)
		end
		return copy
	end
	profile.Data = deepCopy(settings.PROFILE_TEMPLATE)
	self:_syncAll(player)
	return true
end

function DataManager:Init()
	self._trove:Add(Blink.Server.OnRequestProfile(function(player: Player)
		self:_syncAll(player)
	end))

	self._trove:Add(Observers.observePlayer(function(player: Player)
		local playerTrove = Trove.new()
		local profile = self.PlayerStore:StartSessionAsync(tostring(player.UserId), {
			Cancel = function()
				return player.Parent ~= Players
			end,
		})

		if profile == nil then
			player:Kick("Failed to load your data profile. Please rejoin.")
			playerTrove:Destroy()
			return nil
		end

		profile:AddUserId(player.UserId)
		profile:Reconcile()

		playerTrove:Add(profile.OnSessionEnd:Connect(function()
			self.Profiles[player] = nil
			if player.Parent == Players then
				player:Kick("Data session ended. Please rejoin.")
			end
		end))

		if player.Parent ~= Players then
			profile:EndSession()
			playerTrove:Destroy()
			return nil
		end

		self.Profiles[player] = profile
		player:SetAttribute("DataLoaded", true)
		self:_syncAll(player)
		self.ProfileLoaded:Fire(player, profile)

		return function()
			self.Profiles[player] = nil
			profile:EndSession()
			playerTrove:Destroy()
		end
	end))
end

function DataManager:Destroy()
	self._trove:Clean()
end

return DataManager
