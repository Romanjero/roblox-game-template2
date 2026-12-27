--!strict
local RunService = game:GetService("RunService")

local Types = require(script.Types)
local Codec = require(script.Codec)
local Fields = require(script.Fields)

export type Slot = Types.Slot
export type Stamp = Types.Stamp
export type Config = Types.Config
export type Stats = Types.Stats
export type SpawnHandler = Types.SpawnHandler
export type DespawnHandler = Types.DespawnHandler
export type StateHandler = Types.StateHandler
export type TickHandler = Types.TickHandler
export type Quanta = Types.Quanta
export type Entity = Types.Entity
export type TypeConfig = Types.TypeConfig
export type SpawnOptions = Types.SpawnOptions
export type Validator = Types.Validator
export type Disconnect = Types.Disconnect
export type FieldSpec = Types.FieldSpec
export type RewindOptions = Types.RewindOptions

local IS_SERVER = RunService:IsServer()
local impl: any = if IS_SERVER then require(script.Server) else require(script.Client)
local Entities = require(script.Entities)
local Players = require(script.Players)
Players.bind(impl)

local KNOWN = {
	rate = true,
	slots = true,
	budget = true,
	near = true,
	mid = true,
	far = true,
	reuseDelay = true,
	pool = true,
	focus = true,
	extrapCap = true,
	hideAfter = true,
	jitterK = true,
	extraDelay = true,
	slewUp = true,
	slewDown = true,
	renderPriority = true,
	parent = true,
	templates = true,
	stats = true,
	simulateLoss = true,
	fields = true,
	shareSlack = true,
	shareMin = true,
	ownerSkip = true,
	cullEvents = true,
	cullMargin = true,
	players = true,
	ownerLead = true,
	uploadBurst = true,
	uploadEps = true,
	uploadTurn = true,
	uploadGap = true,
	ahead = true,
	aheadErr = true,
	aheadSpan = true,
	aheadUp = true,
	aheadDown = true,
	aheadRot = true,
	warmup = true,
	snapGap = true,
	validate = true,
}

local function serverOnly(name: string): any
	return function()
		error("Quanta." .. name .. " is server-only", 2)
	end
end

local function clientOnly(name: string): any
	return function()
		error("Quanta." .. name .. " is client-only", 2)
	end
end

local Quanta = {} :: Quanta
local debugStop: (() -> ())? = nil

Quanta.Version = "1.1.0"
Quanta.IsServer = IS_SERVER
Quanta.Codec = Codec
Quanta.Fields = Fields

function Quanta.Configure(config: Config)
	local cfg = impl.cfg
	for key, value in config :: any do
		if not KNOWN[key] then
			warn("Quanta: unknown config key " .. tostring(key))
		end
		if key == "fields" then
			Fields.define(value)
		else
			cfg[key] = value
		end
	end
end

function Quanta.Start(config: Config?)
	if config then
		Quanta.Configure(config)
	end
	if IS_SERVER then
		impl.start()
		Entities.startServer()
		Players.start()
		if RunService:IsStudio() and not debugStop then
			debugStop = require(script.Debug).serve(impl)
		end
	else
		Entities.startClient()
		Players.start()
		impl.start()
	end
	print(`[Quanta] v{Quanta.Version} started ({if IS_SERVER then "server" else "client"})`)
end

function Quanta.Destroy()
	if debugStop then
		debugStop()
		debugStop = nil
	end
	Players.stop()
	if IS_SERVER then
		Entities.stop()
		impl.destroy()
	else
		impl.destroy()
		Entities.stop()
	end
end

function Quanta.GetStats(): Stats
	return impl.stats
end

function Quanta.ServerTime(clock: number?): number
	return impl.serverTime(clock)
end

function Quanta.GetField(bits: number, name: string): any
	return Fields.get(bits, name)
end

function Quanta.PutField(bits: number, name: string, value: any): number
	return Fields.put(bits, name, value)
end

local function slotArg(x: any): number
	if type(x) == "table" then
		return x.slot
	end
	return x
end

Quanta.Type = Entities.type
Quanta.Pause = Entities.pause
Quanta.Resume = Entities.resume
Quanta.Clear = Entities.clear
Quanta.GetFromPlayer = Entities.fromPlayer
Quanta.GetFromModel = Entities.fromModel
Quanta.GetFromSlot = Entities.fromSlot
Quanta.GetEntities = Entities.all
Quanta.OnSpawn = Entities.onSpawn
Quanta.OnDespawn = Entities.onDespawn

function Quanta.Debug(iris: any?): Disconnect
	return require(script.Debug).mount(impl, iris)
end

