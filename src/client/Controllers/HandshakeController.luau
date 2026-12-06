--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)

local HandshakeController = {}

function HandshakeController.start()
	Remotes.get("ClientReady"):FireServer()
end

return table.freeze(HandshakeController)
