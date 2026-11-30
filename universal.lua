--[[ =====================================================================
    FENTWARE · UNIVERSAL
    =====================================================================
    Game-agnostic utilities. The loader runs this for any registered game
    that has no dedicated script of its own.

    Included:
      Anti-AFK, player ESP, WalkSpeed, JumpPower, server hop, rejoin,
      copy JobId, and an FPS / ping readout.

    Honest limits:
      - WalkSpeed / JumpPower are client-side. Games that validate the
        Humanoid on the server will snap them back.
      - Server hop lists public servers only and needs HTTP access.
      - ESP tags players your client has streamed; it cannot show players
        the game never sent you.

    No third-party dependencies: the whole UI is built here.
    ===================================================================== ]]

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TeleportService  = game:GetService("TeleportService")
local HttpService      = game:GetService("HttpService")
local Stats            = game:GetService("Stats")
local VirtualUser      = game:GetService("VirtualUser")

local Player = Players.LocalPlayer
if not Player then
    return
end

-- ───────────────────────────── helpers ─────────────────────────────
local function guiParent()
    if type(gethui) == "function" then
        local ok, res = pcall(gethui)
        if ok and res then return res end
    end
    return game:GetService("CoreGui")
end

local function httpGet(url)
    local ok, res = pcall(function() return game:HttpGet(url) end)
    if ok and type(res) == "string" then return res end
    if type(syn) == "table" and type(syn.request) == "function" then
        return syn.request({ Url = url, Method = "GET" }).Body
    end
    if type(request) == "function" then
        return request({ Url = url, Method = "GET" }).Body
    end
    return HttpService:GetAsync(url)
end

local function getHumanoid()
    local char = Player.Character
    return char and char:FindFirstChildOfClass("Humanoid") or nil
end

-- ──────────────────────────────── UI ───────────────────────────────
local gui = Instance.new("ScreenGui")
gui.Name = "FentwareUniversal"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
do
    local ok = pcall(function() gui.Parent = guiParent() end)
    if not ok then
        gui.Parent = Player:WaitForChild("PlayerGui")
    end
end

local window = Instance.new("Frame")
window.AnchorPoint = Vector2.new(0.5, 0.5)
window.Position = UDim2.fromScale(0.5, 0.5)
window.Size = UDim2.fromOffset(340, 468)
window.BackgroundColor3 = Color3.fromRGB(16, 16, 16)
window.BorderSizePixel = 0
window.Parent = gui

local windowCorner = Instance.new("UICorner")
windowCorner.CornerRadius = UDim.new(0, 10)
windowCorner.Parent = window

local windowStroke = Instance.new("UIStroke")
windowStroke.Color = Color3.fromRGB(45, 45, 45)
windowStroke.Thickness = 1
windowStroke.Parent = window

local titleBar = Instance.new("Frame")
titleBar.BackgroundTransparency = 1
titleBar.Size = UDim2.new(1, 0, 0, 46)
titleBar.Parent = window

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Position = UDim2.fromOffset(20, 10)
title.Size = UDim2.new(1, -70, 0, 26)
title.Font = Enum.Font.GothamBlack
title.Text = "FENTWARE"
title.TextColor3 = Color3.fromRGB(255, 255, 255)
title.TextSize = 18
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = titleBar

local subtitle = Instance.new("TextLabel")
subtitle.BackgroundTransparency = 1
subtitle.Position = UDim2.fromOffset(20, 30)
subtitle.Size = UDim2.new(1, -70, 0, 14)
subtitle.Font = Enum.Font.Gotham
subtitle.Text = "universal · any game"
subtitle.TextColor3 = Color3.fromRGB(130, 130, 130)
subtitle.TextSize = 11
subtitle.TextXAlignment = Enum.TextXAlignment.Left
subtitle.Parent = titleBar

