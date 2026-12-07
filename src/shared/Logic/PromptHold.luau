--!strict
-- Server-side check for a ProximityPrompt hold. Triggered is rejected until
-- PromptButtonHoldBegan was at least holdSeconds ago.

local PromptHold = {}

function PromptHold.accepted(beganAt: number?, now: number, holdSeconds: number): boolean
	if beganAt == nil then
		return false
	end
	if holdSeconds <= 0 then
		return true
	end
	return now - beganAt >= holdSeconds
end

return table.freeze(PromptHold)
