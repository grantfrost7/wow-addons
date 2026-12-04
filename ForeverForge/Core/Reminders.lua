--[[---------------------------------------------------------------------------
    ForeverForge - Core/Reminders.lua  (core 2.9.10, asked for by Wohee)

    Two calm reminders on the Tweaks page, in the style of the low supply
    warnings (Core/Supplies.lua): a gold note on screen and a line in chat,
    once as something goes missing.

    Class buff reminders
      A self-buff your class should keep up is missing: an Aspect (hunters),
      Arcane Intellect and an Armor (mages), an Armor (warlocks), Power
      Word: Fortitude and Inner Fire (priests), Mark of the Wild (+ Thorns,
      optional) for druids, a Blessing, an Aura (+ Righteous Fury, optional)
      for paladins, Lightning / Water Shield (shamans), Battle Shout
      (warriors, optional) and poison on your weapons (rogues, through
      GetWeaponEnchantInfo). Each can be unticked (tweaks.buffPick.<key>).

      Only spells you know count (IsPlayerSpell on any rank; else the
      English name through C_Spell.GetSpellInfo, whose spell id must be
      yours). Buffs are matched by spell id or by name - the names the game
      gives our ids, so Forever's renames match too.

      Out of combat the buffs are read the normal way (C_UnitAuras), a few
      seconds after a loading screen or coming back to life. Never while
      you're mounted, dead, on a flight, in a vehicle, or (setting, on)
      resting in a city or inn.

      In combat no addon can read auras on Forever. Only with "Also in
      fights" on and the buff tracked in Blizzard's Cooldown Manager (/cdm),
      which the UI module's ForeverForge.Procs reads (on / off only), does a
      buff that drops mid-fight get a note. Anything else says nothing in a
      fight: the last out-of-combat answer is kept, quietly.

    XP food reminder
      No XP food buff (Well Fed), out of combat, not resting, under the top
      level (setting) - and you carry XP food: a small note with a click-to-
      eat button for the cheapest XP food you carry (what a vendor pays for
      it, F.VendorPrice). XP food is food whose tooltip mentions experience
      (the way ForeverForge Macros' FF Food tells it), plus the ids in
      R.XP_FOOD_IDS.

      The button is a SecureActionButton (type = item, item = "item:ID").
      Its attributes are only ever set out of combat, the note is only shown
      or hidden from here out of combat, and a secure state driver hides it
      the moment a fight starts.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local R = {}
F.Reminders = R

local function store() return F.Config:GetStore("core") end
local function opt(key, fallback) return store():Get("tweaks." .. key, fallback) end

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e = pcall(fn, ...)
    if ok then return a, b, c, d, e end
end

local function secret(v) return issecretvalue and issecretvalue(v) or false end
local function lower(s) return (type(s) == "string" and not secret(s)) and s:lower() or nil end

R.SETTLE = 6            -- seconds after a loading screen / coming back to life
R.XP_BUFF_SPELLS = { [1243969] = true }   -- Well Fed XP Boost (ForeverForge Macros' id)
-- Forever's XP foods by item id, once seen in game (their tooltip text is
-- what finds them until then).
R.XP_FOOD_IDS = {}

---------------------------------------------------------------- Class buffs

-- Per class, the buffs to keep up. ids: the ranks that teach it (to know
-- it) and that count as up; also: other spells that count as up (Arcane
-- Brilliance for Arcane Intellect); names: English names, for a spell
-- Forever gave another id; optional: off until ticked; weapon: a rogue's
-- poison, read with GetWeaponEnchantInfo instead of auras.
R.CLASS = {
    HUNTER = {
        { key = "hunterAspect", label = "an Aspect",
          ids = { 13165, 14318, 14319, 14320, 14321, 14322, 25296,   -- Hawk
                  13163, 5118, 13159, 20043, 20190 },               -- Monkey, Cheetah, Pack, Wild
          names = { "Aspect of the Hawk", "Aspect of the Monkey", "Aspect of the Cheetah",
                    "Aspect of the Pack", "Aspect of the Wild" } },
    },
    MAGE = {
        { key = "mageIntellect", label = "Arcane Intellect",
          ids = { 1459, 1460, 1461, 10156, 10157 }, also = { 23028 },
          names = { "Arcane Intellect" }, alsoNames = { "Arcane Brilliance" } },
        { key = "mageArmor", label = "an Armor",
          ids = { 168, 7300, 7301, 7302, 7320, 10219, 10220, 6117, 22782, 22783, 30482 },
          names = { "Frost Armor", "Ice Armor", "Mage Armor", "Molten Armor" } },
    },
    WARLOCK = {
        -- Demon Skin, Demon Armor and Fel Armor replace each other: one of them.
        { key = "warlockArmor", label = "an Armor",
          ids = { 687, 696, 706, 1086, 11733, 11734, 11735, 28176, 28189 },
          names = { "Demon Skin", "Demon Armor", "Fel Armor" } },
    },
    PRIEST = {
        { key = "priestFortitude", label = "Power Word: Fortitude",
          ids = { 1243, 1244, 1245, 2791, 10937, 10938 }, also = { 21562, 21564 },
          names = { "Power Word: Fortitude" }, alsoNames = { "Prayer of Fortitude" } },
        { key = "priestInnerFire", label = "Inner Fire",
          ids = { 588, 7128, 602, 1006, 10951, 10952 }, names = { "Inner Fire" } },
    },
    DRUID = {
        { key = "druidMark", label = "Mark of the Wild",
          ids = { 1126, 5232, 6756, 5234, 8907, 9884, 9885 }, also = { 21849, 21850 },
          names = { "Mark of the Wild" }, alsoNames = { "Gift of the Wild" } },
        { key = "druidThorns", label = "Thorns", optional = true,
          ids = { 467, 782, 1075, 8914, 9756, 9910 }, names = { "Thorns" } },
    },
    PALADIN = {
        { key = "paladinBlessing", label = "a Blessing",
          ids = { 19740, 19834, 19835, 19836, 19837, 19838, 25291,          -- Might
                  19742, 19850, 19852, 19853, 19854, 25290,                 -- Wisdom
                  20217, 1038, 20911, 20912, 20913, 20914, 19977, 19978, 19979 },  -- Kings, Salvation, Sanctuary, Light
          also = { 25782, 25916, 25894, 25918, 25898, 25895, 25899, 25890 },  -- the Greater ones
          names = { "Blessing of Might", "Blessing of Wisdom", "Blessing of Kings", "Blessing of Salvation",
                    "Blessing of Sanctuary", "Blessing of Light" },
          alsoNames = { "Greater Blessing of Might", "Greater Blessing of Wisdom", "Greater Blessing of Kings",
                        "Greater Blessing of Salvation", "Greater Blessing of Sanctuary", "Greater Blessing of Light" } },
        { key = "paladinAura", label = "an Aura",
          ids = { 465, 10290, 643, 10291, 1032, 10292, 10293,              -- Devotion
                  7294, 10298, 10299, 10300, 10301, 19746,                 -- Retribution, Concentration
                  19876, 19895, 19896, 19888, 19897, 19898, 19891, 19899, 19900, 20218, 32223 },
          names = { "Devotion Aura", "Retribution Aura", "Concentration Aura", "Shadow Resistance Aura",
                    "Frost Resistance Aura", "Fire Resistance Aura", "Sanctity Aura", "Crusader Aura" } },
        { key = "paladinFury", label = "Righteous Fury", optional = true,
          ids = { 25780 }, names = { "Righteous Fury" } },
    },
    SHAMAN = {
        { key = "shamanShield", label = "a Shield",
          ids = { 324, 325, 905, 945, 8134, 10431, 10432, 24398, 33736 },
          names = { "Lightning Shield", "Water Shield" } },
    },
    WARRIOR = {
        { key = "warriorShout", label = "Battle Shout", optional = true,
          ids = { 6673, 5242, 6192, 11549, 11550, 11551, 25289 }, names = { "Battle Shout" } },
    },
    ROGUE = {
        { key = "roguePoisonMain", label = "poison on your main hand", weapon = "main",
          ids = { 2842 }, names = { "Poisons" } },
        { key = "roguePoisonOff", label = "poison on your off hand", weapon = "off",
          ids = { 2842 }, names = { "Poisons" } },
    },
}

-- spellID -> the name the game gives it (Forever's own names).
local nameOf = {}
local function spellName(id)
    if nameOf[id] ~= nil then return nameOf[id] end
    local get = C_Spell and C_Spell.GetSpellInfo
    local info = get and call(get, id)
    local n = type(info) == "table" and info.name or nil
    if type(n) == "string" and not secret(n) and n ~= "" then
        nameOf[id] = n
        return n
    end
    return nil   -- not loaded yet: asked again next time
end
R.SpellName = spellName

local function knowsId(id)
    if type(IsPlayerSpell) == "function" then
        if call(IsPlayerSpell, id) then return true end
    end
    if type(IsSpellKnown) == "function" and call(IsSpellKnown, id) then return true end
    return false
end

--- Does the player know this buff (any rank; else a spell of that English
--- name whose id is theirs)?
function R.Knows(e)
    for _, id in ipairs(e.ids or {}) do
        if knowsId(id) then return true end
    end
    local get = C_Spell and C_Spell.GetSpellInfo
    if get then
        for _, n in ipairs(e.names or {}) do
            local info = call(get, n)
            local id = type(info) == "table" and info.spellID or nil
            if type(id) == "number" and not secret(id) and knowsId(id) then return true end
        end
    end
    return false
end

--- The ids and (lower case) names that count as this buff being up.
local function matchSets(e)
    local ids, names = {}, {}
    local function addId(id)
        ids[id] = true
        local n = lower(spellName(id))
        if n then names[n] = true end
    end
    for _, id in ipairs(e.ids or {}) do addId(id) end
    for _, id in ipairs(e.also or {}) do addId(id) end
    for _, n in ipairs(e.names or {}) do names[n:lower()] = true end
    for _, n in ipairs(e.alsoNames or {}) do names[n:lower()] = true end
    return ids, names
end
R.MatchSets = matchSets

local function playerClass()
    local _, class = call(UnitClass, "player")
    return class
end

--- Is this buff ticked? Optional ones are off until ticked.
function R.Picked(e)
    local v = opt("buffPick." .. e.key, nil)
    if v == nil then return not e.optional end
    return v and true or false
end

--- The buffs to look for: your class's, known and ticked.
function R.Wanted(class)
    local out = {}
    for _, e in ipairs(R.CLASS[class or playerClass() or ""] or {}) do
        if R.Picked(e) and R.Knows(e) then out[#out + 1] = e end
    end
    return out
end

---------------------------------------------------------------- Reading (out of combat)

--- Your buffs now: ids, names (lower case). nil in a fight or when the
--- game can't say.
function R.ReadAuras()
    if InCombatLockdown() then return nil end
    local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if not get then return nil end
    local ids, names = {}, {}
    for i = 1, 40 do
        local ok, a = pcall(get, "player", i, "HELPFUL")
        if not ok or type(a) ~= "table" then break end
        local id = a.spellId
        if type(id) == "number" and not secret(id) then ids[id] = true end
        local n = lower(a.name)
        if n then names[n] = true end
    end
    return ids, names
end

local WEAPON = 2   -- item class
local function weaponIn(slot)
    local id = call(GetInventoryItemID, "player", slot)
    if not id then return false end
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local ok, _, _, _, _, _, classID = pcall(get or function() end, id)
    return ok and classID == WEAPON
end

--- Rogues: is there a coating on that weapon? nil when there's no weapon
--- there (nothing to say).
local function weaponCoated(which)
    local slot = which == "off" and 17 or 16
    if not weaponIn(slot) then return nil end
    local hasMain, _, _, _, hasOff = call(GetWeaponEnchantInfo)
    if which == "off" then return hasOff and true or false end
    return hasMain and true or false
end

--- Is this buff up (out of combat)? nil when it can't be said.
local function isUp(e, ids, names)
    if e.weapon then
        local c = weaponCoated(e.weapon)
        if c == nil then return true end   -- no weapon there: nothing missing
        return c
    end
    local wantIds, wantNames = matchSets(e)
    for id in pairs(ids) do if wantIds[id] then return true end end
    for n in pairs(names) do if wantNames[n] then return true end end
    return false
end

--- Why not now: "combat", "dead", "mounted", "taxi", "vehicle",
--- "resting" (setting) - or nil.
function R.Suppressed(restingAlways)
    if InCombatLockdown() then return "combat" end
    if call(UnitIsDeadOrGhost, "player") then return "dead" end
    if call(IsMounted) then return "mounted" end
    if call(UnitOnTaxi, "player") then return "taxi" end
    if call(UnitInVehicle, "player") or call(UnitHasVehicleUI, "player") then return "vehicle" end
    if (restingAlways or opt("buffRemindRested", true)) and call(IsResting) then return "resting" end
    return nil
end

--- The wanted buffs missing now (out of combat): a list, and a set by key.
--- nil when they can't be read.
function R.Missing()
    local ids, names = R.ReadAuras()
    if not ids then return nil end
    local list, set = {}, {}
    for _, e in ipairs(R.Wanted()) do
        if not isUp(e, ids, names) then
            list[#list + 1] = e
            set[e.key] = true
        end
    end
    return list, set
end

---------------------------------------------------------------- Telling you

-- A calm gold, not the red of an error (the low supply warnings' color).
local CALM = { r = 1, g = 0.82, b = 0.45 }

local function sound(key)
    if not opt(key, false) then return end
    local kit = SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959
    call(PlaySound, kit, "Master")
end

local function onScreen(line)
    if type(RaidNotice_AddMessage) == "function" and RaidWarningFrame then
        pcall(RaidNotice_AddMessage, RaidWarningFrame, line, CALM, 6)
    elseif UIErrorsFrame then
        pcall(UIErrorsFrame.AddMessage, UIErrorsFrame, line, CALM.r, CALM.g, CALM.b)
    end
end

R.log = {}   -- the last notes said (tests, /forge debugging)

local M = F.Media

local function labelOf(e)
    -- One spell: the name the game gives it (Forever's), else ours.
    if e.ids and #e.ids > 0 and not e.weapon and (not e.names or #e.names == 1) then
        for _, id in ipairs(e.ids) do
            if knowsId(id) then return spellName(id) or e.label end
        end
    end
    return e.label
end

-- The way out, said once per character in the chat line and always on the
-- note itself (hover it, right-click it).
R.OFF_HINT = "(Don't want these? Right-click the note, or Settings \194\187 Core \194\187 Tweaks \194\187 Reminders.)"

--- true the first time it is asked on this character (kept per character).
function R.FirstTime(key)
    if type(ForeverForgeCharDB) ~= "table" then return false end
    local h = ForeverForgeCharDB.hints
    if type(h) ~= "table" then h = {} ForeverForgeCharDB.hints = h end
    if h[key] then return false end
    h[key] = true
    return true
end

local function openSettings()
    if F.Settings and F.Settings.Show then pcall(F.Settings.Show, F.Settings, "core", "tweaks") end
end

--- The little right-click menu of a note: kind "buff" or "xp".
function R.MenuItems(kind)
    local items = {}
    if kind == "buff" then
        for i, e in ipairs(R.shown or {}) do
            if i > 4 then break end
            local name = labelOf(e)
            items[#items + 1] = { text = "Stop reminding me about " .. name, fn = function()
                store():Set("tweaks.buffPick." .. e.key, false)
                if R.buffNote then R.buffNote:Hide() end
                F.Print("buff reminders: no more about " .. name .. ". Settings \194\187 Core \194\187 Tweaks \194\187 Reminders brings it back.")
            end }
        end
        items[#items + 1] = { text = "Turn off class buff reminders", fn = function()
            store():Set("tweaks.buffRemind", false)
            if R.buffNote then R.buffNote:Hide() end
            F.Print("class buff reminders are off. Settings \194\187 Core \194\187 Tweaks \194\187 Reminders turns them back on.")
        end }
    else
        items[#items + 1] = { text = "Turn off the XP food reminder", fn = function()
            store():Set("tweaks.xpFood", false)
            if not InCombatLockdown() and R.note then R.note:Hide() end
            F.Print("the XP food reminder is off. Settings \194\187 Core \194\187 Tweaks \194\187 Reminders turns it back on.")
        end }
    end
    items[#items + 1] = { text = "Reminder settings\226\128\166", fn = openSettings }
    return items
end

--- Open that menu on a note (not in a fight).
function R.OpenMenu(kind, anchor)
    if InCombatLockdown() then return nil end
    local W = F.Widgets
    if not (W and W.Menu) then return nil end
    return W:Menu(anchor, function() return R.MenuItems(kind) end)
end

local function noteTip(owner)
    if not GameTooltip then return end
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Reminder", 1, 0.82, 0.45)
    GameTooltip:AddLine("Right-click: stop this reminder, or open its settings.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
end

-- The buff note: a plain frame (not secure) with the same line, for a while.
local buffSeq = 0
local function buffNoteFrame()
    if R.buffNote then return R.buffNote end
    local f = CreateFrame("Frame", "ForeverForgeBuffNote", UIParent)
    f:SetSize(360, 30)
    f:SetPoint("TOP", UIParent, "TOP", 0, -140)
    f:SetFrameStrata("HIGH")
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    if f.EnableMouse then f:EnableMouse(true) end
    if M and M.CreatePanel then pcall(M.CreatePanel, M, f, "panel") end
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.text:SetPoint("LEFT", f, "LEFT", 10, 0)
    f.text:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    f:SetScript("OnEnter", function(self) noteTip(self) end)
    f:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" then R.OpenMenu("buff", self) end
    end)
    f:Hide()
    R.buffNote = f
    return f
end

local function showBuffNote(line, list)
    local ok, f = pcall(buffNoteFrame)
    if not (ok and f) then return end
    R.shown = list
    f.text:SetText(line)
    f:Show()
    buffSeq = buffSeq + 1
    local mine = buffSeq
    if C_Timer and C_Timer.After then
        C_Timer.After(12, function() if mine == buffSeq then f:Hide() end end)
    end
end

local function show(list, inFight)
    if #list == 0 then return end
    local parts = {}
    for i, e in ipairs(list) do parts[i] = labelOf(e) end
    local line = "Missing: " .. table.concat(parts, ", ") .. "."
    onScreen(line)
    showBuffNote(line, list)
    F.Print("buff reminder - " .. line:sub(1, 1):lower() .. line:sub(2)
        .. (inFight and "" or " (Settings \194\187 Core \194\187 Tweaks to change which.)")
        .. (R.FirstTime("reminders") and (" " .. R.OFF_HINT) or ""))
    sound("buffRemindSound")
    R.log[#R.log + 1] = line
    if #R.log > 20 then table.remove(R.log, 1) end
end

---------------------------------------------------------------- Checking

-- key -> true once said while missing; cleared when the buff is seen up.
-- Empty after login, so the first check speaks about everything missing.
local told = {}
R._told = told   -- (tests)
local holdUntil = 0
local wantedCache = {}   -- the wanted list at the last out-of-combat look

function R.Enabled() return opt("buffRemind", true) and true or false end

--- Not before this time (a loading screen, coming back to life).
function R.Hold(seconds)
    holdUntil = math.max(holdUntil, GetTime() + (seconds or R.SETTLE))
end

--- The out-of-combat check. `all`: every missing buff, said or not (the
--- CHECK NOW button). Returns what it said (a list), or nil and why not.
function R.Check(all)
    if not R.Enabled() then return nil, "off" end
    if InCombatLockdown() then return nil, "combat" end   -- never read auras in a fight
    if not all and GetTime() < holdUntil then return nil, "settling" end
    local why = R.Suppressed()
    if why then return nil, why end
    local missing, set = R.Missing()
    if not missing then return nil, "unreadable" end
    wantedCache = R.Wanted()
    local fresh = {}
    for _, e in ipairs(wantedCache) do
        if set[e.key] then
            if all or not told[e.key] then fresh[#fresh + 1] = e end
            told[e.key] = true
        else
            told[e.key] = nil
        end
    end
    show(fresh, false)
    return fresh
end

------------------------------------------------- In a fight (ForeverForge.Procs)

--- The tracked buffs (/cdm, through ForeverForge.Procs) that are this
--- buff: a list, or nil when Procs doesn't know it.
function R.ProcsKnows(e)
    local P = F.Procs
    if e.weapon or not (type(P) == "table" and P.Tracked and P.IsActive) then return nil end
    local ok, list = pcall(P.Tracked)
    if not ok or type(list) ~= "table" then return nil end
    local ids, names = matchSets(e)
    local out
    for _, t in ipairs(list) do
        if type(t) == "table" and ((t.spellID and ids[t.spellID]) or (lower(t.name) and names[lower(t.name)])) then
            out = out or {}
            out[#out + 1] = t
        end
    end
    return out
end

--- Is any of these tracked buffs on?
local function procsUp(tracked)
    local P = F.Procs
    for _, t in ipairs(tracked) do
        if t.spellID then
            local ok, on = pcall(P.IsActive, t.spellID)
            if ok and on then return true end
        end
        if t.name then
            local ok, on = pcall(P.IsActive, t.name)
            if ok and on then return true end
        end
    end
    return false
end

--- In a fight: only buffs ForeverForge.Procs knows, on / off. Returns what
--- it said.
function R.CombatCheck()
    if not (R.Enabled() and opt("buffRemindFights", false)) then return {} end
    if not InCombatLockdown() then return {} end
    if call(UnitIsDeadOrGhost, "player") then return {} end
    local fresh = {}
    for _, e in ipairs(wantedCache) do
        local tracked = R.ProcsKnows(e)
        if tracked then
            if procsUp(tracked) then
                told[e.key] = nil
            elseif not told[e.key] then
                told[e.key] = true
                fresh[#fresh + 1] = e
            end
        end
        -- Not tracked: nothing is claimed in a fight.
    end
    show(fresh, true)
    return fresh
end

local procsOwner          -- the Procs table our callback is on
local function hookProcs()
    local P = F.Procs
    if type(P) ~= "table" or procsOwner == P or not P.RegisterCallback then return end
    procsOwner = P
    pcall(P.RegisterCallback, "ForeverForgeReminders", function()
        if InCombatLockdown() then R.CombatCheck() end
    end)
end
R.HookProcs = hookProcs

--- The wanted list as it stood out of combat (tests can set it).
function R.SetWanted(list) wantedCache = list or {} end

---------------------------------------------------------------- XP food

-- itemID -> true / false once its tooltip has been read.
local xpKind = {}

--- Is the item in this bag slot XP food? Food whose tooltip mentions
--- experience (or an id in R.XP_FOOD_IDS). nil while its tooltip hasn't
--- loaded.
function R.IsXPFood(id, bag, slot)
    if R.XP_FOOD_IDS[id] then return true end
    if xpKind[id] ~= nil then return xpKind[id] end
    -- Only a consumable can be food: gear and the rest aren't read at all.
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local ok, _, _, _, _, _, classID = pcall(instant or function() end, id)
    if ok and type(classID) == "number" and classID ~= 0 then
        xpKind[id] = false
        return false
    end
    local tip =C_TooltipInfo and C_TooltipInfo.GetBagItem and call(C_TooltipInfo.GetBagItem, bag, slot)
    local text = {}
    if type(tip) == "table" and type(tip.lines) == "table" then
        for _, ln in ipairs(tip.lines) do
            local t = lower(type(ln) == "table" and ln.leftText or nil)
            if t then text[#text + 1] = t end
        end
    end
    text = table.concat(text, "\n")
    local getSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    local spell = lower((call(getSpell, id))) or ""
    local food = spell == "food" or text:find("while eating", 1, true) ~= nil
        or text:find("well fed", 1, true) ~= nil
        or (text:find("seated", 1, true) ~= nil and text:find("health", 1, true) ~= nil)
    local xp = text:find("experience", 1, true) ~= nil
    if text:find("use:%s*%S") or spell ~= "" then
        xpKind[id] = (food and xp) and true or false
        return xpKind[id]
    end
    if C_Item and C_Item.RequestLoadItemDataByID then call(C_Item.RequestLoadItemDataByID, id) end
    return nil
end

local function itemInfo(id)
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local ok, name, link, _, _, minLevel, _, _, _, _, icon, sell = pcall(fn or function() end, id)
    if not ok then return nil end
    return name, link, tonumber(minLevel) or 0, icon, sell
end

--- The cheapest XP food you carry and can eat: { bag, slot, id, name,
--- link, icon, price, count }, or nil.
function R.XPFood()
    local C = C_Container
    if not C then return nil end
    local level = tonumber(call(UnitLevel, "player")) or 1
    local best
    local total = {}   -- itemID -> how many you carry, every stack (Wohee 11-23: "2" for 22 fish)
    for _, bag in ipairs(F.API.PlayerBags()) do
        for slot = 1, call(C.GetContainerNumSlots, bag) or 0 do
            local info = call(C.GetContainerItemInfo, bag, slot)
            local id = info and info.itemID
            if id then total[id] = (total[id] or 0) + (info.stackCount or 1) end
            if id and R.IsXPFood(id, bag, slot) then
                local name, link, minLevel, icon = itemInfo(id)
                if minLevel <= level then
                    local price = F.VendorPrice and F.VendorPrice(id, true) or select(5, itemInfo(id))
                    price = tonumber(price) or math.huge
                    local c = { bag = bag, slot = slot, id = id, name = name, link = link, icon = icon or info.iconFileID,
                        price = price, count = info.stackCount or 1 }
                    if not best or c.price < best.price
                        or (c.price == best.price and (c.count < best.count
                            or (c.count == best.count and c.id < best.id))) then
                        best = c
                    end
                end
            end
        end
    end
    -- (The smallest stack is the one eaten - tidier bags; the note says
    -- how many of that food you carry in all.)
    if best then best.total = total[best.id] or best.count end
    return best
end

--- Your XP food buff (any Well Fed counts: eating would replace it) or
--- eating right now? nil in a fight.
function R.FedOrEating()
    local ids, names = R.ReadAuras()
    if not ids then return nil end
    for id in pairs(R.XP_BUFF_SPELLS) do if ids[id] then return true end end
    for n in pairs(names) do
        if n:find("well fed", 1, true) or n == "food" or n == "food & drink" or n == "refreshment" then return true end
    end
    return false
end

function R.XPEnabled() return opt("xpFood", true) and true or false end

--- Should the XP food note show (out of combat)? true, food / false, why.
function R.XPFoodWanted()
    if not R.XPEnabled() then return false, "off" end
    local why = R.Suppressed(true)
    if why then return false, why end
    if opt("xpFoodBelowMax", true) then
        local max = tonumber(call(GetMaxPlayerLevel)) or 60
        if (tonumber(call(UnitLevel, "player")) or 1) >= max then return false, "max" end
        if call(IsXPUserDisabled) then return false, "xpoff" end
    end
    local fed = R.FedOrEating()
    if fed == nil then return false, "unreadable" end
    if fed then return false, "fed" end
    local food = R.XPFood()
    if not food then return false, "nofood" end
    return true, food
end

local note          -- the note (a SecureHandlerStateTemplate frame), built out of combat
local armed         -- the item string the button holds
local dismissed = false
local xpSounded = false

local function buildNote()
    if note or InCombatLockdown() then return note end
    local W = F.Widgets
    local f = CreateFrame("Frame", "ForeverForgeXPFoodNote", UIParent, "SecureHandlerStateTemplate")
    f:SetSize(380, 62)
    if f.EnableMouse then f:EnableMouse(true) end
    f:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" then R.OpenMenu("xp", self) end
    end)
    f:SetPoint("TOP", UIParent, "TOP", 0, -200)
    f:SetFrameStrata("HIGH")
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    if M and M.CreatePanel then pcall(M.CreatePanel, M, f, "panel") end
    local btn = CreateFrame("Button", "ForeverForgeXPFoodButton", f, "SecureActionButtonTemplate")
    btn:SetSize(40, 40)
    btn:SetPoint("LEFT", f, "LEFT", 12, 0)
    btn:RegisterForClicks("AnyUp", "AnyDown")
    -- Left click eats. A right click does nothing secure (an empty type2 /
    -- *type2 wins over "type"): it opens our menu instead.
    btn:SetAttribute("type2", "")
    btn:SetAttribute("*type2", "")
    btn.icon = btn:CreateTexture(nil, "ARTWORK")
    btn.icon:SetAllPoints(btn)
    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(btn)
    if hl.SetColorTexture then hl:SetColorTexture(1, 1, 1, 0.2) end
    btn:SetScript("OnEnter", function(self)
        if not (GameTooltip and armed) then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        pcall(GameTooltip.SetHyperlink, GameTooltip, armed)
        GameTooltip:AddLine("Right-click: stop this reminder, or open its settings.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    btn:HookScript("PostClick", function(self, button, down)
        if button == "RightButton" and not down then R.OpenMenu("xp", f) end
    end)
    btn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f.button = btn
    local color = M and M.color or {}
    f.title = M and M.Label and M:Label(f, "No XP food buff", "display", 15, color.textBright)
        or f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", btn, "TOPRIGHT", 10, -2)
    f.title:SetPoint("RIGHT", f, "RIGHT", -30, 0)
    f.title:SetJustifyH("LEFT")
    f.title:SetText("No XP food buff")
    f.text = M and M.Label and M:Label(f, "", "body", 11, color.textDim)
        or f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
    f.text:SetPoint("RIGHT", f, "RIGHT", -30, 0)
    f.text:SetJustifyH("LEFT")
    if W and W.Button then
        f.close = W:Button(f, "\195\151", "ghost", 20, 20)
        f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
        f.close:SetScript("OnClick", function()
            if InCombatLockdown() then return end
            dismissed = true
            f:Hide()
        end)
        if W.AttachTooltip then
            W.AttachTooltip(f.close, "Not now", "Hides this until your XP food buff has come and gone again, or you log in. Right-click the note to turn the reminder off.")
        end
    end
    -- A fight hides it at once, from secure code (no addon may hide a
    -- secure frame in combat). Only ever hidden by this, never shown.
    f:SetAttribute("_onstate-ffcombat", [[ if newstate == "1" then self:Hide() end ]])
    if type(RegisterStateDriver) == "function" then pcall(RegisterStateDriver, f, "ffcombat", "[combat] 1; 0") end
    f:Hide()
    note = f
    R.note = f
    return f
end

--- Point the button at this food. Out of combat only; true when set.
function R.Arm(food)
    if InCombatLockdown() then return false end
    local f = buildNote()
    if not f then return false end
    local item = "item:" .. food.id
    if armed ~= item then
        f.button:SetAttribute("type", "item")
        f.button:SetAttribute("item", item)
        armed = item
    end
    if f.button.icon and food.icon then f.button.icon:SetTexture(food.icon) end
    f.text:SetText(string.format("Click to eat %s (%d in your bags).", tostring(food.name or "XP food"), food.total or food.count or 1))
    return true
end

local function hideNote()
    if R.buffNote and R.buffNote:IsShown() and not R.Enabled() then R.buffNote:Hide() end
    if note and not InCombatLockdown() and note:IsShown() then note:Hide() end
end

--- Show or hide the XP food note (out of combat; in a fight nothing).
function R.UpdateXPFood()
    if InCombatLockdown() then return false end
    local want, food = R.XPFoodWanted()
    if food == "fed" then dismissed, xpSounded = false, false end
    if not want or dismissed then
        hideNote()
        if not want then xpSounded = false end
        return false
    end
    if not R.Arm(food) then return false end
    if not note:IsShown() then
        note:Show()
        if R.FirstTime("reminders") then
            F.Print("XP food reminder - click the note to eat " .. tostring(food.name or "XP food") .. ". " .. R.OFF_HINT)
        end
    end
    if not xpSounded then
        xpSounded = true
        sound("xpFoodSound")
    end
    return true
end

---------------------------------------------------------------- Settings row

--- The per-buff ticks for your class (Tweaks page).
function R.BuildPickRow(row)
    local W = F.Widgets
    local holder = F.NewFrame("Frame", nil, row)
    local list = R.CLASS[playerClass() or ""] or {}
    holder:SetSize(360, math.max(1, #list) * 26)
    if #list == 0 then
        local fs = holder:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        fs:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -4)
        fs:SetText("Your class has no buffs on the list.")
        return holder
    end
    for i, e in ipairs(list) do
        local t = W:Toggle(holder, function(on) store():Set("tweaks.buffPick." .. e.key, on and true or false) end)
        t:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -(i - 1) * 26)
        t:SetChecked(R.Picked(e), true)
        local fs = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("LEFT", t, "RIGHT", 8, 0)
        local text = e.label:sub(1, 1):upper() .. e.label:sub(2)
        if e.names and #e.names > 1 and not e.weapon then text = text .. " (" .. table.concat(e.names, ", ") .. ")" end
        if e.optional then text = text .. "  - optional" end
        if not R.Knows(e) then text = text .. "  - not learned yet" end
        fs:SetText(text)
    end
    return holder
end

function R.PickRowHeight()
    return math.max(1, #(R.CLASS[playerClass() or ""] or {})) * 26 + 4
end

---------------------------------------------------------------- Events

local pending = false
local function schedule(delay)
    if pending then return end
    pending = true
    C_Timer.After(delay or 0.5, function()
        pending = false
        if InCombatLockdown() then return end
        local wait = holdUntil - GetTime()
        if wait > 0 then schedule(wait + 0.1) return end
        R.Check(false)
        R.UpdateXPFood()
    end)
end
R.Schedule = schedule

local entered = false
local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_ENTERING_WORLD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_DEAD",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UNIT_AURA", "PLAYER_MOUNT_DISPLAY_CHANGED",
    "PLAYER_UPDATE_RESTING", "SPELLS_CHANGED", "UNIT_INVENTORY_CHANGED", "PLAYER_EQUIPMENT_CHANGED",
    "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP", "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE",
    "PLAYER_CONTROL_GAINED")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_ENTERING_WORLD" then
        hookProcs()
        if not entered then
            entered = true
            R.Hold(R.SETTLE + 4)     -- login: bags and buffs settle
        else
            R.Hold(R.SETTLE)         -- a loading screen
        end
        schedule(0.5)
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        R.Hold(R.SETTLE)
        schedule(0.5)
    elseif event == "PLAYER_DEAD" then
        hideNote()
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- (The state driver hides the note; this only helps while the
        -- game still allows it.)
        hideNote()
        hookProcs()
        R.CombatCheck()
    elseif event == "PLAYER_REGEN_ENABLED" then
        -- A breath after the fight, so buffs are readable again.
        schedule(1.5)
    elseif event == "UNIT_AURA" or event == "UNIT_INVENTORY_CHANGED"
        or event == "UNIT_ENTERED_VEHICLE" or event == "UNIT_EXITED_VEHICLE" then
        if arg1 == "player" and not InCombatLockdown() then schedule(0.5) end
    elseif not InCombatLockdown() then
        schedule(0.5)
    end
end)

-- Poisons and buffs run out without telling every addon: a slow look.
if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(30, function()
        if not InCombatLockdown() then schedule(0) end
    end)
end

if F.Registry and F.Registry.On then
    F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
        if moduleKey ~= "core" and moduleKey ~= nil then return end
        if path == nil or (type(path) == "string" and (path:find("^tweaks%.buff") or path:find("^tweaks%.xpFood")))
            or path == "general.coreExtras" then
            if not InCombatLockdown() then
                hideNote()
                dismissed = false
                schedule(0.2)
            end
        end
    end)
end
