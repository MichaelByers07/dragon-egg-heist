--!strict
-- Session lock rules. A save may write only when the stored token is present
-- and equals ours. A load may take the lock when it is free, expired, or held
-- by an older session on this same server.

local SessionLock = {}

local function generationOf(token: string): number?
	local digits = string.match(token, "|(%d+)$")
	if digits == nil then
		return nil
	end
	return tonumber(digits)
end

function SessionLock.makeToken(jobId: string, userId: number, generation: number): string
	return `{jobId}|{userId}|{generation}`
end

function SessionLock.acquireAllowed(old: any, jobId: string, token: string, now: number, timeout: number): boolean
	if type(old) ~= "table" then
		return true
	end
	local held = old.sessionLock
	if type(held) ~= "string" or held == "" then
		return true
	end
	local lockAt = old.sessionLockAt
	local age = now - (if type(lockAt) == "number" then lockAt else 0)
	if age >= timeout then
		return true
	end
	if held ~= jobId then
		return false
	end
	local stored = old.sessionToken
	if type(stored) ~= "string" or stored == "" or stored == token then
		return true
	end
	local storedGen = generationOf(stored)
	local ourGen = generationOf(token)
	if storedGen ~= nil and ourGen ~= nil and ourGen > storedGen then
		return true
	end
	return false
end

function SessionLock.writeAllowed(old: any, token: string): boolean
	if token == "" or type(old) ~= "table" then
		return false
	end
	return old.sessionToken == token
end

return table.freeze(SessionLock)
