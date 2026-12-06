--!strict

local DogGait = require("../src/shared/Logic/DogGait")
local DogReach = require("../src/shared/Logic/DogReach")
local DogSim = require("../src/shared/Logic/DogSim")

type Kitten = DogSim.Kitten
type DogConfig = DogSim.DogConfig

local cfg: DogConfig = {
	FillPerSecond = 50,
	DistanceFullStuds = 12,
	DistanceFullMultiplier = 1,
	DistanceFarStuds = 40,
	DistanceFarMultiplier = 0.25,
	SuspiciousThreshold = 40,
	ChaseThreshold = 100,
	DecayPerSecond = 15,
	DecayDelaySeconds = 1.5,
	PostSearchAwareness = 30,
	StanceMultiplier = { Still = 0.2, Sneak = 0.4, Walk = 1, Sprint = 1.6 },
	CarryAwarenessMultiplier = 1.2,
	Hearing = { AwarenessPerSecond = 35 },
	TrampleGraceSeconds = 0.8,
	SwapHoldSeconds = 1,
	ChaseChainCooldownSeconds = 4,
	SuspiciousFreezeSeconds = 0.5,
	SuspiciousLookSeconds = 3,
	ChaseWindupSeconds = 0.6,
	SearchLookSeconds = 5,
	SearchSniffAtSeconds = 1.5,
	SniffTelegraphSeconds = 1,
	GateSearchSeconds = 3,
	LoseTrackSeconds = 3,
	CatchRadius = 2.5,
	CatchScruffSeconds = 0.8,
	ReturnAfterCatchSeconds = 6,
	DizzySeconds = 1.5,
	ImmunitySeconds = 5,
	WarySeconds = 15,
	WaryFillMultiplier = 1.5,
	SuspiciousAwareness = 60,
}

local function near(actual: number, expected: number, tol: number, message: string)
	if math.abs(actual - expected) > tol then
		error(`{message}: expected {expected}, got {actual}`)
	end
end

local function eq(actual: unknown, expected: unknown, message: string)
	if actual ~= expected then
		error(`{message}: expected {tostring(expected)}, got {tostring(actual)}`)
	end
end

local function kitten(patch: { [string]: any }): Kitten
	local base: Kitten = {
		id = "a",
		visible = true,
		heard = false,
		distance = 12,
		inFrontHalf = false,
		inNearSense = false,
		inHomeGate = false,
		hidden = false,
		inSniffRange = false,
		stance = "Walk",
		carrying = false,
		mercy = 1,
	}
	for key, value in patch do
		(base :: any)[key] = value
	end
	return base
end

local function stepFor(state: DogSim.State, seconds: number, who: Kitten, dt: number?): { DogSim.Event }
	local slice = dt or 0.01
	local events: { DogSim.Event } = {}
	local left = seconds
	while left > 1e-9 do
		local thisDt = math.min(slice, left)
		local batch = DogSim.step(state, thisDt, {
			kittens = { who },
			arrivedStimulus = true,
			arrivedSearch = true,
		}, cfg)
		for _, event in batch do
			table.insert(events, event)
		end
		left -= thisDt
	end
	return events
end

local function timeUntil(who: Kitten, want: string): number
	local state = DogSim.initial()
	local t = 0
	while t < 20 do
		DogSim.step(state, 0.01, { kittens = { who }, arrivedStimulus = true, arrivedSearch = true }, cfg)
		t += 0.01
		if state.name == want then
			return t
		end
	end
	error(`never reached {want}, stuck in {state.name}`)
end

local function hasKind(events: { DogSim.Event }, kind: string, targetId: string?): boolean
	for _, event in events do
		if event.kind == kind and (targetId == nil or event.targetId == targetId) then
			return true
		end
	end
	return false
end

local cases = {}

table.insert(cases, {
	name = "distance multiplier is 1 at 12 and 0.25 at 40",
	run = function()
		near(DogSim.distanceMultiplier(12, cfg), 1, 1e-6, "near")
		near(DogSim.distanceMultiplier(40, cfg), 0.25, 1e-6, "far")
		near(DogSim.distanceMultiplier(26, cfg), 0.625, 1e-6, "mid")
	end,
})

