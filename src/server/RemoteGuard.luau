--!strict
-- The one way server code should listen to client remotes: every call is rate-limited and
-- its arguments validated before the handler runs. Rejected calls are dropped silently in
-- live servers (so exploiters can't flood the logs) and warned about in Studio.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local RateLimiter = require(script.Parent.RateLimiter)

export type Options = {
	-- Return true only if the arguments are exactly what the handler expects.
	validate: (...any) -> boolean,
	limiter: RateLimiter.RateLimiter?,
}

local IS_STUDIO = RunService:IsStudio()

local RemoteGuard = {}

function RemoteGuard.defaultLimiter(): RateLimiter.RateLimiter
	return RateLimiter.new(Config.RemoteRateLimit.MaxRequests, Config.RemoteRateLimit.PerSeconds)
end

function RemoteGuard.onServerEvent(
	remote: RemoteEvent,
	options: Options,
	handler: (player: Player, ...any) -> ()
): RBXScriptConnection
	local limiter = options.limiter or RemoteGuard.defaultLimiter()

	return remote.OnServerEvent:Connect(function(player: Player, ...: any)
		if not limiter.allow(player) then
			if IS_STUDIO then
				warn(`{Config.LogPrefix} Rate limited {remote.Name} from {player.Name}`)
			end
			return
		end
		if not options.validate(...) then
			if IS_STUDIO then
				warn(`{Config.LogPrefix} Rejected invalid {remote.Name} arguments from {player.Name}`)
			end
			return
		end
		handler(player, ...)
	end)
end

return table.freeze(RemoteGuard)
