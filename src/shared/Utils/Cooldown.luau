--!strict
--!optimize 2

-- Weak-keyed Cooldown manager (zero leaks when Players/Instances leave)
local Cooldown = {}
Cooldown.__index = Cooldown

export type Cooldown = {
	Check: (self: Cooldown, key: any, duration: number) -> boolean,
	Remaining: (self: Cooldown, key: any) -> number,
	Reset: (self: Cooldown, key: any) -> (),
	Clear: (self: Cooldown) -> (),
}

function Cooldown.new(): Cooldown
	local self = setmetatable({
		_expires = setmetatable({}, { __mode = "k" }) :: { [any]: number },
	}, Cooldown)
	return self :: any
end

function Cooldown:Check(key: any, duration: number): boolean
	local now = os.clock()
	local exp = self._expires[key]
	if exp and now < exp then
		return false
	end
	self._expires[key] = now + duration
	return true
end

function Cooldown:Remaining(key: any): number
	local exp = self._expires[key]
	if not exp then
		return 0
	end
	return math.max(0, exp - os.clock())
end

function Cooldown:Reset(key: any)
	self._expires[key] = nil
end

function Cooldown:Clear()
	table.clear(self._expires)
end

return Cooldown
