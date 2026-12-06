--!strict
-- Caught! and Delivered! sit under the carried-egg row. One shows at a time.
-- A third popup drops the oldest waiting one. Toasts are separate and never steal input.

local TweenService = game:GetService("TweenService")

local Bus = require(script.Parent.Parent.Bus)
local Label = require(script.Parent.Parent.Components.Label)
local Pill = require(script.Parent.Parent.Components.Pill)
local Net = require(script.Parent.Parent.Net)
local Sfx = require(script.Parent.Parent.Sfx)
local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.Theme)
local Util = require(script.Parent.Parent.Util)

type PopupKind = "caught" | "delivered"

type Item = {
	kind: PopupKind,
	tier: string,
}

local FeedbackPopups = {}

local disconnects: { () -> () } = {}
local started = false
local lastTier = ""
local queue: { Item } = {}
local playing = false
local playToken = 0

local slot: Frame
local pill: Pill.Handle
local title: Label.Handle
local sub: Label.Handle
local vignette: Frame
local toastLabel: Label.Handle
local toastSlot: Frame
local toastToken = 0

local function rememberTier()
	local tier = State.text("CarriedEggTier")
	if tier ~= "" then
		lastTier = tier
	end
end

local function fadeVignette()
	if Theme.reduced() then
		vignette.BackgroundTransparency = 1
		return
	end
	vignette.BackgroundTransparency = 1
	local fadeIn = TweenService:Create(vignette, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		BackgroundTransparency = 0.75,
	})
	fadeIn.Completed:Connect(function(state: Enum.PlaybackState)
		if state ~= Enum.PlaybackState.Completed then
			return
		end
		TweenService:Create(vignette, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			BackgroundTransparency = 1,
		}):Play()
	end)
	fadeIn:Play()
end

