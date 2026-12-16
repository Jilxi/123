-- open src
local cloneref = cloneref or function(obj) return obj end

local Players = cloneref(game:GetService("Players"))
local RunService = cloneref(game:GetService("RunService"))
local Workspace = cloneref(game:GetService("Workspace"))
local Lighting = cloneref(game:GetService("Lighting"))
local UserInputService = cloneref(game:GetService("UserInputService"))
local VirtualInputManager = cloneref(game:GetService("VirtualInputManager"))
local CoreGui = cloneref(game:GetService("CoreGui"))

local LocalPlayer = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

local BaddiesFolder = Workspace:WaitForChild("Baddies")
local InteractFolder = Workspace:WaitForChild("Interact")

local WindUI = loadstring(game:HttpGet("https://github.com/Footagesus/WindUI/releases/latest/download/main.lua"))()

local FacilityList = {
    { Key = "Juggernog",            Label = "厚血饮料 (Juggernog)",      Color = Color3.fromRGB(248, 113, 113) },
    { Key = "Speed Cola",           Label = "快手饮料 (Speed Cola)",     Color = Color3.fromRGB(74, 222, 128) },
    { Key = "Quick Revive",         Label = "快救饮料 (Quick Revive)",   Color = Color3.fromRGB(96, 165, 250) },
    { Key = "Double Tap Root Beer", Label = "双倍射速 (Double Tap)",     Color = Color3.fromRGB(251, 146, 60) },
    { Key = "Mule Kick",            Label = "三枪饮料 (Mule Kick)",      Color = Color3.fromRGB(52, 211, 153) },
    { Key = "MysteryBox",           Label = "神秘箱 (Mystery Box)",      Color = Color3.fromRGB(250, 204, 21) },
    { Key = "Pack-a-Punch",         Label = "武器强化机 (Pack-a-Punch)", Color = Color3.fromRGB(192, 132, 252) },
    { Key = "PowerSwitch",          Label = "总电源开关 (PowerSwitch)",  Color = Color3.fromRGB(56, 189, 248) },
}

local FacilityByKey = {}
local FacilityLabelToKey = {}
local FacilityLabels = {}
for _, info in ipairs(FacilityList) do
    FacilityByKey[info.Key] = info
    FacilityLabelToKey[info.Label] = info.Key
    table.insert(FacilityLabels, info.Label)
end

local State = {
    Aimbot = false,
    AimbotWallCheck = true,
    AimbotAutoFire = false,
    AimbotFOV = 150,
    AimbotSmooth = 0.25,
    AimbotPart = "Head",
    ShowFOV = false,

    InfAmmo = false,
    InfReserve = false,
    RapidFire = false,
    RapidFireRPM = 1800,
    NoSpread = false,

    ZombieESP = false,
    FacilityESP = {
        ["Juggernog"] = false,
        ["Speed Cola"] = false,
        ["Quick Revive"] = false,
        ["Double Tap Root Beer"] = false,
        ["Mule Kick"] = false,
        ["MysteryBox"] = false,
        ["Pack-a-Punch"] = false,
        ["PowerSwitch"] = false,
    },
    ThirdPerson = false,
    ThirdPersonDist = 10,
    CustomFOVEnabled = false,
    CustomFOVValue = 90,

    StatusHUD = false,
    StatusHUDLocked = false,
    AutoBarricade = false,
    BarricadeRange = 18,

    WalkSpeedEnabled = false,
    WalkSpeedValue = 24,
    JumpPowerEnabled = false,
    JumpPowerValue = 55,
    InfJump = false,
    Noclip = false,
    NoInvisibleWalls = false,
    NoFogTint = false,
    Fullbright = false,
}

local Connections = {}
local OriginalWalls = setmetatable({}, { __mode = "k" })
local ZombieESPObjects = setmetatable({}, { __mode = "k" })
local FacilityESPObjects = {}
local CachedWeaponTables = {}
local OriginalWeaponStats = setmetatable({}, { __mode = "k" })
local SavedCFrame = nil

local OriginalLighting = {
    Brightness = Lighting.Brightness,
    ClockTime = Lighting.ClockTime,
    FogEnd = Lighting.FogEnd,
    GlobalShadows = Lighting.GlobalShadows,
}

local function DisconnectKey(key)
    local conn = Connections[key]
    if not conn then return end
    if typeof(conn) == "table" then
        for _, c in pairs(conn) do
            if c and c.Disconnect then
                c:Disconnect()
            end
        end
    elseif conn.Disconnect then
        conn:Disconnect()
    end
    Connections[key] = nil
end

local SharedRayParams = RaycastParams.new()
SharedRayParams.FilterType = Enum.RaycastFilterType.Exclude
SharedRayParams.IgnoreWater = true

local function RefreshRayIgnoreList()
    local ignoreList = { Workspace.CurrentCamera, BaddiesFolder }
    if LocalPlayer.Character then
        table.insert(ignoreList, LocalPlayer.Character)
    end
    local ignoreFolder = Workspace:FindFirstChild("Ignore")
    if ignoreFolder then
        table.insert(ignoreList, ignoreFolder)
    end
    SharedRayParams.FilterDescendantsInstances = ignoreList
end

local function IsPartVisible(targetPart, targetModel, origin)
    local direction = targetPart.Position - origin
    local result = Workspace:Raycast(origin, direction, SharedRayParams)
    if not result then
        return true
    end
    return targetModel ~= nil and result.Instance:IsDescendantOf(targetModel)
end

local function GetClosestZombieInFOV(preferredPart, useWallCheck)
    local cam = Workspace.CurrentCamera
    if not cam then return nil end

    local vp = cam.ViewportSize
    local centerX, centerY = vp.X * 0.5, vp.Y * 0.5
    local origin = cam.CFrame.Position
    local shortestDist = State.AimbotFOV
    local bestTarget = nil

    if useWallCheck then
        RefreshRayIgnoreList()
    end

    for _, zombie in ipairs(BaddiesFolder:GetChildren()) do
        local hum = zombie:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health > 0 then
            local targetPart = zombie:FindFirstChild(preferredPart)
                or zombie:FindFirstChild("Head")
                or zombie:FindFirstChild("Torso")
                or zombie:FindFirstChild("HumanoidRootPart")

            if targetPart then
                local screenPos, onScreen = cam:WorldToViewportPoint(targetPart.Position)
                if onScreen and screenPos.Z > 0 then
                    local dx = screenPos.X - centerX
                    local dy = screenPos.Y - centerY
                    local dist = math.sqrt(dx * dx + dy * dy)
                    if dist <= shortestDist then
                        if not useWallCheck or IsPartVisible(targetPart, zombie, origin) then
                            shortestDist = dist
                            bestTarget = targetPart
                        end
                    end
                end
            end
        end
    end

    return bestTarget
end

