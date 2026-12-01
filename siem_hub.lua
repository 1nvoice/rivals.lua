--!strict
-- RIVALS - Mira assistida + visualizacao da posicao dos outros jogadores + menu remodelada (Luau)
-- loadstring(game:HttpGet("https://raw.githubusercontent.com/1nvoice/rivals.lua/main/siem_hub.lua"))()
-- Menu abre no load. RightShift abre/fecha. Mira bindada em E. Binds remapeaveis no tab Binds.

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace        = game:GetService("Workspace")
local HttpService      = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do task.wait(0.1); LocalPlayer = Players.LocalPlayer end

-- ================= key gate =================
-- Ative depois de subir o keygen e gerar sua key.
local KEY_GATE = {
    enabled = false,                      -- mude pra true quando o backend estiver no ar
    api     = "http://127.0.0.1:3000",     -- endereco do keygen/server.ps1
    key     = "",                         -- cole aqui a key gerada
}

if KEY_GATE.enabled then
    local function clientHwid()
        local ok, id = pcall(function()
            if get_hwid then return get_hwid() end
            if gethwid then return gethwid() end
            return game:GetService("RbxAnalyticsService"):GetClientId()
        end)
        return ok and tostring(id) or "nodev"
    end

    local function validateKey()
        if KEY_GATE.key == "" then return false, "key vazia" end
        local ok, res = pcall(function()
            return game:HttpGet(KEY_GATE.api .. "/api/validate?key=" .. KEY_GATE.key .. "&hwid=" .. clientHwid())
        end)
        if not ok then return false, "backend offline" end
        local dok, data = pcall(function() return HttpService:JSONDecode(res) end)
        if not dok or type(data) ~= "table" then return false, "resposta invalida" end
        return data.valid == true, data.reason
    end

    local valid, reason = validateKey()
    if not valid then
        error("[siem_hub] acesso negado: " .. tostring(reason))
    end
end

local CONFIG_PATH = "rivals_menu.json"
local CONFIG_VERSION = 3

-- ================= defaults =================
local function deepClone(t)
    local c = {}
    for k, v in pairs(t) do
        if type(v) == "table" then c[k] = deepClone(v) else c[k] = v end
    end
    return c
end

local Defaults = {
    Version = CONFIG_VERSION,
    Aim = {
        Enabled     = true,
        Mode        = "Hold",          -- "Hold" | "Toggle"
        TargetPart  = "Head",          -- "Head" | "HumanoidRootPart" | "Torso"
        Priority    = "Crosshair",     -- "Crosshair" | "Distance"
        FOV         = 120.0,
        Smoothing   = 0.35,            -- 0.01..1
        Prediction  = 0.12,            -- segundos de antecipacao (lead de alvo em movimento)
        MaxDistance = 1000.0,
        TeamCheck   = true,
        WallCheck   = true,
        ShowFOV     = true,
    },
    ESP = {
        Enabled        = true,
        BoxStyle       = "Corner",     -- "Full" | "Corner"
        Names          = true,
        Distance       = true,
        Health         = true,
        HealthBar      = true,
        Tracers        = false,
        Offscreen      = true,
        TeamColor      = true,
        TeamCheck      = false,
        MaxDistance    = 2000.0,
    },
    Binds = {
        Menu             = "RightShift",
        Aim              = "E",              -- tecla do aimlock (Hold)
        ToggleAim        = "P",              -- ligar/desligar (modo Toggle)
        ToggleAimAssist  = "F1",
        ToggleESP        = "F2",
        Save             = "F3",
    },
}

local DefaultsCopy = deepClone(Defaults)
local Settings     = deepClone(Defaults)

local TARGET_PARTS = { "Head", "HumanoidRootPart", "Torso" }
local MODES        = { "Hold", "Toggle" }
local PRIORITIES   = { "Crosshair", "Distance" }
local BOXSTYLES    = { "Full", "Corner" }
local TABS         = { "Mira", "ESP", "Binds", "Config" }
local BIND_NAMES   = { "Menu", "Aim", "ToggleAim", "ToggleAimAssist", "ToggleESP", "Save" }
local BIND_LABELS  = {
    Menu            = "Abrir/fechar menu",
    Aim             = "Mira (segurar)",
    ToggleAim       = "Ligar/desligar mira",
    ToggleAimAssist = "Ligar/desligar mira assistida",
    ToggleESP       = "Ligar/desligar ESP",
    Save            = "Salvar config",
}

