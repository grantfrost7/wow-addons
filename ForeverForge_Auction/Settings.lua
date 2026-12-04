--[[---------------------------------------------------------------------------
    ForeverForge Auction - Settings.lua

    The settings schema. The core window draws the ordinary controls; the
    posting conditions (three ordered columns) and the posting ignore list
    (drag items in, right-click to take out) draw themselves.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W, Kit = F.Media, F.Widgets, A.Kit
local unpackColor = M.unpackColor
local Conditions = A.Conditions

local function redrawPane()
    if F.Settings and F.Settings.BuildPane then F.Settings:BuildPane(true) end
end

-- The core's shared values (F.Defaults, F.Options, W:Confirm,
-- W:ArrowButtons) came with the core release after 1.26.8. With an older
-- core this file still loads and works: the same numbers and plain
-- stand-ins below, so nothing stops on a Lua error.
local CD = F.Defaults or {}
local DISABLED_ALPHA = CD.disabledAlpha or 0.4
local SWATCH_LIST = (CD.swatch and CD.swatch.list) or 16
local FONT_SIZE = CD.fontSize or { min = 6, max = 32 }

--- A window scale slider (F.Options.Scale: 50-150%, step 5, default 100).
local function scaleOption(key, opts)
    if F.Options and F.Options.Scale then return F.Options.Scale(key, opts) end
    local o = { key = key, type = "slider", default = 100, min = 50, max = 150, step = 5, unit = "%" }
    for k, v in pairs(opts) do o[k] = v end
    return o
end

local function confirm(text, action)
    if W.Confirm then W:Confirm(text, action) return end
    -- Older core: its own yes / no box (a new key, never a new table).
    if not StaticPopupDialogs.FOREVERFORGE_AUCTION_SETTINGS_CONFIRM then
        StaticPopupDialogs.FOREVERFORGE_AUCTION_SETTINGS_CONFIRM = {
            text = "%s", button1 = YES or "Yes", button2 = NO or "No",
            OnAccept = function(_, data) if data and data.action then data.action() end end,
            timeout = 0, whileDead = 1, hideOnEscape = 1, preferredIndex = 3,
        }
    end
    StaticPopup_Show("FOREVERFORGE_AUCTION_SETTINGS_CONFIRM", text, nil, { action = action })
end

-- The settings window's sizes for list editors (lines, controls, icons),
-- so these pages match the density picked in the core settings.
local LIST_FALLBACK = { lineH = 24, ctrlH = 20, font = 11, caption = 9, swatch = 16, buttonH = 22,
    buttonFont = 10, iconSize = 30, iconGap = 4, topH = 30, cardHead = 30, cardGap = 8, pad = 8 }
local function listMetrics()
    if W.ListMetrics then return W.ListMetrics() end
    local m = F.Settings and F.Settings.metrics
    return (m and m.list) or LIST_FALLBACK
end

--- The core's up / down pair; the end that can't move is greyed out.
local function arrows(parent, size, canUp, canDown, onUp, onDown)
    local holder, up, down
    if W.ArrowButtons then
        holder, up, down = W:ArrowButtons(parent, onUp, onDown, size)
        if holder.SetEnds then
            holder:SetEnds(canUp, canDown)
            return holder
        end
    else
        -- Older core: the same pair from plain buttons.
        holder = F.NewFrame("Frame", nil, parent)
        holder:SetSize(size * 2 + 2, size)
        local function arrow(tex, onClick)
            local b = W:Button(holder, "", "ghost", size, size)
            local t = b:CreateTexture(nil, "OVERLAY")
            t:SetTexture(tex)
            t:SetSize(size - 6, size - 6)
            t:SetPoint("CENTER")
            b:SetScript("OnClick", function() if onClick then onClick() end end)
            return b
        end
        up = arrow("Interface\\Buttons\\Arrow-Up-Up", onUp)
        up:SetPoint("LEFT", holder, "LEFT", 0, 0)
        down = arrow("Interface\\Buttons\\Arrow-Down-Up", onDown)
        down:SetPoint("LEFT", up, "RIGHT", 2, 0)
    end
    local function off(b)
        b:EnableMouse(false)
        b:SetAlpha(DISABLED_ALPHA)
    end
    if not canUp then off(up) end
    if not canDown then off(down) end
    return holder
end

------------------------------------------------------ Posting conditions

local COL_HEAD, COL_GAP = 54, 10

-- A condition card: its name and buttons on top, its price or modifier
-- below, each one list control tall.
local function condH() return listMetrics().ctrlH * 2 + 8 end
local function topH() return listMetrics().topH end

local function conditionsHeight()
    local data, most = Conditions:Get(), 1
    for _, col in ipairs(Conditions.COLUMNS) do most = math.max(most, #data[col.key]) end
    return topH() + COL_HEAD + most * condH() + 24
end

local function buildCondition(column, data, colKey, i, y)
    local list = data[colKey]
    local c = list[i]
    local save = function() Conditions:Save(data) end
    local L = listMetrics()
    local ctrl = L.ctrlH

    -- The core's list-editor card (W:Card): its head one control tall
    -- with the remove and move buttons at the right. An older core gets
    -- the same inset box, built here.
    local card
    if W.Card then
        card = W:Card(column, { variant = "inset", headHeight = ctrl + 4, pad = 3, height = condH() - 4 })
    else
        card = F.NewFrame("Frame", nil, column)
        card:SetHeight(condH() - 4)
        M:CreatePanel(card, "inset")
    end
    card:SetPoint("TOPLEFT", column, "TOPLEFT", 8, y)
    card:SetPoint("TOPRIGHT", column, "TOPRIGHT", -8, y)

    -- Top line: number, name, and the remove / move buttons.
    local remove = W:Button(card, "\195\151", "danger", ctrl, ctrl - 2)
    remove:SetScript("OnClick", function()
        table.remove(list, i)
        save()
        redrawPane()
    end)
    W.AttachTooltip(remove, "Remove this condition")

    local order = arrows(card, ctrl - 2, i > 1, i < #list, function()
        list[i], list[i - 1] = list[i - 1], list[i]
        save()
        redrawPane()
    end, function()
        list[i], list[i + 1] = list[i + 1], list[i]
        save()
        redrawPane()
    end)
    if card.AddHeadControl then
        card:AddHeadControl(remove)
        card:AddHeadControl(order, 4)
    else
        remove:SetPoint("TOPRIGHT", card, "TOPRIGHT", -3, -3)
        order:SetPoint("RIGHT", remove, "LEFT", -4, 0)
    end

    local num = M:Label(card, i .. ".", "mono", L.font, M.color.textFaint)
    num:SetPoint("LEFT", card, "TOPLEFT", 8, -3 - (ctrl - 2) / 2)
    local name = M:Label(card, Conditions.SOURCE_NAME[c.src] or c.src, "body", L.font + 1, M.color.text)
    name:SetPoint("LEFT", num, "RIGHT", 6, 0)
    name:SetPoint("RIGHT", order, "LEFT", -4, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)

    -- Bottom line: the fixed price, or the modifier.
    if c.src == "fixed" then
        local money = Kit.Money(card, { compact = true, height = ctrl })
        money:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 8, 3)
        money:SetValue(c.amount or 0)
        local function commit()
            c.amount = money:GetValue() or 0
            save()
        end
        for _, child in ipairs({ money:GetChildren() }) do
            if child.box then child.box:HookScript("OnEditFocusLost", commit) end
        end
    else
        -- The modifier: off means the price as is, on multiplies it.
        -- A line holds the bottom row, so the checkbox and the box line
        -- up on its middle.
        local bottom = F.NewFrame("Frame", nil, card)
        bottom:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 8, 3)
        bottom:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 3)
        bottom:SetHeight(ctrl)
        local toggle = W:Toggle(bottom, nil)
        toggle:SetPoint("LEFT", bottom, "LEFT", 0, 0)
        local label = M:Label(bottom, "Multiply by", "body", L.font, M.color.textDim)
        label:SetPoint("LEFT", toggle, "RIGHT", 6, 0)
        local input = Kit.Input(bottom, { width = 56, height = ctrl, maxLetters = 6, justify = "RIGHT" })
        input:SetPoint("LEFT", label, "RIGHT", 8, 0)

        local function show(on)
            input:SetShown(on)
            label:SetTextColor(unpackColor(on and M.color.text or M.color.textDim))
        end
        toggle:SetChecked(c.mult ~= nil, true)
        input:SetText(c.mult and (string.format("%.2f", c.mult):gsub("%.?0+$", "")) or "1.5")
        show(c.mult ~= nil)
        toggle:SetScript("OnClick", function(self)
            self:SetChecked(not self.checked, true)
            if self.checked then
                c.mult = tonumber(input:GetText()) or 1.5
            else
                c.mult = nil
            end
            show(self.checked)
            save()
        end)
        -- The words click the box too.
        local hit = F.NewFrame("Button", nil, bottom)
        hit:SetPoint("TOPLEFT", label, "TOPLEFT", -6, 2)
        hit:SetPoint("BOTTOMRIGHT", label, "BOTTOMRIGHT", 2, -2)
        hit:SetScript("OnClick", function() toggle:Click() end)
        hit:SetScript("OnEnter", function() if toggle.fgHover then toggle.fgHover(true) end end)
        hit:SetScript("OnLeave", function() if toggle.fgHover then toggle.fgHover(false) end end)
        input.box:HookScript("OnTextChanged", function(_, user)
            if not user then return end
            local n = tonumber(input:GetText())
            if n and n > 0 then c.mult = n; save() end
        end)
        W.AttachTooltip(toggle, "Modifier", "Turn on to multiply this price, e.g. vendor price × 1.5.")
    end
    return card
end

