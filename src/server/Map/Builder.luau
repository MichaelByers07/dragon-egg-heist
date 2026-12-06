--!strict
-- Turns the generated layout plan into Workspace.Map. Idempotent: calling
-- build() destroys the previous Map (and Workspace.DevGreybox, if Jimmy's
-- greybox is in the place) and builds a fresh one. No per-frame work.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MapTags = require(ReplicatedStorage.Shared.MapTags)
local Layout = require(script.Parent.Layout) :: any

local Builder = {}

local EXACT_COUNTS: { [string]: number } = {
	[MapTags.PlayerSpawn] = 1,
	[MapTags.NestEntrance] = 1,
	[MapTags.HomeGate] = 1,
	[MapTags.PenCradle] = 12,
	[MapTags.HoardPad] = 1,
	[MapTags.ExpansionPost] = 1,
	[MapTags.EggSlot] = 10,
	[MapTags.DogWaypoint] = 6,
	[MapTags.DogDen] = 1,
	[MapTags.DogSpawn] = 1,
}

local function cframeOf(spec): CFrame
	local position = spec.position
	local origin = Vector3.new(position[1], position[2], position[3])
	local look = spec.look
	if look ~= nil then
		local direction = Vector3.new(look[1], look[2], look[3])
		if direction.Magnitude < 1e-4 then
			return CFrame.new(origin)
		end
		return CFrame.lookAt(origin, origin + direction)
	end
	local rotation = spec.rotation
	return CFrame.new(origin) * CFrame.Angles(math.rad(rotation[1]), math.rad(rotation[2]), math.rad(rotation[3]))
end

local function applyAttributes(inst: Instance, attributes: { [string]: any })
	for key, value in attributes do
		inst:SetAttribute(key, value)
	end
end

local function applyTags(inst: Instance, tags: { string })
	for _, tag in tags do
		CollectionService:AddTag(inst, tag)
	end
end

local function makePart(spec): BasePart
	local inst = Instance.new(spec.className)
	if not inst:IsA("BasePart") then
		inst:Destroy()
		error(`Layout part "{spec.name}" is class {spec.className}, which is not a BasePart`)
	end

	inst.Name = spec.name
	inst.Size = Vector3.new(spec.size[1], spec.size[2], spec.size[3])
	inst.CFrame = cframeOf(spec)
	inst.Anchored = true
	inst.Color = Color3.fromRGB(spec.color[1], spec.color[2], spec.color[3])
	inst.Material = Enum.Material[spec.material]
	inst.Transparency = spec.transparency
	inst.CanCollide = spec.canCollide
	inst.CanQuery = spec.canQuery
	inst.CanTouch = spec.canTouch
	inst.CastShadow = spec.castShadow

	if inst:IsA("Part") then
		inst.TopSurface = Enum.SurfaceType.Smooth
		inst.BottomSurface = Enum.SurfaceType.Smooth
		if spec.className == "Part" and spec.shape ~= "" then
			inst.Shape = Enum.PartType[spec.shape]
		end
	end

	if inst:IsA("SpawnLocation") then
		local spawn = inst :: SpawnLocation
		spawn.Neutral = true
		spawn.Duration = 0
		spawn.Enabled = true
		spawn.AllowTeamChangeOnTouch = false
	end

	return inst
end

local function ensureFolder(root: Instance, path: string): Folder
	local current = root
	for piece in string.gmatch(path, "[^/]+") do
		local child = current:FindFirstChild(piece)
		if child == nil or not child:IsA("Folder") then
			if child ~= nil then
				child:Destroy()
			end
			local folder = Instance.new("Folder")
			folder.Name = piece
			folder.Parent = current
			child = folder
		end
		current = child
	end
	return current :: Folder
end

local function findPart(root: Instance, name: string): BasePart?
	for _, descendant in root:GetDescendants() do
		if descendant.Name == name and descendant:IsA("BasePart") then
			return descendant
		end
	end
	return nil
end

