--!strict
local PlayerService = game:GetService("Players")
local RunService = game:GetService("RunService")

local Types = require(script.Parent.Types)
local Codec = require(script.Parent.Codec)
local Remotes = require(script.Parent.Remotes)
local Entities = require(script.Parent.Entities)

type Entity = Types.Entity

type Owned = {
	buf: buffer,
	has: boolean,
	t: number,
	refX: number,
	refY: number,
	refZ: number,
	refT: number,
	teleT: number,
	badT: number,
	age: number,
	misc: number,
}

type Bucket = { tokens: number, at: number }

local IS_SERVER = RunService:IsServer()
local TU = 100000
local WRAP = 16777216
local HALF = 8388608
local MAX_RECORDS = 16

local Players = {}

local impl: any = nil
local started = false
local conns: { RBXScriptConnection } = {}
local playerConns: { [Player]: { RBXScriptConnection } } = {}
local remotes: any = nil

local OWN: { [Entity]: Owned } = {}
local BUCKET: { [Player]: Bucket } = {}

local MINE: { [Entity]: boolean } = {}
local SETCF: { [Entity]: CFrame } = {}
local SETV: { [Entity]: Vector3 } = {}
local MISCC: { [Entity]: number } = {}
local LAST: { [Entity]: { any } } = {}
local SCRATCH = buffer.create(32 * MAX_RECORDS)
local POOL: { [number]: buffer } = {}
local acc = 0
local seq = 0
local localPlayer: Player? = if IS_SERVER then nil else PlayerService.LocalPlayer

Players.OWN = OWN

local function miscBytes(): number
	local w = Codec.MISC_BITS or 8
	if w <= 0 then
		return 0
	elseif w <= 8 then
		return 1
	elseif w <= 16 then
		return 2
	end
	return 4
end

function Players.recordSize(): number
	return 21 + miscBytes()
end

