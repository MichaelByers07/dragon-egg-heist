--!strict

local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Parent.Theme)
local Util = require(script.Parent.Parent.Util)

local Meter = {}

export type Handle = {
	root: Frame,
	fill: Frame,
	setFraction: (fraction: number, tweenSeconds: number?) -> (),
	setFillColor: (color: Color3) -> (),
	destroy: () -> (),
}

function Meter.create(parent: GuiObject, name: string): Handle
	local root = Util.frame()
	root.Name = name
	root.BackgroundColor3 = Theme.Night
	root.BackgroundTransparency = 0.05
	root.Size = UDim2.fromScale(1, 1)
	root.ClipsDescendants = true
	root.Parent = parent

	local corner = Util.corner(0.5, 0)
	corner.Parent = root
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = root
	Theme.trackStroke(stroke, 3)

	local fill = Util.frame()
	fill.Name = "Fill"
	fill.BackgroundColor3 = Theme.ramp("Green").bottom
	fill.BackgroundTransparency = 0
	fill.AnchorPoint = Vector2.new(0, 0.5)
	fill.Position = UDim2.fromScale(0, 0.5)
	fill.Size = UDim2.fromScale(0, 1)
	fill.Parent = root
	local fillCorner = Util.corner(0.5, 0)
	fillCorner.Parent = fill

	local active: Tween? = nil
	local function setFraction(fraction: number, tweenSeconds: number?)
		local alpha = math.clamp(fraction, 0, 1)
		if active then
			active:Cancel()
			active = nil
		end
		local seconds = Theme.motionTime(tweenSeconds or 0.1)
		if seconds <= 0 then
			fill.Size = UDim2.fromScale(alpha, 1)
			return
		end
		local tween = TweenService:Create(fill, TweenInfo.new(seconds, Enum.EasingStyle.Linear), {
			Size = UDim2.fromScale(alpha, 1),
		})
		active = tween
		tween:Play()
	end

	return {
		root = root,
		fill = fill,
		setFraction = setFraction,
		setFillColor = function(color: Color3)
			fill.BackgroundColor3 = color
		end,
		destroy = function()
			if active then
				active:Cancel()
			end
			root:Destroy()
		end,
	}
end

return table.freeze(Meter)
