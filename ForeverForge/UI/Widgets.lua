--[[---------------------------------------------------------------------------
    ForeverForge - UI/Widgets.lua

    The suite's own controls. Nothing here inherits a Blizzard template, so
    the look stays ours everywhere: buttons, dropdowns (which flip to a
    drop-up when they sit low on screen), toggles, sliders, segmented pickers,
    swatches and search boxes.

    In the Blizzard skin (M:IsBlizzard()) the same widgets draw the game's
    own art on their own textures - red buttons, the red close button,
    Blizzard's dropdown, checkbox, slider and input boxes - with the same
    API, so no caller has to know which skin is on.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media
local W = {}
F.Widgets = W

local unpackColor = M.unpackColor

local ARROW_DOWN = "Interface\\Buttons\\Arrow-Down-Up"
local ARROW_UP   = "Interface\\Buttons\\Arrow-Up-Up"

------------------------------------------------------------------- Tooltip

--- A hover tooltip: a white title and a wrapped body line. Either may be
--- a function (called with the frame on each hover, returning the text or
--- nil), for text that changes - "Hide the code" / "Show the code".
local function attachTooltip(frame, title, body)
    if not title and not body then return end
    frame:SetScript("OnEnter", function(self)
        -- A Blizzard button's own hover (white label): these scripts
        -- replace the ones it set.
        if type(self.fgHover) == "function" then self.fgHover(true) end
        local t = title
        if type(t) == "function" then t = t(self) end
        local b = body
        if type(b) == "function" then b = b(self) end
        if t or b then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if t then GameTooltip:AddLine(t, 1, 1, 1) end
            if b then
                local r, g, bl = M:RGB(M.color.tipBody)
                GameTooltip:AddLine(b, r, g, bl, true)
            end
            GameTooltip:Show()
        end
        if self.fgOnEnter then self:fgOnEnter() end
    end)
    frame:SetScript("OnLeave", function(self)
        if type(self.fgHover) == "function" then self.fgHover(false) end
        GameTooltip:Hide()
        if self.fgOnLeave then self:fgOnLeave() end
    end)
end
W.AttachTooltip = attachTooltip

--------------------------------------------------------------------- Divider

function W:Divider(parent, vertical)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture(M.texture.blank)
    t:SetVertexColor(unpackColor(M.color.divider))
    if vertical then t:SetWidth(1) else t:SetHeight(1) end
    return t
end

---------------------------------------------------------------------- Button

local BUTTON_VARIANTS = {
    primary = { bg = M.rgb("16514E"), edge = M.color.accent, fg = M.rgb("A8F3F0"), hover = M.rgb("1D6A66") },
    ghost   = { bg = M.rgb("0A1219"), edge = M.color.border, fg = M.rgb("9FBECB"), hover = M.rgb("13202B") },
    danger  = { bg = M.rgb("190F13"), edge = M.color.dangerEdge, fg = M.rgb("C98E99"), hover = M.rgb("24151A") },
}

local ART = M.blizzardArt

-- Blizzard's UIPanelButtonTemplate: a three-piece red button (file art,
-- texcoords from the template), gold text, white on hover, grey disabled.
local BUTTON_COORDS = {
    { 0, 0.09375 }, { 0.09375, 0.53125 }, { 0.53125, 0.625 },
}

local function blizzardButton(parent, text, width, height)
    local b = F.NewFrame("Button", nil, parent)
    local h = height or 29
    b:SetSize(width or 110, h)
    local cap = math.max(8, math.floor(12 * h / 22 + 0.5))

    local art = {}
    for i, tc in ipairs(BUTTON_COORDS) do
        local t = b:CreateTexture(nil, "BACKGROUND")
        t:SetTexture(ART.button)
        t:SetTexCoord(tc[1], tc[2], 0, 0.6875)
        art[i] = t
    end
    art[1]:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    art[1]:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    art[1]:SetWidth(cap)
    art[3]:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, 0)
    art[3]:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
    art[3]:SetWidth(cap)
    art[2]:SetPoint("TOPLEFT", art[1], "TOPRIGHT", 0, 0)
    art[2]:SetPoint("BOTTOMRIGHT", art[3], "BOTTOMLEFT", 0, 0)
    local function setArt(file)
        for _, t in ipairs(art) do t:SetTexture(file) end
    end

    b:SetHighlightTexture(ART.buttonHighlight, "ADD")
    local hl = b:GetHighlightTexture()
    if hl then hl:SetTexCoord(0, 0.625, 0, 0.6875) end

    local gold, white, grey = M.color.title, M.color.text, M.color.textFaint
    local label = M:Label(b, text, "display", 12, gold)
    label:SetPoint("CENTER", 0, 0)
    b.label = label

    local enabled, active = true, false
    local function paintLabel(hover)
        if not enabled then
            label:SetTextColor(unpackColor(grey))
        elseif hover or active then
            label:SetTextColor(unpackColor(white))
        else
            label:SetTextColor(unpackColor(gold))
        end
    end

    b:SetScript("OnEnter", function() paintLabel(true) end)
    b:SetScript("OnLeave", function() paintLabel(false) end)
    -- For W.AttachTooltip (and callers with their own hover scripts), which
    -- replace the two above.
    b.fgHover = paintLabel
    b:SetScript("OnMouseDown", function()
        if enabled then setArt(ART.buttonDown) end
    end)
    b:SetScript("OnMouseUp", function()
        if enabled then setArt(ART.button) end
    end)

    function b:SetText(t) label:SetText(t) end
    function b:SetEnabledState(on)
        enabled = on and true or false
        self:EnableMouse(enabled)
        setArt(enabled and ART.button or ART.buttonDisabled)
        paintLabel(false)
        self:SetAlpha(1)
    end

    -- The fgFill / fgEdge contract, so callers that light a button up by
    -- colouring its edge (an active tab, a mode that's on) still show it:
    -- a bright edge colour locks the highlight on.
    b.fgLook = "blizzard"
    b.fgFill = M.StubObject()
    b.fgEdge = {
        pieces = {},
        SetColor = function(_, c)
            active = c ~= nil and (0.299 * c[1] + 0.587 * c[2] + 0.114 * c[3]) >= 0.45
            if active then b:LockHighlight() else b:UnlockHighlight() end
            paintLabel(false)
        end,
        SetShown = function() end,
    }
    b.fgBackground = { SetVertexColor = function() end }

    return b
end

--- Light a button up as selected / on (a tab, a mode) or put it back.
--- ForeverForge: the tab look the windows always drew by hand - picked:
--- deep teal fill, accent edge, pale teal label; not picked: the dark
--- ghost fill, plain edge, slate label (palette roles tabFillActive /
--- tabFill, tabTextActive / tabText). Blizzard: the button's highlight
--- held on, white label.
function W.SetButtonActive(b, on)
    if b.fgLook == "blizzard" then
        b.fgEdge:SetColor(on and M.color.accent or nil)
        return
    end
    M:SetPanelBorderColor(b, on and M.color.accent or M.color.border)
    M:SetPanelFillColor(b, on and M.color.tabFillActive or M.color.tabFill)
    if b.label then b.label:SetTextColor(unpackColor(on and M.color.tabTextActive or M.color.tabText)) end
end

function W:Button(parent, text, variant, width, height)
    if M:IsBlizzard() then return blizzardButton(parent, text, width, height) end
    local v = BUTTON_VARIANTS[variant or "ghost"] or BUTTON_VARIANTS.ghost
    local b = F.NewFrame("Button", nil, parent)
    b:SetSize(width or 110, height or 29)

    M:CreatePanel(b, "inset")
    M:SetPanelFillColor(b, v.bg)
    M:SetPanelBorderColor(b, v.edge)

    local label = M:Label(b, text, "display", 12, v.fg)
    label:SetPoint("CENTER")
    b.label = label

    b:SetScript("OnEnter", function(self) M:SetPanelFillColor(self, v.hover) end)
    b:SetScript("OnLeave", function(self) M:SetPanelFillColor(self, v.bg) end)

    function b:SetText(t) label:SetText(t) end
    function b:SetEnabledState(on)
        self:EnableMouse(on and true or false)
        label:SetTextColor(unpackColor(on and v.fg or M.color.textFaint))
        self:SetAlpha(on and 1 or 0.55)
    end

    return b
end

------------------------------------------------------------------ Close button

--- Give a Button one of Blizzard's atlases as its normal / pushed /
--- highlight texture (only when the client has it).
local function buttonAtlas(b, kind, atlas, blend)
    if not M:AtlasOK(atlas) then return false end
    local t = b:CreateTexture(nil, (kind == "Highlight") and "HIGHLIGHT" or "ARTWORK")
    t:SetAtlas(atlas, false)
    t:SetAllPoints(b)
    if blend then t:SetBlendMode(blend) end
    if kind == "Normal" then b:SetNormalTexture(t)
    elseif kind == "Pushed" then b:SetPushedTexture(t)
    elseif kind == "Highlight" then b:SetHighlightTexture(t)
    elseif kind == "Disabled" then b:SetDisabledTexture(t) end
    return true
end
W.ButtonAtlas = buttonAtlas

-- WoW Classic's close X, best art first: the old gold X
-- (UI-Panel-MinimizeButton; only when the client says it has it - nothing
-- in the game references its Up / Down any more), else the group-loot pass
-- X (still in use), else nil: the caller keeps the modern red button.
-- fgDock is how W:DockClose seats it in the title band: size, x, y.
local function classicCloseButton(parent)
    local A = M.classicArt
    local gold = M:FileOK(A.closeUp)
    local b
    if gold == true then
        b = F.NewFrame("Button", nil, parent)
        b:SetSize(22, 22)
        b:SetNormalTexture(A.closeUp)
        b:SetPushedTexture((M:FileOK(A.closeDown) == true) and A.closeDown or A.closeUp)
        b:SetHighlightTexture(A.closeHl, "ADD")
        -- The art is 32px with about 7px of air round the X: drawn at 22,
        -- the X itself is about 13px. 2px down and in, the button ends
        -- at the band's bottom (24), so it never reaches the content.
        b.fgDock = { 22, -2, -2 }
    elseif gold == false and M:FileOK(A.passUp) ~= false then
        b = F.NewFrame("Button", nil, parent)
        b:SetSize(18, 18)
        b:SetNormalTexture(A.passUp)
        b:SetPushedTexture((M:FileOK(A.passDown) == true) and A.passDown or A.passUp)
        b:SetHighlightTexture(A.passUp, "ADD")
        local hl = b.GetHighlightTexture and b:GetHighlightTexture()
        if hl and hl.SetAlpha then hl:SetAlpha(0.5) end
        b.fgDock = { 18, -5, -5 }
    else
        return nil
    end
    b.fgLook = "blizzard"
    b.fgClassicClose = true
    return b
end

function W:CloseButton(parent)
    if M:IsClassic() then
        local b = classicCloseButton(parent)
        if b then return b end
    end
    if M:IsBlizzard() and M:AtlasOK("RedButton-Exit") then
        -- Blizzard's red close button (UIPanelCloseButtonNoScripts art).
        local b = F.NewFrame("Button", nil, parent)
        b:SetSize(20, 20)
        buttonAtlas(b, "Normal", "RedButton-Exit")
        buttonAtlas(b, "Pushed", "RedButton-exit-pressed")
        buttonAtlas(b, "Highlight", "RedButton-Highlight", "ADD")
        b.fgLook = "blizzard"
        return b
    end
    local b = F.NewFrame("Button", nil, parent)
    b:SetSize(26, 26)
    M:CreatePanel(b, "inset")
    M:SetPanelFillColor(b, { 0.88, 0.42, 0.48, 0.08 })
    M:SetPanelBorderColor(b, M.color.dangerEdge)

    local x = M:Label(b, "\195\151", "display", 15, M.rgb("E48A97"))
    x:SetPoint("CENTER", 0, 0)

    b:SetScript("OnEnter", function(self) M:SetPanelFillColor(self, { 0.88, 0.42, 0.48, 0.22 }) end)
    b:SetScript("OnLeave", function(self) M:SetPanelFillColor(self, { 0.88, 0.42, 0.48, 0.08 }) end)
    return b
end

--- In the Blizzard skin, move a window's close button into the corner of
--- its metal title strip, where Blizzard puts it. Nothing happens in the
--- ForeverForge skin (the button stays where the window put it).
function W:DockClose(close, window)
    -- Classic: into the window's title band, top right, over the border.
    if M.IsClassic and M:IsClassic() and window and window.fgClassicBackdrop then
        local d = close.fgDock or { 18, -6, -4 }
        close:ClearAllPoints()
        close:SetSize(d[1], d[1])
        close:SetPoint("TOPRIGHT", window, "TOPRIGHT", d[2], d[3])
        local function relevel() close:SetFrameLevel(window:GetFrameLevel() + 30) end
        relevel()
        window:HookScript("OnShow", relevel)
        return
    end
    if not (M:IsBlizzard() and window and window.fgBlizzardBorder) then return end
    close:ClearAllPoints()
    close:SetSize(18, 18)
    close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -1, 1)
    local border = window.fgBlizzardBorder
    local function relevel() close:SetFrameLevel(border:GetFrameLevel() + 2) end
    relevel()
    window:HookScript("OnShow", relevel)
end

-------------------------------------------------------------------- Dropdown

-- One shared popup list, reused by every dropdown and every menu (W:Menu),
-- so only one is ever open, and one side list for an item with children
-- (a category's fonts, a menu's sub-menu), plus a second one for a
-- sub-menu's own children (Font > category > font).
local popup, side, side2

local function buildPopup(name)
    local p = F.NewFrame("Frame", name, UIParent)
    p:SetFrameStrata("FULLSCREEN_DIALOG")
    p:SetToplevel(true)
    p:Hide()
    if M:IsBlizzard() then
        M:CreatePanel(p, "menu")
    else
        M:CreatePanel(p, "window")
        M:SetPanelBorderColor(p, M.color.accent)
    end
    p.rows = {}
    return p
end

local function ensurePopup()
    if popup then return popup end
    popup = buildPopup("ForeverForgeDropdownList")
    popup:SetScript("OnHide", function(self)
        if side then side:Hide() end
        if self.owner and self.owner.fgSetOpen then self.owner:fgSetOpen(false) end
        self.owner = nil
        -- What a menu added goes with it.
        self:SetScript("OnUpdate", nil)
        local menu = self.fgMenu
        self.fgMenu, self.fgReread = nil, nil
        if menu and menu.onClose then menu.onClose() end
    end)
    -- Escape closes it (a menu opened by a right-click has no button to
    -- click again).
    if F.CloseOnEscape then F.CloseOnEscape(popup) end
    return popup
end

local function ensureSide(level)
    if level == 2 then
        if side2 then return side2 end
        side2 = buildPopup("ForeverForgeDropdownSide2")
        return side2
    end
    if side then return side end
    side = buildPopup("ForeverForgeDropdownSide")
    -- The second side list belongs to the first.
    side:SetScript("OnHide", function() if side2 then side2:Hide() end end)
    return side
end

--- Is the pointer over either side list?
local function overSides()
    return (side and side:IsShown() and side:IsMouseOver())
        or (side2 and side2:IsShown() and side2:IsMouseOver()) or false
end

local function closePopup()
    if side2 and side2:IsShown() then side2:Hide() end
    if side and side:IsShown() then side:Hide() end
    if popup and popup:IsShown() then popup:Hide() end
end
W.ClosePopup = closePopup

-- Blizzard's menus are tighter than ours.
local function POPUP_ROW_H() return M:IsBlizzard() and 24 or 32 end
-- A menu's caption row, divider and text-box row.
local HEADER_ROW_H, DIVIDER_ROW_H, INPUT_ROW_H = 20, 9, 30

local function rowFor(p, index)
    local row = p.rows[index]
    if row then return row end

    row = F.NewFrame("Button", nil, p)
    row:SetHeight(POPUP_ROW_H())

    local hl = row:CreateTexture(nil, "BACKGROUND")
    hl:SetTexture(M.texture.blank)
    hl:SetAllPoints(row)
    hl:SetVertexColor(unpackColor(M.color.blueSoft))
    M:RowHighlight(hl)
    hl:Hide()
    row.highlight = hl

    -- A bar texture list shows each texture as a bar, its name on it.
    row.bar = row:CreateTexture(nil, "ARTWORK", nil, -2)
    row.bar:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -4)
    row.bar:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -4, 4)
    row.bar:Hide()

    row.dot = row:CreateTexture(nil, "ARTWORK")
    row.dot:SetTexture(M.texture.circle)
    row.dot:SetSize(7, 7)
    row.dot:SetPoint("LEFT", row, "LEFT", 9, 0)

    -- A menu item's icon, and a divider line.
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.icon:Hide()
    row.line = row:CreateTexture(nil, "ARTWORK")
    row.line:SetTexture(M.texture.blank)
    row.line:SetVertexColor(unpackColor(M.color.divider))
    row.line:SetHeight(1)
    row.line:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.line:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.line:Hide()

    row.title = M:Label(row, "", "body", 13, M.color.text)
    row.title:SetPoint("LEFT", row, "LEFT", 24, 0)
    row.title:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    row.title:SetJustifyH("LEFT")
    row.title:SetWordWrap(false)

    row.meta = M:Label(row, "", "mono", 10, M.color.textFaint)
    row.meta:SetPoint("RIGHT", row, "RIGHT", -9, 0)

    -- An item with children: an arrow, and its list opens beside it.
    row.arrow = row:CreateTexture(nil, "OVERLAY")
    row.arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    row.arrow:SetSize(12, 12)
    row.arrow:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.arrow:Hide()

    row:SetScript("OnEnter", function(self)
        if self.fgSelectable then hl:Show() end
        if self.fgOnEnter then self.fgOnEnter(self) end
    end)
    row:SetScript("OnLeave", function(self) if not self.fgSelected then hl:Hide() end end)

    p.rows[index] = row
    return row
end

local function popupRow(index) return rowFor(ensurePopup(), index) end

-- The forge tick: the game's checkbox tick, greyed and tinted with the
-- skin's accent (the game has no white tick to tint).
local FORGE_TICK = "Interface\\Buttons\\UI-CheckBox-Check"

--- The checkbox art every on/off control draws - W:Toggle and the checked
--- rows of menus - so a skin's settings and its menus show the same box.
---   ForeverForge, Starship, Aurora: a rounded inset square with the
---     panel's edge, an accent tick when on (`size` square).
---   WoW Forever: the game's own arts, kept apart on purpose - the
---     settings checkbox (checkbox-minimal) on a toggle, the menu tick
---     square in a menu, as the game's own settings and menus draw them.
---   WoW Classic: Original WoW's checkbox in both.
--- Returns { box, tick, native, Paint = fn(art, on, hover, disabled) }.
--- `box` is what to anchor and size; the tick follows it.
local function checkboxArt(host, size, menu)
    local a = {}
    local kind = "forge"
    if M:IsClassic() then
        kind = "classic"
    elseif M:IsBlizzard() then
        if menu and M:AtlasOK("common-dropdown-ticksquare") and M:AtlasOK("common-dropdown-icon-checkmark-yellow") then
            kind = "dropdown"
        elseif not menu and M:AtlasOK("checkbox-minimal") then
            kind = "minimal"
        end
    end
    a.kind = kind

    if kind == "forge" then
        local box = F.NewFrame("Frame", nil, host)
        box:SetSize(size, size)
        M:CreatePanel(box, "inset", math.max(4, math.floor(size * 0.3)))
        local tick = box:CreateTexture(nil, "OVERLAY")
        tick:SetTexture(FORGE_TICK)
        if tick.SetDesaturated then pcall(tick.SetDesaturated, tick, true) end
        tick:SetSize(math.floor(size * 1.3), math.floor(size * 1.3))
        tick:SetPoint("CENTER", box, "CENTER", 1, 1)
        a.box, a.tick = box, tick
        function a:Paint(on, hover, disabled)
            local edge = M.color.border
            if disabled then edge = M.color.borderSubtle
            elseif hover or on then edge = M.color.accent end
            local c = M.color.accent
            M:SetPanelFillColor(box, (on and not disabled) and { c[1], c[2], c[3], 0.16 } or M.color.inset)
            M:SetPanelBorderColor(box, edge)
            tick:SetVertexColor(unpackColor(disabled and M.color.textFaint
                or (hover and M.color.textBright) or M.color.accent))
            tick:SetShown(on and true or false)
        end
        return a
    end

    -- The game's art keeps its own colours.
    local box = host:CreateTexture(nil, "ARTWORK")
    local tick = host:CreateTexture(nil, "OVERLAY")
    a.box, a.tick, a.native = box, tick, true
    if kind == "dropdown" then
        box:SetAtlas("common-dropdown-ticksquare", true)
        tick:SetAtlas("common-dropdown-icon-checkmark-yellow", true)
        tick:SetPoint("CENTER", box, "CENTER", 2, 1)
    elseif kind == "minimal" then
        box:SetAtlas("checkbox-minimal", false)
        tick:SetAtlas("checkmark-minimal", false)
        tick:SetAllPoints(box)
    else
        box:SetTexture(M.classicArt.checkUp)
        tick:SetTexture(M.classicArt.check)
        tick:SetAllPoints(box)
    end
    if kind ~= "dropdown" then box:SetSize(size, size) end
    function a:Paint(on, hover, disabled)
        tick:SetShown(on and true or false)
        if tick.SetDesaturated then pcall(tick.SetDesaturated, tick, disabled and true or false) end
        box:SetAlpha(disabled and 0.6 or 1)
    end
    return a
