--!strict
--!optimize 2

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Chrono = require(ReplicatedStorage.Packages.Chrono)

local Cmdr = require(script:WaitForChild("Cmdr"))
local DataManager = require(script.Parent.DataManager)

local AdminService = {
	Priority = 95,
}

function AdminService:Init()
	Cmdr:Init(DataManager)
end

function AdminService:Start()
	Chrono:Start()
end

function AdminService:Destroy()
	Cmdr:Destroy()
	Chrono:Stop()
end

return AdminService
