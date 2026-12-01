if not game:IsLoaded() then game.Loaded:Wait() end

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:FindFirstChildWhichIsA("PlayerGui")

local IsOnMobile = false
xpcall(function()
	IsOnMobile = table.find({Enum.Platform.Android, Enum.Platform.IOS}, UserInputService:GetPlatform()) ~= nil
end, function()
	IsOnMobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end)

local function randomString()
	local length = math.random(10, 20)
	local array = {}
	for i = 1, length do
		array[i] = string.char(math.random(32, 126))
	end
	return table.concat(array)
end

local function getRoot(char)
	if char and char:FindFirstChildOfClass("Humanoid") then
		return char:FindFirstChildOfClass("Humanoid").RootPart
	end
	return nil
end

local FLYING = false
local vehicleflyspeed = 1
local flyKeyDown, flyKeyUp

local noclipEnabled = false
local noclipConn = nil
local noclipParts = {}

local function NOFLY()
	local wasFlying = FLYING
	FLYING = false
	if flyKeyDown then flyKeyDown:Disconnect() flyKeyDown = nil end
	if flyKeyUp then flyKeyUp:Disconnect() flyKeyUp = nil end
	if LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid") then
		LocalPlayer.Character:FindFirstChildOfClass("Humanoid").PlatformStand = false
	end
	if wasFlying then
		pcall(function() workspace.CurrentCamera.CameraType = Enum.CameraType.Custom end)
	end
end

local function sFLY()
	local char = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
	local humanoid = char:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		repeat task.wait() until char:FindFirstChildOfClass("Humanoid")
		humanoid = char:FindFirstChildOfClass("Humanoid")
	end

	if flyKeyDown or flyKeyUp then
		NOFLY()
	end

	local T = getRoot(char)
	if not T then return end

	local CONTROL = {F = 0, B = 0, L = 0, R = 0}
	local lCONTROL = {F = 0, B = 0, L = 0, R = 0}
	local SPEED = 0

	local function FLY()
		FLYING = true
		local BG = Instance.new("BodyGyro")
		local BV = Instance.new("BodyVelocity")
		BG.P = 9e4
		BG.Parent = T
		BV.Parent = T
		BG.MaxTorque = Vector3.new(9e9, 9e9, 9e9)
		BG.CFrame = T.CFrame
		BV.Velocity = Vector3.new(0, 0, 0)
		BV.MaxForce = Vector3.new(9e9, 9e9, 9e9)

		task.spawn(function()
			repeat
				task.wait()
				local camera = workspace.CurrentCamera
				if CONTROL.L + CONTROL.R ~= 0 or CONTROL.F + CONTROL.B ~= 0 then
					SPEED = 50
				elseif not (CONTROL.L + CONTROL.R ~= 0 or CONTROL.F + CONTROL.B ~= 0) and SPEED ~= 0 then
					SPEED = 0
				end

				if (CONTROL.L + CONTROL.R) ~= 0 or (CONTROL.F + CONTROL.B) ~= 0 then
					BV.Velocity = ((camera.CFrame.LookVector * (CONTROL.F + CONTROL.B)) + ((camera.CFrame * CFrame.new(CONTROL.L + CONTROL.R, (CONTROL.F + CONTROL.B) * 0.2, 0).p) - camera.CFrame.p)) * SPEED
					lCONTROL = {F = CONTROL.F, B = CONTROL.B, L = CONTROL.L, R = CONTROL.R}
				elseif (CONTROL.L + CONTROL.R) == 0 and (CONTROL.F + CONTROL.B) == 0 and SPEED ~= 0 then
					BV.Velocity = ((camera.CFrame.LookVector * (lCONTROL.F + lCONTROL.B)) + ((camera.CFrame * CFrame.new(lCONTROL.L + lCONTROL.R, (lCONTROL.F + lCONTROL.B) * 0.2, 0).p) - camera.CFrame.p)) * SPEED
				else
					BV.Velocity = Vector3.new(0, 0, 0)
				end
				BG.CFrame = camera.CFrame
			until not FLYING

			CONTROL = {F = 0, B = 0, L = 0, R = 0}
			lCONTROL = {F = 0, B = 0, L = 0, R = 0}
			SPEED = 0
			BG:Destroy()
			BV:Destroy()
			if humanoid then humanoid.PlatformStand = false end
		end)
	end

	flyKeyDown = UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.W then
			CONTROL.F = vehicleflyspeed
		elseif input.KeyCode == Enum.KeyCode.S then
			CONTROL.B = -vehicleflyspeed
		elseif input.KeyCode == Enum.KeyCode.A then
			CONTROL.L = -vehicleflyspeed
		elseif input.KeyCode == Enum.KeyCode.D then
			CONTROL.R = vehicleflyspeed
		end
		pcall(function() workspace.CurrentCamera.CameraType = Enum.CameraType.Track end)
	end)

	flyKeyUp = UserInputService.InputEnded:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.W then
			CONTROL.F = 0
		elseif input.KeyCode == Enum.KeyCode.S then
			CONTROL.B = 0
		elseif input.KeyCode == Enum.KeyCode.A then
			CONTROL.L = 0
		elseif input.KeyCode == Enum.KeyCode.D then
			CONTROL.R = 0
		end
	end)

	FLY()
