--!strict
-- Cradles, hatch timestamps, hoard, collect, pen expansion, and release.
-- Hatch time is a server timestamp, so a rejoin finishes an egg that was
-- already due. Release pays 0 cash.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local OfflinePay = require(ReplicatedStorage.Shared.Logic.OfflinePay)
local PenMath = require(ReplicatedStorage.Shared.Logic.PenMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Tags = require(ReplicatedStorage.Shared.Tags)
local Types = require(ReplicatedStorage.Shared.Types)
local Billboard = require(script.Parent.Parent.Billboard)
local MapReady = require(script.Parent.Parent.MapReady)
local Character = require(script.Parent.Parent.Character)
local MapQuery = require(script.Parent.Parent.MapQuery)
local RateLimiter = require(script.Parent.Parent.RateLimiter)
local RemoteGuard = require(script.Parent.Parent.RemoteGuard)
local RenderPrep = require(script.Parent.Parent.RenderPrep)
local Telemetry = require(script.Parent.Parent.Telemetry)
local MovementService = require(script.Parent.MovementService)
local ProfileService = require(script.Parent.ProfileService)

local PenService = {}

local started = false
local labelTick = 0

type Dragon = {
	slot: number,
	tier: string,
	hatchAt: number,
}

type Placement = {
	index: number,
	hatchAt: number,
}

local remainder: { [Player]: number } = {}
local dwell: { [Player]: number } = {}
local confirm: { [Player]: { index: number, untilTime: number, readyAt: number } } = {}

local syncPlayer: (Player) -> ()
local onRelease: (Player, BasePart) -> ()

local function rgb(channels: { number }): Color3
	return Color3.fromRGB(channels[1], channels[2], channels[3])
end

local function penConfig(): PenMath.PenConfig
	return {
		StartingSlots = Config.Pen.StartingSlots,
		MaxLevel = Config.Pen.MaxLevel,
		LevelCost = Config.Pen.LevelCost,
		CapFloor = Config.Hoard.CapFloor,
		CapSeconds = Config.Hoard.CapSeconds,
	}
end

local function penIdOf(player: Player): number?
	return MapQuery.numberAttribute(player, Attributes.PenId)
end

local function ownPart(player: Player, tag: string): BasePart?
	local penId = penIdOf(player)
	if penId == nil then
		return nil
	end
	for _, part in MapQuery.parts(tag) do
		if MapQuery.numberAttribute(part, Attributes.PenId) == penId then
			return part
		end
	end
	return nil
end

local function closeTo(player: Player, part: BasePart, maxDistance: number): boolean
	local position = MovementService.position(player)
	if not position then
		return false
	end
	local delta = position - part.Position
	local flat = Vector3.new(delta.X, 0, delta.Z).Magnitude
	return flat <= maxDistance and math.abs(delta.Y) <= 14
end

local function dragonOn(profile: { dragons: { Dragon } }, slot: number): Dragon?
	for _, dragon in profile.dragons do
		if dragon.slot == slot then
			return dragon
		end
	end
	return nil
end

local function slotsOf(player: Player): number
	local profile = ProfileService.get(player)
	if not profile then
		return Config.Pen.StartingSlots
	end
	return PenMath.slotsForLevel(profile.penLevel, penConfig())
end

function PenService.hasRoom(player: Player): boolean
	local profile = ProfileService.get(player)
	if not profile then
		return false
	end
	local used: { [number]: boolean } = {}
	for _, dragon in profile.dragons do
		used[dragon.slot] = true
	end
	local slots = slotsOf(player)
	for index = 1, slots do
		if not used[index] then
			return true
		end
	end
	return false
end

local function labelCradle(cradle: BasePart, text: string, color: Color3)
	Billboard.label(cradle, "CradleBillboard", text, {
		size = UDim2.fromOffset(160, 36),
		offset = Vector3.new(0, 2.4, 0),
		maxDistance = 40,
		alwaysOnTop = false,
		textColor = color,
	})
end

local function clearVisuals(cradle: BasePart, keep: string?)
	for _, name in { "HatchingEgg", "DragonVisual" } do
		if name ~= keep then
			local child = cradle:FindFirstChild(name)
			if child then
				child:Destroy()
			end
		end
	end
end

local function ensureEgg(cradle: BasePart, tierName: Types.TierName, wobble: boolean)
	clearVisuals(cradle, "HatchingEgg")
	local existing = cradle:FindFirstChild("HatchingEgg")
	local egg: BasePart
	if existing and existing:IsA("BasePart") then
		egg = existing
	else
		local created = Instance.new("Part")
		created.Name = "HatchingEgg"
		created.Shape = Enum.PartType.Ball
		created.Size = Vector3.new(2.2, 2.8, 2.2)
		created.Material = Enum.Material.SmoothPlastic
		created.Anchored = true
		created.CanCollide = false
		created.CanQuery = false
		created.CanTouch = false
		created.Parent = cradle
		RenderPrep.prepare(created)
		egg = created
	end
	local tier = Config.Tiers[tierName]
	egg.Color = rgb(tier.Color)
	local spin = if wobble then math.sin(os.clock() * 8) * 0.35 else 0
	egg.CFrame = cradle.CFrame * CFrame.new(0, cradle.Size.Y * 0.5 + 1.4, 0) * CFrame.Angles(0, 0, spin)
end

local function ensureDragon(cradle: BasePart, tierName: Types.TierName)
	clearVisuals(cradle, "DragonVisual")
	if cradle:FindFirstChild("DragonVisual") then
		return
	end
	local tier = Config.Tiers[tierName]
	local model = Instance.new("Model")
	model.Name = "DragonVisual"
	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = Vector3.new(2.4, 1.6, 3.2)
	body.Color = rgb(tier.Color)
	body.Material = Enum.Material.SmoothPlastic
	body.Anchored = true
	body.CanCollide = false
	body.CanQuery = false
	body.CanTouch = false
	body.CFrame = cradle.CFrame * CFrame.new(0, cradle.Size.Y * 0.5 + 1.2, 0)
	body.Parent = model
	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = Vector3.new(1.4, 1.2, 1.4)
	head.Color = rgb(tier.Color)
	head.Material = Enum.Material.SmoothPlastic
	head.Anchored = true
	head.CanCollide = false
	head.CanQuery = false
	head.CanTouch = false
	head.CFrame = body.CFrame * CFrame.new(0, 0.8, -1.4)
	head.Parent = model
	RenderPrep.prepare(body)
	RenderPrep.prepare(head)
	model.PrimaryPart = body
	model.Parent = cradle
end

local function ensureReleasePrompt(player: Player, cradle: BasePart, tierName: Types.TierName)
	local tier = Config.Tiers[tierName]
	local existing = cradle:FindFirstChild("ReleasePrompt")
	local prompt: ProximityPrompt
	if existing and existing:IsA("ProximityPrompt") then
		prompt = existing
	else
		local created = Instance.new("ProximityPrompt")
		created.Name = "ReleasePrompt"
		created.KeyboardKeyCode = Enum.KeyCode.R
		created.RequiresLineOfSight = false
		created.MaxActivationDistance = 10
		created.Parent = cradle
		created.Triggered:Connect(function(who: Player)
			onRelease(who, cradle)
		end)
		prompt = created
	end
	local pending = confirm[player]
	local index = MapQuery.numberAttribute(cradle, Attributes.Index)
	local confirming = pending ~= nil and pending.index == index and workspace:GetServerTimeNow() <= pending.untilTime
	if not confirming then
		prompt.HoldDuration = Config.Pen.ReleaseHoldSeconds
		prompt.ActionText = "Release"
	end
	prompt.ObjectText = tier.DragonName
	prompt.Enabled = true
end

local function disableRelease(cradle: BasePart)
	local existing = cradle:FindFirstChild("ReleasePrompt")
	if existing and existing:IsA("ProximityPrompt") then
		existing.Enabled = false
	end
end

onRelease = function(player: Player, cradle: BasePart)
	local profile = ProfileService.get(player)
	local penId = penIdOf(player)
	local index = MapQuery.numberAttribute(cradle, Attributes.Index)
	if not profile or penId == nil or index == nil then
		return
	end
	if MapQuery.numberAttribute(cradle, Attributes.PenId) ~= penId then
		return
	end
	local dragon = dragonOn(profile, index)
	if not dragon or workspace:GetServerTimeNow() < dragon.hatchAt then
		return
	end
	local position = MovementService.position(player)
	if not position or Character.flatDistance(position, cradle.Position) > 12 then
		return
	end
	local pending = confirm[player]
	local timeNow = workspace:GetServerTimeNow()
	if pending and pending.index == index and timeNow <= pending.untilTime then
		if timeNow < pending.readyAt then
			return
		end
		confirm[player] = nil
		local kept: { Dragon } = {}
		for _, entry in profile.dragons do
			if entry.slot ~= index then
				table.insert(kept, entry)
			end
		end
		profile.dragons = kept
		ProfileService.publish(player)
		syncPlayer(player)
		Remotes.get("DragonReleased"):FireClient(player, index, dragon.tier)
		ProfileService.saveSoon(player)
		return
	end
	confirm[player] = {
		index = index,
		untilTime = timeNow + Config.Pen.ReleaseConfirmSeconds,
		readyAt = timeNow + Config.Pen.ReleaseHoldSeconds,
	}
	local prompt = cradle:FindFirstChild("ReleasePrompt")
	if prompt and prompt:IsA("ProximityPrompt") then
		prompt.ActionText = "Confirm release"
		task.delay(Config.Pen.ReleaseHoldSeconds, function()
			local pendingNow = confirm[player]
			if prompt.Parent and pendingNow and pendingNow.index == index then
				prompt.HoldDuration = 0
			end
		end)
		task.delay(Config.Pen.ReleaseConfirmSeconds, function()
			if prompt.Parent and prompt.ActionText == "Confirm release" then
				prompt.ActionText = "Release"
				prompt.HoldDuration = Config.Pen.ReleaseHoldSeconds
			end
		end)
	end
end

local function syncCradle(player: Player, cradle: BasePart, dragon: Dragon?)
	local index = MapQuery.numberAttribute(cradle, Attributes.Index) or 0
	local slots = slotsOf(player)
	local locked = index > slots and dragon == nil
	cradle:SetAttribute(Attributes.Locked, locked)
	if not dragon then
		cradle:SetAttribute(Attributes.Tier, "")
		cradle:SetAttribute(Attributes.HatchEndsAt, 0)
		cradle:SetAttribute(Attributes.Occupied, false)
		clearVisuals(cradle, nil)
		disableRelease(cradle)
		local text = if locked then `{index} · Locked` else `{index} · Empty`
		local color = if locked then Color3.fromRGB(180, 180, 190) else Color3.fromRGB(255, 236, 200)
		labelCradle(cradle, text, color)
		return
	end
	local rawTier = dragon.tier
	local tierName: Types.TierName
	if rawTier == "Common" or rawTier == "Uncommon" or rawTier == "Rare" or rawTier == "Epic" then
		tierName = rawTier
	else
		return
	end
	local tier = Config.Tiers[tierName]
	local timeNow = workspace:GetServerTimeNow()
	cradle:SetAttribute(Attributes.Tier, tierName)
	cradle:SetAttribute(Attributes.Occupied, true)
	if timeNow >= dragon.hatchAt then
		local previous = cradle:GetAttribute(Attributes.HatchEndsAt)
		cradle:SetAttribute(Attributes.HatchEndsAt, 0)
		ensureDragon(cradle, tierName)
		ensureReleasePrompt(player, cradle, tierName)
		labelCradle(cradle, `{index} · {tier.DragonName}`, rgb(tier.Color))
		if type(previous) == "number" and previous > 0 then
			ProfileService.publish(player)
			Remotes.get("DragonHatched"):FireClient(player, index, tierName)
			Telemetry.tier("dragon_hatched", player, tierName)
		end
		return
	end
	cradle:SetAttribute(Attributes.HatchEndsAt, dragon.hatchAt)
	local remaining = dragon.hatchAt - timeNow
	ensureEgg(cradle, tierName, remaining <= Config.Pen.WobbleSeconds)
	disableRelease(cradle)
	labelCradle(cradle, `{index} · {tier.EggName} {math.ceil(remaining)}s`, rgb(tier.Color))
end

syncPlayer = function(player: Player)
	local profile = ProfileService.get(player)
	local penId = penIdOf(player)
	if not profile or penId == nil then
		return
	end
	for _, cradle in MapQuery.parts(Tags.PenCradle) do
		if MapQuery.numberAttribute(cradle, Attributes.PenId) == penId then
			local index = MapQuery.numberAttribute(cradle, Attributes.Index)
			local dragon = if index then dragonOn(profile, index) else nil
			syncCradle(player, cradle, dragon)
		end
	end
	local pad = ownPart(player, Tags.HoardPad)
	if pad then
		Billboard.label(pad, "HoardLabel", `Hoard {profile.hoardAmount}`, {
			size = UDim2.fromOffset(160, 36),
			offset = Vector3.new(0, 3, 0),
			maxDistance = 50,
			alwaysOnTop = false,
			textColor = Color3.fromRGB(255, 214, 90),
		})
		local cap = player:GetAttribute(Attributes.HoardCap)
		local capNumber = if type(cap) == "number" and cap > 0 then cap else Config.Hoard.CapFloor
		local stage = if profile.hoardAmount <= 0
			then 0
			else math.clamp(
				math.ceil(profile.hoardAmount / capNumber * Config.Hoard.VisualStages),
				1,
				Config.Hoard.VisualStages
			)
		local pile = pad:FindFirstChild("HoardPile")
		if stage == 0 then
			if pile then
				pile:Destroy()
			end
		else
			local part: BasePart
			if pile and pile:IsA("BasePart") then
				part = pile
			else
				if pile then
					pile:Destroy()
				end
				local created = Instance.new("Part")
				created.Name = "HoardPile"
				created.Anchored = true
				created.CanCollide = false
				created.CanQuery = false
				created.CanTouch = false
				created.Material = Enum.Material.SmoothPlastic
				created.Color = Color3.fromRGB(255, 196, 64)
				created.Parent = pad
				RenderPrep.prepare(created)
				part = created
			end
			local height = 0.4 + stage * 0.45
			part.Size = Vector3.new(1.2 + stage * 0.35, height, 1.2 + stage * 0.35)
			part.CFrame = pad.CFrame * CFrame.new(0, pad.Size.Y * 0.5 + height * 0.5, 0)
		end
	end
	local post = ownPart(player, Tags.ExpansionPost)
	if post then
		local cost = player:GetAttribute(Attributes.NextPenCost)
		local text = if type(cost) == "number" and cost > 0 then `Expand · {cost}` else "Pen maxed"
		Billboard.label(post, "ExpandLabel", text, {
			size = UDim2.fromOffset(160, 36),
			offset = Vector3.new(0, 4.5, 0),
			maxDistance = 50,
			alwaysOnTop = false,
		})
	end
end

local function clearPen(penId: number)
	for _, cradle in MapQuery.parts(Tags.PenCradle) do
		if MapQuery.numberAttribute(cradle, Attributes.PenId) == penId then
			cradle:SetAttribute(Attributes.Tier, "")
			cradle:SetAttribute(Attributes.HatchEndsAt, 0)
			cradle:SetAttribute(Attributes.Occupied, false)
			local index = MapQuery.numberAttribute(cradle, Attributes.Index) or 0
			local locked = index > Config.Pen.StartingSlots
			cradle:SetAttribute(Attributes.Locked, locked)
			clearVisuals(cradle, nil)
			disableRelease(cradle)
			local text = if locked then `{index} · Locked` else `{index} · Empty`
			labelCradle(cradle, text, Color3.fromRGB(255, 236, 200))
		end
	end
end

function PenService.place(player: Player, tierName: Types.TierName): Placement?
	local profile = ProfileService.get(player)
	if not profile or not PenService.hasRoom(player) then
		return nil
	end
	local penId = penIdOf(player)
	if penId == nil then
		return nil
	end
	local used: { [number]: boolean } = {}
	for _, dragon in profile.dragons do
		used[dragon.slot] = true
	end
	local slots = slotsOf(player)
	local index: number? = nil
	for slot = 1, slots do
		if not used[slot] then
			index = slot
			break
		end
	end
	if index == nil then
		return nil
	end
	local tier = Config.Tiers[tierName]
	local hatchSeconds = if profile.tutorialDone then tier.HatchSeconds else Config.Pen.FirstHatchSeconds
	local hatchAt = workspace:GetServerTimeNow() + hatchSeconds
	local record: { slot: number, tier: string, hatchAt: number } = {
		slot = index,
		tier = tierName,
		hatchAt = hatchAt,
	}
	table.insert(profile.dragons, record)
	profile.tutorialDone = true
	profile.mercyStreak = 0
	ProfileService.publish(player)
	syncPlayer(player)
	return { index = index, hatchAt = hatchAt }
end

local function collect(player: Player)
	local profile = ProfileService.get(player)
	local pad = ownPart(player, Tags.HoardPad)
	if not profile or not pad or profile.hoardAmount <= 0 then
		return
	end
	if not closeTo(player, pad, Config.Hoard.CollectDistance) then
		return
	end
	local amount = profile.hoardAmount
	profile.hoardAmount = 0
	profile.cash += amount
	remainder[player] = 0
	ProfileService.publish(player)
	syncPlayer(player)
	Remotes.get("HoardCollected"):FireClient(player, amount, ProfileService.displayCash(player))
	ProfileService.saveSoon(player)
end

local function buy(player: Player)
	local profile = ProfileService.get(player)
	local post = ownPart(player, Tags.ExpansionPost)
	if not profile or not post then
		return
	end
	if not closeTo(player, post, Config.Pen.BuyDistance) then
		return
	end
	local cost = PenMath.costForNext(profile.penLevel, penConfig())
	if cost <= 0 or not ProfileService.spend(player, cost) then
		return
	end
	profile.penLevel += 1
	ProfileService.publish(player)
	syncPlayer(player)
	local slots = PenMath.slotsForLevel(profile.penLevel, penConfig())
	Remotes.get("PenSlotBought"):FireClient(player, profile.penLevel, slots, cost, ProfileService.displayCash(player))
	Telemetry.line(`upgrade_bought player={player.Name} level={profile.penLevel} cost={cost}`)
	ProfileService.saveSoon(player)
end

local function accrue(player: Player, dt: number)
	local profile = ProfileService.get(player)
	if not profile then
		return
	end
	local pay = {
		offlineRate = Config.Hoard.OfflineRate,
		maxSeconds = Config.Hoard.OfflineMaxSeconds,
		capFloor = Config.Hoard.CapFloor,
		capSeconds = Config.Hoard.CapSeconds,
		cashPerSecond = {
			Common = Config.Tiers.Common.CashPerSecond,
			Uncommon = Config.Tiers.Uncommon.CashPerSecond,
			Rare = Config.Tiers.Rare.CashPerSecond,
			Epic = Config.Tiers.Epic.CashPerSecond,
		},
	}
	local income = OfflinePay.incomePerSecond(profile.dragons, workspace:GetServerTimeNow(), pay)
	local cap = PenMath.hoardCap(income, penConfig())
	remainder[player] = (remainder[player] or 0) + income * dt
	local gain = math.floor(remainder[player])
	if gain > 0 then
		remainder[player] -= gain
		local before = profile.hoardAmount
		profile.hoardAmount = math.min(cap, profile.hoardAmount + gain)
		if profile.hoardAmount ~= before then
			ProfileService.publish(player)
		end
	end
end

local function dressCradle(cradle: BasePart)
	local index = MapQuery.numberAttribute(cradle, Attributes.Index)
	if index == nil then
		warn(`{Config.LogPrefix}[Server] PenCradle "{cradle:GetFullName()}" is missing Index`)
		return
	end
	if cradle:GetAttribute(Attributes.Occupied) ~= true then
		cradle:SetAttribute(Attributes.Tier, "")
		cradle:SetAttribute(Attributes.HatchEndsAt, 0)
		cradle:SetAttribute(Attributes.Occupied, false)
		cradle:SetAttribute(Attributes.Locked, index > Config.Pen.StartingSlots)
		local locked = index > Config.Pen.StartingSlots
		local text = if locked then `{index} · Locked` else `{index} · Empty`
		labelCradle(cradle, text, if locked then Color3.fromRGB(180, 180, 190) else Color3.fromRGB(255, 236, 200))
	end
end

local function addPrompt(part: BasePart, name: string, action: string, distance: number)
	if part:FindFirstChild(name) then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt.ActionText = action
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = distance
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
end

function PenService.start()
	local function onCradle(inst: Instance)
		if inst:IsA("BasePart") then
			dressCradle(inst)
		end
	end
	CollectionService:GetInstanceAddedSignal(Tags.PenCradle):Connect(onCradle)
	CollectionService:GetInstanceAddedSignal(Tags.HoardPad):Connect(function(inst: Instance)
		if inst:IsA("BasePart") then
			addPrompt(inst, "CollectPrompt", "Collect", Config.Hoard.CollectDistance)
		end
	end)
	CollectionService:GetInstanceAddedSignal(Tags.ExpansionPost):Connect(function(inst: Instance)
		if inst:IsA("BasePart") then
			addPrompt(inst, "BuyPrompt", "Expand", Config.Pen.BuyDistance)
		end
	end)
	MapReady.waitFor(Tags.PenCradle)
	for _, cradle in MapQuery.parts(Tags.PenCradle) do
		onCradle(cradle)
	end
	for _, pad in MapQuery.parts(Tags.HoardPad) do
		addPrompt(pad, "CollectPrompt", "Collect", Config.Hoard.CollectDistance)
	end
	for _, post in MapQuery.parts(Tags.ExpansionPost) do
		addPrompt(post, "BuyPrompt", "Expand", Config.Pen.BuyDistance)
	end

	ProfileService.onLoaded(function(player: Player)
		remainder[player] = 0
		syncPlayer(player)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		local penId = penIdOf(player)
		remainder[player] = nil
		dwell[player] = nil
		confirm[player] = nil
		if penId then
			clearPen(penId)
		end
	end)

	local buyLimit = Config.RemoteLimits.RequestBuyPenSlot
	local collectLimit = Config.RemoteLimits.RequestCollectHoard
	RemoteGuard.onServerEvent(Remotes.get("RequestBuyPenSlot"), {
		validate = function(...: any): boolean
			return select("#", ...) == 0
		end,
		limiter = RateLimiter.new(buyLimit.MaxRequests, buyLimit.PerSeconds),
	}, function(player: Player)
		buy(player)
	end)
	RemoteGuard.onServerEvent(Remotes.get("RequestCollectHoard"), {
		validate = function(...: any): boolean
			return select("#", ...) == 0
		end,
		limiter = RateLimiter.new(collectLimit.MaxRequests, collectLimit.PerSeconds),
	}, function(player: Player)
		local pad = ownPart(player, Tags.HoardPad)
		local profile = ProfileService.get(player)
		if not pad or not profile or profile.hoardAmount <= 0 then
			return
		end
		if not closeTo(player, pad, Config.Hoard.CollectDistance) then
			return
		end
		-- Start the dwell. The heartbeat collects after CollectSeconds.
		if dwell[player] == nil then
			dwell[player] = 0
		end
	end)

	started = true
end

-- Hoard accrual, dwell collect, and labels. init.server.luau runs it on
-- Heartbeat after MovementService.step, so closeTo reads this frame's sample.
function PenService.step(dt: number)
	if not started then
		return
	end
	labelTick += dt
	local refresh = labelTick >= 0.25
	if refresh then
		labelTick = 0
	end
	for _, player in Players:GetPlayers() do
		if ProfileService.isLoaded(player) then
			accrue(player, dt)
			local pad = ownPart(player, Tags.HoardPad)
			local profile = ProfileService.get(player)
			if pad and profile and profile.hoardAmount > 0 and closeTo(player, pad, Config.Hoard.CollectDistance) then
				dwell[player] = (dwell[player] or 0) + dt
				if (dwell[player] or 0) >= Config.Hoard.CollectSeconds then
					dwell[player] = 0
					collect(player)
				end
			else
				dwell[player] = 0
			end
			if refresh then
				syncPlayer(player)
			end
		end
	end
end

return table.freeze(PenService)
