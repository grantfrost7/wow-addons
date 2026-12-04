--[[---------------------------------------------------------------------------
    ForeverForge - Core/AltProbe.lua

    Alt-aware 2.0, plan section 3.13: client facts we must confirm in game
    before the alt features lean on them. This file notices them by itself
    while you play - no chat lines, no windows - and writes the answers to
    ForeverForgeAltsDB.probe (saved on /reload or logout):

        probe[name] = { value, at, detail, n, by }
            value    true / false / a number / a short string;
                     "missing" = the client has no such call,
                     "error"   = the call threw (detail.err says why),
                     "secret"  = the client hid the answer from addons
            at       F.Now() of the last write
            detail   a small table of supporting facts (capped, no secrets)
            n        how many times it was written
            by       the character key that wrote it last

    What is checked, and when:
        login (+5 s, after any fight)   realm + ruleset, hardcore/self-found,
                                        account bank, reagent bag, keyring,
                                        ammo slot, proficiency spells, quest
                                        account flag, mail/played calls exist
        mailbox open                    inbox item links (GetInboxItemLink,
                                        C_TooltipInfo.GetInboxItem), sender
                                        name format, letters from your own
                                        characters and how old they are
        SendMail (hooksecurefunc)       the hook fires, attachments have links,
                                        MAIL_SEND_SUCCESS / MAIL_FAILED follow;
                                        letters to your own characters are
                                        remembered so the alt's mailbox can tell
                                        whether they arrived at once
        auction house                   owned auctions, browse rows, item and
                                        commodity search rows: owners[] name
                                        format, containsAccountItem
        bank / guild bank opened        account bank view, guild bank opens
        TIME_PLAYED_MSG                 fires with both numbers
        TAXIMAP_OPENED                  node list and node states
        CALENDAR_UPDATE_EVENT_LIST      today's events, a HOLIDAY among them,
                                        and a quest log header named after it
                                        (holiday quests, GAP-14)

    Rules: every call is wrapped in pcall and checked for secret values;
    nothing protected is ever called; CheckInbox is never called (the mailbox
    is only read while it is open, from the client's own updates); nothing
    is printed unless you type "/forge probe". Your characters are matched
    by full "First Surname" only, and linked accounts' characters are
    counted apart from this account's. Dev (PRERELEASE) builds only.

        /forge probe         a short summary
        /forge probe all     every probe with its details
        /forge probe clear   start over

    /forge itself lives in Core/Init.lua; this file wraps that command at
    login (Init.lua loads after it) and only takes the "probe" words.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
if not F then return end

local AP = {}
F.AltProbe = AP

-- Dev builds only: recording follows Core/VersionCheck.lua's PRERELEASE
-- flag (loaded before this file), so the release that ships 2.0 records
-- nothing and keeps no letters. false: record nothing (the slash still reads).
AP.ENABLED = not (F.VersionCheck and F.VersionCheck.PRERELEASE == false)

local SEND_KEEP = 10             -- letters to own characters remembered
local SEND_MAX_AGE = 7 * 86400
local INSTANT = 3600             -- arrived within this: "at once" (Classic delay is 1 h)
local MISS_AFTER = 60            -- not there after this long: it didn't arrive at once
local INBOX_MAX = 50             -- the client shows at most 50 letters
local ROWS_MAX = 50              -- auction rows read per update
local MAIL_DAYS = 30             -- a fresh letter's daysLeft
local AGE_SLACK = 120            -- a letter's age estimate may run this far past its send

local PROF_SPELLS = {            -- the proficiency spells Core/Upgrade.lua asks about
    9078, 9077, 8737, 750, 9116, -- cloth, leather, mail, plate, shield
    196, 197, 198, 199, 200, 201, 202, 227, 264, 266, 1180, 2567, 5009, 5011, 15590,
    674,                         -- dual wield
}

local ready = false              -- set at login: the saved file is loaded by then
local mailOpen = false
local mailRead = false           -- this mailbox visit has read the inbox at least once
local mailPartial = false
local mailFound = {}             -- send entries matched during this visit
local last = {}                  -- probe name -> GetTime() of the last write (throttle)
local loginPending = false
local hooked = {}

--------------------------------------------------------------- Helpers

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

local function now()
    if F.Now then
        local ok, t = pcall(F.Now)
        if ok and type(t) == "number" then return t end
    end
    if GetServerTime then
        local ok, t = pcall(GetServerTime)
        if ok and type(t) == "number" and not secret(t) then return t end
    end
    return time()
end

local function clock() return GetTime and GetTime() or 0 end

local function packn(...) return { n = select("#", ...), ... } end

--- Calls fn safely. Returns "missing" | "error", message | "secret" |
--- "ok", results...
local function try(fn, ...)
    if type(fn) ~= "function" then return "missing" end
    local r = packn(pcall(fn, ...))
    if not r[1] then return "error", tostring(r[2]) end
    for i = 2, r.n do
        if secret(r[i]) then return "secret" end
    end
    return "ok", unpack(r, 2, r.n)
end

-- A table field read that can't throw (some client tables refuse unknown keys).
local function field(t, k)
    if type(t) ~= "table" then return nil end
    local ok, v = pcall(function() return t[k] end)
    if not ok or secret(v) then return nil end
    return v
end

-- A call's answer as a boolean. When it didn't answer, v is passed on as
-- is (try's error message, which recordCall keeps).
local function asBool(state, v)
    if state ~= "ok" then return v end
    return v and true or false
end

-- A call's answer for a detail field: the value itself (false kept), "nil"
-- when it answered nothing, else "missing" / "error" / "secret". (Never
-- "x and v or y": a false v would fall through to y.)
local function ans(state, v)
    if state ~= "ok" then return state end
    if v == nil then return "nil" end
    return v
end

local function isLink(v) return type(v) == "string" and v:find("|H", 1, true) ~= nil end

local function itemID(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

--- A saved copy of v: no secrets, no functions, short strings, at most two
--- levels and 24 keys a level.
local function clean(v, depth)
    if secret(v) then return "secret" end
    local t = type(v)
    if t == "nil" or t == "boolean" then return v end
    if t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return tostring(v) end
        return v
    end
    if t == "string" then return #v > 120 and v:sub(1, 120) or v end
    if t ~= "table" then return t end
    depth = depth or 0
    if depth >= 2 then return "table" end
    local out, n = {}, 0
    for k, x in pairs(v) do
        local kt = type(k)
        if (kt == "string" or kt == "number") and not secret(k) then
            n = n + 1
            if n > 24 then out._more = true break end
            out[k] = clean(x, depth + 1)
        end
    end
    return out
end

--- The sorted field names of a result row, as one string.
local function fieldsOf(row)
    if type(row) ~= "table" then return nil end
    local names = {}
    local ok = pcall(function()
        for k in pairs(row) do
            if type(k) == "string" then names[#names + 1] = k end
        end
    end)
    if not ok then return nil end
    table.sort(names)
    return table.concat(names, ",")
end

--- What a player name looks like, without keeping the name.
local function shape(name)
    if secret(name) then return "secret" end
    if type(name) ~= "string" then return type(name) end
    if name == "" then return "empty" end
    local hasRealm = name:find("-", 1, true) ~= nil
    local words = 0
    for _ in name:gsub("%-.*$", ""):gmatch("%S+") do words = words + 1 end
    local s = words >= 2 and "first surname" or "one word"
    return hasRealm and (s .. "-realm") or s
end

local function lower(s) return type(s) == "string" and s:lower() or nil end

--------------------------------------------------------------- Storage

--- The probe table, or nil before login (the saved file isn't loaded yet).
--- Never cached: the alt store may replace ForeverForgeAltsDB (epoch wipe).
local function probes()
    if not ready then return nil end
    if type(ForeverForgeAltsDB) ~= "table" then ForeverForgeAltsDB = {} end
    local p = ForeverForgeAltsDB.probe
    if type(p) ~= "table" then
        p = {}
        ForeverForgeAltsDB.probe = p
    end
    return p
end
AP.DB = probes

local function myKey()
    local ok, k = pcall(F.PlayerKey)
    return ok and k or nil
end

--- Writes one probe. sticky: a recorded true is never replaced by anything
--- else (one good sighting answers the question).
function AP.Record(name, value, detail, sticky)
    if not AP.ENABLED then return end
    local p = probes()
    if not p or type(name) ~= "string" then return end
    local e = p[name]
    if type(e) ~= "table" then
        e = {}
        p[name] = e
    end
    e.n = (e.n or 0) + 1
    if sticky and e.value == true and value ~= true then return end
    e.value = clean(value)
    e.at = now()
    e.detail = detail ~= nil and clean(detail) or nil
    e.by = myKey()
    last[name] = clock()
end

function AP.Get(name)
    local p = probes()
    return p and p[name] or nil
end

--- True when the probe wasn't written in the last `gap` seconds this session.
local function due(name, gap)
    local t = last[name]
    return not t or clock() - t >= gap
end

-- Records a plain "does this call answer" probe.
local function recordCall(name, state, v, detail)
    detail = detail or {}
    if state == "ok" then
        AP.Record(name, v == nil and "nil" or v, detail)
    else
        if state == "error" then detail.err = v end
        AP.Record(name, state, detail)
    end
end

--------------------------------------------------------------- Own characters

-- full: lower(full name) and lower(key) -> { name, account } (account = the
-- linked account's name, nil for this account); firsts: lower(first name)
-- of this account's characters -> true.
local ownCache, ownAt = nil, -100

local function ownNames()
    if ownCache and clock() - ownAt < 30 then return ownCache end
    local full, firsts = {}, {}
    local function add(key, account)
        if type(key) ~= "string" or key == "" or secret(key) then return end
        local name = key:match("^(.-)%-[^%-%s]+$") or key
        if name == "" then return end
        for _, k in ipairs({ name:lower(), key:lower() }) do
            -- This account's character wins over a linked one of the same name.
            local old = full[k]
            if not old or (old.account and not account) then
                full[k] = { name = name, account = account }
            end
        end
        if not account then
            local first = name:match("^(%S+)")
            if first then firsts[first:lower()] = true end
        end
    end
    -- This account: Core/Inventory.lua's records and the alt store's.
    local inv = type(ForeverForgeDB) == "table" and ForeverForgeDB.inventory
    if type(inv) == "table" then for key in pairs(inv) do add(key) end end
    local chars = type(ForeverForgeAltsDB) == "table" and ForeverForgeAltsDB.chars
    if type(chars) == "table" then for key in pairs(chars) do add(key) end end
    add(myKey())
    -- F.Alts adds the linked accounts' characters (row.account set).
    if F.Alts and F.Alts.List then
        local ok, rows = pcall(F.Alts.List, F.Alts, { faction = "all", includeMe = true, includeExcluded = true })
        if ok and type(rows) == "table" then
            for _, row in ipairs(rows) do
                if type(row) == "table" then
                    local acct = row.account
                    add(row.key, (type(acct) == "string" and acct ~= "") and acct or (acct and "linked") or nil)
                end
            end
        end
    end
    ownCache, ownAt = { full = full, firsts = firsts }, clock()
    return ownCache
end

local function myName()
    local ok, n = pcall(F.CharacterName)
    return ok and type(n) == "string" and n or nil
end

--- Is this name one of your characters? Only a full "First Surname" (or
--- the key) counts - never a first name alone (first names aren't unique
--- on Forever). Returns the full name and whether it is on a linked
--- account (true) or this one (false).
local function ownName(name)
    if type(name) ~= "string" or secret(name) or name == "" then return nil end
    local hit = ownNames().full[name:lower()]
    if hit then return hit.name, hit.account ~= nil end
    return nil
end

--- A one-word name that is the first name of one of this account's
--- characters. Only counted in the details, never taken as a match.
local function firstOnly(name)
    if type(name) ~= "string" or secret(name) or name == "" or name:find("%s") then return false end
    local bare = name:match("^([^%-]+)") or name
    return ownNames().firsts[bare:lower()] == true
end

local function isMe(name)
    local me = myName()
    return me ~= nil and lower(name) == me:lower()
end

--------------------------------------------------------------- Login checks

local function checkRealm()
    local st, realm = try(GetRealmName)
    local _, norm = try(GetNormalizedRealmName)
    local _, version, build = try(GetBuildInfo)
    local launch = F.Survey and F.Survey.LAUNCH or 1793750400
    local d = {
        normalized = norm,
        key = F.RealmKey and select(2, try(F.RealmKey)) or nil,
        epoch = now() >= launch and "live" or "beta",
        build = (version or "?") .. "." .. tostring(build or "?"),
    }
    if C_GameRules then
        local s1, preset = try(C_GameRules.GetForeverExperiencePreset)
        local s2, mode = try(C_GameRules.GetActiveGameMode)
        d.preset = ans(s1, preset)
        d.gameMode = ans(s2, mode)
    end
    local s3, region = try(GetCurrentRegion)
    if s3 == "ok" then d.region = region end
    recordCall("realm", st, realm, d)
end

local function checkRules()
    local st, hc = "missing", nil
    if C_GameRules then st, hc = try(C_GameRules.IsHardcoreActive) end
    recordCall("rules.hardcore", st, asBool(st, hc), { source = "C_GameRules.IsHardcoreActive" })

    -- Self-found: Blizzard's docs put it on C_PlayerInfo; older lines had
    -- it on C_GameRules or as a global.
    local src, fn
    if C_PlayerInfo and type(C_PlayerInfo.IsSelfFoundActive) == "function" then
        src, fn = "C_PlayerInfo", C_PlayerInfo.IsSelfFoundActive
    elseif C_GameRules and type(C_GameRules.IsSelfFoundActive) == "function" then
        src, fn = "C_GameRules", C_GameRules.IsSelfFoundActive
    elseif type(_G.IsSelfFoundActive) == "function" then
        src, fn = "global", _G.IsSelfFoundActive
    end
    local s, sf = try(fn)
    recordCall("rules.selfFound", s, asBool(s, sf), { source = src })
end

local function bankType(name)
    return Enum and Enum.BankType and Enum.BankType[name]
end

local function checkBank(where)
    local st, on = "missing", nil
    if C_PlayerInfo then st, on = try(C_PlayerInfo.IsAccountBankEnabled) end
    recordCall("bank.accountEnabled", st, asBool(st, on), { where = where })

    local acct = bankType("Account")
    if C_Bank and acct ~= nil then
        local s, can = try(C_Bank.CanViewBank, acct)
        recordCall("bank.canViewAccount", s, asBool(s, can), { where = where })
    else
        AP.Record("bank.canViewAccount", "missing", { where = where, enum = acct ~= nil })
    end
    local guild = bankType("Guild")
    if C_Bank and guild ~= nil then
        local s, can = try(C_Bank.CanViewBank, guild)
        recordCall("bank.canViewGuild", s, asBool(s, can), { where = where })
    end
end

local function numSlots(bag)
    local fn = C_Container and C_Container.GetContainerNumSlots or _G.GetContainerNumSlots
    return try(fn, bag)
end

local function checkBags()
    local function slots(name, bag, enumName)
        local st, n = numSlots(bag)
        local old = AP.Get(name)
        local maxSeen = old and type(old.detail) == "table" and tonumber(old.detail.maxSeen) or 0
        if st == "ok" and type(n) == "number" and n > maxSeen then maxSeen = n end
        recordCall(name, st, n, {
            bag = bag,
            enum = Enum and Enum.BagIndex and Enum.BagIndex[enumName],
            maxSeen = maxSeen,
        })
    end
    slots("bags.reagentSlots", 5, "ReagentBag")
    slots("bags.keyringSlots", -1, "Keyring")
end

local function checkAmmo()
    local st, slot, tex = try(GetInventorySlotInfo, "AMMOSLOT")
    local d = { texture = tex ~= nil }
    if st == "ok" and type(slot) == "number" then
        local s2, id = try(GetInventoryItemID, "player", slot)
        d.itemID = ans(s2, id)          -- "nil": no ammo equipped
    end
    -- GetInventorySlotInfo may return nothing: no ammo slot is false.
    local v = slot
    if st == "ok" and v == nil then v = false end
    recordCall("equip.ammoSlot", st, v, d)
end

local spellsDone = false

--- C_SpellBook.IsSpellKnown against IsPlayerSpell for the proficiency
--- spells. An empty spellbook (loading) is skipped and tried again.
local function checkSpells()
    if spellsDone then return end
    local isKnown = C_SpellBook and C_SpellBook.IsSpellKnown
    local known, player, differ = {}, {}, {}
    local apiState, anyKnown = type(isKnown) == "function" and "ok" or "missing", false
    for _, id in ipairs(PROF_SPELLS) do
        local s1, k1 = try(isKnown, id)
        local s2, k2 = try(_G.IsPlayerSpell, id)
        if s1 == "error" or s1 == "secret" then apiState = s1 end
        if s1 == "ok" and k1 then known[#known + 1] = id anyKnown = true end
        if s2 == "ok" and k2 then player[#player + 1] = id anyKnown = true end
        if s1 == "ok" and s2 == "ok" and (k1 and true or false) ~= (k2 and true or false) then
            differ[#differ + 1] = id
        end
    end
    if not anyKnown then
        -- Nothing known yet: the spellbook isn't loaded (asked again on
        -- SPELLS_CHANGED) - unless neither call exists at all.
        if type(isKnown) ~= "function" and type(_G.IsPlayerSpell) ~= "function" then
            spellsDone = true
            AP.Record("spells.isSpellKnown", "missing", { isPlayerSpell = "missing" })
        end
        return
    end
    spellsDone = true
    local d = {
        known = table.concat(known, ","),
        isPlayerSpell = table.concat(player, ","),
        differ = table.concat(differ, ","),
        api = apiState,
    }
    if apiState == "ok" then
        AP.Record("spells.isSpellKnown", #known > 0, d)
    else
        AP.Record("spells.isSpellKnown", apiState, d)
    end
end

local function checkQuests()
    local fn = C_QuestLog and C_QuestLog.IsQuestFlaggedCompletedOnAccount
    -- 783 "A Threat Within" (the human start): any ID answers whether it works.
    local st, v = try(fn, 783)
    local d = { perCharacter = C_QuestLog ~= nil and type(C_QuestLog.IsQuestFlaggedCompleted) == "function" }
    if st == "ok" then d.sample = v and true or false end
    recordCall("quests.accountFlag", st, st == "ok" and type(v) or nil, d)
    -- Existence only: calling it asks the server for every character's currencies.
    local req = C_CurrencyInfo and C_CurrencyInfo.RequestCurrencyDataForAccountCharacters
    AP.Record("currency.accountRequest", type(req) == "function")
end

local function checkCalls()
    AP.Record("mail.apis", type(_G.GetInboxItemLink) == "function", {
        GetInboxItemLink = type(_G.GetInboxItemLink),
        GetSendMailItemLink = type(_G.GetSendMailItemLink),
        GetInboxItem = type(_G.GetInboxItem),
        tooltipInboxItem = C_TooltipInfo and type(C_TooltipInfo.GetInboxItem) or "nil",
        GetInboxHeaderInfo = type(_G.GetInboxHeaderInfo),
        SendMail = type(_G.SendMail),
        CheckInbox = type(_G.CheckInbox),
    })
    AP.Record("played.api", type(_G.RequestTimePlayed) == "function", {
        display = ChatFrameUtil and type(ChatFrameUtil.DisplayTimePlayed) or "nil",
        legacyDisplay = type(_G.ChatFrame_DisplayTimePlayed),
        event = not (F.missingEvents and F.missingEvents.TIME_PLAYED_MSG),
    })
    AP.Record("taxi.api", C_TaxiMap and type(C_TaxiMap.GetAllTaxiNodes) == "function" or false, {
        GetTaxiMapID = type(_G.GetTaxiMapID),
        NumTaxiNodes = type(_G.NumTaxiNodes),
        TaxiNodeGetType = type(_G.TaxiNodeGetType),
    })
    local CAL = C_Calendar
    AP.Record("calendar.api", CAL ~= nil and type(CAL.GetNumDayEvents) == "function"
        and type(CAL.GetDayEvent) == "function", {
        OpenCalendar = CAL and type(CAL.OpenCalendar) or "nil",
        GetMonthInfo = CAL and type(CAL.GetMonthInfo) or "nil",
    })
end

-- The wave-4 captures' client facts (Core/AltCapture.lua): skill lines
-- (weapon skills, lockpicking), the ignore list, per-character currencies,
-- mounts. Each feature built on them stays hidden until its data shows up.
local function checkCaptures()
    local SI = C_SkillInfo
    local st, n = try(SI and SI.GetNumSkillLines)
    local ids = {}
    if st == "ok" and tonumber(n) then
        for i = 1, math.min(tonumber(n), 60) do
            local s2, info = try(SI.GetSkillLineInfo, i)
            if s2 == "ok" and type(info) == "table" and not info.isHeader and tonumber(info.skillID) then
                ids[#ids + 1] = info.skillID
            end
        end
    end
    recordCall("skills.lines", st, #ids, { ids = table.concat(ids, ",") })
    local FL = C_FriendList
    AP.Record("social.api", FL ~= nil and type(FL.AddIgnore) == "function" and type(FL.GetNumIgnores) == "function", {
        ignores = FL and select(2, try(FL.GetNumIgnores)) or nil,
    })
    local CI = C_CurrencyInfo
    local cst, size = try(CI and CI.GetCurrencyListSize)
    local own, wide = 0, 0
    if cst == "ok" and tonumber(size) then
        for i = 1, math.min(tonumber(size), 200) do
            local s3, info = try(CI.GetCurrencyListInfo, i)
            if s3 == "ok" and type(info) == "table" and not info.isHeader then
                if info.isAccountWide then wide = wide + 1 else own = own + 1 end
            end
        end
    end
    recordCall("currency.perChar", cst, own > 0, { own = own, accountWide = wide })
    local MJ = C_MountJournal
    local mst, mids = try(MJ and MJ.GetMountIDs)
    recordCall("mounts.api", mst, type(mids) == "table" and #mids or nil)
end

-- Holiday quests (GAP-14, Core/AutoQuest.lua): does Forever's calendar say
-- when a holiday is on, and do that holiday's quests sit under a quest log
-- header with its name? Read when the calendar answers (it is only asked
-- by the holiday feature or the player's own calendar - never from here).
-- "calendar.holidays" and "calendar.questHeader" keep a yes once seen.
local function checkCalendar()
    local C = C_Calendar
    if not (C and type(C.GetNumDayEvents) == "function" and type(C.GetDayEvent) == "function") then return end
    local DT = C_DateAndTime
    local st, t = try(DT and DT.GetCurrentCalendarTime)
    local day = st == "ok" and type(t) == "table" and tonumber(field(t, "monthDay")) or nil
    if not day then return end
    -- The calendar's month offsets count from the month it shows.
    local offset = 0
    local sm, shown = try(C.GetMonthInfo, 0)
    if sm == "ok" and type(shown) == "table" and tonumber(field(shown, "month")) and tonumber(field(shown, "year")) then
        offset = ((tonumber(field(t, "year")) or 0) - shown.year) * 12 + ((tonumber(field(t, "month")) or 0) - shown.month)
    end
    local sn, n = try(C.GetNumDayEvents, offset, day)
    if sn ~= "ok" then
        recordCall("calendar.events", sn, nil)
        return
    end
    local holidays, types = {}, {}
    for i = 1, math.min(tonumber(n) or 0, 30) do
        local se, e = try(C.GetDayEvent, offset, day, i)
        if se == "ok" and type(e) == "table" then
            local kind, title = field(e, "calendarType"), field(e, "title")
            if type(kind) == "string" then types[kind] = (types[kind] or 0) + 1 end
            if kind == "HOLIDAY" and type(title) == "string" and title ~= "" and #holidays < 8 then
                holidays[#holidays + 1] = title
            end
        end
    end
    AP.Record("calendar.events", tonumber(n) or 0, types)
    AP.Record("calendar.holidays", #holidays > 0, { titles = table.concat(holidays, ", ") }, true)
    if #holidays == 0 then return end
    local CQ = C_QuestLog
    local sq, count = try(CQ and CQ.GetNumQuestLogEntries)
    if sq ~= "ok" or not tonumber(count) or count == 0 then return end
    local WA = F.WorldAlts
    local headers, match = {}, nil
    for i = 1, math.min(tonumber(count), 80) do
        local si, info = try(CQ.GetInfo, i)
        local title = si == "ok" and field(info, "isHeader") and field(info, "title") or nil
        if type(title) == "string" and title ~= "" then
            if #headers < 10 then headers[#headers + 1] = title end
            local hit
            if WA and type(WA.HolidayFor) == "function" then
                local ok, h = pcall(WA.HolidayFor, title, holidays)
                if ok then hit = h end
            else
                for _, h in ipairs(holidays) do
                    if h:lower() == title:lower() then hit = h end
                end
            end
            if hit and not match then match = { header = title, holiday = hit } end
        end
    end
    AP.Record("calendar.questHeader", match ~= nil,
        match or { headers = table.concat(headers, ", "), holidays = table.concat(holidays, ", ") }, true)
end
AP.CheckCalendar = checkCalendar

--- Everything that can be read at any time. Never during a fight.
function AP.Check()
    if not AP.ENABLED or not ready then return end
    if InCombatLockdown and InCombatLockdown() then
        loginPending = true
        return
    end
    loginPending = false
    local steps = { checkRealm, checkRules, function() checkBank("login") end, checkBags,
        checkAmmo, checkSpells, checkQuests, checkCalls, checkCaptures }
    for _, step in ipairs(steps) do
        local ok, err = pcall(step)
        if not ok then AP.Record("probe.fault", "error", { err = tostring(err) }) end
    end
end

--------------------------------------------------------------- Mail

-- Letters you sent to your own characters, kept in the probe file (the
-- alt's mailbox may be opened by another character in another session).
local function sends()
    local p = probes()
    if not p then return nil end
    local e = p["mail.ownSends"]
    if type(e) ~= "table" then
        e = { value = 0, n = 0 }
        p["mail.ownSends"] = e
    end
    if type(e.detail) ~= "table" then e.detail = {} end
    return e.detail, e
end

local function prune(list)
    local t = now()
    for i = #list, 1, -1 do
        local s = list[i]
        if type(s) ~= "table" or type(s.at) ~= "number" or t - s.at > SEND_MAX_AGE
            or (not s.ok and t - s.at > 300) then
            table.remove(list, i)
        end
    end
    while #list > SEND_KEEP do table.remove(list, 1) end
end

local function sendsChanged(entry, list)
    entry.value = #list
    entry.at = now()
    entry.by = myKey()
end

local pendingSend           -- the entry SendMail just made, until success/failure

local function onSendMail(recipient, subject)
    if not AP.ENABLED then return end
    AP.sendAt = clock()
    local links, attached = 0, 0
    local maxSend = tonumber(_G.ATTACHMENTS_MAX_SEND) or 12
    local linkState = type(_G.GetSendMailItemLink) == "function" and "ok" or "missing"
    for i = 1, maxSend do
        local s, link = try(_G.GetSendMailItemLink, i)
        if s == "ok" and isLink(link) then links = links + 1 end
        if s == "error" or s == "secret" then linkState = s end
        local s2, name = try(_G.GetSendMailItem, i)
        if s2 == "ok" and name then attached = attached + 1 end
    end
    local to, linked = ownName(recipient)
    local toMe = isMe(recipient)
    -- A linked account's character is counted apart: other delivery rules,
    -- and its mailbox writes the other account's saved file.
    local toAlt = to ~= nil and not toMe and not linked
    AP.Record("mail.sendHook", true, {
        attached = attached,
        links = links,
        linkApi = linkState,
        recipient = shape(recipient),
        toOwnAlt = toAlt,
        toLinked = (to ~= nil and linked) and true or false,
        firstNameOnly = (to == nil and firstOnly(recipient)) and true or false,
    })
    if attached > 0 then
        AP.Record("mail.sendItemLink", links > 0, { attached = attached, links = links, api = linkState }, true)
    end
    pendingSend = nil
    if toAlt then
        local list, entry = sends()
        if not list then return end
        prune(list)
        pendingSend = {
            to = to,
            from = myName(),
            sub = type(subject) == "string" and not secret(subject) and subject:sub(1, 40) or "",
            at = now(),
            ok = false,
        }
        list[#list + 1] = pendingSend
        sendsChanged(entry, list)
    end
end

local function onSendResult(success, failedItem)
    if not AP.ENABLED then return end
    local after = AP.sendAt and (math.floor((clock() - AP.sendAt) * 10 + 0.5) / 10) or nil
    if success then
        AP.Record("mail.sendSuccess", true, { afterHook = after, hookFired = after ~= nil and after < 30 })
    else
        AP.Record("mail.sendFailed", true, { afterHook = after, itemID = failedItem })
    end
    local list, entry = sends()
    if pendingSend and list then
        if success then
            pendingSend.ok = true
        else
            for i = #list, 1, -1 do
                if list[i] == pendingSend then table.remove(list, i) end
            end
        end
        sendsChanged(entry, list)
    end
    pendingSend = nil
    AP.sendAt = nil
end

-- Could letter L (from a character of this account, to me) be send s?
-- Sent by that character to this one, done, and the letter is not older
-- than the send (an old letter left in the box is never a new send).
local function canBe(s, L, me, t)
    return type(s) == "table" and s.ok and type(s.at) == "number"
        and lower(s.from) == lower(L.from) and lower(s.to) == me
        and (L.ageEst == nil or L.ageEst <= (t - s.at) + AGE_SLACK)
end

--- Pairs the letters from your characters with remembered sends, one to
--- one. letters: { { from, sub, ageEst } }. Returns index -> send and
--- index -> true for a loose pair (another subject).
--- Sends already found this visit stay in the running: the client sends
--- MAIL_INBOX_UPDATE again on every read or take, and the same letter must
--- pair with the same send again, not with one that is still missing.
local function pairLetters(letters, list)
    local out, loose, used = {}, {}, {}
    local me = lower(myName())
    if not me then return out, loose end
    local t = now()
    local cands, seen = {}, {}
    local function cand(s)
        if type(s) == "table" and not seen[s] then seen[s] = true cands[#cands + 1] = s end
    end
    for s in pairs(mailFound) do cand(s) end
    if list then for _, s in ipairs(list) do cand(s) end end
    -- 1. The same subject: the send nearest the letter's arrival (the
    --    oldest when its age is unknown).
    for i, L in ipairs(letters) do
        local best, bestGap
        for _, s in ipairs(cands) do
            if not used[s] and s.sub == L.sub and canBe(s, L, me, t) then
                local gap = L.ageEst and math.abs((t - L.ageEst) - s.at) or s.at
                if not best or gap < bestGap then best, bestGap = s, gap end
            end
        end
        if best then out[i], used[best] = best, true end
    end
    -- 2. Another subject: only when the letter's age is known and exactly
    --    one send could be it.
    for i, L in ipairs(letters) do
        if not out[i] and L.ageEst then
            local only, n = nil, 0
            for _, s in ipairs(cands) do
                if not used[s] and canBe(s, L, me, t) then only, n = s, n + 1 end
            end
            if n == 1 then out[i], loose[i], used[only] = only, true, true end
        end
    end
    return out, loose
end

--- "unclear" never replaces a yes or a no.
local function recordUnclear(detail)
    local cur = AP.Get("mail.ownInstant")
    if cur and (cur.value == true or cur.value == false) then return end
    AP.Record("mail.ownInstant", "unclear", detail)
end

local function checkInboxLink(i, count)
    local maxRecv = tonumber(_G.ATTACHMENTS_MAX_RECEIVE) or 16
    for a = 1, math.min(maxRecv, 16) do
        local s0, name, id = try(_G.GetInboxItem, i, a)
        if s0 == "ok" and name then
            local s1, link = try(_G.GetInboxItemLink, i, a)
            local tipLink
            local s2, data
            if C_TooltipInfo then s2, data = try(C_TooltipInfo.GetInboxItem, i, a) else s2 = "missing" end
            if s2 == "ok" then tipLink = field(data, "hyperlink") end
            local good = isLink(link) or isLink(tipLink)
            local d = { getInboxItem = s0, itemID = id, attachments = count }
            if s1 ~= "ok" then d.getInboxItemLink = s1
            elseif isLink(link) then d.getInboxItemLink = "link"
            else d.getInboxItemLink = "nil" end
            if s2 ~= "ok" then d.tooltipInfo = s2
            elseif isLink(tipLink) then d.tooltipInfo = "link"
            else d.tooltipInfo = "no hyperlink" end
            if isLink(link) and isLink(tipLink) then
                d.sameItem = itemID(link) == itemID(tipLink)    -- false: they disagree
            end
            AP.Record("mail.inboxLink", good, d, true)
            return true
        end
    end
    return false
end

--- Reads the open mailbox (only ever while it is open).
local function readInbox()
    if not mailOpen or not AP.ENABLED then return end
    local st, shown, total = try(_G.GetInboxNumItems)
    if st ~= "ok" then
        AP.Record("mail.inbox", st)
        return
    end
    shown, total = tonumber(shown) or 0, tonumber(total) or tonumber(shown) or 0
    mailRead = true
    mailPartial = total > shown
    local list = sends()
    local linkDone = not due("mail.inboxLink", 60)
    local senderShape = nil
    local letters, linked, firstName = {}, 0, 0
    for i = 1, math.min(shown, INBOX_MAX) do
        local s, _, _, sender, subject, _, cod, daysLeft, itemCount = try(_G.GetInboxHeaderInfo, i)
        if s ~= "ok" then
            AP.Record("mail.inbox", s, { shown = shown, total = total })
            return
        end
        if type(sender) == "string" and not senderShape then senderShape = shape(sender) end
        if not linkDone and (tonumber(itemCount) or 0) > 0 then
            linkDone = checkInboxLink(i, itemCount)
        end
        local own, isLinked = ownName(sender)
        if own and isLinked then
            linked = linked + 1
        elseif own and not isMe(own) then
            local left = tonumber(daysLeft)
            letters[#letters + 1] = {
                from = own,
                sub = type(subject) == "string" and subject:sub(1, 40) or "",
                left = left,
                ageEst = left and math.max(0, math.floor((MAIL_DAYS - left) * 86400)) or nil,
                cod = (tonumber(cod) or 0) > 0,
                sender = shape(sender),
            }
        elseif not own and firstOnly(sender) then
            firstName = firstName + 1
        end
    end

    local paired, loose = pairLetters(letters, list)
    for i, L in ipairs(letters) do
        local d = {
            daysLeft = L.left and math.floor(L.left * 1000 + 0.5) / 1000 or nil,
            ageEst = L.ageEst,
            cod = L.cod,
            sender = L.sender,
            letters = #letters,
        }
        local sent = paired[i]
        local new = sent ~= nil and not mailFound[sent]
        if sent then
            d.sentAgo = now() - sent.at
            d.matched = true
            d.sameSubject = not loose[i]
        end
        if new then
            mailFound[sent] = true
            local delay = d.sentAgo
            if loose[i] then
                -- Another subject: likely the letter, but not proof.
                recordUnclear({ delay = delay, loose = true })
            elseif sent.missed then
                -- Missing on an earlier visit, here now: mail between
                -- your characters is delayed.
                AP.Record("mail.ownInstant", false, { missedAt = sent.missed, arrivedBy = delay }, true)
            elseif delay <= INSTANT then
                AP.Record("mail.ownInstant", true, { delay = delay, letters = #letters }, true)
            else
                -- First looked more than an hour later: can't tell.
                recordUnclear({ delay = delay })
            end
        end
        if new or due("mail.fromOwnAlt", 5) then AP.Record("mail.fromOwnAlt", true, d) end
    end
    if due("mail.inbox", 5) then
        AP.Record("mail.inbox", shown, {
            total = total,
            partial = mailPartial,
            sender = senderShape,
            ownLetters = #letters,
            linkedLetters = linked,
            firstNameOnly = firstName,
        })
    end
    -- Found letters are done; the rest wait for a later visit.
    if list then
        local _, entry = sends()
        for j = #list, 1, -1 do
            if mailFound[list[j]] then table.remove(list, j) end
        end
        sendsChanged(entry, list)
    end
end

local inboxQueued = false
local function queueInbox()
    if inboxQueued then return end
    inboxQueued = true
    C_Timer.After(0.3, function()
        inboxQueued = false
        local ok, err = pcall(readInbox)
        if not ok then AP.Record("probe.fault", "error", { err = tostring(err), where = "inbox" }) end
    end)
end

--- Leaving the mailbox: a letter sent to this character a while ago that
--- wasn't there didn't arrive at once.
local function closeMailbox()
    if not mailOpen then return end
    mailOpen = false
    if not mailRead or mailPartial then return end
    local list, entry = sends()
    local me = myName()
    if not list or not me then return end
    local t = now()
    for _, s in ipairs(list) do
        if type(s) == "table" and s.ok and not s.missed and not mailFound[s]
            and lower(s.to) == me:lower() then
            local waited = t - s.at
            if waited >= MISS_AFTER and waited <= INSTANT then
                s.missed = waited
                AP.Record("mail.ownInstant", false, { waited = waited }, true)
            end
        end
    end
    sendsChanged(entry, list)
end

local function hookMail()
    if hooked.SendMail then return end
    if type(_G.SendMail) == "function" and hooksecurefunc then
        local ok = pcall(hooksecurefunc, "SendMail", function(recipient, subject)
            local ok2, err = pcall(onSendMail, recipient, subject)
            if not ok2 then AP.Record("probe.fault", "error", { err = tostring(err), where = "SendMail" }) end
        end)
        hooked.SendMail = ok
        AP.Record("mail.hookInstalled", ok)
    else
        AP.Record("mail.hookInstalled", "missing")
    end
end

--------------------------------------------------------------- Auction house

-- One row of item or commodity search results.
local function readRow(row, acc)
    if type(row) ~= "table" then return end
    acc.rows = acc.rows + 1
    acc.fields = acc.fields or fieldsOf(row)
    local hasAcct = field(row, "containsAccountItem")
    if hasAcct ~= nil then
        acc.acctField = true
        if hasAcct then acc.acct = acc.acct + 1 end
    end
    if field(row, "containsOwnerItem") then acc.mine = acc.mine + 1 end
    local owners = field(row, "owners")
    if type(owners) == "table" then
        acc.ownersField = true
        local total = tonumber(field(row, "totalNumberOfOwners")) or 0
        if total > #owners then acc.hidden = acc.hidden + 1 end
        for _, name in ipairs(owners) do
            if not secret(name) and type(name) == "string" then
                acc.shape = acc.shape or shape(name)
                local own, linked = ownName(name)
                if own and linked then
                    -- A linked account's listing: not this account's item,
                    -- so containsAccountItem says nothing about alts here.
                    acc.linked = acc.linked + 1
                elseif own and not isMe(own) then
                    -- Full name, this account: the only kind that counts.
                    acc.alt = acc.alt + 1
                    if hasAcct ~= nil then
                        acc.altFlagged = acc.altFlagged + 1
                        if hasAcct then acc.agree = acc.agree + 1 end
                    end
                elseif not own and firstOnly(name) then
                    acc.firstOnly = acc.firstOnly + 1
                end
            elseif secret(name) then
                acc.shape = "secret"
            end
        end
    end
end

local function newAcc()
    return { rows = 0, acct = 0, mine = 0, alt = 0, altFlagged = 0, agree = 0, linked = 0, firstOnly = 0, hidden = 0 }
end

local function recordSearch(kind, total, acc)
    AP.Record("ah." .. kind, total, {
        read = acc.rows,
        fields = acc.fields,
        accountRows = acc.acct,
        ownerRows = acc.mine,
        altRows = acc.alt,
        linkedRows = acc.linked,
        firstNameOnly = acc.firstOnly,
        hiddenOwners = acc.hidden,
    })
    if acc.rows == 0 then return end
    if acc.acctField then
        AP.Record("ah.accountItem", acc.acct > 0, {
            rows = acc.rows, altRows = acc.alt, altFlagged = acc.altFlagged, agree = acc.agree,
            linkedRows = acc.linked, firstNameOnly = acc.firstOnly, from = kind,
        }, true)
    else
        AP.Record("ah.accountItem", "missing", { from = kind }, true)
    end
    if acc.ownersField then
        if acc.shape then AP.Record("ah.ownersFormat", acc.shape, { from = kind }) end
    else
        AP.Record("ah.ownersFormat", "missing", { from = kind })
    end
    if acc.alt > 0 then
        -- agree / flagged: of this account's full-name alt rows that carry
        -- containsAccountItem, how many had it set.
        AP.Record("ah.ownerIsAlt", true, {
            rows = acc.alt, flagged = acc.altFlagged, agree = acc.agree,
            linkedRows = acc.linked, firstNameOnly = acc.firstOnly, from = kind,
        }, true)
    end
end

local function itemSearch(itemKey)
    local AH = C_AuctionHouse
    if not AH or type(itemKey) ~= "table" then return end
    local st, n = try(AH.GetNumItemSearchResults, itemKey)
    if st ~= "ok" then AP.Record("ah.itemSearch", st) return end
    local acc = newAcc()
    for i = 1, math.min(tonumber(n) or 0, ROWS_MAX) do
        local s, row = try(AH.GetItemSearchResultInfo, itemKey, i)
        if s == "ok" then readRow(row, acc) end
    end
    recordSearch("itemSearch", n, acc)
end

local function commoditySearch(id)
    local AH = C_AuctionHouse
    if not AH or type(id) ~= "number" then return end
    local st, n = try(AH.GetNumCommoditySearchResults, id)
    if st ~= "ok" then AP.Record("ah.commoditySearch", st) return end
    local acc = newAcc()
    for i = 1, math.min(tonumber(n) or 0, ROWS_MAX) do
        local s, row = try(AH.GetCommoditySearchResultInfo, id, i)
        if s == "ok" then readRow(row, acc) end
    end
    recordSearch("commoditySearch", n, acc)
end

local function browse()
    local AH = C_AuctionHouse
    if not AH then return end
    local st, rows = try(AH.GetBrowseResults)
    if st ~= "ok" or type(rows) ~= "table" then AP.Record("ah.browse", st) return end
    local acctField, own = false, 0
    for i = 1, math.min(#rows, ROWS_MAX) do
        local row = rows[i]
        if field(row, "containsAccountItem") ~= nil then acctField = true end
        if field(row, "containsOwnerItem") then own = own + 1 end
    end
    AP.Record("ah.browse", #rows, {
        fields = fieldsOf(rows[1]),
        accountField = acctField,
        ownerRows = own,
    })
end

local function owned()
    local AH = C_AuctionHouse
    if not AH then return end
    local st, list = try(AH.GetOwnedAuctions)
    if st ~= "ok" or type(list) ~= "table" then AP.Record("ah.owned", st) return end
    local s2, full = try(AH.HasFullOwnedAuctionResults)
    local first = list[1]
    local d = { fields = fieldsOf(first) }
    if s2 == "ok" then d.full = full and true or false else d.full = s2 end
    if first ~= nil then
        d.link = isLink(field(first, "itemLink"))
        d.timeLeftSeconds = type(field(first, "timeLeftSeconds")) == "number"
        d.timeLeft = field(first, "timeLeft")
        d.status = field(first, "status")
    end
    AP.Record("ah.owned", #list, d)
end

--------------------------------------------------------------- Taxi, played

local function taxi(system)
    local st, mapID = try(_G.GetTaxiMapID)
    local _, num = try(_G.NumTaxiNodes)
    local d = { system = system, mapID = ans(st, mapID), numTaxiNodes = num }
    local count
    if type(mapID) == "number" and C_TaxiMap then
        local s, nodes = try(C_TaxiMap.GetAllTaxiNodes, mapID)
        if s == "ok" and type(nodes) == "table" then
            count = 0
            local states = { current = 0, reachable = 0, unreachable = 0, other = 0 }
            local E = Enum and Enum.FlightPathState or {}
            for _, node in ipairs(nodes) do
                count = count + 1
                local state = field(node, "state")
                if state == (E.Current or 0) then states.current = states.current + 1
                elseif state == (E.Reachable or 1) then states.reachable = states.reachable + 1
                elseif state == (E.Unreachable or 2) then states.unreachable = states.unreachable + 1
                else states.other = states.other + 1 end
            end
            d.states = states
            d.fields = fieldsOf(nodes[1])
            if nodes[1] ~= nil then d.nodeID = type(field(nodes[1], "nodeID")) == "number" end
        else
            d.allNodes = s
        end
    end
    if count == nil and type(num) == "number" then
        local s, kind = try(_G.TaxiNodeGetType, 1)
        d.firstType = ans(s, kind)
    end
    AP.Record("taxi.nodes", count or num or "none", d)
end

local function played(total, level)
    AP.Record("played.msg", type(total) == "number" and type(level) == "number", {
        total = type(total) == "number" and total or type(total),
        level = type(level) == "number" and level or type(level),
    })
end

--------------------------------------------------------------- Summary

local function ago(t)
    if type(t) ~= "number" then return "?" end
    local s = math.max(0, now() - t)
    if s < 90 then return math.floor(s) .. "s" end
    if s < 5400 then return math.floor(s / 60 + 0.5) .. "m" end
    if s < 129600 then return math.floor(s / 3600 + 0.5) .. "h" end
    return math.floor(s / 86400 + 0.5) .. "d"
end

local function show(v)
    if v == nil then return "?" end
    if v == true then return "yes" end
    if v == false then return "no" end
    if v == "error" then return "failed" end      -- (the word in chat reads like a Lua error)
    return tostring(v)
end

local LINES = {
    { "mail", { { "inbox links", "mail.inboxLink" }, { "send hook", "mail.sendHook" },
        { "sent ok", "mail.sendSuccess" }, { "from own alt", "mail.fromOwnAlt" }, { "own mail at once", "mail.ownInstant" } } },
    { "auction", { { "account items", "ah.accountItem" }, { "owner names", "ah.ownersFormat" },
        { "alt seen as owner", "ah.ownerIsAlt" }, { "owned", "ah.owned" } } },
    { "bank", { { "account bank", "bank.accountEnabled" }, { "account view", "bank.canViewAccount" },
        { "guild bank opened", "bank.guildOpened" } } },
    { "rules", { { "realm", "realm" }, { "hardcore", "rules.hardcore" }, { "self-found", "rules.selfFound" } } },
    { "bags", { { "reagent slots", "bags.reagentSlots" }, { "keyring slots", "bags.keyringSlots" },
        { "ammo slot", "equip.ammoSlot" } } },
    { "other", { { "IsSpellKnown", "spells.isSpellKnown" }, { "quest account flag", "quests.accountFlag" },
        { "/played reply", "played.msg" }, { "flight nodes", "taxi.nodes" } } },
    { "calendar", { { "holiday seen", "calendar.holidays" }, { "holiday quest header", "calendar.questHeader" },
        { "disenchant table", "de.thresholds" } } },
}

--- The short summary, as lines.
function AP.Summary()
    local p = probes() or {}
    local count, newest = 0, nil
    for _, e in pairs(p) do
        if type(e) == "table" then
            count = count + 1
            if type(e.at) == "number" and (not newest or e.at > newest) then newest = e.at end
        end
    end
    local out = {
        "alt probes: " .. count .. " recorded" .. (newest and (", newest " .. ago(newest) .. " ago") or "")
            .. (AP.ENABLED and "" or " (recording is off in this build)")
            .. ". /forge probe all lists every one; /forge probe clear starts over.",
    }
    for _, line in ipairs(LINES) do
        local parts = {}
        for _, item in ipairs(line[2]) do
            local e, v = p[item[2]], nil
            if type(e) == "table" then v = e.value end    -- (false is an answer)
            parts[#parts + 1] = item[1] .. " " .. show(v)
        end
        out[#out + 1] = "  " .. line[1] .. ": " .. table.concat(parts, " · ")
    end
    return out
end

local function flat(d)
    if type(d) ~= "table" then return tostring(d) end
    local keys = {}
    for k in pairs(d) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do
        local v = d[k]
        if v == nil then v = d[tonumber(k)] end
        if type(v) == "table" then v = "{" .. flat(v) .. "}" end
        if v == "error" then v = "failed" end
        parts[#parts + 1] = k .. "=" .. tostring(v)
    end
    return table.concat(parts, " ")
end

--- Every probe with its details, as lines.
function AP.All()
    local p = probes() or {}
    local names = {}
    for name, e in pairs(p) do
        if type(e) == "table" then names[#names + 1] = name end
    end
    table.sort(names)
    local out = {}
    for _, name in ipairs(names) do
        local e = p[name]
        local line = name .. " = " .. show(e.value) .. " (" .. ago(e.at) .. " ago, x" .. tostring(e.n or 1) .. ")"
        if type(e.detail) == "table" and name ~= "mail.ownSends" then
            line = line .. " " .. flat(e.detail)
        end
        out[#out + 1] = line
    end
    if #out == 0 then out[1] = "alt probes: nothing recorded yet." end
    return out
end

function AP.Clear()
    if type(ForeverForgeAltsDB) == "table" then
        -- A hand-entered answer (/forge probe de yes|no) isn't a probe
        -- reading: it stays.
        local old = type(ForeverForgeAltsDB.probe) == "table" and ForeverForgeAltsDB.probe["de.thresholds"]
        ForeverForgeAltsDB.probe = { ["de.thresholds"] = old or nil }
    end
    last = {}
    spellsDone = false
end

function AP.Slash(arg)
    arg = arg and arg:lower() or ""
    local lines
    if arg == "clear" then
        AP.Clear()
        lines = { "alt probes cleared. They fill in again as you play." }
    elseif arg == "all" then
        lines = AP.All()
    elseif arg == "de yes" or arg == "de no" then
        -- Checked by hand in game (plan probe 9): does the Classic item
        -- level -> Enchanting table hold here? Turns DE routing on or off.
        if not AP.ENABLED then
            lines = { "Probes are off in this build - nothing was recorded." }
        else
            AP.Record("de.thresholds", arg == "de yes", { by = "hand" })
            local e = AP.Get("de.thresholds")
            if type(e) == "table" and e.value == (arg == "de yes") then
                lines = { "Disenchant skill table marked " .. (arg == "de yes" and "right" or "wrong") .. " for this client." }
            else
                lines = { "Couldn't save that - nothing was recorded." }
            end
        end
    else
        lines = AP.Summary()
    end
    for _, line in ipairs(lines) do F.Print(line) end
end

-- /forge is Core/Init.lua's command, set up after this file loads: wrap it
-- at login and pass everything but "probe" straight through.
local function hookSlash()
    if AP.slashHooked or type(SlashCmdList) ~= "table" then return end
    local orig = SlashCmdList.FOREVERFORGE
    if type(orig) == "function" then
        AP.slashHooked = true
        SlashCmdList.FOREVERFORGE = function(msg, ...)
            local m = type(msg) == "string" and msg:gsub("^%s+", ""):gsub("%s+$", ""):lower() or ""
            if m == "probe" or m:match("^probe%s") then
                AP.Slash(m:match("^probe%s+(.+)$"))
                return
            end
            return orig(msg, ...)
        end
    else
        AP.slashHooked = true
        SLASH_FOREVERFORGEPROBE1 = "/ffprobe"
        SlashCmdList.FOREVERFORGEPROBE = function(msg) AP.Slash(msg) end
    end
end

--------------------------------------------------------------- Events

local handlers = {}

handlers.PLAYER_ENTERING_WORLD = function()
    C_Timer.After(5, function() AP.Check() end)
end

handlers.PLAYER_REGEN_ENABLED = function()
    if loginPending then AP.Check() end
end

handlers.SPELLS_CHANGED = function()
    if not spellsDone and due("spells.isSpellKnown", 10) then
        last["spells.isSpellKnown"] = clock()
        checkSpells()
    end
end

handlers.BAG_UPDATE_DELAYED = function()
    if due("bags.reagentSlots", 120) then checkBags() end
end

handlers.MAIL_SHOW = function()
    mailOpen, mailRead, mailPartial, mailFound = true, false, false, {}
    ownCache = nil
    hookMail()
end
handlers.MAIL_INBOX_UPDATE = function() if mailOpen then queueInbox() end end
handlers.MAIL_CLOSED = function() closeMailbox() end
handlers.MAIL_SEND_SUCCESS = function() onSendResult(true) end
-- MAIL_FAILED also fires when taking an item from a letter fails: only a
-- send in flight (the hook ran) counts.
handlers.MAIL_FAILED = function(itemID)
    if AP.sendAt then onSendResult(false, itemID) end
end

handlers.AUCTION_HOUSE_SHOW = function() ownCache = nil end
handlers.OWNED_AUCTIONS_UPDATED = function() if due("ah.owned", 5) then owned() end end
handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = function() if due("ah.browse", 10) then browse() end end
handlers.ITEM_SEARCH_RESULTS_UPDATED = function(itemKey) if due("ah.itemSearch", 3) then itemSearch(itemKey) end end
handlers.COMMODITY_SEARCH_RESULTS_UPDATED = function(id) if due("ah.commoditySearch", 3) then commoditySearch(id) end end

handlers.BANKFRAME_OPENED = function() checkBank("bank") end
handlers.GUILDBANKFRAME_OPENED = function() AP.Record("bank.guildOpened", true) end

handlers.TIME_PLAYED_MSG = function(total, level) played(total, level) end
handlers.CALENDAR_UPDATE_EVENT_LIST = function()
    -- (The holiday reader asks the quest log a few seconds later too.)
    if due("calendar.events", 60) then checkCalendar() end
end
handlers.TAXIMAP_OPENED = function(system) taxi(system) end

local frame = F.NewFrame("Frame")
AP.frame = frame
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        ready = true
        hookSlash()
        if not AP.ENABLED then
            -- A release build keeps no names or subjects from a dev build.
            local p = type(ForeverForgeAltsDB) == "table" and ForeverForgeAltsDB.probe
            if type(p) == "table" then p["mail.ownSends"] = nil end
            return
        end
        hookMail()
        F.RegisterEvents(frame, "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED",
            "BAG_UPDATE_DELAYED", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "MAIL_SEND_SUCCESS",
            "MAIL_FAILED", "AUCTION_HOUSE_SHOW", "OWNED_AUCTIONS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
            "ITEM_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_UPDATED", "BANKFRAME_OPENED",
            "GUILDBANKFRAME_OPENED", "TIME_PLAYED_MSG", "TAXIMAP_OPENED", "CALENDAR_UPDATE_EVENT_LIST")
        return
    end
    local h = handlers[event]
    if not h or not AP.ENABLED then return end
    local ok, err = pcall(h, ...)
    if not ok then AP.Record("probe.fault", "error", { err = tostring(err), where = event }) end
end)
