--[[---------------------------------------------------------------------------
    ForeverForge - UI/Window.lua

    The suite's one window shell (W:Window), and its title bar on its own
    (W:TitleBar) for a window that builds the rest itself (the bag window).

    Every window gets a dedicated title bar across its top: the title (an
    optional icon or portrait on its left) and the close X on its right. The
    X always sits in that bar, so it can never cover the window's content or
    its buttons. What the bar is depends on the skin:

      ForeverForge, Starship, Aurora   a slim header band (28px) in the
                                       skin's colours; header buttons in it
      WoW Forever                      the metal title strip (title centred,
                                       red X in its corner); the strip is
                                       too slim for buttons, so the icon,
                                       subtitle and header buttons go in a
                                       toolbar row under it
      WoW Classic                      the title band (24px) with the gold
                                       title banner over the top edge (or the
                                       title in the band: opts.banner =
                                       false); icon and subtitle left of the
                                       banner, header buttons right of it

    Header buttons (SETTINGS, WOW UI, mode buttons) are added with
    window:AddHeaderButton and line up right to left, left of the X. The ones
    that don't fit go in the toolbar row under the bar, right-aligned, in the
    same order - never under the X.

    The window: dragged by its title bar (and toolbar; the body too with
    opts.dragBody), its position kept in the caller's own saved format,
    clamped to the screen, scaled live by a setting, closed by Escape, and
    optionally sized by a grip in its corner.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M, W = F.Media, F.Widgets

local unpackColor = M.unpackColor

local FORGE_BAR_H = 28      -- the forge-family title bar
local TOOLBAR_H = 30        -- the row under it
local GAP = 6               -- between header buttons
local CLASSIC_Y = -14       -- WoW Classic: the band's middle (under the border)

local windowCount = 0

--- "forge" (a header band), "classic" (the classic title band) or "metal"
--- (WoW Forever's title strip).
local function barMode()
    if not M:IsBlizzard() then return "forge" end
    if M:IsClassic() then return "classic" end
    return "metal"
end

local function resolveStore(s)
    if type(s) == "string" then return F.Config and F.Config:GetStore(s) end
    return s
end

---------------------------------------------------------------- Stacking
-- Our windows sit at HIGH, over Blizzard's (MEDIUM), so a spellbook opened
-- beside the settings window hid behind it (Walord 10-17). Now they stack
-- the way desktop windows do: opening or clicking a Blizzard window that
-- overlaps one of ours sends ours behind it; clicking ours, or carrying a
-- spell or an item over it, brings it back to the front.
local Stack = { windows = {}, back = {}, owner = {} }
W.Stack = Stack

local function screenRect(fr)
    local l, b, w, h = fr:GetRect()
    if not (l and b and w and h) then return nil end
    local k = fr:GetEffectiveScale() or 1
    return l * k, b * k, (l + w) * k, (b + h) * k
end

function Stack.Overlaps(a, b)
    local al, ab, ar, at = screenRect(a)
    local bl, bb, br, bt = screenRect(b)
    if not (al and bl) then return false end
    return al < br and bl < ar and ab < bt and bb < at
end

local function free(f)
    return not (InCombatLockdown() and f.IsProtected and f:IsProtected())
end

-- Drawers and other pieces parented to UIParent go with their window.
local function moveFollowers(f, strata)
    local base = f:GetFrameLevel()
    for _, fo in ipairs(f.ffFollowers or {}) do
        fo:SetFrameStrata(strata == "MEDIUM" and "MEDIUM" or (fo.ffStrata or strata))
        fo:SetFrameLevel(math.max(1, base + (fo.ffLevelOffset or 0)))
    end
end

--- back = true: behind Blizzard's windows (MEDIUM); false: its own strata,
--- raised to the front.
function Stack.Send(f, back, under)
    back = back and true or false
    if (Stack.back[f] or false) == back or not free(f) then return end
    Stack.back[f] = back or nil
    local strata = back and "MEDIUM" or (f.ffStrata or "HIGH")
    f:SetFrameStrata(strata)
    if back then
        if under and f:GetFrameLevel() >= (under:GetFrameLevel() or 0) and f.Lower then f:Lower() end
    elseif f.Raise then
        f:Raise()
    end
    moveFollowers(f, strata)
    Stack.Watch()
end

--- A Blizzard window came up (or was clicked): ours that it overlaps go
--- behind it.
function Stack.Behind(panel)
    if not (panel and panel.IsShown and panel:IsShown()) or Stack.windows[panel] then return end
    for f in pairs(Stack.windows) do
        if f:IsShown() and Stack.Overlaps(f, panel) then Stack.Send(f, true, panel) end
    end
end

function Stack.Follow(f, fo)
    if not (f and fo and Stack.windows[f]) then return end
    f.ffFollowers = f.ffFollowers or {}
    table.insert(f.ffFollowers, fo)
    fo.ffStrata = fo:GetFrameStrata()
    fo.ffLevelOffset = (fo:GetFrameLevel() or 0) - (f:GetFrameLevel() or 0)
    Stack.owner[fo] = f
end

local driver
local function topOf(fr)
    local guard = 0
    while fr and fr.GetParent and guard < 60 do
        if fr.IsForbidden and fr:IsForbidden() then return nil end
        local p = fr:GetParent()
        if p == nil or p == UIParent then return fr end
        fr, guard = p, guard + 1
    end
    return nil
end

local LOW_STRATA = { BACKGROUND = true, LOW = true, MEDIUM = true }

-- A window, not the action bars or the minimap: one of Blizzard's panels,
-- or a top-level frame you can move (bags, other addons' windows).
local function isWindow(fr)
    local name = fr.GetName and fr:GetName()
    if name and type(UIPanelWindows) == "table" and UIPanelWindows[name] then return true end
    return fr.IsToplevel and fr:IsToplevel() and fr.IsMovable and fr:IsMovable() or false
end

function Stack.OnMouseDown()
    local focus = GetMouseFoci and (GetMouseFoci() or {})[1]
    if not focus and GetMouseFocus then focus = GetMouseFocus() end
    local top = topOf(focus)
    if not top then return end
    local mine = Stack.windows[top] and top or Stack.owner[top]
    if mine then
        Stack.Send(mine, false)
    elseif LOW_STRATA[top:GetFrameStrata() or ""] and isWindow(top) then
        Stack.Behind(top)
    end
end

-- Carrying a spell or an item: whichever of ours the mouse is over comes
-- to the front, so the drop lands where it's aimed.
local acc = 0
local function holding() return GetCursorInfo and GetCursorInfo() ~= nil end
local function carry(_, dt)
    acc = acc + (dt or 0)
    if acc < 0.05 then return end
    acc = 0
    if not (holding() and next(Stack.back)) then driver:SetScript("OnUpdate", nil) return end
    for f in pairs(Stack.back) do
        if f:IsShown() and f:IsMouseOver() then Stack.Send(f, false) end
    end
end

function Stack.Watch()
    if not driver then return end
    if holding() and next(Stack.back) then
        driver:SetScript("OnUpdate", carry)
    else
        driver:SetScript("OnUpdate", nil)
    end
end

function Stack.Add(f)
    Stack.windows[f] = true
    f.ffStrata = f:GetFrameStrata()
    -- Opened: in front. Closed: next time it opens in front again.
    f:HookScript("OnShow", function(self) Stack.Send(self, false) end)
    f:HookScript("OnHide", function(self) Stack.Send(self, false) end)
    if driver then return end
    driver = F.NewFrame("Frame", nil, UIParent)
    driver:RegisterEvent("CURSOR_CHANGED")
    pcall(driver.RegisterEvent, driver, "GLOBAL_MOUSE_DOWN")
    driver:SetScript("OnEvent", function(_, event)
        if event == "GLOBAL_MOUSE_DOWN" then Stack.OnMouseDown() else Stack.Watch() end
    end)
    if type(ShowUIPanel) == "function" then
        -- After the panel manager has placed it.
        hooksecurefunc("ShowUIPanel", function(panel)
            C_Timer.After(0, function() Stack.Behind(panel) end)
        end)
    end
end

---------------------------------------------------------------- Escape
-- Escape closes our windows WITHOUT the game's UISpecialFrames list.
--
-- Why not that list: when you press Escape (or the game menu opens),
-- Blizzard's CloseSpecialWindows walks it and reads each name as a global.
-- Reading one of ours marks that pass as ForeverForge's, and what it
-- touches after - the panel manager - carried it on to the next window
-- the game opened. The bank's tab (BankPanel.bankType) was then set as
-- ForeverForge's, and every bag item you used after (learn a recipe, put
-- a lure on) was blocked with "ForeverForge has been blocked from an
-- action only available to the Blizzard UI" until a /reload (Kerwyn's
-- taint logs, 11-18 and 11-20).
--
-- Instead one invisible frame of ours sees the keyboard and passes every
-- key on to the game. Escape with one of our windows open closes the top
-- one, and (out of a fight) stops there, so the game menu doesn't open
-- too. Nothing of Blizzard's runs.
--
-- In a fight the game won't let an addon stop a key, so Escape closes
-- our top window AND goes on to the game (which may close its own window
-- or open the game menu, as it would without us). Windows the game
-- protects in a fight are left open then.
--
-- Escape is left to the game while you cast, channel or aim a spell
-- (Escape stops those first), and while the game menu or one of the
-- game's confirm boxes is up.
local Esc = { list = {}, opts = {}, order = 0, stamp = {}, hooked = {} }
F.EscClose = Esc   -- (tests)

local STRATA_RANK = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6,
    FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }

local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

-- A list entry is a frame, or the global name of one made later.
local function resolve(entry)
    if type(entry) == "string" then return _G[entry] end
    return entry
end

-- Shown last = on top among equals.
local function hookShown(f)
    if Esc.hooked[f] or not f.HookScript then return end
    Esc.hooked[f] = true
    f:HookScript("OnShow", function(self)
        Esc.order = Esc.order + 1
        Esc.stamp[self] = Esc.order
    end)
end

--- The game is using Escape itself: a cast, a channel, a spell waiting
--- for a target, the game menu, one of its confirm boxes.
function Esc.GameWantsIt()
    if SpellIsTargeting and SpellIsTargeting() then return true end
    if UnitCastingInfo and UnitCastingInfo("player") then return true end
    if UnitChannelInfo and UnitChannelInfo("player") then return true end
    local menu = _G.GameMenuFrame
    if menu and menu.IsShown and menu:IsShown() then return true end
    for i = 1, 4 do
        local p = _G["StaticPopup" .. i]
        if p and p.IsShown and p:IsShown() then return true end
    end
    return false
end

--- Our window that Escape closes now - the one on top (strata, then frame
--- level, then the one shown last) - and its opts; nil if none is open.
function Esc.Top()
    local best, bo, bs, bl, bt
    for i, entry in ipairs(Esc.list) do
        local f, o = resolve(entry), Esc.opts[i]
        if f and f.IsVisible and f:IsVisible() and not (o.enabled and not o.enabled(f))
            and not (inCombat() and f.IsProtected and f:IsProtected()) then
            hookShown(f)
            local s = STRATA_RANK[f.GetFrameStrata and f:GetFrameStrata() or "MEDIUM"] or 3
            local l = f.GetFrameLevel and f:GetFrameLevel() or 0
            local t = (Esc.stamp[f] or 0) * 10000 + i
            if not best or s > bs or (s == bs and (l > bl or (l == bl and t > bt))) then
                best, bo, bs, bl, bt = f, o, s, l, t
            end
        end
    end
    return best, bo
end

local catcher, ready

-- Keys go on to the game again. In a fight the game won't let us change
-- that: then the catcher steps aside (hidden, it sees no keys) until the
-- fight is over - it must never sit on your keys in combat.
local function passKeys()
    if not catcher then return end
    if inCombat() then
        if Esc.holding then catcher:Hide() end
        return
    end
    catcher:SetPropagateKeyboardInput(true)
    Esc.holding = false
end

--- A key went down (the catcher's OnKeyDown). Returns true if Escape
--- closed one of our windows.
function Esc.OnKey(key)
    if key ~= "ESCAPE" or Esc.GameWantsIt() then passKeys() return false end
    local f, o = Esc.Top()
    if not f then passKeys() return false end
    if not inCombat() and catcher then
        -- This Escape is ours: the game doesn't see it (no game menu).
        catcher:SetPropagateKeyboardInput(false)
        Esc.holding = true
        C_Timer.After(0, passKeys)
    end
    -- In a fight the key goes on to the game as well.
    local ok = pcall(function() if o and o.close then o.close(f) else f:Hide() end end)
    return ok
end

-- Made and switched on out of a fight only (keyboard pass-through can't be
-- changed in one): it passes keys on before it is ever shown.
local function wake()
    if inCombat() then return end   -- PLAYER_REGEN_ENABLED tries again
    if not catcher then
        catcher = F.NewFrame("Frame", "ForeverForgeEscapeKeys", UIParent)
        catcher:Hide()
        catcher:SetFrameStrata("BACKGROUND")
        catcher:SetFrameLevel(1)
        catcher:SetSize(1, 1)
        catcher:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
        catcher:EnableMouse(false)
        catcher:SetScript("OnKeyDown", function(_, key) Esc.OnKey(key) end)
        Esc.catcher = catcher
    end
    if not catcher.SetPropagateKeyboardInput then return end   -- a client without it: Escape is the game's
    if not ready then
        catcher:EnableKeyboard(true)
        ready = true
    end
    catcher:SetPropagateKeyboardInput(true)
    Esc.holding = false
    catcher:Show()
end

local escEvents = F.NewFrame("Frame", nil, UIParent)
escEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
escEvents:RegisterEvent("PLAYER_REGEN_DISABLED")
escEvents:SetScript("OnEvent", function(_, event)
    if #Esc.list == 0 then return end
    if event == "PLAYER_REGEN_DISABLED" then
        -- Just before the fight locks things: every key goes on to the game.
        passKeys()
    else
        wake()
    end
end)

--- Escape closes `frame` - a frame of ours, or the global name of one made
--- later. opts: enabled(frame) -> false leaves it open (a setting);
--- close(frame) instead of frame:Hide(). Again with the same frame:
--- replaces its opts. This is the suite's only way to close on Escape:
--- never put a frame in UISpecialFrames.
function F.CloseOnEscape(frame, opts)
    if not frame then return false end
    opts = opts or {}
    local f = resolve(frame)
    for i, entry in ipairs(Esc.list) do
        if entry == frame or (f ~= nil and resolve(entry) == f) then
            Esc.opts[i] = opts
            return true
        end
    end
    Esc.list[#Esc.list + 1] = frame
    Esc.opts[#Esc.list] = opts
    if f then hookShown(f) end
    wake()
    return true
end

--- Is this frame (or its name) on the Escape list?
function F.ClosesOnEscape(frame)
    local f = resolve(frame)
    for _, entry in ipairs(Esc.list) do
        if entry == frame or (f ~= nil and resolve(entry) == f) then return true end
    end
    return false
end

------------------------------------------------------------- Title bar

--- Build the title bar (and the toolbar row under it) onto `f`, a frame
--- that already has its window panel (M:CreatePanel(f, "window")).
---
--- opts: title, subtitle, icon (see f:SetIcon), iconSize, portrait (a ring
---   round the icon, for an NPC's face), titleHeight (forge family, 28),
---   banner (WoW Classic: false puts the title in the band), toolbar (true
---   or a height: the toolbar row always shows; 30), onClose(f) (the X;
---   default f:Hide()), onDragStart(f) / onDragStop(f) (default: move it).
---
--- Adds to f: f.titleBar (also f.header), f.toolbar, f.close, f.title,
--- f.sub (also f.subtitle), f.icon, f.headerButtons, and the methods
--- SetTitle, SetSubtitle, SetIcon, AddHeaderButton, AddToolbarItem,
--- SetToolbarShown, LayoutTitleBar, TitleBarHeight, ToolbarShown, Close.
--- Returns the bar.
function W:TitleBar(f, opts)
    opts = opts or {}
    local mode = barMode()
    local m = M.metrics
    local outset = (mode == "forge") and 0 or (m.outset or 0)
    local barH = (mode == "forge") and (opts.titleHeight or FORGE_BAR_H) or m.t
    local cy = (mode == "classic") and CLASSIC_Y or -math.floor(barH / 2 + 0.5)
    local insL = (mode == "forge") and 0 or m.l
    local insR = (mode == "forge") and 0 or m.r
    local toolH = (type(opts.toolbar) == "number" and opts.toolbar) or opts.toolbarHeight or TOOLBAR_H
    local banner = (mode == "classic") and opts.banner ~= false

    -- The bar: the band itself, plus (Blizzard skins) the art that stands
    -- above the frame's top edge, so all of it drags the window.
    local bar = F.NewFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, outset)
    bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, outset)
    bar:SetHeight(outset + barH)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    f.titleBar, f.header = bar, bar
    if mode == "forge" then
        M:CreatePanel(bar, "header")
        local line = bar:CreateTexture(nil, "BORDER")
        line:SetTexture(M.texture.blank)
        line:SetVertexColor(unpackColor(M.color.divider))
        line:SetHeight(1)
        line:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 1, 0)
        line:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -1, 0)
        bar.line = line
        M:TitleBarEffects(f, bar)
    elseif mode == "classic" then
        -- A faint line closes the band off from the window under it.
        local line = bar:CreateTexture(nil, "BORDER")
        line:SetTexture(M.texture.blank)
        local c = M.color.divider
        line:SetVertexColor(c[1], c[2], c[3], 0.6)
        line:SetHeight(1)
        line:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", m.l + 2, 0)
        line:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -(m.r + 2), 0)
        bar.line = line
    end

    -- The toolbar row under the bar: overflow header buttons (WoW Forever:
    -- all of them, with the icon and subtitle) and the caller's own items.
    -- (Placed once the X is seated: see clearH.)
    local tb = F.NewFrame("Frame", nil, f)
    tb:SetHeight(toolH)
    tb:EnableMouse(true)
    tb:RegisterForDrag("LeftButton")
    local tbLine = tb:CreateTexture(nil, "BORDER")
    tbLine:SetTexture(M.texture.blank)
    tbLine:SetVertexColor(unpackColor(M.color.divider))
    tbLine:SetHeight(1)
    tbLine:SetPoint("BOTTOMLEFT", tb, "BOTTOMLEFT", 0, 0)
    tbLine:SetPoint("BOTTOMRIGHT", tb, "BOTTOMRIGHT", 0, 0)
    tb:Hide()
    f.toolbar = tb

    local function dragStart()
        if opts.onDragStart then return opts.onDragStart(f) end
        if f:IsMovable() then f:StartMoving() end
    end
    local function dragStop()
        if opts.onDragStop then return opts.onDragStop(f) end
        f:StopMovingOrSizing()
        if f.SetUserPlaced and f:IsMovable() then pcall(f.SetUserPlaced, f, false) end
    end
    for _, h in ipairs({ bar, tb }) do
        h:SetScript("OnDragStart", dragStart)
        h:SetScript("OnDragStop", dragStop)
    end

    -- Icon (or portrait): in the bar; WoW Forever: in the toolbar.
    local iconHost = (mode == "metal") and tb or bar
    local iconSize = opts.iconSize
        or (mode == "forge" and (barH - 8)) or (mode == "classic" and 18) or (toolH - 6)
    local ring
    if opts.portrait then
        ring = iconHost:CreateTexture(nil, "ARTWORK", nil, 1)
        ring:SetTexture(M.texture.circle)
        ring:SetVertexColor(unpackColor(M.color.border))
        ring:SetSize(iconSize, iconSize)
        ring:Hide()
        iconSize = iconSize - 4
    end
    local icon = iconHost:CreateTexture(nil, "ARTWORK", nil, 2)
    icon:SetSize(iconSize, iconSize)
    icon:Hide()
    f.icon, f.portraitRing = icon, ring

    -- Title.
    local title
    if mode == "metal" then
        title = M:WindowTitle(f, opts.title or "")
    elseif banner then
        title = M:ClassicTitle(f, opts.title or "")
    elseif mode == "classic" then
        title = M:Label(bar, opts.title or "", "display", 12, M.color.title)
    else
        title = M:Label(bar, opts.title or "", "display", 14, M.color.textBright)
    end
    title:SetWordWrap(false)
    f.title = title
    local titleInBar = not (mode == "metal" or banner)
    if titleInBar then title:SetJustifyH("LEFT") end

    -- Subtitle: after the title (forge), left of the banner (classic), in
    -- the toolbar (WoW Forever).
    local sub
    if mode == "metal" then
        sub = M:Label(tb, "", "body", 12, M.color.textMuted)
    else
        sub = M:Label(bar, "", "body", 11, M.color.textDim)
    end
    sub:SetJustifyH("LEFT")
    sub:SetWordWrap(false)
    sub:SetText(opts.subtitle or "")
    f.sub, f.subtitle = sub, sub

    -- Close X: in the bar; Blizzard skins seat it where the game does.
    local close = W:CloseButton(bar)
    if mode == "forge" then
        local s = barH - 6
        close:SetSize(s, s)
        local inset = math.max(5, math.floor((M.radius.window or 12) * 0.45))
        close:SetPoint("RIGHT", f, "TOPRIGHT", -inset, cy)
        close.fgRightInset = inset
    else
        W:DockClose(close, f)
        if (close:GetNumPoints() or 0) == 0 then
            -- The skin's panel art failed to build (nothing to dock to):
            -- seat it like the header band's X.
            close:SetSize(18, 18)
            close:SetPoint("RIGHT", f, "TOPRIGHT", -(insR + 4), cy)
        end
    end
    close:SetScript("OnClick", function() f:Close() end)
    f.close = close

    -- How far down the title bar reaches: the band, or (Blizzard skins)
    -- the bottom of the docked X when that hangs lower (WoW Forever's red
    -- X reaches past the 13px strip, WoW Classic's gold X past the band),
    -- so the toolbar and the content always start under the X.
    local clearH = barH
    if mode ~= "forge" then
        local point, rel, relPoint, _, y = close:GetPoint(1)
        if point and rel == f and relPoint and relPoint:find("TOP") then
            local h = close:GetHeight() or 0
            local bottom
            if point:find("TOP") then
                bottom = -y + h
            elseif point:find("BOTTOM") then
                bottom = -y
            else
                bottom = -y + h / 2
            end
            clearH = math.max(barH, math.ceil(bottom))
        end
    end
    bar:SetHeight(outset + clearH)
    tb:SetPoint("TOPLEFT", f, "TOPLEFT", insL, -clearH)
    tb:SetPoint("TOPRIGHT", f, "TOPRIGHT", -insR, -clearH)

    function f:Close()
        if opts.onClose then opts.onClose(self) else self:Hide() end
    end

    local headerButtons, toolItems = {}, {}
    f.headerButtons = headerButtons
    local forceToolbar = opts.toolbar and true or false
    local onToolbarChanged   -- set by W:Window (the content moves)

    -- Where the close X's left edge is, from the frame's right edge.
    local function closeReserve()
        if mode == "forge" then return (close.fgRightInset or 6) + (close:GetWidth() or 22) + GAP end
        local d = close.fgDock
        if d then return -d[2] + d[1] + GAP end
        return 26 + GAP
    end

    -- The banner's half width (WoW Classic), 0 without one.
    local function bannerHalf()
        if not banner then return 0 end
        local b = f.fgTitleBanner
        return ((b and b:GetWidth()) or 150) / 2
    end

    -- The made header buttons' height in the bar: 18 in WoW Classic's
    -- band, 22 in the header band (less in a slimmer one).
    local function headerButtonH()
        if mode == "classic" then return 18 end
        return math.max(12, math.min(22, barH - 6))
    end

    -- A text the game hands back as a secret value (Melkor 11-23: x118 in
    -- a fight - "attempt to compare a secret string") can't be compared or
    -- measured from our code: it counts as no width.
    -- Is there text? A secret one counts as some (it can't be compared).
    local function hasText(t)
        if issecretvalue and issecretvalue(t) then return true end
        return t ~= nil and t ~= ""
    end

    local function strW(fs)
        local t = fs:GetText()
        if issecretvalue and issecretvalue(t) then return 0 end
        if not t or t == "" then return 0 end
        local w = fs:GetStringWidth()
        if issecretvalue and issecretvalue(w) then return 0 end
        return math.ceil(tonumber(w) or 0)
    end

    local function doLayout()
        local width = f:GetWidth() or 0
        local hasIcon = icon:IsShown()
        local btnH = headerButtonH()

        -- Left side of the bar: icon, then (title in the bar) the title.
        local leftX = (mode == "classic") and (m.l + 4) or 10
        if hasIcon and iconHost == bar then
            icon:ClearAllPoints()
            icon:SetPoint("LEFT", f, "TOPLEFT", leftX + (ring and 2 or 0), cy)
            if ring then ring:ClearAllPoints() ring:SetPoint("CENTER", icon, "CENTER", 0, 0) end
            leftX = leftX + (ring and (iconSize + 4) or iconSize) + 7
        elseif not hasIcon and mode == "forge" then
            leftX = 12
        end

        -- How much of the bar's right side the header buttons may use.
        local right = closeReserve()
        local room
        if mode == "metal" then
            room = -1
        elseif banner then
            room = width / 2 - bannerHalf() - GAP - right
        else
            room = width - right - leftX - math.min(strW(title), 120) - 12
        end

        local x, used, overflow = right, 0, false
        local inTool = {}
        for _, b in ipairs(headerButtons) do
            if b:IsShown() then
                local w = b:GetWidth() or 0
                -- A seated control too tall for the bar would hang into
                -- the content: it goes to the toolbar.
                local h = b.fgOwnHeight and btnH or (b:GetHeight() or 0)
                if not overflow and used + w <= room and -cy + h / 2 <= clearH + 0.01 then
                    if b:GetParent() ~= bar then b:SetParent(bar) end
                    if b.fgOwnHeight then b:SetHeight(btnH) end
                    b:ClearAllPoints()
                    b:SetPoint("RIGHT", f, "TOPRIGHT", -x, cy)
                    x = x + w + GAP
                    used = used + w + GAP
                else
                    overflow = true
                    inTool[#inTool + 1] = b
                end
            end
        end
        local barLeftEdge = width - x + GAP   -- left edge of the leftmost bar button (or the X)

        -- Title and subtitle in the bar.
        if titleInBar then
            local avail = math.max(0, barLeftEdge - GAP - 2 - leftX)
            local tw = math.min(strW(title), avail)
            title:ClearAllPoints()
            title:SetPoint("LEFT", f, "TOPLEFT", leftX, cy)
            title:SetWidth(math.max(1, tw))
            if iconHost == bar then
                local subRoom = avail - tw - 8
                local text = sub:GetText()
                sub:ClearAllPoints()
                sub:SetPoint("LEFT", title, "RIGHT", 8, -1)
                sub:SetWidth(math.max(1, subRoom))
                sub:SetShown(hasText(text) and subRoom >= 30)
            end
        elseif banner then
            -- Icon and subtitle left of the banner.
            local subRoom = width / 2 - bannerHalf() - GAP - leftX
            local text = sub:GetText()
            sub:ClearAllPoints()
            sub:SetPoint("LEFT", f, "TOPLEFT", leftX, cy)
            sub:SetWidth(math.max(1, subRoom))
            sub:SetShown(hasText(text) and subRoom >= 30)
        end

        -- The toolbar: right-aligned overflow buttons; on its left the
        -- icon and subtitle (WoW Forever) and the caller's items.
        -- f.fgToolbarTop (a number): the toolbar is two rows and all of
        -- this sits in the top one, that tall; the caller fills the second
        -- (Bags: its search box, when the window is too narrow for one row).
        local top = tonumber(f.fgToolbarTop)
        local function seat(frame, side, x)
            if top then
                frame:SetPoint(side, tb, "TOP" .. side, x, -top / 2)
            else
                frame:SetPoint(side, tb, side, x, 0)
            end
        end
        local tx = GAP
        for _, b in ipairs(inTool) do
            if b:GetParent() ~= tb then b:SetParent(tb) end
            if b.fgOwnHeight then b:SetHeight(22) end
            b:ClearAllPoints()
            seat(b, "RIGHT", -tx)
            tx = tx + (b:GetWidth() or 0) + GAP
        end
        local lx = (mode == "metal") and 8 or GAP
        if hasIcon and iconHost == tb then
            icon:ClearAllPoints()
            seat(icon, "LEFT", lx + (ring and 2 or 0))
            if ring then ring:ClearAllPoints() ring:SetPoint("CENTER", icon, "CENTER", 0, 0) end
            lx = lx + (ring and (iconSize + 4) or iconSize) + 8
        end
        local shownItems = 0
        for _, it in ipairs(toolItems) do
            if it.frame:IsShown() then
                it.frame:ClearAllPoints()
                seat(it.frame, "LEFT", lx)
                lx = lx + (it.frame:GetWidth() or 0) + (it.gap or GAP)
                shownItems = shownItems + 1
            end
        end
        local subText = sub:GetText()
        local hasSub = hasText(subText)
        if mode == "metal" then
            local subRoom = (width - insL - insR) - tx - lx
            sub:ClearAllPoints()
            seat(sub, "LEFT", lx)
            sub:SetWidth(math.max(1, subRoom))
            sub:SetShown(hasSub and subRoom >= 30)
        end

        local want = forceToolbar or #inTool > 0 or shownItems > 0
            or (mode == "metal" and (hasIcon or hasSub))
        if want ~= tb:IsShown() then
            tb:SetShown(want)
            if onToolbarChanged then onToolbarChanged() end
        end
    end

    -- Moving buttons between the bar and the toolbar shows and hides
    -- them, which asks for a layout again: one at a time.
    local laying = false
    local function layout()
        if laying then return end
        laying = true
        local ok, err = pcall(doLayout)
        laying = false
        if not ok then geterrorhandler()(err) end
    end

    -- A control's Show / Hide / SetShown lays the bar out again. (Its
    -- OnShow would not do: it doesn't fire while its row is hidden - a
    -- toolbar item shown again on a hidden toolbar.) Hooks on the control
    -- itself, nothing of the game's.
    local function watchShown(frame)
        if frame.fgTitleBarWatched then return end
        frame.fgTitleBarWatched = true
        hooksecurefunc(frame, "Show", layout)
        hooksecurefunc(frame, "Hide", layout)
        hooksecurefunc(frame, "SetShown", layout)
    end

    --- The title text (Blizzard skins: in the strip / on the banner).
    function f:SetTitle(text)
        if mode == "metal" then
            M:WindowTitle(self, text or "")
        elseif banner then
            M:ClassicTitle(self, text or "")
        else
            title:SetText(text or "")
        end
        layout()
    end

    --- A second, dimmer line of text: what the window shows right now.
    function f:SetSubtitle(text)
        sub:SetText(text or "")
        layout()
    end

    --- The icon slot. `v`: a texture path or file id; { atlas = name };
    --- { unit = "npc" } (that unit's portrait, SetPortraitTexture); or
    --- nil / false to hide it. `coords` = optional texcoords {l, r, t, b}.
    function f:SetIcon(v, coords)
        if not v then
            icon:Hide()
            if ring then ring:Hide() end
            layout()
            return
        end
        if type(v) == "table" and v.unit then
            if SetPortraitTexture then pcall(SetPortraitTexture, icon, v.unit) end
        elseif type(v) == "table" and v.atlas then
            icon:SetAtlas(v.atlas, false)
        else
            icon:SetTexture(v)
        end
        if coords then
            icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
        elseif type(v) ~= "table" or not v.atlas then
            icon:SetTexCoord(0, 1, 0, 1)
        end
        icon:Show()
        if ring then ring:Show() end
        layout()
    end

    --- A button in the title bar, left of the X (right to left in the
    --- order added); in the toolbar row when the bar has no room. Takes
    --- (text, width, onClick, tipTitle, tipBody, variant) and makes a
    --- W:Button, or (frame) to seat your own control (a toggle, a search
    --- box). Hiding or showing it closes the gap. Returns the control.
    function f:AddHeaderButton(text, width, onClick, tipTitle, tipBody, variant)
        local b
        if type(text) == "table" then
            b = text
            b:SetParent(bar)
        else
            b = W:Button(bar, text or "", variant or "ghost", width or 80, headerButtonH())
            b.fgOwnHeight = true
            if mode == "classic" and b.label then M:ApplyFont(b.label, "display", 11) end
            if onClick then b:SetScript("OnClick", onClick) end
            if tipTitle or tipBody then W.AttachTooltip(b, tipTitle, tipBody) end
        end
        headerButtons[#headerButtons + 1] = b
        watchShown(b)
        layout()
        return b
    end

    --- Put your own control on the toolbar row, left to right (tabs, a
    --- search box); the row shows while any is shown. Returns the frame.
    function f:AddToolbarItem(frame, gap)
        frame:SetParent(tb)
        toolItems[#toolItems + 1] = { frame = frame, gap = gap }
        watchShown(frame)
        layout()
        return frame
    end

    --- Keep the toolbar row showing even when empty (or let it come and go).
    function f:SetToolbarShown(on)
        forceToolbar = on and true or false
        layout()
    end

    function f:ToolbarShown() return tb:IsShown() end
    --- From the frame's top to the bottom of the title bar (Blizzard skins:
    --- or of the docked X, when that reaches lower).
    function f:TitleBarHeight() return clearH end
    f.LayoutTitleBar = layout
    -- For W:Window: told when the toolbar comes or goes.
    f.fgTitleBarChanged = function(fn) onToolbarChanged = fn end

    f:HookScript("OnShow", layout)
    f:HookScript("OnSizeChanged", layout)
    if opts.icon then f:SetIcon(opts.icon) end
    layout()
    return bar
end

---------------------------------------------------------------- Window

--- The suite's one window: W:Window(opts) returns the frame.
---
--- Frame:      name (global name; one is made up when Escape should close
---             it), parent (UIParent), width, height, strata ("HIGH"),
---             level, toplevel (true), clamp (true), movable (true)
--- Title bar:  title, subtitle, icon, iconSize, portrait, titleHeight,
---             banner, toolbar, onClose - see W:TitleBar
--- Content:    window.content fills the rest (inside the skin's border);
---             padding = extra inset all round (0)
--- Position:   saved in the caller's own format (posFormat):
---               "topleft" (default)  { x, y }: the top-left corner from the
---                   screen's top-left, in screen units (Training, Macros,
---                   the shop window)
---               "center"  { x, y }: the centre from the screen's centre, in
---                   screen units (Auction)
---               "point"   { point, relPoint, x, y, scale }: the anchor as
---                   the game gives it, at the scale it was saved at
---                   (settings window, LFG board)
---             where: store (a settings store, or a module key) + key -
---               "topleft" / "center" keep key.x and key.y, "point" keeps
---               key.point, key.relPoint, key.x, key.y, key.scale - or
---               getPos() -> table|nil and setPos(table|nil) for any other
---               place (merge it into your own table there).
---             defaultPos: { x, y } ("topleft" / "center") or { point,
---               relPoint, x, y }; none: centred, a little high
--- Scale:      scale = a number, a function, or an F.Scale.Follow spec (live);
---             or scaleKey (+ scaleModule, default the store's module;
---             scalePreset "window"; scaleMultiplier fn) for a module's own
---             slider. None: 1.
--- Size:       resizable, minWidth, minHeight, maxWidth, maxHeight; the size
---             is kept as key.w / key.h with a store, or getSize() -> w, h
---             and setSize(w, h). gripTip.
--- Behaviour:  escClose (true: Escape hides it, F.CloseOnEscape - without
---             onClose; pass false to handle Escape yourself), dragBody
---             (false), onShow(f), onHide(f), onMoved(f), onResized(f)
---
--- Adds: window.content, window:ContentTop(), window:ApplyPosition(),
--- window:SavePosition(), window:ResetPosition(), window:ApplyScale(), and
--- everything W:TitleBar adds.
function W:Window(opts)
    opts = opts or {}
    local mode = barMode()
    local m = M.metrics
    local name = opts.name
    if not name and opts.escClose ~= false then
        windowCount = windowCount + 1
        name = "ForeverForgeWindow" .. windowCount
    end

    local f = F.NewFrame("Frame", name, opts.parent or UIParent)
    f:SetSize(opts.width or 600, opts.height or 420)
    f:SetFrameStrata(opts.strata or "HIGH")
    if opts.level then f:SetFrameLevel(opts.level) end
    f:SetToplevel(opts.toplevel ~= false)
    f:EnableMouse(true)
    f:SetMovable(opts.movable ~= false)
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end
    if opts.clamp ~= false then
        f:SetClampedToScreen(true)
        -- Keep the skin's art on screen too (the metal and the banner stand
        -- outside the frame).
        if f.SetClampRectInsets and mode == "metal" then
            local k = m.borderScale or 1
            f:SetClampRectInsets(-math.ceil(8 * k), math.ceil(2 * k), m.outset or 0, -math.ceil(8 * k))
        elseif f.SetClampRectInsets and mode == "classic" then
            f:SetClampRectInsets(0, 0, m.outset or 0, 0)
        end
    end
    M:CreatePanel(f, "window")
    f:Hide()

    local fmt = opts.posFormat or "topleft"
    local key = opts.key or "window"
    local function store() return resolveStore(opts.store) end

    ---------------------------------------------------------- Position

    local function readPos()
        if opts.getPos then return opts.getPos() end
        local s = store()
        if not s then return nil end
        if fmt == "point" then
            local point = s:Get(key .. ".point")
            if not point then return nil end
            return { point = point, relPoint = s:Get(key .. ".relPoint"), x = tonumber(s:Get(key .. ".x")),
                y = tonumber(s:Get(key .. ".y")), scale = tonumber(s:Get(key .. ".scale")) }
        end
        local x, y = tonumber(s:Get(key .. ".x")), tonumber(s:Get(key .. ".y"))
        if x and y then return { x = x, y = y } end
        return nil
    end

    local function writePos(pos)
        if opts.setPos then return opts.setPos(pos) end
        local s = store()
        if not s then return end
        if fmt == "point" then
            s:Set(key .. ".point", pos and pos.point or nil)
            s:Set(key .. ".relPoint", pos and pos.relPoint or nil)
            s:Set(key .. ".scale", pos and pos.scale or nil)
        end
        s:Set(key .. ".x", pos and pos.x or nil)
        s:Set(key .. ".y", pos and pos.y or nil)
    end

    function f:ApplyPosition()
        local scale = self:GetScale() or 1
        if scale <= 0 then scale = 1 end
        local pos = readPos()
        local d = opts.defaultPos
        self:ClearAllPoints()
        if fmt == "point" then
            if pos and pos.point then
                local x, y = tonumber(pos.x) or 0, tonumber(pos.y) or 0
                local saved = tonumber(pos.scale)
                if saved and saved > 0 and math.abs(saved - scale) > 0.001 then
                    x, y = x * saved / scale, y * saved / scale
                end
                self:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, x, y)
                return
            end
            if d and d[1] then
                self:SetPoint(d[1], UIParent, d[2] or d[1], d[3] or 0, d[4] or 0)
                return
            end
        else
            local x, y = pos and tonumber(pos.x), pos and tonumber(pos.y)
            if not (x and y) and d then x, y = tonumber(d[1]), tonumber(d[2]) end
            if x and y then
                local point = (fmt == "center") and "CENTER" or "TOPLEFT"
                self:SetPoint(point, UIParent, point, x / scale, y / scale)
                return
            end
        end
        self:SetPoint("CENTER", UIParent, "CENTER", 0, 40 / scale)
    end

    function f:SavePosition()
        local scale = self:GetScale() or 1
        if fmt == "point" then
            local point, _, relPoint, x, y = self:GetPoint()
            if not point then return end
            writePos({ point = point, relPoint = relPoint, x = x, y = y, scale = scale })
            return
        end
        if fmt == "center" then
            local cx, cy = self:GetCenter()
            local ux, uy = UIParent:GetCenter()
            if not (cx and ux) then return end
            writePos({ x = cx * scale - ux, y = cy * scale - uy })
        else
            local left, top, uiTop = self:GetLeft(), self:GetTop(), UIParent:GetTop()
            if not (left and top and uiTop) then return end
            writePos({ x = math.floor(left * scale + 0.5), y = math.floor(top * scale - uiTop + 0.5) })
        end
        self:ApplyPosition()
    end

    function f:ResetPosition()
        writePos(nil)
        self:ApplyPosition()
    end

    local function dragStart()
        if f:IsMovable() then f:StartMoving() end
    end
    local function dragStop()
        f:StopMovingOrSizing()
        if f.SetUserPlaced and f:IsMovable() then pcall(f.SetUserPlaced, f, false) end
        f:SavePosition()
        if opts.onMoved then opts.onMoved(f) end
    end
    if opts.dragBody then
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", dragStart)
        f:SetScript("OnDragStop", dragStop)
    end

    ------------------------------------------------------------- Scale

    local spec
    if type(opts.scale) == "table" then
        spec = opts.scale
    elseif opts.scaleKey then
        spec = {
            module = opts.scaleModule or (type(opts.store) == "string" and opts.store)
                or (type(opts.store) == "table" and opts.store.moduleKey) or "core",
            path = opts.scaleKey, preset = opts.scalePreset or "window", multiplier = opts.scaleMultiplier,
        }
    end
    local function wanted()
        if spec then return F.Scale.Target(spec) end
        if type(opts.scale) == "number" then return opts.scale end
        if type(opts.scale) == "function" then
            local ok, s = pcall(opts.scale)
            if ok and type(s) == "number" and s > 0 then return s end
        end
        return 1
    end
    f:SetScale(F.Scale.Fit(f, wanted()))
    F.Scale.Track(f, wanted)
    if spec then
        F.Scale.Follow(f, spec)
    elseif type(opts.scale) == "function" then
        f:HookScript("OnShow", function(self) F.Scale.Apply(self, wanted()) end)
    end

    --- Put the scale setting on the window now, without moving it.
    function f:ApplyScale()
        F.Scale.Apply(self, wanted())
    end

    ---------------------------------------------------------- Title bar

    W:TitleBar(f, {
        title = opts.title, subtitle = opts.subtitle, icon = opts.icon, iconSize = opts.iconSize,
        portrait = opts.portrait, titleHeight = opts.titleHeight, banner = opts.banner,
        toolbar = opts.toolbar, toolbarHeight = opts.toolbarHeight, onClose = opts.onClose,
        onDragStart = dragStart, onDragStop = dragStop,
    })

    ------------------------------------------------------------ Content

    local pad = opts.padding or 0
    local insL = ((mode == "forge") and 0 or m.l) + pad
    local insR = ((mode == "forge") and 0 or m.r) + pad
    local insB = ((mode == "forge") and 0 or m.b) + pad
    local content = F.NewFrame("Frame", nil, f)
    f.content = content
    local placedTop

    --- From the frame's top to where window.content starts.
    function f:ContentTop()
        return self:TitleBarHeight() + (self.toolbar:IsShown() and self.toolbar:GetHeight() or 0)
    end

    local function placeContent()
        local top = f:ContentTop() + pad
        if placedTop == top then return end
        placedTop = top
        content:ClearAllPoints()
        content:SetPoint("TOPLEFT", f, "TOPLEFT", insL, -top)
        content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -insR, insB)
    end
    f.fgTitleBarChanged(placeContent)
    placeContent()

    ------------------------------------------------------------- Size

    local function readSize()
        if opts.getSize then return opts.getSize() end
        local s = store()
        if s then return tonumber(s:Get(key .. ".w")), tonumber(s:Get(key .. ".h")) end
    end
    local function writeSize(w, h)
        if opts.setSize then return opts.setSize(w, h) end
        local s = store()
        if s then
            s:Set(key .. ".w", w)
            s:Set(key .. ".h", h)
        end
    end

    if opts.resizable then
        local minW, minH = opts.minWidth or 240, opts.minHeight or 160
        local maxW = opts.maxWidth or math.max(minW, UIParent:GetWidth() or 4000)
        local maxH = opts.maxHeight or math.max(minH, UIParent:GetHeight() or 4000)
        f:SetResizable(true)
        if f.SetResizeBounds then
            f:SetResizeBounds(minW, minH, maxW, maxH)
        elseif f.SetMinResize then
            f:SetMinResize(minW, minH)
            if f.SetMaxResize then f:SetMaxResize(maxW, maxH) end
        end
        local w, h = readSize()
        if w and h then
            f:SetSize(math.max(minW, math.min(maxW, w)), math.max(minH, math.min(maxH, h)))
        end

        local grip = F.NewFrame("Button", nil, f)
        grip:SetSize(16, 16)
        grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -(m.r + 2), m.b + 2)
        local function relevel() grip:SetFrameLevel(f:GetFrameLevel() + 50) end
        relevel()
        f:HookScript("OnShow", relevel)
        grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
        grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
        grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
        grip:SetScript("OnMouseUp", function()
            f:StopMovingOrSizing()
            if f.SetUserPlaced and f:IsMovable() then pcall(f.SetUserPlaced, f, false) end
            writeSize(math.floor((f:GetWidth() or 0) + 0.5), math.floor((f:GetHeight() or 0) + 0.5))
            f:SavePosition()
            f.LayoutTitleBar()
            if opts.onResized then opts.onResized(f) end
        end)
        W.AttachTooltip(grip, "Size", opts.gripTip or "Drag to make the window bigger or smaller.")
        f.grip = grip
    end

    ---------------------------------------------------------- Behaviour

    -- Escape: our own catcher (above), never the game's UISpecialFrames.
    if opts.escClose ~= false then F.CloseOnEscape(f) end
    if opts.onShow then f:HookScript("OnShow", function(self) opts.onShow(self) end) end
    if opts.onHide then f:HookScript("OnHide", function(self) opts.onHide(self) end) end
    -- Stacks with Blizzard's windows (above). DIALOG and up stay on top;
    -- stack = false opts out.
    if opts.stack ~= false and (opts.strata or "HIGH") == "HIGH" then Stack.Add(f) end

    f:ApplyPosition()
    f.LayoutTitleBar()
    return f
end