local function TriggerWeaponFire()
    local char = LocalPlayer.Character
    if not char then return end

    local firedViaEnv = false
    if type(getsenv) == "function" then
        local serverScript = char:FindFirstChild("ServerScript")
        local wepScript = serverScript and serverScript:FindFirstChild("WeaponScript")
        if wepScript then
            local ok, env = pcall(getsenv, wepScript)
            if ok and type(env) == "table" then
                local fireFn = rawget(env, "Fire") or rawget(env, "Shoot") or rawget(env, "PrimaryFire")
                if type(fireFn) == "function" then
                    pcall(fireFn)
                    firedViaEnv = true
                end
            end
        end
    end

    local cam = Workspace.CurrentCamera
    if not firedViaEnv and cam then
        local vp = cam.ViewportSize
        local cx, cy = vp.X * 0.5, vp.Y * 0.5
        pcall(function()
            VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 1)
            task.defer(function()
                VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 1)
            end)
        end)
    end
end

local Window = WindUI:CreateWindow({
    Title = "Project Lazarus",
    Icon = "crosshair",
    Author = "Tailor Hub",
    Folder = "ProjectLazarus_WindUI",
    Size = UDim2.fromOffset(560, 450),
    Transparent = true,
    Theme = "Dark",
    SideBarWidth = 175,
    HasOutline = true,
})

Window:EditOpenButton({
    Title = "Lazarus",
    Icon = "crosshair",
    CornerRadius = UDim.new(0, 14),
    StrokeThickness = 2,
    Color = ColorSequence.new(
        Color3.fromHex("#0F172A"),
        Color3.fromHex("#38BDF8")
    ),
    Draggable = true,
})

local Tabs = {
    CombatTab   = Window:Tab({ Title = "战斗辅助", Icon = "crosshair", Desc = "僵尸自瞄与墙体检测" }),
    WeaponTab   = Window:Tab({ Title = "武器修改", Icon = "zap", Desc = "无限子弹、无限备弹、超快射速与无扩散" }),
    VisualTab   = Window:Tab({ Title = "透视视觉", Icon = "eye", Desc = "僵尸与独立设施透视、第三人称与视野" }),
    InteractTab = Window:Tab({ Title = "交互与自动", Icon = "wrench", Desc = "战局悬浮监控、自动修窗与设施传送" }),
    PlayerTab   = Window:Tab({ Title = "角色与环境", Icon = "user", Desc = "移速跳跃、穿墙、空气墙与环境优化" }),
}

Tabs.CombatTab:Section({ Title = "自动瞄准 (Aimbot)" })

local FOVCircle
local hasDrawing = pcall(function()
    FOVCircle = Drawing.new("Circle")
    FOVCircle.Thickness = 1.5
    FOVCircle.NumSides = 64
    FOVCircle.Radius = State.AimbotFOV
    FOVCircle.Filled = false
    FOVCircle.Color = Color3.fromRGB(56, 189, 248)
    FOVCircle.Transparency = 0.85
    FOVCircle.Visible = false
end)

local function SyncFOVCircle()
    if not (hasDrawing and FOVCircle) then return end
    FOVCircle.Visible = State.ShowFOV
    FOVCircle.Radius = State.AimbotFOV
    local cam = Workspace.CurrentCamera
    if cam and State.ShowFOV then
        local vp = cam.ViewportSize
        FOVCircle.Position = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    end
end

local lastAutoFireTick = 0
local function UpdateAimbotLoop()
    DisconnectKey("AimbotLoop")
    DisconnectKey("FOVViewportConn")
    SyncFOVCircle()

    if not State.Aimbot then
        if State.ShowFOV and Workspace.CurrentCamera then
            Connections.FOVViewportConn = Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(SyncFOVCircle)
        end
        return
    end

    Connections.AimbotLoop = RunService.RenderStepped:Connect(function()
        local cam = Workspace.CurrentCamera
        if not cam then return end

        if hasDrawing and FOVCircle and State.ShowFOV then
            local vp = cam.ViewportSize
            FOVCircle.Position = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
            FOVCircle.Radius = State.AimbotFOV
        end

        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health > 0 then
            local target = GetClosestZombieInFOV(State.AimbotPart, State.AimbotWallCheck)
            if target then
                local camPos = cam.CFrame.Position
                local goalCFrame = CFrame.lookAt(camPos, target.Position)
                cam.CFrame = cam.CFrame:Lerp(goalCFrame, math.clamp(State.AimbotSmooth, 0.05, 1))

                if State.AimbotAutoFire and (tick() - lastAutoFireTick) >= 0.08 then
                    lastAutoFireTick = tick()
                    TriggerWeaponFire()
                end
            end
        end
    end)
end

Tabs.CombatTab:Toggle({
    Title = "启用僵尸自瞄",
    Desc = "自动锁定 FOV 范围内的僵尸",
    Value = false,
    Callback = function(state)
        State.Aimbot = state
        UpdateAimbotLoop()
    end
})

Tabs.CombatTab:Toggle({
    Title = "自瞄墙体检测 (Wall Check)",
    Desc = "跳过墙壁与未开启门障后方的僵尸",
    Value = true,
    Callback = function(state)
        State.AimbotWallCheck = state
    end
})

Tabs.CombatTab:Toggle({
    Title = "锁定自动开火 (移动端推荐)",
    Desc = "自瞄锁定目标后自动触发射击，无需手动按开火键",
    Value = false,
    Callback = function(state)
        State.AimbotAutoFire = state
    end
})

Tabs.CombatTab:Toggle({
    Title = "显示 FOV 范围圈",
    Value = false,
    Callback = function(state)
        State.ShowFOV = state
        UpdateAimbotLoop()
    end
})

Tabs.CombatTab:Dropdown({
    Title = "自瞄锁定部位",
    Values = { "Head", "Torso", "HumanoidRootPart" },
    Value = "Head",
    Callback = function(option)
        State.AimbotPart = option
    end
})

Tabs.CombatTab:Slider({
    Title = "自瞄 FOV 半径",
    Value = { Min = 40, Max = 450, Default = 150 },
    Callback = function(value)
        State.AimbotFOV = value
        SyncFOVCircle()
    end
})

Tabs.CombatTab:Slider({
    Title = "自瞄平滑度",
    Value = { Min = 5, Max = 100, Default = 25 },
    Callback = function(value)
        State.AimbotSmooth = value / 100
    end
})

Tabs.WeaponTab:Section({ Title = "弹药与射速控制" })

local SpreadKeys = {
    "Spread", "MinSpread", "MaxSpread", "BaseSpread",
    "HipSpread", "AimSpread", "ADSSpread", "ScopeSpread",
    "MoveSpread", "WalkSpread", "RunSpread", "JumpSpread", "CrouchSpread",
    "SpreadIncrease", "SpreadPerShot", "Bloom", "SpreadBloom",
    "CurrentSpread", "CurSpread", "CrosshairSpread",
}

local function IsAnyWeaponModActive()
    return State.InfAmmo
        or State.InfReserve
        or State.RapidFire
        or State.NoSpread
end

