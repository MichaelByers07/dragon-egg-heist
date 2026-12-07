--!strict
-- Shared names for the gameplay contract. No Roblox instances in here so the
-- same vocabulary can be used from server, client, and headless tests.

export type TierName = "Common" | "Uncommon" | "Rare" | "Epic"

export type MoveMode = "Walk" | "Sneak" | "Sprint"

export type DogStateName = "Patrol" | "Suspicious" | "Chase" | "Search" | "Return" | "Catch" | "Dizzy"

export type DogAlert = DogStateName

local Types = {}

function Types.isTierName(value: unknown): boolean
	return value == "Common" or value == "Uncommon" or value == "Rare" or value == "Epic"
end

function Types.isMoveMode(value: unknown): boolean
	return value == "Walk" or value == "Sneak" or value == "Sprint"
end

function Types.isDogStateName(value: unknown): boolean
	return value == "Patrol"
		or value == "Suspicious"
		or value == "Chase"
		or value == "Search"
		or value == "Return"
		or value == "Catch"
		or value == "Dizzy"
end

return table.freeze(Types)
