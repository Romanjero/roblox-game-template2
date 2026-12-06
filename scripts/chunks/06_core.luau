local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local StarterPlayer = game:GetService("StarterPlayer")
local function ensureFolder(p: Instance, n: string): Folder
	local e = p:FindFirstChild(n)
	if e and e:IsA("Folder") then return e end
	local f = Instance.new("Folder"); f.Name = n; f.Parent = p; return f
end
local function writeScript(p: Instance, cls: string, n: string, src: string)
	local e = p:FindFirstChild(n)
	if e and e.ClassName == cls then (e :: any).Source = src; return e end
	if e then e:Destroy() end
	local s = Instance.new(cls); s.Name = n; (s :: any).Source = src; s.Parent = p; return s
end
local function appendScript(p: Instance, cls: string, n: string, part: string, reset: boolean)
	local e = p:FindFirstChild(n)
	if not e or e.ClassName ~= cls then
		if e then e:Destroy() end
		e = Instance.new(cls); e.Name = n; (e :: any).Source = ""; e.Parent = p
	end
	if reset then (e :: any).Source = part else (e :: any).Source ..= part end
end
local coreShared = ensureFolder(ReplicatedStorage, "TemplateCore_Shared")
local sharedPkgs = ensureFolder(coreShared, "Packages")
local sharedUtils = ensureFolder(coreShared, "Utils")
local sharedUI = ensureFolder(coreShared, "UI")
local coreServer = ensureFolder(ServerScriptService, "TemplateCore_Server")
local serverPkgs = ensureFolder(coreServer, "Packages")
local serverServices = ensureFolder(coreServer, "CoreServices")
local sps = StarterPlayer:WaitForChild("StarterPlayerScripts")writeScript(serverPkgs, "ModuleScript", "Cmdr", [=[--!strict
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
				return true, string.format("%s вЂ” %s | Usage: %s", def.Name, def.Description, def.Usage)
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
	local configs = ReplicatedStorage:FindFirstChild("Configs")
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
]=])
writeScript(serverServices, "ModuleScript", "AdminService", [[--!strict
--!optimize 2

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreShared = ReplicatedStorage:WaitForChild("TemplateCore_Shared")
local Chrono = require(CoreShared.Packages.Chrono)

local Cmdr = require(script.Parent.Parent.Packages.Cmdr)
local DataManager = require(script.Parent.DataManager)

local AdminService = {
	Priority = 95,
}

function AdminService:Init()
	Cmdr:Init(DataManager)
end

function AdminService:Start()
	Chrono:Start()
end

function AdminService:Destroy()
	Cmdr:Destroy()
	Chrono:Stop()
end

return AdminService
]])
writeScript(serverServices, "ModuleScript", "DataManager", [=[--!strict
--!optimize 2

--[[
	DataManager вЂ” Strict, Leak-Free ProfileStore Wrapper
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
	local configs = ReplicatedStorage:FindFirstChild("Configs")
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
]=])
writeScript(serverServices, "ModuleScript", "Monetization", [=[--!strict
--!optimize 2

--[[
	Monetization вЂ” Leak-Free MarketplaceService Handler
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
	local configs = ReplicatedStorage:FindFirstChild("Configs")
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
]=])
writeScript(serverServices, "ModuleScript", "Notification", [[--!strict
--!optimize 2

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreShared = ReplicatedStorage:WaitForChild("TemplateCore_Shared")
local Blink = require(CoreShared.Packages.Blink)

local Notification = {
	Priority = 90,
}

function Notification:NotifyPlayer(player: Player, text: string, color: string?, duration: number?)
	Blink.Server.Notify(player, text, color or "white", duration or 3)
end

function Notification:NotifyAll(text: string, color: string?, duration: number?)
	Blink.Server.NotifyAll(text, color or "white", duration or 3)
end

return Notification
]])
coreShared:SetAttribute("Version", "1.0.0")
coreServer:SetAttribute("Version", "1.0.0")
return "Core chunk 6 + Version 1.0.0 OK"
