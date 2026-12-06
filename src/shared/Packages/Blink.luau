--!strict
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
