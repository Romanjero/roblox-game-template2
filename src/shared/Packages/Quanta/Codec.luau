--!native
--!optimize 2

local GC = CFrame.identity.GetComponents
local Codec = {}
local MW = 8

Codec.NAME = "Character"
Codec.STRIDE = 32
Codec.TUNITS = 100000
Codec.RATE = 30
Codec.MISC_BITS = 8
Codec.POS_SCALE = 128
Codec.VEL_SCALE = 16
Codec.FIELDS = { anim = { shift = 0, bits = 6 }, flags = { shift = 6, bits = 2 } }

function Codec.setMiscBits(w)
	MW = w
	Codec.MISC_BITS = w
end

function Codec.pack(S, o, x, y, z, vx, vy, vz, qx, qy, qz, qw, misc)
	buffer.writei32(S, o + 0, math.clamp(math.round(x * 128), -1048576, 1048575))
	buffer.writei32(S, o + 4, math.clamp(math.round(y * 128), -1048576, 1048575))
	buffer.writei32(S, o + 8, math.clamp(math.round(z * 128), -1048576, 1048575))
	buffer.writei32(S, o + 12, math.clamp(math.round(vx * 16), -8192, 8191))
	buffer.writei32(S, o + 16, math.clamp(math.round(vy * 16), -8192, 8191))
	buffer.writei32(S, o + 20, math.clamp(math.round(vz * 16), -8192, 8191))
	local ax, ay, az, aw = math.abs(qx), math.abs(qy), math.abs(qz), math.abs(qw)
	local i, m, a, c, d
	if ax >= ay and ax >= az and ax >= aw then
		i, m, a, c, d = 0, qx, qy, qz, qw
	elseif ay >= az and ay >= aw then
		i, m, a, c, d = 1, qy, qx, qz, qw
	elseif az >= aw then
		i, m, a, c, d = 2, qz, qx, qy, qw
	else
		i, m, a, c, d = 3, qw, qx, qy, qz
	end
	if m < 0 then
		a, c, d = -a, -c, -d
	end
	local ua = math.clamp(math.round((a + 0.7071067811865475) * 723.3702371538382), 0, 1023)
	local uc = math.clamp(math.round((c + 0.7071067811865475) * 723.3702371538382), 0, 1023)
	local ud = math.clamp(math.round((d + 0.7071067811865475) * 723.3702371538382), 0, 1023)
	buffer.writeu32(S, o + 24, i * 1073741824 + ua + uc * 1024 + ud * 1048576)
	buffer.writeu32(S, o + 28, misc)
end

function Codec.packCF(S, o, cf, vx, vy, vz, misc)
	local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = GC(cf)
	buffer.writei32(S, o + 0, math.clamp(math.round(x * 128), -1048576, 1048575))
	buffer.writei32(S, o + 4, math.clamp(math.round(y * 128), -1048576, 1048575))
	buffer.writei32(S, o + 8, math.clamp(math.round(z * 128), -1048576, 1048575))
	buffer.writei32(S, o + 12, math.clamp(math.round(vx * 16), -8192, 8191))
	buffer.writei32(S, o + 16, math.clamp(math.round(vy * 16), -8192, 8191))
	buffer.writei32(S, o + 20, math.clamp(math.round(vz * 16), -8192, 8191))
	local tr = r00 + r11 + r22
	local qi, qa, qc, qd
	if tr >= r00 and tr >= r11 and tr >= r22 then
		local inv = 0.5 / math.sqrt(1 + tr)
		qi, qa, qc, qd = 3, (r21 - r12) * inv, (r02 - r20) * inv, (r10 - r01) * inv
	elseif r00 >= r11 and r00 >= r22 then
		local inv = 0.5 / math.sqrt(1 + r00 - r11 - r22)
		qi, qa, qc, qd = 0, (r01 + r10) * inv, (r02 + r20) * inv, (r21 - r12) * inv
	elseif r11 >= r22 then
		local inv = 0.5 / math.sqrt(1 + r11 - r00 - r22)
		qi, qa, qc, qd = 1, (r01 + r10) * inv, (r12 + r21) * inv, (r02 - r20) * inv
	else
		local inv = 0.5 / math.sqrt(1 + r22 - r00 - r11)
		qi, qa, qc, qd = 2, (r02 + r20) * inv, (r12 + r21) * inv, (r10 - r01) * inv
	end
	local ua = math.clamp(math.round((qa + 0.7071067811865475) * 723.3702371538382), 0, 1023)
	local uc = math.clamp(math.round((qc + 0.7071067811865475) * 723.3702371538382), 0, 1023)
	local ud = math.clamp(math.round((qd + 0.7071067811865475) * 723.3702371538382), 0, 1023)
	local cq = qi * 1073741824 + ua + uc * 1024 + ud * 1048576
	buffer.writeu32(S, o + 24, cq)
	buffer.writeu32(S, o + 28, misc)
end

