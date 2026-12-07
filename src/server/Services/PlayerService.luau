--!strict
-- Puts the contract attributes on each player, shows Cash on the leaderboard,
-- and drops the character on that player's pen spawn. Personal pens are the
-- tagged PlayerSpawn parts (PenId 1..MaxPlayers).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local Tags = require(ReplicatedStorage.Shared.Tags)
local Character = require(script.Parent.Parent.Character)
local MapQuery = require(script.Parent.Parent.MapQuery)
local MapReady = require(script.Parent.Parent.MapReady)
local MovementService = require(script.Parent.MovementService)

local PlayerService = {}

local taken: { [number]: Player? } = {}

local function claimPen(player: Player): number
	local spawns = MapQuery.sortedParts(Tags.PlayerSpawn, Attributes.PenId)
	for _, spawn in spawns do
		local penId = MapQuery.numberAttribute(spawn, Attributes.PenId)
		if penId and taken[penId] == nil then
			taken[penId] = player
			return penId
		end
	end
	return 1
end

local function releasePen(player: Player)
	local found: number? = nil
	for penId, owner in taken do
		if owner == player then
			found = penId
			break
		end
	end
	if found ~= nil then
		taken[found] = nil
	end
end

local function spawnPartFor(penId: number): BasePart?
	for _, spawn in MapQuery.parts(Tags.PlayerSpawn) do
		if MapQuery.numberAttribute(spawn, Attributes.PenId) == penId then
			return spawn
		end
	end
	return nil
end

local function placeCharacter(player: Player, character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 8)
	if not root or not root:IsA("BasePart") or character.Parent == nil then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local penId = MapQuery.numberAttribute(player, Attributes.PenId) or 1
	local spawn = spawnPartFor(penId)
	if not spawn then
		warn(`{Config.LogPrefix}[Server] No PlayerSpawn for pen {penId}`)
		return
	end
	local hip = if humanoid then humanoid.HipHeight else 2
	local stand = spawn.Position + Vector3.new(0, spawn.Size.Y * 0.5 + hip + root.Size.Y * 0.5 + 1, 0)
	-- Face the nest (negative Z in the greybox). lookAt points the character's
	-- face at the target.
	local target = stand + Vector3.new(0, 0, -8)
	Character.setNetworkOwner(root, nil)
	character:PivotTo(CFrame.lookAt(stand, target))
	MovementService.place(player, root)
	Character.setNetworkOwner(root, player)
end

local function writeDefaults(player: Player, penId: number)
	player:SetAttribute(Attributes.PenId, penId)
	player:SetAttribute(Attributes.Cash, 0)
	player:SetAttribute(Attributes.CarriedEggTier, "")
	player:SetAttribute(Attributes.Stamina, Config.Movement.StaminaMax)
	player:SetAttribute(Attributes.StaminaMax, Config.Movement.StaminaMax)
	player:SetAttribute(Attributes.MoveMode, "Walk")
	player:SetAttribute(Attributes.IsHidden, false)
	player:SetAttribute(Attributes.IsStunned, false)
	player:SetAttribute(Attributes.PenLevel, 0)
	player:SetAttribute(Attributes.PenSlotsUnlocked, Config.Pen.StartingSlots)
	player:SetAttribute(Attributes.NextPenCost, Config.Pen.LevelCost[1] or 0)
	player:SetAttribute(Attributes.HoardAmount, 0)
	player:SetAttribute(Attributes.HoardCap, Config.Hoard.CapFloor)
	player:SetAttribute(Attributes.DogAlert, "Patrol")
	player:SetAttribute(Attributes.DogAwareness, 0)
	for slotId = 1, Config.Nest.SlotCount do
		player:SetAttribute(Attributes.eggCooldown(slotId), 0)
	end

	local foundStats = player:FindFirstChild("leaderstats")
	local leaderstats: Instance
	if foundStats == nil then
		local folder = Instance.new("Folder")
		folder.Name = "leaderstats"
		folder.Parent = player
		leaderstats = folder
	else
		leaderstats = foundStats
	end
	local foundCash = leaderstats:FindFirstChild("Cash")
	local cash: Instance
	if foundCash == nil then
		local value = Instance.new("IntValue")
		value.Name = "Cash"
		value.Parent = leaderstats
		cash = value
	else
		cash = foundCash
	end
	if cash:IsA("IntValue") then
		cash.Value = 0
	end
end

local function onPlayer(player: Player)
	local penId = claimPen(player)
	writeDefaults(player, penId)
	local function placeSoon(character: Model)
		task.spawn(function()
			placeCharacter(player, character)
			-- The default spawn can move the character again on the same frame.
			task.wait(0.2)
			if character.Parent then
				placeCharacter(player, character)
			end
		end)
	end

	player.CharacterAdded:Connect(placeSoon)
	if player.Character then
		placeSoon(player.Character)
	end
end

function PlayerService.start()
	MapReady.waitFor(Tags.PlayerSpawn)
	Players.PlayerAdded:Connect(onPlayer)
	Players.PlayerRemoving:Connect(releasePen)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
end

return table.freeze(PlayerService)
