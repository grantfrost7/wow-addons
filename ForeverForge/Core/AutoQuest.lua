--[[---------------------------------------------------------------------------
    ForeverForge - Core/AutoQuest.lua

    Accepts and turns in quests for you. This was the standalone Forever
    AutoQuest addon (1.0.2); it lives in core now, with its slash-command and
    StartupProfile options moved into the settings window under "Auto quest".

    Why the old addon kept failing at busy NPCs: Forever loads the Mainline
    gossip frame (Gethe wow-ui-source, forever branch), where the 1.12-era
    globals GetNumGossipActiveQuests / GetGossipActiveQuests do not exist and
    no deprecation shim brings them back. The old gossip path read an empty
    list, fell back to GossipTitleButtonN globals that the ScrollBox gossip
    frame also does not have, and gave up. So any NPC that showed a gossip
    list - several quests, or quests plus a vendor - got no automation at
    all. Only NPCs that skip straight to the quest text worked.

    This version reads C_GossipInfo, which gives every quest's ID and whether
    it is finished, and selects by quest ID. The plain quest greeting frame
    (QUEST_GREETING) still uses the index-based globals, which Mainline does
    keep, and GetActiveTitle there also reports completion.

    At an NPC:
      1. finished quests are turned in
      2. new quests are picked up
      3. active quests of unknown state are tried, and closed again if they
         turn out to be unfinished
      Unfinished quests are never opened when the client says so.
      4. once nothing is left that needs you, a vendor's shop is opened

    Forever's own quests are numbered far above anything in the original game
    (91741 seen), so anything over CLASSIC_MAX_ID counts as a Forever quest,
    and the "Forever's new quests" setting decides what happens to those.

    Settings live in the core schema under "autoQuest" (see Core/Init.lua).

    Your other characters (2.0, F.WorldAlts below): what each of your
    characters has on in the world, saved as it plays, and the lines the
    quest windows, the quest log, the loot rolls and the reputation bars
    build from it. A reward that suits one of your alts is never picked for
    it: Auto quest stops and lets you choose (autoQuest.altRewards) -
    unless you opt in to "take it for my focus alt" (autoQuest.altRewardPick,
    bind-on-equip only).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local AQ = {}
F.AutoQuest = AQ

-- Original-game quest IDs top out around 9,300. Forever's own client data
-- (QuestV2, build 1.60.1, D:/AddonVersions/Data/quest/questv2.csv) has no
-- quest at all between 9,999 and 55,296; everything above is later content
-- (the Library books' quests, 78xxx-84xxx) or Forever's own (91xxx-99xxx).
local CLASSIC_MAX_ID = 9999

--- Is this quest new in WoW Forever (not in the original game)? Also for
--- Core/QuestMarks.lua.
function AQ.IsForeverQuest(id)
    id = tonumber(id)
    return id ~= nil and id > CLASSIC_MAX_ID
end

-- A visit to one NPC lasts until you talk to someone else, or this long.
local VISIT_TIMEOUT = 180

-- The client fires the quest events more than once for a single quest.
local DEBOUNCE = 1

-- The shop gossip option's icon (Interface\GossipFrame\VendorGossipIcon).
local VENDOR_ICON = 132060
local VENDOR_WORDS = { "browse your goods", "buy something", "let me browse", "what do you have for sale" }

local legacyLoaded = false     -- the old standalone addon is still enabled
local autoOpened = false       -- the open quest window is one we selected

-- What the client has open with the NPC, from the events. The windows can
-- disagree with this - that is the stuck state the watchdog below clears.
local open = { quest = false, gossip = false }

-- How long after one of our actions a conversation may sit open with no
-- window on screen before we close it.
local WATCHDOG = 3

---------------------------------------------------------------------- Helpers

local function store() return F.Config:GetStore("core") end

local function opt(key, fallback)
    return store():Get("autoQuest." .. key, fallback)
end

local function debug(msg)
    if opt("debug", false) then F.Print("|cff888888quest:|r " .. msg) end
end

--- "Why it didn't happen", for the error log (Settings » Errors &
--- reports, Info): a stable message, the quest's ID in `context`.
local function note(msg, context)
    local E = F.Errors
    if E and E.Note then E.Note(ADDON, "Auto quest: " .. msg, { context = context }) end
end

--- Is the old standalone addon still enabled (auto quest stands down)?
function AQ.LegacyLoaded() return legacyLoaded end

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e = pcall(fn, ...)
    if ok then return a, b, c, d, e end
    return nil
end

local function bypassHeld()
    local m = opt("bypass", "shift")
    if m == "shift" then return IsShiftKeyDown() end
    if m == "ctrl" then return IsControlKeyDown() end
    if m == "alt" then return IsAltKeyDown() end
    return false
end

local function active()
    if not opt("enabled", false) or legacyLoaded then return false end
    if bypassHeld() then
        debug("pause key held, standing down")
        note("skipped - the pause key was held")
        return false
    end
    return true
end

local lastKey, lastTime = nil, 0
local function debounce(key)
    local now = GetTime()
    if key == lastKey and (now - lastTime) < DEBOUNCE then return false end
    lastKey, lastTime = key, now
    return true
end

local function currentQuestID()
    local id = call(GetQuestID)
    if id and id > 0 then return id end
    return nil
end

--- May this quest be automated at this stage ("accept" or "turnin")?
local function allowed(id, stage)
    if not id or id <= CLASSIC_MAX_ID then return true end
    local mode = opt("forever", "none")
    if mode == "all" then return true end
    if mode == "turnin" then return stage == "turnin" end
    return false
end

local function questLogFull()
    local count
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries then
        local _, n = call(C_QuestLog.GetNumQuestLogEntries)
        count = n
    elseif GetNumQuestLogEntries then
        local _, n = call(GetNumQuestLogEntries)
        count = n
    end
    local max = (C_QuestLog and call(C_QuestLog.GetMaxNumQuestsCanAccept)) or MAX_QUESTS
    return count and max and count >= max or false
end

local function shown(f)
    return f and f.IsShown and f:IsShown() or false
end

--- Run on the next frame. Acting inside the event itself raced Blizzard's
--- own handlers (and the new-player tutorials) for the same event, and on a
--- fresh character the NPC could end up in a conversation with no window
--- showing, which blocks talking to them again until a reload.
local function later(fn)
    if C_Timer and C_Timer.After then C_Timer.After(0, fn) else fn() end
end

local watchToken = 0

--- After we act, make sure the conversation did not end up open with
--- nothing on screen. If it did, close it so the NPC can be clicked again.
local function watch()
    if not (C_Timer and C_Timer.After) then return end
    watchToken = watchToken + 1
    local token = watchToken
    C_Timer.After(WATCHDOG, function()
        if token ~= watchToken then return end
        if open.quest and not shown(QuestFrame) then
            F.Print("closed a quest conversation that was left open with no window - "
                .. "you can talk to that NPC again.")
            call(CloseQuest)
            open.quest = false
        end
        if open.gossip and not shown(GossipFrame) and not shown(MerchantFrame)
            and not shown(_G.GuideFrame) then
            F.Print("closed an NPC conversation that was left open with no window - "
                .. "you can talk to that NPC again.")
            if C_GossipInfo then call(C_GossipInfo.CloseGossip) end
            open.gossip = false
        end
    end)
end

local function describe(q)
    return "\"" .. tostring(q.title or "?") .. "\"" .. (q.id and (" (" .. q.id .. ")") or "")
end

------------------------------------------------------------------------ Visit

-- Quests already tried at this NPC, so a quest the game would not let us
-- finish (a reward to pick, a full log) is not selected over and over. It
-- survives windows closing, because closing is how we step from one quest
-- to the next at the same NPC.
local visit = { npc = nil, time = 0, tried = {}, hadQuests = false }

-- The NPC's GUID, else its name. Either can come back hidden from addons
-- ("secret"), and a secret can't be compared (Koala, 11-10: an error at a
-- quest NPC whose GUID the game hid) - then the next one, or "unknown".
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) or false end
local function npcKey()
    local guid = call(UnitGUID, "npc")
    if guid ~= nil and not isSecret(guid) then return guid end
    local name = call(UnitName, "npc")
    if name ~= nil and not isSecret(name) then return name end
    return "unknown"
end
AQ.NpcKey = npcKey   -- (tests)

local function beginVisit()
    local key, now = npcKey(), GetTime()
    if key ~= visit.npc or (now - visit.time) > VISIT_TIMEOUT then
        visit = { npc = key, time = now, tried = {}, hadQuests = false }
        debug("new NPC")
    end
    visit.time = now
end

local function triedKey(q) return q.id or q.title or "?" end

------------------------------------------------------------ Reading the lists

-- Each quest becomes { active, id, title, complete, trivial, ignored, select }.
-- `complete` is nil when the client does not say.

local function gossipQuests()
    local out = {}
    if not C_GossipInfo then return out end

    for _, q in ipairs(call(C_GossipInfo.GetActiveQuests) or {}) do
        local id = q.questID
        out[#out + 1] = {
            active = true, id = id, title = q.title, complete = q.isComplete,
            trivial = q.isTrivial, ignored = q.isIgnored,
            select = function() C_GossipInfo.SelectActiveQuest(id) end,
        }
    end
    for _, q in ipairs(call(C_GossipInfo.GetAvailableQuests) or {}) do
        local id = q.questID
        out[#out + 1] = {
            active = false, id = id, title = q.title,
            trivial = q.isTrivial, ignored = q.isIgnored,
            select = function() C_GossipInfo.SelectAvailableQuest(id) end,
        }
    end
    return out
end

local function greetingQuests()
    local out = {}
    for i = 1, call(GetNumActiveQuests) or 0 do
        local title, isComplete = call(GetActiveTitle, i)
        out[#out + 1] = {
            active = true, id = call(GetActiveQuestID, i), title = title,
            complete = isComplete, trivial = call(IsActiveQuestTrivial, i),
            select = function() SelectActiveQuest(i) end,
        }
    end
    for i = 1, call(GetNumAvailableQuests) or 0 do
        local isTrivial, _, _, _, questID = call(GetAvailableQuestInfo, i)
        out[#out + 1] = {
            active = false, id = questID, title = call(GetAvailableTitle, i),
            trivial = isTrivial,
            select = function() SelectAvailableQuest(i) end,
        }
    end
    return out
end

---------------------------------------------------------------- Choosing one

local function skipOffer(q)
    return q.ignored or (q.trivial and opt("skipTrivial", false))
end

local function pick(quests)
    local turnIn, accept = opt("turnIn", true), opt("accept", true)

    -- 1. finished quests
    if turnIn then
        for _, q in ipairs(quests) do
            if q.active and q.complete == true and not visit.tried[triedKey(q)]
                and allowed(q.id, "turnin") then
                return q, "finished"
            end
        end
    end

    -- 2. new quests
    if accept then
        for _, q in ipairs(quests) do
            if not q.active and not visit.tried[triedKey(q)] and not skipOffer(q)
                and allowed(q.id, "accept") then
                if questLogFull() then
                    visit.tried[triedKey(q)] = true
                    F.Print("quest log is full - " .. describe(q) .. " not picked up.")
                else
                    return q, "new"
                end
            end
        end
    end

    -- 3. active quests the client would not comment on
    if turnIn then
        for _, q in ipairs(quests) do
            if q.active and q.complete == nil and not visit.tried[triedKey(q)]
                and allowed(q.id, "turnin") then
                return q, "state unknown"
            end
        end
    end
end

--- Anything on the list that still wants the player: a finished quest, or a
--- new one they have not skipped. While there is, the shop stays shut.
local function waitingOnPlayer(quests)
    for _, q in ipairs(quests) do
        if q.active and q.complete == true then return true end
        if not q.active and not skipOffer(q) then return true end
    end
    return false
end

local function handleList(quests, where)
    beginVisit()
    if #quests > 0 then visit.hadQuests = true end

    local q, why = pick(quests)
    if not q then return false end

    visit.tried[triedKey(q)] = true
    autoOpened = true
    debug(where .. ": selecting " .. describe(q) .. ", " .. why)
    q.select()
    watch()
    return true
end

--------------------------------------------------------------------- Vendors

local function isVendorOption(o)
    if o.icon == VENDOR_ICON or o.overrideIconID == VENDOR_ICON then return true end
    local name = string.lower(o.name or "")
    for _, words in ipairs(VENDOR_WORDS) do
        if string.find(name, words, 1, true) then return true end
    end
    return false
end

local function openVendor()
    local opts = call(C_GossipInfo.GetOptions) or {}
    -- An innkeeper keeps its options (set your hearthstone) - Automations.lua.
    local AU = F.Automations
    if AU and AU.IsInnkeeper and AU.IsInnkeeper(opts) then return false end
    for _, o in ipairs(opts) do
        if isVendorOption(o) then
            -- Gamepad interface: never from our code (the shop would open
            -- inside our call and the pad's bindings come out ours -
            -- UggaBugga 11-24). The quests are done; the shop is one press.
            if F.GamepadUI and F.GamepadUI() then return false end
            if debounce("vendor") then
                debug("quests done, opening the shop")
                C_GossipInfo.SelectOptionByIndex(o.orderIndex)
            end
            return true
        end
    end
    return false
end

---------------------------------------------------------------------- Frames

function AQ:OnGossip()
    if not active() or not C_GossipInfo then return end
    later(function()
        -- Only the plain gossip window. Some NPCs open a special frame
        -- instead (the new-player guide, for one); leave those to you.
        if not open.gossip or not shown(GossipFrame) then
            debug("gossip window not showing, leaving this NPC to you")
            return
        end
        local quests = gossipQuests()
        if handleList(quests, "gossip") then return end

        if opt("vendor", true) and visit.hadQuests and not waitingOnPlayer(quests) then
            openVendor()
        end
    end)
end

function AQ:OnGreeting()
    if not active() then return end
    later(function()
        if not open.quest or not shown(QuestFrame) then return end
        handleList(greetingQuests(), "greeting")
    end)
end

--- The quest window is still up on the quest the event was for.
local function stillOn(id)
    return open.quest and shown(QuestFrame) and currentQuestID() == id
end

function AQ:OnDetail(questStartItemID)
    if not active() or not opt("accept", true) then return end
    local eventID = currentQuestID()
    later(function()
        if stillOn(eventID) then AQ:Accept(questStartItemID) end
    end)
end

function AQ:Accept(questStartItemID)

    -- Quests from an item or an area trigger: Blizzard closes this window
    -- itself and shows its own pop-up for them.
    if questStartItemID and questStartItemID ~= 0 then return end
    if call(QuestGetAutoAccept) and call(QuestIsFromAreaTrigger) then return end

    local id, title = currentQuestID(), call(GetTitleText)
    local q = { id = id, title = title }
    if not allowed(id, "accept") then
        debug(describe(q) .. " is a Forever quest, leaving it to you")
        note("a Forever quest was left for you to accept (setting: Forever's new quests)",
            { quest = id, setting = tostring(opt("forever", "none")) })
        return
    end
    if call(QuestFlagsPVP) then
        F.Print(describe(q) .. " flags you for PvP - accept it yourself if you want it.")
        note("a quest that flags you for PvP was left for you to accept", { quest = id })
        return
    end
    if questLogFull() then
        F.Print("quest log is full - " .. describe(q) .. " not accepted.")
        note("the quest log is full - a quest wasn't accepted", { quest = id })
        return
    end
    if not debounce("accept:" .. tostring(id or title)) then return end

    debug("accepting " .. describe(q))
    if call(QuestGetAutoAccept) and AcknowledgeAutoAcceptQuest then
        AcknowledgeAutoAcceptQuest()
    else
        AcceptQuest()
    end
    watch()
end

function AQ:OnProgress()
    -- Belongs to the one window our selection opened; never let it carry
    -- over to a window the player opens by hand.
    local wasAuto = autoOpened
    autoOpened = false

    if not active() or not opt("turnIn", true) then return end
    local eventID = currentQuestID()
    later(function()
        if stillOn(eventID) then AQ:HandIn(wasAuto) end
    end)
end

function AQ:HandIn(wasAuto)

    local id = currentQuestID()
    local q = { id = id, title = call(GetTitleText) }
    if not allowed(id, "turnin") then
        note("a Forever quest was left for you to turn in (setting: Forever's new quests)",
            { quest = id, setting = tostring(opt("forever", "none")) })
        return
    end

    if call(IsQuestCompletable) then
        if not debounce("complete:" .. tostring(id or q.title)) then return end
        debug("handing in " .. describe(q))
        CompleteQuest()
        watch()
        return
    end

    -- Unfinished, and it is covering the rest of the NPC's list. Close it if
    -- we opened it; one the player opened to read is left alone.
    if wasAuto and CloseQuest then
        if not debounce("close:" .. tostring(id or q.title)) then return end
        debug(describe(q) .. " is not finished, closing it")
        CloseQuest()
        watch()
    end
end

--- The choice reward worth the most at a vendor, or nil if any price is not
--- known yet (item not cached) or they are all worthless.
local function bestReward(choices)
    local best, bestValue = nil, 0
    for i = 1, choices do
        local link = call(GetQuestItemLink, "choice", i)
        if not link then return nil end
        -- What a vendor really pays: the price seen at a vendor, else the
        -- item data's (nil while the item isn't loaded).
        local price = F.VendorPrice(link, true)
        if type(price) ~= "number" then return nil end
        local _, _, count = call(GetQuestItemInfo, "choice", i)
        local value = price * (count or 1)
        if value > bestValue then best, bestValue = i, value end
    end
    return best
