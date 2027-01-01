if not game:IsLoaded() then
	game.Loaded:Wait()
end

-- 防止重复执行导致多个界面叠加，先清理旧实例
local GlobalEnv = (type(getgenv) == "function" and getgenv()) or _G
if type(GlobalEnv.__VFLY_PRO_CLEANUP) == "function" then
	pcall(GlobalEnv.__VFLY_PRO_CLEANUP)
	GlobalEnv.__VFLY_PRO_CLEANUP = nil
end

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer

-- 基础常量配置
local BASE_SPEED = 50
local MIN_SPEED = 0.1
local MAX_SPEED = 50
local VELOCITY_SMOOTH = 14

-- 运行状态
local isFlying = false
local noclipEnabled = false
local padVisible = false
local padLocked = false
local flySpeed = 1
local currentVelocity = Vector3.zero

-- 连接与对象追踪
local connections = {}
local flyConn = nil
local noclipConn = nil
local bodyVel = nil
local bodyGyro = nil

local charNoclipParts = {}
local vehicleNoclipParts = {}
local currentVehicleModel = nil

-- 方向按钮多点触控状态
local activePadInputs = {}
local padCounts = { F = 0, B = 0, L = 0, R = 0, U = 0, D = 0 }
local padButtonVisuals = {}

-- 工具函数
local function trackConn(conn)
	if conn then
		table.insert(connections, conn)
	end
	return conn
end

local function randomString()
	local len = math.random(12, 20)
	local chars = table.create(len)
	for i = 1, len do
		chars[i] = string.char(math.random(65, 90))
	end
	return table.concat(chars)
end

local VELOCITY_NAME = "VF_" .. randomString()
local GYRO_NAME = "VG_" .. randomString()

local function getRoot(char)
	if not char then
		return nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum and hum.RootPart then
		return hum.RootPart
	end
	return char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Torso")
end

local ControlModule = nil
local function getControlModule()
	if ControlModule then
		return ControlModule
	end
	pcall(function()
		local ps = LocalPlayer:FindFirstChild("PlayerScripts")
		local pm = ps and ps:FindFirstChild("PlayerModule")
		local cm = pm and pm:FindFirstChild("ControlModule")
		if cm then
			ControlModule = require(cm)
		end
	end)
	return ControlModule
end

local function formatSpeed(val)
	local rounded = math.floor(val * 10 + 0.5) / 10
	if rounded == math.floor(rounded) then
		return tostring(math.floor(rounded))
	end
	return string.format("%.1f", rounded)
end

-- 屏幕边界限制
local function clampToViewport(x, y, frameSize)
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local margin = 6
	local maxX = math.max(margin, vp.X - frameSize.X - margin)
	local maxY = math.max(margin, vp.Y - frameSize.Y - margin)
	return math.clamp(x, margin, maxX), math.clamp(y, margin, maxY)
end

-- 安全挂载 ScreenGui
local function mountGui(gui)
	local mounted = false
	pcall(function()
		if type(gethui) == "function" then
			gui.Parent = gethui()
		elseif type(get_hidden_gui) == "function" then
			gui.Parent = get_hidden_gui()
		elseif syn and type(syn.protect_gui) == "function" then
			syn.protect_gui(gui)
			gui.Parent = CoreGui
		else
			gui.Parent = CoreGui
		end
		mounted = gui.Parent ~= nil
	end)
	if not mounted then
		gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	end
end

-- ============================================================
-- 统一飞车核心（同时兼容 PC 键盘、移动端摇杆、屏幕方向按键）
-- ============================================================

local function destroyBodyMovers(root)
	if bodyVel then
		pcall(function() bodyVel:Destroy() end)
		bodyVel = nil
	end
	if bodyGyro then
		pcall(function() bodyGyro:Destroy() end)
		bodyGyro = nil
	end
	if root then
		local oldV = root:FindFirstChild(VELOCITY_NAME)
		if oldV then
			pcall(function() oldV:Destroy() end)
		end
		local oldG = root:FindFirstChild(GYRO_NAME)
		if oldG then
			pcall(function() oldG:Destroy() end)
		end
	end
end

local function createBodyMovers(root, camCFrame)
	destroyBodyMovers(root)

	local bv = Instance.new("BodyVelocity")
	bv.Name = VELOCITY_NAME
	bv.MaxForce = Vector3.new(9e9, 9e9, 9e9)
	bv.Velocity = Vector3.zero
	bv.Parent = root

	local bg = Instance.new("BodyGyro")
	bg.Name = GYRO_NAME
	bg.MaxTorque = Vector3.new(9e9, 9e9, 9e9)
	bg.P = 50000
	bg.D = 1000
	bg.CFrame = camCFrame or root.CFrame
	bg.Parent = root

	bodyVel = bv
	bodyGyro = bg
end

local function stopFly()
	isFlying = false
	currentVelocity = Vector3.zero
	if flyConn then
		flyConn:Disconnect()
		flyConn = nil
	end
	local char = LocalPlayer.Character
	local root = getRoot(char)
	destroyBodyMovers(root)
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		pcall(function() hum.PlatformStand = false end)
	end
end