end

local velocityHandlerName = randomString()
local gyroHandlerName = randomString()
local mfly1, mfly2

local function unmobilefly()
	pcall(function()
		FLYING = false
		local root = getRoot(LocalPlayer.Character)
		if root then
			if root:FindFirstChild(velocityHandlerName) then root:FindFirstChild(velocityHandlerName):Destroy() end
			if root:FindFirstChild(gyroHandlerName) then root:FindFirstChild(gyroHandlerName):Destroy() end
		end
		local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildWhichIsA("Humanoid")
		if hum then hum.PlatformStand = false end
		if mfly1 then mfly1:Disconnect() mfly1 = nil end
		if mfly2 then mfly2:Disconnect() mfly2 = nil end
	end)
end

local function mobilefly()
	unmobilefly()
	FLYING = true

	local root = getRoot(LocalPlayer.Character)
	local camera = workspace.CurrentCamera
	local v3none = Vector3.new()
	local v3zero = Vector3.new(0, 0, 0)
	local v3inf = Vector3.new(9e9, 9e9, 9e9)

	local controlModule = require(LocalPlayer.PlayerScripts:WaitForChild("PlayerModule"):WaitForChild("ControlModule"))
	local bv = Instance.new("BodyVelocity")
	bv.Name = velocityHandlerName
	bv.Parent = root
	bv.MaxForce = v3zero
	bv.Velocity = v3zero

	local bg = Instance.new("BodyGyro")
	bg.Name = gyroHandlerName
	bg.Parent = root
	bg.MaxTorque = v3inf
	bg.P = 1000
	bg.D = 50

	mfly1 = LocalPlayer.CharacterAdded:Connect(function()
		local newRoot = getRoot(LocalPlayer.Character)
		if not newRoot then return end
		local nbv = Instance.new("BodyVelocity")
		nbv.Name = velocityHandlerName
		nbv.Parent = newRoot
		nbv.MaxForce = v3zero
		nbv.Velocity = v3zero

		local nbg = Instance.new("BodyGyro")
		nbg.Name = gyroHandlerName
		nbg.Parent = newRoot
		nbg.MaxTorque = v3inf
		nbg.P = 1000
		nbg.D = 50
	end)

	mfly2 = RunService.RenderStepped:Connect(function()
		root = getRoot(LocalPlayer.Character)
		camera = workspace.CurrentCamera
		if LocalPlayer.Character and LocalPlayer.Character:FindFirstChildWhichIsA("Humanoid") and root and root:FindFirstChild(velocityHandlerName) and root:FindFirstChild(gyroHandlerName) then
			local VelocityHandler = root:FindFirstChild(velocityHandlerName)
			local GyroHandler = root:FindFirstChild(gyroHandlerName)

			VelocityHandler.MaxForce = v3inf
			GyroHandler.MaxTorque = v3inf
			GyroHandler.CFrame = camera.CoordinateFrame
			VelocityHandler.Velocity = v3none

			local direction = controlModule:GetMoveVector()
			if direction.X ~= 0 then
				VelocityHandler.Velocity = VelocityHandler.Velocity + camera.CFrame.RightVector * (direction.X * (vehicleflyspeed * 50))
			end
			if direction.Z ~= 0 then
				VelocityHandler.Velocity = VelocityHandler.Velocity - camera.CFrame.LookVector * (direction.Z * (vehicleflyspeed * 50))
			end
		end
	end)