local function fillTerrain()
	local terrain = workspace.Terrain
	terrain:Clear()
	for _, op in Layout.terrain do
		local material = Enum.Material[op.material]
		if op.op == "block" then
			local cf = CFrame.new(op.x, op.y, op.z) * CFrame.Angles(0, math.rad(op.yaw), 0)
			terrain:FillBlock(cf, Vector3.new(op.sx, op.sy, op.sz), material)
		elseif op.op == "ball" then
			terrain:FillBall(Vector3.new(op.x, op.y, op.z), op.sx, material)
		else
			error(`Unknown terrain op "{op.op}"`)
		end
	end
end

local function clearPrevious()
	local map = workspace:FindFirstChild("Map")
	if map then
		map:Destroy()
	end
	local greybox = workspace:FindFirstChild("DevGreybox")
	if greybox then
		greybox:Destroy()
	end
	local baseplate = workspace:FindFirstChild("Baseplate")
	if baseplate then
		baseplate:Destroy()
	end
	local spawn = workspace:FindFirstChild("SpawnLocation")
	if spawn and spawn:IsA("SpawnLocation") then
		spawn:Destroy()
	end
end

local function assertContract()
	for tag, expected in EXACT_COUNTS do
		local got = #CollectionService:GetTagged(tag)
		if got ~= expected then
			error(`Map tag {tag} count is {got}, expected {expected}`)
		end
	end
	if #CollectionService:GetTagged(MapTags.HideSpot) < 8 then
		error("Map is missing HideSpots")
	end
	if #CollectionService:GetTagged(MapTags.DogSightBlocker) < 4 then
		error("Map is missing DogSightBlockers")
	end

	local seenIndex: { [number]: boolean } = {}
	for _, inst in CollectionService:GetTagged(MapTags.PenCradle) do
		local index = inst:GetAttribute(MapTags.Attribute.Index)
		if typeof(index) ~= "number" or index % 1 ~= 0 or seenIndex[index] then
			error(`PenCradle Index {tostring(index)} is missing or duplicated`)
		end
		seenIndex[index] = true
	end

	local seenOrder: { [number]: boolean } = {}
	for _, inst in CollectionService:GetTagged(MapTags.DogWaypoint) do
		local order = inst:GetAttribute(MapTags.Attribute.Order)
		if typeof(order) ~= "number" or order % 1 ~= 0 or seenOrder[order] then
			error(`DogWaypoint Order {tostring(order)} is missing or duplicated`)
		end
		seenOrder[order] = true
	end
end

function Builder.build(): number
	clearPrevious()

	local map = Instance.new("Folder")
	map.Name = "Map"
	map.Parent = workspace

	fillTerrain()

	type Group = {
		folder: string,
		parts: { BasePart },
		primary: BasePart?,
		tags: { string },
		attributes: { [string]: any },
	}
	local groups: { [string]: Group } = {}
	local created = 0

	for _, spec in Layout.parts do
		local part = makePart(spec)
		created += 1
		if spec.model ~= "" then
			local group = groups[spec.model]
			if group == nil then
				group = {
					folder = spec.folder,
					parts = {},
					primary = nil,
					tags = {},
					attributes = {},
				}
				groups[spec.model] = group
			end
			assert(group, "model group missing")
			table.insert(group.parts, part)
			if spec.primary then
				group.primary = part
				group.tags = spec.tags
				group.attributes = spec.attributes
				group.folder = spec.folder
			end
		else
			part.Parent = ensureFolder(map, spec.folder)
			applyTags(part, spec.tags)
			applyAttributes(part, spec.attributes)
		end
	end

	for modelName, group in groups do
		local model = Instance.new("Model")
		model.Name = modelName
		for _, part in group.parts do
			part.Parent = model
		end
		local primary = group.primary or group.parts[1]
		if primary then
			model.PrimaryPart = primary
		end
		applyTags(model, group.tags)
		applyAttributes(model, group.attributes)
		model.Parent = ensureFolder(map, group.folder)
	end

	for _, lightSpec in Layout.lights do
		local parent = findPart(map, lightSpec.parent)
		if parent == nil then
			error(`Light parent "{lightSpec.parent}" was not built`)
		end
		local light = Instance.new("PointLight")
		light.Name = "Glow"
		light.Brightness = lightSpec.brightness
		light.Range = lightSpec.range
		light.Color = Color3.fromRGB(lightSpec.r, lightSpec.g, lightSpec.b)
		light.Shadows = false
		light.Parent = parent
	end

	assertContract()
	return created
end

return Builder
