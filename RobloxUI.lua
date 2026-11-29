--[[ =========================================================================
    SCRIPT HUB UI FRAMEWORK  ·  game-agnostic
    =========================================================================
    A reusable window + tab + widget system for Roblox. Purely cosmetic — it
    doesn't touch gameplay, remotes, or the game at all. Use it to build the
    interface for your own tools, then wire up each widget's callback.

    Examples
    --------
        local hub = HubUI.new({ Title = "My Hub", Subtitle = "v1.0" })

        local main = hub:AddTab("Main")
        main:AddSection("General")
        main:AddToggle("Show FPS", true, function(on)
            print("toggle ->", on)
        end)
        main:AddSlider("Speed readout", 0, 100, 16, function(v)
            print("slider ->", v)
        end)
        main:AddSlider("Zoom", 4, 40, 8, function(v) end, function(v)
            return v .. "x"
        end)
        main:AddDropdown("Theme", { "Dark", "Light", "Neon" }, "Dark", function(v)
            print("theme ->", v)
        end)
        main:AddButton("Copy Discord", function()
            print("clicked")
        end)
        main:AddTextbox("Name", "enter text...", "", function(v) end)
        main:AddLabel("Some helper text goes here.")

        local about = hub:AddTab("About")
        about:AddLabel("Made with HubUI.")

        hub:Notify("Loaded", "Welcome to My Hub!", 4)
    ========================================================================= ]]

local TweenService      = game:GetService("TweenService")
local UserInputService  = game:GetService("UserInputService")
local Players           = game:GetService("Players")
local HttpService       = game:GetService("HttpService")

-- ───────────────────────────── theme ─────────────────────────────
local Theme = {
    Background   = Color3.fromRGB(16, 16, 19),
    Sidebar      = Color3.fromRGB(22, 22, 26),
    Surface      = Color3.fromRGB(30, 30, 36),
    SurfaceHover = Color3.fromRGB(38, 38, 46),
    Stroke       = Color3.fromRGB(48, 48, 56),
    Text         = Color3.fromRGB(238, 238, 244),
    Sub          = Color3.fromRGB(148, 148, 160),
    Accent       = Color3.fromRGB(128, 118, 255),
    AccentDark   = Color3.fromRGB(96, 88, 210),
    Danger       = Color3.fromRGB(255, 96, 96),
    Success      = Color3.fromRGB(96, 220, 140),
}

-- ───────────────────────────── helpers ─────────────────────────────
local function inst(class, props, parent)
    local o = Instance.new(class)
    for k, v in next, props do
        o[k] = v
    end
    if parent then
        o.Parent = parent
    end
    return o
end

local function corner(parent, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 6)
    c.Parent = parent
    return c
end

local function stroke(parent, color)
    local s = Instance.new("UIStroke")
    s.Color = color or Theme.Stroke
    s.Thickness = 1
    s.Parent = parent
    return s
end

local function tween(obj, time, goal)
    TweenService:Create(obj, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal):Play()
end

local function guiParent()
    if type(gethui) == "function" then
        local ok, res = pcall(gethui)
        if ok and res then
            return res
        end
    end
    local plr = Players.LocalPlayer
    if plr and plr:FindFirstChildOfClass("PlayerGui") then
        return plr:FindFirstChildOfClass("PlayerGui")
    end
    return game:GetService("CoreGui")
end

-- ───────────────────────── tab widget methods ─────────────────────────
local TabMethods = {}
TabMethods.__index = TabMethods

function TabMethods:NextOrder()
    self._order = self._order + 1
    return self._order
end

function TabMethods:Row(height)
    return inst("Frame", {
        Size = UDim2.new(1, 0, 0, height),
        BackgroundTransparency = 1,
        LayoutOrder = self:NextOrder(),
    }, self.Container)
end

function TabMethods:AddSection(text)
    local lbl = inst("TextLabel", {
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        TextColor3 = Theme.Accent,
        Text = string.upper(text),
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = self:NextOrder(),
    }, self.Container)
    return lbl
end

