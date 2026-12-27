--!strict
local PlayerService = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Entities = require(script.Parent.Entities)
local Players = require(script.Parent.Players)

local IS_SERVER = RunService:IsServer()
local IS_STUDIO = RunService:IsStudio()
local DBG = "Quanta_Dbg"
local FOLDER = "QuantaRemotes"
local HIST = 120
local PERIOD = 0.25
local POLL = 0.5
local MAX_ROWS = 64
local TU = 100000
local STAMP_TICK = 1048576

local Debug = {}

local function noop() end

local served: (() -> ())? = nil
local panel: (() -> ())? = nil
local irisManual = false

local function ownerName(e: any): string
	if not e then
		return ""
	end
	if e.owner then
		return e.owner.Name
	end
	return "server"
end

local function serverInfo(impl: any, opts: any): { [string]: any }
	local st = impl.stats
	local cfg = impl.cfg
	local now = impl.serverTime()
	local T = impl.tick()
	local wantPos = type(opts) == "table" and opts.positions == true
	local rows = {}
	local used = 0
	for slot = 0, (cfg.slots or 128) - 1 do
		local key = impl.keyOf(slot)
		if key ~= nil then
			used += 1
			if #rows < MAX_ROWS then
				local e = Entities.fromSlot(slot)
				local own = e and Players.OWN[e]
				local px, py, pz
				if wantPos then
					px, py, pz = impl.GetAtTimeSlot(slot, now - 1 / cfg.rate)
				end
				table.insert(rows, {
					slot = slot,
					id = if e then e.id else nil,
					kind = if e then e.type else tostring(key),
					owner = if e then ownerName(e) else "server",
					paused = if e then e.paused else false,
					hist = if e then Entities.historySize(e) else -1,
					age = if own and own.has then math.round(own.age * 1000) else -1,
					x = px,
					y = py,
					z = pz,
				})
			end
		end
	end
	local clients = {}
	if impl.clientInfo then
		for _, c in impl.clientInfo() do
			table.insert(clients, {
				name = if typeof(c.player) == "Instance" then c.player.Name else tostring(c.player),
				userId = if typeof(c.player) == "Instance" then (c.player :: Player).UserId else 0,
				lastAck = c.lastAck,
				lag = if c.lastAck >= 0 then T - c.lastAck else -1,
				seq = c.seq,
				bytes = c.bytes,
			})
		end
	end
	return {
		t = now,
		tick = T,
		rate = cfg.rate,
		slots = cfg.slots,
		used = used,
		entities = #Entities.all(),
		cpu = st.cpu,
		ticks = st.ticks,
		records = st.records,
		keyframes = st.keyframes,
		deferred = st.deferred,
		upBytes = st.upBytes,
		upPackets = st.upPackets,
		upRejected = st.upRejected,
		upStale = st.upStale,
		upJunk = st.upJunk,
		rows = rows,
		clients = clients,
	}
end

function Debug.serve(impl: any): () -> ()
	if not IS_SERVER or not IS_STUDIO then
		return noop
	end
	if served then
		return served
	end
	local folder = ReplicatedStorage:FindFirstChild(FOLDER)
	if not folder then
		local f = Instance.new("Folder")
		f.Name = FOLDER
		f.Parent = ReplicatedStorage
		folder = f
	end
	if (folder :: Instance):FindFirstChild(DBG) then
		return noop
	end
	local remote = Instance.new("RemoteFunction")
	remote.Name = DBG
	remote.Parent = folder
	local viewers: { [Player]: boolean } = {}
	local ownStats = false
	local function setStats(on: boolean)
		if impl.setStats then
			impl.setStats(on)
		end
	end
	remote.OnServerInvoke = function(player: Player, cmd: any, opts: any): any
		if cmd == "close" then
			viewers[player] = nil
			if ownStats and next(viewers) == nil then
				ownStats = false
				setStats(false)
			end
			return nil
		end
		viewers[player] = true
		if not ownStats and impl.cfg.stats ~= true then
			ownStats = true
			setStats(true)
		end
		return serverInfo(impl, opts)
	end
	local leave = PlayerService.PlayerRemoving:Connect(function(p: Player)
		viewers[p] = nil
	end)
	local done = false
	local function stop()
		if done then
			return
		end
		done = true
		served = nil
		leave:Disconnect()
		if ownStats then
			ownStats = false
			setStats(false)
		end
		remote.OnServerInvoke = nil
		remote:Destroy()
	end
	served = stop
	return stop