table.insert(cases, {
	name = "walking at 12 studs reaches suspicious in 0.8s and chase in 2.0s",
	run = function()
		local who = kitten({})
		near(timeUntil(who, "Suspicious"), 0.8, 0.02, "suspicious")
		near(timeUntil(who, "Chase"), 2.0, 0.02, "chase")
	end,
})

table.insert(cases, {
	name = "sneaking at 12 studs reaches suspicious in 2s and chase in 5s",
	run = function()
		local who = kitten({ stance = "Sneak" })
		near(timeUntil(who, "Suspicious"), 2, 0.02, "suspicious")
		near(timeUntil(who, "Chase"), 5, 0.02, "chase")
	end,
})

table.insert(cases, {
	name = "sneaking at 40 studs adds 5 awareness per second",
	run = function()
		local state = DogSim.initial()
		stepFor(state, 1, kitten({ stance = "Sneak", distance = 40 }))
		near(DogSim.awareness(state, "a"), 5, 0.05, "peek")
		eq(state.name, "Patrol", "not suspicious yet")
	end,
})

table.insert(cases, {
	name = "carrying multiplies vision fill by 1.2",
	run = function()
		local state = DogSim.initial()
		stepFor(state, 1, kitten({ carrying = true }))
		near(DogSim.awareness(state, "a"), 60, 0.2, "carry")
	end,
})

table.insert(cases, {
	name = "awareness decays 15/s only after 1.5s unseen, and not during chase",
	run = function()
		local state = DogSim.initial()
		local who = kitten({})
		stepFor(state, 2.1, who)
		eq(state.name, "Chase", "in chase")
		local held = DogSim.awareness(state, "a")
		stepFor(state, 2, kitten({ id = "a", visible = false, heard = false }))
		near(DogSim.awareness(state, "a"), held, 0.2, "no decay in chase before lose-track")
		local quiet = DogSim.initial()
		stepFor(quiet, 1, who)
		local peaked = DogSim.awareness(quiet, "a")
		stepFor(quiet, 1.5, kitten({ visible = false, heard = false }))
		near(DogSim.awareness(quiet, "a"), peaked, 0.2, "delay before decay")
		stepFor(quiet, 1, kitten({ visible = false, heard = false }))
		near(DogSim.awareness(quiet, "a"), peaked - 15, 0.3, "decay rate")
	end,
})

table.insert(cases, {
	name = "hearing investigates without using the vision rate",
	run = function()
		local state = DogSim.initial()
		stepFor(state, 1, kitten({ visible = false, heard = true, distance = 10 }))
		eq(state.name, "Suspicious", "noise pulls the dog")
		near(DogSim.awareness(state, "a"), 35, 0.2, "hearing rate")
	end,
})

table.insert(cases, {
	name = "home gate ends chase into a short search",
	run = function()
		local state = DogSim.initial()
		stepFor(state, 2.2, kitten({}))
		eq(state.name, "Chase", "setup")
		local events = stepFor(state, 0.05, kitten({ inHomeGate = true }))
		eq(state.name, "Search", "search at the gate")
		eq(hasKind(events, "Catch", "a"), false, "gate is not a catch")
	end,
})

table.insert(cases, {
	name = "catch is only the chase target",
	run = function()
		local state = DogSim.initial()
		stepFor(state, 2.2, kitten({}))
		eq(state.name, "Chase", "chasing")
		stepFor(state, 0.7, kitten({}))
		eq(state.windup <= 0, true, "windup finished")
		local bystander = kitten({
			id = "b",
			inFrontHalf = true,
			distance = 2,
			inNearSense = true,
		})
		local target = kitten({ inFrontHalf = true, distance = 2 })
		local events = DogSim.step(state, 0.05, {
			kittens = { target, bystander },
			arrivedStimulus = false,
			arrivedSearch = false,
		}, cfg)
		eq(state.name, "Catch", "target scooped")
		eq(hasKind(events, "Catch", "a"), true, "catch event")
		eq(hasKind(events, "Catch", "b"), false, "bystander not caught")
	end,
})

