--!strict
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
