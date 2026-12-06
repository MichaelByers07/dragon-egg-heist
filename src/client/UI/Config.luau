--!strict
-- Client UI mirrors of design.md. The server is the authority; these only drive cosmetics
-- (cooldown ring, sprint-button dim, "x / 8" labels) when the matching attribute is absent.

local Config = {
	-- design.md: 8 pen levels, 12 slots. "Maxed" prefers NextPenCost nil / 0 / negative.
	MAX_PEN_LEVEL = 8,
	MAX_PEN_SLOTS = 12,
	-- design.md bonk cooldown. Cosmetic ring only; ask Jimmy for a BonkReadyAt attribute.
	BONK_COOLDOWN_SECONDS = 8,
	-- design.md: sprint cannot start below this stamina. Absolute points, not a percent.
	SPRINT_MIN_STAMINA = 20,

	DESIGN_HEIGHT = 1080,
	MIN_HIT_PX = 44,
	BONK_PRESS_DEBOUNCE = 0.15,
	BUY_TIMEOUT_SECONDS = 3,
	HOARD_TIMEOUT_SECONDS = 2,
	HINT_HIDE_SECONDS = 60,
	EMPTY_CRADLE_HIDE_STUDS = 35,
	BILLBOARD_MAX_DISTANCE = 70,
	MAX_CRADLE_LABELS = 12,
	FLOATER_POOL = 6,
	CASH_PUNCH_SCALE = 1.05,
	CASH_TINY_GAIN_FRACTION = 0.02,
}

return table.freeze(Config)
