--!strict
--!optimize 2

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Blink = require(script.Parent.Blink)
local Chrono = require(script.Parent.Chrono)
local Trove = require(script.Parent.Trove)
local Format = require(script.Parent.Parent.Utils.Format)
local Version = require(script.Parent.Parent.Version)

type CommandHint = { name: string, usage: string }

local COMMAND_HINTS: { CommandHint } = {
	{ name = "help", usage = "help [cmd]" },
	{ name = "fastfetch", usage = "fastfetch (Roblox system info)" },
	{ name = "clear", usage = "clear (clear console log)" },
	{ name = "cls", usage = "cls (clear console log)" },
	{ name = "resetui", usage = "resetui (reset size & center)" },
	{ name = "center", usage = "center (reset size & center)" },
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
}

local DEFAULT_SIZE = UDim2.new(0, 560, 0, 300)
local DEFAULT_POS = UDim2.new(0.5, -280, 0.5, -150)
local MIN_W, MIN_H = 300, 150

local ROBLOX_LOGO = {
	"      O#Oo:.                  ",
	"     .@@@@@@@@#Oo::.          ",
	"     #@@@@@@@@@@@@@@@##Oo:.   ",
	"    :@@@@@@@@@@@@@@@@@@@@@@@@o",
	"    #@@@@@@@@@@@@@@@@@@@@@@@@.",
	"   :@@@@@@@@#oO#@@@@@@@@@@@@O ",
	"    ..:oO#@@.    ..:oO#@@@@@. ",
	"  .:.                    .::  ",
	"  @@@@#OOo:.      @##Oo:.     ",
	" o@@@@@@@@@@@@#OoO@@@@@@@@o   ",
	".@@@@@@@@@@@@@@@@@@@@@@@@@    ",
	"o@@@@@@@@@@@@@@@@@@@@@@@@o    ",
	"  ..:oO#@@@@@@@@@@@@@@@@#     ",
	"          .:ooO#@@@@@@@@:     ",
	"                 ..:oO#O      ",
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
	_ghostLbl = nil :: TextLabel?,
	_suggestFrame = nil :: Frame?,
	_topSuggestion = nil :: string?,
	_promptPrefix = "player> ",
	_fps = 60,
}

function CmdrClient:_appendLine(text: string, color: Color3?, richText: boolean?)
	local out = self._output
	if not out then
		return
	end
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -10, 0, 15)
	lbl.AutomaticSize = Enum.AutomaticSize.Y
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.Code
	lbl.TextSize = 13
	lbl.TextWrapped = true
	lbl.RichText = richText == true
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

function CmdrClient:_resetUI()
	if self._frame then
		self._frame.Size = DEFAULT_SIZE
		self._frame.Position = DEFAULT_POS
	end
end

