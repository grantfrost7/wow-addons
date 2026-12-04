--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/Kit.lua

    Controls the core widget set doesn't have yet, in the same look:
      List    a virtual list that draws only the rows on screen, so a search
              with thousands of results costs the same as one with ten
              (the core's W:VirtualList, when the core has it)
      Multi   a checklist dropdown that stays open while you tick things
              (its list is the core's W:Menu, when the core has it)
      Input   a small text or number box
      Money   gold / silver / copper boxes

    Each one draws in the suite's skin: ForeverForge's own, or Blizzard's
    (A.BLIZZ, Core.lua - the skin changes after a reload): the game's list
    highlights, dropdown, menu checkboxes and input boxes.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W = F.Media, F.Widgets
local unpackColor = M.unpackColor

local Kit = {}
A.Kit = Kit

--- A saved scale percent of this module as a clamped scale (50-150%).
--- F.Scale.Read does it; an older core without it gets the same clamp.
function Kit.ReadScale(path)
    if F.Scale and F.Scale.Read then return F.Scale.Read("auction", path) end
    local pct = tonumber(A.Get(path, 100)) or 100
    return math.max(0.5, math.min(1.5, pct / 100))
end

--------------------------------------------------------- List text size

-- Auction settings > Window > List text size: the text in the window's
-- lists (Browse, Sniper, Posting, My auctions), with the rows, icons and
-- columns sized to match. Normal is the look it always had.
Kit.TEXT_SIZES = {
    { "small", "Small", 0.9 },
    { "normal", "Normal", 1 },
    { "large", "Large", 1.15 },
    { "larger", "Larger", 1.3 },
}
local TEXT_FACTOR = {}
for _, t in ipairs(Kit.TEXT_SIZES) do TEXT_FACTOR[t[1]] = t[3] end

--- The size picked in the settings, as a factor (1 = Normal).
function Kit.SavedTextScale()
    return TEXT_FACTOR[A.Get("window.listText", "normal")] or 1
end

-- The lists are built once, the first time each tab opens, so the size
-- in use is taken when the window is first built and kept until a reload
-- (every tab, and the window's width, then agree).
local textInUse

--- The list text size in use this session, as a factor.
function Kit.TextScale()
    return textInUse or Kit.SavedTextScale()
end

--- Take the size for this session (Window:Build).
function Kit.LockTextScale()
    textInUse = textInUse or Kit.SavedTextScale()
    return textInUse
end

--- Is a different size waiting for a reload?
function Kit.TextScaleWaiting()
    return textInUse ~= nil and textInUse ~= Kit.SavedTextScale()
end

--- A list size (font, row height, icon, column width) at the list text
--- size. Normal gives back exactly the number it was given.
function Kit.Sz(n)
    local f = Kit.TextScale()
    if f == 1 or not n then return n end
    return math.floor(n * f + 0.5)
end

--- A label in a list row, at the list text size.
function Kit.Label(parent, text, role, size, color)
    return M:Label(parent, text, role, Kit.Sz(size or 13), color)
end

--- A list's column heading, at the list text size (see Kit.Caption).
function Kit.ListCaption(parent, text, size, color)
    size = size or 9
    return Kit.Caption(parent, text, Kit.Sz(size), color, Kit.Sz(math.min(10, size + 1)))
end

-------------------------------------------------------------- Skin helpers

--- A small caption over or beside a control (LEVEL, PRICE EACH, a column
--- heading). ForeverForge: the mono face, faint. Blizzard: small gold
--- Friz Quadrata, like the game's GameFontNormalSmall, a point bigger than
--- the mono face unless `blizzardSize` says otherwise (tight rows).
function Kit.Caption(parent, text, size, color, blizzardSize)
    if A.BLIZZ then
        return M:Label(parent, text, "body", blizzardSize or math.min(10, (size or 9) + 1), M.color.title)
    end
    return M:Label(parent, text, "mono", size or 9, color or M.color.textFaint)
end

--- The colour a caption goes back to (after a hover).
function Kit.CaptionColor(color)
    if A.BLIZZ then return M.color.title end
    return color or M.color.textFaint
end

--- Blizzard's palette when the tooltip wears Blizzard's look, else nil.
--- That is the suite's skin, or with the UI addon its tooltip's own look
--- (A.Tooltip.IsBlizzard), so these lines match the item lines above them.
function Kit.TipPalette()
    if A.Tooltip and A.Tooltip.IsBlizzard() then return M:Palette("blizzard") end
    return nil
end

-- ForeverForge's tooltip colours, for an older core without M:TipRGB.
local FORGE_TIP = {
    tipTitle = { 1, 1, 1 }, tipBody = { 0.6, 0.7, 0.76 }, tipMuted = { 0.53, 0.65, 0.71 },
}

--- r, g, b for a tooltip line in the tooltip's look, through the core's
--- M:TipRGB: `role` is a palette role (tipTitle, tipBody, tipMuted,
--- tipHint, tipNote...) or a ForeverForge colour { r, g, b }, which stays
--- as is in ForeverForge's look and is toned in Blizzard's. ForeverForge's
--- hints and notes are the soft slate they always had; Blizzard's are the
--- game's green "click to..." and grey.
function Kit.TipRGB(role)
    if M.TipRGB then return M:TipRGB(role, Kit.TipPalette() and "blizzard" or "forge") end
    local c = type(role) == "table" and role or FORGE_TIP[role] or { 0.42, 0.52, 0.58 }
    return c[1] or 1, c[2] or 1, c[3] or 1
end

--- One line on GameTooltip in the tooltip's look (see Kit.TipRGB).
---   Kit.TipLine("Click to buy it.", "tipHint", true)
function Kit.TipLine(text, role, wrap)
    local r, g, b = Kit.TipRGB(role)
    GameTooltip:AddLine(text, r, g, b, wrap)
end

-- Blizzard's auction house marks the picked row with its own art.
local ROW_SELECT = "auctionhouse-ui-row-select"

---------------------------------------------------------------------- List

--- @param opts { rowHeight, build = function(row), update = function(row, item, index),
---               onNearEnd = function() }
--- The core's W:VirtualList in the auction look: its own inset panel,
--- banded rows, a hover wash and a separate selected one (row.sel; the
--- auction house's selected-row art in Blizzard's skin). An older core
--- without it gets the same list built here.
function Kit.List(parent, opts)
    if W.VirtualList then
        return W:VirtualList(parent, {
            rowHeight = opts.rowHeight or 26,
            build = opts.build, update = opts.update, onNearEnd = opts.onNearEnd,
            panel = true, stripe = true, selectLayer = true, selectAtlas = ROW_SELECT,
        })
    end
    local list = F.NewFrame("Frame", nil, parent)
    M:CreatePanel(list, "inset")
    list.items = {}
    list.offset = 0
    list.rows = {}
    local rowH = opts.rowHeight or 26

    local bar = F.NewFrame("Frame", nil, list)
    bar:SetPoint("TOPRIGHT", list, "TOPRIGHT", -3, -4)
    bar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -3, 4)
    bar:SetWidth(5)
    local thumb = bar:CreateTexture(nil, "OVERLAY")
    thumb:SetTexture(M.texture.blank)
    thumb:SetVertexColor(unpackColor(M.color.accentDim))
    thumb:SetWidth(5)
    bar:Hide()

    local function visibleCount()
        return math.max(1, math.floor(((list:GetHeight() or 0) - 8) / rowH))
    end

    local function ensureRows(n)
        for i = #list.rows + 1, n do
            local row = F.NewFrame("Button", nil, list)
            row:SetHeight(rowH)
            row:SetPoint("TOPLEFT", list, "TOPLEFT", 4, -4 - (i - 1) * rowH)
            row:SetPoint("TOPRIGHT", list, "TOPRIGHT", -11, -4 - (i - 1) * rowH)
            row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

            local stripe = row:CreateTexture(nil, "BACKGROUND")
            stripe:SetAllPoints(row)
            stripe:SetTexture(M.texture.blank)
            stripe:SetVertexColor(1, 1, 1, (i % 2 == 0) and 0.025 or 0)

            local hl = row:CreateTexture(nil, "BACKGROUND", nil, 1)
            hl:SetAllPoints(row)
            hl:SetTexture(M.texture.blank)
            hl:SetVertexColor(unpackColor(M.color.blueSoft))
            hl:Hide()
            row.hl = hl

            local sel = row:CreateTexture(nil, "BACKGROUND", nil, 2)
            sel:SetAllPoints(row)
            sel:SetTexture(M.texture.blank)
            sel:SetVertexColor(unpackColor(M.color.accentSoft))
            sel:Hide()
            row.sel = sel

            -- Blizzard: the game's list highlight on hover, the auction
            -- house's own selected-row art on the picked one.
            if A.BLIZZ then
                M:RowHighlight(hl)
                if M:AtlasOK(ROW_SELECT) then
                    sel:SetAtlas(ROW_SELECT, false)
                    sel:SetBlendMode("ADD")
                    sel:SetVertexColor(1, 1, 1, 1)
                else
                    M:RowHighlight(sel)
                end
            end

            -- Hooked after build: SetScript in build would drop earlier hooks.
            if opts.build then opts.build(row) end
            row:HookScript("OnEnter", function(self) self.hl:Show() end)
            row:HookScript("OnLeave", function(self) self.hl:Hide() end)
            list.rows[i] = row
        end
    end

    function list:Refresh()
        local n = visibleCount()
        ensureRows(n)
        local total = #self.items
        self.offset = math.max(0, math.min(self.offset, total - n))
        for i, row in ipairs(self.rows) do
            local index = self.offset + i
            local item = (i <= n) and self.items[index] or nil
            if item then
                row.item, row.index = item, index
                opts.update(row, item, index)
                row:Show()
            else
                row.item, row.index = nil, nil
                row:Hide()
            end
        end
        if total > n then
            bar:Show()
            local h = bar:GetHeight() or 1
            local th = math.max(20, h * n / total)
            thumb:SetHeight(th)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOP", bar, "TOP", 0, -(h - th) * (self.offset / math.max(1, total - n)))
        else
            bar:Hide()
        end
        if opts.onNearEnd and total > 0 and self.offset + n >= total - 5 then opts.onNearEnd() end
    end

    function list:SetItems(items, keepScroll)
        self.items = items or {}
        if not keepScroll then self.offset = 0 end
        self:Refresh()
    end

    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(self, delta)
        self.offset = self.offset - delta * 3
        self:Refresh()
    end)
    list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
    return list
end

--------------------------------------------------------------------- Multi

local openMulti
local closer = CreateFrame("Frame")
F.RegisterEvents(closer, "GLOBAL_MOUSE_DOWN")
-- This client has no global MouseIsOver(); frames have :IsMouseOver().
local function over(frame) return frame:IsVisible() and frame:IsMouseOver() end

closer:SetScript("OnEvent", function()
    if openMulti and openMulti.popup:IsShown() then
        if not over(openMulti.popup) and not over(openMulti) then
            openMulti.popup:Hide()
        end
    end
end)

-- Blizzard's dropdown (WowStyle1DropdownTemplate art, the look of the core
-- W:Dropdown in that skin) as the checklist's button: a text holder and the
-- round arrow button, which shows hover and open like the game's.
local function blizzardMultiButton(parent, width)
    local d = F.NewFrame("Button", nil, parent)
    d:SetSize(width, 26)
    local bg = d:CreateTexture(nil, "BACKGROUND")
    bg:SetAtlas("common-dropdown-textholder", false)
    bg:SetPoint("TOPLEFT", d, "TOPLEFT", -8, 7)
    bg:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", 8, -9)

    local label = M:Label(d, "", "body", 12, M.color.text)
    label:SetPoint("LEFT", d, "LEFT", 10, 0)
    label:SetPoint("RIGHT", d, "RIGHT", -24, 0)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    d.label = label
    function d:SetText(t) label:SetText(t) end

    local arrow = d:CreateTexture(nil, "ARTWORK")
    arrow:SetPoint("RIGHT", d, "RIGHT", 2, -1)
    local open, hovered = false, false
    local function paint()
        local name = "common-dropdown-a-button" .. (open and "-open" or (hovered and "-hover" or ""))
        if not M:AtlasOK(name) then name = "common-dropdown-a-button" end
        arrow:SetAtlas(name, true)
    end
    paint()
    function d:fgSetOpen(on) open = on and true or false; paint() end
    -- W.AttachTooltip replaces OnEnter / OnLeave and calls these.
    function d:fgOnEnter() hovered = true; paint() end
    function d:fgOnLeave() hovered = false; paint() end
    d:SetScript("OnEnter", d.fgOnEnter)
    d:SetScript("OnLeave", d.fgOnLeave)
    d.fgLook = "blizzard"
    return d
