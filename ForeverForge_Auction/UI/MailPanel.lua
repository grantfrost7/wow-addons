--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/MailPanel.lua

    A small movable panel: gold in the mailbox and gold on its way, one
    column for this character and one for each alt you tick in settings.
    Summed by default; click the title to expand every column into its
    itemized list (each sale with its countdown), click again to fold it.
    It has its own scale, so several alts' columns can be shrunk to fit.
    The shell is the suite's window (W:Window): the title and the expand
    arrow in its title bar, beside the close X, which hides the panel until
    you log in again or change a Mail gold setting.

    With ForeverForge core 2.0 each column also says how old its mailbox
    read is (red when core calls it stale), an alt's column what else is in
    its mailbox (the core's read: letters, items, what expires), and yours,
    at the mailbox, what your alts mailed you. All nil-checked: an older
    core shows the gold only, as before.

    Wave 4: an alt's sales on their way read roughly ("~2 h") with "as of
    Brandy Mae's last session" under them (MAIL-10); what expires soon is
    amber (under 3 days) or red (under 1); expanded, each column groups
    the letters of its last visit: Expired / Won / From alts / Other, with
    when the first one goes ("may be gone" past that) (MAIL-09).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W = F.Media, F.Widgets
local unpackColor = M.unpackColor
local Kit = A.Kit

local Panel = {}
A.MailPanel = Panel

-- 260 wide (was 230; 210 before that): a sale line carries its count and
-- its time ("Wool Cloth  x98  42:10") - Parzival 11-17: both were cut off.
-- The count and time are now their own column, always whole; the item's
-- name gives way ("...") when the line is long.
local COL_W, PAD, TITLE_H, LINE_H, MAX_LINES = 260, 10, 24, 16, 12
local AMOUNT_W = 84
Panel.COL_W, Panel.AMOUNT_W = COL_W, AMOUNT_W

local function clock(s)
    s = math.max(0, math.floor(s))
    if s >= 3600 then return string.format("%dh %02dm", math.floor(s / 3600), math.floor(s / 60) % 60) end
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

-- Roughly, for an alt's countdowns: "~2 h", "~25 m".
local function rough(s)
    s = math.max(0, math.floor(s))
    if s >= 3600 then return "~" .. math.floor(s / 3600 + 0.5) .. " h" end
    return "~" .. math.max(1, math.floor(s / 60 + 0.5)) .. " m"
end

local function money(v, estimate)
    if not v then return A.ccRole("textDim") .. "?|r" end
    return (estimate and (A.ccRole("textDim") .. "~|r") or "") .. A.Money(v)
end

------------------------------------------------------------- Position

local function charDB() return A.CharDB() end

-- Kept in charDB().mailPos as { x, y }: the top-left corner from the
-- screen's bottom-left, in screen units, so a new scale shrinks the panel
-- towards that corner instead of sliding it. W:Window keeps the top-left
-- corner from the screen's top-left: converted both ways here, so saved
-- positions (and older versions) keep working.
local function uiTop() return UIParent:GetTop() or (UIParent:GetHeight() or 768) end

local function getPos()
    local pos = charDB().mailPos
    local x, y = pos and tonumber(pos.x), pos and tonumber(pos.y)
    if not (x and y) then return nil end
    return { x = x, y = y - uiTop() }
end

local function setPos(pos)
    if not pos then charDB().mailPos = nil return end
    charDB().mailPos = { x = pos.x, y = pos.y + uiTop() }
end

function Panel:ResetPosition()
    charDB().mailPos = nil
    if self.frame then self.frame:ApplyPosition() end
end

--------------------------------------------------------------- Build

--- The X hides the panel until you log in again or change a Mail gold
--- setting (the countdowns would bring it straight back otherwise).
function Panel:Dismiss()
    self.dismissed = true
    if self.frame then self.frame:Hide() end
end

local function toggleExpanded()
    charDB().mailExpanded = not charDB().mailExpanded
    Panel:Refresh()
end

local function showTip(owner)
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    -- In the tooltip's look (Blizzard's: white title, gold text).
    Kit.TipLine("Mail gold", "tipTitle")
    Kit.TipLine("Click the title or the arrow to show or hide each item. Drag to move. The X hides it until you log in again or change a Mail gold setting. Settings: /ffah, Mail gold.", "tipBody", true)
    Kit.TipLine("\"In mailbox\" is what was there at your last visit, plus sales whose hour has passed. ~ marks an estimate until you visit a mailbox.", "tipNote", true)
    Kit.TipLine("Opening the auction house (or My auctions) fills in each sale from your list of auctions: how many sold, the price less the 5% cut, and when it arrives. Your deposit comes back on top.", "tipNote", true)
    GameTooltip:Show()
