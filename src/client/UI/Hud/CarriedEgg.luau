--!strict
-- Top-centre chip while an egg is in hand. The attribute is the truth.
-- EggGrabbed only replays the pop and the "Grabbed!" flash if the attribute is late.

local TweenService = game:GetService("TweenService")

local Label = require(script.Parent.Parent.Components.Label)
local Net = require(script.Parent.Parent.Net)
local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.Theme)
local Util = require(script.Parent.Parent.Util)

local CarriedEgg = {}

local disconnects: { () -> () } = {}
local started = false

function CarriedEgg.start(hudRoot: Frame)
	if started then
		return
	end
	started = true

	local slot = Theme.place(hudRoot, "EggSlot", Vector2.new(0.5, 0), Vector2.new(0.5, 0.012), Vector2.new(0.36, 0.11))
	local scale = Instance.new("UIScale")
	scale.Scale = 1
	scale.Parent = slot

	local chip = Util.frame()
	chip.Name = "EggChip"
	chip.BackgroundColor3 = Theme.Night
	chip.BackgroundTransparency = 0.05
	chip.Size = UDim2.fromScale(1, 1)
	chip.Visible = false
	chip.Parent = slot
	Util.corner(0.28, 0).Parent = chip
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = chip
	Theme.trackStroke(stroke, 3)

	local egg = Util.frame()
	egg.Name = "Egg"
	egg.BackgroundColor3 = Theme.Slate
	egg.BackgroundTransparency = 0
	egg.AnchorPoint = Vector2.new(0, 0.5)
	egg.Position = UDim2.fromScale(0.04, 0.5)
	egg.Size = UDim2.fromScale(0.16, 0.72)
	egg.Parent = chip
	local eggAspect = Instance.new("UIAspectRatioConstraint")
	eggAspect.AspectRatio = 0.78
	eggAspect.Parent = egg
	Util.corner(0.5, 0).Parent = egg
	local eggGradient = Instance.new("UIGradient")
	eggGradient.Rotation = 90
	eggGradient.Parent = egg
	local eggGloss = Util.frame()
	eggGloss.BackgroundColor3 = Theme.White
	eggGloss.BackgroundTransparency = 0.45
	eggGloss.AnchorPoint = Vector2.new(0.5, 0)
	eggGloss.Position = UDim2.fromScale(0.5, 0.12)
	eggGloss.Size = UDim2.fromScale(0.55, 0.28)
	eggGloss.Parent = egg
	Util.corner(0.5, 0).Parent = eggGloss
	local glow = Instance.new("UIStroke")
	glow.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	glow.Parent = egg
	Theme.trackStroke(glow, 2.5)

	local title = Label.create(chip, {
		text = "Egg",
		font = "display",
		maxTextSize = 22,
		stroke = 2.5,
		xAlign = Enum.TextXAlignment.Left,
	})
	title.root.Position = UDim2.fromScale(0.22, 0.08)
	title.root.Size = UDim2.fromScale(0.74, 0.48)

	local hint = Label.create(chip, {
		text = "Run home!",
		font = "body",
		maxTextSize = 16,
		stroke = 2,
		xAlign = Enum.TextXAlignment.Left,
		color = Color3.fromRGB(220, 220, 230),
	})
	hint.root.Position = UDim2.fromScale(0.22, 0.52)
	hint.root.Size = UDim2.fromScale(0.74, 0.38)

	local showing = false
	local suppress = false
	local flashToken = 0
	local glowTween: Tween? = nil
	local popTween: Tween? = nil

	local function stopGlow()
		if glowTween then
			glowTween:Cancel()
			glowTween = nil
		end
	end

	local function applyTier(tier: string)
		local known = Theme.tierKnown(tier)
		local color = Theme.tierColor(tier)
		title.setText(if tier == "" then "Egg" elseif known then tier .. " egg" else tier)
		title.setColor(if known then color else Theme.White)
		egg.BackgroundColor3 = Theme.White
		eggGradient.Color = ColorSequence.new(color:Lerp(Theme.White, 0.35), color)
		stopGlow()
		glow.Color = color
		if not Theme.reduced() then
			local tween = TweenService:Create(
				glow,
				TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
				{ Color = color:Lerp(Theme.White, 0.65) }
			)
			glowTween = tween
			tween:Play()
		end
	end

	local function playIn()
		chip.Visible = true
		showing = true
		if popTween then
			popTween:Cancel()
		end
		if Theme.reduced() then
			scale.Scale = 1
			return
		end
		scale.Scale = 0.7
		local tween = TweenService:Create(
			scale,
			TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1 }
		)
		popTween = tween
		tween:Play()
	end

	local function playOut()
		if not showing and not chip.Visible then
			return
		end
		showing = false
		stopGlow()
		if popTween then
			popTween:Cancel()
		end
		if Theme.reduced() then
			chip.Visible = false
			scale.Scale = 1
			return
		end
		local tween = TweenService:Create(
			scale,
			TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Scale = 0.7 }
		)
		popTween = tween
		tween.Completed:Connect(function(state: Enum.PlaybackState)
			if state == Enum.PlaybackState.Completed and not showing then
				chip.Visible = false
			end
		end)
		tween:Play()
	end

	local function flashGrabbed()
		flashToken += 1
		local token = flashToken
		hint.setText("Grabbed!")
		task.delay(0.8, function()
			if token == flashToken and showing then
				hint.setText("Run home!")
			end
		end)
	end

	local function render()
		local tier = State.text("CarriedEggTier")
		if tier == "" then
			suppress = false
			hint.setText("Run home!")
			playOut()
			return
		end
		if suppress then
			return
		end
		applyTier(tier)
		if not showing then
			playIn()
		end
	end

	table.insert(disconnects, State.onChanged("CarriedEggTier", render))
	table.insert(
		disconnects,
		Net.onEggGrabbed(function(payload: unknown)
			local tier = Net.tierFromPayload(payload)
			flashGrabbed()
			if State.text("CarriedEggTier") == "" then
				suppress = false
				applyTier(tier or "")
				playIn()
			elseif showing then
				playIn()
			end
		end)
	)
	table.insert(
		disconnects,
		Net.onEggDelivered(function()
			suppress = true
			playOut()
		end)
	)
	table.insert(
		disconnects,
		Net.onCaught(function()
			suppress = true
			playOut()
		end)
	)
	render()
end

function CarriedEgg.destroy()
	for _, disconnect in disconnects do
		disconnect()
	end
	table.clear(disconnects)
	started = false
end

return table.freeze(CarriedEgg)
