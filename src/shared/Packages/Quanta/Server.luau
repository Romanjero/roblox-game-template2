--!native
--!optimize 2
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Codec = require(script.Parent.Codec)
local Fields = require(script.Parent.Fields)
local Remotes = require(script.Parent.Remotes)

local writeFull = Codec.writeFull
local writeDelta = Codec.writeDelta
local writePrefix = Codec.writePrefix
local writeBody = Codec.writeBody
local copyBits = Codec.copyBits
local canon = Codec.canon
local packCF = Codec.packCF
local encodeTick = Codec.encodeTick
local encodeTick0 = Codec.encodeTick0
local encodeRows = Codec.encodeRows
local pose = Codec.pose
local extrap = Codec.extrap
local extrapR = Codec.extrapR

local RING = 64
local WINDOW = 32
local STRIDE = Codec.STRIDE
local TU = Codec.TUNITS
local PS = Codec.POS_SCALE
local MAXREC = 1024
local MISC_MASK = 2 ^ Codec.MISC_BITS
local MOVE = Enum.BulkMoveMode.FireCFrameChanged

local Server = {
	cfg = {
		rate = Codec.RATE,
		slots = 128,
		budget = 900,
		near = 150,
		mid = 400,
		far = 1000,
		simulateLoss = 0,
		stats = false,
		reuseDelay = 3,
		pool = true,
		focus = nil,
		shareSlack = 9,
		shareMin = 3,
		ownerSkip = false,
		cullEvents = false,
		cullMargin = 1.1,
	},
	stats = {
		cpu = 0,
		bytes = 0,
		packets = 0,
		ticks = 0,
		records = 0,
		keyframes = 0,
		deferred = 0,
		acks = 0,
		fast = 0,
		uni = 0,
	},
}

local cfg = Server.cfg
local stats = Server.stats

local rate, cap
local t0 = 0
local started = false
local statsOn = false
local conns = {}
local remotes

local H, HT, TT, TTT
local BODY, CKEY, CBITS, KT, K1, KC
local HC = {}
local NSH = 0
local SHH, SHN, SHS, SHO = {}, {}, {}, {}
local ACCSZ = table.create(MAXREC, 0)
local CUR = 0
local BODYSZ = 48
local GA = buffer.create(2 * STRIDE)
local KEY, KIND, TAG, SRC, CF, VX, VY, VZ, LX, LY, LZ, LTM, SETN, MISC, USED, FREEAT
local GCF, GV, CIX, MB, SZB, GLS
local PAUSED, OWN, DIV, PRW, ROOT, RWT, TSH, RULE, LIVE, LIVET
local NDIV = 0
local SHON = false
local RWP, RWC, RWO, RWM = {}, {}, {}, {}
local AV = 0
local GSUM = 0
local GLT = -1
local MAXS = 0
local AGEC = table.create(32, 0)
local ANCA = table.create(32, 0)
local SHC, SHCN, SHKY, SHF, SHOUT, SHPOOL = {}, {}, {}, {}, {}, {}
local ACT = {}
local NACT = 0
local slotOf = {}
local clients = {}
local clientList = {}
local PKT = buffer.create(4096)
local POOL = {}
local SORT = {}
local SORTPR
local lastT = -1
local tickHook

local function byPriority(a, b)
	return SORTPR[a + 1] > SORTPR[b + 1]
end

local function rebuildActive()
	table.clear(ACT)
	NACT = 0
	AV += 1
	GSUM = 0
	MAXS = 0
	for s = 0, cap - 1 do
		if USED[s + 1] and not PAUSED[s + 1] then
			NACT += 1
			ACT[NACT] = s
			GSUM += GLS[s + 1]
			MAXS = s + 1
		end
	end
end

local function newClient(player)
	local n = cap * RING
	local RK = buffer.create(n)
	local nown = 0
	for j = 1, cap do
		if OWN[j] == player then
			nown += 1
		end
	end
	local HID = table.create(cap, false)
	local nhid = 0
	for j = 1, cap do
		local r = RULE[j]
		if r and r(player) == false then
			HID[j] = true
			nhid += 1
		end
	end
	return {
		player = player,
		nown = nown,
		HID = HID,
		nhid = nhid,
		bytes = 0,
		CUL = table.create(cap, false),
		RK = RK,
		RKS = table.create(RING, RK),
		RTAG = table.create(RING, -1),
		ACKT = table.create(RING, -1),
		UNI = table.create(RING, -1),
		UAV = table.create(RING, -1),
		d0 = 0,
		uni = false,
		flat = false,
		anc = -1,
		AT = table.create(cap, -1),
		PR = table.create(cap, 0),
		KS = table.create(cap, 0),
		CAND = table.create(MAXREC, 0),
		SIG = table.create(MAXREC, 0),
		nc = 0,
		hash = 0,
		SQT = table.create(64, -1),
		SQN = table.create(64, -1),
		SQA = table.create(64, true),
		seq = 0,
		lastAck = -1,
		af = -1,
		am = 0,
	}
end

local function focusOf(c)
	local f = cfg.focus
	if f then
		local p = f(c.player)
		if p then
			return p.X, p.Y, p.Z
		end
		return nil
	end
	local ch = c.player.Character
	local pp = ch and ch.PrimaryPart
	if pp then
		local p = pp.Position
		return p.X, p.Y, p.Z
	end
	return nil
end

local function sample(T, now)
	local ti = T % RING
	for i = 1, NACT do
		local s = ACT[i]
		local j = s + 1
		local src = SRC[j]
		local cf, vx, vy, vz
		if src then
			cf = src.CFrame
			if src.Anchored then
				local px, py, pz = cf.X, cf.Y, cf.Z
				local lt = LTM[j]
				if lt >= 0 and now > lt then
					local inv = 1 / (now - lt)
					vx, vy, vz = (px - LX[j]) * inv, (py - LY[j]) * inv, (pz - LZ[j]) * inv
				else
					vx, vy, vz = 0, 0, 0
				end
				LX[j], LY[j], LZ[j], LTM[j] = px, py, pz, now
			else
				local v = src.AssemblyLinearVelocity
				vx, vy, vz = v.X, v.Y, v.Z
			end
		else
			cf = CF[j]
			if SETN[j] then
				vx, vy, vz = VX[j], VY[j], VZ[j]
				SETN[j] = false
			else
				vx, vy, vz = 0, 0, 0
			end
		end
		local h = s * RING + ti
		packCF(H, h * STRIDE, cf, vx, vy, vz, MISC[j])
		HT[h + 1] = T
	end