local function ZeroSpreadValue(val)
    local t = typeof(val)
    if t == "number" then
        return 0
    elseif t == "Vector3" then
        return Vector3.zero
    elseif t == "Vector2" then
        return Vector2.new(0, 0)
    end
    return nil
end

local function BackupAndZeroSpread(tbl, backupStore)
    for _, key in ipairs(SpreadKeys) do
        local cur = rawget(tbl, key)
        if cur ~= nil then
            if type(cur) == "table" then
                if not backupStore[key] then
                    local subBackup = {}
                    for sk, sv in pairs(cur) do
                        if ZeroSpreadValue(sv) ~= nil then
                            subBackup[sk] = sv
                        end
                    end
                    backupStore[key] = subBackup
                end
                for sk, sv in pairs(cur) do
                    local z = ZeroSpreadValue(sv)
                    if z ~= nil then
                        cur[sk] = z
                    end
                end
            else
                local z = ZeroSpreadValue(cur)
                if z ~= nil then
                    if backupStore[key] == nil then
                        backupStore[key] = cur
                    end
                    tbl[key] = z
                end
            end
        end
    end
end

local function RestoreSpread(tbl, backupStore)
    if not backupStore then return end
    for key, origVal in pairs(backupStore) do
        local cur = rawget(tbl, key)
        if type(origVal) == "table" and type(cur) == "table" then
            for sk, sv in pairs(origVal) do
                cur[sk] = sv
            end
        elseif cur ~= nil then
            tbl[key] = origVal
        end
    end
    table.clear(backupStore)
end

local function RegisterWeaponTable(obj)
    if type(obj) ~= "table" or OriginalWeaponStats[obj] then return end

    local hasWeaponSignature = rawget(obj, "Ammo") ~= nil
        or rawget(obj, "Mag") ~= nil
        or rawget(obj, "Clip") ~= nil
        or rawget(obj, "MagSize") ~= nil
        or rawget(obj, "StoredAmmo") ~= nil
        or rawget(obj, "ReserveAmmo") ~= nil
        or rawget(obj, "StockAmmo") ~= nil
        or rawget(obj, "FireRate") ~= nil
        or rawget(obj, "FireTime") ~= nil
        or rawget(obj, "RPM") ~= nil
        or rawget(obj, "Spread") ~= nil
        or rawget(obj, "HipSpread") ~= nil
        or rawget(obj, "AimSpread") ~= nil

    if hasWeaponSignature then
        table.insert(CachedWeaponTables, obj)
        OriginalWeaponStats[obj] = {
            FireRate = rawget(obj, "FireRate"),
            RPM = rawget(obj, "RPM"),
            FireTime = rawget(obj, "FireTime"),
            Delay = rawget(obj, "Delay"),
            FireDelay = rawget(obj, "FireDelay"),
            Auto = rawget(obj, "Auto"),
            Automatic = rawget(obj, "Automatic"),
            Semi = rawget(obj, "Semi"),
            SpreadBackup = {},
        }
    end
end

local function InspectTableForWeapons(tbl, depth, visited)
    if type(tbl) ~= "table" or depth > 2 or visited[tbl] then return end
    visited[tbl] = true
    RegisterWeaponTable(tbl)
    for _, v in pairs(tbl) do
        if type(v) == "table" and not visited[v] then
            InspectTableForWeapons(v, depth + 1, visited)
        end
    end
end

local function ScanWeaponEnvAndUpvalues()
    if type(getsenv) ~= "function" then return end
    local char = LocalPlayer.Character
    local ss = char and char:FindFirstChild("ServerScript")
    local ws = (ss and ss:FindFirstChild("WeaponScript"))
        or (char and char:FindFirstChild("WeaponScript"))
    if not ws then return end

    local ok, env = pcall(getsenv, ws)
    if not ok or type(env) ~= "table" then return end

    local visited = {}
    local hasUpvalueApi = type(debug) == "table" and type(debug.getupvalues) == "function"

    for _, val in pairs(env) do
        if type(val) == "table" then
            InspectTableForWeapons(val, 0, visited)
        elseif type(val) == "function" and hasUpvalueApi then
            local upOk, ups = pcall(debug.getupvalues, val)
            if upOk and type(ups) == "table" then
                for _, upVal in pairs(ups) do
                    if type(upVal) == "table" then
                        InspectTableForWeapons(upVal, 0, visited)
                    end
                end
            end
        end
    end

    if State.NoSpread then
        for _, key in ipairs(SpreadKeys) do
            local v = rawget(env, key)
            if type(v) == "number" and v ~= 0 then
                rawset(env, key, 0)
            end
        end
    end
end

local lastFullScanTick = 0
local function FullScanWeaponTables(force)
    ScanWeaponEnvAndUpvalues()
    local now = tick()
    if not force and (now - lastFullScanTick) < 0.45 then
        return
    end
    lastFullScanTick = now

    if type(getgc) == "function" then
        local ok, gcList = pcall(getgc, true)
        if ok and type(gcList) == "table" then
            for _, obj in ipairs(gcList) do
                RegisterWeaponTable(obj)
            end
        end
    end
end

local function ApplyWeaponModifications()
    if #CachedWeaponTables == 0 then
        FullScanWeaponTables(true)
    end

    for i = #CachedWeaponTables, 1, -1 do
        local tbl = CachedWeaponTables[i]
        if type(tbl) ~= "table" then
            table.remove(CachedWeaponTables, i)
        else
            local orig = OriginalWeaponStats[tbl] or {}

            if State.InfAmmo then
                local maxClip = rawget(tbl, "MagSize") or rawget(tbl, "ClipSize") or rawget(tbl, "MaxClip") or 999
                if type(rawget(tbl, "Ammo")) == "number" then tbl.Ammo = maxClip end
                if type(rawget(tbl, "Mag")) == "number" then tbl.Mag = maxClip end
                if type(rawget(tbl, "Clip")) == "number" then tbl.Clip = maxClip end
                if type(rawget(tbl, "CurrentAmmo")) == "number" then tbl.CurrentAmmo = maxClip end
            end

            if State.InfReserve then
                local maxRes = rawget(tbl, "MaxAmmo") or rawget(tbl, "MaxStoredAmmo") or 9999
                if type(rawget(tbl, "StoredAmmo")) == "number" then tbl.StoredAmmo = maxRes end
                if type(rawget(tbl, "ReserveAmmo")) == "number" then tbl.ReserveAmmo = maxRes end
                if type(rawget(tbl, "Reserve")) == "number" then tbl.Reserve = maxRes end
                if type(rawget(tbl, "StockAmmo")) == "number" then tbl.StockAmmo = maxRes end
                if type(rawget(tbl, "ExtraAmmo")) == "number" then tbl.ExtraAmmo = maxRes end
                if type(rawget(tbl, "Pool")) == "number" then tbl.Pool = maxRes end
            end

            if State.RapidFire then
                local delaySec = 60 / math.max(State.RapidFireRPM, 60)
                if type(rawget(tbl, "RPM")) == "number" then tbl.RPM = State.RapidFireRPM end
                if type(rawget(tbl, "FireRate")) == "number" then
                    tbl.FireRate = (orig.FireRate and orig.FireRate > 10) and State.RapidFireRPM or delaySec
                end
                if type(rawget(tbl, "FireTime")) == "number" then tbl.FireTime = delaySec end
                if type(rawget(tbl, "Delay")) == "number" then tbl.Delay = delaySec end
                if type(rawget(tbl, "FireDelay")) == "number" then tbl.FireDelay = delaySec end
                if rawget(tbl, "Auto") ~= nil then tbl.Auto = true end
                if rawget(tbl, "Automatic") ~= nil then tbl.Automatic = true end
                if rawget(tbl, "Semi") ~= nil then tbl.Semi = false end
            else
                if orig.RPM ~= nil then tbl.RPM = orig.RPM end
                if orig.FireRate ~= nil then tbl.FireRate = orig.FireRate end
                if orig.FireTime ~= nil then tbl.FireTime = orig.FireTime end
                if orig.Delay ~= nil then tbl.Delay = orig.Delay end
                if orig.FireDelay ~= nil then tbl.FireDelay = orig.FireDelay end
                if orig.Auto ~= nil then tbl.Auto = orig.Auto end
                if orig.Automatic ~= nil then tbl.Automatic = orig.Automatic end
                if orig.Semi ~= nil then tbl.Semi = orig.Semi end
            end

            if State.NoSpread then
                BackupAndZeroSpread(tbl, orig.SpreadBackup)
            else
                RestoreSpread(tbl, orig.SpreadBackup)
            end
        end
    end
