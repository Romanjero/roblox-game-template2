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
	{ name = "clear", usage = "clear", desc = "Clear terminal" },
	{ name = "cls", usage = "cls", desc = "Clear terminal" },
}

local MIN_W, MIN_H = 380, 220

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
	_promptPrefix = "PS C:\\Users\\Player> ",
	_maximized = false,
	_savedPos = UDim2.new(0.5, -340, 0.5, -200),
	_savedSize = UDim2.new(0, 680, 0, 400),
}

function CmdrClient:_appendLine(text: string, color: Color3?)
	local out = self._output
	if not out then
		return
	end
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -12, 0, 18)
	lbl.AutomaticSize = Enum.AutomaticSize.Y
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.Code
	lbl.TextSize = 14
	lbl.TextWrapped = true
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = color or Color3.fromRGB(204, 204, 204)
	lbl.Text = text
	lbl.Parent = out

	task.defer(function()
		if out.Parent then
			out.CanvasPosition = Vector2.new(0, math.max(0, out.AbsoluteCanvasSize.Y))
		end
	end)
end

function CmdrClient:_printBanner()
	self:_appendLine(string.format("Windows Terminal // TemplateCore v%s", Version.Version), Color3.fromRGB(204, 204, 204))
	self:_appendLine("(C) roblox-game-template2. Type 'help' for commands.", Color3.fromRGB(165, 165, 165))
	self:_appendLine("", Color3.fromRGB(204, 204, 204))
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
				btn.BackgroundColor3 = if matches == 1 then Color3.fromRGB(38, 38, 38) else Color3.fromRGB(18, 18, 18)
				btn.BorderSizePixel = 0
				btn.Font = Enum.Font.Code
				btn.TextSize = 13
				btn.TextXAlignment = Enum.TextXAlignment.Left
				btn.TextColor3 = Color3.fromRGB(220, 220, 220)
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
	sf.Size = UDim2.new(1, -16, 0, math.min(matches, 6) * 22)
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

	self:_appendLine(self._promptPrefix .. text, Color3.fromRGB(230, 230, 230))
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

function CmdrClient:_toggleMaximize()
	local frame = self._frame
	if not frame then
		return
	end
	if not self._maximized then
		self._savedPos = frame.Position
		self._savedSize = frame.Size
		frame.Position = UDim2.new(0.02, 0, 0.03, 0)
		frame.Size = UDim2.new(0.96, 0, 0.94, 0)
		self._maximized = true
	else
		frame.Position = self._savedPos
		frame.Size = self._savedSize
		self._maximized = false
	end
end

