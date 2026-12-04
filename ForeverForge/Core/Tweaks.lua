--[[---------------------------------------------------------------------------
    ForeverForge - Core/Tweaks.lua

    Small changes to how the game behaves (Tweaks page), in the style of
    Leatrix Plus. Each is off until turned on:

      Decline duels          a duel request is turned down, with a line in
                             chat saying who asked
      Accept resurrection    a player's res, once the game allows it - but
                             not one from someone still fighting, nor one
                             whose sender can't be found by full name
      Accept summons         after a short pause; in combat, once the fight
                             is over
      Hide combat errors     the red "Not enough rage" spam, matched by the
                             game's own strings (so any language); every
                             other message still shows
      Camera zoom            how far the mouse wheel zooms out
                             (cameraDistanceMaxZoomFactor), past the end of
                             the game's own slider; DEFAULT puts Blizzard's back
      Quest levels           "[12] Quest name" in NPC gossip and greeting
                             lists
      Loot sparkles          quest items you can loot sparkle again (the
                             game's Outline Mode off, its loot sparkle on)

    The low supply warnings on the same page live in Core/Supplies.lua.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local TW = {}
F.Tweaks = TW

local function store() return F.Config:GetStore("core") end
local function opt(key, fallback) return store():Get("tweaks." .. key, fallback) end

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

-- Blizzard hides its own box when the game says the request is over
-- (DUEL_FINISHED, PLAYER_ALIVE...). If it's still up a moment later, hide
-- it - only then, so Blizzard's popups are left to Blizzard's code.
local function hidePopupLater(which, stillOver)
    -- Gamepad interface: hiding a game box from our code makes the pad's
    -- popup handler re-bind every pad button as ours (blocked in fights
    -- until /reload - UggaBugga 11-24). The answer is already sent; the
    -- game closes its own box.
    if F.GamepadUI and F.GamepadUI() then return end
    -- Not hidden from here any more (core 2.9.17, Rick 11-26): hiding a game
    -- box from addon code marked Blizzard's popups as ours, and the next
    -- protected one - buying a bank slot - was refused ("PurchaseBankTab()
    -- was forbidden"). The answer is already sent; Blizzard closes its box.
    if true then return end
    C_Timer.After(1, function()
        if call(StaticPopup_Visible, which) and (not stillOver or stillOver()) then
            call(StaticPopup_Hide, which)
        end
    end)
end

---------------------------------------------------------------- Duels

local function onDuel(event, who)
    if not opt("declineDuels", false) then return end
    if type(CancelDuel) ~= "function" or not pcall(CancelDuel) then return end
    F.Print("declined a duel from " .. tostring(who or "someone") .. ".")
    hidePopupLater(event)   -- the popup is named after the event
end

---------------------------------------------------------------- Resurrection

local function isSecret(v) return issecretvalue and issecretvalue(v) or false end

-- A name as compared: "walord icyhot" - any case, spaces tidied, a
-- "-Realm" dropped. nil when there's no usable name.
local function normalName(name)
    if type(name) ~= "string" or isSecret(name) then return nil end
    name = string.gsub(name, "%-[^%s%-]*$", "")
    name = string.lower((string.gsub(string.gsub(name, "^%s+", ""), "%s+$", "")))
    name = string.gsub(name, "%s+", " ")
    if name == "" or name == string.lower(UNKNOWNOBJECT or "Unknown") or name == "unknown" then return nil end
    return name
end

-- A unit's full "First Surname", as compared. On Forever UnitName hands
-- back the name and the surname as two values (some builds: one string);
-- a second value that's a shard ("CAMWOW...") is no surname.
local function unitFullName(u)
    local name, second = UnitName(u)
    if type(name) ~= "string" or isSecret(name) then return nil end
    if type(second) == "string" and not isSecret(second) then
        local bare = string.gsub(second, "%s+", "")
        if bare ~= "" and not string.find(bare, "^CAMWOW") then name = name .. " " .. second end
    end
    return normalName(name)
end

--- Wohee audit 11-26 (CORE-13): the one who offered, as a unit we can ask
--- about - a group member, or whoever is targeted, focused or under the
--- mouse - matched by their FULL name. Before, first names were compared:
--- several Forever characters share one, so another "Walord" (out of
--- combat) could stand in for the one actually offering mid-fight, and an
--- offerer nobody could find skipped the combat check altogether. Now:
--- exactly one character with that full name, or nil (unknown, or two
--- different characters match) - and nil means no auto-accept. A bare
--- first name can't tell two Forever characters apart, so it's unknown.
local function unitNamed(name)
    local want = normalName(name)
    if not want or not string.find(want, " ", 1, true) then return nil end
    local units = { "target", "mouseover", "focus" }
    if IsInRaid and IsInRaid() then
        for i = 1, 40 do units[#units + 1] = "raid" .. i end
    else
        for i = 1, 4 do units[#units + 1] = "party" .. i end
    end
    local found
    for _, u in ipairs(units) do
        if UnitExists(u) and unitFullName(u) == want then
            if not found then
                found = u
            elseif not (UnitIsUnit and UnitIsUnit(found, u)) then
                return nil   -- two different characters by that name: can't tell which
            end
        end
    end
    return found
end
TW.ResUnit = unitNamed

--- May this offer be accepted for you now? The offerer is known (exactly
--- one character by that full name), a player, and not in a fight.
local function resOK(offerer)
    local u = unitNamed(offerer)
    if not u then return false end                       -- unknown: the player's call
    if not UnitIsPlayer(u) then return false end         -- a spirit healer or other NPC
    if UnitAffectingCombat(u) then return false end      -- would stand you up mid-fight
    return true
end

-- The offer waiting to be accepted (a newer one replaces it).
local pendingRes = nil

local function onResurrect(offerer)
    if not opt("acceptRes", false) then return end
    -- Unknown, ambiguous, an NPC or someone fighting: Blizzard's box stays
    -- up for your click.
    if not resOK(offerer) then return end
    local token = {}
    pendingRes = token
    -- The game's Accept button stays locked for the corpse delay; wait it out.
    local delay = tonumber(call(GetCorpseRecoveryDelay)) or 0
    C_Timer.After(math.max(0, delay) + 0.5, function()
        if pendingRes ~= token then return end   -- a newer offer took over
        pendingRes = nil
        if not opt("acceptRes", false) or not UnitIsDeadOrGhost("player") then return end
        -- Wohee audit 11-26 (CORE-13): right before accepting, the SAME
        -- offer must still be the one waiting (declined, timed out or
        -- replaced by someone else's: nothing is accepted - and with no
        -- way to ask, nothing is), and its offerer must still be known and
        -- still out of combat.
        if type(ResurrectGetOfferer) ~= "function" then return end
        local now = call(ResurrectGetOfferer)
        if not now or normalName(now) ~= normalName(offerer) then return end
        if not resOK(offerer) then return end
        if type(AcceptResurrect) == "function" and pcall(AcceptResurrect) then
            F.Print("accepted a resurrection from " .. tostring(offerer or "someone") .. ".")
        end
    end)
end
TW.OnResurrect = onResurrect

---------------------------------------------------------------- Summons

-- UNTESTED on Forever: if ConfirmSummon turns out to need a click here,
-- the call quietly does nothing and the summon box stays for you.
local SUMMON_WAIT = 3
local summonWaiting = false

local function summonLeft()
    local S = C_SummonInfo
    local left = S and call(S.GetSummonConfirmTimeLeft)
    if left == nil then left = call(GetSummonConfirmTimeLeft) end
    return tonumber(left) or 0
end

local function acceptSummon()
    summonWaiting = false
    if not opt("acceptSummon", false) or summonLeft() <= 0 then return end
    if InCombatLockdown() or UnitAffectingCombat("player") then
        summonWaiting = true   -- after the fight (PLAYER_REGEN_ENABLED)
        return
    end
    -- Falling, on a taxi...: Blizzard's own Accept is grayed out then too.
    if type(PlayerCanTeleport) == "function" and call(PlayerCanTeleport) == false then return end
    local S = C_SummonInfo
    local who = S and call(S.GetSummonConfirmSummoner) or call(GetSummonConfirmSummoner)
    local where = S and call(S.GetSummonConfirmAreaName) or call(GetSummonConfirmAreaName)
    local ok = S and type(S.ConfirmSummon) == "function" and pcall(S.ConfirmSummon)
    if not ok and type(ConfirmSummon) == "function" then ok = pcall(ConfirmSummon) end
    if not ok then return end
    -- A blocked call doesn't error, so only say it worked once the summon
    -- is no longer waiting.
    C_Timer.After(1, function()
        if summonLeft() > 0 then return end
        F.Print("accepted a summon" .. (who and (" from " .. who) or "") .. (where and where ~= "" and (" to " .. where) or "") .. ".")
        hidePopupLater("CONFIRM_SUMMON", function() return summonLeft() <= 0 end)
    end)
end

local function onSummon()
    if not opt("acceptSummon", false) then return end
    -- A short pause, so the box is seen and can still be declined.
    C_Timer.After(SUMMON_WAIT, acceptSummon)
end

---------------------------------------------------------------- Errors

-- The red messages "Hide combat error spam" drops, by the game's own
-- global strings so it works in any language. Missing ones are skipped.
local COMBAT_ERRORS = {
    "ERR_OUT_OF_RAGE", "ERR_OUT_OF_ENERGY", "ERR_OUT_OF_MANA", "ERR_OUT_OF_FOCUS",
    "ERR_ABILITY_COOLDOWN", "ERR_SPELL_COOLDOWN", "ERR_ITEM_COOLDOWN", "SPELL_FAILED_NOT_READY",
    "SPELL_FAILED_SPELL_IN_PROGRESS",
    "ERR_OUT_OF_RANGE", "ERR_SPELL_OUT_OF_RANGE", "SPELL_FAILED_OUT_OF_RANGE", "OUT_OF_RANGE",
    "ERR_BADATTACKFACING", "ERR_BADATTACKPOS", "SPELL_FAILED_UNIT_NOT_INFRONT",
    "SPELL_FAILED_NOT_INFRONT", "SPELL_FAILED_NOT_BEHIND",
    "SPELL_FAILED_NO_COMBO_POINTS", "SPELL_FAILED_TARGETS_DEAD",
    "ERR_NO_ATTACK_TARGET", "ERR_GENERIC_NO_TARGET", "ERR_INVALID_ATTACK_TARGET", "SPELL_FAILED_BAD_TARGETS",
    "SPELL_FAILED_CASTER_AURASTATE", "SPELL_FAILED_TARGET_AURASTATE",
}

local hideErr            -- message -> true
local errMode            -- nil (show all), "combat" or "all"
local errWrapped = false

local function readErrMode()
    if not opt("hideErrors", false) then errMode = nil return end
    errMode = opt("hideErrorsWhich", "combat") == "all" and "all" or "combat"
end

-- Blizzard's handler stays in charge: ours sits in front of it and only
-- drops the red messages picked. SYSMSG and UI_INFO_MESSAGE (quest
-- progress, yellow notes) always pass through. Put in the first time the
-- setting is on; while it's off it passes everything along.
local function wrapErrors()
    if errWrapped then return end
    local f = UIErrorsFrame
    if not (f and type(f.GetScript) == "function") then return end
    local orig = f:GetScript("OnEvent")
    if type(orig) ~= "function" then return end
    hideErr = {}
    for _, name in ipairs(COMBAT_ERRORS) do
        local s = _G[name]
        if type(s) == "string" and s ~= "" then hideErr[s] = true end
    end
    f:SetScript("OnEvent", function(self, event, msgType, msg, ...)
        if errMode and event == "UI_ERROR_MESSAGE" and (errMode == "all" or hideErr[msg]) then return end
        return orig(self, event, msgType, msg, ...)
    end)
    errWrapped = true
end

function TW.ApplyErrors()
    readErrMode()
    if errMode then wrapErrors() end
end

---------------------------------------------------------------- Camera

local CAMERA = "cameraDistanceMaxZoomFactor"

local function getCVar(k)
    return call((C_CVar and C_CVar.GetCVar) or GetCVar, k)
end
local function setCVar(k, v)
    local fn = (C_CVar and C_CVar.SetCVar) or SetCVar
    if type(fn) == "function" then pcall(fn, k, tostring(v)) end
end

-- Camera zoom (Walord 11-06): a slider for how far the mouse wheel zooms
-- out, past the end of the game's own (Forever's stops at 2.0). The
-- farthest the client takes isn't written anywhere, so it is asked once
-- per client build: set far more than any client allows, read back what
-- it kept, put yours back. Your choice is kept in tweaks.cameraZoom and
-- put back at login, in case the game puts its own back; a change made
-- on Blizzard's slider becomes your choice.
local PROBE = 10           -- far more than any client allows
local CAMERA_MIN, CAMERA_STEP = 1.0, 0.1
local applyingCamera = false

local function round1(v) return math.floor(v * 10 + 0.5) / 10 end

--- Blizzard's default distance, from the client itself.
function TW.CameraDefault()
    local v = tonumber(call((C_CVar and C_CVar.GetCVarDefault) or _G.GetCVarDefault, CAMERA))
    return v and round1(v) or nil
end

--- The distance set now.
function TW.CameraNow()
    local v = tonumber(getCVar(CAMERA))
    return v and round1(v) or nil
end

--- The farthest this client takes (asked once per build, then kept).
function TW.CameraMax()
    local db = type(ForeverForgeDB) == "table" and ForeverForgeDB or nil
    local build = select(4, call(GetBuildInfo)) or select(2, call(GetBuildInfo))
    build = tostring(build or "")
    if db and tonumber(db.cameraMax) and db.cameraMaxBuild == build then return db.cameraMax end
    local before = tonumber(getCVar(CAMERA))
    if not before then return 2.0 end
    -- A client either keeps the nearest it allows or refuses the value
    -- outright: farthest first, the first one it keeps (or clamps) wins.
    local max = 2.0
    applyingCamera = true
    for _, try in ipairs({ PROBE, 4.0, 3.0, 2.6 }) do
        setCVar(CAMERA, try)
        local got = tonumber(getCVar(CAMERA))
        if got and math.abs(got - before) > 0.001 or (got and math.abs(got - try) < 0.001) then
            max = math.max(2.0, math.min(PROBE, round1(got)))
            break
        end
    end
    setCVar(CAMERA, before)
    applyingCamera = false
    if db then db.cameraMax, db.cameraMaxBuild = max, build end
    return max
end

--- Set the distance (clamped to what the client takes). `keep` = false:
--- don't record it as your choice.
function TW.SetCamera(v, keep)
    v = tonumber(v)
    if not v then return end
    v = math.max(CAMERA_MIN, math.min(TW.CameraMax(), round1(v)))
    if keep ~= false then store():Set("tweaks.cameraZoom", v) end
    applyingCamera = true
    setCVar(CAMERA, v)
    applyingCamera = false
    return v
end

--- At login and on a settings change: your chosen distance, if the game
--- has another one. Also moves the old on/off "Farthest camera zoom" (it
--- became this slider) over: on = the farthest.
function TW.ApplyCamera()
    local db = ForeverForgeDB
    if type(db) ~= "table" then return end
    if opt("maxCamera", false) then
        store():Set("tweaks.maxCamera", false)
        db.cameraBefore = nil
        TW.SetCamera(TW.CameraMax())
        return
    end
    db.cameraBefore = nil
    local want = tonumber(opt("cameraZoom", nil))
    local now = TW.CameraNow()
    if want and now and math.abs(want - now) > 0.05 then TW.SetCamera(want, false) end
end

--- Blizzard's own slider moved it: that's your choice now.
function TW.OnCameraCVar()
    if applyingCamera then return end
    local now = TW.CameraNow()
    local want = tonumber(opt("cameraZoom", nil))
    if now and want and math.abs(want - now) > 0.05 then store():Set("tweaks.cameraZoom", now) end
end

--- The settings row: the slider, and DEFAULT to put Blizzard's back.
function TW.BuildCameraRow(row)
    local W = F.Widgets
    local holder = F.NewFrame("Frame", nil, row)
    holder:SetSize(360, 46)
    local max = TW.CameraMax()
    local def = TW.CameraDefault()
    local slider = W:Slider(holder, {
        min = CAMERA_MIN, max = max, step = CAMERA_STEP, decimals = 1, width = 220,
        value = TW.CameraNow() or def or 2.0,
        onChange = function(v) TW.SetCamera(v) end,
    })
    slider:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
    local reset = W:Button(holder, "DEFAULT", "ghost", 96, 24)
    reset:SetPoint("LEFT", slider, "RIGHT", 12, 0)
    W.AttachTooltip(reset, "Blizzard's default",
        "Put the camera distance back to the game's own default" .. (def and (" (" .. def .. ")") or "") .. ".")
    reset:SetScript("OnClick", function()
        if not def then return end
        local v = TW.SetCamera(def)
        if v then slider:SetValue(v, true) end
    end)
    local note = holder:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 0, -4)
    note:SetJustifyH("LEFT")
    note:SetText("Blizzard's default: " .. (def and tostring(def) or "?") .. "   \194\183   Blizzard's own slider stops at 2.0"
        .. "   \194\183   this game allows up to " .. tostring(max))
    holder.note = note
    function holder.fgUpdate()
        slider:SetValue(TW.CameraNow() or def or 2.0, true)
    end
    return holder
end

---------------------------------------------------------------- Loot sparkles

-- Loot sparkles (core 2.9.0, Walord 11-16). The original game made quest
-- items you can loot sparkle; WoW Forever's graphics presets draw an
-- outline on them instead (Options » Graphics » Outline Mode), and the game
-- shows the outline or the sparkle, never both. "Forever Loot Sparkles" on
-- CurseForge (about 1.5M downloads) brings the sparkle back with two console
-- variables - its page and the wow.gg guide "WoW Forever quest item
-- sparkles" give them, Nov 2026:
--   outlineModeShowLootEffectWhenDisabled 1   the sparkle, while...
--   graphicsOutlineMode 0                     ...the outline is off
-- (raidGraphicsOutlineMode too: the same thing under raid graphics). The
-- outline CVars are in Forever's own settings code
-- (Blizzard_Settings_Shared/Mainline/GraphicsOverrides.lua); the sparkle
-- one is the client's own, so it's checked on the client before anything is
-- set. Picking a graphics preset turns the outline back on: a second after
-- any CVar change the sparkle is put back (never mid-fight). Off: your
-- outline setting as it was before; the game only drops the sparkle after
-- a restart (the pages above: a /reload isn't enough), so that's said in chat.
-- Off by default - the game's own default is the outline.

local SPARKLE = "outlineModeShowLootEffectWhenDisabled"
local OUTLINES = { "graphicsOutlineMode", "raidGraphicsOutlineMode" }
local sparkleWait, sparkleQueued, applyingSparkles = false, false, false

--- Does this client have the loot sparkle setting at all?
function TW.SparklesSupported()
    return getCVar(SPARKLE) ~= nil
end

--- Is the game showing the sparkle now (sparkle on, outline off)?
function TW.SparklesShowing()
    if getCVar(SPARKLE) ~= "1" then return false end
    for _, k in ipairs(OUTLINES) do
        local v = getCVar(k)
        if v ~= nil and v ~= "0" then return false end
    end
    return true
end

--- At login, on a settings change and after a graphics change: the
--- sparkle on while the setting is, your outline back once it's off.
function TW.ApplySparkles()
    local db = ForeverForgeDB
    if type(db) ~= "table" then return end
    local want = opt("lootSparkles", false)
    if not want and not db.sparkleBefore then return end
    if not TW.SparklesSupported() then
        if want and F.Errors and F.Errors.Note then
            F.Errors.Note("ForeverForge", "Loot sparkles: this game client has no loot sparkle setting")
        end
        return
    end
    if call(InCombatLockdown) then sparkleWait = true return end
    sparkleWait = false
    applyingSparkles = true
    if want then
        -- What to put back later: your outline settings before the first change.
        if type(db.sparkleBefore) ~= "table" then
            db.sparkleBefore = {}
            for _, k in ipairs(OUTLINES) do db.sparkleBefore[k] = getCVar(k) end
        end
        if getCVar(SPARKLE) ~= "1" then setCVar(SPARKLE, 1) end
        for _, k in ipairs(OUTLINES) do
            local v = getCVar(k)
            if v ~= nil and v ~= "0" then setCVar(k, 0) end
        end
    else
        setCVar(SPARKLE, 0)
        for _, k in ipairs(OUTLINES) do
            local v = db.sparkleBefore[k]
            if v ~= nil then setCVar(k, v) end
        end
        db.sparkleBefore = nil
        F.Print("loot sparkles off - your outline setting is back. The sparkle goes away after you restart the game (a /reload isn't enough).")
    end
    applyingSparkles = false
end

--- A CVar changed (a graphics preset, Blizzard's Outline Mode): check
--- again a second later, once.
function TW.OnSparkleCVar()
    if applyingSparkles or sparkleQueued or not opt("lootSparkles", false) then return end
    sparkleQueued = true
    C_Timer.After(1, function()
        sparkleQueued = false
        if opt("lootSparkles", false) and not TW.SparklesShowing() then TW.ApplySparkles() end
    end)
end

---------------------------------------------------------------- Quest levels

--- Put "[12] " in front of the title in a quest button's text, inside
--- any color code around it.
local function withLevel(button, title, level)
    level = tonumber(level)
    if not (button and title and title ~= "" and level and level > 0) then return false end
    local text = button:GetText()
    if not text then return false end
    local tag = "[" .. level .. "] "
    if string.find(text, tag .. title, 1, true) then return false end
    local i = string.find(text, title, 1, true)
    if not i then return false end
    button:SetText(string.sub(text, 1, i - 1) .. tag .. string.sub(text, i))
    return true
end

-- Gossip (Mainline, C_GossipInfo): each quest button's Setup(questInfo)
-- writes its title, and questInfo carries questLevel. Hooking the mixins
-- covers every button made from them after login - the scroll list's own
-- buttons and the hidden ones it measures heights with, so a longer title
-- still gets the right row height.
local function hookGossip()
    for _, mixin in ipairs({ GossipAvailableQuestButtonMixin, GossipActiveQuestButtonMixin }) do
        if type(mixin) == "table" and type(mixin.Setup) == "function" then
            hooksecurefunc(mixin, "Setup", function(button, info)
                if type(info) ~= "table" or not opt("questLevels", false) then return end
                local ok, changed = pcall(withLevel, button, info.title, info.questLevel)
                if ok and changed and button.Resize then pcall(button.Resize, button) end
            end)
        end
    end
end

-- A quest log entry's level, for an active quest the greeting can't give.
local function questLogLevel(questID)
    local Q = C_QuestLog
    if not (questID and Q and Q.GetLogIndexForQuestID and Q.GetInfo) then return nil end
    local index = call(Q.GetLogIndexForQuestID, questID)
    local info = index and call(Q.GetInfo, index)
    return info and info.level
end

-- The quest greeting (an NPC with several quests and no gossip) still
-- uses the index globals; its buttons are written in its OnShow.
local function levelGreeting(panel)
    if not opt("questLevels", false) or not panel.titleButtonPool then return end
    for k, v in panel.titleButtonPool:EnumerateActive() do
        local b = type(k) == "table" and k or v
        local i = b:GetID()
        local title, level
        if b.isActive == 1 then
            title = call(GetActiveTitle, i)
            level = call(GetActiveLevel, i) or questLogLevel(call(GetActiveQuestID, i))
        else
            title = call(GetAvailableTitle, i)
            level = call(GetAvailableLevel, i)
        end
        if withLevel(b, title, level) and b.Icon then
            b:SetHeight(math.max(b:GetTextHeight() + 2, b.Icon:GetHeight()))
        end
    end
end

-- Hooked on the function, not the panel's OnShow: on QUEST_LOG_UPDATE the
-- game calls QuestFrameGreetingPanel_OnShow directly to redraw the titles,
-- which an OnShow hook never sees (the levels vanished again).
local function hookGreeting()
    if type(QuestFrameGreetingPanel_OnShow) == "function" then
        hooksecurefunc("QuestFrameGreetingPanel_OnShow", function(self)
            pcall(levelGreeting, self or QuestFrameGreetingPanel)
        end)
    elseif QuestFrameGreetingPanel and type(QuestFrameGreetingPanel.HookScript) == "function" then
        QuestFrameGreetingPanel:HookScript("OnShow", function(self) pcall(levelGreeting, self) end)
    end
end

---------------------------------------------------------------- Events

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "DUEL_REQUESTED",
    "DUEL_TO_THE_DEATH_REQUESTED", "RESURRECT_REQUEST", "CONFIRM_SUMMON", "CVAR_UPDATE")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_LOGIN" then
        -- The quest level hooks go in either way and check the setting
        -- each time, so turning it on later works at once.
        pcall(hookGossip)
        pcall(hookGreeting)
        TW.ApplyErrors()
        TW.ApplyCamera()
        pcall(TW.ApplySparkles)
        F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
            if moduleKey ~= "core" and moduleKey ~= nil then return end
            if path == nil or string.find(path, "^tweaks%.") or path == "general.coreExtras" then
                TW.ApplyErrors()
                TW.ApplyCamera()
                pcall(TW.ApplySparkles)
            end
        end)
    elseif event == "DUEL_REQUESTED" or event == "DUEL_TO_THE_DEATH_REQUESTED" then
        onDuel(event, arg1)
    elseif event == "RESURRECT_REQUEST" then
        onResurrect(arg1)
    elseif event == "CONFIRM_SUMMON" then
        onSummon()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if summonWaiting then C_Timer.After(1, acceptSummon) end
        if sparkleWait then C_Timer.After(1, function() pcall(TW.ApplySparkles) end) end
    elseif event == "CVAR_UPDATE" then
        if arg1 == CAMERA then TW.OnCameraCVar() end
        TW.OnSparkleCVar()
    end
end)