function Players.encode(out: buffer, off: number, slot: number, S: buffer, so: number, mb: number): number
	buffer.writeu16(out, off, slot)
	for i = 0, 2 do
		local v = math.clamp(buffer.readi32(S, so + i * 4), -HALF, HALF - 1) + HALF
		buffer.writeu16(out, off + 2 + i * 3, v % 65536)
		buffer.writeu8(out, off + 4 + i * 3, v // 65536)
	end
	buffer.writei16(out, off + 11, math.clamp(buffer.readi32(S, so + 12), -32768, 32767))
	buffer.writei16(out, off + 13, math.clamp(buffer.readi32(S, so + 16), -32768, 32767))
	buffer.writei16(out, off + 15, math.clamp(buffer.readi32(S, so + 20), -32768, 32767))
	buffer.writeu32(out, off + 17, buffer.readu32(S, so + 24))
	local m = buffer.readu32(S, so + 28)
	if mb == 1 then
		buffer.writeu8(out, off + 21, m % 256)
	elseif mb == 2 then
		buffer.writeu16(out, off + 21, m % 65536)
	elseif mb == 4 then
		buffer.writeu32(out, off + 21, m)
	end
	return off + 21 + mb
end

function Players.decode(b: buffer, off: number, D: buffer, dof: number, mb: number): number
	for i = 0, 2 do
		local v = buffer.readu16(b, off + 2 + i * 3) + buffer.readu8(b, off + 4 + i * 3) * 65536 - HALF
		buffer.writei32(D, dof + i * 4, v)
	end
	buffer.writei32(D, dof + 12, buffer.readi16(b, off + 11))
	buffer.writei32(D, dof + 16, buffer.readi16(b, off + 13))
	buffer.writei32(D, dof + 20, buffer.readi16(b, off + 15))
	buffer.writeu32(D, dof + 24, buffer.readu32(b, off + 17))
	local m = 0
	if mb == 1 then
		m = buffer.readu8(b, off + 21)
	elseif mb == 2 then
		m = buffer.readu16(b, off + 21)
	elseif mb == 4 then
		m = buffer.readu32(b, off + 21)
	end
	buffer.writeu32(D, dof + 28, m)
	return buffer.readu16(b, off)
end

function Players.header(out: buffer, s: number, serverTime: number)
	local u = math.round(serverTime * TU) % WRAP
	buffer.writeu8(out, 0, s % 256)
	buffer.writeu16(out, 1, u % 65536)
	buffer.writeu8(out, 3, u // 65536)
end

function Players.unwrap(b: buffer, now: number): number
	local u = buffer.readu16(b, 1) + buffer.readu8(b, 3) * 65536
	local nu = math.round(now * TU)
	local d = (u - nu) % WRAP
	if d >= HALF then
		d -= WRAP
	end
	return (nu + d) / TU
end

local function newOwned(e: Entity, now: number): Owned
	local p = e.part
	local pos = if p then p.Position else Vector3.zero
	return {
		buf = buffer.create(32),
		has = false,
		t = -math.huge,
		refX = pos.X,
		refY = pos.Y,
		refZ = pos.Z,
		refT = now,
		teleT = -1,
		badT = -1,
		age = 0,
		misc = -1,
	}
end

local function stat(key: string, n: number)
	local st = impl.stats
	if impl.cfg.stats and st then
		st[key] = (st[key] or 0) + n
	end
end

local function resync(e: Entity, st: Owned, t: number)
	local p = e.part
	if p and p.Parent ~= nil then
		local pos = p.Position
		st.refX, st.refY, st.refZ = pos.X, pos.Y, pos.Z
	end
	st.refT = t
	st.badT = -1
end

local function dropLive(e: Entity)
	if impl.setLive and e.slot >= 0 then
		impl.setLive(e.slot, nil)
	end
end

local function pushShift(e: Entity, st: Owned)
	if impl.setTimeShift then
		impl.setTimeShift(e.slot, if st.has then math.max(0, st.age - (impl.cfg.ownerLead or 0)) else 0)
	end
end

local function validate(e: Entity, st: Owned, D: buffer, ts: number): boolean
	local x, y, z = Codec.position(D, 0)
	local dx, dy, dz = x - st.refX, y - st.refY, z - st.refZ
	local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
	if st.teleT >= 0 then
		if ts < st.teleT + 1 and dist > 8 then
			return false
		end
		st.teleT = -1
	end
	local tc = Entities.TYPES[e.type] or {}
	local dt = math.max(ts - st.refT, 0)
	local ms = tc.maxSpeed
	if ms and dist > ms * dt * 1.25 + (tc.speedSlack or 4) then
		return false
	end
	local fn = tc.validate or impl.cfg.validate
	if fn then
		local qx, qy, qz, qw = Codec.quat(D, 0)
		local vx, vy, vz = Codec.velocity(D, 0)
		local cf = CFrame.new(x, y, z, qx, qy, qz, qw)
		local ok, r = pcall(fn, e, cf, Vector3.new(vx, vy, vz), dt, CFrame.new(st.refX, st.refY, st.refZ))
		if not ok then
			task.spawn(error, r)
			return false
		end
		if r == false then
			return false
		elseif typeof(r) == "CFrame" then
			Codec.packCF(D, 0, r, vx, vy, vz, buffer.readu32(D, 28))
		end
	end
	return true
end

local INGEST = buffer.create(32)

local ingestRaw

function Players.ingest(sender: any, b: any, now: number): number
	local st = impl.stats
	if impl.cfg.stats and st then
		local c = os.clock()
		local n = ingestRaw(sender, b, now)
		st.cpu = (st.cpu or 0) + os.clock() - c
		return n
	end
	return ingestRaw(sender, b, now)
end

function ingestRaw(sender: any, b: any, now: number): number
	if typeof(b) ~= "buffer" then
		stat("upJunk", 1)
		return 0
	end
	local mb = miscBytes()
	local rs = 21 + mb
	local len = buffer.len(b)
	if len < 4 + rs or (len - 4) % rs ~= 0 or (len - 4) // rs > MAX_RECORDS then
		stat("upJunk", 1)
		return 0
	end
	local bk = BUCKET[sender]
	local burst = impl.cfg.uploadBurst or 120
	local refill = (impl.cfg.rate or 30) * 2
	if not bk then
		bk = { tokens = burst, at = now }
		BUCKET[sender] = bk
	end
	bk.tokens = math.min(burst, bk.tokens + (now - bk.at) * refill)
	bk.at = now
	if bk.tokens < 1 then
		stat("upJunk", 1)
		return 0
	end
	bk.tokens -= 1
	stat("upPackets", 1)
	stat("upBytes", len)
	local ts = Players.unwrap(b, now)
	if ts > now + 0.25 or ts < now - 2 then
		stat("upStale", 1)
		ts = now
	elseif ts > now then
		ts = now
	end
	local accepted = 0
	local D = INGEST
	for off = 4, len - rs, rs do
		local slot = Players.decode(b, off, D, 0, mb)
		local e = Entities.BYSLOT[slot]
		local st = e and OWN[e]
		if not e or not st or e.owner ~= sender or e.paused or e.destroyed then
			stat("upRejected", 1)
		elseif ts > st.t then
			if validate(e, st, D, ts) then
				buffer.copy(st.buf, 0, D, 0, 32)
				local x, y, z = Codec.position(D, 0)
				st.refX, st.refY, st.refZ, st.refT = x, y, z, ts
				st.age += ((now - ts) - st.age) * (if st.has then 0.1 else 1)
				st.t = ts
				st.has = true
				st.badT = -1
				accepted += 1
				pushShift(e, st)
				if impl.setLive then
					impl.setLive(e.slot, st.buf, ts)
				end
			else
				stat("upRejected", 1)
				if st.badT < 0 then
					st.badT = ts
				elseif ts - st.badT > 0.5 then
					resync(e, st, ts)
				end
			end
		end
	end
	return accepted
end

local function feed(_T: number)
	local now = impl.serverTime()
	local lead = impl.cfg.ownerLead or 0
	local maxL = (impl.cfg.uploadGap or 0.25) + 0.1
	for e, st in OWN do
		if e.destroyed then
			continue
		end
		local p = e.part
		if st.has and not e.paused then
			local D = st.buf
			local x, y, z = Codec.position(D, 0)
			local qx, qy, qz, qw = Codec.quat(D, 0)
			local vx, vy, vz = Codec.velocity(D, 0)
			local l = math.clamp(now - math.max(0, st.age - lead) - st.t, -0.05, maxL)
			x, y, z = x + vx * l, y + vy * l, z + vz * l
			impl.set(e, CFrame.new(x, y, z, qx, qy, qz, qw), Vector3.new(vx, vy, vz))
			local m = buffer.readu32(D, 28)
			if m ~= st.misc then
				st.misc = m
				impl.setState(e, m)
			end
		elseif p and p.Parent ~= nil then
			impl.set(e, p.CFrame, p.AssemblyLinearVelocity)
		end
	end
end

local function serverAdded(e: Entity)
	if e.owner then
		if not OWN[e] then
			OWN[e] = newOwned(e, impl.serverTime())
		end
	else
		OWN[e] = nil
		dropLive(e)
	end
end

local function serverRemoved(e: Entity)
	OWN[e] = nil
end

local function serverPaused(e: Entity, paused: boolean)
	local st = OWN[e]
	if st and not paused then
		st.has = false
		st.t = impl.serverTime()
		resync(e, st, st.t)
		dropLive(e)
	end
end

local function serverTeleported(e: Entity, cf: CFrame)
	local st = OWN[e]
	if st then
		local now = impl.serverTime()
		local pos = cf.Position
		st.refX, st.refY, st.refZ, st.refT = pos.X, pos.Y, pos.Z, now
		st.teleT = now
		st.has = false
		st.t = now
		pushShift(e, st)
		dropLive(e)
	end
end

local function timeShift(e: Entity): number
	local st = OWN[e]
	if not st or not st.has then
		return 0
	end
	return math.max(0, st.age - (impl.cfg.ownerLead or 0))
end

local function spawnCharacter(player: Player, character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not started or not root or character.Parent == nil or player.Character ~= character or player.Parent == nil then
		return
	end
	local old = Entities.fromPlayer(player)
	if old and old.model ~= character and old.type == "Player" then
		Entities.despawn(old)
	end
	Entities.spawn("Player", character, { owner = player, player = player })
end

local function hookPlayer(player: Player)
	if playerConns[player] then
		return
	end
	local list = {}
	playerConns[player] = list
	table.insert(list, player.CharacterAdded:Connect(function(character)
		spawnCharacter(player, character)
	end))
	table.insert(list, player.CharacterRemoving:Connect(function(character)
		local e = Entities.fromModel(character)
		if e then
			Entities.despawn(e)
		end
	end))
	local character = player.Character
	if character then
		task.spawn(spawnCharacter, player, character)
	end
end

local function unhookPlayer(player: Player)
	local list = playerConns[player]
	if list then
		for _, cn in list do
			cn:Disconnect()
		end
		playerConns[player] = nil
	end
	BUCKET[player] = nil
	for _, e in Entities.all() do
		if e.owner == player or e.player == player then
			Entities.despawn(e)
		end
	end
end

local function clientRate(): number
	if impl.timing then
		local _, _, _, _, _, r = impl.timing()
		if r then
			return r
		end
	end
	local folder = remotes and remotes.Up.Parent
	local r = folder and folder:GetAttribute("QuantaRate")
	return if type(r) == "number" and r > 0 then r else 30
end

local uploadRaw

local function upload(dt: number)
	local st = impl.stats
	if impl.cfg.stats and st then
		local c = os.clock()
		uploadRaw(dt)
		st.cpu = (st.cpu or 0) + os.clock() - c
		return
	end
	uploadRaw(dt)
end

local function fresh(e: Entity, cf: CFrame, vel: Vector3, m: number, now: number, eps: number, turn: number, gap: number): boolean
	local L = LAST[e]
	if not L then
		L = table.create(12, 0)
		L[8] = -math.huge
		LAST[e] = L
	end
	local dt = now - L[8]
	local p = cf.Position
	if dt < gap and m == L[9] then
		local ex = p.X - (L[1] + L[4] * dt)
		local ey = p.Y - (L[2] + L[5] * dt)
		local ez = p.Z - (L[3] + L[6] * dt)
		if ex * ex + ey * ey + ez * ez < eps * eps then
			local lk = L[7]
			if typeof(lk) == "CFrame" and cf.LookVector:Dot(lk.LookVector) > turn and cf.UpVector:Dot(lk.UpVector) > turn then
				if L[10] == 0 then
					return false
				end
				L[10] = 0
			else
				L[10] = 1
			end
		else
			L[10] = 1
		end
	else
		L[10] = if dt < gap then 1 else 0
	end
	L[1], L[2], L[3] = p.X, p.Y, p.Z
	L[4], L[5], L[6] = vel.X, vel.Y, vel.Z
	L[7] = cf
	L[8] = now
	L[9] = m
	return true
end

local SEND: { Entity } = {}

function uploadRaw(dt: number)
	if not remotes then
		return
	end
	local step = 1 / clientRate()
	acc += dt
	if acc < step then
		return
	end
	acc -= step
	if acc > step then
		acc = 0
	end
	local cfg = impl.cfg
	local eps = cfg.uploadEps or 0.05
	local turn = math.cos(cfg.uploadTurn or 0.03)
	local gap = cfg.uploadGap or 0.25
	local now = impl.serverTime()
	local n = 0
	table.clear(SEND)
	for e in MINE do
		if n >= MAX_RECORDS or e.paused or e.destroyed or e.slot < 0 then
			continue
		end
		local cf, v = SETCF[e], SETV[e]
		if not cf then
			local p = e.part
			if not p or p.Parent == nil then
				continue
			end
			cf = p.CFrame
			v = p.AssemblyLinearVelocity
		end
		local vel = v or Vector3.zero
		if eps > 0 and not fresh(e, cf, vel, MISCC[e] or 0, now, eps, turn, gap) then
			continue
		end
		n += 1
		SEND[n] = e
		Codec.packCF(SCRATCH, (n - 1) * 32, cf, vel.X, vel.Y, vel.Z, MISCC[e] or 0)
	end
	if n == 0 then
		return
	end
	local mb = miscBytes()
	local size = 4 + n * (21 + mb)
	local out = POOL[size]
	if not out then
		out = buffer.create(size)
		POOL[size] = out
	end
	seq = (seq + 1) % 256
	Players.header(out, seq, now)
	local off = 4
	for k = 1, n do
		off = Players.encode(out, off, SEND[k].slot, SCRATCH, (k - 1) * 32, mb)
	end
	remotes.Up:FireServer(out)
	stat("upPackets", 1)
	stat("upBytes", off)
end

local function clientAdded(e: Entity)
	if localPlayer and e.owner == localPlayer then
		MINE[e] = true
	else
		MINE[e] = nil
	end
end

local function clientRemoved(e: Entity)
	MINE[e] = nil
	SETCF[e] = nil
	SETV[e] = nil
	MISCC[e] = nil
	LAST[e] = nil
end

function Players.bind(core: any)
	impl = core
	if IS_SERVER then
		Entities.bind(core, {
			added = serverAdded,
			removed = serverRemoved,
			paused = serverPaused,
			teleported = serverTeleported,
			tick = feed,
			timeShift = if core.setTimeShift then nil else timeShift,
		})
	else
		Entities.bind(core, {
			added = clientAdded,
			removed = clientRemoved,
		})
	end
end

function Players.set(e: Entity, cf: CFrame, v: Vector3?)
	assert(MINE[e], "Quanta.Set on the client needs an entity owned by this client")
	SETCF[e] = cf
	SETV[e] = v or Vector3.zero
end

function Players.setState(e: Entity, bits: number)
	assert(MINE[e], "Quanta.SetState on the client needs an entity owned by this client")
	MISCC[e] = bits
end

function Players.isMine(e: Entity): boolean
	return MINE[e] == true
end

function Players.getState(e: Entity): number
	return MISCC[e] or 0
end

function Players.start()
	if started then
		return
	end
	started = true
	if IS_SERVER then
		remotes = Remotes.get()
		table.insert(conns, remotes.Up.OnServerEvent:Connect(function(player, b)
			Players.ingest(player, b, impl.serverTime())
		end))
		if impl.cfg.players ~= false then
			table.insert(conns, PlayerService.PlayerAdded:Connect(hookPlayer))
			for _, player in PlayerService:GetPlayers() do
				hookPlayer(player)
			end
		end
		table.insert(conns, PlayerService.PlayerRemoving:Connect(unhookPlayer))
	else
		table.insert(conns, RunService.PostSimulation:Connect(upload))
		task.spawn(function()
			local r = Remotes.get()
			if started then
				remotes = r
			end
		end)
	end
end

function Players.stop()
	if not started then
		return
	end
	started = false
	for _, cn in conns do
		cn:Disconnect()
	end
	table.clear(conns)
	for player in playerConns do
		local list = playerConns[player]
		for _, cn in list do
			cn:Disconnect()
		end
	end
	table.clear(playerConns)
	table.clear(OWN)
	table.clear(BUCKET)
	table.clear(MINE)
	table.clear(SETCF)
	table.clear(SETV)
	table.clear(MISCC)
	table.clear(POOL)
	acc, seq = 0, 0
	remotes = nil
end

return Players