end

--- The choice that beats what you wear by the most (Core/Upgrade.lua), or
--- nil when none is an upgrade. Pending = true while a choice's info is
--- still loading, so it can't be judged yet.
local function bestUpgrade(choices)
    local U = F.Upgrade
    if not U then return nil end
    local best, bestDeltas = nil, nil
    for i = 1, choices do
        local link = call(GetQuestItemLink, "choice", i)
        if not link then return nil, true end
        local verdict, pending, deltas = call(U.Verdict, U, link)
        if pending then return nil, true end
        if verdict == "up" and (not bestDeltas or U.Better(deltas, bestDeltas)) then
            best, bestDeltas = i, deltas
        end
    end
    return best
end

function AQ:OnComplete()
    if not active() or not opt("turnIn", true) then return end
    local eventID = currentQuestID()
    later(function()
        if stillOn(eventID) then AQ:TakeReward() end
    end)
end

function AQ:TakeReward()

    local id = currentQuestID()
    local q = { id = id, title = call(GetTitleText) }
    if not allowed(id, "turnin") then return end

    local cost = call(GetQuestMoneyToGet) or 0
    if cost > 0 then
        F.Print(describe(q) .. " costs " .. F.Media:FormatMoney(cost) .. " to finish - hand it in yourself.")
        note("a quest that costs gold to finish was left for you to hand in", { quest = id })
        return
    end

    local choices = call(GetNumQuestChoices) or 0
    local choice = (choices == 1) and 1 or 0
    local forAlt

    if choices > 1 then
        local mode, why = opt("reward", "manual"), "highest sell price"
        if mode == "upgrade" then
            local up, pending = bestUpgrade(choices)
            if up then
                choice, why = up, "best upgrade"
            elseif not pending then
                -- Nothing is an upgrade: the one worth the most instead.
                mode = "value"
            end
        end
        if mode == "value" then choice = bestReward(choices) end
        if not choice or choice == 0 then
            F.Print(describe(q) .. " has " .. choices .. " rewards - pick one.")
            note("a quest with several rewards was left for you to pick one (setting: Rewards)",
                { quest = id, rewards = choices, mode = tostring(opt("reward", "manual")) })
            return
        end
        -- Not an upgrade for you, but one of the rewards suits an alt: that
        -- choice is yours to make, never ours. Nor is one we can't tell yet
        -- (an alt's gear still loading).
        if why ~= "best upgrade" and AQ.AltReward then
            local i, badge, loading = AQ.AltReward(choices, id)
            if i then
                local link = call(GetQuestItemLink, "choice", i) or "a reward"
                -- Opted in (autoQuest.altRewardPick): a bind-on-equip
                -- upgrade for your focus alt is taken for it.
                if AQ.TakeForAlt and AQ.TakeForAlt(badge, link) then
                    choice, why, forAlt = i, "for your focus alt", { badge = badge, link = link }
                else
                    F.Print(describe(q) .. ": " .. link .. " is an upgrade for "
                        .. (F.Alts and F.Alts.Name and F.Alts:Name(badge.key) or "one of your alts")
                        .. " - pick a reward yourself.")
                    note("a reward is an upgrade for one of your alts - left for you to pick", { quest = id })
                    return
                end
            elseif loading then
                F.Print(describe(q) .. " has " .. choices .. " rewards and your alts' gear is still loading - pick one.")
                note("your alts' gear was still loading - the reward was left for you to pick", { quest = id })
                return
            end
        end
        debug("taking reward " .. choice .. " of " .. choices .. " (" .. why .. ")")
    end

    if not debounce("reward:" .. tostring(id or q.title)) then return end
    debug("turning in " .. describe(q))
    GetQuestReward(choice)
    -- Said and noted only once the game takes the turn-in (QUEST_TURNED_IN):
    -- full bags or a unique item can refuse it.
    if forAlt then forAlt.questID, forAlt.at = id, GetTime() end
    AQ.pendingAlt = forAlt
    watch()
end

------------------------------------------------------- Your other characters

--[[ F.WorldAlts (2.0 "alt-aware"): what your characters have on in the
     world, each saved as it plays into its own record (F.Alts:SetSection,
     ForeverForgeAltsDB.chars[key]), and the lines built from it. Only your
     included characters of the faction you're playing count (F.Alts:List),
     every alt fact carries its age, and what was never read is never a yes.

       quests   this character's open quest log by quest ID - title, level,
                progress, objective texts - plus, for every quest any of
                your characters carries (or starts with an item), whether
                this one has turned it in, and the quest-starting items it
                carried. QUEST_LOG_UPDATE (2 s), QUEST_TURNED_IN, bags
                settling, PEW + 5 s, logout. Headers are never opened: a
                quest under a closed one keeps its last saved state while
                the game says you're still on it. The first empty read after
                login (the log isn't up yet) is skipped.
                  { log = { [questID] = { t, l, c, f, h, n, o = {texts} } },
                    done = { [questID] = true | false }, starts = { [itemID] = questID },
                    hol = { [questID] = "Hallow's End" } }
                hol: quests seen under a quest log header named after a
                holiday the calendar says is on (GAP-14), kept after they
                are turned in.
       rep      every faction this character has met: read and saved by
                Core/Reputation.lua (F.Reputation.Capture); the WA names
                below call it.

     Lines (each behind its own setting, read by the caller or here):
       WA:RewardFor(link, questID)  quest reward badge (WORLD-02) -> badge
                  { key, bop, state, short, long, color } | nil, pending
       WA:HoldersLine(item)         "Your alts hold 28: Brandy Mae 24 (bank
                  · 6d) · ..." (WORLD-01), tradable items only
       WA:ObjectiveItem(text)       the item an objective names, or nil
       WA:LogLine(questID)          "Alts: Brandy Mae 3/8 (2d) · done: Walord
                  Icyhot" (WORLD-07)
       WA:QuestState(key, questID)  "open" (+ entry) | "done" | "notdone" | nil
       WA:AltQuests()               quests on your alts that you don't have
       WA:StarterLines(itemID)      "Starts a quest" lines (WORLD-10)
       WA:RepLines(factionID, opts) your alts' standing (OVER-08), from
                  F.Reputation.AltLines
       WA:QuestItemLines(item)      "Gnoll Paw 4/10 for Walord Smith (Paw
                  Tribute) · 2d" - your alts' open quests that need it
                  (BAGS-08), from F.Alts:QuestNeeds
       WA:Holidays()                the holidays on today, by the calendar
                  (nil: no calendar on this client)
       WA:HolidayLines()            "Hallow's End: you 2/4 · alts: Brandy Mae
                  0/4 (2d)" (GAP-14); nil unless a holiday is on and a
                  quest of it was seen
       Quest window strip           under Blizzard's quest window: who else
                  has this quest (WORLD-08) and, at turn-in, which alts
                  hold the items still missing (WORLD-01)

     Core settings (Core/Init.lua; these are the fallbacks): upgrades.questAlts
     (reward badges, true), autoQuest.altRewards (true),
     autoQuest.altRewardPick (false), alts.questStarters (true),
     alts.questBanner (true), alts.questItems (true), alts.questNeeds
     (true), alts.holidays (true). Nothing is saved or shown while
     "Alt-aware features" is off.
]]

