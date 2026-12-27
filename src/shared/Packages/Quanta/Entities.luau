--!strict
local CollectionService = game:GetService("CollectionService")
local PlayerService = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Types = require(script.Parent.Types)
local Remotes = require(script.Parent.Remotes)

type Entity = Types.Entity
type TypeConfig = Types.TypeConfig
type SpawnOptions = Types.SpawnOptions
type SpawnHandler = Types.SpawnHandler
type DespawnHandler = Types.DespawnHandler
type TickHandler = Types.TickHandler

type Rec = {
	kind: string,
	tag: { [string]: any },
	cfg: TypeConfig,
	moving: boolean,
	clearTick: number,
	proxy: BasePart?,
	held: BasePart?,
	anchored: boolean,
	settingAnchor: boolean,
	anchorConn: RBXScriptConnection?,
	conns: { RBXScriptConnection },
}

local IS_SERVER = RunService:IsServer()
local ATTR = "QuantaId"
local CTAG = "QuantaEntity"
local RING = 64

local Entities = {}

local impl: any = nil
local hooks: any = nil
local TYPES: { [string]: TypeConfig } = {}
local BYID: { [number]: Entity } = {}
local BYSLOT: { [number]: Entity } = {}
local BYMODEL: { [Instance]: Entity } = {}
local BYPLAYER: { [Player]: Entity } = {}
local REC: { [Entity]: Rec } = {}
local PROXY: { [Instance]: Entity } = {}
local CLONE: { [Instance]: Entity } = {}
local DRIVE: { Rec } = {}
local DP: { BasePart } = {}
local DC: { CFrame } = {}
local nDrive = 0
local spawnL: { SpawnHandler } = {}
local despawnL: { DespawnHandler } = {}
local tickFn: TickHandler? = nil
local conns: { RBXScriptConnection } = {}
local started = false
local nextId = 0
local remotes: any = nil
local proxyFolder: Folder? = nil
local localPlayer: Player? = if IS_SERVER then nil else PlayerService.LocalPlayer

Entities.TYPES = TYPES
Entities.BYSLOT = BYSLOT
Entities.REC = REC

local function merge(dst: TypeConfig, src: TypeConfig?)
	if src then
		for k, v in src :: any do
			(dst :: any)[k] = v
		end
	end
end

function Entities.type(name: string, config: TypeConfig?): TypeConfig
	assert(type(name) == "string" and name ~= "", "Quanta.Type: name must be a non-empty string")
	local c = TYPES[name]
	if not c then
		c = {}
		TYPES[name] = c
	end
	merge(c, config)
	return c
end

Entities.type("Player", { owner = "client", primary = "HumanoidRootPart" })

function Entities.bind(core: any, extra: any)
	impl = core
	hooks = extra
end

local function primaryOf(model: Instance?, primary: string?): BasePart?
	if not model then
		return nil
	end
	if model:IsA("BasePart") then
		return model
	end
	if primary then
		local p = model:FindFirstChild(primary)
		if p and p:IsA("BasePart") then
			return p
		end
		return nil
	end
	if model:IsA("Model") then
		return model.PrimaryPart
	end
	return nil
end

Entities.primaryOf = primaryOf

local function connect(list: { RBXScriptConnection }, cn: RBXScriptConnection)
	table.insert(list, cn)
end

local function disconnectAll(list: { RBXScriptConnection })
	for _, cn in list do
		cn:Disconnect()
	end
	table.clear(list)
end

local function fireSpawn(slot: number, kind: string, tag: any, e: Entity?): Instance?
	local model: Instance? = nil
	for _, fn in table.clone(spawnL) do
		local ok, r = pcall(fn, slot, kind, tag, e)
		if not ok then
			task.spawn(error, r)
		elseif model == nil and typeof(r) == "Instance" then
			model = r
		end
	end
	return model
end

local function fireDespawn(slot: number, model: Instance?, e: Entity?): boolean
	local keep = false
	for _, fn in table.clone(despawnL) do
		local ok, r = pcall(fn, slot, model, e)
		if not ok then
			task.spawn(error, r)
		elseif r == true then
			keep = true
		end
	end
	return keep