table.insert(cases, {
	name = "a target 2.4 studs ahead of the head is caught and one 2.0 behind is not",
	run = function()
		-- Nose is local -Z, so ahead is -Z and behind is +Z.
		eq(DogReach.canCatch(0, -1, 0, -2.4, cfg.CatchRadius), true, "2.4 ahead of the head")
		eq(DogReach.canCatch(0, -1, 0, 2.0, cfg.CatchRadius), false, "2.0 behind the head")
		eq(DogReach.canCatch(0, -1, 0, -2.6, cfg.CatchRadius), false, "2.6 ahead is outside 2.5")
		local function chasing(): DogSim.State
			local state = DogSim.initial()
			stepFor(state, 2.2, kitten({}))
			stepFor(state, 0.7, kitten({}))
			eq(state.name, "Chase", "chasing")
			eq(state.windup <= 0, true, "windup finished")
			return state
		end
		local ahead = chasing()
		local caught = DogSim.step(ahead, 0.05, {
			kittens = { kitten({ inFrontHalf = true, catchDistance = 2.4, distance = 2.4 }) },
			arrivedStimulus = false,
			arrivedSearch = false,
		}, cfg)
		eq(ahead.name, "Catch", "ahead at 2.4")
		eq(hasKind(caught, "Catch", "a"), true, "catch event")

		local behind = chasing()
		local missed = DogSim.step(behind, 0.05, {
			kittens = { kitten({ inFrontHalf = false, catchDistance = 2.0, distance = 2.0 }) },
			arrivedStimulus = false,
			arrivedSearch = false,
		}, cfg)
		eq(behind.name, "Chase", "behind at 2.0 is not a catch")
		eq(hasKind(missed, "Catch", "a"), false, "no catch event")

		local far = chasing()
		DogSim.step(far, 0.05, {
			kittens = { kitten({ inFrontHalf = true, catchDistance = 2.6, distance = 2.6 }) },
			arrivedStimulus = false,
			arrivedSearch = false,
		}, cfg)
		eq(far.name, "Chase", "2.6 is outside the 2.5 reach")
	end,
})

table.insert(cases, {
	name = "walk playback is actual speed over the authored stride",
	run = function()
		near(DogGait.playback(10, 10), 1, 1e-6, "patrol plays at 1x")
		near(DogGait.playback(19, 10), 1.9, 1e-6, "chase plays at 1.9x")
		eq(DogGait.playback(0, 10), 0, "standing plays nothing")
	end,
})

table.insert(cases, {
	name = "bystander near-sense grace blocks fill for 0.8s",
	run = function()
		local state = DogSim.initial()
		stepFor(state, 2.6, kitten({}))
		eq(state.name, "Chase", "chasing a")
		local brush = kitten({
			id = "b",
			inNearSense = true,
			distance = 4,
			stance = "Walk",
		})
		local function both(seconds: number)
			local left = seconds
			while left > 1e-6 do
				DogSim.step(state, 0.05, {
					kittens = { kitten({}), brush },
					arrivedStimulus = false,
					arrivedSearch = false,
				}, cfg)
				left -= 0.05
			end
		end
		both(0.7)
		near(DogSim.awareness(state, "b"), 0, 0.05, "grace")
		both(0.4)
		if DogSim.awareness(state, "b") <= 1 then
			error("fill should resume after grace")
		end
	end,
})

