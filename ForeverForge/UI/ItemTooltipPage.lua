--[[---------------------------------------------------------------------------
    ForeverForge - UI/ItemTooltipPage.lua

    The item tooltip builder's editor (Core » Item tooltip, under "Build
    your own item tooltip"): one row per line, top to bottom, the way the
    tooltip draws them (Core/ItemTooltip.lua).

      SHOW     Always / With Ctrl / Hidden (your alts' rows also "With
               Shift": the alt key, Core/Alts.lua), plus "Only when damaged"
               (durability) and "Only when not met" (requirements)
      LINE     what the row is (hover: what it covers); a divider's row
               picks its style here
      COLORS   left and right text
      FONT, SIZE
      ORDER    up / down (the item name stays first)
      x        take an extra line or a divider out again

    + ADD LINE puts in an extra line or a divider; RESET puts Blizzard's
    tooltip back. Every change saves at once and shows the next time you
    point at an item.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
if not F then return end

local M, W = F.Media, F.Widgets
local IT = F.ItemTooltip
if not IT then return end
local unpackColor = M.unpackColor

local ROW, HEAD, TOP, H, FONT = 24, 16, 40, 20, 11
local COL = {
    vis = 0, visW = 128,
    name = 134, nameW = 168,
    lc = 310, rc = 330,
    font = 356, fontW = 100,
    size = 462, sizeW = 30,
    up = 500, del = 542,
}

local function redraw()
    if F.Settings and F.Settings.BuildPane then F.Settings:BuildPane(true) end
end

local function label(parent, text, size, color)
    return M:Label(parent, text, "body", size or FONT, color or M.color.text)
end

local function caption(parent, text)
    local l = M:Label(parent, text, "display", 9, M:IsBlizzard() and M.color.title or M.color.textMuted)
    return l
end

function IT.EditorHeight()
    if not IT.Enabled() then return 34 end
    return TOP + HEAD + #IT.Rows() * ROW + 14
end

--- The SHOW choices for a row.
local function visChoices(row)
    local out = { { "always", "Always" }, { "key", "With Ctrl" }, { "hide", "Hidden" } }
    local def = IT.BY_KEY[row.key]
    if def and def.cond then table.insert(out, 2, { def.cond[1], def.cond[2] }) end
    -- Your alts' rows: also "while holding the alt key" (Core » Your
    -- characters: Shift, or Alt when the Auction tooltip has Shift).
    if def and def.alts then
        local A = F.Alts
        local ok, name = false, nil
        if A and A.KeyName then ok, name = pcall(A.KeyName, A) end
        if ok and type(name) == "string" and name ~= "Always" then
            table.insert(out, 3, { "altkey", "With " .. name })
        elseif row.vis == "altkey" then
            table.insert(out, 3, { "altkey", "With the alt key" })
        end
    end
    return out
end

local function choiceName(list, key)
    for _, o in ipairs(list) do if o[1] == key then return o[2] end end
    return list[1][2]
end

local function dividerName(style)
    for _, d in ipairs(IT.DIVIDERS) do if d.key == (style or "fancy") then return d.name end end
    return IT.DIVIDERS[1].name
end

local function swatch(parent, row, field, title, save)
    return W:ColorSwatch(parent, {
        format = "rgb", size = 16, unset = true,
        get = function()
            local v = row[field]
            if type(v) == "table" and v.r then return { v.r, v.g, v.b, 1, r = v.r, g = v.g, b = v.b } end
            return nil
        end,
        set = function(c)
            if c == nil then row[field] = nil
            else row[field] = { r = c.r or c[1], g = c.g or c[2], b = c.b or c[3] } end
            save()
        end,
        tooltipTitle = title,
        tooltipBody = "Unpicked, the line keeps the color the game gives it.",
    })
end

local function buildRow(holder, list, i, y)
    local row = list[i]
    local def = IT.BY_KEY[row.key]
    local isDiv = row.key == "div"
    local function save() IT.SaveRows(list) end

    local line
    if W.ListRow then
        line = W:ListRow(holder, { index = i, height = ROW - 2 })
    else
        line = F.NewFrame("Frame", nil, holder)
        line:SetHeight(ROW - 2)
    end
    line:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, y)
    line:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, y)
    local function at(frame, x) frame:ClearAllPoints() frame:SetPoint("LEFT", line, "LEFT", x, 0) end

    -- SHOW.
    if row.key == "name" then
        local l = label(line, "Always", FONT, M.color.textDim)
        at(l, COL.vis + 6)
    else
        local choices = visChoices(row)
        local d
        d = W:Dropdown(line, {
            width = COL.visW, height = H, listWidth = 170, compact = true,
            items = function()
                local items = {}
                for _, o in ipairs(choices) do items[#items + 1] = { key = o[1], name = o[2], selected = o[1] == (row.vis or "always") } end
                return items
            end,
            onSelect = function(item) row.vis = item.key; d:SetSelected(item.name); save() end,
            tooltipTitle = "Show",
            tooltipBody = "Always, only while you hold Ctrl, or never." .. (def and def.cond and (" Or: " .. def.cond[2]:lower() .. ".") or "")
                .. (def and def.alts and " Your alts' lines can also show only while you hold the alt key (Core \194\187 Your characters)." or ""),
        })
        d:SetSelected(choiceName(choices, row.vis or "always"))
        at(d, COL.vis)
    end

    -- LINE (a divider picks its style here).
    if isDiv then
        local d
        d = W:Dropdown(line, {
            width = COL.nameW, height = H, listWidth = 180, compact = true,
            items = function()
                local items = {}
                for _, o in ipairs(IT.DIVIDERS) do items[#items + 1] = { key = o.key, name = o.name, selected = o.key == (row.style or "fancy") } end
                return items
            end,
            onSelect = function(item) row.style = item.key; d:SetSelected(item.name); save() end,
            tooltipTitle = "Divider", tooltipBody = "Fancy (the suite's), plain (Blizzard's) or an empty line. Only drawn between lines that show.",
        })
        d:SetSelected(dividerName(row.style))
        at(d, COL.name)
    else
        local holderN = F.NewFrame("Frame", nil, line)
        holderN:SetSize(COL.nameW, H)
        local l = label(holderN, def and def.name or row.key, FONT,
            (row.vis == "hide") and M.color.textFaint or (def and def.extra and M.color.accent or M.color.text))
        l:SetPoint("LEFT", holderN, "LEFT", 4, 0)
        l:SetPoint("RIGHT", holderN, "RIGHT", 0, 0)
        l:SetJustifyH("LEFT")
        l:SetWordWrap(false)
        if def then W.AttachTooltip(holderN, def.name, def.desc) end
        at(holderN, COL.name)

        -- COLORS, FONT, SIZE.
        at(swatch(line, row, "lc", "Left text color", save), COL.lc)
        at(swatch(line, row, "rc", "Right text color", save), COL.rc)
        local fd
        fd = W:Dropdown(line, {
            width = COL.fontW, height = H, listWidth = 200, header = "FONT", compact = true,
            items = function()
                local items = { { key = false, name = "Default", selected = row.font == nil, textColor = M.color.textMuted } }
                for _, it in ipairs(M:MediaItems("font", row.font)) do items[#items + 1] = it end
                return items
            end,
            onSelect = function(item) row.font = item.key or nil; fd:SetSelected(item.name); save() end,
            tooltipTitle = "Font", tooltipBody = "This line's font. Default = the tooltip's own.",
        })
        fd:SetSelected(row.font or "Default")
        at(fd, COL.font)
        local FS = (F.Defaults and F.Defaults.fontSize) or { min = 6, max = 32 }
        local size = W:EditBox(line, { width = COL.sizeW, height = H, fontSize = FONT,
            text = row.size and tostring(row.size) or "", placeholder = "",
            onChange = function(t)
                local n = tonumber(t)
                row.size = (n and n >= FS.min and n <= FS.max) and math.floor(n) or nil
                save()
            end })
        if size.editBox.SetNumeric then size.editBox:SetNumeric(true) end
        size.editBox:SetMaxLetters(2)
        W.AttachTooltip(size, "Size", string.format("This line's text size (%d to %d). Empty = the tooltip's own.", FS.min, FS.max))
        at(size, COL.size)
    end

    -- ORDER: the name stays first.
    if row.key ~= "name" and W.ArrowButtons then
        local arrows = W:ArrowButtons(line, function()
            list[i], list[i - 1] = list[i - 1], list[i]
            save(); redraw()
        end, function()
            list[i], list[i + 1] = list[i + 1], list[i]
            save(); redraw()
        end, 18)
        if arrows.SetEnds then arrows:SetEnds(i > 2, i < #list) end
        at(arrows, COL.up)
    end

    -- Remove: extra lines and dividers.
    if isDiv or (def and def.extra) then
        local x = W:IconButton(line, "\195\151", 18, M.color.danger)
        x:SetScript("OnClick", function()
            table.remove(list, i)
            save(); redraw()
        end)
        if x.SetTooltip then x:SetTooltip(isDiv and "Take this divider out" or "Take this line out") end
        at(x, COL.del)
    end
end

function IT.BuildEditor(parent)
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(IT.EditorHeight() - 12)
    if not IT.Enabled() then
        local hint = label(holder, "Turn on Build your own item tooltip above to pick each line's order, when it shows, its font and colors - and add dividers and extra lines.", 12, M.color.textDim)
        hint:SetPoint("TOPLEFT", holder, "TOPLEFT", 2, -4)
        hint:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
        hint:SetJustifyH("LEFT")
        return holder
    end
    local list = IT.Rows()

    local intro = label(holder, "Every line of an item's tooltip, top to bottom - as Blizzard draws it until you change it. Shows the next time you point at an item.", 11, M.color.textDim)
    intro:SetPoint("TOPLEFT", holder, "TOPLEFT", 2, -8)
    intro:SetPoint("RIGHT", holder, "RIGHT", -230, 0)
    intro:SetJustifyH("LEFT")

    local reset = W:Button(holder, "RESET", "ghost", 70, 24)
    reset:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -4)
    reset:SetScript("OnClick", function()
        local function doIt() IT.ResetRows(); redraw() end
        if W.Confirm then W:Confirm("Put the item tooltip back the way Blizzard draws it - every line, in its order, and no extras or dividers?", doIt)
        else doIt() end
    end)
    W.AttachTooltip(reset, "Reset", "Back to Blizzard's tooltip: every line in its order, no dividers or extra lines.")

    local add
    add = W:Dropdown(holder, {
        width = 150, height = 24, listWidth = 220, placeholder = "+ ADD LINE",
        items = function()
            local items, have = {}, {}
            for _, r in ipairs(list) do have[r.key] = true end
            for _, x in ipairs(IT.EXTRAS) do
                if not have[x.key] then items[#items + 1] = { key = x.key, name = x.name } end
            end
            for _, d in ipairs(IT.DIVIDERS) do items[#items + 1] = { key = "div:" .. d.key, name = d.name } end
            return items
        end,
        onSelect = function(item)
            local style = item.key:match("^div:(.+)$")
            if style then list[#list + 1] = { key = "div", style = style, vis = "always" }
            else list[#list + 1] = { key = item.key, vis = "always" } end
            IT.SaveRows(list)
            redraw()
        end,
        tooltipTitle = "Add a line",
        tooltipBody = "An extra line the suite has data for, or a divider. It goes at the bottom - move it with the arrows.",
    })
    add:SetPoint("RIGHT", reset, "LEFT", -6, 0)

    local head = F.NewFrame("Frame", nil, holder)
    head:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -TOP)
    head:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -TOP)
    head:SetHeight(HEAD)
    local function h(text, x)
        local l = caption(head, text)
        l:SetPoint("LEFT", head, "LEFT", x + 2, 0)
    end
    h("SHOW", COL.vis)
    h("LINE", COL.name)
    h("COLORS", COL.lc - 2)
    h("FONT", COL.font)
    h("SIZE", COL.size)
    h("ORDER", COL.up)

    for i = 1, #list do
        buildRow(holder, list, i, -(TOP + HEAD) - (i - 1) * ROW)
    end
    return holder
end
