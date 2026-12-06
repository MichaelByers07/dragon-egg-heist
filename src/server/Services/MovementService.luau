--!strict
-- Server-authoritative locomotion. The client only asks for Walk, Sneak, or
-- Sprint. WalkSpeed, JumpHeight, stamina, and the MoveMode attribute are
-- written here. Carrying, hiding, and stun already change the result so later
-- systems can flip those attributes without a second movement pass.
-- https://create.roblox.com/docs/reference/engine/classes/Humanoid#WalkSpeed
-- https://create.roblox.com/docs/scripting/security/security-tactics

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local RateLimiter = require(script.Parent.Parent.RateLimiter)
local RemoteGuard = require(script.Parent.Parent.RemoteGuard)

type MoveMode = Types.MoveMode

type Mover = {
	requested: MoveMode,
	stamina: number,
	sprinting: boolean,
	timeSinceSprint: number,
}

local MovementService = {}

local movers: { [Player]: Mover } = {}

local function readString(player: Player, name: string): string
	local value = player:GetAttribute(name)
	if type(value) == "string" then
		return value
	end
	return ""
end

local function isCarrying(player: Player): boolean
	return readString(player, Attributes.CarriedEggTier) ~= ""
end

local function flag(player: Player, name: string): boolean
	return player:GetAttribute(name) == true
end

local function ensure(player: Player): Mover
	local existing = movers[player]
	if existing then
		return existing
	end
	local created: Mover = {
		requested = "Walk",
		stamina = Config.Movement.StaminaMax,
		sprinting = false,
		timeSinceSprint = Config.Movement.RegenDelaySeconds,
	}
	movers[player] = created
	return created
end

local function applyHumanoid(player: Player, speed: number, jumpHeight: number)
	local character = player.Character
	if not character then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		return
	end
	-- JumpHeight is only used when UseJumpPower is false.
	-- https://create.roblox.com/docs/reference/engine/classes/Humanoid#JumpHeight
	if humanoid.UseJumpPower then
		humanoid.UseJumpPower = false
	end
	if math.abs(humanoid.WalkSpeed - speed) > 0.05 then
		humanoid.WalkSpeed = speed
	end
	if math.abs(humanoid.JumpHeight - jumpHeight) > 0.05 then
		humanoid.JumpHeight = jumpHeight
	end
	if speed <= 0 then
		humanoid.Jump = false
	end

	local velocity = root.AssemblyLinearVelocity
	local horizontal = Vector3.new(velocity.X, 0, velocity.Z)
	local limit = speed + Config.Movement.VelocityClampSlack
	if horizontal.Magnitude > limit and horizontal.Magnitude > 1 then
		local clamped = horizontal.Unit * math.max(speed, 0)
		root.AssemblyLinearVelocity = Vector3.new(clamped.X, velocity.Y, clamped.Z)
	end
end

local function speedsFor(effective: MoveMode, carrying: boolean): (number, number)
	if carrying then
		local speed = if effective == "Sneak" then Config.Movement.CarrySneakSpeed else Config.Movement.CarryWalkSpeed
		return speed, Config.Movement.CarryJumpHeight
	end
	local speed = Config.Movement.WalkSpeed
	if effective == "Sneak" then
		speed = Config.Movement.SneakSpeed
	elseif effective == "Sprint" then
		speed = Config.Movement.SprintSpeed
	end
	return speed, Config.Movement.JumpHeight
end

local function stepPlayer(player: Player, mover: Mover, dt: number)
	local carrying = isCarrying(player)
	local locked = flag(player, Attributes.IsHidden) or flag(player, Attributes.IsStunned)

	local effective: MoveMode = "Walk"
	if not locked then
		if mover.requested == "Sneak" then
			effective = "Sneak"
		elseif mover.requested == "Sprint" and not carrying then
			if mover.sprinting or mover.stamina >= Config.Movement.StaminaToSprint then
				effective = "Sprint"
			end
		end
	end

	if effective == "Sprint" then
		mover.stamina = math.max(0, mover.stamina - Config.Movement.SprintDrainPerSecond * dt)
		mover.timeSinceSprint = 0
		mover.sprinting = mover.stamina > 0
		if not mover.sprinting then
			effective = "Walk"
		end
	else
		mover.sprinting = false
		mover.timeSinceSprint += dt
		if mover.timeSinceSprint >= Config.Movement.RegenDelaySeconds then
			mover.stamina = math.min(Config.Movement.StaminaMax, mover.stamina + Config.Movement.RegenPerSecond * dt)
		end
	end

	local shownStamina = math.floor(mover.stamina + 0.5)
	if player:GetAttribute(Attributes.Stamina) ~= shownStamina then
		player:SetAttribute(Attributes.Stamina, shownStamina)
	end
	if player:GetAttribute(Attributes.MoveMode) ~= effective then
		player:SetAttribute(Attributes.MoveMode, effective)
	end

	local speed, jumpHeight = speedsFor(effective, carrying)
	if locked then
		speed = 0
		jumpHeight = 0
	end
	applyHumanoid(player, speed, jumpHeight)
end

function MovementService.start()
	local limits = Config.RemoteLimits.RequestMoveMode
	RemoteGuard.onServerEvent(Remotes.get("RequestMoveMode"), {
		validate = function(mode: unknown): boolean
			return Types.isMoveMode(mode)
		end,
		limiter = RateLimiter.new(limits.MaxRequests, limits.PerSeconds),
	}, function(player: Player, ...: any)
		local requested = ...
		if requested == "Walk" or requested == "Sneak" or requested == "Sprint" then
			ensure(player).requested = requested
		end
	end)

	Players.PlayerAdded:Connect(function(player: Player)
		ensure(player)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		movers[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		ensure(player)
	end

	RunService.Heartbeat:Connect(function(dt: number)
		for player, mover in movers do
			if player.Parent == Players then
				stepPlayer(player, mover, dt)
			end
		end
	end)
end

return table.freeze(MovementService)
