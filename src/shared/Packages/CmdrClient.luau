--!strict
--!optimize 2

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Blink = require(script.Parent.Blink)
local Trove = require(script.Parent.Trove)
local Version = require(script.Parent.Parent.Version)

type CommandHint = { name: string, usage: string }

local COMMAND_HINTS: { CommandHint } = {
	{ name = "help", usage = "help [cmd]" },
	{ name = "version", usage = "version" },
	{ name = "admin", usage = "admin <add|remove|list> [username]" },
	{ name = "stat", usage = "stat <get|set|add> <player> <key> [value]" },
	{ name = "notify", usage = 'notify <all|player> "msg" [color]' },
	{ name = "speed", usage = "speed <player|me> <value>" },
	{ name = "tp", usage = "tp <playerA> <playerB>" },
	{ name = "heal", usage = "heal [player|me]" },
	{ name = "god", usage = "god [player|me]" },
	{ name = "chrono", usage = "chrono <on|off|status>" },
	{ name = "kick", usage = 'kick <player> ["reason"]' },
	{ name = "resetdata", usage = "resetdata <player|me>" },
	{ name = "clear", usage = "clear" },
	{ name = "cls", usage = "cls" },
}

local MIN_W, MIN_H = 320, 160

local CmdrClient = {
	ActivationKeys = { [Enum.KeyCode.Backquote] = true, [Enum.KeyCode.F2] = true },
	_trove = Trove.new(),
	_history = {} :: { string },
	_historyIndex = 0,
	_frame = nil :: Frame?,
	_modalBtn = nil :: TextButton?,
	_output = nil :: ScrollingFrame?,
	_input = nil :: TextBox?,
	_suggestFrame = nil :: Frame?,
	_topSuggestion = nil :: string?,
}

function CmdrClient:_appendLine(text: string, color: Color3?)
	local out = self._output
	if not out then
		return
	end
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -12, 0, 17)
	lbl.AutomaticSize = Enum.AutomaticSize.Y
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.Code
	lbl.TextSize = 14
	lbl.TextWrapped = true
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = color or Color3.fromRGB(210, 210, 210)
	lbl.Text = text
	lbl.Parent = out
	task.defer(function()
		if out.Parent then
			out.CanvasPosition = Vector2.new(0, math.max(0, out.AbsoluteCanvasSize.Y))
		end
	end)
end

function CmdrClient:_clearOutput()
	local out = self._output
	if not out then
		return
	end
	for _, child in out:GetChildren() do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end
end