table.insert(cases, {
	name = "swap needs a full second and the target out of sight",
	run = function()
		local state = DogSim.initial()
		stepFor(state, 2.2, kitten({}))
		eq(state.targetId, "a", "chasing a")
		local other = kitten({ id = "b", stance = "Sprint" })
		local early = 0
		while early < 0.5 do
			DogSim.step(state, 0.05, {
				kittens = { kitten({}), other },
				arrivedStimulus = false,
				arrivedSearch = false,
			}, cfg)
			early += 0.05
		end
		eq(state.targetId, "a", "half a second is not enough")
		local gone = kitten({ visible = false, heard = false })
		local waited = 0
		while waited < 1.2 and state.targetId == "a" do
			DogSim.step(state, 0.05, {
				kittens = { gone, other },
				arrivedStimulus = false,
				arrivedSearch = false,
			}, cfg)
			waited += 0.05
		end
		eq(state.targetId, "b", "b takes it once a is unseen and the hold is met")
	end,
})

table.insert(cases, {
	name = "chain cooldown blocks a new chase for 4s",
	run = function()
		local state = DogSim.initial()
		stepFor(state, 2.2, kitten({}))
		stepFor(state, 0.7, kitten({ inFrontHalf = true, distance = 2 }))
		eq(state.name, "Catch", "caught")
		stepFor(state, 0.85, kitten({ visible = false, heard = false }))
		eq(state.name, "Return", "walking away")
		-- Gate escape is the short leave-chase. The 4 s lock must outlast the
		-- 3 s gate search so a kitten standing there is not immediately chased.
		local gated = DogSim.initial()
		stepFor(gated, 2.2, kitten({}))
		stepFor(gated, 0.05, kitten({ inHomeGate = true }))
		eq(gated.name, "Search", "gate search")
		stepFor(gated, 3.2, kitten({ inHomeGate = false }))
		if gated.name == "Chase" then
			error("chased before the chain lock ended")
		end
		stepFor(gated, 1.2, kitten({}))
		eq(gated.name, "Chase", "lock expired")
	end,
})

table.insert(cases, {
	name = "sniff flushes a nearby hide into chase with no extra windup",
	run = function()
		local state = DogSim.initial()
		stepFor(state, 2.2, kitten({}))
		eq(state.name, "Chase", "setup")
		stepFor(state, 3.1, kitten({ visible = false, heard = false, hidden = true }))
		eq(state.name, "Search", "lost them")
		local hider = kitten({ visible = false, heard = false, hidden = true, inSniffRange = true })
		local flushed = false
		for _ = 1, 40 do
			local events = DogSim.step(state, 0.1, {
				kittens = { hider },
				arrivedStimulus = false,
				arrivedSearch = true,
			}, cfg)
			if hasKind(events, "Flush", "a") then
				flushed = true
			end
			if state.name == "Chase" then
				break
			end
		end
		eq(flushed, true, "sniff found the bush")
		eq(state.name, "Chase", "back on the chase")
		eq(state.windup <= 0, true, "no rear-up after the sniff")
	end,
})

table.insert(cases, {
	name = "bonk from chase resumes chase; immunity blocks the next one",
	run = function()
		local state = DogSim.initial()
		stepFor(state, 2.6, kitten({}))
		eq(DogSim.applyBonk(state, "a", cfg), "landed", "landed")
		eq(state.name, "Dizzy", "dizzy")
		stepFor(state, 1.5, kitten({}))
		eq(state.name, "Chase", "resumed")
		eq(DogSim.applyBonk(state, "b", cfg), "immune", "shared immunity")
		eq(state.name, "Chase", "immunity does not dizzy")
	end,
})

table.insert(cases, {
	name = "bonk from patrol leaves the dog suspicious at 60 or more",
	run = function()
		local state = DogSim.initial()
		eq(DogSim.applyBonk(state, "a", cfg), "landed", "landed")
		stepFor(state, 1.5, kitten({ visible = false, heard = false }))
		eq(state.name, "Suspicious", "searching after the stagger")
		if DogSim.awareness(state, "a") < 60 then
			error("awareness should be at least 60")
		end
	end,
})

table.insert(cases, {
	name = "first-delivery mercy halves vision fill",
	run = function()
		local who = kitten({ mercy = 0.5 })
		near(timeUntil(who, "Suspicious"), 1.6, 0.03, "mercy suspicious")
	end,
})

return cases
