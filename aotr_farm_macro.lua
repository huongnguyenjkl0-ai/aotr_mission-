-- AOTR Farm (dùng macro đã ghi bằng Recorder)
-- Tạo mission: Topbar Gear_Up > PLAY > Missions > CREATE > MODIFIERS > (bật modifier) > BACK > START
-- Sau mỗi mission bấm "Tạo lại"; đủ 10 mission thì "Trở về menu" rồi tạo mission mới, lặp lại mãi.

-- Chờ game tải xong (auto execute / sau teleport script thường chạy quá sớm)
if not game:IsLoaded() then
    game.Loaded:Wait()
end

local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
-- Một số executor (vd Delta) chặn vài service -> không để cả script chết theo
local function service(name)
    local ok, s = pcall(game.GetService, game, name)
    return ok and s or nil
end
local VIM = service("VirtualInputManager")
local VirtualUser = service("VirtualUser")

-- Thông báo góc màn hình để biết script chạy tới đâu
local function notify(text)
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", { Title = "AOTR", Text = tostring(text), Duration = 8 })
    end)
end
notify("Đang tải script...")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
while not player do
    task.wait(0.1)
    player = Players.LocalPlayer
end
player:WaitForChild("PlayerGui")

-- Chạy lại script = thay bản cũ (không còn bị chặn im lặng)
local env = getgenv()
local SESSION = (env.AOTR_SESSION or 0) + 1
env.AOTR_SESSION = SESSION
if env.AOTR_CLEANUP then
    pcall(env.AOTR_CLEANUP)
end
local connections = {}
local menuGui
env.AOTR_CLEANUP = function()
    for _, c in ipairs(connections) do
        c:Disconnect()
    end
    if menuGui then
        menuGui:Destroy()
    end
end

-- ======================= CẤU HÌNH =======================
local CONFIG = {
    MissionsPerCycle = 10,

    -- (Tùy chọn) PlaceId của sảnh/menu. Để 0 thì chỉ dựa vào giao diện.
    -- Điền vào sẽ an toàn hơn: script chỉ tạo mission khi đang ở đúng PlaceId này.
    LobbyPlaceId = 0,

    -- Nút dùng để nhận biết đang ở menu chính (tab Gear_Up trên Topbar)
    LOBBY_MARK = { "Interface", "Topbar", "Main", "Categories", "Gear_Up", "Interact" },

    -- Màn hình kết thúc mission (tìm theo chữ, viết thường)
    EndKeywords = { "mission complete", "mission completed", "victory", "mission failed", "defeat" },
    -- Nút "Tạo lại"
    RetryTexts = { "tạo lại", "recreate", "re-create", "retry", "replay", "play again" },
    -- Đường dẫn nút LEAVE (lấy từ macro bạn ghi)
    LeavePath = { "Interface", "Rewards", "Main", "Info", "Main", "Buttons", "Leave_2" },
    -- Chữ dự phòng nếu không thấy theo đường dẫn
    LeaveTexts = { "trở về menu", "về menu", "return to menu", "return to lobby", "rời khỏi phòng", "rời khỏi", "leave room" },

    Tick = 0.5,

    -- Tốc độ (giây). Nếu bị sót nút / sót modifier thì tăng lên.
    StepDelay = 0.3,      -- chờ trước mỗi nút chính khi tạo mission
    CreateDelay = 1.0,    -- chờ trước nút CREATE (màn hình này tải lâu)
    ModifierDelay = 0.5,  -- chờ giữa các modifier (nhanh quá sẽ bị sót)
    LeaveDelay = 0.4,     -- chờ trước khi bấm LEAVE
    LobbyDelay = 2,       -- ở menu bao lâu thì bắt đầu tạo mission
}

-- Các bước tạo mission, lấy từ macro bạn ghi. d = chờ trước khi bấm, crit = bước bắt buộc (thiếu thì dừng)
local MOD_OPTIONS = { "Interface", "Missions", "Info", "Main", "Info", "Modifiers", "Options" }
local STEPS = {
    { path = { "Interface", "Topbar", "Main", "Categories", "Gear_Up", "Interact" }, label = "Gear_Up", d = CONFIG.StepDelay, crit = true },
    { path = { "Interface", "Gear_Up", "Mission", "Main", "Interact" }, label = "PLAY", text = "PLAY", d = CONFIG.StepDelay, crit = true },
    { path = { "Interface", "Missions", "Prompt", "Selection", "Missions", "Interact" }, label = "Missions", d = CONFIG.StepDelay, crit = true },
    { path = { "Interface", "Missions", "Missions", "Main", "Info", "Main", "Buttons", "Creation_Missions" }, label = "CREATE", text = "CREATE", d = CONFIG.CreateDelay, crit = true },
    { path = { "Interface", "Missions", "Info", "Main", "Info", "Main", "Info_Buttons", "Modify" }, label = "MODIFIERS", text = "MODIFIERS", d = CONFIG.StepDelay, crit = true },
}

