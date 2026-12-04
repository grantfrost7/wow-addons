--[[---------------------------------------------------------------------------
    ForeverForge - UI/Settings.lua

    The settings window, on the suite's window shell (W:Window): its title
    bar carries the title and the close X. Under it one static header across
    every module (mark, module picker, search, Discord, tips, both versions),
    a category rail on the left, the selected category's options in the
    middle, and a footer whose save-scope picker decides which characters a
    change touches.

    Option rows are built from each module's declared schema, so a module adds
    settings by describing them, never by drawing frames.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media
local W = F.Widgets

local S = {}
F.Settings = S

local unpackColor = M.unpackColor

local WINDOW_W, WINDOW_H = 900, 640
local HEADER_H, FOOTER_H = 58, 46
local RAIL_W = 178
local ROW_PAD = 20

-- Sizes for the options pane (the rail and header keep theirs). "compact"
-- fits long pages - LFG's category lists, Bags - without endless scrolling;
-- "comfortable" is the original look up to 1.16. Chosen by the core setting
-- general.density. Modules drawing custom rows can read S.metrics to match.
-- descMaxLines caps a description (the full text shows on hover);
-- sliderW / selectW / selectH / buttonH / segmentedH size the built-in
-- controls; headerRowH / headerFont the section headings; `list` is for
-- modules' own editors (lines, controls, icons, cards).
local DENSITY = {
    comfortable = {
        rowH = 46, rowDescH = 58, name = 14, desc = 12, flags = nil,
        title = 13, paneDesc = 13, titleY = -16, headerH = 62,
        nameY = -15, nameDescY = -12, descGap = -3, descPad = 12,
        descWidth = 380, controlScale = 1, descMaxLines = 0,
        sliderW = 200, selectW = 178, selectH = 30, buttonH = 28, segmentedH = 30,
        headerRowH = 34, headerFont = 12,
        list = { lineH = 30, ctrlH = 24, font = 12, caption = 10, swatch = 20, buttonH = 26, buttonFont = 12,
            iconSize = 36, iconGap = 6, topH = 40, cardHead = 42, cardGap = 12, pad = 10 },
    },
    compact = {
        rowH = 28, rowDescH = 38, name = 12, desc = 11, flags = "",
        title = 12, paneDesc = 11, titleY = -12, headerH = 44,
        nameY = -8, nameDescY = -6, descGap = -1, descPad = 6,
        descWidth = 430, controlScale = 0.86, descMaxLines = 2,
        sliderW = 180, selectW = 170, selectH = 26, buttonH = 24, segmentedH = 26,
        headerRowH = 24, headerFont = 11,
        list = { lineH = 24, ctrlH = 20, font = 11, caption = 9, swatch = 16, buttonH = 22, buttonFont = 10,
            iconSize = 30, iconGap = 4, topH = 30, cardHead = 30, cardGap = 8, pad = 8 },
    },
}
S.DENSITY = DENSITY
S.metrics = DENSITY.compact

-- With a bigger text size (core general.textSize, Waywatcher 11-22) the
-- rows and controls grow with their text, like Roomy does; widths stay.
-- A grown copy keeps its density in `base`.
local GROW = { "rowH", "rowDescH", "headerRowH", "headerH", "selectH", "buttonH", "segmentedH" }
local GROW_LIST = { "lineH", "ctrlH", "buttonH", "topH", "cardHead" }
local grownCache = {}
local function grown(base, k)
    local id = tostring(base) .. ":" .. k
    if grownCache[id] then return grownCache[id] end
    local m = {}
    for key, v in pairs(base) do m[key] = v end
    for _, key in ipairs(GROW) do
        if type(m[key]) == "number" then m[key] = math.ceil(m[key] * k) end
    end
    m.list = {}
    for key, v in pairs(base.list or {}) do m.list[key] = v end
    for _, key in ipairs(GROW_LIST) do
        if type(m.list[key]) == "number" then m.list[key] = math.ceil(m.list[key] * k) end
    end
    m.base = base
    grownCache[id] = m
    return m
end
S.GrownMetrics = grown   -- for the tests

local function currentDensity()
    local store = F.Config and F.Config:GetStore("core")
    local key = store and store:Get("general.density", "compact") or "compact"
    local m = DENSITY[key] or DENSITY.compact
    local k = M.textScale or 1
    if k > 1.001 then m = grown(m, k) end
    return m
end

S.currentModule = nil
S.currentCategory = nil

----------------------------------------------------------------- Window shell

-- 900 wide at the least (the header's SIMPLE / ALL switch took room from
-- the search box; narrower left it too small to type in).
local MIN_W, MIN_H = 900, 560

-- Where the window is kept: ForeverForgeCharDB.settingsPos = { point,
-- relPoint, x, y, scale, w, h }. The offsets are in the window's own
-- (scaled) units, so the scale they were saved at goes with them; W:Window
-- converts them to the scale it has now (a reset, an import, Carry my
-- setup, then a reload). Positions saved before the scale was stored were
-- all made at 100%.
local function getPos()
    local p = type(ForeverForgeCharDB) == "table" and ForeverForgeCharDB.settingsPos
    if not (type(p) == "table" and p.point) then return nil end
    return { point = p.point, relPoint = p.relPoint, x = p.x, y = p.y, scale = tonumber(p.scale) or 1 }
end

--- W:Window hands a new table (or nil: reset); the size stays.
local function setPos(pos)
    if type(ForeverForgeCharDB) ~= "table" then return end
    local keep = ForeverForgeCharDB.settingsPos or {}
    if pos then
        ForeverForgeCharDB.settingsPos = { point = pos.point, relPoint = pos.relPoint, x = pos.x, y = pos.y,
            w = keep.w, h = keep.h, scale = pos.scale }
    else
        ForeverForgeCharDB.settingsPos = (keep.w or keep.h) and { w = keep.w, h = keep.h } or nil
    end
end

--- The window's size: yours if you sized it, else fitted to the screen -
--- 60% of its width and 70% of its height, never smaller than the old
--- 900 x 640 (which ran pages off its edge on big screens).
local function windowSize()
    local p = type(ForeverForgeCharDB) == "table" and ForeverForgeCharDB.settingsPos
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    if p and p.w and p.h then
        return math.max(MIN_W, math.min(p.w, sw - 20)), math.max(MIN_H, math.min(p.h, sh - 20))
    end
    local w = math.floor(math.min(sw - 60, math.max(WINDOW_W, sw * 0.6)))
    local h = math.floor(math.min(sh - 60, math.max(WINDOW_H, sh * 0.7)))
    return math.max(MIN_W, w), math.max(MIN_H, h)
end

local function saveSize(w, h)
    if type(ForeverForgeCharDB) ~= "table" then return end
    ForeverForgeCharDB.settingsPos = ForeverForgeCharDB.settingsPos or {}
    ForeverForgeCharDB.settingsPos.w = w
    ForeverForgeCharDB.settingsPos.h = h
end

--- The settings window's own scale (core general.scale, percent). The small
--- windows it opens follow it too.
function S.WindowScale()
    return F.Scale.Settings()
end

--- Change a window's scale without moving it on screen (F.Scale.Apply).
function S.RescaleInPlace(frame, scale)
    return F.Scale.Apply(frame, scale)
end

--- PEEK (Waywatcher 11-22): see what is behind the settings window.
--- S.PeekHover(on): see-through while the mouse is on a PEEK control (the
--- UI's Looks page uses it too). S.PeekPin(on) / S.PeekToggle(): stay
--- see-through and let clicks reach the game; the title bar stays solid and
--- clickable. Only alpha and mouse on our own frames - works in combat.
local PEEK_HOVER, PEEK_PIN = 0.12, 0.15

local function peekApply(hover)
    local f = S.frame
    if not f then return end
    if S.peekPinned then
        f:SetAlpha(PEEK_PIN)
    else
        f:SetAlpha(hover and PEEK_HOVER or 1)
    end
    local bar = f.titleBar
    if bar and bar.SetIgnoreParentAlpha then
        -- The title bar keeps full strength while pinned.
        pcall(bar.SetIgnoreParentAlpha, bar, S.peekPinned and true or false)
        if S.peekPinned then bar:SetAlpha(1) end
    end
end

-- A frame and every frame under it, except the title bar.
local function peekEach(frame, bar, fn)
    fn(frame)
    if not frame.GetChildren then return end
    for _, c in ipairs({ frame:GetChildren() }) do
        if c ~= bar then peekEach(c, bar, fn) end
    end
end

local function peekMouse(on)
    local f = S.frame
    if not f then return end
    local bar = f.titleBar
    if on then
        S.peekMouseOff = {}
        local seen = {}
        local function off(fr)
            if seen[fr] then return end
            seen[fr] = true
            if fr.IsMouseEnabled and fr:IsMouseEnabled() then
                S.peekMouseOff[#S.peekMouseOff + 1] = fr
                fr:EnableMouse(false)
            end
        end
        off(f)
        for _, fr in ipairs({ f.content, S.rail, S.pane, S.header, S.footer, f.toolbar }) do
            if fr then peekEach(fr, bar, off) end
        end
        for _, c in ipairs({ f:GetChildren() }) do
            if c ~= bar then peekEach(c, bar, off) end
        end
    else
        for _, fr in ipairs(S.peekMouseOff or {}) do fr:EnableMouse(true) end
        S.peekMouseOff = nil
    end
end

function S.PeekHover(on)
    peekApply(on and true or false)
end

function S.PeekPinned() return S.peekPinned and true or false end

function S.PeekPin(on)
    on = on and true or false
    if on == (S.peekPinned and true or false) then return end
    S.peekPinned = on
    peekMouse(on)
    peekApply(false)
    local b = S.peekButton
    if b and b.label and b.label.SetText then b.label:SetText(on and "BACK" or "PEEK") end
end

function S.PeekToggle() S.PeekPin(not S.peekPinned) end

--- Step the settings window's scale (general.scale) by `delta` percent,
--- within its allowed range, in place. Returns the new percent.
function S.StepScale(delta)
    local cur = math.floor(S.WindowScale() * 100 + 0.5)
    local new = math.floor(F.Scale.FromPercent(cur + delta, "settings") * 100 + 0.5)
    if new ~= cur then
        F.Config:Write("core", "general.scale", new, "all")
        if S.frame then
            S.RescaleInPlace(S.frame, S.WindowScale())
            if S.frame.SavePosition then S.frame:SavePosition() end
        end
    end
    return new
end

local function addPeekButtons(f)
    local function tipScale(b, dir)
        b:HookScript("OnEnter", function(self)
            local pct = math.floor(S.WindowScale() * 100 + 0.5)
            if GameTooltip and GameTooltip.SetOwner then
                GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
                GameTooltip:AddLine("Window size: " .. pct .. "%", 1, 1, 1)
                GameTooltip:AddLine((dir > 0 and "Bigger" or "Smaller") .. " by 10% a click.", 0.8, 0.8, 0.8, true)
                GameTooltip:Show()
            end
        end)
        b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    -- Right to left: PEEK, then + and -.
    local peek = f:AddHeaderButton("PEEK", 44, function() S.PeekToggle() end)
    S.peekButton = peek
    peek:HookScript("OnEnter", function(self)
        S.PeekHover(true)
        if GameTooltip and GameTooltip.SetOwner then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine("PEEK", 1, 1, 1)
            GameTooltip:AddLine("Point at it to see through this window. Click to keep it see-through, with clicks going to the game behind it; drag it by the title bar. Click again (or press Escape) to come back.", 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end
    end)
    peek:HookScript("OnLeave", function()
        S.PeekHover(false)
        if GameTooltip then GameTooltip:Hide() end
    end)
    local plus = f:AddHeaderButton("+", 22, function() S.StepScale(10) end)
    tipScale(plus, 1)
    local minus = f:AddHeaderButton("-", 22, function() S.StepScale(-10) end)
    tipScale(minus, -1)
    S.peekPlus, S.peekMinus = plus, minus
    f:HookScript("OnHide", function() S.PeekPin(false) S.PeekHover(false) end)
end

function S:Create()
    if self.frame then return self.frame end

    -- The suite's window shell (W:Window): the title and the close X in its
    -- title bar, dragged anywhere, sized from the bottom-right corner (the
    -- page is drawn again to fit when you let go). Escape is wired below,
    -- only while general.openOnEsc is on.
    local w, h = windowSize()
    local f = W:Window({
        name = "ForeverForgeSettings",
        title = "ForeverForge",
        width = w, height = h,
        escClose = false,
        dragBody = true,
        -- ForeverForge's family: the rail and footer stay inside the
        -- window's 1px edge.
        padding = M:IsBlizzard() and 0 or 1,
        posFormat = "point",
        getPos = getPos,
        setPos = setPos,
        defaultPos = { "CENTER", "CENTER", 0, 40 },
        scale = S.WindowScale,
        resizable = true,
        minWidth = MIN_W, minHeight = MIN_H,
        getSize = windowSize,
        setSize = saveSize,
        gripTip = "Drag to make the settings window bigger or smaller.",
        onResized = function() if S.BuildPane then S:BuildPane(true) end end,
        onClose = function() S:Hide() end,
        onHide = function() W.ClosePopup() end,
    })

    self.frame = f
    -- Escape closes it however it was opened (J0k3R 11-13), while "Close
    -- with Escape" (general.openOnEsc) is on. Our own Escape catcher
    -- (F.CloseOnEscape, UI/Window.lua) - never the game's UISpecialFrames:
    -- that made bag items blocked after the bank (Kerwyn 11-20). And
    -- closing it closes the search results with it.
    F.CloseOnEscape(f, {
        -- Pinned see-through: Escape always brings it back first.
        enabled = function()
            return S.peekPinned or F.Config:GetStore("core"):Get("general.openOnEsc", true) ~= false
        end,
        close = function(fr)
            if S.peekPinned then S.PeekPin(false) else fr:Hide() end
        end,
    })
    f:HookScript("OnHide", function()
        if F.Search and F.Search.Close then F.Search:Close() end
    end)
    self:BuildHeader()
    self:BuildBody()
    self:BuildFooter()
    addPeekButtons(f)

    F.Registry:On("FG_MODULE_REGISTERED", function()
        if f:IsShown() then S:RefreshHeader() end
    end)
    F.Registry:On("FG_NEWER_VERSION", function()
        if f:IsShown() then S:RefreshHeader() end
    end)
    -- The window scale is applied once the mouse is let go, like the
    -- content size: scaling the window moves the slider under the cursor.
    local function scheduleWindowScale()
        S.pendingWindowScale = true
        if not S.windowScaleWatch then
            S.windowScaleWatch = CreateFrame("Frame")
            S.windowScaleWatch:SetScript("OnUpdate", function(w)
                if IsMouseButtonDown("LeftButton") then return end
                w:Hide()
                if S.pendingWindowScale then
                    S.pendingWindowScale = false
                    S.RescaleInPlace(f, S.WindowScale())
                    f:SavePosition()
                end
            end)
        end
        S.windowScaleWatch:Show()
    end

    F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
        if not f:IsShown() then return end
        -- A reset of Core, an import or an undo (no path) can change the
        -- window scale too, and they all run from this open window.
        if path == nil and (moduleKey == nil or moduleKey == "core")
            and math.abs((f:GetScale() or 1) - S.WindowScale()) > 0.001 then
            scheduleWindowScale()
        end
        if moduleKey == "core" and path == "general.scale" then
            scheduleWindowScale()
        elseif moduleKey == "core" and path == "general.density" then
            S:BuildPane(true)
        elseif moduleKey == "core" and path == "general.contentScale" then
            -- Applied once the slider is let go: it sits inside the content
            -- it scales, so scaling live moved it under the cursor, which
            -- moved the value, which scaled it again - it ran to the top.
            S.pendingScale = true
            if not S.scaleWatch then
                S.scaleWatch = CreateFrame("Frame")
                S.scaleWatch:SetScript("OnUpdate", function(w)
                    if IsMouseButtonDown("LeftButton") then return end
                    w:Hide()
                    if S.pendingScale then
                        S.pendingScale = false
                        S.scroll:SetContentScale(S.ContentScale())
                        S.scroll:UpdateHeight(S.paneTotal or 1)
                        S:BuildPane(true)
                    end
                end)
            end
            S.scaleWatch:Show()
        elseif moduleKey == S.currentModule then
            S:RefreshCustom()
        end
    end)

    -- A new text size (core general.textSize, F.TextSize): the open page
    -- is laid out again around the bigger (or smaller) text.
    F.Registry:On("FG_TEXT_SCALE_CHANGED", function()
        if f:IsShown() then S:BuildPane(true) end
    end)

    return f
end

---------------------------------------------------------------------- Header

function S:BuildHeader()
    local f = self.frame
    -- Across the top of the window's content: under its title bar, inside
    -- its border.
    local header = F.NewFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", f.content, "TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", f.content, "TOPRIGHT", 0, 0)
    header:SetHeight(HEADER_H)
    M:CreatePanel(header, "header")
    self.header = header

    local underline = header:CreateTexture(nil, "OVERLAY")
    underline:SetTexture(M.texture.blank)
    underline:SetVertexColor(unpackColor(M.color.border))
    underline:SetHeight(1)
    underline:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, 0)
    underline:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 0)

    -- mark
    local logo = header:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(M.texture.logo)
    logo:SetSize(34, 34)
    logo:SetPoint("LEFT", header, "LEFT", 12, 0)

    local mark = M:Label(header, "FORGE", "display", 13, M.color.text)
    mark:SetPoint("LEFT", logo, "RIGHT", 8, 0)
    self.mark = mark

    -- Hovering the mark shows addon usage (core setting, on by default).
    -- Presses are passed to the window, so it still drags from here.
    local markHit = F.NewFrame("Frame", nil, header)
    markHit:SetPoint("TOPLEFT", logo, "TOPLEFT", -2, 2)
    markHit:SetPoint("BOTTOMRIGHT", logo, "BOTTOMRIGHT", 60, -2)
    markHit:EnableMouse(true)
    markHit:SetScript("OnMouseDown", function() f:StartMoving() end)
    markHit:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        f:SavePosition()
    end)

    local function fillUsage(owner)
        GameTooltip:ClearLines()
        local r1, g1, b1 = M:ToneTip(0.31, 0.84, 0.82)
        local r2, g2, b2 = M:ToneTip(0.53, 0.65, 0.71)
        GameTooltip:AddDoubleLine("ForeverForge", F.VERSION, r1, g1, b1, r2, g2, b2)
        F.Usage:AddToTooltip(GameTooltip, "Usage on the settings logo")
        GameTooltip:Show()
    end
    markHit:SetScript("OnEnter", function(self)
        if not F.Config:GetStore("core"):Get("general.usageLogo", true) then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        fillUsage(self)
        F.Usage:Live(self, function() fillUsage(self) end)
    end)
    markHit:SetScript("OnLeave", function()
        F.Usage:Stop()
        GameTooltip:Hide()
    end)

    local sep1 = W:Divider(header, true)
    sep1:SetHeight(24)
    sep1:SetPoint("LEFT", mark, "RIGHT", 13, 0)

    -- module picker
    local picker = W:Dropdown(header, {
        width = 170,
        listWidth = 258,
        header = "INSTALLED",
        placeholder = "Select module",
        items = function() return S:ModuleItems() end,
        onSelect = function(item) S:SelectModule(item.key) end,
    })
    picker:SetPoint("LEFT", sep1, "RIGHT", 13, 0)
    self.picker = picker

    -- SIMPLE / ALL: how much of each page shows (one choice per account,
    -- not saved by SAVE TO).
    local view = W:Segmented(header, { { "simple", "SIMPLE" }, { "all", "ALL" } }, function(v)
        F.Config:SetSettingsView(v)
    end, { height = 26, fontSize = 11, pad = 14 })
    view:SetPoint("LEFT", picker, "RIGHT", 8, 0)
    view:SetValue(F.Config:GetSettingsView(), true)
    for _, b in ipairs(view.buttons) do
        W.AttachTooltip(b, "Simple or all settings",
            "Simple hides the fine details: fonts, colors, outlines, alignment and text placement. Anything you set there keeps working. All shows every setting.")
    end
    self.viewSwitch = view
    F.Registry:On("FG_SETTINGS_VIEW_CHANGED", function(v)
        view:SetValue(v, true)
        if f:IsShown() then
            if F.Search then F.Search:Close() end
            S:BuildRail()
            S:BuildPane(true)
        end
    end)

    -- versions (built before search so search can anchor against them;
    -- the close X is up in the title bar)
    local versions = F.NewFrame("Frame", nil, header)
    versions:SetSize(132, 34)
    versions:SetPoint("RIGHT", header, "RIGHT", -8, 0)
    self.versions = versions

    -- Each label hangs off the left edge of its value, so a longer version
    -- string pushes the label along instead of running into it.
    self.coreValue = M:Label(versions, "", "mono", 11, M.rgb("9FBECB"))
    self.coreValue:SetPoint("TOPRIGHT", versions, "TOPRIGHT", -12, -2)
    self.coreLabel = M:Label(versions, "CORE", "mono", 9, M.color.textFaint)
    self.coreLabel:SetPoint("RIGHT", self.coreValue, "LEFT", -6, 0)

    self.modValue = M:Label(versions, "", "mono", 11, M.rgb("9FBECB"))
    self.modValue:SetPoint("TOPRIGHT", versions, "TOPRIGHT", -12, -18)
    self.modLabel = M:Label(versions, "", "mono", 9, M.color.textFaint)
    self.modLabel:SetPoint("RIGHT", self.modValue, "LEFT", -6, 0)

    self.modPip = versions:CreateTexture(nil, "ARTWORK")
    self.modPip:SetTexture(M.texture.circle)
    self.modPip:SetSize(6, 6)
    self.modPip:SetPoint("TOPRIGHT", versions, "TOPRIGHT", -2, -21)
    self.modPip:SetVertexColor(unpackColor(M.color.amber))
    self.modPip:Hide()

    local pipHover = F.NewFrame("Frame", nil, versions)
    pipHover:SetSize(14, 14)
    pipHover:SetPoint("CENTER", self.modPip, "CENTER")
    W.AttachTooltip(pipHover, "Update available",
        "Another player is running a newer build of this module. Addons cannot check a server, so this comes from other players in your guild or group.")
    self.pipHover = pipHover

    local sep2 = W:Divider(header, true)
    sep2:SetHeight(24)
    sep2:SetPoint("RIGHT", versions, "LEFT", -6, 0)

    -- Tips & shortcuts: the "i" between Discord and the versions, on every
    -- module's page, opens Core » Tips & shortcuts.
    local tips = W:Button(header, "", "ghost", 32, 32)
    tips:SetPoint("RIGHT", sep2, "LEFT", -10, 0)
    -- Our own speech-bubble "i" (Media/Textures/Info.tga, white, tinted).
    local tipsIcon = tips:CreateTexture(nil, "OVERLAY")
    tipsIcon:SetTexture(M.texture.info)
    tipsIcon:SetSize(20, 20)
    tipsIcon:SetPoint("CENTER", tips, "CENTER", 0, 1)
    tipsIcon:SetVertexColor(M.unpackColor(M.color.accent))
    tips:HookScript("OnClick", function() if F.Tips then F.Tips:Open() end end)
    tips:HookScript("OnEnter", function(self)
        tipsIcon:SetVertexColor(M.unpackColor(M.color.textBright))
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Tips & shortcuts", 1, 1, 1)
        local br, bg, bb = M:RGB(M.color.tipBody)
        local ar, ag, ab = M:RGB(M.color.tipAccent)
        local mr, mg, mb = M:RGB(M.color.tipMuted)
        GameTooltip:AddLine("The best features of every ForeverForge addon, and the keys and clicks that reach them - one line each.",
            br, bg, bb, true)
        local n = F.Tips and #F.Tips:Pinned() or 0
        GameTooltip:AddLine(" ")
        if n > 0 then
            GameTooltip:AddLine("You have " .. n .. " pinned - they're on the PINNED tab.", ar, ag, ab, true)
        else
            GameTooltip:AddLine("Pin the ones you use, and they wait for you on the PINNED tab.", ar, ag, ab, true)
        end
        GameTooltip:AddLine("Click to open.", mr, mg, mb)
        GameTooltip:Show()
    end)
    tips:HookScript("OnLeave", function()
        tipsIcon:SetVertexColor(M.unpackColor(M.color.accent))
        GameTooltip:Hide()
    end)
    self.tipsButton = tips

    -- Discord: issues and suggestions live there.
    local discord = W:Button(header, "DISCORD", "ghost", 86, 32)
    discord:SetPoint("RIGHT", tips, "LEFT", -8, 0)
    discord:HookScript("OnClick", function() F.Community:ShowDiscord() end)
    discord:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("ForeverForge Discord", 1, 1, 1)
        local br, bg, bb = M:RGB(M.color.tipBody)
        GameTooltip:AddLine("Report issues and share suggestions. Click for a link you can copy - and the thank-you list of the players who help shape ForeverForge.",
            br, bg, bb, true)
        GameTooltip:Show()
    end)
    discord:HookScript("OnLeave", function() GameTooltip:Hide() end)
    self.discord = discord

    -- search
    local search = W:SearchBox(header, {
        placeholder = "Search all settings",
        onChange = function(text) F.Search:OnQueryChanged(text) end,
        onEnter = function() F.Search:ActivateFirst() end,
        onEscape = function() F.Search:Close() end,
    })
    search:SetPoint("LEFT", view, "RIGHT", 10, 0)
    search:SetPoint("RIGHT", discord, "LEFT", -10, 0)
    self.search = search
