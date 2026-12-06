--!strict
-- Offline hoard. Eggs finish on their timestamps first. Each dragon earns from
-- the later of last-seen and its hatch, at OfflineRate, and only up to the cap
-- (20 minutes of full production). Time counted is also capped (24 h).

local OfflinePay = {}

export type Dragon = {
	slot: number,
	tier: string,
	hatchAt: number,
}

export type PayConfig = {
	offlineRate: number,
	maxSeconds: number,
	capFloor: number,
	capSeconds: number,
	cashPerSecond: { [string]: number },
}

local function rateOf(tier: string, cfg: PayConfig): number
	return cfg.cashPerSecond[tier] or 0
end

function OfflinePay.incomePerSecond(dragons: { Dragon }, now: number, cfg: PayConfig): number
	local total = 0
	for _, dragon in dragons do
		if now >= dragon.hatchAt then
			total += rateOf(dragon.tier, cfg)
		end
	end
	return total
end

function OfflinePay.apply(dragons: { Dragon }, hoard: number, lastSeen: number, now: number, cfg: PayConfig): number
	if now <= lastSeen then
		return hoard
	end
	local windowEnd = math.min(now, lastSeen + cfg.maxSeconds)
	local gained = 0
	for _, dragon in dragons do
		local start = math.max(lastSeen, dragon.hatchAt)
		local seconds = windowEnd - start
		if seconds > 0 then
			gained += seconds * rateOf(dragon.tier, cfg) * cfg.offlineRate
		end
	end
	local income = OfflinePay.incomePerSecond(dragons, windowEnd, cfg)
	local fromIncome = math.floor(math.max(0, income) * cfg.capSeconds + 0.5)
	local cap = math.max(cfg.capFloor, fromIncome)
	return math.min(cap, hoard + math.floor(gained))
end

return table.freeze(OfflinePay)