-- drag
do
    local dragging, startInput, startPos
    titleBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging, startInput, startPos = true, input.Position, window.Position
        end
    end)
    titleBar.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
    titleBar.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            local delta = input.Position - startInput
            window.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            local delta = input.Position - startInput
            window.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)
end

local content = Instance.new("Frame")
content.BackgroundTransparency = 1
content.Position = UDim2.fromOffset(16, 52)
content.Size = UDim2.new(1, -32, 1, -68)
content.Parent = window

local list = Instance.new("UIListLayout")
list.Padding = UDim.new(0, 8)
list.SortOrder = Enum.SortOrder.LayoutOrder
list.Parent = content

local function styleButton(btn, restColor)
    local function rest()
        if restColor then return restColor() end
        return Color3.fromRGB(28, 28, 28)
    end
    btn.BackgroundColor3 = rest()
    btn.BorderSizePixel = 0
    btn.AutoButtonColor = false
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 13
    btn.TextColor3 = Color3.fromRGB(238, 238, 238)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 6)
    corner.Parent = btn
    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(52, 52, 52)
    stroke.Thickness = 1
    stroke.Parent = btn
    btn.MouseEnter:Connect(function()
        btn.BackgroundColor3 = Color3.fromRGB(38, 38, 38)
    end)
    btn.MouseLeave:Connect(function()
        btn.BackgroundColor3 = rest()
    end)
    return btn
end

local function addButton(text, order, callback)
    local btn = styleButton(Instance.new("TextButton"))
    btn.Size = UDim2.new(1, 0, 0, 34)
    btn.LayoutOrder = order
    btn.Text = text
    btn.Parent = content
    btn.MouseButton1Click:Connect(callback)
    return btn
end

local function addToggle(text, order, callback)
    local state = false
    local btn = styleButton(Instance.new("TextButton"), function()
        return state and Color3.fromRGB(40, 60, 46) or Color3.fromRGB(28, 28, 28)
    end)
    btn.Size = UDim2.new(1, 0, 0, 34)
    btn.LayoutOrder = order
    btn.Text = text .. ": OFF"
    btn.Parent = content
    btn.MouseButton1Click:Connect(function()
        state = not state
        btn.Text = text .. (state and ": ON" or ": OFF")
        btn.BackgroundColor3 = state and Color3.fromRGB(40, 60, 46) or Color3.fromRGB(28, 28, 28)
        callback(state)
    end)
    return btn
end

local function addNumberField(labelText, placeholder, order, callback)
    local row = Instance.new("Frame")
    row.BackgroundTransparency = 1
    row.Size = UDim2.new(1, 0, 0, 34)
    row.LayoutOrder = order
    row.Parent = content

    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Size = UDim2.new(0.45, 0, 1, 0)
    label.Font = Enum.Font.Gotham
    label.Text = labelText
    label.TextColor3 = Color3.fromRGB(200, 200, 200)
    label.TextSize = 13
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Parent = row

    local box = Instance.new("TextBox")
    box.AnchorPoint = Vector2.new(1, 0.5)
    box.Position = UDim2.new(1, 0, 0.5, 0)
    box.Size = UDim2.new(0.5, 0, 1, 0)
    box.BackgroundColor3 = Color3.fromRGB(26, 26, 26)
    box.BorderSizePixel = 0
    box.ClearTextOnFocus = false
    box.Font = Enum.Font.Gotham
    box.PlaceholderText = placeholder
    box.PlaceholderColor3 = Color3.fromRGB(110, 110, 110)
    box.Text = ""
    box.TextColor3 = Color3.fromRGB(240, 240, 240)
    box.TextSize = 13
    box.Parent = row

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 6)
    corner.Parent = box

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(52, 52, 52)
    stroke.Thickness = 1
    stroke.Parent = box

    box.FocusLost:Connect(function()
        local value = tonumber(box.Text)
        if value then
            callback(value)
        else
            box.Text = ""
        end
    end)
    return box
end