end

local function fmt(n: number?, d: number?): string
	if n == nil or n ~= n then
		return "-"
	end
	return string.format("%." .. tostring(d or 1) .. "f", n)
end

local function push(list: { number }, v: number)
	if #list >= HIST then
		table.remove(list, 1)
	end
	table.insert(list, v)
end

local function findIris(arg: any): any
	if type(arg) == "table" and type(arg.Init) == "function" then
		return arg
	end
	local pk = ReplicatedStorage:FindFirstChild("Packages")
	local m = (pk and pk:FindFirstChild("Iris")) or ReplicatedStorage:FindFirstChild("Iris")
	if m and m:IsA("ModuleScript") then
		return (require :: any)(m)
	end
	warn("Quanta.Debug: pass the Iris module, or put Iris at ReplicatedStorage.Packages.Iris")
	return nil
end

local function partOf(m: Instance?): BasePart?
	if not m then
		return nil
	end
	if m:IsA("BasePart") then
		return m
	end
	if m:IsA("Model") then
		return m.PrimaryPart
	end
	return nil
end

local function grid(I: any, heads: { string }, rows: { { string } })
	I.Table({ #heads, true, true, true, true })
	for i, h in heads do
		I.SetHeaderColumnIndex(i)
		I.Text({ h })
	end
	for _, row in rows do
		I.NextRow()
		for i, v in row do
			I.SetColumnIndex(i)
			I.Text({ v })
		end
	end
	I.End()
end

local function mountClient(impl: any, arg: any): () -> ()
	local opts: any = if type(arg) == "table" and type(arg.Init) ~= "function" then arg else nil
	local I: any = findIris(if opts then opts.iris else arg)
	if not I then
		return noop
	end
	local internal = I.Internal
	local ownLoop: RBXScriptConnection? = nil
	if not internal._started then
		I.Init(nil, false, true)
		irisManual = true
	end
	local cfg = impl.cfg
	local stats = impl.stats
	local hadStats = cfg.stats == true
	if not hadStats then
		cfg.stats = true
		if impl.setStats then
			impl.setStats(true)
		end
	end
	local Codec = require(script.Parent.Codec) :: any
	local rate: number = Codec.RATE
	local me = PlayerService.LocalPlayer

	local inKB, delayMs, jitMs, outKB, encMs = {}, {}, {}, {}, {}
	local inState, delayState, jitState = I.State(inKB), I.State(delayMs), I.State(jitMs)
	local outState, encState = I.State(outKB), I.State(encMs)
	local winSize = I.State(Vector2.new(620, 460))
	local winPos = I.State(Vector2.new(24, 96))
	local tabIndex = I.State(1)
	local gizState = I.State(opts ~= nil and opts.gizmos == true)
	local ghostState = I.State(opts ~= nil and opts.ghosts == true)

	local tap = { bytes = 0, packets = 0, lost = 0, jitter = 0, lastSeq = -1, lastT = -1, lastSend = 0, lastArr = 0 }
	local snapConn: RBXScriptConnection? = nil
	local function connectTap()
		local folder = ReplicatedStorage:FindFirstChild(FOLDER)
		local snap = folder and folder:FindFirstChild("Quanta_Snap")
		if not snap or not snap:IsA("UnreliableRemoteEvent") then
			return
		end
		snapConn = snap.OnClientEvent:Connect(function(b: any)
			if typeof(b) ~= "buffer" then
				return
			end
			local arr = os.clock()
			local len = buffer.len(b)
			tap.bytes += len
			tap.packets += 1
			if len < 8 then
				return
			end
			local s16 = buffer.readu16(b, 0)
			local t16 = buffer.readu16(b, 2)
			local toff = buffer.readu16(b, 4)
			if tap.lastSeq >= 0 then
				local gap = (s16 - tap.lastSeq) % 65536
				if gap > 1 and gap < 32768 then
					tap.lost += gap - 1
				end
			end
			tap.lastSeq = s16
			local T
			if tap.lastT >= 0 then
				T = tap.lastT + (t16 - tap.lastT % 65536 + 32768) % 65536 - 32768
			else
				T = t16
			end
			local send = ((T * TU) // rate + toff) / TU
			if tap.lastT >= 0 and T > tap.lastT then
				local d = (arr - tap.lastArr) - (send - tap.lastSend)
				tap.jitter += (math.abs(d) - tap.jitter) / 16
			end
			if T >= tap.lastT then
				tap.lastT = T
				tap.lastSend = send
				tap.lastArr = arr
			end
		end)
	end
	connectTap()

	local cur = {
		kb = 0,
		pps = 0,
		loss = 0,
		d = 0,
		target = nil :: number?,
		lm = nil :: number?,
		ldev = nil :: number?,
		offset = nil :: number?,
		cpu = nil :: number?,
		extrap = nil :: number?,
		extrapRate = nil :: number?,
		outKB = 0,
		enc = nil :: number?,
	}
	local lastSample = os.clock()
	local lastBytes, lastPackets, lastLost = 0, 0, 0
	local lastFrames, lastCpu, lastExtrap = stats.frames or 0, stats.cpu or 0, stats.extrap or 0
	local server: { [string]: any }? = nil
	local prevServer: { [string]: any }? = nil
	local clientKB: { [string]: number } = {}
	local busy = false
	local lastPoll = 0
	local alive = true
	local rf: RemoteFunction? = nil

	local function poll()
		if busy then
			return
		end
		if not rf or not rf.Parent then
			local f = ReplicatedStorage:FindFirstChild(FOLDER)
			local r = f and f:FindFirstChild(DBG)
			rf = if r and r:IsA("RemoteFunction") then r else nil
		end
		local remote = rf
		if not remote then
			return
		end
		busy = true
		local opts = { positions = gizState:get() and ghostState:get() }
		task.spawn(function()
			local ok, info = pcall(remote.InvokeServer, remote, "info", opts)
			busy = false
			if not ok or not alive or type(info) ~= "table" then
				return
			end
			local prev = server
			if prev and info.t > prev.t then
				local dt = info.t - prev.t
				local before: { [string]: number } = {}
				for _, c in prev.clients do
					before[c.name] = c.bytes
				end
				local total = 0
				for _, c in info.clients do
					local b0 = before[c.name]
					if b0 then
						local kb = (c.bytes - b0) / dt / 1024
						clientKB[c.name] = kb
						total += kb
					end
				end
				cur.outKB = total
				local dticks = (info.ticks or 0) - (prev.ticks or 0)
				if dticks > 0 then
					cur.enc = (info.cpu - prev.cpu) / dticks * 1000
				else
					cur.enc = nil
				end
				push(outKB, cur.outKB)
				push(encMs, cur.enc or 0)
				outState:set(outKB)
				encState:set(encMs)
			end
			prevServer = prev
			server = info
			if info.rate then
				rate = info.rate
			end
		end)
	end

	local function sample()
		local now = os.clock()
		local dt = now - lastSample
		if dt < PERIOD then
			return
		end
		lastSample = now
		if not snapConn then
			connectTap()
		end
		cur.kb = (tap.bytes - lastBytes) / dt / 1024
		cur.pps = (tap.packets - lastPackets) / dt
		local got = tap.packets - lastPackets
		local lost = tap.lost - lastLost
		cur.loss = if got + lost > 0 then lost / (got + lost) * 100 else 0
		lastBytes, lastPackets, lastLost = tap.bytes, tap.packets, tap.lost
		if impl.timing then
			local D, target, lm, ldev, offset, r = impl.timing()
			cur.d = D * 1000
			cur.target, cur.lm, cur.ldev, cur.offset = target * 1000, lm * 1000, ldev * 1000, offset
			if r then
				rate = r
			end
		else
			cur.d = (os.clock() - impl.renderTime()) * 1000
		end
		local f, c, x = stats.frames or 0, stats.cpu or 0, stats.extrap or 0
		if f > lastFrames then
			cur.cpu = (c - lastCpu) / (f - lastFrames) * 1000
			cur.extrap = x
			cur.extrapRate = (x - lastExtrap) / dt
		else
			cur.cpu, cur.extrap, cur.extrapRate = nil, nil, nil
		end
		lastFrames, lastCpu, lastExtrap = f, c, x
		push(inKB, cur.kb)
		push(delayMs, cur.d)
		push(jitMs, tap.jitter * 1000)
		inState:set(inKB)
		delayState:set(delayMs)
		jitState:set(jitMs)
		if now - lastPoll >= POLL then
			lastPoll = now
			poll()
		end
	end

	local giz: Folder? = nil
	local boxes: { [number]: { box: BoxHandleAdornment, bill: BillboardGui, label: TextLabel } } = {}
	local ghosts: { SphereHandleAdornment } = {}

	local function clearGizmos()
		if giz then
			giz:Destroy()
			giz = nil
		end
		table.clear(boxes)
		table.clear(ghosts)
	end

	local function colorOf(e: any, age: number, d: number): Color3
		if e and e.paused then
			return Color3.fromRGB(150, 150, 150)
		end
		if age > d + 250 then
			return Color3.fromRGB(255, 70, 70)
		end
		if e and e.owner == me then
			return Color3.fromRGB(80, 230, 120)
		end
		if e and e.owner then
			return Color3.fromRGB(255, 210, 60)
		end
		return Color3.fromRGB(70, 200, 255)
	end

	local function renderAge(slot: number, srvNow: number): number?
		local s = impl.stamp(slot)
		if not s then
			return nil
		end
		local tickA = s // STAMP_TICK
		local rest = s % STAMP_TICK
		local gap = rest // 65536
		local alpha = (rest % 65536) / 65536
		return (srvNow - (tickA + gap * alpha) / rate) * 1000
	end

	local function newestAge(slot: number, srvNow: number): number?
		if not impl.lastTick then
			return nil
		end
		local lt = impl.lastTick(slot)
		if not lt then
			return nil
		end
		return (srvNow - lt / rate) * 1000
	end

	local function updateGizmos(srvNow: number)
		if not gizState:get() then
			if giz then
				clearGizmos()
			end
			return
		end
		local cam = workspace.CurrentCamera
		if not giz then
			local f = Instance.new("Folder")
			f.Name = "QuantaDebugGizmos"
			f.Parent = cam
			giz = f
		end
		local parent = giz :: Folder
		local seen: { [number]: boolean } = {}
		for i, slot in impl.slots() do
			if i > MAX_ROWS then
				break
			end
			local e = Entities.fromSlot(slot)
			local part = partOf(if e then e.model or e.part else impl.model(slot))
			if part then
				seen[slot] = true
				local g = boxes[slot]
				if not g then
					local box = Instance.new("BoxHandleAdornment")
					box.AlwaysOnTop = true
					box.ZIndex = 5
					box.Transparency = 0.65
					box.Parent = parent
					local bill = Instance.new("BillboardGui")
					bill.AlwaysOnTop = true
					bill.Size = UDim2.fromOffset(190, 22)
					bill.StudsOffsetWorldSpace = Vector3.new(0, 3.5, 0)
					bill.LightInfluence = 0
					bill.Parent = parent
					local label = Instance.new("TextLabel")
					label.BackgroundTransparency = 0.35
					label.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
					label.TextColor3 = Color3.new(1, 1, 1)
					label.Font = Enum.Font.Code
					label.TextSize = 14
					label.Size = UDim2.fromScale(1, 1)
					label.Parent = bill
					g = { box = box, bill = bill, label = label }
					boxes[slot] = g
				end
				local age = renderAge(slot, srvNow) or 0
				g.box.Adornee = part
				g.box.Size = part.Size + Vector3.new(0.2, 0.2, 0.2)
				g.box.Color3 = colorOf(e, age, cur.d)
				g.bill.Adornee = part
				g.label.Text = string.format("%s s%d %s %dms", if e then "#" .. e.id else "", slot, if e then e.type else "", math.round(age))
			end
		end
		for slot, g in boxes do
			if not seen[slot] then
				g.box:Destroy()
				g.bill:Destroy()
				boxes[slot] = nil
			end
		end
		local n = 0
		local info = server
		if ghostState:get() and info then
			for _, row in info.rows do
				if row.x then
					n += 1
					local s = ghosts[n]
					if not s then
						local a = Instance.new("SphereHandleAdornment")
						a.AlwaysOnTop = true
						a.ZIndex = 6
						a.Radius = 0.6
						a.Transparency = 0.25
						a.Color3 = Color3.fromRGB(255, 80, 200)
						a.Adornee = workspace.Terrain
						a.Parent = parent
						ghosts[n] = a
						s = a
					end
					s.CFrame = CFrame.new(row.x, row.y, row.z)
					s.Visible = true
				end
			end
		end
		for k = n + 1, #ghosts do
			ghosts[k].Visible = false
		end
	end

	local function serverTab()
		local s = server
		if not s then
			I.Text({ "No server data yet. The server panel runs in Studio after Quanta.Start." })
			return
		end
		I.Text({
			string.format(
				"tick %d @ %d Hz   slots %d / %d   entities %d",
				s.tick,
				s.rate,
				s.used,
				s.slots or 0,
				s.entities
			),
		})
		I.Text({
			string.format(
				"out %.2f KB/s   encode %s ms/tick   records %s   keyframes %s   deferred %s",
				cur.outKB,
				if cur.enc then fmt(cur.enc, 3) else "n/a",
				tostring(s.records),
				tostring(s.keyframes),
				tostring(s.deferred)
			),
		})
		if not cur.enc then
			I.Text({ "encode ms: waiting for server stats (they turn on while the panel is open)" })
		end
		if s.upPackets then
			I.Text({
				string.format(
					"uploads %d pkts %d B   rejected %d   stale %d   junk %d",
					s.upPackets or 0,
					s.upBytes or 0,
					s.upRejected or 0,
					s.upStale or 0,
					s.upJunk or 0
				),
			})
		end
		I.PlotLines({ "out KB/s", 44, 0, nil, fmt(cur.outKB, 2) }, { values = outState })
		I.PlotLines({ "encode ms", 44, 0, nil, fmt(cur.enc, 3) }, { values = encState })
		I.Tree({ string.format("Clients (%d)", #s.clients) })
		local crow = {}
		local msPerTick = 1000 / s.rate
		for _, c in s.clients do
			table.insert(crow, {
				c.name,
				tostring(c.lastAck),
				if c.lag >= 0 then string.format("%d (%d ms)", c.lag, math.round(c.lag * msPerTick)) else "-",
				tostring(c.seq),
				string.format("%.1f KB", c.bytes / 1024),
				fmt(clientKB[c.name], 2),
			})
		end
		grid(I, { "player", "lastAck", "ack lag", "seq", "sent", "KB/s" }, crow)
		I.End()
		I.Tree({ string.format("Entities (%d slots)", s.used) })
		local erow = {}
		for _, r in s.rows do
			table.insert(erow, {
				tostring(r.slot),
				if r.id then "#" .. r.id else "-",
				tostring(r.kind),
				r.owner,
				if r.paused then "paused" else "",
				if r.hist >= 0 then tostring(r.hist) else "-",
				if r.age >= 0 then r.age .. " ms" else "-",
			})
		end
		grid(I, { "slot", "id", "type", "owner", "state", "history", "upload age" }, erow)
		if s.used > #s.rows then
			I.Text({ string.format("... %d more", s.used - #s.rows) })
		end
		I.End()
	end

	local function clientTab(srvNow: number)
		I.Text({
			string.format(
				"in %.2f KB/s   %.1f pkts/s   loss %.1f%%   jitter %.1f ms",
				cur.kb,
				cur.pps,
				cur.loss,
				tap.jitter * 1000
			),
		})
		if cur.pps == 0 and tap.packets > 0 then
			I.Text({ "no snapshots this second: entities may be paused, hidden by a rule or past `far` from your focus" })
		end
		local tline = string.format("render delay %.0f ms", cur.d)
		if cur.target then
			tline ..= string.format(
				"   target %.0f ms   late %.1f +- %.1f ms   offset %.3f s",
				cur.target,
				cur.lm or 0,
				cur.ldev or 0,
				cur.offset or 0
			)
		end
		I.Text({ tline })
		if cur.extrap then
			I.Text({
				string.format(
					"extrapolated %d (%.1f/s)   cpu %.3f ms/frame",
					cur.extrap,
					cur.extrapRate or 0,
					cur.cpu or 0
				),
			})
		else
			I.Text({ "extrapolation count needs client stats: call Quanta.Debug before Quanta.Start" })
		end
		I.PlotLines({ "in KB/s", 44, 0, nil, fmt(cur.kb, 2) }, { values = inState })
		I.PlotLines({ "delay ms", 44, 0, nil, fmt(cur.d, 0) }, { values = delayState })
		I.PlotLines({ "jitter ms", 44, 0, nil, fmt(tap.jitter * 1000, 1) }, { values = jitState })
		local list = impl.slots()
		I.Tree({ string.format("Entities (%d rendered, %d known)", #list, #Entities.all()) })
		local rows = {}
		for i, slot in list do
			if i > MAX_ROWS then
				break
			end
			local e = Entities.fromSlot(slot)
			local m = if e then e.model else impl.model(slot)
			local owner = if e then (if e.owner == me then "me" else ownerName(e)) else ""
			table.insert(rows, {
				tostring(slot),
				if e then "#" .. e.id else "-",
				if e then e.type else "",
				owner,
				if m then m.Name else "-",
				fmt(renderAge(slot, srvNow), 0),
				fmt(newestAge(slot, srvNow), 0),
			})
		end
		grid(I, { "slot", "id", "type", "owner", "model", "render age", "newest age" }, rows)
		if #list > MAX_ROWS then
			I.Text({ string.format("... %d more", #list - MAX_ROWS) })
		end
		I.End()
	end

	local stop: () -> ()
	local function draw()
		local ok, err = pcall(sample)
		if not ok then
			warn("Quanta.Debug: " .. tostring(err))
		end
		local srvNow = impl.serverTime()
		local w = I.Window({ "Quanta debug" }, {
			size = winSize,
			position = winPos,
		})
		if w.closed() then
			task.defer(stop)
		end
		if w.state.isUncollapsed.value and w.state.isOpened.value then
			I.SameLine()
			I.Checkbox({ "gizmos" }, { isChecked = gizState })
			I.Checkbox({ "server ghosts" }, { isChecked = ghostState })
			I.End()
			I.TabBar({}, { index = tabIndex })
			I.Tab({ "Client" })
			if tabIndex:get() == 1 then
				clientTab(srvNow)
			end
			I.End()
			I.Tab({ "Server" })
			if tabIndex:get() == 2 then
				serverTab()
			end
			I.End()
			I.End()
		end
		I.End()
		updateGizmos(srvNow)
	end

	local disconnect = I:Connect(draw)
	if irisManual then
		ownLoop = RunService.Heartbeat:Connect(function(dt: number)
			internal._cycle(dt)
		end)
	end
	local done = false
	stop = function()
		if done then
			return
		end
		done = true
		alive = false
		panel = nil
		disconnect()
		if ownLoop then
			internal._cycle(0)
			ownLoop:Disconnect()
			ownLoop = nil
		end
		if snapConn then
			snapConn:Disconnect()
		end
		clearGizmos()
		if not hadStats then
			cfg.stats = false
			if impl.setStats then
				impl.setStats(false)
			end
		end
		local remote = rf
		if remote and remote.Parent then
			task.spawn(pcall, remote.InvokeServer, remote, "close")
		end
	end
	panel = stop
	return stop
end

function Debug.mount(impl: any, arg: any?): () -> ()
	if not IS_STUDIO then
		return noop
	end
	if arg == false then
		local s = if IS_SERVER then served else panel
		if s then
			s()
		end
		return noop
	end
	if IS_SERVER then
		return Debug.serve(impl)
	end
	if panel then
		return panel
	end
	return mountClient(impl, arg)
end

return Debug