local function startFly()
	stopFly()

	local char = LocalPlayer.Character
	local root = getRoot(char)
	if not root then
		return false
	end

	local cam = workspace.CurrentCamera
	createBodyMovers(root, cam and cam.CFrame or root.CFrame)
	isFlying = true
	currentVelocity = Vector3.zero

	flyConn = RunService.RenderStepped:Connect(function(dt)
		if not isFlying then
			return
		end

		local activeChar = LocalPlayer.Character
		local activeRoot = getRoot(activeChar)
		local camera = workspace.CurrentCamera
		if not activeRoot or not activeRoot.Parent or not camera then
			return
		end

		-- 如果刚体控制器被意外清除则自动重建
		if not bodyVel or bodyVel.Parent ~= activeRoot or not bodyGyro or bodyGyro.Parent ~= activeRoot then
			createBodyMovers(activeRoot, camera.CFrame)
		end

		-- 1. 键盘输入（输入框聚焦时忽略）
		local kbFwd, kbRight, kbUp = 0, 0, 0
		if not UserInputService:GetFocusedTextBox() then
			if UserInputService:IsKeyDown(Enum.KeyCode.W) then kbFwd += 1 end
			if UserInputService:IsKeyDown(Enum.KeyCode.S) then kbFwd -= 1 end
			if UserInputService:IsKeyDown(Enum.KeyCode.D) then kbRight += 1 end
			if UserInputService:IsKeyDown(Enum.KeyCode.A) then kbRight -= 1 end
			if UserInputService:IsKeyDown(Enum.KeyCode.E) then kbUp += 1 end
			if UserInputService:IsKeyDown(Enum.KeyCode.Q) or UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
				kbUp -= 1
			end
		end

		-- 2. 移动端摇杆 / 手柄输入（仅在未按键盘方向时读取，避免双重叠加）
		local stickFwd, stickRight = 0, 0
		if kbFwd == 0 and kbRight == 0 then
			local cm = getControlModule()
			if cm then
				local ok, moveVec = pcall(function()
					return cm:GetMoveVector()
				end)
				if ok and moveVec and moveVec.Magnitude > 0.05 then
					stickFwd = -moveVec.Z
					stickRight = moveVec.X
				end
			end
		end

		-- 3. 屏幕方向按钮输入
		local padFwd = (padCounts.F > 0 and 1 or 0) - (padCounts.B > 0 and 1 or 0)
		local padRight = (padCounts.R > 0 and 1 or 0) - (padCounts.L > 0 and 1 or 0)
		local padUp = (padCounts.U > 0 and 1 or 0) - (padCounts.D > 0 and 1 or 0)

		local fwd = math.clamp(kbFwd + stickFwd + padFwd, -1, 1)
		local right = math.clamp(kbRight + stickRight + padRight, -1, 1)
		local up = math.clamp(kbUp + padUp, -1, 1)

		local moveDir = (camera.CFrame.LookVector * fwd)
			+ (camera.CFrame.RightVector * right)
			+ (Vector3.new(0, 1, 0) * up)

		if moveDir.Magnitude > 1 then
			moveDir = moveDir.Unit
		end

		local targetVel = moveDir * (flySpeed * BASE_SPEED)
		local alpha = math.clamp(dt * VELOCITY_SMOOTH, 0, 1)
		currentVelocity = currentVelocity:Lerp(targetVel, alpha)

		if targetVel.Magnitude == 0 and currentVelocity.Magnitude < 0.25 then
			currentVelocity = Vector3.zero
		end

		bodyVel.Velocity = currentVelocity
		bodyGyro.CFrame = camera.CFrame
	end)

	return true
end

-- ============================================================
-- 载具穿墙（自动隔离角色与载具，下车自动恢复旧载具碰撞）
-- ============================================================

local function restorePartMap(partMap)
	for part in pairs(partMap) do
		if part and part.Parent and part:IsA("BasePart") then
			pcall(function() part.CanCollide = true end)
		end
	end
	table.clear(partMap)
end

local function setNoclip(enabled)
	noclipEnabled = enabled
	if noclipEnabled then
		if noclipConn then
			noclipConn:Disconnect()
		end
		noclipConn = RunService.Stepped:Connect(function()
			local char = LocalPlayer.Character
			if not char then
				return
			end

			for _, part in ipairs(char:GetDescendants()) do
				if part:IsA("BasePart") and part.CanCollide then
					charNoclipParts[part] = true
					part.CanCollide = false
				end
			end

			local hum = char:FindFirstChildOfClass("Humanoid")
			local seatPart = hum and hum.SeatPart or nil
			local vehicle = nil
			if seatPart then
				vehicle = seatPart:FindFirstAncestorWhichIsA("Model") or seatPart.Parent
			end

			-- 如果下车或换车，恢复上一辆车的碰撞防止掉入虚空
			if currentVehicleModel and currentVehicleModel ~= vehicle then
				restorePartMap(vehicleNoclipParts)
			end
			currentVehicleModel = vehicle

			if vehicle then
				for _, part in ipairs(vehicle:GetDescendants()) do
					if part:IsA("BasePart") and part.CanCollide then
						vehicleNoclipParts[part] = true
						part.CanCollide = false
					end
				end
			end
		end)
	else
		if noclipConn then
			noclipConn:Disconnect()
			noclipConn = nil
		end
		currentVehicleModel = nil
		restorePartMap(charNoclipParts)
		restorePartMap(vehicleNoclipParts)
	end
end

-- ============================================================
-- 界面配色与公共组件
-- ============================================================

