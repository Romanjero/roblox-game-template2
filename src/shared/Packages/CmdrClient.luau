--!strict
--!optimize 2

--[[
	Cmdr Client Console (F2) — Zero-leak Trove UI connected over Blink
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Blink = require(script.Parent.Blink)
local Trove = require(script.Parent.Trove)
local Version = require(script.Parent.Parent.Version)

local CmdrClient = {
	ActivationKey = Enum.KeyCode.F2,
	_trove = Trove.new(),
	_history = {} :: { string },
	_historyIndex = 0,
	_gui = nil :: ScreenGui?,
	_frame = nil :: Frame?,
	_output = nil :: ScrollingFrame?,
	_input = nil :: TextBox?,
}

function CmdrClient:_appendLine(text: string, isError: boolean)
	local out = self._output
	if not out then
		return
	end
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -8, 0, 20)
	lbl.AutomaticSize = Enum.AutomaticSize.Y
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.Code
	lbl.TextSize = 14
	lbl.TextWrapped = true
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = if isError then Color3.fromRGB(255, 110, 110) else Color3.fromRGB(215, 240, 220)
	lbl.Text = text
	lbl.Parent = out

	task.defer(function()
		if out.Parent then
			out.CanvasPosition = Vector2.new(0, math.max(0, out.AbsoluteCanvasSize.Y))
		end
	end)
end

function CmdrClient:_buildUI()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "CmdrConsole"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 1000
	gui.IgnoreGuiInset = true
	gui.Parent = playerGui
	self._trove:Add(gui)

	local frame = Instance.new("Frame")
	frame.Name = "Window"
	frame.Size = UDim2.new(0.65, 0, 0.38, 0)
	frame.Position = UDim2.new(0.175, 0, 0.04, 0)
	frame.BackgroundColor3 = Color3.fromRGB(18, 20, 26)
	frame.BackgroundTransparency = 0.08
	frame.Visible = false
	frame.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(80, 120, 255)
	stroke.Thickness = 1.5
	stroke.Parent = frame

	local header = Instance.new("TextLabel")
	header.Size = UDim2.new(1, -16, 0, 26)
	header.Position = UDim2.new(0, 8, 0, 4)
	header.BackgroundTransparency = 1
	header.Font = Enum.Font.Code
	header.TextSize = 14
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.TextColor3 = Color3.fromRGB(140, 180, 255)
	header.Text = string.format("Cmdr // TemplateCore v%s (F2 to toggle | type 'help')", Version.Version)
	header.Parent = frame

	local out = Instance.new("ScrollingFrame")
	out.Size = UDim2.new(1, -16, 1, -72)
	out.Position = UDim2.new(0, 8, 0, 32)
	out.BackgroundColor3 = Color3.fromRGB(12, 14, 18)
	out.BackgroundTransparency = 0.3
	out.BorderSizePixel = 0
	out.ScrollBarThickness = 5
	out.AutomaticCanvasSize = Enum.AutomaticSize.Y
	out.CanvasSize = UDim2.new(0, 0, 0, 0)
	out.Parent = frame

	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 2)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = out

	local input = Instance.new("TextBox")
	input.Size = UDim2.new(1, -16, 0, 28)
	input.Position = UDim2.new(0, 8, 1, -34)
	input.BackgroundColor3 = Color3.fromRGB(26, 30, 40)
	input.TextColor3 = Color3.fromRGB(245, 245, 255)
	input.PlaceholderText = "> Enter command (help, version, admin, stat, speed, tp, chrono...)"
	input.PlaceholderColor3 = Color3.fromRGB(130, 140, 160)
	input.Font = Enum.Font.Code
	input.TextSize = 14
	input.TextXAlignment = Enum.TextXAlignment.Left
	input.ClearTextOnFocus = false
	input.Text = ""
	input.Parent = frame

	local inCorner = Instance.new("UICorner")
	inCorner.CornerRadius = UDim.new(0, 5)
	inCorner.Parent = input

	self._gui = gui
	self._frame = frame
	self._output = out
	self._input = input

	self._trove:Connect(input.FocusLost, function(enterPressed: boolean)
		if not enterPressed then
			return
		end
		local text = string.gsub(input.Text, "^%s*(.-)%s*$", "%1")
		input.Text = ""
		if #text == 0 then
			return
		end
		table.insert(self._history, text)
		self._historyIndex = #self._history + 1
		self:_appendLine("> " .. text, false)
		Blink.Client.CmdrExecute(text)
		task.defer(function()
			if frame.Visible then
				input:CaptureFocus()
			end
		end)
	end)
end

function CmdrClient:Init()
	self:_buildUI()

	self._trove:Add(Blink.Client.OnCmdrOutput(function(msg: string, isError: boolean)
		self:_appendLine(msg, isError)
	end))

	self._trove:Connect(UserInputService.InputBegan, function(inputObj: InputObject, gameProcessed: boolean)
		if inputObj.KeyCode == self.ActivationKey then
			local frame = self._frame
			local box = self._input
			if not frame or not box then
				return
			end
			if not Players.LocalPlayer:GetAttribute("IsAdmin") then
				return
			end
			frame.Visible = not frame.Visible
			if frame.Visible then
				task.defer(function()
					box:CaptureFocus()
				end)
			else
				box:ReleaseFocus()
			end
		elseif not gameProcessed and self._frame and self._frame.Visible and self._input then
			if inputObj.KeyCode == Enum.KeyCode.Up and #self._history > 0 then
				self._historyIndex = math.max(1, self._historyIndex - 1)
				self._input.Text = self._history[self._historyIndex] or ""
			elseif inputObj.KeyCode == Enum.KeyCode.Down and #self._history > 0 then
				self._historyIndex = math.min(#self._history + 1, self._historyIndex + 1)
				self._input.Text = self._history[self._historyIndex] or ""
			end
		end
	end)
end

function CmdrClient:Destroy()
	self._trove:Clean()
end

return CmdrClient
