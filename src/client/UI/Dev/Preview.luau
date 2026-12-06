--!strict
-- Studio-only demo. Live servers never enter this module's body past the IsStudio check.
-- Michael turns it on by setting ReplicatedStorage attribute UIPreview (boolean) = true.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local FeedbackPopups = require(script.Parent.Parent.Popups.FeedbackPopups)

local Preview = {}

local started = false
local running = false
local folder: Folder? = nil

-- Fixture numbers for the Studio demo only. They are not shop prices or design rates.
local function applyFixtures(player: Player)
	player:SetAttribute("Cash", 1240)
	player:SetAttribute("Stamina", 100)
	player:SetAttribute("StaminaMax", 100)
	player:SetAttribute("MoveMode", "Walk")
	player:SetAttribute("CarriedEggTier", "")
	player:SetAttribute("IsHidden", false)
	player:SetAttribute("PenLevel", 1)
	player:SetAttribute("PenSlotsUnlocked", 4)
	player:SetAttribute("NextPenCost", 250)
	player:SetAttribute("HoardAmount", 120)
	player:SetAttribute("HoardCap", 200)
	player:SetAttribute("DogAlert", 40)
end

local function spawnCradles()
	if folder then
		folder:Destroy()
	end
	local created = Instance.new("Folder")
	created.Name = "DEH_UIPreviewCradles"
	created.Parent = Workspace
	folder = created
	local camera = Workspace.CurrentCamera
	local origin = if camera then camera.CFrame else CFrame.new(0, 5, 0)
	local now = Workspace:GetServerTimeNow()
	local specs = {
		{ name = "PreviewEmpty", occupied = false, locked = false, tier = "", ends = nil :: number? },
		{ name = "PreviewLocked", occupied = false, locked = true, tier = "", ends = nil },
		{ name = "PreviewRare", occupied = true, locked = false, tier = "Rare", ends = now + 12 },
		{ name = "PreviewEpic", occupied = true, locked = false, tier = "Epic", ends = now - 2 },
	}
	for index, spec in specs do
		local part = Instance.new("Part")
		part.Name = spec.name
		part.Anchored = true
		part.CanCollide = false
		part.Size = Vector3.new(2, 2, 2)
		part.Transparency = 0.35
		part.CFrame = origin * CFrame.new((index - 2.5) * 3, 1, -14)
		part:SetAttribute("Occupied", spec.occupied)
		part:SetAttribute("Locked", spec.locked)
		part:SetAttribute("Tier", spec.tier)
		if spec.ends ~= nil then
			part:SetAttribute("HatchEndsAt", spec.ends)
		end
		part.Parent = created
		CollectionService:AddTag(part, "PenCradle")
	end
end

local function schedule(player: Player)
	local levels = { 100, 70, 35, 12, 100 }
	task.spawn(function()
		local index = 1
		while running do
			player:SetAttribute("Stamina", levels[index])
			index = index % #levels + 1
			task.wait(2.4)
		end
	end)
	task.delay(2, function()
		if not running then
			return
		end
		player:SetAttribute("Cash", 1480)
	end)
	task.delay(3.2, function()
		if running then
			FeedbackPopups.showDelivered("Rare")
		end
	end)
	task.delay(5, function()
		if running then
			player:SetAttribute("CarriedEggTier", "Rare")
			player:SetAttribute("MoveMode", "Walk")
		end
	end)
	task.delay(7.2, function()
		if not running then
			return
		end
		player:SetAttribute("CarriedEggTier", "")
		FeedbackPopups.showCaught()
	end)
	task.delay(9, function()
		if running then
			player:SetAttribute("IsHidden", true)
			player:SetAttribute("DogAlert", "Chase")
		end
	end)
	task.delay(12, function()
		if running then
			player:SetAttribute("IsHidden", false)
			player:SetAttribute("DogAlert", 10)
			player:SetAttribute("HoardAmount", 0)
		end
	end)
end

local function begin()
	if running then
		return
	end
	running = true
	local player = Players.LocalPlayer
	applyFixtures(player)
	spawnCradles()
	schedule(player)
	print("[DragonEggHeist][UI] Preview on (ReplicatedStorage.UIPreview). Demo attributes are local only.")
end

function Preview.start()
	if started then
		return
	end
	started = true
	if not RunService:IsStudio() then
		return
	end
	local function consider()
		if ReplicatedStorage:GetAttribute("UIPreview") == true then
			begin()
		end
	end
	ReplicatedStorage:GetAttributeChangedSignal("UIPreview"):Connect(consider)
	consider()
end

function Preview.destroy()
	running = false
	if folder then
		folder:Destroy()
		folder = nil
	end
	started = false
end

return table.freeze(Preview)
