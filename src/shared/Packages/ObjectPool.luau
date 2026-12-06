--!strict
--!optimize 2

-- Zero-GC ObjectPool for Instances / VFX / Projectiles
export type ObjectPool<T> = {
	Get: (self: ObjectPool<T>) -> T,
	Return: (self: ObjectPool<T>, item: T) -> (),
	Prewarm: (self: ObjectPool<T>, count: number) -> (),
	Destroy: (self: ObjectPool<T>) -> (),
}

local FAR_CFRAME = CFrame.new(0, 1e6, 0)

local ObjectPool = {}
ObjectPool.__index = ObjectPool

function ObjectPool.new<T>(template: T & Instance, initialSize: number?, container: Instance?): ObjectPool<T>
	local poolContainer = container or Instance.new("Folder")
	if not container then
		poolContainer.Name = template.Name .. "_Pool"
		poolContainer.Parent = workspace
	end

	local self = setmetatable({
		_template = template,
		_container = poolContainer,
		_ownsContainer = container == nil,
		_free = {} :: { Instance },
		_active = {} :: { [Instance]: boolean },
	}, ObjectPool)

	if initialSize and initialSize > 0 then
		self:Prewarm(initialSize)
	end

	return self :: any
end

local function parkInstance(inst: Instance, container: Instance)
	if inst:IsA("BasePart") then
		inst.Anchored = true
		inst.CFrame = FAR_CFRAME
	elseif inst:IsA("Model") then
		inst:PivotTo(FAR_CFRAME)
	end
	inst.Parent = container
end

function ObjectPool:Prewarm(count: number)
	for _ = 1, count do
		local clone = self._template:Clone()
		parkInstance(clone, self._container)
		table.insert(self._free, clone)
	end
end

function ObjectPool:Get(): any
	local item = table.remove(self._free)
	if not item then
		item = self._template:Clone()
	end
	self._active[item] = true
	return item
end

function ObjectPool:Return(item: Instance)
	if not self._active[item] then
		return
	end
	self._active[item] = nil
	parkInstance(item, self._container)
	table.insert(self._free, item)
end

function ObjectPool:Destroy()
	for _, item in self._free do
		item:Destroy()
	end
	table.clear(self._free)
	for item in self._active do
		item:Destroy()
	end
	table.clear(self._active)
	if self._ownsContainer then
		self._container:Destroy()
	end
end

return ObjectPool