function TabMethods:AddLabel(text)
    local lbl = inst("TextLabel", {
        Size = UDim2.new(1, 0, 0, 22),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        TextSize = 13,
        TextColor3 = Theme.Sub,
        Text = text,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = self:NextOrder(),
    }, self.Container)
    return lbl
end

function TabMethods:AddToggle(label, default, callback)
    local state = { Value = default == true }
    local row = self:Row(36)

    inst("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, -56, 1, 0),
        Font = Enum.Font.Gotham,
        TextSize = 14,
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = label,
    }, row)

    local pill = inst("TextButton", {
        Size = UDim2.fromOffset(44, 24),
        Position = UDim2.new(1, -44, 0.5, -12),
        BackgroundColor3 = Theme.Surface,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
    }, row)
    corner(pill, 12)
    stroke(pill)

    local knob = inst("Frame", {
        Size = UDim2.fromOffset(18, 18),
        Position = UDim2.new(0, 3, 0.5, -9),
        BackgroundColor3 = Theme.Sub,
        BorderSizePixel = 0,
    }, pill)
    corner(knob, 9)

    local function apply()
        tween(pill, 0.15, {
            BackgroundColor3 = state.Value and Theme.Accent or Theme.Surface,
        })
        tween(knob, 0.15, {
            Position = state.Value and UDim2.new(1, -21, 0.5, -9) or UDim2.new(0, 3, 0.5, -9),
            BackgroundColor3 = state.Value and Color3.fromRGB(255, 255, 255) or Theme.Sub,
        })
    end
    apply()

    local function fire()
        if callback then
            task.spawn(callback, state.Value)
        end
    end

    pill.MouseButton1Click:Connect(function()
        state.Value = not state.Value
        apply()
        fire()
    end)

    function state:Set(v)
        state.Value = v == true
        apply()
        fire()
    end

    return state
end

function TabMethods:AddSlider(label, min, max, default, callback, format)
    min = tonumber(min) or 0
    max = tonumber(max) or 100
    local state = { Value = tonumber(default) or min, Min = min, Max = max }
    local row = self:Row(56)

    inst("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, -80, 0, 22),
        Font = Enum.Font.Gotham,
        TextSize = 14,
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = label,
    }, row)

    local valueLabel = inst("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -80, 0, 0),
        Size = UDim2.fromOffset(80, 22),
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = Theme.Sub,
        TextXAlignment = Enum.TextXAlignment.Right,
        Text = "",
    }, row)

    local track = inst("Frame", {
        Size = UDim2.new(1, 0, 0, 6),
        Position = UDim2.fromOffset(0, 36),
        BackgroundColor3 = Theme.Surface,
        BorderSizePixel = 0,
    }, row)
    corner(track, 3)

    local fill = inst("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = Theme.Accent,
        BorderSizePixel = 0,
    }, track)
    corner(fill, 3)

    local knob = inst("Frame", {
        Size = UDim2.fromOffset(14, 14),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BorderSizePixel = 0,
    }, track)
    corner(knob, 7)

    local function render()
        local alpha = (state.Value - min) / math.max(max - min, 0.0001)
        fill.Size = UDim2.new(alpha, 0, 1, 0)
        knob.Position = UDim2.new(alpha, 0, 0.5, 0)
        local shown = math.floor(state.Value * 100 + 0.5) / 100
        valueLabel.Text = format and format(state.Value) or tostring(shown)
    end

    local function setValue(v, silent)
        v = math.clamp(v, min, max)
        state.Value = v
        render()
        if not silent and callback then
            task.spawn(callback, v)
        end
    end

    local dragging = false
    local function updateFromX(posX)
        local absX = track.AbsolutePosition.X
        local absW = track.AbsoluteSize.X
        if absW <= 0 then return end
        local rel = math.clamp((posX - absX) / absW, 0, 1)
        setValue(min + (max - min) * rel)
    end

    UserInputService.InputBegan:Connect(function(input, processed)
        if processed then return end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local abs = track.AbsolutePosition
        local size = track.AbsoluteSize
        local p = input.Position
        if p.X >= abs.X - 4 and p.X <= abs.X + size.X + 4
            and p.Y >= abs.Y - 10 and p.Y <= abs.Y + size.Y + 10 then
            dragging = true
            updateFromX(p.X)
        end
    end)

    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch) then
            updateFromX(input.Position.X)
        end
    end)

    render()

    function state:Set(v)
        setValue(v)
    end

    return state
