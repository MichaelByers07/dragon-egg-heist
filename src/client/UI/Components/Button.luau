--!strict
-- Chunky lip button: lip, gradient face, ink stroke, gloss strip, Fredoka label.

local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Coin = require(script.Parent.Coin)
local Label = require(script.Parent.Label)
local Sfx = require(script.Parent.Parent.Sfx)
local Theme = require(script.Parent.Parent.Theme)
local Util = require(script.Parent.Parent.Util)

local UiConfig = require(script.Parent.Parent.Config)

export type RampName = "Green" | "Red" | "Gold" | "Blue" | "Purple" | "Ember" | "Grey"

export type Options = {
	name: string,
	text: string,
	ramp: RampName,
	parent: GuiObject,
	size: UDim2?,
	position: UDim2?,
	anchor: Vector2?,
	selectable: boolean?,
	playClick: boolean?,
	onActivated: (() -> ())?,
	onPress: (() -> ())?,
	onRelease: (() -> ())?,
	onDisabledPress: (() -> ())?,
}

export type Handle = {
	root: Frame,
	hit: TextButton,
	face: Frame,
	setText: (text: string) -> (),
	setPrice: (price: string?) -> (),
	setEnabled: (enabled: boolean) -> (),
	setRamp: (ramp: RampName) -> (),
	setLit: (lit: boolean) -> (),
	setVisible: (visible: boolean) -> (),
	isEnabled: () -> boolean,
	destroy: () -> (),
}

local Button = {}

