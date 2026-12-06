--!strict
-- Pen expansion popup. The price on the button is NextPenCost. The request sends no price.
-- Opening this popup is the confirm step. One press spends cash.

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Bus = require(script.Parent.Parent.Bus)
local Button = require(script.Parent.Parent.Components.Button)
local Label = require(script.Parent.Parent.Components.Label)
local Panel = require(script.Parent.Parent.Components.Panel)
local Format = require(script.Parent.Parent.Format)
local Net = require(script.Parent.Parent.Net)
local Sfx = require(script.Parent.Parent.Sfx)
local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.Theme)
local UiConfig = require(script.Parent.Parent.Config)
local Util = require(script.Parent.Parent.Util)

local ACTION_TOGGLE = "DEH_PenToggle"
local ACTION_CLOSE = "DEH_PenClose"

local PenShop = {}

local disconnects: { () -> () } = {}
local started = false
local open = false
local pending = false
local pendingToken = 0
local slotsAtPress = 0
local levelAtPress = 0
local previousSelection: GuiObject? = nil

local popIndex: number? = nil
local panel: Panel.Handle
local dim: TextButton
local buy: Button.Handle
local status: Label.Handle
local nowLabel: Label.Handle
local nextLabel: Label.Handle
local levelLabel: Label.Handle
local pips: { Frame } = {}
local pipScales: { UIScale } = {}

local function penNumbers(): (number?, number?, number?)
	return State.optionalNumber("PenLevel"),
		State.optionalNumber("PenSlotsUnlocked"),
		State.optionalNumber("NextPenCost")
end

local function isLoading(): boolean
	local level, slots, cost = penNumbers()
	return level == nil and slots == nil and cost == nil
end

local function isMaxed(): boolean
	if isLoading() then
		return false
	end
	local level, slots, cost = penNumbers()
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

local function grew(): boolean
	local slots = State.optionalNumber("PenSlotsUnlocked") or 0
	local level = State.optionalNumber("PenLevel") or 0
	return slots > slotsAtPress or level > levelAtPress
end

local function drawLock(parent: Frame)
	local body = Util.frame()
	body.Name = "LockBody"
	body.AnchorPoint = Vector2.new(0.5, 1)
	body.Position = UDim2.fromScale(0.5, 0.88)
	body.Size = UDim2.fromScale(0.55, 0.42)
	body.BackgroundColor3 = Theme.Slate
	body.BackgroundTransparency = 0
	body.Parent = parent
	Util.corner(0.2, 0).Parent = body
	local shackle = Util.frame()
	shackle.Name = "LockShackle"
	shackle.AnchorPoint = Vector2.new(0.5, 1)
	shackle.Position = UDim2.fromScale(0.5, 0.5)
	shackle.Size = UDim2.fromScale(0.42, 0.42)
	shackle.BackgroundTransparency = 1
	shackle.Parent = parent
	Util.corner(0.5, 0).Parent = shackle
	local shackleStroke = Instance.new("UIStroke")
	shackleStroke.Color = Theme.Slate
	shackleStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	shackleStroke.Parent = shackle
	Theme.trackStroke(shackleStroke, 2)
end

local function paintPips(unlocked: number, popAt: number?)
	for index, pip in pips do
		local scale = pipScales[index]
		local filled = index <= unlocked
		pip.BackgroundColor3 = if filled then Theme.ramp("Green").bottom else Theme.Night2
		for _, child in pip:GetChildren() do
			if child.Name == "LockBody" or child.Name == "LockShackle" then
				if child:IsA("GuiObject") then
					child.Visible = not filled
				end
			end
		end
		if scale and popAt == index and not Theme.reduced() then
			scale.Scale = 0.4
			local tween = TweenService:Create(
				scale,
				TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{ Scale = 1 }
			)
			tween:Play()
		elseif scale then
			scale.Scale = 1
		end
	end
end

