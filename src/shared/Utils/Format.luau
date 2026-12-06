--!strict
--!native
--!optimize 2

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

local Format = {}

function Format.Abbreviate(n: number, decimals: number?): string
	local abs = math.abs(n)
	if abs < 1000 then
		return tostring(math.floor(n + 0.5))
	end
	local tier = math.min(math.floor(math.log10(abs) / 3), #SUFFIXES - 1)
	local scaled = n / (10 ^ (tier * 3))
	local d = decimals or 1
	local fmt = "%." .. tostring(d) .. "f%s"
	local str = string.format(fmt, scaled, SUFFIXES[tier + 1])
	return (string.gsub(str, "%.0+([A-Za-z]+)$", "%1"))
end

function Format.Commas(n: number): string
	local s = tostring(math.floor(n))
	local k = 1
	while k > 0 do
		s, k = string.gsub(s, "^(-?%d+)(%d%d%d)", "%1,%2")
	end
	return s
end

function Format.Time(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	local h = math.floor(s / 3600)
	local m = math.floor((s % 3600) / 60)
	local sec = s % 60
	if h > 0 then
		return string.format("%02d:%02d:%02d", h, m, sec)
	end
	return string.format("%02d:%02d", m, sec)
end

return Format
