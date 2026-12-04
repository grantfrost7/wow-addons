--[[---------------------------------------------------------------------------
    ForeverForge - Core/ItemTooltip.lua

    The item tooltip builder (Tybo + Walord, 10-06): every item tooltip,
    line by line, the way you want it. It starts as Blizzard's own tooltip;
    each kind of line can be shown always, only while the detail key (Ctrl)
    is held, or not at all - durability only when damaged, requirements only
    when you don't meet them - moved up or down, given its own font, size and
    colors. Dividers are rows of their own, and so are extra lines the suite
    has data for (the vendor price the server really pays, "can't be
    disenchanted", the stat change against what you wear, the item ID,
    your other characters' counts - Core/AltTooltip.lua).

    How it works: the game builds an item tooltip from line data, and lets
    an addon look at each line before it's added (TooltipDataProcessor
    line pre-calls). While the builder is on we take every line instead of
    letting it draw, sort it into its kind, and draw them all again in the
    tooltip's post-call, in your order. Nothing is drawn twice and there are
    no gaps. Line kinds the game names (binding, slot, item level, sell
    price, requirements...) are taken from the data; the rest (damage,
    armor, durability...) by matching the game's own text templates, so it
    works in every language. A line we can't place stays with the line
    above it, so nothing moves away from where Blizzard put it.

    Left alone: comparison tooltips, recipes (their nested item) and
    anything with gem sockets - drawn by Blizzard as always.

        F.ItemTooltip.Enabled()        the builder is on
        F.ItemTooltip.Rows()           the rows, in order (saved + defaults)
        F.ItemTooltip.KINDS / EXTRAS / BY_KEY / DIVIDERS
        F.ItemTooltip.SaveRows(rows)   save the editor's list

    Your alts (Core/AltTooltip.lua): "Your other characters" (x:alts), and
    its parts as rows of their own - Upgrade for your alts, Which alts can
    use it, Recipes on your alts. A part placed as a row isn't drawn again
    in the block (tip.fgAltSkip). Alt rows can also show only while the alt
    key (Shift) is held ("altkey").

    Settings (core store): itemtip.enabled, itemtip.rows.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
if not F then return end

local IT = {}
F.ItemTooltip = IT
local M = F.Media

local function store() return F.Config and F.Config:GetStore("core") end
local function get(key, default)
    local s = store()
    if not s then return default end
    local v = s:Get(key, default)
    if v == nil then return default end
    return v
end

function IT.Enabled() return get("itemtip.enabled", false) and true or false end

--- The detail key: Ctrl.
local function detailHeld() return IsControlKeyDown and IsControlKeyDown() or false end

------------------------------------------------------------------ The rows

-- Blizzard's lines by kind, in the order Blizzard draws them. `cond`: the
-- extra "only when..." choice the line has.
IT.KINDS = {
    { key = "name", name = "Item name", fixed = true,
      desc = "The item's name. Always first - the game draws the first line in the title font." },
    { key = "binding", name = "Binds when...", desc = "Binds when picked up / equipped / used, Soulbound." },
    { key = "unique", name = "Unique", desc = "Unique, Unique-Equipped." },
    { key = "quest", name = "Quest item", desc = "Quest Item, This Item Begins a Quest." },
    { key = "slot", name = "Slot and type", desc = "Where it's worn and what it is: Two-Hand / Axe, Chest / Cloth, 12 Slot Bag." },
    { key = "damage", name = "Damage and speed", desc = "29 - 44 Damage / Speed 2.60, and extra damage lines." },
    { key = "dps", name = "Damage per second", desc = "(14.0 damage per second)" },
    { key = "armor", name = "Armor and block", desc = "120 Armor, 8 Block." },
    { key = "stats", name = "Stats", desc = "+5 Agility, +3 Stamina, resistances and enchantments." },
    { key = "durability", name = "Durability", desc = "Durability 45 / 55.",
      cond = { "damaged", "Only when damaged" } },
    { key = "requires", name = "Requirements", desc = "Requires Level 20, Requires Fishing (100), Classes: ..., Requires ... reputation.",
      cond = { "unmet", "Only when not met" } },
    { key = "itemlevel", name = "Item level", desc = "Item Level 25." },
    { key = "effects", name = "Equip / Use / Chance on hit", desc = "The green lines: what it does when worn, used or on a hit, and its charges." },
    { key = "set", name = "Item set", desc = "The set's name, its pieces and bonuses." },
    { key = "madeby", name = "Made by", desc = "<Made by ...>" },
    { key = "flavor", name = "Flavor text", desc = "The gold quote some items carry." },
    { key = "sell", name = "Sell price", desc = "What the item data says a vendor pays (see Real vendor price for what the server actually pays)." },
}

-- Lines the suite adds, from data it has. Off until added in the editor.
IT.EXTRAS = {
    { key = "x:vendor", name = "Real vendor price",
      desc = "What a vendor really paid when you last sold one - Forever's server sometimes pays less than the item data says. Shows once you've sold one; the whole stack's worth when it's a stack." },
    { key = "x:nodisenchant", name = "Can't be disenchanted",
      desc = "Gear the game won't let an enchanter break down, from ForeverForge's own list." },
    { key = "x:upgrade", name = "Stat change vs what you wear",
      desc = "Your three ranked stats (Core > Upgrades) against what you have on in that slot: +5 | +3 | -1, green better, red worse." },
    { key = "x:itemid", name = "Item ID", desc = "The item's ID number." },
    { key = "x:shops", name = "Where to buy",
      desc = "\"Sold by\" the nearest vendor known to sell it, with its zone and price - or how many vendors do. The vendors are the ones you and other ForeverForge players have opened (Core > Automations > Where to buy)." },
    { key = "x:alts", name = "Your other characters", alts = true,
      desc = "How many you have, then your alts: who has it and where (worn, bags, keyring, bank), how old each count is, the account and guild banks, and \"Upgrade for\" lines for gear that beats what an alt wears (unless placed as rows of their own below). Hold the alt key (Shift) for every alt. Placed here, it isn't added again at the bottom; hidden here, it doesn't show at all." },
    { key = "x:altupgrade", name = "Upgrade for your alts", alts = true,
      desc = "\"Upgrade for Brandy Mae (Warlock 24): +6 Int\" for gear that beats what an alt wears, and \"Bigger bag for\" on bags. Hold the alt key for every alt and the ones that can't wear it yet." },
    { key = "x:altuse", name = "Which alts can use it", alts = true,
      desc = "When you can't use an item (its Requires line is red): which alts can. Also your alts' quests that need it, who can open a lockbox, and who learned a mount." },
    { key = "x:altrecipe", name = "Recipes on your alts", alts = true,
      desc = "Who of your alts can learn a recipe, and with the alt key held who can make the item and whose recipes use it." },
}

-- Dividers: rows of their own, as many as you like.
IT.DIVIDERS = {
    { key = "fancy", name = "Divider: fancy", desc = "Two fading lines with a small diamond - the suite's own." },
    { key = "plain", name = "Divider: plain", desc = "Blizzard's plain divider line." },
    { key = "gap", name = "Divider: gap", desc = "An empty line." },
}

IT.BY_KEY = {}
for _, k in ipairs(IT.KINDS) do IT.BY_KEY[k.key] = k end
for _, k in ipairs(IT.EXTRAS) do IT.BY_KEY[k.key] = k; k.extra = true end

--- A fresh copy of the rows as they ship: Blizzard's lines, in its order.
function IT.DefaultRows()
    local out = {}
    for _, k in ipairs(IT.KINDS) do out[#out + 1] = { key = k.key, vis = "always" } end
    return out
end

--- The rows, in order: the saved list (unknown keys dropped), with any
--- Blizzard kind it lacks put back where it ships, and the name first.
function IT.Rows()
    local saved = get("itemtip.rows", nil)
    if type(saved) ~= "table" or #saved == 0 then return IT.DefaultRows() end
    local out, seen = {}, {}
    for _, r in ipairs(saved) do
        if type(r) == "table" and (r.key == "div" or (IT.BY_KEY[r.key] and not seen[r.key])) then
            if r.key ~= "div" then seen[r.key] = true end
            out[#out + 1] = F.CopyTable and F.CopyTable(r) or r
        end
    end
    for i, k in ipairs(IT.KINDS) do
        if not seen[k.key] then table.insert(out, math.min(i, #out + 1), { key = k.key, vis = "always" }) end
    end
    -- The name is always first.
    for i, r in ipairs(out) do
        if r.key == "name" and i ~= 1 then table.remove(out, i) table.insert(out, 1, r) break end
    end
    return out
end

function IT.SaveRows(rows)
    local out = {}
    for i, r in ipairs(rows or {}) do
        out[i] = { key = r.key, vis = r.vis, style = r.style, font = r.font, size = r.size, lc = r.lc, rc = r.rc }
    end
    local s = store()
    if s then s:Set("itemtip.rows", out) end
end

function IT.ResetRows()
    local s = store()
    if s then s:Set("itemtip.rows", nil) end
end

------------------------------------------------------------ Line kinds

local LT = (Enum and Enum.TooltipDataLineType) or {}

-- Line types the game names, straight to a kind.
local BY_TYPE = {}
local function byType(name, kind) if LT[name] then BY_TYPE[LT[name]] = kind end end
byType("ItemName", "name")
byType("ItemBinding", "binding")
byType("EquipSlot", "slot")
byType("ItemLevel", "itemlevel")
byType("SellPrice", "sell")
byType("FlavorText", "flavor")
byType("UsageRequirement", "requires")
byType("ItemSpellTriggerOnUse", "effects")
byType("ItemSpellTriggerOnEquip", "effects")
byType("ItemSpellTriggerOnProc", "effects")
byType("ItemSpellTriggerLearn", "effects")
byType("ItemEnchantmentPermanent", "stats")

-- A tooltip with any of these is left to Blizzard: they draw more than text.
local HANDS_OFF = {}
for _, n in ipairs({ "NestedBlock", "GemSocket", "GemSocketEnchantment", "AzeriteEssenceSlot",
    "AzeriteEssencePower", "LearnableSpell" }) do
    if LT[n] then HANDS_OFF[LT[n]] = true end
end

--- A Lua pattern from one of the game's format strings ("Durability %d / %d").
local function pat(fmt)
    if type(fmt) ~= "string" or fmt == "" then return nil end
    local p = fmt:gsub("%%%d?%$?[sdf]", "\001"):gsub("%%%.%d[sdf]", "\001")
    p = p:gsub("([%(%)%.%+%-%*%?%[%]%^%$%%])", "%%%1"):gsub("\001", "(.-)")
    return "^" .. p .. "$"
end

-- Text templates, by kind, built once the game's strings are there.
local TEMPLATES
local function templates()
    if TEMPLATES then return TEMPLATES end
    TEMPLATES = {}
    local function add(kind, ...)
        for _, name in ipairs({ ... }) do
            local p = pat(_G[name])
            if p then TEMPLATES[#TEMPLATES + 1] = { p, kind, name } end
        end
    end
    add("binding", "ITEM_BIND_ON_PICKUP", "ITEM_BIND_ON_EQUIP", "ITEM_BIND_ON_USE", "ITEM_SOULBOUND",
        "ITEM_ACCOUNTBOUND", "ITEM_BNETACCOUNTBOUND", "ITEM_BIND_TO_ACCOUNT", "ITEM_BIND_TO_BNETACCOUNT")
    add("quest", "ITEM_BIND_QUEST", "ITEM_STARTS_QUEST")
    add("unique", "ITEM_UNIQUE", "ITEM_UNIQUE_EQUIPPABLE", "ITEM_UNIQUE_MULTIPLE")
    add("damage", "DAMAGE_TEMPLATE", "DAMAGE_TEMPLATE_WITH_SCHOOL", "SINGLE_DAMAGE_TEMPLATE",
        "SINGLE_DAMAGE_TEMPLATE_WITH_SCHOOL", "PLUS_DAMAGE_TEMPLATE", "PLUS_DAMAGE_TEMPLATE_WITH_SCHOOL")
    add("dps", "DPS_TEMPLATE")
    add("armor", "ARMOR_TEMPLATE", "SHIELD_BLOCK_TEMPLATE")
    add("durability", "DURABILITY_TEMPLATE")
    add("requires", "ITEM_MIN_LEVEL", "ITEM_REQ_SKILL", "ITEM_MIN_SKILL", "ITEM_CLASSES_ALLOWED",
        "ITEM_RACES_ALLOWED", "ITEM_REQ_REPUTATION", "ITEM_REQ_SPECIALIZATION", "ITEM_REQ_ARENA_RATING")
    add("itemlevel", "ITEM_LEVEL")
    add("effects", "ITEM_SPELL_TRIGGER_ONEQUIP", "ITEM_SPELL_TRIGGER_ONUSE", "ITEM_SPELL_TRIGGER_ONPROC",
        "ITEM_SPELL_CHARGES", "ITEM_SPELL_CHARGES_NONE")
    add("set", "ITEM_SET_NAME", "ITEM_SET_BONUS", "ITEM_SET_BONUS_GRAY")
    add("madeby", "ITEM_CREATED_BY", "ITEM_WRAPPED_BY")
    add("slot", "CONTAINER_SLOTS", "ITEM_CONTAINER_SLOTS")
    add("stats", "ITEM_RESIST_SINGLE", "ITEM_RESIST_ALL")
    return TEMPLATES
end

--- Triggers ("Equip:", "Use:") start a line rather than fill a template.
local PREFIXES
local function prefixes()
    if PREFIXES then return PREFIXES end
    PREFIXES = {}
    for _, name in ipairs({ "ITEM_SPELL_TRIGGER_ONEQUIP", "ITEM_SPELL_TRIGGER_ONUSE", "ITEM_SPELL_TRIGGER_ONPROC" }) do
        local s = _G[name]
        if type(s) == "string" and s ~= "" then PREFIXES[#PREFIXES + 1] = s end
    end
    return PREFIXES
end

local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

--- The kind of one line (nil = stays with the line above).
local function kindOf(ld)
    local k = BY_TYPE[ld.type]
    if k then return k end
    -- The sell price carries its copper, and no text.
    if ld.price and not ld.leftText then return "sell" end
    local text = ld.leftText
    if type(text) ~= "string" or text == "" or isSecret(text) then return nil end
    local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    for _, t in ipairs(templates()) do
        if plain:match(t[1]) then return t[2] end
    end
    for _, p in ipairs(prefixes()) do
        if plain:sub(1, #p) == p then return "effects" end
    end
    -- "+5 Agility" / "-2 Spirit": a stat.
    if plain:match("^[%+%-]%d") then return "stats" end
    return nil
end
IT.KindOf = kindOf

--- Shown in red: a requirement you don't meet.
local function isRed(c)
    if type(c) ~= "table" then return false end
    local r, g, b = c.r or c[1], c.g or c[2], c.b or c[3]
    return type(r) == "number" and r > 0.85 and (g or 1) < 0.35 and (b or 1) < 0.35
end

--- Durability below its maximum.
local function damaged(ld)
    local p = pat(_G.DURABILITY_TEMPLATE)
    local text = type(ld.leftText) == "string" and ld.leftText or ""
    local cur, max = text:match(p or "(%d+)%D+(%d+)")
    cur, max = tonumber(cur), tonumber(max)
    return cur and max and cur < max or false
end

--------------------------------------------------------------- Dividers

-- The suite's fancy divider: two teal lines fading out from a diamond.
local TEAL = { 0.31, 0.84, 0.82, 0.7 }
local PLAIN_DIVIDER = "Interface\\Common\\UI-TooltipDivider-Transparent"

local function gradient(t, from, to)
    local r, g, b = TEAL[1], TEAL[2], TEAL[3]
    local ok = CreateColor and pcall(t.SetGradient, t, "HORIZONTAL", CreateColor(r, g, b, from), CreateColor(r, g, b, to))
    if not ok then t:SetVertexColor(r, g, b, (from + to) / 2) end
end

local function styleDivider(d, style)
    if d.fgStyle == style then return end
    d.fgStyle = style
    if style == "plain" then
        d:SetHeight(13)
        if not d.line then
            d.line = d:CreateTexture(nil, "ARTWORK")
            d.line:SetTexture(PLAIN_DIVIDER)
            d.line:SetAllPoints(d)
        end
        d.line:Show()
        if d.left then d.left:Hide() d.right:Hide() d.diamond:Hide() end
    else
        d:SetHeight(7)
        if not d.left then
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
        d.left:Show() d.right:Show() d.diamond:Show()
        if d.line then d.line:Hide() end
    end
end

------------------------------------------------------------ Per tooltip

-- Only these: the item tooltip and a clicked link's. (Comparison tooltips
-- keep Blizzard's lines, so the two read alike side by side.)
local TIPS = { GameTooltip = true, ItemRefTooltip = true }
local state = setmetatable({}, { __mode = "k" })

local function stateOf(tip)
    local st = state[tip]
    if not st then
        st = { lines = {}, dividers = {}, used = 0, restyled = {} }
        state[tip] = st
    end
    return st
end

local function tipName(tip)
    local ok, n = pcall(tip.GetName, tip)
    return ok and n or nil
end

local function addDivider(tip, st, style)
    tip:AddLine(" ")
    if style == "gap" then return end
    local name = tipName(tip)
    local fs = name and _G[name .. "TextLeft" .. tip:NumLines()]
    if not fs then return end
    st.used = st.used + 1
    local d = st.dividers[st.used]
    if not d then
        d = CreateFrame("Frame", nil, tip)
        st.dividers[st.used] = d
    end
    styleDivider(d, style == "plain" and "plain" or "fancy")
    d:ClearAllPoints()
    d:SetPoint("LEFT", fs, "LEFT", 0, 0)
    d:SetPoint("RIGHT", tip, "RIGHT", -10, 0)
    d:Show()
end

--- A row's font, size and colors on the lines it just drew (from..now).
local function restyle(tip, st, from, row)
    local n = tip:NumLines()
    if n < from then return end
    local path = row.font and M and M.Fetch and M:Fetch("font", row.font)
    local size = tonumber(row.size)
    -- A size of yours, at the suite's text size (core general.textSize).
    if size and M and M.TextSize then size = M:TextSize(size) end
    local name = tipName(tip)
    if not name then return end
    for i = from, n do
        for side, col in pairs({ TextLeft = row.lc, TextRight = row.rc }) do
            local fs = _G[name .. side .. i]
            if fs then
                if path or size then
                    local curPath, curSize, flags = fs:GetFont()
                    if not st.restyled[fs] then
                        st.restyled[fs] = { curPath, curSize, flags or "", fs:GetFontObject() }
                    end
                    fs:SetFont(path or curPath, size or curSize, flags or "")
                end
                if type(col) == "table" and col.r then fs:SetTextColor(col.r, col.g, col.b) end
            end
        end
    end
end

local function unstyle(st)
    for fs, was in pairs(st.restyled) do
        if type(was) == "table" then
            if was[4] then pcall(fs.SetFontObject, fs, was[4]) end
            if was[1] then pcall(fs.SetFont, fs, was[1], was[2], was[3]) end
        end
    end
    wipe(st.restyled)
end

local WHITE = { r = 1, g = 1, b = 1 }
local function color(c) return c or (NORMAL_FONT_COLOR or WHITE) end

--- One of Blizzard's lines, drawn as the game would.
local function drawLine(tip, ld)
    if ld.type == LT.SellPrice or (ld.price and not ld.leftText) then
        if ld.price and not tip.isShopping and GameTooltip_OnTooltipAddMoney then
            pcall(GameTooltip_OnTooltipAddMoney, tip, ld.price, ld.maxPrice)
        end
        return
    end
    local left, right = ld.leftText, ld.rightText
    if right and GameTooltip_AddColoredDoubleLine then
        GameTooltip_AddColoredDoubleLine(tip, left or "", right, color(ld.leftColor), color(ld.rightColor),
            ld.wrapText or false, ld.leftOffset)
    elseif right then
        local a, b = color(ld.leftColor), color(ld.rightColor)
        tip:AddDoubleLine(left or "", right, a.r, a.g, a.b, b.r, b.g, b.b)
    elseif left and GameTooltip_AddColoredLine then
        GameTooltip_AddColoredLine(tip, left, color(ld.leftColor), ld.wrapText or false, ld.leftOffset)
    elseif left then
        local c = color(ld.leftColor)
        tip:AddLine(left, c.r, c.g, c.b, ld.wrapText or false)
    end
end

------------------------------------------------------------- Extra lines

local GRAY = { 0.6, 0.6, 0.6 }
local function money(c)
    if GetCoinTextureString then return GetCoinTextureString(c) end
    return tostring(c)
end

-- Each: function(tip, ctx, check) draws its line(s) and returns true; with
-- `check` it only says whether it has anything to draw.
local EXTRA = {}

EXTRA["x:vendor"] = function(tip, ctx, check)
    if not (F.VendorPriceLearned and ctx.id) then return false end
    local each = F.VendorPriceLearned(ctx.id)
    if not each or each <= 0 then return false end
    if check then return true end
    local n = ctx.count or 1
    tip:AddDoubleLine("Vendor pays", money(each * n) .. (n > 1 and (" (" .. money(each) .. " each)") or ""),
        1, 0.82, 0, 1, 1, 1)
    return true
end

EXTRA["x:nodisenchant"] = function(tip, ctx, check)
    if not (F.NoDisenchant and ctx.id and F.NoDisenchant(ctx.id)) then return false end
    if check then return true end
    tip:AddLine("Can't be disenchanted", GRAY[1], GRAY[2], GRAY[3])
    return true
end

EXTRA["x:upgrade"] = function(tip, ctx, check)
    local UP = F.Upgrade
    if not (UP and UP.Compare and ctx.link) then return false end
    local ok, deltas = pcall(UP.Compare, UP, ctx.link)
    if not ok or type(deltas) ~= "table" or #deltas == 0 then return false end
    if check then return true end
    local parts, labels = {}, {}
    for _, d in ipairs(deltas) do
        local v = d.delta or 0
        local txt = (math.abs(v - math.floor(v)) > 0.001) and string.format("%+.1f", v) or string.format("%+d", v)
        if v == 0 then txt = "0" end
        local c = v > 0 and "|cff40ff40" or (v < 0 and "|cffff4040" or "|cff999999")
        parts[#parts + 1] = c .. txt .. "|r"
        labels[#labels + 1] = d.short or "?"
    end
    tip:AddDoubleLine(table.concat(labels, " | "), table.concat(parts, "  |  "), GRAY[1], GRAY[2], GRAY[3], 1, 1, 1)
    return true
end

-- The You / Alts block (Core/AltTooltip.lua), drawn here instead of at
-- the bottom - without the parts placed as rows of their own (ctx.altSkip).
EXTRA["x:alts"] = function(tip, ctx, check)
    local A = F.Alts
    if not (A and A.DrawItemBlock and ctx.id) then return false end
    local item = ctx.link or ctx.id
    -- (ctx.altMemo: the check and the draw share one working-out.)
    if check then
        return A:DrawItemBlock(tip, item, { link = ctx.link, check = true, skip = ctx.altSkip, memo = ctx.altMemo })
            and true or false
    end
    return (A:DrawItemBlock(tip, item, { link = ctx.link, skip = ctx.altSkip, memo = ctx.altMemo }) or 0) > 0
end

-- One more part of that block as a row of its own (AltTooltip AT.ROW_PARTS).
local function altPart(key)
    return function(tip, ctx, check)
        local A, AT = F.Alts, F.AltTooltip
        local parts = AT and AT.ROW_PARTS and AT.ROW_PARTS[key]
        if not (A and A.DrawItemBlock and ctx.id and parts) then return false end
        local set = {}
        for _, p in ipairs(parts) do set[p] = true end
        local o = { link = ctx.link, parts = set, row = true, you = false, check = check or nil, memo = ctx.altMemo }
        if check then return A:DrawItemBlock(tip, ctx.link or ctx.id, o) and true or false end
        return (A:DrawItemBlock(tip, ctx.link or ctx.id, o) or 0) > 0
    end
end
EXTRA["x:altupgrade"] = altPart("x:altupgrade")
EXTRA["x:altuse"] = altPart("x:altuse")
EXTRA["x:altrecipe"] = altPart("x:altrecipe")

--- The alt key (Core » Your characters: Shift or Alt) held.
local function altKeyHeld()
    local A = F.Alts
    if not (A and A.KeyHeld) then return false end
    local ok, held = pcall(A.KeyHeld, A)
    return ok and held and true or false
end

-- Where to buy (Core/Shops.lua, 2.9.0): the nearest vendor known to sell it.
EXTRA["x:shops"] = function(tip, ctx, check)
    local S = F.Shops
    if not (S and S.TooltipLine and ctx.id) then return false end
    local line = S.TooltipLine(ctx.id)
    if not line then return false end
    if check then return true end
    tip:AddLine(line, 1, 1, 1, true)
    return true
end

EXTRA["x:itemid"] = function(tip, ctx, check)
    if not ctx.id then return false end
    if check then return true end
    tip:AddDoubleLine("Item ID", tostring(ctx.id), GRAY[1], GRAY[2], GRAY[3], 1, 1, 1)
    return true
end

------------------------------------------------------------- Building

--- Should this tooltip build take its lines? Item tooltips only, while the
--- builder is on, never in one we leave to Blizzard.
local function wants(tip, data)
    if not IT.Enabled() then return false end
    local name = tipName(tip)
    if not (name and TIPS[name]) or tip.isShopping then return false end
    if type(data) ~= "table" or type(data.lines) ~= "table" then return false end
    for _, ld in ipairs(data.lines) do
        if HANDS_OFF[ld.type] then return false end
    end
    return true
end

local function onPre(tip, data)
    local st = stateOf(tip)
    wipe(st.lines)
    st.taking = wants(tip, data)
    st.data = data
end

--- Every line of a build we're taking: kept with its kind, not drawn.
local function onLine(tip, ld)
    local st = state[tip]
    if not (st and st.taking) or type(ld) ~= "table" then return false end
    local kind = kindOf(ld)
    if not kind then
        local prev = st.lines[#st.lines]
        kind = prev and prev.kind or "name"
    end
    st.lines[#st.lines + 1] = { ld = ld, kind = kind }
    return true
end

--- Draw the taken lines in your order, with dividers and extras.
local function build(tip, data)
    local st = state[tip]
    if not (st and st.taking) then return end
    st.taking = false
    -- Another addon's lines already here (one hooked before us): kept, and
    -- put back below ours.
    local carried = {}
    local name = tipName(tip)
    if tip:NumLines() > 0 and name then
        for i = 1, tip:NumLines() do
            local l, r = _G[name .. "TextLeft" .. i], _G[name .. "TextRight" .. i]
            local lt = l and l:IsShown() and l:GetText()
            local rt = r and r:IsShown() and r:GetText()
            if lt or rt then
                local lr, lg, lb = l:GetTextColor()
                local rr, rg, rb = 1, 1, 1
                if r then rr, rg, rb = r:GetTextColor() end
                carried[#carried + 1] = { lt or "", rt, lr, lg, lb, rr, rg, rb }
            end
        end
        tip:ClearLines()
    end

    local byKind = {}
    for _, e in ipairs(st.lines) do
        byKind[e.kind] = byKind[e.kind] or {}
        table.insert(byKind[e.kind], e.ld)
    end

    -- altMemo: the alt rows' lines, worked out once per build (each row is
    -- asked twice: whether it has anything, then to draw it).
    local ctx = { id = data and data.id, link = nil, count = 1, altMemo = {} }
    if tip.GetItem then
        local ok, _, link, id = pcall(tip.GetItem, tip)
        if ok then
            if link and not isSecret(link) then ctx.link = link end
            if type(id) == "number" and not isSecret(id) then ctx.id = id end
        end
    end
    if type(ctx.id) ~= "number" then ctx.id = nil end

    local detail = detailHeld()
    local altHeld = altKeyHeld()
    st.hasKeyRows, st.hasAltKeyRows = false, false
    local drewAny, pendingDiv = false, nil
    local rows = IT.Rows()
    -- Your alts' parts placed as rows of their own: the "Your other
    -- characters" row (and the block at the bottom) leaves them out.
    local AT = F.AltTooltip
    local placedParts = {}
    for _, row in ipairs(rows) do
        local parts = row.key ~= "x:alts" and AT and AT.ROW_PARTS and AT.ROW_PARTS[row.key]
        for _, p in ipairs(parts or {}) do placedParts[p] = true end
    end
    ctx.altSkip = next(placedParts) and placedParts or nil
    for _, row in ipairs(rows) do
        if row.key == "div" then
            -- Only between things: held until the next line is drawn.
            if row.vis ~= "hide" and (row.vis ~= "key" or detail) and (row.vis ~= "altkey" or altHeld) and drewAny then
                pendingDiv = row.style or "fancy"
            end
            if row.vis == "key" then st.hasKeyRows = true end
            if row.vis == "altkey" then st.hasAltKeyRows = true end
        else
            if row.vis == "key" then st.hasKeyRows = true end
            if row.vis == "altkey" then st.hasAltKeyRows = true end
            local show = row.key == "name" or row.vis == "always" or row.vis == "damaged" or row.vis == "unmet"
                or (row.vis == "key" and detail) or (row.vis == "altkey" and altHeld)
            if show then
                local list = {}
                if IT.BY_KEY[row.key] and IT.BY_KEY[row.key].extra then
                    list = { true }
                else
                    for _, ld in ipairs(byKind[row.key] or {}) do
                        local keep = true
                        if row.vis == "damaged" and row.key == "durability" then keep = damaged(ld) end
                        if row.vis == "unmet" and row.key == "requires" then
                            keep = isRed(ld.leftColor) or isRed(ld.rightColor)
                        end
                        if keep then list[#list + 1] = ld end
                    end
                end
                if #list > 0 then
                    local fn = EXTRA[row.key]
                    local has = true
                    if fn then
                        local ok, yes = pcall(fn, tip, ctx, true)
                        has = ok and yes or false
                    end
                    if has and pendingDiv then addDivider(tip, st, pendingDiv) pendingDiv = nil end
                    local from = tip:NumLines() + 1
                    local drew = false
                    if has and fn then
                        local ok, did = pcall(fn, tip, ctx)
                        drew = ok and did or false
                    elseif has then
                        for _, ld in ipairs(list) do drawLine(tip, ld) end
                        drew = true
                    end
                    if drew then
                        drewAny = true
                        restyle(tip, st, from, row)
                    end
                end
            end
        end
    end

    for _, c in ipairs(carried) do
        if c[2] then tip:AddDoubleLine(c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8])
        else tip:AddLine(c[1], c[3], c[4], c[5], true) end
    end
    -- "Your other characters" is a row here: its place (or hidden) is
    -- yours, so nothing adds the block again further down.
    for _, row in ipairs(rows) do
        if row.key == "x:alts" then tip.fgInventoryDrawn = true break end
    end
    tip.fgAltSkip = ctx.altSkip
    st.item = ctx.id
    tip:Show()
end

local function cleared(tip)
    local st = state[tip]
    if not st then return end
    st.used = 0
    for _, d in ipairs(st.dividers) do d:Hide() end
    unstyle(st)
end

------------------------------------------------------------------ Hooks

local P = TooltipDataProcessor
local T = Enum and Enum.TooltipDataType
if P and P.AddTooltipPreCall and P.AddLinePreCall and P.AddTooltipPostCall and T and T.Item then
    P.AddTooltipPreCall(T.Item, function(tip, data)
        local ok, err = pcall(onPre, tip, data)
        if not ok then
            local st = state[tip]
            if st then st.taking = false end
            if not IT.errored then IT.errored = true F.Errors.Caught("item tooltip", err) end
        end
    end)
    for _, v in pairs(LT) do
        if type(v) == "number" then
            P.AddLinePreCall(v, function(tip, ld)
                local ok, took = pcall(onLine, tip, ld)
                return ok and took or false
            end)
        end
    end
    P.AddTooltipPostCall(T.Item, function(tip, data)
        local ok, err = pcall(build, tip, data)
        if not ok then
            local st = state[tip]
            if st then st.taking = false end
            if not IT.errored then IT.errored = true F.Errors.Caught("item tooltip", err) end
        end
    end)
    IT.hooked = true
end

-- The alt key's two sides, by its setting's value (Core/Alts.lua DetailKey).
local ALT_KEYS = { LSHIFT = "shift", RSHIFT = "shift", LALT = "alt", RALT = "alt" }

local hookEv = CreateFrame("Frame")
hookEv:RegisterEvent("PLAYER_LOGIN")
hookEv:RegisterEvent("MODIFIER_STATE_CHANGED")
hookEv:SetScript("OnEvent", function(_, event, key)
    if event == "PLAYER_LOGIN" then
        for name in pairs(TIPS) do
            local tip = _G[name]
            if tip and tip.HookScript then tip:HookScript("OnTooltipCleared", cleared) end
        end
    elseif key == "LCTRL" or key == "RCTRL" then
        -- The detail key over an item with rows on Ctrl: redraw.
        local tip = GameTooltip
        local st = tip and state[tip]
        if st and st.hasKeyRows and tip:IsShown() and tip.RefreshData then pcall(tip.RefreshData, tip) end
    elseif ALT_KEYS[key] then
        -- The alt key over an item with rows shown only while it's held.
        local A = F.Alts
        local which = A and A.DetailKey and A:DetailKey()
        if ALT_KEYS[key] ~= which then return end
        for name in pairs(TIPS) do
            local tip = _G[name]
            local st = tip and state[tip]
            if st and st.hasAltKeyRows and tip:IsShown() and tip.RefreshData then pcall(tip.RefreshData, tip) end
        end
    end
end)

-- For the test harness: the three steps of a build.
IT.Steps = { pre = onPre, line = onLine, build = build, cleared = cleared }