-- ================= config =================
local function mergeInto(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" and type(dst[k]) == "table" then mergeInto(dst[k], v) else dst[k] = v end
    end
end

local function loadConfig()
    local ok, data = pcall(function()
        if isfile and readfile and isfile(CONFIG_PATH) then
            return HttpService:JSONDecode(readfile(CONFIG_PATH))
        end
    end)
    if ok and type(data) == "table" and data.Version == CONFIG_VERSION then
        mergeInto(Settings, data)
    else
        pcall(function()
            if isfile and delfile and isfile(CONFIG_PATH) then delfile(CONFIG_PATH) end
        end)
    end
end

local function saveConfig()
    pcall(function()
        if writefile then writefile(CONFIG_PATH, HttpService:JSONEncode(Settings)) end
    end)
end

loadConfig()

-- ================= input =================
local function keyName(input)
    if input.UserInputType == Enum.UserInputType.Keyboard then return input.KeyCode.Name end
    if input.UserInputType == Enum.UserInputType.MouseButton1 then return "MouseButton1" end
    if input.UserInputType == Enum.UserInputType.MouseButton2 then return "MouseButton2" end
    if input.UserInputType == Enum.UserInputType.MouseButton3 then return "MouseButton3" end
    return input.UserInputType.Name
end

local function keyDown(name)
    if name == nil or name == "" then return false end
    if name == "MouseButton1" then return UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) end
    if name == "MouseButton2" then return UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) end
    if name == "MouseButton3" then return UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton3) end
    local ok, key = pcall(function() return Enum.KeyCode[name] end)
    if not ok or key == nil then return false end
    return UserInputService:IsKeyDown(key)
end

local function isBound(input, bindName)
    local name = Settings.Binds[bindName]
    if name == nil then return false end
    return keyName(input) == name
end

-- ================= targeting =================
local function getRoot(character)
    return character:FindFirstChild("HumanoidRootPart")
        or character:FindFirstChild("UpperTorso")
        or character:FindFirstChild("Torso")
        or character.PrimaryPart
end

local function isAlive(character)
    if not character or not character.Parent then return false end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if humanoid and humanoid.Health <= 0 then return false end
    local hp = character:GetAttribute("Health")
    if type(hp) == "number" and hp <= 0 then return false end
    if character:GetAttribute("Dead") == true then return false end
    return true
end

local function healthFrac(character)
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if humanoid and humanoid.MaxHealth > 0 then
        return math.clamp(humanoid.Health / humanoid.MaxHealth, 0, 1)
    end
    local hp = character:GetAttribute("Health")
    local maxhp = character:GetAttribute("MaxHealth")
    if type(hp) == "number" and type(maxhp) == "number" and maxhp > 0 then
        return math.clamp(hp / maxhp, 0, 1)
    end
    return 1
end

local function teamOf(player) return player.Team end

local function isTeammate(player, teamCheck)
    if not teamCheck then return false end
    local myTeam = teamOf(LocalPlayer)
    local pTeam  = teamOf(player)
    if myTeam == nil or pTeam == nil then return false end
    return myTeam == pTeam
end

local function teamColor(player, fallback)
    local team = teamOf(player)
    if team and team.TeamColor then return team.TeamColor.Color end
    return fallback
end

local function getTargetPart(character)
    local pref = Settings.Aim.TargetPart
    if pref == "Head" then
        local head = character:FindFirstChild("Head")
        if head and head:IsA("BasePart") then return head end
    elseif pref == "Torso" then
        local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
        if torso and torso:IsA("BasePart") then return torso end
    end
    local root = getRoot(character)
    if root then return root end
    local head = character:FindFirstChild("Head")
    if head and head:IsA("BasePart") then return head end
    return nil
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

