--!strict
-- Nest eggs, the GrabPrompt, the carried egg, and delivery at the player's
-- own home gate. Cooldowns are per player. The shared egg mesh stays visible;
-- each client hides it locally while their cooldown is running.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local PromptHold = require(ReplicatedStorage.Shared.Logic.PromptHold)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Tags = require(ReplicatedStorage.Shared.Tags)
local Types = require(ReplicatedStorage.Shared.Types)
local Billboard = require(script.Parent.Parent.Billboard)
local MapReady = require(script.Parent.Parent.MapReady)
local Character = require(script.Parent.Parent.Character)
local MapQuery = require(script.Parent.Parent.MapQuery)
local RenderPrep = require(script.Parent.Parent.RenderPrep)
local Telemetry = require(script.Parent.Parent.Telemetry)
local MovementService = require(script.Parent.MovementService)
local PenService = require(script.Parent.PenService)
local ProfileService = require(script.Parent.ProfileService)

local EggService = {}

type Carry = {
	tier: string,
	slotId: number,
	visual: BasePart?,
}

local carrying: { [Player]: Carry } = {}
local holdBegan: { [Player]: { at: number, pedestal: BasePart } } = {}

local function rgb(channels: { number }): Color3
	return Color3.fromRGB(channels[1], channels[2], channels[3])
end

local function setCooldown(player: Player, slotId: number, readyAt: number)
	local profile = ProfileService.get(player)
	if profile and readyAt > 0 then
		profile.eggCooldowns[tostring(slotId)] = readyAt
	end
	player:SetAttribute(Attributes.eggCooldown(slotId), readyAt)
end

local function destroyCarryVisual(held: Carry)
	local visual = held.visual
	if visual then
		visual:Destroy()
	end
	held.visual = nil
end

local function clearCarry(player: Player): Carry?
	local held = carrying[player]
	if not held then
		return nil
	end
	destroyCarryVisual(held)
	carrying[player] = nil
	player:SetAttribute(Attributes.CarriedEggTier, "")
	return held
end

function EggService.isCarrying(player: Player): boolean
	return carrying[player] ~= nil
end

function EggService.carriedTier(player: Player): string
	local held = carrying[player]
	return if held then held.tier else ""
end

-- Catch, reset, or leaving. The long respawn is replaced by the short return
-- cooldown so the egg is not stuck on a player who is no longer holding it.
function EggService.returnCarried(player: Player)
	local held = clearCarry(player)
	if not held then
		return
	end
	setCooldown(player, held.slotId, workspace:GetServerTimeNow() + Config.Nest.CatchReturnCooldown)
end

local function attachVisual(player: Player, tierName: Types.TierName): BasePart?
	local root = Character.root(player)
	if not root or not root.Parent then
		return nil
	end
	local tier = Config.Tiers[tierName]
	local egg = Instance.new("Part")
	egg.Name = "CarriedEgg"
	egg.Shape = Enum.PartType.Ball
	egg.Size = Vector3.new(2, 2.6, 2)
	egg.Color = rgb(tier.Color)
	egg.Material = Enum.Material.SmoothPlastic
	egg.Anchored = false
	egg.CanCollide = false
	egg.CanQuery = false
	egg.CanTouch = false
	egg.Massless = true
	egg.CFrame = root.CFrame * CFrame.new(0, 1.2, -1.6)
	RenderPrep.prepare(egg)
	egg.Parent = root.Parent
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = egg
	weld.Parent = egg
	return egg
end

local function insideGate(position: Vector3, gate: BasePart): boolean
	local localPos = gate.CFrame:PointToObjectSpace(position)
	local half = gate.Size * 0.5 + Vector3.new(1, 2, 1)
	return math.abs(localPos.X) <= half.X and math.abs(localPos.Y) <= half.Y and math.abs(localPos.Z) <= half.Z
end

local function ownGate(player: Player): BasePart?
	local penId = MapQuery.numberAttribute(player, Attributes.PenId)
	if penId == nil then
		return nil
	end
	for _, gate in MapQuery.parts(Tags.HomeGate) do
		if MapQuery.numberAttribute(gate, Attributes.PenId) == penId then
			return gate
		end
	end
	return nil
end

