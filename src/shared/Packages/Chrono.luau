--!strict
--!native
--!optimize 2

--[[
	Chrono (24Hz-60Hz Buffer Character Replication + Snapshot History)
	- Controlled by ReplicatedStorage.Configs.ChronoConfig (Enabled = false by default)
	- Uses Blink UnreliableRemoteEvent binary buffers (18 bytes per character snapshot)
	- Exposes GetRewoundCFrame(player, targetTime) for zero-Part RollbackHitbox
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Blink = require(script.Parent.Blink)
local Trove = require(script.Parent.Trove)

export type Snapshot = {
	Time: number,
	CFrame: CFrame,
}

local IS_SERVER = RunService:IsServer()
local MAX_HISTORY = 64
local ENTRY_BYTES = 18 -- u16 netId + f32 x + f32 y + f32 z + f32 yaw

local Chrono = {
	Enabled = false,
	TickRate = 30,
	InterpolationDelay = 0.06,
	MaxHistorySeconds = 1.0,
	ProximityRadius = 250,
	_trove = Trove.new(),
	_started = false,
}

-- Server state
local playerToNetId: { [Player]: number } = {}
local netIdToPlayer: { [number]: Player } = {}
local nextNetId = 1
local history: { [Player]: { Snapshot } } = {}
local lastSentPos: { [Player]: Vector3 } = {}

-- Client state
local remoteBuffers: { [number]: { Snapshot } } = {}

local function loadConfig()
	local configs = ReplicatedStorage:FindFirstChild("Storage") or ReplicatedStorage:FindFirstChild("Configs")
	local mod = configs and configs:FindFirstChild("ChronoConfig")
	if mod and mod:IsA("ModuleScript") then
		local ok, cfg = pcall(require, mod)
		if ok and typeof(cfg) == "table" then
			Chrono.Enabled = cfg.Enabled == true
			Chrono.TickRate = math.clamp(cfg.TickRate or 30, 24, 60)
			Chrono.InterpolationDelay = cfg.InterpolationDelay or 0.06
			Chrono.MaxHistorySeconds = cfg.MaxHistorySeconds or 1.0
			Chrono.ProximityRadius = cfg.ProximityRadius or 250
		end
	end
end

local function pushHistory(player: Player, timestamp: number, cf: CFrame)
	local ring = history[player]
	if not ring then
		ring = {}
		history[player] = ring
	end
	table.insert(ring, { Time = timestamp, CFrame = cf })
	if #ring > MAX_HISTORY then
		table.remove(ring, 1)
	end
end

function Chrono:GetRewoundCFrame(player: Player, targetTime: number): CFrame?
	local ring = history[player]
	if not ring or #ring == 0 then
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		return if hrp and hrp:IsA("BasePart") then hrp.CFrame else nil
	end

	local n = #ring
	if targetTime <= ring[1].Time then
		return ring[1].CFrame
	end
	if targetTime >= ring[n].Time then
		return ring[n].CFrame
	end

	for i = n - 1, 1, -1 do
		local a = ring[i]
		local b = ring[i + 1]
		if targetTime >= a.Time and targetTime <= b.Time then
			local span = b.Time - a.Time
			local alpha = if span > 1e-5 then (targetTime - a.Time) / span else 0
			return a.CFrame:Lerp(b.CFrame, alpha)
		end
	end
	return ring[n].CFrame
end

function Chrono:SetEnabled(enabled: boolean)
	if self.Enabled == enabled then
		return
	end
	self.Enabled = enabled
	if enabled and not self._started then
		self:Start()
	elseif not enabled and self._started then
		self:Stop()
	end
end

function Chrono:Stop()
	self._started = false
	self._trove:Clean()
end

function Chrono:Start()
	loadConfig()
	if not self.Enabled or self._started then
		return
	end
	self._started = true

	local tickInterval = 1 / self.TickRate
	local accum = 0

	if IS_SERVER then
		local function assignId(plr: Player)
			if not playerToNetId[plr] then
				local id = nextNetId
				nextNetId += 1
				playerToNetId[plr] = id
				netIdToPlayer[id] = plr
				plr:SetAttribute("_ChronoNetId", id)
			end
		end

		for _, plr in Players:GetPlayers() do
			assignId(plr)
		end
		self._trove:Connect(Players.PlayerAdded, assignId)
		self._trove:Connect(Players.PlayerRemoving, function(plr: Player)
			local id = playerToNetId[plr]
			if id then
				netIdToPlayer[id] = nil
				playerToNetId[plr] = nil
			end
			history[plr] = nil
			lastSentPos[plr] = nil
		end)

		self._trove:Add(Blink.Server.OnChronoState(function(plr: Player, _clientTs: number, pos: Vector3, yaw: number)
			local now = workspace:GetServerTimeNow()
			local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
			pushHistory(plr, now, cf)
		end))

		self._trove:Connect(RunService.Heartbeat, function(dt: number)
			accum += dt
			if accum < tickInterval then
				return
			end
			accum = 0

			local now = workspace:GetServerTimeNow()
			local players = Players:GetPlayers()
			local activeEntries: { { id: number, pos: Vector3, yaw: number, plr: Player } } = {}

			for _, plr in players do
				local id = playerToNetId[plr]
				local char = plr.Character
				local hrp = char and char:FindFirstChild("HumanoidRootPart")
				if id and hrp and hrp:IsA("BasePart") then
					local pos = hrp.Position
					local _, yaw, _ = hrp.CFrame:ToEulerAnglesYXZ()
					pushHistory(plr, now, hrp.CFrame)
					local prev = lastSentPos[plr]
					if not prev or (pos - prev).Magnitude > 0.02 then
						lastSentPos[plr] = pos
						table.insert(activeEntries, { id = id, pos = pos, yaw = yaw, plr = plr })
					end
				end
			end

			if #activeEntries == 0 then
				return
			end

			local radiusSq = self.ProximityRadius * self.ProximityRadius
			for _, receiver in players do
				local rChar = receiver.Character
				local rHrp = rChar and rChar:FindFirstChild("HumanoidRootPart")
				local rPos = if rHrp and rHrp:IsA("BasePart") then rHrp.Position else nil

				local count = 0
				local filtered: { { id: number, pos: Vector3, yaw: number } } = {}
				for _, entry in activeEntries do
					if entry.plr ~= receiver then
						if not rPos or (entry.pos - rPos).Magnitude ^ 2 <= radiusSq then
							count += 1
							table.insert(filtered, entry)
						end
					end
				end

				if count > 0 then
					local buf = buffer.create(4 + count * ENTRY_BYTES)
					buffer.writef32(buf, 0, now)
					local offset = 4
					for _, e in filtered do
						buffer.writeu16(buf, offset, e.id)
						buffer.writef32(buf, offset + 2, e.pos.X)
						buffer.writef32(buf, offset + 6, e.pos.Y)
						buffer.writef32(buf, offset + 10, e.pos.Z)
						buffer.writef32(buf, offset + 14, e.yaw)
						offset += ENTRY_BYTES
					end
					Blink.Server.ChronoBatch(receiver, buf)
				end
			end
		end)
	else
		local localPlayer = Players.LocalPlayer
		self._trove:Add(Blink.Client.OnChronoBatch(function(buf: buffer)
			local len = buffer.len(buf)
			if len < 4 then
				return
			end
			local serverTs = buffer.readf32(buf, 0)
			local offset = 4
			while offset + ENTRY_BYTES <= len do
				local netId = buffer.readu16(buf, offset)
				local x = buffer.readf32(buf, offset + 2)
				local y = buffer.readf32(buf, offset + 6)
				local z = buffer.readf32(buf, offset + 10)
				local yaw = buffer.readf32(buf, offset + 14)
				offset += ENTRY_BYTES

				local list = remoteBuffers[netId]
				if not list then
					list = {}
					remoteBuffers[netId] = list
				end
				table.insert(list, { Time = serverTs, CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0) })
				if #list > 16 then
					table.remove(list, 1)
				end
			end
		end))

		self._trove:Connect(RunService.Heartbeat, function(dt: number)
			accum += dt
			if accum < tickInterval then
				return
			end
			accum = 0
			local char = localPlayer.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				local _, yaw, _ = hrp.CFrame:ToEulerAnglesYXZ()
				Blink.Client.SendChronoState(workspace:GetServerTimeNow(), hrp.Position, yaw)
			end
		end)
	end
end

function Chrono:GetStatus(): { Enabled: boolean, TickRate: number, Started: boolean }
	return {
		Enabled = self.Enabled,
		TickRate = self.TickRate,
		Started = self._started,
	}
end

return Chrono
