local cloneref = cloneref or function(obj) return obj end

local Players            = cloneref(game:GetService("Players"))
local RunService         = cloneref(game:GetService("RunService"))
local Workspace          = cloneref(game:GetService("Workspace"))
local Lighting           = cloneref(game:GetService("Lighting"))
local UserInputService   = cloneref(game:GetService("UserInputService"))
local VirtualInputManager = cloneref(game:GetService("VirtualInputManager"))
local CoreGui            = cloneref(game:GetService("CoreGui"))

local LocalPlayer = Players.LocalPlayer
local Camera      = Workspace.CurrentCamera

local BaddiesFolder  = Workspace:WaitForChild("Baddies")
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

local FacilityByKey      = {}
local FacilityLabelToKey = {}
local FacilityLabels     = {}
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
    ZombieESPMax = 48,
    FacilityESP = {
        ["Juggernog"]            = false,
        ["Speed Cola"]           = false,
        ["Quick Revive"]         = false,
        ["Double Tap Root Beer"] = false,
        ["Mule Kick"]            = false,
        ["MysteryBox"]           = false,
        ["Pack-a-Punch"]         = false,
        ["PowerSwitch"]          = false,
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

local function DisconnectKey(key)
    local conn = Connections[key]
    if not conn then return end
    if type(conn) == "table" then
        for _, c in pairs(conn) do
            if type(c) == "table" and type(c.Disconnect) == "function" then
                c:Disconnect()
            elseif typeof(c) == "RBXScriptConnection" then
                c:Disconnect()
            end
        end
    elseif type(conn.Disconnect) == "function" then
        conn:Disconnect()
    end
    Connections[key] = nil
end

local function Track(key, conn)
    local list = Connections[key]
    if not list then
        list = {}
        Connections[key] = list
    end
    list[#list + 1] = conn
    return conn
end

local now = os.clock

local SharedRayParams = RaycastParams.new()
SharedRayParams.FilterType = Enum.RaycastFilterType.Exclude
SharedRayParams.IgnoreWater = true

local rayIgnoreDirty = true
local rayIgnoreList  = {}

local function RefreshRayIgnoreList()
    local n = 0
    n = n + 1; rayIgnoreList[n] = Workspace.CurrentCamera
    n = n + 1; rayIgnoreList[n] = BaddiesFolder
    if LocalPlayer.Character then
        n = n + 1; rayIgnoreList[n] = LocalPlayer.Character
    end
    local ignoreFolder = Workspace:FindFirstChild("Ignore")
    if ignoreFolder then
        n = n + 1; rayIgnoreList[n] = ignoreFolder
    end
    for i = #rayIgnoreList, n + 1, -1 do
        rayIgnoreList[i] = nil
    end
    SharedRayParams.FilterDescendantsInstances = rayIgnoreList
    rayIgnoreDirty = false
end

local function IsPartVisible(targetPart, targetModel, origin)
    local result = Workspace:Raycast(origin, targetPart.Position - origin, SharedRayParams)
    if not result then return true end
    return targetModel ~= nil and result.Instance:IsDescendantOf(targetModel)
end

local ZombieRecs  = {}
local ZombieArray = {}
local ZombieCount = 0

local ZombieHLCount = 0
local CreateZombieHighlight, DestroyZombieHighlight
local HUDZombieDirty = true

local function BuildRecord(model)
    local rec = {
        Model = model,
        Hum   = model:FindFirstChildOfClass("Humanoid"),
        Head  = model:FindFirstChild("Head"),
        Torso = model:FindFirstChild("Torso"),
        Root  = model:FindFirstChild("HumanoidRootPart"),
        Idx   = 0,
    }
    rec.Idx = #ZombieArray + 1
    ZombieArray[rec.Idx] = rec
    ZombieRecs[model] = rec
    return rec
end

local function DropRecord(model)
    local rec = ZombieRecs[model]
    if not rec then return end
    ZombieRecs[model] = nil
    local i, last = rec.Idx, #ZombieArray
    if i and i >= 1 and i <= last then
        local moved = ZombieArray[last]
        ZombieArray[i] = moved
        ZombieArray[last] = nil
        if moved and moved ~= rec then
            moved.Idx = i
        end
    end
    rec.Idx = nil
    rec.Model = nil
    rec.Hum, rec.Head, rec.Torso, rec.Root = nil, nil, nil, nil
end

local function EnsureRecordParts(rec)
    local m = rec.Model
    if not m or not m.Parent then return false end
    if not rec.Hum then rec.Hum = m:FindFirstChildOfClass("Humanoid") end
    if not rec.Head then rec.Head = m:FindFirstChild("Head") end
    if not rec.Torso then rec.Torso = m:FindFirstChild("Torso") end
    if not rec.Root then rec.Root = m:FindFirstChild("HumanoidRootPart") end
    return rec.Hum ~= nil
end

local function BootstrapZombieCache()
    for _, model in ipairs(BaddiesFolder:GetChildren()) do
        if not ZombieRecs[model] then
            BuildRecord(model)
        end
    end
    ZombieCount = #BaddiesFolder:GetChildren()
end

BootstrapZombieCache()

Track("ZombieCache", BaddiesFolder.ChildAdded:Connect(function(model)
    ZombieCount = ZombieCount + 1
    if not ZombieRecs[model] then
        BuildRecord(model)
    end
    if State.ZombieESP and ZombieHLCount < State.ZombieESPMax then
        CreateZombieHighlight(model)
    end
    if State.StatusHUD then
        HUDZombieDirty = true
    end
end))

Track("ZombieCache", BaddiesFolder.ChildRemoved:Connect(function(model)
    ZombieCount = math.max(ZombieCount - 1, 0)
    DropRecord(model)
    DestroyZombieHighlight(model)
    if State.StatusHUD then
        HUDZombieDirty = true
    end
end))

task.spawn(function()
    while true do
        task.wait(3)
        for i = #ZombieArray, 1, -1 do
            local rec = ZombieArray[i]
            if rec and (not rec.Model or not rec.Model.Parent) then
                DropRecord(rec.Model)
            end
        end
    end
end)

Track("RayIgnore", LocalPlayer.CharacterAdded:Connect(function()
    rayIgnoreDirty = true
end))
Track("RayIgnore", Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    rayIgnoreDirty = true
end))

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

local lastFovRadius, lastFovX, lastFovY, lastFovVisible = -1, -1, -1, nil

local function SyncFOVCircle()
    if not (hasDrawing and FOVCircle) then return end

    local visible = State.ShowFOV and true or false
    if visible ~= lastFovVisible then
        lastFovVisible = visible
        FOVCircle.Visible = visible
    end
    if not visible then return end

    if State.AimbotFOV ~= lastFovRadius then
        lastFovRadius = State.AimbotFOV
        FOVCircle.Radius = State.AimbotFOV
    end

    local cam = Workspace.CurrentCamera
    if cam then
        local vp = cam.ViewportSize
        local cx, cy = vp.X * 0.5, vp.Y * 0.5
        if cx ~= lastFovX or cy ~= lastFovY then
            lastFovX, lastFovY = cx, cy
            FOVCircle.Position = Vector2.new(cx, cy)
        end
    end
end

local viewportConn
local function BindViewportSignal()
    if viewportConn then viewportConn:Disconnect() end
    local cam = Workspace.CurrentCamera
    if cam then
        viewportConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(SyncFOVCircle)
    end
end
BindViewportSignal()
Track("FovViewport", Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    rayIgnoreDirty = true
    BindViewportSignal()
end))