local Palette = {
	BgTop = Color3.fromRGB(22, 26, 36),
	BgBottom = Color3.fromRGB(13, 16, 23),
	Surface = Color3.fromRGB(255, 255, 255),
	TextPrimary = Color3.fromRGB(244, 246, 252),
	TextMuted = Color3.fromRGB(148, 158, 178),
	Emerald = Color3.fromRGB(16, 185, 129),
	Sky = Color3.fromRGB(56, 189, 248),
	Violet = Color3.fromRGB(139, 92, 246),
	Amber = Color3.fromRGB(245, 158, 11),
	PillOff = Color3.fromRGB(50, 56, 72),
	CloseHover = Color3.fromRGB(244, 63, 94),
}

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "VFlyUI_" .. randomString()
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.DisplayOrder = 2147483647
-- 覆盖整个屏幕（包括顶栏和刘海安全区）
ScreenGui.IgnoreGuiInset = true
pcall(function()
	ScreenGui.ScreenInsets = Enum.ScreenInsets.None
end)
mountGui(ScreenGui)

local function applyGlassCard(frame, radius)
	frame.BackgroundColor3 = Palette.BgTop
	frame.BackgroundTransparency = 0.12
	frame.BorderSizePixel = 0

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius or 12)
	corner.Parent = frame

	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Palette.BgTop),
		ColorSequenceKeypoint.new(1, Palette.BgBottom),
	})
	grad.Rotation = 90
	grad.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.Color = Palette.Surface
	stroke.Transparency = 0.86
	stroke.Thickness = 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = frame

	return stroke
end

-- ============================================================
-- 通用拖动：整个面板可拖，移动超过 8 像素才算拖动
-- ============================================================

local justDragged = false
local dragStates = {}
local BLOCK_TEXT = { ["+"] = true, ["-"] = true, ["×"] = true, ["—"] = true, ["拖动"] = true, ["已锁"] = true }

-- 按在输入框、方向键、加减/关闭/锁定按钮上时不拖动
local function onBlocked(target, pos)
	for _, o in ipairs(target:GetDescendants()) do
		if o:IsA("TextBox") or (o:IsA("TextButton") and (BLOCK_TEXT[o.Text] or o.Name:sub(1, 4) == "Dir_")) then
			local p, s = o.AbsolutePosition, o.AbsoluteSize
			if pos.X >= p.X and pos.X <= p.X + s.X and pos.Y >= p.Y and pos.Y <= p.Y + s.Y then
				return true
			end
		end
	end
	return false
end

local function attachDrag(handle, target, canDragFn)
	local st = dragStates[target]
	if not st then
		st = {}
		dragStates[target] = st

		trackConn(UserInputService.InputChanged:Connect(function(input)
			local active = st.input
			if not active then
				return
			end
			local isMouse = active.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseMovement
			if input ~= active and not isMouse then
				return
			end
			local d = input.Position - st.start
			if not st.moving and Vector2.new(d.X, d.Y).Magnitude < 8 then
				return
			end
			st.moving, justDragged = true, true
			-- 可拖出屏幕任意方向，只留 20 像素用来抓回来
			local size = target.AbsoluteSize
			local dx = math.clamp(d.X, 20 - st.rel.X - size.X, st.screen.X - 20 - st.rel.X)
			local dy = math.clamp(d.Y, 20 - st.rel.Y - size.Y, st.screen.Y - 20 - st.rel.Y)
			local o = st.origin
			target.Position = UDim2.new(o.X.Scale, o.X.Offset + dx, o.Y.Scale, o.Y.Offset + dy)
		end))

		trackConn(UserInputService.InputEnded:Connect(function(input)
			local active = st.input
			if active and (input == active or (active.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseButton1)) then
				st.input = nil
			end
		end))
	end

	trackConn(handle.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		if st.input == input then
			return
		end
		justDragged = false
		if (canDragFn and not canDragFn()) or onBlocked(target, input.Position) then
			return
		end
		st.input, st.start, st.moving = input, input.Position, false
		st.origin = target.Position
		st.rel = target.AbsolutePosition - ScreenGui.AbsolutePosition
		st.screen = ScreenGui.AbsoluteSize
	end))
end

-- ============================================================
-- 主控制面板
-- ============================================================

local EXPANDED_SIZE = UDim2.fromOffset(214, 240)
local COLLAPSED_SIZE = UDim2.fromOffset(122, 34)

local Main = Instance.new("Frame")
Main.Name = "VFlyMain"
Main.Parent = ScreenGui
Main.Position = UDim2.new(0, 18, 0.5, -120)
Main.Size = EXPANDED_SIZE
Main.ClipsDescendants = true
Main.Active = true
applyGlassCard(Main, 12)

-- 顶栏
local Header = Instance.new("Frame")
Header.Name = "Header"
Header.Parent = Main
Header.BackgroundTransparency = 1
Header.Size = UDim2.new(1, 0, 0, 34)
Header.Active = true

local StatusDot = Instance.new("Frame")
StatusDot.Parent = Header
StatusDot.BackgroundColor3 = Palette.TextMuted
StatusDot.BorderSizePixel = 0
StatusDot.Position = UDim2.new(0, 12, 0.5, -3)
StatusDot.Size = UDim2.fromOffset(7, 7)
Instance.new("UICorner", StatusDot).CornerRadius = UDim.new(1, 0)

