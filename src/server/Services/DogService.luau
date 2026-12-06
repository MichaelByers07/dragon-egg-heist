--!strict
-- Placeholder guard dog. The model is tagged GuardDog and Persistent so every
-- client can see it from their pen. DogLoop runs patrol, chase, and catch.
-- https://create.roblox.com/docs/reference/engine/classes/PVInstance#PivotTo
-- https://create.roblox.com/docs/workspace/streaming

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local Tags = require(ReplicatedStorage.Shared.Tags)
local Billboard = require(script.Parent.Parent.Billboard)
local MapQuery = require(script.Parent.Parent.MapQuery)
local MapReady = require(script.Parent.Parent.MapReady)
local RenderPrep = require(script.Parent.Parent.RenderPrep)
local DogLoop = require(script.Parent.DogLoop)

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

	-- Vision ray reads Eyes. Catch reads the Head attachment (the Head part if it is missing).
	-- Mouth is the cosmetic pull after a catch. Nose points along local -Z.
	local headMark = Instance.new("Attachment")
	headMark.Name = "Head"
	headMark.Parent = head

	local eyes = Instance.new("Attachment")
	eyes.Name = "Eyes"
	eyes.Position = Vector3.new(0, 0.4, -3.1)
	eyes.Parent = head

	local mouth = Instance.new("Attachment")
	mouth.Name = "Mouth"
	mouth.Position = Vector3.new(0, -0.2, -1.8)
	mouth.Parent = snout

	model.PrimaryPart = body
	-- Parts were authored with the feet at the origin and a 12-stud shoulder, nose toward -Z.
	model.WorldPivot = CFrame.new()
	-- https://create.roblox.com/docs/reference/engine/classes/Model#ScaleTo
	model:ScaleTo(Config.Dog.ShoulderHeight / 12)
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
	MapReady.waitFor(Tags.DogWaypoint)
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
	local route = 0
	for index, waypoint in waypoints do
		local ahead = waypoints[(index % #waypoints) + 1]
		route += (standOn(waypoint) - standOn(ahead)).Magnitude
	end
	print(
		`{Config.LogPrefix}[Server] Dog patrolling {#waypoints} waypoints, route {string.format("%.0f", route)} studs`
	)

	DogLoop.start(dog, waypoints, denIndex, stateLabel)
end

function DogService.sees(player: Player): boolean
	return DogLoop.sees(player)
end

function DogService.bonk(player: Player): string
	return DogLoop.bonk(player)
end

return table.freeze(DogService)