end

function Panel:Build()
    if self.frame then return self.frame end
    local f = W:Window({
        name = "ForeverForgeMailPanel",
        width = PAD + COL_W, height = 80,
        strata = "MEDIUM", toplevel = false,
        title = A.BLIZZ and "Mail gold" or "MAIL GOLD",
        -- Small: the title in the band (WoW Classic), a slim header band.
        banner = false, titleHeight = TITLE_H,
        posFormat = "topleft", getPos = getPos, setPos = setPos,
        defaultPos = { 240, -180 },
        scale = function() return A.Kit.ReadScale("mail.scale") end,
        -- A panel on screen, not a dialog: Escape leaves it be.
        escClose = false,
        onClose = function() Panel:Dismiss() end,
    })
    f:SetMovable(not A.Get("mail.locked", false))
    self.frame = f

    -- Click the title bar to expand / fold (a drag moves it instead).
    local bar = f.titleBar
    local dragged = false
    bar:HookScript("OnMouseDown", function() dragged = false end)
    bar:HookScript("OnDragStart", function() dragged = true end)
    bar:HookScript("OnMouseUp", function(b, button)
        if button == "LeftButton" and not dragged and b:IsMouseOver() then toggleExpanded() end
    end)
    bar:HookScript("OnEnter", showTip)
    bar:HookScript("OnLeave", function() GameTooltip:Hide() end)

    -- The expand arrow, beside the X. WoW Forever's strip is too slim for
    -- header buttons (they would open a toolbar row): seated by the X.
    local arrow = F.NewFrame("Button", nil, f)
    arrow:SetSize(16, 16)
    arrow:RegisterForClicks("LeftButtonUp")
    arrow:SetScript("OnClick", toggleExpanded)
    arrow:SetScript("OnEnter", showTip)
    arrow:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.arrow = arrow:CreateTexture(nil, "ARTWORK")
    self.arrow:SetSize(12, 12)
    self.arrow:SetPoint("CENTER", arrow, "CENTER", 0, 0)
    if A.BLIZZ and not (M.IsClassic and M:IsClassic()) then
        -- Over the metal, level with the X (re-levelled as it is).
        arrow:SetParent(bar)
        local function relevel() arrow:SetFrameLevel(f.close:GetFrameLevel()) end
        relevel()
        f:HookScript("OnShow", relevel)
        arrow:SetPoint("RIGHT", f.close, "LEFT", -2, 0)
    else
        f:AddHeaderButton(arrow)
    end
    self.arrowButton = arrow

    self.columns = {}
    self.lines = {}
    return f
end