local function isVisible(origin, part, character)
    local ignore = {}
    local mine = LocalPlayer.Character
    if mine then ignore[#ignore + 1] = mine end
    rayParams.FilterDescendantsInstances = ignore
    local delta = part.Position - origin
    if delta.Magnitude < 0.1 then return true end
    local result = Workspace:Raycast(origin, delta, rayParams)
    if result == nil then return true end
    local hit = result.Instance
    if hit == part then return true end
    if hit:IsDescendantOf(character) then return true end
    return false
end

-- ================= aim =================
local aimToggled = false
local currentTarget: BasePart? = nil
local lastAimClock = os.clock()

local function findAimTarget(camera)
    local camPos  = camera.CFrame.Position
    local center  = camera.ViewportSize / 2
    local bestPart: BasePart? = nil
    local bestScore = math.huge
    local bestDist = math.huge
    local byDistance = Settings.Aim.Priority == "Distance"

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer and not isTeammate(player, Settings.Aim.TeamCheck) then
            local character = player.Character
            if character and isAlive(character) then
                local part = getTargetPart(character)
                if part then
                    local predicted = part.Position + (part.AssemblyLinearVelocity or Vector3.zero) * Settings.Aim.Prediction
                    local worldDist = (predicted - camPos).Magnitude
                    if worldDist <= Settings.Aim.MaxDistance then
                        local screen, onScreen = camera:WorldToViewportPoint(predicted)
                        if onScreen and screen.Z > 0 then
                            local px = (Vector2.new(screen.X, screen.Y) - center).Magnitude
                            if px <= Settings.Aim.FOV then
                                if not Settings.Aim.WallCheck or isVisible(camPos, part, character) then
                                    local score = byDistance and worldDist or px
                                    if score < bestScore then
                                        bestPart = part
                                        bestScore = score
                                        bestDist = worldDist
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return bestPart, bestScore, bestDist
end

local function isAiming()
    if not Settings.Aim.Enabled then return false end
    if Settings.Aim.Mode == "Toggle" then return aimToggled end
    return keyDown(Settings.Binds.Aim)
end

local function aimStep()
    local camera = Workspace.CurrentCamera
    if not camera then return end

    local now = os.clock()
    local dt = now - lastAimClock
    lastAimClock = now
    if dt <= 0 then dt = 1 / 60 end

    if not isAiming() then
        currentTarget = nil
        return
    end

    local target = findAimTarget(camera)
    currentTarget = target
    if not target then return end

    local predicted = target.Position + (target.AssemblyLinearVelocity or Vector3.zero) * Settings.Aim.Prediction
    local goal = CFrame.new(camera.CFrame.Position, predicted)

    -- suavizacao independente de framerate: converte o fator por-frame em fator por-dt
    local s = math.clamp(Settings.Aim.Smoothing, 0.01, 1.0)
    local alpha = math.clamp(1 - (1 - s) ^ (dt * 60), 0, 1)
    camera.CFrame = camera.CFrame:Lerp(goal, alpha)
end

RunService:BindToRenderStep("RivalsAim", Enum.RenderPriority.Camera.Value + 1, aimStep)

-- ================= drawing infra =================
local HAS_DRAWING = false
pcall(function() if Drawing and Drawing.new then HAS_DRAWING = true end end)

local HAS_TRIANGLE = false
pcall(function() if HAS_DRAWING then local t = Drawing.new("Triangle"); t:Remove(); HAS_TRIANGLE = true end end)

local ColBg     = Color3.fromRGB(16, 16, 20)
local ColPanel  = Color3.fromRGB(26, 26, 32)
local ColHeader = Color3.fromRGB(38, 38, 48)
local ColAccent = Color3.fromRGB(120, 170, 255)
local ColBtn    = Color3.fromRGB(44, 44, 54)
local ColBtnHi  = Color3.fromRGB(58, 58, 72)
local ColText   = Color3.fromRGB(215, 215, 222)
local ColDim    = Color3.fromRGB(150, 150, 160)
local ColVal    = Color3.fromRGB(150, 255, 175)
local ColWhite  = Color3.fromRGB(255, 255, 255)
local ColOn     = Color3.fromRGB(120, 255, 140)
local ColOff    = Color3.fromRGB(255, 110, 110)
local ColSave   = Color3.fromRGB(35, 58, 45)
local ColShadow = Color3.fromRGB(0, 0, 0)

local function lerpColor(a: Color3, b: Color3, t: number): Color3
    return Color3.new(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t, a.B + (b.B - a.B) * t)
end

local function healthColor(frac: number): Color3
    local low = Color3.fromRGB(255, 70, 70)
    local mid = Color3.fromRGB(255, 210, 70)
    local high = Color3.fromRGB(120, 255, 140)
    if frac >= 0.5 then return lerpColor(mid, high, (frac - 0.5) * 2) end
    return lerpColor(low, mid, frac * 2)
end

local sqPool, sqN = {}, 0
local lnPool, lnN = {}, 0
local txPool, txN = {}, 0
local triPool, triN = {}, 0

local function square(x, y, w, h, color, filled, thickness)
    if not HAS_DRAWING then return end
    sqN += 1
    local d = sqPool[sqN]
    if not d then d = Drawing.new("Square"); sqPool[sqN] = d end
    d.Position = Vector2.new(x, y); d.Size = Vector2.new(math.max(0, w), math.max(0, h))
    d.Color = color; d.Filled = filled ~= false; d.Thickness = thickness or 1; d.ZIndex = 0; d.Visible = true
end

local function line(ax, ay, bx, by, color, thickness)
    if not HAS_DRAWING then return end
    lnN += 1
    local d = lnPool[lnN]
    if not d then d = Drawing.new("Line"); lnPool[lnN] = d end
    d.From = Vector2.new(ax, ay); d.To = Vector2.new(bx, by)
    d.Color = color; d.Thickness = thickness or 1; d.ZIndex = 1; d.Visible = true
end

local function label(x, y, s, color, size, center)
    if not HAS_DRAWING then return end
    txN += 1
    local d = txPool[txN]
    if not d then d = Drawing.new("Text"); txPool[txN] = d end
    d.Position = Vector2.new(x, y); d.Text = s; d.Color = color; d.Size = size or 13
    d.Center = center or false; d.Outline = true; d.ZIndex = 2; d.Visible = true
end

local function triangle(a: Vector2, b: Vector2, c: Vector2, color: Color3)
    if not HAS_TRIANGLE then return end
    triN += 1
    local d = triPool[triN]
    if not d then d = Drawing.new("Triangle"); triPool[triN] = d end
    d.PointA = a; d.PointB = b; d.PointC = c
    d.Color = color; d.Filled = true; d.Thickness = 1; d.ZIndex = 1; d.Visible = true
end

local function flushPool(pool, n)
    for i = n + 1, #pool do pool[i].Visible = false end
end

-- ================= ESP =================
local function worldBounds(character)
    local wMinX, wMinY, wMinZ = math.huge, math.huge, math.huge
    local wMaxX, wMaxY, wMaxZ = -math.huge, -math.huge, -math.huge
    local found = false
    for _, obj in ipairs(character:GetDescendants()) do
        if obj:IsA("BasePart") then
            local hx, hy, hz = obj.Size.X / 2, obj.Size.Y / 2, obj.Size.Z / 2
            for cx = -1, 1, 2 do
                for cy = -1, 1, 2 do
                    for cz = -1, 1, 2 do
                        local p = obj.CFrame:PointToWorldSpace(Vector3.new(cx * hx, cy * hy, cz * hz))
                        if p.X < wMinX then wMinX = p.X end; if p.X > wMaxX then wMaxX = p.X end
                        if p.Y < wMinY then wMinY = p.Y end; if p.Y > wMaxY then wMaxY = p.Y end
                        if p.Z < wMinZ then wMinZ = p.Z end; if p.Z > wMaxZ then wMaxZ = p.Z end
                        found = true
                    end
                end
            end
        end
    end
    if not found then return nil end
    return Vector3.new(wMinX, wMinY, wMinZ), Vector3.new(wMaxX, wMaxY, wMaxZ)
end

local function screenBounds(camera, wMin, wMax)
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    local anyOn = false
    for cx = 1, 2 do for cy = 1, 2 do for cz = 1, 2 do
        local v = Vector3.new(
            cx == 1 and wMin.X or wMax.X,
            cy == 1 and wMin.Y or wMax.Y,
            cz == 1 and wMin.Z or wMax.Z)
        local s, on = camera:WorldToViewportPoint(v)
        if s.X < minX then minX = s.X end; if s.X > maxX then maxX = s.X end
        if s.Y < minY then minY = s.Y end; if s.Y > maxY then maxY = s.Y end
        if on and s.Z > 0 then anyOn = true end
    end end end
    return minX, minY, maxX, maxY, anyOn
end

local function drawCornerBox(minX, minY, maxX, maxY, color)
    local bw, bh = maxX - minX, maxY - minY
    local len = math.clamp(math.min(bw, bh) * 0.28, 4, 16)
    -- sombra
    square(minX + 1, minY + 1, bw - 2, bh - 2, ColShadow, false, 1)
    -- 4 cantos, 2 segmentos cada
    line(minX, minY, minX + len, minY, color, 1)
    line(minX, minY, minX, minY + len, color, 1)
    line(maxX, minY, maxX - len, minY, color, 1)
    line(maxX, minY, maxX, minY + len, color, 1)
    line(minX, maxY, minX + len, maxY, color, 1)
    line(minX, maxY, minX, maxY - len, color, 1)
    line(maxX, maxY, maxX - len, maxY, color, 1)
    line(maxX, maxY, maxX, maxY - len, color, 1)
end

local function drawOffscreenArrow(camera, worldPos, color)
    local vp = camera.ViewportSize
    local center = vp / 2
    local s = camera:WorldToViewportPoint(worldPos)
    local dir = Vector2.new(s.X, s.Y) - center
    if s.Z <= 0 then dir = -dir end
    if dir.Magnitude < 0.001 then return end
    dir = dir.Unit

    local margin = 40
    local edgeX = center.X - margin
    local edgeY = center.Y - margin
    local scale = math.min(edgeX / math.max(math.abs(dir.X), 1e-4), edgeY / math.max(math.abs(dir.Y), 1e-4))
    local tip = center + dir * scale
    local back = tip - dir * 16
    local perp = Vector2.new(-dir.Y, dir.X) * 9

    triangle(tip, back + perp, back - perp, color)
end

local function espStep()
    if not HAS_DRAWING then return end
    sqN = 0; lnN = 0; txN = 0; triN = 0
    local camera = Workspace.CurrentCamera
    local cfg = Settings.ESP
    if cfg.Enabled and camera then
        local vp = camera.ViewportSize
        local camPos = camera.CFrame.Position
        for _, player in ipairs(Players:GetPlayers()) do
            if player ~= LocalPlayer and not isTeammate(player, cfg.TeamCheck) then
                local character = player.Character
                if character and isAlive(character) then
                    local wMin, wMax = worldBounds(character)
                    if wMin and wMax then
                        local centerWorld = (wMin + wMax) * 0.5
                        local dist = (centerWorld - camPos).Magnitude
                        if dist <= cfg.MaxDistance then
                            local col = cfg.TeamColor and teamColor(player, ColWhite) or ColWhite
                            local minX, minY, maxX, maxY, anyOn = screenBounds(camera, wMin, wMax)
                            local bw = maxX - minX
                            local bh = maxY - minY
                            local onScreen = anyOn and bw > 0 and bh > 0
                                and maxX > 0 and minX < vp.X and maxY > 0 and minY < vp.Y

                            if onScreen then
                                if cfg.BoxStyle == "Corner" then
                                    drawCornerBox(minX, minY, maxX, maxY, col)
                                else
                                    square(minX, minY, bw, bh, col, false, 1)
                                    square(minX + 1, minY + 1, bw - 2, bh - 2, ColShadow, false, 1)
                                end

                                if cfg.HealthBar then
                                    local frac = healthFrac(character)
                                    local barW = 3
                                    local bx = minX - barW - 3
                                    square(bx, minY, barW, bh, ColShadow, true, 1)
                                    local hf = bh * frac
                                    square(bx, minY + (bh - hf), barW, hf, healthColor(frac), true, 1)
                                end

                                local textY = minY - 14
                                if cfg.Names then
                                    label(minX + bw / 2, textY, player.Name, col, 13, true)
                                    textY += 13
                                end
                                if cfg.Distance then
                                    label(minX + bw / 2, textY, string.format("%dm", math.floor(dist + 0.5)), ColDim, 12, true)
                                end
                                if cfg.Health then
                                    local frac = healthFrac(character)
                                    label(minX + bw / 2, maxY + 2, string.format("%d%%", math.floor(frac * 100 + 0.5)), healthColor(frac), 12, true)
                                end
                                if cfg.Tracers then
                                    line(vp.X / 2, vp.Y, (minX + maxX) / 2, maxY, col, 1)
                                end
                            elseif cfg.Offscreen then
                                drawOffscreenArrow(camera, centerWorld, col)
                            end
                        end
                    end
                end
            end
        end
    end
    flushPool(sqPool, sqN); flushPool(lnPool, lnN); flushPool(txPool, txN); flushPool(triPool, triN)
end

RunService:BindToRenderStep("RivalsESP", Enum.RenderPriority.Camera.Value + 2, espStep)

-- ================= FOV circle =================
local fovCircle
pcall(function()
    if HAS_DRAWING then
        fovCircle = Drawing.new("Circle")
        fovCircle.Thickness = 1; fovCircle.NumSides = 64; fovCircle.Filled = false
        fovCircle.Visible = false; fovCircle.Color = ColWhite; fovCircle.ZIndex = 1
    end
end)

local function renderFOV()
    if not fovCircle then return end
    local camera = Workspace.CurrentCamera
    if not camera then return end
    fovCircle.Visible = Settings.Aim.Enabled and Settings.Aim.ShowFOV
    fovCircle.Radius = Settings.Aim.FOV
    fovCircle.Position = camera.ViewportSize / 2
    if currentTarget then
        fovCircle.Color = ColOn
    elseif isAiming() then
        fovCircle.Color = ColAccent
    else
        fovCircle.Color = ColWhite
    end
end

RunService:BindToRenderStep("RivalsFOV", Enum.RenderPriority.Camera.Value + 3, renderFOV)

-- ================= menu =================
local Menu = { open = true, x = 60, y = 60, w = 300, rowH = 24, drag = false, dragX = 0, dragY = 0, tab = "Mira", }
local captureBind = nil

local mSq, mSqN = {}, 0
local mTx, mTxN = {}, 0
local hitboxes = {}

local function mSquare(x, y, w, h, color, filled)
    if not HAS_DRAWING then return end
    mSqN += 1
    local d = mSq[mSqN]
    if not d then d = Drawing.new("Square"); mSq[mSqN] = d end
    d.Position = Vector2.new(x, y); d.Size = Vector2.new(math.max(0, w), math.max(0, h))
    d.Color = color; d.Filled = filled ~= false; d.ZIndex = 10; d.Visible = true
end

local function mText(x, y, s, color, size, center)
    if not HAS_DRAWING then return end
    mTxN += 1
    local d = mTx[mTxN]
    if not d then d = Drawing.new("Text"); mTx[mTxN] = d end
    d.Position = Vector2.new(x, y); d.Text = s; d.Color = color; d.Size = size or 13
    d.Center = center or false; d.Outline = true; d.ZIndex = 11; d.Visible = true
end

local function mousePos() return UserInputService:GetMouseLocation() end
local function inside(mx, my, r) return mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h end

local function registerHit(x, y, w, h, action)
    hitboxes[#hitboxes + 1] = { x = x, y = y, w = w, h = h, action = action }
end

local function hovered(x, y, w, h)
    local m = mousePos(); return inside(m.X, m.Y, { x = x, y = y, w = w, h = h })
end

local function applyCycle(current, values, dir)
    local idx = 1
    for i, v in ipairs(values) do if v == current then idx = i break end end
    idx = ((idx - 1 + dir) % #values) + 1
    return values[idx]
end

local rowH = 24

local function rowBase(y, w, label)
    mSquare(Menu.x + 8, y, w - 16, rowH - 4, hovered(Menu.x + 8, y, w - 16, rowH - 4) and ColBtnHi or ColPanel, true)
    mText(Menu.x + 14, y + 5, label, ColText, 13)
end

local function rowToggle(y, w, label, get, set)
    rowBase(y, w, label)
    local val = get()
    local bx = Menu.x + w - 70
    mSquare(bx, y + 2, 56, rowH - 8, val and ColSave or ColBtn, true)
    mText(bx + 28, y + 5, val and "ON" or "OFF", val and ColOn or ColOff, 12, true)
    registerHit(Menu.x + 8, y, w - 16, rowH - 4, function() set(not get()) end)
end

local function rowCycle(y, w, label, get, set, values)
    rowBase(y, w, label)
    local cur = tostring(get())
    local bw = 120
    local bx = Menu.x + w - bw - 8
    mSquare(bx, y + 2, bw, rowH - 8, ColBtn, true)
    mText(bx + bw / 2, y + 5, cur, ColVal, 12, true)
    registerHit(Menu.x + 8, y, w - 16, rowH - 4, function() set(applyCycle(get(), values, 1)) end)
end

local function rowNumber(y, w, label, get, set, small, big, minV, maxV, fmt)
    rowBase(y, w, label)
    local val = get()
    local rw = 22
    local plusX  = Menu.x + w - rw - 8
    local minusX = plusX - rw - 4
    local valX   = minusX - 56
    mText(valX + 26, y + 5, string.format(fmt or "%.2f", val), ColVal, 12, true)
    mSquare(minusX, y + 2, rw, rowH - 8, ColBtn, true); mText(minusX + rw / 2, y + 4, "-", ColWhite, 14, true)
    mSquare(plusX,  y + 2, rw, rowH - 8, ColBtn, true); mText(plusX + rw / 2,  y + 4, "+", ColWhite, 14, true)
    registerHit(minusX, y + 2, rw, rowH - 8, function()
        local s = (UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) and big or small) or 1
        set(math.clamp(get() - s, minV, maxV))
    end)
    registerHit(plusX, y + 2, rw, rowH - 8, function()
        local s = (UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) and big or small) or 1
        set(math.clamp(get() + s, minV, maxV))
    end)
end

local function rowBind(y, w, bindName)
    local label = BIND_LABELS[bindName] or bindName
    rowBase(y, w, label)
    local cur = captureBind == bindName and "..." or tostring(Settings.Binds[bindName])
    local bw = 140
    local bx = Menu.x + w - bw - 8
    local active = captureBind == bindName
    mSquare(bx, y + 2, bw, rowH - 8, active and ColAccent or ColBtn, true)
    mText(bx + bw / 2, y + 5, cur, active and ColBg or ColVal, 12, true)
    registerHit(bx, y + 2, bw, rowH - 8, function() captureBind = bindName end)
end

local function renderTab(y, w)
    if Menu.tab == "Mira" then
        local A = Settings.Aim
        rowToggle(y, w, "Mira assistida", function() return A.Enabled end, function(v) A.Enabled = v end); y += rowH
        rowCycle (y, w, "Modo", function() return A.Mode end, function(v) A.Mode = v end, MODES); y += rowH
        rowCycle (y, w, "Parte alvo", function() return A.TargetPart end, function(v) A.TargetPart = v end, TARGET_PARTS); y += rowH
        rowCycle (y, w, "Prioridade", function() return A.Priority end, function(v) A.Priority = v end, PRIORITIES); y += rowH
        rowNumber(y, w, "FOV", function() return A.FOV end, function(v) A.FOV = v end, 1, 10, 1, 2000, "%.0f"); y += rowH
        rowNumber(y, w, "Suavizacao", function() return A.Smoothing end, function(v) A.Smoothing = v end, 0.01, 0.05, 0.01, 1); y += rowH
        rowNumber(y, w, "Antecipacao", function() return A.Prediction end, function(v) A.Prediction = v end, 0.01, 0.05, 0, 0.5); y += rowH
        rowNumber(y, w, "Distancia max", function() return A.MaxDistance end, function(v) A.MaxDistance = v end, 10, 100, 1, 100000, "%.0f"); y += rowH
        rowToggle(y, w, "TeamCheck", function() return A.TeamCheck end, function(v) A.TeamCheck = v end); y += rowH
        rowToggle(y, w, "WallCheck", function() return A.WallCheck end, function(v) A.WallCheck = v end); y += rowH
        rowToggle(y, w, "Circulo FOV", function() return A.ShowFOV end, function(v) A.ShowFOV = v end); y += rowH
    elseif Menu.tab == "ESP" then
        local E = Settings.ESP
        rowToggle(y, w, "ESP", function() return E.Enabled end, function(v) E.Enabled = v end); y += rowH
        rowCycle (y, w, "Estilo caixa", function() return E.BoxStyle end, function(v) E.BoxStyle = v end, BOXSTYLES); y += rowH
        rowToggle(y, w, "Nomes", function() return E.Names end, function(v) E.Names = v end); y += rowH
        rowToggle(y, w, "Distancia", function() return E.Distance end, function(v) E.Distance = v end); y += rowH
        rowToggle(y, w, "Vida %", function() return E.Health end, function(v) E.Health = v end); y += rowH
        rowToggle(y, w, "Barra de vida", function() return E.HealthBar end, function(v) E.HealthBar = v end); y += rowH
        rowToggle(y, w, "Tracers", function() return E.Tracers end, function(v) E.Tracers = v end); y += rowH
        rowToggle(y, w, "Setas fora da tela", function() return E.Offscreen end, function(v) E.Offscreen = v end); y += rowH
        rowToggle(y, w, "Cor do time", function() return E.TeamColor end, function(v) E.TeamColor = v end); y += rowH
        rowToggle(y, w, "TeamCheck", function() return E.TeamCheck end, function(v) E.TeamCheck = v end); y += rowH
        rowNumber(y, w, "Distancia max", function() return E.MaxDistance end, function(v) E.MaxDistance = v end, 10, 100, 1, 100000, "%.0f"); y += rowH
    elseif Menu.tab == "Binds" then
        for _, name in ipairs(BIND_NAMES) do
            rowBind(y, w, name); y += rowH
        end
        mText(Menu.x + 14, y + 2, "clique numa bind e aperte a tecla. ESC cancela.", ColDim, 11); y += rowH
    elseif Menu.tab == "Config" then
        mSquare(Menu.x + 8, y, w - 16, rowH - 4, ColSave, true); mText(Menu.x + 14, y + 5, "Salvar config", ColText, 13)
        registerHit(Menu.x + 8, y, w - 16, rowH - 4, function() saveConfig() end); y += rowH
        mSquare(Menu.x + 8, y, w - 16, rowH - 4, ColBtn, true); mText(Menu.x + 14, y + 5, "Resetar padrao", ColText, 13)
        registerHit(Menu.x + 8, y, w - 16, rowH - 4, function() mergeInto(Settings, deepClone(DefaultsCopy)) end); y += rowH
        mText(Menu.x + 14, y + 4, "Arquivo: " .. CONFIG_PATH, ColDim, 11); y += rowH
        mText(Menu.x + 14, y + 4, "Bind Salvar: " .. tostring(Settings.Binds.Save), ColDim, 11); y += rowH
    end
    return y
end

local function renderMenu()
    if not HAS_DRAWING then return end
    mSqN = 0; mTxN = 0; hitboxes = {}
    if Menu.open then
        if Menu.drag then
            local m = mousePos(); Menu.x = m.X - Menu.dragX; Menu.y = m.Y - Menu.dragY
        end
        local w = Menu.w
        local headerH = 30
        local tabH = 24
        mSquare(Menu.x, Menu.y, w, headerH, ColHeader, true)
        mSquare(Menu.x + 1, Menu.y + headerH - 2, w - 2, 2, ColAccent, true)
        mText(Menu.x + 12, Menu.y + 8, "RIVALS", ColAccent, 15)
        mText(Menu.x + 70, Menu.y + 9, "mira + esp", ColDim, 12)
        local closeX = Menu.x + w - 26
        mSquare(closeX, Menu.y + 5, 20, 20, ColBtn, true); mText(closeX + 10, Menu.y + 8, "x", ColWhite, 13, true)
        registerHit(closeX, Menu.y + 5, 20, 20, function() Menu.open = false end)
        registerHit(Menu.x, Menu.y, w - 28, headerH, function() Menu.drag = true; local m = mousePos(); Menu.dragX = m.X - Menu.x; Menu.dragY = m.Y - Menu.y end)

        local ty = Menu.y + headerH
        local tabW = w / #TABS
        mSquare(Menu.x, ty, w, tabH, ColBg, true)
        for i, name in ipairs(TABS) do
            local tx = Menu.x + (i - 1) * tabW
            local active = Menu.tab == name
            if active then mSquare(tx, ty + tabH - 2, tabW, 2, ColAccent, true) end
            mText(tx + tabW / 2, ty + 6, name, active and ColAccent or ColDim, 12, true)
            registerHit(tx, ty, tabW, tabH, function() Menu.tab = name end)
        end

        local contentY = ty + tabH + 6
        local endY = renderTab(contentY, w)
        local totalH = (endY - Menu.y) + 6
        mSquare(Menu.x, Menu.y, w, totalH, ColAccent, false, 1)
    end
    for i = mSqN + 1, #mSq do mSq[i].Visible = false end
    for i = mTxN + 1, #mTx do mTx[i].Visible = false end
end

RunService:BindToRenderStep("RivalsMenu", Enum.RenderPriority.Camera.Value + 4, renderMenu)

-- ================= input wiring =================
UserInputService.InputBegan:Connect(function(input, _gameProcessed)
    if captureBind ~= nil then
        if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == Enum.KeyCode.Escape then
            captureBind = nil; return
        end
        local name = keyName(input)
        if name ~= nil and name ~= "" then Settings.Binds[captureBind] = name end
        captureBind = nil
        return
    end

    if isBound(input, "Menu") then Menu.open = not Menu.open; return end
    if isBound(input, "ToggleAimAssist") then Settings.Aim.Enabled = not Settings.Aim.Enabled; return end
    if isBound(input, "ToggleESP") then Settings.ESP.Enabled = not Settings.ESP.Enabled; return end
    if isBound(input, "Save") then saveConfig(); return end

    if Settings.Aim.Mode == "Toggle" and not Menu.open and isBound(input, "ToggleAim") then
        aimToggled = not aimToggled
    end

    if Menu.open and input.UserInputType == Enum.UserInputType.MouseButton1 then
        local m = mousePos()
        for _, h in ipairs(hitboxes) do
            if inside(m.X, m.Y, h) then h.action(); break end
        end
    end
end)

UserInputService.InputEnded:Connect(function(input, _gameProcessed)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then Menu.drag = false end
end)
