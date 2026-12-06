--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local SharedConfig = require(ReplicatedStorage.Shared.Config)

local Util = {}

local warned: { [string]: boolean } = {}

-- pcall on a () -> () callback is typed as one result. Returning a string makes the error visible.
function Util.protect(fn: () -> ()): (boolean, string)
	local ok, err = pcall(function(): string
		fn()
		return ""
	end)
	if ok then
		return true, ""
	end
	return false, tostring(err)
end

function Util.warnOnce(key: string, message: string)
	if warned[key] then
		return
	end
	warned[key] = true
	warn(`{SharedConfig.LogPrefix}[UI] {message}`)
end

function Util.frame(): Frame
	local frame = Instance.new("Frame")
	frame.BorderSizePixel = 0
	frame.BackgroundTransparency = 1
	return frame
end

function Util.label(): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Text = ""
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextScaled = true
	label.TextStrokeTransparency = 1
	label.RichText = false
	return label
end

function Util.corner(scale: number?, offsetPx: number?): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(scale or 0, offsetPx or 0)
	return corner
end

function Util.isPointer(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

-- PreferredInput, with TouchEnabled / KeyboardEnabled if that property is unset.
function Util.useTouch(): boolean
	local preferred = UserInputService.PreferredInput
	if preferred == Enum.PreferredInput.Touch then
		return true
	elseif preferred == Enum.PreferredInput.KeyboardAndMouse or preferred == Enum.PreferredInput.Gamepad then
		return false
	end
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

function Util.useKeyboard(): boolean
	local preferred = UserInputService.PreferredInput
	if preferred == Enum.PreferredInput.KeyboardAndMouse then
		return true
	elseif preferred == Enum.PreferredInput.Touch or preferred == Enum.PreferredInput.Gamepad then
		return false
	end
	return UserInputService.KeyboardEnabled and not UserInputService.TouchEnabled
end

return table.freeze(Util)
