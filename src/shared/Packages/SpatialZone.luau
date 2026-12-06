--!strict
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
