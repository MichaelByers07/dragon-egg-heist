--!strict
-- Top-left cash pill with a thin hoard line. Counts up on a gain, punches once, and floats "+N".
-- Tiny gains (about 2% or a 1-2 cash tick) just swap the digits.

local TweenService = game:GetService("TweenService")

local Bus = require(script.Parent.Parent.Bus)
local Coin = require(script.Parent.Parent.Components.Coin)
local Label = require(script.Parent.Parent.Components.Label)
local Pool = require(script.Parent.Parent.Components.Pool)
local UiConfig = require(script.Parent.Parent.Config)
local Format = require(script.Parent.Parent.Format)
local Sfx = require(script.Parent.Parent.Sfx)
local Meter = require(script.Parent.Parent.Components.Meter)
local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.Theme)
local Util = require(script.Parent.Parent.Util)

local CashCounter = {}

local connections: { RBXScriptConnection } = {}
local disconnects: { () -> () } = {}
local disconnectCash: (() -> ())? = nil
local started = false

local function isTiny(previous: number, delta: number): boolean
	if delta <= 2 then
		return true
	end
	if previous > 0 and delta / previous <= UiConfig.CASH_TINY_GAIN_FRACTION then
		return true
	end
	return false
end

function CashCounter.start(hudRoot: Frame, popupRoot: Frame)
	if started then
		return
	end
	started = true

	local slot = Theme.place(hudRoot, "CashSlot", Vector2.new(0, 0), Vector2.new(0.02, 0.02), Vector2.new(0.3, 0.11))
	local plate = Util.frame()
	plate.Name = "CashPlate"
	plate.BackgroundColor3 = Theme.ramp("Gold").bottom
	plate.Size = UDim2.fromScale(1, 1)
	plate.Parent = slot
	Util.corner(0.4, 0).Parent = plate
	local plateStroke = Instance.new("UIStroke")
	plateStroke.Color = Theme.ramp("Gold").lip
	plateStroke.Parent = plate
	Theme.trackStroke(plateStroke, 3)
	local plateGradient = Instance.new("UIGradient")
	plateGradient.Color = ColorSequence.new(Theme.ramp("Gold").top, Theme.ramp("Gold").bottom)
	plateGradient.Rotation = 90
	plateGradient.Parent = plate

	local row = Util.frame()
	row.Name = "CashRow"
	row.Position = UDim2.fromScale(0.04, 0.04)
	row.Size = UDim2.fromScale(0.92, 0.68)
	row.Parent = plate
	Bus.setCashRow(row)

	local punch = Instance.new("UIScale")
	punch.Name = "Punch"
	punch.Parent = row

	local coinSlot = Util.frame()
	coinSlot.Name = "CoinSlot"
	coinSlot.AnchorPoint = Vector2.new(0, 0.5)
	coinSlot.Position = UDim2.fromScale(0, 0.5)
	coinSlot.Size = UDim2.fromScale(0.2, 0.9)
	coinSlot.Parent = row
	Coin.create(coinSlot, "Coin")

	local number = Label.create(row, {
		text = "0",
		font = "display",
		maxTextSize = 34,
		stroke = 3,
		xAlign = Enum.TextXAlignment.Right,
	})
	number.root.AnchorPoint = Vector2.new(1, 0.5)
	number.root.Position = UDim2.fromScale(1, 0.5)
	number.root.Size = UDim2.fromScale(0.76, 0.86)
	number.setColor(Theme.Ink)

	local hoard = Meter.create(plate, "HoardLine")
	hoard.root.AnchorPoint = Vector2.new(0.5, 1)
	hoard.root.Position = UDim2.fromScale(0.5, 0.92)
	hoard.root.Size = UDim2.fromScale(0.88, 0.14)
	local function refreshHoard()
		local amount = State.optionalNumber("HoardAmount")
		local cap = State.optionalNumber("HoardCap")
		if amount == nil or cap == nil or cap <= 0 then
			hoard.root.Visible = false
			return
		end
		hoard.root.Visible = true
		hoard.setFraction(math.clamp(amount / cap, 0, 1), 0.1)
		hoard.setFillColor(if amount >= cap then Theme.Amber else Theme.ramp("Green").bottom)
	end
	table.insert(disconnects, State.onChanged("HoardAmount", refreshHoard))
	table.insert(disconnects, State.onChanged("HoardCap", refreshHoard))
	refreshHoard()

	local displayed = Instance.new("NumberValue")
	displayed.Name = "DisplayedCash"
	displayed.Value = 0
	displayed.Parent = row
	table.insert(
		connections,
		displayed.Changed:Connect(function(value: number)
			number.setText(Format.cash(math.floor(value + 1e-4)))
		end)
	)

	local countTween: Tween? = nil
	local punchToken = 0
	local seen = typeof(State.raw("Cash")) == "number"
	local lastServer = if seen then State.number("Cash") else 0
	if seen then
		displayed.Value = lastServer
		number.setText(Format.cash(lastServer))
	end

	local floaterPool = Pool.labels(popupRoot, UiConfig.FLOATER_POOL, function(label: TextLabel)
		label.FontFace = Theme.displayFont()
		label.TextColor3 = Theme.White
		label.TextXAlignment = Enum.TextXAlignment.Right
		label.AnchorPoint = Vector2.new(0, 0)
		label.Size = UDim2.fromScale(0.16, 0.06)
		local constraint = Instance.new("UITextSizeConstraint")
		constraint.MinTextSize = 12
		constraint.MaxTextSize = 32
		constraint.Parent = label
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
		stroke.Parent = label
		Theme.trackStroke(stroke, 3)
		local gradient = Instance.new("UIGradient")
		gradient.Color = ColorSequence.new(Theme.CashTop, Theme.CashBottom)
		gradient.Rotation = 90
		gradient.Parent = label
	end)

	local activeFloater: TextLabel? = nil
	local floaterAmount = 0
	local floaterStarted = 0
	local floaterTweens: { Tween } = {}

	local function placeFloater(label: TextLabel, amount: number)
		label.Text = "+" .. Format.cash(amount)
		label.TextTransparency = 0
		local stroke = label:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Transparency = 0
		end
		local cash = Bus.getCashRow()
		local origin = popupRoot.AbsolutePosition
		local base = if cash then cash.AbsolutePosition + Vector2.new(cash.AbsoluteSize.X * 0.35, 0) else origin
		label.Position = UDim2.fromOffset(base.X - origin.X, base.Y - origin.Y)
		for _, tween in floaterTweens do
			tween:Cancel()
		end
		table.clear(floaterTweens)
		local rise = Theme.viewport().Y * 0.04
		local move = TweenService:Create(
			label,
			TweenInfo.new(Theme.motionTime(0.9), Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = label.Position - UDim2.fromOffset(0, rise) }
		)
		local fade = TweenService:Create(
			label,
			TweenInfo.new(Theme.motionTime(0.9), Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ TextTransparency = 1 }
		)
		table.insert(floaterTweens, move)
		table.insert(floaterTweens, fade)
		if stroke then
			local strokeFade = TweenService:Create(
				stroke,
				TweenInfo.new(Theme.motionTime(0.9), Enum.EasingStyle.Quad, Enum.EasingDirection.In),
				{ Transparency = 1 }
			)
			table.insert(floaterTweens, strokeFade)
			strokeFade:Play()
		end
		move:Play()
		fade:Play()
		fade.Completed:Connect(function(state: Enum.PlaybackState)
			if state == Enum.PlaybackState.Completed and activeFloater == label then
				activeFloater = nil
				floaterPool.release(label)
			end
		end)
	end

	local function showFloater(delta: number)
		local now = os.clock()
		if activeFloater and now - floaterStarted <= 0.4 then
			floaterAmount += delta
			activeFloater.Text = "+" .. Format.cash(floaterAmount)
			return
		end
		if activeFloater then
			floaterPool.release(activeFloater)
			activeFloater = nil
		end
		floaterAmount = delta
		floaterStarted = now
		local label = floaterPool.acquire()
		activeFloater = label
		placeFloater(label, floaterAmount)
	end

	local function punchRow()
		if Theme.reduced() then
			punch.Scale = 1
			return
		end
		punchToken += 1
		local token = punchToken
		local up = TweenService:Create(
			punch,
			TweenInfo.new(0.065, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Scale = UiConfig.CASH_PUNCH_SCALE }
		)
		up.Completed:Connect(function()
			if token ~= punchToken then
				return
			end
			TweenService:Create(punch, TweenInfo.new(0.065, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Scale = 1,
			}):Play()
		end)
		up:Play()
		Sfx.play("cashGain")
	end

	local function countTo(target: number, seconds: number, style: Enum.EasingStyle)
		if countTween then
			countTween:Cancel()
			countTween = nil
		end
		local duration = Theme.countTime(seconds)
		if duration <= 0 then
			displayed.Value = target
			return
		end
		local tween = TweenService:Create(displayed, TweenInfo.new(duration, style, Enum.EasingDirection.Out), {
			Value = target,
		})
		countTween = tween
		tween.Completed:Connect(function()
			if countTween == tween then
				countTween = nil
			end
		end)
		tween:Play()
	end

	local function onCash()
		local now = State.number("Cash")
		if not seen then
			seen = typeof(State.raw("Cash")) == "number"
			if not seen then
				return
			end
			lastServer = now
			displayed.Value = now
			return
		end
		local delta = now - lastServer
		lastServer = now
		if delta == 0 then
			return
		end
		if delta < 0 then
			countTo(now, 0.4, Enum.EasingStyle.Quad)
			return
		end
		if isTiny(now - delta, delta) then
			if countTween then
				countTween:Cancel()
				countTween = nil
			end
			displayed.Value = now
			return
		end
		local wasCounting = countTween ~= nil
		countTo(now, 0.65, Enum.EasingStyle.Quart)
		showFloater(delta)
		if not wasCounting then
			punchRow()
		end
	end

	disconnectCash = State.onChanged("Cash", onCash)
end

function CashCounter.destroy()
	if disconnectCash then
		disconnectCash()
		disconnectCash = nil
	end
	for _, disconnect in disconnects do
		disconnect()
	end
	table.clear(disconnects)
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	started = false
end

return table.freeze(CashCounter)