function Codec.quat(S, o)
	local uq = buffer.readu32(S, o + 24)
	local ui = uq // 1073741824
	local ua = (uq % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local uc = ((uq // 1024) % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local ud = ((uq // 1048576) % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local um = math.sqrt(math.max(0, 1 - ua * ua - uc * uc - ud * ud))
	local ux, uy, uz, uw
	if ui == 0 then
		ux, uy, uz, uw = um, ua, uc, ud
	elseif ui == 1 then
		ux, uy, uz, uw = ua, um, uc, ud
	elseif ui == 2 then
		ux, uy, uz, uw = ua, uc, um, ud
	else
		ux, uy, uz, uw = ua, uc, ud, um
	end
	return ux, uy, uz, uw
end

function Codec.cframe(S, o)
	local uq = buffer.readu32(S, o + 24)
	local ui = uq // 1073741824
	local ua = (uq % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local uc = ((uq // 1024) % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local ud = ((uq // 1048576) % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local um = math.sqrt(math.max(0, 1 - ua * ua - uc * uc - ud * ud))
	local ux, uy, uz, uw
	if ui == 0 then
		ux, uy, uz, uw = um, ua, uc, ud
	elseif ui == 1 then
		ux, uy, uz, uw = ua, um, uc, ud
	elseif ui == 2 then
		ux, uy, uz, uw = ua, uc, um, ud
	else
		ux, uy, uz, uw = ua, uc, ud, um
	end
	return CFrame.new(buffer.readi32(S, o) / 128, buffer.readi32(S, o + 4) / 128, buffer.readi32(S, o + 8) / 128, ux, uy, uz, uw)
end

function Codec.position(S, o)
	return buffer.readi32(S, o) / 128, buffer.readi32(S, o + 4) / 128, buffer.readi32(S, o + 8) / 128
end

function Codec.velocity(S, o)
	return buffer.readi32(S, o + 12) / 16, buffer.readi32(S, o + 16) / 16, buffer.readi32(S, o + 20) / 16
end

function Codec.pose(S, ao, bo, t, h)
	local p0x = buffer.readi32(S, ao + 0) / 128
	local p0y = buffer.readi32(S, ao + 4) / 128
	local p0z = buffer.readi32(S, ao + 8) / 128
	local p1x = buffer.readi32(S, bo + 0) / 128
	local p1y = buffer.readi32(S, bo + 4) / 128
	local p1z = buffer.readi32(S, bo + 8) / 128
	local m0x = buffer.readi32(S, ao + 12) * (h / 16)
	local m0y = buffer.readi32(S, ao + 16) * (h / 16)
	local m0z = buffer.readi32(S, ao + 20) * (h / 16)
	local m1x = buffer.readi32(S, bo + 12) * (h / 16)
	local m1y = buffer.readi32(S, bo + 16) * (h / 16)
	local m1z = buffer.readi32(S, bo + 20) * (h / 16)
	local cx, cy, cz = p1x - p0x, p1y - p0y, p1z - p0z
	local cl = cx * cx + cy * cy + cz * cz
	local lim = 9 * cl + 1e-4
	local l0 = m0x * m0x + m0y * m0y + m0z * m0z
	if l0 > lim then
		local s = math.sqrt(lim / l0)
		m0x, m0y, m0z = m0x * s, m0y * s, m0z * s
	end
	local l1 = m1x * m1x + m1y * m1y + m1z * m1z
	if l1 > lim then
		local s = math.sqrt(lim / l1)
		m1x, m1y, m1z = m1x * s, m1y * s, m1z * s
	end
	local t2 = t * t
	local t3 = t2 * t
	local h00 = 2 * t3 - 3 * t2 + 1
	local h10 = t3 - 2 * t2 + t
	local h01 = 3 * t2 - 2 * t3
	local h11 = t3 - t2
	local uq = buffer.readu32(S, ao + 24)
	local ui = uq // 1073741824
	local ua = (uq % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local uc = ((uq // 1024) % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local ud = ((uq // 1048576) % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local um = math.sqrt(math.max(0, 1 - ua * ua - uc * uc - ud * ud))
	local ux, uy, uz, uw
	if ui == 0 then
		ux, uy, uz, uw = um, ua, uc, ud
	elseif ui == 1 then
		ux, uy, uz, uw = ua, um, uc, ud
	elseif ui == 2 then
		ux, uy, uz, uw = ua, uc, um, ud
	else
		ux, uy, uz, uw = ua, uc, ud, um
	end
	local vq = buffer.readu32(S, bo + 24)
	local vi = vq // 1073741824
	local va = (vq % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local vc = ((vq // 1024) % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local vd = ((vq // 1048576) % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local vm = math.sqrt(math.max(0, 1 - va * va - vc * vc - vd * vd))
	local vx, vy, vz, vw
	if vi == 0 then
		vx, vy, vz, vw = vm, va, vc, vd
	elseif vi == 1 then
		vx, vy, vz, vw = va, vm, vc, vd
	elseif vi == 2 then
		vx, vy, vz, vw = va, vc, vm, vd
	else
		vx, vy, vz, vw = va, vc, vd, vm
	end
	if ux * vx + uy * vy + uz * vz + uw * vw < 0 then
		vx, vy, vz, vw = -vx, -vy, -vz, -vw
	end
	local qx = ux + (vx - ux) * t
	local qy = uy + (vy - uy) * t
	local qz = uz + (vz - uz) * t
	local qw = uw + (vw - uw) * t
	local ql = 1 / math.sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
	return h00 * p0x + h10 * m0x + h01 * p1x + h11 * m1x,
		h00 * p0y + h10 * m0y + h01 * p1y + h11 * m1y,
		h00 * p0z + h10 * m0z + h01 * p1z + h11 * m1z,
		qx * ql, qy * ql, qz * ql, qw * ql
end

function Codec.extrap(S, ao, e)
	local k = e / 16
	local uq = buffer.readu32(S, ao + 24)
	local ui = uq // 1073741824
	local ua = (uq % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local uc = ((uq // 1024) % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local ud = ((uq // 1048576) % 1024) * 0.0013824179495338172 - 0.7071067811865475
	local um = math.sqrt(math.max(0, 1 - ua * ua - uc * uc - ud * ud))
	local ux, uy, uz, uw
	if ui == 0 then
		ux, uy, uz, uw = um, ua, uc, ud
	elseif ui == 1 then
		ux, uy, uz, uw = ua, um, uc, ud
	elseif ui == 2 then
		ux, uy, uz, uw = ua, uc, um, ud
	else
		ux, uy, uz, uw = ua, uc, ud, um
	end
	return buffer.readi32(S, ao) / 128 + buffer.readi32(S, ao + 12) * k,
		buffer.readi32(S, ao + 4) / 128 + buffer.readi32(S, ao + 16) * k,
		buffer.readi32(S, ao + 8) / 128 + buffer.readi32(S, ao + 20) * k,
		ux, uy, uz, uw
end

function Codec.extrapR(S, ao, po, e, h)
	local x, y, z, ux, uy, uz, uw = Codec.extrap(S, ao, e)
	if h > 0 and e > 0 then
		local vx, vy, vz, vw = Codec.quat(S, po)
		local dq = ux * vx + uy * vy + uz * vz + uw * vw
		if dq < 0 then
			vx, vy, vz, vw = -vx, -vy, -vz, -vw
			dq = -dq
		end
		if dq >= 0.98 then
			local f = math.min(1, e / h)
			ux, uy, uz, uw = ux + (ux - vx) * f, uy + (uy - vy) * f, uz + (uz - vz) * f, uw + (uw - vw) * f
			local ql = 1 / math.sqrt(ux * ux + uy * uy + uz * uz + uw * uw)
			ux, uy, uz, uw = ux * ql, uy * ql, uz * ql, uw * ql
		end
	end
	return x, y, z, ux, uy, uz, uw
end

function Codec.writeFull(b, off, acc, n, gap, d0, S, so)
	do
		local m = gap + 1
		local L = 31 - bit32.countlz(m)
		local p = bit32.lshift(1, L)
		if L < 16 then
			local v = p + (m - p) * (p + p)
			local nb = L + L + 1
			acc = bit32.bor(acc, bit32.lshift(v, n))
			n += nb
			if n >= 32 then
				buffer.writeu32(b, off, acc)
				off += 4
				n -= 32
				acc = bit32.rshift(v, nb - n)
			end
		else
			acc = bit32.bor(acc, bit32.lshift(p, n))
			n += L + 1
			if n >= 32 then
				buffer.writeu32(b, off, acc)
				off += 4
				n -= 32
				acc = bit32.rshift(p, L + 1 - n)
			end
			local lo = m - p
			acc = bit32.bor(acc, bit32.lshift(lo, n))
			n += L
			if n >= 32 then
				buffer.writeu32(b, off, acc)
				off += 4
				n -= 32
				acc = bit32.rshift(lo, L - n)
			end
		end
	end
	if d0 > 0 then
		acc = bit32.bor(acc, bit32.lshift(0, n))
		n += 1
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(0, 1 - n)
		end
	end
	acc = bit32.bor(acc, bit32.lshift(1, n))
	n += 1
	if n >= 32 then
		buffer.writeu32(b, off, acc)
		off += 4
		n -= 32
		acc = bit32.rshift(1, 1 - n)
	end
	do
		local v = buffer.readi32(S, so + 0) + 1048576
		acc = bit32.bor(acc, bit32.lshift(v, n))
		n += 21
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(v, 21 - n)
		end
	end
	do
		local v = buffer.readi32(S, so + 4) + 1048576
		acc = bit32.bor(acc, bit32.lshift(v, n))
		n += 21
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(v, 21 - n)
		end
	end
	do
		local v = buffer.readi32(S, so + 8) + 1048576
		acc = bit32.bor(acc, bit32.lshift(v, n))
		n += 21
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(v, 21 - n)
		end
	end
	do
		local v = buffer.readi32(S, so + 12) + 8192
		acc = bit32.bor(acc, bit32.lshift(v, n))
		n += 14
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(v, 14 - n)
		end
	end
	do
		local v = buffer.readi32(S, so + 16) + 8192
		acc = bit32.bor(acc, bit32.lshift(v, n))
		n += 14
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(v, 14 - n)
		end
	end
	do
		local v = buffer.readi32(S, so + 20) + 8192
		acc = bit32.bor(acc, bit32.lshift(v, n))
		n += 14
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(v, 14 - n)
		end
	end
	do
		local q = buffer.readu32(S, so + 24)
		local lo = bit32.band(q, 65535)
		acc = bit32.bor(acc, bit32.lshift(lo, n))
		n += 16
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(lo, 16 - n)
		end
		local hi = bit32.rshift(q, 16)
		acc = bit32.bor(acc, bit32.lshift(hi, n))
		n += 16
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(hi, 16 - n)
		end
	end
	do
		local v = buffer.readu32(S, so + 28)
		acc = bit32.bor(acc, bit32.lshift(v, n))
		n += MW
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(v, MW - n)
		end
	end
	return off, acc, n
end

function Codec.writePrefix(b, off, acc, n, gap, d, d0)
	do
		local m = gap + 1
		local L = 31 - bit32.countlz(m)
		local p = bit32.lshift(1, L)
		if L < 16 then
			local v = p + (m - p) * (p + p)
			local nb = L + L + 1
			acc = bit32.bor(acc, bit32.lshift(v, n))
			n += nb
			if n >= 32 then
				buffer.writeu32(b, off, acc)
				off += 4
				n -= 32
				acc = bit32.rshift(v, nb - n)
			end
		else
			acc = bit32.bor(acc, bit32.lshift(p, n))
			n += L + 1
			if n >= 32 then
				buffer.writeu32(b, off, acc)
				off += 4
				n -= 32
				acc = bit32.rshift(p, L + 1 - n)
			end
			local lo = m - p
			acc = bit32.bor(acc, bit32.lshift(lo, n))
			n += L
			if n >= 32 then
				buffer.writeu32(b, off, acc)
				off += 4
				n -= 32
				acc = bit32.rshift(lo, L - n)
			end
		end
	end
	if d0 > 0 and d == d0 then
		acc = bit32.bor(acc, bit32.lshift(1, n))
		n += 1
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(1, 1 - n)
		end
	else
		if d0 > 0 then
			acc = bit32.bor(acc, bit32.lshift(0, n))
			n += 1
			if n >= 32 then
				buffer.writeu32(b, off, acc)
				off += 4
				n -= 32
				acc = bit32.rshift(0, 1 - n)
			end
		end
		do
			local m = d + 1
			local L = 31 - bit32.countlz(m)
			local p = bit32.lshift(1, L)
			if L < 16 then
				local v = p + (m - p) * (p + p)
				local nb = L + L + 1
				acc = bit32.bor(acc, bit32.lshift(v, n))
				n += nb
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(v, nb - n)
				end
			else
				acc = bit32.bor(acc, bit32.lshift(p, n))
				n += L + 1
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(p, L + 1 - n)
				end
				local lo = m - p
				acc = bit32.bor(acc, bit32.lshift(lo, n))
				n += L
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(lo, L - n)
				end
			end
		end
	end
	return off, acc, n
end

function Codec.copyBits(b, off, acc, n, src, sb, nb)
	local o = bit32.rshift(sb, 3)
	while nb >= 32 do
		local v = buffer.readu32(src, o)
		o += 4
		nb -= 32
		buffer.writeu32(b, off, bit32.bor(acc, bit32.lshift(v, n)))
		off += 4
		acc = bit32.rshift(v, 32 - n)
	end
	if nb > 0 then
		local v = bit32.extract(buffer.readu32(src, o), 0, nb)
		acc = bit32.bor(acc, bit32.lshift(v, n))
		n += nb
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(v, nb - n)
		end
	end
	return off, acc, n
end

function Codec.canon(D, dof, S, so, k)
	buffer.copy(D, dof, S, so, 32)
	if k > 0 then
		local step = bit32.lshift(1, k)
		local half = step // 2
		buffer.writei32(D, dof + 0, (buffer.readi32(S, so + 0) + half) // step * step)
		buffer.writei32(D, dof + 4, (buffer.readi32(S, so + 4) + half) // step * step)
		buffer.writei32(D, dof + 8, (buffer.readi32(S, so + 8) + half) // step * step)
		buffer.writei32(D, dof + 12, (buffer.readi32(S, so + 12) + half) // step * step)
		buffer.writei32(D, dof + 16, (buffer.readi32(S, so + 16) + half) // step * step)
		buffer.writei32(D, dof + 20, (buffer.readi32(S, so + 20) + half) // step * step)
	end
end

function Codec.writeDelta(b, off, acc, n, gap, d, d0, S, so, B, bo, kb, E, k)
	local pv, pn = 3, 2
	if gap ~= 0 or d0 == 0 or d ~= d0 then
		pv, pn = 0, 0
		do
			local m = gap + 1
			local L = 31 - bit32.countlz(m)
			local p = bit32.lshift(1, L)
			if L < 16 then
				local v = p + (m - p) * (p + p)
				local nb = L + L + 1
				acc = bit32.bor(acc, bit32.lshift(v, n))
				n += nb
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(v, nb - n)
				end
			else
				acc = bit32.bor(acc, bit32.lshift(p, n))
				n += L + 1
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(p, L + 1 - n)
				end
				local lo = m - p
				acc = bit32.bor(acc, bit32.lshift(lo, n))
				n += L
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(lo, L - n)
				end
			end
		end
		if d0 > 0 and d == d0 then
			acc = bit32.bor(acc, bit32.lshift(1, n))
			n += 1
			if n >= 32 then
				buffer.writeu32(b, off, acc)
				off += 4
				n -= 32
				acc = bit32.rshift(1, 1 - n)
			end
		else
			if d0 > 0 then
				acc = bit32.bor(acc, bit32.lshift(0, n))
				n += 1
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(0, 1 - n)
				end
			end
			do
				local m = d + 1
				local L = 31 - bit32.countlz(m)
				local p = bit32.lshift(1, L)
				if L < 16 then
					local v = p + (m - p) * (p + p)
					local nb = L + L + 1
					acc = bit32.bor(acc, bit32.lshift(v, n))
					n += nb
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(v, nb - n)
					end
				else
					acc = bit32.bor(acc, bit32.lshift(p, n))
					n += L + 1
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(p, L + 1 - n)
					end
					local lo = m - p
					acc = bit32.bor(acc, bit32.lshift(lo, n))
					n += L
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(lo, L - n)
					end
				end
			end
		end
	end
	local bpx = buffer.readi32(B, bo + 0)
	local bpy = buffer.readi32(B, bo + 4)
	local bpz = buffer.readi32(B, bo + 8)
	local bvx = buffer.readi32(B, bo + 12)
	local bvy = buffer.readi32(B, bo + 16)
	local bvz = buffer.readi32(B, bo + 20)
	if kb > 0 then
		local sb = bit32.lshift(1, kb)
		local hb = sb // 2
		bpx = (bpx + hb) // sb * sb
		bvx = (bvx + hb) // sb * sb
		bpy = (bpy + hb) // sb * sb
		bvy = (bvy + hb) // sb * sb
		bpz = (bpz + hb) // sb * sb
		bvz = (bvz + hb) // sb * sb
	end
	local EK = E * 8
	local ppx = bpx + (bvx * EK + 50000) // 100000
	local ppy = bpy + (bvy * EK + 50000) // 100000
	local ppz = bpz + (bvz * EK + 50000) // 100000
	local rpx, rpy, rpz, rvx, rvy, rvz
	if k == 0 then
		rpx = buffer.readi32(S, so + 0) - ppx
		rpy = buffer.readi32(S, so + 4) - ppy
		rpz = buffer.readi32(S, so + 8) - ppz
		rvx = buffer.readi32(S, so + 12) - bvx
		rvy = buffer.readi32(S, so + 16) - bvy
		rvz = buffer.readi32(S, so + 20) - bvz
	else
		local step = bit32.lshift(1, k)
		local half = step // 2
		rpx = (buffer.readi32(S, so + 0) + half) // step - (ppx + half) // step
		rpy = (buffer.readi32(S, so + 4) + half) // step - (ppy + half) // step
		rpz = (buffer.readi32(S, so + 8) + half) // step - (ppz + half) // step
		rvx = (buffer.readi32(S, so + 12) + half) // step - (bvx + half) // step
		rvy = (buffer.readi32(S, so + 16) + half) // step - (bvy + half) // step
		rvz = (buffer.readi32(S, so + 20) + half) // step - (bvz + half) // step
	end
	local cq = buffer.readu32(S, so + 24)
	local bq = buffer.readu32(B, bo + 24)
	local cm = buffer.readu32(S, so + 28)
	local pf = rpx ~= 0 or rpy ~= 0 or rpz ~= 0
	local vf = rvx ~= 0 or rvy ~= 0 or rvz ~= 0
	local rf = cq ~= bq
	local mf = cm ~= buffer.readu32(B, bo + 28)
	if k > 0 or pf or vf or rf or mf then
		local h, hn
		if k == 0 then
			h = 1
			hn = 2
		else
			h = 3 + (k - 1) * 4
			hn = 4
		end
		if pf then h += bit32.lshift(1, hn) end
		if vf then h += bit32.lshift(2, hn) end
		if rf then h += bit32.lshift(4, hn) end
		if mf then h += bit32.lshift(8, hn) end
		h = pv + bit32.lshift(h, pn)
		hn += 4 + pn
		acc = bit32.bor(acc, bit32.lshift(h, n))
		n += hn
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(h, hn - n)
		end
		if pf then
			do
				local z0 = bit32.bxor(bit32.lshift(rpx, 1), bit32.arshift(rpx, 31))
				local z1 = bit32.bxor(bit32.lshift(rpy, 1), bit32.arshift(rpy, 31))
				local z2 = bit32.bxor(bit32.lshift(rpz, 1), bit32.arshift(rpz, 31))
				local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
				local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
				local c = W - 1
				if W > 15 then
					if W > 24 then error("Quanta: residual too large") end
					W, c = 24, 15
				end
				local hv = m0 + m1 + m1 + m2 * 4 + c * 8
				if W <= 8 then
					local s1 = 7 + W * m0
					local s2 = s1 + W * m1
					local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
					local nb = s2 + W * m2
					acc = bit32.bor(acc, bit32.lshift(v, n))
					n += nb
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(v, nb - n)
					end
				else
					acc = bit32.bor(acc, bit32.lshift(hv, n))
					n += 7
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(hv, 7 - n)
					end
					local n0 = W * m0
					acc = bit32.bor(acc, bit32.lshift(z0, n))
					n += n0
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(z0, n0 - n)
					end
					local n1 = W * m1
					acc = bit32.bor(acc, bit32.lshift(z1, n))
					n += n1
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(z1, n1 - n)
					end
					local n2 = W * m2
					acc = bit32.bor(acc, bit32.lshift(z2, n))
					n += n2
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(z2, n2 - n)
					end
				end
			end
		end
		if vf then
			do
				local z0 = bit32.bxor(bit32.lshift(rvx, 1), bit32.arshift(rvx, 31))
				local z1 = bit32.bxor(bit32.lshift(rvy, 1), bit32.arshift(rvy, 31))
				local z2 = bit32.bxor(bit32.lshift(rvz, 1), bit32.arshift(rvz, 31))
				local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
				local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
				local c = W - 1
				if W > 15 then
					if W > 24 then error("Quanta: residual too large") end
					W, c = 24, 15
				end
				local hv = m0 + m1 + m1 + m2 * 4 + c * 8
				if W <= 8 then
					local s1 = 7 + W * m0
					local s2 = s1 + W * m1
					local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
					local nb = s2 + W * m2
					acc = bit32.bor(acc, bit32.lshift(v, n))
					n += nb
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(v, nb - n)
					end
				else
					acc = bit32.bor(acc, bit32.lshift(hv, n))
					n += 7
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(hv, 7 - n)
					end
					local n0 = W * m0
					acc = bit32.bor(acc, bit32.lshift(z0, n))
					n += n0
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(z0, n0 - n)
					end
					local n1 = W * m1
					acc = bit32.bor(acc, bit32.lshift(z1, n))
					n += n1
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(z1, n1 - n)
					end
					local n2 = W * m2
					acc = bit32.bor(acc, bit32.lshift(z2, n))
					n += n2
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(z2, n2 - n)
					end
				end
			end
		end
		if rf then
			if bit32.rshift(cq, 30) == bit32.rshift(bq, 30) then
				acc = bit32.bor(acc, bit32.lshift(1, n))
				n += 1
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(1, 1 - n)
				end
				local da = bit32.band(cq, 1023) - bit32.band(bq, 1023)
				local dc = bit32.extract(cq, 10, 10) - bit32.extract(bq, 10, 10)
				local dd = bit32.extract(cq, 20, 10) - bit32.extract(bq, 20, 10)
				do
					local z0 = bit32.bxor(bit32.lshift(da, 1), bit32.arshift(da, 31))
					local z1 = bit32.bxor(bit32.lshift(dc, 1), bit32.arshift(dc, 31))
					local z2 = bit32.bxor(bit32.lshift(dd, 1), bit32.arshift(dd, 31))
					local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
					local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
					local c = W - 1
					if W > 15 then
						if W > 24 then error("Quanta: residual too large") end
						W, c = 24, 15
					end
					local hv = m0 + m1 + m1 + m2 * 4 + c * 8
					if W <= 8 then
						local s1 = 7 + W * m0
						local s2 = s1 + W * m1
						local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
						local nb = s2 + W * m2
						acc = bit32.bor(acc, bit32.lshift(v, n))
						n += nb
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(v, nb - n)
						end
					else
						acc = bit32.bor(acc, bit32.lshift(hv, n))
						n += 7
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(hv, 7 - n)
						end
						local n0 = W * m0
						acc = bit32.bor(acc, bit32.lshift(z0, n))
						n += n0
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z0, n0 - n)
						end
						local n1 = W * m1
						acc = bit32.bor(acc, bit32.lshift(z1, n))
						n += n1
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z1, n1 - n)
						end
						local n2 = W * m2
						acc = bit32.bor(acc, bit32.lshift(z2, n))
						n += n2
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z2, n2 - n)
						end
					end
				end
			else
				acc = bit32.bor(acc, bit32.lshift(0, n))
				n += 1
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(0, 1 - n)
				end
				local lo = bit32.band(cq, 65535)
				acc = bit32.bor(acc, bit32.lshift(lo, n))
				n += 16
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(lo, 16 - n)
				end
				local hi = bit32.rshift(cq, 16)
				acc = bit32.bor(acc, bit32.lshift(hi, n))
				n += 16
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(hi, 16 - n)
				end
			end
		end
		if mf then
			acc = bit32.bor(acc, bit32.lshift(cm, n))
			n += MW
			if n >= 32 then
				buffer.writeu32(b, off, acc)
				off += 4
				n -= 32
				acc = bit32.rshift(cm, MW - n)
			end
		end
	else
		local zn = pn + 1
		acc = bit32.bor(acc, bit32.lshift(pv, n))
		n += zn
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(pv, zn - n)
		end
	end
	return off, acc, n
end

function Codec.writeBody(b, off, acc, n, S, so, B, bo, kb, E, k)
	local bpx = buffer.readi32(B, bo + 0)
	local bpy = buffer.readi32(B, bo + 4)
	local bpz = buffer.readi32(B, bo + 8)
	local bvx = buffer.readi32(B, bo + 12)
	local bvy = buffer.readi32(B, bo + 16)
	local bvz = buffer.readi32(B, bo + 20)
	if kb > 0 then
		local sb = bit32.lshift(1, kb)
		local hb = sb // 2
		bpx = (bpx + hb) // sb * sb
		bvx = (bvx + hb) // sb * sb
		bpy = (bpy + hb) // sb * sb
		bvy = (bvy + hb) // sb * sb
		bpz = (bpz + hb) // sb * sb
		bvz = (bvz + hb) // sb * sb
	end
	local EK = E * 8
	local ppx = bpx + (bvx * EK + 50000) // 100000
	local ppy = bpy + (bvy * EK + 50000) // 100000
	local ppz = bpz + (bvz * EK + 50000) // 100000
	local rpx, rpy, rpz, rvx, rvy, rvz
	if k == 0 then
		rpx = buffer.readi32(S, so + 0) - ppx
		rpy = buffer.readi32(S, so + 4) - ppy
		rpz = buffer.readi32(S, so + 8) - ppz
		rvx = buffer.readi32(S, so + 12) - bvx
		rvy = buffer.readi32(S, so + 16) - bvy
		rvz = buffer.readi32(S, so + 20) - bvz
	else
		local step = bit32.lshift(1, k)
		local half = step // 2
		rpx = (buffer.readi32(S, so + 0) + half) // step - (ppx + half) // step
		rpy = (buffer.readi32(S, so + 4) + half) // step - (ppy + half) // step
		rpz = (buffer.readi32(S, so + 8) + half) // step - (ppz + half) // step
		rvx = (buffer.readi32(S, so + 12) + half) // step - (bvx + half) // step
		rvy = (buffer.readi32(S, so + 16) + half) // step - (bvy + half) // step
		rvz = (buffer.readi32(S, so + 20) + half) // step - (bvz + half) // step
	end
	local cq = buffer.readu32(S, so + 24)
	local bq = buffer.readu32(B, bo + 24)
	local cm = buffer.readu32(S, so + 28)
	local pf = rpx ~= 0 or rpy ~= 0 or rpz ~= 0
	local vf = rvx ~= 0 or rvy ~= 0 or rvz ~= 0
	local rf = cq ~= bq
	local mf = cm ~= buffer.readu32(B, bo + 28)
	if k > 0 or pf or vf or rf or mf then
		local h, hn
		if k == 0 then
			h = 1
			hn = 2
		else
			h = 3 + (k - 1) * 4
			hn = 4
		end
		if pf then h += bit32.lshift(1, hn) end
		if vf then h += bit32.lshift(2, hn) end
		if rf then h += bit32.lshift(4, hn) end
		if mf then h += bit32.lshift(8, hn) end
		hn += 4
		acc = bit32.bor(acc, bit32.lshift(h, n))
		n += hn
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(h, hn - n)
		end
		if pf then
			do
				local z0 = bit32.bxor(bit32.lshift(rpx, 1), bit32.arshift(rpx, 31))
				local z1 = bit32.bxor(bit32.lshift(rpy, 1), bit32.arshift(rpy, 31))
				local z2 = bit32.bxor(bit32.lshift(rpz, 1), bit32.arshift(rpz, 31))
				local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
				local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
				local c = W - 1
				if W > 15 then
					if W > 24 then error("Quanta: residual too large") end
					W, c = 24, 15
				end
				local hv = m0 + m1 + m1 + m2 * 4 + c * 8
				if W <= 8 then
					local s1 = 7 + W * m0
					local s2 = s1 + W * m1
					local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
					local nb = s2 + W * m2
					acc = bit32.bor(acc, bit32.lshift(v, n))
					n += nb
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(v, nb - n)
					end
				else
					acc = bit32.bor(acc, bit32.lshift(hv, n))
					n += 7
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(hv, 7 - n)
					end
					local n0 = W * m0
					acc = bit32.bor(acc, bit32.lshift(z0, n))
					n += n0
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(z0, n0 - n)
					end
					local n1 = W * m1
					acc = bit32.bor(acc, bit32.lshift(z1, n))
					n += n1
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(z1, n1 - n)
					end
					local n2 = W * m2
					acc = bit32.bor(acc, bit32.lshift(z2, n))
					n += n2
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(z2, n2 - n)
					end
				end
			end
		end
		if vf then
			do
				local z0 = bit32.bxor(bit32.lshift(rvx, 1), bit32.arshift(rvx, 31))
				local z1 = bit32.bxor(bit32.lshift(rvy, 1), bit32.arshift(rvy, 31))
				local z2 = bit32.bxor(bit32.lshift(rvz, 1), bit32.arshift(rvz, 31))
				local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
				local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
				local c = W - 1
				if W > 15 then
					if W > 24 then error("Quanta: residual too large") end
					W, c = 24, 15
				end
				local hv = m0 + m1 + m1 + m2 * 4 + c * 8
				if W <= 8 then
					local s1 = 7 + W * m0
					local s2 = s1 + W * m1
					local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
					local nb = s2 + W * m2
					acc = bit32.bor(acc, bit32.lshift(v, n))
					n += nb
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(v, nb - n)
					end
				else
					acc = bit32.bor(acc, bit32.lshift(hv, n))
					n += 7
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(hv, 7 - n)
					end
					local n0 = W * m0
					acc = bit32.bor(acc, bit32.lshift(z0, n))
					n += n0
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(z0, n0 - n)
					end
					local n1 = W * m1
					acc = bit32.bor(acc, bit32.lshift(z1, n))
					n += n1
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(z1, n1 - n)
					end
					local n2 = W * m2
					acc = bit32.bor(acc, bit32.lshift(z2, n))
					n += n2
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(z2, n2 - n)
					end
				end
			end
		end
		if rf then
			if bit32.rshift(cq, 30) == bit32.rshift(bq, 30) then
				acc = bit32.bor(acc, bit32.lshift(1, n))
				n += 1
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(1, 1 - n)
				end
				local da = bit32.band(cq, 1023) - bit32.band(bq, 1023)
				local dc = bit32.extract(cq, 10, 10) - bit32.extract(bq, 10, 10)
				local dd = bit32.extract(cq, 20, 10) - bit32.extract(bq, 20, 10)
				do
					local z0 = bit32.bxor(bit32.lshift(da, 1), bit32.arshift(da, 31))
					local z1 = bit32.bxor(bit32.lshift(dc, 1), bit32.arshift(dc, 31))
					local z2 = bit32.bxor(bit32.lshift(dd, 1), bit32.arshift(dd, 31))
					local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
					local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
					local c = W - 1
					if W > 15 then
						if W > 24 then error("Quanta: residual too large") end
						W, c = 24, 15
					end
					local hv = m0 + m1 + m1 + m2 * 4 + c * 8
					if W <= 8 then
						local s1 = 7 + W * m0
						local s2 = s1 + W * m1
						local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
						local nb = s2 + W * m2
						acc = bit32.bor(acc, bit32.lshift(v, n))
						n += nb
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(v, nb - n)
						end
					else
						acc = bit32.bor(acc, bit32.lshift(hv, n))
						n += 7
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(hv, 7 - n)
						end
						local n0 = W * m0
						acc = bit32.bor(acc, bit32.lshift(z0, n))
						n += n0
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z0, n0 - n)
						end
						local n1 = W * m1
						acc = bit32.bor(acc, bit32.lshift(z1, n))
						n += n1
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z1, n1 - n)
						end
						local n2 = W * m2
						acc = bit32.bor(acc, bit32.lshift(z2, n))
						n += n2
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z2, n2 - n)
						end
					end
				end
			else
				acc = bit32.bor(acc, bit32.lshift(0, n))
				n += 1
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(0, 1 - n)
				end
				local lo = bit32.band(cq, 65535)
				acc = bit32.bor(acc, bit32.lshift(lo, n))
				n += 16
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(lo, 16 - n)
				end
				local hi = bit32.rshift(cq, 16)
				acc = bit32.bor(acc, bit32.lshift(hi, n))
				n += 16
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(hi, 16 - n)
				end
			end
		end
		if mf then
			acc = bit32.bor(acc, bit32.lshift(cm, n))
			n += MW
			if n >= 32 then
				buffer.writeu32(b, off, acc)
				off += 4
				n -= 32
				acc = bit32.rshift(cm, MW - n)
			end
		end
	else
		acc = bit32.bor(acc, bit32.lshift(0, n))
		n += 1
		if n >= 32 then
			buffer.writeu32(b, off, acc)
			off += 4
			n -= 32
			acc = bit32.rshift(0, 1 - n)
		end
	end
	return off, acc, n
end

function Codec.packAll(H, RING, ti, NA, ACT, CFT, VT, io, MISC)
	local S = H
	for i = 1, NA do
		local s = ACT[i]
		local so = (s * RING + ti) * 32
		local cf = CFT[io + s]
		local vo = (io + s) * 3
		local vx, vy, vz = VT[vo - 2], VT[vo - 1], VT[vo]
		local misc = MISC[s + 1]
		local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = GC(cf)
		buffer.writei32(S, so + 0, math.clamp(math.round(x * 128), -1048576, 1048575))
		buffer.writei32(S, so + 4, math.clamp(math.round(y * 128), -1048576, 1048575))
		buffer.writei32(S, so + 8, math.clamp(math.round(z * 128), -1048576, 1048575))
		buffer.writei32(S, so + 12, math.clamp(math.round(vx * 16), -8192, 8191))
		buffer.writei32(S, so + 16, math.clamp(math.round(vy * 16), -8192, 8191))
		buffer.writei32(S, so + 20, math.clamp(math.round(vz * 16), -8192, 8191))
		local tr = r00 + r11 + r22
		local qi, qa, qc, qd
		if tr >= r00 and tr >= r11 and tr >= r22 then
			local inv = 0.5 / math.sqrt(1 + tr)
			qi, qa, qc, qd = 3, (r21 - r12) * inv, (r02 - r20) * inv, (r10 - r01) * inv
		elseif r00 >= r11 and r00 >= r22 then
			local inv = 0.5 / math.sqrt(1 + r00 - r11 - r22)
			qi, qa, qc, qd = 0, (r01 + r10) * inv, (r02 + r20) * inv, (r21 - r12) * inv
		elseif r11 >= r22 then
			local inv = 0.5 / math.sqrt(1 + r11 - r00 - r22)
			qi, qa, qc, qd = 1, (r01 + r10) * inv, (r12 + r21) * inv, (r02 - r20) * inv
		else
			local inv = 0.5 / math.sqrt(1 + r22 - r00 - r11)
			qi, qa, qc, qd = 2, (r02 + r20) * inv, (r12 + r21) * inv, (r10 - r01) * inv
		end
		local ua = math.clamp(math.round((qa + 0.7071067811865475) * 723.3702371538382), 0, 1023)
		local uc = math.clamp(math.round((qc + 0.7071067811865475) * 723.3702371538382), 0, 1023)
		local ud = math.clamp(math.round((qd + 0.7071067811865475) * 723.3702371538382), 0, 1023)
		local cq = qi * 1073741824 + ua + uc * 1024 + ud * 1048576
		buffer.writeu32(S, so + 24, cq)
		buffer.writeu32(S, so + 28, misc)
	end
end

function Codec.encodeTick(b, off, acc, n, H, RING, ti, NA, ACT, CFT, VT, io, MISC, MB, TT, st, d0, budget, SZ)
	local S, B = H, H
	local prev = -1
	local count = 0
	local lim = budget * 8
	for i = 1, NA do
		local s = ACT[i]
		local so = (s * RING + ti) * 32
		local cf = CFT[io + s]
		local vo = (io + s) * 3
		local vx, vy, vz = VT[vo - 2], VT[vo - 1], VT[vo]
		local misc = MISC[s + 1]
		local meta = buffer.readu32(MB, i * 4 - 4)
		local gap = s - prev - 1
		local ro0, ra0, rn0 = off, acc, n
		local d = bit32.extract(meta, 1, 5)
		local bi = bit32.extract(meta, 6, 6)
		local kb = bit32.extract(meta, 12, 2)
		local k = bit32.extract(meta, 14, 2)
		local bo = (s * RING + bi) * 32
		local E = st - TT[bi + 1]
		local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = GC(cf)
		local cpx = math.clamp(math.round(x * 128), -1048576, 1048575)
		buffer.writei32(S, so + 0, cpx)
		local cpy = math.clamp(math.round(y * 128), -1048576, 1048575)
		buffer.writei32(S, so + 4, cpy)
		local cpz = math.clamp(math.round(z * 128), -1048576, 1048575)
		buffer.writei32(S, so + 8, cpz)
		local cvx = math.clamp(math.round(vx * 16), -8192, 8191)
		buffer.writei32(S, so + 12, cvx)
		local cvy = math.clamp(math.round(vy * 16), -8192, 8191)
		buffer.writei32(S, so + 16, cvy)
		local cvz = math.clamp(math.round(vz * 16), -8192, 8191)
		buffer.writei32(S, so + 20, cvz)
		local tr = r00 + r11 + r22
		local qi, qa, qc, qd
		if tr >= r00 and tr >= r11 and tr >= r22 then
			local inv = 0.5 / math.sqrt(1 + tr)
			qi, qa, qc, qd = 3, (r21 - r12) * inv, (r02 - r20) * inv, (r10 - r01) * inv
		elseif r00 >= r11 and r00 >= r22 then
			local inv = 0.5 / math.sqrt(1 + r00 - r11 - r22)
			qi, qa, qc, qd = 0, (r01 + r10) * inv, (r02 + r20) * inv, (r21 - r12) * inv
		elseif r11 >= r22 then
			local inv = 0.5 / math.sqrt(1 + r11 - r00 - r22)
			qi, qa, qc, qd = 1, (r01 + r10) * inv, (r12 + r21) * inv, (r02 - r20) * inv
		else
			local inv = 0.5 / math.sqrt(1 + r22 - r00 - r11)
			qi, qa, qc, qd = 2, (r02 + r20) * inv, (r12 + r21) * inv, (r10 - r01) * inv
		end
		local ua = math.clamp(math.round((qa + 0.7071067811865475) * 723.3702371538382), 0, 1023)
		local uc = math.clamp(math.round((qc + 0.7071067811865475) * 723.3702371538382), 0, 1023)
		local ud = math.clamp(math.round((qd + 0.7071067811865475) * 723.3702371538382), 0, 1023)
		local cq = qi * 1073741824 + ua + uc * 1024 + ud * 1048576
		buffer.writeu32(S, so + 24, cq)
		buffer.writeu32(S, so + 28, misc)
		if meta == 0 then
			continue
		end
		if d == 0 then
			off, acc, n = Codec.writeFull(b, off, acc, n, gap, d0, S, so)
		else
			local pv, pn = 3, 2
			if gap ~= 0 or d0 == 0 or d ~= d0 then
				pv, pn = 0, 0
				do
					local m = gap + 1
					local L = 31 - bit32.countlz(m)
					local p = bit32.lshift(1, L)
					if L < 16 then
						local v = p + (m - p) * (p + p)
						local nb = L + L + 1
						acc = bit32.bor(acc, bit32.lshift(v, n))
						n += nb
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(v, nb - n)
						end
					else
						acc = bit32.bor(acc, bit32.lshift(p, n))
						n += L + 1
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(p, L + 1 - n)
						end
						local lo = m - p
						acc = bit32.bor(acc, bit32.lshift(lo, n))
						n += L
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(lo, L - n)
						end
					end
				end
				if d0 > 0 and d == d0 then
					acc = bit32.bor(acc, bit32.lshift(1, n))
					n += 1
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(1, 1 - n)
					end
				else
					if d0 > 0 then
						acc = bit32.bor(acc, bit32.lshift(0, n))
						n += 1
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(0, 1 - n)
						end
					end
					do
						local m = d + 1
						local L = 31 - bit32.countlz(m)
						local p = bit32.lshift(1, L)
						if L < 16 then
							local v = p + (m - p) * (p + p)
							local nb = L + L + 1
							acc = bit32.bor(acc, bit32.lshift(v, n))
							n += nb
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(v, nb - n)
							end
						else
							acc = bit32.bor(acc, bit32.lshift(p, n))
							n += L + 1
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(p, L + 1 - n)
							end
							local lo = m - p
							acc = bit32.bor(acc, bit32.lshift(lo, n))
							n += L
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(lo, L - n)
							end
						end
					end
				end
			end
			local bpx = buffer.readi32(B, bo + 0)
			local bpy = buffer.readi32(B, bo + 4)
			local bpz = buffer.readi32(B, bo + 8)
			local bvx = buffer.readi32(B, bo + 12)
			local bvy = buffer.readi32(B, bo + 16)
			local bvz = buffer.readi32(B, bo + 20)
			if kb > 0 then
				local sb = bit32.lshift(1, kb)
				local hb = sb // 2
				bpx = (bpx + hb) // sb * sb
				bvx = (bvx + hb) // sb * sb
				bpy = (bpy + hb) // sb * sb
				bvy = (bvy + hb) // sb * sb
				bpz = (bpz + hb) // sb * sb
				bvz = (bvz + hb) // sb * sb
			end
			local EK = E * 8
			local ppx = bpx + (bvx * EK + 50000) // 100000
			local ppy = bpy + (bvy * EK + 50000) // 100000
			local ppz = bpz + (bvz * EK + 50000) // 100000
			local rpx, rpy, rpz, rvx, rvy, rvz
			if k == 0 then
				rpx = cpx - ppx
				rpy = cpy - ppy
				rpz = cpz - ppz
				rvx = cvx - bvx
				rvy = cvy - bvy
				rvz = cvz - bvz
			else
				local step = bit32.lshift(1, k)
				local half = step // 2
				rpx = (cpx + half) // step - (ppx + half) // step
				rpy = (cpy + half) // step - (ppy + half) // step
				rpz = (cpz + half) // step - (ppz + half) // step
				rvx = (cvx + half) // step - (bvx + half) // step
				rvy = (cvy + half) // step - (bvy + half) // step
				rvz = (cvz + half) // step - (bvz + half) // step
			end
			local bq = buffer.readu32(B, bo + 24)
			local cm = misc
			local pf = rpx ~= 0 or rpy ~= 0 or rpz ~= 0
			local vf = rvx ~= 0 or rvy ~= 0 or rvz ~= 0
			local rf = cq ~= bq
			local mf = cm ~= buffer.readu32(B, bo + 28)
			if k > 0 or pf or vf or rf or mf then
				local h, hn
				if k == 0 then
					h = 1
					hn = 2
				else
					h = 3 + (k - 1) * 4
					hn = 4
				end
				if pf then h += bit32.lshift(1, hn) end
				if vf then h += bit32.lshift(2, hn) end
				if rf then h += bit32.lshift(4, hn) end
				if mf then h += bit32.lshift(8, hn) end
				h = pv + bit32.lshift(h, pn)
				hn += 4 + pn
				acc = bit32.bor(acc, bit32.lshift(h, n))
				n += hn
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(h, hn - n)
				end
				if pf then
					do
						local z0 = bit32.bxor(bit32.lshift(rpx, 1), bit32.arshift(rpx, 31))
						local z1 = bit32.bxor(bit32.lshift(rpy, 1), bit32.arshift(rpy, 31))
						local z2 = bit32.bxor(bit32.lshift(rpz, 1), bit32.arshift(rpz, 31))
						local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
						local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
						local c = W - 1
						if W > 15 then
							if W > 24 then error("Quanta: residual too large") end
							W, c = 24, 15
						end
						local hv = m0 + m1 + m1 + m2 * 4 + c * 8
						if W <= 8 then
							local s1 = 7 + W * m0
							local s2 = s1 + W * m1
							local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
							local nb = s2 + W * m2
							acc = bit32.bor(acc, bit32.lshift(v, n))
							n += nb
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(v, nb - n)
							end
						else
							acc = bit32.bor(acc, bit32.lshift(hv, n))
							n += 7
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(hv, 7 - n)
							end
							local n0 = W * m0
							acc = bit32.bor(acc, bit32.lshift(z0, n))
							n += n0
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(z0, n0 - n)
							end
							local n1 = W * m1
							acc = bit32.bor(acc, bit32.lshift(z1, n))
							n += n1
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(z1, n1 - n)
							end
							local n2 = W * m2
							acc = bit32.bor(acc, bit32.lshift(z2, n))
							n += n2
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(z2, n2 - n)
							end
						end
					end
				end
				if vf then
					do
						local z0 = bit32.bxor(bit32.lshift(rvx, 1), bit32.arshift(rvx, 31))
						local z1 = bit32.bxor(bit32.lshift(rvy, 1), bit32.arshift(rvy, 31))
						local z2 = bit32.bxor(bit32.lshift(rvz, 1), bit32.arshift(rvz, 31))
						local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
						local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
						local c = W - 1
						if W > 15 then
							if W > 24 then error("Quanta: residual too large") end
							W, c = 24, 15
						end
						local hv = m0 + m1 + m1 + m2 * 4 + c * 8
						if W <= 8 then
							local s1 = 7 + W * m0
							local s2 = s1 + W * m1
							local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
							local nb = s2 + W * m2
							acc = bit32.bor(acc, bit32.lshift(v, n))
							n += nb
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(v, nb - n)
							end
						else
							acc = bit32.bor(acc, bit32.lshift(hv, n))
							n += 7
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(hv, 7 - n)
							end
							local n0 = W * m0
							acc = bit32.bor(acc, bit32.lshift(z0, n))
							n += n0
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(z0, n0 - n)
							end
							local n1 = W * m1
							acc = bit32.bor(acc, bit32.lshift(z1, n))
							n += n1
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(z1, n1 - n)
							end
							local n2 = W * m2
							acc = bit32.bor(acc, bit32.lshift(z2, n))
							n += n2
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(z2, n2 - n)
							end
						end
					end
				end
				if rf then
					if qi == bit32.rshift(bq, 30) then
						acc = bit32.bor(acc, bit32.lshift(1, n))
						n += 1
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(1, 1 - n)
						end
						local da = ua - bit32.band(bq, 1023)
						local dc = uc - bit32.extract(bq, 10, 10)
						local dd = ud - bit32.extract(bq, 20, 10)
						do
							local z0 = bit32.bxor(bit32.lshift(da, 1), bit32.arshift(da, 31))
							local z1 = bit32.bxor(bit32.lshift(dc, 1), bit32.arshift(dc, 31))
							local z2 = bit32.bxor(bit32.lshift(dd, 1), bit32.arshift(dd, 31))
							local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
							local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
							local c = W - 1
							if W > 15 then
								if W > 24 then error("Quanta: residual too large") end
								W, c = 24, 15
							end
							local hv = m0 + m1 + m1 + m2 * 4 + c * 8
							if W <= 8 then
								local s1 = 7 + W * m0
								local s2 = s1 + W * m1
								local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
								local nb = s2 + W * m2
								acc = bit32.bor(acc, bit32.lshift(v, n))
								n += nb
								if n >= 32 then
									buffer.writeu32(b, off, acc)
									off += 4
									n -= 32
									acc = bit32.rshift(v, nb - n)
								end
							else
								acc = bit32.bor(acc, bit32.lshift(hv, n))
								n += 7
								if n >= 32 then
									buffer.writeu32(b, off, acc)
									off += 4
									n -= 32
									acc = bit32.rshift(hv, 7 - n)
								end
								local n0 = W * m0
								acc = bit32.bor(acc, bit32.lshift(z0, n))
								n += n0
								if n >= 32 then
									buffer.writeu32(b, off, acc)
									off += 4
									n -= 32
									acc = bit32.rshift(z0, n0 - n)
								end
								local n1 = W * m1
								acc = bit32.bor(acc, bit32.lshift(z1, n))
								n += n1
								if n >= 32 then
									buffer.writeu32(b, off, acc)
									off += 4
									n -= 32
									acc = bit32.rshift(z1, n1 - n)
								end
								local n2 = W * m2
								acc = bit32.bor(acc, bit32.lshift(z2, n))
								n += n2
								if n >= 32 then
									buffer.writeu32(b, off, acc)
									off += 4
									n -= 32
									acc = bit32.rshift(z2, n2 - n)
								end
							end
						end
					else
						acc = bit32.bor(acc, bit32.lshift(0, n))
						n += 1
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(0, 1 - n)
						end
						local lo = bit32.band(cq, 65535)
						acc = bit32.bor(acc, bit32.lshift(lo, n))
						n += 16
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(lo, 16 - n)
						end
						local hi = bit32.rshift(cq, 16)
						acc = bit32.bor(acc, bit32.lshift(hi, n))
						n += 16
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(hi, 16 - n)
						end
					end
				end
				if mf then
					acc = bit32.bor(acc, bit32.lshift(cm, n))
					n += MW
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(cm, MW - n)
					end
				end
			else
				local zn = pn + 1
				acc = bit32.bor(acc, bit32.lshift(pv, n))
				n += zn
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(pv, zn - n)
				end
			end
		end
		if off * 8 + n > lim then
			off, acc, n = ro0, ra0, rn0
			buffer.writeu16(SZ, i * 2 - 2, 0)
		else
			prev = s
			count += 1
			buffer.writeu16(SZ, i * 2 - 2, (off - ro0) * 8 + n - rn0)
		end
	end
	return off, acc, n, count
end

function Codec.encodeTick0(b, off, acc, n, H, RING, ti, bi, E, NA, ACT, CFT, VT, io, MISC, MB, d0, budget, SZ)
	local S, B = H, H
	local prev = -1
	local count = 0
	local lim = budget * 8
	local d = d0
	for i = 1, NA do
		local s = ACT[i]
		local so = (s * RING + ti) * 32
		local bo = (s * RING + bi) * 32
		local cf = CFT[io + s]
		local vo = (io + s) * 3
		local vx, vy, vz = VT[vo - 2], VT[vo - 1], VT[vo]
		local misc = MISC[s + 1]
		local gap = s - prev - 1
		local ro0, ra0, rn0 = off, acc, n
		local k, kb = 0, 0
		local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = GC(cf)
		local cpx = math.clamp(math.round(x * 128), -1048576, 1048575)
		buffer.writei32(S, so + 0, cpx)
		local cpy = math.clamp(math.round(y * 128), -1048576, 1048575)
		buffer.writei32(S, so + 4, cpy)
		local cpz = math.clamp(math.round(z * 128), -1048576, 1048575)
		buffer.writei32(S, so + 8, cpz)
		local cvx = math.clamp(math.round(vx * 16), -8192, 8191)
		buffer.writei32(S, so + 12, cvx)
		local cvy = math.clamp(math.round(vy * 16), -8192, 8191)
		buffer.writei32(S, so + 16, cvy)
		local cvz = math.clamp(math.round(vz * 16), -8192, 8191)
		buffer.writei32(S, so + 20, cvz)
		local tr = r00 + r11 + r22
		local qi, qa, qc, qd
		if tr >= r00 and tr >= r11 and tr >= r22 then
			local inv = 0.5 / math.sqrt(1 + tr)
			qi, qa, qc, qd = 3, (r21 - r12) * inv, (r02 - r20) * inv, (r10 - r01) * inv
		elseif r00 >= r11 and r00 >= r22 then
			local inv = 0.5 / math.sqrt(1 + r00 - r11 - r22)
			qi, qa, qc, qd = 0, (r01 + r10) * inv, (r02 + r20) * inv, (r21 - r12) * inv
		elseif r11 >= r22 then
			local inv = 0.5 / math.sqrt(1 + r11 - r00 - r22)
			qi, qa, qc, qd = 1, (r01 + r10) * inv, (r12 + r21) * inv, (r02 - r20) * inv
		else
			local inv = 0.5 / math.sqrt(1 + r22 - r00 - r11)
			qi, qa, qc, qd = 2, (r02 + r20) * inv, (r12 + r21) * inv, (r10 - r01) * inv
		end
		local ua = math.clamp(math.round((qa + 0.7071067811865475) * 723.3702371538382), 0, 1023)
		local uc = math.clamp(math.round((qc + 0.7071067811865475) * 723.3702371538382), 0, 1023)
		local ud = math.clamp(math.round((qd + 0.7071067811865475) * 723.3702371538382), 0, 1023)
		local cq = qi * 1073741824 + ua + uc * 1024 + ud * 1048576
		buffer.writeu32(S, so + 24, cq)
		buffer.writeu32(S, so + 28, misc)
		if buffer.readu32(MB, i * 4 - 4) == 0 then
			continue
		end
		local pv, pn = 3, 2
		if gap ~= 0 then
			pv, pn = 0, 0
			do
				local m = gap + 1
				local L = 31 - bit32.countlz(m)
				local p = bit32.lshift(1, L)
				if L < 16 then
					local v = p + (m - p) * (p + p)
					local nb = L + L + 1
					acc = bit32.bor(acc, bit32.lshift(v, n))
					n += nb
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(v, nb - n)
					end
				else
					acc = bit32.bor(acc, bit32.lshift(p, n))
					n += L + 1
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(p, L + 1 - n)
					end
					local lo = m - p
					acc = bit32.bor(acc, bit32.lshift(lo, n))
					n += L
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(lo, L - n)
					end
				end
			end
			if d0 > 0 and d == d0 then
				acc = bit32.bor(acc, bit32.lshift(1, n))
				n += 1
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(1, 1 - n)
				end
			else
				if d0 > 0 then
					acc = bit32.bor(acc, bit32.lshift(0, n))
					n += 1
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(0, 1 - n)
					end
				end
				do
					local m = d + 1
					local L = 31 - bit32.countlz(m)
					local p = bit32.lshift(1, L)
					if L < 16 then
						local v = p + (m - p) * (p + p)
						local nb = L + L + 1
						acc = bit32.bor(acc, bit32.lshift(v, n))
						n += nb
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(v, nb - n)
						end
					else
						acc = bit32.bor(acc, bit32.lshift(p, n))
						n += L + 1
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(p, L + 1 - n)
						end
						local lo = m - p
						acc = bit32.bor(acc, bit32.lshift(lo, n))
						n += L
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(lo, L - n)
						end
					end
				end
			end
		end
		local bpx = buffer.readi32(B, bo + 0)
		local bpy = buffer.readi32(B, bo + 4)
		local bpz = buffer.readi32(B, bo + 8)
		local bvx = buffer.readi32(B, bo + 12)
		local bvy = buffer.readi32(B, bo + 16)
		local bvz = buffer.readi32(B, bo + 20)
		if kb > 0 then
			local sb = bit32.lshift(1, kb)
			local hb = sb // 2
			bpx = (bpx + hb) // sb * sb
			bvx = (bvx + hb) // sb * sb
			bpy = (bpy + hb) // sb * sb
			bvy = (bvy + hb) // sb * sb
			bpz = (bpz + hb) // sb * sb
			bvz = (bvz + hb) // sb * sb
		end
		local EK = E * 8
		local ppx = bpx + (bvx * EK + 50000) // 100000
		local ppy = bpy + (bvy * EK + 50000) // 100000
		local ppz = bpz + (bvz * EK + 50000) // 100000
		local rpx, rpy, rpz, rvx, rvy, rvz
		if k == 0 then
			rpx = cpx - ppx
			rpy = cpy - ppy
			rpz = cpz - ppz
			rvx = cvx - bvx
			rvy = cvy - bvy
			rvz = cvz - bvz
		else
			local step = bit32.lshift(1, k)
			local half = step // 2
			rpx = (cpx + half) // step - (ppx + half) // step
			rpy = (cpy + half) // step - (ppy + half) // step
			rpz = (cpz + half) // step - (ppz + half) // step
			rvx = (cvx + half) // step - (bvx + half) // step
			rvy = (cvy + half) // step - (bvy + half) // step
			rvz = (cvz + half) // step - (bvz + half) // step
		end
		local bq = buffer.readu32(B, bo + 24)
		local cm = misc
		local pf = rpx ~= 0 or rpy ~= 0 or rpz ~= 0
		local vf = rvx ~= 0 or rvy ~= 0 or rvz ~= 0
		local rf = cq ~= bq
		local mf = cm ~= buffer.readu32(B, bo + 28)
		if k > 0 or pf or vf or rf or mf then
			local h, hn
			if k == 0 then
				h = 1
				hn = 2
			else
				h = 3 + (k - 1) * 4
				hn = 4
			end
			if pf then h += bit32.lshift(1, hn) end
			if vf then h += bit32.lshift(2, hn) end
			if rf then h += bit32.lshift(4, hn) end
			if mf then h += bit32.lshift(8, hn) end
			h = pv + bit32.lshift(h, pn)
			hn += 4 + pn
			acc = bit32.bor(acc, bit32.lshift(h, n))
			n += hn
			if n >= 32 then
				buffer.writeu32(b, off, acc)
				off += 4
				n -= 32
				acc = bit32.rshift(h, hn - n)
			end
			if pf then
				do
					local z0 = bit32.bxor(bit32.lshift(rpx, 1), bit32.arshift(rpx, 31))
					local z1 = bit32.bxor(bit32.lshift(rpy, 1), bit32.arshift(rpy, 31))
					local z2 = bit32.bxor(bit32.lshift(rpz, 1), bit32.arshift(rpz, 31))
					local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
					local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
					local c = W - 1
					if W > 15 then
						if W > 24 then error("Quanta: residual too large") end
						W, c = 24, 15
					end
					local hv = m0 + m1 + m1 + m2 * 4 + c * 8
					if W <= 8 then
						local s1 = 7 + W * m0
						local s2 = s1 + W * m1
						local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
						local nb = s2 + W * m2
						acc = bit32.bor(acc, bit32.lshift(v, n))
						n += nb
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(v, nb - n)
						end
					else
						acc = bit32.bor(acc, bit32.lshift(hv, n))
						n += 7
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(hv, 7 - n)
						end
						local n0 = W * m0
						acc = bit32.bor(acc, bit32.lshift(z0, n))
						n += n0
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z0, n0 - n)
						end
						local n1 = W * m1
						acc = bit32.bor(acc, bit32.lshift(z1, n))
						n += n1
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z1, n1 - n)
						end
						local n2 = W * m2
						acc = bit32.bor(acc, bit32.lshift(z2, n))
						n += n2
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z2, n2 - n)
						end
					end
				end
			end
			if vf then
				do
					local z0 = bit32.bxor(bit32.lshift(rvx, 1), bit32.arshift(rvx, 31))
					local z1 = bit32.bxor(bit32.lshift(rvy, 1), bit32.arshift(rvy, 31))
					local z2 = bit32.bxor(bit32.lshift(rvz, 1), bit32.arshift(rvz, 31))
					local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
					local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
					local c = W - 1
					if W > 15 then
						if W > 24 then error("Quanta: residual too large") end
						W, c = 24, 15
					end
					local hv = m0 + m1 + m1 + m2 * 4 + c * 8
					if W <= 8 then
						local s1 = 7 + W * m0
						local s2 = s1 + W * m1
						local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
						local nb = s2 + W * m2
						acc = bit32.bor(acc, bit32.lshift(v, n))
						n += nb
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(v, nb - n)
						end
					else
						acc = bit32.bor(acc, bit32.lshift(hv, n))
						n += 7
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(hv, 7 - n)
						end
						local n0 = W * m0
						acc = bit32.bor(acc, bit32.lshift(z0, n))
						n += n0
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z0, n0 - n)
						end
						local n1 = W * m1
						acc = bit32.bor(acc, bit32.lshift(z1, n))
						n += n1
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z1, n1 - n)
						end
						local n2 = W * m2
						acc = bit32.bor(acc, bit32.lshift(z2, n))
						n += n2
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z2, n2 - n)
						end
					end
				end
			end
			if rf then
				if qi == bit32.rshift(bq, 30) then
					acc = bit32.bor(acc, bit32.lshift(1, n))
					n += 1
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(1, 1 - n)
					end
					local da = ua - bit32.band(bq, 1023)
					local dc = uc - bit32.extract(bq, 10, 10)
					local dd = ud - bit32.extract(bq, 20, 10)
					do
						local z0 = bit32.bxor(bit32.lshift(da, 1), bit32.arshift(da, 31))
						local z1 = bit32.bxor(bit32.lshift(dc, 1), bit32.arshift(dc, 31))
						local z2 = bit32.bxor(bit32.lshift(dd, 1), bit32.arshift(dd, 31))
						local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
						local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
						local c = W - 1
						if W > 15 then
							if W > 24 then error("Quanta: residual too large") end
							W, c = 24, 15
						end
						local hv = m0 + m1 + m1 + m2 * 4 + c * 8
						if W <= 8 then
							local s1 = 7 + W * m0
							local s2 = s1 + W * m1
							local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
							local nb = s2 + W * m2
							acc = bit32.bor(acc, bit32.lshift(v, n))
							n += nb
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(v, nb - n)
							end
						else
							acc = bit32.bor(acc, bit32.lshift(hv, n))
							n += 7
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(hv, 7 - n)
							end
							local n0 = W * m0
							acc = bit32.bor(acc, bit32.lshift(z0, n))
							n += n0
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(z0, n0 - n)
							end
							local n1 = W * m1
							acc = bit32.bor(acc, bit32.lshift(z1, n))
							n += n1
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(z1, n1 - n)
							end
							local n2 = W * m2
							acc = bit32.bor(acc, bit32.lshift(z2, n))
							n += n2
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(z2, n2 - n)
							end
						end
					end
				else
					acc = bit32.bor(acc, bit32.lshift(0, n))
					n += 1
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(0, 1 - n)
					end
					local lo = bit32.band(cq, 65535)
					acc = bit32.bor(acc, bit32.lshift(lo, n))
					n += 16
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(lo, 16 - n)
					end
					local hi = bit32.rshift(cq, 16)
					acc = bit32.bor(acc, bit32.lshift(hi, n))
					n += 16
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(hi, 16 - n)
					end
				end
			end
			if mf then
				acc = bit32.bor(acc, bit32.lshift(cm, n))
				n += MW
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(cm, MW - n)
				end
			end
		else
			local zn = pn + 1
			acc = bit32.bor(acc, bit32.lshift(pv, n))
			n += zn
			if n >= 32 then
				buffer.writeu32(b, off, acc)
				off += 4
				n -= 32
				acc = bit32.rshift(pv, zn - n)
			end
		end
		if off * 8 + n > lim then
			off, acc, n = ro0, ra0, rn0
			buffer.writeu16(SZ, i * 2 - 2, 0)
		else
			prev = s
			count += 1
			buffer.writeu16(SZ, i * 2 - 2, (off - ro0) * 8 + n - rn0)
		end
	end
	return off, acc, n, count
end

function Codec.encodeRows(b, off, acc, n, H, RING, ti, bi, E, NA, ACT, d0, budget, SZ)
	local S, B = H, H
	local prev = -1
	local count = 0
	local lim = budget * 8
	local d = d0
	local k, kb = 0, 0
	for i = 1, NA do
		local s = ACT[i]
		local so = (s * RING + ti) * 32
		local bo = (s * RING + bi) * 32
		local gap = s - prev - 1
		local ro0, ra0, rn0 = off, acc, n
		local pv, pn = 3, 2
		if gap ~= 0 then
			pv, pn = 0, 0
			do
				local m = gap + 1
				local L = 31 - bit32.countlz(m)
				local p = bit32.lshift(1, L)
				if L < 16 then
					local v = p + (m - p) * (p + p)
					local nb = L + L + 1
					acc = bit32.bor(acc, bit32.lshift(v, n))
					n += nb
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(v, nb - n)
					end
				else
					acc = bit32.bor(acc, bit32.lshift(p, n))
					n += L + 1
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(p, L + 1 - n)
					end
					local lo = m - p
					acc = bit32.bor(acc, bit32.lshift(lo, n))
					n += L
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(lo, L - n)
					end
				end
			end
			if d0 > 0 and d == d0 then
				acc = bit32.bor(acc, bit32.lshift(1, n))
				n += 1
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(1, 1 - n)
				end
			else
				if d0 > 0 then
					acc = bit32.bor(acc, bit32.lshift(0, n))
					n += 1
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(0, 1 - n)
					end
				end
				do
					local m = d + 1
					local L = 31 - bit32.countlz(m)
					local p = bit32.lshift(1, L)
					if L < 16 then
						local v = p + (m - p) * (p + p)
						local nb = L + L + 1
						acc = bit32.bor(acc, bit32.lshift(v, n))
						n += nb
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(v, nb - n)
						end
					else
						acc = bit32.bor(acc, bit32.lshift(p, n))
						n += L + 1
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(p, L + 1 - n)
						end
						local lo = m - p
						acc = bit32.bor(acc, bit32.lshift(lo, n))
						n += L
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(lo, L - n)
						end
					end
				end
			end
		end
		local bpx = buffer.readi32(B, bo + 0)
		local bpy = buffer.readi32(B, bo + 4)
		local bpz = buffer.readi32(B, bo + 8)
		local bvx = buffer.readi32(B, bo + 12)
		local bvy = buffer.readi32(B, bo + 16)
		local bvz = buffer.readi32(B, bo + 20)
		if kb > 0 then
			local sb = bit32.lshift(1, kb)
			local hb = sb // 2
			bpx = (bpx + hb) // sb * sb
			bvx = (bvx + hb) // sb * sb
			bpy = (bpy + hb) // sb * sb
			bvy = (bvy + hb) // sb * sb
			bpz = (bpz + hb) // sb * sb
			bvz = (bvz + hb) // sb * sb
		end
		local EK = E * 8
		local ppx = bpx + (bvx * EK + 50000) // 100000
		local ppy = bpy + (bvy * EK + 50000) // 100000
		local ppz = bpz + (bvz * EK + 50000) // 100000
		local rpx, rpy, rpz, rvx, rvy, rvz
		if k == 0 then
			rpx = buffer.readi32(S, so + 0) - ppx
			rpy = buffer.readi32(S, so + 4) - ppy
			rpz = buffer.readi32(S, so + 8) - ppz
			rvx = buffer.readi32(S, so + 12) - bvx
			rvy = buffer.readi32(S, so + 16) - bvy
			rvz = buffer.readi32(S, so + 20) - bvz
		else
			local step = bit32.lshift(1, k)
			local half = step // 2
			rpx = (buffer.readi32(S, so + 0) + half) // step - (ppx + half) // step
			rpy = (buffer.readi32(S, so + 4) + half) // step - (ppy + half) // step
			rpz = (buffer.readi32(S, so + 8) + half) // step - (ppz + half) // step
			rvx = (buffer.readi32(S, so + 12) + half) // step - (bvx + half) // step
			rvy = (buffer.readi32(S, so + 16) + half) // step - (bvy + half) // step
			rvz = (buffer.readi32(S, so + 20) + half) // step - (bvz + half) // step
		end
		local cq = buffer.readu32(S, so + 24)
		local bq = buffer.readu32(B, bo + 24)
		local cm = buffer.readu32(S, so + 28)
		local pf = rpx ~= 0 or rpy ~= 0 or rpz ~= 0
		local vf = rvx ~= 0 or rvy ~= 0 or rvz ~= 0
		local rf = cq ~= bq
		local mf = cm ~= buffer.readu32(B, bo + 28)
		if k > 0 or pf or vf or rf or mf then
			local h, hn
			if k == 0 then
				h = 1
				hn = 2
			else
				h = 3 + (k - 1) * 4
				hn = 4
			end
			if pf then h += bit32.lshift(1, hn) end
			if vf then h += bit32.lshift(2, hn) end
			if rf then h += bit32.lshift(4, hn) end
			if mf then h += bit32.lshift(8, hn) end
			h = pv + bit32.lshift(h, pn)
			hn += 4 + pn
			acc = bit32.bor(acc, bit32.lshift(h, n))
			n += hn
			if n >= 32 then
				buffer.writeu32(b, off, acc)
				off += 4
				n -= 32
				acc = bit32.rshift(h, hn - n)
			end
			if pf then
				do
					local z0 = bit32.bxor(bit32.lshift(rpx, 1), bit32.arshift(rpx, 31))
					local z1 = bit32.bxor(bit32.lshift(rpy, 1), bit32.arshift(rpy, 31))
					local z2 = bit32.bxor(bit32.lshift(rpz, 1), bit32.arshift(rpz, 31))
					local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
					local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
					local c = W - 1
					if W > 15 then
						if W > 24 then error("Quanta: residual too large") end
						W, c = 24, 15
					end
					local hv = m0 + m1 + m1 + m2 * 4 + c * 8
					if W <= 8 then
						local s1 = 7 + W * m0
						local s2 = s1 + W * m1
						local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
						local nb = s2 + W * m2
						acc = bit32.bor(acc, bit32.lshift(v, n))
						n += nb
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(v, nb - n)
						end
					else
						acc = bit32.bor(acc, bit32.lshift(hv, n))
						n += 7
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(hv, 7 - n)
						end
						local n0 = W * m0
						acc = bit32.bor(acc, bit32.lshift(z0, n))
						n += n0
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z0, n0 - n)
						end
						local n1 = W * m1
						acc = bit32.bor(acc, bit32.lshift(z1, n))
						n += n1
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z1, n1 - n)
						end
						local n2 = W * m2
						acc = bit32.bor(acc, bit32.lshift(z2, n))
						n += n2
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z2, n2 - n)
						end
					end
				end
			end
			if vf then
				do
					local z0 = bit32.bxor(bit32.lshift(rvx, 1), bit32.arshift(rvx, 31))
					local z1 = bit32.bxor(bit32.lshift(rvy, 1), bit32.arshift(rvy, 31))
					local z2 = bit32.bxor(bit32.lshift(rvz, 1), bit32.arshift(rvz, 31))
					local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
					local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
					local c = W - 1
					if W > 15 then
						if W > 24 then error("Quanta: residual too large") end
						W, c = 24, 15
					end
					local hv = m0 + m1 + m1 + m2 * 4 + c * 8
					if W <= 8 then
						local s1 = 7 + W * m0
						local s2 = s1 + W * m1
						local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
						local nb = s2 + W * m2
						acc = bit32.bor(acc, bit32.lshift(v, n))
						n += nb
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(v, nb - n)
						end
					else
						acc = bit32.bor(acc, bit32.lshift(hv, n))
						n += 7
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(hv, 7 - n)
						end
						local n0 = W * m0
						acc = bit32.bor(acc, bit32.lshift(z0, n))
						n += n0
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z0, n0 - n)
						end
						local n1 = W * m1
						acc = bit32.bor(acc, bit32.lshift(z1, n))
						n += n1
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z1, n1 - n)
						end
						local n2 = W * m2
						acc = bit32.bor(acc, bit32.lshift(z2, n))
						n += n2
						if n >= 32 then
							buffer.writeu32(b, off, acc)
							off += 4
							n -= 32
							acc = bit32.rshift(z2, n2 - n)
						end
					end
				end
			end
			if rf then
				if bit32.rshift(cq, 30) == bit32.rshift(bq, 30) then
					acc = bit32.bor(acc, bit32.lshift(1, n))
					n += 1
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(1, 1 - n)
					end
					local da = bit32.band(cq, 1023) - bit32.band(bq, 1023)
					local dc = bit32.extract(cq, 10, 10) - bit32.extract(bq, 10, 10)
					local dd = bit32.extract(cq, 20, 10) - bit32.extract(bq, 20, 10)
					do
						local z0 = bit32.bxor(bit32.lshift(da, 1), bit32.arshift(da, 31))
						local z1 = bit32.bxor(bit32.lshift(dc, 1), bit32.arshift(dc, 31))
						local z2 = bit32.bxor(bit32.lshift(dd, 1), bit32.arshift(dd, 31))
						local m0, m1, m2 = math.min(z0, 1), math.min(z1, 1), math.min(z2, 1)
						local W = 32 - bit32.countlz(bit32.bor(z0, z1, z2))
						local c = W - 1
						if W > 15 then
							if W > 24 then error("Quanta: residual too large") end
							W, c = 24, 15
						end
						local hv = m0 + m1 + m1 + m2 * 4 + c * 8
						if W <= 8 then
							local s1 = 7 + W * m0
							local s2 = s1 + W * m1
							local v = hv + bit32.lshift(z0, 7) + bit32.lshift(z1, s1) + bit32.lshift(z2, s2)
							local nb = s2 + W * m2
							acc = bit32.bor(acc, bit32.lshift(v, n))
							n += nb
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(v, nb - n)
							end
						else
							acc = bit32.bor(acc, bit32.lshift(hv, n))
							n += 7
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(hv, 7 - n)
							end
							local n0 = W * m0
							acc = bit32.bor(acc, bit32.lshift(z0, n))
							n += n0
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(z0, n0 - n)
							end
							local n1 = W * m1
							acc = bit32.bor(acc, bit32.lshift(z1, n))
							n += n1
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(z1, n1 - n)
							end
							local n2 = W * m2
							acc = bit32.bor(acc, bit32.lshift(z2, n))
							n += n2
							if n >= 32 then
								buffer.writeu32(b, off, acc)
								off += 4
								n -= 32
								acc = bit32.rshift(z2, n2 - n)
							end
						end
					end
				else
					acc = bit32.bor(acc, bit32.lshift(0, n))
					n += 1
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(0, 1 - n)
					end
					local lo = bit32.band(cq, 65535)
					acc = bit32.bor(acc, bit32.lshift(lo, n))
					n += 16
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(lo, 16 - n)
					end
					local hi = bit32.rshift(cq, 16)
					acc = bit32.bor(acc, bit32.lshift(hi, n))
					n += 16
					if n >= 32 then
						buffer.writeu32(b, off, acc)
						off += 4
						n -= 32
						acc = bit32.rshift(hi, 16 - n)
					end
				end
			end
			if mf then
				acc = bit32.bor(acc, bit32.lshift(cm, n))
				n += MW
				if n >= 32 then
					buffer.writeu32(b, off, acc)
					off += 4
					n -= 32
					acc = bit32.rshift(cm, MW - n)
				end
			end
		else
			local zn = pn + 1
			acc = bit32.bor(acc, bit32.lshift(pv, n))
			n += zn
			if n >= 32 then
				buffer.writeu32(b, off, acc)
				off += 4
				n -= 32
				acc = bit32.rshift(pv, zn - n)
			end
		end
		if off * 8 + n > lim then
			off, acc, n = ro0, ra0, rn0
			buffer.writeu16(SZ, i * 2 - 2, 0)
		else
			prev = s
			count += 1
			buffer.writeu16(SZ, i * 2 - 2, (off - ro0) * 8 + n - rn0)
		end
	end
	return off, acc, n, count
end

function Codec.readHead(b, pos, d0)
	local gap = 0
	do
		local w = bit32.rshift(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7))
		if bit32.btest(w, 1) then
			gap = 0
			pos += 1
		else
			local L = bit32.countrz(w)
			local p = bit32.lshift(1, L)
			if L <= 12 then
				gap = p + bit32.band(bit32.rshift(w, L + 1), p - 1) - 1
				pos += L + L + 1
			else
				pos += L + 1
				gap = p + bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), L) - 1
				pos += L
			end
		end
	end
	local d = 0
	if d0 > 0 then
		local f = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 1)
		pos += 1
		if f == 1 then
			d = d0
			return pos, gap, d
		end
	end
	do
		local w = bit32.rshift(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7))
		if bit32.btest(w, 1) then
			d = 0
			pos += 1
		else
			local L = bit32.countrz(w)
			local p = bit32.lshift(1, L)
			if L <= 12 then
				d = p + bit32.band(bit32.rshift(w, L + 1), p - 1) - 1
				pos += L + L + 1
			else
				pos += L + 1
				d = p + bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), L) - 1
				pos += L
			end
		end
	end
	return pos, gap, d
