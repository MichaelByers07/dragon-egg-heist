--!strict
-- Display formatting. Suffixes are truncated (floor), never rounded up into the next suffix:
-- 999,999 stays "999,999", and 1,500,000 stays "1M" rather than "2M".

local Format = {}

local function withCommas(value: number): string
	local digits = tostring(value)
	local out = table.create(#digits + math.floor(#digits / 3))
	local group = 0
	for index = #digits, 1, -1 do
		group += 1
		table.insert(out, 1, string.sub(digits, index, index))
		if group == 3 and index > 1 then
			table.insert(out, 1, ",")
			group = 0
		end
	end
	return table.concat(out)
end

function Format.cash(value: number): string
	if value ~= value or value == math.huge or value == -math.huge then
		return "0"
	end
	local negative = value < 0
	local whole = math.floor(math.abs(value) + 1e-6)
	local body: string
	if whole < 1000000 then
		body = withCommas(whole)
	elseif whole < 1000000000 then
		body = tostring(math.floor(whole / 1000000)) .. "M"
	else
		body = tostring(math.floor(whole / 1000000000)) .. "B"
	end
	if negative then
		return "-" .. body
	end
	return body
end

-- Hatch timers. Under a minute: whole seconds. Otherwise m:ss. No decimals, no tween.
function Format.timer(seconds: number): string
	if seconds ~= seconds or seconds == math.huge then
		return "0"
	end
	local whole = math.max(0, math.floor(seconds + 1e-4))
	if whole < 60 then
		return tostring(whole)
	end
	local minutes = math.floor(whole / 60)
	local remain = whole % 60
	return string.format("%d:%02d", minutes, remain)
end

function Format.whole(value: number): string
	if value ~= value or value == math.huge or value == -math.huge then
		return "0"
	end
	return tostring(math.floor(value + 1e-6))
end

return table.freeze(Format)