-- Modifier sẽ bật (đúng như bạn đã bấm; không có Simple / Primitive / Boring)
local MODIFIERS = {
    "No Perks", "No Skills", "No Memories", "Nightmare", "Oddball", "Injury Prone",
    "Chronic Injuries", "Fog", "Glass Cannon", "Time Trial", "Fatigue", "Evolution",
}
for i, name in ipairs(MODIFIERS) do
    local path = {}
    for _, n in ipairs(MOD_OPTIONS) do
        table.insert(path, n)
    end
    table.insert(path, name)
    table.insert(path, "Interact")
    table.insert(STEPS, { path = path, label = name, d = (i == 1) and 0.8 or CONFIG.ModifierDelay, careful = true, crit = false, timeout = 4 })
end

table.insert(STEPS, {
    path = { "Interface", "Missions", "Info", "Main", "Info", "Modifiers", "Modifiers_Buttons", "Modifiers_Return" },
    label = "BACK", text = "BACK", d = CONFIG.StepDelay, crit = true,
})
table.insert(STEPS, {
    path = { "Interface", "Missions", "Info", "Main", "Info", "Main", "Info_Buttons", "Begin" },
    label = "START", text = "START", d = CONFIG.StepDelay, crit = true,
})

-- ======================= TIỆN ÍCH =======================
local statusLabel
local logLines = {}
local autoEnabled = true
local creating = false
local nextCreate = 0

local function log(...)
    local parts = {}
    for _, v in ipairs({ ... }) do
        table.insert(parts, tostring(v))
    end
    local msg = table.concat(parts, " ")
    print("[AOTR-Farm]", msg)
    table.insert(logLines, msg)
    while #logLines > 5 do
        table.remove(logLines, 1)
    end
    if statusLabel then
        statusLabel.Text = table.concat(logLines, "\n")
    end
end