end

--- @param opts { width, text = function() -> label, items = function() -> { key, name, color, checked },
---               onToggle = function(key, on), actions = { { text, fn } }, listWidth }
function Kit.Multi(parent, opts)
    local blizz = A.BLIZZ and M:AtlasOK("common-dropdown-textholder")
        and M:AtlasOK("common-dropdown-a-button")
    local d
    if blizz then
        d = blizzardMultiButton(parent, opts.width or 150)
    else
        d = W:Button(parent, "", "ghost", opts.width or 150, 30)
        d.label:ClearAllPoints()
        d.label:SetPoint("LEFT", d, "LEFT", 10, 0)
        d.label:SetPoint("RIGHT", d, "RIGHT", -22, 0)
        d.label:SetJustifyH("LEFT")
        d.label:SetWordWrap(false)

        local arrow = d:CreateTexture(nil, "ARTWORK")
        arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
        arrow:SetSize(12, 12)
        arrow:SetPoint("RIGHT", d, "RIGHT", -7, 0)
        arrow:SetDesaturated(true)
    end

    function d:UpdateText()
        self.label:SetText(opts.text and opts.text() or "")
    end

    -- The checklist itself is the core's menu (W:Menu): checkbox rows
    -- that stay open while you tick, ALL / NONE across the top, the
    -- skin's menu art, and it shuts on a click elsewhere, Escape or the
    -- button again - not when the pointer wanders off.
    if W.Menu then
        local function menuItems()
            local out = {}
            for _, item in ipairs(opts.items() or {}) do
                local key = item.key
                if item.header or item.divider then
                    -- A caption ("SHOW") or a line between groups.
                    out[#out + 1] = { text = item.name, header = item.header, divider = item.divider }
                else
                    out[#out + 1] = {
                        text = item.name, textColor = item.color, checked = item.checked and true or false,
                        fn = function(on)
                            opts.onToggle(key, on)
                            d:UpdateText()
                        end,
                    }
                end
            end
            return out
        end
        local actions
        if opts.actions and #opts.actions > 0 then
            actions = {}
            for i, act in ipairs(opts.actions) do
                actions[i] = { act[1], function() act[2]() d:UpdateText() end }
            end
        end
        d:SetScript("OnClick", function(self)
            W:Menu(self, menuItems, {
                width = opts.listWidth or math.max(opts.width or 150, 180),
                actions = actions, autoHide = false,
            })
        end)
        d:UpdateText()
        return d
    end

    local popup = F.NewFrame("Frame", nil, UIParent)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:SetToplevel(true)
    popup:Hide()
    popup:EnableMouse(true)
    if A.BLIZZ then
        -- Blizzard's menu background, like its filter dropdown.
        M:CreatePanel(popup, "menu")
    else
        M:CreatePanel(popup, "window")
        M:SetPanelBorderColor(popup, M.color.accent)
    end
    popup.rows = {}
    d.popup = popup
    if d.fgSetOpen then
        popup:SetScript("OnShow", function() d:fgSetOpen(true) end)
        popup:SetScript("OnHide", function() d:fgSetOpen(false) end)
    end

    -- Blizzard's menu checkboxes (a square and a yellow tick).
    local ticks = A.BLIZZ and M:AtlasOK("common-dropdown-ticksquare")
        and M:AtlasOK("common-dropdown-icon-checkmark-yellow")

    local ROW = 24
    local function render()
        local items = opts.items() or {}
        local actions = opts.actions or {}
        local width = opts.listWidth or math.max(opts.width or 150, 180)
        local y = -6

        if #actions > 0 then
            popup.actionButtons = popup.actionButtons or {}
            for _, b in ipairs(popup.actionButtons) do b:Hide() end
            local bw = math.floor((width - 12 - (#actions - 1) * 4) / #actions)
            for i, act in ipairs(actions) do
                local b = popup.actionButtons[i] or W:Button(popup, "", "ghost", bw, 22)
                popup.actionButtons[i] = b
                b:SetSize(bw, 22)
                b:SetText(act[1])
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", popup, "TOPLEFT", 6 + (i - 1) * (bw + 4), y)
                b:SetScript("OnClick", function() act[2]() render() d:UpdateText() end)
                b:Show()
            end
            y = y - 28
        end

        for _, r in ipairs(popup.rows) do r:Hide() end
        for i, item in ipairs(items) do
            local row = popup.rows[i]
            if not row then
                row = F.NewFrame("Button", nil, popup)
                row:SetHeight(ROW)
                row.box = row:CreateTexture(nil, "ARTWORK")
                row.tick = row:CreateTexture(nil, "OVERLAY")
                if ticks then
                    row.box:SetAtlas("common-dropdown-ticksquare", true)
                    row.box:SetPoint("LEFT", row, "LEFT", 8, 0)
                    row.tick:SetAtlas("common-dropdown-icon-checkmark-yellow", true)
                    row.tick:SetPoint("CENTER", row.box, "CENTER", 2, 1)
                else
                    row.box:SetTexture(M.texture.slotFill)
                    row.box:SetSize(12, 12)
                    row.box:SetPoint("LEFT", row, "LEFT", 8, 0)
                    row.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
                    row.tick:SetSize(18, 18)
                    row.tick:SetPoint("CENTER", row.box, "CENTER", 1, 1)
                end
                row.text = M:Label(row, "", "body", 13, M.color.text)
                row.text:SetPoint("LEFT", row.box, "RIGHT", 8, 0)
                local hl = row:CreateTexture(nil, "BACKGROUND")
                hl:SetAllPoints(row)
                hl:SetTexture(M.texture.blank)
                hl:SetVertexColor(unpackColor(M.color.blueSoft))
                if A.BLIZZ then M:RowHighlight(hl) end
                hl:Hide()
                row:SetScript("OnEnter", function() hl:Show() end)
                row:SetScript("OnLeave", function() hl:Hide() end)
                popup.rows[i] = row
            end
            row:SetWidth(width - 12)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", popup, "TOPLEFT", 6, y)
            row.text:SetText(item.name)
            row.text:SetTextColor(unpackColor(item.color or M.color.text))
            if not ticks then
                row.box:SetVertexColor(unpackColor(item.checked and M.color.accentDim or M.color.border))
            end
            row.tick:SetShown(item.checked)
            row:SetScript("OnClick", function()
                opts.onToggle(item.key, not item.checked)
                render()
                d:UpdateText()
            end)
            row:Show()
            y = y - ROW
        end
        popup:SetSize(width, -y + 6)
    end
    d.Render = render

    d:SetScript("OnClick", function(self)
        if popup:IsShown() then popup:Hide() return end
        if openMulti and openMulti ~= self then openMulti.popup:Hide() end
        W.ClosePopup()
        openMulti = self
        render()
        popup:ClearAllPoints()
        popup:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -4)
        popup:SetScale(self:GetEffectiveScale() / UIParent:GetEffectiveScale())
        popup:Show()
    end)
    d:HookScript("OnHide", function() popup:Hide() end)

    d:UpdateText()
    return d
end

--------------------------------------------------------------------- Input

--- @param opts { width, numeric, placeholder, maxLetters, onChange, onEnter, justify,
---               fontSize (13) }
function Kit.Input(parent, opts)
    opts = opts or {}
    local holder = F.NewFrame("Frame", nil, parent)
    -- Blizzard's input border (the Send Mail boxes) reads right at up to
    -- 24 px tall; taller it's just a stretched frame.
    local height = opts.height or 30
    if A.BLIZZ then height = math.min(height, 24) end
    holder:SetSize(opts.width or 60, height)
    if not (A.BLIZZ and W.InputArt(holder)) then M:CreatePanel(holder, "inset") end

    -- Small boxes (a money box's silver and copper) keep only a 3 px inset:
    -- with 7 each side a 30 px box left 16 px for text, "10" didn't fit and
    -- the box scrolled to show just the "0" (SkullCandyEdit).
    local pad = opts.pad or (((opts.width or 60) <= 40) and 3 or 7)
    local box = F.NewFrame("EditBox", nil, holder)
    box:SetPoint("LEFT", holder, "LEFT", pad, 0)
    box:SetPoint("RIGHT", holder, "RIGHT", -pad, 0)
    local fontSize = opts.fontSize or 13
    box:SetHeight(math.max(20, fontSize + 7))
    box:SetAutoFocus(false)
    box:SetMaxLetters(opts.maxLetters or 40)
    if opts.numeric then box:SetNumeric(true) end
    M:ApplyFont(box, "body", fontSize)
    box:SetTextColor(unpackColor(M.color.text))
    if opts.justify then box:SetJustifyH(opts.justify) end

    local ph = M:Label(holder, opts.placeholder or "", "body", fontSize - 1, M.color.textFaint)
    ph:SetPoint("LEFT", holder, "LEFT", 8, 0)

    local function refresh() ph:SetShown(box:GetText() == "") end
    box:SetScript("OnTextChanged", function(self, user)
        refresh()
        if user and opts.onChange then opts.onChange(self:GetText()) end
    end)
    box:SetScript("OnEditFocusGained", function(self)
        M:SetPanelBorderColor(holder, M.color.accent)
        self:HighlightText()
        -- The click that focused the box then drops the cursor where you
        -- clicked, which un-selects the text: typing "4" into a box holding
        -- "3" made 34. Select it all again once the click is done, so what
        -- you type replaces what was there.
        if opts.numeric then
            C_Timer.After(0, function() if self:HasFocus() then self:HighlightText() end end)
        end
    end)
    box:SetScript("OnEditFocusLost", function(self)
        M:SetPanelBorderColor(holder, M.color.border)
        self:HighlightText(0, 0)
    end)
    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if opts.onEnter then opts.onEnter(self:GetText()) end
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    -- A tooltip goes on the holder (W.AttachTooltip(holder, ...)), but the
    -- typing box covers all of it bar a thin edge, and moving onto the box
    -- counts as leaving the holder: the tip flashed and went (LEAVE / HOW
    -- MANY, 10-03). Hovering the box runs the holder's own hover instead.
    box:SetScript("OnEnter", function()
        local fn = holder:GetScript("OnEnter")
        if fn then fn(holder) end
    end)
    box:SetScript("OnLeave", function()
        local fn = holder:GetScript("OnLeave")
        if fn then fn(holder) end
    end)
    box:SetScript("OnTabPressed", function(self)
        if holder.nextBox then holder.nextBox.box:SetFocus() else self:ClearFocus() end
    end)

    holder.box = box
    function holder:GetText() return box:GetText() end
    function holder:SetText(t) box:SetText(t or ""); refresh() end
    function holder:GetNumber() return tonumber(box:GetText()) end
    function holder:HasFocus() return box:HasFocus() end
    --- Only when it isn't being typed in: a list redraw mustn't eat keystrokes.
    function holder:SetTextIfIdle(t) if not box:HasFocus() then self:SetText(t) end end
    function holder:SetEnabledState(on)
        box:EnableMouse(on and true or false)
        box:EnableKeyboard(on and true or false)
        if not on then box:ClearFocus() end
        self:SetAlpha(on and 1 or 0.35)
    end
    return holder
end

--------------------------------------------------------------------- Money

--- Gold / silver / copper boxes. :GetValue() in copper (nil when empty).
--- opts.listText: sized with the list text size (a price in a list row).
function Kit.Money(parent, opts)
    opts = opts or {}
    local holder = F.NewFrame("Frame", nil, parent)
    -- opts.height: the boxes' (and the holder's) height; by default 24
    -- compact, 30 otherwise, in a 30 px holder.
    local sz = opts.listText and Kit.Sz or function(n) return n end
    local boxH = opts.height or sz(opts.compact and 24 or 30)
    holder:SetSize(200, opts.height or sz(30))

    local icons = { "Interface\\MoneyFrame\\UI-GoldIcon", "Interface\\MoneyFrame\\UI-SilverIcon",
        "Interface\\MoneyFrame\\UI-CopperIcon" }
    local widths = opts.compact and { 48, 30, 30 } or { 64, 40, 40 }
    local gap = opts.compact and 17 or 20
    local coin, fontSize = 12, nil
    if opts.listText then
        for i = 1, 3 do widths[i] = Kit.Sz(widths[i]) end
        coin, fontSize = Kit.Sz(12), Kit.Sz(13)
        gap = gap + coin - 12
    end
    -- Blizzard's input border reaches 2 px past each box: a little more
    -- room either side of each coin.
    local icX = 3
    if A.BLIZZ then gap, icX = gap + 5, 5 end
    local boxes, x = {}, 0
    for i = 1, 3 do
        -- Slim inset in every money box: the gold one showed only three
        -- digits (1234g read as 234g), silver and copper only one.
        local b = Kit.Input(holder, { width = widths[i], numeric = true, maxLetters = i == 1 and 6 or 2, pad = 3,
            justify = "RIGHT", onChange = opts.onChange, onEnter = opts.onEnter,
            height = boxH, fontSize = fontSize })
        b:SetPoint("LEFT", holder, "LEFT", x, 0)
        local ic = holder:CreateTexture(nil, "ARTWORK")
        ic:SetTexture(icons[i])
        ic:SetSize(coin, coin)
        ic:SetPoint("LEFT", b, "RIGHT", icX, 0)
        boxes[i] = b
        x = x + widths[i] + gap
    end
    boxes[1].nextBox, boxes[2].nextBox = boxes[2], boxes[3]
    holder:SetWidth(x)
    holder.boxes = boxes

    function holder:HasFocus()
        for _, b in ipairs(boxes) do if b:HasFocus() then return true end end
        return false
    end

    function holder:GetValue()
        local g, s, c = boxes[1]:GetNumber(), boxes[2]:GetNumber(), boxes[3]:GetNumber()
        if not g and not s and not c then return nil end
        return (g or 0) * 10000 + math.min(99, s or 0) * 100 + math.min(99, c or 0)
    end

    function holder:SetValue(copper)
        if not copper then
            for _, b in ipairs(boxes) do b:SetText("") end
            return
        end
        copper = math.floor(copper)
        boxes[1]:SetText(tostring(math.floor(copper / 10000)))
        boxes[2]:SetText(tostring(math.floor(copper / 100) % 100))
        boxes[3]:SetText(tostring(copper % 100))
    end
    return holder
end

----------------------------------------------------------------- Item icon

--- Quality borders follow the Bags settings (on/off, from which rarity,
--- thickness, style), so an item looks the same here as in your bags.
--- Without ForeverForge Bags there are no border settings, so icons are
--- plain. Thickness is scaled from a bag slot (the suite's slot size, 44 px)
--- to the icon.
-- (An older core, without F.Defaults, gets the same numbers.)
local CD = F.Defaults
local BAG_SLOT = (CD and CD.slotSize) or 44
local BORDER = (CD and CD.borderSize and CD.borderSize.default) or 3

local function borderFor(quality, size)
    if not quality or not (F.Registry and F.Registry:Get("bags")) then return nil end
    local b = F.Config:GetStore("bags")
    if not b then return nil end
    -- Read the way Bags reads them (its helper), or directly from an
    -- older Bags without one.
    local FB = ForeverForgeBags
    local q = (FB and FB.QualitySettings) and FB.QualitySettings(b) or {
        borders = b:Get("quality.borders", true),
        minimum = b:Get("quality.minimum", 0),
        thickness = b:Get("quality.thickness", BORDER),
        style = b:Get("quality.style", "border"),
    }
    if not q.borders then return nil end
    if quality < (q.minimum or 0) then return nil end
    local thick = q.thickness or BORDER
    return {
        thickness = math.max(1, math.floor(thick * size / BAG_SLOT + 0.5)),
        style = q.style or "border",
    }
end

--- A square item icon with quality border and item tooltip.
function Kit.Icon(parent, size)
    local b = F.NewFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.icon:SetAllPoints(b)
    function b:SetItem(texture, quality)
        self.icon:SetTexture(texture or "Interface\\Icons\\INV_Misc_QuestionMark")
        -- The border for the size it is now (a list's text size can change).
        local opts = borderFor(quality, math.floor((self:GetWidth() or size) + 0.5))
        if opts then
            M:ApplyQualityBorder(self, quality, opts)
        else
            M:ApplyQualityBorder(self, nil)
        end
    end
    return b
end

--- The auction house's required level for a key, or nil.
local function requiredLevel(key)
    if key and C_AuctionHouse and C_AuctionHouse.GetItemKeyRequiredLevel then
        local ok, v = pcall(C_AuctionHouse.GetItemKeyRequiredLevel, key)
        if ok and type(v) == "number" and v > 0 then return v end
    end
end

--- Put the right number in the tooltip's "Requires Level N" line (an
--- item link on Forever gives the item's base level). Red when you're
--- below it, as the game draws it.
local function fixRequiredLevel(req)
    if not req or not ITEM_MIN_LEVEL then return end
    local pattern = "^" .. ITEM_MIN_LEVEL:gsub("%%d", "(%%d+)") .. "$"
    for i = 2, GameTooltip:NumLines() do
        local fs = _G["GameTooltipTextLeft" .. i]
        local text = fs and fs:GetText()
        if type(text) == "string" and not (issecretvalue and issecretvalue(text)) and text:match(pattern) then
            fs:SetText(ITEM_MIN_LEVEL:format(req))
            -- Red by the level of whoever you shop for (the window's
            -- "Shopping for" picker), else yours (SkullCandyEdit 11-24).
            local level = UnitLevel("player") or 0
            local Shop, U = A.ShopFor, A.Upgrade
            local target = Shop and Shop.Target and Shop:Target()
            local p = target and U and U.ProfileFor and U.ProfileFor(target)
            if p and tonumber(p.level) then level = tonumber(p.level) end
            if level < req then fs:SetTextColor(1, 0.13, 0.13) else fs:SetTextColor(1, 1, 1) end
            return
        end
    end
end

--- Show an item tooltip for a link or a key.
---
--- A grouped row (a key only) is shown exactly as Blizzard's auction
--- window shows its rows: SetItemKey with the item level, the suffix AND
--- the auction house's required level. On Forever the same item is listed
--- at different levels and only the auction house knows which: an item
--- link says "Requires Level 6" for a level 16 bow.
---
--- A single auction (a link, `exact` = true) is shown from its own link,
--- as Blizzard does - that's where a random suffix's stats ("of the Owl")
--- are - with the Requires Level line corrected from the key.
---
--- `place` (optional): a function that puts the tooltip somewhere of its
--- own (the live board's tiles: right beside the tile).
function Kit.ItemTooltip(owner, link, key, exact, place)
    if place then
        GameTooltip:SetOwner(owner, "ANCHOR_NONE")
        place(GameTooltip)
    else
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    end
    -- A grouped row of one random suffix ("of the Boar") is one roll: once
    -- its listings have been seen, show a real one - with its stats - not
    -- Blizzard's "may vary in stats" group tooltip (Abe 11-13).
    if not link and not exact and key and (key.itemSuffix or 0) ~= 0 and A.ListingLink then
        local real = A.ListingLink(key)
        if real then link, exact = real, true end
    end
    local hasLink = link and link:find("item:", 1, true)
    if hasLink and (exact or not key) then
        GameTooltip:SetHyperlink(link)
        GameTooltip:Show()
        fixRequiredLevel(requiredLevel(key))
    elseif key and key.itemID and GameTooltip.SetItemKey then
        GameTooltip:SetItemKey(key.itemID, key.itemLevel, key.itemSuffix, requiredLevel(key))
    elseif hasLink then
        GameTooltip:SetHyperlink(link)
    elseif key and key.itemID then
        local built = A.LinkFromKey(key)
        if built and built:find("item:", 1, true) then GameTooltip:SetHyperlink(built)
        else GameTooltip:SetItemByID(key.itemID) end
    end
    GameTooltip:Show()
end
