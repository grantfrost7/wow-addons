--[[---------------------------------------------------------------------------
    ForeverForge - Core/FastLoot.lua

    Faster auto loot (Automations > Looting, under Auto loot).

    Where the time goes when you loot with the game's own auto loot:
      1. the server sends the corpse's contents          (network - fixed)
      2. the client takes the slots one at a time, on its own timer
      3. Blizzard's loot window is built, positioned and animated in and
         out for every corpse, even though you never use it

    What this does about 2 and 3:
      * Acts on LOOT_READY - the first moment the contents are known, one
        step before the loot window is even told to open - and asks for
        every slot in that same instant, so all the requests go out in one
        burst instead of one per timer tick.
      * No time throttle. The other fast-loot addons ignore any loot within
        0.3 s of the last one, so the second of two quick corpses fell back
        to the slow loot. A loot here lasts from LOOT_READY to LOOT_CLOSED,
        whatever the gap.
      * When everything will go straight into your bags, Blizzard's loot
        window is never opened: it simply does not hear LOOT_OPENED for that
        loot (LootFrame:UnregisterEvent, handed back at LOOT_CLOSED). No
        build, no animation, no flash. Nothing of Blizzard's is called or
        replaced, so nothing is tainted.
      * When something needs you - bags too full for it, an item locked for
        a group roll, a master-loot item, a bind-on-pickup item - the window
        opens as normal with just those left in it, and everything else is
        still taken at once.
      * One retry, a moment later (about two round trips), for any slot the
        server has not cleared - a dropped request never leaves loot behind.

    Why the window is not hidden the way some addons do it (moving it under
    a hidden frame): on this client it is a "left" UI panel that closes by
    playing an animation, and animations do not run on hidden frames - the
    panel would stay "open" and push the next left-side window aside.

    /forge loot prints the timings of the last few loots, to compare.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local FL = {}
F.FastLoot = FL

local function store() return F.Config:GetStore("core") end

--- Faster auto loot follows the GAME's Auto Loot (isAutoLoot below: the
--- option plus the auto-loot toggle key), not ForeverForge's Auto loot
--- switch - that switch only sets the game's option (Parzival 11-22: tying
--- the two made "turn off the faster looting" switch the game's off too).
function FL.Enabled()
    local s = store()
    return s:Get("auto.fastLoot", true) and true or false
end

local function now() return debugprofilestop and debugprofilestop() or (GetTime() * 1000) end

local function passOk(ok, ...)
    if ok then return ... end
end

--- Call when present, every return value passed on; nil on error.
local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    return passOk(pcall(fn, ...))
end

local CI = C_Item or {}
local itemInfo      = CI.GetItemInfo or GetItemInfo
local itemInstant   = CI.GetItemInfoInstant or GetItemInfoInstant
local itemCount     = CI.GetItemCount or GetItemCount
local itemFamily    = CI.GetItemFamily or GetItemFamily
local itemStackSize = CI.GetItemMaxStackSizeByID

local SLOT_NONE = Enum and Enum.LootSlotType and Enum.LootSlotType.None or 0
local SLOT_ITEM = Enum and Enum.LootSlotType and Enum.LootSlotType.Item or 1
local BIND_ON_PICKUP = 1

----------------------------------------------------------------- The loot

local L = {
    open = false,       -- a loot is in progress (LOOT_READY .. LOOT_CLOSED)
    ours = false,       -- we are taking this one
    hid = false,        -- we kept Blizzard's window shut for it
    requested = {},     -- slots asked for
    retried = false,
    id = 0,
}

-- The last few loots, for /forge loot.
local history = {}
local current

local function hasItem(slot)
    if LootSlotHasItem then return LootSlotHasItem(slot) and true or false end
    return GetLootSlotType(slot) ~= SLOT_NONE
end

local function inGroup()
    return (IsInGroup and IsInGroup()) or ((GetNumGroupMembers and GetNumGroupMembers() or 0) > 1)
end

local function autoConfirmBop()
    return store():Get("auto.fastLootBop", false) and not inGroup()
end

--- Master loot: items at or above the threshold are handed out by the
--- master looter from the loot window, never taken.
local function masterLootThreshold()
    if not inGroup() then return nil end
    local method = C_PartyInfo and call(C_PartyInfo.GetLootMethod)
    local ml = Enum and Enum.LootMethod and Enum.LootMethod.Masterlooter
    if method == nil and GetLootMethod then method = call(GetLootMethod) end
    if method == ml or method == "master" then
        return call(GetLootThreshold) or 2
    end
    return nil
end

--- Free bag slots right now: general bags, and special bags by family.
local function bagSpace()
    local general, special = 0, {}
    local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    for bag = 0, last do
        local free, family = call(C_Container and C_Container.GetContainerNumFreeSlots, bag)
        if free and free > 0 then
            if not family or family == 0 then
                general = general + free
            else
                special[#special + 1] = { family = family, free = free }
            end
        end
    end
    return { general = general, special = special }
end

--- Will this loot slot go into the bags? Takes the space it would use from
--- `space`, so several items on one corpse are counted together. Unknown
--- (not yet cached) items are given the benefit of the doubt.
local function fits(slot, qty, space)
    if GetLootSlotType(slot) ~= SLOT_ITEM then return true end
    local link = GetLootSlotLink(slot)
    local id = link and call(itemInstant, link)
    if not id then return true end

    local stack = call(itemStackSize, id)
    if not stack then stack = select(8, call(itemInfo, link)) end
    if not stack then return true end
    if stack > 1 then
        local have = call(itemCount, id) or 0
        local room = have > 0 and ((stack - have % stack) % stack) or 0
        if room >= (qty or 1) then return true end
    end

    local family = call(itemFamily, id) or 0
    if family ~= 0 then
        for _, bag in ipairs(space.special) do
            if bag.free > 0 and bit.band(family, bag.family) ~= 0 then
                bag.free = bag.free - 1
                return true
            end
        end
    end
    if space.general > 0 then
        space.general = space.general - 1
        return true
    end
    return false
end

--- Which slots we take, and whether anything needs the loot window.
local function plan()
    local take, needWindow = {}, false
    local space = bagSpace()
    local mlThreshold = masterLootThreshold()
    local bopOk = autoConfirmBop()

    for slot = GetNumLootItems(), 1, -1 do
        if hasItem(slot) then
            local _, _, qty, _, quality, locked = GetLootSlotInfo(slot)
            if locked then
                needWindow = true
            elseif mlThreshold and quality and quality >= mlThreshold then
                needWindow = true
            elseif not fits(slot, qty, space) then
                needWindow = true
            else
                take[#take + 1] = slot
                if not bopOk and GetLootSlotType(slot) == SLOT_ITEM then
                    local link = GetLootSlotLink(slot)
                    local bind = link and select(14, call(itemInfo, link))
                    -- The game asks "bind to you?" in its own popup, which
                    -- works without the window - but a "no" there would
                    -- leave an invisible loot open, so the window shows.
                    if bind == BIND_ON_PICKUP then needWindow = true end
                end
            end
        end
    end
    return take, needWindow
end

local function takeSlots(slots)
    for _, slot in ipairs(slots) do
        if not L.requested[slot] then
            L.requested[slot] = true
            LootSlot(slot)
        end
    end
end

local function retryDelay()
    local _, _, home, world = call(GetNetStats)
    local ms = math.max(home or 0, world or 0)
    return math.min(0.6, math.max(0.15, ms * 2 / 1000 + 0.05))
end

--- A request lost on the way would leave its slot full; ask once more.
local function scheduleRetry()
    local id = L.id
    C_Timer.After(retryDelay(), function()
        if not L.open or L.id ~= id or L.retried then return end
        L.retried = true
        local again = 0
        for slot in pairs(L.requested) do
            if hasItem(slot) then
                local locked = select(6, GetLootSlotInfo(slot))
                if not locked then
                    LootSlot(slot)
                    again = again + 1
                end
            end
        end
        if current then current.retried = again end
    end)
end

local function giveBackWindow()
    if L.hid and LootFrame and not LootFrame:IsEventRegistered("LOOT_OPENED") then
        LootFrame:RegisterEvent("LOOT_OPENED")
    end
    L.hid = false
end

local function isAutoLoot(autoLoot)
    if autoLoot ~= nil then return autoLoot and true or false end
    local get = (C_CVar and C_CVar.GetCVarBool) or GetCVarBool
    return (get and get("autoLootDefault") or false) ~= (IsModifiedClick and IsModifiedClick("AUTOLOOTTOGGLE") or false)
end

local function onClosed()
    giveBackWindow()
    if current and L.open then current.closedAt = now() - current.t0 end
    L.open, L.ours = false, false
    wipe(L.requested)
end

local function onReady(autoLoot)
    -- A loot whose LOOT_CLOSED never came is not this one.
    if L.open and current and now() - current.t0 > 15000 then onClosed() end
    if L.open then
        -- The event can come again during one loot (the other of READY /
        -- OPENED, or a refresh): take anything new, nothing twice.
        if L.ours then
            local take = plan()
            takeSlots(take)
        end
        return
    end

    L.open, L.ours, L.retried = true, false, false
    L.id = L.id + 1
    wipe(L.requested)
    current = { t0 = now(), slots = GetNumLootItems() or 0, cleared = 0, ours = false }
    table.insert(history, 1, current)
    while #history > 8 do table.remove(history) end

    if not FL.Enabled() or not isAutoLoot(autoLoot) then return end
    -- Gamepad interface: the game's own auto loot does it. Our LootSlot on
    -- a bind-on-pickup item opens the game's "bind it?" box from our code,
    -- and the pad's popup handler then re-binds every pad button as ours
    -- (blocked in fights until /reload - UggaBugga 11-24). Same for our
    -- CloseLoot when the bags are full.
    if F.GamepadUI and F.GamepadUI() then return end

    L.ours = true
    current.ours = true
    local take, needWindow = plan()
    if not needWindow and LootFrame and LootFrame:IsEventRegistered("LOOT_OPENED") then
        LootFrame:UnregisterEvent("LOOT_OPENED")
        L.hid = true
    end
    current.hidden = L.hid
    current.taken = #take
    takeSlots(take)
    current.requestedAt = now() - current.t0
    scheduleRetry()
end


-- "Couldn't take everything": once per reason within the least time between
-- two of those lines (Dii 11-18: "the text spams if there is still loot on
-- the body"). The time is a setting (Automations > Looting, "Bags full
-- message", Parzival 11-19): one end never says it, the other says it on
-- every corpse. Stored as a step of FL.FULL_GAPS (seconds; false = Off).
FL.FULL_GAPS = { 0, 10, 30, 60, 120, 300, 600, false }
FL.FULL_GAP_LABELS = { "Every time", "Every 10 sec", "Every 30 sec", "Once a minute",
                       "Every 2 min", "Every 5 min", "Every 10 min", "Off" }
FL.FULL_GAP_DEFAULT = 4   -- once a minute (as before 2.9.5)

--- The least seconds between two "couldn't take everything" lines; nil = Off.
function FL.FullGap()
    local s = store()
    local i = tonumber(s and s.Get and s:Get("auto.lootFullGap", FL.FULL_GAP_DEFAULT)) or FL.FULL_GAP_DEFAULT
    i = math.max(1, math.min(#FL.FULL_GAPS, math.floor(i + 0.5)))
    return FL.FULL_GAPS[i] or nil
end

--- Say the line for this reason unless it was said too recently (or is Off).
--- True when it was printed.
function FL.SayFull(message)
    local gap = FL.FullGap()
    if not gap then return false end
    L.fullSaid = L.fullSaid or {}
    local t = GetTime and GetTime() or 0
    local last = L.fullSaid[message]
    if gap > 0 and last and t - last < gap then return false end
    L.fullSaid[message] = t
    F.Print("|cffE8B54Acouldn't take everything (" .. tostring(message) ..
        ") - the rest is still on the corpse; loot it again to see it.|r")
    return true
end

-- Out of space after all (a unique item, a bag that changed): the window
-- was kept shut, so the loot is let go and the rest stays on the corpse -
-- loot it again and the window shows what is left.
local FULL = {}
local function onError(message)
    if not (L.open and L.hid) then return end
    if not next(FULL) then
        for _, key in ipairs({ "ERR_INV_FULL", "ERR_ITEM_MAX_COUNT", "ERR_LOOT_CANT_LOOT_THAT_NOW",
                               "ERR_LOOT_ROLL_PENDING", "ERR_ITEM_UNIQUE_EQUIPPABLE" }) do
            if _G[key] then FULL[_G[key]] = true end
        end
    end
    if not FULL[message] then return end
    FL.SayFull(message)
    giveBackWindow()
    if CloseLoot then CloseLoot() end
end

----------------------------------------------------------------- Events

local ev = CreateFrame("Frame")
for _, event in ipairs({ "LOOT_READY", "LOOT_OPENED", "LOOT_CLOSED", "LOOT_SLOT_CLEARED",
                         "LOOT_SLOT_CHANGED", "LOOT_BIND_CONFIRM", "UI_ERROR_MESSAGE",
                         "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD" }) do
    pcall(ev.RegisterEvent, ev, event)
end

ev:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "LOOT_READY" then
        onReady(a1)
    elseif event == "LOOT_OPENED" then
        onReady(a1)
    elseif event == "LOOT_SLOT_CLEARED" then
        if current and L.open then
            current.cleared = current.cleared + 1
            current.lastClear = now() - current.t0
        end
    elseif event == "LOOT_SLOT_CHANGED" then
        -- A stack that changed under us (partly taken): take the rest.
        if L.ours and a1 and L.requested[a1] and hasItem(a1) then LootSlot(a1) end
    elseif event == "LOOT_BIND_CONFIRM" then
        if L.ours and a1 and autoConfirmBop() and ConfirmLootSlot then
            ConfirmLootSlot(a1)
            -- Blizzard's "Bind it to you?" box is left to Blizzard: it closes
            -- it as the loot is taken. Hiding a game box from our code marked
            -- Blizzard's popups as ours, and the next protected one - buying a
            -- bank slot - was refused (Rick 11-26: "PurchaseBankTab() was
            -- forbidden").
        end
    elseif event == "LOOT_CLOSED" then
        onClosed()
    elseif event == "UI_ERROR_MESSAGE" then
        onError(a2)
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Never leave Blizzard's window deaf across a loading screen.
        if not L.open then giveBackWindow() end
    elseif event == "PLAYER_LOGIN" then
        C_Timer.After(4, FL.WarnOthers)
    end
end)

--- Two fast-loot addons ask for every slot twice. Say so, once per login.
function FL.WarnOthers()
    if not FL.Enabled() then return end
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    local others = {}
    for _, name in ipairs({ "FasterLoot", "SpeedyAutoLoot", "AutoLooter", "LootAnywhere" }) do
        if loaded and loaded(name) then others[#others + 1] = name end
    end
    if type(LeaPlusDB) == "table" and LeaPlusDB.FasterLooting == "On" then
        others[#others + 1] = "Leatrix Plus (Faster auto loot)"
    end
    if #others > 0 then
        F.Print("|cffE8B54Afaster auto loot is on here and in " .. table.concat(others, ", ") ..
            ". Turn one off - two of them loot every slot twice.|r")
    end
end

----------------------------------------------------------------- Report

--- /forge loot: how long the last few loots took, from the moment the
--- contents arrived.
function FL.Report()
    F.Print("faster auto loot is " .. (FL.Enabled() and "|cff6AE0A0on|r" or "|cffE06A7Aoff|r") ..
        ". Last loots, timed from when the corpse's contents arrived:")
    if #history == 0 then F.Print("  nothing looted since the last reload.") return end
    for i, h in ipairs(history) do
        local parts = { string.format("  %d. %d slot%s", i, h.slots, h.slots == 1 and "" or "s") }
        if h.ours then
            parts[#parts + 1] = h.hidden and "taken, window skipped" or "taken, window shown"
        else
            parts[#parts + 1] = "|cff8899A6not ours (off, or auto loot not in use)|r"
        end
        if h.lastClear then parts[#parts + 1] = string.format("last item in %.0f ms", h.lastClear) end
        if h.closedAt then parts[#parts + 1] = string.format("closed at %.0f ms", h.closedAt) end
        if h.retried and h.retried > 0 then parts[#parts + 1] = h.retried .. " retried" end
        F.Print(table.concat(parts, ", "))
    end
    local _, _, home, world = call(GetNetStats)
    if home then F.Print(string.format("  your latency now: %d ms home, %d ms world - no loot can beat one round trip.", home, world or 0)) end
end
