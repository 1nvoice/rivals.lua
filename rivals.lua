--!strict
--=============================================================================
-- RIVALS Pro - AimLock + ESP + remapeavel key system + immediate-mode menu
--=============================================================================
-- Luau executor script for Roblox RIVALS (game 17625359962).
--
-- LOADSTRING (executor Roblox, NAO PowerShell):
--   (loadstring or load)(game:HttpGet("https://raw.githubusercontent.com/1nvoice/rivals.lua/main/rivals.lua"))()
--
-- MENU:  RightShift  (Settings.Binds.Menu = "RightShift")
--        tabs: Aim | ESP | Binds | AutoJB | Config
--        x fecha | arrasta header | Shift +- = passo grande | ESC cancela rebind
--
-- AIMLOCK (MUITO BRABO / sticky):
--   Settings.Aim.Enabled=true, Mode="Hold"/"Toggle", Sticky=true, Smoothing=1.
--   Hold:  Binds.Aim (default MouseButton2)  | segura pra mirar.
--   Toggle:Binds.ToggleAim (default P)        | aperta liga/desliga.
--   Lock global on/off: Binds.ToggleAimAssist (F1). Clear lock: Binds.ClearLock (F5).
--   Adquirir = alvo valido mais perto do centro dentro FOV. Manter lock =
--   target continua valido (vivo, range, team/wall conforme), FOV nao re-testa.
--   Method="Camera" seta CurrentCamera.CFrame. "Mouse" usa mousemoverel.
--   "Both" faz os dois. CameraCFrameHook reaplica apos RIVALS resetar camera.
--
-- KEY SYSTEM:
--   Settings.Binds.* strings Enum.KeyCode.Name ou MouseButton1/2/3.
--   Rebind: RightShift -> Binds -> clica bind -> aperta tecla/botao -> ESC cancela.
--   isBound/keyDown/keyName; persistido JSON via writefile. Nada hardcoded alem default.
--
-- COMO ALTERAR TECLA PRA MIRAR:
--   RightShift -> aba Binds -> "AimLock (segurar)" -> clica -> aperta a tecla.
--   Modo Toggle usa "Ligar/desligar AimLock". Defaults: Aim=MouseButton2, ToggleAim=P.
--
-- CONSTRAINTS DOCUMENTADAS:
--   [env] Windows/Roblox executor. Luau. Nao roda no PowerShell. didn't run this.
--   [deps] Roblox services; Drawing pra menu/ESP/FOV (fallback silencioso se ausente);
--          loadstring pra loader; game:HttpGet pra hosted; isfile/readfile/writefile
--          pra config (pcall); keyDown/keypress/keyrelease/mousemoverel opcionais executor.
--   [repo] GitHub repo PUBLICO pra raw.githubusercontent.com. raw cache ~5min.
--   [targets] Somente game.Players. Bots NPC fora de Players nao sao alvos.
--          Character com BasePart; root HumanoidRootPart/UpperTorso/Torso/PrimaryPart.
--          TargetPart Head/HumanoidRootPart/Torso com fallback. Head padrao.
--   [alive] Humanoid.Health>0; attributes Health>0; Dead!=true; Character.Parent.
--   [teams] Player.Team; sem Team=nil nunca teammate. Aim.TeamCheck + ESP.TeamCheck.
--   [wall] Raycast Workspace.IgnoreWater; ignora LocalPlayer.Character; hit==part
--          ou hit:IsDescendantOf(target)=visivel. WallCheck apenas adquirir/manter conforme.
--   [camera] Workspace.CurrentCamera. BindToRenderStep Camera.Value+1..+4.
--          CameraCFrameHook usa GetPropertyChangedSignal("CFrame") + recursion guard.
--          Conflito persistente com RIVALS camera -> Method="Mouse"/"Both", MouseScale.
--   [fov] px around ViewportSize/2 via WorldToViewportPoint; onScreen + screen.Z>0.
--   [smooth] CFrame Lerp goal smooth clamp 0.01..1; snap => 1. Sticky nao re-escolhe.
--   [numbers] FOV 1..2000 px; MaxDistance 1..100000 studs; Smoothing 0.01..1;
--             MaxDistanceSlack; reacquire Hz throttle; bounded loops; fail closed.
--   [config] JSON rivals_menu.json; merge deep; Reset defaults; Save bind.
--   [menu] Drawing pools; hitboxes; no external IMGui; no require; no remote assets.
--   [autojb] TAG [AUTO JB] nao verificada no RIVALS. Modulo AutoJB GENERICO,
--            disabled por padrao. Usa Humanoid.Jump=true + ChangeState(Jumping) +
--            keypress/keyrelease(JumpKey, default Space) se executor expoe. Nao
--            reimplementa mecanica proprietaria RIVALS "JB" nao verificada.
--            Nao contorna anti-cheat/server. RequireGround, Delay, MaxRate bounded.
--   [rivals] mecanicas conhecidas Jump Pad/double jump/grenade/slide jump nao
--            equivalem verificado a "JB"; AutoJB nao confirma JB proprietario.
--   [safety] flat. no moral wrapper. physical/engine constraints only. no target gate.
--=============================================================================

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace        = game:GetService("Workspace")
local HttpService      = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do task.wait(0.1); LocalPlayer = Players.LocalPlayer end

