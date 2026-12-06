--!strict
-- Dragon Egg Heist palette, fonts, and viewport scaling.
-- Strokes use the style-guide formula (pixels at 1080p, scaled by viewport height).
-- UIScale grows each placed slot around its anchor; see reflow().

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local UiConfig = require(script.Parent.Config)
local Util = require(script.Parent.Util)

export type Ramp = {
	top: Color3,
	bottom: Color3,
	lip: Color3,
}

local Theme = {}

Theme.Ink = Color3.fromRGB(18, 18, 18)
Theme.Night = Color3.fromRGB(29, 27, 51)
Theme.Night2 = Color3.fromRGB(43, 40, 80)
Theme.Slate = Color3.fromRGB(70, 72, 96)
Theme.White = Color3.fromRGB(255, 255, 255)
Theme.Warning = Color3.fromRGB(255, 92, 92)
Theme.CashTop = Color3.fromRGB(180, 255, 135)
Theme.CashBottom = Color3.fromRGB(90, 215, 55)
Theme.Amber = Color3.fromRGB(255, 170, 50)
Theme.Tired = Color3.fromRGB(140, 24, 32)

local function ramp(top: Color3, bottom: Color3, lip: Color3): Ramp
	return { top = top, bottom = bottom, lip = lip }
end

local ramps: { [string]: Ramp } = {
	Ember = ramp(Color3.fromRGB(255, 176, 80), Color3.fromRGB(240, 100, 30), Color3.fromRGB(150, 60, 0)),
	Green = ramp(Color3.fromRGB(190, 255, 90), Color3.fromRGB(40, 215, 30), Color3.fromRGB(10, 140, 20)),
	Red = ramp(Color3.fromRGB(255, 120, 120), Color3.fromRGB(225, 20, 30), Color3.fromRGB(130, 0, 10)),
	Gold = ramp(Color3.fromRGB(255, 240, 130), Color3.fromRGB(240, 170, 20), Color3.fromRGB(150, 95, 0)),
	Blue = ramp(Color3.fromRGB(120, 215, 255), Color3.fromRGB(20, 125, 240), Color3.fromRGB(10, 65, 160)),
	Purple = ramp(Color3.fromRGB(215, 125, 250), Color3.fromRGB(150, 20, 230), Color3.fromRGB(95, 5, 160)),
	Grey = ramp(Color3.fromRGB(190, 190, 200), Color3.fromRGB(120, 120, 135), Color3.fromRGB(70, 70, 85)),
}

local tiers: { [string]: Color3 } = {
	Common = Color3.fromRGB(168, 181, 196),
	Uncommon = Color3.fromRGB(90, 215, 55),
	Rare = Color3.fromRGB(60, 160, 255),
	Epic = Color3.fromRGB(190, 90, 255),
}

local displayFont = Font.fromName("FredokaOne")
local bodyFont = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold)

function Theme.ramp(name: string): Ramp
	return ramps[name] or ramps.Grey
end

function Theme.tierColor(name: string): Color3
	return tiers[name] or Theme.Slate
end

function Theme.tierKnown(name: string): boolean
	return name == "Common" or name == "Uncommon" or name == "Rare" or name == "Epic"
end

function Theme.displayFont(): Font
	return displayFont
end

function Theme.bodyFont(): Font
	return bodyFont
end

function Theme.reduced(): boolean
	return GuiService.ReducedMotionEnabled
end

-- Scales and slides are instant when the player asks for reduced motion.
function Theme.motionTime(seconds: number): number
	if GuiService.ReducedMotionEnabled then
		return 0
	end
	return seconds
end

-- Counts still move, but never longer than 0.3s under reduced motion.
function Theme.countTime(seconds: number): number
	if GuiService.ReducedMotionEnabled then
		return math.min(seconds, 0.3)
	end
	return seconds
end

function Theme.viewport(): Vector2
	local camera = Workspace.CurrentCamera
	if camera then
		return camera.ViewportSize
	end
	return Vector2.new(1280, 720)
end

function Theme.px(designAt1080: number): number
	return math.max(1.5, designAt1080 * Theme.viewport().Y / UiConfig.DESIGN_HEIGHT)
end

function Theme.hudScale(): number
	local viewport = Theme.viewport()
	local topLeft, bottomRight = GuiService:GetGuiInset()
	local safe = viewport - topLeft - bottomRight
	local shortSide = math.min(safe.X, safe.Y)
	local preferred = UserInputService.PreferredInput
	if preferred == Enum.PreferredInput.Touch and shortSide > 500 then
		local t = math.clamp((shortSide - 500) / 500, 0, 1)
		return 1.4 + 0.3 * t
	end
	local gamepadOnly = preferred == Enum.PreferredInput.Gamepad
		or (UserInputService.GamepadEnabled and not UserInputService.TouchEnabled and not UserInputService.MouseEnabled)
	if gamepadOnly and preferred ~= Enum.PreferredInput.Touch then
		return 1.25
	end
	return 1
