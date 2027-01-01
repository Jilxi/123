local WindUI = loadstring(game:HttpGet("https://github.com/Footagesus/WindUI/releases/latest/download/main.lua"))()

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local LocalPlayer = Players.LocalPlayer

local CONFIG = getgenv()
CONFIG.AutoAttack = false
CONFIG.FireRate = 0.06
CONFIG.MaxDistance = 500
CONFIG.BlockAntiCheatReports = true

local TargetGuns = {
	"PPSH-41",
	"Thompson M1A1",
	"Luger",
	"Type-100",
	"M1911",
	"MP-40",
}

local function getGun()
	local char = LocalPlayer.Character
	if char then
		for _, gunName in ipairs(TargetGuns) do
			local gun = char:FindFirstChild(gunName)
			if gun then
				return gun
			end
		end
	end

	local backpack = LocalPlayer:FindFirstChild("Backpack")
	if backpack then
		for _, gunName in ipairs(TargetGuns) do
			local gun = backpack:FindFirstChild(gunName)
			if gun then
				return gun
			end
		end
	end

	return nil
end

local function autoReload(gun)
	local gunServer = gun:FindFirstChild("GunServer")
	local changeMag = gunServer and gunServer:FindFirstChild("ChangeMagAndAmmo")
	if changeMag then
		changeMag:FireServer(1, 23, 22)
	end
end

local function getNearestTarget()
	local char = LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then
		return nil
	end

	local myPos = root.Position
	local best, bestDist = nil, CONFIG.MaxDistance or 500

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LocalPlayer and player.Character then
			local tChar = player.Character
			local head = tChar:FindFirstChild("Head")
			local hum = tChar:FindFirstChild("Humanoid")
			if head and hum and hum.Health > 0 then
				local dist = (head.Position - myPos).Magnitude
				if dist <= bestDist then
					bestDist = dist
					best = { Head = head, Distance = dist }
				end
			end
		end
	end

	return best
end

local function newBulletId()
	return string.format("30,12|Bullet_{%08x-0000-0000-0000-000000000000}", math.random(0, 0x7FFFFFFF))
end

local function renderRippleTracer(fromPos, toPos)
	local distance = (toPos - fromPos).Magnitude
	if distance < 1 then
		return
	end

	local tracer = Instance.new("Part")
	tracer.Anchored = true
	tracer.CanCollide = false
	tracer.Material = Enum.Material.Neon
	tracer.Color = Color3.fromRGB(0, 240, 255)
	tracer.Size = Vector3.new(0.15, 0.15, distance)
	tracer.CFrame = CFrame.lookAt(fromPos:Lerp(toPos, 0.5), toPos)
	tracer.Parent = workspace

	TweenService:Create(tracer, TweenInfo.new(0.2), {
		Size = Vector3.new(0, 0, distance),
		Transparency = 1,
	}):Play()
	Debris:AddItem(tracer, 0.25)

	local ring = Instance.new("Part")
	ring.Anchored = true
	ring.CanCollide = false
	ring.Shape = Enum.PartType.Cylinder
	ring.Material = Enum.Material.Neon
	ring.Color = Color3.fromRGB(0, 255, 170)
	ring.Size = Vector3.new(0.05, 0.2, 0.2)
	ring.CFrame = CFrame.lookAt(toPos, toPos + Vector3.new(0, 1, 0)) * CFrame.Angles(0, 0, math.pi / 2)
	ring.Parent = workspace

	TweenService:Create(ring, TweenInfo.new(0.3, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.01, 6, 6),
		Transparency = 1,
	}):Play()
	Debris:AddItem(ring, 0.35)
end

local Remotes = ReplicatedStorage:WaitForChild("Remotes", 30)
local InflictTarget = Remotes and Remotes:WaitForChild("InflictTarget", 30)
local VisualizeBullet = Remotes and Remotes:WaitForChild("VisualizeBullet", 30)

local bypassState = "idle"

