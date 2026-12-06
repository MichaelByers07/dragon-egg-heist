--!strict
-- Hoard readout under the cash counter. Collect is a convenience; the pad still collects.

local Button = require(script.Parent.Parent.Components.Button)
local Label = require(script.Parent.Parent.Components.Label)
local Meter = require(script.Parent.Parent.Components.Meter)
local Format = require(script.Parent.Parent.Format)
local Net = require(script.Parent.Parent.Net)
local State = require(script.Parent.Parent.State)
local Theme = require(script.Parent.Parent.Theme)
local UiConfig = require(script.Parent.Parent.Config)

local HoardChip = {}

local disconnects: { () -> () } = {}
local started = false
local waiting = false
local waitToken = 0
local cashAtPress = 0
local hoardAtPress = 0

function HoardChip.start(hudRoot: Frame)
	if started then
		return
	end
	started = true

	local refresh: () -> ()
	local collect: Button.Handle
	local slot =
		Theme.place(hudRoot, "HoardSlot", Vector2.new(0, 0), Vector2.new(0.02, 0.125), Vector2.new(0.32, 0.075))
	local title = Label.create(slot, {
		text = "Hoard",
		font = "body",
		maxTextSize = 16,
		stroke = 2,
		xAlign = Enum.TextXAlignment.Left,
	})
	title.root.Size = UDim2.fromScale(0.62, 0.55)
	local meter = Meter.create(slot, "HoardMeter")
	meter.root.Position = UDim2.fromScale(0, 0.62)
	meter.root.Size = UDim2.fromScale(0.62, 0.28)
	collect = Button.create({
		name = "Collect",
		text = "Collect",
		ramp = "Green",
		parent = slot,
		anchor = Vector2.new(1, 0.5),
		position = UDim2.fromScale(1, 0.5),
		size = UDim2.fromScale(0.34, 0.9),
		onActivated = function()
			if waiting then
				return
			end
			cashAtPress = State.number("Cash")
			hoardAtPress = State.optionalNumber("HoardAmount") or 0
			waiting = true
			waitToken += 1
			local token = waitToken
			collect.setText("...")
			collect.setEnabled(false)
			if not Net.requestCollectHoard() then
				waiting = false
				collect.setText("Collect")
				collect.setEnabled(true)
				return
			end
			task.delay(UiConfig.HOARD_TIMEOUT_SECONDS, function()
				if token ~= waitToken or not waiting then
					return
				end
				waiting = false
				refresh()
			end)
		end,
	})

	refresh = function()
		local amount = State.optionalNumber("HoardAmount")
		local cap = State.optionalNumber("HoardCap")
		if amount == nil or cap == nil then
			slot.Visible = false
			return
		end
		slot.Visible = true
		local full = cap > 0 and amount >= cap
		title.setText(if full then "Hoard full" else `Hoard {Format.whole(amount)} / {Format.whole(cap)}`)
		local fraction = if cap > 0 then math.clamp(amount / cap, 0, 1) else 0
		meter.setFraction(fraction, 0.1)
		meter.setFillColor(if full then Theme.Amber else Theme.ramp("Green").bottom)
		local showCollect = amount > 0 and not waiting
		collect.setVisible(amount > 0)
		if not waiting then
			collect.setText("Collect")
			collect.setEnabled(true)
		end
		if waiting then
			local nowCash = State.number("Cash")
			local nowHoard = State.optionalNumber("HoardAmount") or 0
			if nowHoard < hoardAtPress or nowCash > cashAtPress then
				waiting = false
				waitToken += 1
				collect.setText("Collect")
				collect.setEnabled(true)
				collect.setVisible(nowHoard > 0)
			end
		end
		if not showCollect and not waiting then
			collect.setVisible(false)
		end
	end

	table.insert(disconnects, State.onChanged("HoardAmount", refresh))
	table.insert(disconnects, State.onChanged("HoardCap", refresh))
	table.insert(disconnects, State.onChanged("Cash", refresh))
	refresh()
end

function HoardChip.destroy()
	for _, disconnect in disconnects do
		disconnect()
	end
	table.clear(disconnects)
	started = false
end

return table.freeze(HoardChip)
