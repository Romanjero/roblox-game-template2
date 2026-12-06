--!strict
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