local function installAntiCheatHook()
	if bypassState ~= "idle" then
		return bypassState
	end

	local ac = Remotes and Remotes:FindFirstChild("AntiCheat")
	local notification = ac and ac:FindFirstChild("Notification")
	if not notification then
		return "waiting"
	end

	local oldNamecall
	local ok = pcall(function()
		oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
			if self == notification and getnamecallmethod() == "FireServer" then
				local kind = ...
				if kind == "Report" and CONFIG.BlockAntiCheatReports then
					return
				end
			end
			return oldNamecall(self, ...)
		end)
	end)

	if ok then
		bypassState = "hooked"
		return bypassState
	end

	bypassState = "fallback"
	task.spawn(function()
		while true do
			local char = LocalPlayer.Character
			if char then
				for _, d in ipairs(char:GetDescendants()) do
					if d:IsA("LocalScript") then
						pcall(d.Destroy, d)
					end
				end
			end
			pcall(function()
				notification:FireServer("HB")
			end)
			task.wait(4)
		end
	end)
	return bypassState
end

if installAntiCheatHook() == "waiting" then
	task.spawn(function()
		for _ = 1, 30 do
			task.wait(1)
			if installAntiCheatHook() ~= "waiting" then
				break
			end
		end
		if bypassState == "idle" then
			bypassState = "failed"
		end
	end)
end

local shotCount = 0

local function tryShoot()
	if not (InflictTarget and VisualizeBullet) then
		return
	end

	local gun = getGun()
	if not gun then
		return
	end

	local target = getNearestTarget()
	if not target then
		return
	end

	local handle = gun:FindFirstChild("Handle")
	local muzzle = handle and handle:FindFirstChild("GunMuzzlePoint1")
	if not (handle and muzzle) then
		return
	end

	local firePoint = handle:FindFirstChild("GunFirePoint1") or handle
	local startPos = muzzle.Position
	local endPos = target.Head.Position
	local bulletId = newBulletId()

	renderRippleTracer(startPos, endPos)

	InflictTarget:FireServer(
		"Gun",
		gun,
		target.Head,
		{
			{
				ChargeLevel = 0,
				ClientHitSize = vector.create(2, 1, 1),
				Distance = target.Distance,
				ModuleName = "1",
				BulletId = bulletId,
			},
			{ ChargeLevel = false, ClientHitSize = false, Distance = false, ModuleName = false, BulletId = true },
		}
	)

	local dir = (endPos - startPos).Unit
	VisualizeBullet:FireServer(
		gun,
		handle,
		{ { { vector.create(dir.X, dir.Y, dir.Z), bulletId } }, { false } },
		firePoint,
		muzzle,
		{
			{ ModuleName = "1", ChargeLevel = 0, MousePosition = vector.create(endPos.X, endPos.Y, endPos.Z) },
			{ ModuleName = false, ChargeLevel = false, MousePosition = false },
		}
	)

	shotCount = shotCount + 1
	if shotCount % 15 == 0 then
		autoReload(gun)
	end
end

local lastError
task.spawn(function()
	while true do
		if CONFIG.AutoAttack then
			local ok, err = pcall(tryShoot)
			if not ok and err ~= lastError then
				lastError = err
			end
			task.wait(math.max(0.01, CONFIG.FireRate or 0.06))
		else
			task.wait(0.1)
		end
	end
end)

local Window = WindUI:CreateWindow({
	Title = "Tailor Hub",
	Icon = "crosshair",
	Author = "Combat Control",
	Folder = "TailorHub",
	Size = UDim2.fromOffset(560, 430),
	Transparent = true,
	Theme = "Dark",
	HasOutline = true,
})

local CombatTab = Window:Tab({ Title = "明目张胆", Icon = "swords" })

CombatTab:Toggle({
	Title = "Ragebot",
	Desc = "自动锁定最近的敌人并开火",
	Value = CONFIG.AutoAttack,
	Callback = function(state)
		CONFIG.AutoAttack = state
		if state then
			WindUI:Notify({
				Title = "提示",
				Content = "已开启",
				Duration = 3,
			})
		end
	end,
})

CombatTab:Slider({
	Title = "最大攻击距离",
	Value = {
		Min = 50,
		Max = 5000,
		Default = 500,
	},
	Callback = function(val)
		CONFIG.MaxDistance = val
	end,
})

CombatTab:Slider({
	Title = "攻击间隔时间",
	Value = {
		Min = 0.01,
		Max = 0.3,
		Default = 0.06,
	},
	Callback = function(val)
		CONFIG.FireRate = val
	end,
})

CombatTab:Paragraph({
	Title = "兼容武器列表",
	Desc = "• " .. table.concat(TargetGuns, "\n• ") .. "\n",
})

Window:SelectTab(1)

return bypassState
