--!strict
--!native
--!optimize 2

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Quanta = require(ReplicatedStorage.Packages.Quanta)

export type HitResult = {
	Player: Player,
	Character: Model,
	Position: Vector3,
	Distance: number,
}

local DEFAULT_HALF_SIZE = Vector3.new(2, 2.75, 1.5)
local MAX_PING_COMPENSATION = 0.35

local RollbackHitbox = {}

local function getRewindTime(attacker: Player): number
	local ping = math.clamp(attacker:GetNetworkPing(), 0, MAX_PING_COMPENSATION)
	local now = if ReplicatedStorage:GetAttribute("_QuantaRunning") == true
		then Quanta.ServerTime()
		else workspace:GetServerTimeNow()
	return now - ping
end

local function getTargetCFrame(target: Player, rewindTime: number): CFrame?
	if Quanta.IsServer and ReplicatedStorage:GetAttribute("_QuantaRunning") == true then
		local entity = Quanta.GetFromPlayer(target)
		if entity then
			local rewound = Quanta.GetAtTime(entity, rewindTime)
			if rewound then
				return rewound
			end
		end
	end
	local char = target.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	return if hrp and hrp:IsA("BasePart") then hrp.CFrame else nil
end

-- Pure math OBB vs Point/Sphere overlap
local function sphereIntersectsOBB(sphereCenter: Vector3, radius: number, boxCF: CFrame, halfSize: Vector3): boolean
	local localPos = boxCF:PointToObjectSpace(sphereCenter)
	local cx = math.clamp(localPos.X, -halfSize.X, halfSize.X)
	local cy = math.clamp(localPos.Y, -halfSize.Y, halfSize.Y)
	local cz = math.clamp(localPos.Z, -halfSize.Z, halfSize.Z)
	local dx = localPos.X - cx
	local dy = localPos.Y - cy
	local dz = localPos.Z - cz
	return (dx * dx + dy * dy + dz * dz) <= (radius * radius)
end

-- Pure math Ray vs OBB (Slab method)
local function rayIntersectsOBB(origin: Vector3, direction: Vector3, boxCF: CFrame, halfSize: Vector3): number?
	local localOrigin = boxCF:PointToObjectSpace(origin)
	local localDir = boxCF:VectorToObjectSpace(direction)

	local tMin = 0
	local tMax = 1

	local axes = {
		{ localOrigin.X, localDir.X, halfSize.X },
		{ localOrigin.Y, localDir.Y, halfSize.Y },
		{ localOrigin.Z, localDir.Z, halfSize.Z },
	}

	for i = 1, 3 do
		local o = axes[i][1]
		local d = axes[i][2]
		local h = axes[i][3]
		if math.abs(d) < 1e-6 then
			if o < -h or o > h then
				return nil
			end
		else
			local invD = 1 / d
			local t1 = (-h - o) * invD
			local t2 = (h - o) * invD
			if t1 > t2 then
				t1, t2 = t2, t1
			end
			if t1 > tMin then
				tMin = t1
			end
			if t2 < tMax then
				tMax = t2
			end
			if tMin > tMax then
				return nil
			end
		end
	end

	return tMin
end

function RollbackHitbox.QuerySphere(attacker: Player, center: Vector3, radius: number, halfSize: Vector3?): { HitResult }
	local rewindTime = getRewindTime(attacker)
	local hs = halfSize or DEFAULT_HALF_SIZE
	local hits: { HitResult } = {}

	for _, target in Players:GetPlayers() do
		if target == attacker then
			continue
		end
		local char = target.Character
		if not char then
			continue
		end
		local cf = getTargetCFrame(target, rewindTime)
		if cf and sphereIntersectsOBB(center, radius, cf, hs) then
			table.insert(hits, {
				Player = target,
				Character = char,
				Position = cf.Position,
				Distance = (cf.Position - center).Magnitude,
			})
		end
	end

	table.sort(hits, function(a, b)
		return a.Distance < b.Distance
	end)
	return hits
end

function RollbackHitbox.QueryBox(attacker: Player, boxCF: CFrame, boxSize: Vector3, halfSize: Vector3?): { HitResult }
	local radius = boxSize.Magnitude * 0.5
	local rewindTime = getRewindTime(attacker)
	local hs = halfSize or DEFAULT_HALF_SIZE
	local hits: { HitResult } = {}

	for _, target in Players:GetPlayers() do
		if target == attacker then
			continue
		end
		local char = target.Character
		if not char then
			continue
		end
		local cf = getTargetCFrame(target, rewindTime)
		if cf and sphereIntersectsOBB(cf.Position, hs.Magnitude * 0.65, boxCF, boxSize * 0.5) then
			table.insert(hits, {
				Player = target,
				Character = char,
				Position = cf.Position,
				Distance = (cf.Position - boxCF.Position).Magnitude,
			})
		end
	end

	table.sort(hits, function(a, b)
		return a.Distance < b.Distance
	end)
	return hits
end

function RollbackHitbox.Raycast(attacker: Player, origin: Vector3, direction: Vector3, halfSize: Vector3?): HitResult?
	local rewindTime = getRewindTime(attacker)
	local hs = halfSize or DEFAULT_HALF_SIZE
	local best: HitResult? = nil
	local bestT = math.huge

	for _, target in Players:GetPlayers() do
		if target == attacker then
			continue
		end
		local char = target.Character
		if not char then
			continue
		end
		local cf = getTargetCFrame(target, rewindTime)
		if cf then
			local t = rayIntersectsOBB(origin, direction, cf, hs)
			if t and t < bestT then
				bestT = t
				local hitPos = origin + direction * t
				best = {
					Player = target,
					Character = char,
					Position = hitPos,
					Distance = (hitPos - origin).Magnitude,
				}
			end
		end
	end

	return best
end

return RollbackHitbox
