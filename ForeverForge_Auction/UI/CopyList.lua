--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/CopyList.lua

    COPY on the BOUGHT and SOLD lists (pantora1988 11-13: "a button to copy
    the list of bought items and sold items to make sure the game's paying
    out the correct money"). Opens a window with the list as plain text,
    selected, ready for Ctrl+C - one line per purchase or sale, newest
    first, then the totals:

        2026-11-13 16:05  Linen Cloth  x20  1g 20s 0c  (6s 0c each)

    SOLD lines also say what the mail brings after the auction house's 5%
    cut, so they can be checked against your mailbox.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so
local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W = F.Media, F.Widgets

local CL = {}
A.CopyList = CL

local CUT = 0.05   -- the auction house's cut of a sale

local function when(t)
    if not t then return "?" end
    local ok, s = pcall(date, "%Y-%m-%d %H:%M", t)
    return ok and s or tostring(t)
end

local function plainName(e)
    local n = e.name
    if (not n or n == "?") and e.link then n = e.link:match("%[(.-)%]") end
    if type(n) == "string" then n = n:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "") end
    return n or "?"
end

local function who()
    local name = UnitName and UnitName("player")
    return type(name) == "string" and name or "this character"
end

--- The sniper's BOUGHT list as text (newest first, then totals).
function CL.BoughtText()
    local list = A.Sniper and A.Sniper.Bought and A.Sniper.Bought() or {}
    local lines = { "ForeverForge Auction - bought by " .. who() .. " (since the last CLEAR)", "" }
    local total, n = 0, 0
    for _, e in ipairs(list) do
        local qty = e.qty or 1
        local cost = e.cost or 0
        local each = qty > 0 and math.floor(cost / qty + 0.5) or cost
        local line = string.format("%s  %s  x%d  %s", when(e.at), plainName(e), qty, A.MoneyPlain(cost))
        if qty > 1 then line = line .. "  (" .. A.MoneyPlain(each) .. " each)" end
        if e.alt then line = line .. "  for " .. tostring(e.alt) end
        lines[#lines + 1] = line
        total, n = total + cost, n + 1
    end
    if n == 0 then lines[#lines + 1] = "Nothing bought since the last CLEAR." return table.concat(lines, "\n"), 0 end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Per item:"
    local rows = A.Sniper.BoughtTotals and A.Sniper.BoughtTotals() or {}
    for _, t in ipairs(rows) do
        lines[#lines + 1] = string.format("  %s  x%d  %s  (%s each)", plainName(t), t.qty, A.MoneyPlain(t.cost), A.MoneyPlain(t.each))
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = string.format("%d purchases, %s spent in all.", n, A.MoneyPlain(total))
    return table.concat(lines, "\n"), n
end

--- The SOLD list as text: the sale price and what the mail brings.
function CL.SoldText()
    local list = A.SoldView and A.SoldView.List and A.SoldView.List() or {}
    local lines = { "ForeverForge Auction - sold by " .. who() .. " (the last " .. #list .. " sales)", "" }
    local total, net, n, unknown = 0, 0, 0, 0
    for _, s in ipairs(list) do
        if A.SoldView.Resolve then pcall(A.SoldView.Resolve, s) end
        local qty = s.qty or 1
        local line = string.format("%s  %s  x%d", when(s.at), plainName(s), qty)
        if s.unit then
            local sale = math.floor(s.unit * qty + 0.5)
            local mail = math.floor(sale * (1 - CUT) + 0.5)
            line = line .. "  " .. A.MoneyPlain(sale)
            if qty > 1 then line = line .. "  (" .. A.MoneyPlain(s.unit) .. " each)" end
            line = line .. "  -> mail " .. A.MoneyPlain(mail)
            total, net = total + sale, net + mail
        else
            line = line .. "  price unknown"
            unknown = unknown + 1
        end
        lines[#lines + 1] = line
        n = n + 1
    end
    if n == 0 then lines[#lines + 1] = "Nothing sold yet." return table.concat(lines, "\n"), 0 end
    lines[#lines + 1] = ""
    lines[#lines + 1] = string.format("%d sales, %s sold - %s to your mail after the 5%% cut (your deposit comes back too).",
        n, A.MoneyPlain(total), A.MoneyPlain(net))
    if unknown > 0 then lines[#lines + 1] = unknown .. " sale(s) with no known price aren't in the totals." end
    return table.concat(lines, "\n"), n
end

------------------------------------------------------------------- CSV

-- CSV (Equinox 11-23): comma-separated, one row per purchase or sale under
-- a header row, gold as plain numbers (4 decimals = copper), for pasting
-- into a spreadsheet - each value lands in its own cell.
local function csvField(v)
    v = tostring(v == nil and "" or v)
    if v:find('[,"\r\n]') then v = '"' .. v:gsub('"', '""') .. '"' end
    return v
end
local function csvRow(t)
    local out = {}
    for i, v in ipairs(t) do out[i] = csvField(v) end
    return table.concat(out, ",")
end
local function gold(c)
    if not c then return "" end
    return string.format("%.4f", c / 10000)
end
CL.CsvField = csvField   -- (tests)

function CL.BoughtCSV()
    local list = A.Sniper and A.Sniper.Bought and A.Sniper.Bought() or {}
    local lines = { csvRow({ "Date", "Item", "Qty", "Total (g)", "Each (g)", "For" }) }
    for _, e in ipairs(list) do
        local qty = e.qty or 1
        local cost = e.cost or 0
        local each = qty > 0 and math.floor(cost / qty + 0.5) or cost
        lines[#lines + 1] = csvRow({ when(e.at), plainName(e), qty, gold(cost), gold(each), e.alt and tostring(e.alt) or "" })
    end
    return table.concat(lines, "\n"), #list
end

function CL.SoldCSV()
    local list = A.SoldView and A.SoldView.List and A.SoldView.List() or {}
    local lines = { csvRow({ "Date", "Item", "Qty", "Sale (g)", "Each (g)", "Mail after 5% cut (g)" }) }
    for _, s in ipairs(list) do
        if A.SoldView.Resolve then pcall(A.SoldView.Resolve, s) end
        local qty = s.qty or 1
        local sale = s.unit and math.floor(s.unit * qty + 0.5) or nil
        local mail = sale and math.floor(sale * (1 - CUT) + 0.5) or nil
        lines[#lines + 1] = csvRow({ when(s.at), plainName(s), qty, gold(sale), gold(s.unit), gold(mail) })
    end
    return table.concat(lines, "\n"), #list
end

------------------------------------------------------------------- Window

local win
local function build()
    if win then return win end
    local f = W:Window({
        name = "ForeverForgeAuctionCopy", width = 600, height = 420, strata = "DIALOG",
        title = M:IsBlizzard() and "Copy" or "COPY",
        getPos = function() return A.CharDB().copyPos end,
        setPos = function(pos) A.CharDB().copyPos = pos and { x = pos.x, y = pos.y } or nil end,
        posFormat = "center",
        onHide = function(self) if self.box then self.box:ClearFocus() end end,
    })
    -- Escape is handled by W:Window through the core (F.CloseOnEscape); never
    -- add our frames to UISpecialFrames - it taints CloseWindows (bank, vendor).
    local top = f:ContentTop()
    -- CSV / TEXT (Equinox 11-23): remembered; not for UNDER THE HOOD.
    local csvB = W:Button(f, "CSV", "ghost", 70, 22)
    csvB:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -(top + 4))
    csvB:SetScript("OnClick", function()
        A.Set("copy.csv", not A.Get("copy.csv", false))
        if f.what then CL.Show(f.what) end
    end)
    W.AttachTooltip(csvB, "CSV / Text", "CSV: comma-separated, one row per line under a header row, gold as plain numbers - paste it into a spreadsheet and every value gets its own cell. Text: the readable list. Your choice is remembered.")
    f.csvB = csvB
    f.hint = M:Label(f, "", "body", 12, M.color.textDim)
    f.hint:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -(top + 8))
    f.hint:SetPoint("RIGHT", csvB, "LEFT", -10, 0)
    f.hint:SetJustifyH("LEFT")

    local holder = F.NewFrame("Frame", nil, f)
    holder:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -(top + 32))
    holder:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 16)
    M:CreatePanel(holder, "inset")
    f.holder = holder

    local scroll = F.NewFrame("ScrollFrame", nil, holder)
    scroll:SetPoint("TOPLEFT", holder, "TOPLEFT", 10, -8)
    scroll:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -10, 8)
    local box = F.NewFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetWidth(548)
    box:SetHeight(200)
    M:ApplyFont(box, "mono", 11)
    box:SetTextColor(M.unpackColor(M.color.text))
    pcall(box.SetMaxBytes, box, 400000)
    pcall(box.SetMaxLetters, box, 400000)
    scroll:SetScrollChild(box)
    f.box, f.scroll = box, scroll
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, box:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 40)))
    end)
    holder:EnableMouse(true)
    holder:SetScript("OnMouseDown", function() box:SetFocus() box:HighlightText() end)
    box:SetScript("OnEscapePressed", function() f:Hide() end)
    -- Read-only in practice: typing puts the text back.
    box:SetScript("OnTextChanged", function(self, userInput)
        if userInput and f.text and self:GetText() ~= f.text then
            self:SetText(f.text)
            self:HighlightText()
        end
    end)
    win = f
    return f
end

-- The windows' titles (Blizzard skin / ForeverForge's own).
local TITLES = { sold = "Copy sold list", bought = "Copy bought list", hood = "Copy under the hood" }