local function isKeyboard(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse
end

function Button.create(options: Options): Handle
	local root = Util.frame()
	root.Name = options.name
	root.Size = options.size or UDim2.fromScale(1, 1)
	root.Position = options.position or UDim2.fromScale(0, 0)
	root.AnchorPoint = options.anchor or Vector2.zero
	root.Parent = options.parent

	local pressScale = Instance.new("UIScale")
	pressScale.Name = "PressScale"
	pressScale.Scale = 1
	pressScale.Parent = root

	local lip = Util.frame()
	lip.Name = "Lip"
	lip.BackgroundTransparency = 0
	lip.Size = UDim2.fromScale(1, 1)
	lip.Position = UDim2.fromScale(0, 0.12)
	lip.ZIndex = 1
	lip.Parent = root
	local lipCorner = Util.corner(0.22, 0)
	lipCorner.Parent = lip
	local lipStroke = Instance.new("UIStroke")
	lipStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	lipStroke.Parent = lip
	Theme.trackStroke(lipStroke, 3)

	local face = Util.frame()
	face.Name = "Face"
	face.BackgroundColor3 = Theme.White
	face.BackgroundTransparency = 0
	face.Size = UDim2.fromScale(1, 1)
	face.ZIndex = 2
	face.Parent = root
	local faceCorner = Util.corner(0.22, 0)
	faceCorner.Parent = face
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Parent = face
	local faceStroke = Instance.new("UIStroke")
	faceStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	faceStroke.Parent = face
	Theme.trackStroke(faceStroke, 3)

	local gloss = Util.frame()
	gloss.Name = "Gloss"
	gloss.BackgroundColor3 = Theme.White
	gloss.BackgroundTransparency = 0.55
	gloss.Size = UDim2.fromScale(1, 0.12)
	gloss.ZIndex = 3
	gloss.Parent = face
	local glossCorner = Util.corner(0.5, 0)
	glossCorner.Parent = gloss

	local caption = Label.create(face, {
		text = options.text,
		font = "display",
		maxTextSize = 28,
		stroke = 3,
		shadowPx = 2,
	})
	caption.root.Name = "Caption"
	caption.root.AnchorPoint = Vector2.new(0.5, 0.5)
	caption.root.Position = UDim2.fromScale(0.5, 0.48)
	caption.root.Size = UDim2.fromScale(0.86, 0.62)
	caption.root.ZIndex = 4

	local priceHolder = Util.frame()
	priceHolder.Name = "Price"
	priceHolder.AnchorPoint = Vector2.new(1, 0.5)
	priceHolder.Position = UDim2.fromScale(0.94, 0.48)
	priceHolder.Size = UDim2.fromScale(0.34, 0.55)
	priceHolder.Visible = false
	priceHolder.ZIndex = 5
	priceHolder.Parent = face
	local coinSlot = Util.frame()
	coinSlot.Name = "CoinSlot"
	coinSlot.AnchorPoint = Vector2.new(0, 0.5)
	coinSlot.Position = UDim2.fromScale(0, 0.5)
	coinSlot.Size = UDim2.fromScale(0.28, 0.9)
	coinSlot.Parent = priceHolder
	Coin.create(coinSlot, "Coin")
	local priceLabel = Label.create(priceHolder, {
		text = "",
		font = "display",
		maxTextSize = 26,
		stroke = 3,
		xAlign = Enum.TextXAlignment.Right,
	})
	priceLabel.root.AnchorPoint = Vector2.new(1, 0.5)
	priceLabel.root.Position = UDim2.fromScale(1, 0.5)
	priceLabel.root.Size = UDim2.fromScale(0.68, 1)

	local hit = Instance.new("TextButton")
	hit.Name = "Hit"
	hit.BackgroundTransparency = 1
	hit.Text = ""
	hit.AutoButtonColor = false
	hit.AnchorPoint = Vector2.new(0.5, 0)
	hit.Position = UDim2.fromScale(0.5, 0)
	hit.Size = UDim2.fromScale(1, 1.2)
	hit.ZIndex = 8
	hit.Selectable = if options.selectable == nil then true else options.selectable
	hit.Parent = root

	local blank = Util.frame()
	blank.Name = "SelectionBlank"
	blank.Size = UDim2.fromScale(1, 1)
	blank.Parent = root
	hit.SelectionImageObject = blank

	local enabled = true
	local lit = false
	local rampName: RampName = options.ramp
	local hovered = false
	local pressed = false
	local activeInput: InputObject? = nil
	local tweens: { Tween } = {}
	local connections: { RBXScriptConnection } = {}

	local function applyColors()
		local ramp = if enabled then Theme.ramp(rampName) else Theme.ramp("Grey")
		local top = ramp.top
		local bottom = ramp.bottom
		if enabled and lit then
			top = top:Lerp(Theme.White, 0.22)
			bottom = bottom:Lerp(Theme.White, 0.12)
			faceStroke.Color = Theme.ramp("Gold").top
		else
			faceStroke.Color = Theme.Ink
		end
		gradient.Color = ColorSequence.new(top, bottom)
		lip.BackgroundColor3 = ramp.lip
		local textAlpha = if enabled then 0 else 0.25
		caption.setTransparency(textAlpha)
		priceLabel.setTransparency(textAlpha)
	end

	local function playMotion(
		targetScale: number,
		faceY: number,
		lipY: number,
		seconds: number,
		style: Enum.EasingStyle
	)
		for _, tween in tweens do
			tween:Cancel()
		end
		table.clear(tweens)
		local info = TweenInfo.new(seconds, style, Enum.EasingDirection.Out)
		local scaleTween = TweenService:Create(pressScale, info, { Scale = targetScale })
		local faceTween = TweenService:Create(face, info, { Position = UDim2.fromScale(0, faceY) })
		local lipTween = TweenService:Create(lip, info, { Position = UDim2.fromScale(0, lipY) })
		table.insert(tweens, scaleTween)
		table.insert(tweens, faceTween)
		table.insert(tweens, lipTween)
		scaleTween:Play()
		faceTween:Play()
		lipTween:Play()
	end

	local function refreshVisual()
		if not enabled then
			playMotion(1, 0, 0.12, Theme.motionTime(0.08), Enum.EasingStyle.Quad)
			return
		end
		if pressed then
			playMotion(0.94, 0.06, 0.12, Theme.motionTime(0.06), Enum.EasingStyle.Quad)
		elseif hovered and isKeyboard() then
			playMotion(1.06, 0, 0.12, Theme.motionTime(0.12), Enum.EasingStyle.Quad)
		else
			playMotion(1, 0, 0.12, Theme.motionTime(0.1), Enum.EasingStyle.Back)
		end
	end

	local function fitHit()
		local absolute = root.AbsoluteSize
		if absolute.X < 1 or absolute.Y < 1 then
			return
		end
		local scaleX = math.max(absolute.X, UiConfig.MIN_HIT_PX) / absolute.X
		local scaleY = math.max(absolute.Y, UiConfig.MIN_HIT_PX) / absolute.Y
		hit.Size = UDim2.fromScale(scaleX, math.max(scaleY, 1.2))
	end

	local function release()
		if not pressed then
			return
		end
		pressed = false
		activeInput = nil
		refreshVisual()
		if enabled and options.onRelease then
			options.onRelease()
		end
	end

	table.insert(
		connections,
		hit.InputBegan:Connect(function(input: InputObject)
			if not Util.isPointer(input) then
				return
			end
			if not enabled then
				if options.onDisabledPress then
					options.onDisabledPress()
				end
				return
			end
			pressed = true
			activeInput = input
			refreshVisual()
			if options.onPress then
				options.onPress()
			end
		end)
	)
	table.insert(
		connections,
		hit.InputEnded:Connect(function(input: InputObject)
			if input == activeInput then
				release()
			end
		end)
	)
	table.insert(
		connections,
		UserInputService.InputEnded:Connect(function(input: InputObject)
			if input == activeInput then
				release()
			end
		end)
	)
	table.insert(
		connections,
		hit.Activated:Connect(function()
			if not enabled then
				return
			end
			if options.playClick ~= false and options.onActivated then
				Sfx.play("click")
			end
			if options.onActivated then
				options.onActivated()
			end
		end)
	)
	table.insert(
		connections,
		hit.MouseEnter:Connect(function()
			hovered = true
			if enabled and not pressed then
				refreshVisual()
			end
		end)
	)
	table.insert(
		connections,
		hit.MouseLeave:Connect(function()
			hovered = false
			if enabled and not pressed then
				refreshVisual()
			end
		end)
	)
	table.insert(
		connections,
		hit.SelectionGained:Connect(function()
			faceStroke.Color = Theme.ramp("Gold").top
			faceStroke.Thickness = Theme.px(4)
		end)
	)
	table.insert(
		connections,
		hit.SelectionLost:Connect(function()
			applyColors()
			faceStroke.Thickness = Theme.px(3)
		end)
	)
	table.insert(connections, root:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitHit))

	applyColors()
	fitHit()

	local handle: Handle
	handle = {
		root = root,
		hit = hit,
		face = face,
		setText = function(text: string)
			caption.setText(text)
		end,
		setPrice = function(price: string?)
			local show = price ~= nil and price ~= ""
			priceHolder.Visible = show
			priceLabel.setText(price or "")
			if show then
				caption.root.AnchorPoint = Vector2.new(0, 0.5)
				caption.root.Position = UDim2.fromScale(0.06, 0.48)
				caption.root.Size = UDim2.fromScale(0.48, 0.62)
			else
				caption.root.AnchorPoint = Vector2.new(0.5, 0.5)
				caption.root.Position = UDim2.fromScale(0.5, 0.48)
				caption.root.Size = UDim2.fromScale(0.86, 0.62)
			end
		end,
		setEnabled = function(value: boolean)
			enabled = value
			if not enabled then
				pressed = false
				hovered = false
			end
			applyColors()
			refreshVisual()
		end,
		setRamp = function(ramp: RampName)
			rampName = ramp
			applyColors()
		end,
		setLit = function(value: boolean)
			lit = value
			applyColors()
		end,
		setVisible = function(visible: boolean)
			root.Visible = visible
			if not visible then
				release()
			end
		end,
		isEnabled = function()
			return enabled
		end,
		destroy = function()
			for _, connection in connections do
				connection:Disconnect()
			end
			table.clear(connections)
			for _, tween in tweens do
				tween:Cancel()
			end
			root:Destroy()
		end,
	}
	return handle
end

return table.freeze(Button)