function CmdrClient:_updateSuggestions(rawText: string)
	local sf = self._suggestFrame
	if not sf then
		return
	end
	for _, c in sf:GetChildren() do
		if c:IsA("TextButton") then
			c:Destroy()
		end
	end
	self._topSuggestion = nil

	local trimmed = string.lower((string.gsub(rawText, "^%s+", "")))
	if #trimmed == 0 or string.find(trimmed, " ", 1, true) then
		sf.Visible = false
		return
	end

	local matches = 0
	for _, hint in COMMAND_HINTS do
		if string.sub(hint.name, 1, #trimmed) == trimmed then
			matches += 1
			if matches == 1 then
				self._topSuggestion = hint.name
			end
			if matches <= 6 then
				local btn = Instance.new("TextButton")
				btn.Size = UDim2.new(1, 0, 0, 20)
				btn.BackgroundColor3 = if matches == 1 then Color3.fromRGB(28, 28, 28) else Color3.fromRGB(10, 10, 10)
				btn.BorderSizePixel = 0
				btn.Font = Enum.Font.Code
				btn.TextSize = 13
				btn.TextXAlignment = Enum.TextXAlignment.Left
				btn.TextColor3 = Color3.fromRGB(200, 200, 200)
				btn.Text = string.format("  %-11s %s", hint.name, hint.usage)
				btn.Parent = sf
				btn.Activated:Connect(function()
					if self._input then
						self._input.Text = hint.name .. " "
						self._input.CursorPosition = #self._input.Text + 1
						self._input:CaptureFocus()
						sf.Visible = false
					end
				end)
			end
		end
	end

	sf.Visible = matches > 0
	sf.Size = UDim2.new(1, 0, 0, math.min(matches, 6) * 20)
end

function CmdrClient:_submitCommand()
	local box = self._input
	local frame = self._frame
	if not box or not frame then
		return
	end
	local text = string.gsub(box.Text, "^%s*(.-)%s*$", "%1")
	box.Text = ""
	if self._suggestFrame then
		self._suggestFrame.Visible = false
	end
	if #text == 0 then
		return
	end
	table.insert(self._history, text)
	self._historyIndex = #self._history + 1

	local lower = string.lower(text)
	if lower == "clear" or lower == "cls" then
		self:_clearOutput()
		return
	end

	self:_appendLine("> " .. text, Color3.fromRGB(165, 165, 165))
	Blink.Client.CmdrExecute(text)
	task.defer(function()
		if frame.Visible then
			box:CaptureFocus()
		end
	end)
end

function CmdrClient:_setVisible(visible: boolean)
	local frame = self._frame
	local box = self._input
	local modal = self._modalBtn
	if not frame or not box or not modal then
		return
	end
	frame.Visible = visible
	modal.Visible = visible
	if visible then
		task.defer(function()
			box.Text = string.gsub(box.Text, "`", "")
			box:CaptureFocus()
		end)
	else
		box:ReleaseFocus()
		if self._suggestFrame then
			self._suggestFrame.Visible = false
		end
	end
end

function CmdrClient:_buildUI()
	local gui = Instance.new("ScreenGui")
	gui.Name = "CmdrConsole"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 1000
	gui.IgnoreGuiInset = true
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	self._trove:Add(gui)

	local modalBtn = Instance.new("TextButton")
	modalBtn.Name = "CursorUnlocker"
	modalBtn.Size = UDim2.new(0, 1, 0, 1)
	modalBtn.BackgroundTransparency = 1
	modalBtn.Text = ""
	modalBtn.Modal = true
	modalBtn.Visible = false
	modalBtn.Parent = gui

	local frame = Instance.new("Frame")
	frame.Name = "Console"
	frame.Size = UDim2.new(0, 580, 0, 320)
	frame.Position = UDim2.new(0.5, -290, 0.5, -160)
	frame.BackgroundColor3 = Color3.fromRGB(6, 6, 6)
	frame.BackgroundTransparency = 0.08
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = gui

	local out = Instance.new("ScrollingFrame")
	out.Name = "Log"
	out.Size = UDim2.new(1, -16, 1, -40)
	out.Position = UDim2.new(0, 8, 0, 8)
	out.BackgroundTransparency = 1
	out.BorderSizePixel = 0
	out.ScrollBarThickness = 4
	out.ScrollBarImageColor3 = Color3.fromRGB(60, 60, 60)
	out.AutomaticCanvasSize = Enum.AutomaticSize.Y
	out.CanvasSize = UDim2.new(0, 0, 0, 0)
	out.Parent = frame
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 2)
	list.Parent = out

	local input = Instance.new("TextBox")
	input.Name = "Input"
	input.Size = UDim2.new(1, -16, 0, 24)
	input.Position = UDim2.new(0, 8, 1, -28)
	input.BackgroundTransparency = 1
	input.BorderSizePixel = 0
	input.TextColor3 = Color3.fromRGB(240, 240, 240)
	input.PlaceholderText = "> "
	input.PlaceholderColor3 = Color3.fromRGB(100, 100, 100)
	input.Font = Enum.Font.Code
	input.TextSize = 14
	input.TextXAlignment = Enum.TextXAlignment.Left
	input.ClearTextOnFocus = false
	input.Text = ""
	input.Parent = frame

	local suggest = Instance.new("Frame")
	suggest.Name = "Suggestions"
	suggest.Position = UDim2.new(0, 0, 1, 2)
	suggest.Size = UDim2.new(1, 0, 0, 0)
	suggest.BackgroundColor3 = Color3.fromRGB(10, 10, 10)
	suggest.BorderSizePixel = 0
	suggest.Visible = false
	suggest.ZIndex = 10
	suggest.Parent = frame
	local sl = Instance.new("UIListLayout")
	sl.Parent = suggest

	-- Drag & edge/corner resize
	local mode: string? = nil
	local startMouse, startAbsPos, startAbsSize = Vector2.zero, Vector2.zero, Vector2.zero
	local function beginOp(op: string, io: InputObject)
		if io.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end
		mode = op
		startMouse = Vector2.new(io.Position.X, io.Position.Y)
		startAbsPos = frame.AbsolutePosition
		startAbsSize = frame.AbsoluteSize
	end
	self._trove:Connect(frame.InputBegan, function(io) beginOp("drag", io) end)

	local function makeHandle(name: string, size: UDim2, pos: UDim2, op: string)
		local h = Instance.new("Frame")
		h.Name = name
		h.Size = size
		h.Position = pos
		h.BackgroundTransparency = 1
		h.ZIndex = 8
		h.Parent = frame
		self._trove:Connect(h.InputBegan, function(io) beginOp(op, io) end)
	end
	makeHandle("ResizeRight", UDim2.new(0, 7, 1, -14), UDim2.new(1, -4, 0, 0), "right")
	makeHandle("ResizeLeft", UDim2.new(0, 7, 1, -14), UDim2.new(0, -3, 0, 0), "left")
	makeHandle("ResizeBottom", UDim2.new(1, -14, 0, 7), UDim2.new(0, 7, 1, -4), "bottom")
	makeHandle("ResizeCorner", UDim2.new(0, 14, 0, 14), UDim2.new(1, -10, 1, -10), "corner")

	self._trove:Connect(UserInputService.InputChanged, function(io: InputObject)
		if not mode or io.UserInputType ~= Enum.UserInputType.MouseMovement then
			return
		end
		local d = Vector2.new(io.Position.X, io.Position.Y) - startMouse
		if mode == "drag" then
			frame.Position = UDim2.fromOffset(startAbsPos.X + d.X, startAbsPos.Y + d.Y)
		elseif mode == "right" then
			frame.Position = UDim2.fromOffset(startAbsPos.X, startAbsPos.Y)
			frame.Size = UDim2.fromOffset(math.max(MIN_W, startAbsSize.X + d.X), startAbsSize.Y)
		elseif mode == "left" then
			local nw = math.max(MIN_W, startAbsSize.X - d.X)
			frame.Position = UDim2.fromOffset(startAbsPos.X + (startAbsSize.X - nw), startAbsPos.Y)
			frame.Size = UDim2.fromOffset(nw, startAbsSize.Y)
		elseif mode == "bottom" then
			frame.Position = UDim2.fromOffset(startAbsPos.X, startAbsPos.Y)
			frame.Size = UDim2.fromOffset(startAbsSize.X, math.max(MIN_H, startAbsSize.Y + d.Y))
		elseif mode == "corner" then
			frame.Position = UDim2.fromOffset(startAbsPos.X, startAbsPos.Y)
			frame.Size = UDim2.fromOffset(math.max(MIN_W, startAbsSize.X + d.X), math.max(MIN_H, startAbsSize.Y + d.Y))
		end
	end)
	self._trove:Connect(UserInputService.InputEnded, function(io: InputObject)
		if io.UserInputType == Enum.UserInputType.MouseButton1 then
			mode = nil
		end
	end)

	self._frame, self._modalBtn, self._output, self._input, self._suggestFrame = frame, modalBtn, out, input, suggest
	self:_appendLine(string.format("v%s", Version.Version), Color3.fromRGB(95, 95, 95))

	self._trove:Connect(input:GetPropertyChangedSignal("Text"), function()
		if string.find(input.Text, "`", 1, true) then
			input.Text = string.gsub(input.Text, "`", "")
			return
		end
		self:_updateSuggestions(input.Text)
	end)
	self._trove:Connect(input.FocusLost, function(enterPressed: boolean)
		if enterPressed then
			self:_submitCommand()
		end
	end)
