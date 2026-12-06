--!strict
-- Sneak, Sprint, Grab, and Bonk. Roblox's Jump button is never moved or replaced.
-- Shown only while touch is the preferred input, and hidden while the shop is open.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Button = require(script.Parent.Parent.Components.Button)
local Ring = require(script.Parent.Parent.Components.Ring)
local FeedbackPopups = require(script.Parent.Parent.Popups.FeedbackPopups)
local Layout = require(script.Parent.Layout)
local Net = require(script.Parent.Parent.Net)
local Sfx = require(script.Parent.Parent.Sfx)
local State = require(script.Parent.Parent.State)
local Bus = require(script.Parent.Parent.Bus)
local Theme = require(script.Parent.Parent.Theme)
local UiConfig = require(script.Parent.Parent.Config)
local Util = require(script.Parent.Parent.Util)

local TouchControls = {}

local connections: { RBXScriptConnection } = {}
local disconnects: { () -> () } = {}
local started = false

local function carrying(): boolean
	return State.text("CarriedEggTier") ~= ""
end

local function jumpRect(bounds: Layout.Rect, tablet: boolean): (Layout.Rect, boolean)
	local playerGui = Players.LocalPlayer:FindFirstChild("PlayerGui")
	if playerGui then
		local touchGui = playerGui:FindFirstChild("TouchGui")
		local frame = if touchGui then touchGui:FindFirstChild("TouchControlFrame") else nil
		local jump = if frame then frame:FindFirstChild("JumpButton") else nil
		if jump and jump:IsA("GuiObject") and jump.AbsoluteSize.X > 1 and jump.AbsoluteSize.Y > 1 then
			return {
				x = jump.AbsolutePosition.X,
				y = jump.AbsolutePosition.Y,
				w = jump.AbsoluteSize.X,
				h = jump.AbsoluteSize.Y,
			},
				true
		end
	end
	return Layout.fallbackJump(bounds, tablet), false
end

