--!strict
--!optimize 2

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Blink = require(ReplicatedStorage.Packages.Blink)
local Signal = require(ReplicatedStorage.Packages.Signal)

local ClientProfile = {
	Data = {} :: { [string]: any },
	Changed = Signal.new(),
}

Blink.Client.OnProfilePatch(function(key: string, jsonValue: string)
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, jsonValue)
	if not ok then
		return
	end
	if key == "__FULL__" and typeof(decoded) == "table" then
		ClientProfile.Data = decoded
		ClientProfile.Changed:Fire("__FULL__", decoded)
	else
		ClientProfile.Data[key] = decoded
		ClientProfile.Changed:Fire(key, decoded)
	end
end)

function ClientProfile.Get(key: string): any
	return ClientProfile.Data[key]
end

function ClientProfile.Refresh()
	Blink.Client.RequestProfile()
end

return ClientProfile