local function refresh()
	if not started then
		return
	end
	local level, slots, cost = penNumbers()
	local unlocked = slots or 0
	nowLabel.setText(`Now {unlocked} / {UiConfig.MAX_PEN_SLOTS}`)
	local levelText = if level == nil then "Level --" else `Level {math.floor(level)} / {UiConfig.MAX_PEN_LEVEL}`
	levelLabel.setText(levelText)

	if isLoading() then
		panel.setTitle("PEN EXPANSION")
		nextLabel.setText("Next --")
		buy.setVisible(true)
		buy.setEnabled(false)
		buy.setRamp("Grey")
		buy.setText("Buy slot")
		buy.setPrice(nil)
		status.setText("Loading...")
		status.setColor(Theme.White)
		paintPips(0, popIndex)
		popIndex = nil
		return
	end

	if isMaxed() then
		panel.setTitle("Pen full")
		nextLabel.setText("Next --")
		buy.setVisible(false)
		status.setText("All slots unlocked")
		status.setColor(Theme.White)
		paintPips(UiConfig.MAX_PEN_SLOTS, popIndex)
		popIndex = nil
		return
	end

	local price = cost or 0
	local nextSlots = math.min(unlocked + 1, UiConfig.MAX_PEN_SLOTS)
	panel.setTitle("PEN EXPANSION")
	nextLabel.setText(`Next: {nextSlots} / {UiConfig.MAX_PEN_SLOTS}`)
	buy.setVisible(true)
	buy.setPrice(Format.cash(price))
	local cash = State.number("Cash")
	if pending then
		buy.setEnabled(false)
		buy.setRamp("Grey")
		buy.setText("Buying...")
		status.setText("")
	elseif cash < price then
		buy.setEnabled(false)
		buy.setRamp("Grey")
		buy.setText("Buy slot")
		local need = math.max(0, math.ceil(price - cash))
		status.setText(`Need {Format.cash(need)} more cash`)
		status.setColor(Theme.Warning)
	else
		buy.setEnabled(true)
		buy.setRamp("Green")
		buy.setText("Buy slot")
		status.setText("")
	end
	paintPips(unlocked, popIndex)
	popIndex = nil
end

local function finishPending(success: boolean)
	if not pending then
		return
	end
	pending = false
	pendingToken += 1
	if success then
		popIndex = State.optionalNumber("PenSlotsUnlocked") or slotsAtPress
	end
	refresh()
	if success then
		status.setText("Slot added!")
		status.setColor(Theme.ramp("Green").top)
		Sfx.play("buy")
	end
end

local function failPending()
	if not pending then
		return
	end
	pending = false
	pendingToken += 1
	refresh()
	status.setText("Couldn't buy right now. Try again.")
	status.setColor(Theme.Warning)
end

local function selectDefault()
	local target: GuiObject = if buy.root.Visible and not isMaxed() then buy.hit else panel.close
	GuiService.SelectedObject = target
end

