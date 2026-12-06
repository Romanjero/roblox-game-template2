--!strict
--!native
--!optimize 2

-- Zero-leak procedural Perlin camera/UI Shake
local RunService = game:GetService("RunService")
local Trove = require(script.Parent.Trove)

export type Shake = {
	Amplitude: number,
	Frequency: number,
	FadeInTime: number,
	FadeOutTime: number,
	SustainTime: number,
	PositionInfluence: Vector3,
	RotationInfluence: Vector3,
	Start: (self: Shake) -> (),
	Stop: (self: Shake) -> (),
	BindToRenderStep: (self: Shake, name: string, priority: number, fn: (pos: Vector3, rot: Vector3, done: boolean) -> ()) -> (),
	Destroy: (self: Shake) -> (),
}

local Shake = {}
Shake.__index = Shake

function Shake.new(): Shake
	local self = setmetatable({
		Amplitude = 1,
		Frequency = 1,
		FadeInTime = 0.1,
		FadeOutTime = 0.5,
		SustainTime = 0,
		PositionInfluence = Vector3.one,
		RotationInfluence = Vector3.one,
		_running = false,
		_startTime = 0,
		_seed = math.random() * 1000,
		_trove = Trove.new(),
	}, Shake)
	return self :: any
end

function Shake:Start()
	self._running = true
	self._startTime = os.clock()
end

function Shake:Stop()
	self._running = false
end

function Shake:Update(): (Vector3, Vector3, boolean)
	if not self._running then
		return Vector3.zero, Vector3.zero, true
	end

	local elapsed = os.clock() - self._startTime
	local total = self.FadeInTime + self.SustainTime + self.FadeOutTime
	if elapsed >= total then
		self._running = false
		return Vector3.zero, Vector3.zero, true
	end

	local envelope = 1
	if self.FadeInTime > 0 and elapsed < self.FadeInTime then
		envelope = elapsed / self.FadeInTime
	elseif self.FadeOutTime > 0 and elapsed > (self.FadeInTime + self.SustainTime) then
		envelope = 1 - ((elapsed - self.FadeInTime - self.SustainTime) / self.FadeOutTime)
	end

	local t = elapsed * self.Frequency * 10 + self._seed
	local amp = self.Amplitude * envelope
	local pos = Vector3.new(
		math.noise(t, 0.1) * self.PositionInfluence.X,
		math.noise(0.2, t) * self.PositionInfluence.Y,
		math.noise(t, t) * self.PositionInfluence.Z
	) * amp
	local rot = Vector3.new(
		math.noise(t + 10, 0.3) * self.RotationInfluence.X,
		math.noise(0.4, t + 10) * self.RotationInfluence.Y,
		math.noise(t + 10, t + 10) * self.RotationInfluence.Z
	) * amp

	return pos, rot, false
end

function Shake:BindToRenderStep(name: string, priority: number, fn: (pos: Vector3, rot: Vector3, done: boolean) -> ())
	self._trove:BindToRenderStep(name, priority, function()
		local pos, rot, done = self:Update()
		fn(pos, rot, done)
		if done then
			self._trove:Clean()
		end
	end)
end

function Shake:Destroy()
	self._running = false
	self._trove:Destroy()
end

return Shake
