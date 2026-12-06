--!strict
--!optimize 2

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Blink = require(script.Parent.Blink)
local Trove = require(script.Parent.Trove)
local Version = require(script.Parent.Parent.Version)

type CommandHint = { name: string, usage: string, desc: string }

local COMMAND_HINTS: { CommandHint } = {
	{ name = "help", usage = "help [cmd]", desc = "List all commands" },
	{ name = "version", usage = "version", desc = "Show TemplateCore version" },
	{ name = "admin", usage = "admin <add|remove|list> [username]", desc = "Manage admins by username" },
	{ name = "stat", usage = "stat <get|set|add> <player> <key> [value]", desc = "Edit profile stats" },
	{ name = "notify", usage = 'notify <all|player> "msg" [color]', desc = "Send notification" },
	{ name = "speed", usage = "speed <player|me> <value>", desc = "Set WalkSpeed" },
	{ name = "tp", usage = "tp <playerA> <playerB>", desc = "Teleport player" },
	{ name = "heal", usage = "heal [player|me]", desc = "Restore Health" },
	{ name = "god", usage = "god [player|me]", desc = "Toggle godmode" },
	{ name = "chrono", usage = "chrono <on|off|status>", desc = "Chrono replication" },
	{ name = "kick", usage = 'kick <player> ["reason"]', desc = "Kick player" },
	{ name = "resetdata", usage = "resetdata <player|me>", desc = "Reset profile" },
	{ name = "clear", usage = "clear", desc = "Clear console" },
}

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
	lbl.Size = UDim2.new(1, -12, 0, 16)
	lbl.AutomaticSize = Enum.AutomaticSize.Y
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.Code
	lbl.TextSize = 13
	lbl.TextWrapped = true
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = color or Color3.fromRGB(220, 220, 220)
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
				btn.BackgroundColor3 = if matches == 1 then Color3.fromRGB(54, 54, 54) else Color3.fromRGB(24, 24, 24)
				btn.BorderSizePixel = 0
				btn.Font = Enum.Font.Code
				btn.TextSize = 13
				btn.TextXAlignment = Enum.TextXAlignment.Left
				btn.TextColor3 = Color3.fromRGB(229, 197, 66)
				btn.Text = string.format(" %-11s %s", hint.name, hint.usage)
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

	if string.lower(text) == "clear" then
		self:_clearOutput()
		return
	end

	self:_appendLine("> " .. text, Color3.fromRGB(205, 205, 205))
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
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "CmdrConsole"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 1000
	gui.IgnoreGuiInset = true
	gui.Parent = playerGui
	self._trove:Add(gui)

	local modalBtn = Instance.new("TextButton")
	modalBtn.Name = "CursorUnlocker"
	modalBtn.Size = UDim2.new(0, 1, 0, 1)
	modalBtn.BackgroundTransparency = 1
	modalBtn.Text = ""
	modalBtn.Modal = true
	modalBtn.Visible = false
	modalBtn.Parent = gui

	-- CS2 Console 1:1 Window (sharp corners, charcoal body, black bottom bar)
	local frame = Instance.new("Frame")
	frame.Name = "CS2Console"
	frame.Size = UDim2.new(0.62, 0, 0.86, 0)
	frame.Position = UDim2.new(0.025, 0, 0.025, 0)
	frame.BackgroundColor3 = Color3.fromRGB(34, 34, 34)
	frame.BackgroundTransparency = 0.03
	frame.BorderSizePixel = 1
	frame.BorderColor3 = Color3.fromRGB(16, 16, 16)
	frame.Visible = false
	frame.Parent = gui

	-- Title Bar (#343434)
	local titleBar = Instance.new("Frame")
	titleBar.Name = "TitleBar"
	titleBar.Size = UDim2.new(1, 0, 0, 26)
	titleBar.BackgroundColor3 = Color3.fromRGB(52, 52, 52)
	titleBar.BorderSizePixel = 0
	titleBar.Parent = frame

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -36, 1, 0)
	title.Position = UDim2.new(0, 8, 0, 0)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextSize = 13
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.fromRGB(235, 235, 235)
	title.Text = "C O N S O L E"
	title.Parent = titleBar

	local closeBtn = Instance.new("TextButton")
	closeBtn.Size = UDim2.new(0, 24, 1, 0)
	closeBtn.Position = UDim2.new(1, -24, 0, 0)
	closeBtn.BackgroundTransparency = 1
	closeBtn.TextColor3 = Color3.fromRGB(190, 190, 190)
	closeBtn.Font = Enum.Font.Gotham
	closeBtn.TextSize = 13
	closeBtn.Text = "x"
	closeBtn.Parent = titleBar
	self._trove:Connect(closeBtn.Activated, function()
		self:_setVisible(false)
	end)

	-- Drag by TitleBar
	local dragging = false
	local dragStart = Vector2.zero
	local startPos = UDim2.new()
	self._trove:Connect(titleBar.InputBegan, function(io: InputObject)
		if io.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = true
			dragStart = Vector2.new(io.Position.X, io.Position.Y)
			startPos = frame.Position
		end
	end)
	self._trove:Connect(UserInputService.InputChanged, function(io: InputObject)
		if dragging and io.UserInputType == Enum.UserInputType.MouseMovement then
			local d = Vector2.new(io.Position.X, io.Position.Y) - dragStart
			frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		end
	end)
	self._trove:Connect(UserInputService.InputEnded, function(io: InputObject)
		if io.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = false
		end
	end)

	-- Log Area (#222222)
	local out = Instance.new("ScrollingFrame")
	out.Name = "Log"
	out.Size = UDim2.new(1, 0, 1, -50)
	out.Position = UDim2.new(0, 0, 0, 26)
	out.BackgroundTransparency = 1
	out.BorderSizePixel = 0
	out.ScrollBarThickness = 5
	out.ScrollBarImageColor3 = Color3.fromRGB(90, 90, 90)
	out.AutomaticCanvasSize = Enum.AutomaticSize.Y
	out.CanvasSize = UDim2.new(0, 0, 0, 0)
	out.Parent = frame
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingTop = UDim.new(0, 6)
	pad.Parent = out
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 1)
	list.Parent = out

	-- Pitch-Black Bottom Input Bar (#000000, full width)
	local input = Instance.new("TextBox")
	input.Name = "Input"
	input.Size = UDim2.new(1, 0, 0, 24)
	input.Position = UDim2.new(0, 0, 1, -24)
	input.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	input.BorderSizePixel = 0
	input.TextColor3 = Color3.fromRGB(235, 235, 235)
	input.PlaceholderText = ""
	input.Font = Enum.Font.Code
	input.TextSize = 13
	input.TextXAlignment = Enum.TextXAlignment.Left
	input.ClearTextOnFocus = false
	input.Text = ""
	input.Parent = frame
	local ip = Instance.new("UIPadding")
	ip.PaddingLeft = UDim.new(0, 8)
	ip.Parent = input

	-- Autocomplete Dropdown directly under black input bar
	local suggest = Instance.new("Frame")
	suggest.Name = "Suggestions"
	suggest.Position = UDim2.new(0, 0, 1, 0)
	suggest.Size = UDim2.new(1, 0, 0, 0)
	suggest.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	suggest.BorderSizePixel = 1
	suggest.BorderColor3 = Color3.fromRGB(48, 48, 48)
	suggest.Visible = false
	suggest.ZIndex = 10
	suggest.Parent = frame
	local sl = Instance.new("UIListLayout")
	sl.Parent = suggest

	self._frame = frame
	self._modalBtn = modalBtn
	self._output = out
	self._input = input
	self._suggestFrame = suggest

	self:_appendLine(string.format("TemplateCore v%s loaded. Type 'help' for commands.", Version.Version), Color3.fromRGB(229, 197, 66))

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
		self:_appendLine(msg, if isError then Color3.fromRGB(229, 197, 66) else Color3.fromRGB(220, 220, 220))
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
