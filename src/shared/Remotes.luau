--!strict
-- Single source of truth for RemoteEvent names. The server creates every event
-- listed here inside ReplicatedStorage.Remotes; clients only ever wait for them.
-- Direction and payloads are documented in docs/CONTRACTS.md. Each event is used
-- in one direction only.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

export type RemoteName =
	"ClientReady"
	| "RequestMoveMode"
	| "RequestBonk"
	| "RequestBuyPenSlot"
	| "RequestCollectHoard"
	| "EggGrabbed"
	| "EggDelivered"
	| "Caught"
	| "DragonHatched"
	| "PenSlotBought"
	| "HoardCollected"
	| "DragonReleased"
	| "BonkResolved"

local NAMES: { RemoteName } = {
	"ClientReady",
	"RequestMoveMode",
	"RequestBonk",
	"RequestBuyPenSlot",
	"RequestCollectHoard",
	"EggGrabbed",
	"EggDelivered",
	"Caught",
	"DragonHatched",
	"PenSlotBought",
	"HoardCollected",
	"DragonReleased",
	"BonkResolved",
}
table.freeze(NAMES)

local WAIT_TIMEOUT_SECONDS = 10

local Remotes = {}

local function getFolder(): Folder
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	if folder and folder:IsA("Folder") then
		return folder
	end
	error("ReplicatedStorage.Remotes folder is missing (it is declared in default.project.json)")
end

function Remotes.createAll()
	assert(RunService:IsServer(), "Remotes.createAll can only be called on the server")
	local folder = getFolder()
	for _, name in NAMES do
		if not folder:FindFirstChild(name) then
			local remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
	end
end

function Remotes.get(name: RemoteName): RemoteEvent
	local folder = getFolder()
	local remote = if RunService:IsServer()
		then folder:FindFirstChild(name)
		else folder:WaitForChild(name, WAIT_TIMEOUT_SECONDS)
	if remote and remote:IsA("RemoteEvent") then
		return remote
	end
	error(`Remote "{name}" not found; is it listed in Shared/Remotes and did the server call createAll?`)
end

return table.freeze(Remotes)
