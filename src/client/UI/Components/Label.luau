--!strict

local Theme = require(script.Parent.Parent.Theme)
local Util = require(script.Parent.Parent.Util)

local Label = {}

export type Handle = {
	root: Frame,
	setText: (text: string) -> (),
	setColor: (color: Color3) -> (),
	setTransparency: (transparency: number) -> (),
	stroke: UIStroke?,
}

export type Options = {
	text: string,
	font: "display" | "body",
	maxTextSize: number,
	minTextSize: number?,
	color: Color3?,
	xAlign: Enum.TextXAlignment?,
	yAlign: Enum.TextYAlignment?,
	stroke: number?,
	shadowPx: number?,
}

function Label.create(parent: GuiObject, options: Options): Handle
	local root = Util.frame()
	root.Name = "Label"
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = parent

	local shadow: TextLabel? = nil
	if options.shadowPx then
		local shadowLabel = Util.label()
		shadowLabel.Name = "Shadow"
		shadowLabel.Size = UDim2.fromScale(1, 1)
		shadowLabel.Text = options.text
		shadowLabel.TextColor3 = Theme.Ink
		shadowLabel.TextTransparency = 0.4
		shadowLabel.FontFace = if options.font == "body" then Theme.bodyFont() else Theme.displayFont()
		shadowLabel.TextXAlignment = options.xAlign or Enum.TextXAlignment.Center
		shadowLabel.TextYAlignment = options.yAlign or Enum.TextYAlignment.Center
		shadowLabel.ZIndex = 1
		shadowLabel.Parent = root
		local offset = options.shadowPx
		local function placeShadow()
			local px = Theme.px(offset)
			shadowLabel.Position = UDim2.fromOffset(px * 0.4, px)
		end
		Theme.onReflow(placeShadow)
		shadow = shadowLabel
	end

	local text = Util.label()
	text.Name = "Text"
	text.Size = UDim2.fromScale(1, 1)
	text.Text = options.text
	text.TextColor3 = options.color or Theme.White
	text.FontFace = if options.font == "body" then Theme.bodyFont() else Theme.displayFont()
	text.TextXAlignment = options.xAlign or Enum.TextXAlignment.Center
	text.TextYAlignment = options.yAlign or Enum.TextYAlignment.Center
	text.ZIndex = 2
	text.Parent = root

	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MinTextSize = options.minTextSize or 12
	constraint.MaxTextSize = options.maxTextSize
	constraint.Parent = text
	if shadow then
		local shadowConstraint = Instance.new("UITextSizeConstraint")
		shadowConstraint.MinTextSize = options.minTextSize or 12
		shadowConstraint.MaxTextSize = options.maxTextSize
		shadowConstraint.Parent = shadow
	end

	local stroke: UIStroke? = nil
	if options.stroke and options.stroke > 0 then
		local textStroke = Instance.new("UIStroke")
		textStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
		textStroke.Parent = text
		Theme.trackStroke(textStroke, options.stroke)
		stroke = textStroke
	end

	local handle: Handle = {
		root = root,
		stroke = stroke,
		setText = function(value: string)
			text.Text = value
			if shadow then
				shadow.Text = value
			end
		end,
		setColor = function(color: Color3)
			text.TextColor3 = color
		end,
		setTransparency = function(transparency: number)
			text.TextTransparency = transparency
			if stroke then
				stroke.Transparency = transparency
			end
			if shadow then
				shadow.TextTransparency = math.clamp(0.4 + transparency * 0.6, 0, 1)
			end
		end,
	}
	return handle
end

return table.freeze(Label)