end

function S:ModuleItems()
    local items = {}
    for key, info in F.Registry:Iterate() do
        local newer = F.VersionCheck:NewerThanMine(key, info.version)
        items[#items + 1] = {
            key = key,
            name = info.name,
            meta = info.version,
            dotColor = M.color.green,
            selected = (key == S.currentModule),
            textColor = (key == S.currentModule) and M.rgb("DCEAF4") or M.rgb("A8C2CE"),
        }
    end

    -- Installed but not loaded: shown greyed so "its settings do nothing"
    -- has a visible explanation.
    for _, m in ipairs(F.Manifest:All()) do
        if not F.Registry:Get(m.key) and F.Registry:StatusOf(m.key) == "disabled" then
            items[#items + 1] = {
                key = m.key,
                name = m.name,
                meta = "disabled",
                dotColor = M.rgb("3E5B6B"),
                selectable = false,
                textColor = M.rgb("5A7C8C"),
            }
        end
    end

    return items
end

--- The module's name over its version, top right: the first word of its
--- name ("AUCTION", "TRAINING", "SKILL") - cut short only when it wouldn't
--- fit beside the version in the box (Parzival 11-20: it read "AUCTIO",
--- always cut to 6 letters). Returns the text set. (Tests call it.)
S.MOD_LABEL_MIN = 3
function S.FitModLabel(label, value, box, name)
    local text = string.upper(tostring(name or "")):match("^%s*(%S+)") or ""
    label:SetText(text)
    local boxW = box and box.GetWidth and box:GetWidth() or 0
    if not (boxW > 0 and label.GetStringWidth and value and value.GetStringWidth) then return text end
    -- The value sits 12 in from the right; 6 between label and value.
    local room = boxW - 12 - 6 - (value:GetStringWidth() or 0)
    while #text > S.MOD_LABEL_MIN and (label:GetStringWidth() or 0) > room do
        text = text:sub(1, #text - 1)
        label:SetText(text)
    end
    return text
end

function S:RefreshHeader()
    local core = F.Registry:Get("core")
    self.coreValue:SetText(core and core.version or "?")

    local info = self.currentModule and F.Registry:Get(self.currentModule)
    if info then
        self.picker:SetSelected(info.name, M.color.green)
        self.modValue:SetText(info.version)
        S.FitModLabel(self.modLabel, self.modValue, self.versions, info.name)

        local newer = F.VersionCheck:NewerThanMine(self.currentModule, info.version)
        if newer then self.modPip:Show() else self.modPip:Hide() end
    else
        self.picker:SetSelected("Select module", nil)
        self.modLabel:SetText("")
        self.modValue:SetText("")
        self.modPip:Hide()
    end
end

------------------------------------------------------------------------ Body

function S:BuildBody()
    local f = self.frame

    local rail = F.NewFrame("Frame", nil, f)
    rail:SetPoint("TOPLEFT", self.header, "BOTTOMLEFT", 0, 0)
    rail:SetPoint("BOTTOMLEFT", f.content, "BOTTOMLEFT", 0, FOOTER_H)
    rail:SetWidth(RAIL_W)
    M:CreatePanel(rail, "flat")
    M:SetPanelFillColor(rail, { 0.03, 0.05, 0.07, 0.5 })
    self.rail = rail

    self.railTitle = M:Label(rail, "", "display", 9, M.color.textFaint)
    self.railTitle:SetPoint("TOPLEFT", rail, "TOPLEFT", 18, -16)

    self.railButtons = {}

    local pane = F.NewFrame("Frame", nil, f)
    pane:SetPoint("TOPLEFT", rail, "TOPRIGHT", 0, 0)
    pane:SetPoint("BOTTOMRIGHT", f.content, "BOTTOMRIGHT", 0, FOOTER_H)
    self.pane = pane

    self.paneTitle = M:Label(pane, "", "display", 13, M.color.text)
    self.paneTitle:SetPoint("TOPLEFT", pane, "TOPLEFT", ROW_PAD, -16)

    self.paneDesc = M:Label(pane, "", "body", 13, M.color.textDim)
    self.paneDesc:SetPoint("TOPLEFT", self.paneTitle, "BOTTOMLEFT", 0, -4)
    self.paneDesc:SetPoint("RIGHT", pane, "RIGHT", -ROW_PAD, 0)
    self.paneDesc:SetJustifyH("LEFT")

    local underline = pane:CreateTexture(nil, "ARTWORK")
    underline:SetTexture(M.texture.blank)
    underline:SetVertexColor(unpackColor(M.color.rowLine))
    underline:SetHeight(1)
    self.paneUnderline = underline

    local scroll = W:ScrollArea(pane, { scrollbar = true })
    scroll:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -4, 0)
    self.scroll = scroll
    self:ApplyDensity()

    self.rows = {}
    self.customControls = {}

    -- Shown when nothing is registered at all.
    self.emptyText = M:Label(pane, "", "body", 14, M.color.textDim)
    self.emptyText:SetPoint("CENTER", pane, "CENTER", 0, 20)
    self.emptyText:SetWidth(360)
    self.emptyText:SetJustifyH("CENTER")
    self.emptyText:Hide()
