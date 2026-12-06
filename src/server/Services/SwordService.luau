--!strict
-- Gives every player the placeholder sword. The sword is a Tool, not part of
-- the character, so a later sword can replace the one in SwordTemplates.
-- Equipping welds the Handle to the character's RightHand.
-- https://create.roblox.com/docs/reference/engine/classes/Tool

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local RenderPrep = require(script.Parent.Parent.RenderPrep)

local SwordService = {}

local function templates(): Folder
	local existing = ReplicatedStorage:FindFirstChild("SwordTemplates")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "SwordTemplates"
	folder.Parent = ReplicatedStorage
	return folder
end

local function placeholder(): Tool
	local tool = Instance.new("Tool")
	tool.Name = "PlaceholderSword"
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	tool.ToolTip = "Bonk"
	tool:SetAttribute("Range", Config.Bonk.Range)
	tool:SetAttribute("Cooldown", Config.Bonk.CooldownSeconds)
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.35, 3.4, 0.35)
	handle.Color = Color3.fromRGB(214, 176, 96)
	handle.Material = Enum.Material.SmoothPlastic
	handle.CanCollide = false
	handle.Massless = true
	RenderPrep.prepare(handle)
	handle.Parent = tool
	-- Blade points out of the hand. RightHand grips the Handle when equipped.
	tool.Grip = CFrame.new(0, 0, -1.2) * CFrame.Angles(math.rad(-90), 0, 0)
	return tool
end

local function templateTool(): Tool
	local folder = templates()
	local found = folder:FindFirstChildWhichIsA("Tool")
	if found then
		return found
	end
	local created = placeholder()
	created.Parent = folder
	return created
end

local function give(player: Player, character: Model)
	local template = templateTool()
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack == nil then
		local waited = player:WaitForChild("Backpack", 8)
		if waited and waited:IsA("Backpack") then
			backpack = waited
		end
	end
	if backpack == nil then
		return
	end
	if backpack:FindFirstChild(template.Name) or character:FindFirstChild(template.Name) then
		return
	end
	local tool = template:Clone()
	tool.Parent = backpack
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil then
		local waited = character:WaitForChild("Humanoid", 8)
		if waited and waited:IsA("Humanoid") then
			humanoid = waited
		end
	end
	if humanoid and tool.Parent then
		humanoid:EquipTool(tool)
	end
end

local function watch(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		give(player, character)
	end)
	if player.Character then
		task.spawn(give, player, player.Character)
	end
end

function SwordService.start()
	templateTool()
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
end

return table.freeze(SwordService)
