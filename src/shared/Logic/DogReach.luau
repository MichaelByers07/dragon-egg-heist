--!strict
-- design.md 5.8. Catch reach is a radius around the head and the dog's front
-- 180 degrees. Numbers only, so Lune can test it. The mouth radius is not here.

local DogReach = {}

function DogReach.distance(toX: number, toZ: number): number
	return math.sqrt(toX * toX + toZ * toZ)
end

-- dot(look, toTarget) >= 0. A target on the head counts as in front.
function DogReach.inFront(lookX: number, lookZ: number, toX: number, toZ: number): boolean
	local reach = math.sqrt(toX * toX + toZ * toZ)
	if reach <= 0.05 then
		return true
	end
	local look = math.sqrt(lookX * lookX + lookZ * lookZ)
	if look <= 0.05 then
		return true
	end
	return (lookX * toX + lookZ * toZ) / (look * reach) >= 0
end

function DogReach.canCatch(lookX: number, lookZ: number, toX: number, toZ: number, radius: number): boolean
	return DogReach.distance(toX, toZ) <= radius and DogReach.inFront(lookX, lookZ, toX, toZ)
end

return table.freeze(DogReach)
