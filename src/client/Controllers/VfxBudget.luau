--!strict
-- Reads the player's graphics quality and caches the particle budget from
-- Config. Emitters should call VfxBudget.rates() when they burst so Quality
-- Level 1 stays sparse.
-- https://create.roblox.com/docs/reference/engine/classes/UserGameSettings#SavedQualityLevel

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Vfx = require(ReplicatedStorage.Shared.Vfx)

local VfxBudget = {}

local rates: Vfx.ParticleRates = Vfx.ratesForLevel(0)

local function readLevel(): number
	-- UserSettings().GameSettings is the UserGameSettings service.
	local ok, level = pcall(function(): number
		return UserSettings().GameSettings.SavedQualityLevel.Value
	end)
	if ok then
		return level
	end
	return 0
end

function VfxBudget.rates(): Vfx.ParticleRates
	return rates
end

function VfxBudget.start()
	rates = Vfx.ratesForLevel(readLevel())
	local ok, settings = pcall(function(): UserGameSettings
		return UserSettings().GameSettings
	end)
	if ok then
		settings:GetPropertyChangedSignal("SavedQualityLevel"):Connect(function()
			rates = Vfx.ratesForLevel(readLevel())
		end)
	end
end

return table.freeze(VfxBudget)