end

function Codec.readFull(b, pos, R, ro)
	local p0 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 21)
	pos += 21
	buffer.writei32(R, ro + 0, p0 - 1048576)
	local p1 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 21)
	pos += 21
	buffer.writei32(R, ro + 4, p1 - 1048576)
	local p2 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 21)
	pos += 21
	buffer.writei32(R, ro + 8, p2 - 1048576)
	local v0 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 14)
	pos += 14
	buffer.writei32(R, ro + 12, v0 - 8192)
	local v1 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 14)
	pos += 14
	buffer.writei32(R, ro + 16, v1 - 8192)
	local v2 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 14)
	pos += 14
	buffer.writei32(R, ro + 20, v2 - 8192)
	local lo = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 16)
	pos += 16
	local hi = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 16)
	pos += 16
	buffer.writeu32(R, ro + 24, lo + hi * 65536)
	local m
	if MW <= 24 then
		m = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), MW)
	else
		local p2 = pos + 16
		m = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 16) + bit32.extract(buffer.readu32(b, bit32.rshift(p2, 3)), bit32.band(p2, 7), MW - 16) * 65536
	end
	pos += MW
	buffer.writeu32(R, ro + 28, m)
	return pos
end

function Codec.readDelta(b, pos, B, bo, E, R, ro)
	local bvx = buffer.readi32(B, bo + 12)
	local bvy = buffer.readi32(B, bo + 16)
	local bvz = buffer.readi32(B, bo + 20)
	local EK = E * 8
	local ppx = buffer.readi32(B, bo + 0) + (bvx * EK + 50000) // 100000
	local ppy = buffer.readi32(B, bo + 4) + (bvy * EK + 50000) // 100000
	local ppz = buffer.readi32(B, bo + 8) + (bvz * EK + 50000) // 100000
	local cq = buffer.readu32(B, bo + 24)
	local cm = buffer.readu32(B, bo + 28)
	local w = bit32.rshift(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7))
	if not bit32.btest(w, 1) then
		pos += 1
		buffer.writei32(R, ro + 0, ppx)
		buffer.writei32(R, ro + 4, ppy)
		buffer.writei32(R, ro + 8, ppz)
		buffer.writei32(R, ro + 12, bvx)
		buffer.writei32(R, ro + 16, bvy)
		buffer.writei32(R, ro + 20, bvz)
		buffer.writeu32(R, ro + 24, cq)
		buffer.writeu32(R, ro + 28, cm)
		return pos
	end
	local step, fl
	if not bit32.btest(w, 2) then
		step = 1
		fl = bit32.extract(w, 2, 4)
		pos += 6
	else
		step = bit32.lshift(1, bit32.extract(w, 2, 2) + 1)
		fl = bit32.extract(w, 4, 4)
		pos += 8
	end
	if step > 1 then
		local half = step // 2
		ppx = (ppx + half) // step * step
		bvx = (bvx + half) // step * step
		ppy = (ppy + half) // step * step
		bvy = (bvy + half) // step * step
		ppz = (ppz + half) // step * step
		bvz = (bvz + half) // step * step
	end
	if bit32.btest(fl, 1) then
		local rx, ry, rz
		do
			local w = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 7)
			local c = bit32.rshift(w, 3)
			local W = if c == 15 then 24 else c + 1
			pos += 7
			local m0 = bit32.extract(w, 0, 1)
			local z0 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), W) * m0
			pos += W * m0
			local h0 = bit32.rshift(z0, 1)
			rx = h0 - bit32.band(z0, 1) * (h0 + h0 + 1)
			local m1 = bit32.extract(w, 1, 1)
			local z1 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), W) * m1
			pos += W * m1
			local h1 = bit32.rshift(z1, 1)
			ry = h1 - bit32.band(z1, 1) * (h1 + h1 + 1)
			local m2 = bit32.extract(w, 2, 1)
			local z2 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), W) * m2
			pos += W * m2
			local h2 = bit32.rshift(z2, 1)
			rz = h2 - bit32.band(z2, 1) * (h2 + h2 + 1)
		end
		ppx += rx * step
		ppy += ry * step
		ppz += rz * step
	end
	if bit32.btest(fl, 2) then
		local rx, ry, rz
		do
			local w = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 7)
			local c = bit32.rshift(w, 3)
			local W = if c == 15 then 24 else c + 1
			pos += 7
			local m0 = bit32.extract(w, 0, 1)
			local z0 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), W) * m0
			pos += W * m0
			local h0 = bit32.rshift(z0, 1)
			rx = h0 - bit32.band(z0, 1) * (h0 + h0 + 1)
			local m1 = bit32.extract(w, 1, 1)
			local z1 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), W) * m1
			pos += W * m1
			local h1 = bit32.rshift(z1, 1)
			ry = h1 - bit32.band(z1, 1) * (h1 + h1 + 1)
			local m2 = bit32.extract(w, 2, 1)
			local z2 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), W) * m2
			pos += W * m2
			local h2 = bit32.rshift(z2, 1)
			rz = h2 - bit32.band(z2, 1) * (h2 + h2 + 1)
		end
		bvx += rx * step
		bvy += ry * step
		bvz += rz * step
	end
	if bit32.btest(fl, 4) then
		local same = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 1)
		pos += 1
		if same == 1 then
			local da, dc, dd
			do
				local w = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 7)
				local c = bit32.rshift(w, 3)
				local W = if c == 15 then 24 else c + 1
				pos += 7
				local m0 = bit32.extract(w, 0, 1)
				local z0 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), W) * m0
				pos += W * m0
				local h0 = bit32.rshift(z0, 1)
				da = h0 - bit32.band(z0, 1) * (h0 + h0 + 1)
				local m1 = bit32.extract(w, 1, 1)
				local z1 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), W) * m1
				pos += W * m1
				local h1 = bit32.rshift(z1, 1)
				dc = h1 - bit32.band(z1, 1) * (h1 + h1 + 1)
				local m2 = bit32.extract(w, 2, 1)
				local z2 = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), W) * m2
				pos += W * m2
				local h2 = bit32.rshift(z2, 1)
				dd = h2 - bit32.band(z2, 1) * (h2 + h2 + 1)
			end
			cq = bit32.band(cq, 3221225472) + bit32.band(cq, 1023) + da + (bit32.extract(cq, 10, 10) + dc) * 1024 + (bit32.extract(cq, 20, 10) + dd) * 1048576
		else
			local lo = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 16)
			pos += 16
			local hi = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 16)
			pos += 16
			cq = lo + hi * 65536
		end
	end
	if fl >= 8 then
		if MW <= 24 then
			cm = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), MW)
		else
			local p2 = pos + 16
			cm = bit32.extract(buffer.readu32(b, bit32.rshift(pos, 3)), bit32.band(pos, 7), 16) + bit32.extract(buffer.readu32(b, bit32.rshift(p2, 3)), bit32.band(p2, 7), MW - 16) * 65536
		end
		pos += MW
	end
	buffer.writei32(R, ro + 0, ppx)
	buffer.writei32(R, ro + 4, ppy)
	buffer.writei32(R, ro + 8, ppz)
	buffer.writei32(R, ro + 12, bvx)
	buffer.writei32(R, ro + 16, bvy)
	buffer.writei32(R, ro + 20, bvz)
	buffer.writeu32(R, ro + 24, cq)
	buffer.writeu32(R, ro + 28, cm)
	return pos
end

return Codec
