--!strict
-- Bottom-centre stamina pill. Hidden after it has been full for 1.5s.
-- The tick is 20% of the bar (design.md). Sprint's absolute 20-point gate lives on the touch button.

local TweenService = game:GetService("TweenService")

local Label = require(script.Parent.Parent.Components.Label)
local Meter = require(script.Parent.Parent.Components.Meter)
local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.Theme)
local Util = require(script.Parent.Parent.Util)

local StaminaBar = {}

local disconnects: { () -> () } = {}
local started = false

function StaminaBar.start(hudRoot: Frame)
	if started then
		return
	end
	started = true

	local slot =
		Theme.place(hudRoot, "StaminaSlot", Vector2.new(0.5, 1), Vector2.new(0.5, 0.97), Vector2.new(0.28, 0.036))
	local group = Instance.new("CanvasGroup")
	group.Name = "StaminaGroup"
	group.BackgroundTransparency = 1
	group.BorderSizePixel = 0
	group.Size = UDim2.fromScale(1, 1)
	group.GroupTransparency = 1
	group.Parent = slot

	local meter = Meter.create(group, "Stamina")
	local tick = Util.frame()
	tick.Name = "SprintTick"
	tick.BackgroundColor3 = Theme.White
	tick.BackgroundTransparency = 0.15
	tick.AnchorPoint = Vector2.new(0.5, 0.5)
	tick.Position = UDim2.fromScale(0.2, 0.5)
	tick.Size = UDim2.fromScale(0.012, 1.45)
	tick.ZIndex = 3
	tick.Parent = group

	local tired = Label.create(slot, {
		text = "Tired",
		font = "body",
		maxTextSize = 16,
		stroke = 2,
		color = Theme.Warning,
		xAlign = Enum.TextXAlignment.Left,
	})
	tired.root.Name = "Tired"
	tired.root.AnchorPoint = Vector2.new(0, 1)
	tired.root.Position = UDim2.fromScale(0, -0.15)
	tired.root.Size = UDim2.fromScale(0.45, 1.15)
	tired.root.Visible = false

	local pulse: Tween? = nil
	local fade: Tween? = nil
	local hideToken = 0
	local shown = false
	local low = false

	local function setGroup(alpha: number, seconds: number)
		if fade then
			fade:Cancel()
			fade = nil
		end
		local duration = Theme.motionTime(seconds)
		if duration <= 0 then
			group.GroupTransparency = alpha
			return
		end
		local tween =
			TweenService:Create(group, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				GroupTransparency = alpha,
			})
		fade = tween
		tween:Play()
	end

	local function stopPulse()
		if pulse then
			pulse:Cancel()
			pulse = nil
		end
	end

	local function colorFor(fraction: number): Color3
		local green = Theme.ramp("Green").bottom
		local red = Theme.ramp("Red").bottom
		if fraction >= 0.5 then
			return Theme.Amber:Lerp(green, (fraction - 0.5) / 0.5)
		end
		return red:Lerp(Theme.Amber, math.clamp(fraction / 0.5, 0, 1))
	end

	local function render()
		local stamina = State.optionalNumber("Stamina")
		if stamina == nil then
			hideToken += 1
			shown = false
			low = false
			stopPulse()
			tired.root.Visible = false
			group.GroupTransparency = 1
			return
		end
		local maxValue = State.optionalNumber("StaminaMax")
		-- 100 is only a display stand-in until StaminaMax replicates (design.md max).
		local denom = if maxValue ~= nil then math.max(maxValue, 1) else 100
		local fraction = math.clamp(stamina / denom, 0, 1)
		meter.setFraction(fraction, 0.1)

		local nowLow = fraction < 0.2 and fraction < 0.999
		tired.root.Visible = nowLow
		if nowLow and not low then
			low = true
			stopPulse()
			if Theme.reduced() then
				meter.setFillColor(Theme.ramp("Red").bottom)
			else
				meter.fill.BackgroundColor3 = Color3.fromRGB(255, 90, 90)
				local tween = TweenService:Create(
					meter.fill,
					TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
					{ BackgroundColor3 = Theme.Tired }
				)
				pulse = tween
				tween:Play()
			end
		elseif not nowLow then
			low = false
			stopPulse()
			meter.setFillColor(colorFor(fraction))
		end

		if fraction >= 0.999 then
			if shown then
				hideToken += 1
				local token = hideToken
				task.delay(1.5, function()
					if token ~= hideToken then
						return
					end
					shown = false
					setGroup(1, 0.35)
				end)
			end
		else
			hideToken += 1
			if not shown then
				shown = true
				setGroup(0, 0.15)
			end
		end
	end

	table.insert(disconnects, State.onChanged("Stamina", render))
	table.insert(disconnects, State.onChanged("StaminaMax", render))
	render()
end

function StaminaBar.destroy()
	for _, disconnect in disconnects do
		disconnect()
	end
	table.clear(disconnects)
	started = false
end

return table.freeze(StaminaBar)
