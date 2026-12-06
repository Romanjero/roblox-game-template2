--!strict
--!optimize 2

--[[
	Deterministic Client Bootstrapper (TemplateCore)
	1. Waits for game.Loaded -> ServerSystemsReady -> LocalPlayer DataLoaded
	2. Boots CmdrClient, Chrono, UIController
	3. Boots ReplicatedStorage.Modules.Shared & ReplicatedStorage.Modules.Client (Priority desc)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

if not game:IsLoaded() then
	game.Loaded:Wait()
end

if not ReplicatedStorage:GetAttribute("ServerSystemsReady") then
	ReplicatedStorage:GetAttributeChangedSignal("ServerSystemsReady"):Wait()
end

local localPlayer = Players.LocalPlayer
if not localPlayer:GetAttribute("DataLoaded") then
	localPlayer:GetAttributeChangedSignal("DataLoaded"):Wait()
end

local CoreShared = ReplicatedStorage:WaitForChild("TemplateCore_Shared")
local Version = require(CoreShared.Version)
local CmdrClient = require(CoreShared.Packages.CmdrClient)
local Chrono = require(CoreShared.Packages.Chrono)
local UIController = require(CoreShared.UI.UIController)

type LoadedEntry = {
	Name: string,
	Priority: number,
	Module: { [string]: any },
}

local function collectModules(root: Instance?, out: { LoadedEntry })
	if not root then
		return
	end
	for _, desc in root:GetDescendants() do
		if desc:IsA("ModuleScript") and not desc:GetAttribute("Ignore") then
			local attrPriority = desc:GetAttribute("Priority")
			local ok, result = pcall(require, desc)
			if not ok then
				warn(string.format("[TemplateCore][CLIENT] Failed to require '%s': %s", desc:GetFullName(), tostring(result)))
				continue
			end
			if typeof(result) == "table" then
				local prio = if typeof(attrPriority) == "number"
					then attrPriority
					elseif typeof(result.Priority) == "number" then result.Priority
					else 10
				table.insert(out, {
					Name = desc.Name,
					Priority = prio,
					Module = result,
				})
			end
		end
	end
end

local function bootClient()
	local t0 = os.clock()

	CmdrClient:Init()
	UIController:Init()
	Chrono:Start()

	local entries: { LoadedEntry } = {}
	local modulesRoot = ReplicatedStorage:FindFirstChild("Modules")
	if modulesRoot then
		collectModules(modulesRoot:FindFirstChild("Shared"), entries)
		collectModules(modulesRoot:FindFirstChild("Client"), entries)
	end

	table.sort(entries, function(a, b)
		if a.Priority == b.Priority then
			return a.Name < b.Name
		end
		return a.Priority > b.Priority
	end)

	for _, entry in entries do
		if typeof(entry.Module.Init) == "function" then
			local ok, err = xpcall(function()
				entry.Module:Init()
			end, debug.traceback)
			if not ok then
				warn(string.format("[TemplateCore][CLIENT] Init failed in '%s':\n%s", entry.Name, tostring(err)))
			end
		end
	end

	for _, entry in entries do
		if typeof(entry.Module.Start) == "function" then
			task.spawn(function()
				local ok, err = xpcall(function()
					entry.Module:Start()
				end, debug.traceback)
				if not ok then
					warn(string.format("[TemplateCore][CLIENT] Start failed in '%s':\n%s", entry.Name, tostring(err)))
				end
			end)
		end
	end

	print(string.format("[TemplateCore v%s][CLIENT] Booted %d modules in %.3fs",
		Version.Version, #entries, os.clock() - t0))
end

bootClient()