local TitleLabel = Instance.new("TextLabel")
TitleLabel.Parent = Header
TitleLabel.BackgroundTransparency = 1
TitleLabel.Position = UDim2.new(0, 26, 0, 0)
TitleLabel.Size = UDim2.new(1, -82, 1, 0)
TitleLabel.Font = Enum.Font.GothamBold
TitleLabel.Text = "VFly 飞车"
TitleLabel.TextColor3 = Palette.TextPrimary
TitleLabel.TextSize = 12
TitleLabel.TextXAlignment = Enum.TextXAlignment.Left

local function createHeaderBtn(iconText, offsetX, hoverBg)
	local btn = Instance.new("TextButton")
	btn.Parent = Header
	btn.BackgroundColor3 = Palette.Surface
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn.Position = UDim2.new(1, offsetX, 0.5, -11)
	btn.Size = UDim2.fromOffset(22, 22)
	btn.Font = Enum.Font.GothamBold
	btn.Text = iconText
	btn.TextColor3 = Palette.TextMuted
	btn.TextSize = 12
	btn.AutoButtonColor = false
	Instance.new("UICorner", btn).CornerRadius = UDim.new(1, 0)

	btn.MouseEnter:Connect(function()
		TweenService:Create(btn, TweenInfo.new(0.14), {
			BackgroundColor3 = hoverBg or Palette.Surface,
			BackgroundTransparency = hoverBg and 0.18 or 0.88,
			TextColor3 = Palette.TextPrimary,
		}):Play()
	end)
	btn.MouseLeave:Connect(function()
		TweenService:Create(btn, TweenInfo.new(0.14), {
			BackgroundTransparency = 1,
			TextColor3 = Palette.TextMuted,
		}):Play()
	end)
	return btn
end

local MinBtn = createHeaderBtn("—", -50, nil)
local CloseBtn = createHeaderBtn("×", -26, Palette.CloseHover)

local Divider = Instance.new("Frame")
Divider.Parent = Main
Divider.BackgroundColor3 = Palette.Surface
Divider.BackgroundTransparency = 0.91
Divider.BorderSizePixel = 0
Divider.Position = UDim2.new(0, 10, 0, 34)
Divider.Size = UDim2.new(1, -20, 0, 1)

local Content = Instance.new("Frame")
Content.Name = "Content"
Content.Parent = Main
Content.BackgroundTransparency = 1
Content.Position = UDim2.fromOffset(0, 35)
Content.Size = UDim2.new(1, 0, 1, -35)

local ContentPadding = Instance.new("UIPadding")
ContentPadding.PaddingTop = UDim.new(0, 8)
ContentPadding.PaddingBottom = UDim.new(0, 10)
ContentPadding.PaddingLeft = UDim.new(0, 10)
ContentPadding.PaddingRight = UDim.new(0, 10)
ContentPadding.Parent = Content

local ContentLayout = Instance.new("UIListLayout")
ContentLayout.Padding = UDim.new(0, 6)
ContentLayout.SortOrder = Enum.SortOrder.LayoutOrder
ContentLayout.Parent = Content

-- 状态刷新回调（提前声明，供面板和方向键共享）
local updateStatusIndicators

local function createSwitchRow(layoutOrder, labelText, activeColor, defaultVal, callback)
	local row = Instance.new("TextButton")
	row.LayoutOrder = layoutOrder
	row.Parent = Content
	row.BackgroundColor3 = Palette.Surface
	row.BackgroundTransparency = 0.95
	row.BorderSizePixel = 0
	row.Size = UDim2.new(1, 0, 0, 34)
	row.Text = ""
	row.AutoButtonColor = false
	Instance.new("UICorner", row).CornerRadius = UDim.new(0, 8)

	local rowStroke = Instance.new("UIStroke")
	rowStroke.Color = Palette.Surface
	rowStroke.Transparency = 0.93
	rowStroke.Thickness = 1
	rowStroke.Parent = row

	local lbl = Instance.new("TextLabel")
	lbl.Parent = row
	lbl.BackgroundTransparency = 1
	lbl.Position = UDim2.new(0, 10, 0, 0)
	lbl.Size = UDim2.new(1, -58, 1, 0)
	lbl.Font = Enum.Font.GothamMedium
	lbl.Text = labelText
	lbl.TextColor3 = Palette.TextPrimary
	lbl.TextSize = 12
	lbl.TextXAlignment = Enum.TextXAlignment.Left

	local pill = Instance.new("Frame")
	pill.Parent = row
	pill.BackgroundColor3 = defaultVal and activeColor or Palette.PillOff
	pill.BorderSizePixel = 0
	pill.Position = UDim2.new(1, -44, 0.5, -9)
	pill.Size = UDim2.fromOffset(34, 18)
	Instance.new("UICorner", pill).CornerRadius = UDim.new(1, 0)

	local knob = Instance.new("Frame")
	knob.Parent = pill
	knob.BackgroundColor3 = Color3.new(1, 1, 1)
	knob.BorderSizePixel = 0
	knob.Position = defaultVal and UDim2.new(1, -16, 0.5, -7) or UDim2.new(0, 2, 0.5, -7)
	knob.Size = UDim2.fromOffset(14, 14)
	Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

	local state = defaultVal

	local function setVisual(s)
		state = s
		TweenService:Create(pill, TweenInfo.new(0.18, Enum.EasingStyle.Quad), {
			BackgroundColor3 = state and activeColor or Palette.PillOff,
		}):Play()
		TweenService:Create(knob, TweenInfo.new(0.18, Enum.EasingStyle.Quad), {
			Position = state and UDim2.new(1, -16, 0.5, -7) or UDim2.new(0, 2, 0.5, -7),
		}):Play()
		TweenService:Create(rowStroke, TweenInfo.new(0.18), {
			Color = state and activeColor or Palette.Surface,
			Transparency = state and 0.72 or 0.93,
		}):Play()
	end

	row.MouseEnter:Connect(function()
		TweenService:Create(row, TweenInfo.new(0.14), { BackgroundTransparency = 0.91 }):Play()
	end)
	row.MouseLeave:Connect(function()
		TweenService:Create(row, TweenInfo.new(0.14), { BackgroundTransparency = 0.95 }):Play()
	end)

	row.MouseButton1Click:Connect(function()
		if justDragged then
			return
		end
		local nextState = not state
		setVisual(nextState)
		if callback then
			callback(nextState)
		end
		if updateStatusIndicators then
			updateStatusIndicators()
		end
	end)

	return {
		SetState = setVisual,
		GetState = function()
			return state
		end,
	}