end

function TabMethods:AddDropdown(label, options, default, callback)
    options = options or {}
    local state = { Value = default or options[1] }
    local row = self:Row(40)

    inst("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, -170, 1, 0),
        Font = Enum.Font.Gotham,
        TextSize = 14,
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = label,
    }, row)

    local btn = inst("TextButton", {
        Size = UDim2.fromOffset(164, 32),
        Position = UDim2.new(1, -164, 0.5, -16),
        BackgroundColor3 = Theme.Surface,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = Enum.Font.Gotham,
        TextSize = 13,
        TextColor3 = Theme.Text,
        Text = tostring(state.Value) .. "   ▾",
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)
    corner(btn, 6)
    stroke(btn)
    inst("UIPadding", { PaddingLeft = UDim.new(0, 10) }, btn)

    local list = nil

    local function closeList()
        if list then
            list:Destroy()
            list = nil
        end
    end

    local function openList()
        closeList()
        local h = #options * 30 + 8
        list = inst("Frame", {
            Size = UDim2.fromOffset(164, h),
            Position = UDim2.fromOffset(btn.AbsolutePosition.X, btn.AbsolutePosition.Y + 36),
            BackgroundColor3 = Theme.Surface,
            BorderSizePixel = 0,
            ZIndex = 60,
        }, self.Hub.ScreenGui)
        corner(list, 6)
        stroke(list)

        for i, opt in ipairs(options) do
            local item = inst("TextButton", {
                Size = UDim2.new(1, -8, 0, 28),
                Position = UDim2.fromOffset(4, 4 + (i - 1) * 30),
                BackgroundColor3 = Theme.Surface,
                BorderSizePixel = 0,
                AutoButtonColor = false,
                Font = Enum.Font.Gotham,
                TextSize = 13,
                TextColor3 = Theme.Text,
                Text = tostring(opt),
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 61,
            }, list)
            corner(item, 4)
            inst("UIPadding", { PaddingLeft = UDim.new(0, 8) }, item)

            item.MouseEnter:Connect(function()
                tween(item, 0.1, { BackgroundColor3 = Theme.SurfaceHover })
            end)
            item.MouseLeave:Connect(function()
                tween(item, 0.1, { BackgroundColor3 = Theme.Surface })
            end)
            item.MouseButton1Click:Connect(function()
                state.Value = opt
                btn.Text = tostring(opt) .. "   ▾"
                closeList()
                if callback then
                    task.spawn(callback, opt)
                end
            end)
        end
    end

    btn.MouseButton1Click:Connect(function()
        if list then
            closeList()
        else
            openList()
        end
    end)

    btn.MouseEnter:Connect(function()
        tween(btn, 0.1, { BackgroundColor3 = Theme.SurfaceHover })
    end)
    btn.MouseLeave:Connect(function()
        tween(btn, 0.1, { BackgroundColor3 = Theme.Surface })
    end)

    function state:Set(v)
        for _, opt in ipairs(options) do
            if opt == v then
                state.Value = v
                btn.Text = tostring(v) .. "   ▾"
                if callback then
                    task.spawn(callback, v)
                end
                return
            end
        end
    end

    return state
end

function TabMethods:AddButton(label, callback)
    local btn = inst("TextButton", {
        Size = UDim2.new(1, 0, 0, 38),
        BackgroundColor3 = Theme.Surface,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = Enum.Font.GothamBold,
        TextSize = 14,
        TextColor3 = Theme.Text,
        Text = label,
        LayoutOrder = self:NextOrder(),
    }, self.Container)
    corner(btn, 6)
    stroke(btn)

    btn.MouseEnter:Connect(function()
        tween(btn, 0.12, { BackgroundColor3 = Theme.Accent })
    end)
    btn.MouseLeave:Connect(function()
        tween(btn, 0.12, { BackgroundColor3 = Theme.Surface })
    end)
    btn.MouseButton1Click:Connect(function()
        if callback then
            task.spawn(callback)
        end
    end)
    return btn
end

function TabMethods:AddTextbox(label, placeholder, default, callback)
    local row = self:Row(40)

    inst("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, -170, 1, 0),
        Font = Enum.Font.Gotham,
        TextSize = 14,
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = label,
    }, row)

    local box = inst("TextBox", {
        Size = UDim2.fromOffset(164, 32),
        Position = UDim2.new(1, -164, 0.5, -16),
        BackgroundColor3 = Theme.Surface,
        BorderSizePixel = 0,
        Font = Enum.Font.Gotham,
        TextSize = 13,
        TextColor3 = Theme.Text,
        PlaceholderText = placeholder or "",
        PlaceholderColor3 = Theme.Sub,
        Text = default or "",
        TextXAlignment = Enum.TextXAlignment.Left,
        ClearTextOnFocus = false,
    }, row)
    corner(box, 6)
    stroke(box)
    inst("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, box)

    box.FocusLost:Connect(function(enterPressed)
        if callback then
            task.spawn(callback, box.Text)
        end
    end)
    return box
end

-- ───────────────────────────── hub ─────────────────────────────
local HubUI = {}
HubUI.__index = HubUI

function HubUI.new(opts)
    opts = opts or {}
    local self = setmetatable({}, HubUI)
    self.Tabs = {}
    self.TabIndex = 0

    local title = opts.Title or "Hub"

    self.ScreenGui = inst("ScreenGui", {
        Name = "HubUI_" .. title,
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, guiParent())

    local win = inst("Frame", {
        Name = "Window",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(640, 440),
        BackgroundColor3 = Theme.Background,
        BorderSizePixel = 0,
    }, self.ScreenGui)
    corner(win, 12)
    stroke(win)
    self.Window = win

    -- title bar
    local bar = inst("Frame", {
        Name = "TitleBar",
        Size = UDim2.new(1, 0, 0, 52),
        BackgroundColor3 = Theme.Sidebar,
        BorderSizePixel = 0,
    }, win)
    corner(bar, 12)
    local barFix = inst("Frame", {
        Size = UDim2.new(1, 0, 0, 14),
        Position = UDim2.new(0, 0, 1, -14),
        BackgroundColor3 = Theme.Sidebar,
        BorderSizePixel = 0,
    }, bar)

    inst("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(20, 10),
        Size = UDim2.new(1, -140, 0, 20),
        Font = Enum.Font.GothamBold,
        TextSize = 16,
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = title,
    }, bar)

    inst("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(20, 28),
        Size = UDim2.new(1, -140, 0, 16),
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextColor3 = Theme.Sub,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = opts.Subtitle or "HubUI",
    }, bar)

    -- window controls
    local close = inst("TextButton", {
        Size = UDim2.fromOffset(32, 32),
        Position = UDim2.new(1, -44, 0.5, -16),
        BackgroundColor3 = Theme.Surface,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = Enum.Font.GothamBold,
        TextSize = 14,
        TextColor3 = Theme.Text,
        Text = "✕",
    }, bar)
    corner(close, 8)
    close.MouseEnter:Connect(function() tween(close, 0.12, { BackgroundColor3 = Theme.Danger }) end)
    close.MouseLeave:Connect(function() tween(close, 0.12, { BackgroundColor3 = Theme.Surface }) end)
    close.MouseButton1Click:Connect(function()
        self.ScreenGui:Destroy()
    end)

    local minimize = inst("TextButton", {
        Size = UDim2.fromOffset(32, 32),
        Position = UDim2.new(1, -82, 0.5, -16),
        BackgroundColor3 = Theme.Surface,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = Enum.Font.GothamBold,
        TextSize = 14,
        TextColor3 = Theme.Text,
        Text = "—",
    }, bar)
    corner(minimize, 8)
    minimize.MouseEnter:Connect(function() tween(minimize, 0.12, { BackgroundColor3 = Theme.SurfaceHover }) end)
    minimize.MouseLeave:Connect(function() tween(minimize, 0.12, { BackgroundColor3 = Theme.Surface }) end)

    -- drag the window by its title bar
    do
        local dragging, startInput, startPos
        bar.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                startInput = input.Position
                startPos = win.Position
            end
        end)
        bar.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                dragging = false
            end
        end)
        bar.InputChanged:Connect(function(input)
            if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
                or input.UserInputType == Enum.UserInputType.Touch) then
                local delta = input.Position - startInput
                win.Position = UDim2.new(
                    startPos.X.Scale, startPos.X.Offset + delta.X,
                    startPos.Y.Scale, startPos.Y.Offset + delta.Y
                )
            end
        end)
    end

    -- sidebar
    local sidebar = inst("Frame", {
        Name = "Sidebar",
        Position = UDim2.fromOffset(0, 52),
        Size = UDim2.new(0, 152, 1, -52),
        BackgroundColor3 = Theme.Sidebar,
        BorderSizePixel = 0,
    }, win)
    corner(sidebar, 0)
    inst("Frame", {
        Size = UDim2.new(0, 1, 1, -24),
        Position = UDim2.new(0, 152, 0, 12),
        BackgroundColor3 = Theme.Stroke,
        BorderSizePixel = 0,
    }, win)

    local sidebarList = inst("ScrollingFrame", {
        Size = UDim2.new(1, -16, 1, -26),
        Position = UDim2.fromOffset(8, 14),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
    }, sidebar)
    inst("UIListLayout", {
        Padding = UDim.new(0, 6),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, sidebarList)

    -- content area
    local content = inst("Frame", {
        Name = "Content",
        Position = UDim2.fromOffset(153, 52),
        Size = UDim2.new(1, -153, 1, -52),
        BackgroundTransparency = 1,
    }, win)

    self.SidebarList = sidebarList
    self.ContentArea = content

    -- minimize behaviour
    self.Minimized = false
    minimize.MouseButton1Click:Connect(function()
        self.Minimized = not self.Minimized
        if self.Minimized then
            win.Size = UDim2.fromOffset(640, 52)
            sidebar.Visible = false
            content.Visible = false
            barFix.Visible = false
        else
            win.Size = UDim2.fromOffset(640, 440)
            sidebar.Visible = true
            content.Visible = true
            barFix.Visible = true
        end
    end)

    -- notification stack
    local holder = inst("Frame", {
        Name = "Notifications",
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -16, 0, 16),
        Size = UDim2.fromOffset(280, 0),
        BackgroundTransparency = 1,
        AutomaticSize = Enum.AutomaticSize.Y,
    }, self.ScreenGui)
    inst("UIListLayout", {
        Padding = UDim.new(0, 8),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, holder)
    self.NotifyHolder = holder
    self.NotifyCount = 0

    return self
end

function HubUI:AddTab(name)
    self.TabIndex = self.TabIndex + 1
    local index = self.TabIndex

    local tab = setmetatable({
        Hub = self,
        Name = name,
        _order = 0,
    }, TabMethods)

    -- sidebar button
    local btn = inst("TextButton", {
        Size = UDim2.new(1, 0, 0, 34),
        BackgroundColor3 = Theme.Sidebar,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = Theme.Sub,
        Text = name,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = index,
    }, self.SidebarList)
    corner(btn, 8)
    inst("UIPadding", { PaddingLeft = UDim.new(0, 12) }, btn)

    -- content page
    local page = inst("ScrollingFrame", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = Theme.Stroke,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        Visible = (index == 1),
    }, self.ContentArea)

    inst("UIListLayout", {
        Padding = UDim.new(0, 8),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, page)

    inst("UIPadding", {
        PaddingLeft = UDim.new(0, 14),
        PaddingRight = UDim.new(0, 14),
        PaddingTop = UDim.new(0, 14),
        PaddingBottom = UDim.new(0, 14),
    }, page)

    tab.Container = page

    function tab:Activate()
        for _, other in next, self.Hub.Tabs do
            other.Page.Visible = false
            other.Button.BackgroundColor3 = Theme.Sidebar
            other.Button.TextColor3 = Theme.Sub
        end
        page.Visible = true
        btn.BackgroundColor3 = Theme.SurfaceHover
        btn.TextColor3 = Theme.Text
    end

    tab.Page = page
    tab.Button = btn

    btn.MouseButton1Click:Connect(function()
        tab:Activate()
    end)

    if index == 1 then
        page.Visible = true
        btn.BackgroundColor3 = Theme.SurfaceHover
        btn.TextColor3 = Theme.Text
    end

    self.Tabs[#self.Tabs + 1] = tab
    return tab
end

function HubUI:Notify(title, message, duration)
    duration = duration or 3
    self.NotifyCount = self.NotifyCount + 1

    local toast = inst("Frame", {
        Size = UDim2.new(1, 0, 0, 58),
        BackgroundColor3 = Theme.Surface,
        BorderSizePixel = 0,
        LayoutOrder = self.NotifyCount,
    }, self.NotifyHolder)
    corner(toast, 8)
    stroke(toast)

    local accent = inst("Frame", {
        Size = UDim2.new(0, 4, 1, -16),
        Position = UDim2.fromOffset(0, 8),
        BackgroundColor3 = Theme.Accent,
        BorderSizePixel = 0,
    }, toast)
    corner(accent, 2)

    inst("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(14, 8),
        Size = UDim2.new(1, -24, 0, 18),
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = title,
    }, toast)

    inst("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(14, 26),
        Size = UDim2.new(1, -24, 0, 24),
        Font = Enum.Font.Gotham,
        TextSize = 12,
        TextColor3 = Theme.Sub,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped = true,
        Text = message or "",
    }, toast)

    toast.BackgroundTransparency = 1
    tween(toast, 0.2, { BackgroundTransparency = 0 })

    task.delay(duration, function()
        if not toast or not toast.Parent then return end
        tween(toast, 0.25, { BackgroundTransparency = 1 })
        task.wait(0.28)
        if toast and toast.Parent then
            toast:Destroy()
        end
    end)
