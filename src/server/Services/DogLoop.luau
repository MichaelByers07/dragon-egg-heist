--!strict
-- Drives the guard dog from DogSim: perception, movement, catch, and flush.
-- Catch distance is horizontal from the head (design.md 5.8). Awareness
-- distance is horizontal from the dog's feet.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local DogGait = require(ReplicatedStorage.Shared.Logic.DogGait)
local DogReach = require(ReplicatedStorage.Shared.Logic.DogReach)
local DogSim = require(ReplicatedStorage.Shared.Logic.DogSim)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Tags = require(ReplicatedStorage.Shared.Tags)
local Character = require(script.Parent.Parent.Character)
local HideSession = require(script.Parent.Parent.HideSession)
local MapQuery = require(script.Parent.Parent.MapQuery)
local SensePulse = require(script.Parent.Parent.SensePulse)
local Telemetry = require(script.Parent.Parent.Telemetry)
local EggService = require(script.Parent.EggService)
local MovementService = require(script.Parent.MovementService)
local ProfileService = require(script.Parent.ProfileService)

local DogLoop = {}

local dogCfg: DogSim.DogConfig = {
	FillPerSecond = Config.Dog.FillPerSecond,
	DistanceFullStuds = Config.Dog.DistanceFullStuds,
	DistanceFullMultiplier = Config.Dog.DistanceFullMultiplier,
	DistanceFarStuds = Config.Dog.DistanceFarStuds,
	DistanceFarMultiplier = Config.Dog.DistanceFarMultiplier,
	SuspiciousThreshold = Config.Dog.SuspiciousThreshold,
	ChaseThreshold = Config.Dog.ChaseThreshold,
	DecayPerSecond = Config.Dog.DecayPerSecond,
	DecayDelaySeconds = Config.Dog.DecayDelaySeconds,
	PostSearchAwareness = Config.Dog.PostSearchAwareness,
	StanceMultiplier = Config.Dog.StanceMultiplier,
	CarryAwarenessMultiplier = Config.Dog.CarryAwarenessMultiplier,
	Hearing = { AwarenessPerSecond = Config.Dog.Hearing.AwarenessPerSecond },
	TrampleGraceSeconds = Config.Dog.TrampleGraceSeconds,
	SwapHoldSeconds = Config.Dog.SwapHoldSeconds,
	ChaseChainCooldownSeconds = Config.Dog.ChaseChainCooldownSeconds,
	SuspiciousFreezeSeconds = Config.Dog.SuspiciousFreezeSeconds,
	SuspiciousLookSeconds = Config.Dog.SuspiciousLookSeconds,
	ChaseWindupSeconds = Config.Dog.ChaseWindupSeconds,
	SearchLookSeconds = Config.Dog.SearchLookSeconds,
	SearchSniffAtSeconds = Config.Dog.SearchSniffAtSeconds,
	SniffTelegraphSeconds = Config.Dog.SniffTelegraphSeconds,
	GateSearchSeconds = Config.Dog.GateSearchSeconds,
	LoseTrackSeconds = Config.Dog.LoseTrackSeconds,
	CatchRadius = Config.Dog.CatchRadius,
	CatchScruffSeconds = Config.Dog.CatchScruffSeconds,
	ReturnAfterCatchSeconds = Config.Dog.ReturnAfterCatchSeconds,
	DizzySeconds = Config.Bonk.DizzySeconds,
	ImmunitySeconds = Config.Bonk.ImmunitySeconds,
	WarySeconds = Config.Bonk.WarySeconds,
	WaryFillMultiplier = Config.Bonk.WaryFillMultiplier,
	SuspiciousAwareness = Config.Bonk.SuspiciousAwareness,
}

local state: DogSim.State? = nil
local seen: { [Player]: boolean } = {}
local tossToken: { [Player]: number } = {}
local falling: { [Player]: boolean } = {}

local function playerById(id: string?): Player?
	if id == nil then
		return nil
	end
	for _, player in Players:GetPlayers() do
		if tostring(player.UserId) == id then
			return player
		end
	end
	return nil
end

function DogLoop.sees(player: Player): boolean
	return seen[player] == true
end