end

function Entities.onSpawn(fn: SpawnHandler?): () -> ()
	if fn == nil then
		table.clear(spawnL)
		return function() end
	end
	table.insert(spawnL, fn)
	return function()
		local i = table.find(spawnL, fn)
		if i then
			table.remove(spawnL, i)
		end
	end
end

function Entities.onDespawn(fn: DespawnHandler?): () -> ()
	if fn == nil then
		table.clear(despawnL)
		return function() end
	end
	table.insert(despawnL, fn)
	return function()
		local i = table.find(despawnL, fn)
		if i then
			table.remove(despawnL, i)
		end
	end
end

function Entities.onTick(fn: TickHandler?)
	tickFn = fn
end

function Entities.fromPlayer(player: Player): Entity?
	return BYPLAYER[player]
end

function Entities.fromModel(model: Instance): Entity?
	return BYMODEL[model]
end

function Entities.fromSlot(slot: number): Entity?
	return BYSLOT[slot]
end

function Entities.fromId(id: number): Entity?
	return BYID[id]
end

function Entities.all(): { Entity }
	local out = {}
	for _, e in BYID do
		table.insert(out, e)
	end
	table.sort(out, function(a, b)
		return a.id < b.id
	end)
	return out
end

local function index(e: Entity)
	BYID[e.id] = e
	if e.slot >= 0 then
		BYSLOT[e.slot] = e
	end
	if e.model then
		BYMODEL[e.model] = e
	end
	if e.player then
		BYPLAYER[e.player] = e
	end
end

local function unindex(e: Entity)
	if BYID[e.id] == e then
		BYID[e.id] = nil
	end
	if e.slot >= 0 and BYSLOT[e.slot] == e then
		BYSLOT[e.slot] = nil
	end
	if e.model and BYMODEL[e.model] == e then
		BYMODEL[e.model] = nil
	end
	if e.player and BYPLAYER[e.player] == e then
		BYPLAYER[e.player] = nil
	end
end

local function checkLive(e: Entity, name: string): Rec
	local rec = REC[e]
	if not rec or e.destroyed then
		error("Quanta." .. name .. ": entity is destroyed or unknown", 3)
	end
	return rec
end

local function fireEnt(op: string, id: number, value: any?)
	if remotes then
		remotes.Ent:FireAllClients(op, id, value)
	end
end

local function divisorOf(tc: TypeConfig): number
	local r = tc.rate
	if not r or r <= 0 then
		return 1
	end
	local base = impl.cfg.rate or 30
	local k = 1
	while k < 8 and base / (k * 2) >= r - 1e-6 do
		k *= 2
	end
	return k
end

local function registerCore(e: Entity, rec: Rec)
	local source: Instance? = if e.owner then nil else e.part
	local slot = impl.register(e, rec.kind, source, rec.tag)
	e.slot = slot
	BYSLOT[slot] = e
	rec.clearTick = impl.tick and impl.tick() or -1
	if impl.setOwner then
		impl.setOwner(slot, e.owner)
	end
	if e.owner and e.part and impl.setSource then
		impl.setSource(slot, e.part, false)
	end
	if impl.setDivisor then
		local k = divisorOf(rec.cfg)
		if k > 1 then
			impl.setDivisor(slot, k)
		end
	end
	if e.part then
		impl.set(e, e.part.CFrame, e.part.AssemblyLinearVelocity)
	end
end