local ACQUIRE_INTERVAL = 1 / 30
local MAX_CANDIDATES   = 6
local MAX_RAY_CHECK    = 4

local candPart, candRec, candDist = {}, {}, {}
for i = 1, MAX_CANDIDATES do
    candPart[i], candRec[i], candDist[i] = nil, nil, math.huge
end

local function AcquireTarget(preferredPart, useWallCheck)
    local cam = Workspace.CurrentCamera
    if not cam then return nil, nil end
    if rayIgnoreDirty then RefreshRayIgnoreList() end

    local vp = cam.ViewportSize
    local cx, cy = vp.X * 0.5, vp.Y * 0.5
    local fovSq = State.AimbotFOV * State.AimbotFOV
    local origin = cam.CFrame.Position

    local n = 0
    for i = #ZombieArray, 1, -1 do
        local rec = ZombieArray[i]
        if rec and rec.Model then
            if not rec.Hum or (not rec.Head and not rec.Torso and not rec.Root) then
                EnsureRecordParts(rec)
            end
            local hum = rec.Hum
            if hum and hum.Health > 0 then
                local part = nil
                if preferredPart == "Head" then part = rec.Head
                elseif preferredPart == "Torso" then part = rec.Torso
                elseif preferredPart == "HumanoidRootPart" then part = rec.Root
                end
                if not part then
                    part = rec.Head or rec.Torso or rec.Root
                end
                if part then
                    local sp, onScreen = cam:WorldToViewportPoint(part.Position)
                    if onScreen and sp.Z > 0 then
                        local dx, dy = sp.X - cx, sp.Y - cy
                        local d = dx * dx + dy * dy
                        if d <= fovSq then
                            local accept = false
                            if n < MAX_CANDIDATES then
                                n = n + 1
                                accept = true
                            elseif d < candDist[n] then
                                accept = true
                            end
                            if accept then
                                local j = n
                                while j > 1 and candDist[j - 1] > d do
                                    candPart[j], candRec[j], candDist[j] =
                                        candPart[j - 1], candRec[j - 1], candDist[j - 1]
                                    j = j - 1
                                end
                                candPart[j], candRec[j], candDist[j] = part, rec, d
                            end
                        end
                    end
                end
            end
        end
    end

    if n == 0 then return nil, nil end
    if not useWallCheck then
        return candPart[1], candRec[1]
    end

    local limit = math.min(n, MAX_RAY_CHECK)
    for i = 1, limit do
        local rec = candRec[i]
        if rec and rec.Model and IsPartVisible(candPart[i], rec.Model, origin) then
            return candPart[i], rec
        end
    end
    return nil, nil
