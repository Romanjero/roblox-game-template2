--!native
--!optimize 2
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Codec = require(script.Parent.Codec)
local Remotes = require(script.Parent.Remotes)

local readHead = Codec.readHead
local readFull = Codec.readFull
local readDelta = Codec.readDelta
local pose = Codec.pose
local extrap = Codec.extrap
local extrapR = Codec.extrapR

local RING = 64
local STRIDE = Codec.STRIDE
local TU = Codec.TUNITS

local Client = {
	cfg = {
		simulateLoss = 0,
		stats = false,
		extrapCap = 0.2,
		hideAfter = 1,
		jitterK = 2.5,
		extraDelay = 0,
		slewUp = 0.1,
		slewDown = 0.05,
		warmup = 2,
		snapGap = 0.25,
		ahead = 1,
		aheadErr = 0.25,
		aheadSpan = 0.75,
		aheadUp = 0.1,
		aheadDown = 0.2,
		aheadRot = true,
		renderPriority = Enum.RenderPriority.Camera.Value - 1,
		parent = nil,
		templates = nil,
	},
	stats = {
		cpu = 0,
		bytes = 0,
		packets = 0,
		dropped = 0,
		junk = 0,
		frames = 0,
		extrap = 0,
	},
}

local cfg = Client.cfg
local stats = Client.stats

local started = false
local statsOn = false
local conns = {}
local SLOTOF = {}
local remotes
local rate, cap
local RS, TG, STI, LT
local PAD = buffer.create(4104)
local JUNK = buffer.create(64)
local ACK = buffer.create(6)
local latestT = -1
local recvSeq = -1
local recvMask = 0
local haveLate = false
local firstAt = 0
local lm, ldev, D, target = 0, 0, 0, 0
local offset = 0
local haveClock = false
local PRTT = table.create(16, math.huge)
local POFF = table.create(16, 0)
local pingN = 0

local MODEL, PART, KINDS, TAGS, HID, MISCL, PAR = {}, {}, {}, {}, {}, {}, {}
local RX, RY, RZ, RQX, RQY, RQZ, RQW, STAMP = {}, {}, {}, {}, {}, {}, {}, {}
local ACT = {}
local BP, BC = {}, {}
local nBulk = 0
local AH, AS, CUL = {}, {}, {}
local ATT, ANC, PAU, EXD, FLR = {}, {}, {}, {}, {}
local VIEW = 128
local VC, VR = table.create(VIEW, -math.huge), table.create(VIEW, 0)
local vN = 0

local spawnFn, despawnFn, stateFn

local function rebuildActive()
	table.clear(ACT)
	for s = 0, cap - 1 do
		if MODEL[s + 1] and not PAU[s + 1] then
			table.insert(ACT, s)
		end
	end
end

local function defaultSpawn(slot, kind, tag)
	local folder = cfg.templates or ReplicatedStorage:FindFirstChild("QuantaTemplates")
	local tpl = folder and folder:FindFirstChild(kind)
	if not tpl then
		return nil
	end
	local m = tpl:Clone()
	m.Name = kind .. "_" .. slot
	m.Parent = cfg.parent or workspace
	return m
end

local function clearSlot(s)
	local base = s * RING
	for r = 1, RING do
		TG[base + r] = -1
	end
	LT[s + 1] = -1
	AH[s + 1] = 0
	AS[s + 1] = 0
	CUL[s + 1] = false
	FLR[s + 1] = false
end

local function releaseModel(slot)
	local j = slot + 1
	local m = MODEL[j]
	local att = ATT[j]
	if att and PART[j] then
		PART[j].Anchored = ANC[j]
	end
	MODEL[j] = false
	PART[j] = false
	ATT[j] = false
	if m then
		SLOTOF[m] = nil
		if despawnFn then
			despawnFn(slot, m)
		elseif not att then
			m:Destroy()
		end
	end
end