end

--- Lay the pane heading out for the current density. Rows pick it up when
--- the pane is rebuilt.
function S:ApplyDensity()
    local m = currentDensity()
    S.metrics = m
    local pane = self.pane

    M:ApplyFont(self.paneTitle, "display", m.title)
    self.paneTitle:ClearAllPoints()
    self.paneTitle:SetPoint("TOPLEFT", pane, "TOPLEFT", ROW_PAD, m.titleY)
    M:ApplyFont(self.paneDesc, "body", m.paneDesc, m.flags)
    if self.paneDesc.SetMaxLines then self.paneDesc:SetMaxLines(m.descMaxLines and m.descMaxLines > 0 and 2 or 0) end

    -- The heading fits its title and description (at least headerH).
    local titleH = (self.paneTitle.GetStringHeight and self.paneTitle:GetStringHeight()) or m.title
    local descH = (self.paneDesc.GetStringHeight and self.paneDesc:GetStringHeight()) or 0
    local headerH = math.max(m.headerH, math.ceil(-m.titleY + titleH + 4 + descH + 8))
    S.paneHeaderH = headerH

    self.paneUnderline:ClearAllPoints()
    self.paneUnderline:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, -headerH)
    self.paneUnderline:SetPoint("TOPRIGHT", pane, "TOPRIGHT", 0, -headerH)

    self.scroll:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, -(headerH + 1))
    self.scroll:SetContentScale(S.ContentScale())
