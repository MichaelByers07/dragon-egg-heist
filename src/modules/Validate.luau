--!strict
-- Small type guards for checking remote arguments. Clients can send any value of any type,
-- so the server must check every argument before trusting it.

local Validate = {}

function Validate.noArgs(...: any): boolean
	return select("#", ...) == 0
end

function Validate.isFiniteNumber(value: unknown): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function Validate.isIntegerInRange(value: unknown, min: number, max: number): boolean
	if not Validate.isFiniteNumber(value) then
		return false
	end
	local n = value :: number
	return n % 1 == 0 and n >= min and n <= max
end

function Validate.isShortString(value: unknown, maxLength: number): boolean
	return type(value) == "string" and #value <= maxLength and utf8.len(value) ~= nil
end

function Validate.isInstanceOf(value: unknown, className: string): boolean
	return typeof(value) == "Instance" and (value :: Instance):IsA(className)
end

return table.freeze(Validate)
