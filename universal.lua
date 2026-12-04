--[[ =====================================================================
    FENTWARE · UNIVERSAL  (WindUI edition)
    =====================================================================
    Game-agnostic hub. Loaded by the Fentware loader for games that have no
    dedicated script.

    UI: WindUI by Footagesus
        https://github.com/Footagesus/WindUI
        loaded from releases/latest (falls back to the repo dist build)

    What is inside:
      Player    walk speed, jump power, hip height, fly, noclip, infinite
                jump, auto-jump, anti-AFK, freeze, anti-void, local
                invisibility, hide accessories, character reapply, reset,
                respawn
      Aim       aimbot (camera or mouse method, hold key, smoothing,
                prediction, sticky target), silent aim (redirects the
                game's own Raycast / FindPartOnRay / Mouse.Hit / camera
                rays, hit chance), FOV circles, team + wall checks,
                target part + priority
      Visuals   player ESP (names / distance / health / held item /
                highlight / 2D box / health bar / skeleton / tracers,
                team colors, visibility colors, max distance, text size,
                tracer origin, fill transparency), fullbright, no fog,
                clock time, brightness, ambient color, FOV, crosshair,
                camera mode, max zoom, spectate, hide other players
                world collision viewer (draws invisible / bullet-hittable
                parts as boxes) + collision inspector under the cursor
      Teleport  server hop, rejoin, join by JobId, teleport to player,
                teleport to cursor, 3 saved position slots, copy position
      Server    live instance info, player list, copy JobId / PlaceId
      Settings  theme, UI keybind, CONFIGS (save / load / delete, autosave,
                load on execute), RE-EXECUTE AFTER TELEPORT, executor info,
                FPS + ping readout, notification test, unload

    Config + autoload:
      - Every toggle / slider / dropdown / color picker / keybind is saved
        to Fentware/configs/<name>.json (only values that differ from the
        defaults). Text inputs are not saved.
      - Re-execute after teleport uses queue_on_teleport. Set
        CONFIG.ScriptURL (or ScriptFile, or getgenv().FentwareReload) so the
        script knows what to run on the next server.
      - Needs writefile / readfile / listfiles / queue_on_teleport.

    Honest limits:
      - Everything here is client-side. Games that validate the character
        server-side will snap WalkSpeed / JumpPower / teleports back.
      - WalkSpeed, JumpPower and HipHeight are re-applied on respawn while
        the feature is on.
      - Fly uses a BodyVelocity on HumanoidRootPart; it can fight a game's
        own movement code and is the least stable feature in here.
      - ESP only shows players your client has streamed.
      - Lighting changes are local and may be overwritten by the game.
      - Silent aim needs hookmetamethod, getnamecallmethod, newcclosure and
        checkcaller. It only changes what the CLIENT sends: games that
        compute hits on the server, or that use their own aim code
        instead of Raycast / Mouse.Hit, will not be affected.
      - Wall check and visibility colors use one raycast from the camera;
        invisible collision parts can block it.
      - The 2D box is an approximation sized from the root part.
      - The collision viewer lists parts through the engine's spatial query,
        so parts with CanQuery off never show up. Wedges, meshes and unions
        are drawn as their bounding box (balls and cylinders keep their
        shape). Parts larger than 800 studs are skipped. It shows what a
        default ray hits; a game that filters rays (collision groups, its
        own ignore list) may still differ. The inspector prints the group.
      - Unloading disables silent aim but cannot remove the metamethod
        hooks themselves (they stay as pass-through until you rejoin).

    No game-specific code: this script never assumes a remote, folder or
    object exists in the target game.
    ===================================================================== ]]

-- ═══════════════════════════════ config ═══════════════════════════════
local CONFIG = {
    WindowTitle = "Fentware · universal",
    Folder      = "Fentware",
    Keybind     = "RightShift",
    PositionFile = "Fentware/positions.json",
    ScriptURL   = "",   -- raw URL of this script / your loader (needed for re-execute after teleport)
    ScriptFile  = "",   -- alternative: a file in your executor workspace, e.g. "Fentware/universal.lua"
    WindUIURLs  = {
        "https://github.com/Footagesus/WindUI/releases/latest/download/main.lua",
        "https://raw.githubusercontent.com/Footagesus/WindUI/main/dist/main.lua",
    },
    EspColor    = Color3.fromRGB(255, 80, 80),
    TracerColor = Color3.fromRGB(255, 255, 255),
    VisibleColor = Color3.fromRGB(80, 255, 120),
}

-- ═════════════════════════════ services ═══════════════════════════════
local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TeleportService  = game:GetService("TeleportService")
local HttpService      = game:GetService("HttpService")
local Lighting         = game:GetService("Lighting")
local Stats            = game:GetService("Stats")
local VirtualUser      = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer
local Workspace = workspace or game:GetService("Workspace")

-- a re-execution (manual or after a teleport) unloads the previous instance first
do
    local g = (type(getgenv) == "function" and getgenv()) or _G
    if type(g.FentwareUnload) == "function" then
        pcall(g.FentwareUnload)
        g.FentwareUnload = nil
    end
end

-- ═══════════════════════════════ helpers ══════════════════════════════
local function httpGet(url)
    local ok, res = pcall(function() return game:HttpGet(url) end)
    if ok and type(res) == "string" then return res end
    if type(syn) == "table" and type(syn.request) == "function" then
        local ok2, r = pcall(function() return syn.request({ Url = url, Method = "GET" }).Body end)
        if ok2 then return r end
    end
    if type(request) == "function" then
        local ok2, r = pcall(function() return request({ Url = url, Method = "GET" }).Body end)
        if ok2 then return r end
    end
    return HttpService:GetAsync(url)
end

local function copy(text)
    text = tostring(text)
    if type(setclipboard) == "function" then
        pcall(setclipboard, text)
        return true
    end
    return false
end

local function getCharacter()
    return LocalPlayer and LocalPlayer.Character
end

local function getHumanoid()
    local char = getCharacter()
    return char and char:FindFirstChildOfClass("Humanoid") or nil
end

local function getRoot()
    local char = getCharacter()
    return char and char:FindFirstChild("HumanoidRootPart") or nil
end

local function getCamera()
    return Workspace.CurrentCamera
end

local function executorName()
    local env = _G
    if type(getfenv) == "function" then
        local ok, result = pcall(getfenv)
        if ok and type(result) == "table" then
            env = result
        end
    end
    for _, name in ipairs({ "identifyexecutor", "getexecutorname" }) do
        local fn = env[name]
        if type(fn) == "function" then
            local ok, value = pcall(fn)
            if ok and value ~= nil then
                return tostring(value)
            end
        end
    end
    return "unknown"
end

-- ════════════════════════════ WindUI loader ═══════════════════════════
local WindUI
local WindUISource