end

local function setNoclip(enabled)
	noclipEnabled = enabled
	if noclipEnabled then
		if noclipConn then noclipConn:Disconnect() end
		noclipConn = RunService.Stepped:Connect(function()
			local char = LocalPlayer.Character
			if not char then return end

			for _, part in ipairs(char:GetDescendants()) do
				if part:IsA("BasePart") and part.CanCollide then
					noclipParts[part] = true
					part.CanCollide = false
				end
			end

			local hum = char:FindFirstChildOfClass("Humanoid")
			if hum and hum.SeatPart then
				local vehicle = hum.SeatPart:FindFirstAncestorWhichIsA("Model") or hum.SeatPart.Parent
				if vehicle then
					for _, part in ipairs(vehicle:GetDescendants()) do
						if part:IsA("BasePart") and part.CanCollide then
							noclipParts[part] = true
							part.CanCollide = false
						end
					end
				end
			end
		end)
	else
		if noclipConn then
			noclipConn:Disconnect()
			noclipConn = nil
		end
		for part, _ in pairs(noclipParts) do
			if part and part.Parent and part:IsA("BasePart") then
				part.CanCollide = true
			end
		end
		table.clear(noclipParts)
	end
end

local Palette = {
	GlassBg = Color3.fromRGB(16, 18, 23),
	Surface = Color3.fromRGB(255, 255, 255),
	TextPrimary = Color3.fromRGB(244, 246, 251),
	TextMuted = Color3.fromRGB(148, 156, 173),
	Accent = Color3.fromRGB(56, 189, 248),
	AccentEmerald = Color3.fromRGB(16, 185, 129),
	PillOff = Color3.fromRGB(48, 53, 66),
	CloseHover = Color3.fromRGB(244, 63, 94)
}

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = randomString()
ScreenGui.ResetOnSpawn = false
ScreenGui.DisplayOrder = 2147483647

if get_hidden_gui or gethui then
	local hiddenUI = get_hidden_gui or gethui
	ScreenGui.Parent = hiddenUI()
elseif syn and syn.protect_gui then
	syn.protect_gui(ScreenGui)
	ScreenGui.Parent = CoreGui
else
	ScreenGui.Parent = CoreGui or PlayerGui
end

local EXPANDED_SIZE = UDim2.new(0, 196, 0, 163)
local COLLAPSED_SIZE = UDim2.new(0, 108, 0, 32)

local Main = Instance.new("Frame")
Main.Name = "VFlyAcrylic"
Main.Parent = ScreenGui
Main.BackgroundColor3 = Palette.GlassBg
Main.BackgroundTransparency = 0.14
Main.BorderSizePixel = 0
Main.Position = UDim2.new(0, 18, 0.5, -81)
Main.Size = EXPANDED_SIZE
Main.Active = true

local MainCorner = Instance.new("UICorner")
MainCorner.CornerRadius = UDim.new(0, 12)
MainCorner.Parent = Main

local MainStroke = Instance.new("UIStroke")
MainStroke.Color = Color3.new(1, 1, 1)
MainStroke.Transparency = 0.88
MainStroke.Thickness = 1
MainStroke.Parent = Main

local Header = Instance.new("Frame")
Header.Name = "Header"
Header.Parent = Main
Header.BackgroundTransparency = 1
Header.Size = UDim2.new(1, 0, 0, 32)

