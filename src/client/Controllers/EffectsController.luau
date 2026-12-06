--!strict
-- Short particle bursts for a hatch, a bonk, and a hoard collect. The count
-- comes from this device's graphics quality, so a phone on Low stays sparse.
-- These parts are created on the client and are not replicated.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Tags = require(ReplicatedStorage.Shared.Tags)
local VfxBudget = require(script.Parent.VfxBudget)

local EffectsController = {}

local function burst(position: Vector3, color: Color3, count: number)
	if count <= 0 then
		return
	end
	local anchor = Instance.new("Part")
	anchor.Name = "VfxBurst"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Position = position
	anchor.Parent = workspace
	local emitter = Instance.new("ParticleEmitter")
	emitter.Rate = 0
	emitter.Speed = NumberRange.new(3, 8)
	emitter.Lifetime = NumberRange.new(0.25, 0.55)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.LightEmission = 0.4
	emitter.Color = ColorSequence.new(color)
	emitter.Size = NumberSequence.new(0.35)
	emitter.Parent = anchor
	emitter:Emit(count)
	task.delay(1, function()
		anchor:Destroy()
	end)
end

local function cradlePosition(index: number): Vector3?
	local player = Players.LocalPlayer
	local penId = player:GetAttribute(Attributes.PenId)
	for _, cradle in CollectionService:GetTagged(Tags.PenCradle) do
		if
			cradle:IsA("BasePart")
			and cradle:GetAttribute(Attributes.PenId) == penId
			and cradle:GetAttribute(Attributes.Index) == index
		then
			return cradle.Position + Vector3.new(0, 2, 0)
		end
	end
	return nil
end

local function dogPosition(): Vector3?
	local dogs = CollectionService:GetTagged(Tags.GuardDog)
	local dog = dogs[1]
	if dog and dog:IsA("Model") then
		local mouth = dog:FindFirstChild("Mouth", true)
		if mouth and mouth:IsA("Attachment") then
			return mouth.WorldPosition
		end
		return dog:GetPivot().Position
	end
	return nil
end

function EffectsController.start()
	Remotes.get("DragonHatched").OnClientEvent:Connect(function(cradleIndex: unknown)
		if type(cradleIndex) ~= "number" then
			return
		end
		local position = cradlePosition(cradleIndex)
		if position then
			burst(position, Color3.fromRGB(255, 220, 120), VfxBudget.rates().hatch)
		end
	end)

	Remotes.get("HoardCollected").OnClientEvent:Connect(function(amount: unknown)
		if type(amount) ~= "number" or amount <= 0 then
			return
		end
		local player = Players.LocalPlayer
		local penId = player:GetAttribute(Attributes.PenId)
		for _, pad in CollectionService:GetTagged(Tags.HoardPad) do
			if pad:IsA("BasePart") and pad:GetAttribute(Attributes.PenId) == penId then
				burst(pad.Position + Vector3.new(0, 2, 0), Color3.fromRGB(255, 196, 64), VfxBudget.rates().coins)
				return
			end
		end
	end)

	Remotes.get("BonkResolved").OnClientEvent:Connect(function(result: unknown)
		if result ~= "landed" and result ~= "immune" then
			return
		end
		local position = dogPosition()
		if position then
			local count = VfxBudget.rates().bonk
			if result == "immune" then
				count = math.max(1, math.floor(count * 0.4))
			end
			burst(position, Color3.fromRGB(255, 244, 210), count)
		end
	end)
end

return table.freeze(EffectsController)
