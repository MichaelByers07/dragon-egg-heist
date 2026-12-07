--!strict
-- Pen slots, upgrade cost, and hoard cap. Pure so the economy tests can run
-- without Studio.

local PenMath = {}

export type PenConfig = {
	StartingSlots: number,
	MaxLevel: number,
	LevelCost: { number },
	CapFloor: number,
	CapSeconds: number,
}

function PenMath.slotsForLevel(level: number, cfg: PenConfig): number
	local clamped = math.clamp(math.floor(level), 0, cfg.MaxLevel)
	return cfg.StartingSlots + clamped
end

function PenMath.costForNext(level: number, cfg: PenConfig): number
	if level >= cfg.MaxLevel then
		return 0
	end
	local nextLevel = math.floor(level) + 1
	return cfg.LevelCost[nextLevel] or 0
end

function PenMath.hoardCap(cashPerSecond: number, cfg: PenConfig): number
	local fromIncome = math.floor(math.max(0, cashPerSecond) * cfg.CapSeconds + 0.5)
	return math.max(cfg.CapFloor, fromIncome)
end

return table.freeze(PenMath)
