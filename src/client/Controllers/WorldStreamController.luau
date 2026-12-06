--!strict
-- Egg visuals can stream in and out. Never assume a tagged part exists at
-- startup: listen for CollectionService additions and WaitForChild the visual.
-- LocalTransparencyModifier is client-only, so a cooldown tint does not
-- change the shared egg for anyone else.
-- https://create.roblox.com/docs/reference/engine/classes/CollectionService#GetInstanceAddedSignal
-- https://create.roblox.com/docs/reference/engine/classes/BasePart#LocalTransparencyModifier
-- https://create.roblox.com/docs/reference/engine/classes/Workspace#GetServerTimeNow

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local Tags = require(ReplicatedStorage.Shared.Tags)

local WorldStreamController = {}

function WorldStreamController.start()
	local player = Players.LocalPlayer
	local visuals: { [BasePart]: BasePart } = {}

	local function penIsFull(): boolean
		local slots = player:GetAttribute(Attributes.PenSlotsUnlocked)
		local penId = player:GetAttribute(Attributes.PenId)
		if type(slots) ~= "number" or type(penId) ~= "number" then
			return false
		end
		local used = 0
		for _, cradle in CollectionService:GetTagged(Tags.PenCradle) do
			if cradle:GetAttribute(Attributes.PenId) == penId and cradle:GetAttribute(Attributes.Occupied) == true then
				local index = cradle:GetAttribute(Attributes.Index)
				if type(index) == "number" and index <= slots then
					used += 1
				end
			end
		end
		return used >= slots
	end

	local function tintOne(pedestal: BasePart, visual: BasePart)
		if visual.Parent == nil then
			visuals[pedestal] = nil
			return
		end
		local slotId = pedestal:GetAttribute(Attributes.SlotId)
		local cooling = false
		local readyAt = 0
		if type(slotId) == "number" then
			local attribute = player:GetAttribute(Attributes.eggCooldown(slotId))
			if type(attribute) == "number" then
				readyAt = attribute
				cooling = attribute > workspace:GetServerTimeNow()
			end
		end
		visual.LocalTransparencyModifier = if cooling then 1 else 0
		local prompt = pedestal:FindFirstChild("GrabPrompt")
		if prompt and prompt:IsA("ProximityPrompt") then
			if cooling then
				prompt.Enabled = false
				prompt.ActionText = `Ready in {math.max(1, math.ceil(readyAt - workspace:GetServerTimeNow()))}s`
			elseif penIsFull() then
				prompt.Enabled = false
				prompt.ActionText = "Pen full"
			else
				prompt.Enabled = true
				prompt.ActionText = "Grab"
			end
		end
	end

	local function tintAll()
		for pedestal, visual in visuals do
			tintOne(pedestal, visual)
		end
	end

	local function watch(inst: Instance)
		if not inst:IsA("BasePart") then
			return
		end
		task.spawn(function()
			local visual = inst:WaitForChild("EggVisual", 15)
			if not visual or not visual:IsA("BasePart") then
				return
			end
			if inst.Parent == nil then
				return
			end
			visuals[inst] = visual
			tintOne(inst, visual)
		end)
	end

	for _, inst in CollectionService:GetTagged(Tags.EggSlot) do
		watch(inst)
	end
	CollectionService:GetInstanceAddedSignal(Tags.EggSlot):Connect(watch)
	CollectionService:GetInstanceRemovedSignal(Tags.EggSlot):Connect(function(inst: Instance)
		if inst:IsA("BasePart") then
			visuals[inst] = nil
		end
	end)

	for slotId = 1, Config.Nest.SlotCount do
		player:GetAttributeChangedSignal(Attributes.eggCooldown(slotId)):Connect(tintAll)
	end

	task.spawn(function()
		while true do
			tintAll()
			task.wait(0.5)
		end
	end)
end

return table.freeze(WorldStreamController)
