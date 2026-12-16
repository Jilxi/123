-- src
local WindUI = loadstring(game:HttpGet("https://github.com/Footagesus/WindUI/releases/latest/download/main.lua"))()

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LocalPlayer = Players.LocalPlayer

local function safeRequire(parent, childName, timeout)
    if not parent then return nil end
    local obj = timeout and parent:WaitForChild(childName, timeout) or parent:FindFirstChild(childName)
    if not obj then return nil end
    local ok, res = pcall(require, obj)
    return ok and res or nil
end

local PlayerScripts = LocalPlayer:WaitForChild("PlayerScripts", 10)
local SPClient = PlayerScripts and PlayerScripts:WaitForChild("SPClient", 10)
local SPFolder = ReplicatedStorage:FindFirstChild("SP")

local State      = safeRequire(SPClient, "State", 5)
local Drive      = safeRequire(SPClient, "Drive", 5)
local SnowRender = safeRequire(SPClient, "SnowRender", 5)
local AutoPlow   = safeRequire(SPClient, "AutoPlow", 5)
local Format     = safeRequire(SPFolder, "Format", 5)

local Settings = {
    AutoPlow          = false,
    AutoDump          = false,
    DumpThreshold     = 100,
    AutoUnstick       = false,
    InstantPrompt     = false,
    CustomYardCF      = nil,
    DumpZoneBlacklist = { "HQ", "LotPaving", "HQ(LotPaving)" },
    Running           = true
}

local function gradient(text, startColor, endColor)
    local result = ""
    local length = #text
    for i = 1, length do
        local t = (i - 1) / math.max(length - 1, 1)
        local r = math.floor((startColor.R + (endColor.R - startColor.R) * t) * 255)
        local g = math.floor((startColor.G + (endColor.G - startColor.G) * t) * 255)
        local b = math.floor((startColor.B + (endColor.B - startColor.B) * t) * 255)
        local char = text:sub(i, i)
        result = result .. string.format('<font color="rgb(%d,%d,%d)">%s</font>', r, g, b, char)
    end
    return result
end

local function normalizeStr(s)
    return tostring(s or ""):lower():gsub("%s+", "")
end

local function isZoneBlacklisted(siteName, partName)
    local sNorm = normalizeStr(siteName)
    local pNorm = normalizeStr(partName)
    local comboNorm = normalizeStr(tostring(siteName or "") .. "(" .. tostring(partName or "") .. ")")

    for _, blocked in ipairs(Settings.DumpZoneBlacklist) do
        local bNorm = normalizeStr(blocked)
        if bNorm ~= "" then
            if (sNorm ~= "" and sNorm:find(bNorm, 1, true))
                or (pNorm ~= "" and pNorm:find(bNorm, 1, true))
                or (comboNorm ~= "" and comboNorm:find(bNorm, 1, true)) then
                return true
            end
        end
    end
    return false
end

local function getVehicleInfo()
    local char = LocalPlayer.Character
    if not char then return nil, nil, nil end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local hrp = char:FindFirstChild("HumanoidRootPart")

    if hum and hum.SeatPart then
        local seat = hum.SeatPart
        local model = seat:FindFirstAncestorOfClass("Model")
        if model and model ~= workspace and model ~= char then
            local root = model.PrimaryPart or seat
            return model, seat, root
        end
    end

    for _, obj in ipairs(workspace:GetChildren()) do
        if obj:IsA("Model") and obj ~= char then
            if obj:GetAttribute("Owner") == LocalPlayer.UserId or obj.Name == (LocalPlayer.Name .. "'s Truck") then
                local seat = obj:FindFirstChildWhichIsA("Seat", true) or obj:FindFirstChildWhichIsA("VehicleSeat", true)
                local root = obj.PrimaryPart or seat or obj:FindFirstChildWhichIsA("BasePart", true)
                if root then
                    return obj, seat, root
                end
            end
        end
    end

    return nil, nil, hrp
end

