--[[
    Panel.lua - Universal Roblox executor utility panel (v2, terminal build)
    Target: any Roblox game client, any standard executor (Xeno, Synapse X,
    KRNL, Script-Ware, Wave...)
    Merged single-file build: mechanics + GUI + terminal + command parser.
--]]

local Players         = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer

----------------------------------------------------------------
-- LOGGER -- mirrors to real console AND an in-GUI terminal feed.
----------------------------------------------------------------

local Logger = { Lines = {}, MaxLines = 300, OnLine = nil }

function Logger.Log(fmt, ...)
    local msg = select("#", ...) > 0 and string.format(fmt, ...) or fmt
    local stamped = string.format("[%s] %s", os.date("%H:%M:%S"), msg)
    print("[Panel] " .. stamped)
    table.insert(Logger.Lines, stamped)
    if #Logger.Lines > Logger.MaxLines then
        table.remove(Logger.Lines, 1)
    end
    if Logger.OnLine then
        Logger.OnLine(stamped)
    end
end

----------------------------------------------------------------
-- STATE
----------------------------------------------------------------

local State = {
    FlyEnabled    = false,
    FlySpeed      = 50,
    NoclipEnabled = false,
    ESPEnabled    = false,
    WalkSpeed     = 16,
    JumpPower     = 50,
    FlyKeybind    = Enum.KeyCode.F,
    NoclipKeybind = Enum.KeyCode.X,
}

local Connections = {}
local ESPObjects  = {}

----------------------------------------------------------------
-- CHARACTER ACCESS
----------------------------------------------------------------

local function currentCharacter()
    local char = LocalPlayer.Character
    if not char then return nil, nil, nil end
    return char, char:FindFirstChildOfClass("Humanoid"), char:FindFirstChild("HumanoidRootPart")
end

----------------------------------------------------------------
-- FLY
----------------------------------------------------------------

local flyBV, flyBG

local function startFly()
    local char, humanoid, root = currentCharacter()
    if not root or not humanoid then
        Logger.Log("Fly: no character yet, press F again after you spawn")
        return
    end
    humanoid.PlatformStand = true

    flyBV = Instance.new("BodyVelocity")
    flyBV.MaxForce = Vector3.new(1e9, 1e9, 1e9)
    flyBV.Velocity = Vector3.new(0, 0, 0)
    flyBV.Parent = root

    flyBG = Instance.new("BodyGyro")
    flyBG.MaxTorque = Vector3.new(1e9, 1e9, 1e9)
    flyBG.P = 10000
    flyBG.CFrame = root.CFrame
    flyBG.Parent = root

    Connections.Fly = RunService.RenderStepped:Connect(function()
        local _, _, rp = currentCharacter()
        if not rp or not flyBV or not flyBG then return end
        local camera = workspace.CurrentCamera
        local moveDir = Vector3.new(0, 0, 0)
        local lookV, rightV = camera.CFrame.LookVector, camera.CFrame.RightVector

        if UserInputService:IsKeyDown(Enum.KeyCode.W) then moveDir += lookV end
        if UserInputService:IsKeyDown(Enum.KeyCode.S) then moveDir -= lookV end
        if UserInputService:IsKeyDown(Enum.KeyCode.D) then moveDir += rightV end
        if UserInputService:IsKeyDown(Enum.KeyCode.A) then moveDir -= rightV end
        if UserInputService:IsKeyDown(Enum.KeyCode.Space) then moveDir += Vector3.new(0, 1, 0) end
        if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then moveDir -= Vector3.new(0, 1, 0) end

        if moveDir.Magnitude > 0 then moveDir = moveDir.Unit * State.FlySpeed end
        flyBV.Velocity = moveDir
        flyBG.CFrame = CFrame.new(rp.Position, rp.Position + camera.CFrame.LookVector)
    end)
    Logger.Log("Fly ON (speed %d)", State.FlySpeed)
end

local function stopFly()
    if Connections.Fly then Connections.Fly:Disconnect(); Connections.Fly = nil end
    if flyBV then flyBV:Destroy(); flyBV = nil end
    if flyBG then flyBG:Destroy(); flyBG = nil end
    local _, humanoid = currentCharacter()
    if humanoid then humanoid.PlatformStand = false end
    Logger.Log("Fly OFF")
