--!strict
-- Datastore blob. Cash is the profile's persisted cash. Studio debug bonus
-- must not be folded into that field before this runs. Releasing the lock
-- clears the session token so a stale server cannot write afterwards.
-- No `script` require: Lune loads this file directly.

local SaveBlob = {}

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

function SaveBlob.build(profile: Profile, lock: string?, token: string?, now: number): { [string]: any }
	local dragons: { Dragon } = {}
	for _, dragon in profile.dragons do
		table.insert(dragons, { slot = dragon.slot, tier = dragon.tier, hatchAt = dragon.hatchAt })
	end
	local held = if lock ~= nil and lock ~= "" then lock else nil
	return {
		schemaVersion = profile.schemaVersion,
		cash = profile.cash,
		hoardAmount = profile.hoardAmount,
		lastSeenUnix = profile.lastSeenUnix,
		penLevel = profile.penLevel,
		mercyStreak = profile.mercyStreak,
		tutorialDone = profile.tutorialDone,
		dragons = dragons,
		eggCooldowns = table.clone(profile.eggCooldowns),
		sessionLock = held,
		sessionLockAt = if held then now else nil,
		sessionToken = if held then token else nil,
	}
end

return table.freeze(SaveBlob)
