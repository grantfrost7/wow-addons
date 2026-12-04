--[[---------------------------------------------------------------------------
    ForeverForge Auction - Tooltip.lua

    Auction house values on every item tooltip, under a divider:

        Lowest now        95s              ● 12 min ago
        Post all ×3       2g 82s
        Vendor            2s 19c    All ×3 6s 57c
        DE  80% Strange Dust ×1-2  |  20% Lesser Magic Essence ×1-2
        Recommendation: Post on AH

    Hold the detail key (Ctrl by default) for the going rate, how many are
    listed, the 14-day range, the AH value after the cut and lost deposits
    (how many postings don't sell is the "Advice style" setting - Parzival
    11-17) and each disenchant result with its value. Vendor advice with a
    close AH value says it: "Vendor (AH ~1s 38c)".

    Customize mode (Tooltip & prices, 0.5.0): every line can be shown
    always, only while the detail key is held, or not at all; the parts of a
    line (how old the price is, a disenchant result's chance and value...)
    can be moved or hidden; each line gets its own font, size, colours and
    fancy dividers above / below it; and the lines can be put in any order.
    Soulbound items get a crimson "SOULBOUND - Can't Auction" heading, and
    their auction prices only while the detail key is held.

    A few extra lines are there to switch on (After fees, Deposit, Trend,
    You have, Item ID). Off, the tooltip is exactly the default below
    (LINES).

    In customize mode "You have" and "Item ID" are ours: the UI addon's
    tooltip leaves its own out (TT.Owns), so they aren't there twice. Not
    set up yet, they start the way the UI addon had them.

    Also hides the beta client's "Open Issue Report keybind is not bound"
    line (a setting).

    Prices are account-wide: whatever any of your characters scanned shows
    on all of them.

    "Your listings" (ForeverForge 2.0, alt-aware): what you and your other
    characters have up on the auction house, from each one's last look at
    it (A.AltAH, UI/MyAuctions.lua) - not to be mixed up with "Listed", how
    many everyone has up:
        Your listings: Brandy Mae 3 × 1g 20s (2h ago)  +1 more
    The rest one per line while the detail key is held. Your own listing
    says when it ends instead. Listings past their end time are left out.

    Alt-aware 2.0, wave 4: "Post all ×3 (this character)"; the alts' block
    (with "You have" shown) says what their copies are worth; "You paid"
    adds "bought on Brandy Mae" for another character's purchase; while
    the alt detail key is held, "Horde AH (your alts' scan, 2d ago)"; and
    the recommendation can be "Disenchant on Kael Stone (Enchanting 150,
    1d ago)" (Market.lua). Bought for an alt while nothing sets it aside
    in your bags (A.SetsAside): "Bought for  Brandy Mae" under "You paid",
    on that very copy only (Paid.lua's note).

    Skins: the block follows the tooltip's own look - the suite's skin, or
    with the UI addon the look of its tooltip (TT.IsBlizzard). In Blizzard's
    the labels are the game's tooltip gold, values white, notes grey, and
    the dividers the game's own plain line. The meaningful colours (how
    fresh a price is, trends, the recommendation, item quality) are the
    same in both, except that "Post on AH" is white there: gold would read
    as part of its gold label.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M = F.Media
local Market = A.Market

local TT = {}
A.Tooltip = TT

-- Colours: labels muted, values bright, the rest meaning something.
-- In Blizzard's look: gold labels, white values and grey notes, like the
-- game's own tooltips. LABEL / VALUE / DIM are set for each tooltip
-- (useLook, below): the UI addon's tooltip look can change at any time.
local FORGE_TIP = { label = { 0.55, 0.66, 0.72 }, value = { 1, 1, 1 }, dim = { 0.45, 0.52, 0.58 } }
local BLIZZARD_TIP
local LABEL, VALUE, DIM = FORGE_TIP.label, FORGE_TIP.value, FORGE_TIP.dim
local tipBlizz = false
local CRIMSON = { 0.86, 0.08, 0.24 }
local FRESH = { 0.33, 0.87, 0.44 }
local STALE = { 0.95, 0.80, 0.25 }
local OLD = { 0.55, 0.55, 0.55 }
local ACTION = {
    ah = { 1.00, 0.82, 0.20, "Post on AH" },
    disenchant = { 0.78, 0.58, 1.00, "Disenchant" },
    vendor = { 0.80, 0.80, 0.80, "Vendor" },
    -- A random suffix with no price yet (Market:Evaluate).
    check = { 0.95, 0.80, 0.25, "Check the AH first" },
    -- Today's price is low; it usually goes for more (Market:Evaluate).
    hold = { 0.43, 0.71, 0.91, "Hold - it usually sells higher" },
}

local function hex(c)
    return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
        math.floor(c[3] * 255 + 0.5))
end

local function ago(t)
    local s = time() - (t or 0)
    if s < 90 then return "just now", FRESH end
    if s < 3600 then return math.floor(s / 60) .. " min ago", FRESH end
    if s < 86400 then return math.floor(s / 3600) .. " h ago", STALE end
    return math.floor(s / 86400) .. " days ago", OLD
end

local function expandDown()
    local key = A.Get("tooltip.expandKey", "CTRL")
    if key == "ALT" then return IsAltKeyDown() end
    if key == "SHIFT" then return IsShiftKeyDown() end
    return IsControlKeyDown()
end

local function keyName()
    local key = A.Get("tooltip.expandKey", "CTRL")
    return key == "ALT" and "Alt" or key == "SHIFT" and "Shift" or "Ctrl"
end
TT.KeyName = keyName

------------------------------------------------------------ Tooltip look

-- The block wears the tooltip's own look. Without the UI addon that is the
-- suite's skin. With it, the UI decides: its skin follows the suite or is
-- its own, and its tooltip can keep ForeverForge's look inside Blizzard's.
-- The test is the UI's own for its dividers (TooltipStyle blizzardTip:
-- the UI in Blizzard's look and tooltip.look not "suite"), so the block
-- matches the lines and dividers around it.
local UI_LOOK_ART = { "UI-Frame-Metal-CornerTopLeft", "_UI-Frame-Metal-EdgeTop", "!UI-Frame-Metal-EdgeLeft" }
local uiLook      -- the UI addon's skin this session ("forge" / "blizzard")

local function uiStore()
    if not (F.Registry and F.Registry:Get("ui")) then return nil end
    local ok, store = pcall(F.Config.GetStore, F.Config, "ui")
    return ok and store or nil
end

--- Read the UI addon's skin for this session (Init.lua, at login). Like
--- the suite's, it changes after a reload: a new choice waits for it here
--- too. Mirrors the UI's U.ResolveLookSetting.
function TT.ResolveLook()
    uiLook = nil
    local store = M.Palette and uiStore()
    if not store then return end
    local ok, v = pcall(store.Get, store, "look", "suite")
    if not ok then v = "suite" end
    -- Any registered skin; only its family matters here (Blizzard art or not).
    local key = (M.skins and M.skins[v]) and v or M.look
    local look = (M.IsBlizzard and M:IsBlizzard(key)) and "blizzard" or "forge"
    if look == "blizzard" and not A.BLIZZ then
        for _, name in ipairs(UI_LOOK_ART) do
            if not M:AtlasOK(name) then look = "forge" break end
        end
    end
    uiLook = look
end

--- Does the tooltip wear Blizzard's look?
function TT.IsBlizzard()
    if not M.Palette then return false end          -- a core without skins
    local store = uiStore()
    if not store then return A.BLIZZ end
    if not uiLook then TT.ResolveLook() end
    if uiLook ~= "blizzard" then return false end
    local ok, v = pcall(store.Get, store, "tooltip.look", "suite")
    if not ok then return A.BLIZZ end
    return v ~= "suite"
end

-- Point LABEL / VALUE / DIM (and the dividers) at the tooltip's look.
local function useLook()
    tipBlizz = TT.IsBlizzard()
    local set = FORGE_TIP
    if tipBlizz then
        if not BLIZZARD_TIP then
            local P = M:Palette("blizzard")
            BLIZZARD_TIP = { label = { M:RGB(P.tipBody) }, value = { M:RGB(P.tipTitle) }, dim = { M:RGB(P.tipMuted) } }
        end
        set = BLIZZARD_TIP
    end
    LABEL, VALUE, DIM = set.label, set.value, set.dim
end

------------------------------------------------------------------ The lines

-- Every line the tooltip can show, in the default order, with how it shows
-- by default (vis: "always" / "key" = while the detail key is held /
-- "hide") and its parts: each part's choices (`opts`, { key, label }) and
-- default. This IS the default tooltip - customize mode starts from it.
local RIGHT, RIGHT_KEY = { "right", "Right" }, { "rightKey", "Right, with key" }
local LEFT, LEFT_KEY = { "left", "Left" }, { "leftKey", "Left, with key" }
local SHOWN, HIDDEN = { "show", "Shown" }, { "hide", "Hidden" }

TT.LINES = {
    { key = "soulbound", name = "Soulbound", vis = "always", size = 15, top = true,
        desc = "\"SOULBOUND - Can't Auction\" over the block on soulbound items. Hold the detail key to see its auction prices anyway (what one sells for, if you ever wondered)." },
    { key = "lowest", name = "Lowest now", vis = "always",
        desc = "The lowest buyout on your auction house right now.",
        parts = { { key = "age", name = "Age", opts = { SHOWN, HIDDEN }, default = "show",
            desc = "How long ago the price was seen, with a colored dot." } } },
    { key = "rate", name = "Going rate", vis = "key",
        desc = "The average of the cheapest ~15% listed - what you'd actually have to beat. Says \"shared\" when another player's scan found it, or how many days old it is." },
    { key = "listed", name = "Listed", vis = "key", desc = "How many are on the auction house." },
    { key = "range", name = "14-day range", vis = "key", desc = "The going rate's low and high over the last 14 days." },
    { key = "trend", name = "Trend", vis = "hide",
        desc = "The going rate against its usual 14-day level: above, below or about usual." },
    { key = "sells", name = "Sells", vis = "key",
        desc = "How well it sells: the share of its cheap listings that sell in a day, from your full scans (how much of the cheap end is gone from one scan to the next). Needs two scan-to-scan checks first." },
    { key = "otherAH", name = "Other faction's AH", vis = "always",
        desc = "While you hold the alt detail key (Core \194\187 Your characters): the price on the other faction's auction house, from your characters' own scans there, with how old it is." },
    { key = "neutralAH", name = "Neutral AH", vis = "key",
        desc = "Booty Bay, Gadgetzan and Everlook have their own auction house with its own prices. Away from them: the price there, from scans made there. At one of them: your own faction's price." },
    { key = "postAll", name = "Post all", vis = "always",
        desc = "What posting every one you carry would list for (the lowest now: Posting starts every line on MATCH)." },
    { key = "myListings", name = "Your listings", vis = "always",
        desc = "What you and your other characters have up on the auction house: who, how many and the price each, with how long ago that character last saw the auction house. Hold the detail key for every one." },
    { key = "net", name = "After fees", vis = "hide",
        desc = "What one actually brings in: less the 5% cut and the deposits of the postings that expire before it sells (the one that sells gets its deposit back). How many expire is your Advice style (Tooltip & prices).",
        parts = { { key = "all", name = "All", opts = { SHOWN, HIDDEN }, default = "show",
            desc = "The same for every one you carry." } } },
    { key = "deposit", name = "Deposit", vis = "hide", desc = "The deposit for posting one, at your posting duration." },
    { key = "vendor", name = "Vendor", vis = "always", desc = "What a vendor pays for one. (seen): the price you were really paid when you sold one - some items fetch less than the game says.",
        parts = { { key = "all", name = "All", opts = { SHOWN, HIDDEN }, default = "show",
            desc = "What the vendor pays for every one you carry." } } },
    { key = "paid", name = "You paid", vis = "always",
        desc = "What you paid for it, at the auction house or a vendor - a reminder only: no price, buy or post is worked out from it. Gear: that very item (kept a year). Stacks: the average of what you bought in the last 30 days, \"(average of 3)\" (stacks merge, so single ones can't be told apart); buying one when you hold none starts a fresh average. Forget it in Auction settings \194\187 Tooltip & prices, or /ffah paid clear [item]. Bought for one of your alts: who for, until it's set aside for them or a week has gone by.",
        parts = { { key = "age", name = "When", opts = { SHOWN, HIDDEN }, default = "show",
            desc = "Where and how long ago you bought it." } } },
    { key = "have", name = "You have", vis = "hide", desc = "How many you have, bags and bank.",
        parts = { { key = "worth", name = "Worth", opts = { SHOWN, HIDDEN }, default = "show",
            desc = "What they're worth at the going rate." } } },
    { key = "itemId", name = "Item ID", vis = "hide", desc = "The item's ID number." },
    { key = "deHead", name = "Disenchant", vis = "always", desc = "The disenchant heading.",
        parts = { { key = "source", name = "Odds", opts = { SHOWN, HIDDEN }, default = "show",
                desc = "Where the odds come from: your own disenchants, or Classic's table." },
            { key = "value", name = "Expected", opts = { RIGHT, RIGHT_KEY, HIDDEN }, default = "rightKey",
                desc = "The expected value of one disenchant." } } },
    { key = "deLines", name = "Disenchant results", vis = "always", desc = "Each thing it disenchants into.",
        parts = { { key = "chance", name = "Chance", opts = { { "left", "Before name" }, { "right", "After name" }, HIDDEN },
                default = "left", desc = "The chance of each result." },
            { key = "value", name = "Value", opts = { RIGHT, RIGHT_KEY, LEFT, LEFT_KEY, HIDDEN }, default = "rightKey",
                desc = "What each result is worth: Right = in the right-hand column, Left = after its name." } } },
    { key = "recommend", name = "Recommendation", vis = "always",
        desc = "Vendor, disenchant or post it - whichever is worth most.",
        parts = { { key = "value", name = "Worth", opts = { SHOWN, HIDDEN }, default = "hide",
            desc = "What the recommendation is worth, each." } } },
    { key = "hint", name = "Detail key hint", vis = "always", noKey = true,
        desc = "\"Hold Ctrl for details\" - only while something is waiting behind the key." },
}
local BY_KEY = {}
for _, l in ipairs(TT.LINES) do BY_KEY[l.key] = l end
TT.BY_KEY = BY_KEY

--- A line's label and value colours when you haven't picked your own
--- (new { r, g, b, 1 } tables, for the colour swatches in settings).
function TT.DefaultColors()
    useLook()
    return { LABEL[1], LABEL[2], LABEL[3], 1 }, { VALUE[1], VALUE[2], VALUE[3], 1 }
end

--- A line's settings, with the defaults for anything not set:
--- { key, vis, parts = { [partKey] = choice }, font, size, lc, vc, div }.
local function defaultsFor(def)
    local parts = {}
    for _, p in ipairs(def.parts or {}) do parts[p.key] = p.default end
    return { key = def.key, vis = def.vis, parts = parts, div = "none", size = def.size }
end

-- Lines the UI addon's tooltip also has: { its setting, its default }.
local UI_LINES = { have = { "tooltip.itemCount", true }, itemId = { "tooltip.ids", false } }

local function uiSetting(key, default)
    local ok, v = pcall(function() return F.Config:GetStore("ui"):Get(key, default) end)
    if ok and v ~= nil then return v end
    return default
end

-- The tooltips the auction lines go on.
local TIPS = { GameTooltip = true, ItemRefTooltip = true }

-- What we keep per tooltip (the item on it, details shown or not, our
-- dividers, fonts we changed), in a table of our own: those are Blizzard's
-- frames and nothing is written onto them. Weak keys: a tooltip that went
-- away takes its entry with it.
local tipState = setmetatable({}, { __mode = "k" })
local function stateOf(tip)
    local st = tipState[tip]
    if not st then
        st = { dividers = {}, dividerUsed = 0, restyled = {} }
        tipState[tip] = st
    end
    return st
end

--- The lines to draw, in order: the defaults, or (customize mode on) your
--- own list - with any line added since you set it up at the end.
function TT.Config()
    local out = {}
    if not A.Get("tooltip.customize", false) then
        for _, def in ipairs(TT.LINES) do out[#out + 1] = defaultsFor(def) end
        return out
    end
    local saved, seen = A.Get("tooltip.lines"), {}
    if type(saved) == "table" then
        for _, s in ipairs(saved) do
            local def = type(s) == "table" and BY_KEY[s.key]
            if def and not seen[s.key] then
                seen[s.key] = true
                local c = defaultsFor(def)
                if s.vis == "always" or s.vis == "key" or s.vis == "hide" then c.vis = s.vis end
                for _, p in ipairs(def.parts or {}) do
                    local v = type(s.parts) == "table" and s.parts[p.key]
                    for _, o in ipairs(p.opts) do if o[1] == v then c.parts[p.key] = v end end
                end
                c.font, c.size, c.lc, c.vc = s.font, tonumber(s.size) or def.size, s.lc, s.vc
                if s.div == "above" or s.div == "below" or s.div == "both" then c.div = s.div end
                out[#out + 1] = c
            end
        end
    end
    for _, def in ipairs(TT.LINES) do
        if not seen[def.key] then
            local c = defaultsFor(def)
            local ui = UI_LINES[def.key]
            if ui and uiSetting(ui[1], ui[2]) then c.vis = "always" end
            -- A heading line (Soulbound) goes on top; the rest at the end.
            if def.top then table.insert(out, 1, c) else out[#out + 1] = c end
        end
    end
    return out
end

--- In customize mode "You have" and "Item ID" on this tooltip are ours;
--- the UI addon's tooltip asks this and leaves its own lines out.
function TT.Owns(tip)
    return tip ~= nil and TIPS[tip:GetName() or ""] == true
        and A.Get("tooltip.enabled", true) and A.Get("tooltip.customize", false) and true or false
end

------------------------------------------------------------------ Divider

-- The suite's "fancy" divider (the UI addon's tooltip style): two teal
-- lines fading out from a small diamond in the middle. Built here too so
-- it's there without the UI addon. Laid over an empty tooltip line; a few
-- per tooltip (every line can have its own), hidden when it clears.
local TEAL = { 0.31, 0.84, 0.82, 0.7 }

-- Blizzard's look: the game's own plain divider (its menus and tooltips).
local BLIZZARD_DIVIDER = "Interface\\Common\\UI-TooltipDivider-Transparent"

local function gradient(t, from, to)
    local r, g, b = TEAL[1], TEAL[2], TEAL[3]
    local ok = CreateColor and pcall(t.SetGradient, t, "HORIZONTAL", CreateColor(r, g, b, from), CreateColor(r, g, b, to))
    if not ok then t:SetVertexColor(r, g, b, (from + to) / 2) end
end

local function buildFancy(d)
    d.left = d:CreateTexture(nil, "ARTWORK")
    d.right = d:CreateTexture(nil, "ARTWORK")
    d.diamond = d:CreateTexture(nil, "OVERLAY")
    for _, t in ipairs({ d.left, d.right, d.diamond }) do t:SetColorTexture(1, 1, 1, 1) end
    d.left:SetHeight(1)
    d.right:SetHeight(1)
    d.left:SetPoint("LEFT", d, "LEFT", 0, 0)
    d.left:SetPoint("RIGHT", d, "CENTER", -5, 0)
    d.right:SetPoint("LEFT", d, "CENTER", 5, 0)
    d.right:SetPoint("RIGHT", d, "RIGHT", 0, 0)
    gradient(d.left, 0, TEAL[4])
    gradient(d.right, TEAL[4], 0)
    d.diamond:SetSize(4, 4)
    d.diamond:SetPoint("CENTER")
    if d.diamond.SetRotation then d.diamond:SetRotation(math.pi / 4) end
    d.diamond:SetVertexColor(TEAL[1], TEAL[2], TEAL[3], math.min(1, TEAL[4] + 0.2))
end

-- A divider in the tooltip's look. A pooled one made in the other look
-- (the UI addon's tooltip look changed) is switched over when reused.
local function styleDivider(d, blizz)
    if d.fgBlizz == blizz then return end
    d.fgBlizz = blizz
    if blizz then
        d:SetHeight(13)
        if not d.line then
            d.line = d:CreateTexture(nil, "ARTWORK")
            d.line:SetTexture(BLIZZARD_DIVIDER)
            d.line:SetAllPoints(d)
        end
        d.line:Show()
        if d.left then d.left:Hide(); d.right:Hide(); d.diamond:Hide() end
    else
        d:SetHeight(7)
        if d.left then
            d.left:Show(); d.right:Show(); d.diamond:Show()
        else
            buildFancy(d)
        end
        if d.line then d.line:Hide() end
    end
end

local function newDivider(tip)
    local d = CreateFrame("Frame", nil, tip)
    styleDivider(d, tipBlizz)
    return d
end

local function addDivider(tip)
    tip:AddLine(" ")
    local n = tip:NumLines()
    local fs = _G[tip:GetName() .. "TextLeft" .. n]
    if not fs then return end
    local st = stateOf(tip)
    st.dividerUsed = st.dividerUsed + 1
    local d = st.dividers[st.dividerUsed]
    if d then
        styleDivider(d, tipBlizz)
    else
        d = newDivider(tip)
        st.dividers[st.dividerUsed] = d
    end
    d:ClearAllPoints()
    d:SetPoint("LEFT", fs, "LEFT", 0, 0)
    d:SetPoint("RIGHT", tip, "RIGHT", -10, 0)
    d:Show()
end

------------------------------------------------------------------ Styling

-- A line's own font, size and colours. The tooltip reuses its text lines,
-- so any font changed here is put back when the tooltip clears.
local function restyle(tip, from, cfg)
    local n = tip:NumLines()
    if n < from then return end
    local path = cfg.font and F.Media:Fetch("font", cfg.font)
    local size = cfg.size
    if not (path or size) then return end
    local name = tip:GetName()
    local restyled = stateOf(tip).restyled
    for i = from, n do
        for _, side in ipairs({ "TextLeft", "TextRight" }) do
            local fs = _G[name .. side .. i]
            if fs then
                local curPath, curSize, flags = fs:GetFont()
                -- Remember the font it had (once), to put it back exactly
                -- when the tooltip clears - the next tooltip reuses the line.
                if not restyled[fs] then
                    restyled[fs] = { curPath, curSize, flags or "", fs:GetFontObject() }
                end
                fs:SetFont(path or curPath, size or curSize, flags or "")
            end
        end
    end
end

local function unstyle(tip)
    local st = tipState[tip]
    if not st then return end
    for fs, was in pairs(st.restyled) do
        -- Back to exactly what it had (the UI addon's tooltip font, or
        -- Blizzard's), not a fixed default.
        if type(was) == "table" then
            if was[4] then pcall(fs.SetFontObject, fs, was[4]) end
            if was[1] then pcall(fs.SetFont, fs, was[1], was[2], was[3]) end
        end
    end
    wipe(st.restyled)
end

local function colorOf(c, fallback)
    if type(c) == "table" and c.r then return { c.r, c.g, c.b } end
    return fallback
end

------------------------------------------------------------ Beta line

local BETA = "Open Issue Report"

local function hideBetaLine(tip)
    if not A.Get("tooltip.hideBeta", true) then return end
    local name = tip:GetName()
    for i = 1, tip:NumLines() do
        local fs = _G[name .. "TextLeft" .. i]
        local text = fs and fs:GetText()
        if type(text) == "string" and not (issecretvalue and issecretvalue(text)) and text:find(BETA, 1, true) then
            fs:SetText("")
        end
    end
end

------------------------------------------------------------ The block

local function soulbound(tip)
    local name = tip:GetName()
    local bound = { _G.ITEM_SOULBOUND, _G.ITEM_BIND_ON_PICKUP, _G.ITEM_ACCOUNTBOUND, _G.ITEM_BNETACCOUNTBOUND }
    for i = 2, math.min(6, tip:NumLines()) do
        local fs = _G[name .. "TextLeft" .. i]
        local text = fs and fs:GetText()
        if type(text) == "string" and not (issecretvalue and issecretvalue(text)) then
            for _, b in ipairs(bound) do
                if b and text == b then return true end
            end
        end
    end
    return false
end

-- Names asked of the server for the lines just drawn ("item 10978" until
-- they arrive): when one comes (GET_ITEM_INFO_RECEIVED) the tooltip that
-- shows it is drawn again, by name (Equinox 11-19: the disenchant lines
-- stayed "item 10978" until the item was pointed at again).
local namesAsked = {}
TT.namesAsked = namesAsked   -- (tests)

local function itemName(id)
    local name, _, quality = F.API.GetItemInfo(id)
    if not name then
        -- Not in the client's cache yet: ask for it.
        namesAsked[id] = true
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        return "item " .. id
    end
    local c = F.Media and F.Media.quality and F.Media.quality[quality or 1]
    if c then return hex(c) .. name .. "|r" end
    return name
end

local function qtyText(min, max)
    if min == max then return "\195\151" .. min end
    return "\195\151" .. min .. "-" .. max
end

--- The vendor price for THIS item, and how it's known ("seen", "client",
--- "estimate"; nil with a core older than 1.29.0). Each: the price seen
--- at a vendor (core's Core/VendorPrices.lua - Forever's server pays less
--- than the item data says for some items), else the list price, less
--- the safety margin if that's on. A damaged item sells for less than
--- that (13c for bracers at 13/14 durability, 15c new): Blizzard's own
--- Sell Price line has the damaged list price, scaled the same way here.
--- Stacks show the whole stack's price there, so they keep the price each.
local function sellPrice(itemID, data)
    local list = select(11, F.API.GetItemInfo(itemID))
    local stack = select(8, F.API.GetItemInfo(itemID)) or 1
    local each, how = list, nil
    if F.VendorPrice then
        each, how = F.VendorPrice(itemID)
        if not each then each, how = list, nil end
    end
    local T = Enum and Enum.TooltipDataLineType
    if stack > 1 or not (data and data.lines and T and T.SellPrice) then return each, how end
    for _, l in ipairs(data.lines) do
        if l.type == T.SellPrice and type(l.price) == "number" and not (issecretvalue and issecretvalue(l.price)) then
            local p = l.price
            if each and list and list > 0 and each ~= list then p = math.floor(p * each / list) end
            return p, how
        end
    end
    return each, how
end

local function itemCount(itemID, bank)
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(itemID, bank) or 0 end
    return (GetItemCount and GetItemCount(itemID, bank)) or 0
end

--- How many copies in your bags have this random suffix (A.SuffixOf by
--- slot), or nil when one copy's suffix can't be told. The item counts
--- above take every suffix, and each suffix has its own price.
local function sameSuffixInBags(itemID, suffix)
    local API = F.API
    if suffix == "?" or not (API and API.GetContainerNumSlots and API.GetContainerItemID and A.SuffixOf) then return nil end
    local n = 0
    for _, bag in ipairs((API.PlayerBags and API.PlayerBags()) or { 0, 1, 2, 3, 4 }) do
        for slot = 1, (API.GetContainerNumSlots(bag) or 0) do
            if API.GetContainerItemID(bag, slot) == itemID then
                local link = API.GetContainerItemLink and API.GetContainerItemLink(bag, slot) or nil
                local ok, s = pcall(A.SuffixOf, itemID, link, { bag = bag, slot = slot })
                if not ok or s == "?" then return nil end
                if s == suffix then
                    local info = API.GetContainerItemInfo and API.GetContainerItemInfo(bag, slot)
                    n = n + (info and tonumber(info.stackCount) or 1)
                end
            end
        end
    end
    return n
end

--- How many copies a total ("Post all", "All ×N") counts: every copy in
--- your bags, or for a random-suffix item only those of the hovered
--- suffix (nil when that can't be told - the total is left out then).
local function sameCopies(x)
    if not x.suffixed then return x.have end
    if x.same == nil then x.same = sameSuffixInBags(x.itemID, x.v.suffix) or false end
    return x.same or nil
end

-- Each line's drawing. `x` = the item's numbers and the tooltip, `c` = the
-- line's settings. Each returns true when it drew something (it may have
-- nothing to say about this item). `x:row(label, value)` adds one line in
-- the line's colours.
local DRAW = {}

function DRAW.soulbound(x, c)
    if x.canTrade then return false end
    x:line("SOULBOUND - Can't Auction", colorOf(c.lc, CRIMSON))
    return true
end

function DRAW.lowest(x, c)
    if not x.priced then return false end
    local e = x.e
    if e and e.low then
        local right = A.Money(e.low)
        if c.parts.age == "show" then
            local when, colour = ago(e.t)
            -- Seen by another ForeverForge user (Share.lua).
            -- From Auctionator's scan (Auctionator.lua), or another user's.
            if e.src == "Auctionator" then when = when .. ", Auctionator"
            elseif e.src then when = when .. ", shared" end
            -- A bullet (U+2022): the tooltip font has no big dot (it drew a box).
            right = right .. "   " .. hex(colour) .. "\226\128\162|r " .. hex(DIM) .. when .. "|r"
        end
        x:row("Lowest now", right)
    elseif x.v.noSuffixPrice then
        -- Its suffix has no price yet (other suffixes may): never theirs.
        x:row("Lowest now", hex(DIM) .. "No price for this suffix yet - check the AH|r")
    else
        x:row("Lowest now", hex(DIM) .. "not seen yet - open the auction house|r")
    end
    return true
end

function DRAW.rate(x)
    if not (x.priced and x.e and x.e.rate) then return false end
    -- (2.8.11) Shown from all your prices; one another player shared, or
    -- one older than the sniper buys by, says so.
    local note = Market.RateNote and Market.RateNote(x.e) or ""
    x:row("Going rate", A.Money(x.e.rate) .. (note ~= "" and (hex(DIM) .. note .. "|r") or ""))
    return true
end

function DRAW.listed(x)
    if not (x.priced and x.e and x.e.qty) then return false end
    x:row("Listed", tostring(x.e.qty))
    return true
end

function DRAW.range(x)
    if not (x.priced and x.v.rangeLo) then return false end
    x:row("14-day range", A.Money(x.v.rangeLo) .. hex(DIM) .. "  to  |r" .. A.Money(x.v.rangeHi))
    return true
end

function DRAW.trend(x)
    local e, v = x.e, x.v
    if not (x.priced and e and e.rate and v.rangeLo and v.rangeHi) then return false end
    local mid = (v.rangeLo + v.rangeHi) / 2
    if mid <= 0 then return false end
    local pct = math.floor((e.rate - mid) / mid * 100 + 0.5)
    local text
    if math.abs(pct) < 3 then text = "about usual"
    elseif pct > 0 then text = hex(FRESH) .. pct .. "% above usual|r"
    else text = hex(STALE) .. (-pct) .. "% below usual|r" end
    x:row("Trend", text)
    return true
end

-- "Horde AH (your alts' scan, 2d ago): 1g 40s" - only with the alt
-- detail key held (plan AH-24).
function DRAW.otherAH(x)
    if not (x.canTrade and A.AltOn("otherFaction") and Market.OtherFaction) then return false end
    local Alts = F.Alts
    if not (Alts.KeyHeld and Alts:KeyHeld()) then return false end
    local e, side, shared = Market.OtherFaction(x.v.key)
    local price = e and (e.low or e.rate)
    if not price then return false end
    local when = (Alts.Ago and e.t) and Alts:Ago(e.t, true) or "?"
    -- A price AH Share brought in there is someone else's, not your alts'.
    local whose = shared and "shared" or "your alts' scan"
    x:row(side .. " AH" .. hex(DIM) .. " (" .. whose .. ", " .. when .. (when ~= "now" and " ago" or "") .. ")|r", A.Money(price))
    return true
end

-- "Sells: 40% a day (6 checks)" - Market:SellRate.
function DRAW.sells(x)
    if not (x.canTrade and Market.SellRate) then return false end
    local rate, n = Market:SellRate(x.v.key, 2)
    if not rate then return false end
    local pct = math.floor(rate * 100 + 0.5)
    local color = (pct >= 40 and FRESH) or (pct >= 15 and VALUE) or STALE
    x:row("Sells", hex(color) .. pct .. "% a day|r" .. hex(DIM) .. " (" .. n .. " checks)|r")
    return true
end

-- "Neutral AH (3d ago): 2g" - the market you're not at (Market.lua).
function DRAW.neutralAH(x)
    if not (x.canTrade and Market.OtherMarket) then return false end
    local e, label = Market.OtherMarket(x.v.key)
    local price = e and (e.low or e.rate)
    if not price then return false end
    local Alts = F.Alts
    local when = (Alts and Alts.Ago and e.t) and Alts:Ago(e.t, true) or nil
    local tail = when and (hex(DIM) .. " (" .. when .. (when ~= "now" and " ago" or "") .. ")|r") or ""
    x:row(label .. " AH" .. tail, A.Money(price))
    return true
end

function DRAW.postAll(x)
    if not (x.canTrade and x.v.post and x.have > 0) then return false end
    -- Only copies of this suffix: another suffix has its own price.
    local n = sameCopies(x)
    if not n or n <= 0 then return false end
    -- This character's bags only: your alts' copies are in the "Alts" block.
    local Alts = F.Alts
    local whose = (Alts and Alts.Enabled and Alts:Enabled()) and (hex(DIM) .. " (this character)|r") or ""
    x:row("Post all \195\151" .. n .. whose, A.Money(x.v.post * n))
    return true
end

function DRAW.net(x, c)
    local net = x.v.ahNet
    if not (x.canTrade and net) then return false end
    local right = A.Money(math.max(0, net))
    local n = c.parts.all == "show" and x.have > 1 and sameCopies(x) or nil
    if n and n > 1 then
        right = right .. hex(DIM) .. "   All \195\151" .. n .. "  |r" .. A.Money(math.max(0, net) * n)
    end
    -- How many postings it counts as lost: the advice style (Parzival 11-17).
    local lost = Market.LostText and (hex(DIM) .. " (" .. Market.LostText(x.v.lostDeposits) .. ")|r") or ""
    x:row("After fees" .. lost, right)
    return true
end

function DRAW.deposit(x)
    local vendor = x.v.depositBase or x.v.vendor or 0
    if not (x.canTrade and vendor > 0) then return false end
    -- Gear, bags, wands: at least 1s a posting on Forever.
    local one = x.itemID and Market.Unstackable and Market.Unstackable(x.itemID) or false
    x:row("Deposit", A.Money(Market.Deposit(vendor, one)) .. hex(DIM) .. " a posting|r")
    return true
end

function DRAW.vendor(x, c)
    local vendor = x.v.vendor or 0
    if vendor <= 0 then return false end
    local right = A.Money(vendor)
    if c.parts.all == "show" and x.have > 1 then
        right = right .. hex(DIM) .. "   All \195\151" .. x.have .. "  |r" .. A.Money(vendor * x.have)
    end
    -- "(seen)": what you were really paid when you sold one; "(est.)": not
    -- sold yet, counted lower for safety (core's SELL PRICES setting).
    local how = x.v.vendorHow
    x:row(how == "seen" and "Vendor (seen)" or how == "estimate" and "Vendor (est.)" or "Vendor", right)
    return true
end

-- Bought for an alt ("Shopping for", the sniper's "Upgrades for my alts")
-- while nothing sets it aside in your bags (no ForeverForge Bags with alt
-- groupings: A.SetsAside): "Bought for  Brandy Mae  2 days ago" under
-- "You paid", so you know who to mail it to. Auction's own note
-- (Paid:BoughtFor), tied to the very copy that arrived from the "Auction
-- won" mail: only that copy says so (never another one of that item, an
-- auction listing or a chat link), and mailing it away ends it. One table
-- lookup, nothing to keep.
local function boughtForAlt(itemID, guid)
    if not (guid and A.Paid and A.Paid.BoughtFor and A.AltOn()) then return nil end
    return A.Paid:BoughtFor(itemID, guid)
end

--- Does an item's tooltip say who it was bought for (the "You paid" line
--- shown, always or with the detail key)? The "Shopping for" wording asks.
function TT.ShowsBoughtFor()
    if not A.Get("tooltip.enabled", true) then return false end
    for _, c in ipairs(TT.Config()) do
        if c.key == "paid" then return c.vis == "always" or c.vis == "key" end
    end
    return false
end

function DRAW.paid(x, c)
    local p = A.Paid and A.Paid:For(x.itemID, x.guid)
    local drew = false
    if p then
        -- A stack: the average of how many, and when the last was bought
        -- (2.8.11, Wohee: what the number is). A reminder only - nothing
        -- prices by it.
        local right = A.Money(p.each)
        if p.avg then
            local n = tonumber(p.n)
            right = right .. hex(DIM) .. " each"
                .. ((n and n > 1) and (" (average of " .. math.floor(n) .. ")") or "") .. "|r"
        end
        if c.parts.age == "show" and p.t then
            local when = ago(p.t)
            right = right .. hex(DIM) .. "   " .. (p.src == "vendor" and "vendor" or "AH") .. ", "
                .. ((p.avg and (tonumber(p.n) or 0) > 1) and "last " or "") .. when .. "|r"
        end
        -- Bought by another of your characters (plan AH-23).
        local on = A.Paid.BoughtOn and A.Paid.BoughtOn(p)
        if on then right = right .. hex(DIM) .. " \194\183 " .. on .. "|r" end
        x:row("You paid", right)
        drew = true
    end
    local b = boughtForAlt(x.itemID, x.guid)
    if b then
        local Alts = F.Alts
        local ok, name = pcall(Alts.Name, Alts, b.to)
        local right = (ok and type(name) == "string") and name or b.to
        if c.parts.age == "show" and b.at then right = right .. hex(DIM) .. "   " .. ago(b.at) .. "|r" end
        x:row("Bought for", right)
        drew = true
    end
    return drew
end

function DRAW.have(x, c)
    local all = itemCount(x.itemID, true)
    -- Your other characters' counts go under it, even when this one has
    -- none: core 2.0's alt block (F.Alts:DrawItemBlock, without its own
    -- "You" line - this is it), or an older core's Core/Inventory.lua lines.
    local Alts = F.Alts
    local block = Alts and Alts.DrawItemBlock and true or false
    local INV = F.Inventory
    local others = not block and INV and INV.Lines and INV:Lines(x.tip, x.itemID)
    local alts = block and Alts:DrawItemBlock(x.tip, x.itemID, { you = false, check = true })
    if all <= 0 and not others and not alts then return false end
    if all > 0 then
        local bags = x.have or 0
        local right = "\195\151" .. bags
        if all > bags then right = right .. hex(DIM) .. "  (+" .. (all - bags) .. " in the bank)|r" end
        local each = x.e and (x.e.rate or x.e.low)
        -- A random-suffix item: only when every copy (none in the bank)
        -- is the hovered suffix - the others have prices of their own.
        if x.suffixed and not (all == bags and sameCopies(x) == all) then each = nil end
        if c.parts.worth == "show" and x.priced and each then
            right = right .. hex(DIM) .. "   worth  |r" .. A.Money(each * all)
        end
        x:row("You have", right)
    end
    if alts then
        -- The alts' copies at the going rate (plan AH-21): core adds "worth
        -- 6g 30s" to its "Alts" heading. Not for a random-suffix item: the
        -- alts' counts take every suffix, and each has its own price.
        local each = not x.suffixed and x.priced and x.e and (x.e.rate or x.e.low) or nil
        Alts:DrawItemBlock(x.tip, x.itemID, {
            you = false,
            worth = (c.parts.worth == "show" and each and each > 0) and each or nil,
            colors = { label = LABEL, value = VALUE, dim = DIM, accent = VALUE, title = x.labelColour or LABEL },
            add = function(left, right, lc, rc)
                if right then x:row(left, right, lc, rc) else x:line(left, lc) end
            end,
        })
    elseif others then
        for _, text in ipairs(others) do x:line("  " .. text, DIM) end
        INV:Drawn(x.tip)
    end
    return true
end

-- One listing: "Brandy Mae 3 × 1g 20s (2h ago)"; yours "You 2 × 95s (ends ~6h)".
local function listingText(r)
    local L = A.AltAH
    local who = r.isMe and "You" or (L and L.Name and L.Name(r.key)) or tostring(r.key)
    local price = r.u and A.Money(r.u) or (hex(DIM) .. "bid only|r")
    local when
    if r.isMe then
        when = hex(DIM) .. "(ends " .. ((L and L.LeftText) and L.LeftText(r) or "?") .. ")|r"
    else
        when = hex(DIM) .. "(|r" .. ((L and L.AgeText) and L.AgeText(r.at) or "?") .. hex(DIM) .. ")|r"
    end
    return who .. " " .. r.q .. " × " .. price .. " " .. when
end

function DRAW.myListings(x)
    local rows = x.listings
    if not (x.canTrade and rows and #rows > 0) then return false end
    local first = listingText(rows[1])
    if #rows > 1 then
        -- The rest wait for the detail key.
        x.keyed = true
        if not x.more then first = first .. hex(DIM) .. "  +" .. (#rows - 1) .. " more|r" end
    end
    x:line(hex(x.labelColour) .. "Your listings: |r" .. first, x:plain())
    if x.more then
        for i = 2, math.min(#rows, 8) do x:line("        " .. listingText(rows[i]), x:plain()) end
        if #rows > 8 then x:line(hex(DIM) .. "        +" .. (#rows - 8) .. " more|r", x:plain()) end
    end
    return true
end

--- Your characters' live listings of an item (A.AltAH), or nil. `suffix`:
--- the hovered copy's random suffix (Market:Evaluate's) - only listings of
--- that suffix (Equinox 11-19: a Monkey showed your Tiger, same item ID).
local function listingsFor(itemID, suffix)
    local L = A.AltAH
    if not (L and L.ForItem) then return nil end
    local ok, rows = pcall(L.ForItem, itemID, { includeMe = true, live = true, suffix = suffix or 0 })
    if ok and type(rows) == "table" and #rows > 0 then return rows end
    return nil
end

function DRAW.itemId(x)
    x:row("Item ID", tostring(x.itemID))
    return true
end

-- A part that may wait for the detail key: shown now?
local function partOn(choice, more)
    if choice == "hide" then return false end
    if choice == "rightKey" or choice == "leftKey" then return more end
    return true
end

function DRAW.deHead(x, c)
    local v = x.v
    if not v.de then return false end
    local label = "Disenchant"
    -- Where the odds come from: your own disenchants once there are
    -- enough of them, Classic's table until then.
    if c.parts.source == "show" then
        label = label .. (v.deSource == "yours"
            and (hex(DIM) .. "  (your " .. (v.deSamples or 0) .. " disenchants)|r")
            or (hex(DIM) .. "  (Classic odds)|r"))
    end
    if partOn(c.parts.value, x.more) and v.deValue and v.deValue > 0 then
        x:row(label, A.Money(v.deValue) .. hex(DIM) .. (v.deKnown and " expected|r" or " expected (some prices unknown)|r"))
    else
        x:line(label)
    end
    return true
end

function DRAW.deLines(x, c)
    local v = x.v
    if not (v.de and v.deLines and #v.deLines > 0) then return false end
    local chance, value = c.parts.chance, c.parts.value
    local showValue = partOn(value, x.more)
    local valueLeft = value == "left" or value == "leftKey"
    for _, d in ipairs(v.deLines) do
        local pct = hex(DIM) .. d.chance .. "%|r"
        local name = itemName(d.itemID) .. " " .. qtyText(d.min, d.max)
        local left = "      "
        if chance == "left" then left = left .. pct .. "  " .. name
        elseif chance == "right" then left = left .. name .. "  " .. pct
        else left = left .. name end
        local money = d.lowV and (d.min == d.max and A.Money(d.lowV)
            or (A.Money(d.lowV) .. hex(DIM) .. " - |r" .. A.Money(d.highV))) or (hex(DIM) .. "no price|r")
        -- Priced from the other essence form (it was cheaper).
        local pair = d.via and Market.ESSENCE_PAIR and Market.ESSENCE_PAIR[d.itemID]
        if pair then money = hex(DIM) .. (pair[2] > 1 and "via lesser " or "via greater ") .. "|r" .. money end
        if showValue and valueLeft then
            x:line(left .. "   " .. money, x:plain())
        elseif showValue then
            x:row(left, money, x:plain())
        else
            x:line(left, x:plain())
        end
    end
    return true
end

-- "Disenchant on Brandy Mae (Enchanting 120, 2d ago)" (plan GAP-20).
local function altDEText(d)
    local Alts = F.Alts
    local name = (Alts and Alts.Name) and Alts:Name(d.key, { plain = true }) or tostring(d.key)
    local age = (Alts and Alts.Ago and d.at) and Alts:Ago(d.at, true) or nil
    return "Disenchant on " .. name, "(Enchanting " .. tostring(d.skill or "?") .. (age and (", " .. age .. " ago") or "") .. ")"
end
TT.AltDEText = altDEText

function DRAW.recommend(x, c)
    if x.v.best == "altde" and x.v.deAlt then
        local act = ACTION.disenchant
        local what, why = altDEText(x.v.deAlt)
        local text = hex(x.labelColour) .. "Recommendation: |r" .. hex(act) .. what .. "|r " .. hex(DIM) .. why .. "|r"
        if c.parts.value == "show" and x.v.bestValue and x.v.bestValue > 0 then
            x:row(text, A.Money(x.v.bestValue) .. hex(DIM) .. " each|r")
        else
            x:line(text, x:plain())
        end
        return true
    end
    local act = x.v.best and ACTION[x.v.best]
    if not act then return false end
    if x.v.best == "hold" and x.v.hold then
        local h = x.v.hold
        local text = hex(x.labelColour) .. "Recommendation: |r" .. hex(act) .. act[4] .. "|r"
        x:row(text, A.Money(h.net) .. hex(DIM) .. " each later|r")
        local nowTxt = (h.now and h.now > 0) and (A.Money(h.now) .. hex(DIM) .. " today" .. (h.nowHow == "vendor" and " (vendor)" or "") .. "|r") or (hex(DIM) .. "little today|r")
        x:row(hex(DIM) .. "  usually " .. A.MoneyPlain(h.usual) .. " on the AH|r", nowTxt)
        return true
    end
    -- Blizzard's look: the label is gold, so "Post on AH" (gold too) goes
    -- white, like every other value, to stand out from it.
    local colour = (tipBlizz and x.v.best == "ah") and VALUE or act
    -- Vendor, but the AH is close: "Vendor (AH ~1s 38c)" (Parzival 11-17).
    local close = Market.CloseText and Market.CloseText(x.v) or ""
    if close ~= "" then close = hex(DIM) .. close .. "|r" end
    -- (2.8.8) Advice from a price another player shared: said so.
    if x.v.best == "ah" and x.v.sharedLow then close = close .. hex(DIM) .. " (shared price)|r" end
    local text = hex(x.labelColour) .. "Recommendation: |r" .. hex(colour) .. act[4] .. "|r" .. close
    if c.parts.value == "show" and x.v.bestValue and x.v.bestValue > 0 then
        x:row(text, A.Money(x.v.bestValue) .. hex(DIM) .. " each|r")
    else
        x:line(text, x:plain())
    end
    return true
end

-- Your posting history (Equinox 11-23: "keep track of how many times I
-- have tried and failed to sell"): one quiet line for an item you've
-- posted, the whole story while the detail key is held (PostLog.lua).
-- Not a customizable line: it goes just above the hint, once.
local function drawHistory(x)
    if x.histDone or not x.hist then return end
    x.histDone = true
    local PL = A.PostLog
    -- Nothing else of ours on it: the divider first.
    if x.only and x.tip:NumLines() == x.startLines then addDivider(x.tip) end
    if not x.more then
        local line = PL.Line(x.itemID, x.histSuffix)
        if line then x.tip:AddLine(hex(DIM) .. line .. "|r", DIM[1], DIM[2], DIM[3]) end
        return
    end
    for _, l in ipairs(PL.Lines(x.itemID, x.histSuffix) or {}) do
        if l.kind == "title" then
            x.tip:AddLine(l.text, LABEL[1], LABEL[2], LABEL[3])
        elseif l.kind == "warn" then
            x.tip:AddLine("  " .. hex(STALE) .. l.text .. "|r", STALE[1], STALE[2], STALE[3])
        else
            x.tip:AddLine("  " .. hex(DIM) .. l.text .. "|r", DIM[1], DIM[2], DIM[3])
        end
    end
end
TT.DrawHistory = drawHistory   -- (tests)

function DRAW.hint(x)
    if x.more or not x.keyed then return false end
    x:line(hex(DIM) .. "Hold " .. keyName() .. " for details|r", x:plain())
    return true
end

-- The lines that need auction prices (nothing to show for an item never
-- seen on the auction house).
local PRICE_LINES = { lowest = true, rate = true, listed = true, range = true, trend = true,
    postAll = true, net = true }

--- Does anything in this set-up wait for the detail key? (The hint only
--- shows then.)
local function anyKeyed(cfg)
    for _, c in ipairs(cfg) do
        if c.vis == "key" then return true end
        if c.vis ~= "hide" then
            for _, v in pairs(c.parts) do
                if v == "rightKey" or v == "leftKey" then return true end
            end
        end
    end
    return false
end

function TT.Add(tip, itemID, link, data)
    useLook()
    local canTrade = not soulbound(tip)
    local canDE = Market.CanDisenchant and Market.CanDisenchant() or false
    -- Can't disenchant it yourself: maybe your enchanter alt can (GAP-20).
    local altDE = canTrade and not canDE and Market.AltDisenchanter and Market.AltDisenchanter(itemID, link) or nil
    local each, how = sellPrice(itemID, data)
    local guid = data and type(data.guid) == "string" and not (issecretvalue and issecretvalue(data.guid)) and data.guid or nil
    -- The item's GUID tells its random suffix, which its link doesn't.
    local v = Market:Evaluate(itemID, link, canTrade, canDE, each, how, altDE, guid and { guid = guid } or nil)
    local e = v.entry
    local more = expandDown()
    stateOf(tip).expanded = more
    -- (Which item it shows: a name that arrives later redraws it.)
    stateOf(tip).item = itemID
    stateOf(tip).altKey = (A.AltOn("otherFaction") and F.Alts.KeyHeld and F.Alts:KeyHeld()) or false

    local cfg = TT.Config()
    local custom = A.Get("tooltip.customize", false)

    -- Nothing to say about it: no price, no vendor value, not disenchantable.
    -- (In customize mode You have and Item ID are ours, so they still go on.)
    local only
    local listings = canTrade and listingsFor(itemID, v.suffix) or nil
    -- Your posting history of it (Equinox 11-23), when there is one.
    local PL = A.PostLog
    local hist = canTrade and PL and PL.TooltipOn and PL.TooltipOn() and v.suffix ~= "?"
        and PL.Line(itemID, v.suffix or 0) ~= nil or false
    if not (e and e.low) and (v.vendor or 0) <= 0 and not v.de and not (v.noSuffixPrice and canTrade) then
        -- Still worth a line: what you paid for it, or who has it listed.
        local paid = A.Paid and (A.Paid:For(itemID, guid) or boughtForAlt(itemID, guid))
        if not custom and not paid and not listings and not hist then return end
        only = { have = custom or nil, itemId = custom or nil, paid = true, myListings = true }
    end

    -- Soulbound: its auction prices still show while the detail key is held
    -- (what one goes for), but nothing about posting it.
    local x = { tip = tip, itemID = itemID, v = v, e = e, more = more, canTrade = canTrade,
        priced = canTrade or more,
        have = itemCount(itemID, false), keyed = anyKeyed(cfg), labelColour = LABEL,
        guid = guid, listings = listings, suffixed = v.suffix ~= nil and v.suffix ~= 0,
        hist = hist, histSuffix = v.suffix or 0, only = only ~= nil, startLines = tip:NumLines() }
    -- The history has more behind the detail key.
    if hist then x.keyed = true end
    local current
    -- A divider asked for above a line goes in with its first text, so a
    -- line with nothing to say about this item leaves no gap.
    local function above()
        if x.dividerAbove then
            x.dividerAbove = false
            addDivider(tip)
        end
    end
    function x:row(label, value, lc, vc)
        above()
        lc = lc or colorOf(current.lc, LABEL)
        vc = vc or colorOf(current.vc, VALUE)
        tip:AddDoubleLine(label, value, lc[1], lc[2], lc[3], vc[1], vc[2], vc[3])
    end
    function x:line(text, colour)
        above()
        colour = colour or colorOf(current.lc, LABEL)
        tip:AddLine(text, colour[1], colour[2], colour[3])
    end
    --- The colour a line whose text is mostly its own colours starts in.
    function x:plain() return colorOf(current.lc, VALUE) end

    -- Tradeable but no prices seen: with the detail key held, one line says
    -- so instead of the price lines (which would have nothing to show).
    local noPrices = more and not only and not (e and (e.low or e.rate)) and not v.rangeLo

    -- The divider over the whole block (a setting in customize mode).
    if not only and (not custom or A.Get("tooltip.topDivider", true)) then addDivider(tip) end

    for _, c in ipairs(cfg) do
        local draw = DRAW[c.key]
        local shown = (c.vis == "always" or (c.vis == "key" and more)) and (not only or only[c.key])
        -- Posting history goes just above the hint (Equinox 11-23).
        if c.key == "hint" then drawHistory(x) end
        if draw and shown and noPrices and PRICE_LINES[c.key] then
            -- Never seen on the auction house: say so once, where the first
            -- price line would be, rather than leave the detail key empty.
            if not x.saidNoPrices then
                x.saidNoPrices = true
                current = c
                x:line(hex(DIM) .. (canTrade and v.noSuffixPrice and "No price for this suffix yet - check the AH"
                    or canTrade and "No auction prices yet - scan at the auction house"
                    or "No auction prices seen for it") .. "|r")
            end
        elseif draw and shown then
            current = c
            x.labelColour = colorOf(c.lc, LABEL)
            x.dividerAbove = (c.div == "above" or c.div == "both")
            local from = tip:NumLines() + 1
            if draw(x, c) then
                restyle(tip, from, c)
                if c.div == "below" or c.div == "both" then addDivider(tip) end
            end
            x.dividerAbove = false
        end
    end
    -- (No hint line in this set-up: the history goes last.)
    drawHistory(x)
end

------------------------------------------------------------------ Hooks

local function onItem(tip, data)
    if type(tip) ~= "table" or type(tip.GetName) ~= "function" or not TIPS[tip:GetName() or ""] then return end
    hideBetaLine(tip)
    if not A.Get("tooltip.enabled", true) then return end
    local link, id
    if type(tip.GetItem) == "function" then
        local _
        _, link, id = tip:GetItem()
    end
    id = id or (data and data.id)
    if type(id) ~= "number" or (issecretvalue and issecretvalue(id)) then return end
    TT.Add(tip, id, link, data)
    local API = A.API
    if API and API.tipLines and #API.tipLines > 0 then API.Run(API.tipLines, tip, id, link) end
    stateOf(tip).item = id
    tip:Show()
end

-- The detail key pressed or let go over an item: redraw it.
local function refresh()
    local tip = GameTooltip
    local st = tip and tipState[tip]
    if not st or not tip:IsShown() or not st.item then return end
    local altKey = (A.AltOn("otherFaction") and F.Alts.KeyHeld and F.Alts:KeyHeld()) or false
    if expandDown() == (st.expanded or false) and altKey == (st.altKey or false) then return end
    if tip.RefreshData then pcall(tip.RefreshData, tip) end
end

-- A name asked for arrived: the tooltips showing an item are drawn again
-- (once a frame at most - a dozen names can come at once).
local redrawSoon = false
local function nameArrived(id)
    if not namesAsked[id] then return false end
    namesAsked[id] = nil
    if redrawSoon then return true end
    redrawSoon = true
    local function redraw()
        redrawSoon = false
        for name in pairs(TIPS) do
            local tip = _G[name]
            local st = tip and tipState[tip]
            if st and st.item and tip:IsShown() and tip.RefreshData then pcall(tip.RefreshData, tip) end
        end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0, redraw) else redraw() end
    return true
end
TT.NameArrived = nameArrived   -- (tests)

local function cleared(tip)
    local st = tipState[tip]
    if not st then return end
    st.item = nil
    st.dividerUsed = 0
    for _, d in ipairs(st.dividers) do d:Hide() end
    unstyle(tip)
end

function TT.Hook()
    local P = TooltipDataProcessor
    local T = Enum and Enum.TooltipDataType
    if P and P.AddTooltipPostCall and T and T.Item then
        P.AddTooltipPostCall(T.Item, function(tip, data)
            local ok, err = pcall(onItem, tip, data)
            if not ok and not TT.errored then
                TT.errored = true
                A.ReportError(err, "tooltip", { friendly = "Some of Auction's tooltip lines couldn't be added." })
            end
        end)
    end
    for name in pairs(TIPS) do
        local tip = _G[name]
        if tip then tip:HookScript("OnTooltipCleared", cleared) end
    end
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("MODIFIER_STATE_CHANGED")
    ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    ev:SetScript("OnEvent", function(_, event, id, ok)
        if event == "GET_ITEM_INFO_RECEIVED" then
            if ok ~= false and id then nameArrived(id) end
            return
        end
        refresh()
    end)
end

TT.Hook()
