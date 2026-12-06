--!strict
-- Short hearing spikes (a landing, a bonk). The dog reads the largest one
-- that is still active. This is not replicated; it is not a player attribute.

local SensePulse = {}

type Pulse = {
	radius: number,
	untilClock: number,
}

local pulses: { [Player]: Pulse } = {}

function SensePulse.pulse(player: Player, radius: number, seconds: number)
	local now = os.clock()
	local existing = pulses[player]
	if existing and existing.untilClock > now and existing.radius >= radius then
		return
	end
	pulses[player] = {
		radius = radius,
		untilClock = now + seconds,
	}
end

function SensePulse.radius(player: Player): number
	local existing = pulses[player]
	if existing and os.clock() < existing.untilClock then
		return existing.radius
	end
	return 0
end

function SensePulse.clear(player: Player)
	pulses[player] = nil
end

return table.freeze(SensePulse)