local status = Instance.new("TextLabel")
status.BackgroundTransparency = 1
status.Size = UDim2.new(1, 0, 0, 18)
status.LayoutOrder = 1
status.Font = Enum.Font.Gotham
status.Text = "FPS --   ·   Ping -- ms"
status.TextColor3 = Color3.fromRGB(150, 150, 150)
status.TextSize = 12
status.TextXAlignment = Enum.TextXAlignment.Left
status.Parent = content

local toast = Instance.new("TextLabel")
toast.BackgroundTransparency = 1
toast.Size = UDim2.new(1, 0, 0, 16)
toast.LayoutOrder = 2
toast.Font = Enum.Font.Gotham
toast.Text = ""
toast.TextColor3 = Color3.fromRGB(255, 190, 110)
toast.TextSize = 11
toast.TextXAlignment = Enum.TextXAlignment.Left
toast.Parent = content

-- ───────────────────────────── features ─────────────────────────────
local antiAfkConn
local function setAntiAfk(on)
    if on then
        if antiAfkConn then return end
        antiAfkConn = Player.Idled:Connect(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new(0, 0))
        end)
    elseif antiAfkConn then
        antiAfkConn:Disconnect()
        antiAfkConn = nil
    end
end

-- ESP -----------------------------------------------------------------
local espGui, espConn
local espTags = {}

local function espClear()
    if espConn then
        espConn:Disconnect()
        espConn = nil
    end
    for player, tag in pairs(espTags) do
        if tag.gui then tag.gui:Destroy() end
        espTags[player] = nil
    end
    if espGui then
        espGui:Destroy()
        espGui = nil
    end
end

local function espCreateTag(player, head)
    local billboard = Instance.new("BillboardGui")
    billboard.Name = "FentwareTag"
    billboard.Adornee = head
    billboard.AlwaysOnTop = true
    billboard.Size = UDim2.fromOffset(180, 24)
    billboard.StudsOffsetWorldSpace = Vector3.new(0, 2.4, 0)

    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Size = UDim2.fromScale(1, 1)
    label.Font = Enum.Font.GothamBold
    label.TextSize = 12
    label.TextColor3 = Color3.fromRGB(255, 255, 255)
    label.TextStrokeTransparency = 0.5
    label.Text = player.Name
    label.Parent = billboard

    billboard.Parent = espGui
    return { gui = billboard, label = label, head = head }
end

local function espTick()
    if not espGui then return end

    local myChar = Player.Character
    local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
    local seen = {}

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= Player then
            local char = player.Character
            local head = char and char:FindFirstChild("Head")
            local root = char and char:FindFirstChild("HumanoidRootPart")
            if head and root then
                seen[player] = true
                local tag = espTags[player]
                if not tag or tag.head ~= head then
                    if tag then tag.gui:Destroy() end
                    tag = espCreateTag(player, head)
                    espTags[player] = tag
                end
                local distance = 0
                if myRoot then
                    distance = math.floor((root.Position - myRoot.Position).Magnitude + 0.5)
                end
                tag.label.Text = ("%s  [%dm]"):format(player.Name, distance)
            end
        end
    end

    for player, tag in pairs(espTags) do
        if not seen[player] then
            tag.gui:Destroy()
            espTags[player] = nil
        end
    end
end

local function setEsp(on)
    if on then
        if not espGui then
            espGui = Instance.new("ScreenGui")
            espGui.Name = "FentwareESP"
            espGui.ResetOnSpawn = false
            local ok = pcall(function() espGui.Parent = guiParent() end)
            if not ok then
                espGui.Parent = Player:WaitForChild("PlayerGui")
            end
        end
        if not espConn then
            espConn = RunService.RenderStepped:Connect(espTick)
        end
    else
        espClear()
    end
end

-- movement ------------------------------------------------------------
local desiredWalk, desiredJump
local charConn, fpsConn

local function setWalkSpeed(value)
    value = math.clamp(value, 0, 500)
    desiredWalk = value
    local humanoid = getHumanoid()
    if humanoid then
        humanoid.WalkSpeed = value
    end
