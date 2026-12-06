--!strict
-- Opens the pen shop. Touch gets a round top-right icon. Keyboard and gamepad get
-- a labelled button on the right edge. The badge is touch-only and does not pulse.

local UserInputService = game:GetService("UserInputService")

local Button = require(script.Parent.Parent.Components.Button)
local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.Theme)
local UiConfig = require(script.Parent.Parent.Config)
local Util = require(script.Parent.Parent.Util)

local PenButton = {}

local connections: { RBXScriptConnection } = {}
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

local function canAfford(): boolean
	if isMaxed() then
		return false
	end
	local cost = State.optionalNumber("NextPenCost")
	if cost == nil or cost <= 0 then
		return false
	end
	return State.number("Cash") >= cost
end

local function barn(parent: GuiObject)
	local roof = Util.frame()
	roof.Name = "Roof"
	roof.BackgroundColor3 = Theme.White
	roof.AnchorPoint = Vector2.new(0.5, 0)
	roof.Position = UDim2.fromScale(0.5, 0.22)
	roof.Size = UDim2.fromScale(0.62, 0.18)
	roof.Parent = parent
	Util.corner(0.2, 0).Parent = roof
	local body = Util.frame()
	body.Name = "Body"
	body.BackgroundColor3 = Theme.White
	body.AnchorPoint = Vector2.new(0.5, 1)
	body.Position = UDim2.fromScale(0.5, 0.78)
	body.Size = UDim2.fromScale(0.42, 0.34)
	body.Parent = parent
	Util.corner(0.12, 0).Parent = body
end

function PenButton.start(hudRoot: Frame, onPressed: () -> ())
	if started then
		return
	end
	started = true

	local touchSlot =
		Theme.place(hudRoot, "PenTouch", Vector2.new(1, 0), Vector2.new(0.98, 0.02), Vector2.new(0.12, 0.14))
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 1
	aspect.Parent = touchSlot
	local round = Instance.new("TextButton")
	round.Name = "PenIcon"
	round.AutoButtonColor = false
	round.Text = ""
	round.Size = UDim2.fromScale(1, 1)
	round.BackgroundColor3 = Theme.ramp("Green").bottom
	round.Parent = touchSlot
	Util.corner(1, 0).Parent = round
	local face = Instance.new("UIGradient")
	face.Color = ColorSequence.new(Theme.ramp("Green").top, Theme.ramp("Green").bottom)
	face.Rotation = 90
	face.Parent = round
	local stroke = Instance.new("UIStroke")
	stroke.Color = Theme.ramp("Green").lip
	stroke.Parent = round
	Theme.trackStroke(stroke, 3)
	barn(round)
	local badge = Util.frame()
	badge.Name = "AffordBadge"
	badge.BackgroundColor3 = Theme.ramp("Red").bottom
	badge.AnchorPoint = Vector2.new(1, 0)
	badge.Position = UDim2.fromScale(1.02, -0.04)
	badge.Size = UDim2.fromScale(0.32, 0.32)
	badge.Visible = false
	badge.ZIndex = 4
	badge.Parent = round
	Util.corner(1, 0).Parent = badge
	local badgeAspect = Instance.new("UIAspectRatioConstraint")
	badgeAspect.Parent = badge
	table.insert(connections, round.Activated:Connect(onPressed))

	local keySlot = Theme.place(hudRoot, "PenKey", Vector2.new(1, 0), Vector2.new(0.98, 0.36), Vector2.new(0.18, 0.08))
	Button.create({
		name = "UpgradePen",
		text = "Upgrade pen",
		ramp = "Green",
		parent = keySlot,
		size = UDim2.fromScale(1, 1),
		selectable = true,
		onActivated = onPressed,
	})

	local function refresh()
		local touch = Util.useTouch()
		touchSlot.Visible = touch
		keySlot.Visible = not touch
		badge.Visible = touch and canAfford()
	end

	table.insert(disconnects, State.onChanged("Cash", refresh))
	table.insert(disconnects, State.onChanged("PenLevel", refresh))
	table.insert(disconnects, State.onChanged("PenSlotsUnlocked", refresh))
	table.insert(disconnects, State.onChanged("NextPenCost", refresh))
	table.insert(connections, UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refresh))
	table.insert(connections, UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(refresh))
	table.insert(connections, UserInputService:GetPropertyChangedSignal("KeyboardEnabled"):Connect(refresh))
	refresh()
end

function PenButton.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	for _, disconnect in disconnects do
		disconnect()
	end
	table.clear(disconnects)
	started = false
end

return table.freeze(PenButton)
