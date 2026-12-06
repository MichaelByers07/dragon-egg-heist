--!strict
-- One stroked label per PenCradle. A single 0.2s loop updates every timer.
-- Digits change once a second. The last five seconds pulse color only.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Label = require(script.Parent.Parent.Components.Label)
local Net = require(script.Parent.Parent.Net)
local Theme = require(script.Parent.Parent.Theme)
local UiConfig = require(script.Parent.Parent.Config)
local Format = require(script.Parent.Parent.Format)
local Util = require(script.Parent.Parent.Util)

local TAG = "PenCradle"

type Entry = {
	source: Instance,
	part: BasePart,
	gui: BillboardGui,
	root: Frame,
	scale: UIScale,
	tier: Label.Handle,
	timer: Label.Handle,
	lock: Frame,
	connections: { RBXScriptConnection },
	lastSecond: number,
	pulse: Tween?,
	pulsing: boolean,
	popped: boolean,
	earning: boolean,
}

local CradleBillboards = {}

local entries: { [Instance]: Entry } = {}
local connections: { RBXScriptConnection } = {}
local disconnects: { () -> () } = {}
local started = false

local function adorneeFor(inst: Instance): BasePart?
	if inst:IsA("BasePart") then
		return inst
	end
	if inst:IsA("Model") then
		if inst.PrimaryPart then
			return inst.PrimaryPart
		end
		local part = inst:FindFirstChildWhichIsA("BasePart", true)
		if part and part:IsA("BasePart") then
			return part
		end
	end
	return nil
end

local function playerDistance(part: BasePart): number?
	local character = Players.LocalPlayer.Character
	if not character then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return (root.Position - part.Position).Magnitude
	end
	return nil
end

local function stopPulse(entry: Entry)
	if entry.pulse then
		entry.pulse:Cancel()
		entry.pulse = nil
	end
	entry.pulsing = false
end

local function pop(entry: Entry)
	if entry.popped then
		return
	end
	entry.popped = true
	entry.earning = true
	if Theme.reduced() then
		entry.scale.Scale = 1
		return
	end
	entry.scale.Scale = 0.8
	local tween = TweenService:Create(
		entry.scale,
		TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = 1 }
	)
	tween:Play()
end

