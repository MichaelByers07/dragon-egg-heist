--!strict

local MovementStep = require("../src/shared/Logic/MovementStep")
local PromptHold = require("../src/shared/Logic/PromptHold")
local SaveBlob = require("../src/shared/Logic/SaveBlob")
local SaveSchema = require("../src/shared/Logic/SaveSchema")
local SessionLock = require("../src/shared/Logic/SessionLock")
local StudioCash = require("../src/shared/Logic/StudioCash")

local function eq(actual: unknown, expected: unknown, message: string)
	if actual ~= expected then
		error(`{message}: expected {tostring(expected)}, got {tostring(actual)}`)
	end
end

local cases = {}

table.insert(cases, {
	name = "a legal step is kept and a long horizontal step snaps back",
	run = function()
		local limits = {
			speed = 14,
			dt = 0.1,
			horizontalSlack = 4,
			maxVerticalSpeed = 60,
			verticalSlack = 4,
			maxDt = 0.2,
		}
		local previous = { x = 0, y = 3, z = 0 }
		local okNear, near = MovementStep.accept(previous, { x = 1, y = 3, z = 0 }, limits)
		eq(okNear, true, "near accepted")
		eq(near.x, 1, "near x")
		local okFar, far = MovementStep.accept(previous, { x = 30, y = 3, z = 0 }, limits)
		eq(okFar, false, "far rejected")
		eq(far.x, 0, "snapped x")
		eq(far.y, 3, "snapped y")
		eq(far.z, 0, "snapped z")
	end,
})

table.insert(cases, {
	name = "a vertical teleport snaps back and a small rise does not",
	run = function()
		local limits = {
			speed = 14,
			dt = 0.1,
			horizontalSlack = 4,
			maxVerticalSpeed = 60,
			verticalSlack = 4,
			maxDt = 0.2,
		}
		local previous = { x = 0, y = 3, z = 0 }
		local okUp, up = MovementStep.accept(previous, { x = 0, y = 4, z = 0 }, limits)
		eq(okUp, true, "rise accepted")
		eq(up.y, 4, "rise y")
		local okTeleport, snapped = MovementStep.accept(previous, { x = 0, y = 40, z = 0 }, limits)
		eq(okTeleport, false, "vertical teleport rejected")
		eq(snapped.y, 3, "vertical snap")
	end,
})

table.insert(cases, {
	name = "a huge dt cannot authorize a teleport",
	run = function()
		local limits = {
			speed = 14,
			dt = 5,
			horizontalSlack = 4,
			maxVerticalSpeed = 60,
			verticalSlack = 4,
			maxDt = 0.2,
		}
		local okMove, snapped = MovementStep.accept({ x = 0, y = 0, z = 0 }, { x = 40, y = 0, z = 0 }, limits)
		eq(okMove, false, "capped dt still rejects")
		eq(snapped.x, 0, "capped snap")
	end,
})

table.insert(cases, {
	name = "grab hold rejects a missing or short begin time",
	run = function()
		eq(PromptHold.accepted(nil, 10, 0.5), false, "no begin")
		eq(PromptHold.accepted(9.6, 10, 0.5), false, "0.4s is early")
		eq(PromptHold.accepted(9.5, 10, 0.5), true, "exact hold")
		eq(PromptHold.accepted(9, 10, 0.5), true, "longer hold")
	end,
})

table.insert(cases, {
	name = "studio debug cash is spent from the bonus and is not the saved cash",
	run = function()
		local profile = SaveSchema.fresh(1_000)
		local wallet = StudioCash.wallet(profile.cash, 5000, true)
		eq(StudioCash.display(wallet), 5000, "display")
		eq(StudioCash.savedCash(wallet), 0, "saved before spend")
		local spent = StudioCash.spend(wallet, 600)
		assert(spent, "pen purchase fits in the bonus")
		eq(StudioCash.display(spent), 4400, "display after buy")
		eq(StudioCash.savedCash(spent), 0, "saved after buy")
		profile.cash = StudioCash.savedCash(spent)
		local blob = SaveBlob.build(profile, "studio", SessionLock.makeToken("studio", 7, 1), 1_000)
		eq(blob.cash, 0, "blob excludes the grant")
		local live = StudioCash.wallet(0, 5000, false)
		eq(StudioCash.display(live), 0, "published server shows real cash")
		eq(StudioCash.savedCash(live), 0, "published server saves real cash")
	end,
})

table.insert(cases, {
	name = "a save is refused when the session token is missing or not ours",
	run = function()
		local profile = SaveSchema.fresh(50)
		profile.cash = 12
		local token = SessionLock.makeToken("job-a", 4, 2)
		local held = SaveBlob.build(profile, "job-a", token, 50)
		eq(SessionLock.writeAllowed(held, token), true, "our token")
		eq(SessionLock.writeAllowed(held, SessionLock.makeToken("job-a", 4, 3)), false, "other token")
		eq(SessionLock.writeAllowed(nil, token), false, "missing record")
		local released = SaveBlob.build(profile, nil, token, 80)
		eq(released.sessionToken, nil, "release clears token")
		eq(released.sessionLock, nil, "release clears lock")
		eq(released.cash, 12, "release keeps real cash")
		eq(SessionLock.writeAllowed(released, token), false, "cleared token cannot be overwritten")
	end,
})

table.insert(cases, {
	name = "a lock held by another server is taken only after the timeout",
	run = function()
		local foreign = {
			sessionLock = "job-b",
			sessionLockAt = 1_000,
			sessionToken = SessionLock.makeToken("job-b", 4, 1),
		}
		local ours = SessionLock.makeToken("job-a", 4, 1)
		eq(SessionLock.acquireAllowed(foreign, "job-a", ours, 1_100, 300), false, "fresh foreign lock")
		eq(SessionLock.acquireAllowed(foreign, "job-a", ours, 1_300, 300), true, "expired foreign lock")
		eq(SessionLock.acquireAllowed(nil, "job-a", ours, 1_100, 300), true, "empty key")
	end,
})

table.insert(cases, {
	name = "an older session on the same server cannot steal a newer token",
	run = function()
		local newer = SessionLock.makeToken("job-a", 4, 2)
		local older = SessionLock.makeToken("job-a", 4, 1)
		local record = {
			sessionLock = "job-a",
			sessionLockAt = 1_000,
			sessionToken = newer,
		}
		eq(SessionLock.acquireAllowed(record, "job-a", newer, 1_010, 300), true, "same token")
		eq(SessionLock.acquireAllowed(record, "job-a", older, 1_010, 300), false, "older generation")
		local previous = {
			sessionLock = "job-a",
			sessionLockAt = 1_000,
			sessionToken = older,
		}
		eq(SessionLock.acquireAllowed(previous, "job-a", newer, 1_010, 300), true, "newer generation")
	end,
})

return cases
