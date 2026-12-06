--!strict
-- Which bush a player is tucked into. Split out so the dog can flush them
-- without the hide prompt and the dog requiring each other.

local HideSession = {}

local spots: { [Player]: BasePart } = {}

function HideSession.set(player: Player, spot: BasePart)
	spots[player] = spot
end

function HideSession.get(player: Player): BasePart?
	return spots[player]
end

function HideSession.clear(player: Player)
	spots[player] = nil
end

return table.freeze(HideSession)
