--!strict
--!optimize 2

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Version = require(ReplicatedStorage:WaitForChild("Utils"):WaitForChild("Version"))
local ModulesFolder = ServerScriptService:WaitForChild("Modules")

type LoadedEntry = { Name: string, Priority: number, Module: { [string]: any } }

local function bootServer()
	local t0 = os.clock()
	local entries: { LoadedEntry } = {}

	for _, child in ModulesFolder:GetDescendants() do
		if child:IsA("ModuleScript") and not child:GetAttribute("Ignore") then
			if child.Parent and child.Parent:IsA("ModuleScript") then
				continue
			end
			local attrPriority = child:GetAttribute("Priority")
			local ok, result = pcall(require, child)
			if not ok then
				warn(string.format("[SERVER] Failed to require '%s': %s", child:GetFullName(), tostring(result)))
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
			if not ok then warn(string.format("[SERVER] Init failed in '%s':\n%s", entry.Name, tostring(err))) end
		end
	end

	for _, entry in entries do
		if typeof(entry.Module.Start) == "function" then
			task.spawn(function()
				local ok, err = xpcall(function() entry.Module:Start() end, debug.traceback)
				if not ok then warn(string.format("[SERVER] Start failed in '%s':\n%s", entry.Name, tostring(err))) end
			end)
		end
	end

	ReplicatedStorage:SetAttribute("ServerSystemsReady", true)
	print(string.format("[SERVER v%s] Loaded %d modules in %.3fs", Version.Version, #entries, os.clock() - t0))
end

bootServer()