end

local function setJumpPower(value)
    value = math.clamp(value, 0, 500)
    desiredJump = value
    local humanoid = getHumanoid()
    if humanoid then
        humanoid.UseJumpPower = true
        humanoid.JumpPower = value
    end
end

charConn = Player.CharacterAdded:Connect(function(character)
    local humanoid = character:WaitForChild("Humanoid", 10)
    if not humanoid then return end
    if desiredWalk then humanoid.WalkSpeed = desiredWalk end
    if desiredJump then
        humanoid.UseJumpPower = true
        humanoid.JumpPower = desiredJump
    end
end)

-- server --------------------------------------------------------------
local function notify(message)
    toast.Text = tostring(message)
    task.delay(3.5, function()
        if toast.Parent then
            toast.Text = ""
        end
    end)
end

local function serverHop()
    local url = ("https://games.roblox.com/v1/games/%s/servers/Public?sortOrder=Desc&limit=100")
        :format(tostring(game.PlaceId))
    local ok, raw = pcall(httpGet, url)
    if not ok or type(raw) ~= "string" then
        notify("Server hop: HTTP request failed")
        return
    end
    local decodedOk, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if not decodedOk or type(data) ~= "table" or type(data.data) ~= "table" then
        notify("Server hop: unexpected response")
        return
    end

    local candidates = {}
    for _, server in ipairs(data.data) do
        if server.id ~= game.JobId and (server.playing or 0) < (server.maxPlayers or 0) then
            candidates[#candidates + 1] = server.id
        end
    end
    if #candidates == 0 then
        notify("Server hop: no other public servers")
        return
    end

    local jobId = candidates[math.random(1, #candidates)]
    notify("Server hop: joining " .. jobId)
    local teleported, err = pcall(function()
        TeleportService:TeleportToPlaceInstance(game.PlaceId, jobId, Player)
    end)
    if not teleported then
        notify("Server hop failed: " .. tostring(err))
    end
end

local function rejoin()
    local ok, err = pcall(function()
        TeleportService:Teleport(game.PlaceId, Player)
    end)
    if not ok then
        notify("Rejoin failed: " .. tostring(err))
    end
end

local function copyJobId()
    if type(setclipboard) == "function" then
        setclipboard(tostring(game.JobId))
        notify("JobId copied")
    else
        notify("JobId: " .. tostring(game.JobId))
    end
end

local function unload()
    setEsp(false)
    setAntiAfk(false)
    if fpsConn then fpsConn:Disconnect() end
    if charConn then charConn:Disconnect() end
    if gui then gui:Destroy() end
end

-- ────────────────────────────── wiring ─────────────────────────────
addToggle("Anti-AFK", 3, setAntiAfk)
addToggle("Player ESP", 4, setEsp)
addNumberField("WalkSpeed", "16", 5, setWalkSpeed)
addNumberField("JumpPower", "50", 6, setJumpPower)
addButton("Server hop", 7, serverHop)
addButton("Rejoin", 8, rejoin)
addButton("Copy JobId", 9, copyJobId)
addButton("Unload", 10, unload)

-- FPS / ping ----------------------------------------------------------
do
    local frames, elapsed = 0, 0
    fpsConn = RunService.RenderStepped:Connect(function(dt)
        frames = frames + 1
        elapsed = elapsed + dt
        if elapsed < 0.5 then return end

        local fps = math.floor(frames / elapsed + 0.5)
        frames, elapsed = 0, 0

        local ping = 0
        local ok, value = pcall(function()
            return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
        end)
        if ok and type(value) == "number" then
            ping = math.floor(value + 0.5)
        end
        status.Text = ("FPS %d   ·   Ping %d ms"):format(fps, ping)
    end)
end

print(("[Fentware] universal hub loaded (place %s)"):format(tostring(game.PlaceId)))