local function trim(s)
    return (string.lower(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function containsAny(text, list)
    text = string.lower(text or "")
    for _, kw in ipairs(list) do
        if string.find(text, kw, 1, true) then
            return true
        end
    end
    return false
end

local function visible(o)
    local c = o
    while c and c ~= game do
        if c:IsA("GuiObject") and not c.Visible then
            return false
        end
        if c:IsA("ScreenGui") and not c.Enabled then
            return false
        end
        c = c.Parent
    end
    return true
end

local function textOf(o)
    if (o:IsA("TextButton") or o:IsA("TextLabel")) and o.Text ~= "" then
        return o.Text
    end
    for _, d in ipairs(o:GetDescendants()) do
        if d:IsA("TextLabel") and d.Text ~= "" then
            return d.Text
        end
    end
    return ""
end

local function playerGui()
    return player:FindFirstChild("PlayerGui")
end

local function isButton(o)
    return o ~= nil and (o:IsA("TextButton") or o:IsA("ImageButton"))
end

local function findByPath(path)
    local cur = playerGui()
    for _, n in ipairs(path) do
        if not cur then
            return nil
        end
        cur = cur:FindFirstChild(n)
    end
    return cur
end

-- Bỏ qua các nút thuộc menu của chính script
local function isOwn(o)
    return menuGui ~= nil and o:IsDescendantOf(menuGui)
end

local function findByExactText(text)
    if trim(text) == "" then
        return nil
    end
    local pg = playerGui()
    if not pg then
        return nil
    end
    for _, d in ipairs(pg:GetDescendants()) do
        if isButton(d) and not isOwn(d) and visible(d) and trim(textOf(d)) == trim(text) then
            return d
        end
    end
    return nil
end

local function findButtonByText(texts)
    local pg = playerGui()
    if not pg then
        return nil
    end
    for _, d in ipairs(pg:GetDescendants()) do
        if isButton(d) and not isOwn(d) and visible(d) then
            local t = textOf(d)
            if t ~= "" and containsAny(t, texts) then
                return d
            end
        end
    end
    return nil
end

local function findLeaveButton()
    local b = findByPath(CONFIG.LeavePath)
    if isButton(b) and visible(b) then
        return b
    end
    return findByExactText("LEAVE") or findButtonByText(CONFIG.LeaveTexts)
end

-- ======================= KIỂM TRA SHADOW BAN =======================
-- Chỉ ĐỌC dữ liệu game gửi về máy bạn. Không thấy cờ KHÔNG có nghĩa là acc an toàn.
local banStatus = "❔ chưa kiểm tra"
local BAN_KEYS = { "shadowban", "shadowed", "isbanned", "banned", "blacklist", "flagged", "exploiter", "cheater" }

local function isBanKey(name)
    local n = string.lower(tostring(name)):gsub("[^a-z]", "")
    return containsAny(n, BAN_KEYS)
end

local function checkBan()
    local report, flagged, clean, hints = {}, nil, nil, 0

    local function add(line)
        table.insert(report, line)
    end

    -- mine = dữ liệu thuộc về acc của bạn (mới được dùng để kết luận)
    local function look(where, key, value, mine)
        local line = where .. " | " .. tostring(key) .. " = " .. tostring(value)
        add(line)
        if isBanKey(key) then
            print("[AOTR-Check] Đáng chú ý:", line)
            local v = string.lower(tostring(value))
            if not mine then
                hints += 1
            elseif v == "false" or v == "0" or v == "" then
                clean = tostring(key)
            elseif v == "true" or tonumber(v) then
                flagged = tostring(key)
            else
                hints += 1
            end
        elseif type(value) == "string" and isBanKey(value) then
            hints += 1
            print("[AOTR-Check] Đáng chú ý:", line)
        end
    end

    local function scan(root, mine)
        local list = root:GetDescendants()
        table.insert(list, root)
        for _, o in ipairs(list) do
            pcall(function()
                local path = o:GetFullName()
                local own = mine or string.find(path, player.Name, 1, true) ~= nil
                    or string.find(path, tostring(player.UserId), 1, true) ~= nil
                for k, v in pairs(o:GetAttributes()) do
                    look(path, k, v, own)
                end
                if o:IsA("ValueBase") then
                    look(path, o.Name, o.Value, own)
                end
            end)
        end
    end

    -- 1. Dữ liệu trên Player  2. ReplicatedStorage  3. Nhân vật
    pcall(scan, player, true)
    pcall(scan, game:GetService("ReplicatedStorage"), false)
    if player.Character then
        pcall(scan, player.Character, true)
    end

    -- 4. Chữ thông báo trên giao diện game
    for _, o in ipairs(player.PlayerGui:GetDescendants()) do
        if (o:IsA("TextLabel") or o:IsA("TextButton")) and not isOwn(o) then
            local t = string.lower(o.Text)
            if string.find(t, "shadow ?ban") or string.find(t, "you are banned") or string.find(t, "flagged") then
                hints += 1
                print("[AOTR-Check] Chữ trên màn hình:", o:GetFullName(), o.Text)
            end
        end
    end

    if flagged then
        banStatus = "✅ bị (cờ " .. flagged .. ")"
    elseif clean then
        banStatus = "❌ không bị (cờ " .. clean .. " tắt)"
    elseif hints > 0 then
        banStatus = "❔ có mục đáng ngờ, xem F9"
    else
        banStatus = "❔ không tìm thấy cờ"
    end

    if typeof(writefile) == "function" then
        pcall(writefile, "aotr_check.txt", table.concat(report, "\n"))
    end
    log("Shadow ban:", banStatus)
end

-- ======================= MENU (tạo sớm nhất có thể) =======================
local createMission -- khai báo trước, định nghĩa ở dưới
local state = { count = 0, inMission = false, stopCreate = false }
local saveState

local function buildMenu()
    local gui = Instance.new("ScreenGui")
    gui.Name = "AOTR_Menu"
    gui.ResetOnSpawn = false
    gui.DisplayOrder = 999
    menuGui = gui

    -- Thử lần lượt: gethui -> CoreGui -> PlayerGui
    local parents = {
        function() return gethui() end,
        function() return game:GetService("CoreGui") end,
        function() return player:WaitForChild("PlayerGui") end,
    }
    for _, getParent in ipairs(parents) do
        pcall(function()
            gui.Parent = getParent()
        end)
        if gui.Parent then
            break
        end
    end

    local frame = Instance.new("Frame")
    frame.Size = UDim2.fromOffset(250, 326)
    frame.Position = UDim2.new(0, 15, 0, 60)
    frame.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
    frame.BorderSizePixel = 0
    frame.Active = true
    frame.Parent = gui
    Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)

    pcall(function()
        local h = workspace.CurrentCamera.ViewportSize.Y
        if h < 450 then
            Instance.new("UIScale", frame).Scale = math.clamp((h - 90) / 326, 0.6, 1)
        end
    end)

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -40, 0, 28)
    title.Position = UDim2.fromOffset(10, 0)
    title.BackgroundTransparency = 1
    title.Text = "AOTR"
    title.TextColor3 = Color3.fromRGB(80, 220, 120)
    title.Font = Enum.Font.GothamBold
    title.TextSize = 16
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Active = true
    title.Parent = frame

    local function mk(text, color, pos, size)
        local b = Instance.new("TextButton")
        b.Text, b.Size, b.Position, b.BackgroundColor3 = text, size, pos, color
        b.TextColor3 = Color3.new(1, 1, 1)
        b.Font = Enum.Font.GothamBold
        b.TextSize = 13
        b.Parent = frame
        Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
        return b
    end

    local createBtn = mk("Tạo mission", Color3.fromRGB(46, 120, 200), UDim2.fromOffset(10, 32), UDim2.new(0.55, -14, 0, 30))
    local autoBtn = mk("", Color3.fromRGB(46, 160, 90), UDim2.new(0.55, 4, 0, 32), UDim2.new(0.45, -14, 0, 30))

    local function refreshAuto()
        autoBtn.Text = autoEnabled and "Auto: BẬT" or "Auto: TẮT"
        autoBtn.BackgroundColor3 = autoEnabled and Color3.fromRGB(46, 160, 90) or Color3.fromRGB(170, 60, 60)
    end
    refreshAuto()

    local note = Instance.new("TextLabel")
    note.Size = UDim2.new(1, -20, 0, 98)
    note.Position = UDim2.fromOffset(10, 112)
    note.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
    note.Text = "Sẵn sàng"
    note.TextColor3 = Color3.fromRGB(200, 200, 205)
    note.Font = Enum.Font.Gotham
    note.TextSize = 12
    note.TextWrapped = true
    note.TextXAlignment = Enum.TextXAlignment.Left
    note.TextYAlignment = Enum.TextYAlignment.Top
    note.Parent = frame
    Instance.new("UICorner", note).CornerRadius = UDim.new(0, 6)
    local pad = Instance.new("UIPadding", note)
    pad.PaddingLeft = UDim.new(0, 6)
    pad.PaddingTop = UDim.new(0, 4)
    statusLabel = note

    -- Mục tài khoản
    local acc = Instance.new("TextLabel")
    acc.Size = UDim2.new(1, -20, 0, 66)
    acc.Position = UDim2.fromOffset(10, 216)
    acc.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
    acc.TextColor3 = Color3.fromRGB(200, 200, 205)
    acc.Font = Enum.Font.Gotham
    acc.TextSize = 12
    acc.TextWrapped = true
    acc.TextXAlignment = Enum.TextXAlignment.Left
    acc.Parent = frame
    Instance.new("UICorner", acc).CornerRadius = UDim.new(0, 6)
    Instance.new("UIPadding", acc).PaddingLeft = UDim.new(0, 6)

    local checkBtn = mk("Kiểm tra shadow ban", Color3.fromRGB(100, 80, 180), UDim2.fromOffset(10, 288), UDim2.new(1, -20, 0, 30))
    checkBtn.MouseButton1Click:Connect(function()
        banStatus = "⏳ đang kiểm tra..."
        task.spawn(function()
            local ok, err = pcall(checkBan)
            if not ok then
                banStatus = "❔ lỗi khi kiểm tra"
                warn("[AOTR-Check]", err)
            end
        end)
    end)

    task.spawn(function()
        while gui.Parent do
            acc.Text = ("Acc: %s\nMission: %d/%d  |  Tổng: %d\nShadow ban: %s")
                :format(player.Name, state.count, CONFIG.MissionsPerCycle, state.total or 0, banStatus)
            task.wait(1)
        end
    end)

    local stopBtn = mk("", Color3.fromRGB(170, 60, 60), UDim2.fromOffset(10, 70), UDim2.new(1, -20, 0, 34))
    local function refreshStop()
        stopBtn.Text = state.stopCreate and "Cho phép tạo mission lại" or "DỪNG tạo mission"
        stopBtn.BackgroundColor3 = state.stopCreate and Color3.fromRGB(190, 130, 40) or Color3.fromRGB(170, 60, 60)
    end
    refreshStop()
    env.AOTR_REFRESH_STOP = refreshStop

    stopBtn.MouseButton1Click:Connect(function()
        state.stopCreate = not state.stopCreate
        saveState()
        refreshStop()
        log(state.stopCreate and "Đã DỪNG tạo mission" or "Cho phép tạo mission")
    end)

    createBtn.MouseButton1Click:Connect(function()
        if creating then
            log("Đang tạo rồi, chờ chút...")
            return
        end
        task.spawn(function()
            state.count = 0
            state.stopCreate = false
            saveState()
            refreshStop()
            createMission()
        end)
    end)

    autoBtn.MouseButton1Click:Connect(function()
        autoEnabled = not autoEnabled
        refreshAuto()
        log(autoEnabled and "Đã bật tự động" or "Đã tắt tự động")
    end)

    -- Kéo thả bằng thanh tiêu đề
    local dragging, dragStart, startPos
    title.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging, dragStart, startPos = true, input.Position, frame.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)
    table.insert(connections, UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local d = input.Position - dragStart
            frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end))
