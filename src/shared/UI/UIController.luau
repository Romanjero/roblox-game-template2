--!strict
--!optimize 2

--[[
	UIController (Leak-Free Rewrite of Dumpster's UIController)
	- Weak-keyed maps for GuiObjects (zero leaks on destroy)
	- Cancels overlapping Tweens cleanly
	- Tag-driven (Tags.UIButton, Tags.UIMenu, Tags.UIOpenButton, Tags.UICloseButton, Tags.UIStrokeScale)
	- Built-in Toast Notification handler over Blink
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Blink = require(ReplicatedStorage.Packages.Blink)
local Observers = require(ReplicatedStorage.Packages.Observers)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Tags = require(ReplicatedStorage.Utils.Tags)
local SoundService = require(ReplicatedStorage.Utils.SoundService)

local TWEEN_OPEN = TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local TWEEN_CLOSE = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local TWEEN_BTN = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TWEEN_ENV = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local TOAST_COLORS: { [string]: Color3 } = {
	white = Color3.fromRGB(245, 245, 250),
	green = Color3.fromRGB(85, 235, 130),
	red = Color3.fromRGB(255, 95, 95),
	yellow = Color3.fromRGB(255, 215, 80),
	blue = Color3.fromRGB(95, 175, 255),
}

local UIController = {
	Priority = 50,
	_trove = Trove.new(),
}

local activeMenus: { [GuiObject]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local activeTweens: { [Instance]: Tween } = setmetatable({}, { __mode = "k" }) :: any
local baseScales: { [GuiObject]: number } = setmetatable({}, { __mode = "k" }) :: any
local blurEffect: BlurEffect? = nil
local baseFOV: number? = nil

local function playTween(inst: Instance, info: TweenInfo, props: { [string]: any }): Tween
	local prev = activeTweens[inst]
	if prev then
		prev:Cancel()
	end
	local tw = TweenService:Create(inst, info, props)
	activeTweens[inst] = tw
	tw.Completed:Once(function()
		if activeTweens[inst] == tw then
			activeTweens[inst] = nil
		end
	end)
	tw:Play()
	return tw
end

local function ensureUIScale(guiObj: GuiObject): UIScale
	local scale = guiObj:FindFirstChildOfClass("UIScale")
	if not scale then
		scale = Instance.new("UIScale")
		scale.Name = "_TemplateScale"
		scale.Parent = guiObj
	end
	if baseScales[guiObj] == nil then
		baseScales[guiObj] = if scale.Scale > 0.01 then scale.Scale else 1
	end
	return scale
end

local function setEnvBlur(enabled: boolean)
	local cam = workspace.CurrentCamera
	if not blurEffect or not blurEffect.Parent then
		local existing = Lighting:FindFirstChild("TemplateMenuBlur")
		if existing and existing:IsA("BlurEffect") then
			blurEffect = existing
		else
			local b = Instance.new("BlurEffect")
			b.Name = "TemplateMenuBlur"
			b.Size = 0
			b.Parent = Lighting
			blurEffect = b
		end
	end
	if blurEffect then
		playTween(blurEffect, TWEEN_ENV, { Size = if enabled then 16 else 0 })
	end
	if cam then
		if enabled then
			if not baseFOV then
				baseFOV = cam.FieldOfView
			end
			playTween(cam, TWEEN_ENV, { FieldOfView = (baseFOV or 70) - 8 })
		elseif baseFOV then
			playTween(cam, TWEEN_ENV, { FieldOfView = baseFOV })
			baseFOV = nil
		end
	end
end

function UIController:CloseMenu(frame: GuiObject)
	if not activeMenus[frame] then
		return
	end
	activeMenus[frame] = nil
	local scale = ensureUIScale(frame)
	local tw = playTween(scale, TWEEN_CLOSE, { Scale = 0.01 })
	tw.Completed:Once(function()
		if not activeMenus[frame] and frame.Parent then
			frame.Visible = false
			scale.Scale = baseScales[frame] or 1
		end
	end)
	if not next(activeMenus) then
		setEnvBlur(false)
	end
end

function UIController:OpenMenu(frame: GuiObject)
	if activeMenus[frame] then
		return
	end
	for other in activeMenus do
		self:CloseMenu(other)
	end
	activeMenus[frame] = true
	local scale = ensureUIScale(frame)
	local targetScale = baseScales[frame] or 1
	scale.Scale = targetScale * 0.75
	frame.Visible = true
	playTween(scale, TWEEN_OPEN, { Scale = targetScale })
	if frame:GetAttribute("HasBlur") ~= false then
		setEnvBlur(true)
	end
end

function UIController:ToggleMenu(frame: GuiObject)
	if activeMenus[frame] then
		self:CloseMenu(frame)
	else
		self:OpenMenu(frame)
	end
end

function UIController:ShowNotification(text: string, colorName: string?, duration: number?)
	local playerGui = Players.LocalPlayer:FindFirstChild("PlayerGui")
	local mainGui = playerGui and playerGui:FindFirstChild("MainGUI")
	local container = mainGui and mainGui:FindFirstChild("Notifications")
	if not container then
		return
	end

	local toast = Instance.new("TextLabel")
	toast.Name = "Toast"
	toast.Size = UDim2.new(1, 0, 0, 36)
	toast.BackgroundColor3 = Color3.fromRGB(20, 22, 30)
	toast.BackgroundTransparency = 0.15
	toast.Font = Enum.Font.GothamBold
	toast.TextSize = 16
	toast.TextColor3 = TOAST_COLORS[colorName or "white"] or TOAST_COLORS.white
	toast.Text = text
	toast.Parent = container

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = toast

	local stroke = Instance.new("UIStroke")
	stroke.Color = toast.TextColor3
	stroke.Thickness = 1.5
	stroke.Transparency = 0.35
	stroke.Parent = toast

	local scale = Instance.new("UIScale")
	scale.Scale = 0.7
	scale.Parent = toast
	playTween(scale, TWEEN_OPEN, { Scale = 1 })

	task.delay(duration or 3, function()
		if not toast.Parent then
			return
		end
		local tw = playTween(toast, TWEEN_CLOSE, { BackgroundTransparency = 1, TextTransparency = 1 })
		tw.Completed:Once(function()
			if toast.Parent then
				toast:Destroy()
			end
		end)
	end)
end

function UIController:Init()
	-- Tag-driven interactive buttons
	self._trove:Add(Observers.observeTag(Tags.UIButton, function(inst: Instance)
		if not inst:IsA("GuiButton") then
			return nil
		end
		local t = Trove.new()
		local scale = ensureUIScale(inst)
		local base = baseScales[inst] or 1

		t:Connect(inst.MouseEnter, function()
			playTween(scale, TWEEN_BTN, { Scale = base * 1.06 })
			SoundService.Play("UIHover", nil, 0.05)
		end)
		t:Connect(inst.MouseLeave, function()
			playTween(scale, TWEEN_BTN, { Scale = base })
		end)
		t:Connect(inst.MouseButton1Down, function()
			playTween(scale, TWEEN_BTN, { Scale = base * 0.94 })
		end)
		t:Connect(inst.MouseButton1Up, function()
			playTween(scale, TWEEN_BTN, { Scale = base * 1.06 })
		end)
		t:Connect(inst.Activated, function()
			SoundService.Play("UIClick", nil, 0.04)
		end)

		return function()
			t:Destroy()
		end
	end))

	-- Open / Close menu buttons
	self._trove:Add(Observers.observeTag(Tags.UIOpenButton, function(inst: Instance)
		if not inst:IsA("GuiButton") then
			return nil
		end
		local targetName = inst:GetAttribute("TargetMenu")
		if typeof(targetName) ~= "string" then
			return nil
		end
		local conn = inst.Activated:Connect(function()
			local pg = Players.LocalPlayer:FindFirstChild("PlayerGui")
			local main = pg and pg:FindFirstChild("MainGUI")
			local tabs = main and main:FindFirstChild("Tabs")
			local menu = tabs and tabs:FindFirstChild(targetName)
			if menu and menu:IsA("GuiObject") then
				self:ToggleMenu(menu)
			end
		end)
		return function()
			conn:Disconnect()
		end
	end))

	self._trove:Add(Observers.observeTag(Tags.UICloseButton, function(inst: Instance)
		if not inst:IsA("GuiButton") then
			return nil
		end
		local conn = inst.Activated:Connect(function()
			local ancestor = inst:FindFirstAncestorOfClass("Frame")
			while ancestor and not activeMenus[ancestor] do
				ancestor = ancestor:FindFirstAncestorOfClass("Frame")
			end
			if ancestor then
				self:CloseMenu(ancestor)
			end
		end)
		return function()
			conn:Disconnect()
		end
	end))

	-- Blink notifications
	self._trove:Add(Blink.Client.OnNotify(function(text: string, color: string, duration: number)
		self:ShowNotification(text, color, duration)
	end))
end

function UIController:Destroy()
	self._trove:Clean()
end

return UIController
