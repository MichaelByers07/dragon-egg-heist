--!strict
-- Temporary arena so Michael can press Play before the real map exists.
-- Delete this service (and the DevGreybox folder it creates) when the map
-- builder's geometry is in the place. Gameplay never looks it up by path:
-- every piece is tagged, same as the real map.
--
-- The shell model is Persistent so the floor cannot stream out from under
-- the character. Egg and pen models are Atomic so each one streams as a unit.
-- https://create.roblox.com/docs/workspace/streaming
-- https://create.roblox.com/docs/reference/engine/enums/ModelStreamingMode

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local Tags = require(ReplicatedStorage.Shared.Tags)
local Types = require(ReplicatedStorage.Shared.Types)
local RenderPrep = require(script.Parent.Parent.RenderPrep)

type TierName = Types.TierName

local GreyboxService = {}

local started = false

local SURFACE = Config.Greybox.SurfaceY
local ENTRANCE = Vector3.new(Config.Greybox.EntranceX, SURFACE, Config.Greybox.EntranceZ)
local DEN = Vector3.new(Config.Greybox.DenX, SURFACE, Config.Greybox.DenZ)

-- Patrol loop around the den. Length is printed at runtime; the shape is tuned
-- to land near Config.Dog.RouteLengthTarget (about 260 studs) without sitting
-- on an egg pedestal.
local WAYPOINTS: { { number } } = {
	{ 0, 0, 1 },
	{ 40, 25, 0 },
	{ 48, 56, 0 },
	{ 0, 68, 0 },
	{ -48, 56, 0 },
	{ -40, 25, 0 },
}

-- Lateral offset from the entrance, path length comes from the tier config.
-- Counts: 5 Common, 3 Uncommon, 1 Rare, 1 Epic.
local EGG_LAYOUT: { { tier: TierName, x: number } } = {
	{ tier = "Common", x = -16 },
	{ tier = "Common", x = -8 },
	{ tier = "Common", x = 0 },
	{ tier = "Common", x = 8 },
	{ tier = "Common", x = 16 },
	{ tier = "Uncommon", x = -30 },
	{ tier = "Uncommon", x = 26 },
	{ tier = "Uncommon", x = 34 },
	{ tier = "Rare", x = 6 },
	{ tier = "Epic", x = 27 },
}

local PEN_SPACING = 46
local PEN_Z = 168

type PartOptions = {
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	parent: Instance,
	transparency: number?,
	canCollide: boolean?,
	canQuery: boolean?,
	canTouch: boolean?,
	shape: Enum.PartType?,
	castShadow: boolean?,
}

local function makePart(options: PartOptions): Part
	local part = Instance.new("Part")
	part.Name = options.name
	part.Size = options.size
	part.CFrame = options.cframe
	part.Color = options.color
	part.Material = Enum.Material.SmoothPlastic
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Transparency = options.transparency or 0
	part.CanCollide = if options.canCollide == nil then true else options.canCollide
	part.CanQuery = if options.canQuery == nil then true else options.canQuery
	-- CanTouch defaults off. Touch events on every greybox part are wasted
	-- work; gates and hoard pads opt in.
	-- https://create.roblox.com/docs/reference/engine/classes/BasePart#CanTouch
	part.CanTouch = if options.canTouch == nil then false else options.canTouch
	part.CastShadow = if options.castShadow == nil then false else options.castShadow
	part.Shape = options.shape or Enum.PartType.Block
	RenderPrep.prepare(part)
	part.Parent = options.parent
	return part
end

local function tag(inst: Instance, tagName: string)
	CollectionService:AddTag(inst, tagName)
end

local function flatDistance(a: Vector3, b: Vector3): number
	local dx = a.X - b.X
	local dz = a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

local function eggWorld(xOffset: number, tierName: TierName): Vector3
	local path = Config.Tiers[tierName].PathLength
	local inside = math.max(0, path * path - xOffset * xOffset)
	local z = Config.Greybox.EntranceZ - math.sqrt(inside)
	return Vector3.new(Config.Greybox.EntranceX + xOffset, SURFACE, z)
end

local function onSurface(position: Vector3, height: number): CFrame
	return CFrame.new(position.X, SURFACE + height * 0.5, position.Z)
end