local CONFIG_PATH = "rivals_menu.json"

-- ============================== util =========================================
local function clampNum(v, lo, hi)
    if type(v) ~= "number" or v ~= v then return lo end
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function deepClone(t)
    local c = {}
    for k, v in pairs(t) do
        if type(v) == "table" then c[k] = deepClone(v) else c[k] = v end
    end
    return c
end

local function mergeInto(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" and type(dst[k]) == "table" then mergeInto(dst[k], v) else dst[k] = v end
    end
end

-- ============================== defaults =====================================
local Defaults = {
    Aim = {
        Enabled           = true,
        Mode              = "Hold",            -- "Hold" | "Toggle"
        TargetPart        = "Head",            -- "Head" | "HumanoidRootPart" | "Torso"
        FOV               = 120.0,             -- px
        Smoothing         = 1.0,               -- 0.01..1 ; 1 = snap/hard stick
        MaxDistance       = 1000.0,            -- studs
        MaxDistanceSlack  = 150.0,             -- keep lock slack studs
        TeamCheck         = true,
        WallCheck         = false,             -- atras de parede tambem
        ShowFOV           = true,
        -- sticky aimlock
        Sticky            = true,
        BreakOnWall       = false,             -- true: perde lock atras de parede
        ReacquireHz       = 60.0,              -- max re-scan/s
        PreferClosestPx   = true,
        -- method
        Method            = "Camera",          -- "Camera" | "Mouse" | "Both"
        MouseScale        = 1.0,               -- mousemoverel factor
        CameraCFrameHook  = false,             -- off evita spin; on = reaplica apos reset
        -- aim key fallback internals (bind lives in Binds)
        SnapWithin        = 8.0,               -- px: force snap
    },
    ESP = {
        Enabled     = true,
        Boxes       = true,
        Names       = true,
        Distance    = true,
        Health      = true,
        HealthBar   = true,
        Tracers     = false,
        TeamColor   = true,
        TeamCheck   = false,
        MaxDistance = 2000.0,
    },
    AutoJB = {
        Enabled       = false,     -- [AUTO JB] generico; tag nao verificada RIVALS
        RequireGround = true,
        Delay         = 0.0,       -- s
        MaxRate       = 8.0,       -- jumps/s
        JumpKey       = "Space",   -- Enum.KeyCode name pra keypress fallback
        UseKeyInject  = false,     -- usa keypress/keyrelease se disponivel
    },
    Menu = {
        Title = "RIVALS PRO",
        Subtitle = "aimlock + esp",
    },
    Binds = {
        Menu             = "RightShift",      -- <== abre menu
        Aim              = "MouseButton2",    -- AimLock segurar
        ToggleAim        = "P",               -- AimLock toggle
        ToggleAimAssist  = "F1",              -- liga/desliga mira
        ClearLock        = "F5",              -- limpa lock atual
        ToggleESP        = "F2",              -- ESP
        Save             = "F3",              -- salvar config
        ToggleAutoJB     = "F4",              -- AutoJB generico
        Jump             = "Space",           -- AutoJB jump input
    },
}

local DefaultsCopy = deepClone(Defaults)
local Settings     = deepClone(Defaults)

local TARGET_PARTS = { "Head", "HumanoidRootPart", "Torso" }
local MODES        = { "Hold", "Toggle" }
local METHODS      = { "Camera", "Mouse", "Both" }
local TABS         = { "Aim", "ESP", "Binds", "AutoJB", "Config" }
local BIND_NAMES   = {
    "Menu", "Aim", "ToggleAim", "ToggleAimAssist", "ClearLock",
    "ToggleESP", "Save", "ToggleAutoJB", "Jump",
}
local BIND_LABELS  = {
    Menu            = "Abrir/fechar menu",
    Aim             = "AimLock (segurar)",      -- <== tecla de mirar
    ToggleAim       = "Ligar/desligar AimLock",
    ToggleAimAssist = "Ligar/desligar mira",
    ClearLock       = "Limpar lock",
    ToggleESP       = "Ligar/desligar ESP",
    Save            = "Salvar config",
    ToggleAutoJB    = "Ligar/desligar AutoJB",
    Jump            = "Pulo (AutoJB/input)",
}

-- ============================== config =======================================
local function loadConfig()
    local ok, data = pcall(function()
        if isfile and readfile and isfile(CONFIG_PATH) then
            return HttpService:JSONDecode(readfile(CONFIG_PATH))
        end
    end)
    if ok and type(data) == "table" then mergeInto(Settings, data) end
end

local function saveConfig()
    pcall(function()
        if writefile then writefile(CONFIG_PATH, HttpService:JSONEncode(Settings)) end
    end)
end

loadConfig()

-- ============================== input ========================================
local function keyName(input)
    if input.UserInputType == Enum.UserInputType.Keyboard then return input.KeyCode.Name end
    if input.UserInputType == Enum.UserInputType.MouseButton1 then return "MouseButton1" end
    if input.UserInputType == Enum.UserInputType.MouseButton2 then return "MouseButton2" end
    if input.UserInputType == Enum.UserInputType.MouseButton3 then return "MouseButton3" end
    return input.UserInputType.Name
end

local function keyDown(name)
    if name == nil or name == "" or name == "None" then return false end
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

local function keyCodeValue(name)
    local ok, key = pcall(function() return Enum.KeyCode[name] end)
    if ok and key then return key.Value end
    return Enum.KeyCode.Space.Value
end

-- ============================== targeting ====================================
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
    if humanoid and humanoid.MaxHealth > 0 then return clampNum(humanoid.Health / humanoid.MaxHealth, 0, 1) end
    local hp = character:GetAttribute("Health")
    local maxhp = character:GetAttribute("MaxHealth")
    if type(hp) == "number" and type(maxhp) == "number" and maxhp > 0 then return clampNum(hp / maxhp, 0, 1) end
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
    if Settings.Aim.TargetPart == "Head" then
        local head = character:FindFirstChild("Head")
        if head and head:IsA("BasePart") then return head end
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
    local result = Workspace:Raycast(origin, part.Position - origin, rayParams)
    if result == nil then return true end
    local hit = result.Instance
    if hit == part then return true end
    if hit:IsDescendantOf(character) then return true end
    return false
end

-- ============================== AIMLOCK ======================================
local aimToggled = false
local applying   = false
local lastScan   = 0

local Lock = {
    player = nil,
    part   = nil,
    since  = 0,
}

local function clearLock()
    Lock.player = nil
    Lock.part   = nil
    Lock.since  = 0
end

local function playerOfPart(part)
    local model = part.Parent
    while model and model ~= Workspace do
        local ok, player = pcall(function() return Players:GetPlayerFromCharacter(model) end)
        if ok and player then return player end
        model = model.Parent
    end
    return nil
end

local function lockPlayerValid(player)
    if not player or not player.Parent then return false end
    if player == LocalPlayer then return false end
    if isTeammate(player, Settings.Aim.TeamCheck) then return false end
    local character = player.Character
    if not character or not isAlive(character) then return false end
    return true
end

local function screenCenter(camera)
    return camera.ViewportSize / 2
end

local function screenInfo(camera, worldPos)
    local screen, onScreen = camera:WorldToViewportPoint(worldPos)
    return screen, onScreen
end

local function pxFromCenter(camera, screen)
    return (Vector2.new(screen.X, screen.Y) - screenCenter(camera)).Magnitude
end

local function partWorldPos(part)
    return part.Position
end

local function acquireTarget(camera)
    local camPos = camera.CFrame.Position
    local center = screenCenter(camera)
    local bestPart, bestPlayer, bestScore = nil, nil, math.huge
    local maxDist = Settings.Aim.MaxDistance

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer and not isTeammate(player, Settings.Aim.TeamCheck) then
            local character = player.Character
            if character and isAlive(character) then
                local part = getTargetPart(character)
                if part and part:IsA("BasePart") then
                    local worldPos = partWorldPos(part)
                    if (worldPos - camPos).Magnitude <= maxDist then
                        local screen, onScreen = screenInfo(camera, worldPos)
                        if onScreen and screen.Z > 0 then
                            local px = (Vector2.new(screen.X, screen.Y) - center).Magnitude
                            if px <= Settings.Aim.FOV then
                                if not Settings.Aim.WallCheck or isVisible(camPos, part, character) then
                                    local score = Settings.Aim.PreferClosestPx and px or (worldPos - camPos).Magnitude
                                    if score < bestScore then bestPart = part; bestPlayer = player; bestScore = score end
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

local function lockStillValid(camera)
    local player = Lock.player
    local part   = Lock.part
    if not player or not part then return false end
    if not lockPlayerValid(player) then return false end
    if not part.Parent or not part:IsA("BasePart") then return false end
    -- target part still belongs to target character
    local char = player.Character
    if not char or not part:IsDescendantOf(char) then return false end

    local camPos = camera.CFrame.Position
    local worldPos = partWorldPos(part)
    local maxDist = Settings.Aim.MaxDistance + Settings.Aim.MaxDistanceSlack
    if (worldPos - camPos).Magnitude > maxDist then return false end

    if Settings.Aim.BreakOnWall and not isVisible(camPos, part, char) then return false end

    -- if currently aiming and sticky, keep even if outside FOV now.
    return true
end

local function refreshPart(player)
    local char = player.Character
    if not char then return nil end
    local preferred = Lock.part
    if preferred and preferred.Parent and preferred:IsDescendantOf(char) and preferred:IsA("BasePart") then return preferred end
    return getTargetPart(char)
end

local function findAimTarget(camera)
    local cfg = Settings.Aim

    if cfg.Sticky then
        if Lock.player and Lock.part then
            if lockStillValid(camera) then
                local p = refreshPart(Lock.player)
                if p then Lock.part = p; return p end
            end
            clearLock()
        end

        -- throttle reacquire
        local now = os.clock()
        if (now - lastScan) < (1.0 / clampNum(cfg.ReacquireHz, 1, 240)) then
            return nil
        end
        lastScan = now

        local part, player = acquireTarget(camera)
        if part and player then
            Lock.player = player
            Lock.part   = part
            Lock.since  = now
            return part
        end
        return nil
    end

    -- non-sticky: re-pick nearest valid every frame
    local part = acquireTarget(camera)
    return part
end

local function isAiming()
    if not Settings.Aim.Enabled then return false end
    if Settings.Aim.Mode == "Toggle" then return aimToggled end
    return keyDown(Settings.Binds.Aim)
end

local function applyCameraAim(camera, targetPart)
    if not targetPart then return end
    if not targetPart.Parent or not targetPart:IsA("BasePart") then return end
    local targetPos = targetPart.Position
    local camPos = camera.CFrame.Position
    -- avoid CFrame.new(camPos, camPos) / zero-length look direction spinning
    if (targetPos - camPos).Magnitude < 0.05 then return end

    local goal = CFrame.new(camPos, targetPos)
    local screen = camera:WorldToViewportPoint(targetPos)
    local px = pxFromCenter(camera, screen)

    local smooth = clampNum(Settings.Aim.Smoothing, 0.01, 1.0)
    if px <= Settings.Aim.SnapWithin then smooth = 1.0 end   -- hard stick near center

    camera.CFrame = camera.CFrame:Lerp(goal, smooth)
end

local function applyMouseAim(camera, targetPart)
    if not targetPart then return end
    if not mousemoverel then return end
    local screen, onScreen = screenInfo(camera, targetPart.Position)
    if not (onScreen and screen.Z > 0) then return end
    local center = screenCenter(camera)
    local dx = (screen.X - center.X) * Settings.Aim.MouseScale
    local dy = (screen.Y - center.Y) * Settings.Aim.MouseScale
    -- already-screen delta; after camera move, RIVALS re-reads mouse next frame
    mousemoverel(dx, dy)
end

local function aimStep()
    if applying then return end
    local camera = Workspace.CurrentCamera
    if not camera then return end
    if not isAiming() then return end

    local target = findAimTarget(camera)
    if not target then return end

    local method = Settings.Aim.Method
    applying = true
    if method == "Camera" or method == "Both" then pcall(applyCameraAim, camera, target) end
    if method == "Mouse"  or method == "Both" then pcall(applyMouseAim, camera, target) end
    applying = false
end

RunService:BindToRenderStep("RivalsAim", Enum.RenderPriority.Camera.Value + 1, aimStep)

-- reapply after RIVALS resets CurrentCamera.CFrame
local hookedCamera = nil
local function hookCamera(camera)
    if not camera or hookedCamera == camera then return end
    hookedCamera = camera
    camera:GetPropertyChangedSignal("CFrame"):Connect(function()
        if applying then return end
        if not Settings.Aim.CameraCFrameHook then return end
        local cam = Workspace.CurrentCamera
        if not cam then return end
        if not isAiming() then return end
        local target = findAimTarget(cam)
        if not target then return end
        local method = Settings.Aim.Method
        applying = true
        if method == "Camera" or method == "Both" then pcall(applyCameraAim, cam, target) end
        if method == "Mouse"  or method == "Both" then pcall(applyMouseAim, cam, target) end
        applying = false
    end)
end

if Settings.Aim.CameraCFrameHook then
    hookCamera(Workspace.CurrentCamera)
    Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function() hookCamera(Workspace.CurrentCamera) end)