end

local function OnWeaponChangedEvent()
    if not IsAnyWeaponModActive() then return end
    task.defer(function()
        if not IsAnyWeaponModActive() then return end
        FullScanWeaponTables(false)
        ApplyWeaponModifications()
    end)
end

local WeaponLoopRunning = false
local function UpdateWeaponModLoop()
    if not IsAnyWeaponModActive() then
        ApplyWeaponModifications()
        WeaponLoopRunning = false
        DisconnectKey("WeaponHooks")
        DisconnectKey("WeaponCameraHook")
        return
    end

    FullScanWeaponTables(true)
    ApplyWeaponModifications()

    if not Connections.WeaponHooks then
        Connections.WeaponHooks = {}

        local function bindCameraViewmodelHook(cam)
            DisconnectKey("WeaponCameraHook")
            if not cam then return end
            Connections.WeaponCameraHook = cam.ChildAdded:Connect(OnWeaponChangedEvent)
        end

        bindCameraViewmodelHook(Workspace.CurrentCamera)
        table.insert(Connections.WeaponHooks, Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
            bindCameraViewmodelHook(Workspace.CurrentCamera)
        end))

        local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
        if backpack then
            table.insert(Connections.WeaponHooks, backpack.ChildAdded:Connect(OnWeaponChangedEvent))
        end

        table.insert(Connections.WeaponHooks, LocalPlayer.CharacterAdded:Connect(function()
            task.wait(1.2)
            table.clear(CachedWeaponTables)
            if IsAnyWeaponModActive() then
                FullScanWeaponTables(true)
                ApplyWeaponModifications()
                local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
                if bp and Connections.WeaponHooks then
                    table.insert(Connections.WeaponHooks, bp.ChildAdded:Connect(OnWeaponChangedEvent))
                end
            end
        end))
    end

    if WeaponLoopRunning then return end
    WeaponLoopRunning = true

    task.spawn(function()
        while IsAnyWeaponModActive() do
            ScanWeaponEnvAndUpvalues()
            ApplyWeaponModifications()
            task.wait(0.2)
        end
        WeaponLoopRunning = false
    end)
end

Tabs.WeaponTab:Toggle({
    Title = "无限子弹 (弹匣不减)",
    Desc = "锁定当前武器弹匣内子弹数量（换枪自动生效）",
    Value = false,
    Callback = function(state)
        State.InfAmmo = state
        UpdateWeaponModLoop()
    end
})

Tabs.WeaponTab:Toggle({
    Title = "无限备弹 (Reserve Ammo)",
    Desc = "锁定当前武器后备弹药上限（换枪自动生效）",
    Value = false,
    Callback = function(state)
        State.InfReserve = state
        UpdateWeaponModLoop()
    end
})

Tabs.WeaponTab:Toggle({
    Title = "超快射速 + 强制全自动",
    Desc = "大幅提升射速并将半自动武器转为全自动",
    Value = false,
    Callback = function(state)
        State.RapidFire = state
        UpdateWeaponModLoop()
    end
})

Tabs.WeaponTab:Slider({
    Title = "目标射速 (RPM)",
    Value = { Min = 600, Max = 4000, Default = 1800 },
    Callback = function(value)
        State.RapidFireRPM = value
        if State.RapidFire then
            ApplyWeaponModifications()
        end
    end
})

Tabs.WeaponTab:Toggle({
    Title = "子弹无扩散 (No Spread)",
    Desc = "锁定腰射、瞄准与移动射击散布为零",
    Value = false,
    Callback = function(state)
        State.NoSpread = state
        UpdateWeaponModLoop()
    end
})

Tabs.WeaponTab:Button({
    Title = "立即补满当前武器弹药",
    Desc = "刷新武器表并触发 LocalizeScript.AmmoRefill",
    Callback = function()
        FullScanWeaponTables(true)
        local prevAmmo, prevRes = State.InfAmmo, State.InfReserve
        State.InfAmmo = true
        State.InfReserve = true
        ApplyWeaponModifications()
        State.InfAmmo = prevAmmo
        State.InfReserve = prevRes

        local char = LocalPlayer.Character
        local locScript = char and char:FindFirstChild("LocalizeScript")
        local refill = locScript and locScript:FindFirstChild("AmmoRefill")
        if refill and refill:IsA("RemoteEvent") then
            pcall(function() refill:FireServer() end)
        end
        WindUI:Notify({ Title = "弹药补给", Content = "已补满当前持握武器弹药", Duration = 2 })
    end
})

Tabs.VisualTab:Section({ Title = "僵尸透视" })

local function CreateZombieESP(zombie)
    if not State.ZombieESP or ZombieESPObjects[zombie] then return end
    local hl = Instance.new("Highlight")
    hl.Name = "LazarusZombieHL"
    hl.FillColor = Color3.fromRGB(239, 68, 68)
    hl.OutlineColor = Color3.fromRGB(254, 202, 202)
    hl.FillTransparency = 0.65
    hl.OutlineTransparency = 0.1
    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    hl.Adornee = zombie
    hl.Parent = zombie
    ZombieESPObjects[zombie] = hl
end

local function ClearZombieESP()
    for _, hl in pairs(ZombieESPObjects) do
        if hl and hl.Parent then
            hl:Destroy()
        end
    end
    table.clear(ZombieESPObjects)
