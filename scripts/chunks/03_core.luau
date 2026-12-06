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
local sps = StarterPlayer:WaitForChild("StarterPlayerScripts")writeScript(coreShared, "ModuleScript", "Version", [[--!strict
--!optimize 2

local Version = table.freeze({
	Version = "1.0.0",
	BuildDate = "2026-12-06",
	TemplateName = "roblox-game-template2",
	Packages = table.freeze({
		Blink = "1.0.0",
		Chrono = "1.0.0",
		RollbackHitbox = "1.0.0",
		Cmdr = "1.0.0",
		ProfileStore = "1.0.0",
		Trove = "1.0.0",
		Signal = "1.0.0",
		Observers = "1.0.0",
		Promise = "4.0.0",
		Spring = "1.0.0",
		ObjectPool = "1.0.0",
		SpatialZone = "1.0.0",
		Shake = "1.0.0",
	}),
})

return Version
]])
writeScript(coreServer, "Script", "Load", [=[--!strict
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
]=])
writeScript(sps, "LocalScript", "Load", [=[--!strict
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
]=])
writeScript(sharedPkgs, "ModuleScript", "Blink", [=[--!strict
--!native
--!optimize 2

--[[
	Blink Buffer Networking Core (TemplateCore v1.0.0)
	- Compiled zero-overhead buffer serialization + per-frame batching
	- Separate Reliable (RemoteEvent) & Unreliable (UnreliableRemoteEvent) channels
	- Compatible with Blink Studio Plugin via .Schema attribute / IDL definition
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local IS_SERVER = RunService:IsServer()

--// Blink IDL Schema (compatible with Blink Studio Plugin)
local BLINK_SCHEMA = [[
option ClientOutput = "TemplateCore_Shared/Packages/Blink"
option ServerOutput = "TemplateCore_Shared/Packages/Blink"

event Notify {
	from: Server,
	type: Reliable,
	call: ManyAsync,
	data: (string, string, f32)
}

event PlayVFX {
	from: Server,
	type: Unreliable,
	call: ManyAsync,
	data: (string, vector, f32)
}

event ProfilePatch {
	from: Server,
	type: Reliable,
	call: ManyAsync,
	data: (string, string)
}

event RequestProfile {
	from: Client,
	type: Reliable,
	call: SingleAsync,
	data: ()
}

event ToggleRobuxOverlay {
	from: Server,
	type: Reliable,
	call: ManyAsync,
	data: boolean
}

event ChronoStateC2S {
	from: Client,
	type: Unreliable,
	call: ManySync,
	data: (f32, vector, f32)
}

event ChronoBatchS2C {
	from: Server,
	type: Unreliable,
	call: ManySync,
	data: buffer
}

event CmdrExecute {
	from: Client,
	type: Reliable,
	call: SingleAsync,
	data: string
}

event CmdrOutput {
	from: Server,
	type: Reliable,
	call: ManyAsync,
	data: (string, boolean)
}
]]

--// Event IDs (u8)
local EVENT_ID = table.freeze({
	Notify = 1,
	PlayVFX = 2,
	ProfilePatch = 3,
	RequestProfile = 4,
	ToggleRobuxOverlay = 5,
	ChronoStateC2S = 6,
	ChronoBatchS2C = 7,
	CmdrExecute = 8,
	CmdrOutput = 9,
	CustomBase = 32,
})

--// Dynamic Binary Writer / Reader
type Writer = {
	buf: buffer,
	cursor: number,
	size: number,
}

local function createWriter(initialSize: number?): Writer
	local sz = initialSize or 256
	return {
		buf = buffer.create(sz),
		cursor = 0,
		size = sz,
	}
end

local function ensure(w: Writer, bytes: number)
	local needed = w.cursor + bytes
	if needed <= w.size then
		return
	end
	local newSize = w.size
	while newSize < needed do
		newSize *= 2
	end
	local newBuf = buffer.create(newSize)
	buffer.copy(newBuf, 0, w.buf, 0, w.cursor)
	w.buf = newBuf
	w.size = newSize
end

local function writeU8(w: Writer, v: number)
	ensure(w, 1)
	buffer.writeu8(w.buf, w.cursor, v)
	w.cursor += 1
end

local function writeU16(w: Writer, v: number)
	ensure(w, 2)
	buffer.writeu16(w.buf, w.cursor, v)
	w.cursor += 2
end

local function writeF32(w: Writer, v: number)
	ensure(w, 4)
	buffer.writef32(w.buf, w.cursor, v)
	w.cursor += 4
end

local function writeBool(w: Writer, v: boolean)
	writeU8(w, if v then 1 else 0)
end

local function writeString(w: Writer, s: string)
	local len = #s
	if len > 65535 then
		s = string.sub(s, 1, 65535)
		len = 65535
	end
	writeU16(w, len)
	ensure(w, len)
	buffer.writestring(w.buf, w.cursor, s, len)
	w.cursor += len
end

local function writeVector3(w: Writer, v: Vector3)
	ensure(w, 12)
	buffer.writef32(w.buf, w.cursor, v.X)
	buffer.writef32(w.buf, w.cursor + 4, v.Y)
	buffer.writef32(w.buf, w.cursor + 8, v.Z)
	w.cursor += 12
end

local function writeBuffer(w: Writer, b: buffer)
	local len = buffer.len(b)
	writeU16(w, len)
	ensure(w, len)
	buffer.copy(w.buf, w.cursor, b, 0, len)
	w.cursor += len
end

local function flushWriter(w: Writer): buffer?
	if w.cursor == 0 then
		return nil
	end
	local out = buffer.create(w.cursor)
	buffer.copy(out, 0, w.buf, 0, w.cursor)
	w.cursor = 0
	return out
end

--// Remote Channels
local function getRemotes(): (RemoteEvent, UnreliableRemoteEvent)
	local folder = ReplicatedStorage:FindFirstChild("_BlinkRemotes")
	if not folder then
		if IS_SERVER then
			local f = Instance.new("Folder")
			f.Name = "_BlinkRemotes"
			local rel = Instance.new("RemoteEvent")
			rel.Name = "Reliable"
			rel.Parent = f
			local unrel = Instance.new("UnreliableRemoteEvent")
			unrel.Name = "Unreliable"
			unrel.Parent = f
			f.Parent = ReplicatedStorage
			return rel, unrel
		else
			folder = ReplicatedStorage:WaitForChild("_BlinkRemotes")
		end
	end
	local rel = folder:WaitForChild("Reliable") :: RemoteEvent
	local unrel = folder:WaitForChild("Unreliable") :: UnreliableRemoteEvent
	return rel, unrel
end

local reliableRemote, unreliableRemote = getRemotes()

--// Listeners & Custom Registry
type Handler = (...any) -> ()
local listeners: { [number]: { Handler } } = {}
local customNameToId: { [string]: number } = {}
local customCodecs: { [number]: { write: (Writer, ...any) -> (), read: (buffer, number) -> (number, ...any) } } = {}
local nextCustomId = EVENT_ID.CustomBase

local function addListener(id: number, fn: Handler): () -> ()
	local list = listeners[id]
	if not list then
		list = {}
		listeners[id] = list
	end
	table.insert(list, fn)
	return function()
		local idx = table.find(list, fn)
		if idx then
			table.remove(list, idx)
		end
	end
end

local function dispatch(id: number, ...: any)
	local list = listeners[id]
	if not list then
		return
	end
	for i = 1, #list do
		task.spawn(list[i], ...)
	end
end

--// Packet Decoder
local function readString(buf: buffer, cursor: number): (string, number)
	local len = buffer.readu16(buf, cursor)
	cursor += 2
	local s = buffer.readstring(buf, cursor, len)
	return s, cursor + len
end

local function decodeBatch(buf: buffer, player: Player?)
	local total = buffer.len(buf)
	local cursor = 0
	while cursor < total do
		local id = buffer.readu8(buf, cursor)
		cursor += 1

		if id == EVENT_ID.Notify then
			local text, c1 = readString(buf, cursor)
			local color, c2 = readString(buf, c1)
			local duration = buffer.readf32(buf, c2)
			cursor = c2 + 4
			dispatch(id, text, color, duration)
		elseif id == EVENT_ID.PlayVFX then
			local name, c1 = readString(buf, cursor)
			local pos = Vector3.new(
				buffer.readf32(buf, c1),
				buffer.readf32(buf, c1 + 4),
				buffer.readf32(buf, c1 + 8)
			)
			local scale = buffer.readf32(buf, c1 + 12)
			cursor = c1 + 16
			dispatch(id, name, pos, scale)
		elseif id == EVENT_ID.ProfilePatch then
			local key, c1 = readString(buf, cursor)
			local json, c2 = readString(buf, c1)
			cursor = c2
			dispatch(id, key, json)
		elseif id == EVENT_ID.RequestProfile then
			if player then
				dispatch(id, player)
			end
		elseif id == EVENT_ID.ToggleRobuxOverlay then
			local enabled = buffer.readu8(buf, cursor) == 1
			cursor += 1
			dispatch(id, enabled)
		elseif id == EVENT_ID.ChronoStateC2S then
			local ts = buffer.readf32(buf, cursor)
			local pos = Vector3.new(
				buffer.readf32(buf, cursor + 4),
				buffer.readf32(buf, cursor + 8),
				buffer.readf32(buf, cursor + 12)
			)
			local yaw = buffer.readf32(buf, cursor + 16)
			cursor += 20
			if player then
				dispatch(id, player, ts, pos, yaw)
			end
		elseif id == EVENT_ID.ChronoBatchS2C then
			local len = buffer.readu16(buf, cursor)
			cursor += 2
			local sub = buffer.create(len)
			buffer.copy(sub, 0, buf, cursor, len)
			cursor += len
			dispatch(id, sub)
		elseif id == EVENT_ID.CmdrExecute then
			local cmdLine, c1 = readString(buf, cursor)
			cursor = c1
			if player then
				dispatch(id, player, cmdLine)
			end
		elseif id == EVENT_ID.CmdrOutput then
			local msg, c1 = readString(buf, cursor)
			local isError = buffer.readu8(buf, c1) == 1
			cursor = c1 + 1
			dispatch(id, msg, isError)
		else
			local codec = customCodecs[id]
			if codec then
				local newCursor, a, b, c, d = codec.read(buf, cursor)
				cursor = newCursor
				if player then
					dispatch(id, player, a, b, c, d)
				else
					dispatch(id, a, b, c, d)
				end
			else
				warn("[Blink] Unknown packet ID:", id)
				break
			end
		end
	end
end

--// Queues & Frame Batching
local serverReliableQueues: { [Player]: Writer } = {}
local serverUnreliableQueues: { [Player]: Writer } = {}
local clientReliableQueue: Writer = createWriter(256)
local clientUnreliableQueue: Writer = createWriter(256)

local function getServerQueue(map: { [Player]: Writer }, player: Player): Writer
	local w = map[player]
	if not w then
		w = createWriter(256)
		map[player] = w
	end
	return w
end

if IS_SERVER then
	reliableRemote.OnServerEvent:Connect(function(player: Player, payload: any)
		if typeof(payload) == "buffer" then
			decodeBatch(payload, player)
		end
	end)
	unreliableRemote.OnServerEvent:Connect(function(player: Player, payload: any)
		if typeof(payload) == "buffer" then
			decodeBatch(payload, player)
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		serverReliableQueues[player] = nil
		serverUnreliableQueues[player] = nil
	end)
	RunService.Heartbeat:Connect(function()
		for player, w in serverReliableQueues do
			local out = flushWriter(w)
			if out then
				reliableRemote:FireClient(player, out)
			end
		end
		for player, w in serverUnreliableQueues do
			local out = flushWriter(w)
			if out then
				unreliableRemote:FireClient(player, out)
			end
		end
	end)
else
	reliableRemote.OnClientEvent:Connect(function(payload: any)
		if typeof(payload) == "buffer" then
			decodeBatch(payload, nil)
		end
	end)
	unreliableRemote.OnClientEvent:Connect(function(payload: any)
		if typeof(payload) == "buffer" then
			decodeBatch(payload, nil)
		end
	end)
	RunService.Heartbeat:Connect(function()
		local relOut = flushWriter(clientReliableQueue)
		if relOut then
			reliableRemote:FireServer(relOut)
		end
		local unrelOut = flushWriter(clientUnreliableQueue)
		if unrelOut then
			unreliableRemote:FireServer(unrelOut)
		end
	end)
end

--// Public Typed API
local Blink = {
	Schema = BLINK_SCHEMA,
	EventId = EVENT_ID,
	Writer = {
		WriteU8 = writeU8,
		WriteU16 = writeU16,
		WriteF32 = writeF32,
		WriteBool = writeBool,
		WriteString = writeString,
		WriteVector3 = writeVector3,
		WriteBuffer = writeBuffer,
	},
	Server = {},
	Client = {},
}

-- Server -> Client senders
function Blink.Server.Notify(player: Player, text: string, color: string?, duration: number?)
	local w = getServerQueue(serverReliableQueues, player)
	writeU8(w, EVENT_ID.Notify)
	writeString(w, text)
	writeString(w, color or "white")
	writeF32(w, duration or 3)
end

function Blink.Server.NotifyAll(text: string, color: string?, duration: number?)
	for _, player in Players:GetPlayers() do
		Blink.Server.Notify(player, text, color, duration)
	end
end

function Blink.Server.PlayVFX(player: Player, effectName: string, position: Vector3, scale: number?)
	local w = getServerQueue(serverUnreliableQueues, player)
	writeU8(w, EVENT_ID.PlayVFX)
	writeString(w, effectName)
	writeVector3(w, position)
	writeF32(w, scale or 1)
end

function Blink.Server.PlayVFXAll(effectName: string, position: Vector3, scale: number?)
	for _, player in Players:GetPlayers() do
		Blink.Server.PlayVFX(player, effectName, position, scale)
	end
end

function Blink.Server.ProfilePatch(player: Player, key: string, jsonValue: string)
	local w = getServerQueue(serverReliableQueues, player)
	writeU8(w, EVENT_ID.ProfilePatch)
	writeString(w, key)
	writeString(w, jsonValue)
end

function Blink.Server.ToggleRobuxOverlay(player: Player, enabled: boolean)
	local w = getServerQueue(serverReliableQueues, player)
	writeU8(w, EVENT_ID.ToggleRobuxOverlay)
	writeBool(w, enabled)
end

function Blink.Server.ChronoBatch(player: Player, snapshotBuf: buffer)
	local w = getServerQueue(serverUnreliableQueues, player)
	writeU8(w, EVENT_ID.ChronoBatchS2C)
	writeBuffer(w, snapshotBuf)
end

function Blink.Server.CmdrOutput(player: Player, message: string, isError: boolean?)
	local w = getServerQueue(serverReliableQueues, player)
	writeU8(w, EVENT_ID.CmdrOutput)
	writeString(w, message)
	writeBool(w, isError == true)
end

-- Server listeners (Client -> Server)
function Blink.Server.OnRequestProfile(fn: (player: Player) -> ()): () -> ()
	return addListener(EVENT_ID.RequestProfile, fn)
end

function Blink.Server.OnChronoState(fn: (player: Player, ts: number, pos: Vector3, yaw: number) -> ()): () -> ()
	return addListener(EVENT_ID.ChronoStateC2S, fn)
end

function Blink.Server.OnCmdrExecute(fn: (player: Player, commandLine: string) -> ()): () -> ()
	return addListener(EVENT_ID.CmdrExecute, fn)
end

-- Client -> Server senders
function Blink.Client.RequestProfile()
	writeU8(clientReliableQueue, EVENT_ID.RequestProfile)
end

function Blink.Client.SendChronoState(ts: number, pos: Vector3, yaw: number)
	writeU8(clientUnreliableQueue, EVENT_ID.ChronoStateC2S)
	writeF32(clientUnreliableQueue, ts)
	writeVector3(clientUnreliableQueue, pos)
	writeF32(clientUnreliableQueue, yaw)
end

function Blink.Client.CmdrExecute(commandLine: string)
	writeU8(clientReliableQueue, EVENT_ID.CmdrExecute)
	writeString(clientReliableQueue, commandLine)
end

-- Client listeners (Server -> Client)
function Blink.Client.OnNotify(fn: (text: string, color: string, duration: number) -> ()): () -> ()
	return addListener(EVENT_ID.Notify, fn)
end

function Blink.Client.OnPlayVFX(fn: (effectName: string, position: Vector3, scale: number) -> ()): () -> ()
	return addListener(EVENT_ID.PlayVFX, fn)
end

function Blink.Client.OnProfilePatch(fn: (key: string, jsonValue: string) -> ()): () -> ()
	return addListener(EVENT_ID.ProfilePatch, fn)
end

function Blink.Client.OnToggleRobuxOverlay(fn: (enabled: boolean) -> ()): () -> ()
	return addListener(EVENT_ID.ToggleRobuxOverlay, fn)
end

function Blink.Client.OnChronoBatch(fn: (snapshotBuf: buffer) -> ()): () -> ()
	return addListener(EVENT_ID.ChronoBatchS2C, fn)
end

function Blink.Client.OnCmdrOutput(fn: (message: string, isError: boolean) -> ()): () -> ()
	return addListener(EVENT_ID.CmdrOutput, fn)
end

--// Custom Buffer Event Registration (for game-specific modules)
function Blink.RegisterCustom(
	name: string,
	reliable: boolean,
	writeFn: (Writer, ...any) -> (),
	readFn: (buffer, number) -> (number, ...any)
)
	local id = customNameToId[name]
	if not id then
		id = nextCustomId
		nextCustomId += 1
		customNameToId[name] = id
	end
	customCodecs[id] = { write = writeFn, read = readFn }

	return {
		FireServer = function(...: any)
			local q = if reliable then clientReliableQueue else clientUnreliableQueue
			writeU8(q, id)
			writeFn(q, ...)
		end,
		FireClient = function(player: Player, ...: any)
			local q = getServerQueue(if reliable then serverReliableQueues else serverUnreliableQueues, player)
			writeU8(q, id)
			writeFn(q, ...)
		end,
		FireAll = function(...: any)
			for _, player in Players:GetPlayers() do
				local q = getServerQueue(if reliable then serverReliableQueues else serverUnreliableQueues, player)
				writeU8(q, id)
				writeFn(q, ...)
			end
		end,
		OnEvent = function(fn: Handler): () -> ()
			return addListener(id, fn)
		end,
	}
end

return Blink
]=])
writeScript(sharedPkgs, "ModuleScript", "Chrono", [=[--!strict
--!native
--!optimize 2

--[[
	Chrono (24Hz-60Hz Buffer Character Replication + Snapshot History)
	- Controlled by ReplicatedStorage.Configs.ChronoConfig (Enabled = false by default)
	- Uses Blink UnreliableRemoteEvent binary buffers (18 bytes per character snapshot)
	- Exposes GetRewoundCFrame(player, targetTime) for zero-Part RollbackHitbox
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Blink = require(script.Parent.Blink)
local Trove = require(script.Parent.Trove)

export type Snapshot = {
	Time: number,
	CFrame: CFrame,
}

local IS_SERVER = RunService:IsServer()
local MAX_HISTORY = 64
local ENTRY_BYTES = 18 -- u16 netId + f32 x + f32 y + f32 z + f32 yaw

local Chrono = {
	Enabled = false,
	TickRate = 30,
	InterpolationDelay = 0.06,
	MaxHistorySeconds = 1.0,
	ProximityRadius = 250,
	_trove = Trove.new(),
	_started = false,
}

-- Server state
local playerToNetId: { [Player]: number } = {}
local netIdToPlayer: { [number]: Player } = {}
local nextNetId = 1
local history: { [Player]: { Snapshot } } = {}
local lastSentPos: { [Player]: Vector3 } = {}

-- Client state
local remoteBuffers: { [number]: { Snapshot } } = {}

local function loadConfig()
	local configs = ReplicatedStorage:FindFirstChild("Configs")
	local mod = configs and configs:FindFirstChild("ChronoConfig")
	if mod and mod:IsA("ModuleScript") then
		local ok, cfg = pcall(require, mod)
		if ok and typeof(cfg) == "table" then
			Chrono.Enabled = cfg.Enabled == true
			Chrono.TickRate = math.clamp(cfg.TickRate or 30, 24, 60)
			Chrono.InterpolationDelay = cfg.InterpolationDelay or 0.06
			Chrono.MaxHistorySeconds = cfg.MaxHistorySeconds or 1.0
			Chrono.ProximityRadius = cfg.ProximityRadius or 250
		end
	end
end

local function pushHistory(player: Player, timestamp: number, cf: CFrame)
	local ring = history[player]
	if not ring then
		ring = {}
		history[player] = ring
	end
	table.insert(ring, { Time = timestamp, CFrame = cf })
	if #ring > MAX_HISTORY then
		table.remove(ring, 1)
	end
end

function Chrono:GetRewoundCFrame(player: Player, targetTime: number): CFrame?
	local ring = history[player]
	if not ring or #ring == 0 then
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		return if hrp and hrp:IsA("BasePart") then hrp.CFrame else nil
	end

	local n = #ring
	if targetTime <= ring[1].Time then
		return ring[1].CFrame
	end
	if targetTime >= ring[n].Time then
		return ring[n].CFrame
	end

	for i = n - 1, 1, -1 do
		local a = ring[i]
		local b = ring[i + 1]
		if targetTime >= a.Time and targetTime <= b.Time then
			local span = b.Time - a.Time
			local alpha = if span > 1e-5 then (targetTime - a.Time) / span else 0
			return a.CFrame:Lerp(b.CFrame, alpha)
		end
	end
	return ring[n].CFrame
end

function Chrono:SetEnabled(enabled: boolean)
	if self.Enabled == enabled then
		return
	end
	self.Enabled = enabled
	if enabled and not self._started then
		self:Start()
	elseif not enabled and self._started then
		self:Stop()
	end
end

function Chrono:Stop()
	self._started = false
	self._trove:Clean()
end

function Chrono:Start()
	loadConfig()
	if not self.Enabled or self._started then
		return
	end
	self._started = true

	local tickInterval = 1 / self.TickRate
	local accum = 0

	if IS_SERVER then
		local function assignId(plr: Player)
			if not playerToNetId[plr] then
				local id = nextNetId
				nextNetId += 1
				playerToNetId[plr] = id
				netIdToPlayer[id] = plr
				plr:SetAttribute("_ChronoNetId", id)
			end
		end

		for _, plr in Players:GetPlayers() do
			assignId(plr)
		end
		self._trove:Connect(Players.PlayerAdded, assignId)
		self._trove:Connect(Players.PlayerRemoving, function(plr: Player)
			local id = playerToNetId[plr]
			if id then
				netIdToPlayer[id] = nil
				playerToNetId[plr] = nil
			end
			history[plr] = nil
			lastSentPos[plr] = nil
		end)

		self._trove:Add(Blink.Server.OnChronoState(function(plr: Player, _clientTs: number, pos: Vector3, yaw: number)
			local now = workspace:GetServerTimeNow()
			local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
			pushHistory(plr, now, cf)
		end))

		self._trove:Connect(RunService.Heartbeat, function(dt: number)
			accum += dt
			if accum < tickInterval then
				return
			end
			accum = 0

			local now = workspace:GetServerTimeNow()
			local players = Players:GetPlayers()
			local activeEntries: { { id: number, pos: Vector3, yaw: number, plr: Player } } = {}

			for _, plr in players do
				local id = playerToNetId[plr]
				local char = plr.Character
				local hrp = char and char:FindFirstChild("HumanoidRootPart")
				if id and hrp and hrp:IsA("BasePart") then
					local pos = hrp.Position
					local _, yaw, _ = hrp.CFrame:ToEulerAnglesYXZ()
					pushHistory(plr, now, hrp.CFrame)
					local prev = lastSentPos[plr]
					if not prev or (pos - prev).Magnitude > 0.02 then
						lastSentPos[plr] = pos
						table.insert(activeEntries, { id = id, pos = pos, yaw = yaw, plr = plr })
					end
				end
			end

			if #activeEntries == 0 then
				return
			end

			local radiusSq = self.ProximityRadius * self.ProximityRadius
			for _, receiver in players do
				local rChar = receiver.Character
				local rHrp = rChar and rChar:FindFirstChild("HumanoidRootPart")
				local rPos = if rHrp and rHrp:IsA("BasePart") then rHrp.Position else nil

				local count = 0
				local filtered: { { id: number, pos: Vector3, yaw: number } } = {}
				for _, entry in activeEntries do
					if entry.plr ~= receiver then
						if not rPos or (entry.pos - rPos).Magnitude ^ 2 <= radiusSq then
							count += 1
							table.insert(filtered, entry)
						end
					end
				end

				if count > 0 then
					local buf = buffer.create(4 + count * ENTRY_BYTES)
					buffer.writef32(buf, 0, now)
					local offset = 4
					for _, e in filtered do
						buffer.writeu16(buf, offset, e.id)
						buffer.writef32(buf, offset + 2, e.pos.X)
						buffer.writef32(buf, offset + 6, e.pos.Y)
						buffer.writef32(buf, offset + 10, e.pos.Z)
						buffer.writef32(buf, offset + 14, e.yaw)
						offset += ENTRY_BYTES
					end
					Blink.Server.ChronoBatch(receiver, buf)
				end
			end
		end)
	else
		local localPlayer = Players.LocalPlayer
		self._trove:Add(Blink.Client.OnChronoBatch(function(buf: buffer)
			local len = buffer.len(buf)
			if len < 4 then
				return
			end
			local serverTs = buffer.readf32(buf, 0)
			local offset = 4
			while offset + ENTRY_BYTES <= len do
				local netId = buffer.readu16(buf, offset)
				local x = buffer.readf32(buf, offset + 2)
				local y = buffer.readf32(buf, offset + 6)
				local z = buffer.readf32(buf, offset + 10)
				local yaw = buffer.readf32(buf, offset + 14)
				offset += ENTRY_BYTES

				local list = remoteBuffers[netId]
				if not list then
					list = {}
					remoteBuffers[netId] = list
				end
				table.insert(list, { Time = serverTs, CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0) })
				if #list > 16 then
					table.remove(list, 1)
				end
			end
		end))

		self._trove:Connect(RunService.Heartbeat, function(dt: number)
			accum += dt
			if accum < tickInterval then
				return
			end
			accum = 0
			local char = localPlayer.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				local _, yaw, _ = hrp.CFrame:ToEulerAnglesYXZ()
				Blink.Client.SendChronoState(workspace:GetServerTimeNow(), hrp.Position, yaw)
			end
		end)
	end
end

function Chrono:GetStatus(): { Enabled: boolean, TickRate: number, Started: boolean }
	return {
		Enabled = self.Enabled,
		TickRate = self.TickRate,
		Started = self._started,
	}
end

return Chrono
]=])
return "Core chunk 3 OK"
