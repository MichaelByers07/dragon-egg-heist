--!strict
-- Keyboard hint chips under the stamina bar. Hidden for touch and gamepad.

local UserInputService = game:GetService("UserInputService")

local Label = require(script.Parent.Parent.Components.Label)
local Theme = require(script.Parent.Parent.Theme)
local Util = require(script.Parent.Parent.Util)

local KeyHints = {}

local connections: { RBXScriptConnection } = {}
local started = false

local CHIPS = { "Shift Sprint", "C Sneak", "E Grab", "F Bonk" }

function KeyHints.start(hudRoot: Frame)
	if started then
		return
	end
	started = true

	local slot = Theme.place(hudRoot, "KeyHints", Vector2.new(0.5, 1), Vector2.new(0.5, 0.985), Vector2.new(0.46, 0.04))
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Padding = UDim.new(0.02, 0)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = slot

	for index, text in CHIPS do
		local chip = Util.frame()
		chip.Name = "Hint"
		chip.LayoutOrder = index
		chip.BackgroundColor3 = Theme.Night
		chip.BackgroundTransparency = 0.05
		chip.Size = UDim2.fromScale(0.22, 1)
		chip.Parent = slot
		Util.corner(0.45, 0).Parent = chip
		Label.create(chip, {
			text = text,
			font = "body",
			maxTextSize = 14,
			stroke = 2,
			color = Color3.fromRGB(230, 230, 236),
		})
	end

	local function refresh()
		slot.Visible = Util.useKeyboard()
	end

	table.insert(connections, UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refresh))
	table.insert(connections, UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(refresh))
	table.insert(connections, UserInputService:GetPropertyChangedSignal("KeyboardEnabled"):Connect(refresh))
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