local WA = {}
F.WorldAlts = WA

local QUEST_WAIT, BAG_WAIT, LOGIN_WAIT = 2, 5, 5
local LOG_CAP, MAX_OBJECTIVES, MAX_DONE, MAX_STARTS, MAX_HOL = 35, 6, 800, 100, 60
local DOT = " \194\183 "

-- Not gear: nothing to compare (as Core/Alts.lua).
local NOT_GEAR = { [""] = true, INVTYPE_NON_EQUIP = true, INVTYPE_NON_EQUIP_IGNORE = true,
    INVTYPE_BAG = true, INVTYPE_QUIVER = true, INVTYPE_AMMO = true }

local function on(key) return store():Get(key, true) ~= false end

--- F.Alts when alt-aware features are on and it has what's asked here.
local function altsOn()
    local A = F.Alts
    if not (A and A.Enabled and A.List and A.Get and A.Name and A.AgeText) then return nil end
    if not A:Enabled() then return nil end
    return A
end

local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

local function itemIdOf(item)
    if type(item) == "number" then return item end
    if type(item) == "string" then return tonumber(item:match("item:(%-?%d+)") or item:match("^(%d+)$")) end
    return nil
end

--- One saved section of a character's view (read-only).
local function sectionOf(key, name)
    local A = F.Alts
    local v = A and A.Get and A:Get(key)
    return type(v) == "table" and v[name] or nil
end

local function questsOf(key)
    local q = sectionOf(key, "quests")
    return type(q) == "table" and q or nil
end

--- A stable text of a table, to skip writing what didn't change.
local function sig(v)
    if type(v) ~= "table" then return tostring(v) end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. "=" .. sig(v[k]) end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function questDone(id)
    local CQ = C_QuestLog
    local fn = (CQ and CQ.IsQuestFlaggedCompleted) or _G.IsQuestFlaggedCompleted
    return call(fn, id) and true or false
end

local function onQuest(id)
    local CQ = C_QuestLog
    if CQ and CQ.IsOnQuest then return call(CQ.IsOnQuest, id) and true or false end
    if CQ and CQ.GetLogIndexForQuestID then return call(CQ.GetLogIndexForQuestID, id) ~= nil end
    return false
end

-- One timer per kind of read: a new request moves it back.
local waits = {}
local function schedule(what, secs, fn)
    waits[what] = (waits[what] or 0) + 1
    local token = waits[what]
    if not (C_Timer and C_Timer.After) then fn() return end
    C_Timer.After(secs, function() if waits[what] == token then fn() end end)
end

local deferred = {}        -- reads asked for in a fight: done after it

--------------------------------------------------------- Reading: quests

local turnedIn = {}        -- this session's hand-ins (the flag can lag)
local emptyTrusted = false
local lastQuestSig

