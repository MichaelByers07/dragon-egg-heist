--!strict
-- Server-authoritative locomotion. The client only asks for Walk, Sneak, or
-- Sprint. WalkSpeed, JumpHeight, stamina, and the MoveMode attribute are
-- written here. Carrying, hiding, and stun already change the result so later
-- systems can flip those attributes without a second movement pass.
-- https://create.roblox.com/docs/reference/engine/classes/Humanoid#WalkSpeed
-- https://create.roblox.com/docs/scripting/security/security-tactics

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local MovementStep = require(ReplicatedStorage.Shared.Logic.MovementStep)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local Character = require(script.Parent.Parent.Character)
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
-- Last ACCEPTED server sample. Gameplay distance checks read this, never the
-- raw root position the client can push around between samples.
local lastPos: { [Player]: MovementStep.Vec? } = {}
local lastRoot: { [Player]: BasePart? } = {}
local budgets: { [Player]: MovementStep.Budget } = {}
local snapIds: { [Player]: number } = {}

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
	local y = velocity.Y
	if math.abs(y) > Config.Movement.MaxVerticalSpeed then
		y = math.clamp(y, -Config.Movement.MaxVerticalSpeed, Config.Movement.MaxVerticalSpeed)
	end
	if horizontal.Magnitude > limit and horizontal.Magnitude > 1 then
		local clamped = horizontal.Unit * math.max(speed, 0)
		root.AssemblyLinearVelocity = Vector3.new(clamped.X, y, clamped.Z)
	elseif y ~= velocity.Y then
		root.AssemblyLinearVelocity = Vector3.new(velocity.X, y, velocity.Z)
	end
end

local function falling(root: BasePart): boolean
	local character = root.Parent
	if character == nil then
		return false
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil then
		return false
	end
	local state = humanoid:GetState()
	return state == Enum.HumanoidStateType.Freefall or state == Enum.HumanoidStateType.Jumping
end

local function isLocked(player: Player): boolean
	return flag(player, Attributes.IsHidden) or flag(player, Attributes.IsStunned)
end

-- The client owns its root, so it would overwrite a plain CFrame write on the
-- next physics packet. Take ownership, move, and hand it back after a short
-- hold, unless hide or a dog toss has taken the root for itself meanwhile.
-- https://create.roblox.com/docs/reference/engine/classes/BasePart#SetNetworkOwner
local function snapBack(player: Player, root: BasePart, position: Vector3)
	Character.setNetworkOwner(root, nil)
	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	local facing = if flat.Magnitude > 0.05 then position + flat.Unit else position + Vector3.new(0, 0, -1)
	root.CFrame = CFrame.lookAt(position, facing)
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	local id = (snapIds[player] or 0) + 1
	snapIds[player] = id
	task.delay(Config.Movement.SnapOwnSeconds, function()
		if snapIds[player] ~= id or player.Parent ~= Players then
			return
		end
		if root.Parent == nil or Character.root(player) ~= root or isLocked(player) then
			return
		end
		Character.setNetworkOwner(root, player)
	end)
end

local function adopt(player: Player, root: BasePart)
	local position = root.Position
	lastPos[player] = { x = position.X, y = position.Y, z = position.Z }
	lastRoot[player] = root
end

local function acceptPosition(player: Player, root: BasePart, speed: number, dt: number)
	local previous = lastPos[player]
	if previous == nil or lastRoot[player] ~= root then
		-- First sample, or a new character the server spawned.
		adopt(player, root)
		budgets[player] = MovementStep.fresh()
		return
	end
	local position = root.Position
	local proposed: MovementStep.Vec = { x = position.X, y = position.Y, z = position.Z }
	local limits: MovementStep.Limits = {
		speed = speed,
		maxVerticalSpeed = Config.Movement.MaxVerticalSpeed,
		dt = dt,
		speedTolerance = Config.Movement.SpeedTolerance,
		rateSlack = Config.Movement.RateSlack,
		burstSeconds = Config.Movement.BurstSeconds,
		burstSlack = Config.Movement.BurstSlack,
		freefall = falling(root),
	}
	local current = budgets[player] or MovementStep.fresh()
	local ok, accepted, budget = MovementStep.accept(previous, proposed, current, limits)
	lastPos[player] = accepted
	budgets[player] = budget
	if not ok then
		snapBack(player, root, Vector3.new(accepted.x, accepted.y, accepted.z))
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
	local locked = isLocked(player)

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
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		if locked then
			-- Hide and toss move the character on the server. Adopt that spot.
			adopt(player, root)
		else
			acceptPosition(player, root, speed, dt)
		end
	end
end

-- The server moved the character. Remember that spot so the next client
-- sample is checked against it, not adopted as legal.
function MovementService.place(player: Player, root: BasePart)
	adopt(player, root)
	budgets[player] = MovementStep.fresh()
end

function MovementService.accept(player: Player)
	lastPos[player] = nil
	budgets[player] = nil
end

-- Last accepted server-side root position, or nil before the first sample.
function MovementService.position(player: Player): Vector3?
	local accepted = lastPos[player]
	if accepted == nil then
		return nil
	end
	return Vector3.new(accepted.x, accepted.y, accepted.z)
end

-- Validates every player's movement. init.server.luau calls this first on
-- each Heartbeat, before the deliver and hoard steps read position().
function MovementService.step(dt: number)
	for player, mover in movers do
		if player.Parent == Players then
			stepPlayer(player, mover, dt)
		end
	end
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
		lastPos[player] = nil
		lastRoot[player] = nil
		budgets[player] = nil
		snapIds[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		ensure(player)
	end
end

return table.freeze(MovementService)