function DogLoop.bonk(player: Player): DogSim.BonkResult
	local brain = state
	if not brain then
		return "ignored"
	end
	return DogSim.applyBonk(brain, tostring(player.UserId), dogCfg)
end

function DogLoop.stateName(): string
	local brain = state
	return if brain then brain.name else "Patrol"
end

local function attachment(dog: Model, name: string): Attachment?
	local found = dog:FindFirstChild(name, true)
	if found and found:IsA("Attachment") then
		return found
	end
	return nil
end

-- design.md 5.8. The Head part wins; an attachment named Head on that part
-- is the rigged point. Mouth is not a catch origin.
local function headPosition(dog: Model): Vector3
	local head = dog:FindFirstChild("Head", true)
	if head and head:IsA("BasePart") then
		local mark = head:FindFirstChild("Head")
		if mark and mark:IsA("Attachment") then
			return mark.WorldPosition
		end
		return head.Position
	end
	local mark = attachment(dog, "Head")
	if mark then
		return mark.WorldPosition
	end
	return dog:GetPivot().Position
end

local function mouthPosition(dog: Model): Vector3
	local mouth = attachment(dog, "Mouth")
	if mouth then
		return mouth.WorldPosition
	end
	return dog:GetPivot().Position
end

type LegRest = { part: BasePart, rest: CFrame, sign: number }

local gaitLegs: { LegRest } = {}
local gaitPhase = 0

local function bindGait(dog: Model)
	table.clear(gaitLegs)
	gaitPhase = 0
	local pivot = dog:GetPivot()
	for _, name in { "LegFL", "LegFR", "LegBL", "LegBR" } do
		local part = dog:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			local sign = if name == "LegFL" or name == "LegBR" then 1 else -1
			table.insert(gaitLegs, { part = part, rest = pivot:ToObjectSpace(part.CFrame), sign = sign })
		end
	end
end

-- design.md 5.8. A playing track gets AdjustSpeed(velocity / authored stride).
-- The part placeholder has no track, so its legs swing at that same rate.
local function applyGait(dog: Model, speed: number, dt: number)
	local rate = DogGait.playback(speed, Config.Dog.AuthoredStrideSpeed)
	local playing = false
	local animator = dog:FindFirstChildWhichIsA("Animator", true)
	if animator and animator:IsA("Animator") then
		local tracks = animator:GetPlayingAnimationTracks()
		if #tracks > 0 then
			playing = true
			for _, track in tracks do
				track:AdjustSpeed(rate)
			end
		end
	end
	if rate <= 0 then
		gaitPhase = 0
	else
		gaitPhase += rate * dt
	end
	if playing then
		return
	end
	local swing = if rate <= 0 then 0 else math.sin(gaitPhase * math.pi * 2) * math.rad(25)
	local pivot = dog:GetPivot()
	for _, leg in gaitLegs do
		if leg.part.Parent then
			leg.part.CFrame = pivot * leg.rest * CFrame.Angles(leg.sign * swing, 0, 0)
		end
	end
end

local function flatLook(fromPos: Vector3, toward: Vector3): CFrame
	local flat = Vector3.new(toward.X - fromPos.X, 0, toward.Z - fromPos.Z)
	if flat.Magnitude < 0.05 then
		return CFrame.new(fromPos)
	end
	return CFrame.lookAt(fromPos, fromPos + flat)
end

local function inside(part: BasePart, worldPos: Vector3): boolean
	local localPos = part.CFrame:PointToObjectSpace(worldPos)
	local half = part.Size * 0.5 + Vector3.new(1, 2, 1)
	return math.abs(localPos.X) <= half.X and math.abs(localPos.Y) <= half.Y and math.abs(localPos.Z) <= half.Z
end

local function ownGate(player: Player): BasePart?
	local penId = MapQuery.numberAttribute(player, Attributes.PenId)
	if penId == nil then
		return nil
	end
	for _, gate in MapQuery.parts(Tags.HomeGate) do
		if MapQuery.numberAttribute(gate, Attributes.PenId) == penId then
			return gate
		end
	end
	return nil
end