if IS_SERVER then
	Quanta.Spawn = Entities.spawn
	Quanta.Despawn = Entities.despawn
	Quanta.SetOwner = Entities.setOwner
	Quanta.Teleport = Entities.teleport
	Quanta.GetAtTime = Entities.getAtTime
	Quanta.GetAtClock = Entities.getAtClock
	Quanta.HasHistory = Entities.hasHistory
	Quanta.HistorySize = Entities.historySize
	Quanta.Register = impl.register
	Quanta.Unregister = impl.unregister
	Quanta.Set = impl.set
	Quanta.SetState = impl.setState
	Quanta.SlotOf = impl.slotOf
	Quanta.KeyOf = impl.keyOf
	Quanta.OnTick = Entities.onTick
	Quanta.GetAt = impl.GetAt
	Quanta.GetAtSlot = impl.GetAtSlot
	Quanta.GetAtTimeSlot = impl.GetAtTimeSlot
	Quanta.TimeOfStamp = impl.timeOfStamp
	Quanta.ClockToTime = impl.clockToTime
	Quanta.Rewind = impl.rewind
	Quanta.SetField = impl.setField
	Quanta.ReadField = impl.getField
	function Quanta.SetPriority(x: any, weight: number)
		impl.setPriority(slotArg(x), weight)
	end
	function Quanta.SetRule(x: any, rule: any)
		impl.setRule(slotArg(x), rule)
	end
	function Quanta.Allows(x: any, player: Player): boolean
		return impl.allows(slotArg(x), player)
	end
	Quanta.OnState = clientOnly("OnState")
	Quanta.GetModel = clientOnly("GetModel")
	Quanta.GetTag = clientOnly("GetTag")
	Quanta.SlotOfModel = clientOnly("SlotOfModel")
	Quanta.GetStamp = clientOnly("GetStamp")
	Quanta.GetPose = clientOnly("GetPose")
	Quanta.GetRenderTime = clientOnly("GetRenderTime")
	Quanta.Slots = clientOnly("Slots")
	Quanta.GetViewTime = clientOnly("GetViewTime")
	Quanta.GetTiming = clientOnly("GetTiming")
	Quanta.IsCulled = clientOnly("IsCulled")
else
	Quanta.Spawn = serverOnly("Spawn")
	Quanta.Despawn = serverOnly("Despawn")
	Quanta.SetOwner = serverOnly("SetOwner")
	Quanta.Teleport = serverOnly("Teleport")
	Quanta.GetAtTime = serverOnly("GetAtTime")
	Quanta.GetAtClock = serverOnly("GetAtClock")
	Quanta.HasHistory = serverOnly("HasHistory")
	Quanta.HistorySize = serverOnly("HistorySize")
	Quanta.Register = serverOnly("Register")
	Quanta.Unregister = serverOnly("Unregister")
	Quanta.Set = Players.set
	Quanta.SetState = Players.setState
	Quanta.SlotOf = serverOnly("SlotOf")
	Quanta.KeyOf = serverOnly("KeyOf")
	Quanta.OnTick = serverOnly("OnTick")
	Quanta.GetAt = serverOnly("GetAt")
	Quanta.GetAtSlot = serverOnly("GetAtSlot")
	Quanta.GetAtTimeSlot = serverOnly("GetAtTimeSlot")
	Quanta.TimeOfStamp = serverOnly("TimeOfStamp")
	Quanta.ClockToTime = serverOnly("ClockToTime")
	Quanta.Rewind = serverOnly("Rewind")
	Quanta.SetPriority = serverOnly("SetPriority")
	Quanta.SetRule = serverOnly("SetRule")
	Quanta.Allows = serverOnly("Allows")
	function Quanta.SetField(e: any, name: string, value: any)
		Players.setState(e, Fields.put(Players.getState(e), name, value))
	end
	function Quanta.ReadField(x: any, name: string): any
		local e = if type(x) == "table" then x else Entities.fromSlot(x)
		if e and Players.isMine(e) then
			return Fields.get(Players.getState(e), name)
		end
		if impl.misc then
			return Fields.get(impl.misc(slotArg(x)), name)
		end
		return nil
	end
	Quanta.OnState = impl.onState
	function Quanta.GetModel(x: any): Instance?
		if type(x) == "table" then
			return x.model
		end
		local e = Entities.fromSlot(x)
		if e then
			return e.model
		end
		return impl.model(x)
	end
	function Quanta.GetTag(x: any): any
		if type(x) == "table" then
			return x.tag
		end
		local e = Entities.fromSlot(x)
		if e then
			return e.tag
		end
		return impl.tag(x)
	end
	function Quanta.SlotOfModel(model: Instance): number?
		local e = Entities.fromModel(model)
		if e then
			return e.slot
		end
		return impl.slotOfModel(model)
	end
	function Quanta.GetStamp(x: any): number?
		return impl.stamp(slotArg(x))
	end
	function Quanta.GetPose(x: any): (number, number, number, number, number, number, number)
		return impl.pose(slotArg(x))
	end
	Quanta.GetRenderTime = impl.renderTime
	Quanta.Slots = impl.slots
	function Quanta.GetViewTime(clock: number?, x: any?): number?
		if impl.viewTime then
			return impl.viewTime(clock, if x ~= nil then slotArg(x) else nil)
		end
		return nil
	end
	function Quanta.GetTiming(): (number, number, number, number, number, number)
		if impl.timing then
			return impl.timing()
		end
		return 0, 0, 0, 0, 0, 0
	end
	function Quanta.IsCulled(x: any): boolean
		if impl.culled then
			return impl.culled(slotArg(x)) == true
		end
		return false
	end
end

return table.freeze(Quanta)