end

local menuOk, menuErr = pcall(buildMenu)
if not menuOk then
    warn("[AOTR-Farm] Lỗi tạo menu:", menuErr)
    notify("Lỗi tạo menu: " .. tostring(menuErr))
end

-- ======================= BẤM NÚT (phím \ + Enter, giống macro) =======================
local function tap(key)
    return (pcall(function()
        VIM:SendKeyEvent(true, key, false, game)
        task.wait(0.03)
        VIM:SendKeyEvent(false, key, false, game)
    end))
end

local navOn = false
local function ensureNav()
    if navOn then
        return
    end
    if GuiService.SelectedObject == nil then
        tap(Enum.KeyCode.BackSlash)
        task.wait(0.3)
    end
    navOn = true
end

-- Cuộn danh sách để nút nằm giữa khung nhìn trước khi bấm
local function scrollTo(btn)
    local sf = btn:FindFirstAncestorWhichIsA("ScrollingFrame")
    if sf then
        local y = sf.CanvasPosition.Y + btn.AbsolutePosition.Y - sf.AbsolutePosition.Y
            - (sf.AbsoluteSize.Y - btn.AbsoluteSize.Y) / 2
        sf.CanvasPosition = Vector2.new(sf.CanvasPosition.X, math.max(0, y))
        task.wait(0.25)
    end
