--!strict
-- Asks the server to bonk. F on a keyboard, a touch button on mobile.
-- The server decides whether the swing lands.
-- https://create.roblox.com/docs/reference/engine/classes/ContextActionService

local ContextActionService = game:GetService("ContextActionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)

local BonkController = {}

local ACTION = "DragonEggHeistBonk"

function BonkController.start()
	local remote = Remotes.get("RequestBonk")

	local function onBonk(_name: string, inputState: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
		if inputState == Enum.UserInputState.Begin then
			remote:FireServer()
		end
		return Enum.ContextActionResult.Sink
	end

	ContextActionService:BindAction(ACTION, onBonk, true, Enum.KeyCode.F)
	ContextActionService:SetTitle(ACTION, "Bonk")
	ContextActionService:SetPosition(ACTION, UDim2.fromScale(0.58, 0.52))
end

return table.freeze(BonkController)
