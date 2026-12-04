--[[---------------------------------------------------------------------------
    ForeverForge - UI/MinimapButton.lua

    The launcher on the minimap rim. Click opens the settings window on Core
    (same as /forge); drag slides it around the rim. Right-click (with
    alt-aware features on): a menu with the Characters window, Where to buy,
    Library books, the focus alt (each of your alts, a click picks) and Your characters.

    The icon texture carries its own round frame and a circular alpha edge,
    so there is no Blizzard tracking-border ring drawn around it - except in
    the Blizzard skin, which draws the game's own minimap-button look.

    Shown or hidden by the core setting "general.minimapButton". Its place on
    the rim is an angle in degrees, stored per character next to the settings
    window's position.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media

local MB = {}
F.MinimapButton = MB

local SIZE = 32
local DEFAULT_ANGLE = 225     -- lower left, where most launchers start
local RIM_OFFSET = 6          -- how far the centre sits outside the map edge

local button

local function getAngle()
    local db = type(ForeverForgeCharDB) == "table" and ForeverForgeCharDB
    return (db and tonumber(db.minimapAngle)) or DEFAULT_ANGLE
end

local function setAngle(angle)
    if type(ForeverForgeCharDB) == "table" then
        ForeverForgeCharDB.minimapAngle = angle
    end
end

local function place(angle)
    local r = (Minimap:GetWidth() / 2) + RIM_OFFSET
    local rad = math.rad(angle)
    local x, y = math.cos(rad), math.sin(rad)
    -- A square minimap (GetMinimapShape, set by whoever squared it): along
    -- its edge instead of round a rim.
    local shape = type(_G.GetMinimapShape) == "function" and _G.GetMinimapShape()
    if shape == "SQUARE" then
        local k = 1 / math.max(math.abs(x), math.abs(y))
        x, y = x * k, y * k
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x * r, y * r)
end

--- Angle from the minimap's centre to the cursor, in degrees.
local function cursorAngle()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    px, py = px / scale, py / scale
    return math.deg(math.atan2(py - my, px - mx)) % 360
end

-- The Blizzard skin's button: the game's minimap-button look (as
-- LibDBIcon draws it) - the tracking-border ring, the round dark
-- background, the logo in the middle and the zoom buttons' highlight.
local BLIZZ_SIZE, BLIZZ_ICON = 31, 18

local function blizzardArt(b)
    b:SetSize(BLIZZ_SIZE, BLIZZ_SIZE)
    local ring = b:CreateTexture(nil, "OVERLAY")
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetSize(50, 50)
    ring:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(24, 24)
    bg:SetPoint("CENTER", b, "CENTER", 0, 0)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(M.texture.logo)
    icon:SetSize(BLIZZ_ICON, BLIZZ_ICON)
    icon:SetPoint("CENTER", b, "CENTER", 0, 0)
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
    return icon
end

local function create()
    if button or not Minimap then return button end

    local b = F.NewFrame("Button", "ForeverForgeMinimapButton", Minimap)
    b:SetSize(SIZE, SIZE)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetMovable(true)

    local blizz = M:IsBlizzard()
    local icon
    if blizz then
        icon = blizzardArt(b)
    else
        icon = b:CreateTexture(nil, "ARTWORK")
        icon:SetTexture(M.texture.minimap)
        icon:SetAllPoints(b)

        -- The same art added on top brightens it evenly without a square edge.
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetTexture(M.texture.minimap)
        hl:SetAllPoints(b)
        hl:SetBlendMode("ADD")
        hl:SetAlpha(0.35)
    end
    b.icon = icon

    -- Pressed: the icon nudges down and right; let go, it comes back.
    local function iconUp()
        icon:ClearAllPoints()
        if blizz then
            icon:SetPoint("CENTER", b, "CENTER", 0, 0)
        else
            icon:SetAllPoints(b)
        end
    end
    b:SetScript("OnMouseDown", function()
        icon:ClearAllPoints()
        if blizz then
            icon:SetPoint("CENTER", b, "CENTER", 1, -1)
        else
            icon:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
            icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
        end
    end)
    b:SetScript("OnMouseUp", iconUp)

    -- No "was that a drag?" guard: releasing a drag never fires OnClick, so
    -- a flag set on drag was never cleared and swallowed the next real click.
    b:SetScript("OnClick", function(self, mouse)
        GameTooltip:Hide()
        if mouse == "RightButton" and MB.AltMenu(self) then return end
        F.ToggleSettings()
    end)

    b:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate", function() place(cursorAngle()) end)
    end)
    b:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        iconUp()
        local angle = cursorAngle()
        setAngle(angle)
        place(angle)
    end)

    local function fill(self)
        GameTooltip:ClearLines()
        local hr, hg, hb = M:ToneTip(0.31, 0.84, 0.82)
        local mr, mg, mb = M:RGB(M.color.tipMuted)
        GameTooltip:AddDoubleLine("ForeverForge", F.VERSION, hr, hg, hb, mr, mg, mb)
        GameTooltip:AddLine("Click to open settings.", M:ToneTip(0.89, 0.93, 0.95))
        GameTooltip:AddLine("Drag to move around the minimap.", mr, mg, mb)
        if MB.AltMenuOn() then GameTooltip:AddLine("Right-click for your characters, focus alt, Where to buy and Library books.", mr, mg, mb) end
        -- New errors (Core/Errors.lua; general.errorTooltip).
        local errLine = F.Errors and F.Errors.TooltipLine and F.Errors.TooltipLine()
        if errLine then GameTooltip:AddLine(errLine, 0.93, 0.36, 0.38, true) end
        local showUsage = F.Config:GetStore("core"):Get("general.usageMinimap", true)
        if showUsage then F.Usage:AddToTooltip(GameTooltip, "Usage in minimap tooltip") end
        GameTooltip:Show()
        return showUsage
    end

    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        if fill(self) then F.Usage:Live(self, function() fill(self) end) end
    end)
    b:SetScript("OnLeave", function()
        F.Usage:Stop()
        GameTooltip:Hide()
    end)

    button = b
    place(getAngle())
    return b