end

Tabs.VisualTab:Toggle({
    Title = "僵尸高亮透视 (Highlight)",
    Desc = "事件驱动透视全图僵尸轮廓，零每帧循环开销",
    Value = false,
    Callback = function(state)
        State.ZombieESP = state
        DisconnectKey("ZombieESPAdded")

        if state then
            for _, zombie in ipairs(BaddiesFolder:GetChildren()) do
                CreateZombieESP(zombie)
            end
            Connections.ZombieESPAdded = BaddiesFolder.ChildAdded:Connect(function(zombie)
                task.wait(0.05)
                CreateZombieESP(zombie)
            end)
        else
            ClearZombieESP()
        end
    end
})

Tabs.VisualTab:Section({ Title = "设施与饮料机独立透视" })

local function IsAnyFacilityESPEnabled()
    for _, enabled in pairs(State.FacilityESP) do
        if enabled then
            return true
        end
    end
    return false
end

local function AttachFacilityVisual(child, cfg)
    local adorneePart = child:FindFirstChild("MainPart")
        or child:FindFirstChild("Main")
        or child:FindFirstChildWhichIsA("BasePart", true)
    if not adorneePart then return end

    local bucket = FacilityESPObjects[cfg.Key]
    if not bucket then
        bucket = {}
        FacilityESPObjects[cfg.Key] = bucket
    end

    local hl = Instance.new("Highlight")
    hl.Name = "LazarusFacilityHL"
    hl.FillColor = cfg.Color
    hl.OutlineColor = Color3.new(1, 1, 1)
    hl.FillTransparency = 0.55
    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    hl.Adornee = child
    hl.Parent = child
    table.insert(bucket, hl)

    local bb = Instance.new("BillboardGui")
    bb.Name = "LazarusFacilityBB"
    bb.Size = UDim2.fromOffset(160, 34)
    bb.StudsOffset = Vector3.new(0, 3.5, 0)
    bb.AlwaysOnTop = true
    bb.Adornee = adorneePart
    bb.Parent = adorneePart

    local txt = Instance.new("TextLabel")
    txt.Size = UDim2.fromScale(1, 1)
    txt.BackgroundTransparency = 1
    txt.Text = cfg.Label
    txt.TextColor3 = cfg.Color
    txt.TextStrokeTransparency = 0.3
    txt.Font = Enum.Font.GothamBold
    txt.TextSize = 13
    txt.Parent = bb

    table.insert(bucket, bb)
end

local function ClearSingleFacilityESP(key)
    local bucket = FacilityESPObjects[key]
    if not bucket then return end
    for _, inst in ipairs(bucket) do
        if inst and inst.Parent then
            inst:Destroy()
        end
    end
    FacilityESPObjects[key] = nil
end

local function SetFacilityESP(key, enabled)
    State.FacilityESP[key] = enabled
    ClearSingleFacilityESP(key)

    if enabled then
        local cfg = FacilityByKey[key]
        if cfg then
            for _, child in ipairs(InteractFolder:GetChildren()) do
                if child.Name == key then
                    AttachFacilityVisual(child, cfg)
                end
            end
        end
        if not Connections.FacilityESPAdded then
            Connections.FacilityESPAdded = InteractFolder.ChildAdded:Connect(function(child)
                if State.FacilityESP[child.Name] then
                    task.wait(0.05)
                    local c = FacilityByKey[child.Name]
                    if c and State.FacilityESP[child.Name] then
                        AttachFacilityVisual(child, c)
                    end
                end
            end)
        end
    elseif not IsAnyFacilityESPEnabled() then
        DisconnectKey("FacilityESPAdded")
    end
end

for _, info in ipairs(FacilityList) do
    Tabs.VisualTab:Toggle({
        Title = info.Label,
        Value = false,
        Callback = function(state)
            SetFacilityESP(info.Key, state)
        end
    })
end

Tabs.VisualTab:Section({ Title = "镜头与视野控制" })

local function ApplyThirdPersonSettings()
    if State.ThirdPerson then
        LocalPlayer.CameraMode = Enum.CameraMode.Classic
        LocalPlayer.CameraMinZoomDistance = State.ThirdPersonDist
        LocalPlayer.CameraMaxZoomDistance = State.ThirdPersonDist
    else
        LocalPlayer.CameraMode = Enum.CameraMode.LockFirstPerson
        LocalPlayer.CameraMinZoomDistance = 0.5
        LocalPlayer.CameraMaxZoomDistance = 0.5
    end
end

Tabs.VisualTab:Toggle({
    Title = "第三人称视角 (Third Person)",
    Desc = "解除第一人称锁定，方便观察身后尸潮",
    Value = false,
    Callback = function(state)
        State.ThirdPerson = state
        DisconnectKey("ThirdPersonModeConn")
        ApplyThirdPersonSettings()

        if state then
            Connections.ThirdPersonModeConn = LocalPlayer:GetPropertyChangedSignal("CameraMode"):Connect(function()
                if State.ThirdPerson and LocalPlayer.CameraMode ~= Enum.CameraMode.Classic then
                    ApplyThirdPersonSettings()
                end
            end)
        end
    end
})

Tabs.VisualTab:Slider({
    Title = "第三人称视距",
    Value = { Min = 5, Max = 25, Default = 10 },
    Callback = function(value)
        State.ThirdPersonDist = value
        if State.ThirdPerson then
            ApplyThirdPersonSettings()
        end
    end
})

local function ApplyCamFOV()
    local char = LocalPlayer.Character
    local camFov = char and char:FindFirstChild("CamFOV")
    if camFov and camFov:IsA("NumberValue") then
        camFov.Value = State.CustomFOVEnabled and State.CustomFOVValue or 70
    end
    local cam = Workspace.CurrentCamera
    if cam then
        cam.FieldOfView = State.CustomFOVEnabled and State.CustomFOVValue or 70
    end
end

Tabs.VisualTab:Toggle({
    Title = "锁定自定义视野 (FOV)",
    Desc = "通过 Character.CamFOV 修改视角广度",
    Value = false,
    Callback = function(state)
        State.CustomFOVEnabled = state
        DisconnectKey("CamFOVConn")
        ApplyCamFOV()
        if state then
            Connections.CamFOVConn = {}
            local function bindCamFov(char)
                if not char then return end
                local camFov = char:WaitForChild("CamFOV", 5)
                if camFov then
                    table.insert(Connections.CamFOVConn, camFov.Changed:Connect(function()
                        if State.CustomFOVEnabled and camFov.Value ~= State.CustomFOVValue then
                            camFov.Value = State.CustomFOVValue
                        end
                    end))
                end
            end
            if LocalPlayer.Character then
                bindCamFov(LocalPlayer.Character)
            end
            table.insert(Connections.CamFOVConn, LocalPlayer.CharacterAdded:Connect(function(newChar)
                task.wait(0.2)
                ApplyCamFOV()
                bindCamFov(newChar)
            end))
        end
    end
})