function CmdrClient:_buildUI()
	local localPlayer = Players.LocalPlayer
	self._promptPrefix = string.format("PS C:\\Users\\%s> ", localPlayer.Name)

	local gui = Instance.new("ScreenGui")
	gui.Name = "CmdrConsole"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 1000
	gui.IgnoreGuiInset = true
	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	self._trove:Add(gui)

	local modalBtn = Instance.new("TextButton")
	modalBtn.Name = "CursorUnlocker"
	modalBtn.Size = UDim2.new(0, 1, 0, 1)
	modalBtn.BackgroundTransparency = 1
	modalBtn.Text = ""
	modalBtn.Modal = true
	modalBtn.Visible = false
	modalBtn.Parent = gui

	-- Windows Terminal Main Window (centered, borderless, ultra-dark #0C0C0C)
	local frame = Instance.new("Frame")
	frame.Name = "WindowsTerminal"
	frame.Size = UDim2.new(0, 680, 0, 400)
	frame.Position = UDim2.new(0.5, -340, 0.5, -200)
	frame.BackgroundColor3 = Color3.fromRGB(12, 12, 12)
	frame.BackgroundTransparency = 0.03
	frame.BorderSizePixel = 0
	frame.ClipsDescendants = false
	frame.Visible = false
	frame.Parent = gui
	local mainCorner = Instance.new("UICorner")
	mainCorner.CornerRadius = UDim.new(0, 8)
	mainCorner.Parent = frame

	-- Top Tab Bar (#202020)
	local topBar = Instance.new("Frame")
	topBar.Name = "TabBar"
	topBar.Size = UDim2.new(1, 0, 0, 34)
	topBar.BackgroundColor3 = Color3.fromRGB(32, 32, 32)
	topBar.BorderSizePixel = 0
	topBar.Parent = frame
	local topCorner = Instance.new("UICorner")
	topCorner.CornerRadius = UDim.new(0, 8)
	topCorner.Parent = topBar
	local topSquareMask = Instance.new("Frame")
	topSquareMask.Size = UDim2.new(1, 0, 0, 10)
	topSquareMask.Position = UDim2.new(0, 0, 1, -10)
	topSquareMask.BackgroundColor3 = Color3.fromRGB(32, 32, 32)
	topSquareMask.BorderSizePixel = 0
	topSquareMask.Parent = topBar

	-- Active Tab (blends seamlessly into #0C0C0C body)
	local tab = Instance.new("Frame")
	tab.Name = "ActiveTab"
	tab.Size = UDim2.new(0, 210, 0, 28)
	tab.Position = UDim2.new(0, 8, 0, 6)
	tab.BackgroundColor3 = Color3.fromRGB(12, 12, 12)
	tab.BorderSizePixel = 0
	tab.ZIndex = 2
	tab.Parent = topBar
	local tabCorner = Instance.new("UICorner")
	tabCorner.CornerRadius = UDim.new(0, 6)
	tabCorner.Parent = tab
	local tabMask = Instance.new("Frame")
	tabMask.Size = UDim2.new(1, 0, 0, 8)
	tabMask.Position = UDim2.new(0, 0, 1, -8)
	tabMask.BackgroundColor3 = Color3.fromRGB(12, 12, 12)
	tabMask.BorderSizePixel = 0
	tabMask.ZIndex = 2
	tabMask.Parent = tab

	local psIcon = Instance.new("TextLabel")
	psIcon.Size = UDim2.new(0, 18, 0, 14)
	psIcon.Position = UDim2.new(0, 8, 0.5, -7)
	psIcon.BackgroundColor3 = Color3.fromRGB(36, 114, 200)
	psIcon.BorderSizePixel = 0
	psIcon.Font = Enum.Font.Code
	psIcon.TextSize = 10
	psIcon.TextColor3 = Color3.fromRGB(255, 255, 255)
	psIcon.Text = ">_"
	psIcon.ZIndex = 3
	psIcon.Parent = tab
	local icCorner = Instance.new("UICorner")
	icCorner.CornerRadius = UDim.new(0, 2)
	icCorner.Parent = psIcon

	local tabTitle = Instance.new("TextLabel")
	tabTitle.Size = UDim2.new(1, -54, 1, 0)
	tabTitle.Position = UDim2.new(0, 32, 0, 0)
	tabTitle.BackgroundTransparency = 1
	tabTitle.Font = Enum.Font.Gotham
	tabTitle.TextSize = 12
	tabTitle.TextXAlignment = Enum.TextXAlignment.Left
	tabTitle.TextTruncate = Enum.TextTruncate.AtEnd
	tabTitle.TextColor3 = Color3.fromRGB(235, 235, 235)
	tabTitle.Text = "Administrator: Cmdr"
	tabTitle.ZIndex = 3
	tabTitle.Parent = tab

	local tabClose = Instance.new("TextButton")
	tabClose.Size = UDim2.new(0, 20, 0, 20)
	tabClose.Position = UDim2.new(1, -24, 0.5, -10)
	tabClose.BackgroundTransparency = 1
	tabClose.Font = Enum.Font.Gotham
	tabClose.TextSize = 12
	tabClose.TextColor3 = Color3.fromRGB(170, 170, 170)
	tabClose.Text = "x"
	tabClose.ZIndex = 3
	tabClose.Parent = tab
	self._trove:Connect(tabClose.Activated, function()
		self:_setVisible(false)
	end)

	-- "+" Button (clears/resets terminal like new tab)
	local newTabBtn = Instance.new("TextButton")
	newTabBtn.Size = UDim2.new(0, 26, 0, 24)
	newTabBtn.Position = UDim2.new(0, 224, 0, 6)
	newTabBtn.BackgroundTransparency = 1
	newTabBtn.Font = Enum.Font.Gotham
	newTabBtn.TextSize = 16
	newTabBtn.TextColor3 = Color3.fromRGB(190, 190, 190)
	newTabBtn.Text = "+"
	newTabBtn.ZIndex = 2
	newTabBtn.Parent = topBar
	self._trove:Connect(newTabBtn.Activated, function()
		self:_clearOutput()
		self:_printBanner()
	end)

	-- Windows 11 Caption Buttons (Minimize, Maximize, Close)
	local function makeCaptionBtn(text: string, offsetX: number, isClose: boolean): TextButton
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(0, 40, 1, 0)
		b.Position = UDim2.new(1, offsetX, 0, 0)
		b.BackgroundColor3 = Color3.fromRGB(32, 32, 32)
		b.BackgroundTransparency = 1
		b.BorderSizePixel = 0
		b.Font = Enum.Font.Gotham
		b.TextSize = 13
		b.TextColor3 = Color3.fromRGB(205, 205, 205)
		b.Text = text
		b.ZIndex = 3
		b.Parent = topBar
		self._trove:Connect(b.MouseEnter, function()
			b.BackgroundTransparency = 0
			b.BackgroundColor3 = if isClose then Color3.fromRGB(196, 43, 28) else Color3.fromRGB(52, 52, 52)
		end)
		self._trove:Connect(b.MouseLeave, function()
			b.BackgroundTransparency = 1
		end)
		return b
	end

	local minBtn = makeCaptionBtn("—", -120, false)
	local maxBtn = makeCaptionBtn("□", -80, false)
	local closeBtn = makeCaptionBtn("✕", -40, true)
	self._trove:Connect(minBtn.Activated, function() self:_setVisible(false) end)
	self._trove:Connect(maxBtn.Activated, function() self:_toggleMaximize() end)
	self._trove:Connect(closeBtn.Activated, function() self:_setVisible(false) end)

	-- Output Area
	local out = Instance.new("ScrollingFrame")
	out.Name = "Log"
	out.Size = UDim2.new(1, -16, 1, -72)
	out.Position = UDim2.new(0, 8, 0, 40)
	out.BackgroundTransparency = 1
	out.BorderSizePixel = 0
	out.ScrollBarThickness = 5
	out.ScrollBarImageColor3 = Color3.fromRGB(72, 72, 72)
	out.AutomaticCanvasSize = Enum.AutomaticSize.Y
	out.CanvasSize = UDim2.new(0, 0, 0, 0)
	out.Parent = frame
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 2)
	list.Parent = out

	-- Bottom Prompt Row (PS C:\Users\Name> [TextBox])
	local inputRow = Instance.new("Frame")
	inputRow.Name = "PromptRow"
	inputRow.Size = UDim2.new(1, -16, 0, 24)
	inputRow.Position = UDim2.new(0, 8, 1, -30)
	inputRow.BackgroundTransparency = 1
	inputRow.Parent = frame

	local promptLbl = Instance.new("TextLabel")
	promptLbl.Size = UDim2.new(0, 0, 1, 0)
	promptLbl.AutomaticSize = Enum.AutomaticSize.X
	promptLbl.BackgroundTransparency = 1
	promptLbl.Font = Enum.Font.Code
	promptLbl.TextSize = 14
	promptLbl.TextXAlignment = Enum.TextXAlignment.Left
	promptLbl.TextColor3 = Color3.fromRGB(204, 204, 204)
	promptLbl.Text = self._promptPrefix
	promptLbl.Parent = inputRow

	local input = Instance.new("TextBox")
	input.Name = "Input"
	input.Size = UDim2.new(1, 0, 1, 0)
	input.BackgroundTransparency = 1
	input.BorderSizePixel = 0
	input.TextColor3 = Color3.fromRGB(240, 240, 240)
	input.PlaceholderText = ""
	input.Font = Enum.Font.Code
	input.TextSize = 14
	input.TextXAlignment = Enum.TextXAlignment.Left
	input.ClearTextOnFocus = false
	input.Text = ""
	input.Parent = inputRow

	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	rowLayout.Parent = inputRow

	-- Autocomplete Dropdown
	local suggest = Instance.new("Frame")
	suggest.Name = "Suggestions"
	suggest.Position = UDim2.new(0, 8, 1, 2)
	suggest.Size = UDim2.new(1, -16, 0, 0)
	suggest.BackgroundColor3 = Color3.fromRGB(18, 18, 18)
	suggest.BorderSizePixel = 0
	suggest.Visible = false
	suggest.ZIndex = 10
	suggest.Parent = frame
	local sc = Instance.new("UICorner"); sc.CornerRadius = UDim.new(0, 4); sc.Parent = suggest
	local sl = Instance.new("UIListLayout"); sl.Parent = suggest

	-- Drag & Edge/Corner Resize Handles
	local mode: string? = nil -- "drag", "right", "bottom", "corner", "left"
	local startMouse = Vector2.zero
	local startAbsPos = Vector2.zero
	local startAbsSize = Vector2.zero

	local function beginOp(op: string, io: InputObject)
		if io.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end
		self._maximized = false
		mode = op
		startMouse = Vector2.new(io.Position.X, io.Position.Y)
		startAbsPos = frame.AbsolutePosition
		startAbsSize = frame.AbsoluteSize
	end

	self._trove:Connect(topBar.InputBegan, function(io) beginOp("drag", io) end)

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
		local delta = Vector2.new(io.Position.X, io.Position.Y) - startMouse
		if mode == "drag" then
			frame.Position = UDim2.fromOffset(startAbsPos.X + delta.X, startAbsPos.Y + delta.Y)
		elseif mode == "right" then
			frame.Position = UDim2.fromOffset(startAbsPos.X, startAbsPos.Y)
			frame.Size = UDim2.fromOffset(math.max(MIN_W, startAbsSize.X + delta.X), startAbsSize.Y)
		elseif mode == "left" then
			local newW = math.max(MIN_W, startAbsSize.X - delta.X)
			local dx = startAbsSize.X - newW
			frame.Position = UDim2.fromOffset(startAbsPos.X + dx, startAbsPos.Y)
			frame.Size = UDim2.fromOffset(newW, startAbsSize.Y)
		elseif mode == "bottom" then
			frame.Position = UDim2.fromOffset(startAbsPos.X, startAbsPos.Y)
			frame.Size = UDim2.fromOffset(startAbsSize.X, math.max(MIN_H, startAbsSize.Y + delta.Y))
		elseif mode == "corner" then
			frame.Position = UDim2.fromOffset(startAbsPos.X, startAbsPos.Y)
			frame.Size = UDim2.fromOffset(math.max(MIN_W, startAbsSize.X + delta.X), math.max(MIN_H, startAbsSize.Y + delta.Y))
		end
	end)

	self._trove:Connect(UserInputService.InputEnded, function(io: InputObject)
		if io.UserInputType == Enum.UserInputType.MouseButton1 then
			mode = nil
		end
	end)

	self._frame = frame
	self._modalBtn = modalBtn
	self._output = out
	self._input = input
	self._suggestFrame = suggest

	self:_printBanner()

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
		self:_appendLine(msg, if isError then Color3.fromRGB(241, 76, 76) else Color3.fromRGB(204, 204, 204))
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
