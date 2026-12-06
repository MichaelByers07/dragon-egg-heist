--!strict
-- design.md 5.8. Speeds stay full size on the small dog. The walk and run
-- clip plays at actual speed / authored stride speed so the steps match.

local DogGait = {}

function DogGait.playback(speed: number, authoredStrideSpeed: number): number
	if speed <= 0 or authoredStrideSpeed <= 0 then
		return 0
	end
	return speed / authoredStrideSpeed
end

return table.freeze(DogGait)
