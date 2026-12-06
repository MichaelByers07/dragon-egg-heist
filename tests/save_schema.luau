--!strict

local SaveSchema = require("../src/shared/Logic/SaveSchema")

local function eq(actual: unknown, expected: unknown, message: string)
	if actual ~= expected then
		error(`{message}: expected {tostring(expected)}, got {tostring(actual)}`)
	end
end

local cases = {}

table.insert(cases, {
	name = "nil and garbage become a fresh v1 profile",
	run = function()
		local fresh, status = SaveSchema.migrate(nil, 50)
		eq(status, "ok", "nil status")
		assert(fresh, "profile")
		eq(fresh.schemaVersion, 1, "version")
		eq(fresh.cash, 0, "cash")
		eq(fresh.penLevel, 0, "level")
		local broken = SaveSchema.migrate("nope", 50)
		assert(broken, "garbage still loads")
		eq(broken.cash, 0, "garbage cash")
	end,
})

table.insert(cases, {
	name = "v0 cash migrates and bad dragons are dropped",
	run = function()
		local profile = SaveSchema.migrate({
			cash = 42.9,
			hoardAmount = -5,
			penLevel = 99,
			mercyStreak = 3,
			tutorialDone = true,
			dragons = {
				{ slot = 1, tier = "Common", hatchAt = 10 },
				{ slot = 1, tier = "Rare", hatchAt = 12 },
				{ slot = 2, tier = "Knight", hatchAt = 12 },
				{ slot = 3, tier = "Epic", hatchAt = 80 },
				"nope",
			},
			eggCooldowns = { ["1"] = 99, ["x"] = -1 },
		}, 100)
		assert(profile, "migrated")
		eq(profile.schemaVersion, 1, "stamped")
		eq(profile.cash, 42, "floored cash")
		eq(profile.hoardAmount, 0, "negative hoard")
		eq(profile.penLevel, 8, "clamped level")
		eq(profile.mercyStreak, 3, "streak")
		eq(profile.tutorialDone, true, "tutorial")
		eq(#profile.dragons, 2, "two valid dragons")
		eq(profile.eggCooldowns["1"], 99, "cooldown kept")
		eq(profile.eggCooldowns["x"], nil, "bad cooldown dropped")
	end,
})

table.insert(cases, {
	name = "a newer schema is refused",
	run = function()
		local profile, status = SaveSchema.migrate({ schemaVersion = 9, cash = 5 }, 10)
		eq(profile, nil, "not loaded")
		eq(status, "future", "refused")
	end,
})

return cases