function Entities.spawn(typeName: string, model: Instance?, options: SpawnOptions?): Entity
	assert(IS_SERVER, "Quanta.Spawn is server-only")
	local tc = TYPES[typeName]
	if not tc then
		error("Quanta.Spawn: unknown entity type " .. tostring(typeName) .. " (declare it with Quanta.Type)", 2)
	end
	if model then
		local old = BYMODEL[model]
		if old and not old.destroyed then
			return old
		end
	end
	local o: SpawnOptions = options or {}
	local owner = o.owner
	if owner == nil and tc.owner == "client" then
		owner = o.player
	end
	local part = primaryOf(model, tc.primary)
	if model and not part then
		error("Quanta.Spawn: " .. model:GetFullName() .. " has no primary part " .. tostring(tc.primary or "PrimaryPart"), 2)
	end
	if not model and not tc.template then
		error("Quanta.Spawn: type " .. typeName .. " needs a model or a template", 2)
	end
	nextId += 1
	local id = nextId
	local tag = {
		__q = id,
		t = typeName,
		m = model,
		o = owner,
		p = o.player,
		x = o.tag,
		k = tc.primary,
		v = tc.template,
		z = false,
	}
	local e: Entity = {
		id = id,
		slot = -1,
		type = typeName,
		model = model,
		part = part,
		owner = owner,
		player = o.player,
		tag = o.tag,
		paused = false,
		destroyed = false,
	}
	local rec: Rec = {
		kind = "",
		tag = tag,
		cfg = tc,
		moving = false,
		clearTick = -1,
		proxy = nil,
		held = nil,
		anchored = false,
		settingAnchor = false,
		anchorConn = nil,
		conns = {},
	}
	REC[e] = rec
	if model then
		model:SetAttribute(ATTR, id)
		CollectionService:AddTag(model, CTAG)
		connect(rec.conns, model.Destroying:Connect(function()
			Entities.despawn(e)
		end))
	end
	registerCore(e, rec)
	if o.cframe then
		impl.set(e, o.cframe)
	end
	index(e)
	if hooks and hooks.added then
		hooks.added(e)
	end
	fireSpawn(e.slot, typeName, e.tag, e)
	return e
end

function Entities.despawn(e: Entity)
	local rec = REC[e]
	if not rec or e.destroyed then
		return
	end
	e.destroyed = true
	REC[e] = nil
	disconnectAll(rec.conns)
	if IS_SERVER then
		impl.unregister(e)
		if hooks and hooks.removed then
			hooks.removed(e)
		end
		local m = e.model
		if m and m.Parent ~= nil then
			m:SetAttribute(ATTR, nil)
			CollectionService:RemoveTag(m, CTAG)
		end
	end
	unindex(e)
	fireDespawn(e.slot, e.model, e)
end

function Entities.setOwner(e: Entity, player: Player?): Entity
	assert(IS_SERVER, "Quanta.SetOwner is server-only")
	local rec = checkLive(e, "SetOwner")
	if e.owner == player then
		return e
	end
	fireEnt("m", e.id)
	impl.unregister(e)
	if BYSLOT[e.slot] == e then
		BYSLOT[e.slot] = nil
	end
	if hooks and hooks.removed then
		hooks.removed(e)
	end
	e.owner = player
	rec.tag.o = player
	registerCore(e, rec)
	if hooks and hooks.added then
		hooks.added(e)
	end
	return e
end

local function unhold(rec: Rec)
	local cn = rec.anchorConn
	if cn then
		rec.anchorConn = nil
		cn:Disconnect()
	end
	local p = rec.held
	if p then
		rec.held = nil
		if p.Parent ~= nil then
			rec.settingAnchor = true
			p.Anchored = rec.anchored
			rec.settingAnchor = false
		end
	end
end

local function setPausedLocal(e: Entity, rec: Rec, paused: boolean)
	e.paused = paused
	if IS_SERVER then
		return
	end
	if impl.setPaused then
		impl.setPaused(e.slot, paused)
	end
	if paused then
		unhold(rec)
	end
end

function Entities.pause(e: Entity)
	local rec = checkLive(e, "Pause")
	if e.paused then
		return
	end
	if IS_SERVER then
		e.paused = true
		rec.tag.z = true
		if impl.setPaused then
			impl.setPaused(e.slot, true)
		end
		if hooks and hooks.paused then
			hooks.paused(e, true)
		end
		fireEnt("p", e.id, true)
	else
		setPausedLocal(e, rec, true)
	end
end

function Entities.resume(e: Entity)
	local rec = checkLive(e, "Resume")
	if not e.paused then
		return
	end
	if IS_SERVER then
		e.paused = false
		rec.tag.z = false
		if impl.setPaused then
			impl.setPaused(e.slot, false)
		end
		if hooks and hooks.paused then
			hooks.paused(e, false)
		end
		fireEnt("p", e.id, false)
	else
		setPausedLocal(e, rec, false)
	end