--- UNDER THE HOOD's list as text (round 10, Parzival: its COPY button).
function CL.HoodText()
    local LB = A.LiveBoard
    if LB and LB.HoodText then return LB.HoodText() end
    return "", 0
end

--- Show text ready to copy. @param what  "bought", "sold" or "hood"
--- (UNDER THE HOOD's list)
function CL.Show(what)
    local text, n
    local csv = A.Get("copy.csv", false) and what ~= "hood"
    if what == "sold" then
        if csv then text, n = CL.SoldCSV() else text, n = CL.SoldText() end
    elseif what == "hood" then
        text, n = CL.HoodText()
    else
        what = "bought"
        if csv then text, n = CL.BoughtCSV() else text, n = CL.BoughtText() end
    end
    local f = build()
    f.what = what
    if f.csvB then
        f.csvB:SetShown(what ~= "hood")
        f.csvB:SetText(csv and "TEXT" or "CSV")
    end
    if f.SetTitle then f:SetTitle(TITLES[what]) end
    f.hint:SetText(n > 0 and "Selected - press Ctrl+C to copy, then paste it anywhere (a note, a spreadsheet, Discord)."
        or "The list is empty.")
    f.text = text
    local lines = select(2, text:gsub("\n", "\n")) + 2
    f.box:SetHeight(math.max(200, lines * 14))
    f.box:SetText(text)
    f.scroll:SetVerticalScroll(0)
    f:Show()
    if f.Raise then f:Raise() end
    f.box:SetFocus()
    f.box:HighlightText()
    return text
end
