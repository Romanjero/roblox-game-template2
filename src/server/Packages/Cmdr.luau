--!strict
--!optimize 2

--[[
	Cmdr Server Engine (TemplateCore v1.0.0)
	- Transport: Blink (zero extra RemoteEvents)
	- Auto-admin: romapapajohns (UserId + Name), Studio test players (Player1, Player2, UserId <= 0, CreatorId)
	- Built-in commands: help, version, admin, stat, notify, speed, tp, heal, god, chrono, kick, resetdata
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CoreShared = ReplicatedStorage:WaitForChild("TemplateCore_Shared")
local Blink = require(CoreShared.Packages.Blink)
local Chrono = require(CoreShared.Packages.Chrono)
local Trove = require(CoreShared.Packages.Trove)
local Version = require(CoreShared.Version)

export type CommandDef = {
	Name: string,
	Aliases: { string }?,
	Description: string,
	Usage: string,
	Run: (executor: Player, args: { string }) -> (boolean, string),
}

local Cmdr = {
	_commands = {} :: { [string]: CommandDef },
	_adminUserIds = {} :: { [number]: boolean },
	_adminUsernames = {} :: { [string]: boolean },
	_trove = Trove.new(),
	_dataManager = nil :: any,
}

local function normalize(s: string): string
	return string.lower(s)
end

local function resolveUserId(username: string): number?
	local ok, uid = pcall(function()
		return Players:GetUserIdFromNameAsync(username)
	end)
	return if ok and typeof(uid) == "number" then uid else nil
end

function Cmdr:AddAdminByUsername(username: string): (boolean, number?)
	self._adminUsernames[normalize(username)] = true
	local uid = resolveUserId(username)
	if uid then
		self._adminUserIds[uid] = true
	end
	for _, plr in Players:GetPlayers() do
		if normalize(plr.Name) == normalize(username) or (uid and plr.UserId == uid) then
			plr:SetAttribute("IsAdmin", true)
		end
	end
	return true, uid
end

function Cmdr:RemoveAdminByUsername(username: string): boolean
	local lower = normalize(username)
	if lower == "romapapajohns" then
		return false
	end
	self._adminUsernames[lower] = nil
	local uid = resolveUserId(username)
	if uid then
		self._adminUserIds[uid] = nil
	end
	for _, plr in Players:GetPlayers() do
		if normalize(plr.Name) == lower or (uid and plr.UserId == uid) then
			plr:SetAttribute("IsAdmin", false)
		end
	end
	return true
end

function Cmdr:IsAdmin(player: Player): boolean
	if self._adminUserIds[player.UserId] then
		return true
	end
	if self._adminUsernames[normalize(player.Name)] then
		return true
	end
	if RunService:IsStudio() then
		if player.UserId <= 0 or player.UserId == game.CreatorId then
			return true
		end
		if string.match(player.Name, "^Player%d+$") then
			return true
		end
	end
	return false
end

function Cmdr:RegisterCommand(def: CommandDef)
	self._commands[normalize(def.Name)] = def
	if def.Aliases then
		for _, alias in def.Aliases do
			self._commands[normalize(alias)] = def
		end
	end
end

local function findPlayer(query: string, executor: Player): Player?
	if query == "me" or query == "@s" then
		return executor
	end
	local lower = normalize(query)
	for _, plr in Players:GetPlayers() do
		if normalize(plr.Name) == lower or normalize(plr.DisplayName) == lower then
			return plr
		end
	end
	for _, plr in Players:GetPlayers() do
		if string.sub(normalize(plr.Name), 1, #lower) == lower then
			return plr
		end
	end
	return nil
end

local function parseArgs(line: string): { string }
	local tokens: { string } = {}
	local current = ""
	local inQuotes = false
	for i = 1, #line do
		local ch = string.sub(line, i, i)
		if ch == '"' then
			inQuotes = not inQuotes
		elseif ch == " " and not inQuotes then
			if #current > 0 then
				table.insert(tokens, current)
				current = ""
			end
		else
			current ..= ch
		end
	end
	if #current > 0 then
		table.insert(tokens, current)
	end
	return tokens
end

function Cmdr:RegisterDefaultCommands()
	self:RegisterCommand({
		Name = "help",
		Aliases = { "?" },
		Description = "List all available commands",
		Usage = "help [command]",
		Run = function(_, args)
			if args[1] then
				local def = self._commands[normalize(args[1])]
				if not def then
					return false, "Unknown command: " .. args[1]
				end
				return true, string.format("%s — %s | Usage: %s", def.Name, def.Description, def.Usage)
			end
			local seen: { [CommandDef]: boolean } = {}
			local names: { string } = {}
			for _, def in self._commands do
				if not seen[def] then
					seen[def] = true
					table.insert(names, def.Name)
				end
			end
			table.sort(names)
			return true, "Commands: " .. table.concat(names, ", ")
		end,
	})

	self:RegisterCommand({
		Name = "version",
		Aliases = { "ver" },
		Description = "Show TemplateCore version and status",
		Usage = "version",
		Run = function()
			local sharedV = ReplicatedStorage.TemplateCore_Shared:GetAttribute("Version") or Version.Version
			return true, string.format("TemplateCore v%s (build %s) | Chrono: %s (%dHz)",
				tostring(sharedV), Version.BuildDate, tostring(Chrono.Enabled), Chrono.TickRate)
		end,
	})

	self:RegisterCommand({
		Name = "admin",
		Description = "Grant, revoke, or list admins by Roblox username",
		Usage = "admin <add|remove|list> [username]",
		Run = function(_, args)
			local action = normalize(args[1] or "list")
			if action == "list" then
				local list = {}
				for name in self._adminUsernames do
					table.insert(list, name)
				end
				table.sort(list)
				return true, "Admins: " .. table.concat(list, ", ")
			elseif action == "add" then
				local target = args[2]
				if not target then
					return false, "Usage: admin add <username>"
				end
				local _, uid = self:AddAdminByUsername(target)
				return true, string.format("Granted admin to '%s' (UserId: %s)", target, tostring(uid or "offline/pending"))
			elseif action == "remove" then
				local target = args[2]
				if not target then
					return false, "Usage: admin remove <username>"
				end
				local ok = self:RemoveAdminByUsername(target)
				if not ok then
					return false, "Cannot remove root admin romapapajohns"
				end
				return true, string.format("Removed admin '%s'", target)
			end
			return false, "Usage: admin <add|remove|list> [username]"
		end,
	})

	self:RegisterCommand({
		Name = "stat",
		Description = "Get, set, or add a player profile stat",
		Usage = "stat <get|set|add> <player> <key> [value]",
		Run = function(executor, args)
			local dm = self._dataManager
			if not dm then
				return false, "DataManager not linked"
			end
			local op = normalize(args[1] or "")
			local target = findPlayer(args[2] or "me", executor)
			local key = args[3]
			if not target or not key then
				return false, "Usage: stat <get|set|add> <player> <key> [value]"
			end
			if op == "get" then
				local profile = dm:GetProfile(target)
				if not profile then
					return false, "Profile not loaded for " .. target.Name
				end
				return true, string.format("%s.%s = %s", target.Name, key, tostring(profile.Data[key]))
			elseif op == "set" then
				local num = tonumber(args[4])
				local val: any = if num ~= nil then num else args[4]
				dm:SetValue(target, key, val)
				return true, string.format("Set %s.%s = %s", target.Name, key, tostring(val))
			elseif op == "add" then
				local num = tonumber(args[4])
				if not num then
					return false, "Value must be a number"
				end
				dm:AddValue(target, key, num, true)
				return true, string.format("Added %g to %s.%s", num, target.Name, key)
			end
			return false, "Usage: stat <get|set|add> <player> <key> [value]"
		end,
	})

	self:RegisterCommand({
		Name = "notify",
		Aliases = { "announce" },
		Description = "Send notification to all players or a specific player",
		Usage = 'notify <all|player> "<message>" [color]',
		Run = function(executor, args)
			local targetArg = args[1]
			local msg = args[2]
			local color = args[3] or "yellow"
			if not targetArg or not msg then
				return false, 'Usage: notify <all|player> "<message>" [color]'
			end
			if normalize(targetArg) == "all" then
				Blink.Server.NotifyAll(msg, color, 4)
				return true, "Notified all players"
			end
			local target = findPlayer(targetArg, executor)
			if not target then
				return false, "Player not found: " .. targetArg
			end
			Blink.Server.Notify(target, msg, color, 4)
			return true, "Notified " .. target.Name
		end,
	})

	self:RegisterCommand({
		Name = "speed",
		Aliases = { "ws" },
		Description = "Set player WalkSpeed",
		Usage = "speed <player|me> <value>",
		Run = function(executor, args)
			local target = findPlayer(args[1] or "me", executor)
			local spd = tonumber(args[2])
			if not target or not spd then
				return false, "Usage: speed <player|me> <value>"
			end
			local hum = target.Character and target.Character:FindFirstChildOfClass("Humanoid")
			if not hum then
				return false, "Humanoid not found"
			end
			hum.WalkSpeed = spd
			return true, string.format("Set %s WalkSpeed to %g", target.Name, spd)
		end,
	})

	self:RegisterCommand({
		Name = "tp",
		Description = "Teleport player A to player B",
		Usage = "tp <playerA> <playerB>",
		Run = function(executor, args)
			local a = findPlayer(args[1] or "", executor)
			local b = findPlayer(args[2] or "", executor)
			if not a or not b then
				return false, "Usage: tp <playerA> <playerB>"
			end
			local hrpB = b.Character and b.Character:FindFirstChild("HumanoidRootPart")
			if not a.Character or not hrpB or not hrpB:IsA("BasePart") then
				return false, "Target character not ready"
			end
			a.Character:PivotTo(hrpB.CFrame * CFrame.new(0, 3, -3))
			return true, string.format("Teleported %s to %s", a.Name, b.Name)
		end,
	})

	self:RegisterCommand({
		Name = "heal",
		Description = "Restore player Health to MaxHealth",
		Usage = "heal [player|me]",
		Run = function(executor, args)
			local target = findPlayer(args[1] or "me", executor)
			local hum = target and target.Character and target.Character:FindFirstChildOfClass("Humanoid")
			if not target or not hum then
				return false, "Target humanoid not found"
			end
			hum.Health = hum.MaxHealth
			return true, "Healed " .. target.Name
		end,
	})

	self:RegisterCommand({
		Name = "god",
		Description = "Toggle godmode (math.huge MaxHealth)",
		Usage = "god [player|me]",
		Run = function(executor, args)
			local target = findPlayer(args[1] or "me", executor)
			local hum = target and target.Character and target.Character:FindFirstChildOfClass("Humanoid")
			if not target or not hum then
				return false, "Target humanoid not found"
			end
			if hum.MaxHealth == math.huge then
				hum.MaxHealth = 100
				hum.Health = 100
				return true, "Godmode OFF for " .. target.Name
			else
				hum.MaxHealth = math.huge
				hum.Health = math.huge
				return true, "Godmode ON for " .. target.Name
			end
		end,
	})

	self:RegisterCommand({
		Name = "chrono",
		Description = "Toggle or inspect Chrono replication",
		Usage = "chrono <on|off|status>",
		Run = function(_, args)
			local op = normalize(args[1] or "status")
			if op == "on" then
				Chrono:SetEnabled(true)
				return true, string.format("Chrono ENABLED (%dHz)", Chrono.TickRate)
			elseif op == "off" then
				Chrono:SetEnabled(false)
				return true, "Chrono DISABLED"
			end
			local s = Chrono:GetStatus()
			return true, string.format("Chrono: Enabled=%s, Started=%s, TickRate=%dHz",
				tostring(s.Enabled), tostring(s.Started), s.TickRate)
		end,
	})

	self:RegisterCommand({
		Name = "kick",
		Description = "Kick a player from the server",
		Usage = 'kick <player> ["reason"]',
		Run = function(executor, args)
			local target = findPlayer(args[1] or "", executor)
			if not target then
				return false, "Player not found"
			end
			target:Kick(args[2] or "Kicked by admin")
			return true, "Kicked " .. target.Name
		end,
	})

	self:RegisterCommand({
		Name = "resetdata",
		Description = "Reset a player's profile data to template defaults",
		Usage = "resetdata <player|me>",
		Run = function(executor, args)
			local dm = self._dataManager
			local target = findPlayer(args[1] or "me", executor)
			if not dm or not target then
				return false, "DataManager or player missing"
			end
			local ok = dm:ResetProfile(target)
			return ok, if ok then "Reset profile for " .. target.Name else "Failed to reset profile"
		end,
	})
end

function Cmdr:Init(dataManager: any?)
	self._dataManager = dataManager

	-- Always register root admin romapapajohns
	task.spawn(function()
		self:AddAdminByUsername("romapapajohns")
	end)

	-- Load extra admins from ReplicatedStorage.Configs.AdminConfig if present
	local configs = ReplicatedStorage:FindFirstChild("Storage") or ReplicatedStorage:FindFirstChild("Configs")
	local adminCfgMod = configs and configs:FindFirstChild("AdminConfig")
	if adminCfgMod and adminCfgMod:IsA("ModuleScript") then
		local ok, cfg = pcall(require, adminCfgMod)
		if ok and typeof(cfg) == "table" and typeof(cfg.Admins) == "table" then
			for _, username in cfg.Admins do
				if typeof(username) == "string" then
					task.spawn(function()
						self:AddAdminByUsername(username)
					end)
				end
			end
		end
	end

	self:RegisterDefaultCommands()

	local function tagPlayer(plr: Player)
		plr:SetAttribute("IsAdmin", self:IsAdmin(plr))
	end
	for _, plr in Players:GetPlayers() do
		tagPlayer(plr)
	end
	self._trove:Connect(Players.PlayerAdded, tagPlayer)

	self._trove:Add(Blink.Server.OnCmdrExecute(function(player: Player, commandLine: string)
		if not self:IsAdmin(player) then
			Blink.Server.CmdrOutput(player, "Access denied: admin privileges required.", true)
			return
		end
		local tokens = parseArgs(commandLine)
		local cmdName = tokens[1]
		if not cmdName then
			return
		end
		local def = self._commands[normalize(cmdName)]
		if not def then
			Blink.Server.CmdrOutput(player, "Unknown command: " .. cmdName .. " (type 'help')", true)
			return
		end
		table.remove(tokens, 1)
		local ok, success, message = pcall(def.Run, player, tokens)
		if not ok then
			Blink.Server.CmdrOutput(player, "Command error: " .. tostring(success), true)
		else
			Blink.Server.CmdrOutput(player, tostring(message or "OK"), not success)
		end
	end))
end

function Cmdr:Destroy()
	self._trove:Clean()
end

return Cmdr
