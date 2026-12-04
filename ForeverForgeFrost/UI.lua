--[[---------------------------------------------------------------------------
    ForeverForge Frost - UI.lua

    The "DE Values" tab in ForeverForge Auction's window. An ARMOR / WEAPONS
    switch picks which table is shown: one row per required-level range
    (expected disenchant value after the AH cut, your undercut %, the sniper
    buyout it sets and which targets got it), with live material prices beside it.
-------------------------------------------------------------------------------]]

if not (ForeverForge and ForeverForgeAuction and ForeverForgeFrost and ForeverForgeAuction.Window) then return end

local F = ForeverForge
local A = ForeverForgeAuction
local Frost = ForeverForgeFrost
local M, W = F.Media, F.Widgets

local ROW_H = 30
local GOOD = { 0.35, 0.85, 0.45, 1 }
local WARN = { 1, 0.75, 0.25, 1 }
local BAD = { 1, 0.4, 0.4, 1 }
local WHITE = { 1, 1, 1, 1 }

local function label(parent, text, size, color, role)
    return M:Label(parent, text, role or "body", size or 12, color)
end

local function ago(at)
    if not at then return "never" end
    local s = time() - at
    if s < 60 then return "just now" end
    if s < 3600 then return math.floor(s / 60) .. " min ago" end
    if s < 86400 then return math.floor(s / 3600) .. " h ago" end
    return math.floor(s / 86400) .. " d ago"
end

local function money(copper)
    if not copper then return "-" end
    return A.Money(copper)
end

local KIND_WORD = { armor = "armor", weapon = "weapons", both = "armor + weapons (lower price)" }

-- Columns of the ranges table: header, x, width.
local COLS = {
    { "REQ LEVEL", 0, 75 },
    { "ITEM LEVEL", 75, 75 },
    { "DE VALUE", 150, 115 },
    { "UNDERCUT %", 265, 85 },
    { "SNIPER BUYOUT", 350, 115 },
    { "EST. PROFIT", 465, 115 },
    { "TARGETS", 580, 110 },
}
local TABLE_W = 690