end

local function setFly(enabled)
    State.FlyEnabled = enabled
    if enabled then startFly() else stopFly() end
end

----------------------------------------------------------------
-- NOCLIP
----------------------------------------------------------------

local function setNoclip(enabled)
    State.NoclipEnabled = enabled
    if enabled then
        Connections.Noclip = RunService.Stepped:Connect(function()
            local char = LocalPlayer.Character
            if not char then return end
            for _, part in ipairs(char:GetDescendants()) do
                if part:IsA("BasePart") then part.CanCollide = false end
            end
        end)
        Logger.Log("Noclip ON")
    else
        if Connections.Noclip then Connections.Noclip:Disconnect(); Connections.Noclip = nil end
        local char = LocalPlayer.Character
        if char then
            for _, part in ipairs(char:GetDescendants()) do
                if part:IsA("BasePart") then part.CanCollide = true end
            end
        end
        Logger.Log("Noclip OFF")
    end
end

----------------------------------------------------------------
-- WALKSPEED / JUMPPOWER
----------------------------------------------------------------

local function applyMovementStats()
    local _, humanoid = currentCharacter()
    if humanoid then
        humanoid.WalkSpeed = State.WalkSpeed
        humanoid.JumpPower = State.JumpPower
    end
end

LocalPlayer.CharacterAdded:Connect(function(char)
    char:WaitForChild("Humanoid", 10)
    task.wait(0.1)
    applyMovementStats()
    if State.NoclipEnabled then setNoclip(true) end
    if State.FlyEnabled then startFly() end
    Logger.Log("Character respawned, stats reapplied")
end)

----------------------------------------------------------------
-- ESP
----------------------------------------------------------------

local function createESPFor(player)
    if player == LocalPlayer or ESPObjects[player] then return end
    local entry = {}

    local function attach(char)
        if not char then return end
        local root = char:WaitForChild("HumanoidRootPart", 5)
        if not root then return end

        local hl = Instance.new("Highlight")
        hl.FillTransparency = 0.5
        hl.OutlineTransparency = 0
        hl.FillColor = Color3.fromRGB(255, 60, 60)
        hl.OutlineColor = Color3.fromRGB(255, 255, 255)
        hl.Parent = char
        entry.highlight = hl

        local billboard = Instance.new("BillboardGui")
        billboard.Size = UDim2.new(0, 160, 0, 40)
        billboard.StudsOffset = Vector3.new(0, 3, 0)
        billboard.AlwaysOnTop = true
        billboard.Parent = root

        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, 0, 1, 0)
        label.BackgroundTransparency = 1
        label.TextColor3 = Color3.fromRGB(255, 255, 255)
        label.TextStrokeTransparency = 0
        label.Font = Enum.Font.GothamBold
        label.TextSize = 14
        label.Text = player.Name
        label.Parent = billboard
        entry.billboard = billboard

        entry.conn = RunService.Heartbeat:Connect(function()
            local char2 = LocalPlayer.Character
            local myRoot = char2 and char2:FindFirstChild("HumanoidRootPart")
            if myRoot and root then
                local dist = (myRoot.Position - root.Position).Magnitude
                label.Text = string.format("%s [%dm]", player.Name, math.floor(dist))
            end
        end)
    end

    if player.Character then attach(player.Character) end
    entry.charConn = player.CharacterAdded:Connect(attach)
    ESPObjects[player] = entry
end

local function destroyESPFor(player)
    local entry = ESPObjects[player]
    if not entry then return end
    if entry.conn then entry.conn:Disconnect() end
    if entry.charConn then entry.charConn:Disconnect() end
    if entry.highlight then entry.highlight:Destroy() end
    if entry.billboard then entry.billboard:Destroy() end
    ESPObjects[player] = nil
end

local function setESP(enabled)
    State.ESPEnabled = enabled
    if enabled then
        for _, p in ipairs(Players:GetPlayers()) do createESPFor(p) end
        Connections.ESPAdded = Players.PlayerAdded:Connect(createESPFor)
        Connections.ESPRemoved = Players.PlayerRemoving:Connect(destroyESPFor)
        Logger.Log("ESP ON")
    else
        for p in pairs(ESPObjects) do destroyESPFor(p) end
        if Connections.ESPAdded then Connections.ESPAdded:Disconnect() end
        if Connections.ESPRemoved then Connections.ESPRemoved:Disconnect() end
        Logger.Log("ESP OFF")
    end
