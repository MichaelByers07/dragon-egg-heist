--!strict
-- CollectionService tag names for the map. The builder and gameplay both
-- require this module so a rename happens in one place.
--
-- docs/CONTRACTS.md (Jimmy's gameplay contract) wins if a name here disagrees
-- with it. Change the string in this module to match; do not fork a second list.

local MapTags = {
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
}

-- Attribute names stored on the tagged instance (the model root, when the
-- marker is a Model).
MapTags.Attribute = table.freeze({
	Index = "Index",
	Order = "Order",
	Tier = "Tier",
})

MapTags.Tier = table.freeze({
	Common = "Common",
	Uncommon = "Uncommon",
	Rare = "Rare",
	Epic = "Epic",
})

return table.freeze(MapTags)
