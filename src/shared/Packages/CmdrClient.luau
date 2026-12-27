--!strict
--!optimize 2

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")
local TextService = game:GetService("TextService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Blink = require(script.Parent.Blink)
local Quanta = require(script.Parent.Quanta)
local Trove = require(script.Parent.Trove)
local Format = require(ReplicatedStorage.Utils.Format)
local Version = require(ReplicatedStorage.Utils.Version)

type ArgSpec = {
	name: string,
	kind: string,
	desc: string,
	choices: { string }?,
}

type CommandDef = {
	name: string,
	desc: string,
	args: { ArgSpec },
}

local COMMAND_DEFS: { CommandDef } = {
	{ name = "help", desc = "List all available commands or inspect one.", args = { { name = "Command", kind = "command", desc = "Optional command name to inspect." } } },
	{ name = "fastfetch", desc = "Display Roblox Studio ASCII logo and live stats.", args = {} },
	{ name = "clear", desc = "Clear console output.", args = {} },
	{ name = "cls", desc = "Clear console output.", args = {} },
	{ name = "resetui", desc = "Reset console size and center position.", args = {} },
	{ name = "center", desc = "Reset console size and center position.", args = {} },
	{ name = "version", desc = "Show TemplateCore version and Quanta status.", args = {} },
	{ name = "admin", desc = "Grant, revoke, or list server admins.", args = {
		{ name = "Action", kind = "enum", desc = "Admin operation to perform.", choices = { "add", "remove", "list" } },
		{ name = "Username", kind = "player", desc = "Target Roblox username." },
	} },
	{ name = "stat", desc = "Get, set, or add a player's profile stat.", args = {
		{ name = "Operation", kind = "enum", desc = "Operation on the stat.", choices = { "get", "set", "add" } },
		{ name = "Player", kind = "player", desc = "Target player." },
		{ name = "Key", kind = "string", desc = "Profile data key.", choices = { "Cash", "Gems", "RobuxSpent" } },
		{ name = "Value", kind = "number", desc = "New value or delta." },
	} },
	{ name = "notify", desc = "Send a toast notification to players.", args = {
		{ name = "Target", kind = "player_or_all", desc = "Recipient player or 'all'." },
		{ name = "Message", kind = "string", desc = "Notification text in quotes." },
		{ name = "Color", kind = "enum", desc = "Toast accent color.", choices = { "white", "yellow", "green", "red", "blue" } },
	} },
	{ name = "speed", desc = "Set a player's Humanoid WalkSpeed.", args = {
		{ name = "Player", kind = "player", desc = "Target player." },
		{ name = "Speed", kind = "number", desc = "WalkSpeed value (default 16).", choices = { "16", "24", "32", "50", "100" } },
	} },
	{ name = "tp", desc = "Teleport PlayerA to PlayerB.", args = {
		{ name = "PlayerA", kind = "player", desc = "Player to teleport." },
		{ name = "PlayerB", kind = "player", desc = "Destination player." },
	} },
	{ name = "heal", desc = "Restore a player's Health to MaxHealth.", args = {
		{ name = "Player", kind = "player", desc = "Target player (defaults to me)." },
	} },
	{ name = "god", desc = "Toggle godmode (infinite health).", args = {
		{ name = "Player", kind = "player", desc = "Target player (defaults to me)." },
	} },
	{ name = "quanta", desc = "Toggle or inspect Quanta replication.", args = {
		{ name = "Mode", kind = "enum", desc = "Quanta action.", choices = { "status", "on", "off" } },
	} },
	{ name = "kick", desc = "Kick a player from the server.", args = {
		{ name = "Player", kind = "player", desc = "Player to kick." },
		{ name = "Reason", kind = "string", desc = "Kick reason." },
	} },
	{ name = "resetdata", desc = "Reset a player's profile to defaults.", args = {
		{ name = "Player", kind = "player", desc = "Target player." },
	} },
}

local COMMAND_BY_NAME: { [string]: CommandDef } = {}
for _, def in COMMAND_DEFS do
	COMMAND_BY_NAME[def.name] = def
end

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
	_promptLbl = nil :: TextLabel?,
	_suggestCard = nil :: Frame?,
	_suggestTitle = nil :: TextLabel?,
	_suggestDesc = nil :: TextLabel?,
	_suggestList = nil :: ScrollingFrame?,
	_topCompletion = nil :: string?,
	_candidates = {} :: { string },
	_candidateBtns = {} :: { TextButton },
	_selectedIdx = 1,
	_isCommandMode = false,
	_currentWord = "",
	_rawText = "",
	_replacePrefix = "",
	_promptPrefix = "player> ",
	_fps = 60,
}