local function teleportTarget(targetCFrame)
    local vehicle = getVehicleInfo()
    local char = LocalPlayer.Character
    local targetModel = vehicle or char
    if not targetModel then return false end

    local pivotCF = targetModel:GetPivot()
    local boxCF, boxSize = targetModel:GetBoundingBox()
    local bottomOffset = pivotCF.Position.Y - (boxCF.Position.Y - boxSize.Y * 0.5)
    local finalPos = targetCFrame.Position + Vector3.new(0, math.max(bottomOffset, 1.5), 0)
    local _, yaw, _ = pivotCF:ToEulerAnglesYXZ()
    local finalCF = CFrame.new(finalPos) * CFrame.Angles(0, yaw, 0)

    targetModel:PivotTo(finalCF)
    for _, part in ipairs(targetModel:GetDescendants()) do
        if part:IsA("BasePart") then
            part.AssemblyLinearVelocity = Vector3.zero
            part.AssemblyAngularVelocity = Vector3.zero
        end
    end
    return true
end

local CachedDumpZones = {}

local function scanDumpZones()
    local zones = {}
    local map = workspace:FindFirstChild("Map")
    local sites = map and map:FindFirstChild("Sites")

    if sites then
        for _, site in ipairs(sites:GetChildren()) do
            if site.Name ~= "Displays" and not isZoneBlacklisted(site.Name, "") then
                local bestPad = nil
                local bestScore = -1

                for _, desc in ipairs(site:GetDescendants()) do
                    if desc:IsA("BasePart") and not isZoneBlacklisted(site.Name, desc.Name) then
                        local n = desc.Name:lower()
                        local pn = desc.Parent and desc.Parent.Name:lower() or ""
                        local hasTouch = desc:FindFirstChildOfClass("TouchTransmitter") ~= nil
                        local isFlat = desc.Size.X >= 10 and desc.Size.Z >= 10 and desc.Size.Y <= 8

                        local isIgnored = n:find("sign") or n:find("post") or n:find("fence")
                            or n:find("wall") or n:find("roof") or n:find("prompt")
                            or n:find("paving") or pn:find("display") or pn:find("lamp")

                        if not isIgnored then
                            local score = 0
                            if hasTouch then score = score + 100 end
                            if n:find("dump") or n:find("yard") or n:find("drop") or n:find("sell") or n:find("zone") then
                                score = score + 50
                            end
                            if pn:find("dump") or pn:find("yard") or pn:find("drop") or pn:find("sell") then
                                score = score + 30
                            end
                            if isFlat then
                                score = score + math.min((desc.Size.X * desc.Size.Z) / 50, 40)
                            end

                            if score > bestScore and (hasTouch or isFlat) then
                                bestScore = score
                                bestPad = desc
                            end
                        end
                    end
                end

                if bestPad then
                    local topCenter = bestPad.Position + Vector3.new(0, bestPad.Size.Y * 0.5, 0)
                    table.insert(zones, {
                        name     = site.Name .. "(" .. bestPad.Name .. ")",
                        siteName = site.Name,
                        partName = bestPad.Name,
                        part     = bestPad,
                        pos      = topCenter
                    })
                end
            end
        end
    end

    if #zones == 0 and AutoPlow and type(getupvalues or debug.getupvalues) == "function" then
        local getUp = getupvalues or debug.getupvalues
        for _, fn in pairs(AutoPlow) do
            if type(fn) == "function" then
                local ok, ups = pcall(getUp, fn)
                if ok and type(ups) == "table" then
                    for _, val in pairs(ups) do
                        if type(val) == "table" then
                            for idx, item in pairs(val) do
                                local p = nil
                                local sName = "AI倾倒点"
                                local pName = tostring(idx)
                                if typeof(item) == "Vector3" then
                                    p = item
                                elseif typeof(item) == "CFrame" then
                                    p = item.Position
                                elseif typeof(item) == "Instance" and item:IsA("BasePart") then
                                    p = item.Position + Vector3.new(0, item.Size.Y * 0.5, 0)
                                    sName = item.Parent and item.Parent.Name or sName
                                    pName = item.Name
                                end
                                if p and not isZoneBlacklisted(sName, pName) then
                                    table.insert(zones, {
                                        name     = sName .. "(" .. pName .. ")",
                                        siteName = sName,
                                        partName = pName,
                                        part     = typeof(item) == "Instance" and item or nil,
                                        pos      = p
                                    })
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    CachedDumpZones = zones
    return zones