local function hearingRadius(player: Player, root: BasePart, stance: DogSim.Stance): number
	local vertical = root.AssemblyLinearVelocity.Y
	if vertical < -25 then
		falling[player] = true
	elseif falling[player] and vertical > -3 then
		falling[player] = false
		SensePulse.pulse(player, Config.Dog.Hearing.Radius.Land, Config.Dog.Hearing.PulseSeconds)
	end
	local pulse = SensePulse.radius(player)
	if pulse > 0 then
		return pulse
	end
	if player:GetAttribute(Attributes.IsHidden) == true then
		return 0
	end
	local radii = Config.Dog.Hearing.Radius
	local carried = player:GetAttribute(Attributes.CarriedEggTier)
	local carrying = type(carried) == "string" and carried ~= ""
	if stance == "Still" then
		return radii.Still
	elseif stance == "Sneak" then
		return if carrying then radii.CarrySneak else radii.Sneak
	elseif stance == "Sprint" then
		return radii.Sprint
	end
	return if carrying then radii.CarryWalk else radii.Walk
end

local function blocked(origin: Vector3, target: Vector3, params: RaycastParams): boolean
	local delta = target - origin
	if delta.Magnitude < 0.2 then
		return false
	end
	local hit = workspace:Raycast(origin, delta, params)
	if not hit then
		return false
	end
	local inst: Instance? = hit.Instance
	while inst and inst ~= workspace do
		if CollectionService:HasTag(inst, Tags.DogSightBlocker) or CollectionService:HasTag(inst, Tags.HideSpot) then
			return true
		end
		inst = inst.Parent
	end
	return false
end

local function clampLeash(goal: Vector3, den: Vector3): Vector3
	local flat = Vector3.new(goal.X - den.X, 0, goal.Z - den.Z)
	if flat.Magnitude <= Config.Dog.LeashDistance or flat.Magnitude < 0.05 then
		return goal
	end
	local pulled = flat.Unit * Config.Dog.LeashDistance
	return Vector3.new(den.X + pulled.X, goal.Y, den.Z + pulled.Z)
end

local function alertFor(player: Player, brain: DogSim.State): string
	if brain.targetId == tostring(player.UserId) then
		return brain.name
	end
	if brain.name == "Chase" or brain.name == "Suspicious" or brain.name == "Catch" then
		return "Patrol"
	end
	return brain.name
end

local function writeAlert(player: Player, brain: DogSim.State)
	local alert = alertFor(player, brain)
	if player:GetAttribute(Attributes.DogAlert) ~= alert then
		player:SetAttribute(Attributes.DogAlert, alert)
	end
	local awareness = math.floor(DogSim.awareness(brain, tostring(player.UserId)) + 0.5)
	if player:GetAttribute(Attributes.DogAwareness) ~= awareness then
		player:SetAttribute(Attributes.DogAwareness, awareness)
	end
end