local function render(entry: Entry)
	local source = entry.source
	local occupied = source:GetAttribute("Occupied") == true
	local locked = source:GetAttribute("Locked") == true
	local tierValue = source:GetAttribute("Tier")
	local tierName = if type(tierValue) == "string" then tierValue else ""
	local ends = source:GetAttribute("HatchEndsAt")
	local hasEnds = typeof(ends) == "number"
	local hasOccupied = typeof(source:GetAttribute("Occupied")) == "boolean"
	local hasLocked = typeof(source:GetAttribute("Locked")) == "boolean"

	if not hasOccupied and not hasLocked and tierName == "" and not hasEnds then
		entry.gui.Enabled = false
		return
	end

	local color = Theme.tierColor(tierName)
	local known = Theme.tierKnown(tierName)
	entry.gui.Enabled = true
	entry.root.Visible = true

	entry.lock.Visible = locked
	if locked then
		stopPulse(entry)
		entry.tier.setTransparency(0)
		entry.tier.setText("Locked")
		entry.tier.setColor(Theme.Slate)
		entry.timer.setText("")
		entry.tier.root.Position = UDim2.fromScale(0.18, 0)
		entry.tier.root.Size = UDim2.fromScale(0.8, 0.7)
		return
	end
	entry.tier.root.Position = UDim2.fromScale(0, 0)
	entry.tier.root.Size = UDim2.fromScale(1, 0.48)

	if not occupied then
		stopPulse(entry)
		local distance = playerDistance(entry.part)
		if distance == nil or distance > UiConfig.EMPTY_CRADLE_HIDE_STUDS then
			entry.gui.Enabled = false
			return
		end
		entry.tier.setText("Empty")
		entry.tier.setColor(Theme.Slate)
		entry.tier.setTransparency(0.35)
		entry.timer.setText("")
		return
	end

	entry.tier.setTransparency(0)
	local remaining = if hasEnds then (ends :: number) - Workspace:GetServerTimeNow() else nil
	if remaining == nil then
		stopPulse(entry)
		entry.tier.setText(if tierName == "" then "" else if known then tierName else tierName)
		entry.tier.setColor(if known then color else Theme.Slate)
		entry.timer.setText("")
		return
	end

	if remaining <= 0 then
		stopPulse(entry)
		if not entry.popped then
			pop(entry)
		end
		entry.tier.setText(if known then tierName else if tierName ~= "" then tierName else "Egg")
		entry.tier.setColor(if known then color else Theme.Slate)
		entry.timer.setText(if entry.earning then "Earning" else "Hatched!")
		entry.timer.setColor(if known then color else Theme.White)
		return
	end

	entry.tier.setText(if tierName == "" then "Egg" elseif known then tierName else tierName)
	entry.tier.setColor(if known then color else Theme.Slate)
	local second = math.floor(remaining + 1e-4)
	if second ~= entry.lastSecond then
		entry.lastSecond = second
		entry.timer.setText(Format.timer(second))
	end
	if remaining <= 5 and not Theme.reduced() then
		if not entry.pulsing then
			local text = entry.timer.root:FindFirstChild("Text")
			if text and text:IsA("TextLabel") then
				entry.pulsing = true
				text.TextColor3 = color
				local colorTween = TweenService:Create(
					text,
					TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
					{ TextColor3 = Theme.White }
				)
				entry.pulse = colorTween
				colorTween:Play()
			end
		end
	else
		stopPulse(entry)
		entry.timer.setColor(if known then color else Theme.White)
	end
end

local function mount(inst: Instance)
	if entries[inst] then
		return
	end
	local part = adorneeFor(inst)
	if not part then
		Util.warnOnce("cradle-part", "A PenCradle was tagged without a BasePart; its timer is hidden")
		return
	end
	local playerGui = Players.LocalPlayer:FindFirstChild("PlayerGui")
	if not playerGui then
		return
	end
	local gui = Instance.new("BillboardGui")
	gui.Name = "CradleTimer"
	gui.Adornee = part
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	gui.MaxDistance = UiConfig.BILLBOARD_MAX_DISTANCE
	gui.Size = UDim2.fromScale(7, 2.2)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 3, 0)
	gui.ResetOnSpawn = false
	gui.Parent = playerGui

	local root = Util.frame()
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = root

	local lock = Util.frame()
	lock.Name = "Lock"
	lock.Visible = false
	lock.AnchorPoint = Vector2.new(0, 0.5)
	lock.Position = UDim2.fromScale(0.02, 0.34)
	lock.Size = UDim2.fromScale(0.16, 0.42)
	lock.BackgroundTransparency = 1
	lock.Parent = root
	local lockBody = Util.frame()
	lockBody.AnchorPoint = Vector2.new(0.5, 1)
	lockBody.Position = UDim2.fromScale(0.5, 1)
	lockBody.Size = UDim2.fromScale(0.7, 0.48)
	lockBody.BackgroundColor3 = Theme.Slate
	lockBody.BackgroundTransparency = 0
	lockBody.Parent = lock
	Util.corner(0.2, 0).Parent = lockBody
	local shackle = Util.frame()
	shackle.AnchorPoint = Vector2.new(0.5, 1)
	shackle.Position = UDim2.fromScale(0.5, 0.58)
	shackle.Size = UDim2.fromScale(0.55, 0.48)
	shackle.BackgroundTransparency = 1
	shackle.Parent = lock
	Util.corner(0.5, 0).Parent = shackle
	local shackleStroke = Instance.new("UIStroke")
	shackleStroke.Color = Theme.Slate
	shackleStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	shackleStroke.Parent = shackle
	Theme.trackStroke(shackleStroke, 2)

	local tier = Label.create(root, {
		text = "",
		font = "display",
		maxTextSize = 28,
		stroke = 3,
	})
	tier.root.Size = UDim2.fromScale(1, 0.48)
	local timer = Label.create(root, {
		text = "",
		font = "display",
		maxTextSize = 26,
		stroke = 3,
	})
	timer.root.Position = UDim2.fromScale(0, 0.5)
	timer.root.Size = UDim2.fromScale(1, 0.48)

	local entry: Entry = {
		source = inst,
		part = part,
		gui = gui,
		root = root,
		scale = scale,
		tier = tier,
		timer = timer,
		lock = lock,
		connections = {},
		lastSecond = -1,
		pulse = nil,
		pulsing = false,
		popped = false,
		earning = false,
	}
	for _, attribute in { "Tier", "Occupied", "HatchEndsAt", "Locked" } do
		table.insert(
			entry.connections,
			inst:GetAttributeChangedSignal(attribute):Connect(function()
				entry.lastSecond = -1
				render(entry)
			end)
		)
	end
	entries[inst] = entry
	render(entry)