local function column(self, i)
    local c = self.columns[i]
    if c then return c end
    local f = self.frame
    c = {}
    c.name = M:Label(f, "", "display", 12, M.color.text)
    c.box = M:Label(f, "", "body", 12, M.color.text)
    c.coming = M:Label(f, "", "body", 12, M.color.text)
    for _, fs in ipairs({ c.name, c.box, c.coming }) do fs:SetJustifyH("LEFT"); fs:SetWordWrap(false) end
    -- What else is in the mailbox (core's read), wrapped under the gold.
    c.extra = M:Label(f, "", "body", 11, M.color.textDim)
    c.extra:SetJustifyH("LEFT")
    c.extra:SetWordWrap(true)
    c.lines = {}
    self.columns[i] = c
    return c
end

local function line(c, j, parent)
    local l = c.lines[j]
    if l then return l end
    l = {
        text = M:Label(parent, "", "body", 11, M.color.textMuted),
        -- How many and when: never cut (Parzival 11-17).
        tail = M:Label(parent, "", "body", 11, M.color.textMuted),
        amount = M:Label(parent, "", "mono", 11, M.color.text),
    }
    l.text:SetJustifyH("LEFT")
    l.text:SetWordWrap(false)
    l.tail:SetJustifyH("RIGHT")
    l.tail:SetWordWrap(false)
    l.amount:SetJustifyH("RIGHT")
    c.lines[j] = l
    return l
end

--- One itemized line at column x, row y: the amount on the right, then
--- the tail (how many, when) as wide as its text - never cut - and the
--- item's name in what's left, cut with "..." when long (Parzival 11-17).
function Panel.LayLine(ln, f, x, y, name, tail, amount)
    tail = tail or ""
    ln.amount:ClearAllPoints()
    ln.amount:SetPoint("TOPRIGHT", f, "TOPLEFT", x + COL_W - PAD, y)
    ln.amount:SetWidth(AMOUNT_W)
    ln.amount:SetText(amount or "")
    local room = COL_W - PAD - 6 - AMOUNT_W - 2
    local tw = 0
    if tail ~= "" then
        ln.tail:SetText(tail)
        tw = math.ceil(ln.tail:GetStringWidth() or 0) + 2
        ln.tail:ClearAllPoints()
        ln.tail:SetPoint("TOPRIGHT", f, "TOPLEFT", x + COL_W - PAD - AMOUNT_W - 2, y)
        ln.tail:SetWidth(tw)
        ln.tail:Show()
    else
        ln.tail:SetText("")
        ln.tail:Hide()
    end
    ln.text:ClearAllPoints()
    ln.text:SetPoint("TOPLEFT", f, "TOPLEFT", x + 6, y)
    ln.text:SetWidth(math.max(20, room - tw - (tw > 0 and 4 or 0)))
    ln.text:SetText(name or "")
end

--------------------------------------------------------------- Draw

--- The characters shown: this one, then each ticked alt that has a record.
function Panel:Keys()
    local mine = A.Mail.MyKey()
    local keys = {}
    if mine then keys[1] = mine end
    local shown = A.Mail:ShownAlts()
    for _, ch in ipairs(A.Mail:Characters()) do
        if ch.key ~= mine and shown[ch.key] then keys[#keys + 1] = ch.key end
    end
    return keys
end

function Panel:ShouldShow(keys)
    local mode = A.Get("mail.show", "pending")
    if mode == "never" or self.dismissed then return false end
    if mode == "always" then return true end
    for _, k in ipairs(keys) do if A.Mail:HasAnything(k) then return true end end
    return false
end

function Panel:Refresh()
    local keys = self:Keys()
    if not self:ShouldShow(keys) then
        if self.frame then self.frame:Hide() end
        return
    end
    local f = self:Build()
    local expanded = charDB().mailExpanded
    self.arrow:SetTexture(expanded and "Interface\\Buttons\\Arrow-Up-Up" or "Interface\\Buttons\\Arrow-Down-Up")

    -- Inside the skin's border (Blizzard's frames), under the title bar.
    local m = M.metrics
    local insL = A.BLIZZ and (m.l or 0) or 0
    local insR = A.BLIZZ and (m.r or 0) or 0
    local insB = A.BLIZZ and (m.b or 0) or 0
    local top = f:ContentTop() + 2

    local tallest = 0
    local mine = A.Mail.MyKey()
    self.ticking = false
    for i, key in ipairs(keys) do
        local c = column(self, i)
        local s = A.Mail:Summary(key)
        local r = A.Mail:Record(key)
        local x = insL + PAD + (i - 1) * COL_W
        local y = -top

        c.name:ClearAllPoints()
        c.name:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
        c.name:SetWidth(COL_W - PAD)
        local age = s.seenAt and A.Mail.ReadAge and A.Mail:ReadAge(key)
        c.name:SetText((r and r.name or key) .. (s.seenAt and (age and ("  " .. age) or "")
            or ("  " .. A.ccRole("textDim") .. "(mailbox not read yet)|r")))
        y = y - 17

        c.box:ClearAllPoints()
        c.box:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
        c.box:SetWidth(COL_W - PAD)
        c.box:SetText(A.ccRole("textMuted") .. "In mailbox|r  " .. money(s.mailbox))
        y = y - 16

        c.coming:ClearAllPoints()
        c.coming:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
        c.coming:SetWidth(COL_W - PAD)
        -- An alt's sales are only what it knew at its last session (plan
        -- MAIL-10): its countdowns are rough and say so.
        local alt = key ~= mine
        local nextText = s.nextIn and (alt and rough(s.nextIn) or ("next " .. clock(s.nextIn)))
        c.coming:SetText(A.ccRole("textMuted") .. "Coming|r  " .. money(s.coming, s.estimated and s.coming > 0)
            .. (nextText and ("  " .. A.ccRole("textDim") .. nextText .. "|r") or ""))
        y = y - 18
        if s.nextIn then self.ticking = true end
        if c.asOf then c.asOf:Hide() end
        if alt and s.nextIn and A.AltOn() then
            if not c.asOf then
                c.asOf = M:Label(f, "", "body", 11, M.color.textDim)
                c.asOf:SetJustifyH("LEFT")
                c.asOf:SetWordWrap(false)
            end
            c.asOf:ClearAllPoints()
            c.asOf:SetPoint("TOPLEFT", f, "TOPLEFT", x, y + 3)
            c.asOf:SetWidth(COL_W - PAD)
            c.asOf:SetText("as of " .. (r and r.name or key) .. "'s last session")
            c.asOf:Show()
            y = y - LINE_H + 2
        end

        -- An alt's letters and items (core's read), or what your alts
        -- mailed you while you're at the mailbox.
        local extra = (key == mine and A.Mail.FromAlts and A.Mail:FromAlts())
            or (key ~= mine and A.Mail.Contents and A.Mail:Contents(key)) or nil
        c.extra:ClearAllPoints()
        if extra then
            c.extra:SetPoint("TOPLEFT", f, "TOPLEFT", x, y + 2)
            c.extra:SetWidth(COL_W - PAD)
            c.extra:SetText(extra)
            c.extra:Show()
            y = y - math.max(LINE_H, math.ceil(c.extra:GetStringHeight() or 0) + 4)
        else
            c.extra:SetText("")
            c.extra:Hide()
        end

        -- Itemized: each mailbox line, then each sale on its way.
        local used = 0
        if expanded then
            -- { name, amount, tail }: the tail (how many, when) is never cut.
            local items = {}
            local parts = A.Mail.LineParts or function(l) return A.Mail.LineText(l), "" end
            for _, l in ipairs(s.mailLines) do
                local name, qty = parts(l)
                items[#items + 1] = { name, money(l.amount, l.estimate),
                    qty .. (l.arrived and ((qty ~= "" and " " or "") .. A.ccRole("green") .. "(arrived)|r") or "") }
            end
            for _, l in ipairs(s.comingLines) do
                local name, qty = parts(l)
                items[#items + 1] = { name, money(l.amount, l.estimate),
                    qty .. (qty ~= "" and "  " or "") .. A.ccRole("textDim") .. (alt and rough(l.left) or clock(l.left)) .. "|r" }
            end
            -- The letters at its last visit by kind (plan MAIL-09), with
            -- the soonest to go: amber under 3 days, red under 1. Past
            -- that, they may already be gone.
            local groups = (A.AltOn() and A.Mail.Groups and not (key == mine and A.Mail.atMailbox)) and A.Mail:Groups(key) or {}
            local now = time()
            for _, g in ipairs(groups) do
                local text = g.label .. " " .. g.n .. (g.items > 0 and (" (" .. g.items .. (g.items == 1 and " item)" or " items)")) or "")
                local right = ""
                if g.exp then
                    local left = g.exp - now
                    if left <= 0 then
                        right = A.ccRole("textDim") .. "may be gone|r"
                    else
                        local AM = F.AltMail
                        local tint = (AM and AM.ExpiryColor and AM.ExpiryColor(left)) or ""
                        local d = left >= 86400 and (math.floor(left / 86400) .. " d") or (math.max(1, math.floor(left / 3600)) .. " h")
                        right = (tint ~= "" and tint or A.ccRole("textDim")) .. d .. "|r"
                    end
                end
                items[#items + 1] = { text, right }
            end
            if #items == 0 then items[1] = { A.ccRole("textFaint") .. "nothing waiting|r", "" } end
            for j, it in ipairs(items) do
                if j > MAX_LINES then
                    local ln = line(c, j, f)
                    ln.text:SetText(string.format(A.ccRole("textDim") .. "+%d more|r", #items - MAX_LINES))
                    ln.amount:SetText("")
                    ln.text:ClearAllPoints()
                    ln.text:SetPoint("TOPLEFT", f, "TOPLEFT", x + 6, y)
                    ln.text:SetWidth(COL_W - PAD - 6)
                    ln.text:Show(); ln.amount:Hide(); ln.tail:Hide()
                    y = y - LINE_H
                    used = j
                    break
                end
                local ln = line(c, j, f)
                Panel.LayLine(ln, f, x, y, it[1], it[3], it[2])
                ln.text:Show(); ln.amount:Show()
                y = y - LINE_H
                used = j
            end
        end
        for j = used + 1, #c.lines do c.lines[j].text:Hide(); c.lines[j].amount:Hide(); c.lines[j].tail:Hide() end
        for _, fs in ipairs({ c.name, c.box, c.coming }) do fs:Show() end
        tallest = math.max(tallest, -y)
    end
    for i = #keys + 1, #self.columns do
        local c = self.columns[i]
        for _, fs in ipairs({ c.name, c.box, c.coming, c.extra, c.asOf }) do fs:Hide() end
        for _, l in ipairs(c.lines) do l.text:Hide(); l.amount:Hide(); l.tail:Hide() end
    end

    -- At least one column wide: with no character known yet ("Always"
    -- before the name loads) a 10px panel would push the arrow out of the
    -- title bar into a toolbar row.
    f:SetSize(insL + PAD + math.max(1, #keys) * COL_W + insR, math.max(tallest, top) + PAD + insB)
    f:SetMovable(not A.Get("mail.locked", false))
    f:Show()
end

function Panel:ApplyScale()
    if self.frame then self.frame:ApplyScale() end
end

--------------------------------------------------------------- Wiring

A:On("MAIL_CHANGED", function() Panel:Refresh() end)
-- The core read a mailbox (or an alt's auctions, which end up as mail):
-- the extra lines and ages follow. Only while the panel is up.
if F.Registry and F.Registry.On then
    local function coreMail(_, section)
        if section ~= nil and section ~= "mail" and section ~= "ah" and section ~= "all" then return end
        if Panel.frame and Panel.frame:IsShown() then Panel:Refresh() end
    end
    F.Registry:On("FG_ALTS_CHANGED", coreMail)
    F.Registry:On("FG_ALT_SETTINGS_CHANGED", function() coreMail(nil, nil) end)
end
A:On("SETTINGS", function(path)
    if path == "mail.scale" or path == nil then Panel:ApplyScale() end
    if path == nil or (path and path:match("^mail%.")) then
        Panel.dismissed = nil   -- a Mail gold setting brings back a closed panel
        Panel:Refresh()
    end
end)

-- Countdowns tick once a second while something is on its way.
local ticker, acc = CreateFrame("Frame"), 0
ticker:SetScript("OnUpdate", function(_, elapsed)
    acc = acc + elapsed
    if acc < 1 then return end
    acc = 0
    if Panel.ticking and Panel.frame and Panel.frame:IsShown() then Panel:Refresh() end
end)

local boot = CreateFrame("Frame")
F.RegisterEvents(boot, "PLAYER_ENTERING_WORLD")
boot:SetScript("OnEvent", function() C_Timer.After(1, function() Panel:Refresh() end) end)
