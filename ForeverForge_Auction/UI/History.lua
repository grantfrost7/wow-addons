--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/History.lua

    PRICE HISTORY (Gigglestomp 11-11: "min/avg/max cost of the item and
    quantity over like 2 weeks ... a graph"; user_m7uims 11-12: intraday
    for commodities). HISTORY on Browse's buy bar opens it for the item
    picked there. Two charts:

      Last 14 days   each day's going rate as a bar from its lowest to its
                     highest, a line through the day's average, faint bars
                     at the bottom for how many were listed, the vendor
                     price as a floor line, and dots where YOU sold one
                     (your Sold list, this character).
      Time of day    cloth, ore and other stackables: their typical lowest
                     price for each hour of the day (local time) over about
                     two weeks, the cheapest and dearest hours marked - when
                     to buy and when to sell.

    From your full scans, browsing and shared prices (Market:History,
    Market:HourProfile); it fills in as you scan. Nothing here buys.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so
local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W, Kit = F.Media, F.Widgets, A.Kit

local H = {}
A.History = H

local WIDTH, PAD = 560, 16
local DAY_H, HOUR_H = 170, 90
local DAYS = 14

local function money(c) return A.MoneyPlain and A.MoneyPlain(math.floor(c + 0.5)) or tostring(c) end
local function rgb(c) return c[1], c[2], c[3], c[4] or 1 end

------------------------------------------------------------------- Data

