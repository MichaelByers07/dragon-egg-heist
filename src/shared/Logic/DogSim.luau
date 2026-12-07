--!strict
-- Guard-dog brain with no Roblox API, so Lune can step it. The server fills in
-- what each kitten looks like this frame (visible, heard, distances) and applies
-- the state this returns. Awareness is per kitten. v1.1 rules live here:
-- target-only catch, trample grace, swap hold, and the post-chase lock.

local DogSim = {}

export type DogName = "Patrol" | "Suspicious" | "Chase" | "Search" | "Return" | "Catch" | "Dizzy"

export type Stance = "Still" | "Sneak" | "Walk" | "Sprint"

export type Kitten = {
	id: string,
	visible: boolean,
	heard: boolean,
	distance: number,
	inFrontHalf: boolean,
	inNearSense: boolean,
	inHomeGate: boolean,
	hidden: boolean,
	inSniffRange: boolean,
	-- Horizontal distance from the head. Awareness still uses `distance` (feet).
	catchDistance: number?,
	stance: Stance,
	carrying: boolean,
	mercy: number,
}

export type Memory = {
	awareness: number,
	perceivedFor: number,
	lostFor: number,
	grace: number,
	wasNear: boolean,
}

export type State = {
	name: DogName,
	targetId: string?,
	timeInState: number,
	windup: number,
	chain: number,
	dizzy: number,
	immunity: number,
	wary: number,
	phase: string,
	phaseTime: number,
	searchTime: number,
	searchDuration: number,
	sniffEnabled: boolean,
	sniffChecked: boolean,
	sniffFound: string?,
	resumeChase: boolean,
	returnLeft: number,
	attackerId: string?,
	memory: { [string]: Memory },
}

export type Event = {
	kind: string,
	targetId: string?,
	from: string?,
	to: string?,
}

export type StepInput = {
	kittens: { Kitten },
	arrivedStimulus: boolean,
	arrivedSearch: boolean,
}

export type DogConfig = {
	FillPerSecond: number,
	DistanceFullStuds: number,
	DistanceFullMultiplier: number,
	DistanceFarStuds: number,
	DistanceFarMultiplier: number,
	SuspiciousThreshold: number,
	ChaseThreshold: number,
	DecayPerSecond: number,
	DecayDelaySeconds: number,
	PostSearchAwareness: number,
	StanceMultiplier: { Still: number, Sneak: number, Walk: number, Sprint: number },
	CarryAwarenessMultiplier: number,
	Hearing: { AwarenessPerSecond: number },
	TrampleGraceSeconds: number,
	SwapHoldSeconds: number,
	ChaseChainCooldownSeconds: number,
	SuspiciousFreezeSeconds: number,
	SuspiciousLookSeconds: number,
	ChaseWindupSeconds: number,
	SearchLookSeconds: number,
	SearchSniffAtSeconds: number,
	SniffTelegraphSeconds: number,
	GateSearchSeconds: number,
	LoseTrackSeconds: number,
	CatchRadius: number,
	CatchScruffSeconds: number,
	ReturnAfterCatchSeconds: number,
	DizzySeconds: number,
	ImmunitySeconds: number,
	WarySeconds: number,
	WaryFillMultiplier: number,
	SuspiciousAwareness: number,
}

local function memoryOf(state: State, id: string): Memory
	local found = state.memory[id]
	if found then
		return found
	end
	local created: Memory = {
		awareness = 0,
		perceivedFor = 0,
		lostFor = 0,
		grace = 0,
		wasNear = false,
	}
	state.memory[id] = created
	return created
end

function DogSim.initial(): State
	return {
		name = "Patrol",
		targetId = nil,
		timeInState = 0,
		windup = 0,
		chain = 0,
		dizzy = 0,
		immunity = 0,
		wary = 0,
		phase = "freeze",
		phaseTime = 0,
		searchTime = 0,
		searchDuration = 0,
		sniffEnabled = false,
		sniffChecked = false,
		sniffFound = nil,
		resumeChase = false,
		returnLeft = 0,
		attackerId = nil,
		memory = {},
	}
end

