--!strict
--!optimize 2

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

if not game:IsLoaded() then game.Loaded:Wait() end
if not ReplicatedStorage:GetAttribute("ServerSystemsReady") then ReplicatedStorage:GetAttributeChangedSignal("ServerSystemsReady"):Wait() end
local localPlayer = Players.LocalPlayer
if not localPlayer:GetAttribute("DataLoaded") then localPlayer:GetAttributeChangedSignal("DataLoaded"):Wait() end

local Version = require(ReplicatedStorage:WaitForChild("Utils"):WaitForChild("Version"))
local CmdrClient = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("CmdrClient"))
local Quanta = require(ReplicatedStorage.Packages:WaitForChild("Quanta"))
local ModulesFolder = ReplicatedFirst:WaitForChild("Modules")

local function startQuantaIfEnabled()
	local configs = ReplicatedStorage:FindFirstChild("Storage") or ReplicatedStorage:FindFirstChild("Configs")
	local mod = configs and configs:FindFirstChild("QuantaConfig")
	if mod and mod:IsA("ModuleScript") then
		local ok, cfg = pcall(require, mod)
		if ok and typeof(cfg) == "table" and cfg.Enabled == true then
			local opts: { [string]: any } = {}
			for k, v in cfg do
				if k ~= "Enabled" then
					opts[k] = v
				end
			end
			Quanta.Start(opts)
		end
	end
end

type LoadedEntry = { Name: string, Priority: number, Module: { [string]: any } }

local function bootClient()
	local t0 = os.clock()
	CmdrClient:Init()
	startQuantaIfEnabled()

	local entries: { LoadedEntry } = {}
	for _, child in ModulesFolder:GetDescendants() do
		if child:IsA("ModuleScript") and not child:GetAttribute("Ignore") then
			if child.Parent and child.Parent:IsA("ModuleScript") then
				continue
			end
			local attrPriority = child:GetAttribute("Priority")
			local ok, result = pcall(require, child)
			if not ok then
				warn(string.format("[CLIENT] Failed to require '%s': %s", child:GetFullName(), tostring(result)))
				continue
			end
			if typeof(result) == "table" then
				local prio = if typeof(attrPriority) == "number" then attrPriority elseif typeof(result.Priority) == "number" then result.Priority else 10
				table.insert(entries, { Name = child.Name, Priority = prio, Module = result })
			end
		end
	end

	table.sort(entries, function(a, b)
		if a.Priority == b.Priority then return a.Name < b.Name end
		return a.Priority > b.Priority
	end)

	for _, entry in entries do
		if typeof(entry.Module.Init) == "function" then
			local ok, err = xpcall(function() entry.Module:Init() end, debug.traceback)
			if not ok then warn(string.format("[CLIENT] Init failed in '%s':\n%s", entry.Name, tostring(err))) end
		end
	end

	for _, entry in entries do
		if typeof(entry.Module.Start) == "function" then
			task.spawn(function()
				local ok, err = xpcall(function() entry.Module:Start() end, debug.traceback)
				if not ok then warn(string.format("[CLIENT] Start failed in '%s':\n%s", entry.Name, tostring(err))) end
			end)
		end
	end

	print(string.format("[CLIENT v%s] Loaded %d modules in %.3fs", Version.Version, #entries, os.clock() - t0))
end

bootClient()