end

type Placed = {
	frame: Frame,
	scale: UIScale,
	anchor: Vector2,
	pos: Vector2,
	size: Vector2,
}

local placed: { Placed } = {}
local strokes: { [UIStroke]: number } = {}
local corners: { [UICorner]: number } = {}
local reflowers: { () -> () } = {}
local connections: { RBXScriptConnection } = {}
local started = false

local function applyStroke(stroke: UIStroke, base: number)
	-- Thickness only. Callers own Color so lit and selection strokes survive a reflow.
	stroke.Thickness = Theme.px(base)
	stroke.StrokeSizingMode = Enum.StrokeSizingMode.FixedSize
end

function Theme.trackStroke(stroke: UIStroke, base: number)
	strokes[stroke] = base
	stroke.Color = Theme.Ink
	applyStroke(stroke, base)
end

function Theme.trackCorner(corner: UICorner, designPx: number)
	corners[corner] = designPx
	corner.CornerRadius = UDim.new(0, Theme.px(designPx))
end

function Theme.onReflow(fn: () -> ())
	table.insert(reflowers, fn)
	fn()
end

-- UIScale grows a GuiObject from its top-left, so the anchor point is shifted back
-- by -(scale-1) * unscaledSize * anchor. Offset is not scaled by this object's own UIScale.
local function layoutSlot(item: Placed)
	local parent = item.frame.Parent
	if not parent or not parent:IsA("GuiObject") then
		return
	end
	local hudScale = Theme.hudScale()
	item.scale.Scale = hudScale
	local parentSize = parent.AbsoluteSize
	local unscaled = Vector2.new(parentSize.X * item.size.X, parentSize.Y * item.size.Y)
	local shift =
		Vector2.new(-item.anchor.X * unscaled.X * (hudScale - 1), -item.anchor.Y * unscaled.Y * (hudScale - 1))
	item.frame.AnchorPoint = item.anchor
	item.frame.Size = UDim2.fromScale(item.size.X, item.size.Y)
	item.frame.Position = UDim2.new(item.pos.X, shift.X, item.pos.Y, shift.Y)
end

function Theme.reflow()
	local keep = 1
	while keep <= #placed do
		local item = placed[keep]
		if item.frame.Parent == nil then
			table.remove(placed, keep)
		else
			layoutSlot(item)
			keep += 1
		end
	end
	for stroke, base in strokes do
		if stroke.Parent == nil then
			strokes[stroke] = nil
		else
			applyStroke(stroke, base)
		end
	end
	for corner, designPx in corners do
		if corner.Parent == nil then
			corners[corner] = nil
		else
			corner.CornerRadius = UDim.new(0, Theme.px(designPx))
		end
	end
	for _, fn in reflowers do
		local ok, err = pcall(function(): string
			fn()
			return ""
		end)
		if not ok then
			Util.warnOnce("reflow", `Layout refresh failed: {err}`)
		end
	end
end

function Theme.place(parent: GuiObject, name: string, anchor: Vector2, pos: Vector2, size: Vector2): Frame
	local frame = Util.frame()
	frame.Name = name
	frame.Parent = parent
	local uiScale = Instance.new("UIScale")
	uiScale.Name = "HudScale"
	uiScale.Parent = frame
	local item: Placed = {
		frame = frame,
		scale = uiScale,
		anchor = anchor,
		pos = pos,
		size = size,
	}
	table.insert(placed, item)
	layoutSlot(item)
	return frame
end

function Theme.bindRoot(root: GuiObject)
	table.insert(
		connections,
		root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			Theme.reflow()
		end)
	)
	Theme.reflow()
end

local function hookCamera(camera: Camera)
	table.insert(
		connections,
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			Theme.reflow()
		end)
	)
end

function Theme.start()
	if started then
		return
	end
	started = true
	local camera = Workspace.CurrentCamera
	if camera then
		hookCamera(camera)
	end
	table.insert(
		connections,
		Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
			local nextCamera = Workspace.CurrentCamera
			if nextCamera then
				hookCamera(nextCamera)
				Theme.reflow()
			end
		end)
	)
	table.insert(
		connections,
		UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
			Theme.reflow()
		end)
	)
	table.insert(
		connections,
		GuiService:GetPropertyChangedSignal("ReducedMotionEnabled"):Connect(function()
			Theme.reflow()
		end)
	)
	task.defer(Theme.reflow)
end

function Theme.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	table.clear(placed)
	table.clear(strokes)
	table.clear(corners)
	started = false
end

return table.freeze(Theme)
