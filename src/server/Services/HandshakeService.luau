--!strict
-- Confirms each client finished bootstrapping. Also the reference example of a guarded remote:
-- copy this shape (Remotes.get + RemoteGuard.onServerEvent + a strict validator) for new remotes.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Validate = require(ReplicatedStorage.Modules.Validate)
local RateLimiter = require(script.Parent.Parent.RateLimiter)
local RemoteGuard = require(script.Parent.Parent.RemoteGuard)

local HandshakeService = {}

function HandshakeService.start()
	RemoteGuard.onServerEvent(Remotes.get("ClientReady"), {
		validate = Validate.noArgs,
		limiter = RateLimiter.new(2, 10),
	}, function(player: Player)
		print(`{Config.LogPrefix}[Server] ClientReady received from {player.Name}`)
	end)
end

return table.freeze(HandshakeService)