end

-- ============================== AutoJB (generic) =============================
local lastJump = 0

local function humanoidOf(player)
    local char = player.Character
    if not char then return nil end
    return char:FindFirstChildOfClass("Humanoid")
end

local function isGrounded(h)
    if not h then return false end
    if h.FloorMaterial ~= nil and h.FloorMaterial ~= Enum.Material.Air then return true end
    local state = h:GetState()
    if state == Enum.HumanoidStateType.Jumping then return false end
    if state == Enum.HumanoidStateType.Freefall then return false end
    if state == Enum.HumanoidStateType.FallingDown then return false end
    if state == Enum.HumanoidStateType.Ragdoll then return false end
    return true
end

local function injectJumpKey(name)
    if not keypress or not keyrelease then return end
    local code = keyCodeValue(name)
    pcall(function() keypress(code) end)
    pcall(function() keyrelease(code) end)
end

local function doJump(h)
    if not h then return end
    h.Jump = true
    pcall(function() h:ChangeState(Enum.HumanoidStateType.Jumping) end)
    if Settings.AutoJB.UseKeyInject then injectJumpKey(Settings.Binds.Jump or Settings.AutoJB.JumpKey) end
end

local function autoJBStep()
    local cfg = Settings.AutoJB
    if not cfg.Enabled then return end
    local h = humanoidOf(LocalPlayer)
    if not h then return end
    if cfg.RequireGround and not isGrounded(h) then return end

    local now = os.clock()
    if (now - lastJump) < (1.0 / clampNum(cfg.MaxRate, 0.1, 60)) then return end
    lastJump = now

    local delay = clampNum(cfg.Delay, 0, 5)
    if delay > 0 then
        task.delay(delay, function()
            if Settings.AutoJB.Enabled then doJump(humanoidOf(LocalPlayer)) end
        end)
    else
        doJump(h)
    end
