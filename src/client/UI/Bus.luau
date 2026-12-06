--!strict
-- Tiny signals shared by HUD pieces (shop open, where the cash row sits).

local Bus = {}

local shopOpen = false
local shopListeners: { (boolean) -> () } = {}
local cashRow: GuiObject? = nil

function Bus.isShopOpen(): boolean
	return shopOpen
end

function Bus.setShopOpen(open: boolean)
	if shopOpen == open then
		return
	end
	shopOpen = open
	for _, fn in table.clone(shopListeners) do
		local ok, err = pcall(function(): string
			fn(open)
			return ""
		end)
		if not ok then
			warn(`[DragonEggHeist][UI] Shop listener failed: {err}`)
		end
	end
end

function Bus.onShopOpenChanged(fn: (boolean) -> ()): () -> ()
	table.insert(shopListeners, fn)
	return function()
		local index = table.find(shopListeners, fn)
		if index then
			table.remove(shopListeners, index)
		end
	end
end

function Bus.setCashRow(row: GuiObject?)
	cashRow = row
end

function Bus.getCashRow(): GuiObject?
	return cashRow
end

return table.freeze(Bus)