function TouchControls.start(touchRoot: Frame)
	if started then
		return
	end
	started = true

	local sprintHeld = false
	local grabPrompt: ProximityPrompt? = nil
	local grabHolding = false
	local holdStart = 0
	local shownPrompts: { ProximityPrompt } = {}
	local bonkCoolingUntil = 0
	local bonkShownSecond = -1

	local sneak = Button.create({
		name = "Sneak",
		text = "Sneak",
		ramp = "Blue",
		parent = touchRoot,
		size = UDim2.fromOffset(64, 64),
		selectable = false,
		onActivated = function()
			if State.text("MoveMode") == "Sneak" then
				Net.requestMoveMode("Walk")
			else
				Net.requestMoveMode("Sneak")
			end
		end,
	})

	local sprint = Button.create({
		name = "Sprint",
		text = "Sprint",
		ramp = "Green",
		parent = touchRoot,
		size = UDim2.fromOffset(64, 64),
		selectable = false,
		playClick = false,
		onPress = function()
			sprintHeld = true
			Sfx.play("click")
			Net.requestMoveMode("Sprint")
		end,
		onRelease = function()
			if not sprintHeld then
				return
			end
			sprintHeld = false
			Net.requestMoveMode("Walk")
		end,
		onDisabledPress = function()
			if carrying() then
				FeedbackPopups.showToast("Can't sprint while carrying")
			else
				FeedbackPopups.showToast("Out of stamina")
			end
			Sfx.play("error")
		end,
	})

	local grab = Button.create({
		name = "Grab",
		text = "Grab",
		ramp = "Gold",
		parent = touchRoot,
		size = UDim2.fromOffset(64, 64),
		selectable = false,
		playClick = false,
	})
	local grabRing = Ring.create(grab.root)
	grabRing.setColor(Theme.ramp("Gold").top)

	local bonkRoot: Frame? = nil
	local bonk = Button.create({
		name = "Bonk",
		text = "Bonk",
		ramp = "Red",
		parent = touchRoot,
		size = UDim2.fromOffset(64, 64),
		selectable = false,
		onActivated = function()
			if os.clock() < bonkCoolingUntil then
				Sfx.play("error")
				local root = bonkRoot
				if root and not Theme.reduced() then
					root.Rotation = -6
					local shake = TweenService:Create(
						root,
						TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
						{ Rotation = 0 }
					)
					shake:Play()
				end
				return
			end
			if not Net.requestBonk() then
				return
			end
			bonkCoolingUntil = os.clock() + UiConfig.BONK_COOLDOWN_SECONDS
			bonkShownSecond = -1
		end,
		onDisabledPress = function()
			FeedbackPopups.showToast("Can't bonk while carrying")
			Sfx.play("error")
		end,
	})
	bonkRoot = bonk.root
	local bonkRing = Ring.create(bonk.root)
	bonkRing.setColor(Theme.ramp("Red").top)

	local function releaseGrab()
		if grabHolding and grabPrompt then
			grabPrompt:InputHoldEnd()
		end
		grabHolding = false
		grabRing.setProgress(0)
	end

	local function releaseSprint()
		if not sprintHeld then
			return
		end
		sprintHeld = false
		Net.requestMoveMode("Walk")
	end

	local function applyPromptStyle(custom: boolean)
		local prompt = grabPrompt
		if not prompt then
			return
		end
		if custom and Util.useTouch() then
			prompt.Style = Enum.ProximityPromptStyle.Custom
		elseif prompt.Style == Enum.ProximityPromptStyle.Custom then
			prompt.Style = Enum.ProximityPromptStyle.Default
		end
	end

	local handles: { [string]: Button.Handle } = {
		Sneak = sneak,
		Sprint = sprint,
		Grab = grab,
		Bonk = bonk,
	}

	local function layout()
		local width = touchRoot.AbsoluteSize.X
		local height = touchRoot.AbsoluteSize.Y
		if width < 2 or height < 2 then
			return
		end
		local bounds: Layout.Rect = {
			x = touchRoot.AbsolutePosition.X,
			y = touchRoot.AbsolutePosition.Y,
			w = width,
			h = height,
		}
		local tablet = math.min(width, height) > 500
		local jump, real = jumpRect(bounds, tablet)
		local placed = Layout.place(jump, bounds, tablet)
		for name, handle in handles do
			local rect = placed[name]
			handle.root.Position = UDim2.fromOffset(rect.x - bounds.x, rect.y - bounds.y)
			handle.root.Size = UDim2.fromOffset(rect.w, rect.h)
		end
		if real and RunService:IsStudio() then
			for name, rect in placed do
				if Layout.intersects(rect, jump, 0) then
					Util.warnOnce("overlap-" .. name, `Touch button {name} still overlaps the jump button after layout`)
				end
			end
		end
	end

	local function refreshModes()
		local mode = State.text("MoveMode")
		sneak.setLit(mode == "Sneak")
		local isCarrying = carrying()
		local stamina = State.optionalNumber("Stamina")
		local sprinting = mode == "Sprint"
		local sprintOk = not isCarrying and (stamina == nil or stamina >= UiConfig.SPRINT_MIN_STAMINA or sprinting)
		sprint.setEnabled(sprintOk)
		sprint.setLit(sprinting and sprintOk)
		if not sprintOk then
			releaseSprint()
		end
		bonk.setEnabled(not isCarrying)
		local touch = Util.useTouch()
		local showGrab = touch and grabPrompt ~= nil and not isCarrying and not Bus.isShopOpen()
		grab.setVisible(showGrab)
		applyPromptStyle(showGrab)
		if not showGrab then
			releaseGrab()
		end
	end

	local function refreshVisibility()
		local show = Util.useTouch() and not Bus.isShopOpen()
		touchRoot.Visible = show
		if not show then
			releaseSprint()
			releaseGrab()
			applyPromptStyle(false)
		end
		refreshModes()
		layout()
	end

	table.insert(
		connections,
		grab.hit.InputBegan:Connect(function(input: InputObject)
			if not Util.isPointer(input) or not grabPrompt or not grab.root.Visible then
				return
			end
			grabHolding = true
			holdStart = os.clock()
			grabPrompt:InputHoldBegin()
		end)
	)
	table.insert(
		connections,
		grab.hit.InputEnded:Connect(function(input: InputObject)
			if Util.isPointer(input) then
				releaseGrab()
			end
		end)
	)

	table.insert(disconnects, State.onChanged("MoveMode", refreshModes))
	table.insert(disconnects, State.onChanged("Stamina", refreshModes))
	table.insert(disconnects, State.onChanged("CarriedEggTier", refreshModes))
	table.insert(disconnects, Bus.onShopOpenChanged(refreshVisibility))
	table.insert(connections, UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refreshVisibility))
	table.insert(connections, UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(refreshVisibility))
	table.insert(connections, UserInputService:GetPropertyChangedSignal("KeyboardEnabled"):Connect(refreshVisibility))
	table.insert(connections, touchRoot:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
	table.insert(connections, touchRoot:GetPropertyChangedSignal("AbsolutePosition"):Connect(layout))

	task.spawn(function()
		local player = Players.LocalPlayer
		local playerGui = player:FindFirstChild("PlayerGui") or player:WaitForChild("PlayerGui", 10)
		if not playerGui then
			Util.warnOnce("player-gui", "PlayerGui missing; touch buttons use the fallback corner")
			return
		end
		local touchGui = playerGui:WaitForChild("TouchGui", 8)
		if not touchGui then
			Util.warnOnce("touch-gui", "TouchGui was not created; touch buttons use the fallback corner")
			layout()
			return
		end
		local frame = touchGui:WaitForChild("TouchControlFrame", 8)
		if not frame then
			Util.warnOnce("touch-frame", "TouchControlFrame missing; touch buttons use the fallback corner")
			layout()
			return
		end
		local jump = frame:WaitForChild("JumpButton", 8)
		if jump and jump:IsA("GuiObject") then
			table.insert(connections, jump:GetPropertyChangedSignal("AbsolutePosition"):Connect(layout))
			table.insert(connections, jump:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
			layout()
		else
			Util.warnOnce("jump-button", "JumpButton missing; touch buttons use the fallback corner")
			layout()
		end
	end)

	table.insert(
		connections,
		ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
			if not Net.isGrabPrompt(prompt) then
				return
			end
			if not table.find(shownPrompts, prompt) then
				table.insert(shownPrompts, prompt)
			end
			grabPrompt = prompt
			refreshModes()
		end)
	)
	table.insert(
		connections,
		ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
			local index = table.find(shownPrompts, prompt)
			if index then
				table.remove(shownPrompts, index)
			end
			if prompt.Style == Enum.ProximityPromptStyle.Custom and Net.isGrabPrompt(prompt) then
				prompt.Style = Enum.ProximityPromptStyle.Default
			end
			if grabPrompt == prompt then
				releaseGrab()
				grabPrompt = shownPrompts[#shownPrompts]
			end
			refreshModes()
		end)
	)
	table.insert(
		connections,
		ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt: ProximityPrompt)
			if prompt == grabPrompt then
				grabHolding = true
				holdStart = os.clock()
			end
		end)
	)
	table.insert(
		connections,
		ProximityPromptService.PromptButtonHoldEnded:Connect(function(prompt: ProximityPrompt)
			if prompt == grabPrompt then
				grabHolding = false
				grabRing.setProgress(0)
			end
		end)
	)
	table.insert(
		connections,
		ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
			if prompt == grabPrompt then
				grabHolding = false
				grabRing.setProgress(0)
			end
		end)
	)
	table.insert(
		connections,
		RunService.Heartbeat:Connect(function()
			local prompt = grabPrompt
			if grabHolding and prompt then
				local duration = prompt.HoldDuration
				if duration <= 0 then
					grabRing.setProgress(1)
				else
					grabRing.setProgress(math.clamp((os.clock() - holdStart) / duration, 0, 1))
				end
			end
			if os.clock() < bonkCoolingUntil then
				local left = bonkCoolingUntil - os.clock()
				bonkRing.setProgress(left / UiConfig.BONK_COOLDOWN_SECONDS)
				local second = math.max(1, math.ceil(left - 1e-4))
				if second ~= bonkShownSecond then
					bonkShownSecond = second
					bonk.setText(tostring(second))
				end
			elseif bonkShownSecond ~= -1 then
				bonkShownSecond = -1
				bonkRing.setProgress(0)
				bonk.setText("Bonk")
			end
		end)
	)

	refreshVisibility()
end

function TouchControls.destroy()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	for _, disconnect in disconnects do
		disconnect()
	end
	table.clear(disconnects)
	started = false
end

return table.freeze(TouchControls)
