--!strict
-- Timestamp hatch. An egg with hatchAt in the past is already a dragon, including
-- when that moment happened while the server was off.

local Hatch = {}

export type Record = {
	slot: number,
	tier: string,
	hatchAt: number,
}

function Hatch.isDragon(record: Record, now: number): boolean
	return now >= record.hatchAt
end

function Hatch.newlyHatched(records: { Record }, now: number, already: { [number]: boolean }): { Record }
	local born: { Record } = {}
	for _, record in records do
		if Hatch.isDragon(record, now) and not already[record.slot] then
			table.insert(born, record)
		end
	end
	return born
end

return table.freeze(Hatch)
