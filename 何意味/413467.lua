local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")
local HttpService = game:GetService("HttpService")

local lplr = Players.LocalPlayer

local UI_NAME = "AccessoryHubUI"
local SAVE_DIR = "AccessoryHub"
local SAVE_FILE = SAVE_DIR .. "/config.json"
local DEFAULT_SOURCE = "6035145364"

local env = (getgenv and getgenv()) or _G
if env.__AccessoryHubCleanup then
    pcall(env.__AccessoryHubCleanup)
end

local function getUiParent()
    if gethui then
        local ok, ui = pcall(gethui)
        if ok and typeof(ui) == "Instance" then return ui end
    end
    local ok = pcall(function() return CoreGui.Name end)
    if ok then return CoreGui end
    return lplr:WaitForChild("PlayerGui")
end

local function removeOld(parent)
    local old = parent and parent:FindFirstChild(UI_NAME)
    if old then old:Destroy() end
end
pcall(removeOld, CoreGui)
if gethui then pcall(function() removeOld(gethui()) end) end

local function newBin()
    local items = {}
    return {
        add = function(_, obj)
            items[#items + 1] = obj
            return obj
        end,
        clean = function()
            for i = #items, 1, -1 do
                local obj = items[i]
                items[i] = nil
                local t = typeof(obj)
                if t == "RBXScriptConnection" then
                    obj:Disconnect()
                elseif t == "Instance" then
                    obj:Destroy()
                elseif t == "function" then
                    pcall(obj)
                end
            end
        end,
    }
end

local function make(class, props, parent)
    local inst = Instance.new(class)
    for k, v in pairs(props) do
        inst[k] = v
    end
    inst.Parent = parent
    return inst
end

local mainBin = newBin()

local config = {
    source = DEFAULT_SOURCE,
    texture = "rbxassetid://" .. DEFAULT_SOURCE,
    isVideo = false,
}

local function ensureFolder()
    if makefolder and isfolder and not isfolder(SAVE_DIR) then
        makefolder(SAVE_DIR)
    end
end

local function loadConfig()
    if not (isfile and readfile) then return end
    pcall(function()
        if isfile(SAVE_FILE) then
            local data = HttpService:JSONDecode(readfile(SAVE_FILE))
            if type(data) == "table" and type(data.source) == "string" and data.source ~= "" then
                config.source = data.source
            end
        end
    end)
end

local function saveConfig()
    if not writefile then return end
    pcall(function()
        ensureFolder()
        writefile(SAVE_FILE, HttpService:JSONEncode({ source = config.source }))
    end)
end

local function resolveTexture(raw)
    local src = tostring(raw or "")
    src = src:gsub("^%s+", ""):gsub("%s+$", "")
    if src == "" then
        return nil, false, "内容为空"
    end

    local lower = src:lower()
    local isVideo = lower:find("%.webm") ~= nil

    if src:match("^%d+$") then
        return "rbxassetid://" .. src, false
    end

    if lower:match("^rbxassetid://") or lower:match("^rbxasset://") then
        return src, isVideo
    end

    local id = src:match("roblox%.com/library/(%d+)")
        or src:match("roblox%.com/catalog/(%d+)")
        or src:match("roblox%.com/store/asset/(%d+)")
        or src:match("roblox%.com/asset/%?id=(%d+)")
    if id then
        return "rbxassetid://" .. id, false
    end

    local gca = getcustomasset or getsynasset

    if isfile and gca then
        local okFile, exists = pcall(isfile, src)
        if okFile and exists then
            local ok, asset = pcall(gca, src)
            if ok and asset then
                return asset, isVideo
            end
            return nil, false, "本地文件无法读取"
        end
    end

    if lower:match("^https?://") then
        if not (writefile and gca) then
            return nil, false, "执行器不支持外部链接"
        end
        local ok, data = pcall(function()
            return game:HttpGet(src)
        end)
        if not ok or type(data) ~= "string" or #data == 0 then
            return nil, false, "下载失败, 请检查链接"
        end

        local hash = 5381
        for i = 1, #src do
            hash = (hash * 33 + src:byte(i)) % 4294967296
        end
        local ext = isVideo and "webm" or "png"
        local path = string.format("%s/pattern_%d.%s", SAVE_DIR, hash, ext)

        local okWrite = pcall(function()
            ensureFolder()
            writefile(path, data)
        end)
        if not okWrite then
            return nil, false, "写入缓存失败"
        end

        local okAsset, asset = pcall(gca, path)
        if okAsset and asset then
            return asset, isVideo
        end
        return nil, false, "转换资源失败"
    end

    return nil, false, "无法识别, 请输入ID或链接"
end

local hat = { enabled = false, part = nil, weld = nil, fp = nil }

local function destroyHat()
    if hat.weld then hat.weld:Destroy() hat.weld = nil end
    if hat.part then hat.part:Destroy() hat.part = nil end
    hat.fp = nil
end

local function attachHat(char)
    local head = char:WaitForChild("Head", 5)
    if not head or not hat.enabled or not hat.part then return end

    hat.part.Parent = Workspace.CurrentCamera
    hat.part.CFrame = head.CFrame * CFrame.new(0, 1, 0)
    hat.part.AssemblyLinearVelocity = Vector3.zero

    if hat.weld then hat.weld:Destroy() end
    hat.weld = make("WeldConstraint", {
        Part0 = hat.part,
        Part1 = head,
    }, hat.part)
end

local function setHat(state)
    hat.enabled = state
    destroyHat()
    if not state then return end

    local part = make("MeshPart", {
        Name = "ChinaHat",
        Size = Vector3.new(3, 0.7, 3),
        Material = Enum.Material.SmoothPlastic,
        Color = Color3.fromRGB(200, 170, 100),
        CanCollide = false,
        CanQuery = false,
        CanTouch = false,
        Massless = true,
        CastShadow = false,
        Transparency = 0.3,
    }, nil)
    pcall(function()
        part.MeshId = "http://www.roblox.com/asset/?id=1778999"
    end)
    part.Parent = Workspace.CurrentCamera
    hat.part = part

    local char = lplr.Character
    if char then task.spawn(attachHat, char) end
end

local cape = { enabled = false, part = nil, motor = nil, faces = {}, fp = nil }

local function clearFaces()
    for _, sg in ipairs(cape.faces) do
        sg:Destroy()
    end
    cape.faces = {}
end

local function buildFaces()
    if not cape.part then return end
    clearFaces()

    for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
        local sg = make("SurfaceGui", {
            Face = face,
            SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
            LightInfluence = 0,
            Adornee = cape.part,
        }, cape.part)

        if config.isVideo then
            local video = make("VideoFrame", {
                Video = config.texture,
                Size = UDim2.fromScale(1, 1),
                BackgroundTransparency = 1,
                Looped = true,
                Volume = 0,
            }, sg)
            pcall(function() video:Play() end)
        else
            make("ImageLabel", {
                Image = config.texture,
                Size = UDim2.fromScale(1, 1),
                BackgroundTransparency = 1,
                ScaleType = Enum.ScaleType.Stretch,
            }, sg)
        end

        cape.faces[#cape.faces + 1] = sg
    end
    cape.fp = nil
end

local function createCapeMotor(char)
    if not cape.enabled or not cape.part then return end

    local hum = char:WaitForChild("Humanoid", 5)
    local torsoName = (hum and hum.RigType == Enum.HumanoidRigType.R6) and "Torso" or "UpperTorso"
    local torso = char:WaitForChild(torsoName, 5)
    if not torso or not cape.enabled or not cape.part then return end

    if cape.motor then cape.motor:Destroy() end
    cape.part.Parent = Workspace.CurrentCamera

    local motor = Instance.new("Motor6D")
    motor.MaxVelocity = 0.08
    motor.Part0 = cape.part
    motor.Part1 = torso
    motor.C0 = CFrame.new(0, 2, 0) * CFrame.Angles(0, math.rad(-90), 0)
    motor.C1 = CFrame.new(0, torso.Size.Y / 2, 0.45) * CFrame.Angles(0, math.rad(90), 0)
    motor.Parent = cape.part
    cape.motor = motor
end

local function destroyCape()
    if cape.motor then cape.motor:Destroy() cape.motor = nil end
    clearFaces()
    if cape.part then cape.part:Destroy() cape.part = nil end
    cape.fp = nil
end

local function setCape(state)
    cape.enabled = state
    destroyCape()
    if not state then return end

    cape.part = make("Part", {
        Name = "CapePart",
        Size = Vector3.new(2, 4, 0.1),
        CanCollide = false,
        CanQuery = false,
        CanTouch = false,
        Massless = true,
        CastShadow = false,
        Material = Enum.Material.SmoothPlastic,
        Color = Color3.new(),
    }, Workspace.CurrentCamera)

    buildFaces()

    local char = lplr.Character
    if char then task.spawn(createCapeMotor, char) end
end

mainBin:add(lplr.CharacterAdded:Connect(function(char)
    if hat.enabled then attachHat(char) end
    if cape.enabled then createCapeMotor(char) end
end))

mainBin:add(RunService.RenderStepped:Connect(function()
    local cam = Workspace.CurrentCamera
    if not cam then return end

    local firstPerson = (cam.CFrame.Position - cam.Focus.Position).Magnitude <= 0.6

    if hat.enabled and hat.part then
        if hat.fp ~= firstPerson then
            hat.fp = firstPerson
            hat.part.LocalTransparencyModifier = firstPerson and 1 or 0
        end
    end

    if cape.enabled and cape.part then
        if cape.fp ~= firstPerson then
            cape.fp = firstPerson
            cape.part.Transparency = firstPerson and 1 or 0
            for _, sg in ipairs(cape.faces) do
                sg.Enabled = not firstPerson
            end
        end

        local char = lplr.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        if root and cape.motor then
            local velo = math.min(root.AssemblyLinearVelocity.Magnitude, 90)
            cape.motor.DesiredAngle = math.rad(6) + math.rad(velo)
                + (velo > 1 and math.abs(math.cos(tick() * 5)) / 3 or 0)
        end
    end
end))

local COLORS = {
    panel = Color3.fromRGB(18, 18, 22),
    item = Color3.fromRGB(35, 35, 42),
    itemOn = Color3.fromRGB(45, 55, 50),
    text = Color3.fromRGB(220, 220, 225),
    title = Color3.fromRGB(240, 240, 245),
    mute = Color3.fromRGB(150, 150, 160),
    green = Color3.fromRGB(100, 220, 150),
    red = Color3.fromRGB(235, 100, 110),
    white = Color3.fromRGB(255, 255, 255),
}

local gui = make("ScreenGui", {
    Name = UI_NAME,
    ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, nil)
if syn and syn.protect_gui then pcall(syn.protect_gui, gui) end
gui.Parent = getUiParent()
mainBin:add(gui)

local mainFrame = make("Frame", {
    Name = "MainFrame",
    Size = UDim2.new(0, 176, 0, 0),
    AutomaticSize = Enum.AutomaticSize.Y,
    Position = UDim2.new(0.5, -88, 0.2, 0),
    BackgroundColor3 = COLORS.panel,
    BackgroundTransparency = 0.25,
    BorderSizePixel = 0,
}, gui)
make("UICorner", { CornerRadius = UDim.new(0, 10) }, mainFrame)
make("UIStroke", { Color = COLORS.white, Transparency = 0.85, Thickness = 1.2 }, mainFrame)
make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, mainFrame)

local titleBar = make("Frame", {
    Size = UDim2.new(1, 0, 0, 26),
    BackgroundTransparency = 1,
    LayoutOrder = 1,
}, mainFrame)

make("TextLabel", {
    Size = UDim2.new(1, -34, 1, 0),
    Position = UDim2.new(0, 8, 0, 0),
    Text = "配件中心",
    TextColor3 = COLORS.title,
    TextSize = 12,
    Font = Enum.Font.GothamBold,
    TextXAlignment = Enum.TextXAlignment.Left,
    BackgroundTransparency = 1,
}, titleBar)

local miniBtn = make("TextButton", {
    Size = UDim2.new(0, 22, 0, 22),
    Position = UDim2.new(1, -26, 0, 2),
    BackgroundTransparency = 1,
    Text = "—",
    TextColor3 = COLORS.mute,
    TextSize = 13,
    Font = Enum.Font.GothamBold,
}, titleBar)

local body = make("Frame", {
    Size = UDim2.new(1, 0, 0, 0),
    AutomaticSize = Enum.AutomaticSize.Y,
    BackgroundTransparency = 1,
    LayoutOrder = 2,
}, mainFrame)
make("UIListLayout", {
    SortOrder = Enum.SortOrder.LayoutOrder,
    Padding = UDim.new(0, 5),
}, body)
make("UIPadding", {
    PaddingLeft = UDim.new(0, 8),
    PaddingRight = UDim.new(0, 8),
    PaddingBottom = UDim.new(0, 8),
}, body)

local order = 0
local function nextOrder()
    order = order + 1
    return order
end

mainBin:add(miniBtn.MouseButton1Click:Connect(function()
    body.Visible = not body.Visible
    miniBtn.Text = body.Visible and "—" or "+"
end))

local dragging, dragInput, dragStart, startPos
mainBin:add(titleBar.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPos = mainFrame.Position
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then
                dragging = false
            end
        end)
    end
end))
mainBin:add(titleBar.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch then
        dragInput = input
    end
end))
mainBin:add(UserInputService.InputChanged:Connect(function(input)
    if input == dragInput and dragging then
        local delta = input.Position - dragStart
        mainFrame.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y
        )
    end
end))

