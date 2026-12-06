--!strict
-- Versioned save blob. Unknown future versions are refused so an older server
-- cannot blank a newer save. Missing or garbage data becomes a fresh profile.

local SaveSchema = {}

export type Dragon = {
	slot: number,
	tier: string,
	hatchAt: number,
}

export type Profile = {
	schemaVersion: number,
	cash: number,
	hoardAmount: number,
	lastSeenUnix: number,
	penLevel: number,
	mercyStreak: number,
	tutorialDone: boolean,
	dragons: { Dragon },
	eggCooldowns: { [string]: number },
}

local CURRENT = 1
local TIERS = { Common = true, Uncommon = true, Rare = true, Epic = true }

function SaveSchema.version(): number
	return CURRENT
end

function SaveSchema.fresh(now: number): Profile
	return {
		schemaVersion = CURRENT,
		cash = 0,
		hoardAmount = 0,
		lastSeenUnix = now,
		penLevel = 0,
		mercyStreak = 0,
		tutorialDone = false,
		dragons = {},
		eggCooldowns = {},
	}
end

local function copyProfile(profile: Profile): Profile
	local dragons: { Dragon } = {}
	for _, dragon in profile.dragons do
		table.insert(dragons, { slot = dragon.slot, tier = dragon.tier, hatchAt = dragon.hatchAt })
	end
	local cooldowns = table.clone(profile.eggCooldowns)
	return {
		schemaVersion = profile.schemaVersion,
		cash = profile.cash,
		hoardAmount = profile.hoardAmount,
		lastSeenUnix = profile.lastSeenUnix,
		penLevel = profile.penLevel,
		mercyStreak = profile.mercyStreak,
		tutorialDone = profile.tutorialDone,
		dragons = dragons,
		eggCooldowns = cooldowns,
	}
end

local function sanitize(raw: { [string]: any }, now: number): Profile
	local profile = SaveSchema.fresh(now)
	local cash = raw.cash
	if type(cash) == "number" and cash > 0 then
		profile.cash = math.floor(cash)
	end
	local hoard = raw.hoardAmount
	if type(hoard) == "number" and hoard > 0 then
		profile.hoardAmount = math.floor(hoard)
	end
	local seen = raw.lastSeenUnix
	if type(seen) == "number" and seen > 0 then
		profile.lastSeenUnix = seen
	end
	local level = raw.penLevel
	if type(level) == "number" then
		profile.penLevel = math.clamp(math.floor(level), 0, 8)
	end
	local streak = raw.mercyStreak
	if type(streak) == "number" and streak > 0 then
		profile.mercyStreak = math.floor(streak)
	end
	if raw.tutorialDone == true then
		profile.tutorialDone = true
	end

	local dragons = raw.dragons
	if type(dragons) == "table" then
		local used: { [number]: boolean } = {}
		for _, entry in dragons do
			if type(entry) == "table" then
				local slot = entry.slot
				local tier = entry.tier
				local hatchAt = entry.hatchAt
				if type(slot) == "number" and type(tier) == "string" and type(hatchAt) == "number" then
					local index = math.floor(slot)
					if index >= 1 and index <= 12 and TIERS[tier] == true and not used[index] then
						used[index] = true
						table.insert(profile.dragons, { slot = index, tier = tier, hatchAt = hatchAt })
					end
				end
			end
		end
	end

	local cooldowns = raw.eggCooldowns
	if type(cooldowns) == "table" then
		for key, value in cooldowns do
			if type(key) == "string" and type(value) == "number" and value > 0 then
				profile.eggCooldowns[key] = value
			end
		end
	end

	profile.schemaVersion = CURRENT
	return profile
end

export type MigrateStatus = "ok" | "future"

function SaveSchema.migrate(raw: any, now: number): (Profile?, MigrateStatus)
	if raw == nil then
		return SaveSchema.fresh(now), "ok"
	end
	if type(raw) ~= "table" then
		return SaveSchema.fresh(now), "ok"
	end
	local version = raw.schemaVersion
	if type(version) == "number" and version > CURRENT then
		return nil, "future"
	end
	-- v0 (no version) and v1 share the same fields. sanitize is the migration.
	return sanitize(raw :: { [string]: any }, now), "ok"
end

function SaveSchema.clone(profile: Profile): Profile
	return copyProfile(profile)
end

return table.freeze(SaveSchema)
