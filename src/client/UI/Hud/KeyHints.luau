--!strict
-- PC key line from design.md section 6. Hidden on touch, and after the first minute.
-- Gamepad glyphs wait until Jimmy confirms the binds.

local UserInputService = game:GetService("UserInputService")

local Label = require(script.Parent.Parent.Components.Label)
local Theme = require(script.Parent.Parent.Theme)
local UiConfig = require(script.Parent.Parent.Config)

local KeyHints = {}

local connections: { RBXScriptConnection } = {}
local started = false

function KeyHints.start(hudRoot: Frame)
	if started then
		return
	end
	started = true

	local slot = Theme.place(hudRoot, "KeyHints", Vector2.new(0.5, 1), Vector2.new(0.5, 0.9), Vector2.new(0.46, 0.045))
	local hint = Label.create(slot, {
		text = "C Sneak    Shift Sprint    F Bonk    E Grab",
		font = "body",
		maxTextSize = 16,
		stroke = 2,
		color = Color3.fromRGB(210, 210, 220),
	})
	hint.setTransparency(0.15)

	local expired = false
	local function refresh()
		local keyboard = UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse
		slot.Visible = keyboard and not expired
	end

	table.insert(connections, UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refresh))
	task.delay(UiConfig.HINT_HIDE_SECONDS, function()
		expired = true
		refresh()
	end)
	refresh()
end

function KeyHints.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	started = false
end

return table.freeze(KeyHints)
