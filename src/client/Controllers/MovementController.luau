--!strict
-- Keyboard and touch input. This only tells the server which mode the player
-- wants. The server sets WalkSpeed. Touch buttons are ContextActionService
-- buttons, kept off the bottom corners where the thumbstick and the default
-- jump button live.
-- https://create.roblox.com/docs/reference/engine/classes/ContextActionService

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)

local MovementController = {}

local SNEAK_ACTION = "DragonEggHeistSneak"
local SPRINT_ACTION = "DragonEggHeistSprint"

function MovementController.start()
	local player = Players.LocalPlayer
	local remote = Remotes.get("RequestMoveMode")
	local sneakOn = false
	local sprintHeld = false
	local lastSent: Types.MoveMode? = nil

	local function desired(): Types.MoveMode
		local carried = player:GetAttribute(Attributes.CarriedEggTier)
		local carrying = type(carried) == "string" and carried ~= ""
		if sprintHeld and not carrying then
			return "Sprint"
		end
		if sneakOn then
			return "Sneak"
		end
		return "Walk"
	end

	local function push()
		local mode = desired()
		if mode == lastSent then
			return
		end
		lastSent = mode
		remote:FireServer(mode)
	end

	local function onSneak(_name: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
		if state == Enum.UserInputState.Begin then
			sneakOn = not sneakOn
			push()
		end
		return Enum.ContextActionResult.Sink
	end

	local function onSprint(_name: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
		if state == Enum.UserInputState.Begin then
			sprintHeld = true
			push()
		elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			sprintHeld = false
			push()
		end
		return Enum.ContextActionResult.Sink
	end

	-- createTouchButton = true. Jump stays on Roblox's default jump button so
	-- mobile doesn't get two of them. Space still jumps via the default control.
	ContextActionService:BindAction(SNEAK_ACTION, onSneak, true, Enum.KeyCode.C)
	ContextActionService:BindAction(SPRINT_ACTION, onSprint, true, Enum.KeyCode.LeftShift)
	ContextActionService:SetTitle(SNEAK_ACTION, "Sneak")
	ContextActionService:SetTitle(SPRINT_ACTION, "Sprint")
	ContextActionService:SetPosition(SNEAK_ACTION, UDim2.fromScale(0.72, 0.42))
	ContextActionService:SetPosition(SPRINT_ACTION, UDim2.fromScale(0.86, 0.52))

	player:GetAttributeChangedSignal(Attributes.CarriedEggTier):Connect(push)
	push()
end

return table.freeze(MovementController)