local Dot = Instance.new("Frame")
Dot.Parent = Header
Dot.BackgroundColor3 = Palette.TextMuted
Dot.BorderSizePixel = 0
Dot.Position = UDim2.new(0, 12, 0.5, -3)
Dot.Size = UDim2.new(0, 6, 0, 6)
local DotRound = Instance.new("UICorner")
DotRound.CornerRadius = UDim.new(1, 0)
DotRound.Parent = Dot

local Title = Instance.new("TextLabel")
Title.Parent = Header
Title.BackgroundTransparency = 1
Title.Position = UDim2.new(0, 24, 0, 0)
Title.Size = UDim2.new(1, -76, 1, 0)
Title.Font = Enum.Font.GothamBold
Title.Text = "VFly 飞车"
Title.TextColor3 = Palette.TextPrimary
Title.TextSize = 12
Title.TextXAlignment = Enum.TextXAlignment.Left

local function createCircleAction(iconText, offsetX, hoverBg)
	local btn = Instance.new("TextButton")
	btn.Parent = Header
	btn.BackgroundColor3 = Palette.Surface
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn.Position = UDim2.new(1, offsetX, 0.5, -10)
	btn.Size = UDim2.new(0, 20, 0, 20)
	btn.Font = Enum.Font.GothamBold
	btn.Text = iconText
	btn.TextColor3 = Palette.TextMuted
	btn.TextSize = 12
	btn.AutoButtonColor = false

	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = btn

	btn.MouseEnter:Connect(function()
		TweenService:Create(btn, TweenInfo.new(0.15), {
			BackgroundColor3 = hoverBg or Palette.Surface,
			BackgroundTransparency = hoverBg and 0.2 or 0.9,
			TextColor3 = Palette.TextPrimary
		}):Play()
	end)
	btn.MouseLeave:Connect(function()
		TweenService:Create(btn, TweenInfo.new(0.15), {
			BackgroundTransparency = 1,
			TextColor3 = Palette.TextMuted
		}):Play()
	end)
	return btn
end

local MinBtn = createCircleAction("—", -48, nil)
local CloseBtn = createCircleAction("×", -24, Palette.CloseHover)

local Divider = Instance.new("Frame")
Divider.Parent = Main
Divider.BackgroundColor3 = Color3.new(1, 1, 1)
Divider.BackgroundTransparency = 0.92
Divider.BorderSizePixel = 0
Divider.Position = UDim2.new(0, 10, 0, 32)
Divider.Size = UDim2.new(1, -20, 0, 1)

local Content = Instance.new("Frame")
Content.Name = "Content"
Content.Parent = Main
Content.BackgroundTransparency = 1
Content.Position = UDim2.new(0, 0, 0, 33)
Content.Size = UDim2.new(1, 0, 1, -33)

local function updateDot()
	local targetCol = Palette.TextMuted
	if FLYING then
		targetCol = Palette.AccentEmerald
	elseif noclipEnabled then
		targetCol = Palette.Accent
	end
	TweenService:Create(Dot, TweenInfo.new(0.2), {BackgroundColor3 = targetCol}):Play()
end