local function build(parent)
    local v = { rows = {}, mats = {} }
    local function kindKey() return Frost.DB().view end
    local function rangeAt(i) return Frost.KIND[kindKey()].ranges[i] end

    -- Header ---------------------------------------------------------------
    v.title = label(parent, "", 14, nil, "display")
    v.title:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, -10)

    v.status = label(parent, "", 11, M.color.textDim)
    v.status:SetPoint("TOPLEFT", v.title, "BOTTOMLEFT", 0, -6)

    local switch = W:Segmented(parent, { { "armor", "ARMOR" }, { "weapon", "WEAPONS" } }, function(key)
        if Frost.DB().view ~= key then
            Frost.DB().view = key
            v:Refresh(true)
        end
    end, { height = 26 })
    switch:SetPoint("TOPLEFT", v.status, "BOTTOMLEFT", 0, -8)
    switch:SetValue(kindKey(), true)

    local rescan = W:Button(parent, "RESCAN MATS", "ghost", 120, 24)
    rescan:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -12, -8)
    rescan:SetScript("OnClick", function()
        if FrostScraper.IsScanning() then Frost.Say("a scan is already running.") return end
        FrostScraper.Scan()
    end)

    local apply = W:Button(parent, "APPLY TO SNIPER", "primary", 140, 24)
    apply:SetPoint("RIGHT", rescan, "LEFT", -8, 0)
    apply:SetScript("OnClick", function() Frost.Apply("manual") end)

    local auto = W:Toggle(parent, function(on)
        Frost.DB().autoApply = on and true or false
        if on then Frost.Apply("scan") end
    end)
    auto:SetPoint("TOPRIGHT", rescan, "BOTTOMRIGHT", 0, -6)
    auto:SetChecked(Frost.DB().autoApply, true)
    local autoL = label(parent, "Set sniper prices after every scan", 11)
    autoL:SetPoint("RIGHT", auto, "LEFT", -6, 0)

    -- Ranges table -------------------------------------------------------------
    local top = -100
    for _, c in ipairs(COLS) do
        local h = label(parent, c[1], 10, M.color.textDim, "display")
        h:SetPoint("TOPLEFT", parent, "TOPLEFT", 12 + c[2], top)
    end

    for i in ipairs(Frost.KIND.armor.ranges) do
        local y = top - 18 - (i - 1) * ROW_H
        local row = {}
        local function cell(col)
            local fs = label(parent, "", 12)
            fs:SetPoint("TOPLEFT", parent, "TOPLEFT", 12 + COLS[col][2], y - 6)
            fs:SetWidth(COLS[col][3] - 6)
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(false)
            return fs
        end
        row.span = cell(1)
        row.ilvl = cell(2)
        row.value = cell(3)
        row.box = W:EditBox(parent, { width = 60, height = 22, placeholder = tostring(Frost.DEFAULT_UNDERCUT),
            onChange = function(text)
                local range = rangeAt(i)
                if text == "" then
                    Frost.DB().undercut[range.key] = nil
                    Frost.Apply("undercut")
                elseif not Frost.SetUndercut(range, text) then
                    Frost.Say("undercut must be a number, e.g. 5")
                    v:Refresh(true)
                end
            end })
        row.box:SetPoint("TOPLEFT", parent, "TOPLEFT", 12 + COLS[4][2], y - 2)
        row.price = cell(5)
        row.profit = cell(6)
        row.targets = cell(7)
        -- Hover on the targets cell: which targets, and why any were skipped.
        local hit = F.NewFrame("Frame", nil, parent)
        hit:SetPoint("TOPLEFT", row.targets, "TOPLEFT", 0, 4)
        hit:SetSize(COLS[7][3], ROW_H - 4)
        hit:EnableMouse(true)
        hit:SetScript("OnEnter", function(self)
            local range = rangeAt(i)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(Frost.KIND[range.kind].label .. " sniper targets, level " .. range.min .. " to " .. range.max)
            local usable, skipped = Frost.TargetsFor(range)
            local S = A.Sniper
            for _, u in ipairs(usable) do
                local okD, text = pcall(S and S.Describe or error, u.def)
                local price = Frost.PriceForTarget(u.def)
                GameTooltip:AddLine(string.format("#%d %s - buys %s - %s", u.index, okD and tostring(text) or "",
                    KIND_WORD[u.kind], price and A.MoneyPlain(price) or "no price yet"), 1, 1, 1, true)
            end
            for _, s in ipairs(skipped) do
                GameTooltip:AddLine("Skipped #" .. s.index .. ": " .. s.why, 1, 0.5, 0.5, true)
            end
            if #usable + #skipped == 0 then
                GameTooltip:AddLine("None. On the Sniper tab, add a fixed-price target with this level range in the "
                    .. (range.kind == "weapon" and "Weapons" or "Armor") .. " category (or Armor + Weapons).", 0.8, 0.8, 0.8, true)
            end
            local _, _, _, problems = Frost.TargetPrice(range)
            for _, p in ipairs(problems or {}) do GameTooltip:AddLine("Waiting on: " .. p, 1, 0.75, 0.25, true) end
            GameTooltip:Show()
        end)
        hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
        v.rows[i] = row
    end

    -- Set every undercut of the shown kind at once.
    local allY = top - 18 - #Frost.KIND.armor.ranges * ROW_H - 10
    v.allL = label(parent, "", 12)
    v.allL:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, allY - 4)
    local allBox = W:EditBox(parent, { width = 60, height = 22, placeholder = "%" })
    allBox:SetPoint("TOPLEFT", parent, "TOPLEFT", 12 + 230, allY)
    local allB = W:Button(parent, "SET ALL", "ghost", 80, 22)
    allB:SetPoint("LEFT", allBox, "RIGHT", 8, 0)
    allB:SetScript("OnClick", function()
        if Frost.SetAllUndercuts(kindKey(), allBox:GetText()) then allBox:SetText("") else Frost.Say("enter a number, e.g. 5") end
    end)

    v.help = label(parent, "", 11, M.color.textDim)
    v.help:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, allY - 36)
    v.help:SetWidth(TABLE_W)
    v.help:SetJustifyH("LEFT")

    -- Materials --------------------------------------------------------------
    -- Beside the table, or out at the right edge when the window is wider
    -- (Wide.lua); placed again whenever the page's width changes.
    local mh = label(parent, "MATERIAL", 10, M.color.textDim, "display")
    local ph = label(parent, "CHEAPEST", 10, M.color.textDim, "display")
    for i, mat in ipairs(Frost.MATS) do
        v.mats[i] = { id = mat.id, price = label(parent, "", 11), name = label(parent, mat.name, 11) }
    end
    local placedFor
    local function placeMats()
        local w = math.floor(parent:GetWidth() or 0)
        if w == placedFor then return end
        placedFor = w
        local mx = math.max(12 + TABLE_W + 30, w - 360)
        mh:ClearAllPoints()
        mh:SetPoint("TOPLEFT", parent, "TOPLEFT", mx, top)
        ph:ClearAllPoints()
        ph:SetPoint("TOPLEFT", parent, "TOPLEFT", mx + 170, top)
        for i, m in ipairs(v.mats) do
            local y = top - 18 - (i - 1) * 22
            m.name:ClearAllPoints()
            m.name:SetPoint("TOPLEFT", parent, "TOPLEFT", mx, y - 4)
            m.price:ClearAllPoints()
            m.price:SetPoint("TOPLEFT", parent, "TOPLEFT", mx + 170, y - 4)
        end
    end
    placeMats()
    parent:HookScript("OnSizeChanged", placeMats)

    -- Refresh ----------------------------------------------------------------
    -- `boxes`: also reload the undercut boxes (after switching armor/weapons).
    function v:Refresh(boxes)
        if not parent:IsVisible() then return end
        local kind = Frost.KIND[kindKey()]
        self.title:SetText("Disenchant values - Uncommon " .. kind.label .. ", Arcane Salvager, after 5% AH cut")
        local scan = FrostScraper.DB() and FrostScraper.DB().lastScan
        self.status:SetText((FrostScraper.IsScanning() and "Scanning materials... " or "")
            .. (scan and ("Mats last priced " .. ago(scan.finishedAt)
                .. (scan.source == "fullscan" and " by ForeverForge's full AH scan" or " by FrostScraper")
                .. " (" .. (scan.priced or 0) .. "/" .. (scan.total or 0) .. " priced)") or "No scan yet - open the Auction House or press RESCAN MATS.")
            .. (select(1, Frost.GoBlocked()) and "  |cffff6666- too old: Sniper GO is off until you rescan|r" or ""))
        auto:SetChecked(Frost.DB().autoApply, true)
        switch:SetValue(kind.key, true)
        self.allL:SetText("Set all " .. string.lower(kind.label) .. " undercuts to")
        self.help:SetText("Buyout = DE value x (100 - undercut) / 100. Prices apply to fixed-price Sniper targets whose "
            .. "level range is exactly a row's (e.g. 51 to 55): Armor targets get armor prices, Weapons targets weapon "
            .. "prices, and Armor + Weapons (or whole-AH) targets the lower of the two - only when every mat involved "
            .. "was priced in the last 30 minutes. " .. kind.note .. " Values use each mat's cheapest buyout; the Arcane "
            .. "Salvager's 50% extra-material chance is in the multipliers.")

        for i, row in ipairs(self.rows) do
            local range = kind.ranges[i]
            row.span:SetText(range.min .. " - " .. range.max)
            row.ilvl:SetText(range.ilvl)
            local price, value, fresh = Frost.TargetPrice(range)
            row.value:SetText(money(value))
            row.value:SetTextColor(unpack(value and (fresh and GOOD or WARN) or BAD))
            row.price:SetText(money(price))
            -- Profit per item bought at the sniper buyout (the most it pays):
            -- what disenchanting it brings less what it cost.
            if price and value then
                row.profit:SetText("|cff55ff55+|r" .. money(value - price))
            else
                row.profit:SetText("-")
            end
            if boxes or not row.box.editBox:HasFocus() then
                local saved = Frost.DB().undercut[range.key]
                row.box:SetText(saved and tostring(saved) or "")
            end
            local usable, skipped = Frost.TargetsFor(range)
            local set = 0
            for _, u in ipairs(usable) do
                local want = Frost.PriceForTarget(u.def)
                if want and u.def.maxPrice == want then set = set + 1 end
            end
            local text, color
            if #usable == 0 then
                text, color = (#skipped > 0 and (#skipped .. " skipped") or "none"), (#skipped > 0 and WARN or M.color.textFaint)
            elseif set == #usable then
                text, color = (#usable .. (#usable == 1 and " target set" or " targets set")), GOOD
            else
                text, color = (set .. "/" .. #usable .. " set" .. (fresh and "" or " - old prices")), WARN
            end
            row.targets:SetText(text)
            row.targets:SetTextColor(unpack(color))
        end

        for _, m in ipairs(self.mats) do
            local price, at, status = Frost.MatPrice(m.id)
            if price then
                m.price:SetText(money(price) .. "  |cff6e8c9b" .. ago(at) .. "|r")
            else
                m.price:SetText(status == "none" and "none listed" or (status and status or "not scanned"))
            end
            m.price:SetTextColor(unpack(price and (Frost.IsFresh(at) and WHITE or WARN) or BAD))
        end
    end
    function v:OnShow() self:Refresh(true) end

    Frost.OnChange(function() v:Refresh() end)
    parent:HookScript("OnShow", function() v:Refresh(true) end)
    -- Keep the "x min ago" text current while the tab is open.
    C_Timer.NewTicker(30, function() v:Refresh() end)
    return v
end

A.Window:AddPage("frostde", "DE Values", build, 2.2)