function GreyboxService.start()
	if started then
		return
	end
	started = true

	if not Config.Dev.SpawnGreybox then
		return
	end
	-- A real map (any EggSlot that is not inside DevGreybox) wins. An existing
	-- greybox is left alone so a second one is not stacked on top. If another
	-- script destroys DevGreybox later, this service does not rebuild it.
	if #CollectionService:GetTagged(Tags.DevGreybox) > 0 then
		print(`{Config.LogPrefix}[Server] DevGreybox already present; not spawning another`)
		return
	end
	for _, inst in CollectionService:GetTagged(Tags.EggSlot) do
		local insideGreybox = false
		for _, grey in CollectionService:GetTagged(Tags.DevGreybox) do
			if inst:IsDescendantOf(grey) then
				insideGreybox = true
				break
			end
		end
		if not insideGreybox then
			print(`{Config.LogPrefix}[Server] Real map has EggSlots; DevGreybox not spawned`)
			return
		end
	end

	local folder = Instance.new("Folder")
	folder.Name = "DevGreybox"
	tag(folder, Tags.DevGreybox)

	local shell = Instance.new("Model")
	shell.Name = "GreyboxShell"
	-- Persistent: the floor and the sight blockers stay loaded so characters
	-- never fall through unloaded geometry, and server LOS matches what the
	-- player can walk into. Detail (eggs, pens) is Atomic and may stream.
	shell.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	tag(shell, Tags.GreyboxShell)
	shell.Parent = folder

	local ground = makePart({
		name = "Ground",
		size = Vector3.new(440, 2, 300),
		cframe = CFrame.new(0, SURFACE - 1, 110),
		color = Color3.fromRGB(86, 122, 72),
		parent = shell,
		canCollide = true,
		canQuery = true,
	})
	shell.PrimaryPart = ground

	makePart({
		name = "NestSand",
		size = Vector3.new(120, 0.35, 130),
		cframe = CFrame.new(0, SURFACE + 0.15, 50),
		color = Color3.fromRGB(186, 156, 110),
		parent = shell,
		canCollide = true,
		canQuery = true,
	})

	makePart({
		name = "Path",
		size = Vector3.new(18, 0.3, 50),
		cframe = CFrame.new(0, SURFACE + 0.2, (ENTRANCE.Z + PEN_Z - 20) * 0.5),
		color = Color3.fromRGB(120, 104, 78),
		parent = shell,
		canCollide = true,
		canQuery = true,
	})

	local entrance = makePart({
		name = "NestEntrance",
		size = Vector3.new(18, 1, 14),
		cframe = onSurface(ENTRANCE, 1),
		color = Color3.fromRGB(210, 196, 150),
		parent = shell,
		canCollide = true,
		canQuery = true,
		canTouch = true,
	})
	tag(entrance, Tags.NestEntrance)

	local den = makePart({
		name = "DogDen",
		size = Vector3.new(2, 2, 2),
		cframe = onSurface(DEN, 2),
		color = Color3.fromRGB(255, 80, 80),
		parent = shell,
		transparency = 1,
		canCollide = false,
		canQuery = false,
	})
	tag(den, Tags.DogDen)

	local dogSpawn = makePart({
		name = "DogSpawn",
		size = Vector3.new(2, 2, 2),
		cframe = onSurface(DEN, 2),
		color = Color3.fromRGB(255, 80, 80),
		parent = shell,
		transparency = 1,
		canCollide = false,
		canQuery = false,
	})
	tag(dogSpawn, Tags.DogSpawn)

	local route = 0
	local previous = Vector3.new(WAYPOINTS[#WAYPOINTS][1], SURFACE, WAYPOINTS[#WAYPOINTS][2])
	for index, point in WAYPOINTS do
		local position = Vector3.new(point[1], SURFACE, point[2])
		route += flatDistance(previous, position)
		previous = position
		local marker = makePart({
			name = `DogWaypoint_{index}`,
			size = Vector3.new(2, 2, 2),
			cframe = onSurface(position, 2),
			color = Color3.fromRGB(255, 255, 255),
			parent = shell,
			transparency = 1,
			canCollide = false,
			canQuery = false,
		})
		marker:SetAttribute(Attributes.Order, index)
		marker:SetAttribute(Attributes.IsDen, point[3] == 1)
		tag(marker, Tags.DogWaypoint)
	end

	-- Side walls the dog cannot see through. The center path stays open.
	local wallSpots = {
		Vector3.new(58, SURFACE + 5, 36),
		Vector3.new(-58, SURFACE + 5, 36),
		Vector3.new(58, SURFACE + 5, 78),
		Vector3.new(-58, SURFACE + 5, 78),
	}
	for index, position in wallSpots do
		local wall = makePart({
			name = `SightWall_{index}`,
			size = Vector3.new(2, 10, 26),
			cframe = CFrame.new(position),
			color = Color3.fromRGB(110, 102, 96),
			parent = shell,
			canCollide = true,
			canQuery = true,
			castShadow = true,
		})
		tag(wall, Tags.DogSightBlocker)
	end

	local eggPositions: { Vector3 } = {}
	for slotId, spec in EGG_LAYOUT do
		local world = eggWorld(spec.x, spec.tier)
		table.insert(eggPositions, world)
		local tier = Config.Tiers[spec.tier]

		local model = Instance.new("Model")
		model.Name = `Egg_{slotId}`
		model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic

		local pedestal = makePart({
			name = "Pedestal",
			size = Vector3.new(5, 1.4, 5),
			cframe = onSurface(world, 1.4),
			color = Color3.fromRGB(150, 146, 140),
			parent = model,
			canCollide = true,
			canQuery = true,
		})
		pedestal:SetAttribute(Attributes.Tier, spec.tier)
		pedestal:SetAttribute(Attributes.SlotId, slotId)
		tag(pedestal, Tags.EggSlot)
		model.PrimaryPart = pedestal
		model.Parent = folder

		local measured = flatDistance(world, ENTRANCE)
		if math.abs(measured - tier.PathLength) > 1 then
			warn(
				`{Config.LogPrefix}[Server] Egg slot {slotId} ({spec.tier}) path {string.format("%.1f", measured)} studs, config {tier.PathLength}`
			)
		end
	end

	-- Bushes along the epic return (the longest route). Spacing is the epic
	-- "every 18 studs" rule, which also satisfies the looser tiers. Offset to
	-- the side so the bush is not standing on the pedestal.
	local epicWorld = eggPositions[#eggPositions]
	local fromDenToGate = ENTRANCE - epicWorld
	local routeLength = Vector3.new(fromDenToGate.X, 0, fromDenToGate.Z).Magnitude
	local spacing = Config.Nest.HideSpacing.Epic
	local hideCount = 0
	if routeLength > spacing then
		local steps = math.floor(routeLength / spacing)
		for step = 1, steps do
			local alpha = (step * spacing) / routeLength
			if alpha >= 0.98 then
				break
			end
			local along = epicWorld:Lerp(ENTRANCE, alpha)
			local side = if step % 2 == 0 then 8 else -8
			local spot = Vector3.new(along.X + side, SURFACE, along.Z)
			local tooClose = false
			for _, eggPos in eggPositions do
				if flatDistance(spot, eggPos) < 8 then
					tooClose = true
					break
				end
			end
			if tooClose then
				spot = Vector3.new(spot.X + side, spot.Y, spot.Z)
			end
			hideCount += 1
			local bush = makePart({
				name = `Hide_{hideCount}`,
				size = Vector3.new(6, 5, 6),
				cframe = onSurface(spot, 5),
				color = Color3.fromRGB(46, 120, 62),
				parent = shell,
				shape = Enum.PartType.Ball,
				canCollide = false,
				canQuery = true,
				castShadow = true,
			})
			tag(bush, Tags.HideSpot)
			-- Exit attachment: where a flushed kitten is placed. Local +Z is
			-- "out of the bush" relative to the part.
			local exitAttachment = Instance.new("Attachment")
			exitAttachment.Name = "Exit"
			exitAttachment.Position = Vector3.new(0, 1, 6)
			exitAttachment.Parent = bush
		end
	end

	local penCount = Config.Server.MaxPlayers
	local firstPenX = -((penCount - 1) * PEN_SPACING) * 0.5
	for penId = 1, penCount do
		local penX = firstPenX + (penId - 1) * PEN_SPACING
		local model = Instance.new("Model")
		model.Name = `Pen_{penId}`
		model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		model:SetAttribute(Attributes.PenId, penId)

		local floor = makePart({
			name = "Floor",
			size = Vector3.new(40, 0.4, 34),
			cframe = CFrame.new(penX, SURFACE + 0.35, PEN_Z),
			color = Color3.fromRGB(148, 116, 78),
			parent = model,
			canCollide = true,
			canQuery = true,
		})
		model.PrimaryPart = floor

		makePart({
			name = "BackWall",
			size = Vector3.new(40, 6, 1),
			cframe = CFrame.new(penX, SURFACE + 3.2, PEN_Z + 17),
			color = Color3.fromRGB(120, 96, 70),
			parent = model,
			canCollide = true,
			canQuery = true,
		})

		local spawn = makePart({
			name = "PlayerSpawn",
			size = Vector3.new(4, 1, 4),
			cframe = CFrame.new(penX, SURFACE + 0.7, PEN_Z + 10),
			color = Color3.fromRGB(255, 255, 255),
			parent = model,
			transparency = 1,
			canCollide = false,
			canQuery = false,
		})
		spawn:SetAttribute(Attributes.PenId, penId)
		tag(spawn, Tags.PlayerSpawn)

		-- Front row is the 4 starting cradles. The other 8 read as locked.
		for index = 1, Config.Pen.MaxSlots do
			local row = math.floor((index - 1) / 4)
			local column = (index - 1) % 4
			local cradleX = penX + (column - 1.5) * 4.8
			local cradleZ = PEN_Z - 8 + row * 5
			local openSlot = index <= Config.Pen.StartingSlots
			local cradle = makePart({
				name = `Cradle_{index}`,
				size = Vector3.new(3.4, 1.2, 3.4),
				cframe = CFrame.new(cradleX, SURFACE + 1.1, cradleZ),
				color = if openSlot then Color3.fromRGB(214, 176, 120) else Color3.fromRGB(96, 90, 100),
				parent = model,
				canCollide = true,
				canQuery = true,
			})
			cradle:SetAttribute(Attributes.Index, index)
			cradle:SetAttribute(Attributes.PenId, penId)
			tag(cradle, Tags.PenCradle)
		end

		local hoard = makePart({
			name = "HoardPad",
			size = Vector3.new(8, 0.4, 8),
			cframe = CFrame.new(penX, SURFACE + 0.7, PEN_Z - 14),
			color = Color3.fromRGB(212, 170, 48),
			parent = model,
			canCollide = true,
			canQuery = true,
			canTouch = true,
		})
		hoard:SetAttribute(Attributes.PenId, penId)
		tag(hoard, Tags.HoardPad)

		local post = makePart({
			name = "ExpansionPost",
			size = Vector3.new(2, 7, 2),
			cframe = CFrame.new(penX + 16, SURFACE + 3.7, PEN_Z + 2),
			color = Color3.fromRGB(64, 120, 180),
			parent = model,
			canCollide = true,
			canQuery = true,
			castShadow = true,
		})
		post:SetAttribute(Attributes.PenId, penId)
		tag(post, Tags.ExpansionPost)

		-- Trigger volume in the fence gap, nest-side of the pen. Non-solid.
		-- Tinted so the greybox shows the zone; the real map should use
		-- Transparency 1 (see CONTRACTS).
		local gate = makePart({
			name = "HomeGate",
			size = Vector3.new(10, 8, 10),
			cframe = CFrame.new(penX, SURFACE + 4, PEN_Z - 22),
			color = Color3.fromRGB(80, 200, 220),
			parent = model,
			transparency = 0.65,
			canCollide = false,
			canQuery = false,
			canTouch = true,
		})
		gate:SetAttribute(Attributes.PenId, penId)
		tag(gate, Tags.HomeGate)

		model.Parent = folder
	end

	local hint = makePart({
		name = "Hint",
		size = Vector3.new(1, 1, 1),
		cframe = CFrame.new(0, SURFACE + 6, ENTRANCE.Z + 12),
		color = Color3.fromRGB(255, 255, 255),
		parent = shell,
		transparency = 1,
		canCollide = false,
		canQuery = false,
	})
	local hintGui = Instance.new("BillboardGui")
	hintGui.Name = "HintBillboard"
	hintGui.Size = UDim2.fromOffset(420, 70)
	hintGui.StudsOffset = Vector3.new(0, 2, 0)
	hintGui.AlwaysOnTop = true
	hintGui.MaxDistance = 80
	hintGui.LightInfluence = 0
	hintGui.Parent = hint
	local hintLabel = Instance.new("TextLabel")
	hintLabel.BackgroundTransparency = 0.3
	hintLabel.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
	hintLabel.Size = UDim2.fromScale(1, 1)
	hintLabel.Font = Enum.Font.GothamBold
	hintLabel.TextScaled = true
	hintLabel.TextColor3 = Color3.new(1, 1, 1)
	hintLabel.Text = "WASD move   C sneak   Shift sprint   E grab   F bonk (sword)   H hide"
	hintLabel.Parent = hintGui

	-- Parent last so replication sees streaming modes and tags together.
	folder.Parent = workspace

	print(
		`{Config.LogPrefix}[Server] DevGreybox ready: {#EGG_LAYOUT} eggs, {penCount} pens, {hideCount} hides, dog route {string.format(
			"%.0f",
			route
		)} studs (target {Config.Dog.RouteLengthTarget})`
	)
end

return table.freeze(GreyboxService)