end

local function getNearestDumpZone()
    if Settings.CustomYardCF then
        return {
            name = "自定义绑定倾倒点",
            siteName = "Custom",
            partName = "Custom",
            pos = Settings.CustomYardCF.Position,
            cf = Settings.CustomYardCF
        }
    end

    if #CachedDumpZones == 0 then
        scanDumpZones()
    end

    local _, _, root = getVehicleInfo()
    local myPos = root and root.Position or Vector3.zero
    local bestZone = nil
    local bestDist = math.huge

    for _, z in ipairs(CachedDumpZones) do
        if not isZoneBlacklisted(z.siteName, z.partName) then
            local p = (z.part and z.part.Parent) and (z.part.Position + Vector3.new(0, z.part.Size.Y * 0.5, 0)) or z.pos
            local dist = (p - myPos).Magnitude
            if dist < bestDist then
                bestDist = dist
                bestZone = {
                    name = z.name,
                    siteName = z.siteName,
                    partName = z.partName,
                    part = z.part,
                    pos = p
                }
            end
        end
    end

    return bestZone
end

local origStateAct = State and State.act
local isDumping = false

local function performSmartDump(returnAfterSell)
    if isDumping then return false, "正在结算中" end
    local loadBefore = tonumber(LocalPlayer:GetAttribute("Load")) or 0
    if loadBefore <= 0 then
        return false, "当前载雪量为 0"
    end

    isDumping = true
    local sold = false
    local reason = ""

    local ok, err = pcall(function()
        if origStateAct then
            origStateAct("dumpNow")
            task.wait(0.25)
        end

        local loadNow = tonumber(LocalPlayer:GetAttribute("Load")) or 0
        if loadNow < loadBefore then
            sold = true
            reason = "远程直接结算成功"
            return
        end

        local zone = getNearestDumpZone()
        local vehicle, _, root = getVehicleInfo()
        local targetModel = vehicle or LocalPlayer.Character

        if not (zone and targetModel and root) then
            reason = "未找到有效倾倒区，请在[地图与传送]手动绑定倾倒点"
            return
        end

        local wasAutopilot = Drive and Drive.autopilot
        if wasAutopilot and Drive.setAutopilot then
            Drive.setAutopilot(false)
        end

        local savedCF = targetModel:GetPivot()
        local yardCF = CFrame.new(zone.pos)

        teleportTarget(yardCF)

        local startTime = os.clock()
        local step = 0
        while Settings.Running and (os.clock() - startTime) < 3.5 do
            step = step + 1
            local jitter = (step % 2 == 0) and Vector3.new(0.4, -0.5, 0.4) or Vector3.new(-0.4, -0.5, -0.4)
            teleportTarget(CFrame.new(zone.pos + jitter))

            if origStateAct then
                origStateAct("dumpNow")
            end

            if zone.part and root and type(firetouchinterest) == "function" then
                pcall(function()
                    firetouchinterest(root, zone.part, 0)
                    firetouchinterest(root, zone.part, 1)
                end)
            end

            task.wait(0.22)

            local currentLoad = tonumber(LocalPlayer:GetAttribute("Load")) or 0
            if currentLoad < loadBefore then
                sold = true
                reason = "已在 [" .. zone.name .. "] 成功出售"
                task.wait(0.15)
                break
            end
        end

        if not sold then
            reason = "结算超时（当前目标: " .. zone.name .. "），建议手动绑定倾倒点"
        end

        if returnAfterSell ~= false then
            teleportTarget(savedCF)
            task.wait(0.1)
        end

        if (wasAutopilot or Settings.AutoPlow) and Drive and Drive.setAutopilot then
            Drive.setAutopilot(true)
        end
    end)

    isDumping = false
    if not ok then
        return false, tostring(err)
    end
    return sold, reason
end

local Window = WindUI:CreateWindow({
    Title = "除雪模拟器",
    Icon = "monitor",
    Author = gradient("SPClientv3.2", Color3.fromHex("#00F5D4"), Color3.fromHex("#00BBF9")),
    Folder = "SnowPlowHub",
    Size = UDim2.fromOffset(580, 460),
    Transparent = true,
    Theme = "Dark",
    User = {
        Enabled = true,
        Anonymous = false
    },
    SideBarWidth = 185,
    HasOutline = true,
})

