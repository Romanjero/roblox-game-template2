--!strict
--!optimize 2

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreShared = ReplicatedStorage:WaitForChild("TemplateCore_Shared")
local Chrono = require(CoreShared.Packages.Chrono)

local Cmdr = require(script.Parent.Parent.Packages.Cmdr)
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
