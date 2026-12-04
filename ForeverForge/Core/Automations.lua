--[[---------------------------------------------------------------------------
    ForeverForge - Core/Automations.lua

    The small chores, done for you (Automations page, with the quest
    automation under it):

      Straight to the bank   a banker's "I would like to check my deposit
                             box" is answered for you: the bank opens (and
                             your bags with it) in one click
      Straight to the shop   an NPC who only sells things opens the shop at
                             once, instead of a gossip window with one
                             "let me browse your goods" to click. (With
                             "whenever they sell things", innkeepers and the
                             like skip to the shop too - hold the pause key
                             to see their other options.)
      Sell junk              grey items go when a shop opens (the game's own
                             sell-all-junk call, without Blizzard's confirm
                             box), and chat says what they fetched
      Repair                 everything, when a shop that repairs opens -
                             from the guild bank first if you like
      Auto loot              the game's own auto loot, switched on

    Hold the pause key (Shift by default) at an NPC to do it all yourself.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local AU = {}
F.Automations = AU

local function store() return F.Config:GetStore("core") end
local function opt(key, fallback) return store():Get("auto." .. key, fallback) end

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

--- "Why it didn't happen", for the error log (Settings » Errors &
--- reports, Info). The message stays the same each time (the log counts
--- repeats); what changes goes in `context`. Never chat.
local function note(msg, context)
    local E = F.Errors
    if E and E.Note then E.Note(ADDON, msg, { context = context }) end
end
AU.Note = note

--- The pause key held? (Shared with quest automation.)
function AU.Paused()
    local key = store():Get("autoQuest.bypass", "shift")
    if key == "shift" then return IsShiftKeyDown() end
    if key == "ctrl" then return IsControlKeyDown() end
    if key == "alt" then return IsAltKeyDown() end
    return false
end

local function money(copper)
    if F.Media and F.Media.FormatMoney then return F.Media:FormatMoney(copper) end
    return GetCoinTextureString and GetCoinTextureString(copper) or tostring(copper)
end

---------------------------------------------------------------- Shop

-- The shop's gossip option: its icon, or its words.
local VENDOR_ICON = 132060
local VENDOR_WORDS = { "browse your goods", "buy something", "let me browse", "what do you have for sale" }

local function isShop(o)
    if o.icon == VENDOR_ICON or o.overrideIconID == VENDOR_ICON then return true end
    local name = string.lower(o.name or "")
    for _, w in ipairs(VENDOR_WORDS) do
        if string.find(name, w, 1, true) then return true end
    end
    return false
end

-- An innkeeper's "Make this inn your home": its icon, or its words. An
-- innkeeper is never skipped, whatever the setting - "Whenever they sell
-- things" went straight to the shop and you couldn't set your hearthstone
-- (Walord, 11-05).
local BINDER_ICON = 132052
local BINDER_WORDS = { "inn your home", "make this your home", "make this place your home" }

local function isInnkeeper(opts)
    for _, o in ipairs(opts) do
        if o.icon == BINDER_ICON or o.overrideIconID == BINDER_ICON then return true end
        local name = string.lower(o.name or "")
        for _, w in ipairs(BINDER_WORDS) do
            if string.find(name, w, 1, true) then return true end
        end
    end
    return false
end
AU.IsInnkeeper = isInnkeeper   -- (tests)

-- A trainer who also sells (a Skinning trainer with a shop): the chat stays
-- so you pick - Training's "Straight to training" stands down for it too
-- (Malithor, 11-06).
local TRAINER_ICON = 132058
local function isTrainer(opts)
    for _, o in ipairs(opts) do
        if o.icon == TRAINER_ICON or o.overrideIconID == TRAINER_ICON then return true end
        local name = string.lower(o.name or "")
        if string.find(name, "interested in training", 1, true) or string.find(name, "train me", 1, true) then return true end
    end
    return false
end

local function gossipHasQuests()
    local G = C_GossipInfo
    if not G then return false end
    local av = call(G.GetAvailableQuests) or {}
    local ac = call(G.GetActiveQuests) or {}
    return #av > 0 or #ac > 0
end

-- The bank's gossip option: the banker icon, or the banker's own words.
-- Not just "bank": a city guard's directions list has "The bank", and that
-- was being picked (MacDuff, an Orgrimmar Grunt, core 1.26.7).
local BANKER_ICON = 132050
local BANK_WORDS = { "deposit box", "check my bank", "access my bank", "open my bank" }

local function isBank(o)
    if o.icon == BANKER_ICON or o.overrideIconID == BANKER_ICON then return true end
    local name = string.lower(o.name or "")
    for _, w in ipairs(BANK_WORDS) do
        if string.find(name, w, 1, true) then return true end
    end
    return false
end

-- The gossip window we're about to skip is never seen: invisible from the
-- moment we know (the same frame it opens in), back once it closes - or
-- after a second, in case the game didn't take the choice.
local function hideGossip()
    local g = GossipFrame
    if not g then return end
    g:SetAlpha(0)
    AU.gossipHidden = true
    C_Timer.After(1, function()
        if AU.gossipHidden and g then g:SetAlpha(1) AU.gossipHidden = false end
    end)
end
function AU.RestoreGossip()
    if AU.gossipHidden and GossipFrame then GossipFrame:SetAlpha(1) end
    AU.gossipHidden = false
end

local lastBank = 0
--- A banker asking which you want: open the bank. Returns true if it did.
--- SWITCHED OFF (Kerwyn 11-18, taint log): on Forever the bank opens INSIDE
--- our SelectOptionByIndex call, so Blizzard's bank window chose its tab
--- (BankPanel.bankType) as ForeverForge - and every item you used from your
--- bags afterwards (learn a recipe, a lure, split an essence) was blocked
--- with "ForeverForge has been blocked from an action", until a /reload.
--- An addon can't pick the banker's option without that, so it's gone.
AU.BANK_SKIP = false
local function toBank()
    if not AU.BANK_SKIP then return false end
    if not opt("skipBank", true) then return false end
    local bank
    for _, o in ipairs(call(C_GossipInfo.GetOptions) or {}) do
        if isBank(o) then bank = o break end
    end
    if not bank or GetTime() - lastBank < 1 then return false end
    lastBank = GetTime()
    hideGossip()
    C_Timer.After(0, function()
        if GossipFrame and GossipFrame:IsShown() then
            C_GossipInfo.SelectOptionByIndex(bank.orderIndex)
        end
    end)
    return true
end

local lastShop = 0
function AU.OnGossip()
    if AU.Paused() or not C_GossipInfo then return end
    if gossipHasQuests() then return end
    if toBank() then return end
    if not opt("skipGossip", true) then return end
    -- Quest givers are quest automation's (it opens the shop itself when
    -- it's done); with their quests showing, leave the window be.
    if gossipHasQuests() then return end
    local opts = call(C_GossipInfo.GetOptions) or {}
    if isInnkeeper(opts) or isTrainer(opts) then return end
    local shop
    for _, o in ipairs(opts) do if isShop(o) then shop = o break end end
    if not shop then return end
    if #opts > 1 and opt("skipGossipMode", "only") ~= "always" then return end
    -- Gamepad interface: picking the option from our code opens the shop
    -- inside our call, and the pad's bindings come out ForeverForge's
    -- (blocked in fights until /reload - UggaBugga 11-24). One press of
    -- the pad's select button does it instead.
    if F.GamepadUI and F.GamepadUI() then return end
    if GetTime() - lastShop < 1 then return end
    lastShop = GetTime()
    hideGossip()
    C_Timer.After(0, function()
        if GossipFrame and GossipFrame:IsShown() then
            C_GossipInfo.SelectOptionByIndex(shop.orderIndex)
        end
    end)
end

---------------------------------------------------------------- Junk

-- Is a shop open? Tracked from the events, not MerchantFrame:IsShown():
-- on Forever the game shows Blizzard's window a moment AFTER
-- MERCHANT_SHOW (through its interaction manager), and the Vendor module
-- may be showing its own window instead. Checking the frame is what made
-- junk selling quietly do nothing in 1.21.x.
AU.merchantOpen = false

local BAGS = F.API.PlayerBags()   -- the profession bag too

--- The one copy in a bag slot (its item GUID), or nil.
local function guidAt(bag, slot)
    if not (C_Item and C_Item.GetItemGUID and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return nil end
    local guid = call(function() return C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(bag, slot)) end)
    if guid == nil or (issecretvalue and issecretvalue(guid)) or type(guid) ~= "string" or guid == "" then return nil end
    return guid
end

--- Every grey item that sells for something: { bag, slot, value, id, n,
--- guid } - what was there, so a sale can check it's still that item.
local function junk()
    local out = {}
    local C = C_Container
    if not C then return out end
    for _, bag in ipairs(BAGS) do
        for slot = 1, call(C.GetContainerNumSlots, bag) or 0 do
            local info = call(C.GetContainerItemInfo, bag, slot)
            if info and info.quality == 0 and not info.hasNoValue and not info.isLocked then
                -- What a vendor really pays (Core/VendorPrices.lua): some
                -- items fetch less than the game's item data says.
                local price = info.itemID and F.VendorPrice(info.itemID, true) or 0
                if price and price > 0 then
                    out[#out + 1] = { bag, slot, price * (info.stackCount or 1),
                        id = info.itemID, n = info.stackCount or 1, guid = guidAt(bag, slot) }
                end
            end
        end
    end
    return out
end

--- How much junk is in the bags: count, total value in copper.
function AU.JunkSummary()
    local list = junk()
    local total = 0
    for _, j in ipairs(list) do total = total + j[3] end
    local n = #list
    -- The game's own count also includes anything it treats as junk.
    local M = C_MerchantFrame
    if M and M.GetNumJunkItems and AU.merchantOpen then
        n = math.max(n, call(M.GetNumJunkItems) or 0)
    end
    return n, total
end

--- The game's one-call "sell all junk" (the coin-bag button on
--- Blizzard's window). Calling it ourselves skips the confirm box that
--- button puts up.
local function gameSellsJunk()
    local M = C_MerchantFrame
    if not (M and M.SellAllJunkItems) then return false end
    if M.IsSellAllJunkEnabled and call(M.IsSellAllJunkEnabled) == false then return false end
    return true
end

local selling = false

local function report(n, total, paidNothing)
    if opt("report", true) and n > 0 then
        if paidNothing then
            F.Print(string.format("sold %d junk item%s - this shop paid nothing for %s.", n, n == 1 and "" or "s",
                n == 1 and "it" or "them"))
        else
            F.Print(string.format("sold %d junk item%s for %s.", n, n == 1 and "" or "s", money(total)))
        end
    end
end

--- Sell every junk item now, whatever the "Sell junk" setting says
--- (the Vendor window's button uses this). Returns how many went.
function AU.SellJunkNow()
    if selling or not AU.merchantOpen then return 0 end
    local list = junk()
    local total = 0
    for _, j in ipairs(list) do total = total + j[3] end

    if gameSellsJunk() and ((call(C_MerchantFrame.GetNumJunkItems) or #list) > 0) then
        local n = math.max(#list, call(C_MerchantFrame.GetNumJunkItems) or 0)
        -- The game also sells greys whose price isn't loaded yet (not in
        -- `list`), so `total` can say "0g 00s" for a real sale
        -- (hatemachine222, 11-06). What the shop paid is the gold you have
        -- a moment later, less what you had.
        local before = GetMoney and GetMoney() or 0
        local ok = pcall(C_MerchantFrame.SellAllJunkItems)
        if not ok and not AU.junkCallFailed then
            -- Once a session: sold one at a time below instead.
            AU.junkCallFailed = true
            note("Sell junk: the game's sell-all-junk call failed, so junk is sold one item at a time")
        end
        if ok then
            C_Timer.After(1.2, function()
                local got = (GetMoney and GetMoney() or before) - before
                report(n, got > 0 and got or total, got <= 0 and total <= 0)
            end)
            return n
        end
    end

    if #list == 0 then return 0 end
    -- Older clients: one at a time, a few per step - the game drops sales
    -- asked for all at once.
    -- Wohee audit CORE-01 (11-25): each slot is looked at again right
    -- before its sale - still that grey (same item, count and copy),
    -- unlocked, worth something - or it's left alone. Bags change between
    -- steps (a move, a buy), and selling a slot sells whatever is in it.
    local function stillJunk(j)
        local info = call(C_Container.GetContainerItemInfo, j[1], j[2])
        if not (info and info.itemID == j.id and info.quality == 0 and not info.hasNoValue and not info.isLocked
            and (info.stackCount or 1) == j.n) then return false end
        if j.guid and guidAt(j[1], j[2]) ~= j.guid then return false end
        return true
    end
    selling = true
    local i, sold, soldTotal = 0, 0, 0
    local function step()
        if not AU.merchantOpen then selling = false return end
        for _ = 1, 8 do
            i = i + 1
            local j = list[i]
            if not j then
                selling = false
                report(sold, soldTotal)
                return
            end
            if stillJunk(j) then
                call(C_Container.UseContainerItem, j[1], j[2])
                sold, soldTotal = sold + 1, soldTotal + j[3]
            end
        end
        C_Timer.After(0.2, step)
    end
    step()
    return #list
end

--- The automation: sell junk when a shop opens, if switched on.
function AU.SellJunk()
    if not opt("sellJunk", true) then return end
    AU.SellJunkNow()
end

---------------------------------------------------------------- Repair

function AU.Repair()
    if not opt("repair", true) or not CanMerchantRepair or not CanMerchantRepair() then return end
    local cost, can = GetRepairAllCost()
    if not can or not cost or cost <= 0 then return end
    local wantGuild = opt("repairGuild", "own") == "guild"
    local useGuild = wantGuild and CanGuildBankRepair and CanGuildBankRepair()
        and IsInGuild and IsInGuild()
    if useGuild then
        RepairAllItems(true)
        if opt("report", true) then F.Print("repaired everything with guild funds (" .. money(cost) .. ").") end
        return
    end
    if wantGuild then
        note("Auto-repair: guild repair wasn't available, so it used your own gold", {
            inGuild = (IsInGuild and IsInGuild()) and "yes" or "no",
            guildRepair = (CanGuildBankRepair and CanGuildBankRepair()) and "yes" or "no",
        })
    end
    if GetMoney() < cost then
        F.Print("not enough gold to repair everything (" .. money(cost) .. ").")
        note("Auto-repair skipped: not enough gold to repair everything")
        return
    end
    RepairAllItems()
    if opt("report", true) then F.Print("repaired everything for " .. money(cost) .. ".") end
end

---------------------------------------------------------------- Loot

-- The game's own Auto Loot option (Interface > Controls) is yours: we
-- only write it at the moment you flip OUR Auto loot switch - never at
-- login (Yugitoe 11-21: turning our switch off to stop the faster loot
-- switched the game's Auto Loot off again on every reload, even after
-- ticking it back on in the game's options), never while "Core extras" is
-- off (J0k3R 11-17), and never from the default alone.
--- `changed`: you just flipped our switch in the settings window.
function AU.ApplyAutoLoot(changed)
    local s = store()
    if s.GetRaw and s:GetRaw("general.coreExtras", true) == false then return end
    if not changed then return end
    local want = opt("autoLoot", true) and true or false
    local get = (C_CVar and C_CVar.GetCVarBool) or GetCVarBool
    local set = (C_CVar and C_CVar.SetCVar) or SetCVar
    if get and set and get("autoLootDefault") ~= want then
        pcall(set, "autoLootDefault", want and "1" or "0")
    end
end

---------------------------------------------------------------- Events

--- A shop opened: repair now, junk a moment later - unless the pause key
--- is held (then the log's Info says so).
function AU.OnMerchantShow()
    AU.RestoreGossip()
    AU.merchantOpen = true
    if AU.Paused() then
        note("Shop automations (repair, sell junk, restock, ammo) skipped: the pause key was held as the shop opened",
            { key = tostring(store():Get("autoQuest.bypass", "shift")) })
        return
    end
    AU.Repair()
    -- A moment later, so the bag contents and item prices are in.
    C_Timer.After(0.3, function()
        if AU.merchantOpen then AU.SellJunk() end
    end)
end

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_LOGIN", "GOSSIP_SHOW", "GOSSIP_CLOSED", "MERCHANT_SHOW", "MERCHANT_CLOSED")
ev:SetScript("OnEvent", function(_, event)
    if event == "GOSSIP_CLOSED" then AU.RestoreGossip() return end
    if event == "PLAYER_LOGIN" then
        AU.ApplyAutoLoot()
        F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
            if (moduleKey == "core" or moduleKey == nil) then
                if path == "auto.autoLoot" then AU.ApplyAutoLoot(true)
                elseif path == nil then AU.ApplyAutoLoot() end
            end
        end)
    elseif event == "GOSSIP_SHOW" then
        AU.OnGossip()
    elseif event == "MERCHANT_SHOW" then
        AU.OnMerchantShow()
    elseif event == "MERCHANT_CLOSED" then
        AU.merchantOpen = false
    end
end)

------------------------------------------------------------ CHECK MY SETUP

-- The core's own features, for Settings » Errors & reports (core 2.8.0):
-- what a support person asks first. Read-only; no names, no gold.
if F.Errors and F.Errors.RegisterCheck then
    F.Errors.RegisterCheck(ADDON, "Automations", function()
        local function onoff(v) return v and "on" or "off" end
        local function q(k, d) return store():Get("autoQuest." .. k, d) end
        local out = {}
        out[#out + 1] = string.format("shops: sell junk %s, repair %s (%s), say what it did %s",
            onoff(opt("sellJunk", true)), onoff(opt("repair", true)),
            opt("repairGuild", "own") == "guild" and "guild funds first" or "own gold", onoff(opt("report", true)))
        out[#out + 1] = string.format("NPCs: straight to the shop %s (%s)",
            onoff(opt("skipGossip", true)), tostring(opt("skipGossipMode", "only")))
        out[#out + 1] = string.format("looting: auto loot %s, fast loot %s",
            onoff(opt("autoLoot", true)), onoff(opt("fastLoot", true)))
        out[#out + 1] = string.format("auto quest: %s (accept %s, turn in %s, Forever quests: %s, rewards: %s, ask for alt rewards %s)",
            onoff(q("enabled", false)), onoff(q("accept", true)), onoff(q("turnIn", true)),
            tostring(q("forever", "none")), tostring(q("reward", "manual")), onoff(q("altRewards", true)))
        out[#out + 1] = "pause key: " .. tostring(q("bypass", "shift"))
        local AQ = F.AutoQuest
        if AQ and AQ.LegacyLoaded and AQ.LegacyLoaded() then
            out[#out + 1] = "the old Forever AutoQuest addon is enabled: auto quest stands down"
        end
        local V = F.Vendor
        if V and V.Get then
            -- Ammo: the master switch, and whether it asks first (2.9.7).
            local ammoOn = V.AmmoOn and V.AmmoOn() or (not V.AmmoOn and V.Get("ammo.enabled", true))
            out[#out + 1] = string.format("shop window: %s; restock %s, ammo %s",
                tostring(V.Get("window.open", "ours")), onoff(V.Get("restock.enabled", true)),
                onoff(ammoOn) .. (ammoOn and (V.Get("ammo.ask", true) and " (asks first)" or " (buys without asking)") or ""))
        end
        local A = F.Alts
        local okA, on = pcall(function() return A and A.Enabled and A:Enabled() end)
        out[#out + 1] = "alt-aware features: " .. ((okA and on) and "on" or "off")
        return out
    end)
end
