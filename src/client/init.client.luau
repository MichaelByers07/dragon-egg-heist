--!strict
-- Client entry point (StarterPlayerScripts.Client). Starts each controller in order.
-- Add new controllers to src/client/Controllers and start them here.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local HandshakeController = require(script.Controllers.HandshakeController)
local VfxBudget = require(script.Controllers.VfxBudget)
local WorldStreamController = require(script.Controllers.WorldStreamController)
local MovementController = require(script.Controllers.MovementController)

VfxBudget.start()
WorldStreamController.start()
HandshakeController.start()
MovementController.start()

print(`{Config.LogPrefix}[Client] Bootstrap complete ({Config.GameName} v{Config.Version})`)
