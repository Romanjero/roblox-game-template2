--!strict
--!optimize 2

-- High-performance zero-leak cleanup container (Trove API compatible)
local RunService = game:GetService("RunService")

local FN_MARKER = newproxy()
local THREAD_MARKER = newproxy()

export type Trove = {
	_objects: { { any } },
	_cleaning: boolean,
	Add: <T>(self: Trove, object: T, cleanupMethod: string?) -> T,
	Connect: (self: Trove, signal: any, fn: (...any) -> ()) -> any,
	BindToRenderStep: (self: Trove, name: string, priority: number, fn: (dt: number) -> ()) -> (),
	Clone: <T>(self: Trove, instance: T & Instance) -> T,
	Construct: <T, A...>(self: Trove, class: { new: (A...) -> T } | ((A...) -> T), A...) -> T,
	Extend: (self: Trove) -> Trove,
	AttachToInstance: (self: Trove, instance: Instance) -> RBXScriptConnection,
	Remove: (self: Trove, object: any) -> boolean,
	Clean: (self: Trove) -> (),
	Destroy: (self: Trove) -> (),
}

local Trove = {}
Trove.__index = Trove

local function getCleanupMethod(object: any, cleanupMethod: string?): any
	local t = typeof(object)
	if t == "function" then
		return FN_MARKER
	elseif t == "thread" then
		return THREAD_MARKER
	end
	if cleanupMethod then
		return cleanupMethod
	end
	if t == "Instance" then
		return "Destroy"
	elseif t == "RBXScriptConnection" then
		return "Disconnect"
	elseif t == "table" then
		if typeof(object.Destroy) == "function" then
			return "Destroy"
		elseif typeof(object.Disconnect) == "function" then
			return "Disconnect"
		elseif typeof(object.Clean) == "function" then
			return "Clean"
		elseif typeof(object.Cancel) == "function" then
			return "Cancel"
		end
	end
	error("Trove: Failed to determine cleanup method for object of type " .. t, 3)
end

local function cleanupObject(object: any, method: any)
	if method == FN_MARKER then
		(object :: () -> ())()
	elseif method == THREAD_MARKER then
		pcall(task.cancel, object :: thread)
	else
		object[method](object)
	end
end

function Trove.new(): Trove
	local self = setmetatable({
		_objects = {},
		_cleaning = false,
	}, Trove)
	return self :: any
end

-- Backwards-compatible alias for Dumpster code
Trove.New = Trove.new

function Trove:Add<T>(object: T, cleanupMethod: string?): T
	if self._cleaning then
		error("Trove: Cannot call Add while cleaning", 2)
	end
	local method = getCleanupMethod(object, cleanupMethod)
	table.insert(self._objects, { object, method })
	return object
end

function Trove:Connect(signal: any, fn: (...any) -> ()): any
	if self._cleaning then
		error("Trove: Cannot call Connect while cleaning", 2)
	end
	return self:Add(signal:Connect(fn))
end

function Trove:BindToRenderStep(name: string, priority: number, fn: (dt: number) -> ())
	if self._cleaning then
		error("Trove: Cannot call BindToRenderStep while cleaning", 2)
	end
	RunService:BindToRenderStep(name, priority, fn)
	self:Add(function()
		RunService:UnbindFromRenderStep(name)
	end)
end

function Trove:Clone<T>(instance: T & Instance): T
	if self._cleaning then
		error("Trove: Cannot call Clone while cleaning", 2)
	end
	return self:Add((instance :: Instance):Clone()) :: any
end

function Trove:Construct(class: any, ...: any): any
	if self._cleaning then
		error("Trove: Cannot call Construct while cleaning", 2)
	end
	local obj = if typeof(class) == "table" then class.new(...) else class(...)
	return self:Add(obj)
end

function Trove:Extend(): Trove
	if self._cleaning then
		error("Trove: Cannot call Extend while cleaning", 2)
	end
	return self:Construct(Trove)
end

function Trove:AttachToInstance(instance: Instance): RBXScriptConnection
	assert(instance:IsDescendantOf(game), "Trove: Instance is not a descendant of game")
	return self:Connect(instance.Destroying, function()
		self:Destroy()
	end)
end

function Trove:Remove(object: any): boolean
	if self._cleaning then
		error("Trove: Cannot call Remove while cleaning", 2)
	end
	local objects = self._objects
	for i = #objects, 1, -1 do
		local entry = objects[i]
		if entry[1] == object then
			local n = #objects
			objects[i] = objects[n]
			objects[n] = nil
			cleanupObject(entry[1], entry[2])
			return true
		end
	end
	return false
end

function Trove:Clean()
	if self._cleaning then
		return
	end
	self._cleaning = true
	local objects = self._objects
	for i = #objects, 1, -1 do
		local entry = objects[i]
		objects[i] = nil
		cleanupObject(entry[1], entry[2])
	end
	self._cleaning = false
end

function Trove:Destroy()
	self:Clean()
end

return Trove
