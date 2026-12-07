--!strict
-- Shared lookups for a player's character. Server only.

local Character = {}

function Character.root(player: Player): BasePart?
	local character = player.Character
	if character == nil then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

function Character.flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- nil gives the server the root. The owning client otherwise ignores CFrame writes.
-- https://create.roblox.com/docs/reference/engine/classes/BasePart#SetNetworkOwner
function Character.setNetworkOwner(root: BasePart, player: Player?)
	pcall(function()
		root:SetNetworkOwner(player)
	end)
end

return table.freeze(Character)