end

-- ============================================================
-- 悬浮方向控制面板（由主面板“方向按键”单个开关控制开启/关闭）
-- ============================================================

local PAD_SIZE = UDim2.fromOffset(224, 186)

local PadFrame = Instance.new("Frame")
PadFrame.Name = "DirectionPad"
PadFrame.Parent = ScreenGui
PadFrame.Size = PAD_SIZE
PadFrame.Position = UDim2.new(1, -242, 1, -204)
PadFrame.Visible = false
PadFrame.Active = true
applyGlassCard(PadFrame, 14)

local PadHeader = Instance.new("Frame")
PadHeader.Name = "PadHeader"
PadHeader.Parent = PadFrame
PadHeader.BackgroundTransparency = 1
PadHeader.Size = UDim2.new(1, 0, 0, 26)
PadHeader.Active = true

local PadDot = Instance.new("Frame")
PadDot.Parent = PadHeader
PadDot.BackgroundColor3 = Palette.TextMuted
PadDot.BorderSizePixel = 0
PadDot.Position = UDim2.new(0, 10, 0.5, -3)
PadDot.Size = UDim2.fromOffset(6, 6)
Instance.new("UICorner", PadDot).CornerRadius = UDim.new(1, 0)

local PadTitle = Instance.new("TextLabel")
PadTitle.Parent = PadHeader
PadTitle.BackgroundTransparency = 1
PadTitle.Position = UDim2.new(0, 22, 0, 0)
PadTitle.Size = UDim2.new(1, -76, 1, 0)
PadTitle.Font = Enum.Font.GothamBold
PadTitle.Text = "方向控制 · 待机"
PadTitle.TextColor3 = Palette.TextMuted
PadTitle.TextSize = 11
PadTitle.TextXAlignment = Enum.TextXAlignment.Left

local LockBtn = Instance.new("TextButton")
LockBtn.Parent = PadHeader
LockBtn.BackgroundColor3 = Palette.Surface
LockBtn.BackgroundTransparency = 0.92
LockBtn.BorderSizePixel = 0
LockBtn.Position = UDim2.new(1, -48, 0.5, -9)
LockBtn.Size = UDim2.fromOffset(40, 18)
LockBtn.Font = Enum.Font.GothamMedium
LockBtn.Text = "拖动"
LockBtn.TextColor3 = Palette.TextMuted
LockBtn.TextSize = 10
LockBtn.AutoButtonColor = false
Instance.new("UICorner", LockBtn).CornerRadius = UDim.new(0, 5)

LockBtn.MouseButton1Click:Connect(function()
	padLocked = not padLocked
	LockBtn.Text = padLocked and "已锁" or "拖动"
	TweenService:Create(LockBtn, TweenInfo.new(0.15), {
		BackgroundColor3 = padLocked and Palette.Violet or Palette.Surface,
		BackgroundTransparency = padLocked and 0.65 or 0.92,
		TextColor3 = padLocked and Palette.TextPrimary or Palette.TextMuted,
	}):Play()
end)

local PadDivider = Instance.new("Frame")
PadDivider.Parent = PadFrame
PadDivider.BackgroundColor3 = Palette.Surface
PadDivider.BackgroundTransparency = 0.92
PadDivider.BorderSizePixel = 0
PadDivider.Position = UDim2.new(0, 10, 0, 26)
PadDivider.Size = UDim2.new(1, -20, 0, 1)

local PadBody = Instance.new("Frame")
PadBody.Parent = PadFrame
PadBody.BackgroundTransparency = 1
PadBody.Position = UDim2.fromOffset(0, 27)
PadBody.Size = UDim2.new(1, 0, 1, -27)

-- 方向键中枢速度徽章（同时也可拖动）
local CenterHub = Instance.new("Frame")
CenterHub.Parent = PadBody
CenterHub.BackgroundColor3 = Color3.new(0, 0, 0)
CenterHub.BackgroundTransparency = 0.68
CenterHub.BorderSizePixel = 0
CenterHub.Position = UDim2.fromOffset(58, 57)
CenterHub.Size = UDim2.fromOffset(44, 44)
CenterHub.Active = true
Instance.new("UICorner", CenterHub).CornerRadius = UDim.new(0, 10)

local CenterHubStroke = Instance.new("UIStroke")
CenterHubStroke.Color = Palette.Surface
CenterHubStroke.Transparency = 0.9
CenterHubStroke.Thickness = 1
CenterHubStroke.Parent = CenterHub