end

RunService.Heartbeat:Connect(autoJBStep)

-- ============================== drawing infra ================================
local HAS_DRAWING = false
pcall(function() if Drawing and Drawing.new then HAS_DRAWING = true end end)

local ColBg     = Color3.fromRGB(14, 14, 18)
local ColPanel  = Color3.fromRGB(24, 24, 30)
local ColHeader = Color3.fromRGB(34, 34, 44)
local ColAccent = Color3.fromRGB(110, 170, 255)
local ColBtn    = Color3.fromRGB(42, 42, 52)
local ColBtnHi  = Color3.fromRGB(58, 58, 72)
local ColText   = Color3.fromRGB(220, 220, 228)
local ColDim    = Color3.fromRGB(150, 150, 162)
local ColVal    = Color3.fromRGB(150, 255, 175)
local ColWhite  = Color3.fromRGB(255, 255, 255)
local ColOn     = Color3.fromRGB(120, 255, 140)
local ColOff    = Color3.fromRGB(255, 110, 110)
local ColSave   = Color3.fromRGB(35, 58, 45)
local ColBlack  = Color3.fromRGB(0, 0, 0)

-- FOV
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
    fovCircle.Position = screenCenter(camera)
    if isAiming() then fovCircle.Color = ColOn else fovCircle.Color = ColWhite end