local function fetchWindUI(urls)
    local lastError
    for _, url in ipairs(urls) do
        local ok, result = pcall(function()
            local source = httpGet(url)
            assert(type(source) == "string" and #source > 1000, "empty or short response")
            local chunk = loadstring(source)
            assert(type(chunk) == "function", "loadstring rejected the source")
            return chunk()
        end)
        if ok and type(result) == "table" and type(result.CreateWindow) == "function" then
            return result, url
        end
        lastError = result
    end
    return nil, lastError
end

-- a previous run (or an unloaded one) can leave a half-dead "WindUI" ScreenGui behind
local function destroyStaleWindUI()
    local containers = {}
    if type(gethui) == "function" then
        local ok, res = pcall(gethui)
        if ok and res then containers[#containers + 1] = res end
    end
    containers[#containers + 1] = game:GetService("CoreGui")
    local playerGui = LocalPlayer and LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if playerGui then containers[#containers + 1] = playerGui end

    for _, container in ipairs(containers) do
        pcall(function()
            for _, child in ipairs(container:GetChildren()) do
                if child.Name == "WindUI" and child:IsA("ScreenGui") then
                    child:Destroy()
                end
            end
        end)
    end
end

do
    if type(_G.WindUI) == "table" and type(_G.WindUI.CreateWindow) == "function" then
        WindUI = _G.WindUI
        WindUISource = "already loaded"
    else
        local module, source = fetchWindUI(CONFIG.WindUIURLs)
        if not module then
            warn("[Fentware] WindUI could not be loaded: " .. tostring(source))
            return
        end
        WindUI = module
        WindUISource = source
        _G.WindUI = module
    end
end

local function notify(title, content, icon, duration)
    pcall(function()
        WindUI:Notify({
            Title = title,
            Content = content,
            Icon = icon,
            Duration = duration or 4,
            CanClose = true,
        })
    end)
end

-- ═══════════════════════════════ window ═══════════════════════════════
local windowProps = {
    Title = CONFIG.WindowTitle,
    Author = "fentware",
    Folder = CONFIG.Folder,
    Icon = "solar:folder-2-bold-duotone",
    NewElements = true,
    Size = UDim2.fromOffset(620, 470),
    HideSearchBar = false,
    Topbar = { Height = 44, ButtonsType = "Mac" },
    OpenButton = {
        Title = "Open Fentware",
        Enabled = true,
        Draggable = true,
        OnlyMobile = false,
        Scale = 0.5,
    },
}
if type(makefolder) ~= "function" then
    windowProps.Folder = nil
end

local Window
do
    local ok, result = pcall(function() return WindUI:CreateWindow(windowProps) end)

    if not ok then
        -- Cached/stale WindUI (re-executed script, unloaded window, ...): reload it fresh
        warn("[Fentware] WindUI:CreateWindow failed (" .. tostring(result) .. "), reloading WindUI")
        _G.WindUI = nil
        for _, url in ipairs(CONFIG.WindUIURLs) do
            destroyStaleWindUI()
            local module = fetchWindUI({ url })
            if module then
                WindUI = module
                WindUISource = url
                _G.WindUI = module
                ok, result = pcall(function() return WindUI:CreateWindow(windowProps) end)
                if ok then break end
                warn("[Fentware] fresh WindUI from " .. url .. " also failed: " .. tostring(result))
            end
        end
    end

    if not ok or not result then
        warn("[Fentware] could not create the window: " .. tostring(result))
        return
    end
    Window = result
end

Window:Tag({
    Title = "universal",
    Icon = "github",
    Color = Color3.fromHex("#1c1c1c"),
    Border = true,
})

-- ══════════════════════════ feature state ═════════════════════════════
local desired = {
    walkSpeed = 16,
    jumpPower = 50,
    hipHeight = 2,
    applyWalk = false,
    applyJump = false,
    applyHip = false,
    flySpeed = 60,
}

local esp = {
    enabled = false,
    names = true,
    distance = true,
    health = false,
    box = true,          -- Highlight (chams) around the character
    tracers = false,
    box2d = false,       -- screen-space rectangle
    healthBar = false,
    skeleton = false,
    tool = false,        -- held item name
    teamCheck = false,   -- hide teammates
    teamColor = false,   -- color by team
    visCheck = false,    -- different color when visible
    maxDistance = 2000,
    textSize = 13,
    tracerOrigin = "Bottom",
    fillTransparency = 0.72,
    color = CONFIG.EspColor,
    visibleColor = CONFIG.VisibleColor,
    tracerColor = CONFIG.TracerColor,
    gui = nil,
    conn = nil,
    tags = {},
}

local lightingBackup
local runtimeAlive = true

-- ═════════════════════════════ player ═════════════════════════════════
local characterConn

local function applyWalkSpeed()
    local humanoid = getHumanoid()
    if humanoid then humanoid.WalkSpeed = desired.walkSpeed end
end

local function applyJumpPower()
    local humanoid = getHumanoid()
    if humanoid then
        humanoid.UseJumpPower = true
        humanoid.JumpPower = desired.jumpPower
    end
end

local function applyHipHeight()
    local humanoid = getHumanoid()
    if humanoid then humanoid.HipHeight = desired.hipHeight end
end

characterConn = LocalPlayer.CharacterAdded:Connect(function()
    task.wait(0.35)
    if desired.applyWalk then applyWalkSpeed() end
    if desired.applyJump then applyJumpPower() end
    if desired.applyHip then applyHipHeight() end
end)

-- anti-AFK
local antiAfkConn
local function setAntiAfk(on)
    if on then
        if antiAfkConn then return end
        antiAfkConn = LocalPlayer.Idled:Connect(function()
            pcall(function()
                VirtualUser:CaptureController()
                VirtualUser:ClickButton2(Vector2.new())
            end)
        end)
    elseif antiAfkConn then
        antiAfkConn:Disconnect()
        antiAfkConn = nil
    end
end

-- fly
local fly = { conn = nil, body = nil, gyro = nil }

local function stopFly()
    if fly.conn then
        fly.conn:Disconnect()
        fly.conn = nil
    end
    if fly.body then
        fly.body:Destroy()
        fly.body = nil
    end
    if fly.gyro then
        fly.gyro:Destroy()
        fly.gyro = nil
    end
    local humanoid = getHumanoid()
    if humanoid then
        pcall(function() humanoid.PlatformStand = false end)
    end
end

local function startFly()
    if fly.conn then return true end -- already flying (config load can fire twice)

    local root = getRoot()
    local humanoid = getHumanoid()
    if not root or not humanoid then
        notify("Fly", "No character to fly with", "alert-triangle")
        return false
    end

    pcall(function() humanoid.PlatformStand = true end)

    local body = Instance.new("BodyVelocity")
    body.Name = "FentwareFly"
    body.MaxForce = Vector3.new(1e6, 1e6, 1e6)
    body.Velocity = Vector3.new()
    body.Parent = root
    fly.body = body

    fly.conn = RunService.RenderStepped:Connect(function()
        local camera = getCamera()
        if not camera or not fly.body then return end

        local move = Vector3.new()
        local look = camera.CFrame.LookVector
        local right = camera.CFrame.RightVector

        if UserInputService:IsKeyDown(Enum.KeyCode.W) then move = move + look end
        if UserInputService:IsKeyDown(Enum.KeyCode.S) then move = move - look end
        if UserInputService:IsKeyDown(Enum.KeyCode.D) then move = move + right end
        if UserInputService:IsKeyDown(Enum.KeyCode.A) then move = move - right end
        if UserInputService:IsKeyDown(Enum.KeyCode.Space) then move = move + Vector3.new(0, 1, 0) end
        if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then move = move - Vector3.new(0, 1, 0) end

        if move.Magnitude > 0 then
            move = move.Unit
        end
        fly.body.Velocity = move * desired.flySpeed
    end)
    return true
end

-- noclip
local noclip = { conn = nil, originals = nil }

local function stopNoclip()
    if noclip.conn then
        noclip.conn:Disconnect()
        noclip.conn = nil
    end
    if noclip.originals then
        for part, state in pairs(noclip.originals) do
            pcall(function() part.CanCollide = state end)
        end
        noclip.originals = nil
    end
end

local function startNoclip()
    if noclip.conn then return end -- already running
    noclip.originals = {}
    noclip.conn = RunService.Heartbeat:Connect(function()
        local char = getCharacter()
        if not char then return end
        for _, part in ipairs(char:GetDescendants()) do
            if part:IsA("BasePart") then
                if noclip.originals[part] == nil then
                    noclip.originals[part] = part.CanCollide
                end
                if part.CanCollide then
                    part.CanCollide = false
                end
            end
        end
    end)
end

-- infinite jump
local infJumpConn
local function setInfiniteJump(on)
    if on then
        if infJumpConn then return end
        infJumpConn = UserInputService.JumpRequest:Connect(function()
            local humanoid = getHumanoid()
            if humanoid then
                pcall(function() humanoid:ChangeState(Enum.HumanoidStateType.Jumping) end)
            end
        end)
    elseif infJumpConn then
        infJumpConn:Disconnect()
        infJumpConn = nil
    end
end

-- auto jump
local autoJumpConn
local function setAutoJump(on)
    if on then
        if autoJumpConn then return end
        autoJumpConn = RunService.Heartbeat:Connect(function()
            local humanoid = getHumanoid()
            if humanoid and humanoid.FloorMaterial ~= Enum.Material.Air then
                humanoid.Jump = true
            end
        end)
    elseif autoJumpConn then
        autoJumpConn:Disconnect()
        autoJumpConn = nil
    end
end

-- freeze
local function setFreeze(on)
    local root = getRoot()
    if not root then
        notify("Freeze", "No character", "alert-triangle")
        return
    end
    pcall(function() root.Anchored = on end)
end

-- anti void
local antiVoid = { conn = nil, safe = nil }

local function startAntiVoid()
    if antiVoid.conn then return end
    antiVoid.safe = nil
    antiVoid.conn = RunService.Heartbeat:Connect(function()
        local root = getRoot()
        local humanoid = getHumanoid()
        if not root or not humanoid then return end
        if root.Position.Y > 0 and humanoid.FloorMaterial ~= Enum.Material.Air then
            antiVoid.safe = root.CFrame
        end
        if root.Position.Y < -60 and antiVoid.safe then
            root.CFrame = antiVoid.safe
            notify("Anti-void", "Recovered from the void", "shield")
        end
    end)
end

local function stopAntiVoid()
    if antiVoid.conn then
        antiVoid.conn:Disconnect()
        antiVoid.conn = nil
    end
    antiVoid.safe = nil
end

-- ═════════════════════════════ visuals ════════════════════════════════
local function mountGui(gui)
    local parent
    if type(gethui) == "function" then
        local ok, res = pcall(gethui)
        if ok and res then parent = res end
    end
    parent = parent or game:GetService("CoreGui")
    local ok = pcall(function() gui.Parent = parent end)
    if not ok then
        gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
    end
end

local function ensureEspGui()
    if esp.gui then return esp.gui end
    local gui = Instance.new("ScreenGui")
    gui.Name = "FentwareESP"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    mountGui(gui)
    esp.gui = gui
    return gui
end

-- shared helpers (ESP + aim) -------------------------------------------
local function sameTeam(player)
    if not LocalPlayer.Team or not player.Team then return false end
    return player.Team == LocalPlayer.Team
end

local losParams = RaycastParams.new()
losParams.FilterType = Enum.RaycastFilterType.Exclude
losParams.IgnoreWater = true

-- true when nothing solid sits between the camera and the part
local function hasLineOfSight(targetPart)
    local camera = getCamera()
    if not camera or not targetPart then return false end
    local origin = camera.CFrame.Position
    local ignore = { camera }
    local mine = getCharacter()
    if mine then ignore[#ignore + 1] = mine end
    losParams.FilterDescendantsInstances = ignore
    local result = Workspace:Raycast(origin, targetPart.Position - origin, losParams)
    if not result then return true end
    local model = targetPart:FindFirstAncestorOfClass("Model")
    return model ~= nil and result.Instance:IsDescendantOf(model)
end

local function drawLine(frame, from, to, thickness)
    local delta = to - from
    frame.AnchorPoint = Vector2.new(0.5, 0.5)
    frame.Position = UDim2.fromOffset((from.X + to.X) / 2, (from.Y + to.Y) / 2)
    frame.Size = UDim2.fromOffset(math.max(delta.Magnitude, 1), thickness or 1.5)
    frame.Rotation = math.deg(math.atan2(delta.Y, delta.X))
end

local function newFrame(parent, name)
    local frame = Instance.new("Frame")
    frame.Name = name
    frame.BackgroundTransparency = 1
    frame.BorderSizePixel = 0
    frame.Visible = false
    frame.Parent = parent
    return frame
end

-- ESP -------------------------------------------------------------------
local R15_BONES = {
    { "Head", "UpperTorso" }, { "UpperTorso", "LowerTorso" },
    { "UpperTorso", "LeftUpperArm" }, { "LeftUpperArm", "LeftLowerArm" }, { "LeftLowerArm", "LeftHand" },
    { "UpperTorso", "RightUpperArm" }, { "RightUpperArm", "RightLowerArm" }, { "RightLowerArm", "RightHand" },
    { "LowerTorso", "LeftUpperLeg" }, { "LeftUpperLeg", "LeftLowerLeg" }, { "LeftLowerLeg", "LeftFoot" },
    { "LowerTorso", "RightUpperLeg" }, { "RightUpperLeg", "RightLowerLeg" }, { "RightLowerLeg", "RightFoot" },
}

local R6_BONES = {
    { "Head", "Torso" }, { "Torso", "Left Arm" }, { "Torso", "Right Arm" },
    { "Torso", "Left Leg" }, { "Torso", "Right Leg" },
}

local function createEspTag(player)
    local gui = ensureEspGui()

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "Fentware_" .. player.Name
    billboard.AlwaysOnTop = true
    billboard.Size = UDim2.fromOffset(260, 30)
    billboard.StudsOffsetWorldSpace = Vector3.new(0, 2.6, 0)
    billboard.Parent = gui

    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Size = UDim2.fromScale(1, 1)
    label.Font = Enum.Font.GothamBold
    label.TextSize = esp.textSize
    label.TextColor3 = Color3.fromRGB(255, 255, 255)
    label.TextStrokeTransparency = 0.35
    label.Text = player.Name
    label.Parent = billboard

    local highlight = Instance.new("Highlight")
    highlight.Name = "FentwareBox"
    highlight.FillColor = esp.color
    highlight.FillTransparency = esp.fillTransparency
    highlight.OutlineColor = Color3.fromRGB(255, 255, 255)
    highlight.OutlineTransparency = 0
    highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    highlight.Parent = gui

    local tracer = Instance.new("Frame")
    tracer.Name = "FentwareTracer"
    tracer.BackgroundColor3 = esp.tracerColor
    tracer.BorderSizePixel = 0
    tracer.Visible = false
    tracer.ZIndex = 1
    tracer.Parent = gui

    local box = newFrame(gui, "FentwareBox2D")
    local boxStroke = Instance.new("UIStroke")
    boxStroke.Color = esp.color
    boxStroke.Thickness = 1.5
    boxStroke.Parent = box

    local barBack = newFrame(gui, "FentwareHealthBack")
    barBack.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
    barBack.BackgroundTransparency = 0.45

    local barFill = Instance.new("Frame")
    barFill.Name = "Fill"
    barFill.BorderSizePixel = 0
    barFill.AnchorPoint = Vector2.new(0, 1)
    barFill.Position = UDim2.new(0, 0, 1, 0)
    barFill.Size = UDim2.new(1, 0, 1, 0)
    barFill.BackgroundColor3 = Color3.fromRGB(0, 255, 0)
    barFill.Parent = barBack

    return {
        billboard = billboard,
        label = label,
        highlight = highlight,
        tracer = tracer,
        box = box,
        boxStroke = boxStroke,
        barBack = barBack,
        barFill = barFill,
        bones = {},
    }
end

local function destroyEspTag(tag)
    for key, object in pairs(tag) do
        if key == "bones" then
            for _, frame in ipairs(object) do
                pcall(function() frame:Destroy() end)
            end
        else
            pcall(function() object:Destroy() end)
        end
    end
end

local function espColorFor(player, visible)
    if esp.teamColor and player.Team then
        return player.TeamColor.Color
    end
    if esp.visCheck and visible then
        return esp.visibleColor
    end
    return esp.color
end

local function hideBones(tag, from)
    for i = from, #tag.bones do
        tag.bones[i].Visible = false
    end
end

local function espTick()
    if not esp.enabled or not esp.gui then return end
    local camera = getCamera()
    if not camera then return end

    local viewport = camera.ViewportSize
    local myRoot = getRoot()
    local camPos = camera.CFrame.Position
    local mouse = UserInputService:GetMouseLocation()
    local alive = {}

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer and not (esp.teamCheck and sameTeam(player)) then
            local char = player.Character
            local head = char and char:FindFirstChild("Head")
            local root = char and char:FindFirstChild("HumanoidRootPart")
            local humanoid = char and char:FindFirstChildOfClass("Humanoid")

            if head and root and humanoid and humanoid.Health > 0 then
                local distance = (root.Position - (myRoot and myRoot.Position or camPos)).Magnitude

                if distance <= esp.maxDistance then
                    alive[player] = true
                    local tag = esp.tags[player]
                    if not tag then
                        tag = createEspTag(player)
                        esp.tags[player] = tag
                    end

                    local visible = esp.visCheck and hasLineOfSight(head) or false
                    local color = espColorFor(player, visible)

                    -- label ------------------------------------------------
                    tag.billboard.Adornee = head
                    tag.billboard.Enabled = true
                    tag.label.TextSize = esp.textSize

                    local pieces = {}
                    if esp.names then
                        pieces[#pieces + 1] = player.Name
                    end
                    if esp.tool then
                        local tool = char:FindFirstChildOfClass("Tool")
                        if tool then
                            pieces[#pieces + 1] = "[" .. tool.Name .. "]"
                        end
                    end
                    if esp.distance then
                        pieces[#pieces + 1] = tostring(math.floor(distance + 0.5)) .. "m"
                    end
                    if esp.health then
                        pieces[#pieces + 1] = tostring(math.floor(humanoid.Health + 0.5))
                            .. "/"
                            .. tostring(math.floor(humanoid.MaxHealth + 0.5))
                    end
                    tag.label.Text = table.concat(pieces, "   ")

                    -- highlight ---------------------------------------------
                    tag.highlight.Adornee = char
                    tag.highlight.Enabled = esp.box
                    tag.highlight.FillColor = color
                    tag.highlight.FillTransparency = esp.fillTransparency

                    -- 2D box + health bar -----------------------------------
                    tag.box.Visible = false
                    tag.barBack.Visible = false

                    if esp.box2d or esp.healthBar then
                        local top = camera:WorldToViewportPoint(root.Position + Vector3.new(0, 2.8, 0))
                        local bottom = camera:WorldToViewportPoint(root.Position - Vector3.new(0, 3.2, 0))
                        if top.Z > 0 and bottom.Z > 0 then
                            local height = math.abs(bottom.Y - top.Y)
                            local width = height * 0.55
                            local x = (top.X + bottom.X) / 2 - width / 2
                            local y = math.min(top.Y, bottom.Y)

                            if esp.box2d then
                                tag.box.Position = UDim2.fromOffset(x, y)
                                tag.box.Size = UDim2.fromOffset(width, height)
                                tag.boxStroke.Color = color
                                tag.box.Visible = true
                            end

                            if esp.healthBar then
                                local fraction = math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1)
                                tag.barBack.Position = UDim2.fromOffset(x - 6, y)
                                tag.barBack.Size = UDim2.fromOffset(3, height)
                                tag.barFill.Size = UDim2.new(1, 0, fraction, 0)
                                tag.barFill.BackgroundColor3 = Color3.fromRGB(255, 0, 0):Lerp(Color3.fromRGB(0, 255, 0), fraction)
                                tag.barBack.Visible = true
                            end
                        end
                    end

                    -- skeleton ----------------------------------------------
                    if esp.skeleton then
                        local bones = (humanoid.RigType == Enum.HumanoidRigType.R15) and R15_BONES or R6_BONES
                        for i, pair in ipairs(bones) do
                            local frame = tag.bones[i]
                            if not frame then
                                frame = newFrame(esp.gui, "FentwareBone")
                                frame.BackgroundTransparency = 0
                                tag.bones[i] = frame
                            end
                            local a = char:FindFirstChild(pair[1])
                            local b = char:FindFirstChild(pair[2])
                            local shown = false
                            if a and b then
                                local pa = camera:WorldToViewportPoint(a.Position)
                                local pb = camera:WorldToViewportPoint(b.Position)
                                if pa.Z > 0 and pb.Z > 0 then
                                    drawLine(frame, Vector2.new(pa.X, pa.Y), Vector2.new(pb.X, pb.Y), 1.5)
                                    frame.BackgroundColor3 = color
                                    shown = true
                                end
                            end
                            frame.Visible = shown
                        end
                        hideBones(tag, #bones + 1)
                    else
                        hideBones(tag, 1)
                    end

                    -- tracer ------------------------------------------------
                    tag.tracer.Visible = false
                    if esp.tracers then
                        local screen = camera:WorldToViewportPoint(root.Position)
                        if screen.Z > 0 then
                            local from
                            if esp.tracerOrigin == "Center" then
                                from = Vector2.new(viewport.X / 2, viewport.Y / 2)
                            elseif esp.tracerOrigin == "Cursor" then
                                from = mouse
                            else
                                from = Vector2.new(viewport.X / 2, viewport.Y)
                            end
                            tag.tracer.BackgroundColor3 = esp.tracerColor
                            drawLine(tag.tracer, from, Vector2.new(screen.X, screen.Y), 1.5)
                            tag.tracer.Visible = true
                        end
                    end
                end
            end
        end
    end

    for player, tag in pairs(esp.tags) do
        if not alive[player] then
            destroyEspTag(tag)
            esp.tags[player] = nil
        end
    end
end

local function setEsp(on)
    if on then
        ensureEspGui()
        if not esp.conn then
            esp.conn = RunService.RenderStepped:Connect(espTick)
        end
    else
        if esp.conn then
            esp.conn:Disconnect()
            esp.conn = nil
        end
        for player, tag in pairs(esp.tags) do
            destroyEspTag(tag)
            esp.tags[player] = nil
        end
        if esp.gui then
            esp.gui:Destroy()
            esp.gui = nil
        end
    end
    esp.enabled = on
end

local function backupLighting()
    if lightingBackup then return end
    lightingBackup = {
        Brightness = Lighting.Brightness,
        Ambient = Lighting.Ambient,
        OutdoorAmbient = Lighting.OutdoorAmbient,
        GlobalShadows = Lighting.GlobalShadows,
    }
end

local function restoreLighting()
    if not lightingBackup then return end
    pcall(function()
        Lighting.Brightness = lightingBackup.Brightness
        Lighting.Ambient = lightingBackup.Ambient
        Lighting.OutdoorAmbient = lightingBackup.OutdoorAmbient
        Lighting.GlobalShadows = lightingBackup.GlobalShadows
    end)
    lightingBackup = nil
end

local function setFullbright(on)
    if on then
        backupLighting()
        pcall(function()
            Lighting.Brightness = 3
            Lighting.Ambient = Color3.fromRGB(178, 178, 178)
            Lighting.OutdoorAmbient = Color3.fromRGB(178, 178, 178)
            Lighting.GlobalShadows = false
        end)
    else
        restoreLighting()
    end
end

local fogBackup
local function setNoFog(on)
    if on then
        if not fogBackup then
            fogBackup = { start = Lighting.FogStart, finish = Lighting.FogEnd }
        end
        pcall(function()
            Lighting.FogStart = 1e6
            Lighting.FogEnd = 1e6
        end)
    else
        if fogBackup then
            pcall(function()
                Lighting.FogStart = fogBackup.start
                Lighting.FogEnd = fogBackup.finish
            end)
            fogBackup = nil
        end
    end
end

local crosshair = { gui = nil }

local function setCrosshair(on)
    if on then
        if crosshair.gui then return end
        local gui = Instance.new("ScreenGui")
        gui.Name = "FentwareCrosshair"
        gui.ResetOnSpawn = false
        gui.IgnoreGuiInset = true
        mountGui(gui)

        local dot = Instance.new("Frame")
        dot.Size = UDim2.fromOffset(2, 2)
        dot.Position = UDim2.fromScale(0.5, 0.5)
        dot.AnchorPoint = Vector2.new(0.5, 0.5)
        dot.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
        dot.BorderSizePixel = 0
        dot.Parent = gui

        for _, offset in ipairs({ { -10, 0 }, { 10, 0 }, { 0, -10 }, { 0, 10 } }) do
            local line = Instance.new("Frame")
            line.Size = offset[1] ~= 0 and UDim2.fromOffset(6, 1) or UDim2.fromOffset(1, 6)
            line.AnchorPoint = Vector2.new(0.5, 0.5)
            line.Position = UDim2.new(0.5, offset[1], 0.5, offset[2])
            line.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
            line.BorderSizePixel = 0
            line.Parent = gui
        end
        crosshair.gui = gui
    elseif crosshair.gui then
        crosshair.gui:Destroy()
        crosshair.gui = nil
    end
end

-- client-side visibility ---------------------------------------------
local hideOthers = { conn = nil, originals = {} }

local function restoreHiddenPlayers()
    for part, value in pairs(hideOthers.originals) do
        pcall(function() part.LocalTransparencyModifier = value end)
    end
    hideOthers.originals = {}
end

local function setHideOthers(on)
    if on then
        if hideOthers.conn then return end
        local accumulator = 0
        hideOthers.conn = RunService.Heartbeat:Connect(function(dt)
            accumulator = accumulator + dt
            if accumulator < 0.5 then return end
            accumulator = 0
            for _, player in ipairs(Players:GetPlayers()) do
                if player ~= LocalPlayer then
                    local char = player.Character
                    if char then
                        for _, part in ipairs(char:GetDescendants()) do
                            if part:IsA("BasePart") then
                                if hideOthers.originals[part] == nil then
                                    hideOthers.originals[part] = part.LocalTransparencyModifier
                                end
                                part.LocalTransparencyModifier = 1
                            end
                        end
                    end
                end
            end
        end)
    else
        if hideOthers.conn then
            hideOthers.conn:Disconnect()
            hideOthers.conn = nil
        end
        restoreHiddenPlayers()
    end
end

local invisible = { conn = nil }

local function applyInvisible(on)
    local char = getCharacter()
    if not char then return end
    for _, part in ipairs(char:GetDescendants()) do
        if part:IsA("BasePart") then
            part.LocalTransparencyModifier = on and 1 or 0
        end
    end
end

local function setInvisible(on)
    if on then
        if invisible.conn then return end
        invisible.conn = RunService.Heartbeat:Connect(function()
            applyInvisible(true)
        end)
    else
        if invisible.conn then
            invisible.conn:Disconnect()
            invisible.conn = nil
        end
        applyInvisible(false)
    end
end

-- camera --------------------------------------------------------------
local function findPlayer(name)
    name = (name or ""):gsub("^%s*(.-)%s*$", "%1")
    if name == "" then return nil end
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer and player.Name:lower():find(name:lower(), 1, true) then
            return player
        end
    end
    return nil
end

local function spectate(name)
    local target = findPlayer(name)
    if not target then
        notify("Camera", "Player not found: " .. tostring(name), "alert-triangle")
        return
    end
    local humanoid = target.Character and target.Character:FindFirstChildOfClass("Humanoid")
    local camera = getCamera()
    if not humanoid or not camera then
        notify("Camera", "Nothing to spectate", "alert-triangle")
        return
    end
    camera.CameraSubject = humanoid
    notify("Camera", "Spectating " .. target.Name, "eye")
end

local function stopSpectate()
    local camera = getCamera()
    local humanoid = getHumanoid()
    if camera and humanoid then
        camera.CameraSubject = humanoid
        notify("Camera", "Camera returned to you", "eye")
    end
end

-- accessories ---------------------------------------------------------
local accessoriesHidden = false

local function setAccessoriesHidden(on)
    accessoriesHidden = on
    local char = getCharacter()
    if not char then return end
    for _, item in ipairs(char:GetDescendants()) do
        if item:IsA("Accessory") then
            local handle = item:FindFirstChild("Handle")
            if handle then
                handle.LocalTransparencyModifier = on and 1 or 0
            end
        end
    end
end

LocalPlayer.CharacterAdded:Connect(function()
    if accessoriesHidden then
        task.wait(0.5)
        setAccessoriesHidden(true)
    end
end)

-- ═════════════════════════════ aim ════════════════════════════════════
local aim = {
    enabled = false,
    method = "Camera",              -- Camera | Mouse
    key = "Right mouse",
    origin = "Cursor",              -- FOV circle center (shared with silent aim)
    fov = 120,
    showFov = true,
    strength = 0.35,                -- 1 = instant snap
    part = "Head",
    priority = "Closest to cursor",
    teamCheck = true,
    wallCheck = true,
    sticky = false,
    prediction = 0,
    maxDistance = 1500,
    locked = nil,
}

local silent = {
    enabled = false,
    fov = 150,
    showFov = true,
    part = "Head",
    priority = "Closest to cursor",
    hitChance = 100,
    teamCheck = true,
    wallCheck = false,
    prediction = 0,
    maxDistance = 2000,
    useRaycast = true,
    useFindPartOnRay = true,
    useMouse = true,
    useCameraRay = true,
    pos = nil,       -- world position the hooks redirect to (updated every frame)
    part_ = nil,     -- the BasePart being targeted
    hooked = false,
    oldNamecall = nil,
    oldIndex = nil,
    mouse = nil,
}

local AIM_PARTS = {
    "Head", "UpperTorso", "LowerTorso", "Torso", "HumanoidRootPart",
    "LeftUpperArm", "RightUpperArm", "LeftUpperLeg", "RightUpperLeg",
    "Left Arm", "Right Arm", "Left Leg", "Right Leg",
}

local AIM_KEY_CODES = {
    ["Left shift"] = Enum.KeyCode.LeftShift,
    ["Left alt"] = Enum.KeyCode.LeftAlt,
    ["E"] = Enum.KeyCode.E,
    ["Q"] = Enum.KeyCode.Q,
}

local function aimKeyDown()
    if UserInputService:GetFocusedTextBox() then return false end
    local key = aim.key
    if key == "Always" then return true end
    if key == "Right mouse" then
        return UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
    end
    if key == "Left mouse" then
        return UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
    end
    local code = AIM_KEY_CODES[key]
    return code ~= nil and UserInputService:IsKeyDown(code)
end

local function screenOrigin(camera)
    if aim.origin == "Screen center" then
        local size = camera.ViewportSize
        return Vector2.new(size.X / 2, size.Y / 2)
    end
    return UserInputService:GetMouseLocation()
end

local function resolvePart(char, name, origin, camera)
    if name == "Torso" then
        return char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso")
    elseif name == "Closest part" then
        local best, bestDistance
        for _, partName in ipairs(AIM_PARTS) do
            local part = char:FindFirstChild(partName)
            if part and part:IsA("BasePart") then
                local v = camera:WorldToViewportPoint(part.Position)
                if v.Z > 0 then
                    local d = (Vector2.new(v.X, v.Y) - origin).Magnitude
                    if not bestDistance or d < bestDistance then
                        best, bestDistance = part, d
                    end
                end
            end
        end
        return best
    end
    return char:FindFirstChild(name)
end

local function predictedPosition(part, factor)
    if factor <= 0 then return part.Position end
    return part.Position + part.AssemblyLinearVelocity * factor
end

-- picks the best target for a config table (aim or silent); returns part, player
local function pickTarget(cfg, camera)
    local origin = screenOrigin(camera)
    local camPos = camera.CFrame.Position
    local bestPart, bestPlayer, bestScore

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer and not (cfg.teamCheck and sameTeam(player)) then
            local char = player.Character
            local humanoid = char and char:FindFirstChildOfClass("Humanoid")
            if humanoid and humanoid.Health > 0 then
                local part = resolvePart(char, cfg.part, origin, camera)
                if part then
                    local worldDistance = (part.Position - camPos).Magnitude
                    if worldDistance <= cfg.maxDistance then
                        local v = camera:WorldToViewportPoint(part.Position)
                        if v.Z > 0 then
                            local screenDistance = (Vector2.new(v.X, v.Y) - origin).Magnitude
                            if screenDistance <= cfg.fov and (not cfg.wallCheck or hasLineOfSight(part)) then
                                local score
                                if cfg.priority == "Closest to player" then
                                    score = worldDistance
                                elseif cfg.priority == "Lowest health" then
                                    score = humanoid.Health
                                else
                                    score = screenDistance
                                end
                                if not bestScore or score < bestScore then
                                    bestScore = score
                                    bestPart = part
                                    bestPlayer = player
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return bestPart, bestPlayer
end

-- FOV circles ------------------------------------------------------------
local fovUi = { gui = nil, aim = nil, silent = nil }

local function makeRing(parent, color)
    local frame = Instance.new("Frame")
    frame.AnchorPoint = Vector2.new(0.5, 0.5)
    frame.BackgroundTransparency = 1
    frame.BorderSizePixel = 0
    frame.Visible = false
    frame.Parent = parent

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(1, 0)
    corner.Parent = frame

    local stroke = Instance.new("UIStroke")
    stroke.Color = color
    stroke.Thickness = 1.5
    stroke.Parent = frame
    return frame
end

local function ensureFovGui()
    if fovUi.gui then return end
    local gui = Instance.new("ScreenGui")
    gui.Name = "FentwareFov"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    mountGui(gui)
    fovUi.gui = gui
    fovUi.aim = makeRing(gui, Color3.fromRGB(255, 255, 255))
    fovUi.silent = makeRing(gui, Color3.fromRGB(255, 80, 80))
end

local function updateFovCircles(camera)
    local wantAim = aim.enabled and aim.showFov
    local wantSilent = silent.enabled and silent.showFov

    if not (wantAim or wantSilent) then
        if fovUi.gui then
            fovUi.aim.Visible = false
            fovUi.silent.Visible = false
        end
        return
    end

    ensureFovGui()
    local origin = screenOrigin(camera)
    local position = UDim2.fromOffset(origin.X, origin.Y)

    fovUi.aim.Visible = wantAim
    fovUi.aim.Position = position
    fovUi.aim.Size = UDim2.fromOffset(aim.fov * 2, aim.fov * 2)

    fovUi.silent.Visible = wantSilent
    fovUi.silent.Position = position
    fovUi.silent.Size = UDim2.fromOffset(silent.fov * 2, silent.fov * 2)
end

-- per-frame loop -----------------------------------------------------------
local AIM_BIND = "FentwareAim"
local aimWarned = false

local function aimTick(dt)
    local camera = getCamera()
    if not camera then return end

    updateFovCircles(camera)

    -- silent aim: just keep the redirect position fresh; the hooks do the rest
    if silent.enabled then
        local part = pickTarget(silent, camera)
        silent.part_ = part
        silent.pos = part and predictedPosition(part, silent.prediction) or nil
    else
        silent.part_ = nil
        silent.pos = nil
    end

    -- aimbot
    if not aim.enabled or not aimKeyDown() then
        aim.locked = nil
        return
    end

    local part
    if aim.sticky and aim.locked then
        local char = aim.locked.Character
        local humanoid = char and char:FindFirstChildOfClass("Humanoid")
        if humanoid and humanoid.Health > 0 then
            part = resolvePart(char, aim.part, screenOrigin(camera), camera)
            if part and aim.wallCheck and not hasLineOfSight(part) then
                part = nil
            end
        end
        if not part then aim.locked = nil end
    end

    if not part then
        local player
        part, player = pickTarget(aim, camera)
        if part and aim.sticky then aim.locked = player end
    end
    if not part then return end

    local position = predictedPosition(part, aim.prediction)
    local alpha = 1 - (1 - math.clamp(aim.strength, 0, 1)) ^ (math.max(dt or 1 / 60, 0) * 60)

    if aim.method == "Mouse" and type(mousemoverel) == "function" then
        local v = camera:WorldToViewportPoint(position)
        if v.Z > 0 then
            local cursor = UserInputService:GetMouseLocation()
            pcall(mousemoverel, (v.X - cursor.X) * alpha, (v.Y - cursor.Y) * alpha)
        end
    else
        local goal = CFrame.lookAt(camera.CFrame.Position, position)
        camera.CFrame = camera.CFrame:Lerp(goal, alpha)
    end
end

pcall(function() RunService:UnbindFromRenderStep(AIM_BIND) end)
RunService:BindToRenderStep(AIM_BIND, Enum.RenderPriority.Camera.Value + 1, function(dt)
    local ok, err = pcall(aimTick, dt)
    if not ok and not aimWarned then
        aimWarned = true
        warn("[Fentware] aim loop error: " .. tostring(err))
    end
end)

-- silent aim hooks -----------------------------------------------------------
local function silentRoll()
    return silent.hitChance >= 100 or math.random(1, 100) <= silent.hitChance
end

local function redirectDirection(origin, length)
    local delta = silent.pos - origin
    if delta.Magnitude < 0.01 then return nil end
    return delta.Unit * length
end

local function ensureSilentHooks()
    if silent.hooked then return true end

    if not (type(hookmetamethod) == "function"
        and type(getnamecallmethod) == "function"
        and type(newcclosure) == "function"
        and type(checkcaller) == "function") then
        return false, "Executor is missing hookmetamethod / getnamecallmethod / newcclosure / checkcaller"
    end

    local ok, err = pcall(function()
        silent.mouse = LocalPlayer:GetMouse()

        silent.oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
            local method = getnamecallmethod()

            if silent.enabled and silent.pos and not checkcaller() then
                if method == "Raycast" then
                    if silent.useRaycast and self == Workspace then
                        local origin, direction, params = ...
                        if typeof(origin) == "Vector3" and typeof(direction) == "Vector3" and silentRoll() then
                            local newDirection = redirectDirection(origin, direction.Magnitude)
                            if newDirection then
                                return silent.oldNamecall(self, origin, newDirection, params)
                            end
                        end
                    end
                elseif method == "FindPartOnRay"
                    or method == "FindPartOnRayWithIgnoreList"
                    or method == "FindPartOnRayWithWhitelist" then
                    if silent.useFindPartOnRay and self == Workspace then
                        local ray, a, b, c = ...
                        if typeof(ray) == "Ray" and silentRoll() then
                            local newDirection = redirectDirection(ray.Origin, ray.Direction.Magnitude)
                            if newDirection then
                                return silent.oldNamecall(self, Ray.new(ray.Origin, newDirection), a, b, c)
                            end
                        end
                    end
                elseif method == "ScreenPointToRay" or method == "ViewportPointToRay" then
                    if silent.useCameraRay and self == getCamera() then
                        local ray = silent.oldNamecall(self, ...)
                        if typeof(ray) == "Ray" and silentRoll() then
                            local newDirection = redirectDirection(ray.Origin, 1)
                            if newDirection then
                                return Ray.new(ray.Origin, newDirection)
                            end
                        end
                        return ray
                    end
                end
            end

            return silent.oldNamecall(self, ...)
        end))

        silent.oldIndex = hookmetamethod(game, "__index", newcclosure(function(self, key)
            if self == silent.mouse and silent.enabled and silent.useMouse and silent.pos
                and typeof(key) == "string" and not checkcaller() then
                if key == "Hit" then
                    if silentRoll() then return CFrame.new(silent.pos) end
                elseif key == "Target" then
                    if silent.part_ and silentRoll() then return silent.part_ end
                elseif key == "UnitRay" then
                    local camera = getCamera()
                    if camera then
                        local newDirection = redirectDirection(camera.CFrame.Position, 1)
                        if newDirection and silentRoll() then
                            return Ray.new(camera.CFrame.Position, newDirection)
                        end
                    end
                end
            end
            return silent.oldIndex(self, key)
        end))
    end)

    if not ok then
        return false, "Hook failed: " .. tostring(err)
    end

    silent.hooked = true
    return true
end

local function shutdownAim()
    aim.enabled = false
    silent.enabled = false
    silent.pos = nil
    silent.part_ = nil
    pcall(function() RunService:UnbindFromRenderStep(AIM_BIND) end)
    if fovUi.gui then
        pcall(function() fovUi.gui:Destroy() end)
        fovUi.gui = nil
    end
end

-- ═════════════════════════ world collision ════════════════════════════
-- Draws the parts that rays (bullets) can actually hit, so invisible walls
-- and "fake" visible walls become obvious.
local collision = {
    enabled = false,
    mode = "Everything bullets can hit",
    radius = 150,
    maxParts = 1500,
    transparency = 0.65,
    alwaysOnTop = true,
    invisibleColor = Color3.fromRGB(255, 60, 60),   -- Transparency >= 0.95
    visibleColor = Color3.fromRGB(60, 160, 255),    -- normal visible parts
    gui = nil,
    conn = nil,
    adornments = {},
    warned = false,
}

local overlapParams = OverlapParams.new()
overlapParams.FilterType = Enum.RaycastFilterType.Exclude

local function wantCollisionPart(part)
    if part:IsA("Terrain") then return false end
    local size = part.Size
    if math.max(size.X, size.Y, size.Z) > 800 then return false end -- huge floors / baseplates

    if collision.mode == "Invisible blockers" then
        return part.Transparency >= 0.95
    elseif collision.mode == "Solid only (CanCollide)" then
        return part.CanCollide
    end
    return true
end

local function makeCollisionAdornment(part)
    local adorn
    if part:IsA("Part") and part.Shape == Enum.PartType.Ball then
        adorn = Instance.new("SphereHandleAdornment")
        adorn.Radius = part.Size.X / 2
    elseif part:IsA("Part") and part.Shape == Enum.PartType.Cylinder then
        adorn = Instance.new("CylinderHandleAdornment")
        adorn.Height = part.Size.X
        adorn.Radius = math.min(part.Size.Y, part.Size.Z) / 2
        adorn.CFrame = CFrame.Angles(0, math.rad(90), 0)
    else
        adorn = Instance.new("BoxHandleAdornment")
        adorn.Size = part.Size + Vector3.new(0.03, 0.03, 0.03)
    end
    adorn.Adornee = part
    adorn.ZIndex = 1
    adorn.Parent = collision.gui
    return adorn
end

local function clearCollision()
    for part, adorn in pairs(collision.adornments) do
        pcall(function() adorn:Destroy() end)
        collision.adornments[part] = nil
    end
end

local function scanCollision()
    local camera = getCamera()
    if not camera or not collision.gui then return end

    local root = getRoot()
    local center = root and root.Position or camera.CFrame.Position

    local ignore = { camera }
    for _, player in ipairs(Players:GetPlayers()) do
        if player.Character then
            ignore[#ignore + 1] = player.Character
        end
    end
    overlapParams.FilterDescendantsInstances = ignore
    overlapParams.MaxParts = collision.maxParts

    local parts = Workspace:GetPartBoundsInRadius(center, collision.radius, overlapParams)
    local seen = {}

    for _, part in ipairs(parts) do
        if wantCollisionPart(part) then
            seen[part] = true
            local adorn = collision.adornments[part]
            if not adorn or not adorn.Parent then
                adorn = makeCollisionAdornment(part)
                collision.adornments[part] = adorn
            end
            adorn.Color3 = (part.Transparency >= 0.95) and collision.invisibleColor or collision.visibleColor
            adorn.Transparency = collision.transparency
            adorn.AlwaysOnTop = collision.alwaysOnTop
            if adorn:IsA("BoxHandleAdornment") then
                adorn.Size = part.Size + Vector3.new(0.03, 0.03, 0.03)
            end
        end
    end

    for part, adorn in pairs(collision.adornments) do
        if not seen[part] then
            pcall(function() adorn:Destroy() end)
            collision.adornments[part] = nil
        end
    end
end

local function setCollision(on)
    collision.enabled = on
    if on then
        if collision.conn then return end
        local gui = Instance.new("ScreenGui")
        gui.Name = "FentwareCollision"
        gui.ResetOnSpawn = false
        mountGui(gui)
        collision.gui = gui

        local accumulator = math.huge
        collision.conn = RunService.Heartbeat:Connect(function(dt)
            accumulator = accumulator + dt
            if accumulator < 0.4 then return end
            accumulator = 0
            local ok, err = pcall(scanCollision)
            if not ok and not collision.warned then
                collision.warned = true
                warn("[Fentware] collision scan error: " .. tostring(err))
            end
        end)
    else
        if collision.conn then
            collision.conn:Disconnect()
            collision.conn = nil
        end
        clearCollision()
        if collision.gui then
            pcall(function() collision.gui:Destroy() end)
            collision.gui = nil
        end
    end
end

-- collision inspector: tells you what a ray under your cursor really hits ----
local inspector = { gui = nil, conn = nil }

local inspectParams = RaycastParams.new()
inspectParams.FilterType = Enum.RaycastFilterType.Exclude

local function setInspector(on)
    if on then
        if inspector.conn then return end

        local gui = Instance.new("ScreenGui")
        gui.Name = "FentwareInspector"
        gui.ResetOnSpawn = false
        gui.IgnoreGuiInset = true
        mountGui(gui)
        inspector.gui = gui

        local label = Instance.new("TextLabel")
        label.AnchorPoint = Vector2.new(0.5, 1)
        label.Position = UDim2.new(0.5, 0, 1, -90)
        label.Size = UDim2.fromOffset(540, 66)
        label.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
        label.BackgroundTransparency = 0.35
        label.BorderSizePixel = 0
        label.TextColor3 = Color3.fromRGB(255, 255, 255)
        label.Font = Enum.Font.Code
        label.TextSize = 13
        label.TextWrapped = true
        label.TextTruncate = Enum.TextTruncate.AtEnd
        label.Text = "Nothing under the cursor"
        label.Parent = gui

        local highlight = Instance.new("Highlight")
        highlight.FillTransparency = 1
        highlight.OutlineColor = Color3.fromRGB(255, 220, 0)
        highlight.OutlineTransparency = 0
        highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        highlight.Parent = gui

        inspector.conn = RunService.RenderStepped:Connect(function()
            local camera = getCamera()
            if not camera then return end

            local cursor = UserInputService:GetMouseLocation()
            local ray = camera:ViewportPointToRay(cursor.X, cursor.Y)

            local ignore = { camera }
            local mine = getCharacter()
            if mine then ignore[#ignore + 1] = mine end
            inspectParams.FilterDescendantsInstances = ignore

            local result = Workspace:Raycast(ray.Origin, ray.Direction * 2000, inspectParams)
            if not result then
                label.Text = "Ray hits nothing"
                highlight.Adornee = nil
                return
            end

            local part = result.Instance
            local group = "?"
            pcall(function() group = part.CollisionGroup end)

            highlight.Adornee = part
            label.Text = string.format(
                "%s (%s)\nTransparency %.2f · CanCollide %s · CanQuery %s · Group %s\nSize %.1f x %.1f x %.1f · distance %.0f",
                part:GetFullName(), part.ClassName, part.Transparency,
                tostring(part.CanCollide), tostring(part.CanQuery), tostring(group),
                part.Size.X, part.Size.Y, part.Size.Z, result.Distance
            )
        end)
    else
        if inspector.conn then
            inspector.conn:Disconnect()
            inspector.conn = nil
        end
        if inspector.gui then
            pcall(function() inspector.gui:Destroy() end)
            inspector.gui = nil
        end
    end
end

-- ════════════════════════════ teleport ════════════════════════════════
local function serverHop()
    local url = ("https://games.roblox.com/v1/games/%s/servers/Public?sortOrder=Desc&limit=100")
        :format(tostring(game.PlaceId))
    local ok, raw = pcall(httpGet, url)
    if not ok or type(raw) ~= "string" then
        notify("Server hop", "HTTP request failed", "alert-triangle")
        return
    end
    local decodeOk, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if not decodeOk or type(data) ~= "table" or type(data.data) ~= "table" then
        notify("Server hop", "Unexpected response", "alert-triangle")
        return
    end

    local candidates = {}
    for _, server in ipairs(data.data) do
        if server.id ~= game.JobId and (server.playing or 0) < (server.maxPlayers or 0) then
            candidates[#candidates + 1] = server.id
        end
    end
    if #candidates == 0 then
        notify("Server hop", "No other public servers right now", "alert-triangle")
        return
    end

    local jobId = candidates[math.random(1, #candidates)]
    notify("Server hop", "Joining " .. jobId, "shuffle")
    local teleported, err = pcall(function()
        TeleportService:TeleportToPlaceInstance(game.PlaceId, jobId, LocalPlayer)
    end)
    if not teleported then
        notify("Server hop", "Failed: " .. tostring(err), "alert-triangle")
    end
end

local function rejoin()
    -- Same server first; a plain Teleport can drop you into a different one.
    local sameServer = pcall(function()
        TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
    end)
    if sameServer then return end

    local ok, err = pcall(function()
        TeleportService:Teleport(game.PlaceId, LocalPlayer)
    end)
    if not ok then
        notify("Rejoin", "Failed: " .. tostring(err), "alert-triangle")
    end
end

local function teleportToSpawn()
    local root = getRoot()
    if not root then
        notify("Teleport", "No character", "alert-triangle")
        return
    end
    local spawn = Workspace:FindFirstChildOfClass("SpawnLocation")
    if not spawn then
        for _, item in ipairs(Workspace:GetDescendants()) do
            if item:IsA("SpawnLocation") then
                spawn = item
                break
            end
        end
    end
    if not spawn then
        notify("Teleport", "This game has no SpawnLocation", "alert-triangle")
        return
    end
    root.CFrame = spawn.CFrame + Vector3.new(0, 4, 0)
    notify("Teleport", "Moved to spawn", "map-pin")
end

local function joinJobId(jobId)
    jobId = (jobId or ""):gsub("%s", "")
    if #jobId < 10 then
        notify("Join by JobId", "That does not look like a JobId", "alert-triangle")
        return
    end
    local ok, err = pcall(function()
        TeleportService:TeleportToPlaceInstance(game.PlaceId, jobId, LocalPlayer)
    end)
    if not ok then
        notify("Join by JobId", "Failed: " .. tostring(err), "alert-triangle")
    end
end

local function teleportToPlayer(name)
    name = (name or ""):gsub("^%s*(.-)%s*$", "%1")
    if name == "" then
        notify("Teleport", "Enter a player name", "alert-triangle")
        return
    end
    local target = findPlayer(name)
    if not target then
        notify("Teleport", "Player not found: " .. name, "alert-triangle")
        return
    end
    local targetRoot = target.Character and target.Character:FindFirstChild("HumanoidRootPart")
    local root = getRoot()
    if not targetRoot or not root then
        notify("Teleport", "Missing character", "alert-triangle")
        return
    end
    root.CFrame = targetRoot.CFrame * CFrame.new(0, 0, 3)
    notify("Teleport", "Moved to " .. target.Name, "map-pin")
end

local function teleportToCursor()
    local root = getRoot()
    if not root then
        notify("Teleport", "No character", "alert-triangle")
        return
    end
    local mouse = LocalPlayer:GetMouse()
    local hit = mouse and mouse.Hit
    if not hit then
        notify("Teleport", "No cursor target", "alert-triangle")
        return
    end
    root.CFrame = hit + Vector3.new(0, 3, 0)
end

-- saved positions ------------------------------------------------------
local positions = {}

local function savePositionsFile()
    if type(writefile) ~= "function" then return end
    local ok, encoded = pcall(function() return HttpService:JSONEncode(positions) end)
    if not ok then return end
    pcall(function()
        if type(makefolder) == "function" then
            pcall(makefolder, "Fentware")
        end
        writefile(CONFIG.PositionFile, encoded)
    end)
end

local function loadPositionsFile()
    if type(readfile) ~= "function" then return end
    local ok, raw = pcall(readfile, CONFIG.PositionFile)
    if not ok or type(raw) ~= "string" or raw == "" then return end
    local decodeOk, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if decodeOk and type(data) == "table" then
        positions = data
    end
end

local function savePosition(slot)
    local root = getRoot()
    if not root then
        notify("Positions", "No character", "alert-triangle")
        return
    end
    local components = { root.CFrame:GetComponents() }
    positions[tostring(slot)] = components
    savePositionsFile()
    notify("Positions", "Saved slot " .. tostring(slot), "save")
end

local function loadPosition(slot)
    local components = positions[tostring(slot)]
    if type(components) ~= "table" or #components ~= 12 then
        notify("Positions", "Slot " .. tostring(slot) .. " is empty", "alert-triangle")
        return
    end
    local root = getRoot()
    if not root then
        notify("Positions", "No character", "alert-triangle")
        return
    end
    local ok = pcall(function()
        root.CFrame = CFrame.new(table.unpack(components))
    end)
    if ok then
        notify("Positions", "Loaded slot " .. tostring(slot), "map-pin")
    else
        notify("Positions", "Could not apply slot " .. tostring(slot), "alert-triangle")
    end
end

-- ═══════════════════════════════ server ═══════════════════════════════
local function playerList()
    local names = {}
    for _, player in ipairs(Players:GetPlayers()) do
        names[#names + 1] = player.Name
    end
    table.sort(names)
    return table.concat(names, ", ")
end

local function serverSummary()
    return table.concat({
        "PlaceId: " .. tostring(game.PlaceId),
        "JobId: " .. tostring(game.JobId),
        "Players: " .. tostring(#Players:GetPlayers()) .. "/" .. tostring(game.MaxPlayers or 0),
        "Executor: " .. executorName(),
    }, "\n")
end


local genv = (type(getgenv) == "function" and getgenv()) or _G

local Config = {
    dir = "Fentware/configs",
    settingsFile = "Fentware/settings.json",
    registry = {},
    order = {},
    name = "default",
    suppress = false,   -- true while we push a value into a UI element
    loading = false,    -- true while a whole config is being applied
    saveToken = 0,
    queued = false,
    warnedQueue = false,
    settings = {
        current = "default",  -- config used on startup
        autoload = true,      -- load that config whenever the script starts
        autoSave = true,      -- write changes to the current config automatically
        reexec = true,        -- re-run the script after a teleport / server hop
    },
}

local fsOk = type(writefile) == "function" and type(readfile) == "function"

-- ── file helpers ─────────────────────────────────────────────────────────
local function ensureFolders()
    if type(makefolder) ~= "function" then return end
    for _, path in ipairs({ "Fentware", Config.dir }) do
        pcall(function()
            if type(isfolder) ~= "function" or not isfolder(path) then
                makefolder(path)
            end
        end)
    end
end

local function readJson(path)
    if not fsOk then return nil end
    if type(isfile) == "function" then
        local ok, exists = pcall(isfile, path)
        if ok and not exists then return nil end
    end
    local ok, raw = pcall(readfile, path)
    if not ok or type(raw) ~= "string" or raw == "" then return nil end
    local decoded, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if decoded and type(data) == "table" then return data end
    return nil
end

local function writeJson(path, data)
    if not fsOk then return false end
    ensureFolders()
    local ok, encoded = pcall(function() return HttpService:JSONEncode(data) end)
    if not ok then return false end
    return (pcall(writefile, path, encoded))
end

local function cleanName(name)
    name = tostring(name or ""):gsub("[^%w%-_ ]", ""):gsub("^%s*(.-)%s*$", "%1")
    if name == "" then return nil end
    return name:sub(1, 40)
end

local function configPath(name)
    return Config.dir .. "/" .. name .. ".json"
end

local function saveSettings()
    writeJson(Config.settingsFile, Config.settings)
end

local function listConfigs()
    local names = {}
    if type(listfiles) ~= "function" then return names end
    local ok, files = pcall(listfiles, Config.dir)
    if not ok or type(files) ~= "table" then return names end
    for _, path in ipairs(files) do
        local name = tostring(path):match("([^/\\]+)%.json$")
        if name then names[#names + 1] = name end
    end
    table.sort(names)
    return names
end

local function configExists(name)
    return readJson(configPath(name)) ~= nil
end

-- load persisted settings
do
    local saved = readJson(Config.settingsFile)
    if saved then
        for key, default in pairs(Config.settings) do
            if saved[key] ~= nil and type(saved[key]) == type(default) then
                Config.settings[key] = saved[key]
            end
        end
    end
    Config.name = cleanName(Config.settings.current) or "default"
end

-- ── value (de)serialisation ──────────────────────────────────────────────
local function r255(x) return math.floor(x * 255 + 0.5) end

local function encodeValue(v)
    if typeof(v) == "Color3" then
        return { __c = { r255(v.R), r255(v.G), r255(v.B) } }
    elseif typeof(v) == "EnumItem" then
        return v.Name
    end
    return v
end

local function decodeValue(v)
    if type(v) == "table" and type(v.__c) == "table" then
        return Color3.fromRGB(v.__c[1] or 0, v.__c[2] or 0, v.__c[3] or 0)
    end
    return v
end

local function sameValue(a, b)
    if typeof(a) == "Color3" and typeof(b) == "Color3" then
        return r255(a.R) == r255(b.R) and r255(a.G) == r255(b.G) and r255(a.B) == r255(b.B)
    end
    if type(a) == "number" and type(b) == "number" then
        return math.abs(a - b) < 1e-6
    end
    return a == b
end

-- ── element registry (every toggle / slider / dropdown / picker / keybind) ──
local saveConfig -- forward declaration

local function scheduleSave()
    if not Config.settings.autoSave or Config.loading then return end
    Config.saveToken = Config.saveToken + 1
    local token = Config.saveToken
    task.delay(1, function()
        if token == Config.saveToken and runtimeAlive then
            saveConfig(Config.name, true)
        end
    end)
end

local function register(kind, sectionTitle, props, default)
    local id = tostring(sectionTitle) .. "/" .. tostring(props.Title or kind)
    if Config.registry[id] then id = id .. "#" .. tostring(#Config.order + 1) end

    local entry = { id = id, kind = kind, default = default, current = default, cb = props.Callback }
    Config.registry[id] = entry
    Config.order[#Config.order + 1] = id

    props.Callback = function(value, ...)
        entry.current = value
        if not Config.suppress and entry.cb then
            entry.cb(value, ...)
        end
        scheduleSave()
    end
    return entry
end

local function wrapSection(section, title)
    for _, kind in ipairs({ "Toggle", "Slider", "Dropdown", "Colorpicker", "Keybind" }) do
        local original = section[kind]
        if type(original) == "function" then
            section[kind] = function(self, props)
                local default
                if kind == "Toggle" then
                    default = props.Value == true
                elseif kind == "Slider" then
                    default = type(props.Value) == "table" and props.Value.Default or props.Value
                elseif kind == "Colorpicker" then
                    default = props.Default
                else
                    default = props.Value
                end
                local entry = register(kind, title, props, default)
                local element = original(self, props)
                entry.element = element
                return element
            end
        end
    end
    return section
end

local function wrapTab(tab)
    local ok, err = pcall(function()
        local original = tab.Section
        tab.__rawSection = original
        tab.Section = function(self, props)
            local section = original(self, props)
            return wrapSection(section, props and props.Title or "section")
        end
    end)
    if not ok then
        warn("[Fentware] config wrapper failed for a tab: " .. tostring(err))
    end
    return tab
end

local SETTERS = {
    Toggle = { "Set" },
    Slider = { "Set" },
    Dropdown = { "Select", "Set" },
    Colorpicker = { "Update", "Set" },
    Keybind = { "Set" },
}

-- pushes a value into the UI element (without firing the callback twice) and
-- then runs the real callback exactly once
local function applyEntry(entry, value)
    Config.suppress = true
    local element = entry.element
    if element then
        for _, method in ipairs(SETTERS[entry.kind] or {}) do
            if type(element[method]) == "function" then
                local ok
                if entry.kind == "Colorpicker" then
                    ok = pcall(element[method], element, value, 0)
                else
                    ok = pcall(element[method], element, value)
                end
                if ok then break end
            end
        end
    end
    Config.suppress = false

    entry.current = value
    if entry.cb then
        local ok, err = pcall(entry.cb, value)
        if not ok then
            warn("[Fentware] config: " .. entry.id .. " failed: " .. tostring(err))
        end
    end
end

local function validFor(kind, value)
    if value == nil then return false end
    if kind == "Toggle" then return type(value) == "boolean" end
    if kind == "Slider" then return type(value) == "number" end
    if kind == "Colorpicker" then return typeof(value) == "Color3" end
    return type(value) == "string" or type(value) == "number" or type(value) == "boolean"
end

local function snapshot()
    local values = {}
    for _, id in ipairs(Config.order) do
        local entry = Config.registry[id]
        if not sameValue(entry.current, entry.default) then
            values[id] = encodeValue(entry.current)
        end
    end
    return values
end

saveConfig = function(name, quiet)
    name = cleanName(name)
    if not name then
        notify("Config", "Enter a config name first", "alert-triangle")
        return false
    end
    if not fsOk then
        notify("Config", "This executor has no file functions", "alert-triangle")
        return false
    end
    local ok = writeJson(configPath(name), { version = 1, saved = os.time(), values = snapshot() })
    if not ok then
        notify("Config", "Could not write " .. name, "alert-triangle")
        return false
    end
    Config.name = name
    Config.settings.current = name
    saveSettings()
    if not quiet then
        notify("Config", "Saved " .. name, "save")
    end
    return true
end

local function loadConfig(name, quiet)
    name = cleanName(name)
    if not name then
        notify("Config", "Enter a config name first", "alert-triangle")
        return false
    end
    local file = readJson(configPath(name))
    if not file or type(file.values) ~= "table" then
        if not quiet then notify("Config", "No config called " .. name, "alert-triangle") end
        return false
    end

    Config.loading = true
    local applied = 0
    for _, id in ipairs(Config.order) do
        local entry = Config.registry[id]
        local target = file.values[id]
        if target ~= nil then target = decodeValue(target) else target = entry.default end
        if validFor(entry.kind, target) and not sameValue(target, entry.current) then
            applyEntry(entry, target)
            applied = applied + 1
        end
    end
    Config.loading = false

    Config.name = name
    Config.settings.current = name
    saveSettings()
    if not quiet then
        notify("Config", ("Loaded %s (%d changes)"):format(name, applied), "folder-open")
    end
    return true
end

local function deleteConfig(name)
    name = cleanName(name)
    if not name or type(delfile) ~= "function" then
        notify("Config", "Cannot delete here", "alert-triangle")
        return false
    end
    local ok = pcall(delfile, configPath(name))
    notify("Config", ok and ("Deleted " .. name) or "Delete failed", ok and "trash-2" or "alert-triangle")
    return ok
end

-- ── re-execute after teleport / server hop ───────────────────────────────
-- queue_on_teleport needs something to run on the next server. Set ONE of these:
--   CONFIG.ScriptURL   raw url of this script (or of the Fentware loader)
--   CONFIG.ScriptFile  a file in your executor's workspace folder
--   getgenv().FentwareReload = "<lua source>"   (the loader can set this)
local function reloadCall()
    if type(genv.FentwareReload) == "string" and genv.FentwareReload ~= "" then
        return genv.FentwareReload
    end
    if type(CONFIG.ScriptURL) == "string" and CONFIG.ScriptURL ~= "" then
        return ("loadstring(game:HttpGet(%q))()"):format(CONFIG.ScriptURL)
    end
    if type(CONFIG.ScriptFile) == "string" and CONFIG.ScriptFile ~= "" then
        return ("loadstring(readfile(%q))()"):format(CONFIG.ScriptFile)
    end
    return nil
end

local function queueReload()
    if Config.queued or not Config.settings.reexec then return false end

    local queueFn = queue_on_teleport
        or (type(syn) == "table" and syn.queue_on_teleport)
        or (type(fluxus) == "table" and fluxus.queue_on_teleport)
    if type(queueFn) ~= "function" then
        if not Config.warnedQueue then
            Config.warnedQueue = true
            notify("Autoload", "This executor has no queue_on_teleport", "alert-triangle", 6)
        end
        return false
    end

    local call = reloadCall()
    if not call then
        if not Config.warnedQueue then
            Config.warnedQueue = true
            notify("Autoload", "Set CONFIG.ScriptURL (or ScriptFile) so the hub can reload itself", "alert-triangle", 8)
        end
        return false
    end

    -- the payload re-checks the settings file, so turning "re-execute" off
    -- also cancels an already queued run
    local payload = ([[
if not game:IsLoaded() then game.Loaded:Wait() end
local okS, s = pcall(function()
    return game:GetService("HttpService"):JSONDecode(readfile(%q))
end)
if okS and type(s) == "table" and s.reexec == false then return end
task.wait(1)
local okR, errR = pcall(function()
%s
end)
if not okR then warn("[Fentware] reload failed: " .. tostring(errR)) end
]]):format(Config.settingsFile, call)

    local ok, err = pcall(queueFn, payload)
    if ok then
        Config.queued = true
        return true
    end
    warn("[Fentware] queue_on_teleport failed: " .. tostring(err))
    return false
end

local teleportConn = LocalPlayer.OnTeleport:Connect(function(state)
    if state == Enum.TeleportState.Failed then return end
    if Config.settings.autoSave then saveConfig(Config.name, true) end
    queueReload()
end)

-- ── full unload (used by the Unload button and by a re-execution) ────────
local function unloadAll()
    runtimeAlive = false
    if genv.FentwareUnload == unloadAll then genv.FentwareUnload = nil end
    pcall(function() teleportConn:Disconnect() end)
    shutdownAim()
    setCollision(false)
    setInspector(false)
    setEsp(false)
    setCrosshair(false)
    stopFly()
    stopNoclip()
    setInfiniteJump(false)
    setAutoJump(false)
    stopAntiVoid()
    setAntiAfk(false)
    setHideOthers(false)
    setInvisible(false)
    setAccessoriesHidden(false)
    restoreLighting()
    setNoFog(false)
    if characterConn then
        pcall(function() characterConn:Disconnect() end)
    end
    pcall(function() Window:Destroy() end)
    print("[Fentware] universal hub unloaded")
end
genv.FentwareUnload = unloadAll

-- ═══════════════════════════════ tabs ═════════════════════════════════
-- builds one tab; an error in it is reported instead of killing the rest of the script
local function guard(name, build)
    local ok, err = xpcall(build, function(e) return tostring(e) .. "\n" .. tostring(debug.traceback()) end)
    if not ok then
        warn("[Fentware] " .. name .. " tab failed: " .. tostring(err))
        notify(name .. " tab failed", tostring(err):match("^[^\n]*"), "alert-triangle", 12)
    end
end

local PlayerTab = wrapTab(Window:Tab({ Title = "Player", Icon = "user", IconShape = "Square", Border = true }))
local AimTab = wrapTab(Window:Tab({ Title = "Aim", Icon = "crosshair", IconShape = "Square", Border = true }))
local VisualTab = wrapTab(Window:Tab({ Title = "Visuals", Icon = "eye", IconShape = "Square", Border = true }))
local TeleportTab = wrapTab(Window:Tab({ Title = "Teleport", Icon = "map-pin", IconShape = "Square", Border = true }))
local ServerTab = wrapTab(Window:Tab({ Title = "Server", Icon = "server", IconShape = "Square", Border = true }))
local SettingsTab = wrapTab(Window:Tab({ Title = "Settings", Icon = "settings", IconShape = "Square", Border = true }))

-- ── player ────────────────────────────────────────────────────────────
guard("Player", function()
    local movement = PlayerTab:Section({ Title = "Movement", TextSize = 16 })

    movement:Slider({
        Title = "WalkSpeed",
        Desc = "Applied on respawn too",
        Step = 1,
        Value = { Min = 0, Max = 500, Default = 16 },
        Callback = function(value)
            desired.walkSpeed = value
            desired.applyWalk = true
            applyWalkSpeed()
        end,
    })

    movement:Slider({
        Title = "JumpPower",
        Step = 1,
        Value = { Min = 0, Max = 500, Default = 50 },
        Callback = function(value)
            desired.jumpPower = value
            desired.applyJump = true
            applyJumpPower()
        end,
    })

    movement:Slider({
        Title = "HipHeight",
        Step = 0.5,
        Value = { Min = 0, Max = 12, Default = 2 },
        Callback = function(value)
            desired.hipHeight = value
            desired.applyHip = true
            applyHipHeight()
        end,
    })

    movement:Toggle({
        Title = "Fly",
        Desc = "WASD + Space / LeftCtrl. BodyVelocity based.",
        Callback = function(state)
            if state then
                if not startFly() then
                    return
                end
            else
                stopFly()
            end
        end,
    })

    movement:Slider({
        Title = "Fly speed",
        Step = 5,
        Value = { Min = 10, Max = 300, Default = 60 },
        Callback = function(value)
            desired.flySpeed = value
        end,
    })

    local character = PlayerTab:Section({ Title = "Character", TextSize = 16 })

    character:Toggle({
        Title = "Noclip",
        Desc = "Parts are restored when toggled off",
        Callback = function(state)
            if state then startNoclip() else stopNoclip() end
        end,
    })

    character:Toggle({
        Title = "Infinite jump",
        Callback = function(state)
            setInfiniteJump(state)
        end,
    })

    character:Toggle({
        Title = "Auto-jump",
        Desc = "Jumps whenever you touch the ground",
        Callback = function(state)
            setAutoJump(state)
        end,
    })

    character:Toggle({
        Title = "Freeze",
        Desc = "Anchors HumanoidRootPart",
        Callback = function(state)
            setFreeze(state)
        end,
    })

    character:Toggle({
        Title = "Anti-void",
        Desc = "Puts you back at the last safe spot",
        Callback = function(state)
            if state then startAntiVoid() else stopAntiVoid() end
        end,
    })

    character:Toggle({
        Title = "Anti-AFK",
        Value = true,
        Callback = function(state)
            setAntiAfk(state)
        end,
    })

    character:Toggle({
        Title = "Invisible (local)",
        Desc = "Only your client stops rendering you",
        Callback = function(state)
            setInvisible(state)
        end,
    })

    character:Toggle({
        Title = "Hide accessories (local)",
        Desc = "Hides hats and other accessories from your view",
        Callback = function(state)
            setAccessoriesHidden(state)
        end,
    })

    local actions = PlayerTab:Section({ Title = "Actions", TextSize = 16 })

    actions:Button({
        Title = "Reset character",
        Icon = "rotate-ccw",
        Callback = function()
            local humanoid = getHumanoid()
            if humanoid then
                pcall(function() humanoid.Health = 0 end)
            else
                notify("Reset", "No character", "alert-triangle")
            end
        end,
    })

    actions:Button({
        Title = "Respawn",
        Desc = "Breaks joints; the game respawns you normally",
        Icon = "refresh-cw",
        Callback = function()
            local char = getCharacter()
            if not char then
                notify("Respawn", "No character", "alert-triangle")
                return
            end
            local ok = pcall(function()
                local humanoid = char:FindFirstChildOfClass("Humanoid")
                if humanoid then
                    humanoid.Health = 0
                else
                    char:BreakJoints()
                end
            end)
            if not ok then
                notify("Respawn", "This game blocks client respawns", "alert-triangle")
            end
        end,
    })

    setAntiAfk(true)
end)

-- ── aim ───────────────────────────────────────────────────────────────
guard("Aim", function()
    local PART_VALUES = { "Head", "Torso", "HumanoidRootPart", "Closest part" }
    local PRIORITY_VALUES = { "Closest to cursor", "Closest to player", "Lowest health" }

    local general = AimTab:Section({ Title = "General", TextSize = 16 })

    general:Dropdown({
        Title = "FOV origin",
        Desc = "Where the FOV circles are centered (both aimbot and silent aim)",
        Values = { "Cursor", "Screen center" },
        Value = "Cursor",
        Callback = function(value)
            aim.origin = value
        end,
    })

    -- aimbot ---------------------------------------------------------------
    local bot = AimTab:Section({ Title = "Aimbot", TextSize = 16 })

    bot:Toggle({
        Title = "Enable aimbot",
        Desc = "Pulls your aim onto the target while the aim key is held",
        Callback = function(state)
            aim.enabled = state
            if not state then aim.locked = nil end
        end,
    })

    bot:Dropdown({
        Title = "Method",
        Desc = "Camera rotates the camera. Mouse moves the cursor (needs mousemoverel).",
        Values = { "Camera", "Mouse" },
        Value = "Camera",
        Callback = function(value)
            if value == "Mouse" and type(mousemoverel) ~= "function" then
                notify("Aimbot", "This executor has no mousemoverel; using Camera", "alert-triangle")
                aim.method = "Camera"
                return
            end
            aim.method = value
        end,
    })

    bot:Dropdown({
        Title = "Aim key",
        Values = { "Right mouse", "Left mouse", "Left shift", "Left alt", "E", "Q", "Always" },
        Value = "Right mouse",
        Callback = function(value)
            aim.key = value
        end,
    })

    bot:Dropdown({
        Title = "Target part",
        Values = PART_VALUES,
        Value = "Head",
        Callback = function(value)
            aim.part = value
        end,
    })

    bot:Dropdown({
        Title = "Target priority",
        Values = PRIORITY_VALUES,
        Value = "Closest to cursor",
        Callback = function(value)
            aim.priority = value
        end,
    })

    bot:Slider({
        Title = "FOV radius",
        Step = 5,
        Value = { Min = 10, Max = 800, Default = 120 },
        Callback = function(value)
            aim.fov = value
        end,
    })

    bot:Toggle({
        Title = "Show FOV circle",
        Value = true,
        Callback = function(state)
            aim.showFov = state
        end,
    })

    bot:Slider({
        Title = "Strength",
        Desc = "1 = instant snap, lower = smoother",
        Step = 0.05,
        Value = { Min = 0.05, Max = 1, Default = 0.35 },
        Callback = function(value)
            aim.strength = value
        end,
    })

    bot:Slider({
        Title = "Prediction",
        Desc = "Seconds of target velocity to lead by",
        Step = 0.01,
        Value = { Min = 0, Max = 0.3, Default = 0 },
        Callback = function(value)
            aim.prediction = value
        end,
    })

    bot:Slider({
        Title = "Max distance",
        Step = 50,
        Value = { Min = 50, Max = 5000, Default = 1500 },
        Callback = function(value)
            aim.maxDistance = value
        end,
    })

    bot:Toggle({
        Title = "Team check",
        Desc = "Ignore teammates",
        Value = true,
        Callback = function(state)
            aim.teamCheck = state
        end,
    })

    bot:Toggle({
        Title = "Wall check",
        Desc = "Only target players you can see",
        Value = true,
        Callback = function(state)
            aim.wallCheck = state
        end,
    })

    bot:Toggle({
        Title = "Sticky target",
        Desc = "Stay on the same player until the key is released",
        Callback = function(state)
            aim.sticky = state
            if not state then aim.locked = nil end
        end,
    })

    -- silent aim -------------------------------------------------------------
    local quiet = AimTab:Section({ Title = "Silent aim", TextSize = 16 })

    local silentToggle
    silentToggle = quiet:Toggle({
        Title = "Enable silent aim",
        Desc = "Redirects the game's own aim rays to the target. No camera movement.",
        Callback = function(state)
            if state then
                local ok, reason = ensureSilentHooks()
                if not ok then
                    silent.enabled = false
                    notify("Silent aim", tostring(reason), "alert-triangle", 6)
                    pcall(function() silentToggle:Set(false) end)
                    return
                end
            end
            silent.enabled = state
            if not state then
                silent.pos = nil
                silent.part_ = nil
            end
        end,
    })

    quiet:Dropdown({
        Title = "Target part",
        Values = PART_VALUES,
        Value = "Head",
        Callback = function(value)
            silent.part = value
        end,
    })

    quiet:Dropdown({
        Title = "Target priority",
        Values = PRIORITY_VALUES,
        Value = "Closest to cursor",
        Callback = function(value)
            silent.priority = value
        end,
    })

    quiet:Slider({
        Title = "FOV radius",
        Step = 5,
        Value = { Min = 10, Max = 1000, Default = 150 },
        Callback = function(value)
            silent.fov = value
        end,
    })

    quiet:Toggle({
        Title = "Show FOV circle",
        Value = true,
        Callback = function(state)
            silent.showFov = state
        end,
    })

    quiet:Slider({
        Title = "Hit chance %",
        Desc = "Chance that a given aim ray gets redirected",
        Step = 1,
        Value = { Min = 1, Max = 100, Default = 100 },
        Callback = function(value)
            silent.hitChance = value
        end,
    })

    quiet:Slider({
        Title = "Prediction",
        Desc = "Seconds of target velocity to lead by",
        Step = 0.01,
        Value = { Min = 0, Max = 0.3, Default = 0 },
        Callback = function(value)
            silent.prediction = value
        end,
    })

    quiet:Slider({
        Title = "Max distance",
        Step = 50,
        Value = { Min = 50, Max = 5000, Default = 2000 },
        Callback = function(value)
            silent.maxDistance = value
        end,
    })

    quiet:Toggle({
        Title = "Team check",
        Desc = "Ignore teammates",
        Value = true,
        Callback = function(state)
            silent.teamCheck = state
        end,
    })

    quiet:Toggle({
        Title = "Wall check",
        Desc = "Only target players you can see",
        Callback = function(state)
            silent.wallCheck = state
        end,
    })

    local hooks = AimTab:Section({ Title = "Silent aim hooks", TextSize = 16 })

    hooks:Toggle({
        Title = "Workspace:Raycast",
        Desc = "Most modern shooters use this",
        Value = true,
        Callback = function(state)
            silent.useRaycast = state
        end,
    })

    hooks:Toggle({
        Title = "Workspace:FindPartOnRay*",
        Desc = "Older raycast API",
        Value = true,
        Callback = function(state)
            silent.useFindPartOnRay = state
        end,
    })

    hooks:Toggle({
        Title = "Mouse.Hit / Target / UnitRay",
        Desc = "For games that read the mouse directly",
        Value = true,
        Callback = function(state)
            silent.useMouse = state
        end,
    })

    hooks:Toggle({
        Title = "Camera ScreenPointToRay",
        Desc = "For games that build their aim ray from the cursor",
        Value = true,
        Callback = function(state)
            silent.useCameraRay = state
        end,
    })
end)

-- ── visuals ───────────────────────────────────────────────────────────
guard("Visuals", function()
    local espSection = VisualTab:Section({ Title = "Player ESP", TextSize = 16 })

    espSection:Toggle({
        Title = "Enable ESP",
        Callback = function(state)
            setEsp(state)
        end,
    })

    espSection:Toggle({
        Title = "Names",
        Value = true,
        Callback = function(state)
            esp.names = state
        end,
    })

    espSection:Toggle({
        Title = "Distance",
        Value = true,
        Callback = function(state)
            esp.distance = state
        end,
    })

    espSection:Toggle({
        Title = "Health text",
        Callback = function(state)
            esp.health = state
        end,
    })

    espSection:Toggle({
        Title = "Held item",
        Desc = "Shows the Tool the player is holding",
        Callback = function(state)
            esp.tool = state
        end,
    })

    espSection:Toggle({
        Title = "Box highlight",
        Desc = "Fill + outline around the whole character",
        Value = true,
        Callback = function(state)
            esp.box = state
        end,
    })

    espSection:Toggle({
        Title = "2D box",
        Desc = "Screen-space rectangle, approximate size",
        Callback = function(state)
            esp.box2d = state
        end,
    })

    espSection:Toggle({
        Title = "Health bar",
        Desc = "Vertical bar next to the 2D box position",
        Callback = function(state)
            esp.healthBar = state
        end,
    })

    espSection:Toggle({
        Title = "Skeleton",
        Desc = "Bone lines (R6 and R15)",
        Callback = function(state)
            esp.skeleton = state
        end,
    })

    espSection:Toggle({
        Title = "Tracers",
        Callback = function(state)
            esp.tracers = state
        end,
    })

    local espFilters = VisualTab:Section({ Title = "ESP filters + style", TextSize = 16 })

    espFilters:Toggle({
        Title = "Hide teammates",
        Callback = function(state)
            esp.teamCheck = state
        end,
    })

    espFilters:Toggle({
        Title = "Team colors",
        Desc = "Color each player by their team",
        Callback = function(state)
            esp.teamColor = state
        end,
    })

    espFilters:Toggle({
        Title = "Visibility color",
        Desc = "Uses the visible color when there is a clear line of sight",
        Callback = function(state)
            esp.visCheck = state
        end,
    })

    espFilters:Slider({
        Title = "Max distance",
        Step = 50,
        Value = { Min = 50, Max = 5000, Default = 2000 },
        Callback = function(value)
            esp.maxDistance = value
        end,
    })

    espFilters:Slider({
        Title = "Text size",
        Step = 1,
        Value = { Min = 8, Max = 24, Default = 13 },
        Callback = function(value)
            esp.textSize = value
        end,
    })

    espFilters:Slider({
        Title = "Highlight fill transparency",
        Step = 0.05,
        Value = { Min = 0, Max = 1, Default = 0.72 },
        Callback = function(value)
            esp.fillTransparency = value
        end,
    })

    espFilters:Dropdown({
        Title = "Tracer origin",
        Values = { "Bottom", "Center", "Cursor" },
        Value = "Bottom",
        Callback = function(value)
            esp.tracerOrigin = value
        end,
    })

    espFilters:Colorpicker({
        Title = "ESP color",
        Default = CONFIG.EspColor,
        Callback = function(color)
            esp.color = color
        end,
    })

    espFilters:Colorpicker({
        Title = "Visible color",
        Default = CONFIG.VisibleColor,
        Callback = function(color)
            esp.visibleColor = color
        end,
    })

    espFilters:Colorpicker({
        Title = "Tracer color",
        Default = CONFIG.TracerColor,
        Callback = function(color)
            esp.tracerColor = color
        end,
    })

    local world = VisualTab:Section({ Title = "World collision", TextSize = 16 })

    world:Toggle({
        Title = "Show collision boxes",
        Desc = "Draws what rays can hit around you. Red = invisible part, blue = visible part.",
        Callback = function(state)
            setCollision(state)
        end,
    })

    world:Dropdown({
        Title = "Show",
        Desc = "Parts with CanQuery off are not listed by the engine, so they never appear",
        Values = { "Everything bullets can hit", "Invisible blockers", "Solid only (CanCollide)" },
        Value = "Everything bullets can hit",
        Callback = function(value)
            collision.mode = value
        end,
    })

    world:Slider({
        Title = "Radius",
        Step = 10,
        Value = { Min = 20, Max = 600, Default = 150 },
        Callback = function(value)
            collision.radius = value
        end,
    })

    world:Slider({
        Title = "Max parts",
        Step = 100,
        Value = { Min = 100, Max = 3000, Default = 1500 },
        Callback = function(value)
            collision.maxParts = value
        end,
    })

    world:Slider({
        Title = "Transparency",
        Step = 0.05,
        Value = { Min = 0.1, Max = 0.95, Default = 0.65 },
        Callback = function(value)
            collision.transparency = value
        end,
    })

    world:Toggle({
        Title = "Draw through walls",
        Value = true,
        Callback = function(state)
            collision.alwaysOnTop = state
        end,
    })

    world:Colorpicker({
        Title = "Invisible part color",
        Default = Color3.fromRGB(255, 60, 60),
        Callback = function(color)
            collision.invisibleColor = color
        end,
    })

    world:Colorpicker({
        Title = "Visible part color",
        Default = Color3.fromRGB(60, 160, 255),
        Callback = function(color)
            collision.visibleColor = color
        end,
    })

    world:Toggle({
        Title = "Collision inspector",
        Desc = "Shows what a ray under your cursor hits: name, transparency, CanCollide, CanQuery, collision group",
        Callback = function(state)
            setInspector(state)
        end,
    })

    local lighting = VisualTab:Section({ Title = "Lighting", TextSize = 16 })

    lighting:Toggle({
        Title = "Fullbright",
        Desc = "Also removes fog while on",
        Callback = function(state)
            setFullbright(state)
        end,
    })

    lighting:Toggle({
        Title = "No fog",
        Callback = function(state)
            setNoFog(state)
        end,
    })

    lighting:Slider({
        Title = "Clock time",
        Step = 0.5,
        Value = { Min = 0, Max = 24, Default = 14 },
        Callback = function(value)
            pcall(function() Lighting.ClockTime = value end)
        end,
    })

    lighting:Slider({
        Title = "Brightness",
        Step = 0.1,
        Value = { Min = 0, Max = 5, Default = 2 },
        Callback = function(value)
            pcall(function() Lighting.Brightness = value end)
        end,
    })

    lighting:Colorpicker({
        Title = "Ambient color",
        Default = Color3.fromRGB(128, 128, 128),
        Callback = function(color)
            pcall(function() Lighting.Ambient = color end)
        end,
    })

    local camera = VisualTab:Section({ Title = "Camera", TextSize = 16 })

    camera:Slider({
        Title = "Field of view",
        Step = 1,
        Value = { Min = 40, Max = 120, Default = 70 },
        Callback = function(value)
            local cam = getCamera()
            if cam then cam.FieldOfView = value end
        end,
    })

    camera:Toggle({
        Title = "Crosshair",
        Callback = function(state)
            setCrosshair(state)
        end,
    })

    camera:Dropdown({
        Title = "Camera mode",
        Values = { "Default", "First person" },
        Value = "Default",
        Callback = function(value)
            pcall(function()
                LocalPlayer.CameraMode = (value == "First person")
                        and Enum.CameraMode.LockFirstPerson
                    or Enum.CameraMode.Classic
            end)
        end,
    })

    camera:Slider({
        Title = "Max zoom distance",
        Step = 10,
        Value = { Min = 20, Max = 1000, Default = 128 },
        Callback = function(value)
            pcall(function() LocalPlayer.CameraMaxZoomDistance = value end)
        end,
    })

    camera:Input({
        Title = "Spectate player",
        Desc = "Binds the camera to another player",
        Placeholder = "player name",
        Callback = function(value)
            spectate(value)
        end,
    })

    camera:Button({
        Title = "Stop spectating",
        Icon = "eye-off",
        Callback = stopSpectate,
    })

    local others = VisualTab:Section({ Title = "Other players", TextSize = 16 })

    others:Toggle({
        Title = "Hide other players",
        Desc = "Client-side only",
        Callback = function(state)
            setHideOthers(state)
        end,
    })
end)

-- ── teleport ──────────────────────────────────────────────────────────
guard("Teleport", function()
    local travel = TeleportTab:Section({ Title = "Travel", TextSize = 16 })

    travel:Button({
        Title = "Server hop",
        Icon = "shuffle",
        Callback = serverHop,
    })

    travel:Button({
        Title = "Rejoin this server",
        Icon = "refresh-cw",
        Callback = rejoin,
    })

    travel:Button({
        Title = "Teleport to spawn",
        Icon = "home",
        Callback = teleportToSpawn,
    })

    travel:Input({
        Title = "Join by JobId",
        Placeholder = "paste a JobId",
        Callback = function(value)
            joinJobId(value)
        end,
    })

    local players = TeleportTab:Section({ Title = "Players", TextSize = 16 })

    players:Input({
        Title = "Teleport to player",
        Desc = "Partial name is enough",
        Placeholder = "player name",
        Callback = function(value)
            teleportToPlayer(value)
        end,
    })

    players:Button({
        Title = "Teleport to cursor",
        Icon = "mouse-pointer",
        Callback = teleportToCursor,
    })

    local saved = TeleportTab:Section({ Title = "Saved positions", TextSize = 16 })

    for slot = 1, 3 do
        saved:Button({
            Title = "Save slot " .. tostring(slot),
            Icon = "save",
            Callback = function()
                savePosition(slot)
            end,
        })
        saved:Button({
            Title = "Load slot " .. tostring(slot),
            Icon = "map-pin",
            Callback = function()
                loadPosition(slot)
            end,
        })
    end

    saved:Button({
        Title = "Copy current position",
        Icon = "copy",
        Callback = function()
            local root = getRoot()
            if not root then
                notify("Positions", "No character", "alert-triangle")
                return
            end
            local p = root.Position
            local text = ("%d, %d, %d"):format(math.floor(p.X), math.floor(p.Y), math.floor(p.Z))
            if copy(text) then
                notify("Positions", "Copied: " .. text, "copy")
            else
                notify("Positions", text, "copy")
            end
        end,
    })

    loadPositionsFile()
end)

-- ── server ────────────────────────────────────────────────────────────
local infoParagraph
guard("Server", function()
    local info = ServerTab:Section({ Title = "Instance", TextSize = 16 })

    infoParagraph = info:Paragraph({
        Title = "This server",
        Desc = serverSummary(),
    })

    info:Button({
        Title = "Refresh info",
        Icon = "refresh-cw",
        Callback = function()
            pcall(function()
                infoParagraph:SetDesc(serverSummary())
            end)
        end,
    })

    info:Button({
        Title = "Copy JobId",
        Icon = "copy",
        Callback = function()
            if copy(game.JobId) then
                notify("Server", "JobId copied", "copy")
            else
                notify("Server", tostring(game.JobId), "info")
            end
        end,
    })

    info:Button({
        Title = "Copy PlaceId",
        Icon = "copy",
        Callback = function()
            if copy(game.PlaceId) then
                notify("Server", "PlaceId copied", "copy")
            else
                notify("Server", tostring(game.PlaceId), "info")
            end
        end,
    })

    info:Button({
        Title = "Copy game link",
        Icon = "link",
        Callback = function()
            local link = ("https://www.roblox.com/games/%s"):format(tostring(game.PlaceId))
            if copy(link) then
                notify("Server", "Game link copied", "link")
            else
                notify("Server", link, "info")
            end
        end,
    })

    local roster = ServerTab:Section({ Title = "Players", TextSize = 16 })

    roster:Paragraph({
        Title = "Roster",
        Desc = playerList(),
    })

    roster:Button({
        Title = "Copy player list",
        Icon = "clipboard",
        Callback = function()
            if copy(playerList()) then
                notify("Server", "Player list copied", "copy")
            end
        end,
    })
end)

-- ── settings ──────────────────────────────────────────────────────────
guard("Settings", function()
    local ui = SettingsTab:Section({ Title = "Interface", TextSize = 16 })

    ui:Dropdown({
        Title = "Theme",
        Values = { "Dark", "Light", "Mellowsi" },
        Value = "Dark",
        Callback = function(value)
            local ok = pcall(function()
                WindUI:SetTheme(value)
            end)
            if not ok then
                notify("Theme", "This build does not know theme " .. tostring(value), "alert-triangle")
            end
        end,
    })

    ui:Keybind({
        Title = "Menu keybind",
        Desc = "Toggles the window",
        Value = CONFIG.Keybind,
        Callback = function(value)
            local ok = pcall(function()
                Window:SetToggleKey(Enum.KeyCode[value])
            end)
            if not ok then
                notify("Keybind", "Unknown key: " .. tostring(value), "alert-triangle")
            end
        end,
    })

    -- configs + autoload (raw section: these controls are NOT stored inside configs) ----
    local okCfg, errCfg = pcall(function()
        local cfg = SettingsTab.__rawSection(SettingsTab, { Title = "Config + autoload", TextSize = 16 })
        local nameInput, listDropdown

        local function refreshList()
            if listDropdown then
                local names = listConfigs()
                pcall(function() listDropdown:Refresh(#names > 0 and names or { "default" }) end)
            end
        end

        nameInput = cfg:Input({
            Title = "Config name",
            Desc = "Letters, numbers, - and _",
            Value = Config.name,
            Placeholder = "default",
            Callback = function(value)
                local name = cleanName(value)
                if name then Config.name = name end
            end,
        })

        local existing = listConfigs()
        listDropdown = cfg:Dropdown({
            Title = "Saved configs",
            Values = #existing > 0 and existing or { "default" },
            Callback = function(value)
                Config.name = tostring(value)
                pcall(function() nameInput:Set(Config.name) end)
            end,
        })

        cfg:Button({
            Title = "Save config",
            Icon = "save",
            Callback = function()
                saveConfig(Config.name)
                refreshList()
            end,
        })

        cfg:Button({
            Title = "Load config",
            Icon = "folder-open",
            Callback = function()
                loadConfig(Config.name)
            end,
        })

        cfg:Button({
            Title = "Delete config",
            Icon = "trash-2",
            Callback = function()
                deleteConfig(Config.name)
                refreshList()
            end,
        })

        cfg:Button({
            Title = "Refresh list",
            Icon = "refresh-cw",
            Callback = refreshList,
        })

        cfg:Toggle({
            Title = "Auto-save changes",
            Desc = "Writes every change to the current config",
            Value = Config.settings.autoSave,
            Callback = function(state)
                Config.settings.autoSave = state
                saveSettings()
            end,
        })

        cfg:Toggle({
            Title = "Load config on execute",
            Desc = "Applies the current config when the script starts (including after a teleport)",
            Value = Config.settings.autoload,
            Callback = function(state)
                Config.settings.autoload = state
                saveSettings()
            end,
        })

        cfg:Toggle({
            Title = "Re-execute after teleport",
            Desc = "Reloads the hub on the next server (needs CONFIG.ScriptURL or ScriptFile)",
            Value = Config.settings.reexec,
            Callback = function(state)
                Config.settings.reexec = state
                saveSettings()
                if state then queueReload() end
            end,
        })

        cfg:Button({
            Title = "Queue reload now",
            Desc = "Re-queues the reload script for the next teleport",
            Icon = "repeat",
            Callback = function()
                Config.queued = false
                local ok = queueReload()
                notify("Autoload", ok and "Reload queued" or "Not queued (see earlier notification)", "repeat")
            end,
        })
    end)
    if not okCfg then
        warn('[Fentware] config section failed: ' .. tostring(errCfg))
        notify('Config UI failed', tostring(errCfg), 'alert-triangle', 10)
    end

    local diagnostics = SettingsTab:Section({ Title = "Diagnostics", TextSize = 16 })

    local statusParagraph = diagnostics:Paragraph({
        Title = "Runtime",
        Desc = "FPS --  ·  ping -- ms",
    })

    diagnostics:Button({
        Title = "Test notification",
        Icon = "bell",
        Callback = function()
            notify("Fentware", "Notifications are working.", "bell")
        end,
    })

    diagnostics:Button({
        Title = "Unload",
        Icon = "trash-2",
        Callback = unloadAll,
    })

    do
        local frames, elapsed = 0, 0
        RunService.RenderStepped:Connect(function(dt)
            if not runtimeAlive then return end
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

            pcall(function()
                statusParagraph:SetDesc(("FPS %d  ·  ping %d ms  ·  WindUI %s")
                    :format(fps, ping, tostring(WindUI.Version)))
            end)
        end)
    end
end)

-- ═════════════════════════════ startup ════════════════════════════════
-- queue the reload for the next teleport right away (covers game-initiated teleports)
queueReload()

-- apply the saved config once the game + character are ready
task.spawn(function()
    if not Config.settings.autoload then return end
    if not game:IsLoaded() then game.Loaded:Wait() end
    local waited = 0
    while waited < 15 and not (getRoot() and getHumanoid()) do
        task.wait(0.25)
        waited = waited + 0.25
    end
    task.wait(0.5)
    if runtimeAlive and configExists(Config.name) and loadConfig(Config.name, true) then
        notify("Autoload", "Loaded config " .. Config.name, "folder-open")
    end
end)

notify(
    "Fentware loaded",
    "Universal hub · " .. tostring(game.PlaceId),
    "check"
)

print(("[Fentware] universal hub ready · WindUI %s · place %s")
    :format(tostring(WindUI.Version), tostring(game.PlaceId)))
