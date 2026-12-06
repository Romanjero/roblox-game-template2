--!strict
--!optimize 2

--[[
	Cmdr Client Console — CS2 Developer Console Style (TemplateCore v1.1.0)
	- Toggle keys: Backquote (~) or F2
	- Draggable graphite window with CS2 amber accent, Clear & Submit buttons
	- Live autocomplete dropdown with Tab completion + Up/Down history
	- Modal cursor unlock so it works seamlessly in LockFirstPerson shooters
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Blink = require(script.Parent.Blink)
local Trove = require(script.Parent.Trove)
local Version = require(script.Parent.Parent.Version)

type CommandHint = { name: string, usage: string, desc: string }

local COMMAND_HINTS: { CommandHint } = {
	{ name = "help", usage = "help [cmd]", desc = "List all commands" },
	{ name = "version", usage = "version", desc = "Show TemplateCore version & Chrono status" },
	{ name = "admin", usage = "admin <add|remove|list> [username]", desc = "Manage admins by Roblox username" },
	{ name = "stat", usage = "stat <get|set|add> <player> <key> [value]", desc = "Inspect or edit profile stats" },
	{ name = "notify", usage = 'notify <all|player> "msg" [color]', desc = "Broadcast toast notification" },
	{ name = "speed", usage = "speed <player|me> <value>", desc = "Set player WalkSpeed" },
	{ name = "tp", usage = "tp <playerA> <playerB>", desc = "Teleport player A to player B" },
	{ name = "heal", usage = "heal [player|me]", desc = "Restore Health to MaxHealth" },
	{ name = "god", usage = "god [player|me]", desc = "Toggle godmode" },
	{ name = "chrono", usage = "chrono <on|off|status>", desc = "Toggle/inspect Chrono replication" },
	{ name = "kick", usage = 'kick <player> ["reason"]', desc = "Kick a player" },
	{ name = "resetdata", usage = "resetdata <player|me>", desc = "Reset player profile to defaults" },
	{ name = "clear", usage = "clear", desc = "Clear console output locally" },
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
	lbl.Size = UDim2.new(1, -10, 0, 18)
	lbl.AutomaticSize = Enum.AutomaticSize.Y
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.Code
	lbl.TextSize = 14
	lbl.TextWrapped = true
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = color or Color3.fromRGB(215, 220, 228)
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
				btn.Size = UDim2.new(1, 0, 0, 22)
				btn.BackgroundColor3 = if matches == 1 then Color3.fromRGB(45, 50, 62) else Color3.fromRGB(26, 29, 36)
				btn.BorderSizePixel = 0
				btn.AutoButtonColor = true
				btn.Font = Enum.Font.Code
				btn.TextSize = 13
				btn.TextXAlignment = Enum.TextXAlignment.Left
				btn.TextColor3 = Color3.fromRGB(235, 190, 95)
				btn.Text = string.format("  %-12s  %s  (%s)", hint.name, hint.usage, hint.desc)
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
	sf.Size = UDim2.new(1, -92, 0, math.min(matches, 6) * 22 + 4)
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

	self:_appendLine("] " .. text, Color3.fromRGB(235, 185, 75))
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
			-- Strip any stray backquote character typed on open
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

	-- Invisible Modal button unlocks mouse cursor when in LockFirstPerson
	local modalBtn = Instance.new("TextButton")
	modalBtn.Name = "CursorUnlocker"
	modalBtn.Size = UDim2.new(0, 1, 0, 1)
	modalBtn.BackgroundTransparency = 1
	modalBtn.Text = ""
	modalBtn.Modal = true
	modalBtn.Visible = false
	modalBtn.Parent = gui

	-- CS2 Console Window
	local frame = Instance.new("Frame")
	frame.Name = "CS2Console"
	frame.Size = UDim2.new(0, 720, 0, 420)
	frame.Position = UDim2.new(0.5, -360, 0.08, 0)
	frame.BackgroundColor3 = Color3.fromRGB(24, 26, 31)
	frame.BackgroundTransparency = 0.06
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = gui

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(62, 68, 82)
	stroke.Thickness = 1
	stroke.Parent = frame

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = frame

	-- Title Bar (Draggable)
	local titleBar = Instance.new("Frame")
	titleBar.Name = "TitleBar"
	titleBar.Size = UDim2.new(1, 0, 0, 30)
	titleBar.BackgroundColor3 = Color3.fromRGB(18, 20, 24)
	titleBar.BorderSizePixel = 0
	titleBar.Parent = frame

	local accentLine = Instance.new("Frame")
	accentLine.Size = UDim2.new(1, 0, 0, 2)
	accentLine.Position = UDim2.new(0, 0, 0, 0)
	accentLine.BackgroundColor3 = Color3.fromRGB(230, 168, 53)
	accentLine.BorderSizePixel = 0
	accentLine.Parent = titleBar

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -130, 1, 0)
	title.Position = UDim2.new(0, 10, 0, 1)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.Code
	title.TextSize = 14
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.fromRGB(230, 234, 242)
	title.Text = string.format("Console  |  TemplateCore v%s  (~ / F2)", Version.Version)
	title.Parent = titleBar

	local clearBtn = Instance.new("TextButton")
	clearBtn.Size = UDim2.new(0, 56, 0, 20)
	clearBtn.Position = UDim2.new(1, -92, 0.5, -10)
	clearBtn.BackgroundColor3 = Color3.fromRGB(40, 44, 54)
	clearBtn.TextColor3 = Color3.fromRGB(205, 210, 220)
	clearBtn.Font = Enum.Font.Code
	clearBtn.TextSize = 12
	clearBtn.Text = "Clear"
	clearBtn.Parent = titleBar
	local cc = Instance.new("UICorner"); cc.CornerRadius = UDim.new(0, 3); cc.Parent = clearBtn
	self._trove:Connect(clearBtn.Activated, function()
		self:_clearOutput()
	end)

	local closeBtn = Instance.new("TextButton")
	closeBtn.Size = UDim2.new(0, 24, 0, 20)
	closeBtn.Position = UDim2.new(1, -30, 0.5, -10)
	closeBtn.BackgroundColor3 = Color3.fromRGB(48, 52, 62)
	closeBtn.TextColor3 = Color3.fromRGB(230, 230, 235)
	closeBtn.Font = Enum.Font.Code
	closeBtn.TextSize = 14
	closeBtn.Text = "X"
	closeBtn.Parent = titleBar
	local xc = Instance.new("UICorner"); xc.CornerRadius = UDim.new(0, 3); xc.Parent = closeBtn
	self._trove:Connect(closeBtn.Activated, function()
		self:_setVisible(false)
	end)

	-- Dragging logic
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
			local delta = Vector2.new(io.Position.X, io.Position.Y) - dragStart
			frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
		end
	end)
	self._trove:Connect(UserInputService.InputEnded, function(io: InputObject)
		if io.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = false
		end
	end)

	-- Output Log Area
	local out = Instance.new("ScrollingFrame")
	out.Name = "Log"
	out.Size = UDim2.new(1, -16, 1, -78)
	out.Position = UDim2.new(0, 8, 0, 36)
	out.BackgroundColor3 = Color3.fromRGB(16, 18, 22)
	out.BackgroundTransparency = 0.15
	out.BorderSizePixel = 0
	out.ScrollBarThickness = 6
	out.ScrollBarImageColor3 = Color3.fromRGB(110, 118, 136)
	out.AutomaticCanvasSize = Enum.AutomaticSize.Y
	out.CanvasSize = UDim2.new(0, 0, 0, 0)
	out.Parent = frame
	local pad = Instance.new("UIPadding"); pad.PaddingLeft = UDim.new(0, 6); pad.PaddingTop = UDim.new(0, 4); pad.Parent = out
	local list = Instance.new("UIListLayout"); list.Padding = UDim.new(0, 2); list.Parent = out

	-- Input Row
	local input = Instance.new("TextBox")
	input.Name = "Input"
	input.Size = UDim2.new(1, -92, 0, 28)
	input.Position = UDim2.new(0, 8, 1, -36)
	input.BackgroundColor3 = Color3.fromRGB(14, 16, 20)
	input.TextColor3 = Color3.fromRGB(240, 244, 250)
	input.PlaceholderText = "Enter command (Tab to autocomplete, 'help' for list)..."
	input.PlaceholderColor3 = Color3.fromRGB(115, 122, 138)
	input.Font = Enum.Font.Code
	input.TextSize = 14
	input.TextXAlignment = Enum.TextXAlignment.Left
	input.ClearTextOnFocus = false
	input.Text = ""
	input.Parent = frame
	local ip = Instance.new("UIPadding"); ip.PaddingLeft = UDim.new(0, 8); ip.Parent = input
	local ic = Instance.new("UICorner"); ic.CornerRadius = UDim.new(0, 3); ic.Parent = input
	local is = Instance.new("UIStroke"); is.Color = Color3.fromRGB(70, 76, 92); is.Thickness = 1; is.Parent = input

	local submitBtn = Instance.new("TextButton")
	submitBtn.Name = "Submit"
	submitBtn.Size = UDim2.new(0, 72, 0, 28)
	submitBtn.Position = UDim2.new(1, -80, 1, -36)
	submitBtn.BackgroundColor3 = Color3.fromRGB(48, 54, 66)
	submitBtn.TextColor3 = Color3.fromRGB(235, 238, 245)
	submitBtn.Font = Enum.Font.Code
	submitBtn.TextSize = 13
	submitBtn.Text = "Submit"
	submitBtn.Parent = frame
	local sc = Instance.new("UICorner"); sc.CornerRadius = UDim.new(0, 3); sc.Parent = submitBtn
	self._trove:Connect(submitBtn.Activated, function()
		self:_submitCommand()
	end)

	-- Autocomplete Dropdown (below console input, CS2 style)
	local suggest = Instance.new("Frame")
	suggest.Name = "Suggestions"
	suggest.Position = UDim2.new(0, 8, 1, -4)
	suggest.Size = UDim2.new(1, -92, 0, 0)
	suggest.BackgroundColor3 = Color3.fromRGB(22, 24, 30)
	suggest.BorderSizePixel = 0
	suggest.Visible = false
	suggest.ZIndex = 10
	suggest.Parent = frame
	local ss = Instance.new("UIStroke"); ss.Color = Color3.fromRGB(230, 168, 53); ss.Thickness = 1; ss.Parent = suggest
	local sl = Instance.new("UIListLayout"); sl.Parent = suggest

	self._frame = frame
	self._modalBtn = modalBtn
	self._output = out
	self._input = input
	self._suggestFrame = suggest

	self:_appendLine(string.format("TemplateCore v%s Developer Console ready. Type 'help' for commands.", Version.Version), Color3.fromRGB(150, 160, 180))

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
		self:_appendLine(msg, if isError then Color3.fromRGB(255, 105, 105) else Color3.fromRGB(195, 230, 200))
	end))

	self._trove:Connect(UserInputService.InputBegan, function(io: InputObject, _gp: boolean)
		if self.ActivationKeys[io.KeyCode] then
			if not Players.LocalPlayer:GetAttribute("IsAdmin") then
				return
			end
			local isOpen = self._frame ~= nil and self._frame.Visible
			self:_setVisible(not isOpen)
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