local CenterSpeedLabel = Instance.new("TextLabel")
CenterSpeedLabel.Parent = CenterHub
CenterSpeedLabel.BackgroundTransparency = 1
CenterSpeedLabel.Size = UDim2.fromScale(1, 1)
CenterSpeedLabel.Font = Enum.Font.GothamBold
CenterSpeedLabel.Text = formatSpeed(flySpeed) .. "x"
CenterSpeedLabel.TextColor3 = Palette.Sky
CenterSpeedLabel.TextSize = 11

-- 垂直分隔线
local PadVertDivider = Instance.new("Frame")
PadVertDivider.Parent = PadBody
PadVertDivider.BackgroundColor3 = Palette.Surface
PadVertDivider.BackgroundTransparency = 0.91
PadVertDivider.BorderSizePixel = 0
PadVertDivider.Position = UDim2.fromOffset(158, 14)
PadVertDivider.Size = UDim2.fromOffset(1, 130)

local function setPadButtonVisual(dirKey, pressed)
	local vis = padButtonVisuals[dirKey]
	if not vis then
		return
	end
	TweenService:Create(vis.Button, TweenInfo.new(0.08), {
		BackgroundColor3 = pressed and vis.Accent or Palette.Surface,
		BackgroundTransparency = pressed and 0.35 or 0.9,
	}):Play()
	TweenService:Create(vis.Stroke, TweenInfo.new(0.08), {
		Color = pressed and vis.Accent or Palette.Surface,
		Transparency = pressed and 0.12 or 0.86,
	}):Play()
	vis.Arrow.TextColor3 = pressed and Color3.new(1, 1, 1) or Palette.TextPrimary
	vis.Sub.TextColor3 = pressed and Color3.new(1, 1, 1) or Palette.TextMuted
end

local function releasePadInput(input)
	local dirKey = activePadInputs[input]
	if not dirKey then
		return
	end
	activePadInputs[input] = nil
	padCounts[dirKey] = math.max(0, (padCounts[dirKey] or 0) - 1)
	if padCounts[dirKey] == 0 then
		setPadButtonVisual(dirKey, false)
	end
end

local function clearAllPadInputs()
	table.clear(activePadInputs)
	for dirKey in pairs(padCounts) do
		padCounts[dirKey] = 0
		setPadButtonVisual(dirKey, false)
	end
end

trackConn(UserInputService.InputEnded:Connect(function(input)
	if activePadInputs[input] then
		releasePadInput(input)
	end
end))

local function createDirectionButton(dirKey, arrowText, labelText, posX, posY, width, height, accentColor)
	local btn = Instance.new("TextButton")
	btn.Name = "Dir_" .. dirKey
	btn.Parent = PadBody
	btn.BackgroundColor3 = Palette.Surface
	btn.BackgroundTransparency = 0.9
	btn.BorderSizePixel = 0
	btn.Position = UDim2.fromOffset(posX, posY)
	btn.Size = UDim2.fromOffset(width, height)
	btn.Text = ""
	btn.AutoButtonColor = false
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 9)

	local stroke = Instance.new("UIStroke")
	stroke.Color = Palette.Surface
	stroke.Transparency = 0.86
	stroke.Thickness = 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = btn

	local arrow = Instance.new("TextLabel")
	arrow.Parent = btn
	arrow.BackgroundTransparency = 1
	arrow.Position = UDim2.new(0, 0, 0.5, -15)
	arrow.Size = UDim2.new(1, 0, 0, 16)
	arrow.Font = Enum.Font.GothamBold
	arrow.Text = arrowText
	arrow.TextColor3 = Palette.TextPrimary
	arrow.TextSize = 13

	local sub = Instance.new("TextLabel")
	sub.Parent = btn
	sub.BackgroundTransparency = 1
	sub.Position = UDim2.new(0, 0, 0.5, 2)
	sub.Size = UDim2.new(1, 0, 0, 13)
	sub.Font = Enum.Font.GothamMedium
	sub.Text = labelText
	sub.TextColor3 = Palette.TextMuted
	sub.TextSize = 10

	padButtonVisuals[dirKey] = {
		Button = btn,
		Stroke = stroke,
		Arrow = arrow,
		Sub = sub,
		Accent = accentColor,
	}

	btn.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		if activePadInputs[input] then
			return
		end
		activePadInputs[input] = dirKey
		padCounts[dirKey] = (padCounts[dirKey] or 0) + 1
		setPadButtonVisual(dirKey, true)

		local endConn
		endConn = input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
				releasePadInput(input)
				if endConn then
					endConn:Disconnect()
				end
			end
		end)
	end)

	return btn
end

-- 十字方向键（前 / 后 / 左 / 右）
createDirectionButton("F", "▲", "前", 58, 9, 44, 44, Palette.Sky)
createDirectionButton("L", "◀", "左", 10, 57, 44, 44, Palette.Sky)
createDirectionButton("R", "▶", "右", 106, 57, 44, 44, Palette.Sky)
createDirectionButton("B", "▼", "后", 58, 105, 44, 44, Palette.Sky)

-- 垂直高度键（上升 / 下降）
createDirectionButton("U", "▲", "上升", 167, 9, 47, 66, Palette.Emerald)
createDirectionButton("D", "▼", "下降", 167, 83, 47, 66, Palette.Violet)

