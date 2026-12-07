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

local function moveLimits(speed: number, dt: number): MovementStep.Limits
	-- Mirrors Config.Movement.
	return {
		speed = speed,
		maxVerticalSpeed = 60,
		dt = dt,
		speedTolerance = 1.1,
		rateSlack = 2,
		burstSeconds = 0.5,
		burstSlack = 4,
		freefall = false,
	}
end

-- Claims movement along +X at studsPerSecond for seconds at 60 Hz. Returns
-- how many samples were rejected and the last accepted position.
local function runPath(speed: number, studsPerSecond: number, seconds: number): (number, MovementStep.Vec)
	local dt = 1 / 60
	local accepted: MovementStep.Vec = { x = 0, y = 3, z = 0 }
	local budget = MovementStep.fresh()
	local claimed = 0
	local rejected = 0
	for _ = 1, math.floor(seconds / dt + 0.5) do
		claimed += studsPerSecond * dt
		local proposed = { x = claimed, y = 3, z = 0 }
		local ok, nextPos, nextBudget = MovementStep.accept(accepted, proposed, budget, moveLimits(speed, dt))
		if not ok then
			rejected += 1
			claimed = nextPos.x
		end
		accepted = nextPos
		budget = nextBudget
	end
	return rejected, accepted
end

table.insert(cases, {
	name = "a sustained sprint passes the movement budget",
	run = function()
		local rejected, accepted = runPath(22, 22, 5)
		eq(rejected, 0, "no sprint snaps")
		assert(math.abs(accepted.x - 110) < 0.01, "sprint covered the full path")
	end,
})

table.insert(cases, {
	name = "a short lag burst after a stall passes",
	run = function()
		local limits = moveLimits(22, 1 / 60)
		local accepted: MovementStep.Vec = { x = 0, y = 3, z = 0 }
		local budget = MovementStep.fresh()
		-- Sprint normally for a second, then the server sees nothing for 0.4 s
		-- and gets the whole 0.4 s of sprint in one sample.
		for i = 1, 60 do
			local proposed = { x = i * 22 / 60, y = 3, z = 0 }
			local _ok, nextPos, nextBudget = MovementStep.accept(accepted, proposed, budget, limits)
			accepted = nextPos
			budget = nextBudget
		end
		for _ = 1, 24 do
			local _ok, nextPos, nextBudget = MovementStep.accept(accepted, accepted, budget, limits)
			accepted = nextPos
			budget = nextBudget
		end
		local target = accepted.x + 22 * 0.4
		local ok, nextPos = MovementStep.accept(accepted, { x = target, y = 3, z = 0 }, budget, limits)
		eq(ok, true, "catch-up accepted")
		eq(nextPos.x, target, "catch-up position")
	end,
})

table.insert(cases, {
	name = "a sustained 240 studs/s path is rejected",
	run = function()
		local seconds = 3
		local rejected, accepted = runPath(22, 240, seconds)
		assert(rejected > 100, `expected most samples rejected, got {rejected}`)
		local limits = moveLimits(22, 1 / 60)
		local allowed = (22 * limits.speedTolerance + limits.rateSlack) * seconds + MovementStep.cap(22, limits)
		assert(accepted.x <= allowed + 0.01, `got {accepted.x} studs, allowed {allowed}`)
		assert(accepted.x < 240 * seconds / 5, "far short of the claimed path")
	end,
})

table.insert(cases, {
	name = "a single long hop snaps back and spends no budget",
	run = function()
		local limits = moveLimits(14, 1 / 60)
		local previous = { x = 0, y = 3, z = 0 }
		local hop = { x = 30, y = 3, z = 0 }
		local okFar, far, budget = MovementStep.accept(previous, hop, MovementStep.fresh(), limits)
		eq(okFar, false, "far rejected")
		eq(far.x, 0, "snapped x")
		eq(far.y, 3, "snapped y")
		eq(far.z, 0, "snapped z")
		eq(budget.horizontal, MovementStep.cap(14, limits), "budget untouched")
		local okNear, near = MovementStep.accept(previous, { x = 1, y = 3, z = 0 }, budget, limits)
		eq(okNear, true, "near accepted after a snap")
		eq(near.x, 1, "near x")
	end,
})

table.insert(cases, {
	name = "a vertical teleport snaps back and a small rise does not",
	run = function()
		local limits = moveLimits(14, 1 / 60)
		local previous = { x = 0, y = 3, z = 0 }
		local okUp, up = MovementStep.accept(previous, { x = 0, y = 4, z = 0 }, MovementStep.fresh(), limits)
		eq(okUp, true, "rise accepted")
		eq(up.y, 4, "rise y")
		local high = { x = 0, y = 80, z = 0 }
		local okTeleport, snapped = MovementStep.accept(previous, high, MovementStep.fresh(), limits)
		eq(okTeleport, false, "vertical teleport rejected")
		eq(snapped.y, 3, "vertical snap")
	end,
})

