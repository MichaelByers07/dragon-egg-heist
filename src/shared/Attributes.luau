--!strict
-- Attribute names written by the server and read by the UI. Renames here are
-- breaking changes for the UI builder; docs/CONTRACTS.md is the public list.

local Attributes = {
	-- Player
	Cash = "Cash",
	CarriedEggTier = "CarriedEggTier",
	Stamina = "Stamina",
	StaminaMax = "StaminaMax",
	MoveMode = "MoveMode",
	IsHidden = "IsHidden",
	IsStunned = "IsStunned",
	PenLevel = "PenLevel",
	PenSlotsUnlocked = "PenSlotsUnlocked",
	NextPenCost = "NextPenCost",
	HoardAmount = "HoardAmount",
	HoardCap = "HoardCap",
	DogAlert = "DogAlert",
	DogAwareness = "DogAwareness",
	PenId = "PenId",

	-- Map parts (authored by the map / greybox)
	Tier = "Tier",
	Index = "Index",
	Order = "Order",
	SlotId = "SlotId",
	IsDen = "IsDen",

	-- Cradle, server-written
	HatchEndsAt = "HatchEndsAt",
	Occupied = "Occupied",
	Locked = "Locked",
}

function Attributes.eggCooldown(slotId: number): string
	return `EggCooldown{slotId}`
end

return table.freeze(Attributes)
