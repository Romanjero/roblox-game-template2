--!strict
--!optimize 2

--[[
	Deterministic Server Bootstrapper (TemplateCore)
	Load order:
	1. TemplateCore_Shared (Version / Packages / Utils)
	2. TemplateCore_Server.CoreServices (Priority desc)
	3. ServerScriptService.Modules (Priority desc)
	4. Sets ReplicatedStorage Attribute "ServerSystemsReady" = true
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local CoreShared = ReplicatedStorage:WaitForChild("TemplateCore_Shared")
local CoreServer = ServerScriptService:WaitForChild("TemplateCore_Server")
local Version = require(CoreShared.Version)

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
				warn(string.format("[TemplateCore][SERVER] Failed to require '%s': %s", desc:GetFullName(), tostring(result)))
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

local function bootServer()
	local t0 = os.clock()
	local entries: { LoadedEntry } = {}

	collectModules(CoreServer:FindFirstChild("CoreServices"), entries)
	collectModules(ServerScriptService:FindFirstChild("Modules"), entries)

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
				warn(string.format("[TemplateCore][SERVER] Init failed in '%s':\n%s", entry.Name, tostring(err)))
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
					warn(string.format("[TemplateCore][SERVER] Start failed in '%s':\n%s", entry.Name, tostring(err)))
				end
			end)
		end
	end

	ReplicatedStorage:SetAttribute("ServerSystemsReady", true)
	print(string.format("[TemplateCore v%s][SERVER] Booted %d modules in %.3fs",
		Version.Version, #entries, os.clock() - t0))
end

bootServer()
