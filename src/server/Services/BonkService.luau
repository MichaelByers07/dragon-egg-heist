--!strict
-- Bonk. The client only asks. The server checks the arc, the cooldown, and
-- whether this player is allowed to swing, then asks the dog brain.
-- A hit makes a short noise the dog can hear even if the dog is immune.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Tags = require(ReplicatedStorage.Shared.Tags)
local Character = require(script.Parent.Parent.Character)
local RateLimiter = require(script.Parent.Parent.RateLimiter)
local RemoteGuard = require(script.Parent.Parent.RemoteGuard)
local SensePulse = require(script.Parent.Parent.SensePulse)
local Telemetry = require(script.Parent.Parent.Telemetry)
local DogService = require(script.Parent.DogService)
local MovementService = require(script.Parent.MovementService)

local BonkService = {}

local lastSwing: { [Player]: number } = {}

local function mouthPosition(): Vector3?
	local dogs = CollectionService:GetTagged(Tags.GuardDog)
	local dog = dogs[1]
	if not dog then
		return nil
	end
	local mouth = dog:FindFirstChild("Mouth", true)
	if mouth and mouth:IsA("Attachment") then
		return mouth.WorldPosition
	end
	if dog:IsA("Model") then
		return dog:GetPivot().Position
	end
	return nil
end

local function equippedSword(player: Player): (Tool?, BasePart?)
	local character = player.Character
	if character == nil then
		return nil, nil
	end
	local tool = character:FindFirstChildOfClass("Tool")
	if tool == nil then
		return nil, nil
	end
	local handle = tool:FindFirstChild("Handle")
	if handle and handle:IsA("BasePart") then
		return tool, handle
	end
	return nil, nil
end

local function swordNumber(tool: Tool, name: string, fallback: number): number
	local value = tool:GetAttribute(name)
	if type(value) == "number" and value > 0 then
		return value
	end
	return fallback
end

local function handleNear(position: Vector3, handle: BasePart): boolean
	return (handle.Position - position).Magnitude <= Config.Bonk.HandleSlack
end

local function inArc(position: Vector3, lookVector: Vector3, mouth: Vector3, range: number): boolean
	local toMouth = Vector3.new(mouth.X - position.X, 0, mouth.Z - position.Z)
	if toMouth.Magnitude > range or toMouth.Magnitude < 0.05 then
		return false
	end
	local look = Vector3.new(lookVector.X, 0, lookVector.Z)
	if look.Magnitude < 0.05 then
		return false
	end
	local angle = math.deg(math.acos(math.clamp(look.Unit:Dot(toMouth.Unit), -1, 1)))
	return angle <= Config.Bonk.ArcDegrees * 0.5
end

local function allowed(player: Player, cooldown: number): boolean
	if player:GetAttribute(Attributes.IsHidden) == true or player:GetAttribute(Attributes.IsStunned) == true then
		return false
	end
	local carried = player:GetAttribute(Attributes.CarriedEggTier)
	if type(carried) == "string" and carried ~= "" then
		return false
	end
	local previous = lastSwing[player]
	if previous and os.clock() - previous < cooldown then
		return false
	end
	return true
end

function BonkService.start()
	Players.PlayerRemoving:Connect(function(player: Player)
		lastSwing[player] = nil
		SensePulse.clear(player)
	end)

	local limit = Config.RemoteLimits.RequestBonk
	RemoteGuard.onServerEvent(Remotes.get("RequestBonk"), {
		validate = function(...: any): boolean
			return select("#", ...) == 0
		end,
		limiter = RateLimiter.new(limit.MaxRequests, limit.PerSeconds),
	}, function(player: Player)
		local tool, handle = equippedSword(player)
		if not tool or not handle then
			return
		end
		local range = swordNumber(tool, "Range", Config.Bonk.Range)
		local cooldown = swordNumber(tool, "Cooldown", Config.Bonk.CooldownSeconds)
		if not allowed(player, cooldown) then
			return
		end
		local root = Character.root(player)
		local position = MovementService.position(player)
		local mouth = mouthPosition()
		if
			not root
			or position == nil
			or not mouth
			or not handleNear(position, handle)
			or not inArc(position, root.CFrame.LookVector, mouth, range)
		then
			return
		end
		lastSwing[player] = os.clock()
		SensePulse.pulse(player, Config.Bonk.NoiseRadius, Config.Dog.Hearing.PulseSeconds)
		task.delay(Config.Bonk.WindupSeconds, function()
			local still = Character.root(player)
			local stillPosition = MovementService.position(player)
			local snout = mouthPosition()
			local _, stillHandle = equippedSword(player)
			if
				not still
				or stillPosition == nil
				or not stillHandle
				or not snout
				or not handleNear(stillPosition, stillHandle)
				or not inArc(stillPosition, still.CFrame.LookVector, snout, range)
				or player.Parent == nil
			then
				Remotes.get("BonkResolved"):FireClient(player, "miss")
				return
			end
			local result = DogService.bonk(player)
			if result == "landed" then
				Telemetry.tier("bonk_landed", player, nil)
			elseif result == "immune" then
				Telemetry.tier("bonk_immune", player, nil)
			end
			Remotes.get("BonkResolved"):FireClient(player, result)
		end)
	end)
end

return table.freeze(BonkService)