function DogSim.distanceMultiplier(distance: number, cfg: DogConfig): number
	if distance <= cfg.DistanceFullStuds then
		return cfg.DistanceFullMultiplier
	end
	if distance >= cfg.DistanceFarStuds then
		return cfg.DistanceFarMultiplier
	end
	local span = cfg.DistanceFarStuds - cfg.DistanceFullStuds
	local alpha = (distance - cfg.DistanceFullStuds) / span
	return cfg.DistanceFullMultiplier + (cfg.DistanceFarMultiplier - cfg.DistanceFullMultiplier) * alpha
end

local function stanceMultiplier(stance: Stance, cfg: DogConfig): number
	if stance == "Still" then
		return cfg.StanceMultiplier.Still
	elseif stance == "Sneak" then
		return cfg.StanceMultiplier.Sneak
	elseif stance == "Sprint" then
		return cfg.StanceMultiplier.Sprint
	end
	return cfg.StanceMultiplier.Walk
end

local function enter(state: State, name: DogName, events: { Event })
	local previous = state.name
	state.name = name
	state.timeInState = 0
	state.phase = "freeze"
	state.phaseTime = 0
	if name ~= "Search" then
		state.searchTime = 0
		state.sniffChecked = false
		state.sniffFound = nil
	end
	local fromName: string = previous
	local toName: string = name
	table.insert(events, { kind = "State", from = fromName, to = toName, targetId = state.targetId })
end

local function kittenById(kittens: { Kitten }, id: string?): Kitten?
	if id == nil then
		return nil
	end
	for _, kitten in kittens do
		if kitten.id == id then
			return kitten
		end
	end
	return nil
end

local function setTarget(state: State, id: string?)
	state.targetId = id
end