end

RunService:BindToRenderStep("RivalsFOV", Enum.RenderPriority.Camera.Value + 3, renderFOV)

-- ============================== ESP ==========================================
local sqPool, sqN = {}, 0
local lnPool, lnN = {}, 0
local txPool, txN = {}, 0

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

local function flushPool(pool, n) for i = n + 1, #pool do pool[i].Visible = false end end

local function worldBounds(character)
    local wMinX, wMinY, wMinZ = math.huge, math.huge, math.huge
    local wMaxX, wMaxY, wMaxZ = -math.huge, -math.huge, -math.huge
    local found = false
    for _, obj in ipairs(character:GetDescendants()) do
        if obj:IsA("BasePart") then
            local hx, hy, hz = obj.Size.X / 2, obj.Size.Y / 2, obj.Size.Z / 2
            for cx = -1, 1, 2 do for cy = -1, 1, 2 do for cz = -1, 1, 2 do
                local p = obj.CFrame:PointToWorldSpace(Vector3.new(cx * hx, cy * hy, cz * hz))
                if p.X < wMinX then wMinX = p.X end; if p.X > wMaxX then wMaxX = p.X end
                if p.Y < wMinY then wMinY = p.Y end; if p.Y > wMaxY then wMaxY = p.Y end
                if p.Z < wMinZ then wMinZ = p.Z end; if p.Z > wMaxZ then wMaxZ = p.Z end
                found = true
            end end end
        end
    end
    if not found then return nil end
    return Vector3.new(wMinX, wMinY, wMinZ), Vector3.new(wMaxX, wMaxY, wMaxZ)
end

local function screenBounds(camera, wMin, wMax)
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    local anyOn = false
    for cx = 1, 2 do for cy = 1, 2 do for cz = 1, 2 do
        local v = Vector3.new(cx == 1 and wMin.X or wMax.X, cy == 1 and wMin.Y or wMax.Y, cz == 1 and wMin.Z or wMax.Z)
        local s, on = camera:WorldToViewportPoint(v)
        if s.X < minX then minX = s.X end; if s.X > maxX then maxX = s.X end
        if s.Y < minY then minY = s.Y end; if s.Y > maxY then maxY = s.Y end
        if on and s.Z > 0 then anyOn = true end
    end end end
    return minX, minY, maxX, maxY, anyOn
end