end

local function press(btn, careful)
    if careful then
        pcall(scrollTo, btn)
    end
    ensureNav()
    local ok = pcall(function()
        GuiService.SelectedObject = btn
    end)
    task.wait(careful and 0.15 or 0.05)
    if ok and GuiService.SelectedObject == btn then
        if tap(Enum.KeyCode.Return) then
            return
        end
    end
    if typeof(firesignal) == "function" then
        local fired = pcall(function()
            firesignal(btn.MouseButton1Click)
            firesignal(btn.Activated)
        end)
        if fired then
            return
        end
    end
    local p, s, i = btn.AbsolutePosition, btn.AbsoluteSize, GuiService:GetGuiInset()
    local x, y = p.X + s.X / 2, p.Y + s.Y / 2 + i.Y
    VIM:SendMouseButtonEvent(x, y, 0, true, game, 1)
    task.wait(0.03)
    VIM:SendMouseButtonEvent(x, y, 0, false, game, 1)
end

local function pressStep(step)
    local deadline = tick() + (step.timeout or 10)
    repeat
        if state.stopCreate or env.AOTR_SESSION ~= SESSION then
            return false
        end
        local b = findByPath(step.path)
        if not (isButton(b) and visible(b)) then
            b = step.text and findByExactText(step.text) or nil
        end
        if b and visible(b) then
            log("Bấm:", step.label)
            press(b, step.careful)
            return true
        end
        task.wait(0.1)
    until tick() > deadline
    return false
end

-- ======================= LƯU TRẠNG THÁI =======================
local STATE_FILE = "aotr_farm_state.json"