local function getCandidatesForArg(arg: ArgSpec): { string }
	local out: { string } = {}
	if arg.kind == "player" or arg.kind == "player_or_all" then
		if arg.kind == "player_or_all" then
			table.insert(out, "all")
		end
		table.insert(out, "me")
		for _, p in Players:GetPlayers() do
			table.insert(out, p.Name)
		end
	elseif arg.kind == "command" then
		for _, def in COMMAND_DEFS do
			table.insert(out, def.name)
		end
	elseif arg.choices then
		for _, c in arg.choices do
			table.insert(out, c)
		end
	end
	return out
end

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
	local quantaRunning = ReplicatedStorage:GetAttribute("_QuantaRunning") == true
	local quantaState = if quantaRunning
		then string.format("v%s ON (%d entities)", Quanta.Version, #Quanta.GetEntities())
		else string.format("v%s OFF", Quanta.Version)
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
		string.format('<font color="#4DA6FF"><b>Net / Rep</b></font>: Blink + Quanta %s', quantaState),
		string.format('<font color="#4DA6FF"><b>Uptime</b></font>: %s', Format.Time(Workspace.DistributedGameTime)),
		'<font color="#FFFFFF">███</font><font color="#4DA6FF">███</font><font color="#55EB82">███</font><font color="#E5C542">███</font><font color="#FF5F5F">███</font><font color="#B478FF">███</font>',
	}

	for i = 1, #ROBLOX_LOGO do
		self:_appendLine(string.format('<font color="#FFFFFF">%s</font>  %s', ROBLOX_LOGO[i], info[i] or ""), Color3.fromRGB(220, 220, 220), true)
	end
end