end

local AimbotTarget, AimbotTargetRec = nil, nil
local lastAcquireAt  = 0
local lastAutoFireAt = 0
local TriggerWeaponFire

local function UpdateAimbotLoop()
    DisconnectKey("AimbotRender")
    SyncFOVCircle()
    AimbotTarget, AimbotTargetRec = nil, nil

    if not State.Aimbot then
        return
    end

    Connections.AimbotRender = RunService.RenderStepped:Connect(function()
        local cam = Workspace.CurrentCamera
        if not cam then return end

        local t = now()
        if t - lastAcquireAt >= ACQUIRE_INTERVAL then
            lastAcquireAt = t
            AimbotTarget, AimbotTargetRec = AcquireTarget(State.AimbotPart, State.AimbotWallCheck)
        end

        if State.ShowFOV and hasDrawing and FOVCircle then
            SyncFOVCircle()
        end

        local target = AimbotTarget
        if target and target.Parent and AimbotTargetRec and AimbotTargetRec.Hum
            and AimbotTargetRec.Hum.Health > 0 then
            local camPos = cam.CFrame.Position
            cam.CFrame = cam.CFrame:Lerp(CFrame.lookAt(camPos, target.Position),
                math.clamp(State.AimbotSmooth, 0.05, 1))

            if State.AimbotAutoFire and (t - lastAutoFireAt) >= 0.08 then
                lastAutoFireAt = t
                TriggerWeaponFire()
            end
        else
            AimbotTarget, AimbotTargetRec = nil, nil
        end
    end)
end

TriggerWeaponFire = function()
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

    if not firedViaEnv then
        local cam = Workspace.CurrentCamera
        if cam then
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

Tabs.CombatTab:Toggle({
    Title = "启用僵尸自瞄",
    Desc = "自动锁定 FOV 范围内的僵尸（30Hz 取目标，画面仍逐帧平滑）",
    Value = false,
    Callback = function(state)
        State.Aimbot = state
        UpdateAimbotLoop()
    end
})