local function tryGrab(player: Player, pedestal: BasePart)
	local began = holdBegan[player]
	holdBegan[player] = nil
	if began == nil or began.pedestal ~= pedestal then
		return
	end
	if not PromptHold.accepted(began.at, workspace:GetServerTimeNow(), Config.Nest.HoldSeconds) then
		return
	end
	if not ProfileService.isLoaded(player) then
		return
	end
	if carrying[player] then
		return
	end
	if player:GetAttribute(Attributes.IsHidden) == true or player:GetAttribute(Attributes.IsStunned) == true then
		return
	end
	local slotId = MapQuery.numberAttribute(pedestal, Attributes.SlotId)
	local tierAttribute = pedestal:GetAttribute(Attributes.Tier)
	if slotId == nil then
		return
	end
	local tierName: Types.TierName
	if
		tierAttribute == "Common"
		or tierAttribute == "Uncommon"
		or tierAttribute == "Rare"
		or tierAttribute == "Epic"
	then
		tierName = tierAttribute
	else
		return
	end
	local profile = ProfileService.get(player)
	if not profile then
		return
	end
	local readyAt = profile.eggCooldowns[tostring(slotId)] or 0
	if workspace:GetServerTimeNow() < readyAt then
		return
	end
	if not PenService.hasRoom(player) then
		return
	end
	local position = MovementService.position(player)
	if not position then
		return
	end
	local tier = Config.Tiers[tierName]
	local distance = Character.flatDistance(position, pedestal.Position)
	if distance > tier.GrabDistance + Config.Nest.GrabDistanceSlack then
		return
	end

	local respawnAt = workspace:GetServerTimeNow() + tier.RespawnSeconds
	setCooldown(player, slotId, respawnAt)
	carrying[player] = {
		tier = tierName,
		slotId = slotId,
		visual = attachVisual(player, tierName),
	}
	player:SetAttribute(Attributes.CarriedEggTier, tierName)
	Remotes.get("EggGrabbed"):FireClient(player, slotId, tierName)
	Telemetry.tier("egg_grabbed", player, tierName)
end

local function tryDeliver(player: Player)
	local held = carrying[player]
	if not held or player:GetAttribute(Attributes.IsHidden) == true then
		return
	end
	local position = MovementService.position(player)
	local gate = ownGate(player)
	if not position or not gate or not insideGate(position, gate) then
		return
	end
	local tierName: Types.TierName
	if held.tier == "Common" or held.tier == "Uncommon" or held.tier == "Rare" or held.tier == "Epic" then
		tierName = held.tier
	else
		return
	end
	local placed = PenService.place(player, tierName)
	if not placed then
		return
	end
	clearCarry(player)
	Remotes.get("EggDelivered"):FireClient(player, held.slotId, tierName, placed.index, placed.hatchAt)
	Telemetry.tier("egg_delivered", player, tierName)
	ProfileService.saveSoon(player)
end

local function dress(pedestal: BasePart)
	local tierAttribute = pedestal:GetAttribute(Attributes.Tier)
	if type(tierAttribute) ~= "string" or not Types.isTierName(tierAttribute) then
		warn(`{Config.LogPrefix}[Server] EggSlot "{pedestal:GetFullName()}" is missing a Tier attribute`)
		return
	end
	local tierName = tierAttribute :: Types.TierName
	local tier = Config.Tiers[tierName]

	if not pedestal:FindFirstChild("EggVisual") then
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

	if pedestal:FindFirstChild("GrabPrompt") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "GrabPrompt"
	prompt.ActionText = "Grab"
	prompt.ObjectText = tier.EggName
	prompt.HoldDuration = Config.Nest.HoldSeconds
	prompt.MaxActivationDistance = tier.GrabDistance
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Parent = pedestal
	prompt.PromptButtonHoldBegan:Connect(function(player: Player)
		local position = MovementService.position(player)
		if position == nil then
			return
		end
		if Character.flatDistance(position, pedestal.Position) > tier.GrabDistance + Config.Nest.GrabDistanceSlack then
			return
		end
		holdBegan[player] = { at = workspace:GetServerTimeNow(), pedestal = pedestal }
	end)
	prompt.PromptButtonHoldEnded:Connect(function(player: Player)
		local began = holdBegan[player]
		if began == nil or began.pedestal ~= pedestal then
			return
		end
		-- Triggered may run in this same turn. Drop the stamp after that so a
		-- finished hold cannot be fired again later.
		task.defer(function()
			if holdBegan[player] == began then
				holdBegan[player] = nil
			end
		end)
	end)
	prompt.Triggered:Connect(function(player: Player)
		tryGrab(player, pedestal)
	end)
end

-- Delivery check. init.server.luau runs it on Heartbeat after MovementService.step.
function EggService.step()
	for _, player in Players:GetPlayers() do
		tryDeliver(player)
	end
end

function EggService.start()
	local function onEgg(inst: Instance)
		if inst:IsA("BasePart") then
			dress(inst)
		end
	end
	CollectionService:GetInstanceAddedSignal(Tags.EggSlot):Connect(onEgg)
	MapReady.waitFor(Tags.EggSlot)
	for _, inst in CollectionService:GetTagged(Tags.EggSlot) do
		onEgg(inst)
	end

	local function drop(player: Player)
		if carrying[player] then
			EggService.returnCarried(player)
		end
	end
	local function watch(player: Player)
		player.CharacterRemoving:Connect(function()
			drop(player)
		end)
	end
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(function(player: Player)
		holdBegan[player] = nil
		drop(player)
	end)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
end

return table.freeze(EggService)