local function spawnSlot(slot, kind, tag)
	local j = slot + 1
	if MODEL[j] then
		releaseModel(slot)
	end
	ATT[j] = false
	PAU[j] = false
	EXD[j] = 0
	HID[j] = true
	KINDS[j] = kind
	TAGS[j] = tag
	local m = spawnFn and spawnFn(slot, kind, tag)
	if not ATT[j] then
		m = m or defaultSpawn(slot, kind, tag)
		MODEL[j] = m or false
		if m then
			SLOTOF[m] = slot
		end
		local p = m and (if m:IsA("BasePart") then m else m.PrimaryPart)
		PART[j] = p or false
		if p then
			p.Anchored = true
		end
		PAR[j] = m and m.Parent or cfg.parent or workspace
		if m then
			m.Parent = nil
		end
	end
	MISCL[j] = -1
	STAMP[j] = -1
	AH[j] = 0
	AS[j] = 0
	CUL[j] = false
	FLR[j] = false
	rebuildActive()
end

local function despawnSlot(slot)
	releaseModel(slot)
	clearSlot(slot)
	rebuildActive()
end

local function sendAck()
	buffer.writeu16(ACK, 0, recvSeq % 65536)
	buffer.writeu32(ACK, 2, recvMask)
	remotes.Ack:FireServer(ACK)
end

local function onSnap(pkt)
	local c0 = os.clock()
	if not rate or typeof(pkt) ~= "buffer" then
		return
	end
	local dr = cfg.simulateLoss
	if dr > 0 and math.random() < dr then
		if statsOn then
			stats.dropped += 1
		end
		return
	end
	local len = buffer.len(pkt)
	if len < 8 or len > 4096 then
		return
	end
	buffer.copy(PAD, 0, pkt, 0, len)
	buffer.writeu32(PAD, len, 0)
	buffer.writeu32(PAD, len + 4, 0)
	if statsOn then
		stats.bytes += len
		stats.packets += 1
	end
	local s16 = buffer.readu16(PAD, 0)
	local t16 = buffer.readu16(PAD, 2)
	local toff = buffer.readu16(PAD, 4)
	local cd = buffer.readu16(PAD, 6)
	local T
	if latestT >= 0 then
		T = latestT + (t16 - latestT % 65536 + 32768) % 65536 - 32768
	else
		T = t16
		if haveClock then
			local c = os.clock()
			local best = math.huge
			for k = 1, 16 do
				if PRTT[k] < best then
					local est = (c + POFF[k]) * rate // 1
					local d = (t16 - est % 65536 + 32768) % 65536 - 32768
					if d > -8 * rate and d < rate then
						T, best, offset = est + d, PRTT[k], POFF[k]
					end
				end
			end
		end
	end
	if T < latestT - 16 then
		return
	end
	local st = (T * TU) // rate + toff
	local d0 = cd // 2048
	local count = cd % 2048
	local pos = 64
	local prev = -1
	local ok = true
	local ti = T % RING
	for _ = 1, count do
		local gap, d
		pos, gap, d = readHead(PAD, pos, d0)
		local s = prev + gap + 1
		prev = s
		if s >= cap then
			ok = false
			break
		end
		local e = s * RING + ti
		if d == 0 then
			pos = readFull(PAD, pos, RS, e * STRIDE)
			TG[e + 1] = T
			STI[e + 1] = st
		else
			local bt = T - d
			local be = s * RING + bt % RING
			if TG[be + 1] == bt then
				pos = readDelta(PAD, pos, RS, be * STRIDE, st - STI[be + 1], RS, e * STRIDE)
				TG[e + 1] = T
				STI[e + 1] = st
			else
				pos = readDelta(PAD, pos, JUNK, 0, 0, JUNK, 32)
				ok = false
			end
		end
		local j = s + 1
		local lt = LT[j]
		if T > lt and TG[e + 1] == T then
			if lt >= 0 and T - lt <= 8 then
				local pe = s * RING + lt % RING
				if TG[pe + 1] == lt then
					local po, no = pe * STRIDE, e * STRIDE
					local k = (st - STI[pe + 1]) / (16 * TU)
					local dx = buffer.readi32(RS, no) / 128 - buffer.readi32(RS, po) / 128 - buffer.readi32(RS, po + 12) * k
					local dy = buffer.readi32(RS, no + 4) / 128 - buffer.readi32(RS, po + 4) / 128 - buffer.readi32(RS, po + 16) * k
					local dz = buffer.readi32(RS, no + 8) / 128 - buffer.readi32(RS, po + 8) / 128 - buffer.readi32(RS, po + 20) * k
					AS[j] += (math.sqrt(dx * dx + dy * dy + dz * dz) / (T - lt) - AS[j]) * 0.25
				end
			end
			LT[j] = T
		end
	end
	if T > latestT then
		latestT = T
	end
	local lr = c0 - st / TU
	if not haveLate then
		haveLate = true
		firstAt = c0
		lm = lr
		ldev = 0.004
		target = 1 / rate + lm + cfg.jitterK * ldev + cfg.extraDelay
		D = target
	elseif c0 - firstAt < cfg.warmup and lr < lm - 2 / rate - 4 * ldev then
		lm = lr
		ldev = 0.004
		target = 1 / rate + lm + cfg.jitterK * ldev + cfg.extraDelay
	else
		local err = lr - lm
		local lim = 2 * ldev + 0.001
		if err > lim then
			err = lim
		elseif err < -lim then
			err = -lim
		end
		lm += err / 16
		ldev += (math.abs(err) - ldev) / 8
		target = 1 / rate + lm + cfg.jitterK * ldev + cfg.extraDelay
	end
	if ok then
		local full
		if recvSeq < 0 then
			full = s16
		else
			full = recvSeq + (s16 - recvSeq % 65536 + 32768) % 65536 - 32768
		end
		if full > recvSeq then
			local sh = full - recvSeq
			if recvSeq < 0 then
				recvMask = 0
			else
				recvMask = bit32.bor(bit32.lshift(recvMask, sh), bit32.lshift(1, sh - 1))
				if sh > 32 then
					recvMask = 0
				end
			end
			recvSeq = full
		elseif full < recvSeq then
			local i = recvSeq - full
			if i <= 32 then
				recvMask = bit32.bor(recvMask, bit32.lshift(1, i - 1))
			end
		end
		sendAck()
	elseif statsOn then
		stats.junk += 1
	end
	if statsOn then
		stats.cpu += os.clock() - c0
	end