table.insert(cases, {
	name = "a huge dt cannot authorize more than the burst cap",
	run = function()
		local limits = moveLimits(14, 5)
		local cap = MovementStep.cap(14, limits)
		local empty = { horizontal = 0, vertical = 0 }
		local origin = { x = 0, y = 0, z = 0 }
		local okMove, snapped = MovementStep.accept(origin, { x = cap + 1, y = 0, z = 0 }, empty, limits)
		eq(okMove, false, "capped budget still rejects")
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

table.insert(cases, {
	name = "a gen-1 unlock that lands after the rejoin cannot stop gen-2 saves or its unlock",
	run = function()
		local profile = SaveSchema.fresh(1_000)
		local gen1 = SessionLock.makeToken("job-a", 4, 1)
		local gen2 = SessionLock.makeToken("job-a", 4, 2)
		local record: any = SaveBlob.build(profile, "job-a", gen1, 1_000)
		local released: number? = nil
		local current = 1

		-- Gen 1 leaves. Its unlock transform commits at the store.
		eq(SessionLock.writeAllowed(record, gen1), true, "gen-1 unlock allowed")
		record = SaveBlob.build(profile, nil, nil, 1_010)
		-- The player rejoins before the gen-1 UpdateAsync returns.
		current = 2
		eq(SessionLock.acquireAllowed(record, "job-a", gen2, 1_011, 300), true, "gen-2 load takes the lock")
		record = SaveBlob.build(profile, "job-a", gen2, 1_011)
		-- Now the gen-1 call returns and tries to stamp the release.
		released = SessionLock.stampRelease(released, current, 1)
		eq(released, nil, "stale release ignored")
		eq(SessionLock.isReleased(released, 2), false, "gen-2 still saves")
		eq(SessionLock.writeAllowed(record, gen2), true, "gen-2 autosave writes")

		-- Gen 2 leaves; its own unlock runs and stamps.
		released = SessionLock.stampRelease(released, current, 2)
		eq(released, 2, "gen-2 release stamped")
		eq(SessionLock.isReleased(released, 2), true, "gen-2 stops after its unlock")
		eq(SessionLock.isReleased(released, 1), true, "older gen stays stopped")
	end,
})

table.insert(cases, {
	name = "a gen-1 unlock that runs after gen-2 took the lock is refused by the token",
	run = function()
		local profile = SaveSchema.fresh(1_000)
		local gen1 = SessionLock.makeToken("job-a", 4, 1)
		local gen2 = SessionLock.makeToken("job-a", 4, 2)
		local record = SaveBlob.build(profile, "job-a", gen1, 1_000)
		eq(SessionLock.acquireAllowed(record, "job-a", gen2, 1_005, 300), true, "gen-2 takes over")
		record = SaveBlob.build(profile, "job-a", gen2, 1_005)
		eq(SessionLock.writeAllowed(record, gen1), false, "gen-1 unlock cannot clear gen-2 lock")
		-- A gen-1 release stamped earlier never hides a later gen.
		local released = SessionLock.stampRelease(nil, 1, 1)
		eq(released, 1, "gen-1 stamped while current")
		eq(SessionLock.isReleased(released, 2), false, "gen-2 not released by gen-1 stamp")
		eq(SessionLock.stampRelease(2, 2, 1), 2, "older release never lowers a newer stamp")
	end,
})

table.insert(cases, {
	name = "a stalled freefall is kept and the same drop on the ground is not",
	run = function()
		local previous = { x = 0, y = 50, z = 0 }
		local landed = { x = 0, y = 0, z = 0 }
		local grounded = moveLimits(22, 1)
		local falling = moveLimits(22, 1)
		falling.freefall = true
		local okGround = MovementStep.accept(previous, landed, MovementStep.fresh(), grounded)
		eq(okGround, false, "grounded stall snaps")
		local okFall = MovementStep.accept(previous, landed, MovementStep.fresh(), falling)
		eq(okFall, true, "freefall stall is kept")
		local sideways = MovementStep.accept(previous, { x = 40, y = 50, z = 0 }, MovementStep.fresh(), falling)
		eq(sideways, false, "freefall does not allow a horizontal teleport")
	end,
})

table.insert(cases, {
	name = "studio job ids differ per process guid",
	run = function()
		local first = SessionLock.studioJob("aaa")
		local second = SessionLock.studioJob("bbb")
		eq(first, "studio-aaa", "studio prefix")
		eq(first == second, false, "two processes")
		eq(SessionLock.makeToken(first, 4, 1) == SessionLock.makeToken(second, 4, 1), false, "tokens differ")
	end,
})

return cases
