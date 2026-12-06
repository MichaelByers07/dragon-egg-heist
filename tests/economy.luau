--!strict

local Hatch = require("../src/shared/Logic/Hatch")
local OfflinePay = require("../src/shared/Logic/OfflinePay")
local PenMath = require("../src/shared/Logic/PenMath")

local pen = {
	StartingSlots = 4,
	MaxLevel = 8,
	LevelCost = { 600, 1400, 3200, 7500, 17000, 38000, 85000, 190000 },
	CapFloor = 200,
	CapSeconds = 1200,
}

local pay = {
	offlineRate = 0.5,
	maxSeconds = 24 * 60 * 60,
	capFloor = 200,
	capSeconds = 1200,
	cashPerSecond = { Common = 1, Uncommon = 4, Rare = 14, Epic = 50 },
}

local function eq(actual: unknown, expected: unknown, message: string)
	if actual ~= expected then
		error(`{message}: expected {tostring(expected)}, got {tostring(actual)}`)
	end
end

local cases = {}

table.insert(cases, {
	name = "pen levels match the design table",
	run = function()
		eq(PenMath.slotsForLevel(0, pen), 4, "start")
		eq(PenMath.slotsForLevel(1, pen), 5, "l1")
		eq(PenMath.slotsForLevel(8, pen), 12, "l8")
		eq(PenMath.costForNext(0, pen), 600, "first cost")
		eq(PenMath.costForNext(1, pen), 1400, "second")
		eq(PenMath.costForNext(7, pen), 190000, "last")
		eq(PenMath.costForNext(8, pen), 0, "max")
	end,
})

table.insert(cases, {
	name = "hoard cap is 200 or 20 minutes of production",
	run = function()
		eq(PenMath.hoardCap(0, pen), 200, "floor")
		eq(PenMath.hoardCap(1, pen), 1200, "one common")
		eq(PenMath.hoardCap(10, pen), 12000, "ten per second")
	end,
})

table.insert(cases, {
	name = "hatch timestamp flips at the exact second",
	run = function()
		local egg = { slot = 1, tier = "Common", hatchAt = 1000 }
		eq(Hatch.isDragon(egg, 999), false, "before")
		eq(Hatch.isDragon(egg, 1000), true, "on time")
		local born = Hatch.newlyHatched({ egg }, 1000, {})
		eq(#born, 1, "announced once")
		local again = Hatch.newlyHatched({ egg }, 1005, { [1] = true })
		eq(#again, 0, "not twice")
	end,
})

table.insert(cases, {
	name = "offline pay is half rate, starts at hatch, and stops at the cap",
	run = function()
		local dragon = { slot = 1, tier = "Common", hatchAt = 0 }
		-- 10 minutes offline: 600s * 1 * 0.5 = 300, under the 1200 cap.
		eq(OfflinePay.apply({ dragon }, 0, 1000, 1600, pay), 300, "ten minutes")
		-- 40 minutes fills exactly 20 minutes of full production.
		eq(OfflinePay.apply({ dragon }, 0, 0, 40 * 60, pay), 1200, "cap at 20 min full")
		-- Hatch midway: last seen 0, hatches at 100, now 200. 100s * 0.5 = 50.
		local late = { slot = 2, tier = "Common", hatchAt = 100 }
		eq(OfflinePay.apply({ late }, 0, 0, 200, pay), 50, "after hatch only")
		-- Existing hoard counts toward the cap.
		eq(OfflinePay.apply({ dragon }, 1100, 0, 40 * 60, pay), 1200, "hoard already high")
		-- 48h offline only counts 24h, still capped.
		eq(OfflinePay.apply({ dragon }, 0, 0, 48 * 60 * 60, pay), 1200, "24h window")
		-- Uncommon rate 4: 40 min offline * 0.5 * 4 = 4800, cap = 4 * 1200 = 4800.
		local moss = { slot = 1, tier = "Uncommon", hatchAt = 0 }
		eq(OfflinePay.apply({ moss }, 0, 0, 40 * 60, pay), 4800, "uncommon cap")
	end,
})

return cases
