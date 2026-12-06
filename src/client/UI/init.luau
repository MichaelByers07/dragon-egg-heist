--!strict
-- Builds the ScreenGuis and starts each UI controller. One failure does not stop the rest.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedConfig = require(ReplicatedStorage.Shared.Config)

local Factory = require(script.Components.ScreenGuiFactory)
local Preview = require(script.Dev.Preview)
local CarriedEgg = require(script.Hud.CarriedEgg)
local CashCounter = require(script.Hud.CashCounter)
local HoardChip = require(script.Hud.HoardChip)
local KeyHints = require(script.Hud.KeyHints)
local PenButton = require(script.Hud.PenButton)
local StaminaBar = require(script.Hud.StaminaBar)
local StatusChips = require(script.Hud.StatusChips)
local Net = require(script.Net)
local FeedbackPopups = require(script.Popups.FeedbackPopups)
local PenShop = require(script.Shop.PenShop)
local State = require(script.State)
local Theme = require(script.Theme)
local TouchControls = require(script.Touch.TouchControls)
local Util = require(script.Util)
local CradleBillboards = require(script.World.CradleBillboards)

local UI = {}

local started = false

local function guard(name: string, fn: () -> ())
	local ok, err = Util.protect(fn)
	if not ok then
		Util.warnOnce("start-" .. name, `{name} failed to start: {err}`)
	end
end

function UI.start()
	if started then
		return
	end
	started = true

	Theme.start()
	State.start()
	Net.start()

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui", 10)
	if not playerGui or not playerGui:IsA("PlayerGui") then
		Util.warnOnce("mount", "PlayerGui was not available; the HUD did not mount")
		return
	end

	local hud = Factory.create(playerGui, "DEH_Hud", 10, false)
	local touch = Factory.create(playerGui, "DEH_Touch", 11, false)
	local popups = Factory.create(playerGui, "DEH_Popups", 20, false)
	local overlay = Factory.create(playerGui, "DEH_Overlay", 25, true)
	local shop = Factory.create(playerGui, "DEH_Shop", 30, false)

	local hudRoot = Factory.root(hud, "Root")
	local touchRoot = Factory.root(touch, "Root")
	local popupRoot = Factory.root(popups, "Root")
	local overlayRoot = Factory.root(overlay, "Root")
	local shopRoot = Factory.root(shop, "Root")
	Theme.bindRoot(hudRoot)
	Theme.bindRoot(popupRoot)

	guard("CashCounter", function()
		CashCounter.start(hudRoot, popupRoot)
	end)
	guard("StaminaBar", function()
		StaminaBar.start(hudRoot)
	end)
	guard("CarriedEgg", function()
		CarriedEgg.start(hudRoot)
	end)
	guard("KeyHints", function()
		KeyHints.start(hudRoot)
	end)
	guard("FeedbackPopups", function()
		FeedbackPopups.start(popupRoot)
	end)
	guard("TouchControls", function()
		TouchControls.start(touchRoot)
	end)
	guard("PenShop", function()
		PenShop.start(shopRoot, overlayRoot)
	end)
	guard("PenButton", function()
		PenButton.start(hudRoot, function()
			PenShop.toggle()
		end)
	end)
	guard("HoardChip", function()
		HoardChip.start(hudRoot)
	end)
	guard("StatusChips", function()
		StatusChips.start(hudRoot)
	end)
	guard("CradleBillboards", function()
		CradleBillboards.start()
	end)
	guard("Preview", function()
		Preview.start()
	end)

	print(`{SharedConfig.LogPrefix}[UI] Ready ({SharedConfig.GameName} v{SharedConfig.Version})`)
end

return table.freeze(UI)