end

function CmdrClient:Init()
	self:_buildUI()

	self._trove:Add(Blink.Client.OnCmdrOutput(function(msg: string, isError: boolean)
		self:_appendLine(msg, if isError then Color3.fromRGB(235, 90, 90) else Color3.fromRGB(215, 215, 215))
	end))

	self._trove:Connect(UserInputService.InputBegan, function(io: InputObject)
		if self.ActivationKeys[io.KeyCode] then
			if not Players.LocalPlayer:GetAttribute("IsAdmin") then
				return
			end
			self:_setVisible(not (self._frame ~= nil and self._frame.Visible))
			return
		end

		if not self._frame or not self._frame.Visible or not self._input then
			return
		end

		if io.KeyCode == Enum.KeyCode.Escape then
			self:_setVisible(false)
		elseif io.KeyCode == Enum.KeyCode.Tab and self._topSuggestion then
			self._input.Text = self._topSuggestion .. " "
			self._input.CursorPosition = #self._input.Text + 1
			if self._suggestFrame then
				self._suggestFrame.Visible = false
			end
		elseif io.KeyCode == Enum.KeyCode.Up and #self._history > 0 then
			self._historyIndex = math.max(1, self._historyIndex - 1)
			self._input.Text = self._history[self._historyIndex] or ""
			self._input.CursorPosition = #self._input.Text + 1
		elseif io.KeyCode == Enum.KeyCode.Down and #self._history > 0 then
			self._historyIndex = math.min(#self._history + 1, self._historyIndex + 1)
			self._input.Text = self._history[self._historyIndex] or ""
			self._input.CursorPosition = #self._input.Text + 1
		end
	end)
end

function CmdrClient:Destroy()
	self._trove:Clean()
end

return CmdrClient