local function buildColumn(holder, data, col)
    local column = F.NewFrame("Frame", nil, holder)
    M:CreatePanel(column, "flat")

    local title = M:Label(column, string.upper(col.name), "display", 12, M.color.textBright)
    title:SetPoint("TOPLEFT", column, "TOPLEFT", 10, -12)
    local desc = M:Label(column, col.desc, "body", 11, M.color.textDim)
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
    desc:SetPoint("RIGHT", column, "RIGHT", -8, 0)
    desc:SetJustifyH("LEFT")

    -- Top right, so it never moves as the list grows.
    local add = W:Dropdown(column, {
        width = 78, height = listMetrics().buttonH, listWidth = 200, compact = true,
        placeholder = "+ ADD",
        header = "ADD A CONDITION",
        items = function()
            local items = {}
            for _, s in ipairs(Conditions.SOURCES) do
                items[#items + 1] = { key = s.key, name = s.name }
            end
            return items
        end,
        onSelect = function(item)
            local c = { src = item.key }
            if item.key == "fixed" then c.amount = 10000 end
            table.insert(data[col.key], c)
            Conditions:Save(data)
            redrawPane()
        end,
    })
    add:SetPoint("TOPRIGHT", column, "TOPRIGHT", -8, -8)
    add.text:SetTextColor(unpackColor(M.color.accent))
    add.text:SetPoint("LEFT", add, "LEFT", 8, 0)

    local list = data[col.key]
    if #list == 0 then
        local none = M:Label(column, "No conditions - nothing limits this.", "body", listMetrics().font, M.color.textFaint)
        none:SetPoint("TOPLEFT", column, "TOPLEFT", 12, -COL_HEAD - 6)
        none:SetPoint("RIGHT", column, "RIGHT", -8, 0)
        none:SetJustifyH("LEFT")
        if col.key == "normal" then
            none:SetText("Add at least one - without a normal price nothing is posted.")
            none:SetTextColor(unpackColor(M.color.danger))
        end
    end
    for i = 1, #list do
        buildCondition(column, data, col.key, i, -COL_HEAD - (i - 1) * condH())
    end
    return column
end

local function buildConditionsEditor(parent)
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(conditionsHeight() - 8)
    local data = F.CopyTable(Conditions:Get())

    local L = listMetrics()
    local reset = W:Button(holder, "RESET TO DEFAULTS", "ghost", 150, L.buttonH)
    reset:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -2)

    local intro = M:Label(holder,
        "Each column is checked from the top. The first condition that has a price is used.",
        "body", L.font, M.color.textDim)
    intro:SetPoint("LEFT", holder, "TOPLEFT", 0, -2 - L.buttonH / 2)
    reset:SetScript("OnClick", function()
        confirm("Put the posting conditions back to the defaults?", function()
            Conditions:Reset()
            redrawPane()
        end)
    end)

    local columns = {}
    for i, col in ipairs(Conditions.COLUMNS) do
        columns[i] = buildColumn(holder, data, col)
    end
    local function layout()
        local w = holder:GetWidth() or 0
        if w < 30 then return end
        local cw = math.floor((w - COL_GAP * 2) / 3)
        for i, column in ipairs(columns) do
            column:ClearAllPoints()
            column:SetPoint("TOPLEFT", holder, "TOPLEFT", (i - 1) * (cw + COL_GAP), -topH())
            column:SetPoint("BOTTOM", holder, "BOTTOM", 0, 0)
            column:SetWidth(cw)
        end
    end
    holder:SetScript("OnSizeChanged", layout)
    layout()
    return holder
end

-------------------------------------------------------------- Ignore list

-- Icons as big as the Bags custom sections' (list metrics), 16 a row.
local PER_ROW = 16

local function ignoreHeight()
    local L = listMetrics()
    local n = #A.Ignore:List()
    local rows = math.max(1, math.ceil(n / PER_ROW))
    return L.topH + rows * (L.iconSize + L.iconGap) - L.iconGap + L.pad * 2 + 8
end

local function takeCursorItem()
    local kind, itemID = GetCursorInfo()
    if kind ~= "item" or not itemID then return false end
    ClearCursor()
    A.Ignore:Add(itemID)
    redrawPane()
    return true
end