--- This character's open quest log, by quest ID, as the game lists it
--- (closed headers stay closed). log, count, anyHeaderClosed, and the
--- header each quest sits under (questID -> title).
local function readLog()
    local CQ = C_QuestLog
    if not (CQ and CQ.GetNumQuestLogEntries and CQ.GetInfo) then return nil end
    local log, count, closed, headers = {}, 0, false, {}
    local header
    for i = 1, (call(CQ.GetNumQuestLogEntries)) or 0 do
        local info = call(CQ.GetInfo, i)
        if type(info) == "table" then
            if info.isHeader then
                header = info.title
                if info.isCollapsed then closed = true end
            elseif not info.isHidden and tonumber(info.questID) and info.questID > 0 and count < LOG_CAP then
                local id = info.questID
                local e = { t = info.title, l = info.level }
                if call(CQ.IsComplete, id) then e.c = 1 end
                if call(CQ.IsFailed, id) then e.f = 1 end
                local have, need, texts = 0, 0, {}
                for _, o in ipairs(call(CQ.GetQuestObjectives, id) or {}) do
                    if type(o) == "table" then
                        local n = tonumber(o.numRequired) or 0
                        if n > 0 then
                            have = have + math.min(n, tonumber(o.numFulfilled) or 0)
                            need = need + n
                        end
                        if #texts < MAX_OBJECTIVES and type(o.text) == "string" and o.text ~= "" then
                            texts[#texts + 1] = o.text
                        end
                    end
                end
                if need > 0 then e.h, e.n = have, need end
                if #texts > 0 then e.o = texts end
                log[id] = e
                headers[id] = header
                count = count + 1
            end
        end
    end
    return log, count, closed, headers
end

--- Quest-starting items in your bags (and the reagent bag): itemID -> questID.
local function scanStarters(into)
    local C = C_Container
    if not (C and C.GetContainerNumSlots and C.GetContainerItemQuestInfo and C.GetContainerItemID) then return end
    for bag = 0, 5 do
        for slot = 1, (call(C.GetContainerNumSlots, bag)) or 0 do
            local info = call(C.GetContainerItemQuestInfo, bag, slot)
            local q = type(info) == "table" and tonumber(info.questID)
            if q and q > 0 then
                local id = call(C.GetContainerItemID, bag, slot)
                if id then into[id] = q end
            end
        end
    end
end

--- Every quest worth knowing about on this character: the ones any of
--- your characters (this realm) carries or starts with an item. Most
--- useful first, so the MAX_DONE cut only ever drops the least: this
--- character's log, its starters, then your included alts of this faction,
--- then everyone else (each part by quest ID).
local function watchedQuests(A, log, starts, hol)
    local seen, list = {}, {}
    local part
    local function add(id)
        id = tonumber(id)
        if id and id > 0 and not seen[id] then
            seen[id] = true
            part[#part + 1] = id
        end
    end
    local function flush()
        table.sort(part)
        for _, id in ipairs(part) do list[#list + 1] = id end
    end
    local function addChar(key)
        local q = questsOf(key)
        if not q then return end
        for id in pairs(type(q.log) == "table" and q.log or {}) do add(id) end
        for _, sq in pairs(type(q.starts) == "table" and q.starts or {}) do add(sq) end
        for id in pairs(type(q.hol) == "table" and q.hol or {}) do add(id) end
    end
    part = {}
    for id in pairs(log) do add(id) end
    flush()
    part = {}
    for _, q in pairs(starts) do add(q) end
    for id in pairs(hol or {}) do add(id) end
    flush()
    local mine = {}
    part = {}
    for _, row in ipairs(A:List()) do
        mine[row.key] = true
        addChar(row.key)
    end
    flush()
    part = {}
    for _, row in ipairs(A:List({ faction = "all", includeExcluded = true })) do
        if not mine[row.key] then addChar(row.key) end
    end
    flush()
    return list
end

--- Read and save this character's quests. now: at logout (no waiting,
--- not even for a fight). Returns true when something new was saved.
function WA:CaptureQuests(now)
    local A = altsOn()
    if not (A and A.SetSection) then return false end
    if not now and inCombat() then
        deferred.quests = true
        return false
    end
    local log, count, closed, headers = readLog()
    if not log then return false end
    local me = A:Me()
    local old = questsOf(me) or {}
    local oldLog = type(old.log) == "table" and old.log or {}
    if count == 0 and next(oldLog) ~= nil and not emptyTrusted then
        emptyTrusted = true
        return false
    end
    emptyTrusted = true
    if closed then
        for id, e in pairs(oldLog) do
            if log[id] == nil and not turnedIn[id] and onQuest(id) then log[id] = e end
        end
    end
    local starts, n = {}, 0
    for id, q in pairs(type(old.starts) == "table" and old.starts or {}) do
        if n < MAX_STARTS then
            starts[id] = q
            n = n + 1
        end
    end
    scanStarters(starts)
    -- Holiday quests (GAP-14): kept once seen; new ones only while the
    -- calendar says that holiday is on. Today's holidays fill the cap
    -- first, so an old season's quests never crowd out the one running.
    local hol, nh = {}, 0
    local oldHol = type(old.hol) == "table" and old.hol or {}
    -- Setting off (alts.holidays): what was saved stays, nothing new.
    local onList = on("alts.holidays") and WA.Holidays and WA:Holidays() or nil
    local today = {}
    for _, name in ipairs(onList or {}) do today[name] = true end
    local function keep(id, name)
        if nh < MAX_HOL and type(name) == "string" and not hol[id] then
            hol[id] = name
            nh = nh + 1
        end
    end
    for id, name in pairs(oldHol) do
        if today[name] then keep(id, name) end
    end
    if onList and #onList > 0 then
        for id, title in pairs(headers or {}) do
            local name = WA.HolidayFor(title, onList)
            if name then keep(id, name) end
        end
    end
    for id, name in pairs(oldHol) do
        if not today[name] then keep(id, name) end
    end
    local done = {}
    for i, id in ipairs(watchedQuests(A, log, starts, hol)) do
        if i > MAX_DONE then break end
        if log[id] then done[id] = false
        else done[id] = (turnedIn[id] or questDone(id)) and true or false end
    end
    local value = { log = log, done = done, starts = starts, hol = next(hol) and hol or nil }
    local s = sig(value)
    -- Unchanged mid-session: no write. At logout always, so the "read"
    -- stamp is the last real read.
    if s == lastQuestSig and not now then return false end
    -- Remembered only once saved (the record can be missing early on).
    local ok = A:SetSection(me, "quests", value) and true or false
    if ok then lastQuestSig = s end
    return ok
end

----------------------------------------------------------- Reading: rep

-- The rep section lives in Core/Reputation.lua now (F.Reputation.Capture
-- and its events); these are the old names, kept for callers.
local function rep() return F.Reputation end

function WA.ParseRep(packed)
    local R = rep()
    return R and R.Parse and R.Parse(packed) or {}
end

function WA.PackRep(map)
    local R = rep()
    return R and R.Pack and R.Pack(map) or ""
end

--- Read and save every faction this character has met (F.Reputation.Capture).
function WA:CaptureRep(now)
    local R = rep()
    if not (R and R.Capture) then return false end
    return R.Capture(now)
end

--------------------------------------------------------- Quest answers

--- What one character's saved quests say about a quest: "open" (with its
--- saved entry), "done", "notdone", or nil when it was never checked.
function WA:QuestState(key, questID)
    questID = tonumber(questID)
    local q = questID and questsOf(key)
    if not q then return nil end
    local e = type(q.log) == "table" and q.log[questID]
    if type(e) == "table" then return "open", e end
    local d = type(q.done) == "table" and q.done[questID]
    if d == true then return "done" end
    if d == false then return "notdone" end
    return nil
end

local function altColor(A, key)
    local c = A.Color and A:Color(key)
    if type(c) == "table" and tonumber(c.r or c[1]) then return { c.r or c[1], c.g or c[2], c.b or c[3] } end
    local v = A:Get(key)
    local cc = v and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[v.class]
    if type(cc) == "table" and cc.r then return { cc.r, cc.g, cc.b } end
    return { 0.53, 0.65, 0.71 }
end

--- The alt a quest reward suits (WORLD-02): the focus alt when you fixed
--- one, else the alt it's the biggest upgrade for (within its level
--- window). A bind-on-equip reward must be mailable to it; a bind-on-pickup
--- one only counts for an alt that hasn't turned this quest in (its log
--- said so) or can't be told. Never for "Only you". Returns the badge
--- { key, bop, state, short, long, color }, or nil and pending (true while
--- the item, or an alt's gear, loads: "can't tell yet" is never "no").
--- opts.ignoreSetting: asked for Auto quest, which has its own switch.
function WA:RewardFor(link, questID, opts)
    if not link then return nil end
    if not (opts and opts.ignoreSetting) and not on("upgrades.questAlts") then return nil end
    local A = altsOn()
    if not (A and A.Upgrade and A.BestUpgrades and A.Me) then return nil end
    local focus = A.FocusValue and A:FocusValue() or "auto"
    if focus == "me" then return nil end
    local ok, name, _, _, _, _, _, _, _, equipLoc, _, _, _, _, bindType = pcall(F.API.GetItemInfo, link)
    if not ok then return nil end
    if not name then return nil, true end
    if NOT_GEAR[equipLoc or ""] or bindType == 4 then return nil end
    local bop = bindType == 1
    local me = A:Me()
    -- Only your included alts of this faction (a fixed focus too).
    local rows, listed = A:List(), {}
    for _, row in ipairs(rows) do listed[row.key] = true end
    local function reachable(key)
        return bop or (A.CanReach and A:CanReach(me, key, link) == true) or false
    end
    local list, fixed
    if focus ~= "auto" and focus ~= "any" and A.Focus then
        local key, why = A:Focus("quest", link)
        if why == "fixed" and key and listed[key] then
            fixed = true
            local res = A:Upgrade(key, link)
            if res.pending then return nil, true end
            list = {}
            if res.verdict == "up" and reachable(key) then list[1] = { key = key, result = res } end
        end
    end
    if not list then
        -- Bind on equip: only alts it can be mailed to (BestUpgrades checks
        -- that by default); bind on pickup: the alt does the quest itself.
        local o = {}
        if bop then o.reach = false end
        list = A:BestUpgrades(link, o)
    end
    for _, u in ipairs(list) do
        local state = questID and self:QuestState(u.key, questID) or nil
        if not (bop and state == "done") then
            local who = A:Name(u.key)
            local badge = { key = u.key, bop = bop, state = state, color = altColor(A, u.key),
                who = A:Name(u.key, { plain = true, noBank = true }) }
            badge.short = who .. ": upgrade" .. (bop and " (BoP)" or "")
            if bop then
                local read = " (log read " .. A:AgeText(u.key, "quests", { long = true, color = true }) .. ")"
                badge.long = "Binds when picked up" .. DOT .. "better for " .. who
                if state == "notdone" then badge.long = badge.long .. ", who hasn't done this quest" .. read
                elseif state == "open" then badge.long = badge.long .. ", who has this quest too" .. read end
            else
                local age = A:AgeText(u.key, "equip", { color = true })
                badge.long = "Upgrade for " .. who .. (age ~= "" and (DOT .. "gear " .. age) or "")
            end
            return badge
        end
    end
    if fixed then return nil end
    -- No badge: but an alt whose worn gear isn't loaded yet has no answer
    -- (BestUpgrades leaves it out). Pending then, not "no".
    for _, row in ipairs(rows) do
        local state = bop and questID and self:QuestState(row.key, questID) or nil
        if state ~= "done" and reachable(row.key) then
            local res = A:Upgrade(row.key, link)
            if type(res) == "table" and res.pending then return nil, true end
        end
    end
    return nil
end

--- Auto quest's check: the first choice that suits an alt, and its badge;
--- nil, nil, true when none does yet but some alt's answer still loads.
function AQ.AltReward(choices, questID)
    if not on("autoQuest.altRewards") then return nil end
    local loading = false
    for i = 1, choices or 0 do
        local link = call(GetQuestItemLink, "choice", i)
        if link then
            local badge, pending = WA:RewardFor(link, questID, { ignoreSetting = true })
            if badge then return i, badge end
            if pending then loading = true end
        end
    end
    return nil, nil, loading
end

--- WORLD-03 (opt-in, autoQuest.altRewardPick): take this reward for an
--- alt? Only a bind-on-equip one (it can be mailed; a bind-on-pickup one
--- would bind to you), and only for your focus alt (core's pick for this
--- item: a fixed focus, else the alt it's the biggest upgrade for).
function AQ.TakeForAlt(badge, link)
    if not (type(badge) == "table" and badge.key and not badge.bop) then return false end
    if not opt("altRewardPick", false) then return false end
    local A = altsOn()
    if not (A and A.Focus) then return false end
    local key = A:Focus("quest", link)
    return key ~= nil and key == badge.key
end

--- A reward chosen for an alt waits here until the game takes the
--- turn-in: { badge, link, questID, at }.
AQ.pendingAlt = nil
local PENDING_LIFE = 30          -- seconds a turn-in may take to land

--- The game took a turn-in (QUEST_TURNED_IN, `questID`): a reward chosen
--- for an alt in it is now in your bags. True when one was.
function AQ.OnTurnedIn(questID)
    local p = AQ.pendingAlt
    if not p then return false end
    AQ.pendingAlt = nil
    if GetTime() - (p.at or 0) > PENDING_LIFE then return false end
    if p.questID and tonumber(questID) and tonumber(questID) ~= p.questID then return false end
    if AQ.TookForAlt then AQ.TookForAlt(p.badge, p.link) end
    return true
end

--- Taken for an alt: say so. Noted with core (F.Alts:AddIntent, source
--- "quest") only while ForeverForge Bags says it files quest rewards
--- (F.IntentTakers.quest): an intent nobody takes would linger 7 days
--- and claim the next copy that comes in the mail.
function AQ.TookForAlt(badge, link)
    local A = F.Alts
    local who = (A and A.Name and A:Name(badge.key)) or "your alt"
    local takers = F.IntentTakers
    if A and A.AddIntent and type(takers) == "table" and takers.quest == true then
        pcall(A.AddIntent, A, link, badge.key, "quest")
    end
    F.Print("took " .. tostring(link) .. " for " .. who .. " (upgrade, BoE).")
end

--- Can the item travel by mail (not soulbound on pickup, not a quest
--- item)? From core's item index, else the item's own data; unknown: no.
local function tradable(id)
    local IX = F.ItemIndex
    local info = IX and IX.Info and IX:Info(id)
    if type(info) == "table" and info.bonding ~= nil then return info.bonding ~= 1 and info.bonding ~= 4 end
    local ok, name, _, _, _, _, _, _, _, _, _, _, _, _, bindType = pcall(F.API.GetItemInfo, id)
    if not ok or not name then return false end
    return bindType ~= 1 and bindType ~= 4
end
WA.Tradable = tradable

--- The item a quest objective names ("Linen Cloth: 3/10", "3/10 Linen
--- Cloth"), by core's item index; nil when the name can't be matched.
function WA:ObjectiveItem(text)
    if type(text) ~= "string" or text == "" then return nil end
    local name = text:gsub("%s*%(.-%)%s*$", "")
    name = name:gsub("^%s*%d+%s*/%s*%d+%s+", ""):gsub("%s*:%s*%d+%s*/%s*%d+%s*$", "")
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil end
    local IX = F.ItemIndex
    return IX and IX.NameToID and IX:NameToID(name) or nil
end

------------------------------------------------------------ Quest keep

-- What THIS character's quests still need of an item (westor3 11-26: five
-- Hops for "Thunderbrew", and Auction offered all five for posting). Read
-- from the game's own quest log - no other addon. Unlike F.Alts:QuestNeeds
-- (what alts are still short of), a met objective ("Hops: 5/5") and a quest
-- ready to hand in count too: the items go when it's turned in. Quests
-- under a collapsed header aren't listed by the game; those come from the
-- last saved read of this character's log (alt features), while the game
-- says you're still on them.
local keepCache, keepAt = nil, 0
local KEEP_LIFE = 2   -- seconds; quest and bag events drop it sooner

local function keepAdd(out, id, quest, title, need)
    local k = out[id]
    if not k then k = { need = 0, quests = {} } out[id] = k end
    if k.seen and k.seen[quest] then return end
    k.seen = k.seen or {}
    k.seen[quest] = true
    k.need = k.need + need
    k.quests[#k.quests + 1] = { quest = quest, title = title, need = need }
end

local function buildKeep()
    local out = {}
    local CQ = C_QuestLog
    local live = {}
    if CQ and CQ.GetNumQuestLogEntries and CQ.GetInfo and CQ.GetQuestObjectives then
        for i = 1, (call(CQ.GetNumQuestLogEntries)) or 0 do
            local info = call(CQ.GetInfo, i)
            local qid = type(info) == "table" and not info.isHeader and tonumber(info.questID)
            if qid and qid > 0 and not call(CQ.IsFailed, qid) then
                live[qid] = true
                for _, o in ipairs(call(CQ.GetQuestObjectives, qid) or {}) do
                    if type(o) == "table" and type(o.text) == "string" and (o.type == nil or o.type == "item") then
                        local id = WA:ObjectiveItem(o.text)
                        if id then
                            local need = tonumber(o.numRequired)
                            if not need or need < 1 then
                                need = tonumber((o.text:match("%d+%s*/%s*(%d+)"))) or math.huge
                            end
                            keepAdd(out, id, qid, info.title, need)
                        end
                    end
                end
            end
        end
    end
    -- Collapsed headers: the saved read, for quests the game still has you on.
    local A = F.Alts
    local v = A and A.Get and A:Get(F.PlayerKey())
    local log = v and type(v.quests) == "table" and type(v.quests.log) == "table" and v.quests.log
    for qid, e in pairs(log or {}) do
        qid = tonumber(qid)
        if qid and not live[qid] and type(e) == "table" and type(e.o) == "table" and not e.f
            and CQ and CQ.IsOnQuest and call(CQ.IsOnQuest, qid) then
            for _, text in ipairs(e.o) do
                local id = type(text) == "string" and WA:ObjectiveItem(text)
                if id then
                    keepAdd(out, id, qid, e.t, tonumber((text:match("%d+%s*/%s*(%d+)"))) or math.huge)
                end
            end
        end
    end
    for _, k in pairs(out) do k.seen = nil end
    return out
end

--- How many of an item this character's quests need: need (0 when none;
--- math.huge when a quest names it without a number - keep them all), and
--- { { quest, title, need }, ... }.
function F.QuestKeep(item)
    local id = itemIdOf(item)
    if not id then return 0, {} end
    local now = GetTime and GetTime() or 0
    if not keepCache or now - keepAt > KEEP_LIFE then
        local ok, built = pcall(buildKeep)
        keepCache, keepAt = ok and built or {}, now
    end
    local k = keepCache[id]
    if not k then return 0, {} end
    return k.need, k.quests
end
--- Forget the last read (quest and bag events; tests).
function F.QuestKeepReset() keepCache = nil end

--- "Your alts hold 28: Brandy Mae 24 (bank · 6d) · Kara Stone 4 (bags ·
--- 1h)" - worn copies left out, three alts then "+N more". Tradable items
--- only; nil when no included alt has any. Second value: the count.
function WA:HoldersLine(item)
    local A = altsOn()
    if not (A and A.Who and A.Age) then return nil end
    local id = itemIdOf(item)
    if not id or not tradable(id) then return nil end
    local w = A:Who(id)
    local parts, total, holders = {}, 0, 0
    for _, e in ipairs(w and w.alts or {}) do
        local bags, bank = (e.bags or 0) + (e.keys or 0), e.bank or 0
        if bags + bank > 0 then
            total = total + bags + bank
            holders = holders + 1
            if holders <= 3 then
                local where, src = "bags", "bags"
                if bank > 0 and bags == 0 then
                    where, src = "bank", "bank"
                elseif bank > 0 then
                    where = "bags + bank"
                    local a, b = A:Age(e.key, "bags"), A:Age(e.key, "bank")
                    src = ((b or 0) > (a or 0)) and "bank" or "bags"
                end
                local age = A:AgeText(e.key, src, { color = true })
                parts[#parts + 1] = A:Name(e.key) .. " " .. (bags + bank) .. " (" .. where
                    .. (age ~= "" and (DOT .. age) or "") .. ")"
            end
        end
    end
    if total == 0 then return nil end
    if holders > 3 then parts[#parts + 1] = "+" .. (holders - 3) .. " more" end
    return "Your alts hold " .. total .. ": " .. table.concat(parts, DOT), total
end

local function capList(names, max)
    if #names <= max then return table.concat(names, ", ") end
    local out = {}
    for i = 1, max do out[i] = names[i] end
    return table.concat(out, ", ") .. " +" .. (#names - max)
end

--- "Alts: Brandy Mae 3/8 (2d) · done: Walord Icyhot" for a quest in your
--- log; nil when no included alt's saved log says anything about it.
function WA:LogLine(questID)
    local A = altsOn()
    if not A or not tonumber(questID) then return nil end
    local open, done = {}, {}
    for _, row in ipairs(A:List()) do
        local state, e = self:QuestState(row.key, questID)
        if state == "open" then
            local progress = e.f and "failed" or e.c and "ready" or (e.n and ((e.h or 0) .. "/" .. e.n)) or "on it"
            open[#open + 1] = A:Name(row.key) .. " " .. progress .. " (" .. A:AgeText(row.key, "quests", { color = true }) .. ")"
        elseif state == "done" then
            done[#done + 1] = A:Name(row.key)
        end
    end
    if #open == 0 and #done == 0 then return nil end
    if #open == 0 then return "Alts done: " .. capList(done, 4) end
    local s = "Alts: " .. capList(open, 4)
    if #done > 0 then s = s .. DOT .. "done: " .. capList(done, 4) end
    return s
end

--- Quests in your included alts' saved logs that you don't have: { { id,
--- title, level, alts = { { key, e, age }, ... } }, ... } by level.
function WA:AltQuests()
    local out = {}
    local A = altsOn()
    if not A then return out end
    local byId = {}
    for _, row in ipairs(A:List()) do
        local q = questsOf(row.key)
        for id, e in pairs(q and type(q.log) == "table" and q.log or {}) do
            id = tonumber(id)
            if id and type(e) == "table" and not onQuest(id) then
                local aq = byId[id]
                if not aq then
                    aq = { id = id, title = e.t or ("Quest " .. id), level = tonumber(e.l) or 0, alts = {}, alt = true }
                    byId[id] = aq
                    out[#out + 1] = aq
                end
                aq.alts[#aq.alts + 1] = { key = row.key, e = e }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.level ~= b.level then return a.level < b.level end
        return tostring(a.title) < tostring(b.title)
    end)
    return out
end

--- The quest an item starts, as any of your characters saw it in its bags.
function WA:StarterQuest(itemID)
    local A = F.Alts
    itemID = tonumber(itemID)
    if not (itemID and A and A.List) then return nil end
    for _, row in ipairs(A:List({ faction = "all", includeExcluded = true, includeMe = true })) do
        local q = questsOf(row.key)
        local s = q and type(q.starts) == "table" and tonumber(q.starts[itemID])
        if s then return s end
    end
    return nil
end

--- A quest-starting item that can be mailed (WORLD-10): "Starts a quest ·
--- you: not done" and "Not done by: Brandy Mae (22) · done: Kara Stone ·
--- 2d". nil when no included alt's state is known.
function WA:StarterLines(itemID)
    if not on("alts.questStarters") then return nil end
    local A = altsOn()
    local id = tonumber(itemID)
    if not (A and id and A.Age) then return nil end
    local q = self:StarterQuest(id)
    if not q or not tradable(id) then return nil end
    local notDone, done, oldest = {}, {}, nil
    for _, row in ipairs(A:List()) do
        local state = self:QuestState(row.key, q)
        if state then
            local secs = A:Age(row.key, "quests")
            if secs and (not oldest or secs > oldest.secs) then oldest = { secs = secs, key = row.key } end
            if state == "done" then
                done[#done + 1] = A:Name(row.key)
            else
                notDone[#notDone + 1] = A:Name(row.key) .. (row.level and (" (" .. row.level .. ")") or "")
                    .. (state == "open" and " on it" or "")
            end
        end
    end
    if #notDone == 0 and #done == 0 then return nil end
    local you = questDone(q) and "done" or onQuest(q) and "on it" or "not done"
    local second = {}
    if #notDone > 0 then second[#second + 1] = "Not done by: " .. capList(notDone, 4) end
    if #done > 0 then second[#second + 1] = "done: " .. capList(done, 4) end
    if oldest then second[#second + 1] = A:AgeText(oldest.key, "quests", { color = true }) end
    return { "Starts a quest" .. DOT .. "you: " .. you, table.concat(second, DOT) }
end

--- Your alts' open quests that need an item (BAGS-08): { "Gnoll Paw 4/10
--- for Walord Smith (Paw Tribute) · 2d", ... } - three, then "+N more".
--- nil when none (or alts.questNeeds is off). From each alt's saved log
--- (F.Alts:QuestNeeds), its read's age on every line.
function WA:QuestItemLines(item, opts)
    opts = opts or {}
    if not on("alts.questNeeds") then return nil end
    local A = altsOn()
    local id = itemIdOf(item)
    if not (A and A.QuestNeeds and id) then return nil end
    local needs = A:QuestNeeds(id)
    if type(needs) ~= "table" or #needs == 0 then return nil end
    local name = call(C_Item and C_Item.GetItemNameByID, id)
    if not name then
        local IX = F.ItemIndex
        name = IX and IX.Name and call(IX.Name, IX, id) or nil
    end
    local max = opts.max or 3
    local out = {}
    for i, e in ipairs(needs) do
        if i > max then
            out[#out + 1] = "+" .. (#needs - max) .. " more"
            break
        end
        local progress = e.need and ((e.have or 0) .. "/" .. e.need) or ""
        local age = A:AgeText(e.key, "quests", { color = true })
        local text = (name or "Needed") .. (progress ~= "" and (" " .. progress) or "") .. " for " .. A:Name(e.key)
            .. (e.title and (" (" .. e.title .. ")") or "") .. (age ~= "" and (DOT .. age) or "")
        out[#out + 1] = text
    end
    return out
end

------------------------------------------------------------- Holidays

-- GAP-14: holiday quests per character, only while the game says a
-- holiday is on. The calendar names today's holidays; a quest counts as
-- that holiday's when your log lists it under a header of that name (the
-- game files them that way), and every character's turn-ins of those
-- quests are kept with its other quest answers. No calendar, or no
-- holiday on: nothing is saved or shown.

local HOLIDAY_LIFE = 60          -- seconds between calendar reads
local holidayRead = { at = -HOLIDAY_LIFE }

--- Today's holidays by the calendar: { "Hallow's End", ... } (empty when
--- none), or nil when this client has no calendar to ask.
function WA:Holidays()
    local C = C_Calendar
    if not (C and C.GetNumDayEvents and C.GetDayEvent) then return nil end
    local clock = GetTime and GetTime() or 0
    if holidayRead.list and clock - holidayRead.at < HOLIDAY_LIFE then return holidayRead.list end
    local DT = C_DateAndTime
    local t = DT and DT.GetCurrentCalendarTime and call(DT.GetCurrentCalendarTime)
    local day = type(t) == "table" and tonumber(t.monthDay)
    if not day then return nil end
    -- The calendar's month offsets count from the month it shows.
    local offset = 0
    local shown = C.GetMonthInfo and call(C.GetMonthInfo, 0)
    if type(shown) == "table" and tonumber(shown.month) and tonumber(shown.year) and t.month and t.year then
        offset = (t.year - shown.year) * 12 + (t.month - shown.month)
    end
    -- The calendar's fields can come back secret (chat lockdown): a secret
    -- one is skipped, and a read that fails keeps the last good list.
    local function secret(v) return issecretvalue and issecretvalue(v) or false end
    local ok, list = pcall(function()
        local out = {}
        local n = C.GetNumDayEvents(offset, day)
        if secret(n) then return nil end
        for i = 1, tonumber(n) or 0 do
            local e = C.GetDayEvent(offset, day, i)
            if type(e) == "table" and not secret(e) and not secret(e.calendarType) and not secret(e.title)
                and e.calendarType == "HOLIDAY" and type(e.title) == "string" and e.title ~= "" then
                out[#out + 1] = e.title
            end
        end
        return out
    end)
    if not (ok and type(list) == "table") then return holidayRead.list end
    holidayRead.list, holidayRead.at = list, clock
    local AP = F.AltProbe
    if #list > 0 and AP and AP.Record then pcall(AP.Record, "calendar.holidays", true, table.concat(list, ", "), true) end
    return list
end

-- Quest log headers shorter than the calendar's name for the holiday.
local HOLIDAY_ALIAS = {
    ["winter veil"] = "feast of winter veil",
    ["midsummer"] = "midsummer fire festival",
}

-- Calendar holidays whose quests never sit under "Seasonal": they have a
-- header of their own (Darkmoon Faire, Lunar Festival, Midsummer) or no
-- holiday quests (battleground weekends, fishing contests).
local NOT_SEASONAL = { "darkmoon", "lunar festival", "midsummer", "call to arms", "fishing", "extravaganza" }

local function seasonalCandidate(name)
    local n = string.lower(name)
    for _, word in ipairs(NOT_SEASONAL) do
        if n:find(word, 1, true) then return false end
    end
    return true
end

--- The holiday a quest log header names, from the ones on (`list`):
--- "Hallow's End" for "Hallow's End", "Feast of Winter Veil" for "Winter
--- Veil"; for "Seasonal", the one holiday on that files its quests there
--- (nil when that isn't exactly one). Whole names only: a zone or
--- profession header ("Alterac Valley", "Fishing") inside a holiday's
--- title is not that holiday. nil for anything else.
function WA.HolidayFor(header, list)
    if type(header) ~= "string" or header == "" or type(list) ~= "table" then return nil end
    local h = string.lower(header)
    local alias = HOLIDAY_ALIAS[h]
    for _, name in ipairs(list) do
        local n = string.lower(name)
        if n == h or n == alias or (#n >= 5 and h:find(n, 1, true)) then return name end
    end
    if h == "seasonal" then
        local only
        for _, name in ipairs(list) do
            if seasonalCandidate(name) then
                if only then return nil end
                only = name
            end
        end
        return only
    end
    return nil
end

--- One holiday's quests and where each of your characters is with them:
--- { name, total, you = { done, open }, alts = { { key, done, open, at },
--- ... } } - the quests any of your included characters (you too) saw
--- for it. nil when none was seen.
function WA:HolidayProgress(name)
    local A = altsOn()
    if not (A and type(name) == "string") then return nil end
    local quests, total = {}, 0
    for _, row in ipairs(A:List({ includeMe = true })) do
        local q = questsOf(row.key)
        for id, n in pairs(q and type(q.hol) == "table" and q.hol or {}) do
            id = tonumber(id)
            if id and n == name and not quests[id] then
                quests[id] = true
                total = total + 1
            end
        end
    end
    if total == 0 then return nil end
    local me = A:Me()
    local out = { name = name, total = total, you = { done = 0, open = 0 }, alts = {} }
    for id in pairs(quests) do
        if turnedIn[id] or questDone(id) then out.you.done = out.you.done + 1
        elseif onQuest(id) then out.you.open = out.you.open + 1 end
    end
    for _, row in ipairs(A:List()) do
        if row.key ~= me and questsOf(row.key) then
            local e = { key = row.key, done = 0, open = 0, known = 0, at = A.Age and A:Age(row.key, "quests") }
            for id in pairs(quests) do
                local state = self:QuestState(row.key, id)
                if state then e.known = e.known + 1 end
                if state == "done" then e.done = e.done + 1 elseif state == "open" then e.open = e.open + 1 end
            end
            -- Never read for these quests: unknown, left out.
            if e.known > 0 then out.alts[#out.alts + 1] = e end
        end
    end
    table.sort(out.alts, function(a, b)
        if a.done ~= b.done then return a.done < b.done end
        return a.key < b.key
    end)
    return out
end

--- "Hallow's End: you 2/4 · alts: Brandy Mae 0/4 (2d) · Kara Stone 4/4
--- (1h)" for every holiday on today with quests seen (alts.holidays).
--- nil when none - never a line for a holiday that isn't on.
function WA:HolidayLines()
    if not on("alts.holidays") then return nil end
    local A = altsOn()
    local list = A and self:Holidays()
    if not (list and #list > 0) then return nil end
    local out = {}
    for _, name in ipairs(list) do
        local p = self:HolidayProgress(name)
        if p then
            local text = name .. ": you " .. p.you.done .. "/" .. p.total
            local parts = {}
            for i, e in ipairs(p.alts) do
                if i > 3 then
                    parts[#parts + 1] = "+" .. (#p.alts - 3) .. " more"
                    break
                end
                local age = A:AgeText(e.key, "quests", { color = true })
                -- Quests it was never read for are unknown, not "not done".
                local unknown = p.total - (e.known or p.total)
                parts[#parts + 1] = A:Name(e.key) .. " " .. e.done .. "/" .. p.total
                    .. (unknown > 0 and (", " .. unknown .. " unknown") or "")
                    .. (age ~= "" and (" (" .. age .. ")") or "")
            end
            if #parts > 0 then text = text .. DOT .. "alts: " .. table.concat(parts, DOT) end
            out[#out + 1] = text
        end
    end
    return #out > 0 and out or nil
end

--------------------------------------------------------------- Rep answers

--- Your included alts' standing with a faction (OVER-08), best first:
--- { { key, reaction, cur, max }, ... } (max 0: the top of the standing),
--- at most opts.max (4), and how many more there are (F.Reputation.AltLines).
function WA:RepLines(factionID, opts)
    local R = rep()
    if not (R and R.AltLines) then return {}, 0 end
    return R.AltLines(factionID, opts)
end

--- "Honored 3,200/12,000" (or "Exalted" at the top) for a RepLines entry.
function WA.RepText(e)
    local R = rep()
    if R and R.AltText then return R.AltText(e) end
    return _G["FACTION_STANDING_LABEL" .. (e.reaction or 4)] or ""
end

----------------------------------------------- The Blizzard quest window

-- WORLD-02 on Blizzard's reward buttons: a small arrow in the alt's color
-- on the icon's lower right (your own arrow, Core/Upgrade.lua, sits upper
-- left). The words go on hover: Blizzard's item name fills the rest of
-- the button, and nothing of ours is drawn over it. Our own regions on
-- the buttons; nothing of Blizzard's is changed.

local rewardsPending, lastRewardsFrame = false, nil

--- Does the tooltip already name this alt (core's "Upgrade for" line)?
local function tooltipNames(tip, who)
    local plain = who and who:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    if not plain or plain == "" or not (tip.NumLines and tip.GetName and tip:GetName()) then return false end
    for i = 1, tip:NumLines() or 0 do
        local fs = _G[tip:GetName() .. "TextLeft" .. i]
        local t = fs and fs.GetText and fs:GetText()
        if type(t) == "string" and t:find(plain, 1, true) then return true end
    end
    return false
end

local function badgeParts(button)
    local b = button.fgAltBadge
    if b then return b end
    local icon = button.Icon or (button.GetName and button:GetName() and _G[button:GetName() .. "IconTexture"])
    b = {}
    b.arrow = button:CreateTexture(nil, "OVERLAY", nil, 7)
    b.arrow:SetSize(13, 13)
    b.arrow:SetPoint("BOTTOMRIGHT", icon or button, "BOTTOMRIGHT", 2, -2)
    b.arrow:Hide()
    button.fgAltBadge = b
    -- On hover: who the arrow is for. A bind-on-pickup reward says why
    -- (the alt has to do the quest itself); a bind-on-equip one only when
    -- core's "Upgrade for" line doesn't already name that alt.
    if button.HookScript then
        button:HookScript("OnEnter", function(self)
            local d = self.fgAltBadge and self.fgAltBadge.data
            if not (d and d.long and GameTooltip:IsOwned(self)) then return end
            if not d.bop and tooltipNames(GameTooltip, d.who) then return end
            GameTooltip:AddLine(d.long, d.color[1], d.color[2], d.color[3], true)
            GameTooltip:Show()
        end)
    end
    return b
end

--- Put a badge on (or take it off) a reward button: button, badge or nil.
function WA.ShowBadge(button, badge)
    if not badge and not button.fgAltBadge then return end
    local b = badgeParts(button)
    b.data = badge
    if not badge then
        b.arrow:Hide()
        return
    end
    local UP = F.Upgrade
    if UP and UP.SetArrow then
        b.arrow.fgArrow = nil
        UP.SetArrow(b.arrow, "up")
    end
    if UP and UP.SetArrow then
        b.arrow:SetVertexColor(badge.color[1], badge.color[2], badge.color[3], 1)
    else
        b.arrow:Hide()
    end
end

local function decorateQuestRewards()
    local qi = _G.QuestInfoFrame
    local rf = qi and qi.rewardsFrame
    if type(rf) ~= "table" or type(rf.RewardButtons) ~= "table" then return end
    lastRewardsFrame, rewardsPending = rf, false
    local questLog = qi.questLog
    local CQ = C_QuestLog
    local questID = questLog and CQ and call(CQ.GetSelectedQuest) or currentQuestID()
    for _, button in ipairs(rf.RewardButtons) do
        local badge, pending
        local kind = button.type
        if button:IsShown() and button.objectType == "item" and (kind == "choice" or kind == "reward") then
            local link
            if questLog then link = call(_G.GetQuestLogItemLink, kind, button:GetID(), questID)
            else link = call(GetQuestItemLink, kind, button:GetID()) end
            badge, pending = WA:RewardFor(link, questID)
            if pending then rewardsPending = true end
        end
        WA.ShowBadge(button, badge)
    end
end

local function onQuestDisplay()
    local ok, err = pcall(decorateQuestRewards)
    if not ok and not WA.errored then
        WA.errored = true
        F.Errors.Caught("quest rewards for your alts", err)
    end
end

----------------------------------------------- The quest window strip

-- WORLD-08 and WORLD-01 at the quest giver: a slim strip under Blizzard's
-- quest window (our own frame, a child of QuestFrame, so it goes when the
-- window goes; nothing of Blizzard's is moved or changed). On a quest's
-- text: what your alts' logs say about it ("Alts: Brandy Mae 3/8 (2d) ·
-- done: Walord"). At turn-in, while you're short: for each item still
-- missing, which alts hold it ("Linen Cloth - your alts hold 28: Brandy
-- Mae 24 (bank · 6d)"), read from the game's own required-item links.

local STRIP_LINES, STRIP_LINE_H = 4, 15
local strip

local function stripFrame()
    if strip then return strip end
    local QF = _G.QuestFrame
    local M = F.Media
    if not (QF and M and M.Label and F.NewFrame) then return nil end
    local b = F.NewFrame("Frame", nil, QF)
    b:SetPoint("TOPLEFT", QF, "BOTTOMLEFT", 0, -2)
    b:SetPoint("TOPRIGHT", QF, "BOTTOMRIGHT", 0, -2)
    b:SetHeight(24)
    if M.CreatePanel then M:CreatePanel(b, "inset") end
    local color = M.color or {}
    b.lines = {}
    for i = 1, STRIP_LINES do
        local fs = M:Label(b, "", "body", 11, i == 1 and color.text or color.textMuted)
        fs:SetPoint("TOPLEFT", b, "TOPLEFT", 10, -6 - (i - 1) * STRIP_LINE_H)
        fs:SetPoint("RIGHT", b, "RIGHT", -8, 0)
        fs:SetJustifyH("LEFT")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        b.lines[i] = fs
    end
    b:Hide()
    strip = b
    return b
end

local function itemCount(id)
    return tonumber(call(C_Item and C_Item.GetItemCount, id)) or 0
end

--- The strip's lines for the quest window's `stage` ("detail" or
--- "progress"): { text, ... } (at most four), possibly empty.
function WA:StripLines(stage)
    local out = {}
    if not altsOn() then return out end
    local id = currentQuestID()
    if on("alts.questBanner") and id then
        local line = self:LogLine(id)
        if line then out[#out + 1] = line end
    end
    if stage == "progress" and on("alts.questItems") and not call(IsQuestCompletable) then
        for i = 1, (call(GetNumQuestItems)) or 0 do
            if #out >= STRIP_LINES then break end
            local link = call(GetQuestItemLink, "required", i)
            local itemID = itemIdOf(link)
            local name, _, need = call(GetQuestItemInfo, "required", i)
            if itemID and (not tonumber(need) or itemCount(itemID) < tonumber(need)) then
                local text = self:HoldersLine(itemID)
                if text then
                    out[#out + 1] = (name or "Needed") .. " - " .. string.lower(text:sub(1, 1)) .. text:sub(2)
                end
            end
        end
    end
    return out
end

--- Show the strip for this stage, or hide it (nil stage).
function WA.ShowStrip(stage)
    local lines = stage and WA:StripLines(stage) or {}
    if #lines == 0 then
        if strip then strip:Hide() end
        return false
    end
    local b = stripFrame()
    if not b then return false end
    for i, fs in ipairs(b.lines) do
        fs:SetText(lines[i] or "")
        fs:SetShown(lines[i] ~= nil)
    end
    b:SetHeight(10 + #lines * STRIP_LINE_H)
    b:Show()
    return true
end

local function onQuestStage(stage)
    later(function()
        local ok, err = pcall(WA.ShowStrip, stage)
        if not ok and not WA.stripErrored then
            WA.stripErrored = true
            F.Errors.Caught("quest window strip", err)
        end
    end)
end

----------------------------------------------- Quest-starting item tooltips

local function onItemTooltip(tip, data)
    if tip.fgStarterDrawn then return end
    local AT = F.AltTooltip
    if AT and AT.Draws then
        if not AT.Draws(tip) then return end
    elseif tip ~= GameTooltip and tip ~= _G.ItemRefTooltip then
        return
    end
    local id = type(data) == "table" and tonumber(data.id)
    if not id and tip.GetItem then
        local _, link = tip:GetItem()
        id = itemIdOf(link)
    end
    local lines = id and WA:StarterLines(id)
    if not lines then return end
    tip.fgStarterDrawn = true
    local M = F.Media
    local c = M and M.color and M.color.textMuted or { 0.6, 0.6, 0.6 }
    for _, text in ipairs(lines) do
        if text ~= "" then tip:AddLine(text, c[1], c[2], c[3], true) end
    end
    tip:Show()
end

local function hookStarterTooltips()
    if WA.tipHooked then return end
    local P = TooltipDataProcessor
    local T = Enum and Enum.TooltipDataType
    if not (P and P.AddTooltipPostCall and T and T.Item) then return end
    WA.tipHooked = true
    P.AddTooltipPostCall(T.Item, function(tip, data)
        local ok, err = pcall(onItemTooltip, tip, data)
        if not ok and not WA.tipErrored then
            WA.tipErrored = true
            F.Errors.Caught("quest-starting items", err)
        end
    end)
    for _, name in ipairs({ "GameTooltip", "ItemRefTooltip" }) do
        local tip = _G[name]
        if tip and tip.HookScript then
            pcall(tip.HookScript, tip, "OnTooltipCleared", function(self) self.fgStarterDrawn = nil end)
        end
    end
end

------------------------------------------------------------- Wiring

local wev = CreateFrame("Frame")
WA.frame = wev
F.RegisterEvents(wev, "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_REGEN_ENABLED",
    "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED",
    "CALENDAR_UPDATE_EVENT_LIST", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_GREETING",
    "QUEST_FINISHED")

local calendarAsked = false

--- Ask the calendar for this month once (holidays, GAP-14): it answers
--- with CALENDAR_UPDATE_EVENT_LIST. Only while that feature is on.
local function askCalendar()
    if calendarAsked or not on("alts.holidays") or not altsOn() then return end
    local C = C_Calendar
    if not (C and C.OpenCalendar) then return end
    calendarAsked = true
    pcall(C.OpenCalendar)
end

wev:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_LOGIN" then
        if type(_G.QuestInfo_Display) == "function" then hooksecurefunc("QuestInfo_Display", onQuestDisplay) end
        hookStarterTooltips()
    elseif event == "PLAYER_ENTERING_WORLD" then
        schedule("quests", LOGIN_WAIT, function() WA:CaptureQuests() end)
        if C_Timer and C_Timer.After then C_Timer.After(LOGIN_WAIT * 2, askCalendar) end
    elseif event == "CALENDAR_UPDATE_EVENT_LIST" then
        -- Today's holidays may have just come in: read them again.
        holidayRead.at = -HOLIDAY_LIFE
        if calendarAsked then schedule("quests", QUEST_WAIT, function() WA:CaptureQuests() end) end
    elseif event == "QUEST_DETAIL" then
        onQuestStage("detail")
    elseif event == "QUEST_PROGRESS" then
        onQuestStage("progress")
    elseif event == "QUEST_COMPLETE" or event == "QUEST_GREETING" or event == "QUEST_FINISHED" then
        if strip then strip:Hide() end
    elseif event == "PLAYER_LOGOUT" then
        pcall(WA.CaptureQuests, WA, true)
    elseif event == "PLAYER_REGEN_ENABLED" then
        if deferred.quests then deferred.quests = nil WA:CaptureQuests() end
    elseif event == "QUEST_TURNED_IN" then
        F.QuestKeepReset()
        if AQ.pendingAlt then pcall(AQ.OnTurnedIn, arg1) end
        if tonumber(arg1) then turnedIn[tonumber(arg1)] = true end
        schedule("quests", QUEST_WAIT, function() WA:CaptureQuests() end)
    elseif event == "QUEST_LOG_UPDATE" then
        F.QuestKeepReset()
        schedule("quests", QUEST_WAIT, function() WA:CaptureQuests() end)
    elseif event == "BAG_UPDATE_DELAYED" then
        schedule("quests", BAG_WAIT, function() WA:CaptureQuests() end)
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if rewardsPending and lastRewardsFrame and lastRewardsFrame.IsVisible and lastRewardsFrame:IsVisible() then
            onQuestDisplay()
        end
    end
end)

-- The reward badges follow their setting, the focus alt and the alts' data.
F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
    if moduleKey ~= nil and moduleKey ~= "core" then return end
    if path == nil or path == "upgrades.questAlts" or (path and path:find("^alts%.")) then
        if lastRewardsFrame and lastRewardsFrame.IsVisible and lastRewardsFrame:IsVisible() then onQuestDisplay() end
    end
end)
F.Registry:On("FG_ALT_FOCUS_CHANGED", function()
    if lastRewardsFrame and lastRewardsFrame.IsVisible and lastRewardsFrame:IsVisible() then onQuestDisplay() end
end)

-- For the test harness.
WA.Steps = { readLog = readLog, decorate = decorateQuestRewards, tooltip = onItemTooltip, sig = sig,
    watched = watchedQuests, strip = function() return strip end, askCalendar = askCalendar,
    reset = function()
        lastQuestSig, emptyTrusted = nil, false
        holidayRead.at, holidayRead.list = -HOLIDAY_LIFE, nil
        calendarAsked = false
        wipe(turnedIn)
        local R = rep()
        if R and R.Steps and R.Steps.reset then R.Steps.reset() end
    end }

---------------------------------------------------------------------- Events

local frame = CreateFrame("Frame")
F.RegisterEvents(frame, "PLAYER_LOGIN", "GOSSIP_SHOW", "GOSSIP_CLOSED",
    "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_FINISHED")

frame:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_LOGIN" then
        legacyLoaded = call(F.API.IsAddOnLoaded, "ForeverAutoQuest") and true or false
        if legacyLoaded then
            F.Print("Forever AutoQuest is part of ForeverForge now (Core \194\187 Auto quest). "
                .. "Disable the old addon; the built-in version stays off while it is loaded.")
        end
    elseif event == "GOSSIP_SHOW" then
        open.gossip = true
        AQ:OnGossip()
    elseif event == "QUEST_GREETING" then
        open.quest = true
        AQ:OnGreeting()
    elseif event == "QUEST_DETAIL" then
        open.quest = true
        AQ:OnDetail(arg1)
    elseif event == "QUEST_PROGRESS" then
        open.quest = true
        AQ:OnProgress()
    elseif event == "QUEST_COMPLETE" then
        open.quest = true
        AQ:OnComplete()
    elseif event == "QUEST_FINISHED" then
        open.quest = false
        autoOpened = false
    elseif event == "GOSSIP_CLOSED" then
        open.gossip = false
        -- Selecting a quest closes the gossip with the interaction still
        -- going (arg1 true); only a real close ends our claim on the window.
        if not arg1 then autoOpened = false end
    end
end)

------------------------------------------------- Share quests / join escorts

-- Walord (11-07): questing as a group, every quest you accept goes to the
-- others by itself (autoQuest.share: off / in a party / in a party or
-- raid), and an escort a party member starts is joined for you
-- (autoQuest.escort). Their Auto quest accepts what you share like any
-- quest window.
--
--   - Shared a moment after you accept it, one quest at a time, only when
--     the game says it can be shared and someone in the group doesn't have
--     it yet.
--   - A quest someone shared to you is never shared back (two toons would
--     bounce it between them).
--   - The game's "Sharing quest with ...", "... is already on that quest",
--     "... has completed that quest" and "... is busy" lines from our own
--     shares are kept out of chat.
--   - Escorts: the game's "X has started <quest>. Do you want to join?"
--     box is answered yes - unless the pause key is held or the quest log
--     is full.

AQ.SHARE_GAP = 1.5          -- seconds between two shares
AQ.SHARE_DELAY = 1.5        -- after the accept, before the share
AQ.SHARED_TO_ME_FOR = 120   -- a quest shared to you stays "theirs" this long
AQ.QUIET_FOR = 15           -- share replies kept out of chat this long

local shareQueue, sharing = {}, false
local sharedToMe = {}       -- questID -> GetTime() it was shared to you
local lastShareAt = -1e9
AQ.sharedToMe = sharedToMe

--- Should a quest you accept go to the group right now?
function AQ.ShareMode()
    local m = opt("share", "off")
    if m ~= "party" and m ~= "raid" then return nil end
    if not (IsInGroup and IsInGroup()) then return nil end
    local raid = IsInRaid and IsInRaid()
    if raid and m ~= "raid" then return nil end
    return raid and "raid" or "party"
end

--- Group members (unit tokens) who don't have `id` yet; an unknown answer
--- counts as "doesn't have it".
local function lacking(id)
    local out = {}
    local raid = IsInRaid and IsInRaid()
    local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    local onQuest = C_QuestLog and C_QuestLog.IsUnitOnQuest
    for i = 1, n do
        local unit = raid and ("raid" .. i) or ("party" .. i)
        if (raid or i < n) and UnitExists(unit) and not UnitIsUnit(unit, "player") then
            local has = onQuest and call(onQuest, unit, id)
            if not has then out[#out + 1] = unit end
        end
    end
    return out
end
AQ.Lacking = lacking

--- Share one quest now (the game's own share, as the quest log's button).
local function pushNow(id)
    if not AQ.ShareMode() then return false end
    if C_QuestLog and C_QuestLog.IsPushableQuest and not call(C_QuestLog.IsPushableQuest, id) then
        debug("quest " .. id .. " can't be shared")
        return false
    end
    if #lacking(id) == 0 then
        debug("everyone has quest " .. id .. " already")
        return false
    end
    local index = C_QuestLog and C_QuestLog.GetLogIndexForQuestID and call(C_QuestLog.GetLogIndexForQuestID, id)
    if not index then return false end
    if C_QuestLog.SetSelectedQuest then call(C_QuestLog.SetSelectedQuest, id) end
    lastShareAt = GetTime()
    call(QuestLogPushQuest, index)
    debug("shared quest " .. id .. " with the group")
    return true
end
AQ.PushNow = pushNow

local function pump()
    if sharing then return end
    local id = table.remove(shareQueue, 1)
    if not id then return end
    sharing = true
    pushNow(id)
    C_Timer.After(AQ.SHARE_GAP, function()
        sharing = false
        pump()
    end)
end

--- A quest you just accepted (QUEST_ACCEPTED).
function AQ.OnAccepted(id)
    id = tonumber(id)
    if not id or not AQ.ShareMode() then return end
    local at = sharedToMe[id]
    if at and GetTime() - at < AQ.SHARED_TO_ME_FOR then
        debug("quest " .. id .. " was shared to you - not sharing it back")
        return
    end
    for _, q in ipairs(shareQueue) do if q == id then return end end
    C_Timer.After(AQ.SHARE_DELAY, function()
        shareQueue[#shareQueue + 1] = id
        pump()
    end)
end

--- A quest window just opened: one a player shared (their portrait, not
--- an NPC's) is marked so it's never shared back.
function AQ.NoteDetail()
    local id = currentQuestID()
    if not id then return end
    local fromPlayer = call(UnitIsPlayer, "npc") or call(UnitIsPlayer, "questnpc")
    if fromPlayer then sharedToMe[id] = GetTime() end
end

--- "X has started <quest>. Do you want to join?" (QUEST_ACCEPT_CONFIRM).
function AQ.OnEscort(who, title)
    if not opt("enabled", false) or not opt("escort", true) or legacyLoaded then return end
    if bypassHeld() then debug("pause key held, leaving the escort to you") return end
    if questLogFull() then
        F.Print("quest log is full - not joining " .. tostring(title or "the escort") .. ".")
        return
    end
    -- (The box names the quest but gives no ID, so "Forever's new quests"
    -- can't be told apart here: joining a friend's escort is always fine.)
    C_Timer.After(0.2, function()
        call(ConfirmAcceptQuest)
        -- (Gamepad interface: the game closes its own box - hiding it from
        -- here re-binds the pad's buttons as ours, UggaBugga 11-24.)
        -- (Not hidden from here: a game box hidden by addon code left
        -- Blizzard's next protected popup refused - Rick 11-26. The game
        -- closes its own box.)
        debug("joined " .. tostring(who or "?") .. "'s escort: " .. tostring(title or "?"))
    end)
end

-- Our own shares' replies, out of chat.
local quietPatterns
local function quiet(_, _, msg)
    if type(msg) ~= "string" or (issecretvalue and issecretvalue(msg)) then return false end
    if GetTime() - lastShareAt > AQ.QUIET_FOR then return false end
    if not quietPatterns then
        quietPatterns = {}
        for _, g in ipairs({ "ERR_QUEST_PUSH_SUCCESS_S", "ERR_QUEST_PUSH_ONQUEST_S",
            "ERR_QUEST_PUSH_ALREADY_DONE_S", "ERR_QUEST_PUSH_BUSY_S" }) do
            local fmt = _G[g]
            if type(fmt) == "string" then
                quietPatterns[#quietPatterns + 1] = "^" .. fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
                    :gsub("%%s", "(.+)"):gsub("%%d", "%%d+") .. "$"
            end
        end
    end
    for _, p in ipairs(quietPatterns) do
        if msg:match(p) then return true end
    end
    return false
end
AQ.QuietShareLine = quiet
do
    local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or _G.ChatFrame_AddMessageEventFilter
    if add then pcall(add, "CHAT_MSG_SYSTEM", quiet) end
end

local shareFrame = CreateFrame("Frame")
F.RegisterEvents(shareFrame, "QUEST_ACCEPTED", "QUEST_DETAIL", "QUEST_ACCEPT_CONFIRM")
shareFrame:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "QUEST_ACCEPTED" then
        pcall(AQ.OnAccepted, a1)
    elseif event == "QUEST_DETAIL" then
        pcall(AQ.NoteDetail)
    elseif event == "QUEST_ACCEPT_CONFIRM" then
        pcall(AQ.OnEscort, a1, a2)
    end
end)
