--!strict
-- Print-only telemetry. A later pass can ship these lines somewhere else;
-- the names and the tier tag stay stable.
-- Events: egg_grabbed, egg_delivered, caught, collateral_catch, bonk_landed,
-- bonk_immune, upgrade_bought, session_length, dog_state, players_in_nest.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local Telemetry = {}

function Telemetry.line(message: string)
	print(`{Config.LogPrefix}[Telemetry] {message}`)
end

function Telemetry.tier(name: string, player: Player?, tier: string?)
	local who = if player then player.Name else "-"
	local tag = if tier and tier ~= "" then tier else "-"
	Telemetry.line(`{name} player={who} tier={tag}`)
end

return table.freeze(Telemetry)