end

--- How much the options pane's contents are shrunk (core general.contentScale,
--- in percent). The rail, header and footer keep their size. Large screens
--- and high UI scales read the settings as huge; this is the fix.
function S.ContentScale()
    return F.Scale.Read("core", "general.contentScale", "content")
end

---------------------------------------------------------------------- Footer

function S:BuildFooter()
    local f = self.frame

    local footer = F.NewFrame("Frame", nil, f)
    footer:SetPoint("BOTTOMLEFT", f.content, "BOTTOMLEFT", 0, 0)
    footer:SetPoint("BOTTOMRIGHT", f.content, "BOTTOMRIGHT", 0, 0)
    footer:SetHeight(FOOTER_H)
    M:CreatePanel(footer, "footer")
    M:SetPanelFillColor(footer, { 0.03, 0.05, 0.07, 0.75 })
    self.footer = footer

    local topline = footer:CreateTexture(nil, "OVERLAY")
    topline:SetTexture(M.texture.blank)
    topline:SetVertexColor(unpackColor(M.color.divider))
    topline:SetHeight(1)
    topline:SetPoint("TOPLEFT", footer, "TOPLEFT", 0, 0)
    topline:SetPoint("TOPRIGHT", footer, "TOPRIGHT", 0, 0)

    local label = M:Label(footer, "SAVE TO", "display", 9, M.color.textFaint)
    label:SetPoint("LEFT", footer, "LEFT", ROW_PAD, 0)

    local scope = W:Dropdown(footer, {
        width = 210,
        listWidth = 296,
        height = 30,
        header = "WHERE THESE SETTINGS APPLY",
        items = function() return S:ScopeItems() end,
        onSelect = function(item) F.Config:SetScope(item.key); S:RefreshFooter() end,
        tooltipTitle = "Save scope",
        tooltipBody = "Which characters a change you make here will affect.",
    })
    scope:SetPoint("LEFT", label, "RIGHT", 10, 0)
    self.scopePicker = scope

    local reload = W:Button(footer, "RELOAD UI", "primary", 104, 29)
    reload:SetPoint("RIGHT", footer, "RIGHT", -ROW_PAD, 0)
    reload:SetScript("OnClick", function() S:ReloadKeepingPlace() end)
    W.AttachTooltip(reload, "Reload UI",
        "Reloads the game's interface. The settings open again right where you are - same page, same scroll, same sections open.")

    local reset = W:Button(footer, "RESET", "danger", 84, 29)
    reset:SetPoint("RIGHT", reload, "LEFT", -8, 0)

    -- One dim line saying what the picked scope does with a change.
    local hint = M:Label(footer, "", "body", 11, M.color.textFaint)
    hint:SetPoint("LEFT", scope, "RIGHT", 12, 0)
    hint:SetPoint("RIGHT", reset, "LEFT", -12, 0)
    hint:SetJustifyH("LEFT")
    hint:SetWordWrap(false)
    self.scopeHint = hint
    reset:SetScript("OnClick", function()
        if not S.currentModule then return end
        F.Config:ResetModule(S.currentModule)
        S:BuildPane()
        F.Print("Reset " .. (F.Registry:Get(S.currentModule).name or S.currentModule)
            .. " for scope: " .. F.Config:GetScopeName())
    end)
