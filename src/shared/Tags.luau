--!strict
-- CollectionService tag names. The map is discovered only through these tags.
-- Keep the names; docs/CONTRACTS.md is the contract with the map builder.

local Tags = {
	PlayerSpawn = "PlayerSpawn",
	NestEntrance = "NestEntrance",
	HomeGate = "HomeGate",
	PenCradle = "PenCradle",
	HoardPad = "HoardPad",
	ExpansionPost = "ExpansionPost",
	EggSlot = "EggSlot",
	DogWaypoint = "DogWaypoint",
	DogDen = "DogDen",
	DogSpawn = "DogSpawn",
	HideSpot = "HideSpot",
	DogSightBlocker = "DogSightBlocker",

	-- Additions. The greybox folder itself, the server-spawned dog, and the
	-- persistent shell model that holds static greybox geometry.
	DevGreybox = "DevGreybox",
	GuardDog = "GuardDog",
	GreyboxShell = "GreyboxShell",
}

return table.freeze(Tags)
