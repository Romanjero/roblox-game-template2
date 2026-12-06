--!strict
--!native
--!optimize 2

-- Analytical damped harmonic oscillator Spring (number & Vector3)
export type Spring<T> = {
	Position: T,
	Velocity: T,
	Target: T,
	Damper: number,
	Speed: number,
	Update: (self: Spring<T>, dt: number) -> T,
	Impulse: (self: Spring<T>, velocity: T) -> (),
	TimeSkip: (self: Spring<T>, dt: number) -> (),
}

local Spring = {}
Spring.__index = Spring

function Spring.new<T>(initial: T, speed: number?, damper: number?): Spring<T>
	local zero: any = if typeof(initial) == "Vector3" then Vector3.zero else 0
	local self = setmetatable({
		Position = initial,
		Velocity = zero,
		Target = initial,
		Damper = damper or 1,
		Speed = speed or 12,
	}, Spring)
	return self :: any
end

function Spring:Impulse(velocity: any)
	self.Velocity = self.Velocity + velocity
end

function Spring:Update(dt: number): any
	local d = self.Damper
	local s = self.Speed
	local p0 = self.Position
	local v0 = self.Velocity
	local t = self.Target

	local h = dt * s
	if h <= 0 then
		return p0
	end

	local offset = p0 - t
	local decay = math.exp(-d * h)

	local p1: any
	local v1: any

	if d == 1 then
		-- Critically damped
		p1 = t + (offset * (1 + h) + v0 * (dt)) * decay
		v1 = (v0 * (1 - h) - offset * (s * h)) * decay
	elseif d < 1 then
		-- Underdamped
		local c = math.sqrt(1 - d * d)
		local ch = c * h
		local cos = math.cos(ch)
		local sin = math.sin(ch)
		local k = sin / c
		p1 = t + (offset * (cos + d * k) + v0 * (k / s)) * decay
		v1 = (v0 * (cos - d * k) - offset * (s * k)) * decay
	else
		-- Overdamped
		local c = math.sqrt(d * d - 1)
		local r1 = -s * (d - c)
		local r2 = -s * (d + c)
		local e1 = math.exp(r1 * dt)
		local e2 = math.exp(r2 * dt)
		local c2 = (v0 - offset * r1) / (r2 - r1)
		local c1 = offset - c2
		p1 = t + c1 * e1 + c2 * e2
		v1 = c1 * r1 * e1 + c2 * r2 * e2
	end

	self.Position = p1
	self.Velocity = v1
	return p1
end

Spring.TimeSkip = Spring.Update

return Spring
