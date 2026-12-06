--!strict
-- The only UI module that touches remotes and payload shapes.
--
-- The server fires separate positional arguments. Listeners receive those arguments,
-- not one packed table. Shapes from docs/CONTRACTS.md on PR #3:
--   RequestMoveMode: FireServer(mode: string)  "Walk" | "Sneak" | "Sprint"
--     Sneak toggle sends "Sneak" to enter and "Walk" to leave.
--     Sprint hold sends "Sprint" on press and "Walk" on release.
--   RequestBonk, RequestBuyPenSlot, RequestCollectHoard: FireServer() with no arguments.
--   EggGrabbed(slotId: number, tier: string)
--   EggDelivered(slotId: number, tier: string, cradleIndex: number, hatchEndsAt: number)
--   Caught(tier: string, stunSeconds: number)  tier is "" when empty-handed
--   DragonHatched(cradleIndex: number, tier: string)
--   PenSlotBought(penLevel: number, slots: number, cost: number, cash: number)
-- A cradle is never an Instance in these payloads. findCradle matches PenCradle
-- where PenId equals the local player's PenId and Index equals cradleIndex.
-- HoardCollected, DragonReleased, and BonkResolved are not subscribed yet.
--
-- A grab prompt is a ProximityPrompt named "GrabPrompt".
-- A missing remote disables only that action.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedConfig = require(ReplicatedStorage.Shared.Config)
local Util = require(script.Parent.Util)

local WAIT_SECONDS = 10

local OUTBOUND = { "RequestMoveMode", "RequestBonk", "RequestBuyPenSlot", "RequestCollectHoard" }
local INBOUND = { "EggGrabbed", "EggDelivered", "Caught", "DragonHatched", "PenSlotBought" }

type Listener = (any, any, any, any) -> ()

type Sub = {
	fn: Listener,
	conn: RBXScriptConnection?,
}

local Net = {}

local remotes: { [string]: RemoteEvent } = {}
local subs: { [string]: { Sub } } = {}
local buckets: { [string]: { number } } = {}
local lastDebounce: { [string]: number } = {}
local folderConnections: { RBXScriptConnection } = {}
local started = false

local function rateOk(name: string): boolean
	local now = os.clock()
	local window = SharedConfig.RemoteRateLimit.PerSeconds
	local maxRequests = SharedConfig.RemoteRateLimit.MaxRequests
	local stamps = buckets[name]
	if not stamps then
		stamps = {}
		buckets[name] = stamps
	end
	local writeIndex = 1
	for readIndex = 1, #stamps do
		if now - stamps[readIndex] < window then
			stamps[writeIndex] = stamps[readIndex]
			writeIndex += 1
		end
	end
	for index = writeIndex, #stamps do
		stamps[index] = nil
	end
	if #stamps >= maxRequests then
		return false
	end
	table.insert(stamps, now)
	return true
end

local function debounced(name: string): boolean
	local now = os.clock()
	local previous = lastDebounce[name]
	if previous and now - previous < 0.15 then
		return false
	end
	lastDebounce[name] = now
	return true
end

local function connectSub(name: string, remote: RemoteEvent, sub: Sub)
	if sub.conn then
		return
	end
	sub.conn = remote.OnClientEvent:Connect(function(a: any, b: any, c: any, d: any)
		local ok, err = pcall(function(): string
			sub.fn(a, b, c, d)
			return ""
		end)
		if not ok then
			Util.warnOnce("net-" .. name, `Listener for {name} failed: {err}`)
		end
	end)
end

local function hook(name: string, remote: RemoteEvent)
	remotes[name] = remote
	local list = subs[name]
	if not list then
		return
	end
	for _, sub in list do
		connectSub(name, remote, sub)
	end
end

local function subscribe(name: string, fn: Listener): () -> ()
	local list = subs[name]
	if not list then
		list = {}
		subs[name] = list
	end
	local sub: Sub = { fn = fn, conn = nil }
	table.insert(list, sub)
	local remote = remotes[name]
	if remote then
		connectSub(name, remote, sub)
	end
	return function()
		if sub.conn then
			sub.conn:Disconnect()
			sub.conn = nil
		end
		local index = table.find(list, sub)
		if index then
			table.remove(list, index)
		end
	end
end

local function fire(name: string, ...: any): boolean
	local remote = remotes[name]
	if not remote then
		return false
	end
	if not rateOk(name) then
		return false
	end
	remote:FireServer(...)
	return true
end

