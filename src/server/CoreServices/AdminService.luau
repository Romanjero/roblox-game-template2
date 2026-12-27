--!strict
--!optimize 2

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Quanta = require(ReplicatedStorage.Packages.Quanta)

local Cmdr = require(script:WaitForChild("Cmdr"))
local DataManager = require(script.Parent.DataManager)

local AdminService = {
	Priority = 95,
	_quantaStarted = false,
}

local function loadQuantaConfig(): (boolean, { [string]: any }?)
	local configs = ReplicatedStorage:FindFirstChild("Storage") or ReplicatedStorage:FindFirstChild("Configs")
	local mod = configs and configs:FindFirstChild("QuantaConfig")
	if mod and mod:IsA("ModuleScript") then
		local ok, cfg = pcall(require, mod)
		if ok and typeof(cfg) == "table" then
			local enabled = cfg.Enabled == true
			local opts: { [string]: any } = {}
			for k, v in cfg do
				if k ~= "Enabled" then
					opts[k] = v
				end
			end
			return enabled, opts
		end
	end
	return false, nil
end

function AdminService:Init()
	Cmdr:Init(DataManager)
end

function AdminService:Start()
	local enabled, opts = loadQuantaConfig()
	if enabled then
		Quanta.Start(opts)
		self._quantaStarted = true
		ReplicatedStorage:SetAttribute("_QuantaRunning", true)
	else
		ReplicatedStorage:SetAttribute("_QuantaRunning", false)
	end
end

function AdminService:Destroy()
	Cmdr:Destroy()
	if self._quantaStarted or ReplicatedStorage:GetAttribute("_QuantaRunning") == true then
		Quanta.Destroy()
		self._quantaStarted = false
		ReplicatedStorage:SetAttribute("_QuantaRunning", false)
	end
end

return AdminService
