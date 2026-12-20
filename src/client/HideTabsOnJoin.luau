--!strict

local Players = game:GetService("Players")

local function hideTab(child: Instance)
	if child:IsA("GuiObject") then
		child.Visible = false
	end
end

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local mainGui = playerGui:WaitForChild("MainGUI", 30)
if not mainGui then
	return
end

local tabs = mainGui:WaitForChild("Tabs", 30)
if not tabs then
	return
end

for _, child in tabs:GetChildren() do
	hideTab(child)
end

if not game:IsLoaded() then
	local conn = tabs.ChildAdded:Connect(hideTab)
	game.Loaded:Wait()
	conn:Disconnect()
	for _, child in tabs:GetChildren() do
		hideTab(child)
	end
end