Tabs.VisualTab:Slider({
    Title = "视野角度 (FOV)",
    Value = { Min = 70, Max = 120, Default = 90 },
    Callback = function(value)
        State.CustomFOVValue = value
        if State.CustomFOVEnabled then
            ApplyCamFOV()
        end
    end
})

Tabs.InteractTab:Section({ Title = "战局实时监控" })

local StatusParagraph = Tabs.InteractTab:Paragraph({
    Title = "战局实时状态",
    Desc = "正在读取波次与僵尸数量..."
})

local StatusHUDGui = nil
local HUDCard = nil
local HUDStroke = nil
local HUDTitleLabel = nil
local HUDRoundValLabel = nil
local HUDZombieValLabel = nil
local HUDCountdownValLabel = nil

local function UpdateHUDLockVisuals()
    if not HUDCard then return end
    HUDCard.Active = not State.StatusHUDLocked
    if HUDStroke then
        HUDStroke.Color = State.StatusHUDLocked
            and Color3.fromRGB(56, 189, 248)
            or Color3.fromRGB(190, 198, 210)
        HUDStroke.Transparency = State.StatusHUDLocked and 0.35 or 0.55
    end
    if HUDTitleLabel then
        HUDTitleLabel.Text = State.StatusHUDLocked and "战局实时监控 [已锁定]" or "战局实时监控"
    end
end

local function BuildStatusHUD()
    if StatusHUDGui and StatusHUDGui.Parent then return end

    local parentTarget = (type(gethui) == "function" and gethui()) or CoreGui
    local gui = Instance.new("ScreenGui")
    gui.Name = "LazarusStatusHUD"
    gui.ResetOnSpawn = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.Enabled = false

    local mounted = pcall(function()
        gui.Parent = parentTarget
    end)
    if not mounted then
        gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
    end

    local card = Instance.new("Frame")
    card.Name = "Card"
    card.Size = UDim2.fromOffset(234, 72)
    card.Position = UDim2.new(0.5, -117, 0, 12)
    card.BackgroundColor3 = Color3.fromHex("#161617")
    card.BackgroundTransparency = 0.1
    card.BorderSizePixel = 0
    card.Active = not State.StatusHUDLocked
    card.Parent = gui

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 12)
    corner.Parent = card

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(190, 198, 210)
    stroke.Thickness = 1
    stroke.Transparency = 0.55
    stroke.Parent = card

    local header = Instance.new("Frame")
    header.Name = "Header"
    header.Size = UDim2.new(1, 0, 0, 24)
    header.BackgroundTransparency = 1
    header.Parent = card

    local dot = Instance.new("Frame")
    dot.Size = UDim2.fromOffset(6, 6)
    dot.Position = UDim2.fromOffset(12, 9)
    dot.BackgroundColor3 = Color3.fromRGB(56, 189, 248)
    dot.BorderSizePixel = 0
    dot.Parent = header

    local dotCorner = Instance.new("UICorner")
    dotCorner.CornerRadius = UDim.new(1, 0)
    dotCorner.Parent = dot

    local titleLabel = Instance.new("TextLabel")
    titleLabel.Size = UDim2.new(1, -28, 1, 0)
    titleLabel.Position = UDim2.fromOffset(24, 0)
    titleLabel.BackgroundTransparency = 1
    titleLabel.Text = "战局实时监控"
    titleLabel.TextColor3 = Color3.fromRGB(203, 213, 225)
    titleLabel.Font = Enum.Font.GothamBold
    titleLabel.TextSize = 11
    titleLabel.TextXAlignment = Enum.TextXAlignment.Left
    titleLabel.Parent = header

    local divider = Instance.new("Frame")
    divider.Size = UDim2.new(1, -20, 0, 1)
    divider.Position = UDim2.fromOffset(10, 24)
    divider.BackgroundColor3 = Color3.fromRGB(190, 198, 210)
    divider.BackgroundTransparency = 0.82
    divider.BorderSizePixel = 0
    divider.Parent = card

    local body = Instance.new("Frame")
    body.Size = UDim2.new(1, -16, 0, 42)
    body.Position = UDim2.fromOffset(8, 27)
    body.BackgroundTransparency = 1
    body.Parent = card

    local function createStatCell(index, caption, valueColor)
        local cell = Instance.new("Frame")
        cell.Size = UDim2.new(1 / 3, 0, 1, 0)
        cell.Position = UDim2.new((index - 1) / 3, 0, 0, 0)
        cell.BackgroundTransparency = 1
        cell.Parent = body

        local cap = Instance.new("TextLabel")
        cap.Size = UDim2.new(1, 0, 0, 16)
        cap.Position = UDim2.fromOffset(0, 2)
        cap.BackgroundTransparency = 1
        cap.Text = caption
        cap.TextColor3 = Color3.fromRGB(148, 163, 184)
        cap.Font = Enum.Font.Gotham
        cap.TextSize = 10
        cap.Parent = cell

        local val = Instance.new("TextLabel")
        val.Size = UDim2.new(1, 0, 0, 20)
        val.Position = UDim2.fromOffset(0, 18)
        val.BackgroundTransparency = 1
        val.Text = "-"
        val.TextColor3 = valueColor
        val.Font = Enum.Font.GothamBold
        val.TextSize = 13
        val.Parent = cell

        return val
    end

    HUDRoundValLabel = createStatCell(1, "当前波次", Color3.fromRGB(248, 250, 252))
    HUDZombieValLabel = createStatCell(2, "剩余僵尸", Color3.fromRGB(248, 113, 113))
    HUDCountdownValLabel = createStatCell(3, "倒计时", Color3.fromRGB(56, 189, 248))

    local dragging = false
    local dragInput = nil
    local dragStart = nil
    local startPos = nil

    card.InputBegan:Connect(function(input)
        if State.StatusHUDLocked then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = card.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)

    card.InputChanged:Connect(function(input)
        if State.StatusHUDLocked then return end
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)

    Connections.HUDDragConn = UserInputService.InputChanged:Connect(function(input)
        if State.StatusHUDLocked then
            dragging = false
            return
        end
        if input == dragInput and dragging and dragStart and startPos then
            local delta = input.Position - dragStart
            card.Position = UDim2.new(
                startPos.X.Scale,
                startPos.X.Offset + delta.X,
                startPos.Y.Scale,
                startPos.Y.Offset + delta.Y
            )
        end
    end)

    StatusHUDGui = gui
    HUDCard = card
    HUDStroke = stroke
    HUDTitleLabel = titleLabel
    UpdateHUDLockVisuals()
end