local function createToggle(text, callback)
    local btn = make("TextButton", {
        Size = UDim2.new(1, 0, 0, 28),
        BackgroundColor3 = COLORS.item,
        BackgroundTransparency = 0.3,
        Text = "",
        AutoButtonColor = false,
        LayoutOrder = nextOrder(),
    }, body)
    make("UICorner", { CornerRadius = UDim.new(0, 6) }, btn)
    make("UIStroke", { Color = COLORS.white, Transparency = 0.92 }, btn)

    make("TextLabel", {
        Size = UDim2.new(0.6, 0, 1, 0),
        Position = UDim2.new(0, 8, 0, 0),
        Text = text,
        TextColor3 = COLORS.text,
        TextSize = 11,
        Font = Enum.Font.GothamMedium,
        TextXAlignment = Enum.TextXAlignment.Left,
        BackgroundTransparency = 1,
    }, btn)

    local status = make("TextLabel", {
        Size = UDim2.new(0.3, 0, 1, 0),
        Position = UDim2.new(0.7, -8, 0, 0),
        Text = "OFF",
        TextColor3 = COLORS.mute,
        TextSize = 10,
        Font = Enum.Font.GothamBold,
        TextXAlignment = Enum.TextXAlignment.Right,
        BackgroundTransparency = 1,
    }, btn)

    local active = false
    btn.MouseButton1Click:Connect(function()
        active = not active
        status.Text = active and "ON" or "OFF"
        status.TextColor3 = active and COLORS.green or COLORS.mute
        btn.BackgroundColor3 = active and COLORS.itemOn or COLORS.item
        callback(active)
    end)
