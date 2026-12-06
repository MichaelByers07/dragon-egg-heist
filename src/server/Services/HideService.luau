--!strict
-- Hide spots. Enter only when the dog cannot see you. Leave is always
-- allowed. While hidden, movement speed is already 0 (IsHidden) and the
-- character is held inside the bush so they don't walk out of it.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Tags = require(ReplicatedStorage.Shared.Tags)
local Character = require(script.Parent.Parent.Character)
local MapReady = require(script.Parent.Parent.MapReady)
local HideSession = require(script.Parent.Parent.HideSession)
local DogService = require(script.Parent.DogService)

local HideService = {}

local function bushRadius(spot: BasePart): number
	return math.max(spot.Size.X, spot.Size.Z) * 0.5 + 2
end

local function setHidden(player: Player, spot: BasePart?)
	local root = Character.root(player)
	if spot then
		HideSession.set(player, spot)
		player:SetAttribute(Attributes.IsHidden, true)
		if root then
			root.CFrame = CFrame.new(spot.Position + Vector3.new(0, 3, 0))
			root.AssemblyLinearVelocity = Vector3.zero
			Character.setNetworkOwner(root, nil)
		end
	else
		HideSession.clear(player)
		player:SetAttribute(Attributes.IsHidden, false)
		if root then
			Character.setNetworkOwner(root, player)
		end
	end
end

local function dress(spot: BasePart)
	if spot:FindFirstChild("HidePrompt") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "HidePrompt"
	prompt.ActionText = "Hide"
	prompt.ObjectText = "Bush"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.H
	prompt.Parent = spot
	prompt.Triggered:Connect(function(player: Player)
		if player:GetAttribute(Attributes.IsHidden) == true then
			if HideSession.get(player) == spot then
				setHidden(player, nil)
			end
			return
		end
		if player:GetAttribute(Attributes.IsStunned) == true then
			return
		end
		if DogService.sees(player) then
			return
		end
		local root = Character.root(player)
		if not root then
			return
		end
		if Character.flatDistance(root.Position, spot.Position) > 10 then
			return
		end
		setHidden(player, spot)
	end)
end

function HideService.start()
	local function onSpot(inst: Instance)
		if inst:IsA("BasePart") then
			dress(inst)
		end
	end
	CollectionService:GetInstanceAddedSignal(Tags.HideSpot):Connect(onSpot)
	MapReady.waitFor(Tags.HideSpot)
	for _, inst in CollectionService:GetTagged(Tags.HideSpot) do
		onSpot(inst)
	end

	RunService.Heartbeat:Connect(function()
		for _, player in Players:GetPlayers() do
			if player:GetAttribute(Attributes.IsHidden) ~= true then
				continue
			end
			local spot = HideSession.get(player)
			local root = Character.root(player)
			if not spot or not root or Character.flatDistance(root.Position, spot.Position) > bushRadius(spot) then
				setHidden(player, nil)
			else
				root.CFrame = spot.CFrame * CFrame.new(0, 3, 0)
				root.AssemblyLinearVelocity = Vector3.zero
				Character.setNetworkOwner(root, nil)
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		HideSession.clear(player)
	end)
end

return table.freeze(HideService)
