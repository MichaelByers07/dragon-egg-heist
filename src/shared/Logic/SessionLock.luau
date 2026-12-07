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

-- Studio's JobId is empty. Each process adds its own id so two Studio
-- sessions do not share studio|<userId>|1.
function SessionLock.studioJob(guid: string): string
	return `studio-{guid}`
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

-- The released map is keyed by UserId and holds the generation that released.
-- A release from an older generation (a slow unlock that finishes after the
-- player rejoined) leaves the stamp alone, so it cannot stop the newer
-- session's saves or block its own unlock later.
function SessionLock.stampRelease(releasedGen: number?, currentGen: number?, releasingGen: number?): number?
	if releasingGen == nil or releasingGen ~= currentGen then
		return releasedGen
	end
	if releasedGen ~= nil and releasedGen > releasingGen then
		return releasedGen
	end
	return releasingGen
end

function SessionLock.isReleased(releasedGen: number?, gen: number?): boolean
	return releasedGen ~= nil and gen ~= nil and releasedGen >= gen
end

return table.freeze(SessionLock)