end

--- A checkbox on a menu row (made the first time one is needed), from the
--- shared checkbox art above.
local function checkArt(row)
    if row.box then return end
    local art = checkboxArt(row, M:IsClassic() and 18 or 14, true)
    art.box:SetPoint("LEFT", row, "LEFT", M:IsClassic() and 6 or 8, 0)
    row.checkArt, row.box, row.tick = art, art.box, art.tick
end

--- How tall one list row is for its item. `lo` = the list's look (a
--- menu's own row height); nil = a dropdown's.
local function heightOf(item, lo)
    if item.divider then return DIVIDER_ROW_H end
    if item.header then return HEADER_ROW_H end
    if item.input then return INPUT_ROW_H end
    return (lo and lo.rowH) or POPUP_ROW_H()
end

--- How one list row looks for its item (both lists). `lo` as heightOf.
local function drawRow(row, item, lo)
    local size = (lo and lo.fontSize) or 13
    row:SetHeight(heightOf(item, lo))
    -- Put back what another kind of row showed.
    row.line:Hide()
    row.icon:Hide()
    if row.box then row.box:Hide() row.tick:Hide() end

    if item.divider or item.header or item.input then
        -- Not something to pick: a line, a caption, or a text box.
        row.bar:Hide()
        row.dot:Hide()
        row.arrow:Hide()
        row.meta:SetText("")
        row.title:SetText("")
        if item.divider then row.line:Show() end
        if item.header then
            M:ApplyFont(row.title, "display", 9)
            row.title:SetText(item.name or "")
            row.title:SetTextColor(unpackColor(item.textColor or M.color.textFaint))
            row.title:SetPoint("LEFT", row, "LEFT", 10, 0)
            row.title:SetPoint("RIGHT", row, "RIGHT", -10, 0)
        end
        row.fgSelectable, row.fgSelected = false, false
        row.highlight:Hide()
        return
    end

    -- A font list shows each name in its own font.
    if item.font and not (pcall(row.title.SetFont, row.title, item.font, M:TextSize(size + 1), "") and row.title:GetFont()) then
        M:ApplyFont(row.title, "body", size)
    elseif not item.font then
        M:ApplyFont(row.title, "body", size)
    end
    row.title:SetText(item.name or "")
    row.title:SetTextColor(unpackColor(item.textColor or M.color.text))
    if item.texture or item.atlas then
        -- Blizzard's art keeps its own colours; ours are tinted.
        if item.atlas and row.bar.SetAtlas and pcall(row.bar.SetAtlas, row.bar, item.atlas) then
            row.bar:SetVertexColor(1, 1, 1, 1)
        else
            row.bar:SetTexture(item.texture or M.texture.blank)
            row.bar:SetVertexColor(0.24, 0.62, 0.42, 1)
        end
        row.bar:Show()
        row.title:SetTextColor(1, 1, 1)
        row.title:SetShadowOffset(1, -1)
        row.title:SetShadowColor(0, 0, 0, 1)
    else
        row.bar:Hide()
    end
    local hasKids = item.children ~= nil
    row.arrow:SetShown(hasKids)
    row.meta:SetText(item.meta or "")
    row.meta:ClearAllPoints()
    row.meta:SetPoint("RIGHT", row, "RIGHT", hasKids and -24 or -9, 0)
    local metaW = item.meta and (row.meta:GetStringWidth() + 18) or 0
    row.title:SetPoint("RIGHT", row, "RIGHT", -(metaW + (hasKids and 24 or 10)), 0)

    if item.checked ~= nil then
        -- A checkbox row (a menu's): ticked or not.
        checkArt(row)
        row.dot:Hide()
        row.box:Show()
        row.checkArt:Paint(item.checked, false, item.disabled)
        row.title:SetPoint("LEFT", row.box, "RIGHT", 8, 0)
    elseif item.icon then
        row.dot:Hide()
        row.icon:SetTexture(item.icon)
        if item.iconCoords then row.icon:SetTexCoord(unpack(item.iconCoords)) else row.icon:SetTexCoord(0, 1, 0, 1) end
        row.icon:Show()
        row.title:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    elseif item.dotColor then
        row.dot:SetVertexColor(unpackColor(item.dotColor))
        row.dot:Show()
        row.title:SetPoint("LEFT", row, "LEFT", 24, 0)
    else
        row.dot:Hide()
        row.title:SetPoint("LEFT", row, "LEFT", 10, 0)
    end

    -- A greyed-out menu item.
    if item.disabled then row.title:SetTextColor(unpackColor(M.color.textFaint)) end

    row.fgSelectable = item.selectable ~= false and not item.disabled
    row.fgSelected = item.selected and true or false
    if row.fgSelected then row.highlight:Show() else row.highlight:Hide() end
end

-- How wide a list must be for its items (names drawn in their own font
-- can run wider than they measure).
local function listWidthFor(p, items, minW, maxW)
    if not p.measure then
        p.measure = M:Label(p, "", "body", 13, M.color.text)
        p.measure:Hide()
    end
    local widest, metaW, kids, boxes = 0, 0, false, false
    for _, item in ipairs(items) do
        p.measure:SetText(item.name or "")
        widest = math.max(widest, p.measure:GetStringWidth() or 0)
        if item.meta then
            p.measure:SetText(item.meta)
            metaW = math.max(metaW, (p.measure:GetStringWidth() or 0) * 10 / 13)
        end
        if item.children then kids = true end
        if item.checked ~= nil or item.icon then boxes = true end
    end
    local needed = widest + 24 + 22 + (metaW > 0 and metaW + 12 or 0) + 12 + (kids and 16 or 0)
        + (boxes and 12 or 0)
    for _, item in ipairs(items) do
        if item.font then needed = needed * 1.25 break end
    end
    return math.max(minW, math.min(needed, maxW or 460))
end

-- How tall a window of `visible` rows is: the tallest stretch of the list
-- (all rows alike: just visible x the row height).
local function windowHeight(items, visible, lo)
    local mixed = false
    for _, item in ipairs(items) do
        if item.divider or item.header or item.input then mixed = true break end
    end
    if not mixed then return visible * heightOf(items[1] or {}, lo) end
    local best = 0
    for o = 0, math.max(0, #items - visible) do
        local h = 0
        for i = 1, visible do
            local item = items[o + i]
            if item then h = h + heightOf(item, lo) end
        end
        best = math.max(best, h)
    end
    return best
end

local SIDE_ROWS = 16

--- Open `item`'s children in the side list, beside `row` of the main list.
--- `lo` = the main list's look (a menu's), nil for a dropdown's.
--- level 2 = the second side list, beside a row of the first (a menu's
--- sub-menu item with children of its own); deeper children aren't opened.
local function openSide(row, item, onSelect, lo, level)
    level = level == 2 and 2 or 1
    local s = ensureSide(level)
    local p = level == 2 and ensureSide(1) or ensurePopup()
    s:SetScale(p:GetScale())
    s:SetFrameStrata(p:GetFrameStrata())
    s:SetFrameLevel(p:GetFrameLevel() + 20)
    -- A new list from the first side list: the old second one goes.
    if level == 1 and side2 and side2:IsShown() and side2.forItem ~= item then side2:Hide() end
    local kids = item.children or {}
    local visible = math.min(#kids, SIDE_ROWS)
    -- Never taller than the screen: fewer rows (the rest scroll).
    local uiScale = UIParent:GetEffectiveScale()
    local sScale = (s:GetEffectiveScale() or 1) / uiScale
    local rowH = (#kids > 0 and heightOf(kids[1], lo)) or 24
    local fit = math.floor(((UIParent:GetHeight() - 16) / sScale - 26) / rowH)
    if fit >= 3 then visible = math.min(visible, fit) end
    local offset = 0
    for i, k in ipairs(kids) do
        if k.selected and i > visible then offset = math.min(i - 1, #kids - visible) end
    end
    local width = listWidthFor(s, kids, 180, 360)
    local function render()
        for _, r in ipairs(s.rows) do r:Hide() end
        local y = -6
        for i = 1, visible do
            local kid = kids[offset + i]
            local r = rowFor(s, i)
            r:SetWidth(width - 12)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", s, "TOPLEFT", 6, y)
            drawRow(r, kid, lo)
            -- item.onHover: a sound list plays the one under the mouse.
            -- From the first side list, hovering another row closes the
            -- second one, and a row with children opens it.
            r.fgOnEnter = function()
                if level == 1 and side2 and side2:IsShown() and side2.forItem ~= kid then side2:Hide() end
                if kid.onHover then kid.onHover(kid) end
            end
            if kid.children and level == 1 then
                r.arrow:Show()
                r.fgOnEnter = function(rr) openSide(rr, kid, onSelect, lo, 2) end
                r:SetScript("OnClick", function(rr) openSide(rr, kid, onSelect, lo, 2) end)
            elseif kid.checked ~= nil then
                -- A checkbox: ticks or unticks, and the list stays open.
                r:SetScript("OnClick", function()
                    if not r.fgSelectable then return end
                    kid.checked = not kid.checked
                    if onSelect then onSelect(kid) end
                    render()
                end)
            else
                r:SetScript("OnClick", function()
                    if lo and not r.fgSelectable then return end   -- a menu's greyed-out item
                    closePopup()
                    if r.fgSelectable and onSelect then onSelect(kid) end
                end)
            end
            r:Show()
            y = y - heightOf(kid, lo)
        end
        if s.more then
            s.more:SetShown(#kids > visible)
            s.more:SetText(string.format("%d-%d of %d", offset + 1, offset + visible, #kids))
        end
    end
    if #kids > visible and not s.more then
        s.more = M:Label(s, "", "mono", 9, M.color.textFaint)
        s.more:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", -12, 6)
    end
    s:EnableMouseWheel(#kids > visible)
    s:SetScript("OnMouseWheel", function(_, delta)
        offset = math.max(0, math.min(#kids - visible, offset - delta * 3))
        render()
    end)
    render()
    if s.more and #kids <= visible then s.more:Hide() end
    s:SetSize(width, 12 + windowHeight(kids, visible, lo) + ((#kids > visible) and 14 or 0))
    s:ClearAllPoints()
    -- Beside the main list; to its left when there's no room on the right.
    -- Level with its row, moved up as far as it takes to stay on screen
    -- (a long list from a row near the bottom ran off it), never off the top.
    local rowTop = (row:GetTop() or 0) * (row:GetEffectiveScale() or uiScale) / uiScale
    local h = s:GetHeight() * sScale
    local top = rowTop + 6 * sScale
    local lift = math.max(0, 8 - (top - h))
    lift = math.min(lift, math.max(0, (UIParent:GetHeight() - 8) - top))
    local y = 6 + lift / sScale
    local right = (p:GetRight() or 0) * p:GetEffectiveScale() / uiScale
    if right + width * sScale > UIParent:GetWidth() then
        s:SetPoint("TOPRIGHT", row, "TOPLEFT", -8, y)
    else
        s:SetPoint("TOPLEFT", row, "TOPRIGHT", 8, y)
    end
    s.forItem = item
    s:Show()
end

local MAX_POPUP_ROWS = 14

-- A click anywhere else closes an open menu (not a dropdown's list, which
-- closes when its button is clicked again, as it always has).
local clickAway = F.NewFrame("Frame", nil, UIParent)
F.RegisterEvents(clickAway, "GLOBAL_MOUSE_DOWN")
clickAway:SetScript("OnEvent", function()
    local menu = popup and popup:IsShown() and popup.fgMenu
    if not (menu and menu.clickAway) then return end
    -- Not the press that opened it (a menu opened on mouse down).
    if GetTime and popup.fgOpenedAt == GetTime() then return end
    if popup:IsMouseOver() or overSides() then return end
    local a = menu.anchor
    if a and a.IsMouseOver and a:IsVisible() and a:IsMouseOver() then return end
    closePopup()
end)

--- Show the shared list for `owner` (a dropdown, or a menu's anchor).
--- items: list items (see W:Dropdown and W:Menu); onSelect(item) runs on
--- a pick (and on every tick of a checkbox row).
--- lo (the list's look and behaviour; a dropdown passes only the first
--- four): { minWidth, maxWidth, header, maxRows,
---   rowH, fontSize       a menu's row height and text size
---   anchor, place        where: nil/"below" (flips up near the screen's
---                        bottom), "right", "cursor", or a table
---                        { point, relativePoint, x, y } on the anchor
---   scale, strata, clamp, edgeColor, title, subtitle,
---   actions = { { text, fn }, ... }   a row of buttons over the items
---   refresh = fn -> items             re-read after a tick or an action
---   autoHide = seconds away, clickAway = true, onClose = fn }
local function showList(owner, items, onSelect, lo)
    local p = ensurePopup()
    lo = lo or {}
    local anchor = lo.anchor

    -- The list takes the scale of the page its button is on (the settings
    -- content can be scaled down), and is as wide as its longest name -
    -- within reason; longer ones end in "...".
    if anchor and anchor.GetEffectiveScale then
        local parentScale = (p:GetParent() or UIParent):GetEffectiveScale()
        p:SetScale(anchor:GetEffectiveScale() / parentScale)
    else
        p:SetScale(lo.scale or 1)
    end
    p:SetFrameStrata(lo.strata or "FULLSCREEN_DIALOG")
    p:SetClampedToScreen(lo.clamp and true or false)
    p:SetScript("OnUpdate", nil)

    -- The edge: a menu may have its own colour (Blizzard: a thin line on
    -- top, as its art takes no colour).
    if M:IsBlizzard() then
        if lo.edgeColor and not p.mark then
            p.mark = p:CreateTexture(nil, "OVERLAY")
            p.mark:SetTexture(M.texture.blank)
            p.mark:SetHeight(2)
            p.mark:SetPoint("TOPLEFT", p, "TOPLEFT", 2, 1)
            p.mark:SetPoint("TOPRIGHT", p, "TOPRIGHT", -2, 1)
        end
        if p.mark then
            p.mark:SetShown(lo.edgeColor ~= nil)
            if lo.edgeColor then p.mark:SetVertexColor(unpackColor(lo.edgeColor)) end
        end
    else
        M:SetPanelBorderColor(p, lo.edgeColor or M.color.accent)
    end

    -- The caption (a dropdown's header), or a menu's title and subtitle.
    local headerHeight = 0
    if lo.header then
        if not p.header then
            p.header = M:Label(p, "", "display", 9, M.color.textFaint)
            p.header:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -9)
        end
        p.header:SetText(lo.header)
        p.header:Show()
        headerHeight = 22
    elseif p.header then
        p.header:Hide()
    end
    if lo.title then
        if not p.mtitle then
            p.mtitle = M:Label(p, "", "display", 12, M.color.text)
            p.mtitle:SetPoint("TOPLEFT", p, "TOPLEFT", 10, -9)
            p.mtitle:SetPoint("RIGHT", p, "RIGHT", -10, 0)
            p.mtitle:SetJustifyH("LEFT")
            p.mtitle:SetWordWrap(false)
            p.msub = M:Label(p, "", "body", 11, M.color.textDim)
            p.msub:SetPoint("TOPLEFT", p.mtitle, "BOTTOMLEFT", 0, -3)
            p.msub:SetPoint("RIGHT", p, "RIGHT", -10, 0)
            p.msub:SetJustifyH("LEFT")
            p.msub:SetWordWrap(false)
        end
        p.mtitle:SetText(lo.title)
        p.mtitle:SetTextColor(unpackColor(lo.titleColor or M.color.text))
        p.mtitle:Show()
        p.msub:SetText(lo.subtitle or "")
        p.msub:SetShown(lo.subtitle ~= nil)
        headerHeight = headerHeight + (lo.subtitle and 32 or 20)
    elseif p.mtitle then
        p.mtitle:Hide()
        p.msub:Hide()
    end
    if p.mstatus then p.mstatus:SetText("") p.mstatus:Hide() end
    if p.actionButtons then for _, b in ipairs(p.actionButtons) do b:Hide() end end
    local actionsHeight = (lo.actions and #lo.actions > 0) and 28 or 0

    local listWidth, visible, offset, rowsHeight

    -- Sizes for the current items (again after a tick changes them).
    local function measure()
        listWidth = listWidthFor(p, items, lo.minWidth or 150, lo.maxWidth or 460)
        visible = math.min(#items, lo.maxRows or MAX_POPUP_ROWS)
        offset = offset or 0
        for i, item in ipairs(items) do
            if item.selected and i > visible then offset = math.min(i - 1, #items - visible) end
        end
        offset = math.max(0, math.min(offset, #items - visible))
        rowsHeight = 6 + windowHeight(items, visible, lo) + ((#items > visible) and 14 or 0)
        p:SetSize(listWidth, headerHeight + actionsHeight + rowsHeight + 6)
        p.fgBaseHeight = p:GetHeight()
        -- A status line (W:MenuStatus) stays when a tick redraws the list.
        if p.mstatus and p.mstatus:IsShown() then p:SetHeight(p.fgBaseHeight + 18) end
    end

    local render

    -- After a tick or an action: the caller's fresh list, redrawn.
    local function reread()
        if lo.refresh then
            items = lo.refresh() or items
            measure()
        end
        render()
    end

    local function hideSide()
        if side and side:IsShown() then side:Hide() end
    end

    render = function()
        for _, row in ipairs(p.rows) do row:Hide() end
        if p.inputBox then p.inputBox:Hide() end
        local top = 6 + headerHeight

        -- A menu's action buttons (All, None...) across the top.
        if actionsHeight > 0 then
            p.actionButtons = p.actionButtons or {}
            local n = #lo.actions
            local bw = math.floor((listWidth - 12 - (n - 1) * 4) / n)
            for i, act in ipairs(lo.actions) do
                local b = p.actionButtons[i]
                if not b then
                    b = W:Button(p, "", "ghost", bw, 22)
                    p.actionButtons[i] = b
                end
                b:SetSize(bw, 22)
                b:SetText(act[1] or act.text or "")
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", p, "TOPLEFT", 6 + (i - 1) * (bw + 4), -top)
                b:SetScript("OnClick", function()
                    local fn = act[2] or act.fn
                    if fn then fn() end
                    reread()
                end)
                b:Show()
            end
            top = top + actionsHeight
        end

        local y = -top
        for i = 1, visible do
            local item = items[offset + i]
            local row = popupRow(i)
            row:SetWidth(listWidth - 12)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", p, "TOPLEFT", 6, y)
            drawRow(row, item, lo)

            if item.children then
                -- A category: hovering (or clicking) opens its list beside.
                row.fgOnEnter = function(r) openSide(r, item, onSelect, lo.menu and lo or nil) end
                row:SetScript("OnClick", function(r) openSide(r, item, onSelect, lo.menu and lo or nil) end)
            elseif item.input then
                -- A text box (a menu's "+ New section..."): Enter hands its
                -- text to item.onEnter; the menu stays open.
                row.fgOnEnter = hideSide
                row:SetScript("OnClick", nil)
                if not p.inputBox then
                    p.inputBox = W:EditBox(p, { width = 150, height = 24,
                        onEnter = function(text)
                            local it = p.fgInputItem
                            if it and it.onEnter then it.onEnter(text) end
                        end })
                end
                p.fgInputItem = item
                p.inputBox:SetPlaceholder(item.placeholder or "")
                p.inputBox:SetText(item.text or "")
                p.inputBox:ClearAllPoints()
                p.inputBox:SetPoint("LEFT", row, "LEFT", 4, 0)
                p.inputBox:SetPoint("RIGHT", row, "RIGHT", -4, 0)
                p.inputBox:SetFrameLevel(row:GetFrameLevel() + 2)
                p.inputBox:Show()
            elseif item.checked ~= nil then
                -- A checkbox: ticks or unticks, and the list stays open.
                row.fgOnEnter = hideSide
                row:SetScript("OnClick", function()
                    if not row.fgSelectable then return end
                    item.checked = not item.checked
                    if onSelect then onSelect(item) end
                    reread()
                end)
            else
                row.fgOnEnter = item.onHover and function(r)
                    hideSide(r)
                    item.onHover(item)
                end or hideSide
                row:SetScript("OnClick", function()
                    -- A menu's greyed-out item does nothing (a dropdown's
                    -- unpickable line closes the list, as it always has).
                    if lo.menu and not row.fgSelectable then return end
                    closePopup()
                    if row.fgSelectable and onSelect then onSelect(item) end
                end)
            end

            row:Show()
            y = y - heightOf(item, lo)
        end
        if p.more then
            p.more:SetShown(#items > visible)
            p.more:SetText(string.format("%d-%d of %d  \226\128\148  scroll", offset + 1, offset + visible, #items))
        end
    end

    -- Long lists (a SharedMedia font list can run to dozens) show a window
    -- of rows and scroll with the mouse wheel.
    measure()
    if #items > visible and not p.more then
        p.more = M:Label(p, "", "mono", 9, M.color.textFaint)
        p.more:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -12, 6)
    end
    p:EnableMouseWheel(#items > visible)
    p:SetScript("OnMouseWheel", function(_, delta)
        offset = math.max(0, math.min(#items - visible, offset - delta * 3))
        render()
    end)
    render()
    if p.more and #items <= visible then p.more:Hide() end
    p.owner = owner

    -- Where it opens.
    p:ClearAllPoints()
    local place = lo.place
    if type(place) == "table" and anchor then
        p:SetPoint(place[1] or "TOPLEFT", anchor, place[2] or "BOTTOMLEFT", place[3] or 0, place[4] or 0)
    elseif place == "cursor" or not anchor then
        local x, y = GetCursorPosition()
        local s = p:GetEffectiveScale()
        if not s or s <= 0 then s = 1 end
        p:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (x or 0) / s, (y or 0) / s)
    elseif place == "right" then
        -- Beside it; to its left when there's no room on the right.
        local right = (anchor:GetRight() or 0) * anchor:GetEffectiveScale()
        local wide = p:GetWidth() * p:GetEffectiveScale()
        if right + wide + 8 > UIParent:GetWidth() * UIParent:GetEffectiveScale() then
            p:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -4, 0)
        else
            p:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 4, 0)
        end
    else
        -- Below; a drop-up when there is not enough room below.
        -- Measured on screen: the anchor's window (the auction house, say)
        -- and the list can have different scales.
        local bottom = (anchor:GetBottom() or 0) * (anchor:GetEffectiveScale() or 1)
        local needed = (p:GetHeight() + 12) * (p:GetEffectiveScale() or 1)
        if bottom - needed < 0 then
            p:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 4)
        else
            p:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
        end
    end

    p:Show()
    if owner and owner.fgSetOpen then owner:fgSetOpen(true) end

    -- A menu: closes a moment after the pointer leaves it (not while you
    -- type in it), when its button goes away, or on a click elsewhere.
    if lo.menu then
        p.fgMenu = lo
        p.fgReread = reread
        p.fgOpenedAt = GetTime and GetTime() or nil
        if lo.autoHide or anchor then
            local away = 0
            p:SetScript("OnUpdate", function(self, elapsed)
                if anchor and anchor.IsVisible and not anchor:IsVisible() then closePopup() return end
                if not lo.autoHide then return end
                local typing = self.inputBox and self.inputBox:IsShown() and self.inputBox.editBox:HasFocus()
                local over = self:IsMouseOver() or overSides()
                    or (anchor and anchor.IsMouseOver and anchor:IsMouseOver())
                away = (over or typing) and 0 or away + elapsed
                if away > lo.autoHide then closePopup() end
            end)
        end
    end
    return p
end

--- @param opts { width, placeholder, items = function() -> list, onSelect, maxRows }
--- item = { key, name, meta, dotColor, selectable, textColor }
function W:Dropdown(parent, opts)
    opts = opts or {}
    local width = opts.width or 188

    local d = F.NewFrame("Button", nil, parent)
    d:SetSize(width, opts.height or 32)
    -- Blizzard's dropdown (WowStyle1DropdownTemplate art): a text holder
    -- and the round arrow button, at Blizzard's more compact height.
    -- WoW Classic: original WoW's dropdown (UIDropDownMenuTemplate) - the
    -- character-create label box, cropped to the part round the text (the
    -- art is 64px tall for a 32px frame), and the round gold arrow.
    local CA = M.classicArt
    local classic = M:IsClassic() and M:FileOK(CA.ddBox) ~= false
        and M:FileOK(CA.ddArrow .. "Up") ~= false
    local blizz = classic or (M:IsBlizzard() and M:AtlasOK("common-dropdown-textholder")
        and M:AtlasOK("common-dropdown-a-button"))
    if classic then
        d:SetHeight(math.min(opts.height or 32, 26))
        -- Left end, middle, right end of the 128px art (Blizzard's 25 /
        -- 78 / 25), trimmed of the air outside the box; the box drawn
        -- about 1.1x, its frame 2px outside ours.
        local pieces = {}
        for i, c in ipairs({ { 0.11, 0.1953125 }, { 0.1953125, 0.8046875 }, { 0.8046875, 0.89 } }) do
            local t = d:CreateTexture(nil, "BACKGROUND")
            t:SetTexture(CA.ddBox)
            t:SetTexCoord(c[1], c[2], 0.25, 0.75)
            pieces[i] = t
        end
        pieces[1]:SetPoint("TOPLEFT", d, "TOPLEFT", -2, 2)
        pieces[1]:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", -2, -7)
        pieces[1]:SetWidth(12)
        pieces[3]:SetPoint("TOPRIGHT", d, "TOPRIGHT", 2, 2)
        pieces[3]:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", 2, -7)
        pieces[3]:SetWidth(12)
        pieces[2]:SetPoint("TOPLEFT", pieces[1], "TOPRIGHT", 0, 0)
        pieces[2]:SetPoint("BOTTOMRIGHT", pieces[3], "BOTTOMLEFT", 0, 0)
        d.fgLook = "blizzard"
        d.fgFill = M.StubObject()
        d.fgEdge = M.ArtEdgeObject(pieces)
        d.fgBackground = { SetVertexColor = function() end }
    elseif blizz then
        d:SetHeight(math.min(opts.height or 32, 26))
        local bg = d:CreateTexture(nil, "BACKGROUND")
        bg:SetAtlas("common-dropdown-textholder", false)
        bg:SetPoint("TOPLEFT", d, "TOPLEFT", -8, 7)
        bg:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", 8, -9)
        d.fgLook = "blizzard"
        d.fgFill = M.ArtFillObject(bg)
        d.fgEdge = M.StubObject()
        d.fgBackground = { SetVertexColor = function() end }
    else
        M:CreatePanel(d, "inset")
    end

    d.dot = d:CreateTexture(nil, "ARTWORK")
    d.dot:SetTexture(M.texture.circle)
    d.dot:SetSize(7, 7)
    d.dot:SetPoint("LEFT", d, "LEFT", 11, 0)
    d.dot:Hide()

    d.text = M:Label(d, opts.placeholder or "", "body", 14, M.color.text)
    d.text:SetPoint("LEFT", d, "LEFT", 11, 0)
    d.text:SetPoint("RIGHT", d, "RIGHT", -24, 0)
    d.text:SetJustifyH("LEFT")

    d.arrow = d:CreateTexture(nil, "ARTWORK")
    if classic then
        d.arrow:SetTexture(CA.ddArrow .. "Up")
        d.arrow:SetSize(24, 24)
        d.arrow:SetPoint("RIGHT", d, "RIGHT", 0, 0)
        local hl = d:CreateTexture(nil, "HIGHLIGHT")
        hl:SetTexture(CA.ddHl)
        hl:SetBlendMode("ADD")
        hl:SetAllPoints(d.arrow)
        M:ApplyFont(d.text, "body", 12)
        d.text:SetPoint("RIGHT", d, "RIGHT", -26, 0)
    elseif blizz then
        d.arrow:SetAtlas("common-dropdown-a-button", true)
        d.arrow:SetPoint("RIGHT", d, "RIGHT", 2, -1)
        M:ApplyFont(d.text, "body", 12)
    else
        d.arrow:SetTexture(ARROW_DOWN)
        d.arrow:SetSize(14, 14)
        d.arrow:SetPoint("RIGHT", d, "RIGHT", -7, 0)
        d.arrow:SetDesaturated(true)
        d.arrow:SetVertexColor(unpackColor(M.color.textDim))
    end

    -- Compact (settings rows, list editors): smaller text and arrow, one line.
    if opts.compact then
        M:ApplyFont(d.text, "body", blizz and 11 or 12)
        d.text:SetPoint("RIGHT", d, "RIGHT", classic and -22 or -18, 0)
        if d.text.SetWordWrap then d.text:SetWordWrap(false) end
        if classic then
            d.arrow:SetSize(21, 21)
        elseif not blizz then
            d.arrow:SetSize(11, 11)
            d.arrow:ClearAllPoints()
            d.arrow:SetPoint("RIGHT", d, "RIGHT", -6, 0)
        end
    end

    local isOpen, hovered = false, false
    local function blizzArrow()
        if classic then
            -- Pressed while the list is open; the hover is its highlight.
            d.arrow:SetTexture(CA.ddArrow .. (isOpen and "Down" or "Up"))
            return
        end
        local suffix = isOpen and "-open" or (hovered and "-hover" or "")
        local name = "common-dropdown-a-button" .. suffix
        if not M:AtlasOK(name) then name = "common-dropdown-a-button" end
        d.arrow:SetAtlas(name, true)
    end

    function d:fgSetOpen(open)
        if blizz then
            isOpen = open and true or false
            blizzArrow()
            return
        end
        M:SetPanelBorderColor(self, open and M.color.accent or M.color.border)
        self.arrow:SetTexture(open and ARROW_UP or ARROW_DOWN)
        self.arrow:SetVertexColor(unpackColor(open and M.color.accent or M.color.textDim))
    end

    function d:SetSelected(name, dotColor)
        self.text:SetText(name or "")
        if dotColor then
            self.dot:SetVertexColor(unpackColor(dotColor))
            self.dot:Show()
            self.text:SetPoint("LEFT", self, "LEFT", 25, 0)
        else
            self.dot:Hide()
            self.text:SetPoint("LEFT", self, "LEFT", 11, 0)
        end
    end

    function d:SetEnabledState(on)
        self:EnableMouse(on and true or false)
        self:SetAlpha(on and 1 or 0.45)
    end

    d:SetScript("OnClick", function(self)
        local p = ensurePopup()
        if p:IsShown() and p.owner == self then
            closePopup()
            return
        end
        closePopup()

        local items = (opts.items and opts.items()) or {}
        if #items == 0 then return end
        showList(self, items, opts.onSelect, {
            anchor = self, header = opts.header, maxRows = opts.maxRows,
            minWidth = math.max(width, opts.listWidth or width), maxWidth = 460,
        })
    end)

    attachTooltip(d, opts.tooltipTitle, opts.tooltipBody)
    if blizz then
        d:HookScript("OnEnter", function() hovered = true; blizzArrow() end)
        d:HookScript("OnLeave", function() hovered = false; blizzArrow() end)
    end
    return d
end

------------------------------------------------------------------- AltPicker

-- Every focus picker made, to follow a change made anywhere (weak: one
-- dropped with its settings page goes).
local altPickers = setmetatable({}, { __mode = "k" })
local altPickerWired = false
local ALT_FILTER_FROM = 8      -- alts before the list gets a filter box

--- The focus alt picker (plan 2.10, DATA-15): a dropdown pill reading
--- "For: Auto (Brandy Mae)". Its list: Auto (naming who it takes now),
--- Only you, Any alt, then your alts ("Brandy Mae   Warlock 24  6d"), with
--- a filter box once there are 8 or more alts. A click picks; no keys.
--- opts:
---   width (200), height (24), prefix ("For: "), compact (true)
---   all          every included alt of your faction (default: the ones
---                you can mail)
---   get()        -> the value shown (default F.Alts:FocusValue)
---   set(value)   when one is picked (default F.Alts:SetFocus - the
---                suite-wide focus); value "auto" | "me" | "any" | key
---   choices()    -> rows as F.Alts:FocusChoices (default it)
---   label()      -> the text after the prefix (default F.Alts:FocusLabel)
---   onChange(value), tooltipTitle, tooltipBody
--- Returns the dropdown; :Refresh() redraws its label. Every picker
--- follows FG_ALT_FOCUS_CHANGED / FG_ALTS_CHANGED by itself. Without
--- core's alt layer it says "Alt-aware features are off" and opens nothing.
function W:AltPicker(parent, opts)
    opts = opts or {}
    local prefix = opts.prefix
    if prefix == nil then prefix = "For: " end
    local d = W:Dropdown(parent, {
        width = opts.width or 200, height = opts.height or 24, compact = opts.compact ~= false,
        placeholder = prefix,
        tooltipTitle = opts.tooltipTitle or "Focus alt",
        tooltipBody = opts.tooltipBody
            or "The alt the suite thinks of first: its upgrades, what's set aside for it, the tooltips' first row. Auto takes the alt you played last.",
    })
    local filter = ""

    local function alts()
        local A = F.Alts
        if not (A and A.Enabled and A.FocusChoices) then return nil end
        local ok, on = pcall(A.Enabled, A)
        return (ok and on) and A or nil
    end

    local function label()
        if opts.label then
            local ok, t = pcall(opts.label)
            if ok and type(t) == "string" then return t end
        end
        local A = alts()
        if not A then return "Alt-aware features are off" end
        local ok, t = pcall(A.FocusLabel, A)
        return (ok and type(t) == "string") and t or "Auto"
    end

    local function choices()
        if opts.choices then
            local ok, list = pcall(opts.choices)
            return (ok and type(list) == "table") and list or {}
        end
        local A = alts()
        if not A then return {} end
        local ok, list = pcall(A.FocusChoices, A, { all = opts.all })
        return (ok and type(list) == "table") and list or {}
    end

    function d:Refresh()
        self:SetSelected(prefix .. label())
    end

    local function pick(value)
        if opts.set then
            pcall(opts.set, value)
        else
            local A = alts()
            if A and A.SetFocus then pcall(A.SetFocus, A, value) end
        end
        d:Refresh()
        if opts.onChange then pcall(opts.onChange, value) end
    end

    local function items()
        local list = choices()
        local out = {}
        local nAlts = 0
        for _, c in ipairs(list) do if c.key then nAlts = nAlts + 1 end end
        if nAlts >= ALT_FILTER_FROM then
            out[#out + 1] = { input = true, placeholder = "Type part of a name, then Enter", text = filter,
                onEnter = function(text)
                    filter = text or ""
                    W:MenuRefresh()
                end }
        end
        local want = filter:lower()
        local divided = false
        -- A picker with its own value ticks that one, not the suite's focus.
        local hasCur, cur = false, nil
        if opts.get then
            local okG, v = pcall(opts.get)
            if okG then hasCur, cur = true, v end
        end
        for _, c in ipairs(list) do
            local plain = tostring(c.plain or c.text or "")
            if want == "" or not c.key or plain:lower():find(want, 1, true) then
                if c.key and not divided then
                    out[#out + 1] = { divider = true }
                    divided = true
                end
                local meta = c.sub
                if c.key and type(c.age) == "string" and c.age ~= "" then meta = (c.sub or "") .. "  " .. c.age end
                local col = type(c.color) == "table" and { c.color.r or c.color[1], c.color.g or c.color[2], c.color.b or c.color[3] } or nil
                if col and not (col[1] and col[2] and col[3]) then col = nil end
                local value = c.value
                local selected = c.selected
                if hasCur then selected = (value ~= nil and value == cur) end
                out[#out + 1] = { text = c.text, meta = meta, selected = selected, dotColor = col,
                    fn = function() pick(value) end }
            end
        end
        return out
    end

    d:SetScript("OnClick", function(self)
        if not alts() and not opts.choices then
            self:Refresh()
            return
        end
        W:Menu(self, items, { width = math.max(self:GetWidth() or 200, 240), title = opts.menuTitle })
    end)

    d.fgAltPicker = true
    d.fgItems = items      -- the list's rows (tests)
    d:Refresh()
    d:HookScript("OnShow", function(self) self:Refresh() end)
    altPickers[d] = true
    if not altPickerWired and F.Registry and F.Registry.On then
        altPickerWired = true
        -- Only the ones on screen: a hidden one catches up when it opens
        -- (its list is read on the click).
        local function redrawAll()
            for p in pairs(altPickers) do
                if p.Refresh and p.IsVisible and p:IsVisible() then pcall(p.Refresh, p) end
            end
        end
        F.Registry:On("FG_ALT_FOCUS_CHANGED", redrawAll)
        F.Registry:On("FG_ALTS_CHANGED", function(key, section)
            if section == "intents" or section == "requests" then return end
            -- Your own bags and gear change all the time; Auto's pick doesn't.
            if key ~= nil and F.PlayerKey and key == F.PlayerKey() and section ~= "level" and section ~= "forgotten" then return end
            redrawAll()
        end)
        F.Registry:On("FG_ALT_FORGOTTEN", redrawAll)
        F.Registry:On("FG_ALT_SETTINGS_CHANGED", redrawAll)
    end
    return d
end

------------------------------------------------------------------------ Menu

-- A pop-up menu: a right-click menu, a "Move to" list, a checklist, a
-- category menu with sub-menus. It is the dropdown's own list (one open at
-- a time, the skin's menu art), so menus and dropdowns look alike.
local CURSOR_OWNER = {}

--- Menu items: the caller's tables, copied for the shared list (the
--- original rides along as .src).
local function menuItems(list)
    local out = {}
    for i, it in ipairs(list or {}) do
        local o = {}
        for k, v in pairs(it) do o[k] = v end
        o.src = it
        o.name = it.text or it.name
        if it.header or it.divider or it.input then o.selectable = false end
        if it.children then o.children = menuItems(it.children) end
        out[i] = o
    end
    return out
end

--- Run a picked (or ticked) menu item's fn.
local function runMenuItem(item)
    local src = item.src or item
    if item.checked ~= nil then
        src.checked = item.checked
        if src.fn then src.fn(item.checked) end
    elseif src.fn then
        src.fn()
    end
end

--- Open a menu at `anchor` (a frame; nil = at the mouse). Calling it again
--- for the same anchor while it is open closes it (a button that toggles).
--- items: a list, or a function returning one (read again after a tick or
--- an action, so the menu shows what the click changed). An item:
---   text           what the row says
---   fn             runs when it is picked (the menu closes first);
---                  a checkbox row: fn(newState), and the menu stays open
---   checked        true / false makes it a checkbox row
---   disabled       greyed out, can't be picked
---   children       a list of items opened beside it on hover (a sub-menu;
---                  its items can have children too, one level more)
---   header = true  a small caption row ("SECTIONS")
---   divider = true a thin line
---   input = true   a text box: placeholder, text, onEnter(text) (the menu
---                  stays open; W.ClosePopup() to close it)
---   icon, iconCoords, dotColor, meta (small right-hand text), textColor,
---   selected       (marked, like a dropdown's current pick)
--- opts:
---   title, subtitle, titleColor   a heading over the items
---   width          the least width (it grows to fit, up to maxWidth 460)
---   anchorPoint    "below" (default; flips up near the screen's bottom),
---                  "right" (beside it), "cursor", or { point,
---                  relativePoint, x, y } on the anchor
---   actions        { { text, fn }, ... } buttons across the top (All / None)
---   rowHeight (24; Blizzard 22), fontSize (12), maxRows (14)
---   autoHide       seconds after the pointer leaves before it closes
---                  (default 1.5; false = only by a click elsewhere,
---                  Escape or its button)
---   clickAway      false to stay open on a click elsewhere
---   strata ("FULLSCREEN_DIALOG"), edgeColor (its border; Blizzard: a
---   line on top), scale (no anchor; default 1), onClose
--- Returns the list frame (nil when the call closed it).
-- How deep menus open: a sub-menu's items can have children of their own
-- (Font > category > font). Modules check it before nesting that far.
W.MENU_DEPTH = 2

function W:Menu(anchor, items, opts)
    opts = opts or {}
    local p = ensurePopup()
    local owner = anchor or CURSOR_OWNER
    if anchor and p:IsShown() and p.owner == owner then
        closePopup()
        return nil
    end
    closePopup()
    local function fetch()
        local list = items
        if type(list) == "function" then list = list() end
        return menuItems(list or {})
    end
    local list = fetch()
    if #list == 0 and not opts.title then return nil end
    local autoHide = opts.autoHide
    if autoHide == nil then autoHide = 1.5 end
    return showList(owner, list, runMenuItem, {
        menu = true, anchor = anchor,
        place = (not anchor) and "cursor" or opts.anchorPoint,
        minWidth = opts.width or 150, maxWidth = opts.maxWidth or 460,
        maxRows = opts.maxRows, rowH = opts.rowHeight or (M:IsBlizzard() and 22 or 24),
        fontSize = opts.fontSize or 12,
        title = opts.title, subtitle = opts.subtitle, titleColor = opts.titleColor,
        actions = opts.actions, refresh = fetch,
        autoHide = autoHide or nil, clickAway = opts.clickAway ~= false,
        strata = opts.strata, edgeColor = opts.edgeColor, clamp = true,
        scale = opts.scale, onClose = opts.onClose,
    })
end

--- A line of text under an open menu's items (a "That name is taken"),
--- or none (nil / ""). color: a colour table (default the danger red).
function W:MenuStatus(text, color)
    local p = popup
    if not (p and p:IsShown() and p.fgMenu) then return end
    if not p.mstatus then
        p.mstatus = M:Label(p, "", "body", 11, M.color.danger)
        p.mstatus:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 10, 8)
        p.mstatus:SetPoint("RIGHT", p, "RIGHT", -10, 0)
        p.mstatus:SetJustifyH("LEFT")
    end
    local has = text and text ~= ""
    p.mstatus:SetText(text or "")
    p.mstatus:SetTextColor(unpackColor(color or M.color.danger))
    p.mstatus:SetShown(has and true or false)
    p:SetHeight((p.fgBaseHeight or p:GetHeight()) + (has and 18 or 0))
end

--- Re-read an open menu's items (its items function) and redraw it, kept
--- open - after its text box's onEnter added something, say.
function W:MenuRefresh()
    local p = popup
    if p and p:IsShown() and p.fgMenu and p.fgReread then p.fgReread() end
end

--- Is a menu (or a dropdown's list) open? With `anchor`: opened from it.
function W:MenuOpen(anchor)
    if not (popup and popup:IsShown()) then return false end
    if anchor then return popup.owner == anchor end
    return true
end

---------------------------------------------------------------------- Toggle

--- The suite's on/off control: a checkbox in every skin, drawn by the
--- shared checkbox art (the same box the skin's menus show). ForeverForge,
--- Starship and Aurora showed a sliding pill here up to now.
---   t.checked, t:SetChecked(on, silent), onChange(checked)
---   t:Enable() / t:Disable() / t:SetEnabled(on) grey it out and back
---   t.knob is the tick (kept for callers written against the pill)
function W:Toggle(parent, onChange)
    local t = F.NewFrame("Button", nil, parent)
    local art = checkboxArt(t, 20, false)
    if art.native then
        -- The game's checkboxes carry a margin in their art: 26 square for
        -- WoW Forever's, 24 for Original WoW's.
        t:SetSize(M:IsClassic() and 24 or 26, M:IsClassic() and 24 or 26)
        art.box:SetAllPoints(t)
        local hl = t:CreateTexture(nil, "HIGHLIGHT")
        if M:IsClassic() then hl:SetTexture(M.classicArt.checkHl) else hl:SetAtlas("checkbox-minimal", false) end
        hl:SetAllPoints(t)
        hl:SetBlendMode("ADD")
        hl:SetAlpha(M:IsClassic() and 1 or 0.35)
        t.fgLook = "blizzard"
        t.fgFill = M.StubObject()
        t.fgEdge = M.StubObject()
        t.fgBackground = { SetVertexColor = function() end }
    else
        t:SetSize(20, 20)
        art.box:SetAllPoints(t)
        -- A little more to click than the box itself.
        if t.SetHitRectInsets then pcall(t.SetHitRectInsets, t, -3, -3, -3, -3) end
        -- Callers that recolour a toggle's panel reach the box.
        t.fgFill, t.fgEdge, t.fgBackground = art.box.fgFill, art.box.fgEdge, art.box.fgBackground
    end
    t.knob = art.tick

    local function paint(self)
        art:Paint(self.checked, self.fgHovered, self.fgDisabled)
    end

    function t:SetChecked(on, silent)
        self.checked = on and true or false
        paint(self)
        if not silent and onChange then onChange(self.checked) end
    end

    local nativeEnable, nativeDisable = t.Enable, t.Disable
    function t:Enable()
        if nativeEnable then nativeEnable(self) end
        self.fgDisabled = false
        paint(self)
    end
    function t:Disable()
        if nativeDisable then nativeDisable(self) end
        self.fgDisabled = true
        self.fgHovered = false
        paint(self)
    end
    function t:SetEnabled(on) if on then self:Enable() else self:Disable() end end

    -- The hover look, as fgHover (W.AttachTooltip keeps calling it when a
    -- caller adds a tooltip; a clickable label calls it too).
    t.fgHover = function(on)
        t.fgHovered = (on and not t.fgDisabled) and true or false
        paint(t)
    end
    t:SetScript("OnEnter", function(self) self.fgHover(true) end)
    t:SetScript("OnLeave", function(self) self.fgHover(false) end)
    t:SetScript("OnClick", function(self) self:SetChecked(not self.checked) end)
    t:SetChecked(false, true)
    return t
end

---------------------------------------------------------------------- Slider

--- A small square button with one glyph on it: the slider's - and +, the
--- settings rail's add and delete, arrows.
function W:IconButton(parent, glyph, size, color)
    local b = F.NewFrame("Button", nil, parent)
    b:SetSize(size or 16, size or 16)
    M:CreatePanel(b, "inset", 4)
    local fg = color or M.color.textMuted
    local label = M:Label(b, glyph, "display", math.max(9, math.floor((size or 16) * 0.8)), fg, "")
    label:SetPoint("CENTER", 0, 0)
    b.label = label
    b:SetScript("OnEnter", function(self)
        M:SetPanelBorderColor(self, M.color.accent)
        label:SetTextColor(unpackColor(M.color.textBright))
        if self.fgTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(self.fgTooltip, 1, 1, 1)
            if self.fgTooltipBody then
                local r, g, b = M:RGB(M.color.tipBody)
                GameTooltip:AddLine(self.fgTooltipBody, r, g, b, true)
            end
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        M:SetPanelBorderColor(self, M.color.border)
        label:SetTextColor(unpackColor(self.fgColor or fg))
        if self.fgTooltip then GameTooltip:Hide() end
    end)
    function b:SetGlyph(text, c)
        label:SetText(text)
        self.fgColor = c
        label:SetTextColor(unpackColor(c or fg))
    end
    function b:SetTooltip(title, body) self.fgTooltip, self.fgTooltipBody = title, body end
    return b
end

-- Blizzard's slider stepper arrow (MinimalSliderWithSteppersTemplate).
local function blizzardStepper(parent, atlas)
    local b = F.NewFrame("Button", nil, parent)
    local t = b:CreateTexture(nil, "ARTWORK")
    t:SetAtlas(atlas, true)
    t:SetPoint("CENTER", b, "CENTER", 0, 0)
    local ok, w, h = pcall(t.GetSize, t)
    if not ok or not w or w <= 0 then w, h = 11, 19 end
    b:SetSize(w + 2, h)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAtlas(atlas, true)
    hl:SetPoint("CENTER", b, "CENTER", 0, 0)
    hl:SetBlendMode("ADD")
    hl:SetAlpha(0.4)
    return b
end

--- How many decimals a step needs: 1 -> 0, 0.5 -> 1, 0.05 -> 2.
local function stepDecimals(step)
    local d = 0
    while d < 4 and math.abs(step * 10 ^ d - math.floor(step * 10 ^ d + 0.5)) > 1e-6 do d = d + 1 end
    return d
end

--- A slider with a value box you can type into and a - and + either side
--- for exact one-step nudges. Dragging, clicking the track and the mouse
--- wheel all still work.
--- opts.labels = { "Off", "Every time", ... }: a slider of named steps
--- (2.9.5): the value is the step's number (1 .. #labels), the box shows
--- its name, and a typed name (or the start of one) picks that step.
function W:Slider(parent, opts)
    opts = opts or {}
    local labels = type(opts.labels) == "table" and #opts.labels > 0 and opts.labels or nil
    local minV, maxV = opts.min or 0, opts.max or 10
    local step = opts.step or 1
    if labels then minV, maxV, step = 1, #labels, 1 end
    local unit = labels and "" or (opts.unit or "")
    local decimals = labels and 0 or (opts.decimals or stepDecimals(step))

    local BTN, BTN_GAP, BOX_GAP, KNOB = 14, 4, 6, 15
    -- Blizzard's minimal slider: bar, round thumb, arrow steppers, no fill.
    -- Original WoW's slider (classic skin): bordered groove, square thumb.
    local classic = M:IsClassic()
    local blizz = M:IsBlizzard() and not classic and M:AtlasOK("Minimal_SliderBar_Button")
        and M:AtlasOK("Minimal_SliderBar_Left") and M:AtlasOK("Minimal_SliderBar_Button_Left")
    local VALUE_W = opts.valueWidth or 46
    local totalW = opts.width or 210
    local trackW = math.max(40, totalW - VALUE_W - BOX_GAP - (BTN + BTN_GAP) * 2)

    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetSize(totalW, 24)

    -- A typed value keeps up to two decimals even on a whole-number slider
    -- (omeglidan 10-18: "accept input to two decimal places"), so it shows
    -- with as many as it has.
    local function fmt(v)
        if labels then
            local i = math.max(1, math.min(#labels, math.floor((tonumber(v) or 1) + 0.5)))
            return tostring(labels[i])
        end
        local s = string.format("%." .. decimals .. "f", v)
        if decimals < 2 and math.abs((tonumber(s) or v) - v) > 1e-6 then
            s = string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")
        end
        return s
    end

    -- The typed box. It shows the value with its unit; focus it to type a
    -- number, Enter to apply, Escape to put the old one back.
    local boxHolder = F.NewFrame("Frame", nil, holder)
    boxHolder:SetSize(VALUE_W, 20)
    boxHolder:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
    if not W.InputArt(boxHolder) then M:CreatePanel(boxHolder, "inset", 4) end

    local value = F.NewFrame("EditBox", nil, boxHolder)
    value:SetPoint("TOPLEFT", boxHolder, "TOPLEFT", 3, 0)
    value:SetPoint("BOTTOMRIGHT", boxHolder, "BOTTOMRIGHT", -3, 0)
    value:SetAutoFocus(false)
    value:SetJustifyH("CENTER")
    M:ApplyFont(value, "mono", 11, "")
    value:SetTextColor(unpackColor(M.color.valueText))
    holder.valueBox = value

    local minus, plus
    if blizz then
        minus = blizzardStepper(holder, "Minimal_SliderBar_Button_Left")
        plus = blizzardStepper(holder, "Minimal_SliderBar_Button_Right")
    else
        minus = self:IconButton(holder, "-", BTN)
        plus = self:IconButton(holder, "+", BTN)
    end
    minus:SetPoint("LEFT", holder, "LEFT", 0, 0)

    -- The track gets an explicit width rather than being anchored between two
    -- points. Anchored, it reports zero width until the frame has been laid
    -- out, which put every knob at the far left and made the first click snap
    -- back to the minimum.
    local track = F.NewFrame("Frame", nil, holder)
    track:SetPoint("LEFT", minus, "RIGHT", BTN_GAP, 0)
    track:SetSize(trackW, 6)
    if blizz then
        local l = track:CreateTexture(nil, "ARTWORK")
        l:SetAtlas("Minimal_SliderBar_Left", true)
        l:SetPoint("LEFT", track, "LEFT", 0, 0)
        local r = track:CreateTexture(nil, "ARTWORK")
        r:SetAtlas("Minimal_SliderBar_Right", true)
        r:SetPoint("RIGHT", track, "RIGHT", 0, 0)
        local mid = track:CreateTexture(nil, "ARTWORK")
        mid:SetAtlas("_Minimal_SliderBar_Middle", true)
        mid:SetHorizTile(true)
        mid:SetPoint("LEFT", l, "RIGHT", 0, 0)
        mid:SetPoint("RIGHT", r, "LEFT", 0, 0)
    elseif classic then
        local A = M.classicArt
        local ok, groove = pcall(CreateFrame, "Frame", nil, track, "BackdropTemplate")
        if ok and groove and groove.SetBackdrop then
            groove:SetPoint("TOPLEFT", track, "TOPLEFT", -2, 3)
            groove:SetPoint("BOTTOMRIGHT", track, "BOTTOMRIGHT", 2, -3)
            groove:SetBackdrop({ bgFile = A.sliderBg, edgeFile = A.sliderEdge, tile = true, tileSize = 8,
                edgeSize = 8, insets = { left = 3, right = 3, top = 6, bottom = 6 } })
        else
            M:CreatePanel(track, "inset", 3)
        end
    else
        M:CreatePanel(track, "inset", 3)
    end
    plus:SetPoint("LEFT", track, "RIGHT", BTN_GAP, 0)

    local fill = track:CreateTexture(nil, "ARTWORK")
    fill:SetTexture(M.texture.slotFill)
    fill:SetVertexColor(unpackColor(M.color.accent))
    fill:SetPoint("TOPLEFT", track, "TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMLEFT", track, "BOTTOMLEFT", 1, 1)
    if blizz or classic then fill:SetAlpha(0) end

    local knob = F.NewFrame("Button", nil, holder)
    knob:SetSize(KNOB, KNOB)
    knob:SetFrameLevel(track:GetFrameLevel() + 2)

    if blizz then
        local thumb = knob:CreateTexture(nil, "OVERLAY")
        thumb:SetAtlas("Minimal_SliderBar_Button", true)
        thumb:SetPoint("CENTER", knob, "CENTER", 0, 0)
        local ok, w, h = pcall(thumb.GetSize, thumb)
        if ok and w and w > 0 then knob:SetSize(w, h) end
    elseif classic then
        local thumb = knob:CreateTexture(nil, "OVERLAY")
        thumb:SetTexture(M.classicArt.sliderKnob)
        thumb:SetSize(28, 28)
        thumb:SetPoint("CENTER", knob, "CENTER", 0, 0)
    else
        local knobRing = knob:CreateTexture(nil, "ARTWORK")
        knobRing:SetTexture(M.texture.circle)
        knobRing:SetAllPoints(knob)
        knobRing:SetVertexColor(unpackColor(M.color.accent))

        local knobCore = knob:CreateTexture(nil, "OVERLAY")
        knobCore:SetTexture(M.texture.circle)
        knobCore:SetPoint("TOPLEFT", knob, "TOPLEFT", 2, -2)
        knobCore:SetPoint("BOTTOMRIGHT", knob, "BOTTOMRIGHT", -2, 2)
        knobCore:SetVertexColor(unpackColor(M.rgb("0F1B24")))
    end

    local function clampToStep(v)
        v = math.max(minV, math.min(maxV, v))
        if step > 0 then v = math.floor((v - minV) / step + 0.5) * step + minV end
        -- 0.1 steps drift (0.30000000000000004); keep what is stored clean.
        return tonumber(string.format("%." .. decimals .. "f", v)) or v
    end

    --- In range, to two decimals, not snapped to a step: typed values and
    --- the stored value shown again.
    local function clampExact(v)
        v = math.max(minV, math.min(maxV, v))
        return tonumber(string.format("%.2f", v)) or v
    end

    local function usableWidth()
        local w = track:GetWidth()
        if not w or w <= 1 then w = trackW end
        return w - 2
    end

    local function redraw()
        local range = maxV - minV
        local pct = (range > 0) and ((holder.value - minV) / range) or 0
        local w = usableWidth() * pct
        fill:SetWidth(math.max(1, w))
        fill:SetShown(w >= 1)
        knob:ClearAllPoints()
        knob:SetPoint("CENTER", track, "LEFT", 1 + w, 0)
        if not value:HasFocus() then value:SetText(fmt(holder.value) .. unit) end
    end

    --- snap: drag, track clicks, - / + and Shift+wheel move in steps; a
    --- typed or stored value is kept as it is (to two decimals).
    function holder:SetValue(v, silent, snap)
        local before = self.value
        if snap or labels then self.value = clampToStep(tonumber(v) or minV) else self.value = clampExact(v or minV) end
        redraw()
        -- While dragging this runs every frame. Firing the callback on every
        -- one of those wrote the same value to the config dozens of times a
        -- second and made the drag feel like it was not tracking at all.
        if silent or self.value == before then return end
        if opts.onChange then opts.onChange(self.value) end
    end

    -- Recompute once the frame actually has a size, and on any later resize.
    track:SetScript("OnSizeChanged", function() if holder.value then redraw() end end)

    local function valueFromCursor()
        local x = GetCursorPosition()
        local scale = track:GetEffectiveScale()
        if not scale or scale == 0 then return holder.value end
        local left = track:GetLeft()
        if not left then return holder.value end
        local pct = ((x / scale) - left) / usableWidth()
        pct = math.max(0, math.min(1, pct))
        return minV + pct * (maxV - minV)
    end

    local dragging = false
    local function startDrag() dragging = true end
    local function stopDrag() dragging = false end

    knob:RegisterForClicks("AnyDown", "AnyUp")
    knob:SetScript("OnMouseDown", startDrag)
    knob:SetScript("OnMouseUp", stopDrag)
    knob:SetScript("OnHide", stopDrag)
    knob:SetScript("OnUpdate", function()
        if not dragging then return end
        if not IsMouseButtonDown("LeftButton") then
            dragging = false
            return
        end
        holder:SetValue(valueFromCursor(), false, true)
    end)

    track:EnableMouse(true)
    track:SetScript("OnMouseDown", function()
        holder:SetValue(valueFromCursor(), false, true)
        dragging = true
    end)
    track:SetScript("OnMouseUp", stopDrag)

    -- Scroll wheel nudges by one step, which is easier than dragging for the
    -- small ranges most of these settings use.
    -- The wheel scrolls the page the slider sits on; Shift+wheel nudges the
    -- slider. (It used to always nudge, so scrolling a long settings page
    -- stopped dead - and changed a value - whenever the pointer crossed a
    -- slider.)
    holder:EnableMouseWheel(true)
    holder:SetScript("OnMouseWheel", function(self, delta)
        if IsShiftKeyDown() then
            holder:SetValue(holder.value + delta * step, false, true)
            return
        end
        local p = self:GetParent()
        while p do
            if p.fgScrollWheel then p.fgScrollWheel(delta) return end
            p = p:GetParent()
        end
    end)

    minus:SetScript("OnClick", function() holder:SetValue(holder.value - step, false, true) end)
    plus:SetScript("OnClick", function() holder:SetValue(holder.value + step, false, true) end)

    --- A named step from typed text: its whole name, else the first that
    --- starts with it (case and spaces don't matter).
    local function labelFromText(text)
        local want = string.lower(tostring(text or "")):gsub("%s+", "")
        if want == "" then return nil end
        local first
        for i, name in ipairs(labels) do
            local have = string.lower(tostring(name)):gsub("%s+", "")
            if have == want then return i end
            if not first and have:sub(1, #want) == want then first = i end
        end
        return first
    end

    local function applyTyped(self)
        if labels then
            local i = labelFromText(self:GetText())
            self:ClearFocus()
            if i then holder:SetValue(i) end
            self:SetText(fmt(holder.value))
            return
        end
        local n = tonumber((self:GetText() or ""):match("-?%d*%.?%d+"))
        self:ClearFocus()
        if n then holder:SetValue(n) end
        self:SetText(fmt(holder.value) .. unit)
    end
    value:SetScript("OnEnterPressed", applyTyped)
    value:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        self:SetText(fmt(holder.value) .. unit)
    end)
    value:SetScript("OnEditFocusGained", function(self)
        M:SetPanelBorderColor(boxHolder, M.color.accent)
        self:SetText(fmt(holder.value))
        self:HighlightText()
    end)
    value:SetScript("OnEditFocusLost", function(self)
        M:SetPanelBorderColor(boxHolder, M.color.border)
        self:HighlightText(0, 0)
        self:SetText(fmt(holder.value) .. unit)
    end)

    --- Change the range after creation (a size slider whose limit follows
    --- its frame).
    function holder:SetRange(lo, hi)
        minV, maxV = lo, hi
        self:SetValue(self.value or lo, true)
    end

    --- Change the step (and with it the decimals shown) and the unit.
    function holder:SetStep(s, u)
        step = s or 1
        decimals = stepDecimals(step)
        unit = u or ""
    end

    holder:SetValue(opts.value or minV, true)
    return holder
end

------------------------------------------------------------------- Edit box

--- Blizzard's single-line input border (the Send Mail To / Subject boxes:
--- Interface\Common\Common-Input-Border) drawn on a holder frame, with the
--- fgFill / fgEdge contract (a bright edge colour - focus - lights it up).
--- For modules with their own input boxes. Returns true when drawn.
function W.InputArt(holder)
    if not M:IsBlizzard() then return false end
    local coords = { { 0, 0.0625 }, { 0.0625, 0.9375 }, { 0.9375, 1 } }
    local parts = {}
    for i, tc in ipairs(coords) do
        local t = holder:CreateTexture(nil, "BACKGROUND")
        t:SetTexture(ART.input)
        t:SetTexCoord(tc[1], tc[2], 0, 0.625)
        parts[i] = t
    end
    parts[1]:SetPoint("TOPLEFT", holder, "TOPLEFT", -2, 0)
    parts[1]:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", -2, 0)
    parts[1]:SetWidth(8)
    parts[3]:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 2, 0)
    parts[3]:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 2, 0)
    parts[3]:SetWidth(8)
    parts[2]:SetPoint("TOPLEFT", parts[1], "TOPRIGHT", 0, 0)
    parts[2]:SetPoint("BOTTOMRIGHT", parts[3], "BOTTOMLEFT", 0, 0)
    holder.fgLook = "blizzard"
    holder.fgFill = M.StubObject()
    holder.fgEdge = M.ArtEdgeObject(parts)
    holder.fgBackground = { SetVertexColor = function() end }
    return true
end

--- A single-line text box in the suite's look.
--- @param opts { width, height, text, placeholder, onChange(text), onEnter(text), live }
---   live = call onChange on every keystroke instead of only on Enter / focus loss
function W:EditBox(parent, opts)
    opts = opts or {}
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetSize(opts.width or 200, opts.height or 24)
    if not W.InputArt(holder) then M:CreatePanel(holder, "inset", 6) end

    local box = F.NewFrame("EditBox", nil, holder)
    box:SetPoint("TOPLEFT", holder, "TOPLEFT", 7, 0)
    box:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -7, 0)
    box:SetAutoFocus(false)
    M:ApplyFont(box, "body", opts.fontSize or 12, "")
    box:SetTextColor(unpackColor(M.color.inputText))
    box:SetText(opts.text or "")
    box:SetCursorPosition(0)

    local placeholder = M:Label(holder, opts.placeholder or "", "body", opts.fontSize or 12, M.color.textFaint, "")
    placeholder:SetPoint("LEFT", holder, "LEFT", 7, 0)
    placeholder:SetShown((opts.text or "") == "")

    local committed = opts.text or ""
    local function commit(self)
        local t = self:GetText() or ""
        if t ~= committed then
            committed = t
            if opts.onChange then opts.onChange(t) end
        end
    end

    box:SetScript("OnTextChanged", function(self, user)
        placeholder:SetShown((self:GetText() or "") == "")
        if user and opts.live then commit(self) end
        if holder.fgOnTextChanged then holder.fgOnTextChanged(self:GetText() or "", user) end
    end)
    box:SetScript("OnEnterPressed", function(self)
        commit(self)
        self:ClearFocus()
        if opts.onEnter then opts.onEnter(self:GetText() or "") end
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEditFocusGained", function() M:SetPanelBorderColor(holder, M.color.accent) end)
    box:SetScript("OnEditFocusLost", function(self)
        M:SetPanelBorderColor(holder, M.color.border)
        commit(self)
    end)

    holder.editBox = box
    function holder:GetText() return box:GetText() or "" end
    function holder:SetText(t)
        committed = t or ""
        box:SetText(committed)
        box:SetCursorPosition(0)
    end
    function holder:Focus() box:SetFocus(); box:HighlightText() end
    --- Change the grey hint shown while it's empty.
    function holder:SetPlaceholder(t)
        placeholder:SetText(t or "")
        placeholder:SetShown((box:GetText() or "") == "")
    end
    --- Put text in at the cursor, as if typed.
    function holder:Insert(t)
        box:Insert(t)
        commit(box)
    end
    return holder
end

------------------------------------------------------------- Colour swatch

--- A swatch that opens Blizzard's colour picker.
--- @param opts { get() -> {r,g,b,a}, set({r,g,b,a}), alpha = true to edit opacity, size }
--- A colour swatch that opens the colour picker.
---   opts.get / opts.set   read and write the colour
---   opts.alpha            pick opacity too
---   opts.format           "array" {r,g,b,a} (default) | "rgb" {r=,g=,b=[,a=]}
---   opts.unset            nil is a value ("Default"): drawn as emptyColor
---                         with a small x to clear it
function W:ColorSwatch(parent, opts)
    opts = opts or {}
    local rgbFormat = opts.format == "rgb"
    local EMPTY = opts.emptyColor or { 0.5, 0.5, 0.5, 0.35 }

    local function raw() return opts.get and opts.get() or nil end
    local function current()
        local c = raw()
        if c == nil then
            if opts.unset then return EMPTY[1], EMPTY[2], EMPTY[3], EMPTY[4] or 1 end
            c = { 1, 1, 1, 1 }
        end
        if rgbFormat or c.r then
            return c.r or c[1] or 1, c.g or c[2] or 1, c.b or c[3] or 1, c.a or c[4] or 1
        end
        return c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1
    end
    local function store(r, g, b, a)
        if rgbFormat then
            local c = { r = r, g = g, b = b }
            if opts.alpha then c.a = a end
            return c
        end
        return { r, g, b, opts.alpha and a or 1 }
    end

    local r0, g0, b0, a0 = current()
    local s = self:Swatch(parent, { r0, g0, b0, a0 }, opts.size or (F.Defaults and F.Defaults.swatch.row) or 20)

    if opts.unset then
        local x = F.NewFrame("Button", nil, s)
        x:SetSize(10, 10)
        x:SetPoint("LEFT", s, "RIGHT", 3, 0)
        local xl = M:Label(x, "x", "display", 10, M.color.textDim, "")
        xl:SetPoint("CENTER", 0, 0)
        x:SetScript("OnClick", function()
            if opts.set then opts.set(nil) end
            s:Refresh()
        end)
        attachTooltip(x, "Default", "Back to the default color.")
        s.clear = x
    end

    function s:Refresh()
        local r, g, b, a = current()
        self:SetColor({ r, g, b, a })
        if self.clear then self.clear:SetShown(raw() ~= nil) end
    end
    s:Refresh()

    s:SetScript("OnClick", function(self)
        local r, g, b, a = current()
        local before = raw()
        local function apply(nr, ng, nb, na)
            local c = store(nr, ng, nb, na)
            if opts.set then opts.set(c) end
            self:SetColor({ nr, ng, nb, opts.alpha and na or 1 })
            -- The setter may decline (a colour equal to the default stays unset).
            if self.clear then self.clear:SetShown(raw() ~= nil) end
        end
        local picker = ColorPickerFrame
        if not picker then return end

        local function read()
            local nr, ng, nb = picker:GetColorRGB()
            local na = a
            if opts.alpha then
                if picker.GetColorAlpha then na = picker:GetColorAlpha()
                elseif OpacitySliderFrame then na = 1 - OpacitySliderFrame:GetValue() end
            end
            return nr, ng, nb, na
        end

        if picker.SetupColorPickerAndShow then
            picker:SetupColorPickerAndShow({
                r = r, g = g, b = b, opacity = a,
                hasOpacity = opts.alpha and true or false,
                swatchFunc = function() apply(read()) end,
                opacityFunc = function() apply(read()) end,
                cancelFunc = function()
                    if before == nil and opts.unset then
                        if opts.set then opts.set(nil) end
                        self:Refresh()
                    else
                        apply(r, g, b, a)
                    end
                end,
            })
        else
            picker.func = function() apply(read()) end
            picker.opacityFunc = picker.func
            picker.cancelFunc = function() apply(r, g, b, a) end
            picker.hasOpacity = opts.alpha and true or false
            picker.opacity = 1 - a
            picker:SetColorRGB(r, g, b)
            picker:Show()
        end
    end)
    attachTooltip(s, opts.tooltipTitle or "Color", opts.tooltipBody or "Click to pick a color.")
    return s
end

------------------------------------------------------------------- Segmented

--- opts.height: the bar's height (buttons 4px less); default 30.
--- opts.fontSize / opts.pad: label size (12) and the room around each
--- label (22), for a tighter bar.
function W:Segmented(parent, values, onChange, opts)
    local H = (opts and opts.height) or 30
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(H)
    M:CreatePanel(holder, "inset")

    holder.buttons = {}
    local x = 3
    local total = 6

    for i, entry in ipairs(values) do
        local key, label = entry[1], entry[2]
        local b = F.NewFrame("Button", nil, holder)
        b:SetHeight(H - 6)
        local fs = M:Label(b, label, "body", (opts and opts.fontSize) or 12, M.color.textDim)
        fs:SetPoint("CENTER")
        b:SetWidth(fs:GetStringWidth() + ((opts and opts.pad) or 22))
        b:SetPoint("LEFT", holder, "LEFT", x, 0)

        local hl = b:CreateTexture(nil, "BACKGROUND")
        hl:SetTexture(M.texture.blank)
        hl:SetAllPoints(b)
        hl:SetVertexColor(unpackColor(M.color.accentSoft))
        M:RowHighlight(hl)
        hl:Hide()

        b.key, b.label, b.hl = key, fs, hl
        b:SetScript("OnClick", function()
            holder:SetValue(key)
            if onChange then onChange(key) end
        end)

        holder.buttons[i] = b
        x = x + b:GetWidth() + 4
        total = total + b:GetWidth() + 4
    end

    holder:SetWidth(total)

    function holder:SetValue(key, silent)
        self.value = key
        for _, b in ipairs(self.buttons) do
            if b.key == key then
                b.hl:Show()
                b.label:SetTextColor(unpackColor(M.color.valueText))
            else
                b.hl:Hide()
                -- Blizzard tabs: gold, white when picked.
                b.label:SetTextColor(unpackColor(M:IsBlizzard() and M.color.title or M.color.textDim))
            end
        end
        if not silent and onChange then onChange(key) end
    end

    return holder
end

------------------------------------------------------------- Bar picker

--- The suite's one bar picker: every bar in core's registry (M:BarEntries),
--- each drawn as a bar with its name on it, in the skin's dropdown.
---   opts.get()/opts.set(v)  the stored value
---   opts.format  "name" (default): a bar name (the UI module's style)
---                "entry": { kind = "file"|"atlas", value } (Skill Tracker, Info Panels)
---   opts.inherit   a first item meaning "use the global one" (value nil);
---                  true or the label to show
---   opts.solid     a first item "Solid" (value nil) - a plain colour fill
---   opts.width, opts.height, opts.compact, opts.listWidth, opts.onChanged
function W:BarPicker(parent, opts)
    opts = opts or {}
    local asEntry = opts.format == "entry"
    local INHERIT = "__inherit"
    local function labelFor(v)
        if v == nil then
            if opts.solid then return "Solid" end
            if opts.inherit then
                return type(opts.inherit) == "string" and opts.inherit
                    or (F.Defaults and F.Defaults.inheritLabel) or "Use global"
            end
            return ""
        end
        if asEntry then
            local e = M:BarEntryFor(v)
            return e and e.name or "Custom"
        end
        -- A name saved before a rename ("(Grey)") shows as today's name.
        return M.BarName and M:BarName(v) or v
    end
    local function selected(e, v)
        if v == nil then return false end
        if asEntry then return type(v) == "table" and e.kind == v.kind and e.value == v.value end
        return e.name == (M.BarName and M:BarName(v) or v)
    end
    local d
    d = self:Dropdown(parent, {
        width = opts.width or 178, height = opts.height or 30, compact = opts.compact,
        listWidth = opts.listWidth or math.max(opts.width or 178, 220),
        items = function()
            local v = opts.get and opts.get()
            local items = {}
            if opts.inherit or opts.solid then
                items[1] = { key = INHERIT, name = labelFor(nil), selected = v == nil }
            end
            for _, e in ipairs(M:BarEntries()) do
                items[#items + 1] = {
                    key = e.name, name = e.name, entry = e, selected = selected(e, v),
                    atlas = e.kind == "atlas" and e.value or nil,
                    texture = e.kind == "file" and e.value or nil,
                }
            end
            return items
        end,
        onSelect = function(item)
            local v
            if item.key ~= INHERIT then
                v = asEntry and { kind = item.entry.kind, value = item.entry.value } or item.entry.name
            end
            if opts.set then opts.set(v) end
            d:SetSelected(labelFor(v))
            if opts.onChanged then opts.onChanged(v) end
        end,
    })
    function d:Refresh() self:SetSelected(labelFor(opts.get and opts.get())) end
    d:Refresh()
    return d
end

------------------------------------------------------------- Arrow buttons

--- An up/down pair for reordering a list line. Returns holder, up, down.
function W:ArrowButtons(parent, onUp, onDown, size)
    size = size or 16
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetSize(size * 2 + 2, size)
    local function arrow(tex)
        local b = self:IconButton(holder, "", size)
        local t = b:CreateTexture(nil, "OVERLAY")
        t:SetTexture(tex)
        t:SetSize(size - 4, size - 4)
        t:SetPoint("CENTER", b, "CENTER", 0, 0)
        t:SetDesaturated(true)
        t:SetVertexColor(unpackColor(M.color.textMuted))
        return b
    end
    local up = arrow(ARROW_UP)
    up:SetPoint("LEFT", holder, "LEFT", 0, 0)
    local down = arrow(ARROW_DOWN)
    down:SetPoint("LEFT", up, "RIGHT", 2, 0)
    up:SetScript("OnClick", function() if onUp then onUp() end end)
    down:SetScript("OnClick", function() if onDown then onDown() end end)
    up:SetTooltip("Move up")
    down:SetTooltip("Move down")
    holder.up, holder.down = up, down
    --- Grey out the end that can't move (the first line's up, the last
    --- line's down): holder:SetEnds(i > 1, i < #list).
    function holder:SetEnds(canUp, canDown)
        local faint = (F.Defaults and F.Defaults.disabledAlpha) or 0.4
        for b, can in pairs({ [up] = canUp ~= false, [down] = canDown ~= false }) do
            b:EnableMouse(can)
            b:SetAlpha(can and 1 or faint)
        end
    end
    return holder, up, down
end

---------------------------------------------------------------------- Tabs

-- WoW Classic: original WoW's options tab (OptionsFrameTabButtonTemplate:
-- 24px, three pieces 20 / 88 / 20). The picked tab is drawn from the active
-- art, a little lower (it joins what's under it), with a white label; the
-- others from the inactive art with gold labels. The fgEdge contract of
-- the red buttons: a bright colour = picked (W.SetButtonActive).
local TAB_COORDS = { { 0, 0.15625 }, { 0.15625, 0.84375 }, { 0.84375, 1 } }
local function classicTab(parent, text, width, h)
    local A = M.classicArt
    local b = F.NewFrame("Button", nil, parent)
    b:SetSize(width, h)
    local k = h / 24
    local cap = math.floor(20 * k + 0.5)
    local art = {}
    for i, c in ipairs(TAB_COORDS) do
        local t = b:CreateTexture(nil, "BORDER")
        t:SetTexture(A.tabIdle)
        t:SetTexCoord(c[1], c[2], 0, 1)
        art[i] = t
    end
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetTexture(A.tabHl)
    hl:SetBlendMode("ADD")
    hl:SetHeight(h)
    hl:SetPoint("LEFT", b, "LEFT", math.floor(10 * k + 0.5), -math.floor(4 * k + 0.5))
    hl:SetPoint("RIGHT", b, "RIGHT", -math.floor(10 * k + 0.5), -math.floor(4 * k + 0.5))

    local label = M:Label(b, text, "display", 11, M.color.title)
    b.label = label

    local enabled, active, hover = true, false, false
    local function paint()
        local drop = active and -math.floor(2 * k + 0.5) or 0
        for i, t in ipairs(art) do
            t:SetTexture(active and A.tabActive or A.tabIdle)
            t:ClearAllPoints()
            if i == 1 then
                t:SetPoint("TOPLEFT", b, "TOPLEFT", 0, drop)
                t:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, drop)
                t:SetWidth(cap)
            elseif i == 3 then
                t:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, drop)
                t:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, drop)
                t:SetWidth(cap)
            else
                t:SetPoint("TOPLEFT", art[1], "TOPRIGHT", 0, 0)
                t:SetPoint("BOTTOMRIGHT", art[3], "BOTTOMLEFT", 0, 0)
            end
        end
        label:ClearAllPoints()
        label:SetPoint("CENTER", b, "CENTER", 0, -math.floor((active and 2 or 3) * k + 0.5))
        local c = (not enabled and M.color.textFaint) or ((active or hover) and M.color.textBright) or M.color.title
        label:SetTextColor(unpackColor(c))
    end
    b:SetScript("OnEnter", function() hover = true paint() end)
    b:SetScript("OnLeave", function() hover = false paint() end)
    b.fgHover = function(on) hover = on and true or false paint() end

    function b:SetText(t) label:SetText(t) end
    function b:SetEnabledState(on)
        enabled = on and true or false
        self:EnableMouse(enabled)
        paint()
    end

    b.fgLook = "blizzard"
    b.fgClassicTab = true
    b.fgFill = M.StubObject()
    b.fgEdge = {
        pieces = art,
        SetColor = function(_, c)
            active = c ~= nil and (0.299 * c[1] + 0.587 * c[2] + 0.114 * c[3]) >= 0.45
            paint()
        end,
        SetShown = function(_, s) for _, t in ipairs(art) do t:SetShown(s) end end,
    }
    b.fgBackground = { SetVertexColor = function() end }
    paint()
    return b
end

--- The suite's one tab bar. items = { { key, text [, width] }, ... };
--- onSelect(key). The chosen tab is lit (W.SetButtonActive): ForeverForge's
--- accent, or in Blizzard's art the lit red button; WoW Classic draws the
--- old options tabs (at most 24px tall, 2px apart unless opts.gap says).
---   opts.height (26), opts.gap (6), opts.variant ("ghost"), opts.fontSize
--- Returns the row: row:Select(key), row:GetSelected(), row:SetTabShown(key,
--- shown), row:SetTabText(key, text), row.buttons[key].
function W:Tabs(parent, items, onSelect, opts)
    opts = opts or {}
    local h, gap = opts.height or 26, opts.gap or 6
    local classicTabs = M:IsClassic() and M:FileOK(M.classicArt.tabIdle) ~= false
        and M:FileOK(M.classicArt.tabActive) ~= false
    if classicTabs then gap = opts.gap or 2 end
    local row = F.NewFrame("Frame", nil, parent)
    row:SetHeight(h + 2)
    row.buttons, row.order = {}, {}

    local function layout()
        local x = 0
        for _, key in ipairs(row.order) do
            local b = row.buttons[key]
            if b:IsShown() then
                b:ClearAllPoints()
                b:SetPoint("LEFT", row, "LEFT", x, 0)
                x = x + b:GetWidth() + gap
            end
        end
        row:SetWidth(math.max(1, x - gap))
    end

    for _, it in ipairs(items) do
        local key, text = it[1], it[2]
        local width = it[3]
        if not width then
            -- As wide as its label (measured in the button's own font).
            local probe = M:Label(row, text or "", "display", opts.fontSize or 12, M.color.text)
            width = math.max(70, math.ceil((probe:GetStringWidth() or 40) + 28))
            probe:Hide()
        end
        local b
        if classicTabs then
            b = classicTab(row, text, width, math.min(h, 24))
        else
            b = self:Button(row, text, opts.variant or "ghost", width, h)
        end
        b.key = key
        function b:SetActive(on)
            self.active = on and true or false
            W.SetButtonActive(self, self.active)
        end
        b:HookScript("OnLeave", function(self) self:SetActive(self.active) end)
        b:SetScript("OnClick", function()
            row:Select(key)
            if onSelect then onSelect(key) end
        end)
        row.buttons[key] = b
        row.order[#row.order + 1] = key
    end
    layout()

    function row:Select(key)
        self.selected = key
        for k, b in pairs(self.buttons) do b:SetActive(k == key) end
    end
    function row:GetSelected() return self.selected end
    function row:SetTabShown(key, shown)
        local b = self.buttons[key]
        if b then b:SetShown(shown) layout() end
    end
    function row:SetTabText(key, text)
        local b = self.buttons[key]
        if b then b:SetText(text) end
    end
    return row
end

-------------------------------------------------------------------- Dialog

-- The suite's one dialog box (a question, an amount, a line of text), in
-- the skin's dialog frame. Reused: only one is up at a time.
local dialog

local function buildDialog()
    local f = F.NewFrame("Frame", "ForeverForgeDialog", UIParent)
    f:SetSize(400, 170)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 140)
    M:CreatePanel(f, "dialog")
    f:Hide()
    f.title = M:Label(f, "", "display", 15, M.color.textBright)
    f.text = M:Label(f, "", "body", 13, M.color.text)
    f.text:SetWordWrap(true)
    f.amount = M:Label(f, "", "display", 26, M.color.gold)
    f.after = M:Label(f, "", "body", 12, M.color.textDim)
    f.box = W:EditBox(f, { width = 344, height = 26, fontSize = 13,
        onEnter = function() if f.buttons[1] and f.buttons[1]:IsShown() then f.buttons[1]:Click() end end })
    -- Buttons are made per variant (primary, ghost, danger...) and reused:
    -- f.pool[variant] = { button, ... }. f.buttons = this question's, in order.
    f.pool, f.buttons = {}, {}
    f.cancel = W:Button(f, "CANCEL", "ghost", 100, 28)
    f.cancel:SetScript("OnClick", function() f:Hide() end)
    f.queue = {}
    f:SetScript("OnHide", function()
        local onCancel = not f.chosen and f.onCancel
        f.fns, f.onCancel, f.chosen = nil, nil, nil
        if onCancel then onCancel() end
        -- The next question that waited for this one.
        if #f.queue > 0 then
            C_Timer.After(0, function()
                if not f:IsShown() and #f.queue > 0 then W:Dialog(table.remove(f.queue, 1)) end
            end)
        end
    end)
    -- Escape cancels it (UI/Window.lua: never the game's UISpecialFrames).
    if F.CloseOnEscape then F.CloseOnEscape(f) end
    return f
end

--- A button of the given variant for this question (made once, reused).
local function dialogButton(f, variant, used)
    f.pool[variant] = f.pool[variant] or {}
    used[variant] = (used[variant] or 0) + 1
    local b = f.pool[variant][used[variant]]
    if not b then
        b = W:Button(f, "", variant, 120, 28)
        b:SetScript("OnClick", function(self)
            local fn = f.fns and f.fns[self.fgIndex]
            local value = f.box:IsShown() and f.box:GetText() or nil
            f.chosen = true
            f:Hide()
            if fn then fn(value) end
        end)
        f.pool[variant][used[variant]] = b
    end
    return b
end

--- Show the dialog.
---   opts.title, opts.text
---   opts.amount       big gold line (a string, e.g. money already formatted)
---   opts.after        small line under it; opts.afterColor its colour
---   opts.input        { default, maxLetters, numeric } - a line of text,
---                     handed to the button's function
---   opts.buttons      { { text, variant, fn(value) [, width] }, ... } (1 to
---                     3); the first is the main one (Enter in the text
---                     box). variant: "primary" (default first), "ghost",
---                     "danger"...; width: fitted to the text when left out
---   opts.replace      close a question already showing (as Cancel) instead
---                     of waiting for it - by default a new question waits
---                     its turn, so none is ever lost
---   opts.cancelText   "CANCEL"; opts.noCancel to leave it out
---   opts.onCancel     Cancel, Escape or the box closing any other way
---   opts.owner        a window (the box takes its scale) or a scale;
---                     default the settings scale
--- Blizzard skins: everything centred, like the game's dialogs.
function W:Dialog(opts)
    opts = opts or {}
    dialog = dialog or buildDialog()
    local f = dialog
    if f:IsShown() then
        if not opts.replace then
            -- One question at a time: this one is asked when that one closes.
            -- (Nothing is returned: the box on screen isn't this question.)
            table.insert(f.queue, opts)
            return nil
        end
        f:Hide()
    end
    local centred = M:IsBlizzard()
    local PAD, BH = 18, 28

    f.title:SetText(opts.title or "")
    f.text:SetText(opts.text or "")
    f.title:ClearAllPoints()
    f.text:ClearAllPoints()
    if centred then
        f.title:SetPoint("TOP", f, "TOP", 0, -(M.metrics.t + 12))
        f.title:SetPoint("LEFT", f, "LEFT", PAD, 0)
        f.title:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
        f.title:SetJustifyH("CENTER")
        f.text:SetJustifyH("CENTER")
    else
        f.title:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -16)
        f.title:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
        f.title:SetJustifyH("LEFT")
        f.text:SetJustifyH("LEFT")
    end
    f.text:SetPoint("TOP", f.title, "BOTTOM", 0, -10)
    f.text:SetPoint("LEFT", f, "LEFT", PAD + (centred and 4 or 0), 0)
    f.text:SetPoint("RIGHT", f, "RIGHT", -PAD - (centred and 4 or 0), 0)

    local below = f.text
    local h = (centred and (M.metrics.t + 12) or 16) + 18 + 10 + (f.text:GetStringHeight() or 16)
    if opts.amount then
        f.amount:SetText(opts.amount)
        f.amount:ClearAllPoints()
        f.amount:SetPoint("TOP", below, "BOTTOM", 0, -12)
        f.amount:SetPoint("LEFT", f, "LEFT", PAD, 0)
        f.amount:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
        f.amount:SetJustifyH("CENTER")
        f.amount:Show()
        below = f.amount
        h = h + 12 + 28
        if opts.after then
            f.after:SetText(opts.after)
            f.after:SetTextColor(unpackColor(opts.afterColor or M.color.textDim))
            f.after:ClearAllPoints()
            f.after:SetPoint("TOP", f.amount, "BOTTOM", 0, -6)
            f.after:Show()
            below = f.after
            h = h + 22
        else
            f.after:Hide()
        end
    else
        f.amount:Hide()
        f.after:Hide()
    end
    if opts.input then
        f.box:ClearAllPoints()
        f.box:SetPoint("TOP", below, "BOTTOM", 0, -10)
        f.box:SetPoint("LEFT", f, "LEFT", PAD, 0)
        f.box:SetText(opts.input.default or "")
        if f.box.editBox then
            f.box.editBox:SetMaxLetters(opts.input.maxLetters or 0)
            if f.box.editBox.SetNumeric then f.box.editBox:SetNumeric(opts.input.numeric and true or false) end
        end
        f.box:Show()
        h = h + 10 + 30
    else
        f.box:Hide()
    end
    h = h + 16 + BH + 16

    -- Buttons: the main one first. Centred in a row (Blizzard), or
    -- right-aligned with Cancel last (ForeverForge).
    local specs = opts.buttons or { { "OK", "primary" } }
    f.fns = {}
    for _, list in pairs(f.pool) do for _, b in ipairs(list) do b:Hide() end end
    wipe(f.buttons)
    local shown, used = {}, {}
    for i = 1, math.min(3, #specs) do
        local spec = specs[i]
        local b = dialogButton(f, spec[2] or (i == 1 and "primary" or "ghost"), used)
        b.fgIndex = i
        b:SetText(spec[1] or "OK")
        -- As wide as its label needs (at least 110), or the width asked for.
        local w = spec[4]
        if not w then
            local fs = b.label or (b.GetFontString and b:GetFontString())
            w = math.max(110, math.ceil(((fs and fs:GetStringWidth()) or 60) + 34))
        end
        b:SetWidth(w)
        f.fns[i] = spec[3]
        b:Show()
        f.buttons[i] = b
        shown[#shown + 1] = b
    end
    if opts.noCancel then
        f.cancel:Hide()
    else
        f.cancel:SetText(opts.cancelText or "CANCEL")
        f.cancel:Show()
        shown[#shown + 1] = f.cancel
    end
    local total = 0
    for _, b in ipairs(shown) do total = total + b:GetWidth() + 8 end
    total = total - 8
    local x = centred and -total / 2 or nil
    for i, b in ipairs(shown) do
        b:ClearAllPoints()
        if centred then
            b:SetPoint("BOTTOMLEFT", f, "BOTTOM", x, 16)
            x = x + b:GetWidth() + 8
        elseif i == 1 then
            -- Right-aligned: lay out from the right edge, last button outermost.
            local right = -14
            for j = #shown, 1, -1 do
                shown[j]:ClearAllPoints()
                shown[j]:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", right, 14)
                right = right - shown[j]:GetWidth() - 8
            end
            break
        end
    end

    f:SetWidth(math.max(380, opts.width or 400))
    f:SetHeight(math.max(140, h))
    -- Which question this is and its height before the floor, for
    -- W:SetDialogText.
    f.fgOpts, f.fgRawH = opts, h
    f.onCancel = opts.onCancel
    f.chosen = nil

    -- The asking window's scale (kept in the same place on screen).
    local owner = opts.owner
    local s
    if type(owner) == "number" then
        s = owner
    elseif owner and owner.GetEffectiveScale then
        s = owner:GetEffectiveScale() / UIParent:GetEffectiveScale()
    else
        s = F.Scale and F.Scale.Settings() or 1
    end
    f:SetScale(s)
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 140 / s)
    f:Show()
    f:Raise()
    if opts.input and f.box.Focus then f.box:Focus() end
    return f
end

--- Close the dialog (as Cancel). `all` also drops the questions waiting.
function W:HideDialog(all)
    if not dialog then return end
    if all then wipe(dialog.queue) end
    if dialog:IsShown() then dialog:Hide() end
end

--- Change a question's text while it's up, or while it waits its turn
--- (`opts`: the table it was asked with). The box grows or shrinks to fit.
--- Returns true when it's the one on screen.
function W:SetDialogText(opts, text)
    if type(opts) ~= "table" then return false end
    -- A waiting question shows the new text when its turn comes.
    opts.text = text
    local f = dialog
    if not (f and f:IsShown() and f.fgOpts == opts) then return false end
    local before = f.text:GetStringHeight() or 16
    f.text:SetText(text or "")
    local after = f.text:GetStringHeight() or 16
    f.fgRawH = (f.fgRawH or 140) + after - before
    f:SetHeight(math.max(140, f.fgRawH))
    return true
end

--- Drop questions still waiting their turn that `owns(opts)` says are
--- yours (the shop's, when it closes), without touching the one on screen.
function W:DropQueuedDialogs(owns)
    if not dialog then return end
    for i = #dialog.queue, 1, -1 do
        if owns(dialog.queue[i]) then table.remove(dialog.queue, i) end
    end
end

--- A yes/no question in the suite's dialog.
--- W:Confirm("Clear the list?", onYes [, onNo [, opts]])
---   opts.title, opts.yesText ("YES"), opts.noText ("CANCEL"), opts.owner,
---   opts.amount / opts.after (see W:Dialog)
function W:Confirm(text, onYes, onNo, opts)
    opts = opts or {}
    return self:Dialog({
        title = opts.title or "Are you sure?", text = text,
        amount = opts.amount, after = opts.after, afterColor = opts.afterColor,
        buttons = { { opts.yesText or "YES", "primary", function() if onYes then onYes() end end } },
        cancelText = opts.noText, onCancel = onNo, owner = opts.owner, replace = opts.replace,
    })
end

--- Ask for a line of text. onOK(text) runs on OK or Enter.
--- W:Prompt(title, text, default, okText, onOK [, opts])  opts: maxLetters,
--- numeric, owner
function W:Prompt(title, text, default, okText, onOK, opts)
    opts = opts or {}
    return self:Dialog({
        title = title, text = text, owner = opts.owner,
        input = { default = default, maxLetters = opts.maxLetters, numeric = opts.numeric },
        buttons = { { okText or "OK", "primary", function(v) if onOK then onOK(v) end end } },
        onCancel = opts.onCancel, replace = opts.replace,
    })
end

---------------------------------------------------------------------- Swatch

function W:Swatch(parent, color, size)
    local s = F.NewFrame("Button", nil, parent)
    s:SetSize(size or 22, size or 22)
    M:CreatePanel(s, "inset")
    s.fgBackground:SetVertexColor(unpackColor(color))
    M:SetPanelBorderColor(s, M.rgb("FFFFFF", 0.18))
    function s:SetColor(c)
        self.fgBackground:SetVertexColor(unpackColor(c))
    end
    return s
end

------------------------------------------------------------------ Search box

function W:SearchBox(parent, opts)
    opts = opts or {}
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(32)
    -- Blizzard: the search box of the game's own bags and settings - input
    -- border, magnifying glass, a little shorter.
    local blizz = W.InputArt(holder)
    local textX = 11
    if blizz then
        holder:SetHeight(24)
        if M:AtlasOK("common-search-magnifyingglass") then
            local glass = holder:CreateTexture(nil, "OVERLAY")
            glass:SetAtlas("common-search-magnifyingglass", false)
            glass:SetSize(11, 11)
            glass:SetPoint("LEFT", holder, "LEFT", 5, -1)
            glass:SetVertexColor(0.8, 0.8, 0.8, 1)
            textX = 20
        end
    else
        M:CreatePanel(holder, "inset")
    end

    local box = F.NewFrame("EditBox", nil, holder)
    box:SetPoint("LEFT", holder, "LEFT", textX, 0)
    box:SetPoint("RIGHT", holder, "RIGHT", -60, 0)
    box:SetHeight(20)
    box:SetAutoFocus(false)
    M:ApplyFont(box, "body", blizz and 12 or 14)
    box:SetTextColor(unpackColor(M.color.inputText))

    local placeholder = M:Label(holder, opts.placeholder or "Search all settings", "body", blizz and 12 or 14, M.color.textFaint)
    placeholder:SetPoint("LEFT", holder, "LEFT", textX, 0)

    -- Clears the box in one click. Only shown while there is text to clear.
    local clear = F.NewFrame("Button", nil, holder)
    clear:SetSize(20, 20)
    clear:SetPoint("RIGHT", holder, "RIGHT", -6, 0)
    local clearX = M:Label(clear, "\195\151", "display", 15, M.color.textFaint)
    clearX:SetPoint("CENTER", 0, 0)
    clear:SetScript("OnEnter", function() clearX:SetTextColor(unpackColor(M.color.accent)) end)
    clear:SetScript("OnLeave", function() clearX:SetTextColor(unpackColor(M.color.textFaint)) end)
    clear:SetScript("OnClick", function()
        box:SetText("")
        box:ClearFocus()
    end)
    clear:Hide()

    local hint = M:Label(holder, "", "mono", 10, M.color.accent)
    hint:SetPoint("RIGHT", clear, "LEFT", -4, 0)

    local function refreshPlaceholder()
        if box:GetText() ~= "" then
            placeholder:Hide()
            clear:Show()
        else
            placeholder:Show()
            clear:Hide()
        end
    end

    box:SetScript("OnTextChanged", function(self)
        refreshPlaceholder()
        if opts.onChange then opts.onChange(self:GetText()) end
    end)
    box:SetScript("OnEditFocusGained", function() M:SetPanelBorderColor(holder, M.color.accent) end)
    box:SetScript("OnEditFocusLost", function() M:SetPanelBorderColor(holder, M.color.border) end)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
        if opts.onEscape then opts.onEscape() end
    end)
    box:SetScript("OnEnterPressed", function(self)
        if opts.onEnter then opts.onEnter(self:GetText()) end
    end)

    holder.editBox = box
    holder.hint = hint
    function holder:SetHint(text) hint:SetText(text or "") end
    function holder:GetText() return box:GetText() end
    function holder:SetText(t) box:SetText(t or ""); refreshPlaceholder() end
    function holder:Focus() box:SetFocus() end

    return holder
end

------------------------------------------------------------------ Scroll list

--- A plain vertical scroll area. Returns the outer frame; add children to
--- frame.content and call frame:UpdateHeight(px). opts.scrollbar adds a
--- clickable scrollbar down the right edge.
function W:ScrollArea(parent, opts)
    local scroll = F.NewFrame("ScrollFrame", nil, parent)
    local content = F.NewFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    scroll.content = content

    -- The content may be scaled down (the settings pane's content scale), so
    -- its height and width are converted between its own units and ours.
    local function contentScale()
        local s = content:GetScale()
        return (s and s > 0) and s or 1
    end

    -- How far the page can scroll. The offset is in the CONTENT's own units,
    -- so with the content scaled down it is height - view / scale. 1.19.0
    -- worked it out in screen units and stopped a fifth of the page short.
    -- The game's own figure is used when it has one; ours is the fallback.
    local function maxScroll()
        if scroll.UpdateScrollChildRect then pcall(scroll.UpdateScrollChildRect, scroll) end
        local range = scroll.GetVerticalScrollRange and scroll:GetVerticalScrollRange()
        local ours = math.max(0, (content:GetHeight() or 0) - (scroll:GetHeight() or 0) / contentScale())
        -- Content made LARGER than 100%: the game's figure stops short of the
        -- bottom (Dii 11-18: "over 100% it won't scroll down to show all the
        -- options") - so whichever reaches further.
        if type(range) == "number" and range > 0 then return math.max(range, ours) end
        return ours
    end

    local function wheel(delta)
        local cur = scroll:GetVerticalScroll()
        scroll:SetVerticalScroll(math.max(0, math.min(maxScroll(), cur - delta * 40 / contentScale())))
    end
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta) wheel(delta) end)
    -- Controls inside that take the wheel themselves (sliders) hand it on.
    content.fgScrollWheel = wheel

    function scroll:UpdateHeight(h)
        content:SetHeight(h)
        content:SetWidth((self:GetWidth() or 1) / contentScale())
        -- The game works the new range out on the next frame.
        if scroll.fgUpdateBar then C_Timer.After(0, scroll.fgUpdateBar) end
    end

    --- Shrink or grow everything inside, keeping it the full width.
    function scroll:SetContentScale(s)
        content:SetScale(s)
        content:SetWidth((self:GetWidth() or 1) / contentScale())
        if scroll.fgUpdateBar then scroll.fgUpdateBar() end
    end

    if opts and opts.scrollbar then W.AddScrollBar(scroll, maxScroll, contentScale) end
    return scroll
end

--- Is WoW Classic's old scrollbar art in use (arrow buttons and the knob)?
local function classicScrollArt()
    local A = M.classicArt
    return M:IsClassic() and M:FileOK(A.scrollKnob) ~= false and M:FileOK(A.scrollUp .. "Up") ~= false
        and M:FileOK(A.scrollDown .. "Up") ~= false
end

--- How wide W.AddScrollBar's bar is in this skin: 16 in WoW Classic (the
--- old bar with its arrow buttons), 8 elsewhere. Leave this much room right
--- of a scroll area's content.
function W.ScrollBarWidth()
    return classicScrollArt() and 16 or 8
end

--- A slim scrollbar down the right edge of a scroll area: drag the thumb,
--- or click above / below it to move a page. Only shown when there's more
--- than fits. (Long settings pages, MacDuff's suggestion.)
--- WoW Classic: original WoW's bar - an arrow button at each end (a click
--- scrolls a step; greyed at that end) and the round knob, 16px wide over
--- a dark track. scroll.fgBarWidth says how wide it is.
function W.AddScrollBar(scroll, maxScroll, contentScale)
    local parent = scroll:GetParent()
    local blizz = M:IsBlizzard()
    local classic = classicScrollArt()
    local A = M.classicArt
    local BAR_W = classic and 16 or 8
    local ARROW_H = classic and 14 or 0     -- the old buttons are 18 x 16, drawn compact
    local KNOB_H = 20                       -- the old knob keeps its size
    scroll.fgBarWidth = BAR_W

    local bar = F.NewFrame("Frame", nil, parent)
    bar:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 0, -2)
    bar:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 0, 2)
    bar:SetWidth(BAR_W)
    bar:SetFrameLevel(scroll:GetFrameLevel() + 30)
    bar:EnableMouse(true)
    bar:Hide()
    local track = bar:CreateTexture(nil, "BACKGROUND")
    if classic then
        track:SetPoint("TOPLEFT", bar, "TOPLEFT", 1, -ARROW_H)
        track:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -1, ARROW_H)
        track:SetColorTexture(0, 0, 0, 0.5)
    else
        track:SetAllPoints(bar)
        track:SetColorTexture(0, 0, 0, blizz and 0.35 or 0.3)
    end

    local thumb = F.NewFrame("Button", nil, bar)
    thumb:SetWidth(BAR_W)
    thumb:EnableMouse(true)
    local face = thumb:CreateTexture(nil, "ARTWORK")
    face:SetAllPoints(thumb)
    local idle = blizz and { 0.62, 0.52, 0.32, 0.85 } or { M.color.textMuted[1], M.color.textMuted[2], M.color.textMuted[3], 0.6 }
    local lit = blizz and { 0.95, 0.80, 0.40, 1 } or { M.color.accent[1], M.color.accent[2], M.color.accent[3], 0.95 }
    local function paint(c) face:SetColorTexture(c[1], c[2], c[3], c[4]) end
    if classic then
        face:SetTexture(A.scrollKnob)
        face:SetTexCoord(0.20, 0.80, 0.125, 0.875)
        idle, lit = { 0.85, 0.85, 0.85, 1 }, { 1, 1, 1, 1 }
        paint = function(c) face:SetVertexColor(c[1], c[2], c[3], c[4]) end
    end
    paint(idle)

    local dragging

    local function geometry()
        local max = maxScroll()
        local trackH = math.max(0, (bar:GetHeight() or 0) - 2 * ARROW_H)
        local view = scroll:GetHeight() or 0
        local total = view + max * contentScale()
        local thumbH
        if classic then
            thumbH = KNOB_H
        else
            thumbH = (total > 0) and math.max(24, math.floor(trackH * view / total)) or trackH
        end
        return max, trackH, math.min(thumbH, trackH)
    end

    -- A step up or down (the arrow buttons): the scroll area's own wheel
    -- step when it has one.
    local function step(delta)
        local wheel = scroll.content and scroll.content.fgScrollWheel
        if wheel then wheel(delta) return end
        local max = maxScroll()
        local cur = scroll:GetVerticalScroll() or 0
        scroll:SetVerticalScroll(math.max(0, math.min(max, cur - delta * 40 / contentScale())))
    end

    local up, down
    if classic then
        local function arrow(base, delta, point)
            local b = F.NewFrame("Button", nil, bar)
            b:SetSize(BAR_W, ARROW_H)
            b:SetPoint(point, bar, point, 0, 0)
            for _, s in ipairs({ { "Up", "Normal" }, { "Down", "Pushed" }, { "Disabled", "Disabled" }, { "Highlight", "Highlight" } }) do
                local t = b:CreateTexture(nil, (s[2] == "Highlight") and "HIGHLIGHT" or "ARTWORK")
                t:SetTexture(base .. s[1])
                t:SetTexCoord(0.20, 0.80, 0.25, 0.75)
                t:SetAllPoints(b)
                if s[2] == "Highlight" then
                    t:SetBlendMode("ADD")
                    b:SetHighlightTexture(t)
                elseif s[2] == "Normal" then
                    b:SetNormalTexture(t)
                elseif s[2] == "Pushed" then
                    b:SetPushedTexture(t)
                else
                    b:SetDisabledTexture(t)
                end
            end
            b:SetScript("OnClick", function() step(delta) end)
            return b
        end
        up = arrow(A.scrollUp, 1, "TOP")
        down = arrow(A.scrollDown, -1, "BOTTOM")
    end

    local function update()
        local max, trackH, thumbH = geometry()
        if max <= 0.5 or trackH <= 0 then bar:Hide() return end
        bar:Show()
        thumb:SetHeight(thumbH)
        local cur = math.max(0, math.min(max, scroll:GetVerticalScroll() or 0))
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", bar, "TOP", 0, -(ARROW_H + (trackH - thumbH) * cur / max))
        if up then
            up:SetEnabled(cur > 0.5)
            down:SetEnabled(cur < max - 0.5)
        end
    end
    scroll.fgUpdateBar = update

    local function cursorY()
        local _, y = GetCursorPosition()
        return y / (bar:GetEffectiveScale() or 1)
    end

    thumb:SetScript("OnEnter", function() paint(lit) end)
    thumb:SetScript("OnLeave", function() if not dragging then paint(idle) end end)
    thumb:SetScript("OnMouseDown", function()
        dragging = { y = cursorY(), from = scroll:GetVerticalScroll() or 0 }
        paint(lit)
    end)
    thumb:SetScript("OnMouseUp", function()
        dragging = nil
        if not thumb:IsMouseOver() then paint(idle) end
    end)
    thumb:SetScript("OnUpdate", function()
        if not dragging then return end
        if not IsMouseButtonDown("LeftButton") then
            dragging = nil
            if not thumb:IsMouseOver() then paint(idle) end
            return
        end
        local max, trackH, thumbH = geometry()
        local room = trackH - thumbH
        if room <= 0 then return end
        local dy = dragging.y - cursorY()
        scroll:SetVerticalScroll(math.max(0, math.min(max, dragging.from + dy * max / room)))
    end)
    -- A click on the track moves a page toward it.
    bar:SetScript("OnMouseDown", function()
        local max = maxScroll()
        if max <= 0 then return end
        local page = (scroll:GetHeight() or 0) / contentScale() * 0.9
        local top = thumb:GetTop() or 0
        local cur = scroll:GetVerticalScroll() or 0
        local delta = (cursorY() > top) and -page or page
        scroll:SetVerticalScroll(math.max(0, math.min(max, cur + delta)))
    end)
    bar:EnableMouseWheel(true)
    bar:SetScript("OnMouseWheel", function(_, delta)
        if scroll.content.fgScrollWheel then scroll.content.fgScrollWheel(delta) end
    end)

    scroll:HookScript("OnVerticalScroll", update)
    scroll:HookScript("OnScrollRangeChanged", update)
    scroll:HookScript("OnSizeChanged", update)
    scroll:HookScript("OnShow", update)
end

---------------------------------------------------------------- Virtual list

--- A scrolling list with a fixed pool of rows - fast with hundreds of
--- items (recipes, auctions, macros): only the rows on screen exist, and
--- scrolling redraws them with the next items. The mouse wheel scrolls; the
--- thin thumb down the right edge shows where you are and can be dragged,
--- and a click above or below it moves a page.
--- opts:
---   rowHeight (28)
---   build(row)                 make a row's pieces (once per row)
---   update(row, item, index)   show an item on a row
---   click(row, item, button)   left or right click
---   enter(row, item), leave(row)   hover (the tooltip is hidden on leave)
---   drag(row, item)            left-button drag
---   isSelected(item)           the picked one(s) stay lit
---   onNearEnd()                scrolled to within 5 rows of the end (load
---                              more)
---   wheelStep (3)              rows per wheel click
---   panel = true               the list sits in its own inset panel, rows
---                              4px inside it (Auction's look)
---   inset = false              no Blizzard inset box (Blizzard skins draw
---                              the game's dark inset box behind the rows;
---                              WoW Classic its old bordered box)
---   stripe = true              every other row banded (M:RowStripe)
---   selectLayer = true         a separate selected wash (row.sel) under the
---                              hover one (row.hl, then blue); selectAtlas =
---                              Blizzard art for it ("auctionhouse-ui-row-select")
---   thumbWidth (3; panel 5), gutter (room right of the rows: 6; panel 11)
---                              WoW Classic: the old knob, at least 12 wide,
---                              and the gutter widened to fit it
--- A row: row.item, row.index, row.hl (hover / selected), row.sel, row.stripe.
--- list:SetItems(items, keepOffset), list:Refresh(), list:ScrollTo(index),
--- list:VisibleCount(), list:SetRowHeight(h), list:RowHeight();
--- list.items, list.offset, list.rows.
function W:VirtualList(parent, opts)
    opts = opts or {}
    local blizz = M:IsBlizzard()
    local list = F.NewFrame("Frame", nil, parent)
    local pad = 0
    if opts.panel then
        M:CreatePanel(list, "inset")
        pad = 4
    elseif blizz and opts.inset ~= false then
        -- The game's inset box (InsetFrameTemplate: dark fill, thin inner
        -- edge) on the list's own bottom layer, reaching 4px past its rows:
        -- it shows and hides with the list and always draws under the rows.
        local out = 4
        local fill = list:CreateTexture(nil, "BACKGROUND", nil, -8)
        fill:SetTexture(M.texture.blank)
        fill:SetVertexColor(unpackColor(M.color.inset))
        fill:SetPoint("TOPLEFT", list, "TOPLEFT", -out, out)
        fill:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", out, -out)
        list.box = { fill = fill }
        if M:IsClassic() then
            -- Original WoW: the old box this skin draws for an inset (the
            -- tooltip border round it), on a frame at the list's own level
            -- so it stays under the rows.
            local box = F.NewFrame("Frame", nil, list)
            box:SetPoint("TOPLEFT", list, "TOPLEFT", -out, out)
            box:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", out, -out)
            local function relevel() box:SetFrameLevel(list:GetFrameLevel()) end
            relevel()
            list:HookScript("OnShow", relevel)
            M:CreatePanel(box, "inset")
            list.box.frame = box
        elseif M:AtlasOK("UI-Frame-InnerTopLeft") then
            local s = M:BlizzardSlice(list, M.SLICES.inner, "BACKGROUND", -7)
            local function move(piece, point, x, y)
                piece:ClearAllPoints()
                piece:SetPoint(point, list, point, x, y)
            end
            move(s.TopLeftCorner, "TOPLEFT", -out, out)
            move(s.TopRightCorner, "TOPRIGHT", out, out)
            move(s.BottomLeftCorner, "BOTTOMLEFT", -out, -out - 1)
            move(s.BottomRightCorner, "BOTTOMRIGHT", out, -out - 1)
            list.box.edge = s
        end
    end
    list:EnableMouseWheel(true)
    local rh = opts.rowHeight or 28
    local thumbW = opts.thumbWidth or (opts.panel and 5 or 3)
    local gutter = opts.gutter or (opts.panel and 11 or 6)
    -- WoW Classic: the old scrollbar's round knob (it keeps its size, as
    -- it did) over a dark track; the rows leave room for it.
    local KNOB_H = 16
    local knob = M:IsClassic() and M:FileOK(M.classicArt.scrollKnob) ~= false
    if knob then
        thumbW = math.max(thumbW, 12)
        gutter = math.max(gutter, thumbW + (opts.panel and 5 or 2))
    end
    local wheelStep = opts.wheelStep or 3
    list.rows, list.items, list.offset = {}, {}, 0

    -- The thumb (and, outside a panel, its faint track) down the right.
    local barX = opts.panel and -3 or 0
    local track = list:CreateTexture(nil, "ARTWORK")
    track:SetTexture(M.texture.blank)
    if knob then
        track:SetVertexColor(0, 0, 0, 0.5)
    else
        track:SetVertexColor(unpackColor(M.color.rowLine))
    end
    track:SetWidth(thumbW)
    track:SetPoint("TOPRIGHT", list, "TOPRIGHT", barX, -pad)
    track:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", barX, pad)
    track:Hide()
    local thumb = list:CreateTexture(nil, "OVERLAY")
    if knob then
        thumb:SetTexture(M.classicArt.scrollKnob)
        thumb:SetTexCoord(0.20, 0.80, 0.125, 0.875)
        thumb:SetVertexColor(1, 1, 1, 1)
    else
        thumb:SetTexture(M.texture.blank)
        thumb:SetVertexColor(unpackColor(M.color.accentDim))
    end
    thumb:SetWidth(thumbW)
    thumb:Hide()

    local function visible()
        return math.max(1, math.floor(((list:GetHeight() or rh) - 2 * pad) / rh))
    end
    function list:VisibleCount() return visible() end

    -- The thumb can be dragged, and a click above or below it moves a page
    -- (it only showed where you were - SkullCandyEdit, 10-01). Two mouse
    -- frames in the gutter right of the rows, so they never cover a row:
    -- the whole column for page clicks, and over it the thumb's grip.
    local column = F.NewFrame("Button", nil, list)
    column:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, -pad)
    column:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 0, pad)
    column:SetWidth(gutter)
    list.scrollColumn = column
    column:Hide()
    local grip = F.NewFrame("Button", nil, column)
    grip:SetPoint("TOP", thumb, "TOP", 0, 0)
    grip:SetPoint("BOTTOM", thumb, "BOTTOM", 0, 0)
    grip:SetPoint("RIGHT", column, "RIGHT", 0, 0)
    grip:SetWidth(gutter)
    grip:SetFrameLevel(column:GetFrameLevel() + 1)

    local dragging
    local function paintThumb(lit)
        if knob then
            local v = lit and 1 or 0.85
            thumb:SetVertexColor(v, v, v, 1)
        else
            thumb:SetVertexColor(unpackColor(lit and M.color.accent or M.color.accentDim))
        end
    end
    paintThumb(false)
    local function cursorY()
        local _, y = GetCursorPosition()
        return y / (list:GetEffectiveScale() or 1)
    end
    local function scrollTo(offset)
        local maxOff = math.max(0, #list.items - visible())
        offset = math.max(0, math.min(maxOff, math.floor(offset + 0.5)))
        if offset ~= list.offset then
            list.offset = offset
            list:Refresh()
        end
    end
    grip:SetScript("OnEnter", function() paintThumb(true) end)
    grip:SetScript("OnLeave", function() if not dragging then paintThumb(false) end end)
    grip:SetScript("OnMouseDown", function()
        dragging = { y = cursorY(), from = list.offset }
        paintThumb(true)
    end)
    local function stopDrag()
        dragging = nil
        if not grip:IsMouseOver() then paintThumb(false) end
    end
    grip:SetScript("OnMouseUp", stopDrag)
    grip:SetScript("OnUpdate", function()
        if not dragging then return end
        if not IsMouseButtonDown("LeftButton") then stopDrag() return end
        local h = (list:GetHeight() or 0) - 2 * pad
        local room = h - (thumb:GetHeight() or 0)
        local maxOff = math.max(0, #list.items - visible())
        if room <= 0 or maxOff <= 0 then return end
        scrollTo(dragging.from + (dragging.y - cursorY()) * maxOff / room)
    end)
    column:SetScript("OnMouseDown", function()
        local top = thumb:GetTop() or 0
        local page = math.max(1, visible() - 1)
        scrollTo(list.offset + ((cursorY() > top) and -page or page))
    end)
    for _, f in ipairs({ column, grip }) do
        f:EnableMouseWheel(true)
        f:SetScript("OnMouseWheel", function(_, delta)
            local onWheel = list:GetScript("OnMouseWheel")
            if onWheel then onWheel(list, delta) end
        end)
    end

    local function paintHover(row, over)
        if row.sel then
            row.hl:SetShown(over and true or false)
        else
            row.hl:SetShown((over or row.selected) and true or false)
        end
    end

    local function ensureRows(n)
        for i = #list.rows + 1, n do
            local row = F.NewFrame("Button", nil, list)
            row:SetHeight(rh)
            row:SetPoint("TOPLEFT", list, "TOPLEFT", pad, -pad - (i - 1) * rh)
            row:SetPoint("RIGHT", list, "RIGHT", -gutter, 0)
            row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            if opts.drag then row:RegisterForDrag("LeftButton") end
            if opts.stripe then
                row.stripe = row:CreateTexture(nil, "BACKGROUND")
                row.stripe:SetAllPoints(row)
                M:RowStripe(row.stripe, i)
            end
            row.hl = row:CreateTexture(nil, "BACKGROUND", nil, 1)
            row.hl:SetTexture(M.texture.blank)
            row.hl:SetAllPoints(row)
            row.hl:SetVertexColor(unpackColor(opts.selectLayer and M.color.blueSoft or M.color.accentSoft))
            M:RowHighlight(row.hl)   -- Blizzard: the game's list highlight
            row.hl:Hide()
            if opts.selectLayer then
                row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 2)
                row.sel:SetTexture(M.texture.blank)
                row.sel:SetAllPoints(row)
                row.sel:SetVertexColor(unpackColor(M.color.accentSoft))
                if blizz then
                    if opts.selectAtlas and M:AtlasOK(opts.selectAtlas) then
                        row.sel:SetAtlas(opts.selectAtlas, false)
                        row.sel:SetBlendMode("ADD")
                        row.sel:SetVertexColor(1, 1, 1, 1)
                    else
                        M:RowHighlight(row.sel)
                    end
                end
                row.sel:Hide()
            end
            local function onEnter(self)
                paintHover(self, true)
                if opts.enter and self.item then opts.enter(self, self.item) end
            end
            local function onLeave(self)
                paintHover(self, false)
                GameTooltip:Hide()
                if opts.leave then opts.leave(self) end
            end
            row:SetScript("OnEnter", onEnter)
            row:SetScript("OnLeave", onLeave)
            row:SetScript("OnClick", function(self, button)
                if opts.click and self.item then opts.click(self, self.item, button) end
            end)
            if opts.drag then
                row:SetScript("OnDragStart", function(self)
                    if self.item then opts.drag(self, self.item) end
                end)
            end
            if opts.build then opts.build(row) end
            -- A build that set its own hover scripts still gets the
            -- highlight (hooked after it, so its scripts stay).
            if row:GetScript("OnEnter") ~= onEnter then
                row:HookScript("OnEnter", function(self) paintHover(self, true) end)
            end
            if row:GetScript("OnLeave") ~= onLeave then
                row:HookScript("OnLeave", function(self) paintHover(self, false) end)
            end
            list.rows[i] = row
        end
    end

    function list:Refresh()
        local n = visible()
        ensureRows(n)
        local total = #self.items
        local maxOff = math.max(0, total - n)
        self.offset = math.max(0, math.min(self.offset, maxOff))
        for i, row in ipairs(self.rows) do
            local index = self.offset + i
            local item = (i <= n) and self.items[index] or nil
            row.item, row.index = item, item and index or nil
            if item then
                row:Show()
                row.selected = opts.isSelected and opts.isSelected(item) or false
                if row.sel then row.sel:SetShown(row.selected and true or false) end
                paintHover(row, row:IsMouseOver())
                if opts.update then opts.update(row, item, index) end
            else
                row:Hide()
            end
        end
        local h = (self:GetHeight() or 0) - 2 * pad
        if total > n and h > 0 then
            local th = knob and math.min(KNOB_H, h) or math.max(20, h * n / total)
            thumb:SetHeight(th)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOPRIGHT", self, "TOPRIGHT", barX, -pad - (h - th) * (self.offset / math.max(1, maxOff)))
            thumb:Show()
            column:Show()
            track:SetShown(knob or not opts.panel)
        else
            thumb:Hide()
            column:Hide()
            track:Hide()
        end
        if opts.onNearEnd and total > 0 and self.offset + n >= total - 5 then opts.onNearEnd() end
    end

    function list:SetItems(items, keepOffset)
        self.items = items or {}
        if not keepOffset then self.offset = 0 end
        self:Refresh()
    end

    --- A new row height (a list text size picked while it is open): the
    --- rows made so far move to their new places, then it redraws.
    function list:SetRowHeight(h)
        h = tonumber(h)
        if not h or h < 8 or h == rh then return end
        rh = h
        for i, row in ipairs(self.rows) do
            row:SetHeight(rh)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", self, "TOPLEFT", pad, -pad - (i - 1) * rh)
            row:SetPoint("RIGHT", self, "RIGHT", -gutter, 0)
        end
        self:Refresh()
    end
    function list:RowHeight() return rh end

    --- Scroll just far enough to show item `index`.
    function list:ScrollTo(index)
        local n = visible()
        if index <= self.offset then self.offset = math.max(0, index - 1)
        elseif index > self.offset + n then self.offset = index - n end
        self:Refresh()
    end

    list:SetScript("OnMouseWheel", function(self, delta)
        local maxOff = math.max(0, #self.items - visible())
        self.offset = math.max(0, math.min(maxOff, self.offset - delta * wheelStep))
        self:Refresh()
    end)
    list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
    return list
end

---------------------------------------------------------------------- Drawer

local NEXT_PAGE = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"
local PREV_PAGE = "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up"

--- A side panel that slides out from behind a window's right edge, like
--- Blizzard's map and quest log (Training's Upcoming spells, the macro
--- code, the mass mail queue). A slim arrow tab on its outer edge opens
--- and closes it.
---
--- The drawer is a clipping frame whose width animates from 0 to the
--- content's width; the content is pinned to its right edge, so it slides
--- out from behind the window. Nothing draws over the window.
---
--- opts:
---   content        the panel (any frame); or hand it over later, d:Place(f)
---   width          its width in the drawer (default: the content's width
---                  x its own scale, read when placed)
---   get() / set(open), or store + key (store:Get(key, default) /
---                  store:Set(key, open))   where open / closed is kept;
---                  default (true) the first time (get() returning nil).
---                  Without any, it starts
---                  closed and nothing is remembered.
---   default        open the first time (true)
---   tip, tipBody   the tab's tooltip (strings, or functions(d) -> text)
---   onToggle()     the tab runs this instead of opening / closing (the
---                  caller decides, then calls d:SetOpen)
---   follow = true  the tab comes and goes with the window (its OnShow /
---                  OnHide); otherwise call d:Attach() / d:Detach()
---   top, bottom    its edges' distance inside the window's (8 / 8)
---   x              its left edge from the window's right (-2: tucked
---                  under the window's edge)
---   besideArt      Blizzard skins: start just outside the window's metal
---                  and stand as tall as it (x 2, top/bottom to the metal)
---   arrow          Blizzard skins: "page" (the spellbook's page arrows,
---                  default) or "menu" (the small gold menu arrow)
---   tabWidth (18; Blizzard 20), tabHeight (64), speed (0.18 seconds)
---   scale()        the panel's own size (x the window's); onRescale()
---                  does the sizing itself, then calls d:ScaleTo(k)
--- At 100% the drawer spans the window's height; at another size the panel
--- keeps its 100% shape, drawn bigger or smaller.
---
--- d:SetOpen(open, instant), d:IsOpen(), d:Toggle(), d:Attach(),
--- d:Detach(), d:Place(frame), d:ScaleTo(k), d:Rescale(),
--- d:SetEnabled(on) (follow: no tab while off); d.clip, d.tab, d.content.
--- Blizzard skins: keep the panel's metal inside its edges
--- (M:CreatePanel(f, "window", nil, nil, { inside = true })) - the clip
--- cuts off anything hanging outside.
function W:Drawer(window, opts)
    local host = window
    opts = opts or {}
    local blizz = M:IsBlizzard()
    local content = opts.content
    local width = opts.width or (content and (content:GetWidth() or 0) * (content:GetScale() or 1)) or 300
    if width <= 0 then width = 300 end

    -- Where the clip sits against the window.
    local x, top, bottom = opts.x or -2, opts.top or 8, opts.bottom or 8
    if blizz and opts.besideArt then
        local mt = M.metrics
        x = opts.x or 2
        top = opts.top or -(mt.outset or 0)
        bottom = opts.bottom or -math.ceil(8 * (mt.borderScale or M.BLIZZARD_BORDER_SCALE or 0.6))
    end

    -- At least HIGH: Blizzard's windows sit at MEDIUM, where quest
    -- trackers (Questie) draw their text over anything beside them.
    local RANK = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5,
                   FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
    local strata = host:GetFrameStrata()
    if (RANK[strata] or 3) < RANK.HIGH then strata = "HIGH" end
    local clip = F.NewFrame("Frame", nil, UIParent)
    clip:SetFrameStrata(strata)
    clip:SetFrameLevel(math.max(1, host:GetFrameLevel()))
    if clip.SetClipsChildren then clip:SetClipsChildren(true) end
    clip:SetPoint("TOPLEFT", host, "TOPRIGHT", x, -top)
    clip:SetPoint("BOTTOMLEFT", host, "BOTTOMRIGHT", x, bottom)
    clip:SetWidth(1)
    clip:Hide()

    -- The tab: a slim pill with an arrow (Blizzard: the game's arrow art).
    local tab = F.NewFrame("Button", nil, UIParent)
    tab:SetSize(opts.tabWidth or (blizz and 20 or 18), opts.tabHeight or 64)
    tab:SetFrameStrata(strata)
    tab:SetFrameLevel(host:GetFrameLevel() + 20)
    -- Behind Blizzard's windows with its window, and back up with it.
    if W.Stack then W.Stack.Follow(host, clip) W.Stack.Follow(host, tab) end
    M:CreatePanel(tab, "inset", 8)
    -- At rest: ForeverForge's dim teal; Blizzard's art as drawn.
    local restEdge = blizz and M.color.border or M.color.accentDim
    M:SetPanelBorderColor(tab, restEdge)
    local arrowKind = opts.arrow or "page"
    if blizz and arrowKind == "menu" then
        -- The game's gold menu arrow (it points right; mirrored for left).
        tab.arrowTex = tab:CreateTexture(nil, "ARTWORK")
        tab.arrowTex:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
        tab.arrowTex:SetSize(14, 14)
        tab.arrowTex:SetPoint("CENTER", 1, 0)
    elseif blizz then
        -- The game's page arrow (the spellbook's / mailbox's), lit on hover.
        tab.arrowArt = tab:CreateTexture(nil, "OVERLAY")
        tab.arrowArt:SetSize(24, 24)
        tab.arrowArt:SetPoint("CENTER", 0, 0)
        local hl = tab:CreateTexture(nil, "HIGHLIGHT")
        hl:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
        hl:SetSize(24, 24)
        hl:SetPoint("CENTER", 0, 0)
        hl:SetBlendMode("ADD")
        tab:SetHighlightTexture(hl)
    else
        tab.arrow = M:Label(tab, "", "display", 16, M.color.accent)
        tab.arrow:SetPoint("CENTER", 1, 0)
    end
    -- The arrow points the way the drawer will move (left = it closes).
    local function setArrow(left)
        if tab.arrowTex then
            if left then tab.arrowTex:SetTexCoord(1, 0, 0, 1) else tab.arrowTex:SetTexCoord(0, 1, 0, 1) end
        elseif tab.arrowArt then
            tab.arrowArt:SetTexture(left and PREV_PAGE or NEXT_PAGE)
        else
            tab.arrow:SetText(left and "\226\128\185" or "\226\128\186")
        end
    end
    setArrow(false)
    tab:SetPoint("LEFT", clip, "RIGHT", -1, 0)
    -- Never off screen: a window plus its open drawer can be wider than a
    -- small screen (Blizzard's talent window + the pre-pick panel, MacDuff
    -- 10-06), and the tab on the outer edge went first. Clamped, it stays
    -- just inside the edge, over the panel.
    if tab.SetClampedToScreen then tab:SetClampedToScreen(true) end
    tab:Hide()

    local d = { clip = clip, tab = tab, content = content, host = host, width = width, target = 0, current = 0 }

    function tab:fgOnEnter() M:SetPanelBorderColor(self, M.color.accent) end
    function tab:fgOnLeave() M:SetPanelBorderColor(self, restEdge) end
    if opts.tip or opts.tipBody then
        local function call(v) if type(v) == "function" then return function() return v(d) end end return v end
        attachTooltip(tab, call(opts.tip), call(opts.tipBody))
    else
        tab:SetScript("OnEnter", tab.fgOnEnter)
        tab:SetScript("OnLeave", tab.fgOnLeave)
    end

    -- Where open / closed is remembered.
    local function remembered()
        if opts.get then
            local open = opts.get()
            if open == nil then return opts.default ~= false end
            return open
        end
        if opts.store and opts.key then return opts.store:Get(opts.key, opts.default ~= false) end
        return nil
    end
    local function remember(open)
        if opts.set then opts.set(open)
        elseif opts.store and opts.key then opts.store:Set(opts.key, open) end
    end

    local function place()
        if not content then return end
        content:SetParent(clip)
        content:ClearAllPoints()
        content:SetPoint("TOPRIGHT", clip, "TOPRIGHT", 0, 0)
        content:SetPoint("BOTTOMRIGHT", clip, "BOTTOMRIGHT", 0, 0)
        if opts.width then content:SetWidth(width) end
        content:Show()
    end

    local function setWidth(w)
        d.current = w
        clip:SetWidth(math.max(1, w))
        clip:SetShown(w > 1)
        setArrow(d.target > 0)
    end

    local animator = F.NewFrame("Frame", nil, UIParent)
    animator:Hide()
    local speed = opts.speed or 0.18
    animator:SetScript("OnUpdate", function(self, elapsed)
        local step = d.width * elapsed / speed
        local w = d.current
        if d.target > w then w = math.min(d.target, w + step) else w = math.max(d.target, w - step) end
        setWidth(w)
        if w == d.target then self:Hide() end
    end)

    --- Hand the drawer its panel (or a new one): it is pinned inside, as
    --- wide as opts.width or its own width x its scale.
    function d:Place(frame)
        content = frame
        self.content = frame
        if not opts.width then
            width = (frame:GetWidth() or 0) * (frame:GetScale() or 1)
            if width <= 0 then width = 300 end
            self.width = width
        end
        place()
        if self.target > 0 then
            -- Open: the new panel at its own width straight away.
            self.target = width
            animator:Hide()
            setWidth(width)
        end
    end

    function d:SetOpen(open, instant)
        self.target = open and width or 0
        remember(open and true or false)
        if content and content:GetParent() ~= clip then place() end
        if instant or not clip.SetClipsChildren then
            animator:Hide()
            setWidth(self.target)
        else
            if self.target > 0 and not clip:IsShown() then setWidth(2) end
            animator:Show()
        end
        setArrow(open)
    end
    function d:IsOpen() return self.target > 0 end
    function d:Toggle() self:SetOpen(not self:IsOpen()) end

    -- The drawer spans the host's height. At another size than 100% the
    -- panel keeps the height it has at 100%, in its own units, instead:
    -- magnified, not squashed (bigger, it hangs below the host; smaller,
    -- it ends above the host's bottom). `k` = its scale next to the host's:
    -- its own size, or less where it is squeezed to fit the screen. A
    -- squeeze narrows it and keeps it as tall on screen as it would be
    -- unsqueezed - but no taller than the host once squeezed below 100%
    -- (as at 100%). tall = its height on screen, as a share of the host's.
    local spanning = true
    local function anchorClip(own, k)
        d.own, d.k = own, k
        local tall = math.max(math.min(own, 1), k)
        if math.abs(tall - 1) < 0.001 then
            if spanning then return end
            spanning = true
            clip:ClearAllPoints()
            clip:SetPoint("TOPLEFT", host, "TOPRIGHT", x, -top)
            clip:SetPoint("BOTTOMLEFT", host, "BOTTOMRIGHT", x, bottom)
            return
        end
        if spanning then
            spanning = false
            clip:ClearAllPoints()
            clip:SetPoint("TOPLEFT", host, "TOPRIGHT", x, -top)
            if not d.sizeHooked then
                -- The host changing height (only matters in this mode).
                d.sizeHooked = true
                host:HookScript("OnSizeChanged", function()
                    if not spanning then anchorClip(d.own, d.k) end
                end)
            end
        end
        clip:SetHeight(math.max(1, (host:GetHeight() or 0) * tall / math.max(0.01, k) - (top + bottom)))
    end

    -- The host's size, times the panel's own size setting (or `k`).
    local function scaleNow(k)
        local own = opts.scale and opts.scale() or 1
        k = k or own
        local s = host:GetScale() * k
        clip:SetScale(s)
        tab:SetScale(s)
        anchorClip(own, k)
    end
    --- Scale it to `k` x the host's (fitting beside another window).
    function d:ScaleTo(k) scaleNow(k) end

    --- Show the tab (and the drawer, if it was left open) with the window.
    function d:Attach()
        place()
        scaleNow()
        tab:Show()
        if content then content.fgDrawer = self end
        local open = remembered()
        if open == nil then open = self.target > 0 end
        self:SetOpen(open and true or false, true)
    end
    function d:Detach()
        tab:Hide()
        animator:Hide()
        self.target = 0
        setWidth(0)
        if content and content.fgDrawer == self then content.fgDrawer = nil end
    end
    --- A size setting changed (the host's or the panel's): follow it.
    function d:Rescale()
        if not tab:IsShown() then return end
        if opts.onRescale then opts.onRescale() else scaleNow() end
    end
    --- follow: switch the tab off (and the drawer shut) or back on.
    function d:SetEnabled(on)
        self.disabled = not on
        if not on then self:Detach()
        elseif host:IsShown() then self:Attach() end
    end

    tab:SetScript("OnClick", function()
        if opts.onToggle then opts.onToggle(d) else d:Toggle() end
    end)

    if opts.follow then
        -- The tab (and the drawer) live and die with their window.
        host:HookScript("OnShow", function() if not d.disabled then d:Attach() end end)
        host:HookScript("OnHide", function() d:Detach() end)
        if host:IsShown() then d:Attach() end
    end
    return d
end

------------------------------------------------------------- Cards and rows

-- The settings' sizes for list editors at the compact density, for when
-- the settings window hasn't set them yet.
local LIST_FALLBACK = { lineH = 24, ctrlH = 20, font = 11, caption = 9, swatch = 16, buttonH = 22, buttonFont = 10,
    iconSize = 30, iconGap = 4, topH = 30, cardHead = 30, cardGap = 8, pad = 8 }

--- The settings' list-editor sizes at the current density (F.Settings
--- .metrics.list: lineH, ctrlH, font, caption, swatch, buttonH, cardHead,
--- cardGap, pad...).
function W.ListMetrics()
    local m = F.Settings and F.Settings.metrics
    return (m and m.list) or LIST_FALLBACK
end

--- A list editor's card (a skill group, a panel, a posting condition): a
--- head with a title and buttons, and a body under it.
--- opts:
---   title, titleColor        the heading (display font); caption +
---                            captionColor: a small line over it
---                            ("VERTICAL")
---   buttons = { { text, variant, fn, width, tooltipTitle, tooltipBody }, ... }
---                            in the head, right to left (the first is
---                            rightmost)
---   headHeight (list cardHead), pad (10), variant ("flat": the panel)
---   bodyHeight               sets the card's height (head + body + pad);
---                            or height
--- card.head, card.body, card.title, card.caption, card.buttons[i];
--- card:AddButton(text, variant, fn, width, tipTitle, tipBody) - left of
--- the last head control; card:AddHeadControl(frame, gap) - any control
--- there; card:AddHeadLeft(frame, gap) - after the title (or the left
--- edge); card:SetBodyHeight(h); card:SetTitle(text, color).
function W:Card(parent, opts)
    opts = opts or {}
    local L = W.ListMetrics()
    local headH = opts.headHeight or L.cardHead or 42
    local pad = opts.pad or 10
    local card = F.NewFrame("Frame", nil, parent)
    M:CreatePanel(card, opts.variant or "flat")
    card.headHeight, card.pad = headH, pad

    local head = F.NewFrame("Frame", nil, card)
    head:SetPoint("TOPLEFT", card, "TOPLEFT", 0, 0)
    head:SetPoint("TOPRIGHT", card, "TOPRIGHT", 0, 0)
    head:SetHeight(headH)
    card.head = head

    if opts.caption then
        card.caption = M:Label(card, opts.caption, "mono", 9, opts.captionColor or M.color.textFaint)
        card.caption:SetPoint("TOPLEFT", card, "TOPLEFT", pad + 4, -10)
    end
    if opts.title then
        card.title = M:Label(card, opts.title, "display", 13, opts.titleColor or M.color.text)
        if card.caption then
            card.title:SetPoint("TOPLEFT", card.caption, "BOTTOMLEFT", 0, -4)
        else
            card.title:SetPoint("LEFT", head, "LEFT", pad + 4, 0)
        end
        card.title:SetJustifyH("LEFT")
    end

    local body = F.NewFrame("Frame", nil, card)
    body:SetPoint("TOPLEFT", card, "TOPLEFT", pad, -headH)
    body:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -pad, pad)
    card.body = body

    local lastRight, lastLeft = nil, card.title
    function card:AddHeadControl(frame, gap)
        frame:ClearAllPoints()
        if lastRight then
            frame:SetPoint("RIGHT", lastRight, "LEFT", -(gap or 8), 0)
        else
            frame:SetPoint("RIGHT", head, "RIGHT", -pad, 0)
        end
        lastRight = frame
        return frame
    end
    function card:AddHeadLeft(frame, gap)
        frame:ClearAllPoints()
        if lastLeft then
            frame:SetPoint("LEFT", lastLeft, "RIGHT", gap or 8, 0)
        else
            frame:SetPoint("LEFT", head, "LEFT", pad, 0)
        end
        lastLeft = frame
        return frame
    end
    card.buttons = {}
    function card:AddButton(text, variant, fn, width, tipTitle, tipBody)
        local h = math.min(L.buttonH or 26, headH - 8)
        local b = W:Button(card, text, variant or "ghost", width or 70, h)
        if fn then b:SetScript("OnClick", fn) end
        if tipTitle or tipBody then attachTooltip(b, tipTitle, tipBody) end
        self.buttons[#self.buttons + 1] = b
        return self:AddHeadControl(b)
    end
    for _, spec in ipairs(opts.buttons or {}) do
        card:AddButton(spec[1], spec[2], spec[3], spec[4], spec[5], spec[6])
    end

    function card:SetBodyHeight(h) self:SetHeight(headH + (h or 0) + pad) end
    function card:SetTitle(text, color)
        if not self.title then return end
        self.title:SetText(text or "")
        if color then self.title:SetTextColor(unpackColor(color)) end
    end
    if opts.bodyHeight then card:SetBodyHeight(opts.bodyHeight)
    elseif opts.height then card:SetHeight(opts.height) end
    return card
end

--- One line of a list editor: a skill in a group, a slot in a panel, a
--- section in the order list. Sized from the settings' list metrics.
--- opts:
---   index                    its place (the zebra stripe: M:RowStripe)
---   number = true            "%2d" index on the left
---   text, textColor          a label (after the number)
---   height (list lineH), pad (number / label inset: 6)
---   onUp, onDown, canUp, canDown   up / down buttons (W:ArrowButtons),
---                            the end that can't move greyed out
---   onRemove, removeTip, removeBody   the red x on the right
--- row.stripe, row.number, row.label, row.remove, row.arrows, row.up,
--- row.down; row:AddRight(frame, gap) puts a control left of the last
--- right-hand one, row:AddLeft(frame, gap) right of the last left-hand
--- one (the label, the number, or the left edge).
function W:ListRow(parent, opts)
    opts = opts or {}
    local L = W.ListMetrics()
    local h = opts.height or L.lineH or 24
    local ctrl = math.min(L.ctrlH or 20, h - 2)
    local pad = opts.pad or 6
    local row = F.NewFrame("Frame", nil, parent)
    row:SetHeight(h)

    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints(row)
    M:RowStripe(row.stripe, opts.index or 1)

    local lastLeft, lastRight
    function row:AddLeft(frame, gap)
        frame:ClearAllPoints()
        if lastLeft then
            frame:SetPoint("LEFT", lastLeft, "RIGHT", gap or 8, 0)
        else
            frame:SetPoint("LEFT", self, "LEFT", pad, 0)
        end
        lastLeft = frame
        return frame
    end
    function row:AddRight(frame, gap)
        frame:ClearAllPoints()
        if lastRight then
            frame:SetPoint("RIGHT", lastRight, "LEFT", -(gap or 8), 0)
        else
            frame:SetPoint("RIGHT", self, "RIGHT", 0, 0)
        end
        lastRight = frame
        return frame
    end

    if opts.number then
        row.number = M:Label(row, string.format("%2d", opts.index or 0), "mono", L.caption or 9, M.color.textFaint)
        row:AddLeft(row.number)
    end
    if opts.text then
        row.label = M:Label(row, opts.text, "body", L.font or 11, opts.textColor or M.color.text)
        row:AddLeft(row.label, row.number and 10 or nil)
    end

    if opts.onRemove then
        row.remove = W:Button(row, "\195\151", "danger", ctrl + 4, ctrl)
        row.remove:SetScript("OnClick", function() opts.onRemove(row) end)
        attachTooltip(row.remove, opts.removeTip or "Remove", opts.removeBody)
        row:AddRight(row.remove)
    end
    if opts.onUp or opts.onDown then
        local arrows, up, down = W:ArrowButtons(row, opts.onUp, opts.onDown, math.max(12, ctrl - 2))
        arrows:SetEnds(opts.canUp, opts.canDown)
        row.arrows, row.up, row.down = arrows, up, down
        row:AddRight(arrows)
    end
    return row
end

------------------------------------------------------------- Sound picker

--- A sound dropdown (every sound in M:SoundList) with a small play button
--- beside it. Picking a sound plays it once.
--- opts: get() -> name, set(name), width (178), height (30), compact,
---   listWidth, none = true ("None" first; stored as "None"), channel
---   ("Master": what the play button and the preview use), onChanged(name)
--- holder.dropdown, holder.play, holder:Refresh(), holder:SetEnabledState(on)
function W:SoundPicker(parent, opts)
    opts = opts or {}
    local width, height = opts.width or 178, opts.height or 30
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetSize(width, height)
    local function current()
        local v = opts.get and opts.get()
        if v == nil and opts.none then return "None" end
        return v
    end

    local size = math.min(height, 22)
    local play = self:IconButton(holder, "", size)
    local glyph = play:CreateTexture(nil, "OVERLAY")
    glyph:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    glyph:SetSize(size - 8, size - 8)
    glyph:SetPoint("CENTER", play, "CENTER", 1, 0)
    glyph:SetDesaturated(true)
    glyph:SetVertexColor(unpackColor(M.color.textMuted))
    play:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
    play:SetTooltip("Play", "Hear the picked sound.")
    play:SetScript("OnClick", function() M:PreviewSound(current(), opts.channel) end)
    holder.play = play

    local d
    d = self:Dropdown(holder, {
        width = width - size - 6, height = height, compact = opts.compact,
        listWidth = opts.listWidth or math.max(width, 220),
        items = function() return M:SoundItems(current(), opts.none, opts.channel) end,
        onSelect = function(item)
            if opts.set then opts.set(item.key) end
            d:SetSelected(item.key)
            M:PreviewSound(item.key, opts.channel)
            if opts.onChanged then opts.onChanged(item.key) end
        end,
    })
    d:SetPoint("LEFT", holder, "LEFT", 0, 0)
    holder.dropdown = d

    function holder:Refresh() d:SetSelected(current() or "") end
    function holder:SetEnabledState(on)
        d:SetEnabledState(on)
        play:EnableMouse(on and true or false)
        play:SetAlpha(on and 1 or 0.45)
    end
    holder:Refresh()
    return holder
end