function CmdrClient:_runFastfetch()
	local lp = Players.LocalPlayer
	local cam = Workspace.CurrentCamera
	local vp = if cam then cam.ViewportSize else Vector2.zero
	local pingMs = math.round(lp:GetNetworkPing() * 1000)
	local memMb = math.round(Stats:GetTotalMemoryUsageMb())
	local envName = if RunService:IsStudio() then "Roblox Studio" else "Roblox Client"
	local chronoState = if Chrono.Enabled then string.format("ON (%dHz)", Chrono.TickRate) else "OFF"
	local header = string.format("%s@roblox", string.lower(lp.Name))
	local sep = string.rep("-", #header)

	local info: { string } = {
		string.format('<font color="#4DA6FF"><b>%s</b></font>', header),
		string.format('<font color="#666666">%s</font>', sep),
		string.format('<font color="#4DA6FF"><b>Template</b></font>: roblox-game-template2 v%s', Version.Version),
		string.format('<font color="#4DA6FF"><b>Env</b></font>: %s', envName),
		string.format('<font color="#4DA6FF"><b>Place</b></font>: %d (Universe %d)', game.PlaceId, game.GameId),
		string.format('<font color="#4DA6FF"><b>Players</b></font>: %d / %d', #Players:GetPlayers(), Players.MaxPlayers),
		string.format('<font color="#4DA6FF"><b>FPS</b></font>: %d fps  |  <font color="#4DA6FF"><b>Ping</b></font>: %d ms', self._fps, pingMs),
		string.format('<font color="#4DA6FF"><b>Memory</b></font>: %d MB  |  <font color="#4DA6FF"><b>Instances</b></font>: %s', memMb, Format.Commas(Stats.InstanceCount)),
		string.format('<font color="#4DA6FF"><b>Resolution</b></font>: %dx%d', math.round(vp.X), math.round(vp.Y)),
		string.format('<font color="#4DA6FF"><b>Net / Rep</b></font>: Blink + Chrono %s', chronoState),
		string.format('<font color="#4DA6FF"><b>Uptime</b></font>: %s', Format.Time(Workspace.DistributedGameTime)),
		'<font color="#FFFFFF">███</font><font color="#4DA6FF">███</font><font color="#55EB82">███</font><font color="#E5C542">███</font><font color="#FF5F5F">███</font><font color="#B478FF">███</font>',
	}

	for i = 1, #ROBLOX_LOGO do
		local logoLine = ROBLOX_LOGO[i]
		local rightLine = info[i] or ""
		local line = string.format('<font color="#FFFFFF">%s</font>  %s', logoLine, rightLine)
		self:_appendLine(line, Color3.fromRGB(220, 220, 220), true)
	end
end

function CmdrClient:_updateSuggestions(rawText: string)
	local sf = self._suggestFrame
	local ghost = self._ghostLbl
	if not sf then
		return
	end
	for _, c in sf:GetChildren() do
		if c:IsA("TextButton") then
			c:Destroy()
		end
	end
	self._topSuggestion = nil
	if ghost then
		ghost.Text = ""
	end

	local trimmed = string.lower((string.gsub(rawText, "^%s+", "")))
	if #trimmed == 0 then
		sf.Visible = false
		return
	end

	local cmdWord = string.match(trimmed, "^(%S+)") or ""
	local hasSpace = string.find(trimmed, " ", 1, true) ~= nil

	local matches = 0
	local firstHint: CommandHint? = nil
	for _, hint in COMMAND_HINTS do
		local matched = if hasSpace
			then hint.name == cmdWord
			else string.sub(hint.name, 1, #cmdWord) == cmdWord
		if matched then
			matches += 1
			if matches == 1 then
				firstHint = hint
				if not hasSpace then
					self._topSuggestion = hint.name
				end
			end
			if matches <= 6 then
				local btn = Instance.new("TextButton")
				btn.Size = UDim2.new(1, 0, 0, 20)
				btn.BackgroundColor3 = if matches == 1 then Color3.fromRGB(24, 24, 24) else Color3.fromRGB(10, 10, 10)
				btn.BorderSizePixel = 0
				btn.Font = Enum.Font.Code
				btn.TextSize = 13
				btn.TextXAlignment = Enum.TextXAlignment.Left
				btn.TextColor3 = Color3.fromRGB(215, 215, 215)
				btn.Text = string.format("  %-11s %s", hint.name, hint.usage)
				btn.ZIndex = 2
				btn.Parent = sf
				btn.Activated:Connect(function()
					if self._input then
						self._input.Text = hint.name
						self._input.CursorPosition = #self._input.Text + 1
						self._input:CaptureFocus()
						self:_updateSuggestions(self._input.Text)
					end
				end)
			end
		end
	end

	if ghost and firstHint then
		if not hasSpace then
			if string.lower(rawText) == firstHint.name then
				ghost.Text = rawText .. string.sub(firstHint.usage, #firstHint.name + 1)
			else
				ghost.Text = rawText .. string.sub(firstHint.name, #rawText + 1)
			end
		elseif #rawText < #firstHint.usage and string.sub(string.lower(firstHint.usage), 1, #rawText) == string.lower(rawText) then
			ghost.Text = rawText .. string.sub(firstHint.usage, #rawText + 1)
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
	if self._ghostLbl then
		self._ghostLbl.Text = ""
	end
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
	elseif lower == "resetui" or lower == "center" or lower == "reset" then
		self:_resetUI()
		self:_appendLine("Console size and position reset.", Color3.fromRGB(140, 140, 140))
	elseif lower == "fastfetch" or lower == "fetch" or lower == "neofetch" then
		self:_appendLine(self._promptPrefix .. text, Color3.fromRGB(145, 145, 145))
		self:_runFastfetch()
	else
		self:_appendLine(self._promptPrefix .. text, Color3.fromRGB(145, 145, 145))
		Blink.Client.CmdrExecute(text)
	end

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
	local localPlayer = Players.LocalPlayer
	self._promptPrefix = string.lower(localPlayer.Name) .. "> "

	local gui = Instance.new("ScreenGui")
	gui.Name = "CmdrConsole"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 1000
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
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

	local frame = Instance.new("Frame")
	frame.Name = "Console"
	frame.Size = DEFAULT_SIZE
	frame.Position = DEFAULT_POS
	frame.BackgroundColor3 = Color3.fromRGB(6, 6, 6)
	frame.BackgroundTransparency = 0.08
	frame.BorderSizePixel = 0
	frame.Active = true
	frame.Visible = false
	frame.Parent = gui

	local out = Instance.new("ScrollingFrame")
	out.Name = "Log"
	out.Size = UDim2.new(1, -16, 1, -36)
	out.Position = UDim2.new(0, 8, 0, 6)
	out.BackgroundTransparency = 1
	out.BorderSizePixel = 0
	out.ScrollBarThickness = 4
	out.ScrollBarImageColor3 = Color3.fromRGB(55, 55, 55)
	out.AutomaticCanvasSize = Enum.AutomaticSize.Y
	out.CanvasSize = UDim2.new(0, 0, 0, 0)
	out.Parent = frame
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 0)
	list.Parent = out

	local promptRow = Instance.new("Frame")
	promptRow.Name = "PromptRow"
	promptRow.Size = UDim2.new(1, -16, 0, 22)
	promptRow.Position = UDim2.new(0, 8, 1, -26)
	promptRow.BackgroundTransparency = 1
	promptRow.ClipsDescendants = true
	promptRow.Parent = frame

	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	rowLayout.Parent = promptRow

	local promptLbl = Instance.new("TextLabel")
	promptLbl.LayoutOrder = 1
	promptLbl.Size = UDim2.new(0, 0, 1, 0)
	promptLbl.AutomaticSize = Enum.AutomaticSize.X
	promptLbl.BackgroundTransparency = 1
	promptLbl.Font = Enum.Font.Code
	promptLbl.TextSize = 13
	promptLbl.TextXAlignment = Enum.TextXAlignment.Left
	promptLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
	promptLbl.Text = self._promptPrefix
	promptLbl.Parent = promptRow

	local inputWrap = Instance.new("Frame")
	inputWrap.Name = "InputWrap"
	inputWrap.LayoutOrder = 2
	inputWrap.Size = UDim2.new(0, 0, 1, 0)
	inputWrap.BackgroundTransparency = 1
	inputWrap.Parent = promptRow
	local flex = Instance.new("UIFlexItem")
	flex.FlexMode = Enum.UIFlexMode.Fill
	flex.Parent = inputWrap

	local ghostLbl = Instance.new("TextLabel")
	ghostLbl.Name = "GhostHint"
	ghostLbl.Size = UDim2.new(1, 0, 1, 0)
	ghostLbl.BackgroundTransparency = 1
	ghostLbl.Font = Enum.Font.Code
	ghostLbl.TextSize = 13
	ghostLbl.TextXAlignment = Enum.TextXAlignment.Left
	ghostLbl.TextColor3 = Color3.fromRGB(95, 95, 95)
	ghostLbl.Text = ""
	ghostLbl.ZIndex = 1
	ghostLbl.Parent = inputWrap

	local input = Instance.new("TextBox")
	input.Name = "Input"
	input.Size = UDim2.new(1, 0, 1, 0)
	input.BackgroundTransparency = 1
	input.BorderSizePixel = 0
	input.TextColor3 = Color3.fromRGB(240, 240, 240)
	input.PlaceholderText = ""
	input.Font = Enum.Font.Code
	input.TextSize = 13
	input.TextXAlignment = Enum.TextXAlignment.Left
	input.ClearTextOnFocus = false
	input.Text = ""
	input.ZIndex = 2
	input.Parent = inputWrap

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

	local mode: string? = nil
	local startMouse = Vector2.zero
	local startPosPx = Vector2.zero
	local startSizePx = Vector2.zero

	local function beginOp(op: string, io: InputObject)
		if io.UserInputType ~= Enum.UserInputType.MouseButton1 or mode ~= nil then
			return
		end
		local inset = GuiService:GetGuiInset()
		mode = op
		startMouse = UserInputService:GetMouseLocation()
		startPosPx = frame.AbsolutePosition + inset
		startSizePx = frame.AbsoluteSize
	end

	local function makeHandle(name: string, size: UDim2, pos: UDim2, op: string)
		local h = Instance.new("Frame")
		h.Name = name
		h.Size = size
		h.Position = pos
		h.BackgroundTransparency = 1
		h.Active = true
		h.ZIndex = 20
		h.Parent = frame
		self._trove:Connect(h.InputBegan, function(io)
			beginOp(op, io)
		end)
	end

	makeHandle("ResizeCorner", UDim2.new(0, 16, 0, 16), UDim2.new(1, -12, 1, -12), "corner")
	makeHandle("ResizeRight", UDim2.new(0, 8, 1, -16), UDim2.new(1, -4, 0, 0), "right")
	makeHandle("ResizeLeft", UDim2.new(0, 8, 1, -16), UDim2.new(0, -4, 0, 0), "left")
	makeHandle("ResizeBottom", UDim2.new(1, -24, 0, 8), UDim2.new(0, 8, 1, -4), "bottom")
	makeHandle("ResizeTop", UDim2.new(1, -16, 0, 8), UDim2.new(0, 8, 0, -4), "top")
	self._trove:Connect(frame.InputBegan, function(io)
		beginOp("drag", io)
	end)

	self._trove:Connect(UserInputService.InputChanged, function(io: InputObject)
		if not mode or io.UserInputType ~= Enum.UserInputType.MouseMovement then
			return
		end
		local d = UserInputService:GetMouseLocation() - startMouse
		if mode == "drag" then
			frame.Position = UDim2.fromOffset(startPosPx.X + d.X, startPosPx.Y + d.Y)
		elseif mode == "right" then
			frame.Position = UDim2.fromOffset(startPosPx.X, startPosPx.Y)
			frame.Size = UDim2.fromOffset(math.max(MIN_W, startSizePx.X + d.X), startSizePx.Y)
		elseif mode == "left" then
			local nw = math.max(MIN_W, startSizePx.X - d.X)
			frame.Position = UDim2.fromOffset(startPosPx.X + (startSizePx.X - nw), startPosPx.Y)
			frame.Size = UDim2.fromOffset(nw, startSizePx.Y)
		elseif mode == "bottom" then
			frame.Position = UDim2.fromOffset(startPosPx.X, startPosPx.Y)
			frame.Size = UDim2.fromOffset(startSizePx.X, math.max(MIN_H, startSizePx.Y + d.Y))
		elseif mode == "top" then
			local nh = math.max(MIN_H, startSizePx.Y - d.Y)
			frame.Position = UDim2.fromOffset(startPosPx.X, startPosPx.Y + (startSizePx.Y - nh))
			frame.Size = UDim2.fromOffset(startSizePx.X, nh)
		elseif mode == "corner" then
			frame.Position = UDim2.fromOffset(startPosPx.X, startPosPx.Y)
			frame.Size = UDim2.fromOffset(math.max(MIN_W, startSizePx.X + d.X), math.max(MIN_H, startSizePx.Y + d.Y))
		end
	end)
	self._trove:Connect(UserInputService.InputEnded, function(io: InputObject)
		if io.UserInputType == Enum.UserInputType.MouseButton1 then
			mode = nil
		end
	end)

	self._frame, self._modalBtn, self._output, self._input, self._ghostLbl, self._suggestFrame = frame, modalBtn, out, input, ghostLbl, suggest

	self._trove:Connect(input:GetPropertyChangedSignal("Text"), function()
		if string.find(input.Text, "[`\t]") then
			input.Text = string.gsub(input.Text, "[`\t]", "")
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

	local smoothDt = 1 / 60
	self._trove:Connect(RunService.RenderStepped, function(dt: number)
		smoothDt += (dt - smoothDt) * 0.1
		self._fps = math.round(1 / math.max(smoothDt, 1e-4))
	end)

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
			self._input.Text = self._topSuggestion
			self._input.CursorPosition = #self._input.Text + 1
			self:_updateSuggestions(self._input.Text)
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
