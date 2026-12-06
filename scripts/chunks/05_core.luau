local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local StarterPlayer = game:GetService("StarterPlayer")
local function ensureFolder(p: Instance, n: string): Folder
	local e = p:FindFirstChild(n)
	if e and e:IsA("Folder") then return e end
	local f = Instance.new("Folder"); f.Name = n; f.Parent = p; return f
end
local function writeScript(p: Instance, cls: string, n: string, src: string)
	local e = p:FindFirstChild(n)
	if e and e.ClassName == cls then (e :: any).Source = src; return e end
	if e then e:Destroy() end
	local s = Instance.new(cls); s.Name = n; (s :: any).Source = src; s.Parent = p; return s
end
local function appendScript(p: Instance, cls: string, n: string, part: string, reset: boolean)
	local e = p:FindFirstChild(n)
	if not e or e.ClassName ~= cls then
		if e then e:Destroy() end
		e = Instance.new(cls); e.Name = n; (e :: any).Source = ""; e.Parent = p
	end
	if reset then (e :: any).Source = part else (e :: any).Source ..= part end
end
local coreShared = ensureFolder(ReplicatedStorage, "TemplateCore_Shared")
local sharedPkgs = ensureFolder(coreShared, "Packages")
local sharedUtils = ensureFolder(coreShared, "Utils")
local sharedUI = ensureFolder(coreShared, "UI")
local coreServer = ensureFolder(ServerScriptService, "TemplateCore_Server")
local serverPkgs = ensureFolder(coreServer, "Packages")
local serverServices = ensureFolder(coreServer, "CoreServices")
local sps = StarterPlayer:WaitForChild("StarterPlayerScripts")writeScript(sharedUtils, "ModuleScript", "Cooldown", [[--!strict
--!optimize 2

-- Weak-keyed Cooldown manager (zero leaks when Players/Instances leave)
local Cooldown = {}
Cooldown.__index = Cooldown

export type Cooldown = {
	Check: (self: Cooldown, key: any, duration: number) -> boolean,
	Remaining: (self: Cooldown, key: any) -> number,
	Reset: (self: Cooldown, key: any) -> (),
	Clear: (self: Cooldown) -> (),
}

function Cooldown.new(): Cooldown
	local self = setmetatable({
		_expires = setmetatable({}, { __mode = "k" }) :: { [any]: number },
	}, Cooldown)
	return self :: any
end

function Cooldown:Check(key: any, duration: number): boolean
	local now = os.clock()
	local exp = self._expires[key]
	if exp and now < exp then
		return false
	end
	self._expires[key] = now + duration
	return true
end

function Cooldown:Remaining(key: any): number
	local exp = self._expires[key]
	if not exp then
		return 0
	end
	return math.max(0, exp - os.clock())
end

function Cooldown:Reset(key: any)
	self._expires[key] = nil
end

function Cooldown:Clear()
	table.clear(self._expires)
end

return Cooldown
]])
writeScript(sharedUtils, "ModuleScript", "Format", [[--!strict
--!native
--!optimize 2

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

local Format = {}

function Format.Abbreviate(n: number, decimals: number?): string
	local abs = math.abs(n)
	if abs < 1000 then
		return tostring(math.floor(n + 0.5))
	end
	local tier = math.min(math.floor(math.log10(abs) / 3), #SUFFIXES - 1)
	local scaled = n / (10 ^ (tier * 3))
	local d = decimals or 1
	local fmt = "%." .. tostring(d) .. "f%s"
	local str = string.format(fmt, scaled, SUFFIXES[tier + 1])
	return (string.gsub(str, "%.0+([A-Za-z]+)$", "%1"))
end

function Format.Commas(n: number): string
	local s = tostring(math.floor(n))
	local k = 1
	while k > 0 do
		s, k = string.gsub(s, "^(-?%d+)(%d%d%d)", "%1,%2")
	end
	return s
end

function Format.Time(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	local h = math.floor(s / 3600)
	local m = math.floor((s % 3600) / 60)
	local sec = s % 60
	if h > 0 then
		return string.format("%02d:%02d:%02d", h, m, sec)
	end
	return string.format("%02d:%02d", m, sec)
end

return Format
]])
writeScript(sharedUtils, "ModuleScript", "HighlightPool", [[--!strict
--!optimize 2

-- Pooled Highlight manager (respects Roblox's 31-Highlight engine limit)
local MAX_HIGHLIGHTS = 24
local freePool: { Highlight } = {}
local activeMap: { [Instance]: Highlight } = setmetatable({}, { __mode = "k" }) :: any

local HighlightPool = {}

function HighlightPool.Attach(adornee: Instance, fillColor: Color3?, outlineColor: Color3?, fillTransparency: number?): Highlight?
	if activeMap[adornee] then
		return activeMap[adornee]
	end
	local h = table.remove(freePool)
	if not h then
		local activeCount = 0
		for _ in activeMap do
			activeCount += 1
		end
		if activeCount >= MAX_HIGHLIGHTS then
			return nil
		end
		h = Instance.new("Highlight")
	end
	h.FillColor = fillColor or Color3.fromRGB(255, 255, 255)
	h.OutlineColor = outlineColor or Color3.fromRGB(255, 255, 255)
	h.FillTransparency = fillTransparency or 0.75
	h.OutlineTransparency = 0
	h.Adornee = adornee
	h.Enabled = true
	h.Parent = adornee
	activeMap[adornee] = h
	return h
end

function HighlightPool.Detach(adornee: Instance)
	local h = activeMap[adornee]
	if not h then
		return
	end
	activeMap[adornee] = nil
	h.Enabled = false
	h.Adornee = nil
	h.Parent = nil
	table.insert(freePool, h)
end

return HighlightPool
]])
writeScript(sharedUtils, "ModuleScript", "RollbackHitbox", [=[--!strict
--!native
--!optimize 2

--[[
	RollbackHitbox вЂ” Zero-Part Lag-Compensated Hit Validation
	- Pure math OBB / Sphere / Raycast against Chrono rewound character CFrames
	- Never creates physical Parts (zero physics/GC overhead)
]]

local Players = game:GetService("Players")
local Chrono = require(script.Parent.Parent.Packages.Chrono)

export type HitResult = {
	Player: Player,
	Character: Model,
	Position: Vector3,
	Distance: number,
}

local DEFAULT_HALF_SIZE = Vector3.new(2, 2.75, 1.5)
local MAX_PING_COMPENSATION = 0.35

local RollbackHitbox = {}

local function getRewindTime(attacker: Player): number
	local ping = math.clamp(attacker:GetNetworkPing(), 0, MAX_PING_COMPENSATION)
	return workspace:GetServerTimeNow() - ping
end

local function getTargetCFrame(target: Player, rewindTime: number): CFrame?
	local rewound = Chrono:GetRewoundCFrame(target, rewindTime)
	if rewound then
		return rewound
	end
	local char = target.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	return if hrp and hrp:IsA("BasePart") then hrp.CFrame else nil
end

-- Pure math OBB vs Point/Sphere overlap
local function sphereIntersectsOBB(sphereCenter: Vector3, radius: number, boxCF: CFrame, halfSize: Vector3): boolean
	local localPos = boxCF:PointToObjectSpace(sphereCenter)
	local cx = math.clamp(localPos.X, -halfSize.X, halfSize.X)
	local cy = math.clamp(localPos.Y, -halfSize.Y, halfSize.Y)
	local cz = math.clamp(localPos.Z, -halfSize.Z, halfSize.Z)
	local dx = localPos.X - cx
	local dy = localPos.Y - cy
	local dz = localPos.Z - cz
	return (dx * dx + dy * dy + dz * dz) <= (radius * radius)
end

-- Pure math Ray vs OBB (Slab method)
local function rayIntersectsOBB(origin: Vector3, direction: Vector3, boxCF: CFrame, halfSize: Vector3): number?
	local localOrigin = boxCF:PointToObjectSpace(origin)
	local localDir = boxCF:VectorToObjectSpace(direction)

	local tMin = 0
	local tMax = 1

	local axes = {
		{ localOrigin.X, localDir.X, halfSize.X },
		{ localOrigin.Y, localDir.Y, halfSize.Y },
		{ localOrigin.Z, localDir.Z, halfSize.Z },
	}

	for i = 1, 3 do
		local o = axes[i][1]
		local d = axes[i][2]
		local h = axes[i][3]
		if math.abs(d) < 1e-6 then
			if o < -h or o > h then
				return nil
			end
		else
			local invD = 1 / d
			local t1 = (-h - o) * invD
			local t2 = (h - o) * invD
			if t1 > t2 then
				t1, t2 = t2, t1
			end
			if t1 > tMin then
				tMin = t1
			end
			if t2 < tMax then
				tMax = t2
			end
			if tMin > tMax then
				return nil
			end
		end
	end

	return tMin
end

function RollbackHitbox.QuerySphere(attacker: Player, center: Vector3, radius: number, halfSize: Vector3?): { HitResult }
	local rewindTime = getRewindTime(attacker)
	local hs = halfSize or DEFAULT_HALF_SIZE
	local hits: { HitResult } = {}

	for _, target in Players:GetPlayers() do
		if target == attacker then
			continue
		end
		local char = target.Character
		if not char then
			continue
		end
		local cf = getTargetCFrame(target, rewindTime)
		if cf and sphereIntersectsOBB(center, radius, cf, hs) then
			table.insert(hits, {
				Player = target,
				Character = char,
				Position = cf.Position,
				Distance = (cf.Position - center).Magnitude,
			})
		end
	end

	table.sort(hits, function(a, b)
		return a.Distance < b.Distance
	end)
	return hits
end

function RollbackHitbox.QueryBox(attacker: Player, boxCF: CFrame, boxSize: Vector3, halfSize: Vector3?): { HitResult }
	local radius = boxSize.Magnitude * 0.5
	local rewindTime = getRewindTime(attacker)
	local hs = halfSize or DEFAULT_HALF_SIZE
	local hits: { HitResult } = {}

	for _, target in Players:GetPlayers() do
		if target == attacker then
			continue
		end
		local char = target.Character
		if not char then
			continue
		end
		local cf = getTargetCFrame(target, rewindTime)
		if cf and sphereIntersectsOBB(cf.Position, hs.Magnitude * 0.65, boxCF, boxSize * 0.5) then
			table.insert(hits, {
				Player = target,
				Character = char,
				Position = cf.Position,
				Distance = (cf.Position - boxCF.Position).Magnitude,
			})
		end
	end

	table.sort(hits, function(a, b)
		return a.Distance < b.Distance
	end)
	return hits
end

function RollbackHitbox.Raycast(attacker: Player, origin: Vector3, direction: Vector3, halfSize: Vector3?): HitResult?
	local rewindTime = getRewindTime(attacker)
	local hs = halfSize or DEFAULT_HALF_SIZE
	local best: HitResult? = nil
	local bestT = math.huge

	for _, target in Players:GetPlayers() do
		if target == attacker then
			continue
		end
		local char = target.Character
		if not char then
			continue
		end
		local cf = getTargetCFrame(target, rewindTime)
		if cf then
			local t = rayIntersectsOBB(origin, direction, cf, hs)
			if t and t < bestT then
				bestT = t
				local hitPos = origin + direction * t
				best = {
					Player = target,
					Character = char,
					Position = hitPos,
					Distance = (hitPos - origin).Magnitude,
				}
			end
		end
	end

	return best
end

return RollbackHitbox
]=])
writeScript(sharedUtils, "ModuleScript", "SoundService", [[--!strict
--!optimize 2

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundServiceEngine = game:GetService("SoundService")

local SoundUtil = {}

local function findSound(name: string): Sound?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local sfx = assets and assets:FindFirstChild("SFX")
	if not sfx then
		return nil
	end
	local found = sfx:FindFirstChild(name, true)
	return if found and found:IsA("Sound") then found else nil
end

function SoundUtil.Play(name: string, parent: Instance?, pitchJitter: number?): Sound?
	local template = findSound(name)
	if not template then
		return nil
	end
	local clone = template:Clone()
	if pitchJitter and pitchJitter > 0 then
		clone.PlaybackSpeed = template.PlaybackSpeed * (1 + (math.random() * 2 - 1) * pitchJitter)
	end
	clone.Parent = parent or SoundServiceEngine
	clone:Play()
	clone.Ended:Once(function()
		clone:Destroy()
	end)
	task.delay(math.max(clone.TimeLength, 5) + 0.5, function()
		if clone.Parent then
			clone:Destroy()
		end
	end)
	return clone
end

return SoundUtil
]])
writeScript(sharedUtils, "ModuleScript", "Tags", [[--!strict

-- Standard CollectionService tags used by UIController & Core
local Tags = table.freeze({
	UIButton = "UIButton",
	UIMenu = "UIMenu",
	UICloseButton = "UICloseButton",
	UIOpenButton = "UIOpenButton",
	UIStrokeScale = "UIStrokeScale",
	CurrencyLabel = "CurrencyLabel",
})

return Tags
]])
writeScript(sharedUtils, "ModuleScript", "TagUtil", [[--!strict
--!optimize 2

local CollectionService = game:GetService("CollectionService")

local TagUtil = {}

function TagUtil.Add(instance: Instance, tag: string)
	if not CollectionService:HasTag(instance, tag) then
		CollectionService:AddTag(instance, tag)
	end
end

function TagUtil.Remove(instance: Instance, tag: string)
	if CollectionService:HasTag(instance, tag) then
		CollectionService:RemoveTag(instance, tag)
	end
end

function TagUtil.Has(instance: Instance, tag: string): boolean
	return CollectionService:HasTag(instance, tag)
end

function TagUtil.GetAll(tag: string): { Instance }
	return CollectionService:GetTagged(tag)
end

return TagUtil
]])
writeScript(sharedUtils, "ModuleScript", "Types", [[--!strict

export type NotificationData = {
	Text: string,
	Color: string?,
	Duration: number?,
}

export type ServiceModule = {
	Priority: number?,
	Init: ((self: any) -> ())?,
	Start: ((self: any) -> ())?,
	Destroy: ((self: any) -> ())?,
	[string]: any,
}

export type WeightedEntry<T> = {
	Item: T,
	Weight: number,
}

return {}
]])
writeScript(sharedUtils, "ModuleScript", "VFXService", [[--!strict
--!optimize 2

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Blink = require(script.Parent.Parent.Packages.Blink)

local VFXService = {}

function VFXService.EmitLocal(effectName: string, position: Vector3, scale: number?)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local vfxFolder = assets and assets:FindFirstChild("VFX")
	if not vfxFolder then
		return
	end
	local template = vfxFolder:FindFirstChild(effectName, true)
	if not template then
		return
	end

	local anchor = Instance.new("Part")
	anchor.Name = "_VFX_" .. effectName
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.CFrame = CFrame.new(position)
	anchor.Parent = workspace

	local clone = template:Clone()
	clone.Parent = anchor

	local maxLife = 1.5
	local mult = scale or 1
	for _, desc in anchor:GetDescendants() do
		if desc:IsA("ParticleEmitter") then
			local count = (desc:GetAttribute("EmitCount") :: number?) or 12
			desc:Emit(math.max(1, math.round(count * mult)))
			maxLife = math.max(maxLife, desc.Lifetime.Max)
		end
	end

	task.delay(maxLife + 0.25, function()
		if anchor.Parent then
			anchor:Destroy()
		end
	end)
end

function VFXService.Play(effectName: string, position: Vector3, scale: number?, targetPlayer: Player?)
	if RunService:IsServer() then
		if targetPlayer then
			Blink.Server.PlayVFX(targetPlayer, effectName, position, scale or 1)
		else
			Blink.Server.PlayVFXAll(effectName, position, scale or 1)
		end
	else
		VFXService.EmitLocal(effectName, position, scale)
	end
end

if RunService:IsClient() then
	Blink.Client.OnPlayVFX(function(effectName: string, position: Vector3, scale: number)
		VFXService.EmitLocal(effectName, position, scale)
	end)
end

return VFXService
]])
writeScript(sharedUI, "ModuleScript", "UIController", [=[--!strict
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

local Core = script.Parent.Parent
local Blink = require(Core.Packages.Blink)
local Observers = require(Core.Packages.Observers)
local Trove = require(Core.Packages.Trove)
local Tags = require(Core.Utils.Tags)
local SoundService = require(Core.Utils.SoundService)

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
]=])
return "Core chunk 5 OK"