Window:EditOpenButton({
    Title = "Tailor Hub",
    Icon = "monitor",
    CornerRadius = UDim.new(0, 14),
    StrokeThickness = 2,
    Color = ColorSequence.new(
        Color3.fromHex("#00BBF9"),
        Color3.fromHex("#00F5D4")
    ),
    Draggable = true,
})

local Tabs = {
    FarmTab     = Window:Tab({ Title = "自动农场",   Icon = "toggle-left",     Desc = "自动铲雪、闭环出售与状态监控" }),
    MapTab      = Window:Tab({ Title = "地图与传送", Icon = "mouse-pointer-2", Desc = "倾倒区校准、手动绑定与金雪传送" }),
    Divider1    = Window:Divider(),
    SettingsTab = Window:Tab({ Title = "界面设置",   Icon = "settings",        Desc = "主题、透明度与快捷键配置", ShowTabTitle = true }),
}

Window:SelectTab(1)

Tabs.FarmTab:Section({ Title = "实时状态监控" })

local StatusParagraph = Tabs.FarmTab:Paragraph({
    Title = "当前铲雪车数据",
    Desc = "正在初始化扫描...",
    Image = "info",
    ImageSize = 30
})

Tabs.FarmTab:Section({ Title = "自动化挂机" })

Tabs.FarmTab:Toggle({
    Title = "启用 AI 自动铲雪 (AutoPlow)",
    Desc = "自动寻路清理积雪与金雪",
    Icon = "check",
    Value = false,
    Callback = function(state)
        Settings.AutoPlow = state
        if Drive and Drive.setAutopilot then
            pcall(function()
                Drive.setAutopilot(state)
                if state and Drive.setBlade then
                    Drive.setBlade(true)
                end
            end)
        end
    end
})

Tabs.FarmTab:Toggle({
    Title = "自动往返倾倒结算 (Auto Dump)",
    Desc = "载雪达到阈值后自动传至有效倾倒中心，确认售出后再传回原位",
    Icon = "check",
    Value = false,
    Callback = function(state)
        Settings.AutoDump = state
    end
})

Tabs.FarmTab:Slider({
    Title = "自动倾倒载雪阈值 (Load)",
    Value = {
        Min = 10,
        Max = 15000,
        Default = 100,
    },
    Callback = function(value)
        Settings.DumpThreshold = value
    end
})

Tabs.FarmTab:Toggle({
    Title = "卡死自动脱困 (Auto Unstick)",
    Desc = "挂机期间若车辆速度停滞超过 6 秒，自动执行脱困重置",
    Icon = "check",
    Value = false,
    Callback = function(state)
        Settings.AutoUnstick = state
    end
})

Tabs.FarmTab:Section({ Title = "快捷出售操作" })

Tabs.FarmTab:Button({
    Title = "立即往返出售当前积雪 (售完回原位)",
    Desc = "传送至倾倒区中心并等待服务端确认清空后自动返回",
    Callback = function()
        task.spawn(function()
            local ok, msg = performSmartDump(true)
            WindUI:Notify({
                Title = ok and "出售成功" or "出售提示",
                Content = msg,
                Icon = ok and "check" or "info",
                Duration = 3
            })
        end)
    end
})

Tabs.FarmTab:Button({
    Title = "车辆卡死脱离 (Unstick)",
    Desc = "当铲雪车翻车或卡进地形时使用",
    Callback = function()
        if origStateAct then
            task.spawn(origStateAct, "unstick")
        end
    end
})

Tabs.MapTab:Section({ Title = "倾倒区传送" })

Tabs.MapTab:Button({
    Title = "传送至最近有效倾倒区中心",
    Desc = "跳过非倾倒区域，直接传送至识别出的倾倒区正中心",
    Callback = function()
        scanDumpZones()
        local zone = getNearestDumpZone()
        if zone then
            teleportTarget(CFrame.new(zone.pos))
            WindUI:Notify({
                Title = "已到达倾倒区",
                Content = "目标: " .. zone.name,
                Icon = "check",
                Duration = 3
            })
        else
            WindUI:Notify({
                Title = "未识别到有效倾倒区",
                Content = "请手动开进任意 Snow Yard 后点击下方绑定按钮",
                Icon = "triangle-alert",
                Duration = 4
            })
        end
    end
})

