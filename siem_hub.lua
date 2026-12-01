--!strict
--=============================================================================
-- siem hub - clean professional Luau executor menu for Roblox RIVALS
--=============================================================================
-- Complete source. No stubs. No external remote assets. No skin changer.
-- Requires executor: Drawing, loadstring, game:HttpGet; optional keyDown/keypress/
-- keyrelease/mousemoverel/isfile/readfile/writefile (all guarded).
--
-- LOADSTRING (executor Roblox, NOT PowerShell):
--   (loadstring or load)(game:HttpGet("RAW_URL/siem_hub.lua"))()
--   (loadstring or load)(readfile("siem_hub.lua"))()
--
-- MENU: Settings.Binds.Menu default "RightShift".
-- AIMLOCK: Mode="Hold"; Binds.Aim default "None"; user rebinds key/button.
--          NOT pre-bound to MouseButton2/right mouse. WallCheck=false.
--          Sticky=true; BreakOnWall=false; Smoothing=1; CameraCFrameHook=false.
-- KEY SYSTEM: rebind Binds in menu; ESC cancel; persisted JSON; reset defaults.
-- CONSTRAINTS: didn't run this; no skin changer; [AUTO JB] generic, not verified RIVALS JB;
--              Players only; BasePart; Humanoid/attributes; Team; Raycast; CurrentCamera;
--              bounded loops; pcall; fail closed; no anti-cheat bypass claim.
--=============================================================================

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace        = game:GetService("Workspace")
local HttpService      = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do task.wait(0.1); LocalPlayer = Players.LocalPlayer end

local HUB_NAME = "siem hub"
local CONFIG_PATH = "siem_hub.json"

-- ============================== helpers ======================================
local function clamp(v, lo, hi)
    if type(v) ~= "number" or v ~= v then return lo end
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function clone(t)
    local c = {}
    for k, v in pairs(t) do c[k] = type(v) == "table" and clone(v) or v end
    return c
end

