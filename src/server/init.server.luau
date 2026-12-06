--!strict
-- Server entry point (ServerScriptService.Server).
-- Start order is the map integration point:
--   1. Remotes
--   2. MapService.start(), before greybox and every gameplay service
--   3. GreyboxService — skipped when a real EggSlot exists outside DevGreybox
--   4. Gameplay — each service waits for its tags, then keeps listening
-- StreamingEnabled is set on Workspace in default.project.json. It is not
-- writable from a running script in a published place.
-- https://create.roblox.com/docs/workspace/streaming

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local HandshakeService = require(script.Services.HandshakeService)
local MapService = require(script.Services.MapService)
local GreyboxService = require(script.Services.GreyboxService)
local EggService = require(script.Services.EggService)
local PenService = require(script.Services.PenService)
local PlayerService = require(script.Services.PlayerService)
local ProfileService = require(script.Services.ProfileService)
local MovementService = require(script.Services.MovementService)
local HideService = require(script.Services.HideService)
local DogService = require(script.Services.DogService)
local SwordService = require(script.Services.SwordService)
local BonkService = require(script.Services.BonkService)

Remotes.createAll()

-- Builds Workspace.Map and removes Workspace.DevGreybox. It runs before
-- GreyboxService, which skips itself once EggSlots exist, and before every
-- gameplay service.
MapService.start()

GreyboxService.start()

EggService.start()
PenService.start()
PlayerService.start()
ProfileService.start()
MovementService.start()
HideService.start()
DogService.start()
SwordService.start()
BonkService.start()
HandshakeService.start()

-- One Heartbeat in a fixed order: movement validation first, so delivery and
-- hoard checks read this frame's accepted position (MovementService.position).
RunService.Heartbeat:Connect(function(dt: number)
	MovementService.step(dt)
	EggService.step()
	PenService.step(dt)
end)

print(
	`{Config.LogPrefix}[Server] Bootstrap complete ({Config.GameName} v{Config.Version}, design cap {Config.Server.MaxPlayers} players)`
)
