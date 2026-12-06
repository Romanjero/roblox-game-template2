--!strict
--!native
--!optimize 2

local Chance = {}

function Chance.Roll(probability: number, rng: Random?): boolean
	local r = if rng then rng:NextNumber() else math.random()
	return r <= probability
end

function Chance.PickWeighted<T>(entries: { { Item: T, Weight: number } }, rng: Random?): T?
	local total = 0
	for i = 1, #entries do
		local w = entries[i].Weight
		if w > 0 then
			total += w
		end
	end
	if total <= 0 then
		return nil
	end
	local roll = (if rng then rng:NextNumber() else math.random()) * total
	local accum = 0
	for i = 1, #entries do
		local w = entries[i].Weight
		if w > 0 then
			accum += w
			if roll <= accum then
				return entries[i].Item
			end
		end
	end
	return entries[#entries].Item
end

return Chance