local function espStep()
    if not HAS_DRAWING then return end
    sqN = 0; lnN = 0; txN = 0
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
                            local minX, minY, maxX, maxY, anyOn = screenBounds(camera, wMin, wMax)
                            local bw = maxX - minX; local bh = maxY - minY
                            if anyOn and bw > 0 and bh > 0 then
                                local col = cfg.TeamColor and teamColor(player, ColWhite) or ColWhite
                                if cfg.Boxes then
                                    square(minX, minY, bw, bh, col, false, 1)
                                    square(minX + 1, minY + 1, bw - 2, bh - 2, ColBlack, false, 1)
                                end
                                if cfg.HealthBar then
                                    local frac = healthFrac(character); local barW = 3; local bx = minX - barW - 2
                                    square(bx, minY, barW, bh, ColBlack, true, 1)
                                    local hf = bh * frac
                                    square(bx, minY + (bh - hf), barW, hf, ColOn, true, 1)
                                end
                                local textY = minY - 14
                                if cfg.Names then label(minX + bw / 2, textY, player.Name, col, 13, true); textY += 13 end
                                if cfg.Distance then label(minX + bw / 2, textY, string.format("%dm", math.floor(dist + 0.5)), ColDim, 12, true) end
                                if cfg.Health then
                                    local frac = healthFrac(character)
                                    label(minX + bw / 2, maxY + 2, string.format("%d%%", math.floor(frac * 100 + 0.5)), ColOn, 12, true)
                                end
                                if cfg.Tracers then line(vp.X / 2, vp.Y, (minX + maxX) / 2, maxY, col, 1) end
                            end
                        end
                    end
                end
            end
        end
    end
    flushPool(sqPool, sqN); flushPool(lnPool, lnN); flushPool(txPool, txN)
end

RunService:BindToRenderStep("RivalsESP", Enum.RenderPriority.Camera.Value + 2, espStep)

-- ============================== MENU =========================================
local Menu = { open = false, x = 60, y = 60, w = 320, rowH = 24, drag = false, dragX = 0, dragY = 0, tab = "Aim" }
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
local function registerHit(x, y, w, h, action) hitboxes[#hitboxes + 1] = { x = x, y = y, w = w, h = h, action = action } end
local function hovered(x, y, w, h) local m = mousePos(); return inside(m.X, m.Y, { x = x, y = y, w = w, h = h }) end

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
    local val = get(); local bx = Menu.x + w - 70
    mSquare(bx, y + 2, 56, rowH - 8, val and ColSave or ColBtn, true)
    mText(bx + 28, y + 5, val and "ON" or "OFF", val and ColOn or ColOff, 12, true)
    registerHit(Menu.x + 8, y, w - 16, rowH - 4, function() set(not get()) end)
end

local function rowCycle(y, w, label, get, set, values)
    rowBase(y, w, label)
    local cur = tostring(get()); local bw = 130; local bx = Menu.x + w - bw - 8
    mSquare(bx, y + 2, bw, rowH - 8, ColBtn, true)
    mText(bx + bw / 2, y + 5, cur, ColVal, 12, true)
    registerHit(Menu.x + 8, y, w - 16, rowH - 4, function() set(applyCycle(get(), values, 1)) end)
end

local function rowNumber(y, w, label, get, set, small, big, minV, maxV)
    rowBase(y, w, label)
    local val = get(); local rw = 22
    local plusX = Menu.x + w - rw - 8; local minusX = plusX - rw - 4; local valX = minusX - 56
    mText(valX + 26, y + 5, string.format("%.2f", val), ColVal, 12, true)
    mSquare(minusX, y + 2, rw, rowH - 8, ColBtn, true); mText(minusX + rw / 2, y + 4, "-", ColWhite, 14, true)
    mSquare(plusX,  y + 2, rw, rowH - 8, ColBtn, true); mText(plusX + rw / 2,  y + 4, "+", ColWhite, 14, true)
    registerHit(minusX, y + 2, rw, rowH - 8, function()
        local s = (UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) and big or small) or 1
        set(clampNum(get() - s, minV, maxV))
    end)
    registerHit(plusX, y + 2, rw, rowH - 8, function()
        local s = (UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) and big or small) or 1
        set(clampNum(get() + s, minV, maxV))
    end)
end

local function rowBind(y, w, bindName)
    local label = BIND_LABELS[bindName] or bindName
    rowBase(y, w, label)
    local cur = captureBind == bindName and "...pressione" or tostring(Settings.Binds[bindName])
    local bw = 150; local bx = Menu.x + w - bw - 8; local active = captureBind == bindName
    mSquare(bx, y + 2, bw, rowH - 8, active and ColAccent or ColBtn, true)
    mText(bx + bw / 2, y + 5, cur, active and ColBg or ColVal, 12, true)
    registerHit(bx, y + 2, bw, rowH - 8, function() captureBind = bindName end)
end

