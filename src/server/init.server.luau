--!strict
-- Server entry point (ServerScriptService.Server). Creates remotes first, then starts each
-- service in order. Add new services to src/server/Services and start them here.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local HandshakeService = require(script.Services.HandshakeService)
local MapService = require(script.Services.MapService)

Remotes.createAll()

-- Builds Workspace.Map and removes Workspace.DevGreybox. If GreyboxService from
-- the gameplay branch is also started, it has to run after this: it skips
-- itself once EggSlots exist.
MapService.start()
HandshakeService.start()

print(`{Config.LogPrefix}[Server] Bootstrap complete ({Config.GameName} v{Config.Version})`)