--- Everything the window shows for an item key: { days = Market:History,
--- hours = profile or nil, sales = { { day, unit } }, vendor = copper }.
function H.Data(key)
    local Mk = A.Market
    if not (Mk and key and key.itemID) then return nil end
    local pk = A.PriceKey(key.itemID, key.itemSuffix)
    local out = { days = Mk:History(pk), sales = {}, key = pk }
    local hours, nh = Mk:HourProfile(pk)
    if hours and nh >= 3 then out.hours = hours end
    local ok, vendor = pcall(function() return select(11, F.API.GetItemInfo(key.itemID)) end)
    out.vendor = ok and tonumber(vendor) or 0
    -- Your sales of it (Sold list, this character).
    local list = A.SoldView and A.SoldView.List and A.SoldView.List() or {}
    local today = Mk.Today and Mk.Today() or math.floor(time() / 86400)
    for _, s in ipairs(list) do
        if s.itemID == key.itemID and s.unit and s.at then
            local d = math.floor(s.at / 86400)
            if d > today - DAYS then out.sales[#out.sales + 1] = { day = d, unit = s.unit, qty = s.qty } end
        end
    end
    return out
end

--- The cheapest and dearest hours of a profile: hour, price each.
function H.Extremes(hours)
    local lo, hi
    for hr = 0, 23 do
        local v = hours and hours[hr]
        if v then
            if not lo or v < hours[lo] then lo = hr end
            if not hi or v > hours[hi] then hi = hr end
        end
    end
    return lo, hi
end

------------------------------------------------------------------ Drawing

-- Pools: textures and lines are reused between items.
local function pool(parent, make)
    return { parent = parent, make = make, items = {}, used = 0 }
end
local function take(p)
    p.used = p.used + 1
    local o = p.items[p.used]
    if not o then o = p.make(p.parent); p.items[p.used] = o end
    o:Show()
    return o
end
local function release(p)
    for i = 1, #p.items do p.items[i]:Hide() end
    p.used = 0
end

local function newTex(parent) local t = parent:CreateTexture(nil, "ARTWORK"); t:SetTexture(M.texture.blank); return t end
local function newLine(parent)
    if parent.CreateLine then
        local ok, l = pcall(parent.CreateLine, parent, nil, "OVERLAY")
        if ok and l and l.SetThickness then
            l:SetTexture(M.texture.blank)
            l:SetThickness(2)
            return l
        end
    end
    return newTex(parent)   -- no lines on this client: tiny squares instead
end
local function newLabel(parent) return M:Label(parent, "", "mono", 9, M.color.textDim) end

-- A chart area: { frame, w, h, tex, lines, labels }.
local function chart(parent, h)
    local f = F.NewFrame("Frame", nil, parent)
    f:SetHeight(h)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture(M.texture.blank)
    bg:SetAllPoints(f)
    bg:SetVertexColor(rgb(M.color.inset or { 0, 0, 0, 0.4 }))
    return { frame = f, h = h, tex = pool(f, newTex), lines = pool(f, newLine), labels = pool(f, newLabel) }
end
local function clear(c) release(c.tex); release(c.lines); release(c.labels) end

local function rect(c, x, y, w, h, color)
    local t = take(c.tex)
    t:ClearAllPoints()
    t:SetPoint("BOTTOMLEFT", c.frame, "BOTTOMLEFT", x, y)
    t:SetSize(math.max(1, w), math.max(1, h))
    t:SetVertexColor(rgb(color))
    return t
end
local function line(c, x1, y1, x2, y2, color)
    local l = take(c.lines)
    if l.SetStartPoint then
        l:SetStartPoint("BOTTOMLEFT", c.frame, x1, y1)
        l:SetEndPoint("BOTTOMLEFT", c.frame, x2, y2)
        l:SetVertexColor(rgb(color))
    else
        l:ClearAllPoints()
        l:SetPoint("CENTER", c.frame, "BOTTOMLEFT", x2, y2)
        l:SetSize(3, 3)
        l:SetVertexColor(rgb(color))
    end
end
local function label(c, text, point, x, y, color)
    local fs = take(c.labels)
    fs:ClearAllPoints()
    fs:SetPoint(point, c.frame, "BOTTOMLEFT", x, y)
    fs:SetText(text)
    fs:SetTextColor(rgb(color or M.color.textDim))
    return fs
end

local BAND = { 0.31, 0.84, 0.82, 0.45 }
local AVG = { 0.31, 0.84, 0.82, 1 }
local QTY = { 1, 1, 1, 0.10 }
local VENDOR = { 0.91, 0.71, 0.29, 0.8 }
local SALE = { 0.37, 0.81, 0.56, 1 }
local LOWH = { 0.37, 0.81, 0.56, 0.9 }
local HIGHH = { 0.88, 0.42, 0.48, 0.9 }
local HOURBAR = { 0.43, 0.71, 0.91, 0.55 }

--- The 14-day chart. Returns false when there's nothing to draw.
function H.DrawDays(c, data, width)
    clear(c)
    local days = data.days or {}
    if #days == 0 then
        label(c, "No prices yet - scan the auction house (it fills in as you do).", "LEFT", 10, c.h / 2)
        return false
    end
    local today = A.Market.Today and A.Market.Today() or math.floor(time() / 86400)
    local first = today - DAYS + 1
    local top, maxQty = 0, 0
    for _, d in ipairs(days) do
        top = math.max(top, d.hi)
        if d.qty then maxQty = math.max(maxQty, d.qty) end
    end
    for _, s in ipairs(data.sales) do top = math.max(top, s.unit) end
    if data.vendor and data.vendor > 0 and data.vendor < top * 3 then top = math.max(top, data.vendor) end
    top = top * 1.12
    if top <= 0 then return false end
    local left, right, bottom = 56, 8, 18
    local pw, ph = width - left - right, c.h - bottom - 8
    local slot = pw / DAYS
    local function X(day) return left + (day - first + 0.5) * slot end
    local function Y(p) return bottom + (p / top) * ph end
    -- Axis: three price lines.
    for i = 0, 2 do
        local p = top / 1.12 * i / 2
        rect(c, left, Y(p), pw, 1, { 1, 1, 1, 0.06 })
        label(c, money(p), "RIGHT", left - 4, Y(p))
    end
    -- Quantity listed, faint, under everything.
    if maxQty > 0 then
        for _, d in ipairs(days) do
            if d.qty then rect(c, X(d.day) - slot * 0.35, bottom, slot * 0.7, (d.qty / maxQty) * ph * 0.35, QTY) end
        end
    end
    -- Vendor floor.
    if data.vendor and data.vendor > 0 and data.vendor <= top then
        rect(c, left, Y(data.vendor), pw, 1, VENDOR)
        label(c, "vendor", "BOTTOMRIGHT", left + pw, Y(data.vendor) + 1, VENDOR)
    end
    -- Low-high band and the average line.
    local px, py
    for _, d in ipairs(days) do
        local x = X(d.day)
        rect(c, x - slot * 0.18, Y(d.lo), slot * 0.36, math.max(2, Y(d.hi) - Y(d.lo)), BAND)
        local y = Y(d.avg)
        if px then line(c, px, py, x, y, AVG) end
        rect(c, x - 2, y - 2, 4, 4, AVG)
        px, py = x, y
    end
    -- Your sales.
    for _, s in ipairs(data.sales) do
        rect(c, X(s.day) - 3, Y(s.unit) - 3, 6, 6, SALE)
    end
    -- Day labels: first, middle, today.
    for _, d in ipairs({ first, first + 7, today }) do
        local t = date("%b %d", d * 86400 + 43200)
        label(c, d == today and "today" or t, "TOP", X(d), bottom - 3)
    end
    return true
end

--- The time-of-day chart (stackables). Returns false when there's nothing.
function H.DrawHours(c, data, width)
    clear(c)
    local hours = data.hours
    if not hours then
        label(c, "Time of day: cloth, ore and other stackables, after a few scans at different hours.", "LEFT", 10, c.h / 2)
        return false
    end
    local top = 0
    for hr = 0, 23 do if hours[hr] then top = math.max(top, hours[hr]) end end
    if top <= 0 then return false end
    top = top * 1.1
    local left, right, bottom = 56, 8, 16
    local pw, ph = width - left - right, c.h - bottom - 6
    local slot = pw / 24
    local lo, hi = H.Extremes(hours)
    local nowH = tonumber(date("%H")) or 0
    for hr = 0, 23 do
        local v = hours[hr]
        if v then
            local color = (hr == lo and LOWH) or (hr == hi and HIGHH) or HOURBAR
            rect(c, left + hr * slot + 1, bottom, slot - 2, (v / top) * ph, color)
        end
        if hr % 6 == 0 then label(c, string.format("%02d:00", hr), "TOP", left + hr * slot + slot / 2, bottom - 2) end
    end
    rect(c, left + nowH * slot, bottom, 1, ph, { 1, 1, 1, 0.5 })
    label(c, money(top / 1.1), "RIGHT", left - 4, bottom + ph / 1.1)
    return true
end

------------------------------------------------------------------- Window

function H:Build()
    if self.frame then return self.frame end
    local f = W:Window({
        name = "ForeverForgeAuctionHistory",
        width = WIDTH, height = 120,
        strata = "DIALOG",
        title = A.BLIZZ and "Price history" or "PRICE HISTORY",
        getPos = function() return A.CharDB().historyPos end,
        setPos = function(pos) A.CharDB().historyPos = pos and { x = pos.x, y = pos.y } or nil end,
        posFormat = "center",
        escClose = true,
        scale = function() return A.Kit.ReadScale("window.scale") end,
    })
    local top = f:ContentTop() + 4
    local w = WIDTH - PAD * 2
    local name = M:Label(f, "", "body", 14, M.color.text)
    name:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -top)
    self.name = name
    local sub = M:Label(f, "", "body", 11, M.color.textDim)
    sub:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -4)
    sub:SetWidth(w)
    sub:SetJustifyH("LEFT")
    self.sub = sub

    local c1 = Kit.Caption(f, "LAST 14 DAYS", 9)
    c1:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -12)
    self.dayChart = chart(f, DAY_H)
    self.dayChart.frame:SetPoint("TOPLEFT", c1, "BOTTOMLEFT", 0, -4)
    self.dayChart.frame:SetWidth(w)
    local key1 = M:Label(f, "", "body", 10, M.color.textDim)
    key1:SetPoint("TOPLEFT", self.dayChart.frame, "BOTTOMLEFT", 0, -6)
    key1:SetText(M.ccRole("accent") .. "\226\150\160|r low-high and average   |cffe8b54a\226\148\128|r vendor   |cff5fcf8e\226\151\143|r your sales   |cffaaaaaa\226\150\145|r how many listed")
    self.key1 = key1

    local c2 = Kit.Caption(f, "TIME OF DAY (TYPICAL LOWEST PRICE)", 9)
    c2:SetPoint("TOPLEFT", key1, "BOTTOMLEFT", 0, -12)
    self.hourChart = chart(f, HOUR_H)
    self.hourChart.frame:SetPoint("TOPLEFT", c2, "BOTTOMLEFT", 0, -4)
    self.hourChart.frame:SetWidth(w)
    local key2 = M:Label(f, "", "body", 10, M.color.textDim)
    key2:SetPoint("TOPLEFT", self.hourChart.frame, "BOTTOMLEFT", 0, -6)
    key2:SetWidth(w)
    key2:SetJustifyH("LEFT")
    self.key2 = key2

    f:SetHeight(top + 14 + 16 + 12 + 12 + DAY_H + 22 + 12 + 12 + HOUR_H + 34 + PAD)
    self.width = w
    self.frame = f
    return f
