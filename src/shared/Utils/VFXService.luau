--!strict
--!optimize 2

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Blink = require(game:GetService("ReplicatedStorage").Packages.Blink)

local VFXService = {}

function VFXService.EmitLocal(effectName: string, position: Vector3, scale: number?)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local vfxFolder = assets and assets:FindFirstChild("VFX")
	if not vfxFolder then
		return
	end
	local template = vfxFolder:FindFirstChild(effectName, true)
	if not template then
		return
	end

	local anchor = Instance.new("Part")
	anchor.Name = "_VFX_" .. effectName
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.CFrame = CFrame.new(position)
	anchor.Parent = workspace

	local clone = template:Clone()
	clone.Parent = anchor

	local maxLife = 1.5
	local mult = scale or 1
	for _, desc in anchor:GetDescendants() do
		if desc:IsA("ParticleEmitter") then
			local count = (desc:GetAttribute("EmitCount") :: number?) or 12
			desc:Emit(math.max(1, math.round(count * mult)))
			maxLife = math.max(maxLife, desc.Lifetime.Max)
		end
	end

	task.delay(maxLife + 0.25, function()
		if anchor.Parent then
			anchor:Destroy()
		end
	end)
end

function VFXService.Play(effectName: string, position: Vector3, scale: number?, targetPlayer: Player?)
	if RunService:IsServer() then
		if targetPlayer then
			Blink.Server.PlayVFX(targetPlayer, effectName, position, scale or 1)
		else
			Blink.Server.PlayVFXAll(effectName, position, scale or 1)
		end
	else
		VFXService.EmitLocal(effectName, position, scale)
	end
end

if RunService:IsClient() then
	Blink.Client.OnPlayVFX(function(effectName: string, position: Vector3, scale: number)
		VFXService.EmitLocal(effectName, position, scale)
	end)
end

return VFXService
