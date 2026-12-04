--[[---------------------------------------------------------------------------
    ForeverForge - UI/LibraryBooks.lua

    The Library books window (core 2.9.0, Walord 11-16): WoW Forever's
    collectible books (Core/Library.lua), which this character has turned
    in, which are in the bags or bank, and where to find the rest.

      - At the top: how many are turned in, the librarian to hand books to
        (SHOW ME pins them) and each reward quest - done, ready or how many
        books to go.
      - All / To find / Turned in.
      - A row per book, by continent and level: where it is (hover for the
        whole note), in your bags or turned in, and SHOW ME for Blizzard's
        map pin and tracking arrow.

    Open it with /forge books, /ffbooks, the minimap button's right-click
    menu or Core » Tweaks » Library books. The show/hide button can hide it
    ("Library books window", UI/ShowHide.lua).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local M = F.Media
local W = F.Widgets
local LB = F.Library
if not (LB and W) then return end

local LW = {}
F.LibraryBooks = LW

local unpackColor = M.unpackColor
local WIDTH, HEIGHT, PAD = 640, 620, 14
local ROW_H, HEAD_H = 40, 24
local BOOK_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local READY = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12:0:0|t"

LW.filter = "all"

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

local function db() return type(ForeverForgeDB) == "table" and ForeverForgeDB or nil end

local function label(parent, text, role, size, color)
    local fs = M:Label(parent, text or "", role or "body", size or 12, color or M.color.text)
    fs:SetJustifyH("LEFT")
    return fs
end

local function iconOf(id)
    local get = C_Item and C_Item.GetItemIconByID
    return (get and call(get, id)) or BOOK_ICON
end

------------------------------------------------------------------ Text

--- The line at the top: "12 of 38 turned in  ·  2 in your bags".
function LW.ProgressText()
    local done, have, _, total = LB.Counts()
    local s = done .. " of " .. total .. " turned in"
    if have > 0 then s = s .. "  \194\183  " .. M.ccRole("amber") .. have .. " in your bags|r" end
    return s
end

--- Who to hand them to (nil: no librarian for your faction).
function LW.LibrarianText()
    local L = LB.Librarian()
    if not L then return nil end
    return "Hand books to " .. L.name .. ", " .. L.zone .. " - " .. L.spot .. "."
end

--- One reward quest's line.
function LW.TierText(s)
    local t = s.tier
    local names = {}
    for _, r in ipairs(t.rewards) do names[#names + 1] = r[2] end
    local body = t.books .. " books: " .. t.name .. " - " .. t.what .. " (" .. table.concat(names, ", ") .. ")"
    if s.done then return READY .. " " .. M.ccRole("green") .. body .. "|r" end
    if s.ready then return M.ccRole("amber") .. body .. " - ready to turn in|r" end
    local done = LB.Counts()
    return M.ccRole("textMuted") .. body .. "  \194\183  " .. (t.books - done) .. " to go|r"
end

--- A book row's two lines and the status on the right.
function LW.RowText(e)
    local b, st = e.book, e.state
    local color = st == "done" and "green" or st == "have" and "amber" or "text"
    local top = M.ccRole(color) .. LB.Name(b) .. "|r"
    local bits = { b.zone }
    if b.levels then bits[#bits + 1] = "levels " .. b.levels end
    bits[#bits + 1] = b.spot
    local bottom = table.concat(bits, "  \194\183  ")
    local status = st == "done" and "Turned in" or st == "have" and "In your bags" or ""
    return top, bottom, status
end

------------------------------------------------------------------ Window

function LW:Build()
    if self.frame then return self.frame end
    local f = W:Window({
        name = "ForeverForgeLibraryBooks",
        title = "Library books",
        subtitle = "WoW Forever's book collection",
        width = WIDTH, height = HEIGHT,
        posFormat = "point",
        getPos = function() local d = db() return d and d.libraryPos end,
        setPos = function(p) local d = db() if d then d.libraryPos = p end end,
        scale = { module = "core", path = "general.scale", preset = "settings", inPlace = false },
    })
    self.frame = f
    local c = f.content
    local inner = WIDTH - PAD * 2

    local progress = label(c, "", "display", 15, M.color.text)
    progress:SetPoint("TOPLEFT", c, "TOPLEFT", PAD, -12)
    self.progress = progress

    local show = W:Button(c, "SHOW ME", "ghost", 84, 22)
    show:SetPoint("TOPRIGHT", c, "TOPRIGHT", -PAD, -8)
    show:SetScript("OnClick", function()
        local L = LB.Librarian()
        if L then LB.Pin(L, L.name) end
    end)
    W.AttachTooltip(show, "Show me the librarian", "Puts Blizzard's map pin and tracking arrow on your faction's librarian.")
    self.showLibrarian = show

    local who = label(c, "", "body", 11, M.color.textMuted)
    who:SetPoint("TOPLEFT", progress, "BOTTOMLEFT", 0, -4)
    who:SetWidth(inner - 100)
    who:SetWordWrap(true)
    self.who = who

    self.tierLines = {}
    for i = 1, #LB.TIERS do
        local fs = label(c, "", "body", 11, M.color.text)
        fs:SetPoint("TOPLEFT", c, "TOPLEFT", PAD, -(56 + (i - 1) * 16))
        fs:SetWidth(inner)
        fs:SetWordWrap(false)
        self.tierLines[i] = fs
    end

    local top = 56 + #LB.TIERS * 16 + 8
    local seg = W:Segmented(c, { { "all", "All" }, { "missing", "To find" }, { "done", "Turned in" } },
        function(key) LW.filter = key LW:Refresh() end, { height = 26 })
    seg:SetPoint("TOPLEFT", c, "TOPLEFT", PAD, -top)
    self.seg = seg

    local scroll = W:ScrollArea(c, { scrollbar = true })
    scroll:SetPoint("TOPLEFT", c, "TOPLEFT", PAD, -(top + 34))
    scroll:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -PAD, 34)
    self.scroll = scroll
    self.rows, self.heads = {}, {}

    local empty = label(c, "", "body", 12, M.color.textDim)
    empty:SetPoint("TOP", scroll, "TOP", 0, -30)
    empty:SetJustifyH("CENTER")
    self.empty = empty

    local src = label(c, "Book spots from the Warcraft Tavern and Method.gg guides; the books and quests from WoW Forever's own game data.",
        "body", 10, M.color.textFaint)
    src:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", PAD, 12)
    src:SetWidth(inner)
    self.source = src

    return f
end

local function headRow(self, i)
    local h = self.heads[i]
    if h then return h end
    h = label(self.scroll.content, "", "display", 12, M.color.accent)
    self.heads[i] = h
    return h
end

local function bookRow(self, i)
    local row = self.rows[i]
    if row then return row end
    row = F.NewFrame("Frame", nil, self.scroll.content)
    row:SetHeight(ROW_H)
    row:EnableMouse(true)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints(row)
    row.bg:SetTexture(M.texture.blank)
    row.bg:SetVertexColor(unpackColor(M.color.rowLine))
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(26, 26)
    row.icon:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.show = W:Button(row, "SHOW ME", "ghost", 84, 24)
    row.show:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.show:SetScript("OnClick", function(b) if b.fgBook then LB.Pin(b.fgBook, LB.Name(b.fgBook)) end end)
    W.AttachTooltip(row.show, "Show me", "Puts Blizzard's map pin and tracking arrow on this book.")
    row.status = label(row, "", "mono", 10, M.color.textMuted)
    row.status:SetPoint("RIGHT", row.show, "LEFT", -10, 0)
    row.status:SetJustifyH("RIGHT")
    row.top = label(row, "", "body", 13, M.color.text)
    row.top:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 1)
    row.top:SetPoint("RIGHT", row.status, "LEFT", -8, 0)
    row.top:SetWordWrap(false)
    row.bottom = label(row, "", "body", 11, M.color.textMuted)
    row.bottom:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, -1)
    row.bottom:SetPoint("RIGHT", row.status, "LEFT", -8, 0)
    row.bottom:SetWordWrap(false)
    row:SetScript("OnEnter", function(r) pcall(LW.RowTooltip, r) end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.rows[i] = row
    return row
end

--- The whole note for a book, on hover.
function LW.RowTooltip(row)
    local e = row.fgEntry
    if not e then return end
    local b = e.book
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(LB.Name(b), 1, 1, 1)
    GameTooltip:AddLine(b.zone .. (b.levels and ("  (levels " .. b.levels .. ")") or ""), 0.8, 0.8, 0.8)
    GameTooltip:AddLine(b.spot, 0.9, 0.9, 0.9, true)
    if b.alt then
        GameTooltip:AddLine("Or: " .. b.alt.zone .. " - " .. b.alt.spot .. ". Only one copy can be taken.", 0.9, 0.9, 0.9, true)
    end
    if b.side then
        GameTooltip:AddLine("In " .. b.side .. " land: watch for the other faction's guards.", 0.91, 0.71, 0.29, true)
    end
    local _, _, status = LW.RowText(e)
    if status ~= "" then GameTooltip:AddLine(status, 0.37, 0.81, 0.56) end
    GameTooltip:Show()
end

function LW:Refresh()
    local f = self.frame
    if not f then return end
    self.progress:SetText(LW.ProgressText())
    local lib = LW.LibrarianText()
    self.who:SetText(lib or "")
    self.showLibrarian:SetEnabledState(lib ~= nil)
    for i, s in ipairs(LB.TierStates()) do
        if self.tierLines[i] then self.tierLines[i]:SetText(LW.TierText(s)) end
    end
    if self.seg and self.seg.SetValue then self.seg:SetValue(LW.filter, true) end

    local list = LB.List(LW.filter)
    local content = self.scroll.content
    local width = (WIDTH - PAD * 2) - 12
    local y, nRow, nHead, last = 0, 0, 0, nil
    for _, e in ipairs(list) do
        if e.book.continent ~= last then
            last = e.book.continent
            nHead = nHead + 1
            local h = headRow(self, nHead)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -(y + 6))
            h:SetText(string.upper(last))
            h:Show()
            y = y + HEAD_H
        end
        nRow = nRow + 1
        local row = bookRow(self, nRow)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        row:SetWidth(width)
        row.icon:SetTexture(iconOf(e.book.item))
        row.icon:SetDesaturated(e.state == "done")
        local a, b, st = LW.RowText(e)
        row.top:SetText(a)
        row.bottom:SetText(b)
        row.status:SetText(st)
        row.fgEntry = e
        row.show.fgBook = e.book
        row:Show()
        y = y + ROW_H + 2
    end
    for i = nRow + 1, #self.rows do self.rows[i]:Hide() end
    for i = nHead + 1, #self.heads do self.heads[i]:Hide() end
    self.scroll:UpdateHeight(math.max(1, y))
    self.shown = list
    local emptyText = LW.filter == "done" and "No books turned in yet." or "Every book is turned in - well read!"
    self.empty:SetText(emptyText)
    self.empty:SetShown(#list == 0)
end

local refreshQueued = false
function LW:RefreshSoon()
    if refreshQueued or not self:IsShown() then return end
    refreshQueued = true
    C_Timer.After(0.5, function()
        refreshQueued = false
        if LW:IsShown() then LW:Refresh() end
    end)
end

------------------------------------------------------------------ Open / close

function LW:Open()
    local f = self:Build()
    f:Show()
    self:Refresh()
end

function LW:Hide()
    if self.frame then self.frame:Hide() end
end

function LW:IsShown() return self.frame ~= nil and self.frame:IsShown() end

function LW:Toggle()
    if self:IsShown() then self:Hide() else self:Open() end
end

SLASH_FOREVERFORGEBOOKS1 = "/ffbooks"
SlashCmdList["FOREVERFORGEBOOKS"] = function() LW:Toggle() end

-- The show/hide button (UI/ShowHide.lua) can hide it.
if F.ShowHide and F.ShowHide.Register then
    F.ShowHide:Register("core.books", {
        get = function() return LW:IsShown() end,
        set = function(on) if on then LW:Open() else LW:Hide() end end,
    })
end

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "QUEST_TURNED_IN", "BAG_UPDATE_DELAYED", "QUEST_LOG_UPDATE", "BANKFRAME_OPENED")
ev:SetScript("OnEvent", function() LW:RefreshSoon() end)
