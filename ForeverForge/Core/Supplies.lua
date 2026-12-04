--[[---------------------------------------------------------------------------
    ForeverForge - Core/Supplies.lua

    Low supply warnings (Tweaks page): a calm note on screen and a line in
    chat when something you need runs low -

      Ammo         arrows or bullets, for a bow, gun or crossbow
      Reagents     soul shards, and the reagent of each spell you know
                   that uses one up (Ankh, Rune of Teleportation...)
      Durability   the most worn item you have on
      Pet food     hunters: the food your pet eats (2.9.0), counted while
                   it's out; the chat line names the nearest vendor known
                   to sell food it eats (Core/Shops.lua)

    Each one speaks once as it drops below its line, and once more after
    you log in. The chat line adds where else you have some (your bank,
    an alt - F.Vendor.LowNote, when the shop window's setting is on). Never mid-fight: nothing is checked in combat, and the
    check runs when the fight is over. The UI module's Shoot pill reads the
    ammo count and line from here too (SU.Ammo).

    Your other characters (2.0, GAP-10): the repair bill a repair shop
    quotes is saved with this character (F.Alts section "repair", read
    stamp at.repair), and the login check adds one chat line for your
    included alts whose gear was under the durability line at their last
    read (core's AltCapture saves the worst slot at logout) - with the
    age of that read (supply.altDurability, on by default).

      SU.RepairEstimate(key) -> copper, at, scaled | nil
      SU.AltDurabilityLine() -> "Your alts' gear: Brandy Mae 12% (2d) ·
                                ..." | nil

    Also on the Tweaks page: keep your best ammo loaded. A bow or gun only
    shoots what's in the ammo slot, so after buying better ammo, or when a
    stack type runs out, the best usable ammo you carry goes in for you
    (SU.LoadBestAmmo). The shop's ammo purchase ends with the same check,
    and uses the same "better ammo" rule (SU.BetterAmmo).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local SU = {}
F.Supplies = SU

local function store() return F.Config:GetStore("core") end
local function opt(key, fallback) return store():Get("supply." .. key, fallback) end

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

---------------------------------------------------------------- Ammo

local AMMO_SLOT, RANGED_SLOT = 0, 18     -- INVSLOT_AMMO, INVSLOT_RANGED
local WEAPON, PROJECTILE = 2, 6          -- item classes
-- Weapon subclasses that fire ammo, and the ammo subclass each takes:
-- bows and crossbows arrows (2), guns bullets (3). Thrown and wands none.
local AMMO_FOR = { [2] = 2, [18] = 2, [3] = 3 }

local function classOf(itemID)
    if not itemID then return nil end
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if type(get) ~= "function" then return nil end
    local ok, _, _, _, _, _, classID, subID = pcall(get, itemID)
    if ok then return classID, subID end
end

--- The ammo the ranged weapon you have on fires (2 arrows, 3 bullets),
--- or nil when it takes none.
function SU.AmmoKind()
    local classID, subID = classOf(call(GetInventoryItemID, "player", RANGED_SLOT))
    if classID ~= WEAPON then return nil end
    return AMMO_FOR[subID]
end

--- Ammo left: the game's count of the ammo you have in the ammo slot. If
--- this client shows no ammo slot, the matching arrows or bullets in your
--- bags - so a missing slot never reads as "out of ammo".
function SU.AmmoCount(kind)
    kind = kind or SU.AmmoKind()
    if not kind then return nil end
    if call(GetInventoryItemID, "player", AMMO_SLOT) then
        return tonumber(call(GetInventoryItemCount, "player", AMMO_SLOT)) or 0
    end
    local C, n = C_Container, 0
    if not C then return 0 end
    for _, bag in ipairs(F.API.PlayerBags()) do
        for slot = 1, call(C.GetContainerNumSlots, bag) or 0 do
            local info = call(C.GetContainerItemInfo, bag, slot)
            if info and info.itemID then
                local c, s = classOf(info.itemID)
                if c == PROJECTILE and s == kind then n = n + (info.stackCount or 1) end
            end
        end
    end
    return n
end

--- For the Shoot pill: ammo left, whether that's under the warning line,
--- and the kind. nil when the weapon you have on takes no ammo.
function SU.Ammo()
    local kind = SU.AmmoKind()
    if not kind then return nil end
    local n = SU.AmmoCount(kind) or 0
    return n, n < (tonumber(opt("ammoBelow", 200)) or 200), kind
end

--- Is item `id` ammo of `kind` (2 arrows, 3 bullets)?
function SU.IsAmmo(id, kind)
    local classID, subID = classOf(id)
    return classID == PROJECTILE and subID == kind
end

--- The ammo slot, on a client that has one (nil otherwise).
function SU.AmmoSlot()
    if type(GetInventorySlotInfo) ~= "function" then return nil end
    local ok, slot = pcall(GetInventorySlotInfo, "AmmoSlot")
    if ok and type(slot) == "number" then return slot end
end

--- The damage per second an ammo item adds ("Adds 3.5 damage per
--- second" on its tooltip), or nil when it can't be read (yet).
local dpsCache = {}
local dpsPattern
local function ammoDpsPattern()
    if dpsPattern then return dpsPattern end
    local t = _G.AMMO_DAMAGE_TEMPLATE
    if type(t) == "string" and t:find("%s", 1, true) then
        -- The game's own wording, any language: "Adds %s damage per second".
        local p = t:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "([%%d%%.,]+)")
        dpsPattern = p
    else
        dpsPattern = "([%d%.,]+) damage per second"
    end
    return dpsPattern
end

function SU.AmmoDPS(link)
    if type(link) ~= "string" then return nil end
    local hit = dpsCache[link]
    if hit then return hit end
    local get = C_TooltipInfo and C_TooltipInfo.GetHyperlink
    if type(get) ~= "function" then return nil end
    local ok, data = pcall(get, link)
    if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    local pat = ammoDpsPattern()
    for _, ln in ipairs(data.lines) do
        local t = type(ln) == "table" and ln.leftText
        if type(t) == "string" and not (issecretvalue and issecretvalue(t)) then
            local n = t:match(pat)
            n = n and tonumber((n:gsub(",", ".")))
            if n then
                dpsCache[link] = n
                return n
            end
        end
    end
    return nil
end

--- The one "better ammo" rule, shared with the shop: more damage per
--- second, when both tooltips say. Else (old rule) a higher required
--- level, then a higher item level. `a` and `b` are item data with link,
--- minLevel and ilvl (the shop's V.ItemData, or ammoData below).
--- Level alone got it wrong: Feathered Arrows (9.4 dps, a quest reward
--- with no level) lost to vendor Sharp Arrows (3.5 dps, level 10) and were
--- swapped out of the ammo slot (CurseForge comment, 10-05).
function SU.BetterAmmo(a, b)
    local da, db = SU.AmmoDPS(a.link), SU.AmmoDPS(b.link)
    if da and db then
        if da ~= db then return da > db end
    elseif da or db then
        -- Only one known (a tooltip still loading): never call it better -
        -- nothing gets swapped on a guess.
        return false
    end
    if a.minLevel ~= b.minLevel then return a.minLevel > b.minLevel end
    return a.ilvl > b.ilvl
end

--- Name, link and levels of an ammo item; nil until the game has it.
local function ammoData(id)
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if type(fn) ~= "function" or not id then return nil end
    local ok, name, link, _, ilvl, minLevel = pcall(fn, id)
    if not ok or not name then return nil end
    return { name = name, link = link, ilvl = ilvl or 0, minLevel = minLevel or 0 }
end

---------------------------------------------------------------- Reagents

-- Spells that use up a reagent, and the reagent. Only spells the
-- character knows count, so a level 12 mage hears nothing about runes;
-- `replacedBy` is a higher rank that takes a different reagent. The
-- names are only for when the game hasn't loaded the item yet.
local REAGENTS = {
    { item = 6265,  name = "Soul Shard",            spells = { 697, 693, 6201 } },   -- Voidwalker, soulstone, healthstone
    { item = 17030, name = "Ankh",                  spells = { 20608 } },            -- Reincarnation
    { item = 17031, name = "Rune of Teleportation", spells = { 3561, 3562, 3563, 3565, 3566, 3567 } },
    { item = 17032, name = "Rune of Portals",       spells = { 10059, 11416, 11417, 11418, 11419, 11420 } },
    { item = 17020, name = "Arcane Powder",         spells = { 23028 } },            -- Arcane Brilliance
    { item = 5140,  name = "Flash Powder",          spells = { 1856 } },             -- Vanish
    { item = 17033, name = "Symbol of Divinity",    spells = { 19752 } },            -- Divine Intervention
    { item = 17034, name = "Maple Seed",            spells = { 20484 }, replacedBy = { 20739 } },   -- Rebirth 1
    { item = 17035, name = "Stranglethorn Seed",    spells = { 20739 } },            -- Rebirth 2
    { item = 17028, name = "Holy Candle",           spells = { 21562 } },            -- Prayer of Fortitude
}

local function knows(spellID)
    if type(IsPlayerSpell) == "function" then return call(IsPlayerSpell, spellID) and true or false end
    return call(IsSpellKnown, spellID) and true or false
end

local function knowsAny(list)
    for _, id in ipairs(list or {}) do
        if knows(id) then return true end
    end
    return false
end

local function itemCount(itemID)
    return tonumber(call((C_Item and C_Item.GetItemCount) or GetItemCount, itemID)) or 0
end

local function itemName(r)
    return call(C_Item and C_Item.GetItemNameByID, r.item) or r.name
end

---------------------------------------------------------------- Pet food

-- Hunters (2.9.0): the food in your bags your pet eats - the game says
-- which (C_PetInfo.CanPetEatItem), so it's only counted while your pet is
-- out. The chat line names the nearest shop known to sell food it eats
-- (Core/Shops.lua).

--- Food in your bags your pet can eat: how many, or nil when no hunter's
--- pet is out (or the game can't say).
function SU.PetFood()
    local S = F.Shops
    if not (S and S.HunterPetOut and S.HunterPetOut()) then return nil end
    if not (C_PetInfo and C_PetInfo.CanPetEatItem) or not C_Container then return nil end
    local eats, n = {}, 0
    for _, bag in ipairs(F.API.PlayerBags()) do
        for slot = 1, call(C_Container.GetContainerNumSlots, bag) or 0 do
            local info = call(C_Container.GetContainerItemInfo, bag, slot)
            local id = info and info.itemID
            if id then
                if eats[id] == nil then eats[id] = (S.IsFoodish(id) and S.PetCanEat(id)) and true or false end
                if eats[id] then n = n + (info.stackCount or 1) end
            end
        end
    end
    return n
end

--- The chat line's second half: where to buy food your pet eats.
function SU.PetFoodNote()
    local S = F.Shops
    local r = S and S.NearestPetFood and S.NearestPetFood()
    if not r then
        return "No vendor known yet sells food it eats - Where to buy fills in as you and other players open vendors."
    end
    local item = S.ItemName(r.id) or "food"
    local where = S.Where and S.Where(r) or (tostring(r.name) .. ", " .. tostring(r.mapName or "?"))
    return string.format("Nearest vendor with food it eats: %s (%s, %s).", where, item, S.PriceText(r, true))
end

---------------------------------------------------------------- What's low

--- Everything low right now, in a fixed order: { key, text, note }; and
--- the keys to leave as they were (pet food while your pet isn't out).
local function current()
    local out, hold = {}, {}
    if opt("petFood", true) then
        local n = SU.PetFood()
        if n == nil then
            hold.petfood = true
        elseif n < (tonumber(opt("petFoodBelow", 10)) or 10) then
            out[#out + 1] = { key = "petfood", text = n == 0 and "Out of food your pet eats."
                or string.format("Low on pet food: %d left.", n), note = SU.PetFoodNote }
        end
    end
    if opt("ammo", true) then
        local n, under, kind = SU.Ammo()
        if n and under then
            local what = kind == 3 and "bullets" or "arrows"
            out[#out + 1] = { key = "ammo", text = n == 0 and ("Out of " .. what .. ".")
                or string.format("Low on %s: %d left.", what, n) }
        end
    end
    if opt("reagents", true) then
        local line = tonumber(opt("reagentsBelow", 3)) or 3
        for _, r in ipairs(REAGENTS) do
            if knowsAny(r.spells) and not knowsAny(r.replacedBy) then
                local n = itemCount(r.item)
                if n < line then
                    out[#out + 1] = { key = "item" .. r.item, text = n == 0 and ("Out of " .. itemName(r) .. ".")
                        or string.format("Low on %s: %d left.", itemName(r), n) }
                end
            end
        end
    end
    if opt("durability", true) then
        local worst, worstSlot
        for slot = 1, 19 do
            local cur, max = call(GetInventoryItemDurability, slot)
            if cur and max and max > 0 then
                local pct = cur / max * 100
                if not worst or pct < worst then worst, worstSlot = pct, slot end
            end
        end
        if worst and worst < (tonumber(opt("durabilityBelow", 25)) or 25) then
            local link = call(GetInventoryItemLink, "player", worstSlot) or "your gear"
            out[#out + 1] = { key = "durability",
                text = string.format("Repair soon: %s is at %d%% durability.", link, math.floor(worst)) }
        end
    end
    return out, hold
end

------------------------------------------------- Your other characters

--- F.Alts while its master switch is on, else nil.
local function altsOn()
    local A = F.Alts
    if not (A and A.Enabled and A.List and A.Get) then return nil end
    local ok, on = pcall(A.Enabled, A)
    if not ok or not on then return nil end
    return A
end

--- Save the repair bill this shop quotes (GAP-10), with how worn the gear
--- was then. Only at a shop that repairs; nothing when nothing needs it
--- and nothing was saved before. True when it saved.
function SU.SaveRepairCost()
    local A = altsOn()
    if not (A and A.SetSection and A.Me) then return false end
    if not call(CanMerchantRepair) then return false end
    local cost = tonumber((call(GetRepairAllCost))) or 0
    local worst
    for slot = 1, 19 do
        local cur, max = call(GetInventoryItemDurability, slot)
        if cur and max and max > 0 then
            local pct = math.floor(cur / max * 100)
            if not worst or pct < worst then worst = pct end
        end
    end
    local me = A:Me()
    local v = A:Get(me)
    local old = type(v) == "table" and type(v.repair) == "table" and v.repair or nil
    if cost <= 0 and not old then return false end
    -- Copper per percent worn: kept through a full repair (a bill of 0),
    -- so the estimate can grow with wear again afterwards.
    local k
    if cost > 0 and worst and worst < 100 then
        k = cost / (100 - worst)
    elseif old then
        k = tonumber(old.k)
        if not k and tonumber(old.c) and old.c > 0 and tonumber(old.p) and old.p < 100 then
            k = old.c / (100 - old.p)
        end
    end
    if old and old.c == cost and old.p == worst and old.k == k then return false end
    return A:SetSection(me, "repair", { c = cost, p = worst, k = k }) and true or false
end

--- A character's repair bill (GAP-10): copper, at (the shop's read), and
--- scaled = true when it was worked out from wear since then (its gear
--- read after the shop, more worn: the bill grows with it). nil when no
--- repair shop was ever read for it.
function SU.RepairEstimate(key)
    local A = F.Alts
    if not (A and A.Get) then return nil end
    local v = A:Get(key or (A.Me and A:Me()))
    local r = type(v) == "table" and type(v.repair) == "table" and v.repair or nil
    local at = r and type(v.at) == "table" and v.at.repair or nil
    if not (r and tonumber(r.c) and at) then return nil end
    local cost = r.c
    local p, _, _, durAt
    if A.Durability then p, _, _, durAt = A:Durability(key) end
    -- Copper per percent worn: saved (it survives a repair to 0), or
    -- worked out from an older bill.
    local k = tonumber(r.k)
    if not k and cost > 0 and tonumber(r.p) and r.p < 100 then k = cost / (100 - r.p) end
    if k and k > 0 and tonumber(p) and durAt and durAt > at and p < (tonumber(r.p) or 100) then
        return math.floor(k * (100 - p) + 0.5), at, true
    end
    return cost, at, false
end

--- The login line about your alts' gear (GAP-10): "Your alts' gear:
--- Brandy Mae 12% (2d) · Kara Stone 0%, 2 broken (5h)" - included alts
--- of your faction under the durability line at their last read. nil
--- when none (or switched off).
function SU.AltDurabilityLine()
    if not (opt("durability", true) and opt("altDurability", true)) then return nil end
    local A = altsOn()
    if not (A and A.Durability and A.Name) then return nil end
    local line = tonumber(opt("durabilityBelow", 25)) or 25
    local parts = {}
    for _, row in ipairs(A:List()) do
        local p, _, broken, at = A:Durability(row.key)
        if tonumber(p) and at and p < line then
            local age = A.AgeText and A:AgeText(row.key, "dur", { color = true }) or ""
            parts[#parts + 1] = A:Name(row.key) .. " " .. math.floor(p) .. "%"
                .. ((broken or 0) > 0 and (", " .. broken .. " broken") or "")
                .. (age ~= "" and (" (" .. age .. ")") or "")
        end
    end
    if #parts == 0 then return nil end
    if #parts > 3 then
        local more = #parts - 3
        for i = #parts, 4, -1 do parts[i] = nil end
        parts[#parts + 1] = "+" .. more .. " more"
    end
    return "Your alts' gear: " .. table.concat(parts, " \194\183 ")
end

---------------------------------------------------------------- Telling you

-- A calm gold, not the red of an error.
local CALM = { r = 1, g = 0.82, b = 0.45 }

local function show(list)
    if #list == 0 then return end
    local texts = {}
    for i, e in ipairs(list) do texts[i] = e.text end
    local line = table.concat(texts, "   ")
    if type(RaidNotice_AddMessage) == "function" and RaidWarningFrame then
        pcall(RaidNotice_AddMessage, RaidWarningFrame, line, CALM, 6)
    elseif UIErrorsFrame then
        pcall(UIErrorsFrame.AddMessage, UIErrorsFrame, line, CALM.r, CALM.g, CALM.b)
    end
    -- The chat copy also says where you have more (the shop window's
    -- "Low ammo: say where you have more", VEND-04) - or, for pet food,
    -- where to buy it. The note on screen stays short.
    local V = F.Vendor
    for _, e in ipairs(list) do
        local note
        if e.note then note = call(e.note) else note = V and V.LowNote and call(V.LowNote, e.key) end
        F.Print((type(note) == "string" and note ~= "") and (e.text .. " " .. note) or e.text)
    end
end

-- key -> true while that warning is low (said already), so each speaks
-- once per drop below its line. Empty after login, so the first check
-- speaks about everything already low.
local low = {}
local ready = false        -- bags settled after login
local afterCombat = false

local function check(all)
    local now, hold = current()
    local fresh, seen = {}, {}
    for _, e in ipairs(now) do
        seen[e.key] = true
        if all or not low[e.key] then fresh[#fresh + 1] = e end
        low[e.key] = true
    end
    -- (A held key - pet food while your pet is away - stays as it was, so
    -- calling your pet back doesn't say it again.)
    for key in pairs(low) do
        if not seen[key] and not (hold and hold[key]) then low[key] = nil end
    end
    show(fresh)
    return #now
end

--- The CHECK NOW button: every warning that applies right now.
function SU.CheckNow()
    if InCombatLockdown() then
        F.Print("low supplies: try again once this fight is over.")
        return
    end
    ready = true
    if check(true) == 0 then F.Print("nothing is running low.") end
end

---------------------------------------------------------------- Best ammo loaded

-- The best usable ammo you carry goes in the ammo slot when the slot is
-- empty, holds the wrong kind, holds ammo you have none of left, or holds
-- worse. Never in combat (it waits for the fight to end); while the
-- cursor holds something, a spell waits for a target, or the shop is
-- still buying, it looks again shortly. At most one load every few
-- seconds, and a load the game didn't take is tried once more, then left
-- alone until your ranged weapon or level changes.

local LOAD_GAP = 3         -- seconds between two loads
local lastLoad = -LOAD_GAP
local refused = {}         -- itemID -> loads the game didn't take
local ammoAfterCombat = false
local ammoWaiting = false  -- a look again is on a timer
local ammoTries = 0        -- looks again in a row while busy

--- The best usable stack of ammo you carry, when the ammo slot `slot`
--- needs it: { bag, slot, id, data, locked }. Second value: true when an
--- item's data wasn't in yet (look again).
local function ammoWanted(slot)
    local kind = SU.AmmoKind()
    if not kind or not C_Container then return nil end
    local level = tonumber(call(UnitLevel, "player")) or 1
    local best, missing, have = nil, false, {}
    for _, bag in ipairs(F.API.PlayerBags()) do
        for i = 1, call(C_Container.GetContainerNumSlots, bag) or 0 do
            local info = call(C_Container.GetContainerItemInfo, bag, i)
            local id = info and info.itemID
            if id and SU.IsAmmo(id, kind) then
                have[id] = (have[id] or 0) + (info.stackCount or 1)
                local d = ammoData(id)
                if not d then
                    missing = true
                elseif d.minLevel <= level and (refused[id] or 0) < 2 then
                    local s = { bag = bag, slot = i, id = id, data = d, locked = info.isLocked }
                    if not best or (id ~= best.id and SU.BetterAmmo(d, best.data))
                        or (id == best.id and best.locked and not s.locked) then
                        best = s
                    end
                end
            end
        end
    end
    if not best then return nil, missing end
    local worn = call(GetInventoryItemID, "player", slot)
    if worn == best.id then return nil, missing end
    if worn and SU.IsAmmo(worn, kind) and (have[worn] or 0) > 0 then
        -- The right kind, and you still have some: only better replaces it.
        local wornData = ammoData(worn)
        if not wornData then return nil, true end
        if not SU.BetterAmmo(best.data, wornData) then return nil, missing end
    end
    return best, missing
end

--- Something in the way of moving an item: on the cursor, a spell
--- waiting for a target (a click on an item would cast it there), or the
--- shop's repair mode.
local function cursorBusy()
    if call(GetCursorInfo) or call(CursorHasItem) then return true end
    if call(SpellIsTargeting) or call(InRepairMode) then return true end
    return false
end

local function shopBuying()
    local Q = F.Vendor and F.Vendor.BuyQueue
    return Q and Q.running and true or false
end

--- Look again in `delay` seconds. `busy`: something was in the way;
--- after 15 of those in a row it stops, and the next bag change looks.
local function ammoLater(delay, busy)
    if busy then
        ammoTries = ammoTries + 1
        if ammoTries > 15 then ammoTries = 0 return end
    end
    if ammoWaiting then return end
    ammoWaiting = true
    C_Timer.After(delay, function()
        ammoWaiting = false
        if ready then SU.LoadBestAmmo() end
    end)
end

--- Put the best ammo you carry in the ammo slot, if the slot needs it.
--- `shop`: the shop's ammo purchase, ending - it's that purchase's own
--- queue, it just bought the ammo, and it does this even with the setting
--- off (as it always has). True when it moved ammo.
function SU.LoadBestAmmo(shop)
    if not shop and not opt("loadAmmo", true) then return false end
    local slot = SU.AmmoSlot()
    if not slot then return false end
    if InCombatLockdown() then ammoAfterCombat = true return false end
    local best, missing = ammoWanted(slot)
    if missing then
        -- Item data not in yet (asking for it loads it): look again.
        ammoLater(2, true)
    end
    if not best then
        if not missing then ammoTries = 0 end
        return false
    end
    if cursorBusy() or best.locked or (not shop and shopBuying()) then
        ammoLater(2, true)
        return false
    end
    local now = GetTime()
    if not shop and now - lastLoad < LOAD_GAP then
        ammoLater(LOAD_GAP - (now - lastLoad) + 0.1)
        return false
    end
    lastLoad, ammoTries = now, 0
    call(C_Container.PickupContainerItem, best.bag, best.slot)
    local what, got = call(GetCursorInfo)
    if what == "item" and got == best.id then call(PickupInventoryItem, slot) end
    -- Never leave ammo on the cursor (at a shop a click would sell it).
    if call(CursorHasItem) then call(ClearCursor) end
    -- Said once it's in: the game moves it a moment later.
    C_Timer.After(1, function()
        if call(GetInventoryItemID, "player", slot) == best.id then
            refused[best.id] = nil
            F.Print(string.format("Loaded %s into your ammo slot.", best.data.link or best.data.name))
        else
            refused[best.id] = (refused[best.id] or 0) + 1
        end
    end)
    return true
end

--- One look for a burst of bag events.
local function loadAmmoSoon()
    if not ready then return end
    if InCombatLockdown() then ammoAfterCombat = true return end
    ammoLater(1)
end

local pending = false
local function schedule()
    if not ready then return end
    if InCombatLockdown() then afterCombat = true return end
    if pending then return end
    pending = true
    -- One check for a burst of bag events.
    C_Timer.After(1, function()
        pending = false
        if InCombatLockdown() then afterCombat = true return end
        check(false)
    end)
end

-- Bags can read empty for a moment at login (ammo 0, no reagents), so the
-- login check waits until the backpack shows an item - or gives up
-- waiting after half a minute.
local function bagsLoaded()
    local C = C_Container
    if not C then return true end
    for slot = 1, call(C.GetContainerNumSlots, 0) or 0 do
        if call(C.GetContainerItemID, 0, slot) then return true end
    end
    return false
end

local altsTold = false       -- the alts' gear line: once a login

--- Once after login, with the first check: your alts' worn gear (chat).
local function tellAlts()
    if altsTold then return end
    altsTold = true
    local line = SU.AltDurabilityLine()
    if line then F.Print(line) end
end

local function settle(tries)
    if not bagsLoaded() and tries < 5 then
        C_Timer.After(5, function() settle(tries + 1) end)
        return
    end
    ready = true
    loadAmmoSoon()
    if InCombatLockdown() then afterCombat = true return end
    check(false)
    tellAlts()
end

---------------------------------------------------------------- Events

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "BAG_UPDATE_DELAYED",
    "PLAYER_EQUIPMENT_CHANGED", "UNIT_INVENTORY_CHANGED", "UPDATE_INVENTORY_DURABILITY", "SPELLS_CHANGED",
    "PLAYER_LEVEL_UP", "MERCHANT_SHOW", "UNIT_PET")
local entered = false
local atMerchant = false
ev:SetScript("OnEvent", function(_, event, arg1)
    -- A repair shop's bill (GAP-10): at the shop, and again as you repair.
    if event == "MERCHANT_SHOW" then
        atMerchant = true
        pcall(SU.SaveRepairCost)
        return
    end
    if event == "UPDATE_INVENTORY_DURABILITY" and atMerchant then
        if call(CanMerchantRepair) then pcall(SU.SaveRepairCost) else atMerchant = false end
    end
    -- Best ammo loaded: bags, gear (a new ranged weapon) and level are
    -- what change which ammo is best.
    if event == "BAG_UPDATE_DELAYED" or event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_LEVEL_UP" then
        if event == "PLAYER_LEVEL_UP" or (event == "PLAYER_EQUIPMENT_CHANGED" and arg1 == RANGED_SLOT) then
            refused = {}
        end
        loadAmmoSoon()
    end
    if event == "PLAYER_ENTERING_WORLD" then
        -- Login and /reload (a loading screen doesn't start it over).
        if entered then return end
        entered = true
        C_Timer.After(8, function() settle(0) end)
    elseif event == "PLAYER_REGEN_ENABLED" then
        if ready and not altsTold then tellAlts() end
        if ammoAfterCombat and ready then
            ammoAfterCombat = false
            C_Timer.After(1.5, function()
                if InCombatLockdown() then ammoAfterCombat = true return end
                SU.LoadBestAmmo()
            end)
        end
        if afterCombat and ready then
            afterCombat = false
            -- A breath after the fight, so the loot is in the bags.
            C_Timer.After(1.5, function()
                if InCombatLockdown() then afterCombat = true return end
                check(false)
            end)
        end
    elseif event == "UNIT_INVENTORY_CHANGED" or event == "UNIT_PET" then
        if arg1 == "player" then schedule() end
    else
        schedule()
    end
end)
