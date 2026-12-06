--!strict
-- Rounded ramp chip used by popups. Not a button.

local Theme = require(script.Parent.Parent.Theme)
local Util = require(script.Parent.Parent.Util)

local Pill = {}

export type Handle = {
	root: Frame,
	body: Frame,
	scale: UIScale,
	setRamp: (rampName: string) -> (),
}

function Pill.create(parent: GuiObject, name: string, rampName: string): Handle
	local root = Util.frame()
	root.Name = name
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = parent

	local scale = Instance.new("UIScale")
	scale.Parent = root

	local lip = Util.frame()
	lip.Name = "Lip"
	lip.BackgroundTransparency = 0
	lip.Size = UDim2.fromScale(1, 1)
	lip.Position = UDim2.fromScale(0, 0.1)
	lip.Parent = root
	Util.corner(0.28, 0).Parent = lip

	local body = Util.frame()
	body.Name = "Body"
	body.BackgroundColor3 = Theme.White
	body.BackgroundTransparency = 0
	body.Size = UDim2.fromScale(1, 1)
	body.Parent = root
	Util.corner(0.28, 0).Parent = body
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Parent = body
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = body
	Theme.trackStroke(stroke, 5)

	local function apply(nextRamp: string)
		local ramp = Theme.ramp(nextRamp)
		gradient.Color = ColorSequence.new(ramp.top, ramp.bottom)
		lip.BackgroundColor3 = ramp.lip
	end
	apply(rampName)

	return {
		root = root,
		body = body,
		scale = scale,
		setRamp = apply,
	}
end

return table.freeze(Pill)