end

function Entities.clear(e: Entity)
	local rec = checkLive(e, "Clear")
	if IS_SERVER then
		rec.clearTick = impl.tick()
		if impl.clear then
			impl.clear(e.slot)
		end
		if hooks and hooks.cleared then
			hooks.cleared(e)
		end
		fireEnt("c", e.id)
	elseif impl.clear then
		impl.clear(e.slot)
	end
end

function Entities.teleport(e: Entity, cf: CFrame)
	assert(IS_SERVER, "Quanta.Teleport is server-only")
	local rec = checkLive(e, "Teleport")
	local m = e.model
	if e.part and m and m:IsA("Model") then
		m:PivotTo(cf * e.part.CFrame:ToObjectSpace(m:GetPivot()))
	elseif m and m:IsA("Model") then
		m:PivotTo(cf)
	elseif e.part then
		e.part.CFrame = cf
	end
	impl.set(e, cf, Vector3.zero)
	rec.clearTick = impl.tick()
	if impl.clear then
		impl.clear(e.slot)
	end
	if hooks and hooks.teleported then
		hooks.teleported(e, cf)
	end
	fireEnt("c", e.id)
end

function Entities.getAtTime(e: any, t: number): CFrame?
	local rec = REC[e]
	if not rec then
		return impl.GetAtTime(e, t)
	end
	if e.destroyed or e.paused then
		return nil
	end
	if hooks and hooks.timeShift then
		t += hooks.timeShift(e)
	end
	return impl.GetAtTime(e, t)
end

function Entities.getAtClock(e: any, clock: number): CFrame?
	return Entities.getAtTime(e, impl.clockToTime(clock))
end

function Entities.hasHistory(e: Entity): boolean
	local rec = REC[e]
	if not rec or e.destroyed or e.paused then
		return false
	end
	return impl.GetAtTimeSlot(e.slot, impl.serverTime()) ~= nil
end

function Entities.historySize(e: Entity): number
	local rec = REC[e]
	if not rec or not Entities.hasHistory(e) then
		return 0
	end
	return math.clamp(impl.tick() - rec.clearTick, 0, RING)
end

local function serverTick(T: number)
	if hooks and hooks.tick then
		hooks.tick(T)
	end
	local fn = tickFn
	if fn then
		fn(T)
	end
end

local function makeProxy(slot: number): BasePart
	local folder = proxyFolder
	if not folder or folder.Parent == nil then
		local f = Instance.new("Folder")
		f.Name = "QuantaProxies"
		f.Parent = workspace
		proxyFolder = f
		folder = f
	end
	local p = Instance.new("Part")
	p.Name = "Q" .. slot
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.Transparency = 1
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = folder
	return p
end

local function cloneTemplate(name: string, slot: number): Instance?
	local folder = impl.cfg.templates or ReplicatedStorage:FindFirstChild("QuantaTemplates")
	local tpl = folder and folder:FindFirstChild(name)
	if not tpl then
		return nil
	end
	local m = tpl:Clone()
	m.Name = name .. "_" .. slot
	m.Parent = impl.cfg.parent or workspace
	return m
end

local function findModel(id: number): Instance?
	for _, inst in CollectionService:GetTagged(CTAG) do
		if inst:GetAttribute(ATTR) == id then
			return inst
		end
	end
	return nil
end

local function attachModel(e: Entity, rec: Rec, model: Instance)
	if e.model and e.model ~= model and BYMODEL[e.model] == e then
		BYMODEL[e.model] = nil
	end
	e.model = model
	BYMODEL[model] = e
	e.part = primaryOf(model, rec.tag.k)
	if not e.part and rec.tag.k then
		local name = rec.tag.k
		local cn: RBXScriptConnection
		cn = model.ChildAdded:Connect(function(c)
			if c.Name == name and c:IsA("BasePart") and REC[e] == rec and e.model == model then
				cn:Disconnect()
				e.part = c
			end
		end)
		connect(rec.conns, cn)
	end
end

