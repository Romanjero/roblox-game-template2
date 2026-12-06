--!strict
--!optimize 2

-- Leak-free reactive Observers (Player, Character, Tag, Attribute, Property, Children)
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

export type Cleanup = (() -> ())?

local Observers = {}

function Observers.observeTag(tag: string, callback: (instance: Instance) -> Cleanup, ancestors: { Instance }?): () -> ()
	local cleanups: { [Instance]: () -> () } = {}
	local active = true

	local function isAllowed(inst: Instance): boolean
		if not ancestors then
			return true
		end
		for _, anc in ancestors do
			if inst:IsDescendantOf(anc) then
				return true
			end
		end
		return false
	end

	local function onAdded(inst: Instance)
		if not active or cleanups[inst] or not isAllowed(inst) then
			return
		end
		task.spawn(function()
			if not active or not CollectionService:HasTag(inst, tag) then
				return
			end
			local cleanup = callback(inst)
			if typeof(cleanup) == "function" then
				if active and CollectionService:HasTag(inst, tag) then
					cleanups[inst] = cleanup
				else
					task.spawn(cleanup)
				end
			end
		end)
	end

	local function onRemoved(inst: Instance)
		local cleanup = cleanups[inst]
		if cleanup then
			cleanups[inst] = nil
			task.spawn(cleanup)
		end
	end

	local addedConn = CollectionService:GetInstanceAddedSignal(tag):Connect(onAdded)
	local removedConn = CollectionService:GetInstanceRemovedSignal(tag):Connect(onRemoved)

	for _, inst in CollectionService:GetTagged(tag) do
		onAdded(inst)
	end

	return function()
		active = false
		addedConn:Disconnect()
		removedConn:Disconnect()
		for inst, cleanup in cleanups do
			cleanups[inst] = nil
			task.spawn(cleanup)
		end
	end
end

function Observers.observePlayer(callback: (player: Player) -> Cleanup): () -> ()
	local cleanups: { [Player]: () -> () } = {}
	local active = true

	local function onAdded(player: Player)
		if not active or cleanups[player] then
			return
		end
		task.spawn(function()
			if not active or player.Parent ~= Players then
				return
			end
			local cleanup = callback(player)
			if typeof(cleanup) == "function" then
				if active and player.Parent == Players then
					cleanups[player] = cleanup
				else
					task.spawn(cleanup)
				end
			end
		end)
	end

	local function onRemoving(player: Player)
		local cleanup = cleanups[player]
		if cleanup then
			cleanups[player] = nil
			task.spawn(cleanup)
		end
	end

	local addedConn = Players.PlayerAdded:Connect(onAdded)
	local removingConn = Players.PlayerRemoving:Connect(onRemoving)

	for _, player in Players:GetPlayers() do
		onAdded(player)
	end

	return function()
		active = false
		addedConn:Disconnect()
		removingConn:Disconnect()
		for player, cleanup in cleanups do
			cleanups[player] = nil
			task.spawn(cleanup)
		end
	end
end

function Observers.observeCharacter(callback: (player: Player, character: Model) -> Cleanup): () -> ()
	return Observers.observePlayer(function(player: Player)
		local charCleanup: (() -> ())? = nil
		local active = true

		local function onChar(char: Model)
			if charCleanup then
				local old = charCleanup
				charCleanup = nil
				task.spawn(old)
			end
			task.spawn(function()
				if not active or player.Character ~= char then
					return
				end
				local cleanup = callback(player, char)
				if typeof(cleanup) == "function" then
					if active and player.Character == char then
						charCleanup = cleanup
					else
						task.spawn(cleanup)
					end
				end
			end)
		end

		local addedConn = player.CharacterAdded:Connect(onChar)
		local removingConn = player.CharacterRemoving:Connect(function()
			if charCleanup then
				local old = charCleanup
				charCleanup = nil
				task.spawn(old)
			end
		end)

		if player.Character then
			onChar(player.Character)
		end

		return function()
			active = false
			addedConn:Disconnect()
			removingConn:Disconnect()
			if charCleanup then
				local old = charCleanup
				charCleanup = nil
				task.spawn(old)
			end
		end
	end)
end

function Observers.observeAttribute(instance: Instance, name: string, callback: (value: any) -> Cleanup): () -> ()
	local currentCleanup: (() -> ())? = nil
	local active = true

	local function onChanged()
		if currentCleanup then
			local old = currentCleanup
			currentCleanup = nil
			task.spawn(old)
		end
		if not active then
			return
		end
		local value = instance:GetAttribute(name)
		if value ~= nil then
			local cleanup = callback(value)
			if typeof(cleanup) == "function" then
				if active then
					currentCleanup = cleanup
				else
					task.spawn(cleanup)
				end
			end
		end
	end

	local conn = instance:GetAttributeChangedSignal(name):Connect(onChanged)
	onChanged()

	return function()
		active = false
		conn:Disconnect()
		if currentCleanup then
			local old = currentCleanup
			currentCleanup = nil
			task.spawn(old)
		end
	end
end

function Observers.observeProperty(instance: Instance, property: string, callback: (value: any) -> Cleanup): () -> ()
	local currentCleanup: (() -> ())? = nil
	local active = true

	local function onChanged()
		if currentCleanup then
			local old = currentCleanup
			currentCleanup = nil
			task.spawn(old)
		end
		if not active then
			return
		end
		local value = (instance :: any)[property]
		local cleanup = callback(value)
		if typeof(cleanup) == "function" then
			if active then
				currentCleanup = cleanup
			else
				task.spawn(cleanup)
			end
		end
	end

	local conn = instance:GetPropertyChangedSignal(property):Connect(onChanged)
	onChanged()

	return function()
		active = false
		conn:Disconnect()
		if currentCleanup then
			local old = currentCleanup
			currentCleanup = nil
			task.spawn(old)
		end
	end
end

return Observers