local function createSwitchRow(posY, labelText, activeColor, defaultVal, callback)
	local row = Instance.new("TextButton")
	row.Parent = Content
	row.BackgroundColor3 = Palette.Surface
	row.BackgroundTransparency = 0.96
	row.BorderSizePixel = 0
	row.Position = UDim2.new(0, 10, 0, posY)
	row.Size = UDim2.new(1, -20, 0, 34)
	row.Text = ""
	row.AutoButtonColor = false

	local rc = Instance.new("UICorner")
	rc.CornerRadius = UDim.new(0, 8)
	rc.Parent = row

	local lbl = Instance.new("TextLabel")
	lbl.Parent = row
	lbl.BackgroundTransparency = 1
	lbl.Position = UDim2.new(0, 10, 0, 0)
	lbl.Size = UDim2.new(1, -56, 1, 0)
	lbl.Font = Enum.Font.GothamMedium
	lbl.Text = labelText
	lbl.TextColor3 = Palette.TextPrimary
	lbl.TextSize = 12
	lbl.TextXAlignment = Enum.TextXAlignment.Left

	local pill = Instance.new("Frame")
	pill.Parent = row
	pill.BackgroundColor3 = defaultVal and activeColor or Palette.PillOff
	pill.BorderSizePixel = 0
	pill.Position = UDim2.new(1, -42, 0.5, -9)
	pill.Size = UDim2.new(0, 32, 0, 18)

	local pc = Instance.new("UICorner")
	pc.CornerRadius = UDim.new(1, 0)
	pc.Parent = pill

	local knob = Instance.new("Frame")
	knob.Parent = pill
	knob.BackgroundColor3 = Color3.new(1, 1, 1)
	knob.BorderSizePixel = 0
	knob.Position = defaultVal and UDim2.new(1, -16, 0.5, -7) or UDim2.new(0, 2, 0.5, -7)
	knob.Size = UDim2.new(0, 14, 0, 14)

	local kc = Instance.new("UICorner")
	kc.CornerRadius = UDim.new(1, 0)
	kc.Parent = knob

	local state = defaultVal
	local function setVisual(s)
		state = s
		TweenService:Create(pill, TweenInfo.new(0.18, Enum.EasingStyle.Quad), {
			BackgroundColor3 = state and activeColor or Palette.PillOff
		}):Play()
		TweenService:Create(knob, TweenInfo.new(0.18, Enum.EasingStyle.Quad), {
			Position = state and UDim2.new(1, -16, 0.5, -7) or UDim2.new(0, 2, 0.5, -7)
		}):Play()
	end

	row.MouseEnter:Connect(function()
		TweenService:Create(row, TweenInfo.new(0.15), {BackgroundTransparency = 0.92}):Play()
	end)
	row.MouseLeave:Connect(function()
		TweenService:Create(row, TweenInfo.new(0.15), {BackgroundTransparency = 0.96}):Play()
	end)

	row.MouseButton1Click:Connect(function()
		setVisual(not state)
		if callback then callback(state) end
		updateDot()
	end)

	return {
		SetState = setVisual,
		GetState = function() return state end
	}
end

local vflySwitch = createSwitchRow(8, "飞车模式", Palette.AccentEmerald, false, function(on)
	if on then
		if not IsOnMobile then
			NOFLY()
			task.wait()
			sFLY()
		else
			mobilefly()
		end
	else
		if not IsOnMobile then
			NOFLY()
		else
			unmobilefly()
		end
	end
end)

local noclipSwitch = createSwitchRow(47, "载具穿墙", Palette.Accent, false, function(on)
	setNoclip(on)
end)

local SpeedBoxFrame = Instance.new("Frame")
SpeedBoxFrame.Parent = Content
SpeedBoxFrame.BackgroundColor3 = Palette.Surface
SpeedBoxFrame.BackgroundTransparency = 0.96
SpeedBoxFrame.BorderSizePixel = 0
SpeedBoxFrame.Position = UDim2.new(0, 10, 0, 86)
SpeedBoxFrame.Size = UDim2.new(1, -20, 0, 34)

local SpeedFrameCorner = Instance.new("UICorner")
SpeedFrameCorner.CornerRadius = UDim.new(0, 8)
SpeedFrameCorner.Parent = SpeedBoxFrame

local SpeedTitle = Instance.new("TextLabel")
SpeedTitle.Parent = SpeedBoxFrame
SpeedTitle.BackgroundTransparency = 1
SpeedTitle.Position = UDim2.new(0, 10, 0, 0)
SpeedTitle.Size = UDim2.new(0, 60, 1, 0)
SpeedTitle.Font = Enum.Font.GothamMedium
SpeedTitle.Text = "飞行速度"
SpeedTitle.TextColor3 = Palette.TextPrimary
SpeedTitle.TextSize = 12
SpeedTitle.TextXAlignment = Enum.TextXAlignment.Left

