--!strict
-- One movement sample, checked against a distance budget. The budget fills at
-- the allowed speed (with a small tolerance) and is capped at a short burst,
-- so a legal sprint and a brief lag catch-up pass while a sustained fast path
-- drains it and snaps back. Horizontal and vertical each have a budget.
-- A rejected sample keeps the last accepted position and spends nothing.
-- No Roblox types, so Lune can test it.

local MovementStep = {}

export type Vec = {
	x: number,
	y: number,
	z: number,
}

export type Budget = {
	horizontal: number,
	vertical: number,
}

export type Limits = {
	speed: number,
	maxVerticalSpeed: number,
	dt: number,
	-- Allowed rate is speed * speedTolerance + rateSlack studs per second.
	speedTolerance: number,
	rateSlack: number,
	-- Budget cap is rate * burstSeconds + burstSlack studs.
	burstSeconds: number,
	burstSlack: number,
	-- While falling, a stalled frame may cover more than the short burst.
	-- Horizontal checks stay on the burst cap.
	freefall: boolean,
}

local function copy(v: Vec): Vec
	return { x = v.x, y = v.y, z = v.z }
end

local function rate(speed: number, limits: Limits): number
	return math.max(0, speed) * limits.speedTolerance + limits.rateSlack
end

function MovementStep.cap(speed: number, limits: Limits): number
	return rate(speed, limits) * limits.burstSeconds + limits.burstSlack
end

-- A full budget. The first refill clamps it to the cap for the current speed.
function MovementStep.fresh(): Budget
	return { horizontal = math.huge, vertical = math.huge }
end

local function refill(current: number, speed: number, dt: number, limits: Limits): number
	return math.min(MovementStep.cap(speed, limits), current + rate(speed, limits) * dt)
end

function MovementStep.accept(previous: Vec, proposed: Vec, budget: Budget, limits: Limits): (boolean, Vec, Budget)
	local dt = math.max(0, limits.dt)
	local horizontalBudget = refill(budget.horizontal, limits.speed, dt, limits)
	local verticalBudget = refill(budget.vertical, limits.maxVerticalSpeed, dt, limits)
	if limits.freefall then
		local stalled = rate(limits.maxVerticalSpeed, limits) * dt + limits.burstSlack
		if stalled > verticalBudget then
			verticalBudget = stalled
		end
	end
	local dx = proposed.x - previous.x
	local dz = proposed.z - previous.z
	local horizontal = math.sqrt(dx * dx + dz * dz)
	local vertical = math.abs(proposed.y - previous.y)
	if horizontal <= horizontalBudget and vertical <= verticalBudget then
		local spent: Budget = {
			horizontal = horizontalBudget - horizontal,
			vertical = verticalBudget - vertical,
		}
		return true, copy(proposed), spent
	end
	return false, copy(previous), { horizontal = horizontalBudget, vertical = verticalBudget }
end

return table.freeze(MovementStep)