end

local function unmount(inst: Instance)
	local entry = entries[inst]
	if not entry then
		return
	end
	for _, connection in entry.connections do
		connection:Disconnect()
	end
	stopPulse(entry)
	entry.gui:Destroy()
	entries[inst] = nil
end

local function matches(entry: Entry, payload: unknown): boolean
	local inst = Net.cradleFromPayload(payload)
	if inst and (inst == entry.source or inst == entry.part) then
		return true
	end
	local name = Net.cradleNameFromPayload(payload)
	if not name then
		return false
	end
	if entry.source.Name == name or entry.part.Name == name then
		return true
	end
	local id = entry.source:GetAttribute("Id")
	return type(id) == "string" and id == name
end

local function onHatched(payload: unknown)
	local anyMatch = false
	for _, entry in entries do
		if matches(entry, payload) then
			pop(entry)
			entry.earning = true
			entry.lastSecond = -1
			render(entry)
			anyMatch = true
		end
	end
	if anyMatch then
		return
	end
	for _, entry in entries do
		local ends = entry.source:GetAttribute("HatchEndsAt")
		local occupied = entry.source:GetAttribute("Occupied") == true
		if occupied and typeof(ends) == "number" and (ends :: number) <= Workspace:GetServerTimeNow() then
			pop(entry)
			render(entry)
		end
	end
end

function CradleBillboards.start()
	if started then
		return
	end
	started = true
	for _, inst in CollectionService:GetTagged(TAG) do
		mount(inst)
	end
	table.insert(connections, CollectionService:GetInstanceAddedSignal(TAG):Connect(mount))
	table.insert(connections, CollectionService:GetInstanceRemovedSignal(TAG):Connect(unmount))
	table.insert(disconnects, Net.onDragonHatched(onHatched))

	local acc = 0
	table.insert(
		connections,
		RunService.Heartbeat:Connect(function(dt: number)
			acc += dt
			if acc < 0.2 then
				return
			end
			acc = 0
			local list = {}
			for _, entry in entries do
				table.insert(list, entry)
			end
			if #list > UiConfig.MAX_CRADLE_LABELS then
				table.sort(list, function(a: Entry, b: Entry)
					local da = playerDistance(a.part) or 1e9
					local db = playerDistance(b.part) or 1e9
					return da < db
				end)
			end
			for index, entry in list do
				if index > UiConfig.MAX_CRADLE_LABELS then
					entry.gui.Enabled = false
				else
					render(entry)
				end
			end
		end)
	)
end

function CradleBillboards.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	for _, disconnect in disconnects do
		disconnect()
	end
	table.clear(disconnects)
	local tagged = {}
	for inst in entries do
		table.insert(tagged, inst)
	end
	for _, inst in tagged do
		unmount(inst)
	end
	started = false
end

return table.freeze(CradleBillboards)