local function renderTab(y, w)
    if Menu.tab == "Aim" then
        local A = Settings.Aim
        rowToggle(y, w, "Mira assistida / AimLock", function() return A.Enabled end, function(v) A.Enabled = v end); y += rowH
        rowCycle (y, w, "Modo", function() return A.Mode end, function(v) A.Mode = v end, MODES); y += rowH
        rowCycle (y, w, "Metodo", function() return A.Method end, function(v) A.Method = v end, METHODS); y += rowH
        rowCycle (y, w, "Parte alvo", function() return A.TargetPart end, function(v) A.TargetPart = v end, TARGET_PARTS); y += rowH
        rowNumber(y, w, "FOV", function() return A.FOV end, function(v) A.FOV = v end, 1, 10, 1, 2000); y += rowH
        rowNumber(y, w, "Suavizacao / stick", function() return A.Smoothing end, function(v) A.Smoothing = v end, 0.01, 0.05, 0.01, 1); y += rowH
        rowNumber(y, w, "SnapWithin px", function() return A.SnapWithin end, function(v) A.SnapWithin = v end, 0.5, 4, 0, 200); y += rowH
        rowNumber(y, w, "Distancia max", function() return A.MaxDistance end, function(v) A.MaxDistance = v end, 10, 100, 1, 100000); y += rowH
        rowNumber(y, w, "Lock slack", function() return A.MaxDistanceSlack end, function(v) A.MaxDistanceSlack = v end, 10, 50, 0, 100000); y += rowH
        rowNumber(y, w, "Reacquire Hz", function() return A.ReacquireHz end, function(v) A.ReacquireHz = v end, 1, 10, 1, 240); y += rowH
        rowNumber(y, w, "MouseScale", function() return A.MouseScale end, function(v) A.MouseScale = v end, 0.05, 0.5, 0.01, 10); y += rowH
        rowToggle(y, w, "Sticky lock", function() return A.Sticky end, function(v) A.Sticky = v end); y += rowH
        rowToggle(y, w, "BreakOnWall", function() return A.BreakOnWall end, function(v) A.BreakOnWall = v end); y += rowH
        rowToggle(y, w, "PreferClosestPx", function() return A.PreferClosestPx end, function(v) A.PreferClosestPx = v end); y += rowH
        rowToggle(y, w, "CameraCFrameHook", function() return A.CameraCFrameHook end, function(v) A.CameraCFrameHook = v; if v then hookCamera(Workspace.CurrentCamera) end end); y += rowH
        rowToggle(y, w, "TeamCheck", function() return A.TeamCheck end, function(v) A.TeamCheck = v end); y += rowH
        rowToggle(y, w, "WallCheck", function() return A.WallCheck end, function(v) A.WallCheck = v end); y += rowH
        rowToggle(y, w, "Circulo FOV", function() return A.ShowFOV end, function(v) A.ShowFOV = v end); y += rowH
        mSquare(Menu.x + 8, y, w - 16, rowH - 4, ColBtn, true); mText(Menu.x + 14, y + 5, "Limpar lock agora", ColText, 13)
        registerHit(Menu.x + 8, y, w - 16, rowH - 4, function() clearLock() end); y += rowH
    elseif Menu.tab == "ESP" then
        local E = Settings.ESP
        rowToggle(y, w, "ESP", function() return E.Enabled end, function(v) E.Enabled = v end); y += rowH
        rowToggle(y, w, "Caixas", function() return E.Boxes end, function(v) E.Boxes = v end); y += rowH
        rowToggle(y, w, "Nomes", function() return E.Names end, function(v) E.Names = v end); y += rowH
        rowToggle(y, w, "Distancia", function() return E.Distance end, function(v) E.Distance = v end); y += rowH
        rowToggle(y, w, "Vida %", function() return E.Health end, function(v) E.Health = v end); y += rowH
        rowToggle(y, w, "Barra de vida", function() return E.HealthBar end, function(v) E.HealthBar = v end); y += rowH
        rowToggle(y, w, "Tracers", function() return E.Tracers end, function(v) E.Tracers = v end); y += rowH
        rowToggle(y, w, "Cor do time", function() return E.TeamColor end, function(v) E.TeamColor = v end); y += rowH
        rowToggle(y, w, "TeamCheck", function() return E.TeamCheck end, function(v) E.TeamCheck = v end); y += rowH
        rowNumber(y, w, "Distancia max", function() return E.MaxDistance end, function(v) E.MaxDistance = v end, 10, 100, 1, 100000); y += rowH
    elseif Menu.tab == "Binds" then
        for _, name in ipairs(BIND_NAMES) do rowBind(y, w, name); y += rowH end
        mText(Menu.x + 14, y + 2, "clique numa bind e aperte a tecla. ESC cancela.", ColDim, 11); y += rowH
        mText(Menu.x + 14, y + 2, "Menu default RightShift. Aim default MouseButton2.", ColDim, 11); y += rowH
    elseif Menu.tab == "AutoJB" then
        local J = Settings.AutoJB
        mText(Menu.x + 14, y + 5, "[AUTO JB] generico; tag RIVALS JB nao verificada.", ColDim, 11); y += rowH
        rowToggle(y, w, "AutoJB", function() return J.Enabled end, function(v) J.Enabled = v end); y += rowH
        rowToggle(y, w, "RequireGround", function() return J.RequireGround end, function(v) J.RequireGround = v end); y += rowH
        rowToggle(y, w, "UseKeyInject", function() return J.UseKeyInject end, function(v) J.UseKeyInject = v end); y += rowH
        rowNumber(y, w, "Delay", function() return J.Delay end, function(v) J.Delay = v end, 0.01, 0.1, 0, 5); y += rowH
        rowNumber(y, w, "MaxRate", function() return J.MaxRate end, function(v) J.MaxRate = v end, 0.1, 1, 0.1, 60); y += rowH
        rowCycle (y, w, "JumpKey", function() return J.JumpKey end, function(v) J.JumpKey = v end, { "Space", "LeftShift", "C", "F", "V", "X" }); y += rowH
    elseif Menu.tab == "Config" then
        mSquare(Menu.x + 8, y, w - 16, rowH - 4, ColSave, true); mText(Menu.x + 14, y + 5, "Salvar config", ColText, 13)
        registerHit(Menu.x + 8, y, w - 16, rowH - 4, function() saveConfig() end); y += rowH
        mSquare(Menu.x + 8, y, w - 16, rowH - 4, ColBtn, true); mText(Menu.x + 14, y + 5, "Resetar padrao", ColText, 13)
        registerHit(Menu.x + 8, y, w - 16, rowH - 4, function() mergeInto(Settings, deepClone(DefaultsCopy)); clearLock() end); y += rowH
        mText(Menu.x + 14, y + 4, "Arquivo: " .. CONFIG_PATH, ColDim, 11); y += rowH
        mText(Menu.x + 14, y + 4, "Menu: " .. tostring(Settings.Binds.Menu), ColDim, 11); y += rowH
        mText(Menu.x + 14, y + 4, "Save bind: " .. tostring(Settings.Binds.Save), ColDim, 11); y += rowH
    end
    return y