pcall(function()
    if typeof(isfile) == "function" and isfile(STATE_FILE) then
        local data = HttpService:JSONDecode(readfile(STATE_FILE))
        state.count = data.count or 0
        state.inMission = data.inMission or false
        state.stopCreate = data.stopCreate or false
        state.lobbyPlaceId = data.lobbyPlaceId
        state.total = data.total
    elseif env.AOTR_FARM_STATE then
        state.count = env.AOTR_FARM_STATE.count or 0
        state.inMission = env.AOTR_FARM_STATE.inMission or false
        state.stopCreate = env.AOTR_FARM_STATE.stopCreate or false
        state.lobbyPlaceId = env.AOTR_FARM_STATE.lobbyPlaceId
        state.total = env.AOTR_FARM_STATE.total
    end
end)

if env.AOTR_REFRESH_STOP then
    pcall(env.AOTR_REFRESH_STOP)
end

saveState = function()
    env.AOTR_FARM_STATE = state
    if typeof(writefile) == "function" then
        pcall(function()
            writefile(STATE_FILE, HttpService:JSONEncode(state))
        end)
    end
end

-- ======================= ANTI-IDLE + AUTO EXECUTE =======================
table.insert(connections, player.Idled:Connect(function()
    pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new())
    end)
end))

local SCRIPT_URL = "" -- link raw của script này (nếu có)
local SCRIPT_FILE = "aotr_farm_macro.lua" -- hoặc lưu file này vào thư mục workspace của executor
local queueFn = queue_on_teleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)

-- Chỉ xếp hàng 1 lần mỗi server để không chạy trùng sau teleport
local function queueSelf()
    if env.AOTR_QUEUED then
        return
    end
    if not queueFn then
        log("Executor không có queue_on_teleport, hãy bỏ script vào autoexec")
        return
    end
    if SCRIPT_URL ~= "" then
        queueFn(('loadstring(game:HttpGet("%s"))()'):format(SCRIPT_URL))
    elseif typeof(isfile) == "function" and isfile(SCRIPT_FILE) then
        queueFn(('loadstring(readfile("%s"))()'):format(SCRIPT_FILE))
    else
        log("Chưa có file", SCRIPT_FILE, "trong workspace -> teleport sẽ mất menu")
        return
    end
    env.AOTR_QUEUED = true
end

pcall(queueSelf)

-- ======================= TẠO MISSION =======================
local function lobbyVisible()
    -- Khác PlaceId của menu = đang trong mission -> tuyệt đối không tạo
    local lobbyId = CONFIG.LobbyPlaceId ~= 0 and CONFIG.LobbyPlaceId or state.lobbyPlaceId
    if lobbyId and game.PlaceId ~= lobbyId then
        return false
    end
    local b = findByPath(CONFIG.LOBBY_MARK)
    return isButton(b) and visible(b)
end

createMission = function()
    if creating then
        return false
    end
    creating = true
    log("Đang tạo mission mới...")
    local success = true
    for _, step in ipairs(STEPS) do
        task.wait(step.d or 0.5)
        if state.stopCreate or env.AOTR_SESSION ~= SESSION then
            success = false
            break
        end
        local ok, pressed = pcall(pressStep, step)
        if not (ok and pressed) then
            if not step.crit and not state.stopCreate then
                log("Sót modifier:", step.label)
            end
            if step.crit and not state.stopCreate then
                log("Dừng: không thấy nút", step.label)
                success = false
                break
            end
        end
    end
    if state.stopCreate then
        success = false
        log("Đã ngắt tạo mission")
    end
    -- Sau START chờ game chuyển cảnh; lỗi thì thử lại sớm
    nextCreate = tick() + (success and 20 or 5)
    if success then
        state.inMission = true
        state.lobbyPlaceId = game.PlaceId -- tự nhớ PlaceId của menu
        saveState()
        log("Đã bấm START, đang vào mission")
    end
    creating = false
    return success
end

-- ======================= KẾT THÚC MISSION =======================
local function endScreenVisible()
    local pg = playerGui()
    if not pg then
        return false
    end
    for _, d in ipairs(pg:GetDescendants()) do
        if d:IsA("TextLabel") and not isOwn(d) and d.Text ~= "" and containsAny(d.Text, CONFIG.EndKeywords) and visible(d) then
            return true
        end
    end
    -- Thấy nút LEAVE của bảng Rewards = mission đã xong
    local b = findByPath(CONFIG.LeavePath)
    if isButton(b) and visible(b) then
        return true
    end
    -- Dự phòng: thấy cả nút Tạo lại lẫn nút LEAVE
    return findButtonByText(CONFIG.RetryTexts) ~= nil and findLeaveButton() ~= nil
