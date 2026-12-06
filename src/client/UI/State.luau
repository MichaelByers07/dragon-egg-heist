--!strict
-- Read-only view of server-owned player attributes. Missing values fall back to defaults.
-- The client never writes these except from Studio preview mode.

local Players = game:GetService("Players")

local Util = require(script.Parent.Util)

local ATTRIBUTE_NAMES = {
	"Cash",
	"CarriedEggTier",
	"Stamina",
	"StaminaMax",
	"MoveMode",
	"IsHidden",
	"PenLevel",
	"PenSlotsUnlocked",
	"NextPenCost",
	"HoardAmount",
	"HoardCap",
	"DogAlert",
}

local State = {}

local listeners: { [string]: { () -> () } } = {}
local connections: { RBXScriptConnection } = {}
local started = false

local function player(): Player?
	return Players.LocalPlayer
end

function State.raw(name: string): any
	local localPlayer = player()
	if not localPlayer then
		return nil
	end
	return localPlayer:GetAttribute(name)
end

function State.number(name: string): number
	local value = State.raw(name)
	if typeof(value) == "number" then
		return value
	end
	return 0
end

function State.optionalNumber(name: string): number?
	local value = State.raw(name)
	if typeof(value) == "number" then
		return value
	end
	return nil
end

function State.text(name: string): string
	local value = State.raw(name)
	if type(value) == "string" then
		return value
	end
	return ""
end

function State.flag(name: string): boolean
	return State.raw(name) == true
end

export type DogReading = {
	kind: "missing" | "number" | "string",
	number: number,
	text: string,
}

function State.dogAlert(): DogReading
	local value = State.raw("DogAlert")
	if typeof(value) == "number" then
		return { kind = "number", number = value, text = "" }
	end
	if type(value) == "string" and value ~= "" then
		return { kind = "string", number = 0, text = value }
	end
	return { kind = "missing", number = 0, text = "" }
end

function State.onChanged(name: string, fn: () -> ()): () -> ()
	local bucket = listeners[name]
	if not bucket then
		bucket = {}
		listeners[name] = bucket
	end
	table.insert(bucket, fn)
	return function()
		local index = table.find(bucket, fn)
		if index then
			table.remove(bucket, index)
		end
	end
end

local function emit(name: string)
	local bucket = listeners[name]
	if not bucket then
		return
	end
	for _, fn in table.clone(bucket) do
		local ok, err = Util.protect(fn)
		if not ok then
			Util.warnOnce("state-" .. name, `Attribute listener for {name} failed: {err}`)
		end
	end
end

function State.start()
	if started then
		return
	end
	started = true
	local localPlayer = player()
	if not localPlayer then
		Util.warnOnce("local-player", "LocalPlayer is missing; HUD stays on defaults")
		return
	end
	for _, name in ATTRIBUTE_NAMES do
		table.insert(
			connections,
			localPlayer:GetAttributeChangedSignal(name):Connect(function()
				emit(name)
			end)
		)
	end
end

function State.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	started = false
end

return table.freeze(State)
