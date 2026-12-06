--!strict
-- Writes the cradle contract onto tagged PenCradle parts and labels them.
-- Hatch timers, hoard accrual, and the expansion purchase come next.
-- Empty cradles: Tier "", HatchEndsAt 0, Occupied false.
-- Locked when Index is past the starting slot count (no owner loaded yet).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local Tags = require(ReplicatedStorage.Shared.Tags)
local Billboard = require(script.Parent.Parent.Billboard)
local MapQuery = require(script.Parent.Parent.MapQuery)

local PenService = {}

local function dressCradle(cradle: BasePart)
	local index = MapQuery.numberAttribute(cradle, Attributes.Index)
	if index == nil then
		warn(`{Config.LogPrefix}[Server] PenCradle "{cradle:GetFullName()}" is missing Index`)
		return
	end
	local locked = index > Config.Pen.StartingSlots
	-- Don't clobber a cradle that gameplay has already filled.
	if cradle:GetAttribute(Attributes.Occupied) ~= true then
		cradle:SetAttribute(Attributes.Tier, "")
		cradle:SetAttribute(Attributes.HatchEndsAt, 0)
		cradle:SetAttribute(Attributes.Occupied, false)
	end
	cradle:SetAttribute(Attributes.Locked, locked)

	local text = if locked then `{index} · Locked` else `{index} · Empty`
	Billboard.label(cradle, "CradleBillboard", text, {
		size = UDim2.fromOffset(120, 36),
		offset = Vector3.new(0, 2.4, 0),
		maxDistance = 40,
		alwaysOnTop = false,
		textColor = if locked then Color3.fromRGB(180, 180, 190) else Color3.fromRGB(255, 236, 200),
	})
end

local function labelPart(part: BasePart, guiName: string, text: string, offsetY: number)
	Billboard.label(part, guiName, text, {
		size = UDim2.fromOffset(160, 36),
		offset = Vector3.new(0, offsetY, 0),
		maxDistance = 50,
		alwaysOnTop = false,
	})
end

function PenService.start()
	for _, cradle in MapQuery.parts(Tags.PenCradle) do
		dressCradle(cradle)
	end
	CollectionService:GetInstanceAddedSignal(Tags.PenCradle):Connect(function(inst: Instance)
		if inst:IsA("BasePart") then
			dressCradle(inst)
		end
	end)

	for _, pad in MapQuery.parts(Tags.HoardPad) do
		labelPart(pad, "HoardLabel", "Hoard", 3)
	end
	for _, post in MapQuery.parts(Tags.ExpansionPost) do
		labelPart(post, "ExpandLabel", "Expand", 4.5)
	end
	CollectionService:GetInstanceAddedSignal(Tags.HoardPad):Connect(function(inst: Instance)
		if inst:IsA("BasePart") then
			labelPart(inst, "HoardLabel", "Hoard", 3)
		end
	end)
	CollectionService:GetInstanceAddedSignal(Tags.ExpansionPost):Connect(function(inst: Instance)
		if inst:IsA("BasePart") then
			labelPart(inst, "ExpandLabel", "Expand", 4.5)
		end
	end)
end

return table.freeze(PenService)