Tabs.MapTab:Button({
    Title = "将当前位置设为专属倾倒点",
    Desc = "手动开进倾倒场中心后点击此按钮，后续出售将 100% 精准传至此坐标",
    Callback = function()
        local vehicle, _, root = getVehicleInfo()
        local cf = (vehicle and vehicle:GetPivot()) or (root and root.CFrame)
        if cf then
            Settings.CustomYardCF = cf
            WindUI:Notify({
                Title = "倾倒点已锁定",
                Content = string.format("坐标: %.0f, %.0f, %.0f", cf.X, cf.Y, cf.Z),
                Icon = "check",
                Duration = 3
            })
        end
    end
})

Tabs.MapTab:Button({
    Title = "清除自定义倾倒点 (恢复自动识别)",
    Callback = function()
        Settings.CustomYardCF = nil
        scanDumpZones()
        WindUI:Notify({ Title = "已重置", Content = "已恢复自动识别最近有效倾倒区", Icon = "info", Duration = 2 })
    end
})

Tabs.MapTab:Section({ Title = "环境与积雪" })

Tabs.MapTab:Button({
    Title = "传送至金色积雪 (8倍现金)",
    Desc = "读取 SnowRender.goldSegs 坐标并将车辆传送过去",
    Callback = function()
        if not SnowRender or not SnowRender.goldSegs then
            WindUI:Notify({ Title = "提示", Content = "无法访问金雪数据", Icon = "info", Duration = 3 })
            return
        end

        local ok, segs = pcall(function()
            return type(SnowRender.goldSegs) == "function" and SnowRender.goldSegs() or SnowRender.goldSegs
        end)
        local targetPos = nil

        if ok and type(segs) == "table" then
            for _, v in pairs(segs) do
                if typeof(v) == "Vector3" then
                    targetPos = v
                    break
                elseif typeof(v) == "CFrame" then
                    targetPos = v.Position
                    break
                elseif typeof(v) == "Instance" and v:IsA("BasePart") then
                    targetPos = v.Position
                    break
                elseif type(v) == "table" then
                    targetPos = v.pos or v.Pos or v.position or v.Position or (v.cf and v.cf.Position)
                    if targetPos then break end
                end
            end
        end

        if targetPos then
            teleportTarget(CFrame.new(targetPos + Vector3.new(0, 3, 0)))
            WindUI:Notify({ Title = "传送成功", Content = "已传送至金色积雪区域！", Icon = "check", Duration = 3 })
        else
            WindUI:Notify({ Title = "未找到金雪", Content = "当前地图暂无活跃的金雪段", Icon = "info", Duration = 3 })
        end
    end
})

Tabs.MapTab:Button({
    Title = "移除松树与路灯碰撞 (防撞车)",
    Desc = "禁用 Map.Pines 与 StreetLamp 的碰撞体积，铲雪不再减速",
    Callback = function()
        local count = 0
        local map = workspace:FindFirstChild("Map")
        if map then
            for _, folderName in ipairs({ "Pines", "Roads" }) do
                local folder = map:FindFirstChild(folderName)
                if folder then
                    for _, desc in ipairs(folder:GetDescendants()) do
                        if desc:IsA("BasePart") and (folderName == "Pines" or desc:FindFirstAncestor("StreetLamp")) then
                            desc.CanCollide = false
                            count = count + 1
                        end
                    end
                end
            end
        end
        WindUI:Notify({
            Title = "障碍清理完成",
            Content = string.format("已禁用 %d 个树木/路灯零件碰撞", count),
            Icon = "check",
            Duration = 3
        })
    end
})

Tabs.MapTab:Toggle({
    Title = "零延迟交互 (Instant ProximityPrompt)",
    Icon = "check",
    Value = false,
    Callback = function(state)
        Settings.InstantPrompt = state
        if state then
            for _, v in ipairs(workspace:GetDescendants()) do
                if v:IsA("ProximityPrompt") then
                    v.HoldDuration = 0
                end
            end
        end
    end
})

