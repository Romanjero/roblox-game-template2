--!strict
--!optimize 2

-- Cached Animator track loader with WeakTable (zero leaks when characters respawn)
local AnimationService = {}
local trackCache: { [Animator]: { [string]: AnimationTrack } } = setmetatable({}, { __mode = "k" }) :: any

local function getAnimator(character: Model): Animator?
	local hum = character:FindFirstChildOfClass("Humanoid")
	if not hum then
		return nil
	end
	local animator = hum:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = hum
	end
	return animator
end

function AnimationService.Play(character: Model, animationId: string, fadeTime: number?, weight: number?, speed: number?): AnimationTrack?
	local animator = getAnimator(character)
	if not animator then
		return nil
	end

	local cache = trackCache[animator]
	if not cache then
		cache = {}
		trackCache[animator] = cache
	end

	local track = cache[animationId]
	if not track then
		local anim = Instance.new("Animation")
		anim.AnimationId = animationId
		track = animator:LoadAnimation(anim)
		anim:Destroy()
		cache[animationId] = track
	end

	track:Play(fadeTime or 0.1, weight or 1, speed or 1)
	return track
end

function AnimationService.Stop(character: Model, animationId: string, fadeTime: number?)
	local animator = getAnimator(character)
	if not animator then
		return
	end
	local cache = trackCache[animator]
	if cache and cache[animationId] then
		cache[animationId]:Stop(fadeTime or 0.1)
	end
end

return AnimationService
