--!strict

local Config = table.freeze({
	GameName = "Dragon Egg Heist",
	Version = "0.1.0",
	LogPrefix = "[DragonEggHeist]",

	-- Default budget for client -> server remotes: at most MaxRequests per PerSeconds, per player.
	RemoteRateLimit = table.freeze({
		MaxRequests = 10,
		PerSeconds = 1,
	}),
})

return Config