Tabs.CombatTab:Toggle({
    Title = "自瞄墙体检测 (Wall Check)",
    Desc = "只对最近的 4 个候选各打一条射线，避免每帧上百次射线",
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
        SyncFOVCircle()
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

local MAX_WEAPON_TABLES = 64

local WeaponBackup = setmetatable({}, { __mode = "k" })
local WeaponList   = {}
local WeaponListN  = 0

local function IsAnyWeaponModActive()
    return State.InfAmmo or State.InfReserve or State.RapidFire or State.NoSpread
end

local function ZeroSpreadValue(val)
    local t = typeof(val)
    if t == "number" then return 0
    elseif t == "Vector3" then return Vector3.zero
    elseif t == "Vector2" then return Vector2.new(0, 0) end
    return nil
end

local function HasWeaponSignature(obj)
    return rawget(obj, "Ammo") ~= nil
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
end

local function RegisterWeaponTable(obj)
    if type(obj) ~= "table" or WeaponBackup[obj] then return end
    if not HasWeaponSignature(obj) then return end

    if WeaponListN >= MAX_WEAPON_TABLES then
        for _ = 1, 16 do
            local old = table.remove(WeaponList, 1)
            if old then WeaponBackup[old] = nil end
            WeaponListN = WeaponListN - 1
        end
    end

    WeaponBackup[obj] = {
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
    WeaponListN = WeaponListN + 1
    WeaponList[WeaponListN] = obj
end

local scanVisited = {}
local function InspectTableForWeapons(tbl, depth)
    if type(tbl) ~= "table" or depth > 2 or scanVisited[tbl] then return end
    scanVisited[tbl] = true
    RegisterWeaponTable(tbl)
    for _, v in pairs(tbl) do
        if type(v) == "table" and not scanVisited[v] then
            InspectTableForWeapons(v, depth + 1)
        end
    end
end

local discoverCooldown = 0
local hasUpvalueApi = type(debug) == "table" and type(debug.getupvalues) == "function"

local function DiscoverWeaponTables(force)
    if type(getsenv) ~= "function" then return end
    local t = now()
    if not force and t < discoverCooldown then return end
    discoverCooldown = t + 1.5

    local char = LocalPlayer.Character
    if not char then return end
    local ss = char:FindFirstChild("ServerScript")
    local ws = (ss and ss:FindFirstChild("WeaponScript")) or char:FindFirstChild("WeaponScript")
    if not ws then return end

    local ok, env = pcall(getsenv, ws)
    if not ok or type(env) ~= "table" then return end

    table.clear(scanVisited)

    for _, val in pairs(env) do
        if type(val) == "table" then
            InspectTableForWeapons(val, 0)
        elseif type(val) == "function" and hasUpvalueApi then
            local upOk, ups = pcall(debug.getupvalues, val)
            if upOk and type(ups) == "table" then
                for _, upVal in pairs(ups) do
                    if type(upVal) == "table" then
                        InspectTableForWeapons(upVal, 0)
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

    table.clear(scanVisited)
end

local function SetNumRaw(tbl, key, value)
    if rawget(tbl, key) ~= value then
        rawset(tbl, key, value)
    end
end

local function BackupAndZeroSpread(tbl, backupStore)
    if not backupStore then return end
    for i = 1, #SpreadKeys do
        local key = SpreadKeys[i]
        local cur = rawget(tbl, key)
        if cur ~= nil then
            if type(cur) == "table" then
                local sub = backupStore[key]
                if not sub then
                    sub = {}
                    for sk, sv in pairs(cur) do
                        if ZeroSpreadValue(sv) ~= nil then sub[sk] = sv end
                    end
                    backupStore[key] = sub
                end
                for sk, sv in pairs(cur) do
                    local z = ZeroSpreadValue(sv)
                    if z ~= nil and sv ~= z then
                        cur[sk] = z
                    end
                end
            else
                local z = ZeroSpreadValue(cur)
                if z ~= nil then
                    if backupStore[key] == nil then backupStore[key] = cur end
                    if cur ~= z then rawset(tbl, key, z) end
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
                if cur[sk] ~= sv then cur[sk] = sv end
            end
        elseif cur ~= nil and cur ~= origVal then
            rawset(tbl, key, origVal)
        end
    end
    table.clear(backupStore)
end

local function ApplyWeaponModifications()
    if WeaponListN == 0 then return end

    for i = WeaponListN, 1, -1 do
        local tbl = WeaponList[i]
        if type(tbl) ~= "table" then
            table.remove(WeaponList, i)
            WeaponListN = WeaponListN - 1
        else
            local orig = WeaponBackup[tbl]

            if State.InfAmmo then
                local maxClip = rawget(tbl, "MagSize") or rawget(tbl, "ClipSize") or rawget(tbl, "MaxClip") or 999
                if type(rawget(tbl, "Ammo")) == "number" then SetNumRaw(tbl, "Ammo", maxClip) end
                if type(rawget(tbl, "Mag")) == "number" then SetNumRaw(tbl, "Mag", maxClip) end
                if type(rawget(tbl, "Clip")) == "number" then SetNumRaw(tbl, "Clip", maxClip) end
                if type(rawget(tbl, "CurrentAmmo")) == "number" then SetNumRaw(tbl, "CurrentAmmo", maxClip) end
            end

            if State.InfReserve then
                local maxRes = rawget(tbl, "MaxAmmo") or rawget(tbl, "MaxStoredAmmo") or 9999
                if type(rawget(tbl, "StoredAmmo")) == "number" then SetNumRaw(tbl, "StoredAmmo", maxRes) end
                if type(rawget(tbl, "ReserveAmmo")) == "number" then SetNumRaw(tbl, "ReserveAmmo", maxRes) end
                if type(rawget(tbl, "Reserve")) == "number" then SetNumRaw(tbl, "Reserve", maxRes) end
                if type(rawget(tbl, "StockAmmo")) == "number" then SetNumRaw(tbl, "StockAmmo", maxRes) end
                if type(rawget(tbl, "ExtraAmmo")) == "number" then SetNumRaw(tbl, "ExtraAmmo", maxRes) end
                if type(rawget(tbl, "Pool")) == "number" then SetNumRaw(tbl, "Pool", maxRes) end
            end

            if State.RapidFire then
                local delaySec = 60 / math.max(State.RapidFireRPM, 60)
                if type(rawget(tbl, "RPM")) == "number" then SetNumRaw(tbl, "RPM", State.RapidFireRPM) end
                if type(rawget(tbl, "FireRate")) == "number" then
                    SetNumRaw(tbl, "FireRate", (orig and orig.FireRate and orig.FireRate > 10) and State.RapidFireRPM or delaySec)
                end
                if type(rawget(tbl, "FireTime")) == "number" then SetNumRaw(tbl, "FireTime", delaySec) end
                if type(rawget(tbl, "Delay")) == "number" then SetNumRaw(tbl, "Delay", delaySec) end
                if type(rawget(tbl, "FireDelay")) == "number" then SetNumRaw(tbl, "FireDelay", delaySec) end
                if rawget(tbl, "Auto") ~= true and rawget(tbl, "Auto") ~= nil then tbl.Auto = true end
                if rawget(tbl, "Automatic") ~= true and rawget(tbl, "Automatic") ~= nil then tbl.Automatic = true end
                if rawget(tbl, "Semi") ~= false and rawget(tbl, "Semi") ~= nil then tbl.Semi = false end
            elseif orig then
                if orig.RPM ~= nil then SetNumRaw(tbl, "RPM", orig.RPM) end
                if orig.FireRate ~= nil then SetNumRaw(tbl, "FireRate", orig.FireRate) end
                if orig.FireTime ~= nil then SetNumRaw(tbl, "FireTime", orig.FireTime) end
                if orig.Delay ~= nil then SetNumRaw(tbl, "Delay", orig.Delay) end
                if orig.FireDelay ~= nil then SetNumRaw(tbl, "FireDelay", orig.FireDelay) end
                if orig.Auto ~= nil and tbl.Auto ~= orig.Auto then tbl.Auto = orig.Auto end
                if orig.Automatic ~= nil and tbl.Automatic ~= orig.Automatic then tbl.Automatic = orig.Automatic end
                if orig.Semi ~= nil and tbl.Semi ~= orig.Semi then tbl.Semi = orig.Semi end
            end

            if orig then
                if State.NoSpread then
                    BackupAndZeroSpread(tbl, orig.SpreadBackup)
                elseif next(orig.SpreadBackup) ~= nil then
                    RestoreSpread(tbl, orig.SpreadBackup)
                end
            end
        end
    end
end

local WeaponDriving = false
local function StartWeaponDriver()
    if WeaponDriving then return end
    WeaponDriving = true
    task.spawn(function()
        local sinceDiscover = math.huge
        while WeaponDriving and IsAnyWeaponModActive() do
            if sinceDiscover >= 1.5 then
                sinceDiscover = 0
                DiscoverWeaponTables(false)
            end
            ApplyWeaponModifications()
            task.wait(0.1)
            sinceDiscover = sinceDiscover + 0.1
        end
        WeaponDriving = false
        DiscoverWeaponTables(true)
        ApplyWeaponModifications()
    end)
end

local function UpdateWeaponModLoop()
    if not IsAnyWeaponModActive() then return end
    DiscoverWeaponTables(true)
    ApplyWeaponModifications()
    StartWeaponDriver()
end

local weaponDebounce = 0
local function OnWeaponChanged()
    if not IsAnyWeaponModActive() then return end
    local t = now()
    if t < weaponDebounce then return end
    weaponDebounce = t + 0.35
    task.defer(function()
        if not IsAnyWeaponModActive() then return end
        DiscoverWeaponTables(true)
        ApplyWeaponModifications()
    end)
end

local function BindWeaponHooks()
    DisconnectKey("WeaponToolHook")
    DisconnectKey("WeaponCharHook")

    local char = LocalPlayer.Character
    if char then
        Connections.WeaponToolHook = {
            char.ChildAdded:Connect(function(child)
                if child:IsA("Tool") then OnWeaponChanged() end
            end),
        }
    end

    DisconnectKey("WeaponBackpackHook")
    local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
    if backpack then
        Connections.WeaponBackpackHook = {
            backpack.ChildAdded:Connect(function(child)
                if child:IsA("Tool") then OnWeaponChanged() end
            end),
            backpack.ChildRemoved:Connect(function(child)
                if child:IsA("Tool") then OnWeaponChanged() end
            end),
        }
    end

    Connections.WeaponCharHook = LocalPlayer.CharacterAdded:Connect(function()
        task.wait(1.0)
        if not IsAnyWeaponModActive() then return end
        BindWeaponHooks()
        DiscoverWeaponTables(true)
        ApplyWeaponModifications()
    end)
end

BindWeaponHooks()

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
    Desc = "定点发现当前武器表并补满，不再触发全堆扫描",
    Callback = function()
        DiscoverWeaponTables(true)
        local prevAmmo, prevRes = State.InfAmmo, State.InfReserve
        State.InfAmmo, State.InfReserve = true, true
        ApplyWeaponModifications()
        State.InfAmmo, State.InfReserve = prevAmmo, prevRes

        local char = LocalPlayer.Character
        local locScript = char and char:FindFirstChild("LocalizeScript")
        local refill = locScript and locScript:FindFirstChild("AmmoRefill")
        if refill and refill:IsA("RemoteEvent") then
            pcall(function() refill:FireServer() end)
        end
        WindUI:Notify({ Title = "弹药补给", Content = "已补满当前持握武器弹药", Duration = 2 })
    end
})

Tabs.WeaponTab:Button({
    Title = "重新扫描当前武器",
    Desc = "换枪后数值没生效时点一下（只扫描当前武器脚本，不遍历内存堆）",
    Callback = function()
        DiscoverWeaponTables(true)
        ApplyWeaponModifications()
        WindUI:Notify({ Title = "武器扫描", Content = "已重新发现 " .. WeaponListN .. " 个武器数据表", Duration = 2 })
    end
})

Tabs.VisualTab:Section({ Title = "僵尸透视" })

local ZombieHL = setmetatable({}, { __mode = "k" })

CreateZombieHighlight = function(model)
    if not State.ZombieESP or ZombieHL[model] then return end
    if ZombieHLCount >= State.ZombieESPMax then return end
    local hl = Instance.new("Highlight")
    hl.Name = "LazarusZombieHL"
    hl.FillColor = Color3.fromRGB(239, 68, 68)
    hl.OutlineColor = Color3.fromRGB(254, 202, 202)
    hl.FillTransparency = 0.65
    hl.OutlineTransparency = 0.1
    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    hl.Adornee = model
    hl.Parent = model
    ZombieHL[model] = hl
    ZombieHLCount = ZombieHLCount + 1
end

DestroyZombieHighlight = function(model)
    local hl = ZombieHL[model]
    if not hl then return end
    ZombieHL[model] = nil
    ZombieHLCount = math.max(ZombieHLCount - 1, 0)
    if hl.Parent then hl:Destroy() end
end

local function ClearZombieESP()
    for model in pairs(ZombieHL) do
        local hl = ZombieHL[model]
        ZombieHL[model] = nil
        if hl and hl.Parent then hl:Destroy() end
    end
    ZombieHLCount = 0
    State.ZombieESP = false
end

local espList = {}

local function RefreshZombieESPSet()
    if not State.ZombieESP then return end
    local cam = Workspace.CurrentCamera
    if not cam then return end
    local camPos = cam.CFrame.Position
    local maxN = State.ZombieESPMax

    for model in pairs(ZombieHL) do
        if not model.Parent then DestroyZombieHighlight(model) end
    end

    local total = #ZombieArray
    if total == 0 then return end

    if total <= maxN then
        for i = 1, total do
            local rec = ZombieArray[i]
            if rec and rec.Model then CreateZombieHighlight(rec.Model) end
        end
        return
    end

    table.clear(espList)
    local n = 0
    for i = 1, total do
        local rec = ZombieArray[i]
        local m = rec and rec.Model
        if m and m.Parent then
            if not rec.Head and not rec.Root then EnsureRecordParts(rec) end
            local p = rec.Head or rec.Root
            if p then
                n = n + 1
                espList[n] = { Model = m, Dist = (p.Position - camPos).Magnitude }
            end
        end
    end
    if n == 0 then return end

    table.sort(espList, function(a, b) return a.Dist < b.Dist end)

    for i = 1, n do
        local e = espList[i]
        if i <= maxN then
            CreateZombieHighlight(e.Model)
        else
            DestroyZombieHighlight(e.Model)
        end
    end
end

local ESPLoopRunning = false
Tabs.VisualTab:Toggle({
    Title = "僵尸高亮透视 (Highlight)",
    Desc = "事件驱动挂载，最多同时高亮最近的 N 只（数量上限防掉帧）",
    Value = false,
    Callback = function(state)
        if state then
            State.ZombieESP = true
            for _, model in ipairs(BaddiesFolder:GetChildren()) do
                if ZombieHLCount >= State.ZombieESPMax then break end
                CreateZombieHighlight(model)
            end
            if not ESPLoopRunning then
                ESPLoopRunning = true
                task.spawn(function()
                    while State.ZombieESP do
                        RefreshZombieESPSet()
                        task.wait(1)
                    end
                    ESPLoopRunning = false
                end)
            end
        else
            State.ZombieESP = false
            ClearZombieESP()
        end
    end
})

Tabs.VisualTab:Slider({
    Title = "透视数量上限",
    Desc = "同时高亮的僵尸数上限，尸潮波次掉帧就往下调",
    Value = { Min = 12, Max = 200, Default = 48 },
    Callback = function(value)
        State.ZombieESPMax = value
    end
})

Tabs.VisualTab:Section({ Title = "设施与饮料机独立透视" })

local FacilityESPObjects = {}

local function IsAnyFacilityESPEnabled()
    for _, enabled in pairs(State.FacilityESP) do
        if enabled then return true end
    end
    return false
end

local function AttachFacilityVisual(child, cfg)
    local bucket = FacilityESPObjects[cfg.Key]
    if not bucket then
        bucket = {}
        FacilityESPObjects[cfg.Key] = bucket
    end
    if bucket[child] then return end

    local adorneePart = child:FindFirstChild("MainPart")
        or child:FindFirstChild("Main")
        or child:FindFirstChildWhichIsA("BasePart", true)
    if not adorneePart then return end

    local hl = Instance.new("Highlight")
    hl.Name = "LazarusFacilityHL"
    hl.FillColor = cfg.Color
    hl.OutlineColor = Color3.new(1, 1, 1)
    hl.FillTransparency = 0.55
    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    hl.Adornee = child
    hl.Parent = child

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

    bucket[child] = { hl, bb }
end

local function ClearSingleFacilityESP(key)
    local bucket = FacilityESPObjects[key]
    if not bucket then return end
    for _, insts in pairs(bucket) do
        for i = 1, #insts do
            local inst = insts[i]
            if inst and inst.Parent then
                inst:Destroy()
            end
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
                    task.defer(function()
                        local c = FacilityByKey[child.Name]
                        if c and State.FacilityESP[child.Name] and child.Parent then
                            AttachFacilityVisual(child, c)
                        end
                    end)
                end
            end)
            Connections.FacilityESPRemoved = InteractFolder.ChildRemoved:Connect(function(child)
                for _, bucket in pairs(FacilityESPObjects) do
                    bucket[child] = nil
                end
            end)
        end
    elseif not IsAnyFacilityESPEnabled() then
        DisconnectKey("FacilityESPAdded")
        DisconnectKey("FacilityESPRemoved")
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
                local camFov = char:FindFirstChild("CamFOV") or char:WaitForChild("CamFOV", 5)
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

