--!strict
local Codec = require(script.Parent.Codec)

export type FieldSpec = {
	name: string,
	bits: number,
	type: ("uint" | "int" | "bool" | "float")?,
	min: number?,
	max: number?,
}

type Field = { shift: number, bits: number, kind: number, lo: number, span: number, top: number }

local Fields = {}

local BY: { [string]: Field } = {}
local LIST: { string } = {}
local TOTAL = 0

local function add(name: string, shift: number, bits: number, kind: number, lo: number, hi: number)
	local top = 2 ^ bits - 1
	BY[name] = { shift = shift, bits = bits, kind = kind, lo = lo, span = hi - lo, top = top }
	table.insert(LIST, name)
end

function Fields.define(specs: { FieldSpec })
	table.clear(BY)
	table.clear(LIST)
	local shift = 0
	for i, f in specs do
		local bits = f.bits
		assert(type(f.name) == "string", "Quanta: field " .. i .. " needs a name")
		assert(type(bits) == "number" and bits >= 1 and bits <= 32 and bits % 1 == 0, "Quanta: field " .. f.name .. " needs bits 1..32")
		assert(not BY[f.name], "Quanta: duplicate field " .. f.name)
		local t = f.type or (if f.min ~= nil or f.max ~= nil then "float" else "uint")
		if t == "float" then
			add(f.name, shift, bits, 3, f.min or 0, f.max or 1)
		elseif t == "int" then
			add(f.name, shift, bits, 1, -2 ^ (bits - 1), 0)
		elseif t == "bool" then
			add(f.name, shift, bits, 2, 0, 0)
		else
			add(f.name, shift, bits, 0, 0, 0)
		end
		shift += bits
	end
	assert(shift <= 32, "Quanta: custom fields use " .. shift .. " bits, max 32")
	TOTAL = math.max(shift, 1)
	Codec.setMiscBits(TOTAL)
	return TOTAL
end

function Fields.bits(): number
	return TOTAL
end

function Fields.names(): { string }
	return LIST
end

function Fields.put(misc: number, name: string, value: any): number
	local f = BY[name]
	if not f then
		error("Quanta: unknown field " .. tostring(name), 2)
	end
	local q
	local kind = f.kind
	if kind == 0 then
		q = math.clamp(value // 1, 0, f.top)
	elseif kind == 1 then
		q = math.clamp(value // 1 - f.lo, 0, f.top)
	elseif kind == 2 then
		q = if value then 1 else 0
	else
		q = math.clamp(math.round((value - f.lo) / f.span * f.top), 0, f.top)
	end
	return bit32.replace(misc, q, f.shift, f.bits)
end

function Fields.get(misc: number, name: string): any
	local f = BY[name]
	if not f then
		error("Quanta: unknown field " .. tostring(name), 2)
	end
	local q = bit32.extract(misc, f.shift, f.bits)
	local kind = f.kind
	if kind == 0 then
		return q
	elseif kind == 1 then
		return q + f.lo
	elseif kind == 2 then
		return q ~= 0
	end
	return f.lo + q / f.top * f.span
end

function Fields.decode(misc: number): { [string]: any }
	local out = {}
	for _, name in LIST do
		out[name] = Fields.get(misc, name)
	end
	return out
end

local base = {}
for name, f in Codec.FIELDS do
	table.insert(base, { name = name, bits = f.bits, shift = f.shift })
end
table.sort(base, function(a, b)
	return a.shift < b.shift
end)
for _, f in base do
	add(f.name, f.shift, f.bits, 0, 0, 0)
end
TOTAL = Codec.MISC_BITS

return Fields
