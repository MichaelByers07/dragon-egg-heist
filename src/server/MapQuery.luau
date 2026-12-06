--!strict
-- Finds map pieces by CollectionService tag. Gameplay must not depend on a
-- fixed Workspace path; the greybox and the real map are both discovered here.
-- https://create.roblox.com/docs/reference/engine/classes/CollectionService

local CollectionService = game:GetService("CollectionService")

local MapQuery = {}

function MapQuery.parts(tag: string): { BasePart }
	local result: { BasePart } = {}
	for _, inst in CollectionService:GetTagged(tag) do
		if inst:IsA("BasePart") then
			table.insert(result, inst)
		end
	end
	return result
end

function MapQuery.numberAttribute(inst: Instance, name: string): number?
	local value = inst:GetAttribute(name)
	if type(value) == "number" then
		return value
	end
	return nil
end

function MapQuery.sortedParts(tag: string, attributeName: string): { BasePart }
	local result = MapQuery.parts(tag)
	table.sort(result, function(a: BasePart, b: BasePart): boolean
		local ao = MapQuery.numberAttribute(a, attributeName) or 1e9
		local bo = MapQuery.numberAttribute(b, attributeName) or 1e9
		if ao ~= bo then
			return ao < bo
		end
		return a.Name < b.Name
	end)
	return result
end

function MapQuery.withPenId(tag: string, penId: number): { BasePart }
	local result: { BasePart } = {}
	for _, part in MapQuery.parts(tag) do
		if MapQuery.numberAttribute(part, "PenId") == penId then
			table.insert(result, part)
		end
	end
	return result
end

return table.freeze(MapQuery)