end

----------------------------------------------------------------
-- TELEPORT
----------------------------------------------------------------

local function teleportTo(targetPlayer)
    local _, _, myRoot = currentCharacter()
    local targetChar = targetPlayer.Character
    if not myRoot or not targetChar then
        Logger.Log("TP failed: missing root for you or %s", targetPlayer.Name)
        return
    end
    local targetRoot = targetChar:FindFirstChild("HumanoidRootPart")
    if not targetRoot then return end
    myRoot.CFrame = targetRoot.CFrame + Vector3.new(0, 3, 0)
    Logger.Log("Teleported to %s", targetPlayer.Name)
end

----------------------------------------------------------------
-- KICK MODULE -- auto-discovery (universal, honesty-capped: no client-side
-- API removes a player; this only works on games with an unsecured admin
-- remote, and only fires it, never confirms server-side)
----------------------------------------------------------------

local KICK_MODULE = { Candidates = nil }
local SCAN_ROOTS = { game:GetService("ReplicatedStorage"), game:GetService("ReplicatedFirst"), workspace }
local NAME_PATTERNS = { "kick", "ban", "remove", "punish", "smite", "slay", "admin", "moderat", "exile", "banish" }

local function nameLooksAdminish(name)
    local lower = string.lower(name)
    for _, pat in ipairs(NAME_PATTERNS) do
        if string.find(lower, pat, 1, true) then return true end
    end
    return false
end

function KICK_MODULE.Scan()
    local found = {}
    for _, root in ipairs(SCAN_ROOTS) do
        local ok, descendants = pcall(function() return root:GetDescendants() end)
        if ok then
            for _, inst in ipairs(descendants) do
                if (inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction")) and nameLooksAdminish(inst.Name) then
                    table.insert(found, inst)
                end
            end
        end
    end
    KICK_MODULE.Candidates = found
    Logger.Log("Remote scan: %d admin-sounding remote(s) found", #found)
    return found
end

local function argShapesFor(targetPlayer)
    return { targetPlayer, targetPlayer.Name, targetPlayer.UserId, tostring(targetPlayer.UserId) }
end

function KICK_MODULE.Fire(targetPlayer)
    if not KICK_MODULE.Candidates then KICK_MODULE.Scan() end
    if #KICK_MODULE.Candidates == 0 then
        Logger.Log("Kick: no candidates, nothing to fire")
        return false, "no_candidates"
    end

    local anyFiredCleanly = false
    for _, remote in ipairs(KICK_MODULE.Candidates) do
        for _, arg in ipairs(argShapesFor(targetPlayer)) do
            local ok, err = pcall(function()
                if remote:IsA("RemoteEvent") then remote:FireServer(arg) else remote:InvokeServer(arg) end
            end)
            Logger.Log("Kick try -> %s(%s): %s", remote:GetFullName(), tostring(arg),
                ok and "fired, no error" or ("error: " .. tostring(err)))
            if ok then anyFiredCleanly = true end
        end
    end
    return anyFiredCleanly, anyFiredCleanly and "fired_unconfirmed" or "all_attempts_errored"
end

----------------------------------------------------------------
-- GUI PRIMITIVES
----------------------------------------------------------------

local function makeDraggable(frame, handle)
    local dragging, dragStart, startPos
    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = frame.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then dragging = false end
            end)
        end
    end)
    handle.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X,
                                        startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end)
end

local function newToggle(parent, text, pos, default, onChange)
    local state = default
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -20, 0, 32)
    btn.Position = pos
    btn.BackgroundColor3 = Color3.fromRGB(40, 40, 45)
    btn.TextColor3 = Color3.fromRGB(230, 230, 230)
    btn.Font = Enum.Font.GothamSemibold
    btn.TextSize = 14
    btn.Text = (state and "[ON] " or "[OFF] ") .. text
    btn.AutoButtonColor = true
    btn.Parent = parent
    btn.MouseButton1Click:Connect(function()
        state = not state
        btn.Text = (state and "[ON] " or "[OFF] ") .. text
        onChange(state)
    end)
    return btn, function(v) state = v; btn.Text = (state and "[ON] " or "[OFF] ") .. text end
