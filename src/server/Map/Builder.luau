--!strict
-- Turns the generated layout plan into Workspace.Map. Idempotent: calling
-- build() destroys the previous Map (and Workspace.DevGreybox, if Jimmy's
-- greybox is in the place) and builds a fresh one. No per-frame work.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Tags = require(ReplicatedStorage.Shared.Tags)
local Layout = require(script.Parent.Layout) :: any

local Builder = {}

local EXACT_COUNTS: { [string]: number } = {
	[Tags.PlayerSpawn] = 1,
	[Tags.NestEntrance] = 1,
	[Tags.HomeGate] = 1,
	[Tags.PenCradle] = 12,
	[Tags.HoardPad] = 1,
	[Tags.ExpansionPost] = 1,
	[Tags.EggSlot] = 10,
	[Tags.DogWaypoint] = 6,
	[Tags.DogDen] = 1,
	[Tags.DogSpawn] = 1,
}

-- These stay loaded (or stream as one model). Decor is left on the default
-- streaming mode so it can drop out at distance.
local PERSISTENT_TAGS: { [string]: boolean } = {
	[Tags.EggSlot] = true,
	[Tags.PenCradle] = true,
	[Tags.HoardPad] = true,
	[Tags.ExpansionPost] = true,
	[Tags.HomeGate] = true,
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
	elseif inst:IsA("MeshPart") then
		local mesh = inst :: MeshPart
		mesh.RenderFidelity = Enum.RenderFidelity.Automatic
		mesh.CollisionFidelity = Enum.CollisionFidelity.Box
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
	if #CollectionService:GetTagged(Tags.HideSpot) < 8 then
		error("Map is missing HideSpots")
	end
	if #CollectionService:GetTagged(Tags.DogSightBlocker) < 4 then
		error("Map is missing DogSightBlockers")
	end

	local seenIndex: { [number]: boolean } = {}
	for _, inst in CollectionService:GetTagged(Tags.PenCradle) do
		local index = inst:GetAttribute(Attributes.Index)
		if typeof(index) ~= "number" or index % 1 ~= 0 or seenIndex[index] then
			error(`PenCradle Index {tostring(index)} is missing or duplicated`)
		end
		seenIndex[index] = true
	end

	local seenOrder: { [number]: boolean } = {}
	for _, inst in CollectionService:GetTagged(Tags.DogWaypoint) do
		local order = inst:GetAttribute(Attributes.Order)
		if typeof(order) ~= "number" or order % 1 ~= 0 or seenOrder[order] then
			error(`DogWaypoint Order {tostring(order)} is missing or duplicated`)
		end
		seenOrder[order] = true
	end
end

local function isPersistent(inst: Instance): boolean
	for _, tagName in CollectionService:GetTags(inst) do
		if PERSISTENT_TAGS[tagName] then
			return true
		end
	end
	return false
end

local function gameplayTagged(inst: Instance): boolean
	local current: Instance? = inst
	while current and current.Name ~= "Map" do
		for _, tagName in CollectionService:GetTags(current) do
			if EXACT_COUNTS[tagName] or tagName == Tags.HideSpot or tagName == Tags.DogSightBlocker then
				return true
			end
		end
		current = current.Parent
	end
	return false
end

-- Persistent models for the pieces players look for from across the moor.
-- Tags stay on the instance that already has them. A bare part gets a wrapper.
local function pinPersistent(map: Folder)
	local targets: { Instance } = {}
	for _, inst in map:GetDescendants() do
		if isPersistent(inst) then
			table.insert(targets, inst)
		end
	end
	for _, inst in targets do
		if inst:IsA("Model") then
			inst.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
		elseif inst.Parent ~= nil then
			local wrapper = Instance.new("Model")
			wrapper.Name = `{inst.Name}_Persist`
			wrapper.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
			local parent = inst.Parent
			inst.Parent = wrapper
			if inst:IsA("BasePart") then
				wrapper.PrimaryPart = inst
			end
			wrapper.Parent = parent
		end
	end
end

-- Decor does not take touch or query traffic. Hide spots and sight blockers
-- stay queryable so the dog ray and the hide check can hit them.
local function prepDecor(map: Folder)
	for _, inst in map:GetDescendants() do
		if inst:IsA("MeshPart") then
			local mesh = inst :: MeshPart
			mesh.RenderFidelity = Enum.RenderFidelity.Automatic
			mesh.CollisionFidelity = Enum.CollisionFidelity.Box
		end
		if inst:IsA("BasePart") and not gameplayTagged(inst) then
			inst.CanTouch = false
			inst.CanQuery = false
		end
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

	pinPersistent(map)
	prepDecor(map)

	assertContract()
	return created
end

return Builder
