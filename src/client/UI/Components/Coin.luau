--!strict
-- Drawn cash disc. No imported texture.

local Theme = require(script.Parent.Parent.Theme)
local Util = require(script.Parent.Parent.Util)

local Coin = {}

function Coin.create(parent: GuiObject, name: string?): Frame
	local disc = Util.frame()
	disc.Name = name or "Coin"
	disc.BackgroundColor3 = Theme.White
	disc.BackgroundTransparency = 0
	disc.Size = UDim2.fromScale(1, 1)
	disc.Parent = parent

	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 1
	aspect.Parent = disc

	local corner = Util.corner(0.5, 0)
	corner.Parent = disc

	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(Theme.ramp("Gold").top, Theme.ramp("Gold").bottom)
	gradient.Rotation = 90
	gradient.Parent = disc

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = disc
	Theme.trackStroke(stroke, 2.5)

	local gloss = Util.frame()
	gloss.Name = "Gloss"
	gloss.BackgroundColor3 = Theme.White
	gloss.BackgroundTransparency = 0.45
	gloss.AnchorPoint = Vector2.new(0.5, 0)
	gloss.Position = UDim2.fromScale(0.5, 0.12)
	gloss.Size = UDim2.fromScale(0.62, 0.28)
	gloss.Parent = disc
	local glossCorner = Util.corner(0.5, 0)
	glossCorner.Parent = gloss

	return disc
end

return table.freeze(Coin)