end

local function baseOf(c, s, j, T)
	local RKS, ACKT, AT = c.RKS, c.ACKT, c.AT
	local lo = T - WINDOW + 1
	local a0 = AT[j]
	if a0 > lo then
		lo = a0
	end
	for t = c.lastAck, lo, -1 do
		local r = t % RING
		if ACKT[r + 1] == t and buffer.readu8(RKS[r + 1], r * cap + s) > 0 then
			AT[j] = t
			return t
		end
	end
	return -1
end

local function selectClient(c, T, multi, ci, tci)
	local PR, KS, CAND = c.PR, c.KS, c.CAND
	local fx, fy, fz = focusOf(c)
	local ncand = 0
	local nk = 0
	local own = if c.nown > 0 and (not SHON or cfg.ownerSkip) then c.player else nil
	local hid = if c.nhid > 0 then c.HID else nil
	local flat = multi and not fx and not own and not hid and NDIV == 0 and NACT <= MAXREC and 8 + GSUM <= cfg.budget
	c.flat = flat
	c.uni = false
	if flat then
		ncand = NACT
	else
		local n1, n2, n3 = cfg.near * cfg.near, cfg.mid * cfg.mid, cfg.far * cfg.far
		local CUL = if cfg.cullEvents and fx then c.CUL else nil
		local n4 = n3 * cfg.cullMargin * cfg.cullMargin
		local est = 8
		for i = 1, NACT do
			local s = ACT[i]
			local j = s + 1
			if NDIV > 0 then
				local dv = DIV[j]
				if dv > 1 and T % dv ~= s % dv then
					continue
				end
			end
			if own and OWN[j] == own then
				continue
			end
			if hid and hid[j] then
				continue
			end
			local w, k = PRW[j], 0
			if fx and HT[s * RING + ci + 1] == tci then
				local so = (s * RING + ci) * STRIDE
				local dx = buffer.readi32(H, so) / PS - fx
				local dy = buffer.readi32(H, so + 4) / PS - fy
				local dz = buffer.readi32(H, so + 8) / PS - fz
				local d2 = dx * dx + dy * dy + dz * dz
				if d2 < n1 then
					k = 0
				elseif d2 < n2 then
					w, k = w * 0.5, 1
				elseif d2 < n3 then
					w, k = w * 0.25, 2
				else
					w = 0
				end
				if CUL then
					if CUL[j] then
						if d2 < n3 then
							CUL[j] = false
							remotes.Cull:FireClient(c.player, s, false)
						else
							w = 0
						end
					elseif w == 0 then
						if d2 >= n4 then
							CUL[j] = true
							remotes.Cull:FireClient(c.player, s, true)
						else
							w, k = PRW[j] * 0.25, 2
						end
					end
				end
			end
			if w > 0 then
				local p = PR[j] + w
				PR[j] = p
				if p >= 1 and ncand < MAXREC then
					ncand += 1
					CAND[ncand] = s
					KS[j] = k
					est += GLS[j]
					if k > 0 then
						nk += 1
					end
				end
			end
		end
		if ncand == 0 then
			c.nc = 0
			return
		end
		local budget = cfg.budget
		if est > budget then
			table.clear(SORT)
			for i = 1, ncand do
				SORT[i] = CAND[i]
			end
			SORTPR = PR
			table.sort(SORT, byPriority)
			local sum, m = 8, 0
			for i = 1, ncand do
				local sz = GLS[SORT[i] + 1]
				if sum + sz > budget and m > 0 then
					break
				end
				sum += sz
				m += 1
			end
			for i = m + 1, ncand do
				SORT[i] = nil
			end
			table.sort(SORT)
			for i = 1, m do
				CAND[i] = SORT[i]
			end
			if statsOn then
				stats.deferred += ncand - m
			end
			ncand = m
			nk += 1
		end
	end
	c.nc = ncand
	if multi then
		local RKS, SIG = c.RKS, c.SIG
		local la = c.lastAck
		local bt = -1
		local cm = c.anc
		if cm >= 0 and la >= cm and c.ACKT[cm % RING + 1] == cm then
			bt = cm
		elseif la >= 0 and T > la and T - la < WINDOW then
			bt = la
		end
		local d0 = if bt >= 0 then T - bt else 0
		c.d0 = d0
		if bt >= 0 and nk == 0 and ncand == NACT then
			local r = bt % RING + 1
			if c.UNI[r] == bt and c.UAV[r] == AV then
				c.uni = true
				local h = -1 - d0
				c.hash = h
				HC[h] = (HC[h] or 0) + 1
				return
			end
		end
		if flat then
			table.move(ACT, 1, NACT, 1, CAND)
		end
		local mrow = (bt % RING) * cap
		local MR = RKS[bt % RING + 1]
		local h = ncand + d0 * 4096
		for i = 1, ncand do
			local s = CAND[i]
			local j = s + 1
			local key = 0
			local e = mrow + s
			local kr = if bt >= 0 then buffer.readu8(MR, e) else 0
			if kr > 0 then
				key = d0 * 16 + kr * 4 - 4 + (if flat then 0 else KS[j])
			else
				local a = baseOf(c, s, j, T)
				if a >= 0 and a < T then
					local r = a % RING
					key = (T - a) * 16 + buffer.readu8(RKS[r + 1], r * cap + s) * 4 - 4 + (if flat then 0 else KS[j])
				end
			end
			if key > 0 then
				if KT[j] ~= T then
					KT[j] = T
					K1[j] = key
					KC[j] = 1
				elseif K1[j] == key then
					KC[j] += 1
				end
			end
			local sg = s * 1024 + key
			SIG[i] = sg
			h = bit32.bxor(bit32.lrotate(h, 7), sg)
		end
		c.hash = h
		HC[h] = (HC[h] or 0) + 1
	end
end

local function pooled(off)
	if cfg.pool then
		local out = POOL[off]
		if not out then
			out = buffer.create(off)
			POOL[off] = out
		end
		return out
	end
	return buffer.create(off)
