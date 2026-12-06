--!strict
-- Dresses tagged egg pedestals with a visible egg and a tier billboard.
-- Grab / carry / cooldown land in a later pass; the nest is already readable.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local Tags = require(ReplicatedStorage.Shared.Tags)
local Types = require(ReplicatedStorage.Shared.Types)
local Billboard = require(script.Parent.Parent.Billboard)
local RenderPrep = require(script.Parent.Parent.RenderPrep)

local EggService = {}

local function rgb(channels: { number }): Color3
	return Color3.fromRGB(channels[1], channels[2], channels[3])
end

local function dress(pedestal: BasePart)
	if pedestal:FindFirstChild("EggVisual") then
		return
	end
	local tierName = pedestal:GetAttribute(Attributes.Tier)
	if not Types.isTierName(tierName) then
		warn(`{Config.LogPrefix}[Server] EggSlot "{pedestal:GetFullName()}" is missing a Tier attribute`)
		return
	end
	local tier = Config.Tiers[tierName :: Types.TierName]
	local visual = Instance.new("Part")
	visual.Name = "EggVisual"
	visual.Shape = Enum.PartType.Ball
	visual.Size = Vector3.new(2.4, 3.1, 2.4)
	visual.Color = rgb(tier.Color)
	visual.Material = Enum.Material.SmoothPlastic
	visual.Anchored = true
	visual.CanCollide = false
	visual.CanQuery = false
	visual.CanTouch = false
	visual.CastShadow = true
	visual.CFrame = pedestal.CFrame * CFrame.new(0, pedestal.Size.Y * 0.5 + 1.5, 0)
	RenderPrep.prepare(visual)
	visual.Parent = pedestal

	if tierName == "Rare" or tierName == "Epic" then
		local light = Instance.new("PointLight")
		light.Name = "TierGlow"
		light.Color = rgb(tier.Color)
		light.Brightness = if tierName == "Epic" then 2 else 1.2
		light.Range = 10
		light.Parent = visual
	end

	Billboard.label(pedestal, "TierTag", `{tierName} · {tier.EggName}`, {
		size = UDim2.fromOffset(210, 46),
		offset = Vector3.new(0, 5.5, 0),
		maxDistance = 160,
		textColor = rgb(tier.Color),
		alwaysOnTop = true,
	})
end

function EggService.start()
	for _, inst in CollectionService:GetTagged(Tags.EggSlot) do
		if inst:IsA("BasePart") then
			dress(inst)
		end
	end
	-- A real map (or a late-arriving pedestal) can show up after startup.
	CollectionService:GetInstanceAddedSignal(Tags.EggSlot):Connect(function(inst: Instance)
		if inst:IsA("BasePart") then
			dress(inst)
		end
	end)
end

return table.freeze(EggService)