local function buildIgnoreList(parent)
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(ignoreHeight() - 8)
    local ids = A.Ignore:List()
    local L = listMetrics()
    local ICON, ICON_GAP = L.iconSize, L.iconGap

    local clear = W:Button(holder, "CLEAR ALL", "danger", 100, L.buttonH)
    clear:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -2)

    local intro = M:Label(holder,
        string.format("%d item%s never posted. Drag items from your bags into the box; right-click one to take it out.",
            #ids, #ids == 1 and " is" or "s are"),
        "body", L.font, M.color.textDim)
    intro:SetPoint("LEFT", holder, "TOPLEFT", 0, -2 - L.buttonH / 2)
    clear:SetScript("OnClick", function()
        if #ids == 0 then return end
        confirm(string.format("Take all %d item%s off the posting ignore list?", #ids, #ids == 1 and "" or "s"),
            function()
                A.Ignore:Clear()
                redrawPane()
            end)
    end)

    local zone = F.NewFrame("Button", nil, holder)
    zone:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -L.topH)
    zone:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 0, 0)
    M:CreatePanel(zone, "inset")
    zone:RegisterForClicks("LeftButtonUp")
    zone:SetScript("OnClick", takeCursorItem)
    zone:SetScript("OnReceiveDrag", takeCursorItem)
    zone:SetScript("OnEnter", function(self)
        if GetCursorInfo() == "item" then M:SetPanelBorderColor(self, M.color.accent) end
    end)
    zone:SetScript("OnLeave", function(self) M:SetPanelBorderColor(self, M.color.border) end)

    if #ids == 0 then
        local hint = M:Label(zone, "Drag items here from your bags", "body", L.font, M.color.textFaint)
        hint:SetPoint("CENTER")
    end

    for i, itemID in ipairs(ids) do
        local col = (i - 1) % PER_ROW
        local row = math.floor((i - 1) / PER_ROW)
        local b = Kit.Icon(zone, ICON)
        b:SetPoint("TOPLEFT", zone, "TOPLEFT", L.pad + col * (ICON + ICON_GAP), -L.pad - row * (ICON + ICON_GAP))
        local _, _, quality, _, _, _, _, _, _, icon = F.API.GetItemInfo(itemID)
        b:SetItem(icon or (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)), quality)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetItemByID, GameTooltip, itemID)
            Kit.TipLine("Right-click to take it off the ignore list.", "tipHint", true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b:SetScript("OnClick", function(_, button)
            if takeCursorItem() then return end
            if button == "RightButton" then
                A.Ignore:Remove(itemID)
                redrawPane()
            end
        end)
        b:SetScript("OnReceiveDrag", takeCursorItem)
    end
    return holder
end

------------------------------------------------------------ Mail gold alts

-- A line per character: list line height plus room for the toggle.
local function altRow() return listMetrics().lineH + 4 end

local function otherCharacters()
    local mine, out = A.Mail.MyKey(), {}
    for _, ch in ipairs(A.Mail:Characters()) do
        if ch.key ~= mine then out[#out + 1] = ch end
    end
    return out
end

local function altsHeight()
    return 44 + math.max(1, #otherCharacters()) * altRow() + 8
end

local function buildAltList(parent)
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(altsHeight() - 8)
    local alts = otherCharacters()
    local L = listMetrics()

    local intro = M:Label(holder,
        "This character always has a column. Check other characters to add theirs. A character appears here once it has logged in with this addon.",
        "body", L.font, M.color.textDim)
    intro:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -6)
    intro:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
    intro:SetJustifyH("LEFT")

    if #alts == 0 then
        local none = M:Label(holder, "No other characters yet.", "body", L.font, M.color.textFaint)
        none:SetPoint("TOPLEFT", holder, "TOPLEFT", 4, -44)
        return holder
    end

    local shown = A.Mail:ShownAlts()
    for i, ch in ipairs(alts) do
        local y = -40 - (i - 1) * altRow()
        local t = W:Toggle(holder, function(on) A.Mail:SetAltShown(ch.key, on) end)
        t:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, y)
        t:SetChecked(shown[ch.key] and true or false, true)

        local s = A.Mail:Summary(ch.key)
        local name = M:Label(holder, ch.name, "body", L.font + 1, M.color.text)
        name:SetPoint("LEFT", t, "RIGHT", 10, 0)
        -- The name clicks the box too.
        local hit = F.NewFrame("Button", nil, holder)
        hit:SetPoint("TOPLEFT", name, "TOPLEFT", -10, 2)
        hit:SetPoint("BOTTOMRIGHT", name, "BOTTOMRIGHT", 2, -2)
        hit:SetScript("OnClick", function() t:SetChecked(not t.checked) end)
        hit:SetScript("OnEnter", function() if t.fgHover then t.fgHover(true) end end)
        hit:SetScript("OnLeave", function() if t.fgHover then t.fgHover(false) end end)
        -- With how old that mailbox read is (core 2.0), red when stale.
        local age = A.Mail.ReadAge and A.Mail:ReadAge(ch.key)
        local meta = M:Label(holder, string.format("mailbox %s   coming %s%s",
            A.MoneyPlain(s.mailbox), A.MoneyPlain(s.coming), age and ("   " .. age) or ""), "mono", L.caption + 1, M.color.textDim)
        meta:SetPoint("LEFT", name, "RIGHT", 12, 0)

        local forget = W:Button(holder, "FORGET", "danger", 80, L.buttonH)
        forget:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
        forget:SetPoint("TOP", t, "CENTER", 0, L.buttonH / 2)
        forget:SetScript("OnClick", function()
            confirm("Forget " .. ch.name .. "'s mail gold?\n\nIt comes back the next time that character logs in.", function()
                A.Mail:Forget(ch.key)
                redrawPane()
            end)
        end)
    end
    return holder
end

------------------------------------------------------------------ Schema

------------------------------------------------------ Tooltip lines

-- Customize mode's editor: every tooltip line on one compact line,
--
--   SHOW       LINE            PART 1       PART 2       DIVIDER  COLOURS  FONT     SIZE  ORDER
--   [Always v] Lowest now      [Age: On v]               [None v] [l][v]  [Def v]  [  ]  ^ v
--
-- Show first (Always / With Ctrl / Hidden), then the line's own parts (how
-- old the price is, a disenchant result's chance and value...), its fancy
-- divider, label and value colours, font and size, and up / down to move
-- it. Sized so all of it fits one line (like Info Panels' slot editor).
local TROW, THEAD, TTOP = 24, 16, 38
local TH = 20
local TFONT = 11
local TCOL = {
    vis = 0, visW = 92,
    name = 98, nameW = 104,
    p1 = 206, p2 = 310, pW = 100,
    div = 414, divW = 62,
    lc = 482, vc = 502,
    font = 524, fontW = 82,
    size = 612, sizeW = 30,
    up = 648,
}
-- The width all the columns need. A narrower pane squeezes the columns
-- (and the dropdowns and names in them) to fit; swatches, the size box and
-- the arrows keep their size, and so do the gaps between columns.
local TFULL = 694
-- The squeezable columns, as x ranges, and what is left over.
local TFLEX = {
    { TCOL.vis, TCOL.vis + TCOL.visW }, { TCOL.name, TCOL.name + TCOL.nameW },
    { TCOL.p1, TCOL.p1 + TCOL.pW }, { TCOL.p2, TCOL.p2 + TCOL.pW },
    { TCOL.div, TCOL.div + TCOL.divW }, { TCOL.font, TCOL.font + TCOL.fontW },
}
local TFLEX_W = 0
for _, r in ipairs(TFLEX) do TFLEX_W = TFLEX_W + r[2] - r[1] end
local TFIXED = TFULL - TFLEX_W

--- How much the squeezable columns shrink in a pane `w` wide (1 = not).
local function squeezeFor(w)
    if not w or w < 30 then return 1 end
    return math.max(0.4, math.min(1, (w - TFIXED) / TFLEX_W))
end

--- Where a full-width x lands with the columns squeezed by k: only the
--- squeezable columns to its left (and the part of one it is in) shrink.
local function squeezeX(x, k)
    local lost = 0
    for _, r in ipairs(TFLEX) do
        if x > r[1] then lost = lost + (math.min(x, r[2]) - r[1]) end
    end
    return x - lost * (1 - k)
end

--- A compact core dropdown (W:Dropdown{ compact = true }) at the editor's
--- text size, its Blizzard arrow fitted to the short row.
local function fitRow(d)
    M:ApplyFont(d.text, "body", TFONT)
    if not F.Defaults then
        -- An older core has no compact dropdown: the same, done here.
        d.text:SetPoint("RIGHT", d, "RIGHT", -18, 0)
        d.text:SetWordWrap(false)
        d.arrow:SetSize(11, 11)
        d.arrow:ClearAllPoints()
        d.arrow:SetPoint("RIGHT", d, "RIGHT", -5, 0)
    end
    if d.fgLook == "blizzard" then
        -- Blizzard's round arrow button, fitted to the short row. Its hover
        -- and open states set the atlas back to full size: fit it again.
        local function fit() d.arrow:SetSize(16, 16) end
        d.arrow:ClearAllPoints()
        d.arrow:SetPoint("RIGHT", d, "RIGHT", 1, -1)
        fit()
        local setOpen = d.fgSetOpen
        function d:fgSetOpen(open)
            setOpen(self, open)
            fit()
        end
        d:HookScript("OnEnter", fit)
        d:HookScript("OnLeave", fit)
    end
    return d
end

--- Put each cell at its column, the squeezable ones squeezed by k.
local function placeCells(cells, k)
    for _, cell in ipairs(cells) do
        local x = squeezeX(cell.x, k)
        cell.frame:ClearAllPoints()
        cell.frame:SetPoint("LEFT", cell.anchor, "LEFT", math.floor(x + 0.5), 0)
        if cell.w then cell.frame:SetWidth(math.floor(cell.w * k + 0.5)) end
    end
end

local function linesHeight()
    if not A.Get("tooltip.customize", false) then return 30 end
    return TTOP + THEAD + #A.Tooltip.LINES * TROW + 12
end

--- What a part choice reads as, short: "Right+Ctrl", "Before", "On".
local SHORT = { right = "Right", left = "Left", show = "On", hide = "Off" }
local function shortChoice(part, choice)
    local key = A.Tooltip.KeyName()
    if choice == "rightKey" then return "Right+" .. key end
    if choice == "leftKey" then return "Left+" .. key end
    if part.key == "chance" then
        if choice == "left" then return "Before" end
        if choice == "right" then return "After" end
    end
    return SHORT[choice] or choice
end

local function choiceLabel(opt)
    return (string.gsub(opt[2], "with key", "with " .. A.Tooltip.KeyName()))
end

local function saveLines(list)
    local out = {}
    for i, c in ipairs(list) do
        out[i] = { key = c.key, vis = c.vis, parts = c.parts, font = c.font, size = c.size,
            lc = c.lc, vc = c.vc, div = c.div }
    end
    A.Set("tooltip.lines", out)
end

local function buildLineRow(holder, list, i, y, cells)
    local c = list[i]
    local def = A.Tooltip.BY_KEY[c.key]
    -- The core's list-editor line (W:ListRow): the band on every other
    -- line. Its cells are placed by placeCells, not the row's own slots.
    local line
    if W.ListRow then
        line = W:ListRow(holder, { index = i, height = TROW - 2 })
    else
        line = F.NewFrame("Frame", nil, holder)
        line:SetHeight(TROW - 2)
        if i % 2 == 0 then
            local stripe = line:CreateTexture(nil, "BACKGROUND")
            stripe:SetAllPoints(line)
            stripe:SetTexture(M.texture.blank)
            stripe:SetVertexColor(1, 1, 1, 0.025)
        end
    end
    line:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, y)
    line:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, y)
    -- Placed by placeCells once the editor knows its width.
    local function at(frame, x, w)
        cells[#cells + 1] = { frame = frame, anchor = line, x = x, w = w }
    end
    local function save() saveLines(list) end

    -- SHOW: always, with the detail key, or not at all.
    local key = A.Tooltip.KeyName()
    local VIS = def.noKey and { { "always", "Shown" }, { "hide", "Hidden" } }
        or { { "always", "Always" }, { "key", "With " .. key }, { "hide", "Hidden" } }
    local visDrop
    visDrop = fitRow(W:Dropdown(line, {
        width = TCOL.visW, height = TH, listWidth = 140, compact = true,
        items = function()
            local items = {}
            for _, o in ipairs(VIS) do items[#items + 1] = { key = o[1], name = o[2], selected = o[1] == c.vis } end
            return items
        end,
        onSelect = function(item) c.vis = item.key; visDrop:SetSelected(item.name); save() end,
        tooltipTitle = "Show",
        tooltipBody = "Always, only while you hold " .. key .. " (the detail key, Tooltip & prices above), or not at all.",
    }))
    for _, o in ipairs(VIS) do if o[1] == c.vis then visDrop:SetSelected(o[2]) end end
    at(visDrop, TCOL.vis, TCOL.visW)

    -- LINE: its name, with what it is on hover.
    local nameHolder = F.NewFrame("Frame", nil, line)
    nameHolder:SetSize(TCOL.nameW, TH)
    at(nameHolder, TCOL.name, TCOL.nameW)
    local name = M:Label(nameHolder, def.name, "body", TFONT, c.vis == "hide" and M.color.textFaint or M.color.text)
    name:SetPoint("LEFT", nameHolder, "LEFT", 4, 0)
    name:SetPoint("RIGHT", nameHolder, "RIGHT", 0, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    W.AttachTooltip(nameHolder, def.name, def.desc)

    -- PART 1 / PART 2: the line's own pieces.
    for n, part in ipairs(def.parts or {}) do
        if n > 2 then break end
        local d
        d = fitRow(W:Dropdown(line, {
            width = TCOL.pW, height = TH, listWidth = 170, compact = true,
            items = function()
                local items = {}
                for _, o in ipairs(part.opts) do
                    items[#items + 1] = { key = o[1], name = choiceLabel(o), selected = o[1] == c.parts[part.key] }
                end
                return items
            end,
            onSelect = function(item)
                c.parts[part.key] = item.key
                d:SetSelected(part.name .. ": " .. shortChoice(part, item.key))
                save()
            end,
            tooltipTitle = part.name,
            tooltipBody = part.desc,
        }))
        d:SetSelected(part.name .. ": " .. shortChoice(part, c.parts[part.key]))
        at(d, n == 1 and TCOL.p1 or TCOL.p2, TCOL.pW)
    end

    -- DIVIDER: the fancy divider above / below / both / none.
    local DIV = { { "none", "None" }, { "above", "Above" }, { "below", "Below" }, { "both", "Both" } }
    local divDrop
    divDrop = fitRow(W:Dropdown(line, {
        width = TCOL.divW, height = TH, listWidth = 110, compact = true,
        items = function()
            local items = {}
            for _, o in ipairs(DIV) do items[#items + 1] = { key = o[1], name = o[2], selected = o[1] == c.div } end
            return items
        end,
        onSelect = function(item) c.div = item.key; divDrop:SetSelected(item.name); save() end,
        tooltipTitle = "Divider",
        tooltipBody = (A.Tooltip.IsBlizzard() and "A divider line" or "The suite's fancy divider line")
            .. " above this line, below it, both or none.",
    }))
    for _, o in ipairs(DIV) do if o[1] == c.div then divDrop:SetSelected(o[2]) end end
    at(divDrop, TCOL.div, TCOL.divW)

    -- COLOURS: label, value. Kept as { r, g, b } inside tooltip.lines.
    local function swatch(field, fallback, title, body)
        local sw = W:ColorSwatch(line, {
            format = "rgb", size = SWATCH_LIST,
            -- Both shapes, so an older core's array-only swatch reads it too.
            get = function()
                local v = c[field]
                if type(v) == "table" and v.r then return { v.r, v.g, v.b, 1, r = v.r, g = v.g, b = v.b } end
                return fallback
            end,
            set = function(col)
                c[field] = { r = col.r or col[1], g = col.g or col[2], b = col.b or col[3] }
                save()
            end,
            tooltipTitle = title, tooltipBody = body,
        })
        return sw
    end
    -- Unpicked, a swatch shows the line's colour as it ships (the skin's).
    local labelColour, valueColour = A.Tooltip.DefaultColors()
    at(swatch("lc", labelColour, "Label color", "The color of this line's label (the left side). RESET ALL above puts every line back as it ships."), TCOL.lc)
    at(swatch("vc", valueColour, "Value color", "The color of this line's value (the right side)."), TCOL.vc)

    -- FONT and SIZE.
    local fontDrop
    fontDrop = fitRow(W:Dropdown(line, {
        width = TCOL.fontW, height = TH, listWidth = 200, header = "FONT", compact = true,
        items = function()
            local items = { { key = false, name = "Default", selected = c.font == nil, textColor = M.color.textMuted } }
            for _, it in ipairs(M:MediaItems("font", c.font)) do items[#items + 1] = it end
            return items
        end,
        onSelect = function(item)
            c.font = item.key or nil
            fontDrop:SetSelected(item.name)
            save()
        end,
        tooltipTitle = "Font",
        tooltipBody = "This line's font. Default = the tooltip's own.",
    }))
    fontDrop:SetSelected(c.font or "Default")
    at(fontDrop, TCOL.font, TCOL.fontW)

    -- The suite's text size range (F.Defaults.fontSize).
    local FS = FONT_SIZE
    local size = W:EditBox(line, { width = TCOL.sizeW, height = TH, fontSize = TFONT,
        text = c.size and tostring(c.size) or "", placeholder = "",
        onChange = function(t)
            local n = tonumber(t)
            c.size = (n and n >= FS.min and n <= FS.max) and math.floor(n) or nil
            save()
        end })
    size.editBox:SetNumeric(true)
    size.editBox:SetMaxLetters(2)
    W.AttachTooltip(size, "Size", string.format("This line's text size (%d to %d). Empty = the tooltip's own.",
        FS.min, FS.max))
    at(size, TCOL.size)

    -- ORDER.
    local order = arrows(line, TH, i > 1, i < #list, function()
        list[i], list[i - 1] = list[i - 1], list[i]
        save(); redrawPane()
    end, function()
        list[i], list[i + 1] = list[i + 1], list[i]
        save(); redrawPane()
    end)
    at(order, TCOL.up)
end

local function buildTooltipLines(parent)
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(linesHeight() - 12)
    if not A.Get("tooltip.customize", false) then
        local hint = M:Label(holder, "Turn on Customize the tooltip above to pick what each line shows, when, and how it looks.",
            "body", 12, M.color.textDim)
        hint:SetPoint("TOPLEFT", holder, "TOPLEFT", 2, -4)
        return holder
    end

    local list = A.Tooltip.Config()

    local intro = M:Label(holder, "Every line of the auction block, top to bottom. Changes show the next time you point at an item.",
        "body", 11, M.color.textDim)
    intro:SetPoint("TOPLEFT", holder, "TOPLEFT", 2, -8)
    local reset = W:Button(holder, "RESET ALL", "ghost", 96, 24)
    reset:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -2)
    reset:SetScript("OnClick", function()
        confirm("Put every tooltip line back the way it ships - order, what shows, colors and fonts?", function()
            A.Set("tooltip.lines", nil)
            redrawPane()
        end)
    end)

    local head = F.NewFrame("Frame", nil, holder)
    head:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -TTOP)
    head:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -TTOP)
    head:SetHeight(THEAD)
    local cells = {}
    local function h(text, x)
        -- Blizzard's gold captions stay at 8 here: COLOURS has 42 px.
        local l = Kit.Caption(head, text, 8, nil, 8)
        cells[#cells + 1] = { frame = l, anchor = head, x = x + 2 }
    end
    h("SHOW", TCOL.vis)
    h("LINE", TCOL.name)
    h("PART 1", TCOL.p1)
    h("PART 2", TCOL.p2)
    h("DIVIDER", TCOL.div)
    h("COLORS", TCOL.lc - 2)
    h("FONT", TCOL.font)
    h("SIZE", TCOL.size)
    h("ORDER", TCOL.up)

    for i = 1, #list do
        buildLineRow(holder, list, i, -(TTOP + THEAD) - (i - 1) * TROW, cells)
    end

    -- Squeezed to the pane's width when it is narrower than the columns.
    local lastK
    local function layout()
        local k = squeezeFor(holder:GetWidth())
        if k == lastK then return end
        lastK = k
        placeCells(cells, k)
    end
    holder:SetScript("OnSizeChanged", layout)
    layout()
    return holder
end

-------------------------------------------------------- Sniper skip list

-- Items the sniper never buys (A.Skip): type part of a name and pick the
-- item from what your scans have seen, or skip every name with those
-- words; drag an item in from your bags; right-click one to take it out.
local SKIP_SEARCH_H = 30

local function skipHeight()
    local L = listMetrics()
    local n = A.Skip and A.Skip:Count() or 0
    local rows = math.max(1, math.ceil(n / PER_ROW))
    return L.topH + SKIP_SEARCH_H + 8 + rows * (L.iconSize + L.iconGap) - L.iconGap + L.pad * 2 + 8
end

local function takeCursorSkip()
    local kind, itemID = GetCursorInfo()
    if kind ~= "item" or not itemID then return false end
    ClearCursor()
    A.Skip:AddID(itemID)
    redrawPane()
    return true
end

local function buildSkipList(parent)
    local Skip = A.Skip
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(skipHeight() - 8)
    local L = listMetrics()
    local ICON, ICON_GAP = L.iconSize, L.iconGap
    local ids, words = Skip:IDs(), Skip:Words()
    local total = #ids + #words

    local clear = W:Button(holder, "CLEAR ALL", "danger", 100, L.buttonH)
    clear:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -2)
    clear:SetScript("OnClick", function()
        if total == 0 then return end
        confirm(string.format("Take all %d entr%s off the sniper's skip list?", total, total == 1 and "y" or "ies"),
            function()
                Skip:Clear()
                redrawPane()
            end)
    end)
    local intro = M:Label(holder,
        total == 0 and "The sniper buys anything that fits a target. Add items it should never buy."
            or string.format("%d entr%s the sniper never buys, on any target.", total, total == 1 and "y" or "ies"),
        "body", L.font, M.color.textDim)
    intro:SetPoint("LEFT", holder, "TOPLEFT", 0, -2 - L.buttonH / 2)

    -- Type part of a name: the items it matches drop down, click one.
    local search
    local function query() return search and search:GetText() or "" end
    local function items()
        local text = query()
        local found, n = Skip:Preview(text, 12)
        local out = {}
        if #found == 0 then
            out[1] = { header = true, text = #text < 3 and "TYPE AT LEAST 3 LETTERS"
                or "NO SCANNED ITEM HAS THAT IN ITS NAME" }
        else
            out[1] = { header = true, text = n > #found
                and string.format("%d OF %d ITEMS - TYPE MORE TO NARROW IT", #found, n)
                or "CLICK AN ITEM TO SKIP IT" }
            for _, e in ipairs(found) do
                out[#out + 1] = { text = e.name, icon = e.icon, fn = function()
                    Skip:AddID(e.id)
                    redrawPane()
                end }
            end
        end
        if #text >= 3 then
            out[#out + 1] = { divider = true }
            out[#out + 1] = { text = string.format("Skip every item with \"%s\" in its name", text), fn = function()
                Skip:AddWords(text)
                redrawPane()
            end }
        end
        return out
    end
    search = W:SearchBox(holder, {
        placeholder = "Type part of an item name...",
        onChange = function(t)
            if #(t or "") < 3 then
                if W:MenuOpen(search) then W.ClosePopup() end
                return
            end
            if W:MenuOpen(search) then
                W:MenuRefresh()
            else
                W:Menu(search, items, { width = 300, maxRows = 14, autoHide = false })
            end
        end,
    })
    search:SetSize(300, SKIP_SEARCH_H - 4)
    search:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -L.topH)
    local how = M:Label(holder, "Picks from every item your scans have seen. Or drag an item from your bags below.",
        "body", L.font, M.color.textFaint)
    how:SetPoint("LEFT", search, "RIGHT", 10, 0)
    how:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
    how:SetJustifyH("LEFT")

    local zone = F.NewFrame("Button", nil, holder)
    zone:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -L.topH - SKIP_SEARCH_H - 8)
    zone:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 0, 0)
    M:CreatePanel(zone, "inset")
    zone:RegisterForClicks("LeftButtonUp")
    zone:SetScript("OnClick", takeCursorSkip)
    zone:SetScript("OnReceiveDrag", takeCursorSkip)
    zone:SetScript("OnEnter", function(self)
        if GetCursorInfo() == "item" then M:SetPanelBorderColor(self, M.color.accent) end
    end)
    zone:SetScript("OnLeave", function(self) M:SetPanelBorderColor(self, M.color.border) end)
    if total == 0 then
        local hint = M:Label(zone, "Nothing skipped yet", "body", L.font, M.color.textFaint)
        hint:SetPoint("CENTER")
    end

    -- Exact items as icons, then the typed words as chips, in one flow.
    local x, y = L.pad, -L.pad
    local maxX
    local function place(w)
        maxX = maxX or ((zone:GetWidth() or 0) > 0 and zone:GetWidth() or 600) - L.pad
        if x + w > maxX and x > L.pad then
            x = L.pad
            y = y - (ICON + ICON_GAP)
        end
        local px, py = x, y
        x = x + w + ICON_GAP
        return px, py
    end
    for _, itemID in ipairs(ids) do
        local b = Kit.Icon(zone, ICON)
        b:SetPoint("TOPLEFT", zone, "TOPLEFT", place(ICON))
        local _, _, quality, _, _, _, _, _, _, icon = F.API.GetItemInfo(itemID)
        b:SetItem(icon or (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)), quality)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetItemByID, GameTooltip, itemID)
            Kit.TipLine("The sniper never buys this. Right-click to take it off the skip list.", "tipHint", true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b:SetScript("OnClick", function(_, button)
            if takeCursorSkip() then return end
            if button == "RightButton" then
                Skip:RemoveID(itemID)
                redrawPane()
            end
        end)
        b:SetScript("OnReceiveDrag", takeCursorSkip)
    end
    for _, w in ipairs(words) do
        local label = "\"" .. w .. "\""
        local chip = W:Button(zone, label, "ghost", 0, ICON)
        local width = math.max(60, math.floor((chip.label and chip.label:GetStringWidth() or (#label * 7)) + 24))
        chip:SetWidth(width)
        chip:SetPoint("TOPLEFT", zone, "TOPLEFT", place(width))
        chip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        W.AttachTooltip(chip, "Skips every name with " .. label,
            "Any item whose name holds all these words, in any order. Right-click to take it off the skip list.")
        chip:SetScript("OnClick", function(_, button)
            if button == "RightButton" then
                Skip:RemoveWords(w)
                redrawPane()
            end
        end)
    end
    return holder
end

--- The sniper's sounds (Sniper.lua), each one picked from the suite's
--- sound list with a play button (F.Options.Sound). An older core without
--- the sound list has no pickers: the sniper plays its game sounds.
local function sniperSection()
    local O = F.Options
    if not (O and O.Sound) then return nil end
    local S = A.Sniper.SOUNDS
    local function sound(which, name, desc, words)
        return O.Sound(S[which].key, {
            default = S[which].default, none = true, channel = "Master",
            name = name, desc = desc,
            keywords = "sniper sound alert ping " .. words,
        })
    end
    return {
        key = "sniper",
        name = "Sniper",
        desc = "Items the sniper never buys, the sounds it plays (also picked on the Sniper tab, under GO - behind MORE in the compact panel), and how the Sniper tab's GO panel looks.",
        options = {
            {
                key = "sniper.speed", type = "slider", default = 100, min = 25, max = 100, step = 5, unit = "%",
                name = "Sniper speed",
                desc = "How hard the sniper works the auction house. The server answers one message at a time for your whole account, so every look the sniper sends is one another window waits behind. At 100% it looks as fast as the server allows; lower, it rests between looks (at 50%, as long as a look takes) - it finds a little later, and Auctionator, Blizzard's window and posting get more room. Buying is never slowed.",
                keywords = "sniper speed refresh rate slow fast throttle too fast lag auctionator interval",
            },
            {
                -- Typed, not picked from a list (Parzival 11-23). Saved in
                -- copper as before, so every old choice reads the same.
                key = "sniper.keepGold", type = "custom", default = 0,
                name = "Keep this much gold",
                desc = "The sniper never spends below this, so you always have gold left for posting deposits and repairs. It stops buying when the next purchase would take you under it, and says so once. Type any amount (gold, silver, copper); empty is none. Also on the Sniper tab (KEEP GOLD).",
                build = function(row)
                    local box
                    box = Kit.Money(row, { compact = true, onChange = function()
                        if box.fgFilling then return end
                        A.Set("sniper.keepGold", math.max(0, math.floor(box:GetValue() or 0)))
                    end })
                    local function fill()
                        local c = math.max(0, math.floor(tonumber(A.Get("sniper.keepGold", 0)) or 0))
                        box.fgFilling = true
                        box:SetValue(c > 0 and c or nil)
                        box.fgFilling = nil
                    end
                    fill()
                    box.fgUpdate = function() if not box:HasFocus() then fill() end end
                    return box
                end,
                keywords = "keep reserve gold minimum floor leave money deposit sniper spend limit",
            },
            -- Parzival 11-19: which find the wheel offers first.
            {
                key = "sniper.findOrder", type = "select", default = "target",
                values = { { "target", "Target order" }, { "deal", "Best deal" }, { "cheap", "Cheapest" } },
                name = "Which find comes first",
                desc = "When several finds wait for the wheel, which one it buys first. Target order: the order of your target list (the arrows on the Sniper tab set each target's priority); finds of one target go best deal first. Best deal: the furthest under its target's limit first, then the bigger saving. Cheapest: the lowest price each first. One item's listings always go cheapest first, and every buying check still runs on each find - only the order changes. PASS skips the one offered now.",
                keywords = "sniper order priority first tiebreak tie target order best deal cheapest queue wheel next find pass",
            },
            -- Lazerdiller 11-20: the GO panel as one slim row, so the
            -- target list gets the room (6-7 targets, not 3).
            {
                key = "sniper.compactGo", type = "toggle", default = true,
                name = "Compact GO panel",
                desc = "On the Sniper tab, GO and its status sit in one slim row at the bottom - GO, Watch only, what it's doing and the next find, PASS and the live board - so the target list shows twice as many targets. MORE beside them opens the rest: the sounds and the BOUGHT list. Off: the big GO panel as before, with the sounds and BOUGHT always showing.",
                keywords = "sniper compact go panel small slim targets room more space bought sounds layout bigger list",
            },
            -- sageris 11-21: a dust that spiked today shouldn't make gear
            -- look worth disenchanting.
            {
                key = "sniper.dePrice", type = "select", default = "now",
                values = { { "now", "Cheapest now" }, { "typical", "Recent typical" } },
                name = "Price disenchants by material price",
                desc = "What an Under disenchant value target counts each dust, essence and shard as. Cheapest now: its lowest price on the auction house now (from your recent scans). Recent typical: the lower of that and its middle price over the last 3 days - a material whose price jumped today isn't counted at the jump, so the sniper pays less for gear. Either way a material needs a recent price of yours, or nothing is bought.",
                keywords = "sniper disenchant de value material dust essence shard price cheapest now recent typical median middle average 3 days spike",
            },
            -- Equinox 11-18: salt at 25c is no bargain when a vendor sells it for 20c.
            {
                key = "sniper.underShopPrice", type = "toggle", default = true,
                name = "Never pay more than a vendor sells it for",
                desc = "Buy: Usual and Buy: Next targets only buy an item for less than a shop sells it for - from Where to buy (shops you and other ForeverForge players have opened). Items no shop is known to sell aren't limited. Fixed prices are yours to choose and stay as you set them.",
                keywords = "sniper vendor shop price trade supplies salt thread flux buy cheaper npc merchant usual next limit",
            },
            {
                key = "sniper.giveWay", type = "toggle", default = true,
                name = "Sniper gives way to other windows",
                desc = "While another addon searches (Auctionator's shopping lists...) or anything is being posted, the sniper stops looking for a few seconds, so those don't lag or get \"you're going too fast\". Buying carries on.",
                keywords = "sniper pause yield give way auctionator shopping list post posting too fast throttle",
            },
            -- Parzival 11-14 / Walord: exact targets looked at together,
            -- and the LIVE BOARD under the auction window.
            {
                key = "sniper.batch", type = "toggle", default = true,
                name = "Look at all exact targets at once",
                desc = "Targets with Exact that name one item (cloth, ore, herbs, potions...) are looked at all together, in one look, then each of your other targets on its own - so every target is seen more often. If the game won't do it, the sniper goes back to one target at a time by itself and says so in chat. Turn this off to always look at one target at a time.",
                keywords = "sniper exact targets together at once batch faster look all items one look speed",
            },
            {
                key = "sniper.board.tiles", type = "slider", default = 4, min = 1, max = 8, step = 1,
                name = "Live board: items per word search",
                desc = "How many items a target with search words (not Exact) shows on the LIVE BOARD, cheapest first. An Exact target or a SELL target always shows its one item.",
                keywords = "sniper live board tiles items per target word search grid show",
            },
            {
                key = "sniper.board.rows", type = "slider", default = 3, min = 1, max = 3, step = 1,
                name = "Live board: rows",
                desc = "How many rows of tiles the LIVE BOARD under the auction window shows (as many across as fit). More tiles than fit: the last one says how many more, and clicking it shows them.",
                keywords = "sniper live board rows height grid tall size",
            },
            {
                -- Parzival 11-14: the flash is optional.
                key = "sniper.board.pulse", type = "toggle", default = true,
                name = "Live board: tiles light up when they change",
                desc = "A tile lights up for a moment whenever its price or how many are listed moves, so busy items stand out. Turn it off for a calmer board.",
                keywords = "sniper live board pulse flash highlight blink light up change animation",
            },
            {
                -- Parzival round 8: an open price list shows 8 prices; more on hover.
                key = "sniper.board.expand", type = "toggle", default = true,
                name = "Live board: open price lists grow on hover",
                desc = "An open price list shows the 8 cheapest prices. Point at it and it grows down toward the bottom of the screen with as many more as fit (the sniper keeps up to 40). Off: always 8.",
                keywords = "sniper live board price list ladder pinned open expand grow hover more listings prices",
            },
            {
                -- Parzival 11-14: no lines the tile already shows.
                key = "sniper.board.concise", type = "toggle", default = true,
                name = "Live board: short tooltips",
                desc = "A tile's tooltip and open price list leave out what the tile already shows - the price, how many are listed and how they moved, how old the reading is, how many are under your price. Turn it off for everything in the tooltip too.",
                keywords = "sniper live board tooltip short concise compact brief detail full lines",
            },
            {
                -- A CurseForge comment 11-21: skipped items' tiles had to be
                -- closed again every GO / STOP.
                key = "sniper.board.hideSkipped", type = "toggle", default = true,
                name = "Live board: hide skipped items",
                desc = "Items on the skip list (below) get no tile on the LIVE BOARD - skipping one while the board is open takes its tile away at once, and an Exact target for a skipped item isn't looked at at all (it could never buy). Your watched items (the eye) and SELL targets always show. Off: skipped items keep their tiles, never bought.",
                keywords = "sniper live board skip skipped hide tile close never buy exclude blacklist",
            },
            {
                key = "sniper.skipEditor", type = "custom", bare = true, fullWidth = true,
                name = "Skip list",
                keywords = "sniper skip never buy exclude blacklist ignore wand item filter",
                height = function() return skipHeight() end,
                build = buildSkipList,
            },
            sound("found", "Something found",
                "Plays when the sniper finds something to buy (at most every 1.5 seconds): spin the mouse wheel.",
                "found find ready whisper"),
            sound("bought", "Bought",
                "Plays for every purchase.", "bought buy purchase coins"),
            sound("done", "Finished",
                "Plays when the sniper stops by itself: every target has reached its item or money limit.", "finished done stop ready check"),
        },
    }
end

--- The Market tab (Parzival 11-13 / Walord; Market/MarketTab.lua): how
--- many prices each item shows, how often they're checked, and the checks
--- its one-click Buy makes when the server quotes the price.
local function marketSection()
    return {
        key = "markettab",
        name = "Market",
        desc = "The Market tab: live prices for the cloth, ore, herbs and other stackables you trade, with one-click buying under a price and one-click posting.",
        options = {
            {
                key = "market.tiers", type = "slider", default = 6, min = 3, max = 10, step = 1,
                name = "Prices shown per item",
                desc = "How many of the cheapest prices each item's card shows, each with how many are listed at it.",
                keywords = "market tab watch watchlist prices tiers ladder how many shown cards stackables",
            },
            {
                key = "market.refresh", type = "slider", default = 3, min = 2, max = 15, step = 1, unit = "s",
                name = "Check each item every",
                desc = "How often each card's prices are looked at again while the Market tab is open. The server takes one message at a time for your whole account and paces them itself; if it drops one or slows down, the tab rests a moment.",
                keywords = "market tab refresh update live speed seconds how often watch",
            },
            {
                key = "market.payAtMost", type = "segmented", default = 0,
                values = { { 0, "Exact" }, { 1, "+1%" }, { 2, "+2%" }, { 5, "+5%" } },
                name = "Buy pays at most",
                desc = "The Buy button shows a total. If someone buys part of it first, the server's price goes up: Exact cancels unless it is exactly what the button showed; the others allow that much more. It never pays the price you clicked or more for any of them.",
                keywords = "market tab buy price went up higher tolerance percent pay at most cancel protect",
            },
            {
                key = "market.cheaperAppeared", type = "select", default = "cancel",
                values = { { "cancel", "Cancel and look again" }, { "buy", "Buy it anyway" } },
                name = "If more appears under the price",
                desc = "Cheaper listings went up after the Buy button was drawn, so the same number would buy those instead of everything under your price. Cancel looks again and the button shows the new amount - click it again.",
                keywords = "market tab buy cheaper lower new listings appeared under price cancel",
            },
            {
                key = "market.maxSpend", type = "select", default = 0,
                values = { { 0, "No limit" }, { 10000, "1g" }, { 50000, "5g" }, { 100000, "10g" }, { 250000, "25g" },
                    { 500000, "50g" }, { 1000000, "100g" }, { 2500000, "250g" }, { 5000000, "500g" } },
                name = "Most per purchase",
                desc = "A Market tab Buy that would cost more than this isn't started.",
                keywords = "market tab buy limit max spend most gold per purchase cap safety",
            },
            {
                key = "market.postAt", type = "select", default = "wall",
                values = { { "wall", "1c under the price I clicked" }, { "undercut", "Under the cheapest other seller" } },
                name = "Post button price",
                desc = "With a price clicked on a card, Post can list everything in your bags 1c under it. Without one (or set to the other choice) it goes under the cheapest other seller by what UNDERCUT takes off (Posting settings; an amount of 0 matches them) - and when the cheapest is already yours, at your price.",
                keywords = "market tab post price undercut wall clicked sell bags",
            },
        },
    }
end

A.SCHEMA = {
    {
        key = "window",
        name = "Window",
        desc = "Which auction window opens, and its size and place.",
        options = {
            {
                key = "window.open", type = "select", default = "last",
                values = { { "last", "The one I used last" }, { "ours", "ForeverForge" }, { "blizzard", "Blizzard's" } },
                name = "Open with",
                desc = "Either window has a button to switch to the other.",
                keywords = "auction default window blizzard switch open",
            },
            scaleOption("window.scale", {
                name = "Window scale",
                desc = "Grows or shrinks the auction window in place.",
                keywords = "auction scale size zoom window",
            }),
            {
                key = "window.listText", type = "select", default = "normal",
                values = (function()
                    local out = {}
                    for i, t in ipairs(A.Kit.TEXT_SIZES) do out[i] = { t[1], t[2] } end
                    return out
                end)(),
                name = "List text size (Sniper, Posting, My auctions)",
                desc = "The text in the Sniper, Posting and My auctions lists, with taller or shorter rows to match. Large and Larger also widen the window so every column fits. Once the window has been opened, a new size shows after a reload. Browse has its own: right-click its column headings for the font, the font size and which columns show.",
                keywords = "auction text font size list rows bigger smaller larger read names prices",
            },
            {
                key = "window.reset", type = "action", text = "RESET", variant = "ghost", width = 120,
                name = "Reset position",
                desc = "Put the auction window back in the middle of the screen.",
                keywords = "auction reset position move lost",
                onClick = function() A.Window:ResetPosition() end,
            },
        },
    },
    {
        key = "buying",
        name = "Buying",
        desc = "How buying works in the browse tab.",
        options = {
            {
                key = "buy.noConfirm", type = "toggle", default = true,
                name = "Buy button skips the confirm popup",
                desc = "BUY buys straight away. Off asks \"Buy this for ...?\" first, like Blizzard's window.",
                keywords = "auction buy confirm popup verify are you sure skip",
            },
            {
                key = "buy.doubleClick", type = "toggle", default = true,
                name = "Double-click a listing to buy it",
                desc = "Double-click a listing on the right to buy it. For cloth, ore and other stackables it buys every price tier up to the one you double-click.",
                keywords = "auction double click buy fast",
            },
            {
                key = "buy.doubleClickNoConfirm", type = "toggle", default = false,
                requires = "buy.doubleClick",
                name = "Double-click skips the confirm popup",
                desc = "Off (the default) still asks before a double-click buys.",
                keywords = "auction double click confirm popup skip",
            },
            {
                key = "buy.askIfHigher", type = "toggle", default = true,
                name = "Ask if the price went up",
                desc = "When buying cloth, ore and other stackables, ask first if someone bought the cheap ones and the total went up. On or off, a total more than 10% (and at least 1g) over the one shown is never bought - it stops and says why, and BUY shows the new total.",
                keywords = "auction price rise increase commodity confirm",
            },
            {
                key = "browse.shiftSearch", type = "toggle", default = true,
                name = "Shift+click an item to search for it",
                desc = "While the auction window is open, Shift+click an item anywhere - your bags, a link in chat, a loot or profession window - and Browse searches for it. Typing in chat, Shift+click still puts the link in chat.",
                keywords = "auction shift click search link chat bag find item",
            },
            {
                key = "browse.lookUpRanges", type = "toggle", default = false,
                name = "Look up stat ranges for every gear line",
                desc = "Random-suffix gear (\"of the Bear\") says \"varies - open\" until you open or point at a line. On, Browse quietly looks up each such line after a search (up to 40 a search) and shows its real stats as a range right away. It uses the server's item searches (100 a minute), so it waits while the sniper runs.",
                keywords = "stat range varies random suffix gear browse look up auto all lines open compare",
            },
        },
    },
    {
        key = "upgrades",
        name = "Upgrades",
        desc = "The +x | +x | -x columns: how an item compares with what you wear in that slot.",
        options = {
            {
                key = "upgrade.enabled", type = "toggle", default = true,
                name = "Show upgrade comparison",
                keywords = "auction upgrade compare stats better gear",
            },
            {
                -- SkullCandyEdit 11-24.
                key = "upgrade.countEnchants", type = "toggle", default = true,
                name = "Count enchants in UPGRADE",
                desc = "On, an enchanted listing (an armor kit, \"+3 Strength\" and the like) is compared with its enchant's stats added, and the enchant on what you wear is counted too; a Browse line with enchanted listings shows the range from plain to enchanted (\"0~+3\"). Off, every item is compared as it comes, without enchants.",
                keywords = "auction upgrade compare enchant enchanted kit stats count include",
            },
            -- The three ranked stats moved to Core » Upgrades (core 1.28),
            -- shared with the bag and quest reward arrows. Core copied the
            -- old upgrade.stat1-3 picks over once.
            {
                key = "upgrade.statsLink", type = "action", text = "OPEN", variant = "ghost", width = 120,
                name = "Stats to compare",
                desc = "The three stats the columns show are picked in Core \194\187 Upgrades, shared with the green arrows in your bags and on quest rewards.",
                keywords = "auction upgrade stat priority rank dps armor stamina strength agility intellect",
                onClick = function() F.Settings:Show("core", "upgrades") end,
            },
        },
    },
    {
        key = "tooltip",
        name = "Tooltip & prices",
        desc = "Auction house values on every item tooltip, from your own auction house.",
        options = {
            {
                key = "tooltip.enabled", type = "toggle", default = true,
                name = "Show AH values on item tooltips",
                desc = "Lowest price now and how old it is, Post all, Vendor, what it disenchants into, and a recommendation.",
                keywords = "tooltip price value auction vendor disenchant recommendation",
            },
            {
                key = "tooltip.customize", type = "toggle", default = false,
                name = "Customize the tooltip",
                desc = "Pick each line's order, when it shows (always, with the detail key, or never), its font, size, colors and dividers. Off, the tooltip is the standard one. You can also move or hide parts of a line. Soulbound items get a crimson heading (and their prices while the key is held). A few extra lines are there to switch on: After fees, Deposit, Trend, You have and Item ID (these two replace the UI tooltip's own while this is on).",
                keywords = "tooltip customize custom lines order font colour color divider hide show ctrl disenchant chance value after fees deposit trend",
                requires = "tooltip.enabled",
            },
            {
                key = "tooltip.topDivider", type = "toggle", default = true,
                name = "Divider above the block",
                desc = (A.BLIZZ and "A divider line" or "The fancy divider")
                    .. " between the item's own tooltip and the auction lines.",
                keywords = "tooltip divider line top",
                requires = "tooltip.customize",
            },
            {
                key = "tooltip.lines", type = "custom", bare = true, fullWidth = true,
                name = "Tooltip lines",
                keywords = "tooltip lines order font colour color divider hide show ctrl disenchant chance value after fees deposit trend you have item id",
                height = function() return linesHeight() end,
                build = buildTooltipLines,
            },
            {
                key = "tooltip.expandKey", type = "segmented", default = "CTRL",
                values = { { "CTRL", "Ctrl" }, { "ALT", "Alt" }, { "SHIFT", "Shift" } },
                name = "Hold for details",
                desc = "Adds the going rate, how many are listed, the 14-day range, the AH value after the cut and the deposits your Advice style counts, and each disenchant result's value.",
                keywords = "tooltip expand details key hold modifier",
                requires = "tooltip.enabled",
            },
            {
                -- "You paid" is a reminder only (2.8.11, Wohee 11-20).
                key = "paid.forget", type = "action", text = "FORGET", variant = "danger", width = 120,
                name = "Forget what I paid",
                desc = "Clears every \"You paid\" price this account remembers (gear and stack averages). It's only a reminder on tooltips and Posting lines - no price, buy or post uses it - and stack averages already forget purchases over 30 days old. One item: /ffah paid clear <item>.",
                keywords = "you paid forget clear reset purchase price average bought cost",
                onClick = function()
                    local items, stackN = A.Paid.Count()
                    local n = items + stackN
                    if n == 0 then
                        A.Say("no \"You paid\" prices to forget.")
                        return
                    end
                    confirm(string.format("Forget what you paid for %d item%s?\n\nTooltips stop showing \"You paid\" until you buy again. Nothing else uses it.",
                        n, n == 1 and "" or "s"), function()
                        local gone = A.Paid.Clear()
                        A.Say(string.format("forgot what you paid for %d item%s.", gone, gone == 1 and "" or "s"))
                    end)
                end,
            },
            {
                key = "market.autoScan", type = "toggle", default = true,
                name = "Scan the auction house when you open it",
                desc = "Reads every auction (under a minute) whenever the server allows - at most once every 15 minutes per account. This refreshes your price book: the going rates and price history in tooltips, the Vendor / Disenchant / Post advice and the sniper's usual-price targets. The Sniper, SCAN BAGS, Browse and the Market tab search the auction house live by themselves and don't need it - once or twice a day (or when prices feel stale) is plenty. Off, scan by hand with SCAN AH at the bottom of the window (or /ffah scan).",
                keywords = "scan full auction prices data replicate manual button",
            },
            {
                key = "market.auctionator", type = "toggle", default = true,
                name = "Use Auctionator's prices",
                desc = "When you also run Auctionator, the prices from its scans are used wherever they are newer than ours - scan with either addon, not both. Auctionator keeps only the lowest price and the day it was seen, so the going rate, count listed and 14-day range still come from ForeverForge's own scans and sharing, and items with random suffixes (\"of the Bear\") stay with ours. Tooltips say \"Auctionator\" on its prices. Does nothing without Auctionator.",
                keywords = "auctionator scan prices import other addon tsm data source once",
            },
            -- Advice style (Parzival 11-17): how hopeful the Vendor / Post /
            -- Hold advice is (Market.ADVICE_STYLES). It replaced the "Advise
            -- HOLD" toggle: Raw numbers never says Hold, the others do - and
            -- if you had switched Hold off, it stays off until you pick a
            -- style here (Market.HoldOn).
            {
                key = "market.adviceStyle", type = "select", default = "balanced",
                values = { { "cautious", "Cautious" }, { "balanced", "Balanced" },
                    { "optimistic", "Optimistic" }, { "raw", "Raw numbers" } },
                name = "Advice style",
                desc = "How hopeful the Vendor / Post on AH / Hold advice is. The 5% auction house cut always comes off, and a posting that sells gets its deposit back - what changes is how many postings are expected to expire first (their deposits are lost). Cautious: two (it sells on the third try). Balanced: from how well it sells in your scans (one when that isn't known yet). Optimistic: none, and Hold is advised sooner (a fifth more and 50c more than today). Raw numbers: the lowest listing less the 5% cut, nothing else - no Hold, a tie goes to the auction house, and Least worth posting and postage don't count. Hold (\"it usually sells higher\", from 3+ days of your scans) is part of every style but Raw numbers. Applies to tooltips, Sell or hold, Bags, your alts and crafting profit.",
                keywords = "advice style recommendation cautious balanced optimistic raw numbers deposit deposits lost refund hold keep later vendor post sell rate postings expire",
            },
            {
                key = "market.minAhValue", type = "slider", default = 0, min = 0, max = 50, step = 1, unit = "s",
                name = "Least worth posting (per item)",
                desc = "Items a vendor buys are only advised \"Post on AH\" (or \"Hold\") when posting would bring at least this much MORE than the vendor pays, each - after the auction house's 5% cut and the deposits your Advice style counts. Below it the advice says Vendor - a few copper more isn't worth the time. 0: off (any gain over the vendor counts). Items no vendor buys are never affected, and Raw numbers ignores it.",
                keywords = "minimum least worth post auction vendor recommendation advice cheap copper silver hold threshold value gain over more than vendor",
            },
            {
                key = "market.postFromBankAlt", type = "toggle", default = false,
                name = "I post from my bank alt (count postage)",
                desc = "On characters that aren't your bank alt (Core \194\187 Your characters), the cost of mailing an item to it comes off what posting it would bring - so when the postage is the whole profit, the advice says vendor it instead.",
                keywords = "bank alt mail postage post auction profit vendor hold",
            },
            {
                key = "market.postage", type = "slider", default = 30, min = 0, max = 100, step = 5, unit = "c",
                requires = "market.postFromBankAlt",
                name = "Postage per item",
                desc = "What mailing one item to your bank alt costs you, in copper (30c a letter).",
                keywords = "postage mail cost copper bank alt",
            },
            {
                key = "market.neutralBook", type = "toggle", default = true,
                name = "Neutral auction houses keep their own prices",
                desc = "Booty Bay, Gadgetzan and Everlook share one auction house between both factions, apart from yours - so its prices are kept apart too. At one of them, scans, sharing and every price you see are the neutral auction house's; back at your own, yours. Hold the tooltip detail key to see the other one's price. Off: everything goes in your faction's prices, as before.",
                keywords = "neutral auction house booty bay gadgetzan everlook goblin steamwheedle separate prices",
            },
            {
                key = "market.share", type = "toggle", default = true,
                name = "Share prices with other ForeverForge users",
                desc = "Your scans keep other users' prices fresh, and theirs keep yours fresh between your own scans. Only item prices and scan times are sent, as hidden addon messages - nothing shows in chat. Everyone on your ruleset and faction shares one auction house. Newer prices replace older ones (your own newer scans always win), and a price far off from the item's history is refused. Tooltips say \"shared\" on prices from someone else. /ffah share shows what it's doing.",
                keywords = "share sharing prices community network other players users scan",
            },
            {
                key = "market.sharedBands", type = "toggle", default = true,
                name = "Use other users' disenchant corrections",
                desc = "Some items don't disenchant by their item level. When another ForeverForge user's disenchants found one, tooltips can price it by what they found. The sniper only lets such a correction make an item worth LESS - or more only once several users agree. Off: only your own disenchants and the built-in tables count. /ffah bands lists what other users sent.",
                keywords = "disenchant band correction shared other users sniper de value",
                requires = "market.share",
            },
            {
                key = "share.survey", type = "toggle", default = true,
                name = "Answer the author's usage survey",
                desc = "Now and then the author asks how price sharing and the sniper perform: counts and timings only - nothing about you. /ffah stats shows exactly what it would send. The answer has transfers, purchases answered and searches, the addon version and how many days you've used it; no gold, items, bags or other characters. It goes over the price-sharing channel, at most once every 10 minutes, and only a sample of users answers.",
                keywords = "survey usage statistics stats telemetry author numbers",
                requires = "market.share",
            },
            {
                key = "tooltip.hideBeta", type = "toggle", default = true,
                name = "Hide the beta's issue-report line",
                desc = "Removes \"The 'Open Issue Report' keybind is not bound...\" from item tooltips.",
                keywords = "tooltip beta issue report ptr keybind line hide",
            },
        },
    },
    {
        key = "posting",
        name = "Posting",
        desc = "How the post tab lists your items.",
        options = {
            {
                key = "post.duration", type = "segmented", default = 2,
                values = A.DURATIONS,
                name = "Duration",
                keywords = "auction duration hours length post",
            },
            {
                key = "post.allByDefault", type = "toggle", default = true,
                name = "Post everything you have",
                desc = "Each line starts at the full amount in your bags. Off: it starts at the amount below. You can change it on any line.",
                keywords = "auction post quantity stack size amount all",
            },
            {
                key = "post.defaultQty", type = "slider", default = 20,
                min = 1, max = 20, step = 1,
                enabledIf = function(st) return not st:Get("post.allByDefault", true) end,
                name = "Otherwise post",
                desc = "How many each line starts at when the setting above is off (never more than you have).",
                keywords = "auction post quantity stack size default amount",
            },
            {
                key = "post.cutBy", type = "select", default = "amount",
                values = { { "amount", "An amount" }, { "percent", "A percent" } },
                name = "UNDERCUT takes off",
                desc = "Every Posting line starts on MATCH: the same price as the cheapest other seller (this auction house doesn't sell the cheapest first). The UNDERCUT button on a line undercuts instead, taking this off: a fixed amount, or a percent of their price for a real price drop (the button then reads MATCH, to go back). Your minimum still applies.",
                keywords = "auction undercut match percent amount copper lowest button equinox",
            },
            {
                key = "post.undercut", type = "slider", default = 1,
                min = 0, max = 100, step = 1, unit = "c",
                enabledIf = function(st) return st:Get("post.cutBy", "amount") ~= "percent" end,
                name = "UNDERCUT amount",
                desc = "How much UNDERCUT takes off the cheapest price. 0: the smallest step (1c, or 1s where the auction house only takes whole silver).",
                keywords = "auction undercut copper lowest amount by",
            },
            {
                key = "post.undercutPct", type = "slider", default = 10,
                min = 1, max = 50, step = 1, unit = "%",
                enabledIf = function(st) return st:Get("post.cutBy", "amount") == "percent" end,
                name = "UNDERCUT percent",
                desc = "How much UNDERCUT takes off the cheapest price, as a percent of it (rounded to what the auction house takes, at least 1c).",
                keywords = "auction undercut percent lowest drop",
            },
            {
                key = "post.protectTools", type = "toggle", default = true,
                name = "Never post profession tools",
                desc = "Skinning knife, mining pick, enchanting rods, fishing poles and the rest your professions need. With ForeverForge Bags installed this follows its Professions section and \"Protect profession tools\" instead.",
                enabledIf = function() return not (F.Registry and F.Registry:Get("bags")) end,
                keywords = "auction protect profession tools knife pick rod never post exempt",
            },
            {
                key = "post.matchOwn", type = "toggle", default = true,
                name = "Don't undercut yourself",
                desc = "If the cheapest listing is already yours, match it instead.",
                keywords = "auction undercut own yourself match",
            },
            {
                key = "post.treatAltsAsMine", type = "toggle", default = true,
                name = "Don't undercut your own alts",
                desc = "When your cheapest competitor is one of your other characters, match its price instead of going under it.",
                keywords = "auction undercut alt alts other character match own",
                enabledIf = function() return F.Alts ~= nil and A.AltAH ~= nil and A.AltAH.On ~= nil and A.AltAH.On() end,
            },
            {
                key = "post.baitFlag", type = "toggle", default = true,
                name = "Flag bait listings",
                desc = "Bait: a few items posted far under everyone else, so the rest of us undercut down to them. A line priced from bait turns amber with two buttons: BUY buys the bait (then the price is checked again), BAIT? prices past it instead. Hover any line for the five cheapest prices (how many at each).",
                keywords = "auction bait lowball cheap undercut trap flag buy",
            },
            {
                key = "post.baitQty", type = "slider", default = 10, requires = "post.baitFlag",
                min = 1, max = 50, step = 1,
                name = "Bait: fewer than this many",
                desc = "The cheapest price only counts as bait when fewer than this many are listed at it.",
                keywords = "auction bait quantity count few",
            },
            {
                key = "post.baitPct", type = "slider", default = 15, requires = "post.baitFlag",
                min = 5, max = 75, step = 5, unit = "%",
                name = "Bait: at least this far under",
                desc = "...and only when it is at least this much cheaper than the next price.",
                keywords = "auction bait percent cheaper under gap",
            },
            {
                key = "post.baitOver", type = "slider", default = 0, requires = "post.baitFlag",
                min = 0, max = 100, step = 5, unit = "%",
                name = "Past bait: price this far over the bait",
                desc = "What BAIT? prices a line at. 0%: the next real price, with MATCH / UNDERCUT as usual. Above 0: this much over the bait's price instead - never more than the next real price (less UNDERCUT when the line is on it), so you're still the cheapest real listing.",
                keywords = "auction bait percent over above past price krowe",
            },

            -- HOLD (Equinox 11-24): how long, and WON'T POST grouped by kind.
            {
                key = "post.holdHours", type = "segmented", default = 24,
                values = { { 2, "2 hours" }, { 8, "8 hours" }, { 24, "24 hours" } },
                name = "HOLD for",
                desc = "How long HOLD keeps an item out of Posting and away from the sniper. Change one item's hold by clicking it in WON'T POST.",
                keywords = "auction posting hold timer hours wont post equinox not now",
            },
            {
                key = "post.ruleUnderName", type = "toggle", default = false,
                name = "PRICE SET BY under the item's name",
                desc = "Each Posting line says how its price was set (\"Lowest on the AH\", \"1c under\", \"Your price\") under the item's name, on every line, instead of beside the buttons. Off: beside them, and under the name only when there's no room.",
                keywords = "auction posting price set by rule text under name tidy layout equinox",
            },
            {
                key = "post.questKeep", type = "toggle", default = true,
                name = "Keep what your quests need",
                desc = "Posting never offers the copies your open quests still need - five Hops for a quest that asks for five stay in your bags, a sixth can be posted. All of them needed: the line waits in WON'T POST saying which quest. Read from the game's quest log, finished objectives too, until you hand the quest in. The Market tab, POST AGAIN and the sniper's SELL keep them too. Click the line in WON'T POST to post it anyway.",
                keywords = "auction posting quest items keep needed active quest objective hold back westor3",
            },
            {
                key = "post.wontByKind", type = "toggle", default = false,
                name = "Group WON'T POST by kind",
                desc = "WON'T POST lists held items first, then what you skipped, then your ignore list (never), then what your rules or alts hold back. Off: in the order they got there.",
                keywords = "auction posting wont post sort group kind held ignore equinox",
            },
            {
                key = "post.tradeGoodsFirst", type = "toggle", default = true,
                name = "Trade goods first",
                desc = "New lines on the Posting list (after SCAN BAGS) start with your trade goods - cloth, herbs, ore, leather - then the rest, each by name. Their price moves fastest, so they're the ones to post first. Lines already on the list keep their place.",
                keywords = "auction posting sort order trade goods first cloth herbs ore scan bags equinox",
            },
            {
                key = "post.belowMin", type = "select", default = "skip",
                values = { { "skip", "Don't post it" }, { "min", "Post at the minimum" } },
                name = "When below the minimum",
                keywords = "auction minimum floor below",
            },
            {
                key = "post.aboveMax", type = "select", default = "max",
                values = { { "max", "Post at the maximum" }, { "skip", "Don't post it" } },
                name = "When above the maximum",
                keywords = "auction maximum cap above",
            },
            -- Posting history (Equinox 11-23: "keep track of how many times I
            -- have tried and failed to sell" - PostLog.lua).
            {
                key = "history.enabled", type = "toggle", default = true,
                name = "Keep posting history",
                desc = "Remembers, for each item (and each random suffix), how many times you posted it, how many sold, expired or were cancelled, how many tries each sale took and what it sold for - so you know when to stop relisting it and vendor or disenchant it instead. Shown on item tooltips (hold the detail key for all of it) and in a Posting line's POST hover. Off: nothing is recorded or shown.",
                keywords = "auction posting history tries tried failed sell sold expired cancelled relist vendor disenchant equinox",
            },
            {
                key = "history.tooltip", type = "toggle", default = true, requires = "history.enabled",
                name = "Posting history on item tooltips",
                desc = "One quiet line on items you've posted before (\"Your AH: last sale 4 tries \194\183 avg 3 \194\183 now 2 tries\"); hold the tooltip's detail key for the whole history.",
                keywords = "auction posting history tooltip line tries sold",
            },
            {
                key = "history.warnTries", type = "slider", default = 4, requires = "history.enabled",
                min = 0, max = 20, step = 1,
                name = "Warn after this many tries without a sale",
                desc = "A Posting line turns up an amber \"Tried 4x since it last sold - vendor or disenchant?\" (an item that lately needs more tries to sell gets half again its usual first, and one that sold in the last 7 days twice this many). Right-clicking such a line adds it to the sniper's skip list as well as your posting ignore list. 0: never warn.",
                keywords = "auction posting history warn warning tries sold vendor disenchant skip sniper",
            },
        },
    },
    {
        -- ForeverForge 2.0: Auction's alt features, each its own switch.
        -- They also need core's "Alt-aware features" (Core » Your
        -- characters), which decides who counts as your alts.
        key = "alts",
        name = "Your alts",
        desc = "What Auction does with your other characters. Who counts (included characters of your faction), the bank alt and how old a read may be are set in Core \194\187 Your characters.",
        options = {
            {
                key = "alts.holdBack", type = "toggle", default = true,
                name = "Hold back what your alts want",
                desc = "Posting: an upgrade for one of your alts, its quest item, recipe or request, or anything set aside for an alt in your bags (ForeverForge Bags) waits in WON'T POST with who wants it. Click it there (or POST THEM TOO) to post it anyway.",
                keywords = "auction post hold back keep alt alts upgrade want request",
                enabledIf = function() return A.AltOn() end,
            },
            {
                key = "alts.postHints", type = "toggle", default = true,
                name = "Posting: who could use it",
                desc = "Hovering a line on the posting tab says which of your alts could use the item (\"Upgrade for Brandy Mae (+9 Int)\").",
                keywords = "auction post hint hover alt upgrade use want",
                enabledIf = function() return A.AltOn() end,
            },
            {
                key = "alts.postTab", type = "toggle", default = true,
                name = "Posting: ON ALTS tab",
                desc = "A third tab beside WON'T POST and CAN'T POST: what your other characters could sell, from each one's last look at its bags and bank, with what it's worth. MAIL ME asks that character to mail it to you.",
                keywords = "auction post tab alts on alts other characters sell mail me request",
                enabledIf = function() return A.AltOn() end,
            },
            {
                key = "alts.anyUpgrades", type = "toggle", default = true,
                name = "Browse: \"Upgrades for any of my characters\"",
                desc = "An extra entry in Browse's Filters: gear that is an upgrade for you or any of your alts.",
                keywords = "auction browse filter upgrade any alt character",
                enabledIf = function() return A.AltOn() end,
            },
            {
                key = "alts.badges", type = "toggle", default = true,
                name = "Browse: dots for alts it upgrades",
                desc = "A dot in the class color after the name for each alt the item is an upgrade for. Hover the line for each one's gain.",
                keywords = "auction browse badge dot alt upgrade class color",
                enabledIf = function() return A.AltOn() end,
            },
            {
                key = "alts.recipeTag", type = "toggle", default = true,
                name = "Browse: who can learn a recipe",
                desc = "Recipes say who of yours can learn them (\"Brandy can learn\"), who is short of the skill, or whose recipes haven't been read yet.",
                keywords = "auction browse recipe learn know profession alt",
                enabledIf = function() return A.AltOn() end,
            },
            {
                key = "alts.deWho", type = "toggle", default = true,
                name = "Browse: who can disenchant it",
                desc = "The DE value's hover names who can disenchant the item (you, or an alt with enough Enchanting). Nobody: the value is dimmed with a lock.",
                keywords = "auction browse disenchant enchanting alt lock de",
                enabledIf = function() return A.AltOn() end,
            },
            {
                key = "alts.altsButton", type = "toggle", default = true,
                name = "Browse: ALTS button",
                desc = "Beside BUY: hover for how the opened item suits each of your characters; click to open \"Which alt?\" for it.",
                keywords = "auction browse alts button which alt item drawer",
                enabledIf = function() return A.AltOn() end,
            },
            {
                key = "alts.presets", type = "toggle", default = true,
                name = "Sniper: presets for your alts",
                desc = "PRESETS adds targets made from your alts: greens your enchanter can disenchant, mats their professions still gain skill with, and recipes they can learn.",
                keywords = "auction sniper preset alt enchanter disenchant mats skill recipe",
                enabledIf = function() return A.AltOn() end,
            },
            {
                key = "alts.deAlt", type = "toggle", default = true,
                name = "Tooltip: disenchant on an alt",
                desc = "When you can't disenchant an item but your enchanter alt can, and its dust is worth clearly more than a vendor pays, the recommendation says \"Disenchant on Brandy Mae\".",
                keywords = "auction tooltip recommendation disenchant enchanter alt",
                enabledIf = function() return A.AltOn() end,
            },
            {
                key = "alts.otherFaction", type = "toggle", default = true,
                name = "Tooltip: the other faction's price",
                desc = "While you hold the alt detail key (Core \194\187 Your characters), item tooltips add the price on the other faction's auction house, from your own characters' scans there.",
                keywords = "auction tooltip horde alliance other faction price alt scan",
                enabledIf = function() return A.AltOn() end,
            },
        },
    },
    {
        key = "conditions",
        name = "Posting conditions",
        desc = "How prices are worked out: a minimum, a normal price and a maximum, each an ordered list.",
        options = {
            {
                key = "conditions.editor", type = "custom", bare = true, fullWidth = true,
                name = "Posting conditions",
                keywords = "auction price condition vendor lowest average fixed multiply modifier minimum maximum normal",
                height = function() return conditionsHeight() end,
                build = buildConditionsEditor,
            },
        },
    },
    {
        key = "ignore",
        name = "Posting ignore list",
        desc = "Items that are never posted, and never listed as skipped.",
        options = {
            {
                key = "ignore.editor", type = "custom", bare = true, fullWidth = true,
                name = "Posting ignore list",
                keywords = "auction ignore exclude never post skip drag",
                height = function() return ignoreHeight() end,
                build = buildIgnoreList,
            },
        },
    },
    {
        key = "mail",
        name = "Mail gold",
        desc = "A small panel with the gold in your mailbox and the gold on its way from sold auctions. Click its title to show each item.",
        options = {
            {
                key = "mail.show", type = "select", default = "pending",
                values = { { "pending", "When gold is waiting" }, { "always", "Always" }, { "never", "Never" } },
                name = "Show the panel",
                keywords = "mail gold mailbox coming sold panel show hide",
            },
            scaleOption("mail.scale", {
                name = "Panel scale",
                desc = "Shrink it to fit several characters' columns.",
                keywords = "mail gold panel scale size shrink",
            }),
            {
                key = "mail.locked", type = "toggle", default = false,
                name = "Lock the panel",
                desc = "Stop it moving when its title is dragged.",
                keywords = "mail gold panel lock move",
            },
            {
                key = "mail.reset", type = "action", text = "RESET", variant = "ghost", width = 120,
                name = "Reset position",
                keywords = "mail gold panel reset position",
                onClick = function() A.MailPanel:ResetPosition() end,
            },
            {
                key = "mail.alts", type = "custom", bare = true, fullWidth = true,
                name = "Other characters",
                keywords = "mail gold alts characters columns",
                height = function() return altsHeight() end,
                build = buildAltList,
            },
        },
    },
}

-- Your alts needs core 2.0's alt layer: an older core has no such page.
if not F.Alts then
    for i = #A.SCHEMA, 1, -1 do
        if A.SCHEMA[i].key == "alts" then table.remove(A.SCHEMA, i) end
    end
end

-- The Sniper page sits after Buying, and the Market page after it (the
-- tabs' order).
do
    local sniper = sniperSection()
    if sniper then table.insert(A.SCHEMA, 3, sniper) end
    table.insert(A.SCHEMA, sniper and 4 or 3, marketSection())
end