end

-- ───────────────────────── built-in demo ─────────────────────────
-- Running this file draws the window below. The reusable library is
-- everything above; delete this block and `return HubUI` stays usable.
-- [[ DEMO START ]]
local function runDemo()
    local hub = HubUI.new({
        Title = "My Hub",
        Subtitle = "HubUI · v1.0",
    })

    local main = hub:AddTab("Main")
    main:AddSection("General")
    main:AddToggle("Enable feature", true, function(on)
        hub:Notify("Feature", on and "Enabled" or "Disabled", 2.5)
    end)
    main:AddToggle("Second toggle", false, function(on) end)
    main:AddSlider("Amount", 0, 100, 25, function(v) end)
    main:AddSlider("Speed", 1, 50, 16, function(v) end, function(v)
        return tostring(math.floor(v)) .. "x"
    end)

    local visuals = hub:AddTab("Visuals")
    visuals:AddSection("Look")
    visuals:AddDropdown("Theme", { "Dark", "Light", "Neon" }, "Dark", function(v)
        hub:Notify("Theme", "Selected: " .. tostring(v), 2.5)
    end)
    visuals:AddLabel("This is a reusable UI framework — it only draws the window. Wire your own logic into each callback.")

    local settings = hub:AddTab("Settings")
    settings:AddSection("Data")
    settings:AddTextbox("Nickname", "type here...", "", function(v)
        hub:Notify("Nickname", "Saved: " .. tostring(v), 2.5)
    end)
    settings:AddButton("Show notification", function()
        hub:Notify("Hello", "This is a toast notification!", 3)
    end)

    local about = hub:AddTab("About")
    about:AddSection("Info")
    about:AddLabel("HubUI is a game-agnostic window / tab / widget framework for Roblox.")

    hub:Notify("Loaded", "Welcome to My Hub!", 4)
end

pcall(runDemo)
-- [[ DEMO END ]]

return HubUI