local function SetupStatusMonitor()
    local roundVal = Workspace:FindFirstChild("RoundNum")
    local countVal = Workspace:FindFirstChild("Countdown")

    local function refresh()
        local r = roundVal and tostring(roundVal.Value) or "未知"
        local c = countVal and tostring(countVal.Value) or "0"
        local zCount = tostring(#BaddiesFolder:GetChildren())

        StatusParagraph:SetDesc("第 " .. r .. " 波  |  剩余僵尸: " .. zCount .. " 只  |  倒计时: " .. c .. " 秒")

        if StatusHUDGui and StatusHUDGui.Enabled then
            if HUDRoundValLabel then HUDRoundValLabel.Text = "第 " .. r .. " 波" end
            if HUDZombieValLabel then HUDZombieValLabel.Text = zCount .. " 只" end
            if HUDCountdownValLabel then HUDCountdownValLabel.Text = c .. " s" end
        end
    end

    refresh()
    Connections.StatusConns = {}
    if roundVal then
        table.insert(Connections.StatusConns, roundVal.Changed:Connect(refresh))
    end
    if countVal then
        table.insert(Connections.StatusConns, countVal.Changed:Connect(refresh))
    end
    table.insert(Connections.StatusConns, BaddiesFolder.ChildAdded:Connect(refresh))
    table.insert(Connections.StatusConns, BaddiesFolder.ChildRemoved:Connect(refresh))

    return refresh
end
local RefreshStatusDisplay = SetupStatusMonitor()

Tabs.InteractTab:Toggle({
    Title = "屏幕悬浮状态面板",
    Desc = "在屏幕上显示小型实时战局 UI（波次 / 僵尸 / 倒计时）",
    Value = false,
    Callback = function(state)
        State.StatusHUD = state
        if state then
            BuildStatusHUD()
            if StatusHUDGui then
                StatusHUDGui.Enabled = true
            end
            RefreshStatusDisplay()
        else
            if StatusHUDGui then
                StatusHUDGui.Enabled = false
            end
        end
    end
})

Tabs.InteractTab:Toggle({
    Title = "锁定悬浮面板位置",
    Desc = "开启后固定面板不可拖动，防止战斗时误触偏移",
    Value = false,
    Callback = function(state)
        State.StatusHUDLocked = state
        UpdateHUDLockVisuals()
    end
})

Tabs.InteractTab:Section({ Title = "自动化功能" })

local CachedBarricades = {}
local function RebuildBarricadeCache()
    table.clear(CachedBarricades)
    for _, item in ipairs(InteractFolder:GetChildren()) do
        if item.Name == "Barricade" then
            local hp = item:FindFirstChild("Health")
            local mainPart = item:FindFirstChild("MainPart")
            local activate = item:FindFirstChild("Activate")
            if hp and mainPart and activate and activate:IsA("RemoteEvent") then
                table.insert(CachedBarricades, {
                    Item = item,
                    Health = hp,
                    MainPart = mainPart,
                    Activate = activate,
                })
            end
        end
    end
end

Tabs.InteractTab:Toggle({
    Title = "自动修补附近木板 (Barricade)",
    Desc = "靠近受损窗户时自动触发修复赚取点数",
    Value = false,
    Callback = function(state)
        State.AutoBarricade = state
        DisconnectKey("BarricadeCacheConn")

        if state then
            RebuildBarricadeCache()
            Connections.BarricadeCacheConn = InteractFolder.ChildAdded:Connect(function(child)
                if child.Name == "Barricade" then
                    task.wait(0.1)
                    RebuildBarricadeCache()
                end
            end)

            task.spawn(function()
                while State.AutoBarricade do
                    local char = LocalPlayer.Character
                    local hrp = char and char:FindFirstChild("HumanoidRootPart")
                    if hrp then
                        local pos = hrp.Position
                        local range = State.BarricadeRange
                        for _, b in ipairs(CachedBarricades) do
                            if b.Item.Parent and b.Health.Value < 5 then
                                if (pos - b.MainPart.Position).Magnitude <= range then
                                    b.Activate:FireServer()
                                end
                            end
                        end
                    end
                    task.wait(0.4)
                end
            end)
        else
            table.clear(CachedBarricades)
        end
    end
})

Tabs.InteractTab:Section({ Title = "环境交互与设施传送" })

Tabs.InteractTab:Button({
    Title = "触发全图音乐彩蛋 (MusicEasterEgg)",
    Callback = function()
        local count = 0
        for _, item in ipairs(InteractFolder:GetChildren()) do
            if item.Name == "MusicEasterEgg" then
                local act = item:FindFirstChild("Activate")
                if act and act:IsA("RemoteEvent") then
                    act:FireServer()
                    count += 1
                end
            end
        end
        WindUI:Notify({ Title = "音乐彩蛋", Content = "已激活 " .. count .. " 个彩蛋接收器", Duration = 3 })
    end
})

Tabs.InteractTab:Button({
    Title = "打碎全图玻璃 (Hit.Glass)",
    Callback = function()
        local hitFolder = InteractFolder:FindFirstChild("Hit")
        if hitFolder then
            for _, glass in ipairs(hitFolder:GetChildren()) do
                local brk = glass:FindFirstChild("Break")
                if brk and brk:IsA("RemoteEvent") then
                    brk:FireServer()
                end
            end
            WindUI:Notify({ Title = "环境交互", Content = "已清除全图可破坏玻璃", Duration = 3 })
        end
    end
})

local SelectedTargetFacilityLabel = FacilityLabels[1]

Tabs.InteractTab:Dropdown({
    Title = "选择目标设施",
    Values = FacilityLabels,
    Value = FacilityLabels[1],
    Callback = function(option)
        SelectedTargetFacilityLabel = option
    end
})

Tabs.InteractTab:Button({
    Title = "传送至所选设施（自动记录原位置）",
    Callback = function()
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        local targetKey = FacilityLabelToKey[SelectedTargetFacilityLabel] or SelectedTargetFacilityLabel
        local targetModel = InteractFolder:FindFirstChild(targetKey)
        if hrp and targetModel then
            local part = targetModel:FindFirstChild("MainPart")
                or targetModel:FindFirstChild("Main")
                or targetModel:FindFirstChildWhichIsA("BasePart", true)
            if part then
                SavedCFrame = hrp.CFrame
                hrp.CFrame = part.CFrame * CFrame.new(0, 2, -4)
                WindUI:Notify({ Title = "快速传送", Content = "已传送至 " .. SelectedTargetFacilityLabel, Duration = 2 })
            end
        end
    end
})

Tabs.InteractTab:Button({
    Title = "返回传送前原位置",
    Desc = "买完饮料或抽箱子后一键回到原溜尸点",
    Callback = function()
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if hrp and SavedCFrame then
            hrp.CFrame = SavedCFrame
            WindUI:Notify({ Title = "坐标返回", Content = "已返回传送前位置", Duration = 2 })
        else
            WindUI:Notify({ Title = "提示", Content = "暂无已保存的传送前坐标", Duration = 2 })
        end
    end
})

Tabs.PlayerTab:Section({ Title = "角色移动与动作" })

local function BindCharacterStats()
    DisconnectKey("CharStats")
    Connections.CharStats = {}

    local function applyToChar(char)
        if not char then return end
        local hum = char:WaitForChild("Humanoid", 5)
        if not hum then return end

        if State.WalkSpeedEnabled then
            hum.WalkSpeed = State.WalkSpeedValue
        end
        if State.JumpPowerEnabled then
            hum.UseJumpPower = true
            hum.JumpPower = State.JumpPowerValue
        end

        table.insert(Connections.CharStats, hum:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
            if State.WalkSpeedEnabled and hum.WalkSpeed ~= State.WalkSpeedValue then
                hum.WalkSpeed = State.WalkSpeedValue
            end
        end))

        table.insert(Connections.CharStats, hum:GetPropertyChangedSignal("JumpPower"):Connect(function()
            if State.JumpPowerEnabled and hum.JumpPower ~= State.JumpPowerValue then
                hum.JumpPower = State.JumpPowerValue
            end
        end))
    end

    if LocalPlayer.Character then
        applyToChar(LocalPlayer.Character)
    end
    table.insert(Connections.CharStats, LocalPlayer.CharacterAdded:Connect(applyToChar))