end

local wasEnd = false
local leaveTries = 0

local function handleEnd()
    if not wasEnd then
        wasEnd = true
        state.count += 1
        state.total = (state.total or 0) + 1
        saveState()
        log(("Xong mission %d/%d"):format(state.count, CONFIG.MissionsPerCycle))
    end
    local full = state.count >= CONFIG.MissionsPerCycle
    task.wait(full and CONFIG.LeaveDelay or 2)

    if full then
        local leave = findLeaveButton()
        if leave then
            log(("Đủ %d mission -> bấm LEAVE"):format(CONFIG.MissionsPerCycle))
            -- Lưu trước vì bấm xong có thể teleport ngay
            state.count = 0
            state.inMission = false
            saveState()
            press(leave)
            task.wait(3)
            if findLeaveButton() then
                -- Bấm chưa ăn: giữ mốc đủ 10 để vòng sau bấm lại (không bấm Tạo lại)
                state.count = CONFIG.MissionsPerCycle
                saveState()
                log("LEAVE chưa ăn, sẽ bấm lại")
            end
        else
            leaveTries += 1
            log("Không thấy nút LEAVE, thử lại...", leaveTries)
            if leaveTries >= 16 and CONFIG.LobbyPlaceId ~= 0 and game.PlaceId ~= CONFIG.LobbyPlaceId then
                log("Teleport thẳng về menu")
                state.count = 0
                state.inMission = false
                saveState()
                pcall(function()
                    TeleportService:Teleport(CONFIG.LobbyPlaceId, player)
                end)
                leaveTries = 0
            end
        end
    else
        local retry = findButtonByText(CONFIG.RetryTexts)
        if retry then
            log("Bấm Tạo lại")
            press(retry)
            task.wait(5)
        else
            log("Không thấy nút Tạo lại")
        end
    end
end

-- ======================= DEBUG =======================
-- Ở màn hình kết thúc mission gõ getgenv().AOTR_Dump() để in tên + đường dẫn các nút (gửi mình để chỉnh)
env.AOTR_Dump = function()
    print("PlaceId:", game.PlaceId)
    for _, o in ipairs(player.PlayerGui:GetDescendants()) do
        if (o:IsA("TextButton") or o:IsA("ImageButton") or o:IsA("TextLabel")) and visible(o) then
            local t = textOf(o)
            if t ~= "" or isButton(o) then
                print(o.ClassName, o:GetFullName(), "=>", t)
            end
        end
    end
end

-- ======================= VÒNG LẶP CHÍNH =======================
task.spawn(function()
    local lobbySince
    task.wait(2)
    while env.AOTR_SESSION == SESSION do
        local ok, err = pcall(function()
            if not autoEnabled or creating then
                return
            end

            local leaveBtn = findByPath(CONFIG.LeavePath)
            local rewards = isButton(leaveBtn) and visible(leaveBtn)
            if rewards or (not lobbyVisible() and endScreenVisible()) then
                lobbySince = nil
                handleEnd()
                return
            end

            wasEnd = false
            leaveTries = 0

            if lobbyVisible() then
                lobbySince = lobbySince or tick()
                if not state.stopCreate and tick() - lobbySince >= CONFIG.LobbyDelay and tick() >= nextCreate then
                    -- Đang ở menu: đếm bao nhiêu/10 cũng tạo phòng mới và đếm lại từ 0
                    lobbySince = nil
                    state.count = 0
                    state.inMission = false
                    saveState()
                    createMission()
                end
            else
                lobbySince = nil
            end
        end)
        if not ok then
            warn("[AOTR-Farm] Lỗi:", err)
        end
        task.wait(CONFIG.Tick)
    end
end)

-- Tự kiểm tra shadow ban mỗi lần bật script (chờ 5 giây cho game gửi dữ liệu)
task.spawn(function()
    banStatus = "⏳ đang kiểm tra..."
    task.wait(5)
    if env.AOTR_SESSION ~= SESSION then
        return
    end
    local ok, err = pcall(checkBan)
    if not ok then
        banStatus = "❔ lỗi khi kiểm tra"
        warn("[AOTR-Check]", err)
    end
end)

log("Đã bật. Mission đã đếm:", state.count)
notify("Đã bật xong")
