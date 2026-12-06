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

	local function tintOne(pedestal: BasePart, visual: BasePart)
		if visual.Parent == nil then
			visuals[pedestal] = nil
			return
		end
		local slotId = pedestal:GetAttribute(Attributes.SlotId)
		if type(slotId) ~= "number" then
			visual.LocalTransparencyModifier = 0
			return
		end
		local readyAt = player:GetAttribute(Attributes.eggCooldown(slotId))
		local cooling = type(readyAt) == "number" and readyAt > workspace:GetServerTimeNow()
		visual.LocalTransparencyModifier = if cooling then 0.55 else 0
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