end

-- What each save scope does with a change (Config:Write): this
-- character's own value; the account default, which every character
-- without its own value follows; or the default with every character's
-- own value cleared.
local SCOPE_HINTS = {
    char    = "Changes apply to this character only.",
    default = "Sets the default for every character that hasn't changed it itself.",
    all     = "Sets it for every character, replacing their own changes.",
}

function S:ScopeItems()
    local current = F.Config:GetScope()
    local items = {}
    for _, s in ipairs(F.Config.SCOPES) do
        items[#items + 1] = {
            key = s.key,
            name = s.name,
            meta = "",
            selected = (s.key == current),
            dotColor = (s.key == current) and M.color.blue or M.rgb("2A4557"),
            textColor = (s.key == "all") and M.rgb("E0BE78")
                or ((s.key == current) and M.rgb("EDF5FA") or M.rgb("C6D8E1")),
        }
    end
    return items
end

function S:RefreshFooter()
    self.scopePicker:SetSelected(F.Config:GetScopeName(), M.color.blue)
    self.scopeHint:SetText(SCOPE_HINTS[F.Config:GetScope()] or "")
end

------------------------------------------------------------------ Rail + pane

local function clearChildren(list)
    for _, child in ipairs(list) do
        child:Hide()
        child:SetParent(nil)
        child:ClearAllPoints()
    end
    wipe(list)
end

--- The rail scrolls when a module has more pages than fit (the UI module's
--- own groups can run long). `railOffset` is in pixels from the top.
local function railMaxOffset(self)
    local visible = (self.rail:GetHeight() or 0) - 44
    return math.max(0, (self.railContentH or 0) - visible)
end

----------------------------------------------------------------- Simple view

-- The header's SIMPLE / ALL (F.Config:GetSettingsView). SIMPLE leaves the
-- fine cosmetic rows out of a page: fonts, bar textures, colors, and
-- whatever is marked advanced = true (core's builders mark outlines,
-- alignment, anchor points, border sizes and text-style details). A row
-- marked easy = true always shows. Left-out rows keep their saved values:
-- only the view changes.
local ADVANCED_TYPES = { font = true, statusbar = true, color = true, colors = true }

local function isAdvanced(option)
    if option.easy then return false end
    if option.advanced ~= nil then return option.advanced and true or false end
    return ADVANCED_TYPES[option.type] or false
end

function S.IsSimple()
    return F.Config.GetSettingsView ~= nil and F.Config:GetSettingsView() == "simple"
end

--- The rows of a page the current view leaves out, as { [option] = true },
--- or nil when every row shows (ALL). Rows hanging off a left-out row
--- (requires / requiresOff / parent) go with it, and so does a heading
--- with nothing left under it.
function S:HiddenRows(category)
    if not S.IsSimple() or not category then return nil end
    local options = category.options or {}
    local hidden, hiddenKeys = {}, {}
    -- Twice over, for a sub-option listed above the row it hangs off.
    for _ = 1, 2 do
        for _, o in ipairs(options) do
            if not hidden[o] and not o.easy and o.type ~= "header" then
                local under = (o.requires and hiddenKeys[o.requires])
                    or (o.requiresOff and hiddenKeys[o.requiresOff])
                    or (o.parent and hiddenKeys[o.parent])
                if under or isAdvanced(o) then
                    hidden[o] = true
                    if o.key then hiddenKeys[o.key] = true end
                end
            end
        end
    end
    -- A heading whose rows are all left out.
    local heading, rows, shown = nil, 0, 0
    local function closeHeading()
        if heading and rows > 0 and shown == 0 then hidden[heading] = true end
    end
    for _, o in ipairs(options) do
        if o.type == "header" then
            closeHeading()
            heading, rows, shown = o, 0, 0
        else
            rows = rows + 1
            if not hidden[o] then shown = shown + 1 end
        end
    end
    closeHeading()
    return hidden
end

--- Does the current view leave this whole page out of the rail? (Only a
--- page that has rows and loses every one of them.)
function S:HiddenInView(category)
    local hidden = self:HiddenRows(category)
    if not hidden or not category.options or #category.options == 0 then return false end
    for _, o in ipairs(category.options) do
        if not hidden[o] then return false end
    end
    return true
end

--- At the foot of a page in SIMPLE: how many left-out rows hold a saved
--- value, with a link to show them. Returns the row and its height, or nil.
function S:HiddenNote(parent, hidden, store, y)
    local count = 0
    for o in pairs(hidden) do
        if o.key and store.IsSaved and store:IsSaved(o.key) then count = count + 1 end
    end
    if count == 0 then return nil end

    local h = 34
    local row = F.NewFrame("Frame", nil, parent)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, y)
    row:SetHeight(h)
    local text = M:Label(row, count == 1 and "1 hidden setting on this page is customized -"
        or (count .. " hidden settings on this page are customized -"), "body", S.metrics.desc, M.color.textDim)
    text:SetPoint("LEFT", row, "LEFT", ROW_PAD, 0)

    local link = F.NewFrame("Button", nil, row)
    local label = M:Label(link, "Show all", "body", S.metrics.desc, M.color.accent)
    label:SetPoint("LEFT", link, "LEFT", 0, 0)
    link:SetSize((label:GetStringWidth() or 50) + 4, 18)
    link:SetPoint("LEFT", text, "RIGHT", 4, 0)
    link:SetScript("OnClick", function() F.Config:SetSettingsView("all") end)
    link:SetScript("OnEnter", function() label:SetTextColor(unpackColor(M.color.textBright)) end)
    link:SetScript("OnLeave", function() label:SetTextColor(unpackColor(M.color.accent)) end)
    return row, h
end