end

local function render(dt)
	local c0 = os.clock()
	if not haveLate then
		return
	end
	local diff = target - D
	if c0 - firstAt < cfg.warmup or diff < -cfg.snapGap then
		D = target
	elseif diff > 0 then
		D += math.min(diff, cfg.slewUp * dt)
	else
		D -= math.min(-diff, cfg.slewDown * dt)
	end
	local rt = c0 - D
	vN += 1
	local vi = vN % VIEW + 1
	VC[vi] = c0
	VR[vi] = rt
	local rt0 = rt * TU
	local cap16 = math.min(65535, math.round(cfg.extrapCap * TU))
	local hideU = cfg.hideAfter * TU
	local amax = math.max(0, cfg.ahead) / rate
	local e0, span = cfg.aheadErr, math.max(1e-3, cfg.aheadSpan)
	local up, down = cfg.aheadUp * dt, cfg.aheadDown * dt
	local rotX = cfg.aheadRot and extrapR ~= nil
	local nb = 0
	for i = 1, #ACT do
		local s = ACT[i]
		local j = s + 1
		local lt = LT[j]
		local part = PART[j]
		if lt < 0 or not part then
			continue
		end
		local cu = CUL[j]
		if cu == true then
			if not HID[j] then
				HID[j] = true
				if not ATT[j] then
					MODEL[j].Parent = nil
				end
			end
			continue
		end
		local ah = AH[j]
		local tgt = amax * math.clamp(1 - (AS[j] - e0) / span, 0, 1)
		if ah < tgt then
			ah = math.min(tgt, ah + up)
		elseif ah > tgt then
			ah = math.max(tgt, ah - down)
		end
		AH[j] = ah
		local rtU = rt0 + (ah - EXD[j]) * TU
		local base = s * RING
		local newer = -1
		local a = -1
		local t = lt
		local stop = lt - RING + 1
		while t >= stop do
			local e = base + t % RING + 1
			if TG[e] == t then
				if STI[e] <= rtU then
					a = t
					break
				end
				newer = t
			end
			t -= 1
		end
		local fl = FLR[j]
		if fl then
			if a <= fl then
				continue
			end
			FLR[j] = false
		end
		if cu then
			if a <= cu then
				if not HID[j] then
					HID[j] = true
					if not ATT[j] then
						MODEL[j].Parent = nil
					end
				end
				continue
			end
			CUL[j] = false
		end
		local x, y, z, qx, qy, qz, qw
		local stamp
		if a < 0 then
			if newer < 0 then
				continue
			end
			x, y, z, qx, qy, qz, qw = extrap(RS, (base + newer % RING) * STRIDE, 0)
			stamp = newer * 1048576
		else
			local ea = base + a % RING
			local sa = STI[ea + 1]
			if rtU - STI[base + lt % RING + 1] > hideU then
				if not HID[j] then
					HID[j] = true
					if not ATT[j] then
						MODEL[j].Parent = nil
					end
				end
				continue
			end
			if newer < 0 or newer - a > 15 then
				local a16 = math.min(cap16, math.round(rtU - sa))
				local pe = base + (a - 1) % RING
				if rotX and TG[pe + 1] == a - 1 then
					a16 = math.min(a16, 32767)
					x, y, z, qx, qy, qz, qw = extrapR(RS, ea * STRIDE, pe * STRIDE, a16 / TU, (sa - STI[pe + 1]) / TU)
					stamp = a * 1048576 + 32768 + a16
				else
					x, y, z, qx, qy, qz, qw = extrap(RS, ea * STRIDE, a16 / TU)
					stamp = a * 1048576 + a16
				end
				if statsOn then
					stats.extrap += 1
				end
			else
				local eb = base + newer % RING
				local sb = STI[eb + 1]
				local a16 = math.clamp((rtU - sa) / (sb - sa) * 65536 // 1, 0, 65535)
				x, y, z, qx, qy, qz, qw = pose(RS, ea * STRIDE, eb * STRIDE, a16 / 65536, (sb - sa) / TU)
				stamp = a * 1048576 + (newer - a) * 65536 + a16
			end
		end
		if HID[j] then
			HID[j] = false
			if not ATT[j] then
				MODEL[j].Parent = PAR[j]
			end
		end
		RX[j], RY[j], RZ[j], RQX[j], RQY[j], RQZ[j], RQW[j] = x, y, z, qx, qy, qz, qw
		STAMP[j] = stamp
		nb += 1
		BP[nb] = part
		BC[nb] = CFrame.new(x, y, z, qx, qy, qz, qw)
		local m = buffer.readu32(RS, (base + ((a >= 0 and a) or newer) % RING) * STRIDE + 28)
		if m ~= MISCL[j] then
			MISCL[j] = m
			if stateFn then
				stateFn(s, m, MODEL[j])
			end
		end
	end
	for i = nb + 1, nBulk do
		BP[i] = nil
		BC[i] = nil
	end
	nBulk = nb
	if nb > 0 then
		workspace:BulkMoveTo(BP, BC, Enum.BulkMoveMode.FireCFrameChanged)
	end
	if statsOn then
		stats.frames += 1
		stats.cpu += os.clock() - c0
	end
end

local function onPing(b)
	if typeof(b) ~= "buffer" or buffer.len(b) < 16 then
		return
	end
	local t3 = os.clock()
	local t1 = buffer.readf64(b, 0)
	local sT = buffer.readf64(b, 8)
	local rtt = t3 - t1
	local o = sT + rtt / 2 - t3
	if haveLate and (o < -lm - 0.5 or o > -lm + 3) then
		return
	end
	pingN += 1
	local i = (pingN - 1) % 16 + 1
	PRTT[i] = rtt
	POFF[i] = o
	local best, bo = math.huge, o
	for k = 1, 16 do
		local po = POFF[k]
		if PRTT[k] < best and (not haveLate or (po > -lm - 0.5 and po < -lm + 3)) then
			best, bo = PRTT[k], po
		end
	end
	offset = bo
	haveClock = true
end

local function sendPing()
	local b = buffer.create(8)
	buffer.writef64(b, 0, os.clock())
	remotes.Ping:FireServer(b)
end

local function onInit(r, c, list, mb)
	if mb and mb ~= Codec.MISC_BITS and Codec.setMiscBits then
		warn("Quanta: fields differ between server and client")
		Codec.setMiscBits(mb)
	end
	rate = r
	cap = c
	RS = buffer.create(cap * RING * STRIDE)
	TG = table.create(cap * RING, -1)
	STI = table.create(cap * RING, 0)
	LT = table.create(cap, -1)
	for k = 1, cap do
		MODEL[k] = false
		PART[k] = false
		HID[k] = false
		MISCL[k] = -1
		STAMP[k] = -1
		RX[k], RY[k], RZ[k] = 0, 0, 0
		RQX[k], RQY[k], RQZ[k], RQW[k] = 0, 0, 0, 1
		AH[k] = 0
		AS[k] = 0
		CUL[k] = false
		ATT[k] = false
		ANC[k] = false
		PAU[k] = false
		EXD[k] = 0
		FLR[k] = false
	end
	for _, item in list do
		spawnSlot(item[1], item[2], item[3])
	end
end

function Client.start()
	if started then
		return
	end
	started = true
	statsOn = cfg.stats == true
	RunService:BindToRenderStep("Quanta", cfg.renderPriority, render)
	task.spawn(function()
		local r = Remotes.get()
		if not started then
			return
		end
		remotes = r
		table.insert(conns, r.Init.OnClientEvent:Connect(onInit))
		table.insert(conns, r.Spawn.OnClientEvent:Connect(function(slot, kind, tag)
			if rate then
				spawnSlot(slot, kind, tag)
			end
		end))
		table.insert(conns, r.Despawn.OnClientEvent:Connect(function(slot)
			if rate then
				despawnSlot(slot)
			end
		end))
		table.insert(conns, r.Snap.OnClientEvent:Connect(onSnap))
		if r.Cull then
			table.insert(conns, r.Cull.OnClientEvent:Connect(function(slot, culled)
				local j = typeof(slot) == "number" and rate and slot + 1
				if j and CUL[j] ~= nil and MODEL[j] then
					if culled then
						CUL[j] = true
					elseif CUL[j] == true then
						CUL[j] = LT[j]
					end
				end
			end))
		end
		table.insert(conns, r.Ping.OnClientEvent:Connect(onPing))
		r.Ready:FireServer()
		for _ = 1, 8 do
			if not started then
				return
			end
			sendPing()
			task.wait(0.1)
		end
		while started do
			sendPing()
			task.wait(2)
		end
	end)
end

function Client.destroy()
	if not started then
		return
	end
	started = false
	RunService:UnbindFromRenderStep("Quanta")
	for _, cn in conns do
		cn:Disconnect()
	end
	table.clear(conns)
	if cap then
		for s = 0, cap - 1 do
			if MODEL[s + 1] then
				despawnSlot(s)
			end
		end
	end
	table.clear(ACT)
	rate = nil
	cap = nil
	remotes = nil
	latestT, recvSeq, recvMask = -1, -1, 0
	haveLate, haveClock = false, false
	pingN = 0
	for k = 1, 16 do
		PRTT[k] = math.huge
	end
	lm, ldev, D, target = 0, 0, 0, 0
	vN = 0
end

function Client.onSpawn(fn)
	spawnFn = fn
end

function Client.onDespawn(fn)
	despawnFn = fn
end

function Client.onState(fn)
	stateFn = fn
end

function Client.model(slot)
	return MODEL[slot + 1] or nil
end

function Client.stamp(slot)
	local s = STAMP[slot + 1]
	if s == nil or s < 0 then
		return nil
	end
	return s
end

function Client.pose(slot)
	local j = slot + 1
	return RX[j], RY[j], RZ[j], RQX[j], RQY[j], RQZ[j], RQW[j]
end

function Client.slots()
	return ACT
end

function Client.setStats(on)
	statsOn = on == true
	cfg.stats = statsOn
end

function Client.lastTick(slot)
	if not LT or type(slot) ~= "number" then
		return nil
	end
	local t = LT[slot + 1]
	if t == nil or t < 0 then
		return nil
	end
	return t
end

function Client.serverTime(at)
	return (at or os.clock()) + offset
end

function Client.renderTime()
	return os.clock() - D
end

function Client.viewTime(at, slot)
	if vN == 0 then
		return nil
	end
	local i = vN % VIEW + 1
	if at then
		local n = 0
		while VC[i] > at do
			n += 1
			if n >= math.min(vN, VIEW) then
				return nil
			end
			i = (i - 2) % VIEW + 1
		end
	end
	local t = VR[i]
	if slot then
		local a = AH[slot + 1]
		if a == nil then
			return nil
		end
		t += a - EXD[slot + 1]
	end
	return t
end

function Client.attach(slot, model, part)
	local j = slot + 1
	if not cap or j < 1 or j > cap or not part then
		return
	end
	if MODEL[j] and not (ATT[j] and PART[j] == part) then
		releaseModel(slot)
	end
	if not ATT[j] then
		ANC[j] = part.Anchored
	end
	ATT[j] = true
	MODEL[j] = model
	PART[j] = part
	SLOTOF[model] = slot
	PAR[j] = model.Parent
	HID[j] = false
	if not PAU[j] then
		part.Anchored = true
	end
	rebuildActive()
end

function Client.detach(slot)
	local j = slot + 1
	if not ATT[j] then
		return
	end
	if PART[j] then
		PART[j].Anchored = ANC[j]
	end
	if MODEL[j] then
		SLOTOF[MODEL[j]] = nil
	end
	MODEL[j] = false
	PART[j] = false
	ATT[j] = false
	rebuildActive()
end

function Client.setPaused(slot, paused)
	local j = slot + 1
	if PAU[j] == nil then
		return
	end
	PAU[j] = paused == true
	if ATT[j] and PART[j] then
		PART[j].Anchored = if PAU[j] then ANC[j] else true
	end
	rebuildActive()
end

function Client.clear(slot)
	local j = slot + 1
	if not LT or LT[j] == nil then
		return
	end
	FLR[j] = LT[j]
	STAMP[j] = -1
end

function Client.setDelay(slot, extra)
	if EXD[slot + 1] ~= nil then
		EXD[slot + 1] = math.max(0, extra or 0)
	end
end

function Client.misc(slot)
	local m = MISCL[slot + 1]
	if m == nil or m < 0 then
		return nil
	end
	return m
end

function Client.culled(slot)
	return CUL[slot + 1] ~= false and CUL[slot + 1] ~= nil
end

function Client.timing()
	return D + offset, target + offset, lm + offset, ldev, offset, rate
end

function Client.tag(slot)
	return TAGS[slot + 1]
end

function Client.slotOfModel(model)
	return SLOTOF[model]
end

return Client
