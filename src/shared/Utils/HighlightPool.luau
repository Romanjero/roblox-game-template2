--!strict
--!optimize 2

-- Pooled Highlight manager (respects Roblox's 31-Highlight engine limit)
local MAX_HIGHLIGHTS = 24
local freePool: { Highlight } = {}
local activeMap: { [Instance]: Highlight } = setmetatable({}, { __mode = "k" }) :: any

local HighlightPool = {}

function HighlightPool.Attach(adornee: Instance, fillColor: Color3?, outlineColor: Color3?, fillTransparency: number?): Highlight?
	if activeMap[adornee] then
		return activeMap[adornee]
	end
	local h = table.remove(freePool)
	if not h then
		local activeCount = 0
		for _ in activeMap do
			activeCount += 1
		end
		if activeCount >= MAX_HIGHLIGHTS then
			return nil
		end
		h = Instance.new("Highlight")
	end
	h.FillColor = fillColor or Color3.fromRGB(255, 255, 255)
	h.OutlineColor = outlineColor or Color3.fromRGB(255, 255, 255)
	h.FillTransparency = fillTransparency or 0.75
	h.OutlineTransparency = 0
	h.Adornee = adornee
	h.Enabled = true
	h.Parent = adornee
	activeMap[adornee] = h
	return h
end

function HighlightPool.Detach(adornee: Instance)
	local h = activeMap[adornee]
	if not h then
		return
	end
	activeMap[adornee] = nil
	h.Enabled = false
	h.Adornee = nil
	h.Parent = nil
	table.insert(freePool, h)
end

return HighlightPool