end

local function newSlider(parent, text, pos, min, max, default, onChange)
    local container = Instance.new("Frame")
    container.Size = UDim2.new(1, -20, 0, 36)
    container.Position = pos
    container.BackgroundTransparency = 1
    container.Parent = parent

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, 0, 0, 16)
    label.BackgroundTransparency = 1
    label.TextColor3 = Color3.fromRGB(220, 220, 220)
    label.Font = Enum.Font.Gotham
    label.TextSize = 12
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Text = text .. ": " .. tostring(default)
    label.Parent = container

    local bar = Instance.new("Frame")
    bar.Size = UDim2.new(1, 0, 0, 6)
    bar.Position = UDim2.new(0, 0, 0, 22)
    bar.BackgroundColor3 = Color3.fromRGB(60, 60, 65)
    bar.Parent = container

    local fill = Instance.new("Frame")
    fill.Size = UDim2.new((default - min) / (max - min), 0, 1, 0)
    fill.BackgroundColor3 = Color3.fromRGB(90, 150, 255)
    fill.Parent = bar

    local dragging = false
    bar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local relX = math.clamp((input.Position.X - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
            fill.Size = UDim2.new(relX, 0, 1, 0)
            local value = math.floor(min + relX * (max - min))
            label.Text = text .. ": " .. tostring(value)
            onChange(value)
        end
    end)

    local function setExternally(v)
        local relX = math.clamp((v - min) / (max - min), 0, 1)
        fill.Size = UDim2.new(relX, 0, 1, 0)
        label.Text = text .. ": " .. tostring(v)
    end

    return container, setExternally
end

----------------------------------------------------------------
-- MAIN GUI
----------------------------------------------------------------

local sliderSetters = {}

local function buildGUI()
    local gui = Instance.new("ScreenGui")
    gui.Name = "PanelGUI"
    gui.ResetOnSpawn = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.Parent = (gethui and gethui()) or game:GetService("CoreGui")

    local main = Instance.new("Frame")
    main.Size = UDim2.new(0, 320, 0, 460)
    main.Position = UDim2.new(0, 40, 0, 40)
    main.BackgroundColor3 = Color3.fromRGB(22, 22, 25)
    main.BorderSizePixel = 0
    main.Parent = gui
    Instance.new("UICorner", main).CornerRadius = UDim.new(0, 8)

    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 32)
    header.BackgroundColor3 = Color3.fromRGB(16, 16, 18)
    header.Parent = main
    Instance.new("UICorner", header).CornerRadius = UDim.new(0, 8)

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -10, 1, 0)
    title.Position = UDim2.new(0, 10, 0, 0)
    title.BackgroundTransparency = 1
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
    title.Font = Enum.Font.GothamBold
    title.TextSize = 15
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Text = "Panel"
    title.Parent = header
    makeDraggable(main, header)

    local tabBar = Instance.new("Frame")
    tabBar.Size = UDim2.new(1, 0, 0, 28)
    tabBar.Position = UDim2.new(0, 0, 0, 32)
    tabBar.BackgroundColor3 = Color3.fromRGB(18, 18, 20)
    tabBar.Parent = main

    local tabLayout = Instance.new("UIListLayout")
    tabLayout.FillDirection = Enum.FillDirection.Horizontal
    tabLayout.Parent = tabBar

    local pages = {}
    local tabButtons = {}

    local function selectTab(name)
        for n, page in pairs(pages) do
            page.Visible = (n == name)
            tabButtons[n].BackgroundColor3 = (n == name) and Color3.fromRGB(50, 90, 160) or Color3.fromRGB(30, 30, 34)
        end
    end

    local function makeTabButton(name)
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(0, 100, 1, 0)
        btn.BackgroundColor3 = Color3.fromRGB(30, 30, 34)
        btn.TextColor3 = Color3.fromRGB(230, 230, 230)
        btn.Font = Enum.Font.GothamSemibold
        btn.TextSize = 12
        btn.Text = name
        btn.Parent = tabBar
        btn.MouseButton1Click:Connect(function() selectTab(name) end)
        tabButtons[name] = btn
    end

    makeTabButton("Main")
    makeTabButton("Players")
    makeTabButton("Terminal")

    local pageHost = Instance.new("Frame")
    pageHost.Size = UDim2.new(1, -10, 1, -68)
    pageHost.Position = UDim2.new(0, 5, 0, 64)
    pageHost.BackgroundTransparency = 1
    pageHost.Parent = main

    local mainPage = Instance.new("ScrollingFrame")
    mainPage.Size = UDim2.new(1, 0, 1, 0)
    mainPage.BackgroundTransparency = 1
    mainPage.ScrollBarThickness = 4
    mainPage.AutomaticCanvasSize = Enum.AutomaticSize.Y
    mainPage.CanvasSize = UDim2.new(0, 0, 0, 0)
    mainPage.Parent = pageHost
    pages["Main"] = mainPage

    local mainList = Instance.new("UIListLayout")
    mainList.Padding = UDim.new(0, 8)
    mainList.Parent = mainPage

    local flyHolder = Instance.new("Frame")
    flyHolder.Size = UDim2.new(1, 0, 0, 32)
    flyHolder.BackgroundTransparency = 1
    flyHolder.LayoutOrder = 1
    flyHolder.Parent = mainPage
    local _, setFlyToggleUI = newToggle(flyHolder, "Fly (F)", UDim2.new(0, 0, 0, 0), false, setFly)

    local flySpeedHolder = Instance.new("Frame")
    flySpeedHolder.Size = UDim2.new(1, 0, 0, 36)
    flySpeedHolder.BackgroundTransparency = 1
    flySpeedHolder.LayoutOrder = 2
    flySpeedHolder.Parent = mainPage
    local _, setFlySpeedUI = newSlider(flySpeedHolder, "Fly Speed", UDim2.new(0, 0, 0, 0), 10, 300, State.FlySpeed, function(v)
        State.FlySpeed = v
    end)
    sliderSetters.FlySpeed = setFlySpeedUI

    local noclipHolder = Instance.new("Frame")
    noclipHolder.Size = UDim2.new(1, 0, 0, 32)
    noclipHolder.BackgroundTransparency = 1
    noclipHolder.LayoutOrder = 3
    noclipHolder.Parent = mainPage
    local _, setNoclipToggleUI = newToggle(noclipHolder, "Noclip (X)", UDim2.new(0, 0, 0, 0), false, setNoclip)

    local wsHolder = Instance.new("Frame")
    wsHolder.Size = UDim2.new(1, 0, 0, 36)
    wsHolder.BackgroundTransparency = 1
    wsHolder.LayoutOrder = 4
    wsHolder.Parent = mainPage
    local _, setWalkSpeedUI = newSlider(wsHolder, "WalkSpeed", UDim2.new(0, 0, 0, 0), 16, 500, State.WalkSpeed, function(v)
        State.WalkSpeed = v
        applyMovementStats()
    end)
    sliderSetters.WalkSpeed = setWalkSpeedUI

    local jpHolder = Instance.new("Frame")
    jpHolder.Size = UDim2.new(1, 0, 0, 36)
    jpHolder.BackgroundTransparency = 1
    jpHolder.LayoutOrder = 5
    jpHolder.Parent = mainPage
    local _, setJumpPowerUI = newSlider(jpHolder, "JumpPower", UDim2.new(0, 0, 0, 0), 50, 1000, State.JumpPower, function(v)
        State.JumpPower = v
        applyMovementStats()
    end)
    sliderSetters.JumpPower = setJumpPowerUI

    local espHolder = Instance.new("Frame")
    espHolder.Size = UDim2.new(1, 0, 0, 32)
    espHolder.BackgroundTransparency = 1
    espHolder.LayoutOrder = 6
    espHolder.Parent = mainPage
    newToggle(espHolder, "ESP", UDim2.new(0, 0, 0, 0), false, setESP)

    local scanBtn = Instance.new("TextButton")
    scanBtn.Size = UDim2.new(1, 0, 0, 32)
    scanBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 45)
    scanBtn.TextColor3 = Color3.fromRGB(230, 230, 230)
    scanBtn.Font = Enum.Font.GothamSemibold
    scanBtn.TextSize = 14
    scanBtn.Text = "Scan Remotes"
    scanBtn.LayoutOrder = 7
    scanBtn.Parent = mainPage
    scanBtn.MouseButton1Click:Connect(function() KICK_MODULE.Scan() end)

    local playersPage = Instance.new("ScrollingFrame")
    playersPage.Size = UDim2.new(1, 0, 1, 0)
    playersPage.BackgroundTransparency = 1
    playersPage.ScrollBarThickness = 4
    playersPage.AutomaticCanvasSize = Enum.AutomaticSize.Y
    playersPage.CanvasSize = UDim2.new(0, 0, 0, 0)
    playersPage.Visible = false
    playersPage.Parent = pageHost
    pages["Players"] = playersPage

    local plList = Instance.new("UIListLayout")
    plList.Padding = UDim.new(0, 4)
    plList.Parent = playersPage

    local playerRows = {}

    local function refreshPlayerList()
        for _, row in pairs(playerRows) do row:Destroy() end
        playerRows = {}
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then
                local row = Instance.new("Frame")
                row.Size = UDim2.new(1, 0, 0, 28)
                row.BackgroundColor3 = Color3.fromRGB(35, 35, 40)
                row.Parent = playersPage

                local name = Instance.new("TextLabel")
                name.Size = UDim2.new(0.45, 0, 1, 0)
                name.BackgroundTransparency = 1
                name.TextColor3 = Color3.fromRGB(230, 230, 230)
                name.Font = Enum.Font.Gotham
                name.TextSize = 12
                name.TextXAlignment = Enum.TextXAlignment.Left
                name.Position = UDim2.new(0, 6, 0, 0)
                name.Text = p.Name
                name.Parent = row

                local tpBtn = Instance.new("TextButton")
                tpBtn.Size = UDim2.new(0.25, -4, 1, -6)
                tpBtn.Position = UDim2.new(0.45, 0, 0, 3)
                tpBtn.BackgroundColor3 = Color3.fromRGB(50, 90, 160)
                tpBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
                tpBtn.Font = Enum.Font.GothamSemibold
                tpBtn.TextSize = 11
                tpBtn.Text = "TP"
                tpBtn.Parent = row
                tpBtn.MouseButton1Click:Connect(function() teleportTo(p) end)

                local kickBtn = Instance.new("TextButton")
                kickBtn.Size = UDim2.new(0.3, -4, 1, -6)
                kickBtn.Position = UDim2.new(0.7, 4, 0, 3)
                kickBtn.BackgroundColor3 = Color3.fromRGB(150, 50, 50)
                kickBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
                kickBtn.Font = Enum.Font.GothamSemibold
                kickBtn.TextSize = 11
                kickBtn.Text = "Kick"
                kickBtn.Parent = row
                kickBtn.MouseButton1Click:Connect(function()
                    local ok, reason = KICK_MODULE.Fire(p)
                    name.Text = p.Name .. (ok and "" or (" (" .. reason .. ")"))
                end)

                playerRows[p] = row
            end
        end
    end

    refreshPlayerList()
    Players.PlayerAdded:Connect(refreshPlayerList)
    Players.PlayerRemoving:Connect(refreshPlayerList)

    local termPage = Instance.new("Frame")
    termPage.Size = UDim2.new(1, 0, 1, 0)
    termPage.BackgroundTransparency = 1
    termPage.Visible = false
    termPage.Parent = pageHost
    pages["Terminal"] = termPage

    local logFrame = Instance.new("ScrollingFrame")
    logFrame.Size = UDim2.new(1, 0, 1, -32)
    logFrame.BackgroundColor3 = Color3.fromRGB(12, 12, 14)
    logFrame.BorderSizePixel = 0
    logFrame.ScrollBarThickness = 4
    logFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
    logFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
    logFrame.Parent = termPage

    local logList = Instance.new("UIListLayout")
    logList.Parent = logFrame

    local logLabel = Instance.new("TextLabel")
    logLabel.Size = UDim2.new(1, -8, 0, 0)
    logLabel.AutomaticSize = Enum.AutomaticSize.Y
    logLabel.Position = UDim2.new(0, 4, 0, 0)
    logLabel.BackgroundTransparency = 1
    logLabel.TextColor3 = Color3.fromRGB(120, 255, 140)
    logLabel.Font = Enum.Font.Code
    logLabel.TextSize = 13
    logLabel.TextXAlignment = Enum.TextXAlignment.Left
    logLabel.TextYAlignment = Enum.TextYAlignment.Top
    logLabel.TextWrapped = true
    logLabel.Text = table.concat(Logger.Lines, "\n")
    logLabel.Parent = logFrame

    Logger.OnLine = function(line)
        logLabel.Text = logLabel.Text .. "\n" .. line
        task.defer(function()
            logFrame.CanvasPosition = Vector2.new(0, math.huge)
        end)
    end

    local cmdBox = Instance.new("TextBox")
    cmdBox.Size = UDim2.new(1, 0, 0, 28)
    cmdBox.Position = UDim2.new(0, 0, 1, -28)
    cmdBox.BackgroundColor3 = Color3.fromRGB(28, 28, 32)
    cmdBox.TextColor3 = Color3.fromRGB(255, 255, 255)
    cmdBox.PlaceholderText = "type a command, Enter to run (help)"
    cmdBox.Font = Enum.Font.Code
    cmdBox.TextSize = 13
    cmdBox.ClearTextOnFocus = false
    cmdBox.Text = ""
    cmdBox.Parent = termPage

    local function findPlayerByPartial(partial)
        partial = string.lower(partial)
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer and string.find(string.lower(p.Name), partial, 1, true) then
                return p
            end
        end
        return nil
    end

    local HELP_TEXT = table.concat({
        "commands: fly on|off, flyspeed <n>, noclip on|off,",
        "walkspeed <n>, jumppower <n>, esp on|off, scan,",
        "tp <partial name>, kick <partial name>, help",
    }, " ")

    local function runCommand(raw)
        local parts = {}
        for w in string.gmatch(raw, "%S+") do table.insert(parts, w) end
        if #parts == 0 then return end
        local cmd = string.lower(parts[1])
        local a1 = parts[2]

        if cmd == "fly" then
            setFly(a1 == "on")
            setFlyToggleUI(a1 == "on")
        elseif cmd == "flyspeed" and tonumber(a1) then
            State.FlySpeed = tonumber(a1)
            setFlySpeedUI(State.FlySpeed)
            Logger.Log("Fly speed set to %d", State.FlySpeed)
        elseif cmd == "noclip" then
            setNoclip(a1 == "on")
            setNoclipToggleUI(a1 == "on")
        elseif cmd == "walkspeed" and tonumber(a1) then
            State.WalkSpeed = tonumber(a1)
            applyMovementStats()
            setWalkSpeedUI(State.WalkSpeed)
        elseif cmd == "jumppower" and tonumber(a1) then
            State.JumpPower = tonumber(a1)
            applyMovementStats()
            setJumpPowerUI(State.JumpPower)
        elseif cmd == "esp" then
            setESP(a1 == "on")
        elseif cmd == "scan" then
            KICK_MODULE.Scan()
        elseif cmd == "tp" and a1 then
            local target = findPlayerByPartial(table.concat(parts, " ", 2))
            if target then teleportTo(target) else Logger.Log("tp: no player matching '%s'", a1) end
        elseif cmd == "kick" and a1 then
            local target = findPlayerByPartial(table.concat(parts, " ", 2))
            if target then KICK_MODULE.Fire(target) else Logger.Log("kick: no player matching '%s'", a1) end
        elseif cmd == "help" then
            Logger.Log(HELP_TEXT)
        else
            Logger.Log("unknown command '%s' -- type help", cmd)
        end
    end

    cmdBox.FocusLost:Connect(function(enterPressed)
        if enterPressed and cmdBox.Text ~= "" then
            Logger.Log("> " .. cmdBox.Text)
            runCommand(cmdBox.Text)
            cmdBox.Text = ""
        end
    end)

    selectTab("Main")

    UserInputService.InputBegan:Connect(function(input, processed)
        if processed then return end
        if input.KeyCode == State.FlyKeybind then
            setFly(not State.FlyEnabled)
            setFlyToggleUI(State.FlyEnabled)
        elseif input.KeyCode == State.NoclipKeybind then
            setNoclip(not State.NoclipEnabled)
            setNoclipToggleUI(State.NoclipEnabled)
        end
    end)

    return gui
end

buildGUI()
Logger.Log("Panel loaded. Tabs: Main / Players / Terminal. Type 'help' in Terminal for commands.")