local function toss(player: Player, dog: Model)
	local token = (tossToken[player] or 0) + 1
	tossToken[player] = token
	local root = Character.root(player)
	player:SetAttribute(Attributes.IsStunned, true)
	if not root then
		task.delay(Config.Dog.StunSeconds, function()
			if tossToken[player] == token then
				player:SetAttribute(Attributes.IsStunned, false)
			end
		end)
		return
	end
	-- The owning client would ignore a server CFrame write. Take the root for
	-- the toss, then give it back.
	-- https://create.roblox.com/docs/reference/engine/classes/BasePart#SetNetworkOwner
	Character.setNetworkOwner(root, nil)
	local humanoid = root.Parent and root.Parent:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.PlatformStand = true
	end
	local pads = MapQuery.parts(Tags.NestEntrance)
	local pad = pads[1]
	local hip = if humanoid then humanoid.HipHeight + root.Size.Y * 0.5 else 3
	local finish: Vector3
	if pad then
		finish = Vector3.new(pad.Position.X, pad.Position.Y + pad.Size.Y * 0.5 + hip, pad.Position.Z)
	elseif dog.Parent then
		local away = dog:GetPivot().LookVector
		local flat = Vector3.new(away.X, 0, away.Z)
		if flat.Magnitude < 0.05 then
			flat = Vector3.new(0, 0, 1)
		end
		local dropped = dog:GetPivot().Position + flat.Unit * Config.Dog.TossMinDistance
		finish = Vector3.new(dropped.X, root.Position.Y, dropped.Z)
	else
		finish = root.Position
	end
	task.spawn(function()
		-- design.md 5.8. Mouth radius only places the kitten. It never decides the catch.
		local from = root.Position
		local gap = (from - mouthPosition(dog)).Magnitude
		if gap <= Config.Dog.MouthRadius then
			if tossToken[player] ~= token or root.Parent == nil then
				if root.Parent == nil then
					player:SetAttribute(Attributes.IsStunned, false)
				end
				return
			end
			root.CFrame = CFrame.new(mouthPosition(dog))
			root.AssemblyLinearVelocity = Vector3.zero
		else
			local pullElapsed = 0
			while pullElapsed < Config.Dog.MouthPullSeconds do
				if tossToken[player] ~= token then
					return
				end
				if root.Parent == nil then
					player:SetAttribute(Attributes.IsStunned, false)
					return
				end
				local step = RunService.Heartbeat:Wait()
				pullElapsed += step
				local alpha = math.clamp(pullElapsed / Config.Dog.MouthPullSeconds, 0, 1)
				root.CFrame = CFrame.new(from:Lerp(mouthPosition(dog), alpha))
				root.AssemblyLinearVelocity = Vector3.zero
			end
		end
		if tossToken[player] ~= token then
			return
		end
		local start = root.Position
		local elapsed = 0
		while elapsed < Config.Dog.TossSeconds do
			if tossToken[player] ~= token then
				return
			end
			if root.Parent == nil then
				player:SetAttribute(Attributes.IsStunned, false)
				return
			end
			local step = RunService.Heartbeat:Wait()
			elapsed += step
			local alpha = math.clamp(elapsed / Config.Dog.TossSeconds, 0, 1)
			local flatPos = start:Lerp(finish, alpha)
			local height = math.sin(alpha * math.pi) * Config.Dog.TossArcHeight
			root.CFrame = CFrame.new(flatPos + Vector3.new(0, height, 0))
			root.AssemblyLinearVelocity = Vector3.zero
		end
		task.wait(Config.Dog.StunSeconds)
		if tossToken[player] ~= token then
			return
		end
		if root.Parent == nil then
			player:SetAttribute(Attributes.IsStunned, false)
			return
		end
		root.CFrame = CFrame.new(finish)
		root.AssemblyLinearVelocity = Vector3.zero
		if humanoid and humanoid.Parent then
			humanoid.PlatformStand = false
		end
		player:SetAttribute(Attributes.IsStunned, false)
		Character.setNetworkOwner(root, player)
	end)
end

local function flush(player: Player)
	local spot = HideSession.get(player)
	player:SetAttribute(Attributes.IsHidden, false)
	HideSession.clear(player)
	local root = Character.root(player)
	if not spot or not root then
		if root then
			Character.setNetworkOwner(root, player)
		end
		return
	end
	local exit = spot:FindFirstChild("Exit")
	if exit and exit:IsA("Attachment") then
		Character.setNetworkOwner(root, nil)
		root.CFrame = CFrame.new(exit.WorldPosition + Vector3.new(0, 3, 0))
		root.AssemblyLinearVelocity = Vector3.zero
		MovementService.place(player, root)
	end
	Character.setNetworkOwner(root, player)
end

local function onCatch(player: Player, dog: Model)
	local tier = EggService.carriedTier(player)
	EggService.returnCarried(player)
	ProfileService.noteCatch(player)
	Remotes.get("Caught"):FireClient(player, tier, Config.Dog.StunSeconds)
	Telemetry.tier("caught", player, tier)
	local headPos = headPosition(dog)
	local look = dog:GetPivot().LookVector
	local flatLookVector = Vector3.new(look.X, 0, look.Z)
	if flatLookVector.Magnitude > 0.05 then
		flatLookVector = flatLookVector.Unit
	end
	for _, other in Players:GetPlayers() do
		if other ~= player then
			local root = Character.root(other)
			if root then
				local toOther = Vector3.new(root.Position.X - headPos.X, 0, root.Position.Z - headPos.Z)
				local inFront = DogReach.inFront(flatLookVector.X, flatLookVector.Z, toOther.X, toOther.Z)
				if inFront and toOther.Magnitude <= Config.Dog.CatchRadius then
					local otherTier = EggService.carriedTier(other)
					Telemetry.tier("collateral_catch", other, otherTier)
				end
			end
		end
	end
	toss(player, dog)
