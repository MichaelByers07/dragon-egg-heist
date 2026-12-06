--!strict
-- One movement sample. The server keeps the last accepted position and snaps
-- back when a frame moves farther than speed * dt plus slack, horizontally
-- or vertically. No Roblox types, so Lune can test it.

local MovementStep = {}

export type Vec = {
	x: number,
	y: number,
	z: number,
}

export type Limits = {
	speed: number,
	dt: number,
	horizontalSlack: number,
	maxVerticalSpeed: number,
	verticalSlack: number,
	maxDt: number,
}

local function copy(v: Vec): Vec
	return { x = v.x, y = v.y, z = v.z }
end

function MovementStep.accept(previous: Vec, proposed: Vec, limits: Limits): (boolean, Vec)
	local dt = limits.dt
	if dt < 0 then
		dt = 0
	end
	if dt > limits.maxDt then
		dt = limits.maxDt
	end
	local dx = proposed.x - previous.x
	local dz = proposed.z - previous.z
	local horizontal = math.sqrt(dx * dx + dz * dz)
	local vertical = math.abs(proposed.y - previous.y)
	local allowedHorizontal = math.max(0, limits.speed) * dt + limits.horizontalSlack
	local allowedVertical = math.max(0, limits.maxVerticalSpeed) * dt + limits.verticalSlack
	if horizontal <= allowedHorizontal and vertical <= allowedVertical then
		return true, copy(proposed)
	end
	return false, copy(previous)
end

return table.freeze(MovementStep)