local function setOpen(nextOpen: boolean)
	if open == nextOpen then
		return
	end
	open = nextOpen
	Bus.setShopOpen(open)
	if open then
		previousSelection = GuiService.SelectedObject
		panel.root.Visible = true
		dim.Visible = true
		dim.Active = true
		Sfx.play("open")
		panel.scale.Scale = if Theme.reduced() then 1 else 0.85
		local info = TweenInfo.new(Theme.motionTime(0.28), Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		TweenService:Create(panel.scale, info, { Scale = 1 }):Play()
		TweenService:Create(dim, info, { BackgroundTransparency = 0.45 }):Play()
		ContextActionService:BindActionAtPriority(ACTION_CLOSE, function(_, state, _)
			if state == Enum.UserInputState.Begin then
				PenShop.close()
				return Enum.ContextActionResult.Sink
			end
			return Enum.ContextActionResult.Pass
		end, false, 4000, Enum.KeyCode.Escape, Enum.KeyCode.ButtonB)
		task.delay(Theme.motionTime(0.28), function()
			if open then
				selectDefault()
			end
		end)
	else
		Sfx.play("close")
		ContextActionService:UnbindAction(ACTION_CLOSE)
		local info = TweenInfo.new(Theme.motionTime(0.16), Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		TweenService:Create(panel.scale, info, { Scale = 0.92 }):Play()
		local fade = TweenService:Create(dim, info, { BackgroundTransparency = 1 })
		fade.Completed:Connect(function(playback: Enum.PlaybackState)
			if playback == Enum.PlaybackState.Completed and not open then
				panel.root.Visible = false
				dim.Visible = false
				dim.Active = false
			end
		end)
		fade:Play()
		if Theme.reduced() then
			panel.root.Visible = false
			dim.Visible = false
			dim.Active = false
		end
		if previousSelection then
			GuiService.SelectedObject = previousSelection
		end
	end
	refresh()
end

function PenShop.toggle()
	setOpen(not open)
end

function PenShop.close()
	setOpen(false)
end

function PenShop.isOpen(): boolean
	return open
end

local function tryBuy()
	if pending or isLoading() or isMaxed() then
		return
	end
	local cost = State.optionalNumber("NextPenCost")
	if cost == nil or cost <= 0 then
		return
	end
	if State.number("Cash") < cost then
		Sfx.play("error")
		if not Theme.reduced() then
			status.root.Rotation = -3
			local tween = TweenService:Create(
				status.root,
				TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Rotation = 0 }
			)
			tween:Play()
		end
		return
	end
	slotsAtPress = State.optionalNumber("PenSlotsUnlocked") or 0
	levelAtPress = State.optionalNumber("PenLevel") or 0
	pending = true
	pendingToken += 1
	local token = pendingToken
	refresh()
	if not Net.requestBuyPenSlot() then
		failPending()
		return
	end
	task.delay(UiConfig.BUY_TIMEOUT_SECONDS, function()
		if token ~= pendingToken or not pending then
			return
		end
		if grew() then
			finishPending(true)
		else
			failPending()
		end
	end)
end

function PenShop.start(shopRoot: Frame, overlayRoot: Frame)
	if started then
		return
	end
	started = true

	dim = Instance.new("TextButton")
	dim.Name = "Dim"
	dim.Size = UDim2.fromScale(1, 1)
	dim.BackgroundColor3 = Color3.new(0, 0, 0)
	dim.BackgroundTransparency = 1
	dim.Text = ""
	dim.AutoButtonColor = false
	dim.Visible = false
	dim.Active = false
	dim.Parent = overlayRoot
	dim.Activated:Connect(function()
		PenShop.close()
	end)

	panel = Panel.create(shopRoot, "PEN EXPANSION")
	local phone = math.min(Theme.viewport().X, Theme.viewport().Y) <= 500
		or UserInputService.PreferredInput == Enum.PreferredInput.Touch
	if phone and math.min(Theme.viewport().X, Theme.viewport().Y) < 700 then
		panel.root.Size = UDim2.fromScale(0.62, 0.8)
	end

	local row = Util.frame()
	row.Name = "Pips"
	row.Position = UDim2.fromScale(0.06, 0.06)
	row.Size = UDim2.fromScale(0.88, 0.22)
	row.Parent = panel.body
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Padding = UDim.new(0.012, 0)
	list.Parent = row

	for index = 1, UiConfig.MAX_PEN_SLOTS do
		local pip = Util.frame()
		pip.Name = "Pip" .. tostring(index)
		pip.BackgroundColor3 = Theme.Night2
		pip.BackgroundTransparency = 0
		pip.Size = UDim2.fromScale(1 / UiConfig.MAX_PEN_SLOTS - 0.012, 0.9)
		pip.Parent = row
		Util.corner(0.25, 0).Parent = pip
		local pipStroke = Instance.new("UIStroke")
		pipStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		pipStroke.Parent = pip
		Theme.trackStroke(pipStroke, 2)
		local pipScale = Instance.new("UIScale")
		pipScale.Parent = pip
		drawLock(pip)
		pips[index] = pip
		pipScales[index] = pipScale
	end

	nowLabel = Label.create(panel.body, {
		text = "Now 0 / 12",
		font = "body",
		maxTextSize = 18,
		stroke = 2,
		xAlign = Enum.TextXAlignment.Left,
	})
	nowLabel.root.Position = UDim2.fromScale(0.08, 0.32)
	nowLabel.root.Size = UDim2.fromScale(0.4, 0.12)
	nextLabel = Label.create(panel.body, {
		text = "Next: 1 / 12",
		font = "body",
		maxTextSize = 18,
		stroke = 2,
		xAlign = Enum.TextXAlignment.Right,
	})
	nextLabel.root.Position = UDim2.fromScale(0.5, 0.32)
	nextLabel.root.Size = UDim2.fromScale(0.42, 0.12)
	levelLabel = Label.create(panel.body, {
		text = "Level 0 / 8",
		font = "body",
		maxTextSize = 18,
		stroke = 2,
		xAlign = Enum.TextXAlignment.Left,
	})
	levelLabel.root.Position = UDim2.fromScale(0.08, 0.46)
	levelLabel.root.Size = UDim2.fromScale(0.84, 0.12)

	buy = Button.create({
		name = "BuySlot",
		text = "Buy slot",
		ramp = "Green",
		parent = panel.body,
		position = UDim2.fromScale(0.08, 0.62),
		size = UDim2.fromScale(0.84, 0.2),
		onActivated = tryBuy,
		onDisabledPress = function()
			if not isMaxed() and not isLoading() and not pending then
				tryBuy()
			end
		end,
	})
	status = Label.create(panel.body, {
		text = "",
		font = "body",
		maxTextSize = 16,
		stroke = 2,
	})
	status.root.Position = UDim2.fromScale(0.08, 0.84)
	status.root.Size = UDim2.fromScale(0.84, 0.12)

	panel.close.Activated:Connect(function()
		PenShop.close()
	end)
	buy.hit.NextSelectionUp = panel.close
	panel.close.NextSelectionDown = buy.hit

	local function onBought()
		if pending then
			finishPending(true)
		else
			refresh()
		end
	end

	table.insert(disconnects, State.onChanged("Cash", refresh))
	table.insert(
		disconnects,
		State.onChanged("PenLevel", function()
			if pending and grew() then
				finishPending(true)
			else
				refresh()
			end
		end)
	)
	table.insert(
		disconnects,
		State.onChanged("PenSlotsUnlocked", function()
			if pending and grew() then
				finishPending(true)
			else
				refresh()
			end
		end)
	)
	table.insert(disconnects, State.onChanged("NextPenCost", refresh))
	table.insert(
		disconnects,
		Net.onPenSlotBought(function(_penLevel: number, _slots: number, _cost: number, _cash: number)
			onBought()
		end)
	)

	ContextActionService:BindActionAtPriority(ACTION_TOGGLE, function(_, state, _)
		if state ~= Enum.UserInputState.Begin then
			return Enum.ContextActionResult.Pass
		end
		if UserInputService.PreferredInput ~= Enum.PreferredInput.Gamepad then
			return Enum.ContextActionResult.Pass
		end
		PenShop.toggle()
		return Enum.ContextActionResult.Sink
	end, false, 3000, Enum.KeyCode.ButtonY)

	refresh()
end

function PenShop.destroy()
	ContextActionService:UnbindAction(ACTION_TOGGLE)
	ContextActionService:UnbindAction(ACTION_CLOSE)
	for _, disconnect in disconnects do
		disconnect()
	end
	table.clear(disconnects)
	started = false
	open = false
end

return table.freeze(PenShop)
