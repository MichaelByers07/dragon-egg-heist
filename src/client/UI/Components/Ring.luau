--!strict
-- 12-segment clock ring drawn from frames. Used for bonk cooldown and grab hold.

local Theme = require(script.Parent.Parent.Theme)
local Util = require(script.Parent.Parent.Util)

local SEGMENTS = 12

local Ring = {}

export type Handle = {
	root: Frame,
	setProgress: (alpha: number) -> (),
	setColor: (color: Color3) -> (),
	destroy: () -> (),
}

function Ring.create(parent: GuiObject): Handle
	local root = Util.frame()
	root.Name = "Ring"
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.Size = UDim2.fromScale(1.22, 1.22)
	root.Active = false
	root.ZIndex = 7
	root.Parent = parent

	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 1
	aspect.Parent = root

	local dots: { Frame } = table.create(SEGMENTS)
	local color = Theme.ramp("Gold").top

	for index = 1, SEGMENTS do
		local angle = -math.pi / 2 + ((index - 1) / SEGMENTS) * math.pi * 2
		local dot = Util.frame()
		dot.Name = "Seg" .. tostring(index)
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.BackgroundTransparency = 0.8
		dot.BackgroundColor3 = Theme.Ink
		dot.Position = UDim2.fromScale(0.5 + math.cos(angle) * 0.42, 0.5 + math.sin(angle) * 0.42)
		dot.Size = UDim2.fromScale(0.14, 0.14)
		dot.Parent = root
		Util.corner(0.5, 0).Parent = dot
		local dotAspect = Instance.new("UIAspectRatioConstraint")
		dotAspect.AspectRatio = 1
		dotAspect.Parent = dot
		dots[index] = dot
	end

	local function setProgress(alpha: number)
		local lit = math.floor(math.clamp(alpha, 0, 1) * SEGMENTS + 1e-4)
		for index, dot in dots do
			if index <= lit then
				dot.BackgroundColor3 = color
				dot.BackgroundTransparency = 0.05
			else
				dot.BackgroundColor3 = Theme.Ink
				dot.BackgroundTransparency = 0.72
			end
		end
	end

	setProgress(0)

	return {
		root = root,
		setProgress = setProgress,
		setColor = function(nextColor: Color3)
			color = nextColor
		end,
		destroy = function()
			root:Destroy()
		end,
	}
end

return table.freeze(Ring)