function S:BuildRail()
    clearChildren(self.railButtons)

    local info = self.currentModule and F.Registry:Get(self.currentModule)
    if not info then
        self.railTitle:SetText("")
        return
    end

    self.railTitle:SetText(string.upper(info.name))

    if not self.railScrollHooked then
        self.railScrollHooked = true
        self.rail:EnableMouseWheel(true)
        self.rail:SetScript("OnMouseWheel", function(_, delta)
            local maxOff = railMaxOffset(S)
            if maxOff <= 0 then return end
            S.railOffset = math.max(0, math.min(maxOff, (S.railOffset or 0) - delta * 33))
            S:BuildRail()
        end)
        -- Buttons past the bottom edge are clipped rather than drawn over
        -- the footer.
        if self.rail.SetClipsChildren then self.rail:SetClipsChildren(true) end
    end
    if self.railModule ~= self.currentModule then
        self.railModule = self.currentModule
        self.railOffset = 0
    end

    local y = -38 + (self.railOffset or 0)
    local contentH = 0
    for _, category in ipairs(info.schema) do
      if not category.hidden and not self:HiddenInView(category) then
        -- A category naming a `parent` is a sub-page: indented under it.
        local indent = category.parent and 16 or 0

        local b = F.NewFrame("Button", nil, self.rail)
        b:SetSize(RAIL_W - 20 - indent, category.parent and 26 or 30)
        b:SetPoint("TOPLEFT", self.rail, "TOPLEFT", 10 + indent, y)

        local hl = b:CreateTexture(nil, "BACKGROUND")
        hl:SetTexture(M.texture.blank)
        hl:SetAllPoints(b)
        hl:SetVertexColor(unpackColor(M.color.blueSoft))

        local mark = b:CreateTexture(nil, "ARTWORK")
        mark:SetTexture(M.texture.blank)
        mark:SetWidth(2)
        mark:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
        mark:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
        mark:SetVertexColor(unpackColor(M.color.blue))

        local text = M:Label(b, category.name, "body", category.parent and 13 or 14,
            M.color.textMuted)
        text:SetPoint("LEFT", b, "LEFT", 12, 0)

        local selected = (category.key == self.currentCategory)
        hl:SetShown(selected)
        mark:SetShown(selected)
        text:SetTextColor(unpackColor(selected and M.rgb("DCEAF4") or M.color.textMuted))
        if M:IsBlizzard() then
            -- The game's own settings list: gold page names, sub-pages and
            -- the picked page white, its hover and picked bars, no side mark.
            local atlas = selected and "Options_List_Active" or "Options_List_Hover"
            if M:AtlasOK(atlas) then
                hl:SetAtlas(atlas, false)
                hl:SetVertexColor(1, 1, 1, 1)
            else
                M:RowHighlight(hl)
            end
            mark:Hide()
            text:SetTextColor(unpackColor((selected or category.parent) and M.color.text or M.color.title))
        end

        b:SetScript("OnClick", function()
            S.currentCategory = category.key
            S:BuildRail()
            S:BuildPane()
        end)
        b:SetScript("OnEnter", function() if not selected then hl:Show() end end)
        b:SetScript("OnLeave", function() if not selected then hl:Hide() end end)

        -- Pages a module lets you add to (+) or remove (x). Delete needs a
        -- second click within a few seconds, because it cannot be undone.
        if category.onAdd then
            local add = W:IconButton(b, "+", 16, M.color.accent)
            add:SetPoint("RIGHT", b, "RIGHT", -4, 0)
            add:SetTooltip(category.addTooltip or "Add", category.addTooltipBody)
            add:SetScript("OnClick", function() category.onAdd() end)
            text:SetPoint("RIGHT", add, "LEFT", -4, 0)
        elseif category.onDelete then
            local del = W:IconButton(b, "\195\151", 16, M.color.textFaint)
            del:SetPoint("RIGHT", b, "RIGHT", -4, 0)
            del:SetTooltip("Delete " .. (category.name or ""), "Click twice to delete. This cannot be undone.")
            del:Hide()
            local armedAt
            del:SetScript("OnClick", function(self)
                local now = GetTime()
                if armedAt and now - armedAt < 3 then
                    armedAt = nil
                    category.onDelete()
                    return
                end
                armedAt = now
                self:SetGlyph("?", M.color.danger)
                C_Timer.After(3, function()
                    if armedAt and GetTime() - armedAt >= 2.9 then
                        armedAt = nil
                        self:SetGlyph("\195\151", M.color.textFaint)
                    end
                end)
            end)
            -- Only shown on the selected page or while hovering, so the rail
            -- is not a column of crosses.
            del:SetShown(selected)
            b:HookScript("OnEnter", function() del:Show() end)
            b:HookScript("OnLeave", function()
                if not selected and not del:IsMouseOver() and not armedAt then del:Hide() end
            end)
            del:HookScript("OnLeave", function()
                if not selected and not b:IsMouseOver() and not armedAt then del:Hide() end
            end)
            text:SetPoint("RIGHT", del, "LEFT", -4, 0)
        end
        if category.onAdd or category.onDelete then
            text:SetJustifyH("LEFT")
            text:SetWordWrap(false)
        end

        -- A red count on the page's entry: `badge` returns a number (Core »
        -- Errors & reports: new errors). Nothing when it's 0.
        if category.badge then
            local okB, n = pcall(category.badge)
            n = okB and tonumber(n) or 0
            if n > 0 then
                local num = M:Label(b, n > 99 and "99+" or tostring(n), "body", 10, { 1, 1, 1, 1 })
                local w = math.max(16, math.ceil((num:GetStringWidth() or 8) + 8))
                local pill = b:CreateTexture(nil, "OVERLAY")
                pill:SetTexture(M.texture.circle)
                pill:SetVertexColor(0.82, 0.18, 0.2, 1)
                pill:SetSize(w, 16)
                pill:SetPoint("RIGHT", b, "RIGHT", -6, 0)
                num:SetPoint("CENTER", pill, "CENTER", 0, 0)
                if num.SetDrawLayer then num:SetDrawLayer("OVERLAY", 2) end
                text:SetPoint("RIGHT", pill, "LEFT", -4, 0)
                text:SetJustifyH("LEFT")
                text:SetWordWrap(false)
                b.fgBadge, b.fgBadgePill = num, pill
            end
        end

        self.railButtons[#self.railButtons + 1] = b
        local step = category.parent and 28 or 33
        y = y - step
        contentH = contentH + step
      end
    end
    self.railContentH = contentH
    if (self.railOffset or 0) > railMaxOffset(self) then
        self.railOffset = railMaxOffset(self)
    end
end

--- Jump to a page of the current module, e.g. one the module just created.
function S:SelectCategory(key)
    self.currentCategory = key
    self:BuildRail()
    self:BuildPane()
end

--- Redraw the rail and pane after a module changed its own page list.
function S:Refresh(keepScroll)
    if not (self.frame and self.frame:IsShown()) then return end
    self:BuildRail()
    self:BuildPane(keepScroll)
end

--- One option row. Returns its height.
function S:BuildRow(parent, option, store, y)
    local row = F.NewFrame("Frame", nil, parent)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, y)

    local m = S.metrics
    local t = option.type

    -- Read and write through the option's own get/set when it has them
    -- (values kept somewhere other than the module's store).
    local function getValue()
        if option.get then
            local ok, v = pcall(option.get, store)
            if ok then return v end
        end
        if option.key == nil then return option.default end
        -- As you set it: "Core extras" off doesn't change what's shown.
        if store.GetRaw then return store:GetRaw(option.key, option.default) end
        return store:Get(option.key, option.default)
    end
    local function setValue(v)
        if option.set then option.set(store, v) else store:Set(option.key, v) end
        -- Options that hang off this one follow it, so redraw them.
        if S.parentKeys and S.parentKeys[option.key] then S:BuildPane(true)
        elseif option.key == "general.coreExtras" then S:BuildPane(true) end
    end

    -- A section heading: a word in the accent colour (Blizzard skins: on
    -- their header bar). No control, no rule.
    if t == "header" then
        local h = option.height or m.headerRowH
        row:SetHeight(h)
        local label = M:Label(row, option.name or "", "display", m.headerFont, M.color.accent)
        if M:HeaderBar(row, nil, nil, { plain = true }) then
            label:SetPoint("LEFT", row, "LEFT", 10, 0)
        else
            label:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", ROW_PAD, 4)
        end
        return row, h
    end
    local hasDesc = option.desc and option.desc ~= ""
    local fixedHeight = option.height
    if type(fixedHeight) == "function" then
        local ok, h = pcall(fixedHeight, store)
        fixedHeight = ok and h or nil
    end
    local height = fixedHeight or (hasDesc and m.rowDescH or m.rowH)
    row:SetHeight(height)

    local line = row:CreateTexture(nil, "ARTWORK")
    line:SetTexture(M.texture.blank)
    line:SetVertexColor(unpackColor(M.color.rowLine))
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)

    -- A sub-option names its parent toggle in `requires` (on while the
    -- parent is on) or `requiresOff` (on while it's off: "Size follows the
    -- slot" off -> the size slider). It sits indented under the parent and
    -- greys out while it doesn't apply. `parent` names any other option an
    -- enabledIf reads, so changing that one redraws this.
    local indent = (option.requires or option.requiresOff or option.indent) and 26 or 0
    local inactive = option.requires and not store:Get(option.requires, true)
    if not inactive and option.requiresOff then
        inactive = store:Get(option.requiresOff, true) ~= false
    end
    if not inactive and option.enabledIf then
        local ok, on = pcall(option.enabledIf, store)
        inactive = ok and not on
    end
    -- Core extras off: the core's own features grey out (they don't run).
    local extraOff = false
    if not inactive and store.moduleKey == "core" and option.key and F.Config.ExtraOff then
        local okE, off = pcall(F.Config.ExtraOff, F.Config, option.key)
        if okE and off then
            -- A toggle that's off anyway isn't "switched off by extras".
            local raw = store.GetRaw and store:GetRaw(option.key, option.default)
            if raw ~= false then inactive, extraOff = true, true end
        end
    end

    -- `bare` rows draw everything themselves; the name is kept only so the
    -- settings search can still find them.
    local name = M:Label(row, option.bare and "" or (option.name or option.key),
        "body", m.name, M.color.text, m.flags)
    name:SetPoint("TOPLEFT", row, "TOPLEFT", ROW_PAD + indent, hasDesc and m.nameDescY or m.nameY)

    if option.requires or option.requiresOff or option.indent then
        local tick = row:CreateTexture(nil, "ARTWORK")
        tick:SetTexture(M.texture.blank)
        tick:SetVertexColor(unpackColor(M.color.divider))
        tick:SetSize(2, m.name + 4)
        tick:SetPoint("TOPRIGHT", name, "TOPLEFT", -12, 0)
    end

    local control
    local compact = (m == DENSITY.compact) or (m.base == DENSITY.compact)

    -- "Use global" (or a given label) as the first choice of a picker.
    local function inheritLabel()
        return type(option.inherit) == "string" and option.inherit or (F.Defaults and F.Defaults.inheritLabel) or "Use global"
    end

    if t == "toggle" then
        control = W:Toggle(row, function(on)
            setValue(on)
        end)
        control:SetChecked(getValue(), true)

    elseif t == "slider" then
        control = W:Slider(row, {
            min = option.min, max = option.max, step = option.step,
            unit = option.unit, width = option.width or m.sliderW or 200,
            decimals = option.decimals, valueWidth = option.valueWidth,
            labels = option.labels,
            value = getValue(),
            onChange = function(v) setValue(v) end,
        })

    elseif t == "segmented" then
        control = W:Segmented(row, option.values or {}, function(v) setValue(v) end, { height = m.segmentedH })
        control:SetValue(getValue(), true)

    elseif t == "select" then
        local function values()
            local v = option.values
            if type(v) == "function" then
                local ok, list = pcall(v, store)
                v = ok and list or nil
            end
            return v or {}
        end
        local current = getValue()
        control = W:Dropdown(row, {
            width = option.width or m.selectW or 178, height = m.selectH or 30, compact = compact,
            items = function()
                local items = {}
                local now = getValue()
                for _, pair in ipairs(values()) do
                    -- header = true: a caption over a group, not a pick.
                    if pair.header then
                        items[#items + 1] = { header = true, name = pair[2], selectable = false }
                    else
                        items[#items + 1] = { key = pair[1], name = pair[2], selected = (pair[1] == now) }
                    end
                end
                return items
            end,
            onSelect = function(item)
                setValue(item.key)
                S:BuildPane(true)
            end,
        })
        local label = current
        for _, pair in ipairs(values()) do
            if not pair.header and pair[1] == current then label = pair[2] end
        end
        control:SetSelected(label, nil)

    elseif t == "font" or t == "statusbar" then
        -- A media picker with previews (font names in their own font, bar
        -- textures drawn). option.format = "path" stores a font file path.
        local kind = t
        local asPath = option.format == "path"
        local function currentName()
            local v = getValue()
            if v == nil then return nil end
            if asPath and M.MediaName then return M:MediaName(kind, v) or v end
            return v
        end
        local INHERIT = "__inherit"
        control = W:Dropdown(row, {
            width = option.width or m.selectW or 178, height = m.selectH or 30, compact = compact,
            items = function()
                local items = {}
                local now = currentName()
                if option.inherit then
                    items[1] = { key = INHERIT, name = inheritLabel(), selected = now == nil }
                end
                for _, it in ipairs(M:MediaItems(kind, now)) do items[#items + 1] = it end
                return items
            end,
            onSelect = function(item)
                if item.key == INHERIT then
                    setValue(nil)
                elseif asPath then
                    setValue(M:Fetch(kind, item.key))
                else
                    setValue(item.key)
                end
                S:BuildPane(true)
            end,
        })
        local now = currentName()
        control:SetSelected(now or (option.inherit and inheritLabel()) or "", nil)
        if kind == "font" and now and control.text then
            local path = asPath and getValue() or M:Fetch("font", now)
            if path then pcall(control.text.SetFont, control.text, path, M:TextSize(12), "") end
        end

    elseif t == "sound" then
        -- The sound list with a play button (F.Options.Sound). Stores a
        -- sound name; option.none adds "None".
        control = W:SoundPicker(row, {
            width = option.width or m.selectW or 178, height = m.selectH or 30, compact = compact,
            none = option.none, channel = option.channel,
            get = function() return getValue() end,
            set = function(v) setValue(v) end,
            onChanged = function() S:BuildPane(true) end,
        })

    elseif t == "color" then
        control = W:ColorSwatch(row, {
            size = (F.Defaults and F.Defaults.swatch.row) or 20,
            alpha = option.alpha, format = option.format, unset = option.unset,
            emptyColor = option.emptyColor,
            get = function() return getValue() end,
            set = function(c) setValue(c) end,
            tooltipTitle = option.name, tooltipBody = option.tooltip,
        })

    elseif t == "action" then
        control = W:Button(row, option.text or "RUN", option.variant or "ghost",
            option.width or 120, m.buttonH or 28)
        control:SetScript("OnClick", function()
            if option.onClick then option.onClick(store) end
            S:BuildPane(true)
        end)

    elseif t == "custom" then
        -- The module draws this one itself. It gets an Update hook so a live
        -- preview can refresh without rebuilding the whole pane, which would
        -- destroy the slider you are currently dragging. The density's sizes
        -- come along (S.metrics) so it can match.
        control = option.build and option.build(row, store, m)
        if control then
            self.customControls[#self.customControls + 1] = { frame = control, option = option }
        end

    elseif t == "colors" then
        local last = M.MAX_QUALITY or 5
        local count = last + 1
        control = F.NewFrame("Frame", nil, row)
        control:SetSize(count * 28 - 6, 22)
        for q = 0, last do
            local sw = W:Swatch(control, M.qualityBorder[q], 22)
            sw:SetPoint("LEFT", control, "LEFT", q * 28, 0)
            W.AttachTooltip(sw, M.qualityNames[q] or ("Quality " .. q), M:IsBlizzard()
                and "Border color: the game's own color for this quality."
                or "Border color, brightened from Blizzard's value so it stays readable on a dark background.")
        end
    end

    if hasDesc then
        local desc = M:Label(row, option.desc, "body", m.desc, M.color.textDim, m.flags)
        desc:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, m.descGap)
        -- As wide as the row allows next to its control (at most descWidth).
        local width = m.descWidth - indent
        local rowW = parent.GetWidth and parent:GetWidth() or 0
        if rowW and rowW > 0 and control and not option.fullWidth then
            local cw = (control:GetWidth() or 0) * ((t ~= "custom" or option.densityScale) and m.controlScale or 1)
            width = math.min(width, rowW - 2 * ROW_PAD - indent - cw - 16)
        end
        desc:SetWidth(math.max(160, width))
        desc:SetJustifyH("LEFT")
        if m.descMaxLines and m.descMaxLines > 0 and desc.SetMaxLines then
            desc:SetMaxLines(m.descMaxLines)
        end

        -- The row grows to fit the description (capped at descMaxLines; the
        -- whole text shows on hover).
        if not fixedHeight then
            local needed = m.descPad + (name:GetStringHeight() or (m.name + 2)) - m.descGap
                + (desc:GetStringHeight() or 0) + m.descPad
            height = math.max(height, math.ceil(needed))
            row:SetHeight(height)
        end
        if desc.IsTruncated and desc:IsTruncated() then
            if row.SetMouseMotionEnabled then row:SetMouseMotionEnabled(true) else row:EnableMouse(true) end
            W.AttachTooltip(row, option.name, option.desc)
        end
    end

    if control and inactive then
        control:SetAlpha((F.Defaults and F.Defaults.disabledAlpha) or 0.4)
        -- Segmented controls and the like take clicks on their children, so
        -- switching off the outer frame alone would leave them working.
        local function disable(frame)
            if frame.EnableMouse then frame:EnableMouse(false) end
            for _, child in ipairs({ frame:GetChildren() }) do disable(child) end
        end
        disable(control)
        name:SetTextColor(unpackColor(M.color.textFaint))
        if extraOff and not option.bare then
            name:SetText((option.name or option.key) .. "   " .. M.ccRole("textDim") .. "(Core extras are off)|r")
        end
    end

    -- A checkbox's name checks it too: a bigger target than the box.
    if t == "toggle" and control and not inactive and not option.bare then
        local hit = F.NewFrame("Button", nil, row)
        hit:SetPoint("TOPLEFT", name, "TOPLEFT", -4, 4)
        hit:SetPoint("BOTTOMRIGHT", name, "BOTTOMRIGHT", 4, -4)
        hit:SetScript("OnClick", function() control:SetChecked(not control.checked) end)
        hit:SetScript("OnEnter", function()
            if control.fgHover then control.fgHover(true) end
            name:SetTextColor(unpackColor(M.color.textBright))
        end)
        hit:SetScript("OnLeave", function()
            if control.fgHover then control.fgHover(false) end
            name:SetTextColor(unpackColor(M.color.text))
        end)
    end

    if control then
        control:SetParent(row)
        control:ClearAllPoints()
        -- Built-in controls shrink with the density. Custom rows lay
        -- themselves out against the row, so they keep their own size.
        if t ~= "custom" or option.densityScale then control:SetScale(m.controlScale) end
        if option.fullWidth then
            control:SetPoint("LEFT", row, "LEFT", ROW_PAD, 0)
            control:SetPoint("RIGHT", row, "RIGHT", -ROW_PAD, 0)
        else
            control:SetPoint("RIGHT", row, "RIGHT", -(option.rightPad or ROW_PAD), 0)
        end
        row.control = control
    end

    return row, height
end

--- Refresh any live previews in the current pane without rebuilding it.
--- A module changed one of its settings from its own window (the sniper's
--- sound pickers, say): if that module's page is open here, redraw it so
--- both places show the same value.
function S:RefreshIfShowing(moduleKey)
    if self.frame and self.frame:IsShown() and self.currentModule == moduleKey then
        self:BuildPane(true)
    end
end

function S:RefreshCustom()
    for _, entry in ipairs(self.customControls or {}) do
        if entry.frame and entry.frame.fgUpdate then
            local ok, err = pcall(entry.frame.fgUpdate, entry.frame,
                F.Config:GetStore(self.currentModule))
            if not ok then
                F.Errors.Caught("settings preview", err)
            end
        end
    end
end

--- @param keepScroll  stay where the pane was scrolled to, for redraws caused
---                    by a change inside the pane itself
function S:BuildPane(keepScroll)
    self:ApplyDensity()
    local scrollTo = keepScroll and self.scroll:GetVerticalScroll() or 0
    clearChildren(self.rows)
    wipe(self.customControls)
    local content = self.scroll.content

    local info = self.currentModule and F.Registry:Get(self.currentModule)
    if not info then
        self.paneTitle:SetText("")
        self.paneDesc:SetText("")
        self.emptyText:SetText("No suite modules are loaded yet.\n\nInstall a module such as ForeverForge Bags and it will appear in the picker above.")
        self.emptyText:Show()
        self.scroll:UpdateHeight(1)
        return
    end
    self.emptyText:Hide()

    local category
    for _, c in ipairs(info.schema) do
        if c.key == self.currentCategory then category = c end
    end
    -- A page SIMPLE leaves out of the rail is passed over too.
    if category and self:HiddenInView(category) then category = nil end
    if not category then
        for _, c in ipairs(info.schema) do
            if not c.hidden and not self:HiddenInView(c) then category = c break end
        end
        self.currentCategory = category and category.key
    end
    if not category then
        self.paneTitle:SetText(info.name)
        self.paneDesc:SetText("This module has no settings.")
        self.scroll:UpdateHeight(1)
        return
    end

    self.paneTitle:SetText(string.upper(category.name))
    self.paneDesc:SetText(category.desc or "")
    -- Measured again with this page's heading in place (it sets the
    -- heading's height).
    self:ApplyDensity()

    -- A page can put one control of its own at the top right of this
    -- header, level with the title (the UI module's "ALL" switch).
    if self.headerControl then
        self.headerControl:Hide()
        self.headerControl:SetParent(nil)
        self.headerControl = nil
    end
    if category.headerControl then
        local ok, c = pcall(category.headerControl, self.pane)
        if ok and c then
            c:SetParent(self.pane)
            c:ClearAllPoints()
            c:SetPoint("TOPRIGHT", self.pane, "TOPRIGHT", -ROW_PAD, S.metrics.titleY + 4)
            c:Show()
            self.headerControl = c
        end
    end

    local store = F.Config:GetStore(self.currentModule)
    local y, total = 0, 0

    -- Options that have sub-options, so changing one redraws the pane.
    self.parentKeys = {}
    for _, option in ipairs(category.options or {}) do
        -- (Not ipairs: any of the three may be missing.)
        if option.requires then self.parentKeys[option.requires] = true end
        if option.requiresOff then self.parentKeys[option.requiresOff] = true end
        if option.parent then self.parentKeys[option.parent] = true end
    end

    local hidden = self:HiddenRows(category)
    for _, option in ipairs(category.options or {}) do
        if not (hidden and hidden[option]) then
            local row, h = self:BuildRow(content, option, store, y)
            self.rows[#self.rows + 1] = row
            y = y - h
            total = total + h
        end
    end
    if hidden then
        local row, h = self:HiddenNote(content, hidden, store, y)
        if row then
            self.rows[#self.rows + 1] = row
            y = y - h
            total = total + h
        end
    end

    self.paneTotal = math.max(total, 1)
    self.scroll:UpdateHeight(self.paneTotal)
    self.scroll:SetVerticalScroll(scrollTo)
end

--------------------------------------------------------------------- Selection

function S:SelectModule(key, categoryKey)
    self.currentModule = key
    self.currentCategory = categoryKey
    self:RefreshHeader()
    self:BuildRail()
    self:BuildPane()
end

--------------------------------------------------------------- Keep my place

-- RELOAD UI reopens the settings exactly where you were: the module, the
-- page, how far down it was scrolled, and whatever each module says it
-- had open (a module's Register info can give
-- settingsState = { save = fn() -> table, restore = fn(table) }; the UI
-- module keeps its open frame / piece sections that way).
-- Kept in ForeverForgeDB.reopenSettings and used once, within two minutes,
-- so a reload from elsewhere (/reload) or a later login doesn't reopen it.

function S:SavePlace()
    if type(ForeverForgeDB) ~= "table" then ForeverForgeDB = {} end
    local st = {
        at = time(),
        module = self.currentModule, category = self.currentCategory,
        scroll = self.scroll and self.scroll:GetVerticalScroll() or 0,
        modules = {},
    }
    for key, info in F.Registry:Iterate() do
        local ss = info and info.settingsState
        if ss and ss.save then
            local ok, v = pcall(ss.save)
            if ok and v ~= nil then st.modules[key] = v end
        end
    end
    ForeverForgeDB.reopenSettings = st
end

function S:ReloadKeepingPlace()
    if self.frame and self.frame:IsShown() then pcall(self.SavePlace, self) end
    ReloadUI()
end

--- At login: open the settings again if RELOAD UI was pressed just now.
function S:RestorePlace()
    local st = type(ForeverForgeDB) == "table" and ForeverForgeDB.reopenSettings
    if type(st) ~= "table" then return end
    ForeverForgeDB.reopenSettings = nil
    if not st.at or math.abs(time() - st.at) > 120 then return end
    if InCombatLockdown() then return end
    for key, v in pairs(st.modules or {}) do
        local info = F.Registry:Get(key)
        local ss = info and info.settingsState
        if ss and ss.restore then pcall(ss.restore, v) end
    end
    self:Show(st.module, st.category)
    -- The page's height settles over a frame or two (custom rows lay
    -- themselves out); scroll once it has.
    local function scroll()
        if self.scroll and self.frame and self.frame:IsShown() then
            self.scroll:SetVerticalScroll(st.scroll or 0)
        end
    end
    C_Timer.After(0, scroll)
    C_Timer.After(0.3, scroll)
end

--------------------------------------------------------------------- Show/hide

function S:Show(moduleKey, categoryKey)
    self:Create()

    -- No module named means a suite-wide entry point (/forge, the minimap
    -- button), and those always land on Core. A module's own SETTINGS button
    -- passes its key and lands there instead.
    local key = moduleKey or "core"
    if not key or not F.Registry:Get(key) then
        key = nil
        for k in F.Registry:Iterate() do key = k break end
    end

    -- Window scale changed while it was closed (a reset, an import, a
    -- save scope): put it on now. Nothing happens when it's unchanged.
    local want = S.WindowScale()
    if math.abs((self.frame:GetScale() or 1) - want) > 0.001 then
        S.RescaleInPlace(self.frame, want)
        self.frame:SavePosition()
    end
    self.frame:Show()
    self:SelectModule(key, categoryKey)
    self:RefreshFooter()
end

function S:Hide()
    if self.frame then self.frame:Hide() end
end

--- Open on Core, or close. If the window is open on another module it
--- switches to Core instead of closing, so /forge always ends on Core.
function S:Toggle()
    if self.frame and self.frame:IsShown() and self.currentModule == "core" then
        self:Hide()
    else
        self:Show("core")
    end
end
