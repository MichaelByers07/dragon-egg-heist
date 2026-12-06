--!strict
-- Small world-space labels (egg tiers, cradle state, the dev dog readout).
-- These are not the HUD. Podz owns the HUD; this is just readable greybox text.

local Billboard = {}

export type Options = {
	size: UDim2?,
	offset: Vector3?,
	maxDistance: number?,
	textColor: Color3?,
	alwaysOnTop: boolean?,
}

local function ensureLabel(gui: BillboardGui): TextLabel
	local found = gui:FindFirstChild("Label")
	if found and found:IsA("TextLabel") then
		return found
	end
	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.BackgroundTransparency = 0.35
	label.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
	label.TextStrokeTransparency = 0.55
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Size = UDim2.fromScale(1, 1)
	label.BorderSizePixel = 0
	label.Parent = gui
	return label
end

function Billboard.label(parent: Instance, name: string, text: string, options: Options?): TextLabel
	local opts: Options = options or {}
	local existing = parent:FindFirstChild(name)
	local gui: BillboardGui
	if existing and existing:IsA("BillboardGui") then
		gui = existing
	else
		if existing then
			existing:Destroy()
		end
		gui = Instance.new("BillboardGui")
		gui.Name = name
		gui.Parent = parent
	end

	gui.Size = opts.size or UDim2.fromOffset(160, 42)
	gui.StudsOffset = opts.offset or Vector3.new(0, 4, 0)
	gui.AlwaysOnTop = if opts.alwaysOnTop == nil then true else opts.alwaysOnTop
	gui.MaxDistance = opts.maxDistance or 140
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false

	local label = ensureLabel(gui)
	label.TextColor3 = opts.textColor or Color3.new(1, 1, 1)
	label.Text = text
	return label
end

return table.freeze(Billboard)
