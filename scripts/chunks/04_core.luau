local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local StarterPlayer = game:GetService("StarterPlayer")
local function ensureFolder(p: Instance, n: string): Folder
	local e = p:FindFirstChild(n)
	if e and e:IsA("Folder") then return e end
	local f = Instance.new("Folder"); f.Name = n; f.Parent = p; return f
end
local function writeScript(p: Instance, cls: string, n: string, src: string)
	local e = p:FindFirstChild(n)
	if e and e.ClassName == cls then (e :: any).Source = src; return e end
	if e then e:Destroy() end
	local s = Instance.new(cls); s.Name = n; (s :: any).Source = src; s.Parent = p; return s
end
local function appendScript(p: Instance, cls: string, n: string, part: string, reset: boolean)
	local e = p:FindFirstChild(n)
	if not e or e.ClassName ~= cls then
		if e then e:Destroy() end
		e = Instance.new(cls); e.Name = n; (e :: any).Source = ""; e.Parent = p
	end
	if reset then (e :: any).Source = part else (e :: any).Source ..= part end
end
local coreShared = ensureFolder(ReplicatedStorage, "TemplateCore_Shared")
local sharedPkgs = ensureFolder(coreShared, "Packages")
local sharedUtils = ensureFolder(coreShared, "Utils")
local sharedUI = ensureFolder(coreShared, "UI")
local coreServer = ensureFolder(ServerScriptService, "TemplateCore_Server")
local serverPkgs = ensureFolder(coreServer, "Packages")
local serverServices = ensureFolder(coreServer, "CoreServices")
local sps = StarterPlayer:WaitForChild("StarterPlayerScripts")writeScript(sharedPkgs, "ModuleScript", "CmdrClient", [=[--!strict
--!optimize 2

--[[
	Cmdr Client Console (F2) вЂ” Zero-leak Trove UI connected over Blink
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Blink = require(script.Parent.Blink)
local Trove = require(script.Parent.Trove)
local Version = require(script.Parent.Parent.Version)

local CmdrClient = {
	ActivationKey = Enum.KeyCode.F2,
	_trove = Trove.new(),
	_history = {} :: { string },
	_historyIndex = 0,
	_gui = nil :: ScreenGui?,
	_frame = nil :: Frame?,
	_output = nil :: ScrollingFrame?,
	_input = nil :: TextBox?,
}

function CmdrClient:_appendLine(text: string, isError: boolean)
	local out = self._output
	if not out then
		return
	end
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -8, 0, 20)
	lbl.AutomaticSize = Enum.AutomaticSize.Y
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.Code
	lbl.TextSize = 14
	lbl.TextWrapped = true
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = if isError then Color3.fromRGB(255, 110, 110) else Color3.fromRGB(215, 240, 220)
	lbl.Text = text
	lbl.Parent = out

	task.defer(function()
		if out.Parent then
			out.CanvasPosition = Vector2.new(0, math.max(0, out.AbsoluteCanvasSize.Y))
		end
	end)
end

function CmdrClient:_buildUI()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "CmdrConsole"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 1000
	gui.IgnoreGuiInset = true
	gui.Parent = playerGui
	self._trove:Add(gui)

	local frame = Instance.new("Frame")
	frame.Name = "Window"
	frame.Size = UDim2.new(0.65, 0, 0.38, 0)
	frame.Position = UDim2.new(0.175, 0, 0.04, 0)
	frame.BackgroundColor3 = Color3.fromRGB(18, 20, 26)
	frame.BackgroundTransparency = 0.08
	frame.Visible = false
	frame.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(80, 120, 255)
	stroke.Thickness = 1.5
	stroke.Parent = frame

	local header = Instance.new("TextLabel")
	header.Size = UDim2.new(1, -16, 0, 26)
	header.Position = UDim2.new(0, 8, 0, 4)
	header.BackgroundTransparency = 1
	header.Font = Enum.Font.Code
	header.TextSize = 14
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.TextColor3 = Color3.fromRGB(140, 180, 255)
	header.Text = string.format("Cmdr // TemplateCore v%s (F2 to toggle | type 'help')", Version.Version)
	header.Parent = frame

	local out = Instance.new("ScrollingFrame")
	out.Size = UDim2.new(1, -16, 1, -72)
	out.Position = UDim2.new(0, 8, 0, 32)
	out.BackgroundColor3 = Color3.fromRGB(12, 14, 18)
	out.BackgroundTransparency = 0.3
	out.BorderSizePixel = 0
	out.ScrollBarThickness = 5
	out.AutomaticCanvasSize = Enum.AutomaticSize.Y
	out.CanvasSize = UDim2.new(0, 0, 0, 0)
	out.Parent = frame

	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 2)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = out

	local input = Instance.new("TextBox")
	input.Size = UDim2.new(1, -16, 0, 28)
	input.Position = UDim2.new(0, 8, 1, -34)
	input.BackgroundColor3 = Color3.fromRGB(26, 30, 40)
	input.TextColor3 = Color3.fromRGB(245, 245, 255)
	input.PlaceholderText = "> Enter command (help, version, admin, stat, speed, tp, chrono...)"
	input.PlaceholderColor3 = Color3.fromRGB(130, 140, 160)
	input.Font = Enum.Font.Code
	input.TextSize = 14
	input.TextXAlignment = Enum.TextXAlignment.Left
	input.ClearTextOnFocus = false
	input.Text = ""
	input.Parent = frame

	local inCorner = Instance.new("UICorner")
	inCorner.CornerRadius = UDim.new(0, 5)
	inCorner.Parent = input

	self._gui = gui
	self._frame = frame
	self._output = out
	self._input = input

	self._trove:Connect(input.FocusLost, function(enterPressed: boolean)
		if not enterPressed then
			return
		end
		local text = string.gsub(input.Text, "^%s*(.-)%s*$", "%1")
		input.Text = ""
		if #text == 0 then
			return
		end
		table.insert(self._history, text)
		self._historyIndex = #self._history + 1
		self:_appendLine("> " .. text, false)
		Blink.Client.CmdrExecute(text)
		task.defer(function()
			if frame.Visible then
				input:CaptureFocus()
			end
		end)
	end)
end

function CmdrClient:Init()
	self:_buildUI()

	self._trove:Add(Blink.Client.OnCmdrOutput(function(msg: string, isError: boolean)
		self:_appendLine(msg, isError)
	end))

	self._trove:Connect(UserInputService.InputBegan, function(inputObj: InputObject, gameProcessed: boolean)
		if inputObj.KeyCode == self.ActivationKey then
			local frame = self._frame
			local box = self._input
			if not frame or not box then
				return
			end
			if not Players.LocalPlayer:GetAttribute("IsAdmin") then
				return
			end
			frame.Visible = not frame.Visible
			if frame.Visible then
				task.defer(function()
					box:CaptureFocus()
				end)
			else
				box:ReleaseFocus()
			end
		elseif not gameProcessed and self._frame and self._frame.Visible and self._input then
			if inputObj.KeyCode == Enum.KeyCode.Up and #self._history > 0 then
				self._historyIndex = math.max(1, self._historyIndex - 1)
				self._input.Text = self._history[self._historyIndex] or ""
			elseif inputObj.KeyCode == Enum.KeyCode.Down and #self._history > 0 then
				self._historyIndex = math.min(#self._history + 1, self._historyIndex + 1)
				self._input.Text = self._history[self._historyIndex] or ""
			end
		end
	end)
end

function CmdrClient:Destroy()
	self._trove:Clean()
end

return CmdrClient
]=])
writeScript(sharedPkgs, "ModuleScript", "ObjectPool", [[--!strict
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
]])
writeScript(sharedPkgs, "ModuleScript", "Observers", [[--!strict
--!optimize 2

-- Leak-free reactive Observers (Player, Character, Tag, Attribute, Property, Children)
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

export type Cleanup = (() -> ())?

local Observers = {}

function Observers.observeTag(tag: string, callback: (instance: Instance) -> Cleanup, ancestors: { Instance }?): () -> ()
	local cleanups: { [Instance]: () -> () } = {}
	local active = true

	local function isAllowed(inst: Instance): boolean
		if not ancestors then
			return true
		end
		for _, anc in ancestors do
			if inst:IsDescendantOf(anc) then
				return true
			end
		end
		return false
	end

	local function onAdded(inst: Instance)
		if not active or cleanups[inst] or not isAllowed(inst) then
			return
		end
		task.spawn(function()
			if not active or not CollectionService:HasTag(inst, tag) then
				return
			end
			local cleanup = callback(inst)
			if typeof(cleanup) == "function" then
				if active and CollectionService:HasTag(inst, tag) then
					cleanups[inst] = cleanup
				else
					task.spawn(cleanup)
				end
			end
		end)
	end

	local function onRemoved(inst: Instance)
		local cleanup = cleanups[inst]
		if cleanup then
			cleanups[inst] = nil
			task.spawn(cleanup)
		end
	end

	local addedConn = CollectionService:GetInstanceAddedSignal(tag):Connect(onAdded)
	local removedConn = CollectionService:GetInstanceRemovedSignal(tag):Connect(onRemoved)

	for _, inst in CollectionService:GetTagged(tag) do
		onAdded(inst)
	end

	return function()
		active = false
		addedConn:Disconnect()
		removedConn:Disconnect()
		for inst, cleanup in cleanups do
			cleanups[inst] = nil
			task.spawn(cleanup)
		end
	end
end

function Observers.observePlayer(callback: (player: Player) -> Cleanup): () -> ()
	local cleanups: { [Player]: () -> () } = {}
	local active = true

	local function onAdded(player: Player)
		if not active or cleanups[player] then
			return
		end
		task.spawn(function()
			if not active or player.Parent ~= Players then
				return
			end
			local cleanup = callback(player)
			if typeof(cleanup) == "function" then
				if active and player.Parent == Players then
					cleanups[player] = cleanup
				else
					task.spawn(cleanup)
				end
			end
		end)
	end

	local function onRemoving(player: Player)
		local cleanup = cleanups[player]
		if cleanup then
			cleanups[player] = nil
			task.spawn(cleanup)
		end
	end

	local addedConn = Players.PlayerAdded:Connect(onAdded)
	local removingConn = Players.PlayerRemoving:Connect(onRemoving)

	for _, player in Players:GetPlayers() do
		onAdded(player)
	end

	return function()
		active = false
		addedConn:Disconnect()
		removingConn:Disconnect()
		for player, cleanup in cleanups do
			cleanups[player] = nil
			task.spawn(cleanup)
		end
	end
end

function Observers.observeCharacter(callback: (player: Player, character: Model) -> Cleanup): () -> ()
	return Observers.observePlayer(function(player: Player)
		local charCleanup: (() -> ())? = nil
		local active = true

		local function onChar(char: Model)
			if charCleanup then
				local old = charCleanup
				charCleanup = nil
				task.spawn(old)
			end
			task.spawn(function()
				if not active or player.Character ~= char then
					return
				end
				local cleanup = callback(player, char)
				if typeof(cleanup) == "function" then
					if active and player.Character == char then
						charCleanup = cleanup
					else
						task.spawn(cleanup)
					end
				end
			end)
		end

		local addedConn = player.CharacterAdded:Connect(onChar)
		local removingConn = player.CharacterRemoving:Connect(function()
			if charCleanup then
				local old = charCleanup
				charCleanup = nil
				task.spawn(old)
			end
		end)

		if player.Character then
			onChar(player.Character)
		end

		return function()
			active = false
			addedConn:Disconnect()
			removingConn:Disconnect()
			if charCleanup then
				local old = charCleanup
				charCleanup = nil
				task.spawn(old)
			end
		end
	end)
end

function Observers.observeAttribute(instance: Instance, name: string, callback: (value: any) -> Cleanup): () -> ()
	local currentCleanup: (() -> ())? = nil
	local active = true

	local function onChanged()
		if currentCleanup then
			local old = currentCleanup
			currentCleanup = nil
			task.spawn(old)
		end
		if not active then
			return
		end
		local value = instance:GetAttribute(name)
		if value ~= nil then
			local cleanup = callback(value)
			if typeof(cleanup) == "function" then
				if active then
					currentCleanup = cleanup
				else
					task.spawn(cleanup)
				end
			end
		end
	end

	local conn = instance:GetAttributeChangedSignal(name):Connect(onChanged)
	onChanged()

	return function()
		active = false
		conn:Disconnect()
		if currentCleanup then
			local old = currentCleanup
			currentCleanup = nil
			task.spawn(old)
		end
	end
end

function Observers.observeProperty(instance: Instance, property: string, callback: (value: any) -> Cleanup): () -> ()
	local currentCleanup: (() -> ())? = nil
	local active = true

	local function onChanged()
		if currentCleanup then
			local old = currentCleanup
			currentCleanup = nil
			task.spawn(old)
		end
		if not active then
			return
		end
		local value = (instance :: any)[property]
		local cleanup = callback(value)
		if typeof(cleanup) == "function" then
			if active then
				currentCleanup = cleanup
			else
				task.spawn(cleanup)
			end
		end
	end

	local conn = instance:GetPropertyChangedSignal(property):Connect(onChanged)
	onChanged()

	return function()
		active = false
		conn:Disconnect()
		if currentCleanup then
			local old = currentCleanup
			currentCleanup = nil
			task.spawn(old)
		end
	end
end

return Observers
]])
writeScript(sharedPkgs, "ModuleScript", "Shake", [[--!strict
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
]])
writeScript(sharedPkgs, "ModuleScript", "Signal", [[--!strict
--!optimize 2

-- Ultra-fast linked-list Signal with coroutine thread pooling (zero BindableEvent overhead)
local freeThreads: { thread } = {}

local function runCallback(callback: (...any) -> (), thread: thread, ...: any)
	callback(...)
	table.insert(freeThreads, thread)
end

local function yielder()
	while true do
		runCallback(coroutine.yield())
	end
end

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
	Destroy: (self: Connection) -> (),
}

export type Signal<T...> = {
	Connect: (self: Signal<T...>, fn: (T...) -> ()) -> Connection,
	Once: (self: Signal<T...>, fn: (T...) -> ()) -> Connection,
	Wait: (self: Signal<T...>) -> T...,
	Fire: (self: Signal<T...>, T...) -> (),
	DisconnectAll: (self: Signal<T...>) -> (),
	Destroy: (self: Signal<T...>) -> (),
}

type Node = {
	_signal: any,
	_fn: (...any) -> (),
	_next: Node?,
	Connected: boolean,
	Disconnect: (self: Node) -> (),
	Destroy: (self: Node) -> (),
}

local Connection = {}
Connection.__index = Connection

function Connection:Disconnect()
	if not self.Connected then
		return
	end
	self.Connected = false
	local sig = self._signal
	if sig._head == self then
		sig._head = self._next
	else
		local prev = sig._head
		while prev and prev._next ~= self do
			prev = prev._next
		end
		if prev then
			prev._next = self._next
		end
	end
	self._next = nil
	self._signal = nil
end

Connection.Destroy = Connection.Disconnect

local Signal = {}
Signal.__index = Signal

function Signal.new<T...>(): Signal<T...>
	return setmetatable({
		_head = nil :: Node?,
	}, Signal) :: any
end

function Signal:Connect(fn: (...any) -> ()): Connection
	local node: Node = setmetatable({
		_signal = self,
		_fn = fn,
		_next = self._head,
		Connected = true,
	}, Connection) :: any
	self._head = node
	return node :: any
end

function Signal:Once(fn: (...any) -> ()): Connection
	local conn: Connection
	conn = self:Connect(function(...: any)
		conn:Disconnect()
		fn(...)
	end)
	return conn
end

function Signal:Wait(): ...any
	local running = coroutine.running()
	self:Once(function(...: any)
		if coroutine.status(running) == "suspended" then
			task.spawn(running, ...)
		end
	end)
	return coroutine.yield()
end

function Signal:Fire(...: any)
	local node = self._head
	while node do
		local nextNode = node._next
		if node.Connected then
			local thread = table.remove(freeThreads)
			if not thread then
				thread = coroutine.create(yielder)
				coroutine.resume(thread)
			end
			task.spawn(thread, node._fn, thread, ...)
		end
		node = nextNode
	end
end

function Signal:DisconnectAll()
	local node = self._head
	self._head = nil
	while node do
		node.Connected = false
		local nextNode = node._next
		node._next = nil
		node._signal = nil
		node = nextNode
	end
end

Signal.Destroy = Signal.DisconnectAll

return Signal
]])
writeScript(sharedPkgs, "ModuleScript", "SpatialZone", [[--!strict
--!native
--!optimize 2

-- Ultra-lightweight replacement for ZonePlus using WorldRoot:GetPartBoundsInBox + Trove + Signal
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Trove = require(script.Parent.Trove)
local Signal = require(script.Parent.Signal)

export type SpatialZone = {
	PlayerEntered: Signal.Signal<Player>,
	PlayerExited: Signal.Signal<Player>,
	GetPlayers: (self: SpatialZone) -> { Player },
	Destroy: (self: SpatialZone) -> (),
}

local SpatialZone = {}
SpatialZone.__index = SpatialZone

function SpatialZone.new(partOrCFrame: BasePart | CFrame, size: Vector3?, pollRate: number?): SpatialZone
	local trove = Trove.new()
	local entered = trove:Add(Signal.new())
	local exited = trove:Add(Signal.new())

	local isPart = typeof(partOrCFrame) == "Instance"
	local cf: CFrame = if isPart then (partOrCFrame :: BasePart).CFrame else (partOrCFrame :: CFrame)
	local boxSize: Vector3 = if isPart then (partOrCFrame :: BasePart).Size else (size or Vector3.new(10, 10, 10))
	local interval = 1 / (pollRate or 10)

	local inside: { [Player]: boolean } = {}
	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Include

	local elapsed = 0
	trove:Connect(RunService.Heartbeat, function(dt: number)
		elapsed += dt
		if elapsed < interval then
			return
		end
		elapsed = 0

		if isPart then
			local p = partOrCFrame :: BasePart
			if not p.Parent then
				return
			end
			cf = p.CFrame
			boxSize = p.Size
		end

		local hrps = {}
		local hrpToPlayer: { [BasePart]: Player } = {}
		for _, player in Players:GetPlayers() do
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				table.insert(hrps, hrp)
				hrpToPlayer[hrp] = player
			end
		end

		overlapParams.FilterDescendantsInstances = hrps
		local hits = workspace:GetPartBoundsInBox(cf, boxSize, overlapParams)

		local nowInside: { [Player]: boolean } = {}
		for _, hit in hits do
			local plr = hrpToPlayer[hit]
			if plr then
				nowInside[plr] = true
				if not inside[plr] then
					inside[plr] = true
					entered:Fire(plr)
				end
			end
		end

		for plr in inside do
			if not nowInside[plr] then
				inside[plr] = nil
				exited:Fire(plr)
			end
		end
	end)

	trove:Connect(Players.PlayerRemoving, function(plr: Player)
		if inside[plr] then
			inside[plr] = nil
			exited:Fire(plr)
		end
	end)

	local self = setmetatable({
		PlayerEntered = entered,
		PlayerExited = exited,
		_trove = trove,
		_inside = inside,
	}, SpatialZone)

	return self :: any
end

function SpatialZone:GetPlayers(): { Player }
	local list = {}
	for plr in self._inside do
		table.insert(list, plr)
	end
	return list
end

function SpatialZone:Destroy()
	self._trove:Destroy()
	table.clear(self._inside)
end

return SpatialZone
]])
writeScript(sharedPkgs, "ModuleScript", "Spring", [[--!strict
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
]])
writeScript(sharedPkgs, "ModuleScript", "Trove", [[--!strict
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
]])
writeScript(sharedUtils, "ModuleScript", "AnimationService", [[--!strict
--!optimize 2

-- Cached Animator track loader with WeakTable (zero leaks when characters respawn)
local AnimationService = {}
local trackCache: { [Animator]: { [string]: AnimationTrack } } = setmetatable({}, { __mode = "k" }) :: any

local function getAnimator(character: Model): Animator?
	local hum = character:FindFirstChildOfClass("Humanoid")
	if not hum then
		return nil
	end
	local animator = hum:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = hum
	end
	return animator
end

function AnimationService.Play(character: Model, animationId: string, fadeTime: number?, weight: number?, speed: number?): AnimationTrack?
	local animator = getAnimator(character)
	if not animator then
		return nil
	end

	local cache = trackCache[animator]
	if not cache then
		cache = {}
		trackCache[animator] = cache
	end

	local track = cache[animationId]
	if not track then
		local anim = Instance.new("Animation")
		anim.AnimationId = animationId
		track = animator:LoadAnimation(anim)
		anim:Destroy()
		cache[animationId] = track
	end

	track:Play(fadeTime or 0.1, weight or 1, speed or 1)
	return track
end

function AnimationService.Stop(character: Model, animationId: string, fadeTime: number?)
	local animator = getAnimator(character)
	if not animator then
		return
	end
	local cache = trackCache[animator]
	if cache and cache[animationId] then
		cache[animationId]:Stop(fadeTime or 0.1)
	end
end

return AnimationService
]])
writeScript(sharedUtils, "ModuleScript", "Chance", [[--!strict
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
]])
writeScript(sharedUtils, "ModuleScript", "ClientProfile", [[--!strict
--!optimize 2

local HttpService = game:GetService("HttpService")
local Core = script.Parent.Parent
local Blink = require(Core.Packages.Blink)
local Signal = require(Core.Packages.Signal)

local ClientProfile = {
	Data = {} :: { [string]: any },
	Changed = Signal.new(),
}

Blink.Client.OnProfilePatch(function(key: string, jsonValue: string)
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, jsonValue)
	if not ok then
		return
	end
	if key == "__FULL__" and typeof(decoded) == "table" then
		ClientProfile.Data = decoded
		ClientProfile.Changed:Fire("__FULL__", decoded)
	else
		ClientProfile.Data[key] = decoded
		ClientProfile.Changed:Fire(key, decoded)
	end
end)

function ClientProfile.Get(key: string): any
	return ClientProfile.Data[key]
end

function ClientProfile.Refresh()
	Blink.Client.RequestProfile()
end

return ClientProfile
]])
return "Core chunk 4 OK"