local function makeStepperBtn(txt, offsetX)
	local b = Instance.new("TextButton")
	b.Parent = SpeedBoxFrame
	b.BackgroundColor3 = Palette.Surface
	b.BackgroundTransparency = 0.91
	b.BorderSizePixel = 0
	b.Position = UDim2.new(1, offsetX, 0.5, -10)
	b.Size = UDim2.new(0, 20, 0, 20)
	b.Font = Enum.Font.GothamBold
	b.Text = txt
	b.TextColor3 = Palette.TextPrimary
	b.TextSize = 13
	b.AutoButtonColor = false
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 5)
	c.Parent = b

	b.MouseEnter:Connect(function()
		TweenService:Create(b, TweenInfo.new(0.15), {BackgroundTransparency = 0.82}):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(b, TweenInfo.new(0.15), {BackgroundTransparency = 0.91}):Play()
	end)
	return b
end

local SubBtn = makeStepperBtn("-", -92)
local AddBtn = makeStepperBtn("+", -28)

local SpeedInput = Instance.new("TextBox")
SpeedInput.Parent = SpeedBoxFrame
SpeedInput.BackgroundColor3 = Color3.new(0, 0, 0)
SpeedInput.BackgroundTransparency = 0.72
SpeedInput.BorderSizePixel = 0
SpeedInput.Position = UDim2.new(1, -68, 0.5, -10)
SpeedInput.Size = UDim2.new(0, 36, 0, 20)
SpeedInput.Font = Enum.Font.GothamBold
SpeedInput.Text = tostring(vehicleflyspeed)
SpeedInput.TextColor3 = Palette.Accent
SpeedInput.TextSize = 12
SpeedInput.ClearTextOnFocus = false

local InputCorner = Instance.new("UICorner")
InputCorner.CornerRadius = UDim.new(0, 5)
InputCorner.Parent = SpeedInput

local function updateSpeed(val)
	local num = tonumber(val)
	if num and num > 0 then
		vehicleflyspeed = num
	end
	SpeedInput.Text = tostring(vehicleflyspeed)
end

SpeedInput.FocusLost:Connect(function() updateSpeed(SpeedInput.Text) end)
SubBtn.MouseButton1Click:Connect(function() updateSpeed(math.max(0.5, vehicleflyspeed - 0.5)) end)
AddBtn.MouseButton1Click:Connect(function() updateSpeed(vehicleflyspeed + 0.5) end)

local minimized = false
local animId = 0

MinBtn.MouseButton1Click:Connect(function()
	minimized = not minimized
	animId += 1
	local currentId = animId

	if minimized then
		Content.Visible = false
		Divider.Visible = false
		Title.Text = "VFly"
		MinBtn.Text = "+"
		TweenService:Create(Main, TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = COLLAPSED_SIZE
		}):Play()
	else
		Title.Text = "VFly 飞车"
		MinBtn.Text = "—"
		local tw = TweenService:Create(Main, TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = EXPANDED_SIZE
		})
		tw:Play()
		tw.Completed:Connect(function()
			if currentId == animId and not minimized then
				Content.Visible = true
				Divider.Visible = true
			end
		end)
	end
end)

CloseBtn.MouseButton1Click:Connect(function()
	if not IsOnMobile then NOFLY() else unmobilefly() end
	setNoclip(false)
	ScreenGui:Destroy()
end)

LocalPlayer.CharacterAdded:Connect(function()
	if not IsOnMobile then NOFLY() else unmobilefly() end
	vflySwitch.SetState(false)
	updateDot()
end)

do
	local dragging = false
	local dragInput = nil
	local dragStart = Vector3.new()
	local startPos = UDim2.new()

	Header.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			dragStart = input.Position
			startPos = Main.Position

			local conn
			conn = input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					dragging = false
					if conn then conn:Disconnect() end
				end
			end)
		end
	end)

	Header.InputChanged:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			dragInput = input
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if input == dragInput and dragging then
			local delta = input.Position - dragStart
			Main.Position = UDim2.new(
				startPos.X.Scale,
				startPos.X.Offset + delta.X,
				startPos.Y.Scale,
				startPos.Y.Offset + delta.Y
			)
		end
	end)
end
