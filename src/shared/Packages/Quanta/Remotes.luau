local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local NAMES = {
	Snap = "UnreliableRemoteEvent",
	Ack = "UnreliableRemoteEvent",
	Ping = "UnreliableRemoteEvent",
	Ready = "RemoteEvent",
	Init = "RemoteEvent",
	Spawn = "RemoteEvent",
	Despawn = "RemoteEvent",
	Cull = "RemoteEvent",
	Up = "UnreliableRemoteEvent",
	Ent = "RemoteEvent",
}

local Remotes = {}

function Remotes.get()
	if RunService:IsServer() then
		local folder = ReplicatedStorage:FindFirstChild("QuantaRemotes")
		if not folder then
			folder = Instance.new("Folder")
			folder.Name = "QuantaRemotes"
			folder.Parent = ReplicatedStorage
		end
		for key, class in NAMES do
			local name = "Quanta_" .. key
			local remote = folder:FindFirstChild(name)
			if not remote then
				remote = Instance.new(class)
				remote.Name = name
				remote.Parent = folder
			end
			Remotes[key] = remote
		end
	else
		local folder = ReplicatedStorage:WaitForChild("QuantaRemotes")
		for key in NAMES do
			Remotes[key] = folder:WaitForChild("Quanta_" .. key)
		end
	end
	return Remotes
end

return Remotes