function Net.requestMoveMode(mode: string): boolean
	-- Sprint start/stop must not share the 0.15s press debounce. Sneak toggles do.
	if mode == "Sneak" and not debounced("RequestMoveMode:Sneak") then
		return false
	end
	if fire("RequestMoveMode", mode) then
		return true
	end
	-- A rate-limited sprint stop would leave the server sprinting. Retry once.
	if mode == "Walk" then
		task.delay(0.16, function()
			fire("RequestMoveMode", "Walk")
		end)
	end
	return false
end

function Net.requestBonk(): boolean
	if not debounced("RequestBonk") then
		return false
	end
	return fire("RequestBonk")
end

function Net.requestBuyPenSlot(): boolean
	if not debounced("RequestBuyPenSlot") then
		return false
	end
	return fire("RequestBuyPenSlot")
end

function Net.requestCollectHoard(): boolean
	if not debounced("RequestCollectHoard") then
		return false
	end
	return fire("RequestCollectHoard")
end

function Net.findCradle(cradleIndex: number): Instance?
	local penId = Players.LocalPlayer:GetAttribute("PenId")
	if typeof(penId) ~= "number" then
		return nil
	end
	for _, inst in CollectionService:GetTagged("PenCradle") do
		if inst:GetAttribute("PenId") == penId and inst:GetAttribute("Index") == cradleIndex then
			return inst
		end
	end
	return nil
end

function Net.isGrabPrompt(prompt: ProximityPrompt): boolean
	return prompt.Name == "GrabPrompt"
end

function Net.onEggGrabbed(fn: (slotId: number, tier: string) -> ()): () -> ()
	return subscribe("EggGrabbed", function(slotId: any, tier: any)
		fn(if type(slotId) == "number" then slotId else 0, if type(tier) == "string" then tier else "")
	end)
end

function Net.onEggDelivered(
	fn: (slotId: number, tier: string, cradleIndex: number, hatchEndsAt: number) -> ()
): () -> ()
	return subscribe("EggDelivered", function(slotId: any, tier: any, cradleIndex: any, hatchEndsAt: any)
		fn(
			if type(slotId) == "number" then slotId else 0,
			if type(tier) == "string" then tier else "",
			if type(cradleIndex) == "number" then cradleIndex else 0,
			if type(hatchEndsAt) == "number" then hatchEndsAt else 0
		)
	end)
end

function Net.onCaught(fn: (tier: string, stunSeconds: number) -> ()): () -> ()
	return subscribe("Caught", function(tier: any, stunSeconds: any)
		fn(if type(tier) == "string" then tier else "", if type(stunSeconds) == "number" then stunSeconds else 0)
	end)
end

function Net.onDragonHatched(fn: (cradleIndex: number, tier: string) -> ()): () -> ()
	return subscribe("DragonHatched", function(cradleIndex: any, tier: any)
		fn(if type(cradleIndex) == "number" then cradleIndex else 0, if type(tier) == "string" then tier else "")
	end)
end

function Net.onPenSlotBought(fn: (penLevel: number, slots: number, cost: number, cash: number) -> ()): () -> ()
	return subscribe("PenSlotBought", function(penLevel: any, slots: any, cost: any, cash: any)
		fn(
			if type(penLevel) == "number" then penLevel else 0,
			if type(slots) == "number" then slots else 0,
			if type(cost) == "number" then cost else 0,
			if type(cash) == "number" then cash else 0
		)
	end)
end

function Net.available(name: string): boolean
	local remote = (remotes :: any)[name]
	return remote ~= nil
end

local function watchName(folder: Instance, name: string)
	local existing = folder:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		hook(name, existing)
		return
	end
	task.spawn(function()
		local found = folder:WaitForChild(name, WAIT_SECONDS)
		if found and found:IsA("RemoteEvent") then
			hook(name, found)
		else
			Util.warnOnce(
				"remote-" .. name,
				`Remote "{name}" was not created within {WAIT_SECONDS}s; that UI action stays off`
			)
		end
	end)
end

function Net.start()
	if started then
		return
	end
	started = true
	task.spawn(function()
		local folder = ReplicatedStorage:WaitForChild("Remotes", WAIT_SECONDS)
		if not folder then
			Util.warnOnce("remotes-folder", "ReplicatedStorage.Remotes is missing; UI requests stay off")
			return
		end
		for _, name in OUTBOUND do
			watchName(folder, name)
		end
		for _, name in INBOUND do
			watchName(folder, name)
		end
	end)
end

function Net.destroy()
	for _, list in subs do
		for _, sub in list do
			if sub.conn then
				sub.conn:Disconnect()
				sub.conn = nil
			end
		end
	end
	for _, connection in folderConnections do
		connection:Disconnect()
	end
	table.clear(folderConnections)
	table.clear(remotes)
	started = false
end

return table.freeze(Net)