local function shake(target: GuiObject)
	if Theme.reduced() then
		target.Rotation = 0
		return
	end
	local steps = { 6, -6, 4, -3, 0 }
	local index = 1
	local function nextStep()
		if index > #steps then
			return
		end
		local goal = steps[index]
		index += 1
		local tween = TweenService:Create(
			target,
			TweenInfo.new(0.06, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
			{ Rotation = goal }
		)
		tween.Completed:Connect(function()
			nextStep()
		end)
		tween:Play()
	end
	nextStep()
end

local function burst()
	local cash = Bus.getCashRow()
	if not cash or not slot.Parent or not slot.Parent:IsA("GuiObject") then
		return
	end
	local parent = slot.Parent :: GuiObject
	local origin = parent.AbsolutePosition
	local center = cash.AbsolutePosition + cash.AbsoluteSize * 0.5
	for index = 1, 6 do
		local dot = Util.frame()
		dot.Name = "CashDot"
		dot.BackgroundColor3 = Theme.ramp("Gold").top
		dot.BackgroundTransparency = 0
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Size = UDim2.fromOffset(10, 10)
		dot.Position = UDim2.fromOffset(center.X - origin.X, center.Y - origin.Y)
		dot.Parent = parent
		Util.corner(0.5, 0).Parent = dot
		local angle = (index / 6) * math.pi * 2
		local distance = 28 + index * 6
		local goal = dot.Position + UDim2.fromOffset(math.cos(angle) * distance, math.sin(angle) * distance - 16)
		TweenService
			:Create(dot, TweenInfo.new(Theme.motionTime(0.45), Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = goal,
				BackgroundTransparency = 1,
			})
			:Play()
		task.delay(0.5, function()
			dot:Destroy()
		end)
	end
end

local function present(item: Item, done: () -> ())
	playToken += 1
	local token = playToken
	local hold = if item.kind == "caught" then 1.6 else 1.8
	pill.setRamp(if item.kind == "caught" then "Red" else "Green")
	title.setText(if item.kind == "caught" then "Caught!" else "Delivered!")
	if item.kind == "caught" then
		sub.setText(if item.tier ~= "" then "Your egg went back to the nest" else "")
		sub.setColor(Theme.Warning)
		Sfx.play("caught")
		fadeVignette()
	else
		local line = if item.tier ~= "" then item.tier .. " egg home" else ""
		sub.setText(line)
		sub.setColor(Theme.White)
		Sfx.play("delivered")
		burst()
	end
	slot.Visible = true
	slot.Rotation = 0
	pill.scale.Scale = if Theme.reduced() then 1 else 0.6
	title.setTransparency(0)
	sub.setTransparency(0)
	local pop = TweenService:Create(
		pill.scale,
		TweenInfo.new(Theme.motionTime(0.22), Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = 1 }
	)
	pop.Completed:Connect(function()
		if token ~= playToken then
			return
		end
		if item.kind == "caught" then
			shake(slot)
		end
	end)
	pop:Play()

	task.delay(Theme.countTime(hold), function()
		if token ~= playToken then
			return
		end
		local outInfo = TweenInfo.new(Theme.motionTime(0.2), Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		TweenService:Create(pill.scale, outInfo, { Scale = 0.9 }):Play()
		title.setTransparency(1)
		sub.setTransparency(1)
		task.delay(Theme.motionTime(0.2), function()
			if token ~= playToken then
				return
			end
			slot.Visible = false
			slot.Rotation = 0
			playing = false
			done()
		end)
	end)
end

local function pump()
	if playing then
		return
	end
	local item = table.remove(queue, 1)
	if not item then
		return
	end
	playing = true
	present(item, pump)
end

local function enqueue(item: Item)
	table.insert(queue, item)
	while #queue > 2 do
		table.remove(queue, 1)
	end
	-- A popup already on screen counts as one of the two. Drop the oldest waiter.
	if playing and #queue > 1 then
		table.remove(queue, 1)
	end
	pump()
end

function FeedbackPopups.showCaught(tier: string?)
	local shown = if tier == nil then lastTier else tier
	lastTier = ""
	enqueue({ kind = "caught", tier = shown })
end

function FeedbackPopups.showDelivered(tier: string?)
	local shown = tier or lastTier
	lastTier = ""
	enqueue({ kind = "delivered", tier = shown })
end

function FeedbackPopups.showToast(message: string)
	if not started then
		return
	end
	toastToken += 1
	local token = toastToken
	toastLabel.setText(message)
	toastSlot.Visible = true
	toastLabel.setTransparency(0)
	task.delay(1.4, function()
		if token ~= toastToken then
			return
		end
		toastLabel.setTransparency(1)
		task.delay(0.15, function()
			if token == toastToken then
				toastSlot.Visible = false
			end
		end)
	end)
end

function FeedbackPopups.start(popupRoot: Frame)
	if started then
		return
	end
	started = true

	vignette = Util.frame()
	vignette.Name = "Vignette"
	vignette.BackgroundColor3 = Theme.ramp("Red").bottom
	vignette.BackgroundTransparency = 1
	vignette.Size = UDim2.fromScale(1, 1)
	vignette.Active = false
	vignette.ZIndex = 1
	vignette.Parent = popupRoot
	local vignetteGradient = Instance.new("UIGradient")
	vignetteGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(0.22, 1),
		NumberSequenceKeypoint.new(0.78, 1),
		NumberSequenceKeypoint.new(1, 0.15),
	})
	vignetteGradient.Parent = vignette

	slot = Theme.place(popupRoot, "PopupSlot", Vector2.new(0.5, 0), Vector2.new(0.5, 0.14), Vector2.new(0.42, 0.18))
	slot.Visible = false
	slot.ZIndex = 2
	pill = Pill.create(slot, "Popup", "Red")
	title = Label.create(pill.body, {
		text = "Caught!",
		font = "display",
		maxTextSize = 40,
		stroke = 5,
		shadowPx = 4,
	})
	title.root.Position = UDim2.fromScale(0.06, 0.12)
	title.root.Size = UDim2.fromScale(0.88, 0.48)
	sub = Label.create(pill.body, {
		text = "",
		font = "body",
		maxTextSize = 18,
		stroke = 2,
	})
	sub.root.Position = UDim2.fromScale(0.08, 0.6)
	sub.root.Size = UDim2.fromScale(0.84, 0.28)

	toastSlot =
		Theme.place(popupRoot, "ToastSlot", Vector2.new(0.5, 0.5), Vector2.new(0.5, 0.74), Vector2.new(0.42, 0.07))
	toastSlot.Visible = false
	local toastBack = Util.frame()
	toastBack.BackgroundColor3 = Theme.Night
	toastBack.BackgroundTransparency = 0.1
	toastBack.Size = UDim2.fromScale(1, 1)
	toastBack.Parent = toastSlot
	Util.corner(0.3, 0).Parent = toastBack
	local toastStroke = Instance.new("UIStroke")
	toastStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	toastStroke.Parent = toastBack
	Theme.trackStroke(toastStroke, 2.5)
	toastLabel = Label.create(toastBack, {
		text = "",
		font = "body",
		maxTextSize = 18,
		stroke = 2,
	})

	rememberTier()
	table.insert(disconnects, State.onChanged("CarriedEggTier", rememberTier))
	table.insert(
		disconnects,
		Net.onCaught(function(tier: string, _stunSeconds: number)
			FeedbackPopups.showCaught(tier)
		end)
	)
	table.insert(
		disconnects,
		Net.onEggDelivered(function(_slotId: number, tier: string, _cradleIndex: number, _hatchEndsAt: number)
			FeedbackPopups.showDelivered(if tier == "" then nil else tier)
		end)
	)
end

function FeedbackPopups.destroy()
	for _, disconnect in disconnects do
		disconnect()
	end
	table.clear(disconnects)
	playToken += 1
	started = false
end

return table.freeze(FeedbackPopups)