local padPositioned = false
local function setPadVisible(show)
	padVisible = show
	if not show then
		clearAllPadInputs()
		PadFrame.Visible = false
	else
		local padVecSize = Vector2.new(PAD_SIZE.X.Offset, PAD_SIZE.Y.Offset)
		if not padPositioned then
			padPositioned = true
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
			local nx, ny = clampToViewport(vp.X - padVecSize.X - 18, vp.Y - padVecSize.Y - 18, padVecSize)
			PadFrame.Position = UDim2.fromOffset(nx, ny)
		end
		PadFrame.Visible = true
	end
end

-- 绑定悬浮方向面板拖动（锁定时禁用）
local function canDragPad()
	return not padLocked
end
attachDrag(PadFrame, PadFrame, canDragPad)
attachDrag(PadHeader, PadFrame, canDragPad)
attachDrag(PadBody, PadFrame, canDragPad)
attachDrag(CenterHub, PadFrame, canDragPad)

-- ============================================================
-- 主面板功能开关与速度控制
-- ============================================================

local vflySwitch
vflySwitch = createSwitchRow(1, "飞车模式", Palette.Emerald, false, function(on)
	if on then
		local ok = startFly()
		if not ok then
			vflySwitch.SetState(false)
		end
	else
		stopFly()
	end
end)

local noclipSwitch = createSwitchRow(2, "载具穿墙", Palette.Sky, false, function(on)
	setNoclip(on)
end)

-- 单个开关控制全部方向按钮（前/后/左/右/上升/下降）的显示与启用
local padSwitch = createSwitchRow(3, "方向按键", Palette.Violet, false, function(on)
	setPadVisible(on)
end)

-- 飞行速度调节行
local SpeedRow = Instance.new("Frame")
SpeedRow.LayoutOrder = 4
SpeedRow.Parent = Content
SpeedRow.BackgroundColor3 = Palette.Surface
SpeedRow.BackgroundTransparency = 0.95
SpeedRow.BorderSizePixel = 0
SpeedRow.Size = UDim2.new(1, 0, 0, 34)
Instance.new("UICorner", SpeedRow).CornerRadius = UDim.new(0, 8)

local SpeedRowStroke = Instance.new("UIStroke")
SpeedRowStroke.Color = Palette.Surface
SpeedRowStroke.Transparency = 0.93
SpeedRowStroke.Thickness = 1
SpeedRowStroke.Parent = SpeedRow

local SpeedLabel = Instance.new("TextLabel")
SpeedLabel.Parent = SpeedRow
SpeedLabel.BackgroundTransparency = 1
SpeedLabel.Position = UDim2.new(0, 10, 0, 0)
SpeedLabel.Size = UDim2.new(0, 62, 1, 0)
SpeedLabel.Font = Enum.Font.GothamMedium
SpeedLabel.Text = "飞行速度"
SpeedLabel.TextColor3 = Palette.TextPrimary
SpeedLabel.TextSize = 12
SpeedLabel.TextXAlignment = Enum.TextXAlignment.Left

local SpeedInput = Instance.new("TextBox")
SpeedInput.Parent = SpeedRow
SpeedInput.BackgroundColor3 = Color3.new(0, 0, 0)
SpeedInput.BackgroundTransparency = 0.68
SpeedInput.BorderSizePixel = 0
SpeedInput.Position = UDim2.new(1, -74, 0.5, -10)
SpeedInput.Size = UDim2.fromOffset(40, 20)
SpeedInput.Font = Enum.Font.GothamBold
SpeedInput.Text = formatSpeed(flySpeed)
SpeedInput.TextColor3 = Palette.Sky
SpeedInput.TextSize = 12
SpeedInput.ClearTextOnFocus = false
Instance.new("UICorner", SpeedInput).CornerRadius = UDim.new(0, 5)

-- 快捷速度预设条
local PresetBar = Instance.new("Frame")
PresetBar.LayoutOrder = 5
PresetBar.Parent = Content
PresetBar.BackgroundTransparency = 1
PresetBar.Size = UDim2.new(1, 0, 0, 24)

local PresetLayout = Instance.new("UIListLayout")
PresetLayout.FillDirection = Enum.FillDirection.Horizontal
PresetLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
PresetLayout.Padding = UDim.new(0, 5)
PresetLayout.Parent = PresetBar

local PRESET_VALUES = { 0.5, 1, 2, 5 }
local presetButtons = {}

local function refreshPresetHighlight()
	for val, btn in pairs(presetButtons) do
		local active = math.abs(flySpeed - val) < 0.01
		TweenService:Create(btn, TweenInfo.new(0.14), {
			BackgroundColor3 = active and Palette.Sky or Palette.Surface,
			BackgroundTransparency = active and 0.72 or 0.94,
			TextColor3 = active and Palette.TextPrimary or Palette.TextMuted,
		}):Play()
	end
end

local function updateSpeed(val)
	local num = tonumber(val)
	if num then
		flySpeed = math.clamp(math.floor(num * 10 + 0.5) / 10, MIN_SPEED, MAX_SPEED)
	end
	local formatted = formatSpeed(flySpeed)
	SpeedInput.Text = formatted
	CenterSpeedLabel.Text = formatted .. "x"
	refreshPresetHighlight()
end

