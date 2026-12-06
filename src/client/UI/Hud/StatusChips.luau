--!strict
-- Hidden chip and dog-alert chip. Both say the state in words. Hidden when calm.

local TweenService = game:GetService("TweenService")

local Label = require(script.Parent.Parent.Components.Label)
local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.Theme)
local Util = require(script.Parent.Parent.Util)

local StatusChips = {}

local disconnects: { () -> () } = {}
local started = false

local CALM = {
	patrol = true,
	idle = true,
	calm = true,
	none = true,
	ok = true,
	safe = true,
}

local HOT = {
	chase = true,
	attack = true,
	aggro = true,
}

local WARM = {
	suspicious = true,
	alert = true,
	search = true,
	investigate = true,
}

function StatusChips.start(hudRoot: Frame)
	if started then
		return
	end
	started = true

	local slot = Theme.place(hudRoot, "StatusSlot", Vector2.new(1, 0), Vector2.new(0.98, 0.02), Vector2.new(0.22, 0.16))

	local hidden = Util.frame()
	hidden.Name = "HiddenChip"
	hidden.BackgroundColor3 = Theme.ramp("Blue").bottom
	hidden.BackgroundTransparency = 1
	hidden.Size = UDim2.fromScale(1, 0.42)
	hidden.Visible = false
	hidden.Parent = slot
	Util.corner(0.3, 0).Parent = hidden
	local eye = Util.frame()
	eye.AnchorPoint = Vector2.new(0, 0.5)
	eye.Position = UDim2.fromScale(0.08, 0.5)
	eye.Size = UDim2.fromScale(0.16, 0.62)
	eye.BackgroundColor3 = Theme.White
	eye.BackgroundTransparency = 0
	eye.Parent = hidden
	Util.corner(0.5, 0).Parent = eye
	local pupil = Util.frame()
	pupil.AnchorPoint = Vector2.new(0.5, 0.5)
	pupil.Position = UDim2.fromScale(0.5, 0.5)
	pupil.Size = UDim2.fromScale(0.4, 0.4)
	pupil.BackgroundColor3 = Theme.Ink
	pupil.BackgroundTransparency = 0
	pupil.Parent = eye
	Util.corner(0.5, 0).Parent = pupil
	local hiddenLabel = Label.create(hidden, {
		text = "Hidden",
		font = "display",
		maxTextSize = 16,
		stroke = 2,
		xAlign = Enum.TextXAlignment.Left,
	})
	hiddenLabel.root.Position = UDim2.fromScale(0.28, 0.1)
	hiddenLabel.root.Size = UDim2.fromScale(0.68, 0.8)

	local dog = Util.frame()
	dog.Name = "DogChip"
	dog.BackgroundColor3 = Theme.Night
	dog.BackgroundTransparency = 0.05
	dog.Position = UDim2.fromScale(0, 0.5)
	dog.Size = UDim2.fromScale(1, 0.46)
	dog.Visible = false
	dog.Parent = slot
	Util.corner(0.3, 0).Parent = dog
	local dogStroke = Instance.new("UIStroke")
	dogStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	dogStroke.Parent = dog
	Theme.trackStroke(dogStroke, 2.5)

	local bang = Util.frame()
	bang.Name = "Bang"
	bang.AnchorPoint = Vector2.new(0, 0.5)
	bang.Position = UDim2.fromScale(0.06, 0.42)
	bang.Size = UDim2.fromScale(0.06, 0.42)
	bang.BackgroundColor3 = Theme.White
	bang.BackgroundTransparency = 0
	bang.Visible = false
	bang.Parent = dog
	local bangDot = Util.frame()
	bangDot.AnchorPoint = Vector2.new(0.5, 0)
	bangDot.Position = UDim2.fromScale(0.5, 1.35)
	bangDot.Size = UDim2.fromScale(1, 0.45)
	bangDot.BackgroundColor3 = Theme.White
	bangDot.BackgroundTransparency = 0
	bangDot.Parent = bang
	Util.corner(0.5, 0).Parent = bangDot

	local pips: { Frame } = {}
	for index = 1, 5 do
		local pip = Util.frame()
		pip.Name = "Pip" .. tostring(index)
		pip.BackgroundColor3 = Theme.Slate
		pip.BackgroundTransparency = 0
		pip.Position = UDim2.fromScale(0.16 + (index - 1) * 0.1, 0.28)
		pip.Size = UDim2.fromScale(0.08, 0.44)
		pip.Visible = false
		pip.Parent = dog
		Util.corner(0.4, 0).Parent = pip
		pips[index] = pip
	end

	local word = Label.create(dog, {
		text = "",
		font = "body",
		maxTextSize = 16,
		stroke = 2,
		xAlign = Enum.TextXAlignment.Left,
	})
	word.root.Position = UDim2.fromScale(0.16, 0.1)
	word.root.Size = UDim2.fromScale(0.8, 0.8)

	local pulse: Tween? = nil
	local function stopPulse()
		if pulse then
			pulse:Cancel()
			pulse = nil
		end
	end

	local function showHidden()
		local on = State.flag("IsHidden")
		hidden.Visible = on
		if not on then
			hidden.BackgroundTransparency = 1
			return
		end
		local tween = TweenService:Create(
			hidden,
			TweenInfo.new(Theme.motionTime(0.2), Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 0.05 }
		)
		tween:Play()
	end

	local function showDog()
		stopPulse()
		local reading = State.dogAlert()
		if reading.kind == "missing" then
			dog.Visible = false
			return
		end
		if reading.kind == "number" then
			if reading.number <= 0 then
				dog.Visible = false
				return
			end
			dog.Visible = true
			bang.Visible = true
			word.setText("")
			local filled = math.clamp(math.ceil(math.min(reading.number, 100) / 20), 0, 5)
			local hot = reading.number >= 60
			local color = if hot
				then Theme.ramp("Red").bottom
				elseif reading.number >= 30 then Theme.Amber
				else Theme.Slate
			for index, pip in pips do
				pip.Visible = true
				pip.BackgroundColor3 = if index <= filled then color else Theme.Night2
			end
			if hot and not Theme.reduced() then
				local tween = TweenService:Create(
					dog,
					TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
					{ BackgroundColor3 = Theme.ramp("Red").lip }
				)
				pulse = tween
				tween:Play()
			end
			return
		end
		local key = string.lower(reading.text)
		if CALM[key] then
			dog.Visible = false
			return
		end
		dog.Visible = true
		bang.Visible = false
		for _, pip in pips do
			pip.Visible = false
		end
		word.setText(reading.text)
		if HOT[key] then
			word.setColor(Theme.ramp("Red").top)
			dog.BackgroundColor3 = Theme.Night
			if not Theme.reduced() then
				local tween = TweenService:Create(
					dog,
					TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
					{ BackgroundColor3 = Theme.ramp("Red").lip }
				)
				pulse = tween
				tween:Play()
			end
		elseif WARM[key] then
			word.setColor(Theme.Amber)
			dog.BackgroundColor3 = Theme.Night
		else
			word.setColor(Theme.White)
			dog.BackgroundColor3 = Theme.Night
		end
	end

	table.insert(disconnects, State.onChanged("IsHidden", showHidden))
	table.insert(disconnects, State.onChanged("DogAlert", showDog))
	showHidden()
	showDog()
end

function StatusChips.destroy()
	for _, disconnect in disconnects do
		disconnect()
	end
	table.clear(disconnects)
	started = false
end

return table.freeze(StatusChips)
