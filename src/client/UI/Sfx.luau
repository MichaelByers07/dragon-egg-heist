--!strict
-- Named UI cues. Plays nothing until asset ids are filled in. Do not paste ids from other games.

local SoundService = game:GetService("SoundService")

export type CueName = "click" | "open" | "close" | "cashGain" | "buy" | "caught" | "delivered" | "error"

local IDS: { [CueName]: string } = {
	click = "",
	open = "",
	close = "",
	cashGain = "",
	buy = "",
	caught = "",
	delivered = "",
	error = "",
}

local Sfx = {}

function Sfx.play(name: CueName)
	local id = IDS[name]
	if id == nil or id == "" then
		return
	end
	local sound = Instance.new("Sound")
	sound.Name = "DEH_" .. name
	sound.SoundId = id
	sound.Volume = 0.6
	sound.Parent = SoundService
	sound.Ended:Connect(function()
		sound:Destroy()
	end)
	sound:Play()
end

return table.freeze(Sfx)
