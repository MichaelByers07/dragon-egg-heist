--!strict
-- Right-column pen button. It only opens the shop. Affordability is not shown here.

local Label = require(script.Parent.Parent.Components.Label)
local Button = require(script.Parent.Parent.Components.Button)
local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.Theme)
local UiConfig = require(script.Parent.Parent.Config)

local PenButton = {}

local disconnects: { () -> () } = {}
local started = false

local function penReady(): boolean
	return State.optionalNumber("PenLevel") ~= nil
		or State.optionalNumber("PenSlotsUnlocked") ~= nil
		or State.optionalNumber("NextPenCost") ~= nil
end

local function isMaxed(): boolean
	if not penReady() then
		return false
	end
	local level = State.optionalNumber("PenLevel")
	local slots = State.optionalNumber("PenSlotsUnlocked")
	local cost = State.optionalNumber("NextPenCost")
	if level ~= nil and level >= UiConfig.MAX_PEN_LEVEL then
		return true
	end
	if slots ~= nil and slots >= UiConfig.MAX_PEN_SLOTS then
		return true
	end
	if cost == nil or cost <= 0 then
		return true
	end
	return false
end

function PenButton.start(hudRoot: Frame, onPressed: () -> ())
	if started then
		return
	end
	started = true

	local slot = Theme.place(hudRoot, "PenSlot", Vector2.new(1, 0), Vector2.new(0.98, 0.24), Vector2.new(0.16, 0.13))
	local button = Button.create({
		name = "PenButton",
		text = "Pen",
		ramp = "Grey",
		parent = slot,
		size = UDim2.fromScale(1, 0.7),
		selectable = true,
		onActivated = onPressed,
	})
	local caption = Label.create(slot, {
		text = "",
		font = "body",
		maxTextSize = 14,
		stroke = 2,
		color = Color3.fromRGB(210, 210, 220),
	})
	caption.root.Position = UDim2.fromScale(0, 0.72)
	caption.root.Size = UDim2.fromScale(1, 0.26)

	local function refresh()
		local slots = State.optionalNumber("PenSlotsUnlocked")
		if not penReady() then
			button.setRamp("Grey")
			button.setText("Pen")
			caption.setText("")
			return
		end
		local shownSlots = slots or 0
		caption.setText(`slots {shownSlots}/{UiConfig.MAX_PEN_SLOTS}`)
		if isMaxed() then
			button.setRamp("Gold")
			button.setText("Pen full")
		else
			button.setRamp("Green")
			button.setText("Pen +")
		end
	end

	table.insert(disconnects, State.onChanged("PenLevel", refresh))
	table.insert(disconnects, State.onChanged("PenSlotsUnlocked", refresh))
	table.insert(disconnects, State.onChanged("NextPenCost", refresh))
	refresh()
end

function PenButton.destroy()
	for _, disconnect in disconnects do
		disconnect()
	end
	table.clear(disconnects)
	started = false
end

return table.freeze(PenButton)
