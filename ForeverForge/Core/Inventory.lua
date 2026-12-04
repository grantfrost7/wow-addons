--[[---------------------------------------------------------------------------
    ForeverForge - Core/Inventory.lua

    What each of your characters carries, so an item's tooltip can say who
    else has it (Core/AltTooltip.lua draws that block from these counts):

        You: 60 (bags 20 · bank 40)
        Alts · 45 on 2 characters
          Brandy Mae (Bank): 40 (bank)        6d
          Kael Stone: 5 (bags)                2h

    Saved account-wide, ForeverForgeDB.inventory[playerKey] =
        { name, realm, faction, class, money, stamp (last online),
          bags = { [itemID] = count }, bagsStamp, bagsEst,
          keys = { [itemID] = count }, bank = { [itemID] = count },
          bankStamp, guid, epoch }

    Bags are counted a moment after they change, and once more at logout;
    the bank only while it is open (the game can't read it anywhere else)
    and as it closes, so a character's bank is as it was the last time it
    was opened. Gold is kept too (money): the Bags money shows every
    character's on hover.

    The bags count every bag you carry, the profession (reagent) bag
    included; the keyring is kept apart (keys). bagsStamp and bankStamp
    say when each was really counted (server time, F.Now): a gold change
    moves neither, and right after login, when the bags can read empty for
    a moment, an empty count isn't saved. bagsEst marks a stamp carried
    over from before 2.0 (it was the last-online time then). guid and
    epoch are Core/AltStore.lua's: who the character really is, and
    whether the record is from the beta.

    `name` is the full "First Surname" (F.CharacterName), refreshed each time
    that character logs in; the key (F.PlayerKey) is only ever a label.
    Characters share first names, so lists always show the full name.

    Weapons and armor are also kept by item string (a random suffix stays
    itself) with whether each copy is bound, in the character's AltsDB
    record (gear, Core/AltStore.lua AS.SetGear): bags at each count, the
    bank while it's open. The account bank (when the client has one this
    character can see) and each guild bank tab shown are saved once for
    the account (ForeverForgeAltsDB.accountBank / guildBanks).

    The gold list (INV:GoldTooltip, INV:GoldData) with alt-aware features
    on: you first, then your included alts with the age of each count,
    "+mail" and "+listed" beside them (never in the totals), totals split
    you / alts here / linked accounts, and the week's change.

    The tooltip block (F.Alts:DrawItemBlock, 2.0) goes where the UI
    module's tooltip and the Auction module's customized one put it, or
    the item tooltip builder's "Your other characters" row; on any tooltip
    none of them drew on, it goes at the bottom (onItem below), so it's
    there without any module. INV:Lines, the 1.x lines, is kept for a
    module older than this core: it returns nothing now the block is
    drawn here.

    The gold list shows every faction, the other one marked, so its totals
    match the other accounts'. Characters on your other accounts
    (Core/Accounts.lua) are listed too, on the same realm whatever their
    faction, tagged with the account's name (and their faction when it
    isn't yours).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local INV = {}
F.Inventory = INV

-- At most this many characters listed in a tooltip, then "+N more".
local MAX_LINES = 5

-- Bags settle for a moment before they're counted (a loot or a sort is
-- many small changes).
local DEBOUNCE = 1.5

-- An empty count right after login is tried again this long after, at
-- most EMPTY_TRIES times, before it's believed.
local EMPTY_RETRY = 5
local EMPTY_TRIES = 2

-- The tooltips the lines go on (the comparison tooltips stay clean).
local TIPS = { GameTooltip = true, ItemRefTooltip = true }

-- The other-account tag: a dim violet, apart from the names' color.
local TAG_COLOR = "|cff9488C0"

local function store() return F.Config:GetStore("core") end

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
end

local function now() return F.Now and F.Now() or (time and time() or 0) end

local function db()
    if type(ForeverForgeDB) ~= "table" then return nil end
    ForeverForgeDB.inventory = ForeverForgeDB.inventory or {}
    return ForeverForgeDB.inventory
end

--- This character's record, or nil while the name isn't known yet.
--- Moves "last online" (stamp) on; never the bag or bank stamps.
local function mine()
    local all = db()
    local name = F.CharacterName()
    if not all or not name then return nil end
    -- Who this character is (a rename, a new one with an old name, the
    -- launch clear-out) is settled before anything is written.
    local AS = F.AltStore
    if AS and AS.EnsureIdentity then
        -- "wait": saved under the full name, surname not read yet - a copy
        -- under the half name would only be thrown away.
        local ok, _, why = pcall(AS.EnsureIdentity)
        if ok and why == "wait" then return nil end
    end
    local key = F.PlayerKey()
    local guid = call(_G.UnitGUID, "player")
    if type(guid) ~= "string" or guid == "" or (issecretvalue and issecretvalue(guid)) then guid = nil end
    -- The key changes once the surname is known: drop the half-named copy
    -- (remembered per character). Only when that record is still this
    -- character's: after a rename another character may have taken the
    -- old name, and the record under it is theirs now.
    local c = type(ForeverForgeCharDB) == "table" and ForeverForgeCharDB or nil
    if c then
        if c.inventoryKey and c.inventoryKey ~= key then
            local old = all[c.inventoryKey]
            local theirs = type(old) == "table" and old.guid ~= nil and old.guid ~= guid
            if not theirs then all[c.inventoryKey] = nil end
        end
        c.inventoryKey = key
    end
    local r = all[key]
    if type(r) ~= "table" then
        r = { bags = {}, bank = {} }
        all[key] = r
    end
    local _, class = UnitClass("player")
    r.name, r.realm, r.class = name, F.RealmKey(), class
    r.faction = UnitFactionGroup and UnitFactionGroup("player") or r.faction
    r.stamp = now()
    if guid then r.guid = guid end
    if AS and AS.Epoch then r.epoch = AS.Epoch(r.stamp) end
    return r
end

------------------------------------------------------------------- Counting

-- Looked up when used: the client's container API, whichever it has.
local function containerAPI()
    local C = C_Container or {}
    return C, C.GetContainerNumSlots or _G.GetContainerNumSlots
end

local function itemAt(bag, slot)
    local C = containerAPI()
    if C.GetContainerItemInfo then
        local info = call(C.GetContainerItemInfo, bag, slot)
        if type(info) == "table" then return info.itemID, info.stackCount, info.hyperlink, info.isBound end
        return nil
    end
    local _, count, _, _, _, _, link = call(_G.GetContainerItemInfo, bag, slot)
    local id = link and tonumber(string.match(link, "item:(%d+)"))
    return id, count, link
end

-- Weapons and armor that go in a slot (Core/Upgrade.lua's), by item ID:
-- true / false. Their item strings are kept apart (plan DATA-05), so a
-- random suffix is told from the plain item.
local gearCache = {}
local function isGear(id)
    local g = gearCache[id]
    if g == nil then
        g = false
        local info = C_Item and C_Item.GetItemInfoInstant
        if type(info) == "function" then
            local ok, _, _, _, equipLoc, _, classID = pcall(info, id)
            local slots = F.Upgrade and F.Upgrade.SLOTS
            if ok and (classID == 2 or classID == 4) and type(equipLoc) == "string" and slots and slots[equipLoc] then
                g = true
            end
        end
        gearCache[id] = g
    end
    return g
end
INV.IsGear = isGear

-- One copy of gear into a place's list (AltStore.SetGear's shape): a
-- bound copy only counts while no unbound copy of it is there.
local function addGear(gear, link, count, bound)
    local AS = F.AltStore
    local s = type(link) == "string" and not (issecretvalue and issecretvalue(link)) and AS and AS.ItemString(link)
    if not s then return end
    local e = gear[s]
    if not e then
        gear[s] = { n = count or 1, bound = bound and true or false }
    elseif e.bound and not bound then
        gear[s] = { n = count or 1, bound = false }
    elseif e.bound == (bound and true or false) then
        e.n = e.n + (count or 1)
    end
end

--- Add up every slot of these bags. nil when they have no slots at all -
--- at login the bags can, for a moment, and that mustn't wipe what was
--- saved. Also returns the slots and the number of items found. With
--- `gear`, weapons and armor go in it too ({ [itemString] = { n, bound } }).
local function countBags(bags, gear)
    local _, GetNumSlots = containerAPI()
    local out, slots, items = {}, 0, 0
    for _, bag in ipairs(bags) do
        local n = call(GetNumSlots, bag) or 0
        slots = slots + n
        for slot = 1, n do
            local id, count, link, bound = itemAt(bag, slot)
            if id then
                out[id] = (out[id] or 0) + (count or 1)
                items = items + 1
                if gear and isGear(id) then addGear(gear, link, count, bound) end
            end
        end
    end
    if slots == 0 then return nil, 0, 0 end
    return out, slots, items
end
INV.CountBags = countBags

--- The keyring's bag index on this client (-1 on Forever), or nil.
function INV.KeyringBag()
    return (Enum and Enum.BagIndex and Enum.BagIndex.Keyring) or _G.KEYRING_CONTAINER
end

--- Everything carried except the keyring: the backpack and bags, and the
--- profession (reagent) bag. That one was missed - Linen in the
--- profession bag didn't count (alt-awareness review, 10-11). Empty slots
--- add nothing, so a bag that isn't there costs nothing.
function INV.CarriedBags()
    local out, have = {}, {}
    local last = _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or _G.NUM_BAG_SLOTS or 4
    for bag = 0, last do
        out[#out + 1] = bag
        have[bag] = true
    end
    local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if type(reagent) == "number" and not have[reagent] then out[#out + 1] = reagent end
    return out
end

--- The character's own bank containers (never the account bank: it isn't
--- any one character's).
function INV.BankBags()
    local out = {}
    if C_Bank and C_Bank.FetchPurchasedBankTabData and Enum and Enum.BankType and Enum.BankType.Character then
        local tabs = call(C_Bank.FetchPurchasedBankTabData, Enum.BankType.Character)
        if type(tabs) == "table" then
            for _, tab in ipairs(tabs) do
                if tab.ID then out[#out + 1] = tab.ID end
            end
            return out
        end
    end
    out[1] = _G.BANK_CONTAINER or -1
    local first = (_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or _G.NUM_BAG_SLOTS or 4) + 1
    for bag = first, first + (_G.NUM_BANKBAGSLOTS or 7) - 1 do out[#out + 1] = bag end
    return out
end

local bankOpen = false
local pending = false

-- This session: has a count of the bags been believed yet, and how many
-- empty ones were set aside before it.
local realRead = false
local emptySkips = 0

function INV:IsBankOpen() return bankOpen end

--- Has this session counted the bags for real yet?
function INV:HasRead() return realRead end

local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if b[k] ~= v then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

local function changed(section)
    local AS = F.AltStore
    if AS and AS.Changed then AS.Changed(F.PlayerKey(), section) end
end

--- @param closing  the bank is closing: its count is only taken if it
---                 still reads something (it may already read empty).
--- @param logout   the last count before logging out: no retries, and an
---                 empty one is only believed after a real one.
-- Gold you can trust (Olli 11-13: every alt showed 0 gold). On this
-- client GetMoney reads 0 while you log out, and can for a moment at login
-- before your gold arrives - and those zeros were saved as the
-- character's gold. A 0 counts only once the game has confirmed it (a
-- money change, or 10 seconds into the session); at logout the game isn't
-- asked at all. nil: nothing trustworthy yet (keep what was saved).
local goodMoney, moneyTrusted = nil, false
function F.KnownMoney(atLogout)
    if atLogout then return goodMoney end
    local m = call(GetMoney)
    if type(m) ~= "number" or (issecretvalue and issecretvalue(m)) then return goodMoney end
    if m > 0 then moneyTrusted = true end
    if m > 0 or moneyTrusted then goodMoney = m return m end
    return goodMoney
end
function F.TrustMoney() moneyTrusted = true end

function INV:Scan(closing, logout)
    if not closing then pending = false end
    local r = mine()
    if not r then return end
    local what
    local AS = F.AltStore
    -- This character's AltsDB record: its gear (weapons and armor by item
    -- string, plan DATA-05) lives there.
    local rec = AS and AS.Char and AS.Char(F.PlayerKey(), true)
    local gearMoved = false

    local bagGear = {}
    local bags, _, items = countBags(INV.CarriedBags(), bagGear)
    if bags then
        -- Right after login every bag can read empty while the items load:
        -- try again before believing that over what was saved.
        local saved = type(r.bags) == "table" and next(r.bags) ~= nil
        if items == 0 and saved and not realRead and (logout or emptySkips < EMPTY_TRIES) then
            if not logout then
                emptySkips = emptySkips + 1
                if C_Timer and C_Timer.After then C_Timer.After(EMPTY_RETRY, function() INV:Scan() end) end
            end
        else
            if not same(r.bags, bags) then what = "bags" end
            r.bags = bags
            r.bagsStamp, r.bagsEst = now(), nil
            realRead = true
            local keyring = INV.KeyringBag()
            if keyring then
                local keys = countBags({ keyring })
                if not same(r.keys, keys) then what = "bags" end
                r.keys = keys
            end
            if rec and AS.SetGear(rec, "b", bagGear) then gearMoved = true end
        end
    end

    if bankOpen then
        local bankGear = {}
        local bank = countBags(INV.BankBags(), bankGear)
        if bank and not (closing and next(bank) == nil and type(r.bank) == "table" and next(r.bank) ~= nil) then
            if not same(r.bank, bank) then what = what and "inventory" or "bank" end
            r.bank = bank
            r.bankStamp = now()
            if rec and AS.SetGear(rec, "k", bankGear) then gearMoved = true end
        end
        pcall(INV.ScanAccountBank, INV, closing)
    end
    r.money = F.KnownMoney(logout) or r.money
    if what then changed(what) end
    if gearMoved then changed("gear") end
end

------------------------------------------------------------ Account bank

-- The account bank (plan GAP-18): one place every character shares, so it
-- is nobody's - saved once in ForeverForgeAltsDB.accountBank = { items =
-- "id:n,...", at, by } and shown as its own row. Only on a client that
-- has one turned on and lets this character see it (checked each time).

--- Is there an account bank this character can read now (bank open)?
function INV.AccountBankOn()
    if not bankOpen then return false end
    local PI = C_PlayerInfo
    if not (PI and type(PI.IsAccountBankEnabled) == "function") or not call(PI.IsAccountBankEnabled) then return false end
    local B = C_Bank
    local T = Enum and Enum.BankType and Enum.BankType.Account
    if not (B and type(B.CanViewBank) == "function" and T) then return false end
    return call(B.CanViewBank, T) and true or false
end

--- The account bank's containers (its tabs), or an empty list.
function INV.AccountBankBags()
    local out = {}
    local B = C_Bank
    local T = Enum and Enum.BankType and Enum.BankType.Account
    if not (B and type(B.FetchPurchasedBankTabData) == "function" and T) then return out end
    for _, tab in ipairs(call(B.FetchPurchasedBankTabData, T) or {}) do
        if type(tab) == "table" and tab.ID then out[#out + 1] = tab.ID end
    end
    return out
end

function INV:ScanAccountBank(closing)
    if not INV.AccountBankOn() then return false end
    local bags = INV.AccountBankBags()
    if #bags == 0 then return false end
    local counts = countBags(bags)
    if not counts then return false end
    local AS = F.AltStore
    local d = AS and AS.DB and AS.DB()
    if not d then return false end
    local old = type(d.accountBank) == "table" and d.accountBank or nil
    -- Closing can read empty: never over what was there.
    if closing and next(counts) == nil and old and old.items and old.items ~= "" then return false end
    local packed = AS.PackCounts(counts)
    d.accountBank = { items = packed, at = now(), by = F.PlayerKey() }
    if not old or old.items ~= packed then changed("accountBank") end
    return true
end

-------------------------------------------------------------- Guild bank

-- A guild bank, as a place (plan GAP-19): each tab this character could
-- see, counted as it was shown, with its own stamp. Saved per guild in
-- ForeverForgeAltsDB.guildBanks["Guild-PvE"] = { name, tabs = { [tab] =
-- { items = "id:n,...", at, n (tab name) } }, numTabs, opened }. Tabs
-- never shown stay unknown. Only when the guild bank opens on this client.
-- opened: when its vault last opened here (Core/AltCheck.lua counts that
-- as read, also with no tab this rank can see).

local guildOpen = false
local GUILD_SLOTS = 98

--- The key a guild's bank is saved under ("Guild-PvE": its realm group,
--- 2.9.8 - shards never mattered, and the game no longer names them), or nil.
function INV.GuildKey()
    local name = call(_G.GetGuildInfo, "player")
    if type(name) ~= "string" or name == "" or (issecretvalue and issecretvalue(name)) then return nil end
    return name .. "-" .. tostring(F.RealmGroup()), name
end

--- The guild's vault opened: stamp it (its tabs are counted as shown).
function INV.GuildOpened()
    local key, name = INV.GuildKey()
    local AS = F.AltStore
    local d = key and AS and AS.DB and AS.DB()
    if not d then return false end
    d.guildBanks = type(d.guildBanks) == "table" and d.guildBanks or {}
    local g = type(d.guildBanks[key]) == "table" and d.guildBanks[key] or { tabs = {} }
    g.name = name
    g.tabs = type(g.tabs) == "table" and g.tabs or {}
    g.opened = now()
    d.guildBanks[key] = g
    return true
end

--- Count the guild bank tab on show now. True when saved.
function INV:ScanGuildTab()
    if not guildOpen then return false end
    local key, name = INV.GuildKey()
    local tab = tonumber(call(_G.GetCurrentGuildBankTab))
    if not key or not tab or tab < 1 then return false end
    -- (pcall directly: the local call() passes on only two values.)
    if type(_G.GetGuildBankTabInfo) ~= "function" then return false end
    local okT, tabName, _, viewable = pcall(_G.GetGuildBankTabInfo, tab)
    if not okT or viewable == false then return false end
    local counts, any = {}, false
    local max = tonumber(_G.MAX_GUILDBANK_SLOTS_PER_TAB) or GUILD_SLOTS
    for slot = 1, max do
        local _, count = call(_G.GetGuildBankItemInfo, tab, slot)
        local link = call(_G.GetGuildBankItemLink, tab, slot)
        local id = type(link) == "string" and not (issecretvalue and issecretvalue(link)) and tonumber(link:match("item:(%d+)"))
        if id then
            counts[id] = (counts[id] or 0) + (tonumber(count) or 1)
            any = true
        elseif count ~= nil then
            any = true
        end
    end
    -- A tab whose items haven't arrived yet reads with no link and no count.
    local AS = F.AltStore
    local d = AS and AS.DB and AS.DB()
    if not d then return false end
    d.guildBanks = type(d.guildBanks) == "table" and d.guildBanks or {}
    local g = type(d.guildBanks[key]) == "table" and d.guildBanks[key] or { tabs = {} }
    g.name = name
    g.tabs = type(g.tabs) == "table" and g.tabs or {}
    g.numTabs = tonumber(call(_G.GetNumGuildBankTabs)) or g.numTabs
    local packed = AS.PackCounts(counts)
    local old = g.tabs[tab]
    if not any and type(old) == "table" and old.items and old.items ~= "" then return false end
    g.tabs[tab] = { items = packed, at = now(), n = type(tabName) == "string" and tabName or nil }
    d.guildBanks[key] = g
    if not (type(old) == "table" and old.items == packed) then changed("guildBank") end
    return true
end

local function scanSoon()
    if pending then return end
    pending = true
    if C_Timer and C_Timer.After then C_Timer.After(DEBOUNCE, function() INV:Scan() end) else INV:Scan() end
end

------------------------------------------------------------------ Tooltips

--- "Walord Icyhot": the saved full name, or the key without its realm for
--- a record saved before the name was (the key is the same full name).
--- The faction's bank character gets " (Bank)" after it, as everywhere.
local function displayName(key, r)
    local name
    if type(r.name) == "string" and r.name ~= "" then
        name = r.name
    else
        name = (string.gsub(tostring(key), "%-[^%-]*$", ""))
    end
    local A = F.Alts
    if A and A.IsBank then
        local ok, bank = pcall(A.IsBank, A, key)
        if ok and bank then name = name .. " (Bank)" end
    end
    return name
end

--- " [Account 2]" (or " [Account 2, Horde]", or " [Horde]" for one of this
--- account's in the gold list), in its own color; "" for this account's
--- characters of your faction.
local function tagOf(account, faction)
    if not account and not faction then return "" end
    local text = account and faction and (account .. ", " .. faction) or account or faction
    return " " .. TAG_COLOR .. "[" .. text .. "]|r"
end

--- The other accounts' characters on this realm (Core/Accounts.lua): calls
--- fn(key, record, accountName, faction) - faction only when it isn't this
--- character's. Skips any also saved on this account.
local function eachOther(fn)
    local A = F.Accounts
    if not (A and A.Characters) then return end
    local all = db() or {}
    local realm = F.RealmKey()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    for _, c in ipairs(A:Characters()) do
        local r = c.record
        if not all[c.key] and (r.realm == nil or F.SameRealm(r.realm, realm)) then
            fn(c.key, r, c.account, (faction and r.faction and r.faction ~= faction) and r.faction or nil)
        end
    end
end

--- Other characters (same realm and faction, plus your other accounts'
--- on this realm) with any of this item: { name, bags, bank, account,
--- faction }, most first.
function INV:Holders(itemID)
    local all = db()
    if not all or type(itemID) ~= "number" then return {} end
    local me = F.PlayerKey()
    local realm = F.RealmKey()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local out = {}
    for key, r in pairs(all) do
        if key ~= me and type(r) == "table" and (r.realm == nil or F.SameRealm(r.realm, realm))
            and (not faction or not r.faction or r.faction == faction) then
            -- The keyring counts with the bags here: one number for both.
            local bags = (type(r.bags) == "table" and r.bags[itemID] or 0)
                + (type(r.keys) == "table" and r.keys[itemID] or 0)
            local bank = type(r.bank) == "table" and r.bank[itemID] or 0
            if bags + bank > 0 then
                out[#out + 1] = { name = displayName(key, r), bags = bags, bank = bank }
            end
        end
    end
    eachOther(function(key, r, account, otherFaction)
        local bags = type(r.bags) == "table" and r.bags[itemID] or 0
        local bank = type(r.bank) == "table" and r.bank[itemID] or 0
        if bags + bank > 0 then
            out[#out + 1] = { name = displayName(key, r), bags = bags, bank = bank,
                account = account, faction = otherFaction }
        end
    end)
    table.sort(out, function(a, b)
        if a.bags + a.bank ~= b.bags + b.bank then return a.bags + a.bank > b.bags + b.bank end
        return a.name < b.name
    end)
    return out
end

--- The lines for one tooltip, or nil: the setting is off, it isn't an
--- item tooltip we write on, nobody else has the item, or the lines are
--- already on it. A caller that adds them calls INV:Drawn(tip) after.
function INV:Lines(tip, itemID)
    -- 2.0: the You / Alts block replaces these lines. A module older than
    -- this core still asks; it gets nothing, and the block goes on the
    -- tooltip once (onItem) instead of twice.
    if F.Alts and F.Alts.DrawItemBlock then return nil end
    if not tip or not TIPS[tip.GetName and tip:GetName() or ""] then return nil end
    if tip.fgInventoryDrawn or not store():Get("inventory.tooltip", true) then return nil end
    local holders = self:Holders(itemID)
    if #holders == 0 then return nil end

    -- Always the full "First Surname": characters share first names, and
    -- a lone "Walord" can't say which Walord it is.
    local out = {}
    for i, h in ipairs(holders) do
        if i > MAX_LINES then
            out[#out + 1] = "+" .. (#holders - MAX_LINES) .. " more"
            break
        end
        local name = h.name .. tagOf(h.account, h.faction)
        local text
        if h.bags > 0 and h.bank > 0 then
            text = string.format("%s: %d (+%d bank)", name, h.bags, h.bank)
        elseif h.bags > 0 then
            text = string.format("%s: %d", name, h.bags)
        else
            text = string.format("%s: %d in the bank", name, h.bank)
        end
        out[#out + 1] = text
    end
    return out
end

function INV:Drawn(tip) if tip then tip.fgInventoryDrawn = true end end

------------------------------------------------- Gold (alt-aware 2.0)

-- The gold list with ages (plan OVER-01): you first, then your included
-- alts of this faction (this account's, then linked accounts'), each with
-- the age of its count; gold waiting in an alt's mail and gold its live
-- auctions would bring are shown beside it, never added in. Totals split
-- You / Alts on this account / Alts on linked accounts / All characters.
local GOLD_ROWS = 12
local DOT = " \194\183 "

local function goldAlts()
    local A = F.Alts
    if not (A and A.List and A.Get and A.Enabled) then return nil end
    local ok, on = pcall(A.Enabled, A)
    if not ok or not on then return nil end
    return A
end

-- What an alt's auctions still running would bring (unit price times
-- quantity), from Auction's saved listings; ended ones are left out.
local function listedOf(v, t)
    local list = type(v) == "table" and v.ah
    if type(list) ~= "table" then return 0 end
    list = type(list.listings) == "table" and list.listings or list
    local sum = 0
    for _, l in pairs(list) do
        if type(l) == "table" then
            local exp = tonumber(l.exp or l.ends)
            local u, q = tonumber(l.u or l.unit) or 0, tonumber(l.q or l.qty) or 1
            if (not exp or exp > t) and u > 0 then sum = sum + u * math.max(1, q) end
        end
    end
    return sum
end

--- The gold, you apart from your alts: { you, alts = { { key, name,
--- money, mail, listed, age, account }, ... most first }, here, other,
--- linked, unseen, mail, listed, oldest }. nil when alt-aware features are
--- off (or there's no F.Alts).
function INV:GoldData()
    local A = goldAlts()
    if not A then return nil end
    local t = now()
    local out = { you = call(GetMoney) or 0, alts = {}, here = 0, other = 0, unseen = 0, mail = 0, listed = 0 }
    local AM = F.AltMail
    for _, row in ipairs(call(A.List, A, {}) or {}) do
        local v = call(A.Get, A, row.key)
        local money = v and tonumber(v.money)
        if money then
            local mail = 0
            if AM and AM.Counts and not row.countsOnly then
                local ok, c = pcall(AM.Counts, AM, row.key)
                mail = ok and type(c) == "table" and tonumber(c.money) or 0
            end
            local listed = listedOf(v, t)
            out.mail, out.listed = out.mail + mail, out.listed + listed
            local okA, age = pcall(A.AgeText, A, row.key, "seen", { color = true })
            out.alts[#out.alts + 1] = { key = row.key, name = call(A.Name, A, row, { tag = true }) or row.name,
                money = money, mail = mail, listed = listed, age = okA and age or "", account = row.account }
            if row.account then
                out.other, out.linked = out.other + money, true
            else
                out.here = out.here + money
                local seen = tonumber(row.seen)
                if seen and (not out.oldest or seen < out.oldest) then out.oldest = seen end
            end
        else
            out.unseen = out.unseen + 1
        end
    end
    table.sort(out.alts, function(a, b)
        if a.money ~= b.money then return a.money > b.money end
        return a.key < b.key
    end)
    return out
end

-- The 2.0 list (see GoldData). True when drawn.
local function goldTooltip2(tip, money)
    local g = INV:GoldData()
    if not g then return false end
    local M = F.Media
    local function rgb(role) return M:TipRGB(role) end
    local function dbl(left, right, role)
        local r, gg, b = rgb(role or "tipBody")
        tip:AddDoubleLine(left, right or "", r, gg, b, 1, 1, 1)
    end
    local muted = "|cff999999"
    local function extras(a)
        local s = ""
        if (a.mail or 0) > 0 then s = s .. "  " .. muted .. "+|r" .. money(a.mail) .. muted .. " mail|r" end
        if (a.listed or 0) > 0 then s = s .. "  " .. muted .. "+|r" .. money(a.listed) .. muted .. " listed|r" end
        return s
    end
    M:TipLine(tip, "Gold on your characters", "tipTitle")
    local me = F.CharacterName and F.CharacterName()
    dbl(me and ("You (" .. me .. ")") or "You", money(g.you), "tipAccent")
    if #g.alts == 0 then
        if g.unseen > 0 then
            M:TipLine(tip, "Your alts' gold isn't counted yet: log in on each once.", "tipMuted", true)
        else
            M:TipLine(tip, "No other characters yet - log in on each once, or link an account (Core \194\187 Your characters).",
                "tipMuted", true)
        end
        return true
    end
    M:TipLine(tip, "Alts" .. DOT .. #g.alts .. (#g.alts == 1 and " character" or " characters"), "tipMuted")
    local shown = math.min(#g.alts, GOLD_ROWS)
    for i = 1, shown do
        local a = g.alts[i]
        dbl(a.name, money(a.money) .. extras(a) .. (a.age ~= "" and ("  " .. a.age) or ""))
    end
    if #g.alts > shown then
        local rest = { money = 0, mail = 0, listed = 0 }
        for i = shown + 1, #g.alts do
            rest.money = rest.money + g.alts[i].money
            rest.mail = rest.mail + (g.alts[i].mail or 0)
            rest.listed = rest.listed + (g.alts[i].listed or 0)
        end
        dbl("+" .. (#g.alts - shown) .. " more", money(rest.money) .. extras(rest), "tipMuted")
    end
    if g.unseen > 0 then
        M:TipLine(tip, g.unseen .. (g.unseen == 1 and " more alt's" or " more alts'") .. " gold not seen yet: log in on each once.",
            "tipMuted", true)
    end
    tip:AddLine(" ")
    dbl("You", money(g.you), "tipTitle")
    if g.linked then
        dbl("Alts on this account", money(g.here), "tipTitle")
        dbl("Alts on linked accounts", money(g.other), "tipTitle")
    else
        dbl("Alts", money(g.here), "tipTitle")
    end
    dbl("All characters", money(g.you + g.here + g.other), "tipTitle")
    -- Kept out of the totals: it's the alt's gold once it takes the letter
    -- or the auction sells.
    if g.mail > 0 then dbl("Waiting in your alts' mail", money(g.mail), "tipMuted") end
    if g.listed > 0 then dbl("On the auction house (if it sells)", money(g.listed), "tipMuted") end
    -- The week's change (plan GAP-15), from each character's own logins.
    local A = F.Alts
    local week = F.Config:GetStore("core"):Get("alts.goldWeek", true) ~= false
    if week and A and A.GoldChange then
        local ok, total, parts = pcall(A.GoldChange, A, 7 * 86400)
        if ok and type(total) == "number" and total ~= 0 and type(parts) == "table" then
            local sign = total > 0 and "+" or "-"
            local list = {}
            for i, p in ipairs(parts) do
                if i > 3 then break end
                list[#list + 1] = p.label .. " " .. (p.delta > 0 and "+" or "-") .. money(math.abs(p.delta))
            end
            dbl("This week: " .. sign .. money(math.abs(total)), table.concat(list, DOT), "tipMuted")
        end
    end
    return true
end

--- Gold on every character of this account on this realm, this one
--- included, whatever their faction - counted the same way as the other
--- accounts' (OtherGold), so the totals add up: total, { { name, money,
--- me, faction }, ... } (me: this character; faction only when it isn't
--- yours). For a gold display's tooltip.
function INV:Gold()
    -- This character's gold as it is now, even before its first count.
    local r = mine()
    if r then r.money = F.KnownMoney() or r.money end
    local all = db() or {}
    local me = F.PlayerKey()
    local realm = F.RealmKey()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local total, out = 0, {}
    for key, rec in pairs(all) do
        if type(rec) == "table" and type(rec.money) == "number" and (rec.realm == nil or F.SameRealm(rec.realm, realm)) then
            total = total + rec.money
            out[#out + 1] = { name = displayName(key, rec), money = rec.money, me = key == me,
                faction = (faction and rec.faction and rec.faction ~= faction) and rec.faction or nil }
        end
    end
    table.sort(out, function(a, b)
        if a.money ~= b.money then return a.money > b.money end
        return a.name < b.name
    end)
    return total, out
end

--- Gold on your other accounts' characters on this realm: total,
--- { { name, money, account, faction }, ... } by account, most first.
function INV:OtherGold()
    local total, out = 0, {}
    eachOther(function(key, r, account, otherFaction)
        if type(r.money) == "number" then
            total = total + r.money
            out[#out + 1] = { name = displayName(key, r), money = r.money, account = account, faction = otherFaction }
        end
    end)
    table.sort(out, function(a, b)
        if a.account ~= b.account then return a.account < b.account end
        if a.money ~= b.money then return a.money > b.money end
        return a.name < b.name
    end)
    return total, out
end

--- The gold tooltip for a money display: each of your characters on this
--- realm with its gold (the other faction's marked), this one marked, and
--- the total - then your other accounts' characters, tagged, and the
--- totals for this account and for all of them. Adds to `tip`
--- (GameTooltip when nil) after the caller's SetOwner; the caller shows it.
--- `money` turns copper into text (the caller's own coins); plain
--- "12g 34s 56c" without it.
function INV:GoldTooltip(tip, money)
    tip = tip or GameTooltip
    local M = F.Media
    money = money or function(c) return M:FormatMoney(c) end
    -- 2.0: you first, alts with ages, split totals (alt-aware features on).
    local ok, drawn = pcall(goldTooltip2, tip, money)
    if ok and drawn then return end
    local total, list = self:Gold()
    local otherTotal, others = self:OtherGold()
    M:TipLine(tip, "Gold on your characters", "tipTitle")
    for _, c in ipairs(list) do
        local r, g, b = M:TipRGB(c.me and "tipAccent" or "tipBody")
        tip:AddDoubleLine((c.me and (c.name .. " (you)") or c.name) .. tagOf(nil, c.faction), money(c.money), r, g, b, 1, 1, 1)
    end
    for _, c in ipairs(others) do
        local r, g, b = M:TipRGB("tipBody")
        tip:AddDoubleLine(c.name .. tagOf(c.account, c.faction), money(c.money), r, g, b, 1, 1, 1)
    end
    if #others > 0 then
        local r, g, b = M:TipRGB("tipTitle")
        tip:AddDoubleLine("This account", money(total), r, g, b, 1, 1, 1)
        tip:AddDoubleLine("All accounts", money(total + otherTotal), r, g, b, 1, 1, 1)
    elseif #list > 1 then
        local r, g, b = M:TipRGB("tipTitle")
        tip:AddDoubleLine("Total", money(total), r, g, b, 1, 1, 1)
    else
        M:TipLine(tip, "Your other characters show here once they've logged in with ForeverForge.", "tipMuted", true)
    end
end

-- The fallback: the block at the bottom of an item tooltip nobody else
-- drew it on. Registered a frame after login, so it runs after the UI and
-- Auction modules' own tooltip code.
local function onItem(tip, data)
    -- Not every tooltip the game runs item hooks on is a GameTooltip: some
    -- have no GetItem / AddLine ("attempt to call a nil value", 10-04).
    if type(tip) ~= "table" or type(tip.AddLine) ~= "function" or type(tip.Show) ~= "function" then return end
    local id, link
    if type(tip.GetItem) == "function" then
        local _
        _, link, id = tip:GetItem()
    end
    id = id or (data and data.id)
    if type(id) ~= "number" or (issecretvalue and issecretvalue(id)) then return end
    if type(link) ~= "string" or (issecretvalue and issecretvalue(link)) then link = nil end
    local Alts = F.Alts
    if Alts and Alts.DrawItemBlock then
        -- Only the item tooltip and a clicked link's, as before.
        if not TIPS[tip.GetName and tip:GetName() or ""] then return end
        if Alts:DrawItemBlock(tip, id, { link = link }) > 0 then tip:Show() end
        return
    end
    local lines = INV:Lines(tip, id)
    if not lines then return end
    local c = F.Media and F.Media.color and F.Media.color.textMuted or { 0.6, 0.6, 0.6 }
    for _, text in ipairs(lines) do tip:AddLine(text, c[1], c[2], c[3]) end
    INV:Drawn(tip)
    tip:Show()
end

local function hookTooltips()
    local P = TooltipDataProcessor
    local T = Enum and Enum.TooltipDataType
    if P and P.AddTooltipPostCall and T and T.Item then
        P.AddTooltipPostCall(T.Item, function(tip, data)
            local ok, err = pcall(onItem, tip, data)
            if not ok and not INV.errored then
                INV.errored = true
                F.Errors.Caught("item counts", err)
            end
        end)
    end
    for name in pairs(TIPS) do
        local tip = _G[name]
        if tip and tip.HookScript then
            pcall(tip.HookScript, tip, "OnTooltipCleared", function(self) self.fgInventoryDrawn = nil end)
        end
    end
end

-------------------------------------------------------------------- Events

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED",
    "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "BANK_TABS_CHANGED",
    "PLAYER_MONEY", "PLAYER_LOGOUT", "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED", "GUILDBANKBAGSLOTS_CHANGED")
local guildQueued = false
ev:SetScript("OnEvent", function(_, event)
    if event == "GUILDBANKFRAME_OPENED" then
        guildOpen = true
        pcall(INV.GuildOpened)
        return
    elseif event == "GUILDBANKFRAME_CLOSED" then
        guildOpen = false
        return
    elseif event == "GUILDBANKBAGSLOTS_CHANGED" then
        -- Each tab's items arrive in bursts: counted once they settle.
        if guildOpen and not guildQueued then
            guildQueued = true
            local function go()
                guildQueued = false
                pcall(INV.ScanGuildTab, INV)
            end
            if C_Timer and C_Timer.After then C_Timer.After(0.5, go) else go() end
        end
        return
    end
    if event == "PLAYER_LOGIN" then
        if C_Timer and C_Timer.After then C_Timer.After(0, hookTooltips) else hookTooltips() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Not at once: the bags can read empty for a moment at login.
        if C_Timer and C_Timer.After then
            C_Timer.After(5, scanSoon)
            -- By now a 0 is really 0 (a character with no gold).
            C_Timer.After(10, function() F.TrustMoney() F.KnownMoney() end)
        end
    elseif event == "BANKFRAME_OPENED" then
        bankOpen = true
        scanSoon()
    elseif event == "BANKFRAME_CLOSED" then
        -- One last count of the bank as it closes, for anything moved in
        -- the last moment; the bags are counted again once they settle.
        if bankOpen then INV:Scan(true) end
        bankOpen = false
        scanSoon()
    elseif event == "PLAYER_MONEY" then
        -- Gold only: the bag and bank stamps stay when they were counted.
        F.TrustMoney()
        local r = mine()
        if r then r.money = F.KnownMoney() or r.money end
    elseif event == "PLAYER_LOGOUT" then
        -- The last count, at once (no time to wait for the bags to settle).
        local ok = pcall(INV.Scan, INV, false, true)
        if not ok then pending = false end
    else
        scanSoon()
    end
end)