end

function DogLoop.start(dog: Model, waypoints: { BasePart }, denIndex: number, stateLabel: TextLabel?)
	state = DogSim.initial()
	bindGait(dog)
	local lastFeet: Vector3? = nil
	Players.PlayerRemoving:Connect(function(player: Player)
		seen[player] = nil
		tossToken[player] = nil
		falling[player] = nil
		SensePulse.clear(player)
		local brain = state
		if brain then
			DogSim.forget(brain, tostring(player.UserId))
		end
	end)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude

	local denPart = MapQuery.parts(Tags.DogDen)[1]
	local den = if denPart then denPart.Position else dog:GetPivot().Position

	local function standOn(part: BasePart): Vector3
		return part.Position - Vector3.new(0, part.Size.Y * 0.5, 0)
	end

	local targetIndex = 1
	local best = math.huge
	local origin = dog:GetPivot().Position
	for index, waypoint in waypoints do
		local distance = Character.flatDistance(standOn(waypoint), origin)
		if distance < best then
			best = distance
			targetIndex = index
		end
	end
	if best <= Config.Dog.ArriveDistance then
		targetIndex = (targetIndex % #waypoints) + 1
	end

	local pauseUntil = 0
	local pauseBase: CFrame? = nil
	local stuckTime = 0
	local lastDistance = math.huge
	local searchAnchor: Vector3? = nil
	local dogReport = 0
	local nestReport = 0

	local function setBillboard(text: string)
		if not stateLabel then
			return
		end
		stateLabel.Text = text
		local gui = stateLabel.Parent
		if gui and gui:IsA("BillboardGui") then
			gui.Enabled = text ~= ""
		end
	end

	local function moveToward(goal: Vector3, speed: number, dt: number): number
		local feet = dog:GetPivot().Position
		local offset = Vector3.new(goal.X - feet.X, 0, goal.Z - feet.Z)
		local distance = offset.Magnitude
		if speed <= 0 or distance < 0.05 then
			if distance >= 0.05 then
				dog:PivotTo(flatLook(feet, goal))
			end
			return distance
		end
		local step = math.min(distance, speed * dt)
		local nextFeet = Vector3.new(feet.X, feet.Y, feet.Z) + offset.Unit * step
		dog:PivotTo(flatLook(nextFeet, nextFeet + offset))
		return distance - step
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		seen[player] = nil
		falling[player] = nil
		tossToken[player] = (tossToken[player] or 0) + 1
	end)

	local heartbeat: RBXScriptConnection
	heartbeat = RunService.Heartbeat:Connect(function(dt: number)
		-- DevGreybox (or the dog) can be removed when a real map takes over.
		if dog.Parent == nil then
			heartbeat:Disconnect()
			state = nil
			return
		end
		local brain = state
		if not brain then
			return
		end
		local exclude: { Instance } = { dog }
		for _, player in Players:GetPlayers() do
			if player.Character then
				table.insert(exclude, player.Character)
			end
		end
		params.FilterDescendantsInstances = exclude

		local feet = dog:GetPivot().Position
		local look = dog:GetPivot().LookVector
		local flatFace = Vector3.new(look.X, 0, look.Z)
		if flatFace.Magnitude > 0.05 then
			flatFace = flatFace.Unit
		else
			flatFace = Vector3.new(0, 0, -1)
		end
		local eyesAtt = attachment(dog, "Eyes")
		local eyes = if eyesAtt then eyesAtt.WorldPosition else feet + Vector3.new(0, Config.Dog.SightHeight, 0)
		local headPos = headPosition(dog)

		local kittens: { DogSim.Kitten } = {}
		for _, player in Players:GetPlayers() do
			local root = Character.root(player)
			if root then
				local hidden = player:GetAttribute(Attributes.IsHidden) == true
				local moveMode = player:GetAttribute(Attributes.MoveMode)
				local flatSpeed = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
				local stance: DogSim.Stance
				if moveMode == "Sprint" then
					stance = "Sprint"
				elseif moveMode == "Sneak" then
					stance = "Sneak"
				elseif flatSpeed < 1.5 then
					stance = "Still"
				else
					stance = "Walk"
				end
				local feetDistance = Character.flatDistance(feet, root.Position)
				local toHead = Vector3.new(root.Position.X - headPos.X, 0, root.Position.Z - headPos.Z)
				local headDistance = toHead.Magnitude
				local wall = blocked(eyes, root.Position, params)
				local toPlayer = Vector3.new(root.Position.X - feet.X, 0, root.Position.Z - feet.Z)
				local inCone = false
				if toPlayer.Magnitude > 0.05 and toPlayer.Magnitude <= Config.Dog.VisionRange then
					local angle = math.deg(math.acos(math.clamp(flatFace:Dot(toPlayer.Unit), -1, 1)))
					inCone = angle <= Config.Dog.VisionConeDegrees * 0.5
				end
				local near = feetDistance <= Config.Dog.NearSense and not wall and not hidden
				local visible = not hidden and not wall and (inCone or near)
				seen[player] = visible
				local radius = hearingRadius(player, root, stance)
				if wall then
					radius *= Config.Dog.Hearing.WallRadiusMultiplier
				end
				local heard = not hidden and radius > 0 and feetDistance <= radius
				local gate = ownGate(player)
				local carriedAttr = player:GetAttribute(Attributes.CarriedEggTier)
				local carrying = type(carriedAttr) == "string" and carriedAttr ~= ""
				-- design.md 5.8. Front 180 degrees from the head, not the vision cone.
				local inFrontOfHead = DogReach.inFront(flatFace.X, flatFace.Z, toHead.X, toHead.Z)
				table.insert(kittens, {
					id = tostring(player.UserId),
					visible = visible,
					heard = heard,
					distance = feetDistance,
					catchDistance = headDistance,
					inFrontHalf = inFrontOfHead,
					inNearSense = near,
					inHomeGate = gate ~= nil and inside(gate, root.Position),
					hidden = hidden,
					inSniffRange = hidden and feetDistance <= Config.Dog.SniffRadius,
					stance = stance,
					carrying = carrying,
					mercy = ProfileService.mercy(player),
				})
			else
				seen[player] = false
			end
		end

		local goalForArrive = feet
		if brain.name == "Search" then
			if searchAnchor == nil then
				local target = playerById(brain.targetId)
				local root = if target then Character.root(target) else nil
				searchAnchor = if root then root.Position else feet
			end
			goalForArrive = searchAnchor or feet
		else
			searchAnchor = nil
		end
		if brain.name == "Suspicious" or brain.name == "Chase" then
			local target = playerById(brain.targetId)
			local root = if target then Character.root(target) else nil
			if root then
				goalForArrive = root.Position
			end
		end
		if brain.name == "Return" or brain.name == "Patrol" then
			local waypoint = waypoints[if brain.name == "Return" then denIndex else targetIndex]
			if waypoint then
				goalForArrive = standOn(waypoint)
			end
		end
		local clamped = clampLeash(goalForArrive, den)
		local arrived = Character.flatDistance(feet, clamped) <= Config.Dog.ArriveDistance

		-- design.md 5.8. Catch is checked every Heartbeat, well above 30 Hz.
		local events = DogSim.step(brain, dt, {
			kittens = kittens,
			arrivedStimulus = arrived,
			arrivedSearch = brain.name == "Search" and arrived,
		}, dogCfg)

		for _, event in events do
			if event.kind == "Catch" then
				local target = playerById(event.targetId)
				if target then
					onCatch(target, dog)
				end
			elseif event.kind == "Flush" then
				local target = playerById(event.targetId)
				if target then
					flush(target)
				end
			end
		end

		for _, player in Players:GetPlayers() do
			writeAlert(player, brain)
		end

		local telegraph = ""
		if brain.name == "Suspicious" then
			telegraph = "?"
		elseif brain.name == "Chase" then
			telegraph = "!"
		elseif brain.name == "Dizzy" then
			telegraph = "*"
		elseif brain.name == "Search" then
			telegraph = "..."
		end
		if Config.Dev.ShowDogStateBillboard then
			setBillboard(if telegraph ~= "" then `{brain.name} {telegraph}` else brain.name)
		else
			setBillboard(telegraph)
		end

		local speed = 0
		if brain.name == "Patrol" then
			speed = Config.Dog.Speed.Patrol
		elseif brain.name == "Suspicious" and brain.phase == "approach" then
			speed = Config.Dog.Speed.Suspicious
		elseif brain.name == "Chase" and brain.windup <= 0 then
			speed = Config.Dog.Speed.Chase
		elseif brain.name == "Search" and not arrived then
			speed = Config.Dog.Speed.Search
		elseif brain.name == "Return" then
			speed = Config.Dog.Speed.Return
		end

		if brain.name == "Patrol" then
			local waypoint = waypoints[targetIndex]
			if waypoint then
				local goal = clampLeash(standOn(waypoint), den)
				if pauseBase and os.clock() < pauseUntil then
					local sweep = math.sin(os.clock() * 1.5) * math.rad(Config.Dog.HeadSweepDegrees)
					dog:PivotTo(pauseBase * CFrame.Angles(0, sweep, 0))
				else
					pauseBase = nil
					local remaining = moveToward(goal, speed, dt)
					if remaining <= Config.Dog.ArriveDistance then
						local duration = if targetIndex == denIndex
							then Config.Dog.DenPauseSeconds
							else Config.Dog.WaypointPauseSeconds
						local upcoming = waypoints[(targetIndex % #waypoints) + 1]
						local face = if upcoming then standOn(upcoming) else goal
						local paused = flatLook(Vector3.new(goal.X, dog:GetPivot().Position.Y, goal.Z), face)
						pauseBase = paused
						pauseUntil = os.clock() + duration
						dog:PivotTo(paused)
						targetIndex = (targetIndex % #waypoints) + 1
						stuckTime = 0
						lastDistance = math.huge
					elseif remaining < lastDistance - 0.4 then
						lastDistance = remaining
						stuckTime = 0
					else
						stuckTime += dt
						if stuckTime >= Config.Dog.StuckSeconds then
							dog:PivotTo(CFrame.new(goal.X, dog:GetPivot().Position.Y, goal.Z))
							stuckTime = 0
							lastDistance = math.huge
						end
					end
				end
			end
		else
			pauseBase = nil
			pauseUntil = 0
			if brain.name == "Dizzy" then
				local wobble = math.sin(os.clock() * 10) * math.rad(18)
				dog:PivotTo(CFrame.new(feet) * CFrame.Angles(0, wobble, math.rad(8)))
			elseif speed > 0 then
				local remaining = moveToward(clamped, speed, dt)
				if remaining < lastDistance - 0.4 then
					lastDistance = remaining
					stuckTime = 0
				else
					stuckTime += dt
					if stuckTime >= Config.Dog.StuckSeconds then
						dog:PivotTo(CFrame.new(clamped.X, feet.Y, clamped.Z))
						stuckTime = 0
						lastDistance = math.huge
					end
				end
			else
				moveToward(clamped, 0, dt)
			end
		end

		dogReport += dt
		nestReport += dt
		if dogReport >= Config.Telemetry.DogStateIntervalSeconds then
			dogReport = 0
			Telemetry.line(`dog_state state={brain.name}`)
		end
		if nestReport >= Config.Telemetry.NestIntervalSeconds then
			nestReport = 0
			local count = 0
			for _, player in Players:GetPlayers() do
				local root = Character.root(player)
				if root and Character.flatDistance(root.Position, den) <= Config.Dog.LeashDistance then
					count += 1
				end
			end
			Telemetry.line(`players_in_nest count={count}`)
		end

		local nowFeet = dog:GetPivot().Position
		local traveled = 0
		if lastFeet and dt > 1e-4 then
			traveled = Character.flatDistance(lastFeet, nowFeet) / dt
		end
		lastFeet = nowFeet
		applyGait(dog, traveled, dt)
	end)
end

return table.freeze(DogLoop)
