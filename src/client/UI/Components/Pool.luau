--!strict

local Pool = {}

export type LabelPool = {
	acquire: () -> TextLabel,
	release: (label: TextLabel) -> (),
	live: () -> { TextLabel },
}

function Pool.labels(parent: Instance, maxCount: number, setup: (TextLabel) -> ()): LabelPool
	local free: { TextLabel } = {}
	local order: { TextLabel } = {}

	local function take(): TextLabel
		local label = table.remove(free)
		if label then
			local index = table.find(order, label)
			if index then
				table.remove(order, index)
			end
			table.insert(order, label)
			label.Visible = true
			return label
		end
		if #order >= maxCount then
			local oldest = table.remove(order, 1)
			if oldest then
				local freeIndex = table.find(free, oldest)
				if freeIndex then
					table.remove(free, freeIndex)
				end
				table.insert(order, oldest)
				oldest.Visible = true
				return oldest
			end
		end
		local created = Instance.new("TextLabel")
		created.BackgroundTransparency = 1
		created.BorderSizePixel = 0
		created.TextScaled = true
		created.TextStrokeTransparency = 1
		created.Parent = parent
		setup(created)
		table.insert(order, created)
		return created
	end

	return {
		acquire = take,
		release = function(label: TextLabel)
			label.Visible = false
			table.insert(free, label)
		end,
		live = function()
			return order
		end,
	}
end

return table.freeze(Pool)
