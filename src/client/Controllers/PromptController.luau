--!strict
-- Buy and collect prompts are created by the server. This client is the only
-- place that fires the matching remotes, so a prompt trigger can't purchase
-- twice. Parts may stream in later, so prompts are waited for.
-- https://create.roblox.com/docs/reference/engine/classes/ProximityPrompt#Triggered

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Tags = require(ReplicatedStorage.Shared.Tags)

local PromptController = {}

local function bind(part: Instance, promptName: string, fire: () -> ())
	task.spawn(function()
		local prompt = part:WaitForChild(promptName, 20)
		if not prompt or not prompt:IsA("ProximityPrompt") or part.Parent == nil then
			return
		end
		prompt.Triggered:Connect(function()
			fire()
		end)
	end)
end

function PromptController.start()
	local player = Players.LocalPlayer
	local buy = Remotes.get("RequestBuyPenSlot")
	local collect = Remotes.get("RequestCollectHoard")
	local bound: { [Instance]: boolean } = {}

	local function watchPost(inst: Instance)
		if bound[inst] then
			return
		end
		bound[inst] = true
		bind(inst, "BuyPrompt", function()
			local cost = player:GetAttribute(Attributes.NextPenCost)
			local prompt = inst:FindFirstChild("BuyPrompt")
			if prompt and prompt:IsA("ProximityPrompt") and type(cost) == "number" then
				prompt.ActionText = if cost > 0 then `Expand {cost}` else "Maxed"
			end
			buy:FireServer()
		end)
	end

	local function watchPad(inst: Instance)
		if bound[inst] then
			return
		end
		bound[inst] = true
		bind(inst, "CollectPrompt", function()
			collect:FireServer()
		end)
	end

	for _, inst in CollectionService:GetTagged(Tags.ExpansionPost) do
		watchPost(inst)
	end
	for _, inst in CollectionService:GetTagged(Tags.HoardPad) do
		watchPad(inst)
	end
	CollectionService:GetInstanceAddedSignal(Tags.ExpansionPost):Connect(watchPost)
	CollectionService:GetInstanceAddedSignal(Tags.HoardPad):Connect(watchPad)

	local function retitleHide(prompt: ProximityPrompt)
		local hidden = player:GetAttribute(Attributes.IsHidden) == true
		prompt.ActionText = if hidden then "Leave" else "Hide"
	end

	local function watchHide(inst: Instance)
		task.spawn(function()
			local prompt = inst:WaitForChild("HidePrompt", 20)
			if not prompt or not prompt:IsA("ProximityPrompt") then
				return
			end
			retitleHide(prompt)
			prompt.PromptShown:Connect(function()
				retitleHide(prompt)
			end)
			player:GetAttributeChangedSignal(Attributes.IsHidden):Connect(function()
				retitleHide(prompt)
			end)
		end)
	end
	for _, inst in CollectionService:GetTagged(Tags.HideSpot) do
		watchHide(inst)
	end
	CollectionService:GetInstanceAddedSignal(Tags.HideSpot):Connect(watchHide)
end

return table.freeze(PromptController)