Tabs.SettingsTab:Section({ Title = "外观与控制" })

local themeValues = {}
pcall(function()
    for name, _ in pairs(WindUI:GetThemes()) do
        table.insert(themeValues, name)
    end
end)
if #themeValues == 0 then themeValues = { "Dark", "Light" } end

local okTheme, currentTheme = pcall(function() return WindUI:GetCurrentTheme() end)
Tabs.SettingsTab:Dropdown({
    Title = "界面主题",
    Values = themeValues,
    Value = (okTheme and currentTheme) or "Dark",
    Callback = function(theme)
        pcall(function() WindUI:SetTheme(theme) end)
    end
})

local okTrans, currentTrans = pcall(function() return WindUI:GetTransparency() end)
Tabs.SettingsTab:Toggle({
    Title = "窗口半透明背景",
    Value = okTrans and currentTrans or true,
    Callback = function(state)
        pcall(function() Window:ToggleTransparency(state) end)
    end
})

Tabs.SettingsTab:Keybind({
    Title = "隐藏 / 显示界面快捷键",
    Value = "RightShift",
    Callback = function(key)
        if Enum.KeyCode[key] then
            pcall(function() Window:SetToggleKey(Enum.KeyCode[key]) end)
        end
    end
})

Tabs.SettingsTab:Button({
    Title = "卸载脚本并恢复默认状态",
    Callback = function()
        Settings.Running = false
        Settings.AutoPlow = false
        Settings.AutoDump = false
        if Drive and Drive.setAutopilot then
            pcall(function() Drive.setAutopilot(false) end)
        end
        Window:Destroy()
    end
})

workspace.DescendantAdded:Connect(function(desc)
    if Settings.Running and Settings.InstantPrompt and desc:IsA("ProximityPrompt") then
        desc.HoldDuration = 0
    end
end)

task.spawn(scanDumpZones)

task.spawn(function()
    local stuckTimer = 0
    while Settings.Running do
        local currentLoad = tonumber(LocalPlayer:GetAttribute("Load")) or 0
        local _, _, root = getVehicleInfo()
        local realSpeed = root and Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude or 0
        local plowMode = "空闲"
        local ptsCount = 0

        if AutoPlow and AutoPlow.info then
            local ok, info = pcall(AutoPlow.info)
            if ok and type(info) == "table" then
                plowMode = tostring(info.mode or "空闲")
                ptsCount = info.pts and #info.pts or 0
            end
        end

        local cashStr = "未知"
        if State and State.data and State.data.cash then
            cashStr = (Format and Format.cash) and Format.cash(State.data.cash) or tostring(State.data.cash)
        end

        local yardInfo = Settings.CustomYardCF and "已手动绑定" or (tostring(#CachedDumpZones) .. " 个有效")

        pcall(function()
            StatusParagraph:SetDesc(string.format(
                "当前现金: %s  |  当前载雪: %d / %d\n实际车速: %.1f  |  AI 模式: %s (点: %d)  |  倾倒区: %s",
                cashStr,
                currentLoad,
                Settings.DumpThreshold,
                realSpeed,
                plowMode,
                ptsCount,
                yardInfo
            ))
        end)

        if Settings.AutoDump and currentLoad >= Settings.DumpThreshold and not isDumping then
            task.spawn(performSmartDump, true)
        end

        if Settings.AutoPlow and not isDumping then
            if Drive and Drive.setAutopilot and not Drive.autopilot then
                pcall(function() Drive.setAutopilot(true) end)
            end
            if Settings.AutoUnstick then
                if realSpeed < 1.5 then
                    stuckTimer = stuckTimer + 0.5
                    if stuckTimer >= 6 and origStateAct then
                        stuckTimer = 0
                        pcall(function() origStateAct("unstick") end)
                    end
                else
                    stuckTimer = 0
                end
            end
        else
            stuckTimer = 0
        end

        task.wait(0.5)
    end
end)

WindUI:Notify({
    Title = "加载完成",
    Content = "脚本已就绪",
    Icon = "check",
    Duration = 3
})
