--!strict
-- Gameplay does not assume the map exists on the first frame. Greybox or a
-- MapService may still be inserting tagged parts. Wait, then keep listening.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local MapReady = {}

local TIMEOUT_SECONDS = 15

function MapReady.waitFor(tag: string): boolean
	if #CollectionService:GetTagged(tag) > 0 then
		return true
	end
	print(`{Config.LogPrefix}[Server] Waiting for tag {tag}`)
	local arrived = false
	local connection = CollectionService:GetInstanceAddedSignal(tag):Connect(function()
		arrived = true
	end)
	local deadline = os.clock() + TIMEOUT_SECONDS
	while not arrived and os.clock() < deadline do
		if #CollectionService:GetTagged(tag) > 0 then
			arrived = true
			break
		end
		task.wait(0.1)
	end
	connection:Disconnect()
	if not arrived then
		warn(
			`{Config.LogPrefix}[Server] No "{tag}" after {TIMEOUT_SECONDS}s. Gameplay will attach if it appears later.`
		)
	end
	return #CollectionService:GetTagged(tag) > 0
end

return table.freeze(MapReady)
