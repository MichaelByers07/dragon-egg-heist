--!strict
-- Client entry point (StarterPlayerScripts.Client). Starts each controller in order.
-- Add new controllers to src/client/Controllers and start them here.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local HandshakeController = require(script.Controllers.HandshakeController)

HandshakeController.start()

require(script.UI).start()

print(`{Config.LogPrefix}[Client] Bootstrap complete ({Config.GameName} v{Config.Version})`)
