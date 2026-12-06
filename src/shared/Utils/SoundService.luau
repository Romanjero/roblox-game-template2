--!strict
--!optimize 2

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundServiceEngine = game:GetService("SoundService")

local SoundUtil = {}

local function findSound(name: string): Sound?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local sfx = assets and assets:FindFirstChild("SFX")
	if not sfx then
		return nil
	end
	local found = sfx:FindFirstChild(name, true)
	return if found and found:IsA("Sound") then found else nil
end

function SoundUtil.Play(name: string, parent: Instance?, pitchJitter: number?): Sound?
	local template = findSound(name)
	if not template then
		return nil
	end
	local clone = template:Clone()
	if pitchJitter and pitchJitter > 0 then
		clone.PlaybackSpeed = template.PlaybackSpeed * (1 + (math.random() * 2 - 1) * pitchJitter)
	end
	clone.Parent = parent or SoundServiceEngine
	clone:Play()
	clone.Ended:Once(function()
		clone:Destroy()
	end)
	task.delay(math.max(clone.TimeLength, 5) + 0.5, function()
		if clone.Parent then
			clone:Destroy()
		end
	end)
	return clone
end

return SoundUtil
