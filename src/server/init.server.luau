--!strict
-- Server entry point (ServerScriptService.Server). Creates remotes first, then starts each
-- service in order. Add new services to src/server/Services and start them here.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local HandshakeService = require(script.Services.HandshakeService)
local MapService = require(script.Services.MapService)

Remotes.createAll()

MapService.start()
HandshakeService.start()

print(`{Config.LogPrefix}[Server] Bootstrap complete ({Config.GameName} v{Config.Version})`)