local function clientSpawn(slot: number, kind: string, tag: { [string]: any }): Instance?
	local id = tag.__q :: number
	local e = BYID[id]
	local rec = e and REC[e]
	local fresh = false
	if e and rec then
		if e.slot >= 0 and BYSLOT[e.slot] == e then
			BYSLOT[e.slot] = nil
		end
		rec.moving = false
		rec.tag = tag
		e.owner = tag.o
	else
		fresh = true
		local ne: Entity = {
			id = id,
			slot = slot,
			type = tag.t,
			model = nil,
			part = nil,
			owner = tag.o,
			player = tag.p,
			tag = tag.x,
			paused = tag.z == true,
			destroyed = false,
		}
		e = ne
		rec = {
			kind = kind,
			tag = tag,
			cfg = TYPES[tag.t] or {},
			moving = false,
			clearTick = -1,
			proxy = nil,
			held = nil,
			anchored = false,
			conns = {},
		}
		REC[ne] = rec :: Rec
	end
	local en = e :: Entity
	local r = rec :: Rec
	en.slot = slot
	en.paused = tag.z == true
	local own = localPlayer ~= nil and en.owner == localPlayer
	local result: Instance? = nil
	if tag.v then
		if not own then
			result = cloneTemplate(tag.v, slot)
			if result then
				CLONE[result] = en
				en.model = result
				en.part = primaryOf(result, nil)
			end
		end
	else
		local model = tag.m or en.model or findModel(id)
		if model then
			attachModel(en, r, model)
		end
		if not own then
			local p = makeProxy(slot)
			r.proxy = p
			PROXY[p] = en
			table.insert(DRIVE, r)
			result = p
		end
	end
	if impl.setDelay and r.cfg.delay then
		impl.setDelay(slot, r.cfg.delay)
	end
	index(en)
	if hooks and hooks.added then
		hooks.added(en)
	end
	if fresh then
		fireSpawn(slot, en.type, en.tag, en)
	end
	return result
end

local function clientDestroy(e: Entity)
	local rec = REC[e]
	if not rec or e.destroyed then
		return
	end
	unhold(rec)
	local i = table.find(DRIVE, rec)
	if i then
		table.remove(DRIVE, i)
	end
	local p = rec.proxy
	if p then
		PROXY[p] = nil
		rec.proxy = nil
	end
	e.destroyed = true
	REC[e] = nil
	disconnectAll(rec.conns)
	if hooks and hooks.removed then
		hooks.removed(e)
	end
	unindex(e)
	local keep = fireDespawn(e.slot, e.model, e)
	local m = e.model
	if m and CLONE[m] == e then
		CLONE[m] = nil
		if not keep then
			m:Destroy()
		end
	end
end

local function factory(slot: number, kind: string, tag: any): Instance?
	if type(tag) == "table" and tag.__q ~= nil then
		return clientSpawn(slot, kind, tag)
	end
	return fireSpawn(slot, kind, tag, nil)
end

local function onModelGone(slot: number, m: Instance)
	local pe = PROXY[m]
	if pe then
		PROXY[m] = nil
		local rec = REC[pe]
		if rec then
			unhold(rec)
			rec.proxy = nil
			local i = table.find(DRIVE, rec)
			if i then
				table.remove(DRIVE, i)
			end
			if not rec.moving then
				clientDestroy(pe)
			end
		end
		m:Destroy()
		return
	end
	local ce = CLONE[m]
	if ce then
		local rec = REC[ce]
		if rec and rec.moving then
			CLONE[m] = nil
			m:Destroy()
		else
			clientDestroy(ce)
		end
		return
	end
	if not fireDespawn(slot, m, nil) then
		m:Destroy()
	end
end

