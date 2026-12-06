--!strict
-- Maps a SavedQualityLevel to particle counts. Pure aside from reading Config,
-- so burst code can ask "how many particles right now?" without hardcoded rates.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local Vfx = {}

export type ParticleRates = {
	hatch: number,
	bonk: number,
	coins: number,
}

function Vfx.ratesForLevel(level: number): ParticleRates
	local index = math.floor(level)
	if index < 1 or index > #Config.Vfx.Rates then
		-- Enum.SavedQualitySetting.Automatic is 0. Use the configured middle tier.
		index = Config.Vfx.AutomaticFallback
	end
	local chosen = Config.Vfx.Rates[index]
	assert(chosen, "Vfx rate table is missing a quality level")
	return chosen
end

return table.freeze(Vfx)
