--!strict
-- Placeholder guard dog. This pass patrols the tagged waypoints (pause, den
-- pause, head sweep, stuck teleport). Chase, hearing, and bonk reuse this
-- model. It is tagged GuardDog and Persistent so every client can see the
-- patrol from their pen.
-- https://create.roblox.com/docs/reference/engine/classes/PVInstance#PivotTo
-- https://create.roblox.com/docs/workspace/streaming

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local Tags = require(ReplicatedStorage.Shared.Tags)
local Billboard = require(script.Parent.Parent.Billboard)
local MapQuery = require(script.Parent.Parent.MapQuery)
local RenderPrep = require(script.Parent.Parent.RenderPrep)

local DogService = {}

local function standOn(part: BasePart): Vector3
	return Vector3.new(part.Position.X, part.Position.Y - part.Size.Y * 0.5, part.Position.Z)
end

local function flatLook(fromPos: Vector3, toward: Vector3): CFrame
	local target = Vector3.new(toward.X, fromPos.Y, toward.Z)
	if (target - fromPos).Magnitude < 0.2 then
		return CFrame.new(fromPos)
	end
	return CFrame.lookAt(fromPos, target)
end

local function addPart(
	model: Model,
	name: string,
	size: Vector3,
	localCFrame: CFrame,
	color: Color3,
	shape: Enum.PartType?
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = localCFrame
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		part.Shape = shape
	end
	RenderPrep.prepare(part)
	part.Parent = model
	return part
end

local function buildDog(): Model
	local model = Instance.new("Model")
	model.Name = "GuardDog"
	-- Always replicated. Players watch the patrol from their pen, which can be
	-- outside a tight streaming radius on a phone.
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent

	local fur = Color3.fromRGB(214, 164, 102)
	local dark = Color3.fromRGB(92, 62, 40)
	local legH = 12
	local body = addPart(model, "Body", Vector3.new(7, 6, 16), CFrame.new(0, legH + 3, 0), fur, nil)
	local head = addPart(model, "Head", Vector3.new(6.2, 6.2, 6.2), CFrame.new(0, legH + 6.2, -11), fur, nil)
	local snout = addPart(model, "Snout", Vector3.new(3.2, 2.6, 3.6), CFrame.new(0, legH + 4.6, -15.2), dark, nil)
	addPart(model, "Tail", Vector3.new(1.4, 1.4, 8), CFrame.new(0, legH + 5.2, 12), fur, nil)
	addPart(model, "EarL", Vector3.new(1.4, 2.6, 1.6), CFrame.new(-2, legH + 9.4, -11), dark, nil)
	addPart(model, "EarR", Vector3.new(1.4, 2.6, 1.6), CFrame.new(2, legH + 9.4, -11), dark, nil)
	addPart(model, "LegFL", Vector3.new(2, legH, 2), CFrame.new(-2.2, legH * 0.5, -5), dark, nil)
	addPart(model, "LegFR", Vector3.new(2, legH, 2), CFrame.new(2.2, legH * 0.5, -5), dark, nil)
	addPart(model, "LegBL", Vector3.new(2, legH, 2), CFrame.new(-2.2, legH * 0.5, 5), dark, nil)
	addPart(model, "LegBR", Vector3.new(2, legH, 2), CFrame.new(2.2, legH * 0.5, 5), dark, nil)
	addPart(
		model,
		"EyeL",
		Vector3.new(0.8, 0.8, 0.4),
		CFrame.new(-1.4, legH + 6.6, -14.1),
		Color3.fromRGB(240, 240, 245),
		Enum.PartType.Ball
	)
	addPart(
		model,
		"EyeR",
		Vector3.new(0.8, 0.8, 0.4),
		CFrame.new(1.4, legH + 6.6, -14.1),
		Color3.fromRGB(240, 240, 245),
		Enum.PartType.Ball
	)

	-- Vision ray and catch radius read these. Nose points along local -Z.
	local eyes = Instance.new("Attachment")
	eyes.Name = "Eyes"
	eyes.Position = Vector3.new(0, 0.4, -3.1)
	eyes.Parent = head

	local mouth = Instance.new("Attachment")
	mouth.Name = "Mouth"
	mouth.Position = Vector3.new(0, -0.2, -1.8)
	mouth.Parent = snout

	model.PrimaryPart = body
	-- Parts were authored with the feet at the origin, nose toward -Z.
	model.WorldPivot = CFrame.new()
	return model
end

local function greyboxFolder(): Instance?
	local tagged = CollectionService:GetTagged(Tags.DevGreybox)
	return tagged[1]
end

local function denWaypointIndex(waypoints: { BasePart }): number
	for index, waypoint in waypoints do
		if waypoint:GetAttribute(Attributes.IsDen) == true then
			return index
		end
	end
	local dens = MapQuery.parts(Tags.DogDen)
	local den = dens[1]
	if not den then
		return 1
	end
	local bestIndex = 1
	local best = math.huge
	for index, waypoint in waypoints do
		local distance = (waypoint.Position - den.Position).Magnitude
		if distance < best then
			best = distance
			bestIndex = index
		end
	end
	return bestIndex
end

function DogService.start()
	local waypoints = MapQuery.sortedParts(Tags.DogWaypoint, Attributes.Order)
	if #waypoints == 0 then
		warn(`{Config.LogPrefix}[Server] No DogWaypoint parts; the dog will not patrol`)
		return
	end

	local spawns = MapQuery.parts(Tags.DogSpawn)
	local spawnPart = spawns[1]
	local origin = if spawnPart then standOn(spawnPart) else standOn(waypoints[1])
	local nextPoint = standOn(waypoints[math.min(2, #waypoints)])

	local dog = buildDog()
	dog:PivotTo(flatLook(origin, nextPoint))
	local folder = greyboxFolder()
	dog.Parent = folder or workspace
	CollectionService:AddTag(dog, Tags.GuardDog)

	local stateLabel: TextLabel? = nil
	if Config.Dev.ShowDogStateBillboard then
		local head = dog:FindFirstChild("Head")
		local adornee: BasePart? = if head and head:IsA("BasePart") then head else dog.PrimaryPart
		if adornee then
			stateLabel = Billboard.label(adornee, "DogState", "Patrol", {
				size = UDim2.fromOffset(140, 40),
				offset = Vector3.new(0, 5, 0),
				maxDistance = 200,
				textColor = Color3.fromRGB(255, 244, 210),
			})
		end
	end

	local denIndex = denWaypointIndex(waypoints)
	local targetIndex = 1
	local bestDist = math.huge
	for index, waypoint in waypoints do
		local distance = (standOn(waypoint) - origin).Magnitude
		if distance < bestDist then
			bestDist = distance
			targetIndex = index
		end
	end
	if bestDist <= Config.Dog.ArriveDistance then
		targetIndex = (targetIndex % #waypoints) + 1
	end

	local pauseUntil = 0
	local pauseBase: CFrame? = nil
	local stuckTime = 0
	local lastDistance = math.huge

	local route = 0
	for index, waypoint in waypoints do
		local ahead = waypoints[(index % #waypoints) + 1]
		route += (standOn(waypoint) - standOn(ahead)).Magnitude
	end
	print(
		`{Config.LogPrefix}[Server] Dog patrolling {#waypoints} waypoints, route {string.format("%.0f", route)} studs`
	)

	RunService.Heartbeat:Connect(function(dt: number)
		local target = waypoints[targetIndex]
		if not target then
			return
		end
		local feet = dog:GetPivot().Position
		local goal = standOn(target)

		if pauseBase and os.clock() < pauseUntil then
			local sweep = math.sin(os.clock() * 1.5) * math.rad(Config.Dog.HeadSweepDegrees)
			dog:PivotTo(pauseBase * CFrame.Angles(0, sweep, 0))
			return
		end
		pauseBase = nil

		local offset = Vector3.new(goal.X - feet.X, 0, goal.Z - feet.Z)
		local distance = offset.Magnitude
		if distance <= Config.Dog.ArriveDistance then
			local duration = if targetIndex == denIndex
				then Config.Dog.DenPauseSeconds
				else Config.Dog.WaypointPauseSeconds
			local upcoming = waypoints[(targetIndex % #waypoints) + 1]
			local face = if upcoming then standOn(upcoming) else goal + Vector3.new(0, 0, -1)
			pauseBase = flatLook(Vector3.new(goal.X, feet.Y, goal.Z), face)
			pauseUntil = os.clock() + duration
			dog:PivotTo(pauseBase)
			targetIndex = (targetIndex % #waypoints) + 1
			stuckTime = 0
			lastDistance = math.huge
			return
		end

		if distance < lastDistance - 0.4 then
			lastDistance = distance
			stuckTime = 0
		else
			stuckTime += dt
			if stuckTime >= Config.Dog.StuckSeconds then
				dog:PivotTo(CFrame.new(goal.X, feet.Y, goal.Z))
				stuckTime = 0
				lastDistance = math.huge
				warn(
					`{Config.LogPrefix}[Server] Dog was stuck; moved it to waypoint {target:GetAttribute(
						Attributes.Order
					)}`
				)
				return
			end
		end

		local speed = Config.Dog.Speed.Patrol
		local stepDistance = math.min(distance, speed * dt)
		local direction = if distance > 0.05 then offset.Unit else Vector3.zero
		local nextFeet = Vector3.new(feet.X, goal.Y, feet.Z) + direction * stepDistance
		if direction.Magnitude > 0 then
			dog:PivotTo(flatLook(nextFeet, nextFeet + direction))
		end
		if stateLabel and stateLabel.Text ~= "Patrol" then
			stateLabel.Text = "Patrol"
		end
	end)
end

return table.freeze(DogService)