local function drive()
	local n = 0
	for i = 1, #DRIVE do
		local rec = DRIVE[i]
		local p = rec.proxy
		local e = PROXY[p :: any]
		if p and e and not e.paused then
			local part = e.part
			if (not part or part.Parent == nil) and e.model and e.model.Parent ~= nil then
				part = primaryOf(e.model, rec.tag.k)
				e.part = part
			end
			if p.Parent ~= nil and part and part.Parent ~= nil then
				if rec.held ~= part then
					unhold(rec)
					rec.held = part
					rec.anchored = part.Anchored
					rec.anchorConn = part:GetPropertyChangedSignal("Anchored"):Connect(function()
						if rec.settingAnchor then
							return
						end
						rec.anchored = part.Anchored
						if rec.held == part and not e.paused and not part.Anchored then
							rec.settingAnchor = true
							part.Anchored = true
							rec.settingAnchor = false
						end
					end)
					rec.settingAnchor = true
					part.Anchored = true
					rec.settingAnchor = false
				end
				n += 1
				DP[n] = part
				DC[n] = p.CFrame
			elseif rec.held then
				unhold(rec)
			end
		end
	end
	for i = n + 1, nDrive do
		DP[i] = nil :: any
		DC[i] = nil :: any
	end
	nDrive = n
	if n > 0 then
		workspace:BulkMoveTo(DP, DC, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

local function onEnt(op: string, id: number, value: any)
	local e = BYID[id]
	local rec = e and REC[e]
	if not e or not rec then
		return
	end
	if op == "p" then
		rec.tag.z = value == true
		setPausedLocal(e, rec, value == true)
		if hooks and hooks.paused then
			hooks.paused(e, value == true)
		end
	elseif op == "c" then
		if impl.clear then
			impl.clear(e.slot)
		end
	elseif op == "m" then
		rec.moving = true
	end
end

function Entities.startServer()
	if started then
		return
	end
	started = true
	impl.onState(serverTick)
	remotes = Remotes.get()
	remotes.Ent.Parent:SetAttribute("QuantaRate", impl.cfg.rate)
end

function Entities.startClient()
	if started then
		return
	end
	started = true
	impl.onSpawn(factory)
	impl.onDespawn(onModelGone)
	RunService:BindToRenderStep("QuantaDrive", (impl.cfg.renderPriority or Enum.RenderPriority.Camera.Value - 1) + 1, drive)
	connect(conns, CollectionService:GetInstanceAddedSignal(CTAG):Connect(function(inst)
		local id = inst:GetAttribute(ATTR)
		local e = type(id) == "number" and BYID[id] or nil
		local rec = e and REC[e]
		if e and rec and not rec.tag.v and e.model ~= inst then
			attachModel(e, rec, inst)
		end
	end))
	connect(conns, CollectionService:GetInstanceRemovedSignal(CTAG):Connect(function(inst)
		local e = BYMODEL[inst]
		local rec = e and REC[e]
		if rec then
			unhold(rec)
		end
	end))
	task.spawn(function()
		local r = Remotes.get()
		if not started then
			return
		end
		remotes = r
		connect(conns, r.Ent.OnClientEvent:Connect(onEnt))
		connect(conns, r.Despawn.OnClientEvent:Connect(function(slot)
			local e = BYSLOT[slot]
			local rec = e and REC[e]
			if e and rec and not rec.proxy and not (e.model and CLONE[e.model] == e) then
				if rec.moving then
					BYSLOT[slot] = nil
				else
					clientDestroy(e)
				end
			end
		end))
	end)
end

function Entities.stop()
	if not started then
		return
	end
	started = false
	if IS_SERVER then
		for _, e in Entities.all() do
			Entities.despawn(e)
		end
		impl.onState(nil)
	else
		RunService:UnbindFromRenderStep("QuantaDrive")
		for _, e in Entities.all() do
			clientDestroy(e)
		end
		impl.onSpawn(nil)
		impl.onDespawn(nil)
		for p in PROXY do
			p:Destroy()
		end
		table.clear(PROXY)
		if proxyFolder then
			proxyFolder:Destroy()
			proxyFolder = nil
		end
	end
	disconnectAll(conns)
	table.clear(DRIVE)
	table.clear(DP)
	table.clear(DC)
	nDrive = 0
	table.clear(CLONE)
	table.clear(BYID)
	table.clear(BYSLOT)
	table.clear(BYMODEL)
	table.clear(BYPLAYER)
	table.clear(REC)
	table.clear(spawnL)
	table.clear(despawnL)
	tickFn = nil
	remotes = nil
end

return Entities
