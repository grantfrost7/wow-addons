--[[---------------------------------------------------------------------------
    ForeverForge - UI/ShopFinder.lua

    "Where to buy" (core 2.9.0, Walord 11-16): find the shops that sell
    something, nearest first, from the shop book (Core/Shops.lua).

      - Type part of a name: every typed word must be in it (any order, any
        case). A list drops down as you type - matching items, and the
        categories whose name fits ("arrows", "meat") - pick with the mouse
        or the arrow keys and Enter (Tab or Enter alone: the top one).
      - Or click a category: Arrows, Bullets, Food, Drink (one "Food &
        Drink" when the game isn't in English: the two are told apart by
        the item's own spell name), Pet food (what your pet eats now) and
        the pet food types from Forever's own item data (Meat, Fish...,
        named in the game's own words once your pet has shown them).
      - Every shop selling it, with the price, limited stock, the zone and
        how far, nearest first (other continents after, by name). Shops of
        the other faction stay hidden. SHOW ME drops Blizzard's map pin and
        tracking arrow on it.

    The vendor lists are gathered and shared by ForeverForge players: the
    window says so in one line always, and in full the first time it opens
    (GOT IT remembers it for the account).

    Open it with Alt-V (Core » Automations » Where to buy: any key; a key
    the game uses asks first, as the Characters window's key does), /forge
    shops [text], /ffshop [text], or the minimap button's right-click menu.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media
local W = F.Widgets
local S = F.Shops
if not (S and W) then return end

local SF = {}
F.ShopFinder = SF

local unpackColor = M.unpackColor
local WIDTH, HEIGHT, PAD = 620, 580, 14
local ROW_H = 40
local SUGGEST_MAX = 10
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

SF.NOTICE_SHORT = "Where to buy depends on gathering and sharing game data: vendor lists will be incomplete while the "
    .. "ForeverForge community gathers vendor info. Help by opening any vendor you find."
SF.NOTICE_FULL = table.concat({
    "Where to buy depends on gathering and sharing game data.",
    "",
    "There is no ready-made list of WoW Forever's vendors, so ForeverForge builds one: every vendor you open is "
        .. "added with everything it sells, and shared with other ForeverForge players (and theirs with you).",
    "",
    "That means the vendor lists will be incomplete while the ForeverForge community helps gather vendor info.",
    "",
    "You can help: open any vendor you find to expand the vendor listings.",
}, "\n")
SF.EMPTY = "No shop seen selling this yet - open vendors you pass to help fill the list."

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

local function db() return type(ForeverForgeDB) == "table" and ForeverForgeDB or nil end

local function iconOf(id)
    local get = C_Item and C_Item.GetItemIconByID
    local icon = get and call(get, id)
    return icon or QUESTION
end

local function qualityOf(id)
    local IX = F.ItemIndex
    local q = IX and IX.Quality and call(IX.Quality, IX, id)
    return q or 1
end

local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end

--- "120 yd", "2.4 km"-free: yards, the game's own unit.
local function distText(r)
    if r.dist then
        local d = math.floor(r.dist + 0.5)
        if d >= 1000 then return string.format("%d,%03d yd", math.floor(d / 1000), d % 1000) end
        return d .. " yd"
    end
    if r.otherContinent then return "other continent" end
    return ""
end
SF.DistText = distText

local function ageText(at)
    local t = (F.Now and F.Now()) or 0
    local d = math.floor(math.max(0, t - (tonumber(at) or t)) / 86400)
    if d <= 0 then return "today" end
    if d == 1 then return "yesterday" end
    return d .. " days ago"
end

------------------------------------------------------------------ Choices

--- The category buttons, in order: { key, text }.
function SF.Chips()
    local out = {
        { key = "arrows", text = S.CategoryName("arrows") },
        { key = "bullets", text = S.CategoryName("bullets") },
    }
    if S.SplitFoodDrink() then
        out[#out + 1] = { key = "food", text = S.CategoryName("food") }
        out[#out + 1] = { key = "drink", text = S.CategoryName("drink") }
    else
        out[#out + 1] = { key = "fooddrink", text = S.CategoryName("fooddrink") }
    end
    if S.IsHunter() then out[#out + 1] = { key = "pet", text = S.CategoryName("pet") } end
    for _, d in ipairs(S.DietChips()) do
        out[#out + 1] = { key = "diet:" .. d.t, text = d.name }
    end
    return out
end

--- What the suggestion list shows for typed text: categories whose name
--- has every word, then items of the book. { { kind = "cat"|"item", key
--- or id, name, meta } }.
function SF.Suggest(text, max)
    max = max or SUGGEST_MAX
    local ws = S.Words(text)
    local out = {}
    if #ws == 0 then return out end
    for _, c in ipairs(SF.Chips()) do
        if S.Matches(c.text, ws) then
            out[#out + 1] = { kind = "cat", key = c.key, name = c.text, meta = "category" }
        end
    end
    for _, r in ipairs(S.Search(text, max)) do
        if #out >= max then break end
        out[#out + 1] = { kind = "item", id = r.id, name = r.name, meta = plural(r.shops, "shop") }
    end
    return out
end

--- What is picked now: { kind = "item", id } | { kind = "cat", key } | nil.
SF.selected = nil

--- The results for what's picked: title, sub line, rows.
function SF.Results(sel)
    sel = sel or SF.selected
    if not sel then return nil end
    if sel.kind == "item" then
        local rows = S.For(sel.id)
        local name = S.ItemName(sel.id) or ("Item " .. sel.id)
        return { title = name, sub = #rows > 0 and ("Sold by " .. plural(#rows, "shop") .. ", nearest first") or nil,
            rows = rows, item = true }
    end
    local rows = S.ForCategory(sel.key)
    local items = {}
    local n = 0
    for _, r in ipairs(rows) do if not items[r.id] then items[r.id] = true n = n + 1 end end
    local sub
    if #rows > 0 then sub = plural(n, "item") .. " from " .. plural(#rows, "offer") .. ", nearest first" end
    if sel.key == "pet" and not S.HunterPetOut() then
        sub = (sub and (sub .. "  \194\183  ") or "") .. "Call your pet to see everything it eats."
    end
    return { title = S.CategoryName(sel.key), sub = sub, rows = rows }
end

--- Your pet, for the Pet food and diet views: "Your pet eats Meat, Fish
--- \194\183 Happy", or nil.
function SF.PetLine()
    local diet = S.PetDiet()
    if not diet then return nil end
    local _, mood = S.PetHappiness()
    return "Your pet eats " .. table.concat(diet, ", ") .. (mood and ("  \194\183  " .. mood) or "")
end

--- "N shops known (M from you)".
function SF.CountText()
    local n, mine = S.Count()
    return string.format("%s known (%d from you)", plural(n, "shop"), mine)
end

------------------------------------------------------------------ The window

local function label(parent, text, role, size, color)
    local fs = M:Label(parent, text or "", role or "body", size or 12, color or M.color.text)
    fs:SetJustifyH("LEFT")
    return fs
end

local function chipWidth(text) return math.max(56, #text * 7 + 22) end

function SF:Build()
    if self.frame then return self.frame end
    local f = W:Window({
        name = "ForeverForgeShopFinder",
        title = "Where to buy",
        subtitle = "Vendors & shops",
        width = WIDTH, height = HEIGHT,
        posFormat = "point",
        getPos = function() local d = db() return d and d.shopFinderPos end,
        setPos = function(p) local d = db() if d then d.shopFinderPos = p end end,
        scale = { module = "core", path = "general.scale", preset = "settings", inPlace = false },
        onHide = function() SF:HideList() end,
    })
    self.frame = f
    local c = f.content
    local inner = WIDTH - PAD * 2

    -- The always-on notice.
    local notice = label(c, SF.NOTICE_SHORT, "body", 11, M.color.amber)
    notice:SetPoint("TOPLEFT", c, "TOPLEFT", PAD, -10)
    notice:SetWidth(inner)
    notice:SetWordWrap(true)
    self.notice = notice

    -- The search box.
    local box = W:SearchBox(c, {
        placeholder = "Type part of a name: meat, arrows, water, linen...",
        onChange = function(text) if not SF.quiet then SF:Typed(text) end end,
        onEnter = function() SF:Choose() end,
    })
    box:SetPoint("TOPLEFT", c, "TOPLEFT", PAD, -46)
    box:SetPoint("TOPRIGHT", c, "TOPRIGHT", -PAD, -46)
    self.box = box
    local edit = box.editBox
    edit:SetScript("OnArrowPressed", function(_, key) SF:Arrow(key) end)
    edit:SetScript("OnTabPressed", function() SF:Choose() end)
    edit:SetScript("OnEscapePressed", function(e)
        if SF.list and SF.list:IsShown() then SF:HideList() return end
        e:SetText("")
        e:ClearFocus()
    end)

    -- The category buttons (laid out on each refresh: diet types grow).
    self.chipHolder = F.NewFrame("Frame", nil, c)
    self.chipHolder:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -8)
    self.chipHolder:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -8)
    self.chipHolder:SetHeight(24)
    self.chips = {}

    -- What's picked.
    local title = label(self.chipHolder, "", "display", 15, M.color.text)
    self.title = title
    local sub = label(self.chipHolder, "", "body", 11, M.color.textMuted)
    sub:SetWordWrap(true)
    sub:SetWidth(inner)
    self.sub = sub
    local pet = label(self.chipHolder, "", "body", 11, M.color.green)
    self.petLine = pet

    -- The results.
    local scroll = W:ScrollArea(c, { scrollbar = true })
    self.scroll = scroll
    self.rows = {}
    local empty = label(c, SF.EMPTY, "body", 12, M.color.textDim)
    empty:SetWidth(inner)
    empty:SetWordWrap(true)
    empty:SetJustifyH("CENTER")
    self.empty = empty
    local start = label(c, "Type what you're looking for, or pick a category above.", "body", 12, M.color.textDim)
    start:SetWidth(inner)
    start:SetJustifyH("CENTER")
    self.start = start

    -- The bottom line: counts and the settings.
    local count = label(c, "", "mono", 10, M.color.textFaint)
    count:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", PAD, 12)
    self.count = count
    local settings = W:Button(c, "SETTINGS", "ghost", 96, 24)
    settings:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -PAD, 6)
    settings:SetScript("OnClick", function() SF.OpenSettings() end)
    W.AttachTooltip(settings, "Where to buy settings",
        "Core \194\187 Automations \194\187 Where to buy: the key, sharing with other ForeverForge players and the tooltip line.")
    self.settingsButton = settings

    -- The first-open notice, over everything until GOT IT.
    local intro = F.NewFrame("Frame", nil, f)
    intro:SetPoint("TOPLEFT", c, "TOPLEFT", 0, 0)
    intro:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 0, 0)
    intro:SetFrameLevel((f:GetFrameLevel() or 1) + 30)
    intro:EnableMouse(true)
    M:CreatePanel(intro, "dialog")
    local head = label(intro, "Help us map Forever's vendors", "display", 16, M.color.text)
    head:SetPoint("TOPLEFT", intro, "TOPLEFT", PAD + 6, -22)
    local body = label(intro, SF.NOTICE_FULL, "body", 13, M.color.text)
    body:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -14)
    body:SetWidth(inner - 12)
    body:SetWordWrap(true)
    body:SetJustifyV("TOP")
    local got = W:Button(intro, "GOT IT", "primary", 120, 30)
    got:SetPoint("BOTTOM", intro, "BOTTOM", 0, 24)
    got:SetScript("OnClick", function() SF:DismissIntro() end)
    self.intro, self.introBody, self.gotIt = intro, body, got
    intro:Hide()

    self:BuildList()
    S.OnChange(function() if SF.frame and SF.frame:IsShown() then SF:RefreshSoon() end end)
    return f
end

--- GOT IT: the full notice is remembered as read for the account.
function SF:DismissIntro()
    local d = db()
    if d then d.shopFinderNotice = true end
    if self.intro then self.intro:Hide() end
    if self.box then self.box:Focus() end
end

function SF:IntroShown() return self.intro ~= nil and self.intro:IsShown() end

------------------------------------------------------------------ Chips

local function placeChips(self)
    local holder = self.chipHolder
    local width = WIDTH - PAD * 2
    local x, y = 0, 0
    local list = SF.Chips()
    for i, chip in ipairs(list) do
        local b = self.chips[i]
        if not b then
            b = W:Button(holder, chip.text, "ghost", 80, 22)
            b:SetScript("OnClick", function(btn) SF:Select({ kind = "cat", key = btn.fgKey }) end)
            self.chips[i] = b
        end
        local w = chipWidth(chip.text)
        if x > 0 and x + w > width then x, y = 0, y + 26 end
        b:SetSize(w, 22)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", holder, "TOPLEFT", x, -y)
        b:SetText(chip.text)
        b.fgKey = chip.key
        local on = SF.selected and SF.selected.kind == "cat" and SF.selected.key == chip.key
        W.SetButtonActive(b, on and true or false)
        b:Show()
        x = x + w + 6
    end
    for i = #list + 1, #self.chips do self.chips[i]:Hide() end
    return y + 22
end

------------------------------------------------------------------ Results

local function makeRow(self, i)
    local row = self.rows[i]
    if row then return row end
    local content = self.scroll.content
    row = F.NewFrame("Frame", nil, content)
    row:SetHeight(ROW_H)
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
    row.show:SetScript("OnClick", function(b) if b.fgRow then S.Pin(b.fgRow) end end)
    W.AttachTooltip(row.show, "Show me", "Puts Blizzard's map pin and tracking arrow on this shop.")
    row.dist = label(row, "", "mono", 10, M.color.textMuted)
    row.dist:SetPoint("RIGHT", row.show, "LEFT", -10, 0)
    row.dist:SetJustifyH("RIGHT")
    row.top = label(row, "", "body", 13, M.color.text)
    row.top:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 1)
    row.top:SetPoint("RIGHT", row.dist, "LEFT", -8, 0)
    row.top:SetWordWrap(false)
    row.bottom = label(row, "", "body", 11, M.color.textMuted)
    row.bottom:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, -1)
    row.bottom:SetPoint("RIGHT", row.dist, "LEFT", -8, 0)
    row.bottom:SetWordWrap(false)
    -- Hover a result: the item's own tooltip (Walord 11-16), plus where
    -- this shop is and what it asks.
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(r)
        local d = r.fgRowData
        if not (d and d.id and GameTooltip.SetItemByID) then return end
        GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
        pcall(GameTooltip.SetItemByID, GameTooltip, d.id)
        local top, bottom = SF.RowText(d, false)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(top, 1, 0.82, 0, true)
        GameTooltip:AddLine(bottom, 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.rows[i] = row
    return row
end

--- One result row's two lines: top, bottom (also for the tests).
function SF.RowText(r, itemView)
    local where = r.name .. "  " .. M.ccRole("textMuted") .. (r.mapName or "?") .. "|r"
    local bits = {}
    if not itemView then bits[#bits + 1] = S.ItemName(r.id) or ("Item " .. r.id) end
    bits[#bits + 1] = S.PriceText(r)
    if r.limited then bits[#bits + 1] = "limited stock" end
    bits[#bits + 1] = "seen " .. ageText(r.at) .. (r.src == "shared" and " (shared)" or "")
    return where, table.concat(bits, "  \194\183  ")
end

function SF:Refresh()
    local f = self.frame
    if not f then return end
    local chipsH = placeChips(self)
    self.title:ClearAllPoints()
    self.title:SetPoint("TOPLEFT", self.chipHolder, "TOPLEFT", 0, -(chipsH + 12))
    self.sub:ClearAllPoints()
    self.sub:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -3)

    local res = SF.Results()
    local petShown = false
    if res then
        self.title:SetText(res.title)
        self.sub:SetText(res.sub or "")
        local sel = SF.selected
        local pl = sel and sel.kind == "cat" and (sel.key == "pet" or sel.key:match("^diet:")) and SF.PetLine()
        if pl then
            self.petLine:ClearAllPoints()
            self.petLine:SetPoint("TOPLEFT", self.sub, "BOTTOMLEFT", 0, -3)
            self.petLine:SetText(pl)
            petShown = true
        end
    else
        self.title:SetText("")
        self.sub:SetText("")
    end
    self.petLine:SetShown(petShown)

    -- The list starts under the heading.
    local top = 46 + 32 + 8 + chipsH + 12 + 18 + 18 + (petShown and 16 or 0) + 8
    local scroll = self.scroll
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", f.content, "TOPLEFT", PAD, -top)
    scroll:SetPoint("BOTTOMRIGHT", f.content, "BOTTOMRIGHT", -PAD, 40)

    local rows = res and res.rows or {}
    local width = (WIDTH - PAD * 2) - 12
    for i, r in ipairs(rows) do
        local row = makeRow(self, i)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", scroll.content, "TOPLEFT", 0, -(i - 1) * (ROW_H + 2))
        row:SetWidth(width)
        row.icon:SetTexture(iconOf(r.id))
        local a, b = SF.RowText(r, res.item)
        row.top:SetText(a)
        row.bottom:SetText(b)
        row.dist:SetText(distText(r))
        row.show.fgRow = r
        row.fgRowData = r
        row.show:SetEnabledState(r.map ~= nil and r.x ~= nil)
        row:Show()
    end
    for i = #rows + 1, #self.rows do self.rows[i]:Hide() end
    scroll:UpdateHeight(math.max(1, #rows * (ROW_H + 2)))
    self.shownRows = rows

    self.empty:ClearAllPoints()
    self.empty:SetPoint("TOP", scroll, "TOP", 0, -30)
    self.empty:SetShown(res ~= nil and #rows == 0)
    self.start:ClearAllPoints()
    self.start:SetPoint("TOP", scroll, "TOP", 0, -30)
    self.start:SetShown(res == nil)
    self.count:SetText(SF.CountText())
end

local refreshQueued = false
function SF:RefreshSoon()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.3, function()
        refreshQueued = false
        if SF.frame and SF.frame:IsShown() then SF:Refresh() end
    end)
end

--- Pick something: { kind = "item", id } or { kind = "cat", key }.
function SF:Select(sel)
    SF.selected = sel
    self:HideList()
    if sel and sel.kind == "item" and self.box then
        SF.quiet = true
        self.box:SetText(S.ItemName(sel.id) or "")
        SF.quiet = false
    elseif sel and sel.kind == "cat" and self.box then
        SF.quiet = true
        self.box:SetText("")
        SF.quiet = false
    end
    if sel and sel.kind == "cat" and (sel.key == "pet" or sel.key:match("^diet:")) then
        -- Ask your pet now, so the list is as full as it can be.
        pcall(S.Learn)
    end
    self:Refresh()
end

------------------------------------------------------------------ Suggestions

function SF:BuildList()
    local f = self.frame
    local list = F.NewFrame("Frame", nil, f)
    list:SetFrameLevel((f:GetFrameLevel() or 1) + 40)
    list:EnableMouse(true)
    M:CreatePanel(list, "menu")
    list.rowH = M:IsBlizzard() and 22 or 26
    list.rows = {}
    list:Hide()
    self.list = list
    self.suggestions = {}
    self.sel = 0
    self.moved = false
end

local function listRow(list, i)
    local row = list.rows[i]
    if row then return row end
    row = F.NewFrame("Button", nil, list)
    row:SetHeight(list.rowH)
    row:SetPoint("TOPLEFT", list, "TOPLEFT", 4, -4 - (i - 1) * list.rowH)
    row:SetPoint("TOPRIGHT", list, "TOPRIGHT", -4, -4 - (i - 1) * list.rowH)
    row:RegisterForClicks("LeftButtonUp")
    row.hl = row:CreateTexture(nil, "BACKGROUND")
    row.hl:SetAllPoints(row)
    row.hl:SetTexture(M.texture.blank)
    row.hl:SetVertexColor(unpackColor(M.color.blueSoft))
    M:RowHighlight(row.hl)
    row.hl:Hide()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(list.rowH - 6, list.rowH - 6)
    row.icon:SetPoint("LEFT", row, "LEFT", 5, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.meta = M:Label(row, "", "mono", 10, M.color.textFaint)
    row.meta:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.text = M:Label(row, "", "body", 12, M.color.text)
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.text:SetPoint("RIGHT", row.meta, "LEFT", -6, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row:SetScript("OnEnter", function(r)
        SF:Highlight(r.index, true)
        if r.id and GameTooltip.SetItemByID then
            GameTooltip:SetOwner(list, "ANCHOR_NONE")
            GameTooltip:ClearAllPoints()
            GameTooltip:SetPoint("TOPLEFT", list, "TOPRIGHT", 4, 0)
            pcall(GameTooltip.SetItemByID, GameTooltip, r.id)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnClick", function(r) SF:Pick(r.index) end)
    list.rows[i] = row
    return row
end

function SF:HideList()
    local list = self.list
    if list and list:IsShown() then list:Hide() end
end

function SF:Highlight(i, byPlayer)
    self.sel = i or 0
    if byPlayer then self.moved = true end
    for j, row in ipairs(self.list and self.list.rows or {}) do
        row.hl:SetShown(j == self.sel and row:IsShown())
    end
end

function SF:ShowList()
    local list = self.list
    local res = self.suggestions
    if #res == 0 then self:HideList() return end
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", self.box, "BOTTOMLEFT", 0, -2)
    list:SetPoint("TOPRIGHT", self.box, "BOTTOMRIGHT", 0, -2)
    list:SetHeight(#res * list.rowH + 8)
    for i = 1, math.max(#res, #list.rows) do
        local r = res[i]
        if r then
            local row = listRow(list, i)
            row.index, row.id = i, r.id
            if r.kind == "item" then
                row.icon:SetTexture(iconOf(r.id))
                local q = M.quality[qualityOf(r.id)] or M.quality[1]
                row.text:SetTextColor(unpackColor(q))
            else
                row.icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_10")
                row.text:SetTextColor(unpackColor(M.color.accent))
            end
            row.text:SetText(r.name)
            row.meta:SetText(r.meta or "")
            row:Show()
        elseif list.rows[i] then
            list.rows[i]:Hide()
            list.rows[i].id = nil
        end
    end
    list:Show()
    self:Highlight(math.min(math.max(self.sel, 1), #res))
end

--- The text changed under the player's fingers.
function SF:Typed(text)
    self.moved = false
    -- A pasted or Shift-clicked item link picks that item.
    local linked = type(text) == "string" and tonumber(text:match("|Hitem:(%d+)"))
    if linked then
        self:Select({ kind = "item", id = linked })
        return
    end
    self.suggestions = SF.Suggest(text)
    self.sel = #self.suggestions > 0 and 1 or 0
    if #self.suggestions == 0 then self:HideList() else self:ShowList() end
end

--- Arrow keys move the highlight.
function SF:Arrow(key)
    local n = #self.suggestions
    if not (self.list and self.list:IsShown()) or n == 0 then return end
    if key == "DOWN" then
        self:Highlight(self.sel >= n and 1 or self.sel + 1, true)
    elseif key == "UP" then
        self:Highlight(self.sel <= 1 and n or self.sel - 1, true)
    end
end

--- Pick suggestion `i`.
function SF:Pick(i)
    local r = self.suggestions[i]
    if not r then return end
    if r.kind == "item" then self:Select({ kind = "item", id = r.id })
    else self:Select({ kind = "cat", key = r.key }) end
end

--- Enter / Tab: the highlighted suggestion (the top one by default).
function SF:Choose()
    if #self.suggestions == 0 then return end
    self:Pick(self.sel > 0 and self.sel or 1)
    if self.box and self.box.editBox then self.box.editBox:ClearFocus() end
end

------------------------------------------------------------------ Open / close

--- Open it; `text` starts a search (as typed).
function SF:Open(text)
    local f = self:Build()
    f:Show()
    local d = db()
    if not (d and d.shopFinderNotice) then self.intro:Show() else self.intro:Hide() end
    if type(text) == "string" and text ~= "" then
        self.box:SetText(text)
        self:Typed(text)
    end
    self:Refresh()
    -- Ask your pet what it eats while the window is up.
    if S.LearnSoon then S.LearnSoon(0.5) end
end

function SF:Hide()
    if self.frame then self.frame:Hide() end
    self:HideList()
end

function SF:IsShown() return self.frame ~= nil and self.frame:IsShown() end

function SF:Toggle()
    if self:IsShown() then self:Hide() else self:Open() end
end

function SF.OpenSettings()
    if not F.Settings then return end
    F.Settings:Create()
    F.Settings:Show("core", "autoQuest")
end

--- /forge shops [text] and /ffshop [text]: "status" prints the counts.
function SF.Slash(arg)
    arg = (arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if string.lower(arg) == "status" then
        for _, line in ipairs(S.StatusLines()) do F.Print(line) end
        return true
    end
    SF:Open(arg)
    return true
end

SLASH_FOREVERFORGESHOP1 = "/ffshop"
SLASH_FOREVERFORGESHOP2 = "/wheretobuy"
SlashCmdList["FOREVERFORGESHOP"] = function(msg) SF.Slash(msg) end

---------------------------------------------------------- A key for the window

-- Walord 11-16: Alt-V by default (Shift-V is Blizzard's friendly
-- nameplates), unless the game already has something on Alt-V. Any key can
-- be picked in Core » Automations » Where to buy; a key already in use asks
-- first (OK / Cancel) and is only taken while it's set here - an override
-- binding, so the game's own binding comes back the moment ours is cleared
-- or moved (UI/AltsFind.lua, "A key for the window"). Also in Blizzard's
-- Key Bindings » AddOns » ForeverForge. Saved account-wide
-- (ForeverForgeDB.shopFinderKey: nil = the default, "" = no key).

SF.KEY_DEFAULT = "ALT-V"
local KEY_BUTTON = "ForeverForgeShopFinderKey"
local keyOwner = CreateFrame("Frame")
local keyButton = CreateFrame("Button", KEY_BUTTON, UIParent)
keyButton:SetScript("OnClick", function() SF:Toggle() end)
local OURS = "CLICK " .. KEY_BUTTON .. ":LeftButton"
local BINDING = "FOREVERFORGE_SHOPFINDER"
local appliedKey, keyPending = false, false

BINDING_NAME_FOREVERFORGE_SHOPFINDER = "Where to buy (shop finder)"

local function ours(action) return action == OURS or action == BINDING end

function SF.KeyText(combo)
    if not combo or combo == "" then return "Not set" end
    return (GetBindingText and GetBindingText(combo)) or combo
end

local function bindingName(action)
    if type(action) ~= "string" or action == "" then return nil end
    local button = action:match("^CLICK ([^:]+)")
    if button then return "another addon's button (" .. button .. ")" end
    return _G["BINDING_NAME_" .. action] or action
end

--- The key that opens the window now, or nil.
function SF.WindowKey()
    local d = db()
    local k = d and d.shopFinderKey
    if k == "" then return nil end
    if k then return k end
    -- The default only while the game has nothing else on it.
    local was = GetBindingAction and GetBindingAction(SF.KEY_DEFAULT)
    if was and was ~= "" and not ours(was) then return nil end
    return SF.KEY_DEFAULT
end

--- Bind it (out of combat; waits for the fight to end).
function SF.ApplyKey()
    if InCombatLockdown and InCombatLockdown() then keyPending = true return end
    keyPending = false
    local want = SF.WindowKey()
    if want == appliedKey then return end
    if ClearOverrideBindings then ClearOverrideBindings(keyOwner) end
    if want and SetOverrideBindingClick then SetOverrideBindingClick(keyOwner, false, want, KEY_BUTTON) end
    appliedKey = want
end

--- Pick a key: combo, or "" for none. A key the game uses for something
--- else asks first; onDone(true) once it's set.
function SF.SetWindowKey(combo, onDone)
    local d = db()
    if not d then return end
    local function set()
        d.shopFinderKey = combo
        SF.ApplyKey()
        if onDone then onDone(true) end
    end
    if combo == "" or combo == SF.WindowKey() then set() return end
    local was = GetBindingAction and GetBindingAction(combo, true)
    if was and was ~= "" and not ours(was) then
        local text = SF.KeyText(combo)
        local q = string.format("%s is already used for:\n%s\n\nUse %s for Where to buy instead?", text, bindingName(was), text)
            .. "\n\n" .. M.ccRole("textDim") .. "While it's set here, " .. text .. " won't do that. Pick another key or clear this one and it works again.|r"
        if W.Confirm then
            W:Confirm(q, set, function() if onDone then onDone(false) end end, { title = "Key already in use", yesText = "OK" })
        end
        return
    end
    set()
end

local capture
--- Wait for a key (Escape cancels), then SF.SetWindowKey.
function SF.CaptureKey(onDone)
    if not capture then
        capture = CreateFrame("Frame", nil, UIParent)
        capture:SetAllPoints(UIParent)
        capture:SetFrameStrata("FULLSCREEN_DIALOG")
        capture:EnableMouse(true)
        capture:EnableKeyboard(true)
        capture.bg = capture:CreateTexture(nil, "BACKGROUND")
        capture.bg:SetAllPoints()
        capture.bg:SetColorTexture(0, 0, 0, 0.45)
        capture.text = capture:CreateFontString(nil, "OVERLAY")
        if M.ApplyFont then M:ApplyFont(capture.text, "display", 20, "OUTLINE") else capture.text:SetFontObject("GameFontNormalLarge") end
        capture.text:SetPoint("CENTER")
        capture.text:SetText("Press the key for Where to buy\n(Shift, Ctrl or Alt with it is fine. Escape cancels)")
        local MODS = { LSHIFT = 1, RSHIFT = 1, LCTRL = 1, RCTRL = 1, LALT = 1, RALT = 1, LMETA = 1, RMETA = 1 }
        capture:SetScript("OnKeyDown", function(self, key)
            if MODS[key] then return end
            self:Hide()
            if key == "ESCAPE" then return end
            local combo = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
                .. (IsShiftKeyDown() and "SHIFT-" or "") .. key
            SF.SetWindowKey(combo, self.onDone)
        end)
        capture:SetScript("OnMouseDown", function(self, button)
            local map = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }
            self:Hide()
            if map[button] then SF.SetWindowKey(map[button], self.onDone) end
        end)
    end
    capture.onDone = onDone
    capture:Show()
end

local keyEv = CreateFrame("Frame")
F.RegisterEvents(keyEv, "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "UPDATE_BINDINGS")
keyEv:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" and not keyPending then return end
    pcall(SF.ApplyKey)
end)

------------------------------------------------------------------ Settings

--- The rows for Core » Automations » WHERE TO BUY.
function SF.SchemaOptions()
    return {
        F.Options.Header("WHERE TO BUY", { key = "shops.head",
            keywords = "where to buy vendor vendors shop shops finder merchant sells sold pet food meat arrows bullets" }),
        {
            key = "shops.open", type = "action", text = "OPEN WHERE TO BUY", variant = "primary", width = 190,
            name = "Where to buy: vendor & shop finder",
            desc = "Find the vendors and shops that sell something, nearest first, with the price, limited stock, the zone and how far - and SHOW ME puts Blizzard's map pin and tracking arrow on one. Type part of a name, or pick Arrows, Bullets, Food, Drink, Pet food or a pet diet (Meat, Fish...). Only WoW Forever's own vendors: the lists are gathered by ForeverForge players, so they fill in as the community opens vendors - open any vendor you find to help. Also Alt-V, /forge shops or /ffshop.",
            keywords = "where to buy vendor vendors shop shops finder find merchant merchants sells sold buy purchase nearest pet food meat fish bread cheese fruit fungus arrows bullets ammo ammunition food drink water map pin",
            onClick = function() SF:Open() end,
        },
        {
            key = "shops.key", type = "custom",
            name = "Key for Where to buy",
            desc = "Opens the Where to buy window (press again to close). Alt-V unless the game already uses Alt-V. Click to pick any key; a key already in use asks first, and gets its old job back when you clear or change this one. Also in Blizzard's Key Bindings \194\187 AddOns \194\187 ForeverForge.",
            keywords = "where to buy vendor shop finder key keybind binding shortcut hotkey alt v open",
            build = function(row)
                local box = F.NewFrame("Frame", nil, row)
                box:SetSize(250, 28)
                local refresh = function()
                    if F.Settings and F.Settings.BuildPane then F.Settings:BuildPane(true) end
                end
                local pick = W:Button(box, SF.KeyText(SF.WindowKey()), "ghost", 150, 28)
                pick:SetPoint("LEFT", box, "LEFT", 0, 0)
                pick:SetScript("OnClick", function() SF.CaptureKey(refresh) end)
                W.AttachTooltip(pick, "Pick a key", "Click, then press the key you want (Shift, Ctrl or Alt with it is fine).")
                local clear = W:Button(box, "CLEAR", "ghost", 90, 28)
                clear:SetPoint("LEFT", pick, "RIGHT", 8, 0)
                clear:SetScript("OnClick", function() SF.SetWindowKey("", refresh) end)
                W.AttachTooltip(clear, "No key", "Where to buy opens from here, /forge shops or the minimap button's right-click menu only.")
                return box
            end,
        },
        {
            key = "shops.share", type = "toggle", default = false,
            name = "Share vendors with other ForeverForge users",
            desc = "The vendors you open go to other ForeverForge users, and theirs come to you - that's how the lists fill in. Only what a vendor sells, its prices, where it stands and when it was seen are sent, as hidden addon messages - nothing shows in chat, and nothing about you or your characters. Everyone on your ruleset and faction shares the list. A newer visit to a vendor replaces an older one. Off: you keep only the vendors your own characters open.",
            keywords = "share sharing vendors shops network other users players community send receive hidden addon messages",
        },
        {
            key = "itemtip.shopLine", type = "toggle", default = true,
            name = "\"Sold by\" line in item tooltips",
            desc = "Items a known vendor sells get a line at the bottom of their tooltip: \"Sold by Brog Hamfist, Elwynn Forest (25c)\", or \"Sold by 3 shops - nearest ...\". With your own item tooltip on (Core \194\187 Item tooltip), add the \"Where to buy\" row there instead.",
            keywords = "sold by tooltip line item vendor shop where to buy price nearest",
        },
    }
end