end

------------------------------------------------------------- Alt menu

--- Is there an alt menu to show (alt-aware features on, a newer core)?
function MB.AltMenuOn()
    local A = F.Alts
    if not (A and A.Enabled and A.FocusChoices) then return false end
    local ok, on = pcall(A.Enabled, A)
    return ok and on and true or false
end

--- The right-click menu's items: the Characters window, the focus alt
--- (plan DATA-15: Auto, Only you, Any alt, then each alt) and Your
--- characters.
function MB.AltMenuItems()
    local A = F.Alts
    local items = {}
    local AF = F.AltsFind
    if AF and AF.Open then
        items[#items + 1] = { text = "Characters window", fn = function() AF:Open() end }
    end
    -- Where to buy (UI/ShopFinder.lua, 2.9.0).
    local SF = F.ShopFinder
    if SF and SF.Open then
        items[#items + 1] = { text = "Where to buy", meta = SF.KeyText and SF.WindowKey and SF.WindowKey()
            and SF.KeyText(SF.WindowKey()) or nil, fn = function() SF:Open() end }
    end
    -- Library books (UI/LibraryBooks.lua, 2.9.0).
    local LW = F.LibraryBooks
    if LW and LW.Open then
        local LB = F.Library
        local meta
        if LB and LB.Counts then
            local ok, done, _, _, total = pcall(LB.Counts)
            if ok and total then meta = done .. "/" .. total end
        end
        items[#items + 1] = { text = "Library books", meta = meta, fn = function() LW:Open() end }
    end
    local focus = {}
    local ok, list = pcall(A.FocusChoices, A)
    for _, c in ipairs(ok and type(list) == "table" and list or {}) do
        local value = c.value
        local meta = c.sub
        if c.key and type(c.age) == "string" and c.age ~= "" then meta = (c.sub or "") .. "  " .. c.age end
        focus[#focus + 1] = { text = c.text, meta = meta, selected = c.selected,
            fn = function() if A.SetFocus then pcall(A.SetFocus, A, value) end end }
    end
    if #focus > 0 then
        local okL, label = pcall(A.FocusLabel, A)
        items[#items + 1] = { text = "Focus alt", meta = okL and label or nil, children = focus }
    end
    items[#items + 1] = { text = "Your characters (settings)", fn = function()
        if F.AltsPage and F.AltsPage.Open then F.Settings:Create() F.AltsPage:Open() end
    end }
    return items
end

--- Open the alt menu at the button. False when there's none (the click
--- opens the settings as before).
function MB.AltMenu(anchor)
    local W = F.Widgets
    if not (MB.AltMenuOn() and W and W.Menu) then return false end
    W:Menu(anchor, MB.AltMenuItems, { title = "ForeverForge", width = 200 })
    return true
end

--- Show or hide to match the setting.
function MB:Apply()
    local on = F.Config:GetStore("core"):Get("general.minimapButton", true)
    -- Hidden by the show/hide button (UI/ShowHide.lua) for now.
    if F.ShowHide and F.ShowHide.launcherHidden then on = false end
    if on then
        create()
        if button then
            place(getAngle())
            button:Show()
        end
    elseif button then
        button:Hide()
    end
end

-------------------------------------------------------------------- Startup

local loader = CreateFrame("Frame")
F.RegisterEvents(loader, "PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
    MB:Apply()

    F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
        if moduleKey ~= "core" and moduleKey ~= nil then return end
        if path == nil or path == "general.minimapButton" then MB:Apply() end
    end)
end)