for _, presetVal in ipairs(PRESET_VALUES) do
	local pBtn = Instance.new("TextButton")
	pBtn.Parent = PresetBar
	pBtn.BackgroundColor3 = Palette.Surface
	pBtn.BackgroundTransparency = 0.94
	pBtn.BorderSizePixel = 0
	pBtn.Size = UDim2.new(0.25, -4, 1, 0)
	pBtn.Font = Enum.Font.GothamBold
	pBtn.Text = formatSpeed(presetVal) .. "x"
	pBtn.TextColor3 = Palette.TextMuted
	pBtn.TextSize = 11
	pBtn.AutoButtonColor = false
	Instance.new("UICorner", pBtn).CornerRadius = UDim.new(0, 6)

	pBtn.MouseButton1Click:Connect(function()
		if justDragged then
			return
		end
		updateSpeed(presetVal)
	end)
	presetButtons[presetVal] = pBtn
end
refreshPresetHighlight()

-- 支持长按连续加减的速度按钮
local function createStepperBtn(txt, offsetX, stepDir)
	local btn = Instance.new("TextButton")
	btn.Parent = SpeedRow
	btn.BackgroundColor3 = Palette.Surface
	btn.BackgroundTransparency = 0.9
	btn.BorderSizePixel = 0
	btn.Position = UDim2.new(1, offsetX, 0.5, -10)
	btn.Size = UDim2.fromOffset(22, 20)
	btn.Font = Enum.Font.GothamBold
	btn.Text = txt
	btn.TextColor3 = Palette.TextPrimary
	btn.TextSize = 13
	btn.AutoButtonColor = false
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 5)

	btn.MouseEnter:Connect(function()
		TweenService:Create(btn, TweenInfo.new(0.14), { BackgroundTransparency = 0.8 }):Play()
	end)
	btn.MouseLeave:Connect(function()
		TweenService:Create(btn, TweenInfo.new(0.14), { BackgroundTransparency = 0.9 }):Play()
	end)

	local holdToken = 0
	local function applyStep()
		local delta = (flySpeed < 1 or (flySpeed == 1 and stepDir < 0)) and 0.1 or 0.5
		updateSpeed(flySpeed + stepDir * delta)
	end

	btn.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		holdToken += 1
		local myToken = holdToken
		applyStep()

		local endConn
		endConn = input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
				holdToken += 1
				if endConn then
					endConn:Disconnect()
				end
			end
		end)

		task.spawn(function()
			task.wait(0.36)
			while holdToken == myToken and ScreenGui.Parent do
				applyStep()
				task.wait(0.08)
			end
		end)
	end)

	return btn
end

createStepperBtn("-", -100, -1)
createStepperBtn("+", -30, 1)

SpeedInput.FocusLost:Connect(function()
	updateSpeed(SpeedInput.Text)
end)

-- ============================================================
-- 状态指示同步、折叠/关闭与清理
-- ============================================================

updateStatusIndicators = function()
	local dotCol = Palette.TextMuted
	if isFlying then
		dotCol = Palette.Emerald
	elseif noclipEnabled then
		dotCol = Palette.Sky
	elseif padVisible then
		dotCol = Palette.Violet
	end

	TweenService:Create(StatusDot, TweenInfo.new(0.18), { BackgroundColor3 = dotCol }):Play()
	TweenService:Create(PadDot, TweenInfo.new(0.18), {
		BackgroundColor3 = isFlying and Palette.Emerald or Palette.TextMuted,
	}):Play()

	if isFlying then
		PadTitle.Text = "方向控制 · 运行中"
		PadTitle.TextColor3 = Palette.TextPrimary
	else
		PadTitle.Text = "方向控制 · 待机"
		PadTitle.TextColor3 = Palette.TextMuted
	end
end

local minimized = false
local animId = 0

MinBtn.MouseButton1Click:Connect(function()
	minimized = not minimized
	animId += 1
	local currentId = animId

	if minimized then
		Content.Visible = false
		Divider.Visible = false
		TitleLabel.Text = "VFly"
		MinBtn.Text = "+"
		TweenService:Create(Main, TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = COLLAPSED_SIZE,
		}):Play()
	else
		TitleLabel.Text = "VFly 飞车"
		MinBtn.Text = "—"
		local tw = TweenService:Create(Main, TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = EXPANDED_SIZE,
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

local function cleanupAll()
	stopFly()
	setNoclip(false)
	clearAllPadInputs()
	for _, conn in ipairs(connections) do
		pcall(function() conn:Disconnect() end)
	end
	table.clear(connections)
	if ScreenGui and ScreenGui.Parent then
		pcall(function() ScreenGui:Destroy() end)
	end
	if GlobalEnv.__VFLY_PRO_CLEANUP == cleanupAll then
		GlobalEnv.__VFLY_PRO_CLEANUP = nil
	end
end

GlobalEnv.__VFLY_PRO_CLEANUP = cleanupAll

CloseBtn.MouseButton1Click:Connect(function()
	cleanupAll()
end)

-- 角色重生时自动复位飞车状态
trackConn(LocalPlayer.CharacterAdded:Connect(function()
	stopFly()
	clearAllPadInputs()
	vflySwitch.SetState(false)
	updateStatusIndicators()
end))

-- 绑定主面板拖动（顶栏、空白处、功能行、预设按钮都能拖）
attachDrag(Main, Main)
attachDrag(Header, Main)
attachDrag(Content, Main)
for _, obj in ipairs(Content:GetDescendants()) do
	if obj:IsA("TextButton") and not BLOCK_TEXT[obj.Text] then
		attachDrag(obj, Main)
	end
end
updateStatusIndicators()