end

Tabs.PlayerTab:Toggle({
    Title = "锁定移动速度",
    Value = false,
    Callback = function(state)
        State.WalkSpeedEnabled = state
        if state then
            BindCharacterStats()
        else
            local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
            if hum then hum.WalkSpeed = 16 end
            if not State.JumpPowerEnabled then
                DisconnectKey("CharStats")
            end
        end
    end
})

Tabs.PlayerTab:Slider({
    Title = "移动速度数值",
    Value = { Min = 16, Max = 80, Default = 24 },
    Callback = function(value)
        State.WalkSpeedValue = value
        if State.WalkSpeedEnabled then
            local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
            if hum then hum.WalkSpeed = value end
        end
    end
})

Tabs.PlayerTab:Toggle({
    Title = "锁定跳跃高度",
    Value = false,
    Callback = function(state)
        State.JumpPowerEnabled = state
        if state then
            BindCharacterStats()
        else
            local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
            if hum then hum.JumpPower = 50 end
            if not State.WalkSpeedEnabled then
                DisconnectKey("CharStats")
            end
        end
    end
})

Tabs.PlayerTab:Slider({
    Title = "跳跃高度数值",
    Value = { Min = 50, Max = 150, Default = 55 },
    Callback = function(value)
        State.JumpPowerValue = value
        if State.JumpPowerEnabled then
            local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
            if hum then
                hum.UseJumpPower = true
                hum.JumpPower = value
            end
        end
    end
})

Tabs.PlayerTab:Toggle({
    Title = "无限跳跃 (Infinite Jump)",
    Value = false,
    Callback = function(state)
        State.InfJump = state
        DisconnectKey("InfJumpConn")
        if state then
            Connections.InfJumpConn = UserInputService.JumpRequest:Connect(function()
                if State.InfJump then
                    local char = LocalPlayer.Character
                    local hum = char and char:FindFirstChildOfClass("Humanoid")
                    if hum then
                        hum:ChangeState(Enum.HumanoidStateType.Jumping)
                    end
                end
            end)
        end
    end
})

local CachedCharParts = {}
local function RebuildCharPartsCache(char)
    table.clear(CachedCharParts)
    if not char then return end
    for _, part in ipairs(char:GetDescendants()) do
        if part:IsA("BasePart") then
            table.insert(CachedCharParts, part)
        end
    end
end

Tabs.PlayerTab:Toggle({
    Title = "穿墙模式 (Noclip)",
    Value = false,
    Callback = function(state)
        State.Noclip = state
        DisconnectKey("NoclipConns")
        table.clear(CachedCharParts)

        if state then
            Connections.NoclipConns = {}
            local function trackCharacter(char)
                RebuildCharPartsCache(char)
                if char then
                    table.insert(Connections.NoclipConns, char.DescendantAdded:Connect(function(desc)
                        if State.Noclip and desc:IsA("BasePart") then
                            table.insert(CachedCharParts, desc)
                        end
                    end))
                end
            end

            trackCharacter(LocalPlayer.Character)
            table.insert(Connections.NoclipConns, LocalPlayer.CharacterAdded:Connect(trackCharacter))
            table.insert(Connections.NoclipConns, RunService.Stepped:Connect(function()
                for i = #CachedCharParts, 1, -1 do
                    local part = CachedCharParts[i]
                    if not part or not part.Parent then
                        table.remove(CachedCharParts, i)
                    elseif part.CanCollide then
                        part.CanCollide = false
                    end
                end
            end))
        end
    end
})

Tabs.PlayerTab:Section({ Title = "地图与画质优化" })

Tabs.PlayerTab:Toggle({
    Title = "移除全图空气墙 (InvisibleWalls)",
    Desc = "禁用 Ignore.InvisibleWalls 下所有区域碰撞",
    Value = false,
    Callback = function(state)
        State.NoInvisibleWalls = state
        local ignoreFolder = Workspace:FindFirstChild("Ignore")
        local wallsFolder = ignoreFolder and ignoreFolder:FindFirstChild("InvisibleWalls")
        if not wallsFolder then return end

        if state then
            for _, desc in ipairs(wallsFolder:GetDescendants()) do
                if desc:IsA("BasePart") then
                    if OriginalWalls[desc] == nil then
                        OriginalWalls[desc] = desc.CanCollide
                    end
                    desc.CanCollide = false
                end
            end
        else
            for part, origCollide in pairs(OriginalWalls) do
                if part and part.Parent then
                    part.CanCollide = origCollide
                end
            end
            table.clear(OriginalWalls)
        end
    end
})

Tabs.PlayerTab:Toggle({
    Title = "移除暗色迷雾滤镜 (FogTint)",
    Desc = "关闭 Camera.FogTint 后处理效果",
    Value = false,
    Callback = function(state)
        State.NoFogTint = state
        local cam = Workspace.CurrentCamera
        local fogTint = cam and cam:FindFirstChild("FogTint")
        if fogTint and fogTint:IsA("ColorCorrectionEffect") then
            fogTint.Enabled = not state
        end
    end
})

Tabs.PlayerTab:Toggle({
    Title = "全局高亮 (Fullbright)",
    Value = false,
    Callback = function(state)
        State.Fullbright = state
        DisconnectKey("FullbrightConn")
        if state then
            local function applyBright()
                Lighting.Brightness = 2
                Lighting.ClockTime = 14
                Lighting.FogEnd = 100000
                Lighting.GlobalShadows = false
            end
            applyBright()
            Connections.FullbrightConn = Lighting.Changed:Connect(function()
                if State.Fullbright then
                    applyBright()
                end
            end)
        else
            Lighting.Brightness = OriginalLighting.Brightness
            Lighting.ClockTime = OriginalLighting.ClockTime
            Lighting.FogEnd = OriginalLighting.FogEnd
            Lighting.GlobalShadows = OriginalLighting.GlobalShadows
        end
    end
})

Window:SelectTab(1)