end

local function renderMenu()
    if not HAS_DRAWING then return end
    mSqN = 0; mTxN = 0; hitboxes = {}
    if Menu.open then
        if Menu.drag then local m = mousePos(); Menu.x = m.X - Menu.dragX; Menu.y = m.Y - Menu.dragY end
        local w = Menu.w; local headerH = 30; local tabH = 24; local closeX = Menu.x + w - 26

        mSquare(Menu.x, Menu.y, w, headerH, ColHeader, true)
        mSquare(Menu.x + 1, Menu.y + headerH - 2, w - 2, 2, ColAccent, true)
        mText(Menu.x + 12, Menu.y + 8, Settings.Menu.Title, ColAccent, 15)
        mText(Menu.x + 105, Menu.y + 9, Settings.Menu.Subtitle, ColDim, 12)
        mSquare(closeX, Menu.y + 5, 20, 20, ColBtn, true); mText(closeX + 10, Menu.y + 8, "x", ColWhite, 13, true)
        registerHit(closeX, Menu.y + 5, 20, 20, function() Menu.open = false end)
        registerHit(Menu.x, Menu.y, w - 28, headerH, function() Menu.drag = true; local m = mousePos(); Menu.dragX = m.X - Menu.x; Menu.dragY = m.Y - Menu.y end)

        local ty = Menu.y + headerH; local tabW = w / #TABS
        mSquare(Menu.x, ty, w, tabH, ColBg, true)
        for i, name in ipairs(TABS) do
            local tx = Menu.x + (i - 1) * tabW; local active = Menu.tab == name
            if active then mSquare(tx, ty + tabH - 2, tabW, 2, ColAccent, true) end
            mText(tx + tabW / 2, ty + 6, name, active and ColAccent or ColDim, 11, true)
            registerHit(tx, ty, tabW, tabH, function() Menu.tab = name end)
        end

        local endY = renderTab(ty + tabH + 6, w)
        mSquare(Menu.x, Menu.y, w, (endY - Menu.y) + 6, ColAccent, false, 1)
    end
    for i = mSqN + 1, #mSq do mSq[i].Visible = false end
    for i = mTxN + 1, #mTx do mTx[i].Visible = false end
end

RunService:BindToRenderStep("RivalsMenu", Enum.RenderPriority.Camera.Value + 4, renderMenu)

-- ============================== input wiring =================================
UserInputService.InputBegan:Connect(function(input, _gameProcessed)
    if captureBind ~= nil then
        if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == Enum.KeyCode.Escape then captureBind = nil; return end
        local name = keyName(input)
        if name ~= nil and name ~= "" then Settings.Binds[captureBind] = name end
        captureBind = nil
        return
    end

    if isBound(input, "Menu") then Menu.open = not Menu.open; return end
    if isBound(input, "ToggleAimAssist") then Settings.Aim.Enabled = not Settings.Aim.Enabled; return end
    if isBound(input, "ToggleESP") then Settings.ESP.Enabled = not Settings.ESP.Enabled; return end
    if isBound(input, "ToggleAutoJB") then Settings.AutoJB.Enabled = not Settings.AutoJB.Enabled; return end
    if isBound(input, "ClearLock") then clearLock(); return end
    if isBound(input, "Save") then saveConfig(); return end

    if Settings.Aim.Mode == "Toggle" and not Menu.open and isBound(input, "ToggleAim") then aimToggled = not aimToggled end

    if Menu.open and input.UserInputType == Enum.UserInputType.MouseButton1 then
        local m = mousePos()
        for _, h in ipairs(hitboxes) do if inside(m.X, m.Y, h) then h.action(); break end end
    end
end)

UserInputService.InputEnded:Connect(function(input, _gameProcessed)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then Menu.drag = false end
end)