local StatusHUDGui          = nil
local HUDCard               = nil
local HUDStroke             = nil
local HUDTitleLabel         = nil
local HUDRoundValLabel      = nil
local HUDZombieValLabel     = nil
local HUDCountdownValLabel  = nil

local HUDLastRound, HUDLastZombie, HUDLastCountdown = nil, nil, nil
local ParaLastText = nil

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

    local dragging, dragStart, startPos = false, nil, nil

    card.InputBegan:Connect(function(input)
        if State.StatusHUDLocked then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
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

    Connections.HUDDragConn = UserInputService.InputChanged:Connect(function(input)
        if not dragging or State.StatusHUDLocked then return end
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            local delta = input.Position - dragStart
            card.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)

    StatusHUDGui = gui
    HUDCard = card
    HUDStroke = stroke
    HUDTitleLabel = titleLabel
    UpdateHUDLockVisuals()
end

local RoundValue, CountdownValue
local function EnsureRoundRefs()
    if not RoundValue or not RoundValue.Parent then
        RoundValue = Workspace:FindFirstChild("RoundNum")
    end
    if not CountdownValue or not CountdownValue.Parent then
        CountdownValue = Workspace:FindFirstChild("Countdown")
    end
end

local function RenderStatus()
    EnsureRoundRefs()

    local r = RoundValue and tostring(RoundValue.Value) or "未知"
    local c = CountdownValue and tostring(CountdownValue.Value) or "0"
    local z = tostring(ZombieCount)

    if State.StatusHUD and StatusHUDGui and StatusHUDGui.Enabled then
        if r ~= HUDLastRound then
            HUDLastRound = r
            if HUDRoundValLabel then HUDRoundValLabel.Text = "第 " .. r .. " 波" end
        end
        if z ~= HUDLastZombie or HUDZombieDirty then
            HUDLastZombie = z
            HUDZombieDirty = false
            if HUDZombieValLabel then HUDZombieValLabel.Text = z .. " 只" end
        end
        if c ~= HUDLastCountdown then
            HUDLastCountdown = c
            if HUDCountdownValLabel then HUDCountdownValLabel.Text = c .. " s" end
        end
    end

    local text = "第 " .. r .. " 波  |  剩余僵尸: " .. z .. " 只  |  倒计时: " .. c .. " 秒"
    if text ~= ParaLastText then
        ParaLastText = text
        StatusParagraph:SetDesc(text)
    end
end

RenderStatus()

task.spawn(function()
    while true do
        task.wait(0.5)
        RenderStatus()
    end
end)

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
            HUDZombieDirty = true
            RenderStatus()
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

local function AddBarricade(item)
    if CachedBarricades[item] then return end
    local hp = item:FindFirstChild("Health")
    local mainPart = item:FindFirstChild("MainPart")
    local activate = item:FindFirstChild("Activate")
    if hp and mainPart and activate and activate:IsA("RemoteEvent") then
        CachedBarricades[item] = {
            Health = hp,
            MainPart = mainPart,
            Activate = activate,
            FireAt = 0,
        }
    end
end

local function RebuildBarricadeCache()
    table.clear(CachedBarricades)
    for _, item in ipairs(InteractFolder:GetChildren()) do
        if item.Name == "Barricade" then
            AddBarricade(item)
        end
    end
end

local BarricadeLoopRunning = false

local function StartBarricadeLoop()
    if BarricadeLoopRunning then return end
    BarricadeLoopRunning = true
    task.spawn(function()
        while State.AutoBarricade do
            local char = LocalPlayer.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            if hrp then
                local pos = hrp.Position
                local range = State.BarricadeRange
                local rangeSq = range * range
                local t = now()
                for item, b in pairs(CachedBarricades) do
                    if not item.Parent then
                        CachedBarricades[item] = nil
                    elseif b.Health.Value < 5 and t >= b.FireAt then
                        if (pos - b.MainPart.Position).Magnitude <= range then
                            b.FireAt = t + 0.35
                            b.Activate:FireServer()
                        end
                    end
                end
            end
            task.wait(0.5)
        end
        BarricadeLoopRunning = false
    end)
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
            Connections.BarricadeCacheConn = {}
            table.insert(Connections.BarricadeCacheConn, InteractFolder.ChildAdded:Connect(function(child)
                if child.Name == "Barricade" then
                    task.defer(function() AddBarricade(child) end)
                end
            end))
            table.insert(Connections.BarricadeCacheConn, InteractFolder.ChildRemoved:Connect(function(child)
                CachedBarricades[child] = nil
            end))
            StartBarricadeLoop()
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
                    count = count + 1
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
local SavedCFrame = nil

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
        local hum = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 5)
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
                if not State.InfJump then return end
                local char = LocalPlayer.Character
                local hum = char and char:FindFirstChildOfClass("Humanoid")
                if hum then
                    hum:ChangeState(Enum.HumanoidStateType.Jumping)
                end
            end)
        end
    end
})

