--!strict
--!optimize 2

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Blink = require(ReplicatedStorage.Packages.Blink)
local Quanta = require(ReplicatedStorage.Packages.Quanta)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Version = require(ReplicatedStorage.Utils.Version)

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
	_creatorCache = {} :: { [number]: boolean },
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

local function loadQuantaOptions(): { [string]: any }
	local configs = ReplicatedStorage:FindFirstChild("Storage") or ReplicatedStorage:FindFirstChild("Configs")
	local mod = configs and configs:FindFirstChild("QuantaConfig")
	local opts: { [string]: any } = { players = true, rate = 30 }
	if mod and mod:IsA("ModuleScript") then
		local ok, cfg = pcall(require, mod)
		if ok and typeof(cfg) == "table" then
			table.clear(opts)
			for k, v in cfg do
				if k ~= "Enabled" then
					opts[k] = v
				end
			end
		end
	end
	return opts
end

function Cmdr:IsCreator(player: Player): boolean
	if game.CreatorId <= 0 then
		return false
	end
	if game.CreatorType == Enum.CreatorType.User then
		return player.UserId == game.CreatorId
	elseif game.CreatorType == Enum.CreatorType.Group then
		local cached = self._creatorCache[player.UserId]
		if cached ~= nil then
			return cached
		end
		local ok, rank = pcall(function()
			return player:GetRankInGroup(game.CreatorId)
		end)
		local result = ok and typeof(rank) == "number" and rank >= 255
		self._creatorCache[player.UserId] = result
		return result
	end
	return false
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
	local uid = resolveUserId(username)
	if game.CreatorId > 0 and game.CreatorType == Enum.CreatorType.User and uid == game.CreatorId then
		return false
	end
	for _, plr in Players:GetPlayers() do
		if (normalize(plr.Name) == lower or (uid and plr.UserId == uid)) and self:IsCreator(plr) then
			return false
		end
	end
	self._adminUsernames[lower] = nil
	if uid then
		self._adminUserIds[uid] = nil
	end
	for _, plr in Players:GetPlayers() do
		if normalize(plr.Name) == lower or (uid and plr.UserId == uid) then
			plr:SetAttribute("IsAdmin", self:IsAdmin(plr))
		end
	end
	return true
end

function Cmdr:IsAdmin(player: Player): boolean
	if self:IsCreator(player) then
		return true
	end
	if self._adminUserIds[player.UserId] then
		return true
	end
	if self._adminUsernames[normalize(player.Name)] then
		return true
	end
	if RunService:IsStudio() then
		if player.UserId <= 0 then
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
		Description = "Show TemplateCore version and Quanta status",
		Usage = "version",
		Run = function()
			local sharedV = ReplicatedStorage.Packages:GetAttribute("Version") or Version.Version
			local running = ReplicatedStorage:GetAttribute("_QuantaRunning") == true
			return true, string.format(
				"TemplateCore v%s (build %s) | Quanta v%s: %s (%d entities)",
				tostring(sharedV),
				Version.BuildDate,
				Quanta.Version,
				if running then "ON" else "OFF",
				#Quanta.GetEntities()
			)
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
				local extra = if #list > 0 then table.concat(list, ", ") else "none"
				return true, "Admins (Game Creator always included): " .. extra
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
					return false, "Cannot remove the game creator"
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
		Name = "quanta",
		Description = "Toggle or inspect Quanta replication",
		Usage = "quanta <status|on|off>",
		Run = function(_, args)
			local op = normalize(args[1] or "status")
			local running = ReplicatedStorage:GetAttribute("_QuantaRunning") == true
			if op == "on" then
				if not running then
					Quanta.Start(loadQuantaOptions())
					ReplicatedStorage:SetAttribute("_QuantaRunning", true)
				end
				return true, string.format("Quanta v%s ENABLED (%d entities)", Quanta.Version, #Quanta.GetEntities())
			elseif op == "off" then
				if running then
					Quanta.Destroy()
					ReplicatedStorage:SetAttribute("_QuantaRunning", false)
				end
				return true, "Quanta DISABLED"
			end
			local stats = Quanta.GetStats()
			return true, string.format(
				"Quanta v%s | Running=%s | Entities=%d | Packets=%d | Bytes=%d",
				Quanta.Version,
				tostring(running),
				#Quanta.GetEntities(),
				stats.packets or 0,
				stats.bytes or 0
			)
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
		task.spawn(function()
			local isAdmin = self:IsAdmin(plr)
			if plr.Parent then
				plr:SetAttribute("IsAdmin", isAdmin)
			end
		end)
	end
	for _, plr in Players:GetPlayers() do
		tagPlayer(plr)
	end
	self._trove:Connect(Players.PlayerAdded, tagPlayer)
	self._trove:Connect(Players.PlayerRemoving, function(plr: Player)
		self._creatorCache[plr.UserId] = nil
	end)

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
	table.clear(self._creatorCache)
	self._trove:Clean()
end

return Cmdr