function DogSim.step(state: State, dt: number, input: StepInput, cfg: DogConfig): { Event }
	local events: { Event } = {}
	state.timeInState += dt
	state.chain = math.max(0, state.chain - dt)
	state.immunity = math.max(0, state.immunity - dt)
	state.wary = math.max(0, state.wary - dt)
	state.returnLeft = math.max(0, state.returnLeft - dt)

	local sensing = state.name ~= "Dizzy" and state.name ~= "Catch"
	local waryMult = if state.wary > 0 then cfg.WaryFillMultiplier else 1

	for _, kitten in input.kittens do
		local slot = memoryOf(state, kitten.id)
		local brushing = state.name == "Chase" and state.targetId ~= kitten.id and kitten.inNearSense
		if brushing and not slot.wasNear then
			slot.grace = cfg.TrampleGraceSeconds
		end
		slot.wasNear = brushing
		slot.grace = math.max(0, slot.grace - dt)

		local perceived = sensing and not kitten.hidden and (kitten.visible or kitten.heard)
		if perceived then
			slot.perceivedFor += dt
			slot.lostFor = 0
		else
			slot.perceivedFor = 0
			slot.lostFor += dt
		end

		local frozen = state.name == "Chase" and state.targetId == kitten.id
		if not frozen and slot.lostFor >= cfg.DecayDelaySeconds and state.name ~= "Dizzy" then
			slot.awareness = math.max(0, slot.awareness - cfg.DecayPerSecond * dt)
		end

		if sensing and perceived and slot.grace <= 0 then
			-- Vision and hearing do not stack. The worked examples are vision-only;
			-- hearing is how a kitten behind a wall still builds awareness.
			-- The meter caps at the chase threshold (100).
			local gain = 0
			if kitten.visible then
				gain = cfg.FillPerSecond
					* stanceMultiplier(kitten.stance, cfg)
					* DogSim.distanceMultiplier(kitten.distance, cfg)
					* kitten.mercy
					* waryMult
				if kitten.carrying then
					gain *= cfg.CarryAwarenessMultiplier
				end
			elseif kitten.heard then
				gain = cfg.Hearing.AwarenessPerSecond
			end
			slot.awareness = math.min(cfg.ChaseThreshold, slot.awareness + gain * dt)
		end
	end

	if state.name == "Dizzy" then
		state.dizzy -= dt
		if state.dizzy <= 0 then
			state.immunity = cfg.ImmunitySeconds
			state.wary = cfg.WarySeconds
			local attacker = state.attackerId
			if attacker then
				local slot = memoryOf(state, attacker)
				slot.awareness = math.max(slot.awareness, cfg.SuspiciousAwareness)
			end
			if state.resumeChase and state.targetId ~= nil then
				state.windup = 0
				enter(state, "Chase", events)
			else
				setTarget(state, attacker)
				state.phase = "approach"
				enter(state, "Suspicious", events)
			end
			state.resumeChase = false
		end
		return events
	end

	if state.name == "Catch" then
		if state.timeInState >= cfg.CatchScruffSeconds then
			state.chain = cfg.ChaseChainCooldownSeconds
			state.returnLeft = cfg.ReturnAfterCatchSeconds
			state.windup = 0
			enter(state, "Return", events)
		end
		return events
	end

	local function beginChase(id: string, windup: number)
		setTarget(state, id)
		state.windup = windup
		state.resumeChase = false
		enter(state, "Chase", events)
	end

	local function beginSearch(id: string?, duration: number, sniff: boolean)
		setTarget(state, id)
		state.searchDuration = duration
		state.searchTime = 0
		state.sniffEnabled = sniff
		state.sniffChecked = false
		state.sniffFound = nil
		state.chain = cfg.ChaseChainCooldownSeconds
		enter(state, "Search", events)
	end

	if state.name == "Chase" then
		state.windup = math.max(0, state.windup - dt)
		local target = kittenById(input.kittens, state.targetId)
		if target == nil then
			beginSearch(state.targetId, cfg.SearchLookSeconds, true)
			return events
		end
		if target.inHomeGate then
			beginSearch(target.id, cfg.GateSearchSeconds, false)
			return events
		end
		local unseen = target.hidden or (not target.visible and not target.heard)
		if unseen then
			local slot = memoryOf(state, target.id)
			if slot.lostFor >= cfg.LoseTrackSeconds then
				beginSearch(target.id, cfg.SearchLookSeconds, true)
				return events
			end
		end

		-- Meters cap at 100, so a tie stays on the current target. A new kitten
		-- steals the chase only after a full second of contact, and only when
		-- they outscore the target or the target is already out of sight.
		local currentSlot = memoryOf(state, target.id)
		local bestId = state.targetId
		local bestScore = currentSlot.awareness
		for _, kitten in input.kittens do
			if kitten.id ~= target.id then
				local slot = memoryOf(state, kitten.id)
				local held = slot.perceivedFor >= cfg.SwapHoldSeconds
				local louder = slot.awareness > bestScore and slot.awareness >= cfg.ChaseThreshold
				local targetBlind = currentSlot.lostFor > 0 and slot.awareness >= cfg.ChaseThreshold
				if held and (louder or targetBlind) then
					bestScore = slot.awareness
					bestId = kitten.id
				end
			end
		end
		if bestId ~= state.targetId then
			setTarget(state, bestId)
			table.insert(events, { kind = "Swap", targetId = bestId, from = "Chase", to = "Chase" })
		end

		local chasing = kittenById(input.kittens, state.targetId)
		local catchDistance = math.huge
		if chasing then
			catchDistance = if chasing.catchDistance ~= nil then chasing.catchDistance else chasing.distance
		end
		if chasing and state.windup <= 0 and chasing.inFrontHalf and catchDistance <= cfg.CatchRadius then
			setTarget(state, chasing.id)
			enter(state, "Catch", events)
			table.insert(events, { kind = "Catch", targetId = chasing.id, from = "Chase", to = "Catch" })
		end
		return events
	end

	if state.name == "Search" then
		if input.arrivedSearch then
			state.searchTime += dt
		end
		if state.sniffEnabled and not state.sniffChecked and state.searchTime >= cfg.SearchSniffAtSeconds then
			state.sniffChecked = true
			for _, kitten in input.kittens do
				if kitten.hidden and kitten.inSniffRange then
					state.sniffFound = kitten.id
					memoryOf(state, kitten.id).awareness = cfg.ChaseThreshold
					table.insert(events, { kind = "Flush", targetId = kitten.id, from = "Search", to = "Search" })
					break
				end
			end
		end
		if state.sniffFound and state.searchTime >= cfg.SearchSniffAtSeconds + cfg.SniffTelegraphSeconds then
			-- Same engagement: the chain lock does not eat the sniff punish.
			local slot = memoryOf(state, state.sniffFound)
			slot.lostFor = 0
			slot.perceivedFor = cfg.SwapHoldSeconds
			state.chain = 0
			beginChase(state.sniffFound, 0)
			return events
		end
		if state.searchTime >= state.searchDuration and state.sniffFound == nil then
			if state.targetId then
				memoryOf(state, state.targetId).awareness = cfg.PostSearchAwareness
			end
			state.returnLeft = 0
			enter(state, "Return", events)
		end
		return events
	end

	if state.name == "Return" then
		-- The walk back to the route is not interrupted. After a catch that is
		-- 6 s; after a search it ends as soon as the dog reaches a waypoint.
		if state.returnLeft <= 0 and input.arrivedStimulus then
			enter(state, "Patrol", events)
		end
		return events
	end

	-- Patrol, Suspicious, and Return can all be pulled by a meter or a noise.
	local loudest: Kitten? = nil
	local loudestScore = -1
	local hottest: Kitten? = nil
	local hottestScore = -1
	for _, kitten in input.kittens do
		local slot = memoryOf(state, kitten.id)
		if kitten.heard and not kitten.hidden and slot.awareness > loudestScore then
			loudest = kitten
			loudestScore = slot.awareness
		end
		if slot.awareness > hottestScore then
			hottest = kitten
			hottestScore = slot.awareness
		end
	end

	-- Return already left this function. Only patrol can still be interrupted.
	if state.name == "Patrol" then
		if loudest and not loudest.visible then
			setTarget(state, loudest.id)
			state.phase = "freeze"
			enter(state, "Suspicious", events)
			return events
		end
		if hottest and hottestScore >= cfg.SuspiciousThreshold then
			setTarget(state, hottest.id)
			state.phase = "freeze"
			enter(state, "Suspicious", events)
			return events
		end
	end

	if state.name == "Suspicious" then
		if hottest and hottest.id ~= state.targetId and hottestScore >= cfg.SuspiciousThreshold then
			local currentScore = if state.targetId then memoryOf(state, state.targetId).awareness else 0
			if hottestScore > currentScore then
				setTarget(state, hottest.id)
			end
		end
		local focus = kittenById(input.kittens, state.targetId)
		local focusScore = if focus then memoryOf(state, focus.id).awareness else 0
		if focus and focusScore >= cfg.ChaseThreshold and state.chain <= 0 then
			beginChase(focus.id, cfg.ChaseWindupSeconds)
			return events
		end

		state.phaseTime += dt
		if state.phase == "freeze" and state.phaseTime >= cfg.SuspiciousFreezeSeconds then
			state.phase = "approach"
			state.phaseTime = 0
		elseif state.phase == "approach" and input.arrivedStimulus then
			state.phase = "look"
			state.phaseTime = 0
		elseif
			state.phase == "look"
			and state.phaseTime >= cfg.SuspiciousLookSeconds
			and focusScore < cfg.SuspiciousThreshold
		then
			enter(state, "Patrol", events)
		end
	end

	return events
end

export type BonkResult = "landed" | "immune" | "ignored"

function DogSim.applyBonk(state: State, attackerId: string, cfg: DogConfig): BonkResult
	if state.name == "Catch" then
		return "ignored"
	end
	if state.name == "Dizzy" or state.immunity > 0 then
		return "immune"
	end
	state.resumeChase = state.name == "Chase"
	state.attackerId = attackerId
	if not state.resumeChase then
		setTarget(state, attackerId)
	end
	state.dizzy = cfg.DizzySeconds
	local events: { Event } = {}
	enter(state, "Dizzy", events)
	return "landed"
end

function DogSim.forget(state: State, id: string)
	state.memory[id] = nil
end

function DogSim.awareness(state: State, id: string): number
	local slot = state.memory[id]
	if not slot then
		return 0
	end
	return slot.awareness
end

return table.freeze(DogSim)
