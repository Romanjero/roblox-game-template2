--!strict
--!optimize 2

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreShared = ReplicatedStorage:WaitForChild("TemplateCore_Shared")
local Blink = require(CoreShared.Packages.Blink)

local Notification = {
	Priority = 90,
}

function Notification:NotifyPlayer(player: Player, text: string, color: string?, duration: number?)
	Blink.Server.Notify(player, text, color or "white", duration or 3)
end

function Notification:NotifyAll(text: string, color: string?, duration: number?)
	Blink.Server.NotifyAll(text, color or "white", duration or 3)
end

return Notification