end

local function createButton(text, color, parent, size, position, layoutOrder)
    local b = make("TextButton", {
        Size = size,
        Position = position or UDim2.new(),
        BackgroundColor3 = color,
        BackgroundTransparency = 0.2,
        Text = text,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 11,
        Font = Enum.Font.GothamBold,
        LayoutOrder = layoutOrder or 0,
    }, parent)
    make("UICorner", { CornerRadius = UDim.new(0, 6) }, b)
    return b
end

createToggle("斗笠", setHat)
createToggle("披风", setCape)

make("TextLabel", {
    Size = UDim2.new(1, 0, 0, 12),
    Text = "披风背面图案",
    TextColor3 = COLORS.mute,
    TextSize = 10,
    Font = Enum.Font.GothamMedium,
    TextXAlignment = Enum.TextXAlignment.Left,
    BackgroundTransparency = 1,
    LayoutOrder = nextOrder(),
}, body)

local input = make("TextBox", {
    Size = UDim2.new(1, 0, 0, 26),
    BackgroundColor3 = COLORS.item,
    BackgroundTransparency = 0.3,
    Text = config.source,
    PlaceholderText = "ID / 链接 / 文件名",
    PlaceholderColor3 = COLORS.mute,
    TextColor3 = COLORS.text,
    TextSize = 10,
    Font = Enum.Font.Gotham,
    ClearTextOnFocus = false,
    ClipsDescendants = true,
    TextXAlignment = Enum.TextXAlignment.Left,
    LayoutOrder = nextOrder(),
}, body)
make("UICorner", { CornerRadius = UDim.new(0, 6) }, input)
make("UIStroke", { Color = COLORS.white, Transparency = 0.92 }, input)
make("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }, input)

local row = make("Frame", {
    Size = UDim2.new(1, 0, 0, 24),
    BackgroundTransparency = 1,
    LayoutOrder = nextOrder(),
}, body)

local applyBtn = createButton("应用", Color3.fromRGB(60, 120, 90), row,
    UDim2.new(0.5, -3, 1, 0), UDim2.new(0, 0, 0, 0))
local resetBtn = createButton("恢复默认", Color3.fromRGB(70, 70, 85), row,
    UDim2.new(0.5, -3, 1, 0), UDim2.new(0.5, 3, 0, 0))

local statusLabel = make("TextLabel", {
    Size = UDim2.new(1, 0, 0, 0),
    AutomaticSize = Enum.AutomaticSize.Y,
    Text = "",
    TextColor3 = COLORS.mute,
    TextSize = 9,
    Font = Enum.Font.Gotham,
    TextWrapped = true,
    TextXAlignment = Enum.TextXAlignment.Left,
    BackgroundTransparency = 1,
    LayoutOrder = nextOrder(),
}, body)

local function setStatus(text, color)
    statusLabel.Text = text
    statusLabel.TextColor3 = color or COLORS.mute
end

local applyToken = 0
local function applyPattern(source, silent)
    applyToken = applyToken + 1
    local token = applyToken
    if not silent then setStatus("加载中...", COLORS.mute) end

    task.spawn(function()
        local texture, isVideo, err = resolveTexture(source)
        if token ~= applyToken then return end

        if not texture then
            setStatus(err or "加载失败", COLORS.red)
            return
        end

        config.source = source:gsub("^%s+", ""):gsub("%s+$", "")
        config.texture = texture
        config.isVideo = isVideo
        saveConfig()

        if cape.part then buildFaces() end
        setStatus("已应用图案" .. (isVideo and " (动态)" or ""), COLORS.green)
    end)
end

mainBin:add(applyBtn.MouseButton1Click:Connect(function()
    applyPattern(input.Text)
end))
mainBin:add(input.FocusLost:Connect(function(enterPressed)
    if enterPressed then applyPattern(input.Text) end
end))
mainBin:add(resetBtn.MouseButton1Click:Connect(function()
    input.Text = DEFAULT_SOURCE
    applyPattern(DEFAULT_SOURCE)
end))

local destroyBtn = createButton("销毁 UI", Color3.fromRGB(180, 50, 60), body,
    UDim2.new(1, 0, 0, 26), nil, nextOrder())

local function destroyAll()
    applyToken = applyToken + 1
    hat.enabled = false
    cape.enabled = false
    destroyHat()
    destroyCape()
    mainBin:clean()
    env.__AccessoryHubCleanup = nil
end

destroyBtn.MouseButton1Click:Connect(destroyAll)
env.__AccessoryHubCleanup = destroyAll

loadConfig()
input.Text = config.source
if config.source ~= DEFAULT_SOURCE then
    applyPattern(config.source, true)
end