end

--- Open (or refresh) the window for an item key.
function H:Show(key, name)
    if not (key and key.itemID) then return end
    self:Build()
    self.current = key
    local data = H.Data(key) or { days = {}, sales = {} }
    self.name:SetText(name or (A.KeyInfo(key) or {}).itemName or ("item " .. key.itemID))
    local u = A.Market:Usual(data.key or "", 2)
    local last = data.days[#data.days]
    local parts = {}
    if last then parts[#parts + 1] = "today " .. money(last.lo) .. " - " .. money(last.hi) end
    -- (2.8.11) The latest going rate, from all your prices: "(shared)" /
    -- "(3 days old)" when it is (Market:ShowRate).
    local gr, note = nil, nil
    if A.Market.ShowRate then gr, note = A.Market:ShowRate(data.key or "") end
    if gr then parts[#parts + 1] = "going rate " .. money(gr) .. (note or "") end
    if u then parts[#parts + 1] = "usual " .. money(u) end
    local rate = A.Market.SellRate and A.Market:SellRate(data.key or "", 2)
    if rate then parts[#parts + 1] = "sells " .. math.floor(rate * 100 + 0.5) .. "% a day" end
    if #data.sales > 0 then parts[#parts + 1] = #data.sales .. " of your sales" end
    self.sub:SetText(#parts > 0 and table.concat(parts, "   \194\183   ") or "No history yet.")
    H.DrawDays(self.dayChart, data, self.width)
    local any = H.DrawHours(self.hourChart, data, self.width)
    if any then
        local lo, hi = H.Extremes(data.hours)
        self.key2:SetText(string.format("|cff5fcf8eCheapest around %02d:00|r (%s)   |cffe06a7aDearest around %02d:00|r (%s)   - white line: now",
            lo, money(data.hours[lo]), hi, money(data.hours[hi])))
    else
        self.key2:SetText("")
    end
    self.frame:Show()
end

function H:Hide() if self.frame then self.frame:Hide() end end
A:On("CLOSED", function() H:Hide() end)