local NoclipParts = {}
local NoclipDirty = false

Tabs.PlayerTab:Toggle({
    Title = "穿墙模式 (Noclip)",
    Value = false,
    Callback = function(state)
        State.Noclip = state
        DisconnectKey("NoclipConns")
        table.clear(NoclipParts)
        NoclipDirty = false

        if state then
            Connections.NoclipConns = {}
            local function trackCharacter(char)
                if not char then return end
                for _, part in ipairs(char:GetDescendants()) do
                    if part:IsA("BasePart") then
                        part.CanCollide = false
                        NoclipParts[#NoclipParts + 1] = part
                    end
                end
                table.insert(Connections.NoclipConns, char.DescendantAdded:Connect(function(desc)
                    if State.Noclip and desc:IsA("BasePart") then
                        desc.CanCollide = false
                        NoclipParts[#NoclipParts + 1] = desc
                    end
                end))
            end

            trackCharacter(LocalPlayer.Character)
            table.insert(Connections.NoclipConns, LocalPlayer.CharacterAdded:Connect(trackCharacter))

            local acc = 0
            table.insert(Connections.NoclipConns, RunService.Heartbeat:Connect(function(dt)
                acc = acc + dt
                if acc < 0.12 then return end
                acc = 0
                for i = #NoclipParts, 1, -1 do
                    local part = NoclipParts[i]
                    if not part or not part.Parent then
                        table.remove(NoclipParts, i)
                    elseif part.CanCollide then
                        part.CanCollide = false
                    end
                end
            end))
        end
    end
})

Tabs.PlayerTab:Section({ Title = "地图与画质优化" })

local OriginalWalls = setmetatable({}, { __mode = "k" })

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
                    if desc.CanCollide then desc.CanCollide = false end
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

local OriginalLighting = {
    Brightness = Lighting.Brightness,
    ClockTime = Lighting.ClockTime,
    FogEnd = Lighting.FogEnd,
    GlobalShadows = Lighting.GlobalShadows,
}

Tabs.PlayerTab:Toggle({
    Title = "全局高亮 (Fullbright)",
    Value = false,
    Callback = function(state)
        State.Fullbright = state
        DisconnectKey("FullbrightConn")

        if state then
            OriginalLighting.Brightness = Lighting.Brightness
            OriginalLighting.ClockTime = Lighting.ClockTime
            OriginalLighting.FogEnd = Lighting.FogEnd
            OriginalLighting.GlobalShadows = Lighting.GlobalShadows

            local last = 0
            local function applyBright()
                if Lighting.Brightness ~= 2 then Lighting.Brightness = 2 end
                if Lighting.ClockTime ~= 14 then Lighting.ClockTime = 14 end
                if Lighting.FogEnd ~= 100000 then Lighting.FogEnd = 100000 end
                if Lighting.GlobalShadows then Lighting.GlobalShadows = false end
            end
            applyBright()
            Connections.FullbrightConn = Lighting.Changed:Connect(function()
                if not State.Fullbright then return end
                local t = now()
                if t - last < 0.3 then return end
                last = t
                applyBright()
            end)
        else
            Lighting.Brightness = OriginalLighting.Brightness
            Lighting.ClockTime = OriginalLighting.ClockTime
            Lighting.FogEnd = OriginalLighting.FogEnd
            Lighting.GlobalShadows = OriginalLighting.GlobalShadows
        end
    end
})

Tabs.PlayerTab:Section({ Title = "性能与开销监控" })

local PerfParagraph = Tabs.PlayerTab:Paragraph({
    Title = "实时资源占用",
    Desc = "统计中..."
})

local function CountConnections()
    local n = 0
    for _, v in pairs(Connections) do
        if type(v) == "table" then
            n = n + #v
        else
            n = n + 1
        end
    end
    return n
end

task.spawn(function()
    local lastText = nil
    while true do
        task.wait(1)
        local text = string.format(
            "僵尸缓存 %d 只  |  透视高亮 %d/%d  |  武器表 %d/%d  |  活跃连接 %d",
            #ZombieArray, ZombieHLCount, State.ZombieESPMax, WeaponListN, MAX_WEAPON_TABLES, CountConnections()
        )
        if text ~= lastText then
            lastText = text
            pcall(function() PerfParagraph:SetDesc(text) end)
        end
    end
end)

Window:SelectTab(1)
