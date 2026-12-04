--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/SellHold.lua

    SELL OR HOLD (Gigglestomp, 10-18 and 10-27: Midas "across all
    characters/banks tells you what to Sell vs Hold"). One list of what you
    and your other characters carry - bags and bank, as core last read
    them - with the advice for each item and what it's worth:

        Post on AH   sell it now
        Hold         today's price is low, it usually sells higher
        Vendor       a vendor pays more than the auction house would
        Disenchant   worth more as dust (when you or an enchanter alt can)

    Prices from your scans (Market:Evaluate - the same advice as the
    tooltip). Items with no auction price and soulbound gear are left out.
    The SELL / HOLD header button on the auction window, or /ffah sellhold.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so
local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W, Kit = F.Media, F.Widgets, A.Kit

local SH = {}
A.SellHold = SH

local WIDTH, HEIGHT, PAD, ROW_H = 560, 420, 14, 18
local FILTERS = { { "all", "All" }, { "ah", "Post" }, { "hold", "Hold" }, { "vendor", "Vendor" }, { "disenchant", "Disenchant" } }
local LABEL = { ah = "Post on AH", hold = "Hold", vendor = "Vendor", disenchant = "Disenchant", altde = "DE on alt", check = "Check the AH" }
local ROLE = { ah = "green", hold = "blue", vendor = "textDim", disenchant = "accent", altde = "accent", check = "amber" }

------------------------------------------------------------------- Data

--- What everyone carries: { [itemID] = { n, who = { name = count } } }.
local function holdings()
    local out = {}
    local inv = type(ForeverForgeDB) == "table" and ForeverForgeDB.inventory
    if type(inv) ~= "table" then return out end
    local AL = F.Alts
    local keys = {}
    if AL and AL.List then
        local ok, rows = pcall(AL.List, AL, { faction = "mine", includeMe = true })
        if ok and type(rows) == "table" then
            for _, r in ipairs(rows) do if r.key then keys[#keys + 1] = { key = r.key, name = r.name } end end
        end
    end
    if #keys == 0 then keys[1] = { key = F.PlayerKey(), name = UnitName and UnitName("player") or "You" } end
    for _, k in ipairs(keys) do
        local rec = inv[k.key]
        if type(rec) == "table" then
            local name = (AL and AL.Name) and select(2, pcall(AL.Name, AL, k.key, { plain = true })) or k.name or k.key
            if type(name) ~= "string" then name = tostring(k.name or k.key) end
            for _, part in ipairs({ "bags", "bank" }) do
                local t = rec[part]
                if type(t) == "table" then
                    for id, n in pairs(t) do
                        if type(id) == "number" and type(n) == "number" and n > 0 then
                            local e = out[id]
                            if not e then e = { n = 0, who = {} }; out[id] = e end
                            e.n = e.n + n
                            e.who[name] = (e.who[name] or 0) + n
                        end
                    end
                end
            end
        end
    end
    return out
end

local function bound(itemID)
    local ok, bind = pcall(function() return select(14, F.API.GetItemInfo(itemID)) end)
    return ok and bind == 1   -- binds when picked up
end

--- The advice for everything you carry, most valuable first:
--- { { itemID, name, n, who, best, each, total, hold }, ... }.
function SH.Rows()
    local Mk = A.Market
    local rows = {}
    -- Disenchanting counts as on the tooltip (Parzival 11-17: it was always
    -- off here, so the Disenchant filter stayed empty): when this character
    -- can, or else when an enchanter alt can (Market.AltDisenchanter).
    local canDE = Mk.CanDisenchant and Mk.CanDisenchant() or false
    for id, h in pairs(holdings()) do
        local entry = Mk:Get(tostring(id))
        if type(entry) == "table" and (entry.low or entry.rate) and not bound(id) then
            local altDE = not canDE and Mk.AltDisenchanter and Mk.AltDisenchanter(id) or nil
            local ok, v = pcall(Mk.Evaluate, Mk, id, nil, true, canDE, nil, nil, altDE)
            if ok and type(v) == "table" and v.best and v.bestValue and v.bestValue > 0 then
                local ok2, name = pcall(function() return F.API.GetItemInfo(id) end)
                local row = { itemID = id, name = (ok2 and name) or ("item " .. id), n = h.n, who = h.who,
                    best = v.best, each = v.bestValue, total = v.bestValue * h.n, hold = v.hold,
                    closeAH = v.best == "vendor" and v.closeAH or nil, deAlt = v.deAlt }
                -- Your open quests need it (westor3 11-26): Hold, saying which.
                local P = A.Post
                local keep, quests = 0, nil
                if P and P.QuestKeep then keep, quests = P.QuestKeep(id) end
                if keep > 0 then
                    row.best = "hold"
                    row.quest = P.QuestKeepText(quests)
                end
                rows[#rows + 1] = row
            end
        end
    end
    table.sort(rows, function(a, b) return a.total > b.total end)
    return rows
end

------------------------------------------------------------------- Window

local function whoText(who)
    local parts = {}
    for name, n in pairs(who) do parts[#parts + 1] = name .. " " .. n end
    table.sort(parts)
    return table.concat(parts, ", ")
end

function SH:Build()
    if self.frame then return self.frame end
    local f = W:Window({
        name = "ForeverForgeAuctionSellHold", width = WIDTH, height = HEIGHT, strata = "DIALOG",
        title = A.BLIZZ and "Sell or hold" or "SELL OR HOLD",
        getPos = function() return A.CharDB().sellHoldPos end,
        setPos = function(pos) A.CharDB().sellHoldPos = pos and { x = pos.x, y = pos.y } or nil end,
        posFormat = "center", escClose = true,
    })
    local top = f:ContentTop() + 4
    self.filter = "all"
    local x = PAD
    self.tabs = {}
    for _, fl in ipairs(FILTERS) do
        local b = W:Button(f, string.upper(fl[2]), "ghost", 84, 22)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", x, -top)
        b:SetScript("OnClick", function() self.filter = fl[1]; self.offset = 0; self:Refresh() end)
        self.tabs[fl[1]] = b
        x = x + 90
    end
    local head = M:Label(f, "", "body", 11, M.color.textDim)
    head:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(top + 30))
    head:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
    head:SetJustifyH("LEFT")
    self.head = head
    self.lines = {}
    self.rowsShown = math.floor((HEIGHT - top - 70) / ROW_H)
    for i = 1, self.rowsShown do
        local l = F.NewFrame("Frame", nil, f)
        l:SetHeight(ROW_H)
        l:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6 - (i - 1) * ROW_H)
        l:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
        l.left = M:Label(l, "", "body", 12, M.color.text)
        l.left:SetPoint("LEFT", l, "LEFT", 0, 0)
        l.left:SetPoint("RIGHT", l, "RIGHT", -170, 0)
        l.left:SetJustifyH("LEFT")
        l.left:SetWordWrap(false)
        l.right = M:Label(l, "", "mono", 11, M.color.text)
        l.right:SetPoint("RIGHT", l, "RIGHT", 0, 0)
        l.right:SetJustifyH("RIGHT")
        l:EnableMouse(true)
        l:SetScript("OnEnter", function(self2)
            local r = self2.row
            if not r then return end
            GameTooltip:SetOwner(self2, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetItemByID, GameTooltip, r.itemID)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Who has it: " .. whoText(r.who), 1, 1, 1, true)
            GameTooltip:Show()
        end)
        l:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.lines[i] = l
    end
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        self.offset = math.max(0, (self.offset or 0) - delta * 3)
        self:Refresh(true)
    end)
    self.frame = f
    return f
end

function SH:Refresh(keep)
    if not keep or not self.rows then self.rows = SH.Rows() end
    local shown, sum, count = {}, 0, {}
    for _, r in ipairs(self.rows) do
        local cat = (r.best == "altde") and "disenchant" or r.best
        count[cat] = (count[cat] or 0) + 1
        if self.filter == "all" or self.filter == cat then
            shown[#shown + 1] = r
            sum = sum + r.total
        end
    end
    for k, b in pairs(self.tabs) do
        local n = k == "all" and #self.rows or (count[k] or 0)
        local label = ({ all = "ALL", ah = "POST", hold = "HOLD", vendor = "VENDOR", disenchant = "DE" })[k]
        b:SetText(label .. " " .. n)
    end
    self.offset = math.max(0, math.min(self.offset or 0, #shown - self.rowsShown))
    self.head:SetText(#shown == 0 and "Nothing here - scan the auction house, and log in on your alts so their bags are read."
        or string.format("%d items, worth %s together - you and your alts' bags and bank (as last read). Scroll for more.", #shown, A.MoneyPlain(sum)))
    for i, l in ipairs(self.lines) do
        local r = shown[(self.offset or 0) + i]
        l.row = r
        if r then
            l.left:SetText(string.format("%s%s|r  %s%d|r", A.ccRole(ROLE[r.best] or "text"), LABEL[r.best] or r.best,
                A.ccRole("text") .. (r.name or "?") .. "  " .. A.ccRole("textDim") .. "x", r.n))
            local extra = (r.best == "hold" and r.hold) and (A.ccRole("textDim") .. " (usually " .. A.MoneyPlain(r.hold.usual) .. ")|r") or ""
            if r.quest then extra = A.ccRole("amber") .. " (" .. r.quest .. ")|r" end
            -- Vendor, but the AH is close (Parzival 11-17): what one would bring there.
            if r.best == "vendor" and r.closeAH then extra = A.ccRole("textDim") .. " (AH ~" .. A.MoneyPlain(r.closeAH) .. ")|r" end
            l.right:SetText(A.MoneyPlain(r.total) .. extra)
            l:Show()
        else
            l:Hide()
        end
    end
end

function SH:Show()
    self:Build()
    self.offset = 0
    self:Refresh()
    self.frame:Show()
end

-- The SELL / HOLD button beside the auction window's others.
local hooked
hooksecurefunc(A.Window, "Build", function()
    local f = A.Window.frame
    if hooked or not (f and f.AddHeaderButton) then return end
    hooked = true
    f:AddHeaderButton("SELL / HOLD", 100, function() SH:Show() end, "Sell or hold",
        "Everything you and your other characters carry that the auction house has a price for, with what to do with each - post it, hold it (it usually sells higher), vendor it or disenchant it - and what it's worth. Bags and bank as last read on each character.")
end)
