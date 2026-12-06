--!strict
-- Places Sneak, Sprint, Grab, and Bonk around the real jump button.
-- None of the rects are allowed to intersect the jump button or its keep box.

export type Rect = {
	x: number,
	y: number,
	w: number,
	h: number,
}

local Layout = {}

local NAMES = { "Sprint", "Bonk", "Grab", "Sneak" }

function Layout.intersects(a: Rect, b: Rect, pad: number): boolean
	return a.x - pad < b.x + b.w and a.x + a.w + pad > b.x and a.y - pad < b.y + b.h and a.y + a.h + pad > b.y
end

function Layout.fallbackJump(bounds: Rect, tablet: boolean): Rect
	local size = if tablet then 120 else 70
	local marginRight = if tablet then 50 else 25
	local marginBottom = if tablet then 90 else 20
	return {
		x = bounds.x + bounds.w - marginRight - size,
		y = bounds.y + bounds.h - marginBottom - size,
		w = size,
		h = size,
	}
end

local function pushOut(rect: Rect, fromX: number, fromY: number, distance: number)
	local cx = rect.x + rect.w / 2
	local cy = rect.y + rect.h / 2
	local vx = cx - fromX
	local vy = cy - fromY
	if math.abs(vx) < 0.001 and math.abs(vy) < 0.001 then
		vx = -1
		vy = -1
	end
	local length = math.sqrt(vx * vx + vy * vy)
	rect.x += (vx / length) * distance
	rect.y += (vy / length) * distance
end

local function clampTo(rect: Rect, bounds: Rect)
	local maxX = bounds.x + bounds.w - rect.w
	local maxY = bounds.y + bounds.h - rect.h
	rect.x = math.clamp(rect.x, bounds.x, math.max(bounds.x, maxX))
	rect.y = math.clamp(rect.y, bounds.y, math.max(bounds.y, maxY))
end

function Layout.place(jump: Rect, bounds: Rect, tablet: boolean): { [string]: Rect }
	local unit = math.max(jump.w, jump.h, 1)
	local size = math.max(44, unit * 0.75)
	size = math.min(size, math.max(44, bounds.w * 0.22), math.max(44, bounds.h * 0.34))
	if bounds.w < 50 or bounds.h < 50 then
		size = math.max(8, math.min(bounds.w, bounds.h) * 0.2)
	end

	local centerX = jump.x + jump.w / 2
	local centerY = jump.y + jump.h / 2
	local function at(xMul: number, yMul: number): Rect
		return {
			x = centerX + unit * xMul - size / 2,
			y = centerY + unit * yMul - size / 2,
			w = size,
			h = size,
		}
	end

	-- 1.15 and 2.3 are center distances in jump-sizes: left is negative X, up is negative Y.
	local buttons: { [string]: Rect } = {
		Sprint = at(-1.15, 0),
		Bonk = at(0, -1.15),
		Grab = at(-1.15, -1.15),
		Sneak = at(-2.3, 0),
	}

	local keepW = if tablet then 170 else 95
	local keepH = if tablet then 210 else 90
	local exclusion: Rect = {
		x = centerX - math.max(jump.w, keepW) / 2,
		y = centerY - math.max(jump.h, keepH) / 2,
		w = math.max(jump.w, keepW),
		h = math.max(jump.h, keepH),
	}
	-- The jump button itself is always inside the keep box, but include it explicitly.
	local jumpPad: Rect = {
		x = jump.x,
		y = jump.y,
		w = jump.w,
		h = jump.h,
	}

	local thumb: Rect = {
		x = bounds.x,
		y = bounds.y + bounds.h / 3,
		w = bounds.w * 0.4,
		h = bounds.h * 2 / 3,
	}

	local function clear(rect: Rect)
		for _ = 1, 16 do
			local blocked = Layout.intersects(rect, exclusion, 6)
				or Layout.intersects(rect, jumpPad, 6)
				or Layout.intersects(rect, thumb, 2)
			if not blocked then
				break
			end
			pushOut(rect, centerX, centerY, 8)
			clampTo(rect, bounds)
		end
		clampTo(rect, bounds)
	end

	for _, name in NAMES do
		clear(buttons[name])
	end

	for outer = 1, #NAMES do
		for inner = outer + 1, #NAMES do
			local first = buttons[NAMES[outer]]
			local second = buttons[NAMES[inner]]
			for _ = 1, 8 do
				if not Layout.intersects(first, second, 4) then
					break
				end
				pushOut(second, first.x + first.w / 2, first.y + first.h / 2, 6)
				clampTo(second, bounds)
			end
			clear(second)
		end
	end

	return buttons
end

return table.freeze(Layout)