end

local function emitClient(c, T, st, toff, multi)
	local ncand = c.nc
	if ncand == 0 then
		return
	end
	local PR, RK, CAND, SIG = c.PR, c.RK, c.CAND, c.SIG
	local RKS = c.RKS
	local seq = c.seq
	local q = seq % 64
	local d0 = c.d0
	local ti = T % RING
	local row = ti * cap
	local uni = c.uni
	local count = 0
	local keys = 0
	local full = false
	local out, off
	local hash = c.hash
	local share = multi and HC[hash] > 1
	local hit = 0
	if share then
		for e = 1, NSH do
			if SHH[e] == hash and SHN[e] == ncand + d0 * 65536 then
				if uni then
					hit = e
					break
				end
				local ES = SHS[e]
				local same = true
				for i = 1, ncand do
					if ES[i] ~= SIG[i] then
						same = false
						break
					end
				end
				if same then
					hit = e
					break
				end
			end
		end
	end
	if hit > 0 then
		local L = SHC[hit]
		count = SHCN[hit]
		keys = SHKY[hit]
		full = SHF[hit]
		local LR = L.RK
		RKS[ti + 1] = LR
		local flat = c.flat
		if not flat or count < ncand then
			for i = 1, NACT do
				local s = ACT[i]
				if buffer.readu8(LR, row + s) > 0 then
					if not flat then
						PR[s + 1] = 0
					end
				elseif flat then
					PR[s + 1] += 1
				end
			end
			if statsOn then
				stats.deferred += ncand - count
			end
		end
		off = SHO[hit]
		out = SHOUT[hit]
		buffer.writeu16(out, 0, seq % 65536)
	else
		local budget = cfg.budget
		local b = PKT
		local acc, n = 0, 0
		off = 8
		RKS[ti + 1] = RK
		local flat = c.flat
		if uni then
			local bi = (T - d0) % RING
			off, acc, n, count = encodeRows(b, off, acc, n, H, RING, ti, bi, st - TT[bi + 1], NACT, ACT, d0, budget, SZB)
			full = count == NACT
			local fresh = GLT ~= T
			GLT = T
			if full then
				buffer.fill(RK, row, 1, MAXS)
				if fresh or not flat then
					for i = 1, NACT do
						local s = ACT[i]
						PR[s + 1] = 0
						if fresh then
							local v = buffer.readu16(SZB, i * 2 - 2) / 8
							GSUM += v - GLS[s + 1]
							GLS[s + 1] = v
						end
					end
				end
			else
				buffer.fill(RK, row, 0, MAXS)
				for i = 1, NACT do
					local bits = buffer.readu16(SZB, i * 2 - 2)
					local s = ACT[i]
					if bits > 0 then
						buffer.writeu8(RK, row + s, 1)
						PR[s + 1] = 0
						local v = bits / 8
						GSUM += v - GLS[s + 1]
						GLS[s + 1] = v
					elseif flat then
						PR[s + 1] += 1
					end
				end
			end
			if statsOn then
				stats.deferred += ncand - count
				stats.uni += 1
			end
		else
			buffer.fill(RK, row, 0, MAXS)
			local prev = -1
			local nkk = 0
			for i = 1, ncand do
				local s = CAND[i]
				local j = s + 1
				local base = s * RING
				local so = (base + ti) * STRIDE
				local key = SIG[i] % 1024
				local d = key // 16
				local o0, a0, n0 = off, acc, n
				local k = 0
				if d == 0 then
					off, acc, n = writeFull(b, off, acc, n, s - prev - 1, d0, H, so)
				else
					k = key % 4
					local kb = (key // 4) % 4
					local bi = (T - d) % RING
					local bo = (base + bi) * STRIDE
					if multi and KC[j] > HC[hash] and KT[j] == T and K1[j] == key then
						off, acc, n = writePrefix(b, off, acc, n, s - prev - 1, d, d0)
						local bb = s * BODYSZ
						local ck = T * 1024 + key
						if CKEY[j] ~= ck then
							local bo2, ba, bn = writeBody(BODY, bb, 0, 0, H, so, H, bo, kb, st - TT[bi + 1], k)
							if bn > 0 then
								buffer.writeu32(BODY, bo2, ba)
							end
							CKEY[j] = ck
							CBITS[j] = (bo2 - bb) * 8 + bn
						end
						off, acc, n = copyBits(b, off, acc, n, BODY, bb * 8, CBITS[j])
					else
						off, acc, n = writeDelta(b, off, acc, n, s - prev - 1, d, d0, H, so, H, bo, kb, st - TT[bi + 1], k)
					end
				end
				if off + (n + 7) // 8 > budget then
					off, acc, n = o0, a0, n0
					if flat then
						PR[j] += 1
					end
					if statsOn then
						stats.deferred += 1
					end
				else
					buffer.writeu8(RK, row + s, k + 1)
					count += 1
					prev = s
					PR[j] = 0
					local v = ((off - o0) * 8 + n - n0) / 8
					GSUM += v - GLS[j]
					GLS[j] = v
					if d == 0 then
						keys += 1
					end
					if k > 0 then
						nkk += 1
					end
				end
			end
			full = count == NACT and nkk == 0
		end
		if count == 0 then
			return
		end
		if n > 0 then
			buffer.writeu32(b, off, acc)
			off += (n + 7) // 8
		end
		buffer.writeu16(b, 0, seq % 65536)
		buffer.writeu16(b, 2, T % 65536)
		buffer.writeu16(b, 4, toff)
		buffer.writeu16(b, 6, count + d0 * 2048)
		if share then
			NSH += 1
			local e = NSH
			local pk = e * 4096 + off
			out = if cfg.pool then SHPOOL[pk] else nil
			if not out then
				out = buffer.create(off)
				if cfg.pool then
					SHPOOL[pk] = out
				end
			end
			buffer.copy(out, 0, b, 0, off)
			SHOUT[e] = out
			SHH[e] = hash
			SHN[e] = ncand + d0 * 65536
			local ES = SHS[e]
			if not ES then
				ES = table.create(MAXREC, 0)
				SHS[e] = ES
			end
			if not uni then
				table.move(SIG, 1, ncand, 1, ES)
			end
			SHO[e] = off
			SHC[e] = c
			SHCN[e] = count
			SHKY[e] = keys
			SHF[e] = full
		else
			out = pooled(off)
			buffer.copy(out, 0, b, 0, off)
		end
	end
	local qi = q + 1
	c.SQT[qi] = T
	c.SQN[qi] = seq
	c.SQA[qi] = false
	c.UNI[ti + 1] = if full then T else -1
	c.UAV[ti + 1] = AV
	c.RTAG[ti + 1] = T
	c.seq = seq + 1
	c.bytes += off
	remotes.Snap:FireClient(c.player, out)
	if statsOn then
		stats.bytes += off
		stats.packets += 1
		stats.records += count
		stats.keyframes += keys
	end
end

local function batchClient(c, T, st, toff, now)
	local ncand = c.nc
	local PR, RK, KS, CAND = c.PR, c.RK, c.KS, c.CAND
	local RKS = c.RKS
	local seq = c.seq
	local q = seq % 64
	local d0 = 0
	local la = c.lastAck
	if la >= 0 and T > la and T - la < WINDOW then
		d0 = T - la
	end
	local ti = T % RING
	local row = ti * cap
	local lrow = (la % RING) * cap
	buffer.fill(RK, row, 0, MAXS)
	RKS[ti + 1] = RK
	c.RTAG[ti + 1] = T
	local LRK = RKS[la % RING + 1]
	local common = true
	local nk = 0
	local ci = 1
	local nx = if ncand > 0 then CAND[1] else -1
	for i = 1, NACT do
		local s = ACT[i]
		local j = s + 1
		local src = SRC[j]
		local cf, vx, vy, vz
		if src then
			cf = src.CFrame
			if src.Anchored then
				local px, py, pz = cf.X, cf.Y, cf.Z
				local lt = LTM[j]
				if lt >= 0 and now > lt then
					local inv = 1 / (now - lt)
					vx, vy, vz = (px - LX[j]) * inv, (py - LY[j]) * inv, (pz - LZ[j]) * inv
				else
					vx, vy, vz = 0, 0, 0
				end
				LX[j], LY[j], LZ[j], LTM[j] = px, py, pz, now
			else
				local v = src.AssemblyLinearVelocity
				vx, vy, vz = v.X, v.Y, v.Z
			end
		else
			cf = CF[j]
			if SETN[j] then
				vx, vy, vz = VX[j], VY[j], VZ[j]
				SETN[j] = false
			else
				vx, vy, vz = 0, 0, 0
			end
		end
		GCF[j] = cf
		local v3 = s * 3
		GV[v3 + 1], GV[v3 + 2], GV[v3 + 3] = vx, vy, vz
		local base = s * RING
		HT[base + ti + 1] = T
		local meta = 0
		if s == nx then
			CIX[ci] = i
			ci += 1
			nx = if ci <= ncand then CAND[ci] else -1
			local a = la
			if d0 == 0 or buffer.readu8(LRK, lrow + s) == 0 then
				a = baseOf(c, s, j, T)
			end
			local d = 0
			if a >= 0 then
				d = T - a
				if d <= 0 or d >= WINDOW then
					d = 0
				end
			end
			if d == 0 then
				meta = 1
				common = false
			else
				local bi = a % RING
				local kb = buffer.readu8(RKS[bi + 1], bi * cap + s) - 1
				local k = KS[j]
				if k > 0 then
					nk += 1
				end
				meta = 1 + d * 2 + bi * 64 + kb * 4096 + k * 16384
				if d ~= d0 or kb ~= 0 or k ~= 0 then
					common = false
				end
			end
		end
		buffer.writeu32(MB, i * 4 - 4, meta)
	end
	local budget = cfg.budget
	local b = PKT
	local off, acc, n
	if common and ncand > 0 then
		local bi = (T - d0) % RING
		off, acc, n = encodeTick0(b, 8, 0, 0, H, RING, ti, bi, st - TT[bi + 1], NACT, ACT, GCF, GV, 1, MISC, MB, d0, budget, SZB)
		if statsOn then
			stats.fast += 1
		end
	else
		off, acc, n = encodeTick(b, 8, 0, 0, H, RING, ti, NACT, ACT, GCF, GV, 1, MISC, MB, TT, st, d0, budget, SZB)
	end
	local count = 0
	local keys = 0
	for m = 1, ncand do
		local i = CIX[m]
		local s = ACT[i]
		local j = s + 1
		local bits = buffer.readu16(SZB, i * 2 - 2)
		if bits == 0 then
			if statsOn then
				stats.deferred += 1
			end
		else
			local meta = buffer.readu32(MB, i * 4 - 4)
			buffer.writeu8(RK, row + s, bit32.extract(meta, 14, 2) + 1)
			count += 1
			PR[j] = 0
			local v = bits / 8
			GSUM += v - GLS[j]
			GLS[j] = v
			if meta == 1 then
				keys += 1
			end
		end
	end
	if count == 0 then
		return
	end
	if n > 0 then
		buffer.writeu32(b, off, acc)
		off += (n + 7) // 8
	end
	buffer.writeu16(b, 0, seq % 65536)
	buffer.writeu16(b, 2, T % 65536)
	buffer.writeu16(b, 4, toff)
	buffer.writeu16(b, 6, count + d0 * 2048)
	local out = pooled(off)
	buffer.copy(out, 0, b, 0, off)
	local qi = q + 1
	c.SQT[qi] = T
	c.SQN[qi] = seq
	c.SQA[qi] = false
	c.UNI[ti + 1] = if count == NACT and nk == 0 then T else -1
	c.UAV[ti + 1] = AV
	c.seq = seq + 1
	c.bytes += off
	remotes.Snap:FireClient(c.player, out)
	if statsOn then
		stats.bytes += off
		stats.packets += 1
		stats.records += count
		stats.keyframes += keys
	end
end

local function tick()
	local now = os.clock()
	local T = (now - t0) * rate // 1
	if T <= lastT then
		return
	end
	local pT = lastT
	lastT = T
	if tickHook then
		tickHook(T)
	end
	local nominal = (T * TU) // rate
	local toff = math.clamp(math.round((now - t0) * TU) - nominal, 0, 65535)
	local st = nominal + toff
	local ti = T % RING + 1
	TT[ti] = st
	TTT[ti] = T
	CUR = T % RING
	local nc = #clientList
	if nc == 1 then
		local c = clientList[1]
		selectClient(c, T, false, if pT >= 0 then pT % RING else 0, pT)
		batchClient(c, T, st, toff, now)
	else
		sample(T, now)
	end
	SHON = false
	if nc > 1 then
		local slack = cfg.shareSlack
		SHON = slack >= 0 and nc >= cfg.shareMin
		if SHON then
			for x = 1, WINDOW do
				AGEC[x] = 0
			end
			for i = 1, nc do
				local la = clientList[i].lastAck
				if la >= 0 and T - la < WINDOW then
					AGEC[T - la] += 1
				end
			end
			local x = 1
			while x < WINDOW do
				if AGEC[x] > 0 then
					local top = math.min(x + slack, WINDOW - 1)
					local hi = x
					for y = x, top do
						if AGEC[y] > 0 then
							hi = y
						end
					end
					for y = x, top do
						ANCA[y] = hi
					end
					x = top + 1
				else
					x += 1
				end
			end
			for i = 1, nc do
				local c = clientList[i]
				local la = c.lastAck
				c.anc = if la >= 0 and T - la < WINDOW then T - ANCA[T - la] else -1
			end
		else
			for i = 1, nc do
				clientList[i].anc = -1
			end
		end
		table.clear(HC)
		NSH = 0
		for i = 1, nc do
			selectClient(clientList[i], T, true, CUR, T)
		end
		for i = 1, nc do
			emitClient(clientList[i], T, st, toff, true)
		end
	end
	if statsOn then
		stats.ticks += 1
		stats.cpu += os.clock() - now
	end
end

local function onAck(player, b)
	local c0 = os.clock()
	local c = clients[player]
	if not c or typeof(b) ~= "buffer" or buffer.len(b) < 6 then
		return
	end
	local da = cfg.simulateLoss
	if da > 0 and math.random() < da then
		return
	end
	local s16 = buffer.readu16(b, 0)
	local mask = buffer.readu32(b, 2)
	local last = c.seq - 1
	if last < 0 then
		return
	end
	local full = last - (last - s16) % 65536
	local SQT, SQN, SQA, ACKT = c.SQT, c.SQN, c.SQA, c.ACKT
	local la = c.lastAck
	local af = c.af
	local sh = full - af
	local rem = mask
	local i = 0
	local go = true
	if sh >= 0 then
		local kn = 0
		if sh == 0 then
			kn = c.am
		elseif sh <= 32 then
			kn = bit32.bor(bit32.lshift(c.am, sh), bit32.lshift(1, sh - 1))
		end
		rem = bit32.band(mask, bit32.bnot(kn))
		c.af = full
		c.am = bit32.bor(kn, mask)
		if sh == 0 then
			if rem == 0 then
				go = false
			else
				i = bit32.countrz(rem) + 1
				rem = bit32.band(rem, rem - 1)
			end
		end
	end
	while go do
		local sq = full - i
		if sq < 0 then
			break
		end
		local qi = sq % 64 + 1
		if SQN[qi] == sq and not SQA[qi] then
			SQA[qi] = true
			local t = SQT[qi]
			ACKT[t % RING + 1] = t
			if t > la then
				la = t
			end
		end
		if rem == 0 then
			break
		end
		i = bit32.countrz(rem) + 1
		rem = bit32.band(rem, rem - 1)
	end
	c.lastAck = la
	if statsOn then
		stats.acks += 1
		stats.cpu += os.clock() - c0
	end
end

local function sendInit(player)
	local list = {}
	for i = 1, NACT do
		local s = ACT[i]
		table.insert(list, { s, KIND[s + 1], TAG[s + 1] })
	end
	remotes.Init:FireClient(player, rate, cap, list, Codec.MISC_BITS)
end

local function onReady(player)
	if clients[player] then
		return
	end
	local c = newClient(player)
	sendInit(player)
	clients[player] = c
	table.insert(clientList, c)
	if c.nhid > 0 then
		for j = 1, cap do
			if c.HID[j] then
				remotes.Cull:FireClient(player, j - 1, true)
			end
		end
	end
end

local function onLeave(player)
	local c = clients[player]
	if not c then
		return
	end
	clients[player] = nil
	local i = table.find(clientList, c)
	if i then
		table.remove(clientList, i)
	end
	local RK = c.RK
	for _, o in clientList do
		local RKS = o.RKS
		for r = 1, RING do
			if RKS[r] == RK then
				buffer.copy(o.RK, (r - 1) * cap, RK, (r - 1) * cap, cap)
				RKS[r] = o.RK
			end
		end
	end
	for e = 1, #SHC do
		if SHC[e] == c then
			SHC[e] = false
		end
	end
end

function Server.start()
	if started then
		return
	end
	started = true
	statsOn = cfg.stats == true
	rate = cfg.rate
	cap = cfg.slots
	t0 = os.clock()
	H = buffer.create(cap * RING * STRIDE)
	BODY = buffer.create(cap * BODYSZ + 8)
	CKEY = table.create(cap, -1)
	CBITS = table.create(cap, 0)
	KT = table.create(cap, -1)
	K1 = table.create(cap, -1)
	KC = table.create(cap, 0)
	HT = table.create(cap * RING, -1)
	TT = table.create(RING, 0)
	TTT = table.create(RING, -1)
	KEY = table.create(cap, false)
	KIND = table.create(cap, "")
	TAG = table.create(cap, false)
	SRC = table.create(cap, false)
	CF = table.create(cap, CFrame.identity)
	VX = table.create(cap, 0)
	VY = table.create(cap, 0)
	VZ = table.create(cap, 0)
	LX = table.create(cap, 0)
	LY = table.create(cap, 0)
	LZ = table.create(cap, 0)
	LTM = table.create(cap, -1)
	SETN = table.create(cap, false)
	MISC = table.create(cap, 0)
	GCF = table.create(cap, CFrame.identity)
	GV = table.create(cap * 3, 0)
	CIX = table.create(cap, 0)
	MB = buffer.create(cap * 4)
	SZB = buffer.create(cap * 2)
	GLS = table.create(cap, 20)
	USED = table.create(cap, false)
	FREEAT = table.create(cap, -math.huge)
	PAUSED = table.create(cap, false)
	OWN = table.create(cap, false)
	DIV = table.create(cap, 1)
	PRW = table.create(cap, 1)
	ROOT = table.create(cap, false)
	RWT = table.create(cap, false)
	RULE = table.create(cap, false)
	TSH = table.create(cap, 0)
	LIVE = table.create(cap, false)
	LIVET = table.create(cap, 0)
	NDIV = 0
	MISC_MASK = 2 ^ Codec.MISC_BITS
	remotes = Remotes.get()
	table.insert(conns, remotes.Ack.OnServerEvent:Connect(onAck))
	table.insert(conns, remotes.Ready.OnServerEvent:Connect(onReady))
	table.insert(conns, remotes.Ping.OnServerEvent:Connect(function(player, b)
		if typeof(b) ~= "buffer" or buffer.len(b) < 8 then
			return
		end
		local r = buffer.create(16)
		buffer.writef64(r, 0, buffer.readf64(b, 0))
		buffer.writef64(r, 8, os.clock() - t0)
		remotes.Ping:FireClient(player, r)
	end))
	table.insert(conns, Players.PlayerRemoving:Connect(onLeave))
	table.insert(conns, RunService.PostSimulation:Connect(tick))
end

function Server.destroy()
	if not started then
		return
	end
	for _, cn in conns do
		cn:Disconnect()
	end
	table.clear(conns)
	for key in slotOf do
		Server.unregister(key)
	end
	table.clear(clients)
	table.clear(clientList)
	table.clear(ACT)
	table.clear(POOL)
	table.clear(SHC)
	table.clear(SHOUT)
	table.clear(SHPOOL)
	table.clear(SHS)
	NACT = 0
	lastT = -1
	tickHook = nil
	started = false
end

function Server.register(key, kind, source, tag)
	if not started then
		Server.start()
	end
	if slotOf[key] then
		return slotOf[key]
	end
	local now = os.clock()
	local slot
	for s = 0, cap - 1 do
		if not USED[s + 1] and now - FREEAT[s + 1] >= cfg.reuseDelay then
			slot = s
			break
		end
	end
	if not slot then
		error("Quanta: no free slots")
	end
	local j = slot + 1
	local part = source
	if typeof(source) == "Instance" and source:IsA("Model") then
		part = source.PrimaryPart
	end
	USED[j] = true
	KEY[j] = key
	KIND[j] = kind or ""
	TAG[j] = tag or false
	SRC[j] = part or false
	ROOT[j] = source or false
	RWT[j] = part or false
	TSH[j] = 0
	LIVE[j] = false
	PAUSED[j] = false
	PRW[j] = 1
	GLS[j] = 20
	CF[j] = if part then part.CFrame else CFrame.identity
	VX[j], VY[j], VZ[j] = 0, 0, 0
	LTM[j] = -1
	SETN[j] = false
	MISC[j] = 0
	slotOf[key] = slot
	rebuildActive()
	for _, c in clientList do
		c.AT[j] = -1
		c.PR[j] = 1
		c.CUL[j] = false
		local RK = c.RK
		for r = 0, RING - 1 do
			buffer.writeu8(RK, r * cap + slot, 0)
		end
		remotes.Spawn:FireClient(c.player, slot, KIND[j], TAG[j])
	end
	return slot
end

function Server.unregister(key)
	local slot = slotOf[key]
	if not slot then
		return
	end
	local j = slot + 1
	slotOf[key] = nil
	USED[j] = false
	KEY[j] = false
	SRC[j] = false
	ROOT[j] = false
	RWT[j] = false
	TSH[j] = 0
	LIVE[j] = false
	PAUSED[j] = false
	RULE[j] = false
	Server.setOwner(slot, nil)
	Server.setDivisor(slot, 1)
	FREEAT[j] = os.clock()
	local base = slot * RING
	for r = 1, RING do
		HT[base + r] = -1
	end
	for _, c in clientList do
		c.AT[j] = -1
		c.PR[j] = 0
		c.CUL[j] = false
		if c.HID[j] then
			c.HID[j] = false
			c.nhid -= 1
		end
		local RK = c.RK
		for r = 0, RING - 1 do
			buffer.writeu8(RK, r * cap + slot, 0)
		end
		remotes.Despawn:FireClient(c.player, slot)
	end
	rebuildActive()
end

function Server.set(key, cf, vel)
	local s = slotOf[key]
	if not s then
		return
	end
	local j = s + 1
	CF[j] = cf
	SETN[j] = true
	if vel then
		VX[j], VY[j], VZ[j] = vel.X, vel.Y, vel.Z
		return
	end
	local now = os.clock()
	local px, py, pz = cf.X, cf.Y, cf.Z
	local lt = LTM[j]
	if lt >= 0 then
		if now > lt then
			local inv = 1 / (now - lt)
			VX[j], VY[j], VZ[j] = (px - LX[j]) * inv, (py - LY[j]) * inv, (pz - LZ[j]) * inv
		end
	end
	LX[j], LY[j], LZ[j], LTM[j] = px, py, pz, now
end

function Server.setState(key, misc)
	local s = slotOf[key]
	if s then
		MISC[s + 1] = misc % MISC_MASK
	end
end

function Server.setField(key, name, value)
	local s = slotOf[key]
	if s then
		MISC[s + 1] = Fields.put(MISC[s + 1], name, value)
	end
end

function Server.getField(key, name)
	local s = slotOf[key]
	if s then
		return Fields.get(MISC[s + 1], name)
	end
	return nil
end

local function resetSlot(slot)
	local j = slot + 1
	for _, c in clientList do
		c.AT[j] = -1
		local RK = c.RK
		for r = 0, RING - 1 do
			buffer.writeu8(RK, r * cap + slot, 0)
		end
	end
end

function Server.setPaused(slot, paused)
	local j = slot + 1
	if not started or not USED[j] or PAUSED[j] == (paused == true) then
		return
	end
	PAUSED[j] = paused == true
	if not paused then
		LTM[j] = -1
		resetSlot(slot)
	end
	rebuildActive()
end

function Server.clear(slot)
	local j = slot + 1
	if not started or not USED[j] then
		return
	end
	local base = slot * RING
	for r = 1, RING do
		HT[base + r] = -1
	end
	LTM[j] = -1
	SETN[j] = false
	resetSlot(slot)
	AV += 1
end

function Server.setOwner(slot, player)
	local j = slot + 1
	if not started then
		return
	end
	local old = OWN[j]
	local new = player or false
	if old == new then
		return
	end
	if old and clients[old] then
		clients[old].nown -= 1
	end
	OWN[j] = new
	if new and clients[new] then
		clients[new].nown += 1
	end
end

function Server.setDivisor(slot, k)
	local j = slot + 1
	if not started then
		return
	end
	k = math.clamp(2 ^ math.round(math.log(math.max(k, 1), 2)), 1, 8)
	local old = DIV[j]
	if old == k then
		return
	end
	if old > 1 then
		NDIV -= 1
	end
	if k > 1 then
		NDIV += 1
	end
	DIV[j] = k
end

function Server.setSource(slot, source, samp)
	local j = slot + 1
	if not USED[j] then
		return
	end
	local part = source
	if typeof(source) == "Instance" and source:IsA("Model") then
		part = source.PrimaryPart
	end
	ROOT[j] = source or false
	RWT[j] = part or false
	if samp ~= false and part then
		if SRC[j] ~= part then
			LTM[j] = -1
		end
		SRC[j] = part
		CF[j] = part.CFrame
	else
		SRC[j] = false
	end
end

local function compileRule(rule)
	if rule == nil or rule == false then
		return false
	end
	if type(rule) == "function" then
		return rule
	end
	if typeof(rule) == "Instance" then
		rule = { rule }
	end
	local set = {}
	local list = rule.include or rule.exclude or rule
	for _, p in list do
		set[p] = true
	end
	if rule.exclude then
		return function(p)
			return not set[p]
		end
	end
	return function(p)
		return set[p] == true
	end
end

function Server.setRule(slot, rule)
	local j = slot + 1
	if not started or not USED[j] then
		return
	end
	local fn = compileRule(rule)
	RULE[j] = fn
	for _, c in clientList do
		local hide = fn and fn(c.player) == false or false
		if hide ~= c.HID[j] then
			c.HID[j] = hide
			c.PR[j] = 0
			if hide then
				c.nhid += 1
			else
				c.nhid -= 1
				c.AT[j] = -1
				local RK = c.RK
				for r = 0, RING - 1 do
					buffer.writeu8(RK, r * cap + slot, 0)
				end
			end
			if not c.CUL[j] then
				remotes.Cull:FireClient(c.player, slot, hide)
			end
		end
	end
end

function Server.allows(slot, player)
	local c = clients[player]
	return c ~= nil and USED[slot + 1] == true and not c.HID[slot + 1]
end

function Server.setStats(on)
	statsOn = on == true
	cfg.stats = statsOn
end

function Server.setLive(slot, buf, t)
	local j = slot + 1
	if USED[j] then
		if typeof(buf) == "buffer" and buffer.len(buf) >= STRIDE and type(t) == "number" and t == t then
			LIVE[j] = buf
			LIVET[j] = t
		else
			LIVE[j] = false
		end
	end
end

function Server.setTimeShift(slot, sec)
	local j = slot + 1
	if USED[j] and type(sec) == "number" and sec == sec then
		TSH[j] = sec
	end
end

function Server.setPriority(slot, w)
	if started and slot >= 0 and slot < cap then
		PRW[slot + 1] = math.max(w, 0)
	end
end

function Server.clientInfo()
	local out = table.create(#clientList)
	for i, c in clientList do
		out[i] = { player = c.player, lastAck = c.lastAck, seq = c.seq, bytes = c.bytes }
	end
	return out
end

function Server.slotOf(key)
	return slotOf[key]
end

function Server.keyOf(slot)
	return KEY[slot + 1] or nil
end

function Server.onState(fn)
	tickHook = fn
end

function Server.GetAtSlot(s, stamp, player)
	if not started or type(s) ~= "number" or type(stamp) ~= "number" or s ~= s // 1 or s < 0 or s >= cap or stamp ~= stamp // 1 or stamp < 0 or stamp > 4503599627370495 then
		return nil
	end
	local tA = stamp // 1048576
	local gap = (stamp // 65536) % 16
	local a16 = stamp % 65536
	local ea = s * RING + tA % RING
	local tB = tA + gap
	local eb = s * RING + tB % RING
	if HT[ea + 1] ~= tA or (gap > 0 and HT[eb + 1] ~= tB) then
		return nil
	end
	local rot = gap == 0 and a16 >= 32768
	local tP = tA - 1
	local ep = s * RING + tP % RING
	if rot then
		a16 -= 32768
		rot = extrapR ~= nil and HT[ep + 1] == tP
	end
	local buf, oa, ob, op = H, ea * STRIDE, eb * STRIDE, ep * STRIDE
	local c = player and clients[player]
	if c then
		local RKS, RTAG = c.RKS, c.RTAG
		local ia, ib = tA % RING, tB % RING
		local ra, rb = ia * cap + s, ib * cap + s
		local fresh = tA > lastT - RING + 2
		local ka = if fresh and RTAG[ia + 1] == tA then buffer.readu8(RKS[ia + 1], ra) else 0
		local kb = if gap == 0 then 1 elseif fresh and RTAG[ib + 1] == tB then buffer.readu8(RKS[ib + 1], rb) else 0
		if ka > 0 and kb > 0 then
			canon(GA, 0, H, oa, ka - 1)
			if gap > 0 then
				canon(GA, STRIDE, H, ob, kb - 1)
			elseif rot then
				local ip = tP % RING
				local kp = if tP > lastT - RING + 2 and RTAG[ip + 1] == tP then buffer.readu8(RKS[ip + 1], ip * cap + s) else 0
				canon(GA, STRIDE, H, op, math.max(0, kp - 1))
			end
			buf, oa, ob, op = GA, 0, STRIDE, STRIDE
		end
	end
	if gap == 0 then
		if rot then
			local ia, ip = tA % RING + 1, tP % RING + 1
			if TTT[ia] == tA and TTT[ip] == tP then
				return extrapR(buf, oa, op, a16 / TU, (TT[ia] - TT[ip]) / TU)
			end
		end
		return extrap(buf, oa, a16 / TU)
	end
	local ia, ib = tA % RING + 1, tB % RING + 1
	if TTT[ia] ~= tA or TTT[ib] ~= tB then
		return nil
	end
	return pose(buf, oa, ob, a16 / 65536, (TT[ib] - TT[ia]) / TU)
end

function Server.GetAt(key, stamp, player)
	local s = slotOf[key]
	if not s then
		return nil
	end
	local x, y, z, qx, qy, qz, qw = Server.GetAtSlot(s, stamp, player)
	if not x then
		return nil
	end
	return CFrame.new(x, y, z, qx, qy, qz, qw)
end

local function findTick(s, tu)
	local T = lastT
	if T < 0 then
		return -1, -1
	end
	local base = s * RING
	local hi = math.min(T, tu * rate // TU + 1)
	local lo = math.max(T - RING + 2, hi - RING + 2)
	local a = -1
	for x = hi, lo, -1 do
		local r = x % RING + 1
		if TTT[r] == x and HT[base + r] == x and TT[r] <= tu then
			a = x
			break
		end
	end
	if a < 0 then
		return -1, -1
	end
	for x = a + 1, math.min(T, a + 15) do
		local r = x % RING + 1
		if TTT[r] == x and HT[base + r] == x then
			return a, x
		end
	end
	return a, -1
end

function Server.GetAtTimeSlot(s, t)
	if not started or type(s) ~= "number" or type(t) ~= "number" or s ~= s // 1 or s < 0 or s >= cap or t ~= t then
		return nil
	end
	local tu = (t + TSH[s + 1]) * TU
	local a, b = findTick(s, tu)
	if a < 0 then
		return nil
	end
	local ra = a % RING + 1
	local oa = (s * RING + ra - 1) * STRIDE
	if b < 0 then
		local lb = LIVE[s + 1]
		if lb then
			local lt = (LIVET[s + 1] + TSH[s + 1]) * TU
			if lt > TT[ra] and tu >= lt then
				return extrap(lb, 0, math.min(tu - lt, TU // 4) / TU)
			end
		end
		return extrap(H, oa, math.min(tu - TT[ra], TU // 4) / TU)
	end
	local rb = b % RING + 1
	local span = TT[rb] - TT[ra]
	return pose(H, oa, (s * RING + rb - 1) * STRIDE, (tu - TT[ra]) / span, span / TU)
end

function Server.GetAtTime(key, t)
	local s = slotOf[key]
	if not s then
		return nil
	end
	local x, y, z, qx, qy, qz, qw = Server.GetAtTimeSlot(s, t)
	if not x then
		return nil
	end
	return CFrame.new(x, y, z, qx, qy, qz, qw)
end

function Server.GetAtClock(key, clock)
	return Server.GetAtTime(key, clock - t0)
end

function Server.timeOfStamp(stamp)
	if not started or type(stamp) ~= "number" or stamp < 0 or stamp ~= stamp // 1 then
		return nil
	end
	local tA = stamp // 1048576
	local gap = (stamp // 65536) % 16
	local a16 = stamp % 65536
	local ra = tA % RING + 1
	if TTT[ra] ~= tA then
		return nil
	end
	if gap == 0 then
		return (TT[ra] + a16 % 32768) / TU
	end
	local rb = (tA + gap) % RING + 1
	if TTT[rb] ~= tA + gap then
		return nil
	end
	return (TT[ra] + a16 / 65536 * (TT[rb] - TT[ra])) / TU
end

function Server.clockToTime(clock)
	return clock - t0
end

function Server.rewind(player, at, fn, opts)
	local keys = opts and opts.keys
	local origin = opts and opts.origin
	local r2 = if opts and opts.radius then opts.radius * opts.radius else math.huge
	local time = opts and opts.time
	local skipOwn = not (opts and opts.includeOwn)
	local P, C, O, M = RWP, RWC, RWO, RWM
	local n, nm = 0, 0
	local function add(s)
		local j = s + 1
		local part = RWT[j]
		if not part or not USED[j] or PAUSED[j] or (skipOwn and player and OWN[j] == player) then
			return
		end
		local x, y, z, qx, qy, qz, qw
		if time then
			x, y, z, qx, qy, qz, qw = Server.GetAtTimeSlot(s, time)
		else
			x, y, z, qx, qy, qz, qw = Server.GetAtSlot(s, at, player)
		end
		if not x then
			return
		end
		if origin then
			local dx, dy, dz = x - origin.X, y - origin.Y, z - origin.Z
			if dx * dx + dy * dy + dz * dz > r2 then
				return
			end
		end
		local cf = CFrame.new(x, y, z, qx, qy, qz, qw)
		local root = ROOT[j]
		if root and root ~= part and root:IsA("Model") then
			nm += 1
			M[nm] = root
			O[nm] = root:GetPivot()
			root:PivotTo(cf * part.CFrame:ToObjectSpace(O[nm]))
		else
			n += 1
			P[n] = part
			C[n] = cf
		end
	end
	if keys then
		for _, key in keys do
			local s = slotOf[key]
			if s then
				add(s)
			end
		end
	else
		for i = 1, NACT do
			add(ACT[i])
		end
	end
	local saved = table.create(n)
	for i = 1, n do
		saved[i] = P[i].CFrame
	end
	if n > 0 then
		workspace:BulkMoveTo(table.move(P, 1, n, 1, {}), table.move(C, 1, n, 1, {}), MOVE)
	end
	local mods = table.move(M, 1, nm, 1, {})
	local pivots = table.move(O, 1, nm, 1, {})
	local res = table.pack(pcall(fn))
	if n > 0 then
		workspace:BulkMoveTo(table.move(P, 1, n, 1, {}), saved, MOVE)
	end
	for i = nm, 1, -1 do
		mods[i]:PivotTo(pivots[i])
	end
	table.clear(P)
	table.clear(C)
	table.clear(M)
	table.clear(O)
	if not res[1] then
		error(res[2], 2)
	end
	return table.unpack(res, 2, res.n)
end

function Server.serverTime(clock)
	return (clock or os.clock()) - t0
end

function Server.tick()
	return lastT
end

return Server