function CmdrClient:_selectCandidate(idx: number)
	local count = #self._candidates
	if count == 0 then
		return
	end
	if idx < 1 then
		idx = count
	elseif idx > count then
		idx = 1
	end
	self._selectedIdx = idx
	local chosen = self._candidates[idx]
	self._topCompletion = chosen

	for i, btn in self._candidateBtns do
		btn.BackgroundColor3 = if i == idx then Color3.fromRGB(58, 58, 58) else Color3.fromRGB(36, 36, 36)
		btn.BackgroundTransparency = if i == idx then 0.1 else 0.35
	end

	if self._isCommandMode and self._suggestTitle and self._suggestDesc then
		local def = COMMAND_BY_NAME[chosen]
		if def then
			self._suggestTitle.Text = string.format('<b>%s</b>  <font color="#9E9E9E" size="11">command</font>', def.name)
			self._suggestDesc.Text = def.desc
		end
	end

	if self._ghostLbl then
		if #self._currentWord < #chosen and string.sub(string.lower(chosen), 1, #self._currentWord) == string.lower(self._currentWord) then
			self._ghostLbl.Text = self._rawText .. string.sub(chosen, #self._currentWord + 1)
		else
			self._ghostLbl.Text = ""
		end
	end

	local listFrame = self._suggestList
	if listFrame then
		local itemTop = (idx - 1) * 22
		local itemBot = itemTop + 22
		local viewTop = listFrame.CanvasPosition.Y
		local viewBot = viewTop + listFrame.AbsoluteSize.Y
		if itemTop < viewTop then
			listFrame.CanvasPosition = Vector2.new(0, itemTop)
		elseif itemBot > viewBot then
			listFrame.CanvasPosition = Vector2.new(0, itemBot - listFrame.AbsoluteSize.Y)
		end
	end
end

function CmdrClient:_updateSuggestions(rawText: string)
	local card = self._suggestCard
	local listFrame = self._suggestList
	local titleLbl = self._suggestTitle
	local descLbl = self._suggestDesc
	local ghost = self._ghostLbl
	if not card or not listFrame or not titleLbl or not descLbl then
		return
	end

	for _, c in listFrame:GetChildren() do
		if c:IsA("TextButton") then
			c:Destroy()
		end
	end
	self._topCompletion = nil
	self._candidates = {}
	self._candidateBtns = {}
	self._selectedIdx = 1
	self._isCommandMode = false
	self._currentWord = ""
	self._rawText = rawText
	self._replacePrefix = ""
	if ghost then
		ghost.Text = ""
	end

	local leadingTrimmed = string.gsub(rawText, "^%s+", "")
	if #leadingTrimmed == 0 then
		card.Visible = false
		return
	end

	-- Split tokens preserving whether user ended with a trailing space
	local endsWithSpace = string.sub(rawText, -1) == " "
	local tokens: { string } = {}
	for tok in string.gmatch(leadingTrimmed, "%S+") do
		table.insert(tokens, tok)
	end

	local headerTitle = ""
	local headerType = ""
	local headerDesc = ""
	local candidates: { string } = {}
	local currentWord = ""
	local prefixBeforeWord = ""

	if #tokens == 1 and not endsWithSpace then
		-- Completing command name
		currentWord = tokens[1]
		local lowerWord = string.lower(currentWord)
		local leadSpaces = string.match(rawText, "^(%s*)") or ""
		prefixBeforeWord = leadSpaces
		headerTitle = "Command"
		headerType = "cmd"
		headerDesc = "Select a command (Tab to complete)."

		for _, def in COMMAND_DEFS do
			if string.sub(def.name, 1, #lowerWord) == lowerWord then
				table.insert(candidates, def.name)
			end
		end
		if #candidates > 0 then
			local firstDef = COMMAND_BY_NAME[candidates[1]]
			if firstDef then
				headerTitle = firstDef.name
				headerType = "command"
				headerDesc = firstDef.desc
			end
		end
	else
		-- Completing an argument of a known command
		local cmdDef = COMMAND_BY_NAME[string.lower(tokens[1])]
		if not cmdDef then
			card.Visible = false
			return
		end
		local argIndex = if endsWithSpace then #tokens else (#tokens - 1)
		local argSpec = cmdDef.args[argIndex]
		if not argSpec then
			card.Visible = false
			return
		end
		currentWord = if endsWithSpace then "" else tokens[#tokens]
		prefixBeforeWord = if endsWithSpace then rawText else string.sub(rawText, 1, #rawText - #currentWord)
		headerTitle = argSpec.name
		headerType = argSpec.kind
		headerDesc = argSpec.desc

		local lowerWord = string.lower(currentWord)
		for _, cand in getCandidatesForArg(argSpec) do
			if #lowerWord == 0 or string.sub(string.lower(cand), 1, #lowerWord) == lowerWord then
				table.insert(candidates, cand)
			end
		end
	end

	if #candidates == 0 and #headerTitle == 0 then
		card.Visible = false
		return
	end

	-- Position card directly beneath the current word (like official Cmdr)
	local promptW = if self._promptLbl then self._promptLbl.AbsoluteSize.X else 0
	local prefixW = TextService:GetTextSize(prefixBeforeWord, 13, Enum.Font.Code, Vector2.new(2000, 30)).X
	local maxX = if self._frame then math.max(0, self._frame.AbsoluteSize.X - 240) else 300
	card.Position = UDim2.new(0, math.clamp(8 + promptW + prefixW, 0, maxX), 1, 2)

	titleLbl.Text = string.format('<b>%s</b>  <font color="#9E9E9E" size="11">%s</font>', headerTitle, headerType)
	descLbl.Text = headerDesc

	self._replacePrefix = prefixBeforeWord
	self._candidates = candidates
	self._isCommandMode = (#tokens == 1 and not endsWithSpace)
	self._currentWord = currentWord

	for idx, cand in candidates do
		local btn = Instance.new("TextButton")
		btn.Size = UDim2.new(1, 0, 0, 22)
		btn.BackgroundColor3 = if idx == 1 then Color3.fromRGB(58, 58, 58) else Color3.fromRGB(36, 36, 36)
		btn.BackgroundTransparency = if idx == 1 then 0.1 else 0.35
		btn.BorderSizePixel = 0
		btn.Font = Enum.Font.Code
		btn.TextSize = 13
		btn.TextXAlignment = Enum.TextXAlignment.Left
		btn.TextColor3 = Color3.fromRGB(235, 235, 235)
		btn.Text = "  " .. cand
		btn.ZIndex = 2
		btn.Parent = listFrame
		table.insert(self._candidateBtns, btn)
		btn.Activated:Connect(function()
			if self._input then
				self._input.Text = self._replacePrefix .. cand
				self._input.CursorPosition = #self._input.Text + 1
				self._input:CaptureFocus()
				self:_updateSuggestions(self._input.Text)
			end
		end)
	end

	if #candidates > 0 then
		self:_selectCandidate(1)
	end

	local listH = math.min(#candidates, 8) * 22
	listFrame.Size = UDim2.new(1, 0, 0, listH)
	card.Size = UDim2.new(0, 236, 0, 50 + listH)
	card.Visible = true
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
	if self._suggestCard then
		self._suggestCard.Visible = false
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
			box.Text = string.gsub(box.Text, "[`\t]", "")
			box:CaptureFocus()
		end)
	else
		box:ReleaseFocus()
		if self._suggestCard then
			self._suggestCard.Visible = false
		end
		if self._ghostLbl then
			self._ghostLbl.Text = ""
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

	-- Official Cmdr-style floating autocomplete card
	local suggestCard = Instance.new("Frame")
	suggestCard.Name = "AutocompleteCard"
	suggestCard.Size = UDim2.new(0, 236, 0, 50)
	suggestCard.Position = UDim2.new(0, 8, 1, 2)
	suggestCard.BackgroundColor3 = Color3.fromRGB(36, 36, 36)
	suggestCard.BackgroundTransparency = 0.14
	suggestCard.BorderSizePixel = 0
	suggestCard.Visible = false
	suggestCard.ZIndex = 15
	suggestCard.Parent = frame

	local headerBox = Instance.new("Frame")
	headerBox.Name = "Header"
	headerBox.Size = UDim2.new(1, 0, 0, 50)
	headerBox.BackgroundColor3 = Color3.fromRGB(24, 24, 24)
	headerBox.BackgroundTransparency = 0.12
	headerBox.BorderSizePixel = 0
	headerBox.Parent = suggestCard

	local suggestTitle = Instance.new("TextLabel")
	suggestTitle.Size = UDim2.new(1, -16, 0, 20)
	suggestTitle.Position = UDim2.new(0, 8, 0, 6)
	suggestTitle.BackgroundTransparency = 1
	suggestTitle.Font = Enum.Font.Gotham
	suggestTitle.TextSize = 14
	suggestTitle.RichText = true
	suggestTitle.TextXAlignment = Enum.TextXAlignment.Left
	suggestTitle.TextColor3 = Color3.fromRGB(245, 245, 245)
	suggestTitle.Text = ""
	suggestTitle.Parent = headerBox

	local suggestDesc = Instance.new("TextLabel")
	suggestDesc.Size = UDim2.new(1, -16, 0, 20)
	suggestDesc.Position = UDim2.new(0, 8, 0, 26)
	suggestDesc.BackgroundTransparency = 1
	suggestDesc.Font = Enum.Font.Gotham
	suggestDesc.TextSize = 11
	suggestDesc.TextTruncate = Enum.TextTruncate.AtEnd
	suggestDesc.TextXAlignment = Enum.TextXAlignment.Left
	suggestDesc.TextColor3 = Color3.fromRGB(175, 175, 175)
	suggestDesc.Text = ""
	suggestDesc.Parent = headerBox

	local suggestList = Instance.new("ScrollingFrame")
	suggestList.Name = "Candidates"
	suggestList.Size = UDim2.new(1, 0, 0, 0)
	suggestList.Position = UDim2.new(0, 0, 0, 50)
	suggestList.BackgroundTransparency = 1
	suggestList.BorderSizePixel = 0
	suggestList.ScrollBarThickness = 4
	suggestList.ScrollBarImageColor3 = Color3.fromRGB(210, 210, 210)
	suggestList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	suggestList.CanvasSize = UDim2.new(0, 0, 0, 0)
	suggestList.Parent = suggestCard
	local sl = Instance.new("UIListLayout")
	sl.Parent = suggestList

	-- Drag & resize handles
	local mode: string? = nil
	local startMouse, startPosPx, startSizePx = Vector2.zero, Vector2.zero, Vector2.zero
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
		self._trove:Connect(h.InputBegan, function(io) beginOp(op, io) end)
	end
	makeHandle("ResizeCorner", UDim2.new(0, 16, 0, 16), UDim2.new(1, -12, 1, -12), "corner")
	makeHandle("ResizeRight", UDim2.new(0, 8, 1, -16), UDim2.new(1, -4, 0, 0), "right")
	makeHandle("ResizeLeft", UDim2.new(0, 8, 1, -16), UDim2.new(0, -4, 0, 0), "left")
	makeHandle("ResizeBottom", UDim2.new(1, -24, 0, 8), UDim2.new(0, 8, 1, -4), "bottom")
	makeHandle("ResizeTop", UDim2.new(1, -16, 0, 8), UDim2.new(0, 8, 0, -4), "top")
	self._trove:Connect(frame.InputBegan, function(io) beginOp("drag", io) end)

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

	self._frame = frame
	self._modalBtn = modalBtn
	self._output = out
	self._input = input
	self._ghostLbl = ghostLbl
	self._promptLbl = promptLbl
	self._suggestCard = suggestCard
	self._suggestTitle = suggestTitle
	self._suggestDesc = suggestDesc
	self._suggestList = suggestList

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
		elseif io.KeyCode == Enum.KeyCode.Tab and self._topCompletion then
			self._input.Text = self._replacePrefix .. self._topCompletion
			self._input.CursorPosition = #self._input.Text + 1
			self:_updateSuggestions(self._input.Text)
		elseif io.KeyCode == Enum.KeyCode.Up then
			if self._suggestCard and self._suggestCard.Visible and #self._candidates > 0 then
				self:_selectCandidate(self._selectedIdx - 1)
			elseif #self._history > 0 then
				self._historyIndex = math.max(1, self._historyIndex - 1)
				self._input.Text = self._history[self._historyIndex] or ""
				self._input.CursorPosition = #self._input.Text + 1
			end
		elseif io.KeyCode == Enum.KeyCode.Down then
			if self._suggestCard and self._suggestCard.Visible and #self._candidates > 0 then
				self:_selectCandidate(self._selectedIdx + 1)
			elseif #self._history > 0 then
				self._historyIndex = math.min(#self._history + 1, self._historyIndex + 1)
				self._input.Text = self._history[self._historyIndex] or ""
				self._input.CursorPosition = #self._input.Text + 1
			end
		end
	end)
end

function CmdrClient:Destroy()
	self._trove:Clean()
end

return CmdrClient