local function merge(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" and type(dst[k]) == "table" then merge(dst[k], v) else dst[k] = v end
    end
end

-- ============================== settings =====================================
local Defaults = {
    Aim = {
        Enabled          = true,
        Mode             = "Hold",      -- "Hold" | "Toggle"
        TargetPart       = "Head",      -- "Head" | "HumanoidRootPart" | "Torso"
        FOV              = 160.0,
        Smoothing        = 1.0,         -- 0.01..1; 1=hard stick
        SnapWithin       = 10.0,
        MaxDistance      = 1500.0,
        MaxDistanceSlack = 200.0,
        TeamCheck        = true,
        WallCheck        = false,       -- aim behind walls
        ShowFOV          = true,
        Sticky           = true,
        BreakOnWall      = false,
        ReacquireHz      = 60.0,
        PreferClosestPx  = true,
        CameraCFrameHook = false,       -- off avoids camera spin
    },
    ESP = {
        Enabled=true, Boxes=true, Names=true, Distance=true, Health=true,
        HealthBar=true, Tracers=false, TeamColor=true, TeamCheck=false, MaxDistance=2500.0,
    },
    AutoJB = {
        Enabled=false, RequireGround=true, Delay=0.0, MaxRate=8.0,
        JumpKey="Space", UseKeyInject=false,
    },
    Menu = { Title=HUB_NAME, Subtitle="aimlock + esp" },
    Binds = {
        Menu="RightShift",
        Aim="None",                     -- configurable hold key; not right click
        ToggleAim="P",
        ToggleAimAssist="F1",
        ClearLock="F5",
        ToggleESP="F2",
        Save="F3",
        ToggleAutoJB="F4",
        Jump="Space",
    },
}

local SavedDefaults = clone(Defaults)
local Settings = clone(Defaults)

local TARGET_PARTS = { "Head", "HumanoidRootPart", "Torso" }
local MODES = { "Hold", "Toggle" }
local TABS = { "Aim", "ESP", "Binds", "AutoJB", "Config" }
local BIND_NAMES = { "Menu", "Aim", "ToggleAim", "ToggleAimAssist", "ClearLock", "ToggleESP", "Save", "ToggleAutoJB", "Jump" }
local BIND_LABELS = {
    Menu="Abrir menu", Aim="Aim hold key", ToggleAim="Toggle AimLock", ToggleAimAssist="Toggle mira",
    ClearLock="Clear lock", ToggleESP="Toggle ESP", Save="Save", ToggleAutoJB="Toggle AutoJB", Jump="Jump key",
}

-- ============================== config =======================================
local function loadConfig()
    local ok, data = pcall(function()
        if isfile and readfile and isfile(CONFIG_PATH) then return HttpService:JSONDecode(readfile(CONFIG_PATH)) end
    end)
    if ok and type(data) == "table" then merge(Settings, data) end
end

local function saveConfig()
    pcall(function() if writefile then writefile(CONFIG_PATH, HttpService:JSONEncode(Settings)) end end)
end

loadConfig()

-- ============================== keys =========================================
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

local function isBound(input, name) return keyName(input) == Settings.Binds[name] end

local function keyCodeValue(name)
    local ok, key = pcall(function() return Enum.KeyCode[name] end)
    if ok and key then return key.Value end
    return Enum.KeyCode.Space.Value
end

-- ============================== target =======================================
local function rootOf(character)
    return character:FindFirstChild("HumanoidRootPart") or character:FindFirstChild("UpperTorso")
        or character:FindFirstChild("Torso") or character.PrimaryPart
end

local function alive(character)
    if not character or not character.Parent then return false end
    local h = character:FindFirstChildOfClass("Humanoid")
    if h and h.Health <= 0 then return false end
    local hp = character:GetAttribute("Health")
    if type(hp) == "number" and hp <= 0 then return false end
    if character:GetAttribute("Dead") == true then return false end
    return true
end

local function healthFrac(character)
    local h = character:FindFirstChildOfClass("Humanoid")
    if h and h.MaxHealth > 0 then return clamp(h.Health / h.MaxHealth, 0, 1) end
    local hp, max = character:GetAttribute("Health"), character:GetAttribute("MaxHealth")
    if type(hp) == "number" and type(max) == "number" and max > 0 then return clamp(hp / max, 0, 1) end
    return 1
end

local function teammate(player, check)
    if not check then return false end
    if player.Team == nil or LocalPlayer.Team == nil then return false end
    return player.Team == LocalPlayer.Team
end

local function teamColor(player, fallback)
    if player.Team and player.Team.TeamColor then return player.Team.TeamColor.Color end
    return fallback
end

local function targetPart(character)
    if Settings.Aim.TargetPart == "Head" then
        local head = character:FindFirstChild("Head")
        if head and head:IsA("BasePart") then return head end
    end
    return rootOf(character) or character:FindFirstChild("Head")
end

local ray = RaycastParams.new()
ray.FilterType = Enum.RaycastFilterType.Exclude
ray.IgnoreWater = true

local function visible(origin, part, character)
    local ignore = {}
    if LocalPlayer.Character then ignore[#ignore + 1] = LocalPlayer.Character end
    ray.FilterDescendantsInstances = ignore
    local hit = Workspace:Raycast(origin, part.Position - origin, ray)
    if hit == nil then return true end
    if hit.Instance == part then return true end
    if hit.Instance:IsDescendantOf(character) then return true end
    return false
end

-- ============================== aimlock ======================================
local aimToggled = false
local applying = false
local lastScan = 0
local Lock = { player=nil, part=nil }

local function clearLock() Lock.player = nil; Lock.part = nil end

local function acquire(camera)
    local camPos = camera.CFrame.Position
    local center = camera.ViewportSize / 2
    local bestPart, bestPlayer, bestScore = nil, nil, math.huge

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer and not teammate(player, Settings.Aim.TeamCheck) then
            local character = player.Character
            if character and alive(character) then
                local part = targetPart(character)
                if part and part:IsA("BasePart") then
                    local world = part.Position
                    if (world - camPos).Magnitude <= Settings.Aim.MaxDistance then
                        local screen, onScreen = camera:WorldToViewportPoint(world)
                        if onScreen and screen.Z > 0 then
                            local px = (Vector2.new(screen.X, screen.Y) - center).Magnitude
                            if px <= Settings.Aim.FOV and (not Settings.Aim.WallCheck or visible(camPos, part, character)) then
                                local score = Settings.Aim.PreferClosestPx and px or (world - camPos).Magnitude
                                if score < bestScore then bestPart, bestPlayer, bestScore = part, player, score end
                            end
                        end
                    end
                end
            end
        end
    end
    return bestPart, bestPlayer
end

local function lockValid(camera)
    local p, part = Lock.player, Lock.part
    if not p or not part or not p.Parent or p == LocalPlayer then return false end
    if teammate(p, Settings.Aim.TeamCheck) or not alive(p.Character) then return false end
    if not part.Parent or not part:IsA("BasePart") or not part:IsDescendantOf(p.Character) then return false end
    if (part.Position - camera.CFrame.Position).Magnitude > Settings.Aim.MaxDistance + Settings.Aim.MaxDistanceSlack then return false end
    if Settings.Aim.BreakOnWall and not visible(camera.CFrame.Position, part, p.Character) then return false end
    return true
end

local function findTarget(camera)
    if Settings.Aim.Sticky then
        if Lock.player and Lock.part then
            if lockValid(camera) then return Lock.part end
            clearLock()
        end
        local now = os.clock()
        if now - lastScan < 1 / clamp(Settings.Aim.ReacquireHz, 1, 240) then return nil end
        lastScan = now
        local part, player = acquire(camera)
        if part and player then Lock.part, Lock.player = part, player; return part end
        return nil
    end
    return (acquire(camera))
end

local function isAiming()
    if not Settings.Aim.Enabled then return false end
    if Settings.Aim.Mode == "Toggle" then return aimToggled end
    return keyDown(Settings.Binds.Aim)
end

local function applyCameraAim(camera, part)
    if not part or not part.Parent or not part:IsA("BasePart") then return end
    local camPos, targetPos = camera.CFrame.Position, part.Position
    if (targetPos - camPos).Magnitude < 0.05 then return end
    local goal = CFrame.new(camPos, targetPos)
    local screen = camera:WorldToViewportPoint(targetPos)
    local px = (Vector2.new(screen.X, screen.Y) - camera.ViewportSize / 2).Magnitude
    local smooth = clamp(Settings.Aim.Smoothing, 0.01, 1)
    if px <= Settings.Aim.SnapWithin then smooth = 1 end
    camera.CFrame = camera.CFrame:Lerp(goal, smooth)
end

local function aimStep()
    if applying then return end
    local camera = Workspace.CurrentCamera
    if not camera or not isAiming() then return end
    local part = findTarget(camera)
    if not part then return end
    applying = true
    pcall(applyCameraAim, camera, part)
    applying = false
end

RunService:BindToRenderStep("siem_hub_aim", Enum.RenderPriority.Camera.Value + 1, aimStep)

-- optional camera reset reapply; off by default to prevent spin
local hooked
local function hookCamera(camera)
    if not camera or hooked == camera then return end
    hooked = camera
    camera:GetPropertyChangedSignal("CFrame"):Connect(function()
        if applying or not Settings.Aim.CameraCFrameHook then return end
        aimStep()
    end)
end
if Settings.Aim.CameraCFrameHook then hookCamera(Workspace.CurrentCamera) end
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    if Settings.Aim.CameraCFrameHook then hookCamera(Workspace.CurrentCamera) end
end)

-- ============================== AutoJB =======================================
local lastJump = 0

local function grounded(h)
    if not h then return false end
    if h.FloorMaterial ~= nil and h.FloorMaterial ~= Enum.Material.Air then return true end
    local s = h:GetState()
    return s ~= Enum.HumanoidStateType.Jumping and s ~= Enum.HumanoidStateType.Freefall
        and s ~= Enum.HumanoidStateType.FallingDown and s ~= Enum.HumanoidStateType.Ragdoll
end

local function autoJB()
    local cfg = Settings.AutoJB
    if not cfg.Enabled then return end
    local character = LocalPlayer.Character
    local h = character and character:FindFirstChildOfClass("Humanoid")
    if not h then return end
    if cfg.RequireGround and not grounded(h) then return end
    local now = os.clock()
    if now - lastJump < 1 / clamp(cfg.MaxRate, 0.1, 60) then return end
    lastJump = now

    local delay = clamp(cfg.Delay, 0, 5)
    task.delay(delay, function()
        if not Settings.AutoJB.Enabled then return end
        local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        if not hum then return end
        hum.Jump = true
        pcall(function() hum:ChangeState(Enum.HumanoidStateType.Jumping) end)
        if cfg.UseKeyInject and keypress and keyrelease then
            local code = keyCodeValue(Settings.Binds.Jump or cfg.JumpKey)
            pcall(function() keypress(code) end); pcall(function() keyrelease(code) end)
        end
    end)
end

RunService.Heartbeat:Connect(autoJB)

-- ============================== drawing ======================================
local HAS_DRAWING = false
pcall(function() HAS_DRAWING = Drawing ~= nil and Drawing.new ~= nil end)

local C = {
    bg=Color3.fromRGB(14,14,18), panel=Color3.fromRGB(24,24,30), header=Color3.fromRGB(32,32,42),
    accent=Color3.fromRGB(110,170,255), btn=Color3.fromRGB(42,42,52), hover=Color3.fromRGB(58,58,72),
    text=Color3.fromRGB(220,220,228), dim=Color3.fromRGB(150,150,162), val=Color3.fromRGB(150,255,175),
    white=Color3.fromRGB(255,255,255), on=Color3.fromRGB(120,255,140), off=Color3.fromRGB(255,110,110),
    black=Color3.fromRGB(0,0,0), save=Color3.fromRGB(35,58,45),
}

-- ESP pools
local sq, sqN, ln, lnN, tx, txN = {}, 0, {}, 0, {}, 0
local function rect(x,y,w,h,color,filled,thickness)
    if not HAS_DRAWING then return end
    sqN += 1; local d = sq[sqN] or Drawing.new("Square"); sq[sqN] = d
    d.Position=Vector2.new(x,y); d.Size=Vector2.new(math.max(0,w),math.max(0,h)); d.Color=color
    d.Filled=filled~=false; d.Thickness=thickness or 1; d.ZIndex=0; d.Visible=true
end
local function line(ax,ay,bx,by,color)
    if not HAS_DRAWING then return end
    lnN += 1; local d = ln[lnN] or Drawing.new("Line"); ln[lnN] = d
    d.From=Vector2.new(ax,ay); d.To=Vector2.new(bx,by); d.Color=color; d.Thickness=1; d.ZIndex=1; d.Visible=true
end
local function text(x,y,s,color,size,center)
    if not HAS_DRAWING then return end
    txN += 1; local d = tx[txN] or Drawing.new("Text"); tx[txN] = d
    d.Position=Vector2.new(x,y); d.Text=s; d.Color=color; d.Size=size or 13; d.Center=center or false; d.Outline=true; d.ZIndex=2; d.Visible=true
end
local function flush(pool,n) for i=n+1,#pool do pool[i].Visible=false end end

local function worldBounds(character)
    local mn, mx = Vector3.new(math.huge,math.huge,math.huge), Vector3.new(-math.huge,-math.huge,-math.huge)
    local found = false
    for _, obj in ipairs(character:GetDescendants()) do
        if obj:IsA("BasePart") then
            local h = obj.Size / 2
            for cx=-1,1,2 do for cy=-1,1,2 do for cz=-1,1,2 do
                local p = obj.CFrame:PointToWorldSpace(Vector3.new(cx*h.X,cy*h.Y,cz*h.Z))
                mn = Vector3.new(math.min(mn.X,p.X),math.min(mn.Y,p.Y),math.min(mn.Z,p.Z))
                mx = Vector3.new(math.max(mx.X,p.X),math.max(mx.Y,p.Y),math.max(mx.Z,p.Z)); found=true
            end end end
        end
    end
    if not found then return nil end
    return mn, mx
end

local function screenBounds(camera, mn, mx)
    local x1,y1,x2,y2,any = math.huge,math.huge,-math.huge,-math.huge,false
    for cx=1,2 do for cy=1,2 do for cz=1,2 do
        local p = Vector3.new(cx==1 and mn.X or mx.X,cy==1 and mn.Y or mx.Y,cz==1 and mn.Z or mx.Z)
        local s,on = camera:WorldToViewportPoint(p)
        x1=math.min(x1,s.X); y1=math.min(y1,s.Y); x2=math.max(x2,s.X); y2=math.max(y2,s.Y); any=any or (on and s.Z>0)
    end end end
    return x1,y1,x2,y2,any
end

local function espStep()
    if not HAS_DRAWING then return end
    sqN,lnN,txN=0,0,0
    local camera=Workspace.CurrentCamera; local cfg=Settings.ESP
    if cfg.Enabled and camera then
        local camPos=camera.CFrame.Position; local vp=camera.ViewportSize
        for _, player in ipairs(Players:GetPlayers()) do
            if player ~= LocalPlayer and not teammate(player,cfg.TeamCheck) then
                local character=player.Character
                if character and alive(character) then
                    local mn,mx=worldBounds(character)
                    if mn and mx then
                        local dist=((mn+mx)*0.5-camPos).Magnitude
                        if dist <= cfg.MaxDistance then
                            local x1,y1,x2,y2,any=screenBounds(camera,mn,mx); local w=x2-x1; local h=y2-y1
                            if any and w>0 and h>0 then
                                local col=cfg.TeamColor and teamColor(player,C.white) or C.white
                                if cfg.Boxes then rect(x1,y1,w,h,col,false,1); rect(x1+1,y1+1,w-2,h-2,C.black,false,1) end
                                if cfg.HealthBar then
                                    local frac=healthFrac(character); local bx=x1-5
                                    rect(bx,y1,3,h,C.black,true,1); rect(bx,y1+h*(1-frac),3,h*frac,C.on,true,1)
                                end
                                local ty=y1-14
                                if cfg.Names then text(x1+w/2,ty,player.Name,col,13,true); ty+=13 end
                                if cfg.Distance then text(x1+w/2,ty,string.format("%dm",math.floor(dist+0.5)),C.dim,12,true) end
                                if cfg.Health then text(x1+w/2,y2+2,string.format("%d%%",math.floor(healthFrac(character)*100+0.5)),C.on,12,true) end
                                if cfg.Tracers then line(vp.X/2,vp.Y,(x1+x2)/2,y2,col) end
                            end
                        end
                    end
                end
            end
        end
    end
    flush(sq,sqN); flush(ln,lnN); flush(tx,txN)
end

RunService:BindToRenderStep("siem_hub_esp",Enum.RenderPriority.Camera.Value+2,espStep)

local fov
pcall(function()
    if HAS_DRAWING then
        fov=Drawing.new("Circle"); fov.Thickness=1; fov.NumSides=64; fov.Filled=false; fov.Visible=false; fov.Color=C.white; fov.ZIndex=1
    end
end)
RunService:BindToRenderStep("siem_hub_fov",Enum.RenderPriority.Camera.Value+3,function()
    if not fov then return end
    local camera=Workspace.CurrentCamera; if not camera then return end
    fov.Visible=Settings.Aim.Enabled and Settings.Aim.ShowFOV; fov.Radius=Settings.Aim.FOV
    fov.Position=camera.ViewportSize/2; fov.Color=isAiming() and C.on or C.white
end)

-- ============================== menu =========================================
local Menu={open=false,x=70,y=70,w=320,rowH=24,drag=false,dragX=0,dragY=0,tab="Aim"}
local capture=nil
local mSq,mSqN,mTx,mTxN,hits={},0,{},0,{}

local function mSqFn(x,y,w,h,color,filled)
    if not HAS_DRAWING then return end
    mSqN+=1; local d=mSq[mSqN] or Drawing.new("Square"); mSq[mSqN]=d
    d.Position=Vector2.new(x,y); d.Size=Vector2.new(math.max(0,w),math.max(0,h)); d.Color=color; d.Filled=filled~=false; d.ZIndex=10; d.Visible=true
end
local function mTxFn(x,y,s,color,size,center)
    if not HAS_DRAWING then return end
    mTxN+=1; local d=mTx[mTxN] or Drawing.new("Text"); mTx[mTxN]=d
    d.Position=Vector2.new(x,y); d.Text=s; d.Color=color; d.Size=size or 13; d.Center=center or false; d.Outline=true; d.ZIndex=11; d.Visible=true
end

local function mouse() return UserInputService:GetMouseLocation() end
local function inside(mx,my,r) return mx>=r.x and mx<=r.x+r.w and my>=r.y and my<=r.y+r.h end
local function hit(x,y,w,h,fn) hits[#hits+1]={x=x,y=y,w=w,h=h,fn=fn} end
local function hovered(x,y,w,h) local m=mouse(); return inside(m.X,m.Y,{x=x,y=y,w=w,h=h}) end

local function cycle(cur,values,dir)
    local i=1; for n,v in ipairs(values) do if v==cur then i=n break end end; return values[((i-1+dir)%#values)+1]
end

local rowH=24
local function rowBase(y,w,label)
    mSqFn(Menu.x+8,y,w-16,rowH-4,hovered(Menu.x+8,y,w-16,rowH-4) and C.hover or C.panel,true); mTxFn(Menu.x+14,y+5,label,C.text,13)
end
local function rowToggle(y,w,label,get,set)
    rowBase(y,w,label); local v=get(); local bx=Menu.x+w-70
    mSqFn(bx,y+2,56,rowH-8,v and C.save or C.btn,true); mTxFn(bx+28,y+5,v and "ON" or "OFF",v and C.on or C.off,12,true)
    hit(Menu.x+8,y,w-16,rowH-4,function() set(not get()) end)
end
local function rowCycle(y,w,label,get,set,values)
    rowBase(y,w,label); local cur=tostring(get()); local bw=130; local bx=Menu.x+w-bw-8
    mSqFn(bx,y+2,bw,rowH-8,C.btn,true); mTxFn(bx+bw/2,y+5,cur,C.val,12,true); hit(Menu.x+8,y,w-16,rowH-4,function() set(cycle(get(),values,1)) end)
end
local function rowNumber(y,w,label,get,set,small,big,minV,maxV)
    rowBase(y,w,label); local rw=22; local plus=Menu.x+w-rw-8; local minus=plus-rw-4; local valX=minus-56
    mTxFn(valX+26,y+5,string.format("%.2f",get()),C.val,12,true)
    mSqFn(minus,y+2,rw,rowH-8,C.btn,true); mTxFn(minus+rw/2,y+4,"-",C.white,14,true)
    mSqFn(plus,y+2,rw,rowH-8,C.btn,true); mTxFn(plus+rw/2,y+4,"+",C.white,14,true)
    hit(minus,y+2,rw,rowH-8,function() local s=UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) and big or small; set(clamp(get()-s,minV,maxV)) end)
    hit(plus,y+2,rw,rowH-8,function() local s=UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) and big or small; set(clamp(get()+s,minV,maxV)) end)
end
local function rowBind(y,w,name)
    rowBase(y,w,BIND_LABELS[name] or name); local cur=capture==name and "...pressione" or tostring(Settings.Binds[name]); local bw=150; local bx=Menu.x+w-bw-8; local active=capture==name
    mSqFn(bx,y+2,bw,rowH-8,active and C.accent or C.btn,true); mTxFn(bx+bw/2,y+5,cur,active and C.bg or C.val,12,true); hit(bx,y+2,bw,rowH-8,function() capture=name end)
end

local function renderTab(y,w)
    if Menu.tab=="Aim" then
        local A=Settings.Aim
        rowToggle(y,w,"AimLock",function() return A.Enabled end,function(v) A.Enabled=v end); y+=rowH
        rowCycle(y,w,"Modo",function() return A.Mode end,function(v) A.Mode=v end,MODES); y+=rowH
        rowCycle(y,w,"Parte alvo",function() return A.TargetPart end,function(v) A.TargetPart=v end,TARGET_PARTS); y+=rowH
        rowNumber(y,w,"FOV",function() return A.FOV end,function(v) A.FOV=v end,1,10,1,2000); y+=rowH
        rowNumber(y,w,"Suavizacao / stick",function() return A.Smoothing end,function(v) A.Smoothing=v end,0.01,0.05,0.01,1); y+=rowH
        rowNumber(y,w,"SnapWithin px",function() return A.SnapWithin end,function(v) A.SnapWithin=v end,0.5,4,0,200); y+=rowH
        rowNumber(y,w,"Distancia max",function() return A.MaxDistance end,function(v) A.MaxDistance=v end,10,100,1,100000); y+=rowH
        rowNumber(y,w,"Lock slack",function() return A.MaxDistanceSlack end,function(v) A.MaxDistanceSlack=v end,10,50,0,100000); y+=rowH
        rowNumber(y,w,"Reacquire Hz",function() return A.ReacquireHz end,function(v) A.ReacquireHz=v end,1,10,1,240); y+=rowH
        rowToggle(y,w,"Sticky lock",function() return A.Sticky end,function(v) A.Sticky=v end); y+=rowH
        rowToggle(y,w,"BreakOnWall",function() return A.BreakOnWall end,function(v) A.BreakOnWall=v end); y+=rowH
        rowToggle(y,w,"WallCheck",function() return A.WallCheck end,function(v) A.WallCheck=v end); y+=rowH
        rowToggle(y,w,"TeamCheck",function() return A.TeamCheck end,function(v) A.TeamCheck=v end); y+=rowH
        rowToggle(y,w,"PreferClosestPx",function() return A.PreferClosestPx end,function(v) A.PreferClosestPx=v end); y+=rowH
        rowToggle(y,w,"Circulo FOV",function() return A.ShowFOV end,function(v) A.ShowFOV=v end); y+=rowH
        rowToggle(y,w,"CameraCFrameHook",function() return A.CameraCFrameHook end,function(v) A.CameraCFrameHook=v; if v then hookCamera(Workspace.CurrentCamera) end end); y+=rowH
        mSqFn(Menu.x+8,y,w-16,rowH-4,C.btn,true); mTxFn(Menu.x+14,y+5,"Clear lock",C.text,13); hit(Menu.x+8,y,w-16,rowH-4,clearLock); y+=rowH
    elseif Menu.tab=="ESP" then
        local E=Settings.ESP
        rowToggle(y,w,"ESP",function() return E.Enabled end,function(v) E.Enabled=v end); y+=rowH
        rowToggle(y,w,"Caixas",function() return E.Boxes end,function(v) E.Boxes=v end); y+=rowH
        rowToggle(y,w,"Nomes",function() return E.Names end,function(v) E.Names=v end); y+=rowH
        rowToggle(y,w,"Distancia",function() return E.Distance end,function(v) E.Distance=v end); y+=rowH
        rowToggle(y,w,"Vida %",function() return E.Health end,function(v) E.Health=v end); y+=rowH
        rowToggle(y,w,"Barra de vida",function() return E.HealthBar end,function(v) E.HealthBar=v end); y+=rowH
        rowToggle(y,w,"Tracers",function() return E.Tracers end,function(v) E.Tracers=v end); y+=rowH
        rowToggle(y,w,"Cor do time",function() return E.TeamColor end,function(v) E.TeamColor=v end); y+=rowH
        rowToggle(y,w,"TeamCheck",function() return E.TeamCheck end,function(v) E.TeamCheck=v end); y+=rowH
        rowNumber(y,w,"Distancia max",function() return E.MaxDistance end,function(v) E.MaxDistance=v end,10,100,1,100000); y+=rowH
    elseif Menu.tab=="Binds" then
        for _,name in ipairs(BIND_NAMES) do rowBind(y,w,name); y+=rowH end
        mTxFn(Menu.x+14,y+2,"clique na bind e aperte tecla/botao. ESC cancela.",C.dim,11); y+=rowH
        mTxFn(Menu.x+14,y+2,"Aim default None; nao vem com botao direito.",C.dim,11); y+=rowH
    elseif Menu.tab=="AutoJB" then
        local J=Settings.AutoJB
        mTxFn(Menu.x+14,y+5,"[AUTO JB] generico; nao verificado RIVALS JB.",C.dim,11); y+=rowH
        rowToggle(y,w,"AutoJB",function() return J.Enabled end,function(v) J.Enabled=v end); y+=rowH
        rowToggle(y,w,"RequireGround",function() return J.RequireGround end,function(v) J.RequireGround=v end); y+=rowH
        rowToggle(y,w,"UseKeyInject",function() return J.UseKeyInject end,function(v) J.UseKeyInject=v end); y+=rowH
        rowNumber(y,w,"Delay",function() return J.Delay end,function(v) J.Delay=v end,0.01,0.1,0,5); y+=rowH
        rowNumber(y,w,"MaxRate",function() return J.MaxRate end,function(v) J.MaxRate=v end,0.1,1,0.1,60); y+=rowH
        rowCycle(y,w,"JumpKey",function() return J.JumpKey end,function(v) J.JumpKey=v end,{"Space","LeftShift","C","F","V","X"}); y+=rowH
    elseif Menu.tab=="Config" then
        mSqFn(Menu.x+8,y,w-16,rowH-4,C.save,true); mTxFn(Menu.x+14,y+5,"Salvar config",C.text,13); hit(Menu.x+8,y,w-16,rowH-4,saveConfig); y+=rowH
        mSqFn(Menu.x+8,y,w-16,rowH-4,C.btn,true); mTxFn(Menu.x+14,y+5,"Resetar padrao",C.text,13)
        hit(Menu.x+8,y,w-16,rowH-4,function() merge(Settings,clone(SavedDefaults)); clearLock() end); y+=rowH
        mTxFn(Menu.x+14,y+4,"Arquivo: "..CONFIG_PATH,C.dim,11); y+=rowH
        mTxFn(Menu.x+14,y+4,"Menu: "..tostring(Settings.Binds.Menu),C.dim,11); y+=rowH
        mTxFn(Menu.x+14,y+4,"Aim hold: "..tostring(Settings.Binds.Aim),C.dim,11); y+=rowH
    end
    return y
end

local function renderMenu()
    if not HAS_DRAWING then return end
    mSqN,mTxN,hits=0,0,{}
    if Menu.open then
        if Menu.drag then local m=mouse(); Menu.x=m.X-Menu.dragX; Menu.y=m.Y-Menu.dragY end
        local w=Menu.w; local hh=30; local th=24; local close=Menu.x+w-26
        mSqFn(Menu.x,Menu.y,w,hh,C.header,true); mSqFn(Menu.x+1,Menu.y+hh-2,w-2,2,C.accent,true)
        mTxFn(Menu.x+12,Menu.y+8,HUB_NAME,C.accent,15); mTxFn(Menu.x+98,Menu.y+9,Settings.Menu.Subtitle,C.dim,12)
        mSqFn(close,Menu.y+5,20,20,C.btn,true); mTxFn(close+10,Menu.y+8,"x",C.white,13,true); hit(close,Menu.y+5,20,20,function() Menu.open=false end)
        hit(Menu.x,Menu.y,w-28,hh,function() Menu.drag=true; local m=mouse(); Menu.dragX=m.X-Menu.x; Menu.dragY=m.Y-Menu.y end)
        local ty=Menu.y+hh; local tabW=w/#TABS; mSqFn(Menu.x,ty,w,th,C.bg,true)
        for i,name in ipairs(TABS) do
            local tx=Menu.x+(i-1)*tabW; local active=Menu.tab==name
            if active then mSqFn(tx,ty+th-2,tabW,2,C.accent,true) end
            mTxFn(tx+tabW/2,ty+6,name,active and C.accent or C.dim,11,true); hit(tx,ty,tabW,th,function() Menu.tab=name end)
        end
        local endY=renderTab(ty+th+6,w); mSqFn(Menu.x,Menu.y,w,(endY-Menu.y)+6,C.accent,false,1)
    end
    for i=mSqN+1,#mSq do mSq[i].Visible=false end
    for i=mTxN+1,#mTx do mTx[i].Visible=false end
end

RunService:BindToRenderStep("siem_hub_menu",Enum.RenderPriority.Camera.Value+4,renderMenu)

-- ============================== input ========================================
UserInputService.InputBegan:Connect(function(input,_processed)
    if capture ~= nil then
        if input.UserInputType==Enum.UserInputType.Keyboard and input.KeyCode==Enum.KeyCode.Escape then capture=nil; return end
        local name=keyName(input); if name~=nil and name~="" then Settings.Binds[capture]=name end; capture=nil; return
    end
    if isBound(input,"Menu") then Menu.open=not Menu.open; return end
    if isBound(input,"ToggleAimAssist") then Settings.Aim.Enabled=not Settings.Aim.Enabled; return end
    if isBound(input,"ToggleESP") then Settings.ESP.Enabled=not Settings.ESP.Enabled; return end
    if isBound(input,"ToggleAutoJB") then Settings.AutoJB.Enabled=not Settings.AutoJB.Enabled; return end
    if isBound(input,"ClearLock") then clearLock(); return end
    if isBound(input,"Save") then saveConfig(); return end
    if Settings.Aim.Mode=="Toggle" and not Menu.open and isBound(input,"ToggleAim") then aimToggled=not aimToggled end
    if Menu.open and input.UserInputType==Enum.UserInputType.MouseButton1 then
        local m=mouse(); for _,h in ipairs(hits) do if inside(m.X,m.Y,h) then h.fn(); break end end
    end
end)
UserInputService.InputEnded:Connect(function(input,_processed)
    if input.UserInputType==Enum.UserInputType.MouseButton1 then Menu.drag=false end
end)
