--!strict
-- Server entry point (ServerScriptService.Server). Creates remotes first, then starts each
-- service in order. Add new services to src/server/Services and start them here.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local HandshakeService = require(script.Services.HandshakeService)
local GreyboxService = require(script.Services.GreyboxService)
local EggService = require(script.Services.EggService)
local PenService = require(script.Services.PenService)
local PlayerService = require(script.Services.PlayerService)
local MovementService = require(script.Services.MovementService)
local DogService = require(script.Services.DogService)

Remotes.createAll()

-- StreamingEnabled is set on Workspace in default.project.json. It is not
-- writable from a running script in a published place, so it is not set here.
-- https://create.roblox.com/docs/workspace/streaming

GreyboxService.start()
EggService.start()
PenService.start()
PlayerService.start()
MovementService.start()
DogService.start()
HandshakeService.start()

print(
	`{Config.LogPrefix}[Server] Bootstrap complete ({Config.GameName} v{Config.Version}, design cap {Config.Server.MaxPlayers} players)`
)
