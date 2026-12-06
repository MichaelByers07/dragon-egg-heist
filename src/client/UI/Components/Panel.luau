--!strict
-- Night panel with an ember header and a red close button. Open and close tweens
-- are driven by the caller so the dim layer can move with it.

local Label = require(script.Parent.Label)
local Theme = require(script.Parent.Parent.Theme)
local Util = require(script.Parent.Parent.Util)

local Panel = {}

export type Handle = {
	root: Frame,
	body: Frame,
	close: TextButton,
	scale: UIScale,
	setTitle: (text: string) -> (),
	destroy: () -> (),
}

function Panel.create(parent: GuiObject, title: string): Handle
	local root = Util.frame()
	root.Name = "Panel"
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.Size = UDim2.fromScale(0.48, 0.62)
	root.BackgroundColor3 = Theme.Night
	root.BackgroundTransparency = 0.05
	root.ClipsDescendants = true
	root.Visible = false
	root.Parent = parent

	local scale = Instance.new("UIScale")
	scale.Scale = 1
	scale.Parent = root

	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 1.15
	aspect.AspectType = Enum.AspectType.FitWithinMaxSize
	aspect.Parent = root

	local corner = Instance.new("UICorner")
	Theme.trackCorner(corner, 18)
	corner.Parent = root
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = root
	Theme.trackStroke(stroke, 5.5)

	local header = Util.frame()
	header.Name = "Header"
	header.BackgroundColor3 = Theme.White
	header.BackgroundTransparency = 0
	header.Size = UDim2.fromScale(1, 0.16)
	header.ZIndex = 2
	header.Parent = root
	local headerGradient = Instance.new("UIGradient")
	headerGradient.Color = ColorSequence.new(Theme.ramp("Ember").top, Theme.ramp("Ember").bottom)
	headerGradient.Rotation = 90
	headerGradient.Parent = header

	local titleLabel = Label.create(header, {
		text = title,
		font = "display",
		maxTextSize = 28,
		stroke = 3.5,
		xAlign = Enum.TextXAlignment.Left,
	})
	titleLabel.root.Position = UDim2.fromScale(0.06, 0.12)
	titleLabel.root.Size = UDim2.fromScale(0.7, 0.76)

	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.fromScale(0.98, 0.08)
	close.Size = UDim2.fromScale(0.12, 0.84)
	close.BackgroundColor3 = Theme.ramp("Red").bottom
	close.AutoButtonColor = false
	close.Text = ""
	close.ZIndex = 5
	close.Parent = root
	Util.corner(0.22, 0).Parent = close
	local closeStroke = Instance.new("UIStroke")
	closeStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	closeStroke.Parent = close
	Theme.trackStroke(closeStroke, 3)
	local closeAspect = Instance.new("UIAspectRatioConstraint")
	closeAspect.AspectRatio = 1
	closeAspect.Parent = close

	local function bar(rotation: number): Frame
		local mark = Util.frame()
		mark.AnchorPoint = Vector2.new(0.5, 0.5)
		mark.Position = UDim2.fromScale(0.5, 0.5)
		mark.Size = UDim2.fromScale(0.55, 0.14)
		mark.Rotation = rotation
		mark.BackgroundColor3 = Theme.White
		mark.BackgroundTransparency = 0
		mark.ZIndex = 6
		mark.Active = false
		mark.Parent = close
		Util.corner(0.5, 0).Parent = mark
		return mark
	end
	bar(45)
	bar(-45)

	local blank = Util.frame()
	blank.Size = UDim2.fromScale(1, 1)
	blank.Parent = close
	close.SelectionImageObject = blank

	local body = Util.frame()
	body.Name = "Body"
	body.Position = UDim2.fromScale(0, 0.16)
	body.Size = UDim2.fromScale(1, 0.84)
	body.Parent = root

	local function fitClose()
		local absolute = root.AbsoluteSize
		if absolute.X < 1 or absolute.Y < 1 then
			return
		end
		local px = math.max(44, absolute.Y * 0.12)
		close.Size = UDim2.fromOffset(px, px)
	end
	root:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitClose)
	fitClose()

	return {
		root = root,
		body = body,
		close = close,
		scale = scale,
		setTitle = function(text: string)
			titleLabel.setText(text)
		end,
		destroy = function()
			root:Destroy()
		end,
	}
end

return table.freeze(Panel)
