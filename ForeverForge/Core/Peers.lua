--[[---------------------------------------------------------------------------
    ForeverForge - Core/Peers.lua

    Who else uses ForeverForge (Krowe's idea, 10-04: "bad luck finding
    groups - I'd like to know who has our addons").

    Addons can't look anyone up, so we ask: one hidden addon whisper ("do
    you run ForeverForge?") to someone you hover over or whose LFG Bulletin
    Board post you see, at most once in half an hour, one a second. Their
    core answers by itself, as their "Let other players see" setting says:

        That I use ForeverForge (default)   "H!"
        Which ForeverForge addons I use     "H!core=1.30.0,bags=0.21.0,..."
        Nothing                             no answer, and we don't ask

    Changing the setting tells the players we know at once (the new
    answer, or "H-": forget me) - no restart, no waiting for them to ask.

    The question carries the asker's own setting ("H?u" / "H?a"; nothing
    is never asked), so the one asked learns about the asker too. Nothing
    is ever typed in chat; a question to someone who just logged off would
    print "No player named ...", which is filtered out.

        F.Peers.Get(name)          -> { modules = {key = version} or nil, at } or nil
        F.Peers.Ask(name)          ask them (if allowed and not asked lately)
        F.Peers.Showing()          the "Show who uses ForeverForge" setting
        F.Peers.AddTooltipLines(tip, name)   the logo in the corner; their
                                   addons (core left out) while Ctrl is held
    FG_PEER (name key) is broadcast on the registry when an answer arrives.

    Players are also asked in the background as they come into view (you
    target them, their nameplate shows, they join your group), behind any
    hover, so the logo is usually ready by the first hover. Never the other
    faction - a hidden whisper can't reach it.

    Older cores (before 1.30.0) never answer the question, but they do
    announce their version to their group and guild (VersionCheck "V:").
    Those get the logo too (Walord, 10-06), marked oldCore - and only
    those: a 1.30.0+ core announces itself the same way whatever its
    sharing setting, so for it the question (and its answer) decides.

    Privacy (alt-aware 2.0, plan GAP-42): nothing about your other
    characters ever travels here - no F.Alts call, no ForeverForgeAltsDB
    read. Alt data goes only to your own linked accounts, over Core/
    Accounts.lua's signed whispers. Keep it that way when changing this file.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
if not F then return end

local P = {}
F.Peers = P

local PREFIX = "ForeverForge"   -- shared with VersionCheck ("V:" messages)
local ASK_AGAIN = 30 * 60       -- seconds before asking the same player again
local RETRY_UNANSWERED = 5 * 60 -- ...or 5 minutes when they never answered (logged in late, updated)
local GAP = 1.0                 -- seconds between our addon whispers
local QUEUE_MAX = 20

local known = {}    -- key -> { modules, at }
local asked = {}    -- key -> time asked
local pinged = {}   -- key -> GetTime() of our last whisper (offline filter)
local queue, sending = {}, false
P.known = known

local function store() return F.Config and F.Config:GetStore("core") end
local function setting(key, default)
    local s = store()
    if not s then return default end
    local v = s:Get(key, default)
    if v == nil then return default end
    return v
end

local function share() return setting("peers.share", "user") end
function P.Showing() return setting("peers.show", true) and true or false end

--- A name as a lookup key: realm dropped, lower case ("First Surname" keeps
--- its surname - first names alone aren't unique on Forever).
local function keyOf(name)
    if type(name) ~= "string" or name == "" then return nil end
    local short = name:gsub("%-.*$", "")
    short = short:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
    if short == "" then return nil end
    return string.lower(short)
end
P.KeyOf = keyOf

--- A unit's whole name. On Forever UnitName gives first name and SURNAME
--- (not a realm), and first names repeat - so always both, joined the
--- game's way (NameUtil, Blizzard_FrameXMLUtil/Camelot).
-- This client can hide a unit's identity from addons ("secret" values):
-- comparing one is an error, so each is checked first.
local function secret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

local function unitFullName(unit)
    if not unit or secret(unit) then return nil end
    if NameUtil then
        for _, fn in ipairs({ NameUtil.GetUnmodifiedUnitFullName, NameUtil.FormatUnitNameForDisplay }) do
            if type(fn) == "function" then
                local ok, n = pcall(fn, unit)
                if ok and type(n) == "string" and not secret(n) and n ~= "" then return n end
            end
        end
    end
    if GetUnitName then
        local ok, n = pcall(GetUnitName, unit, true)
        if ok and type(n) == "string" and not secret(n) and n ~= "" then return n end
    end
    if not UnitName then return nil end
    local ok, n = pcall(UnitName, unit)
    if ok and type(n) == "string" and not secret(n) and n ~= "" then return n end
    return nil
end
P.UnitFullName = unitFullName

local function isMe(key)
    return key ~= nil and key == keyOf(unitFullName("player"))
end

function P.Get(name)
    return known[keyOf(name) or ""]
end

--- When we last asked them (time()), for /forge peers.
function P.AskedAt(name)
    return asked[keyOf(name) or ""]
end

--------------------------------------------------------------- Sending

-- What happened lately, for /forge peers (the last 30 steps).
local log = {}
P.log = log
local function trace(text)
    log[#log + 1] = date("%H:%M:%S") .. "  " .. text
    if #log > 30 then table.remove(log, 1) end
end
P.Trace = trace

local function send(text, target)
    local api = F.API or {}
    local fn = api.SendAddonMessage or (C_ChatInfo and C_ChatInfo.SendAddonMessage)
    if not fn then trace("can't send: no SendAddonMessage") return end
    local k = keyOf(target)
    if k then pinged[k] = GetTime() end
    local ok, res = pcall(fn, PREFIX, text, "WHISPER", target)
    trace("sent " .. text:sub(1, 12) .. " to [" .. tostring(target) .. "] -> " .. (ok and tostring(res) or ("error " .. tostring(res))))
    -- Held back by the game's message limit: try again next. Refused
    -- outright: that player may be asked again later.
    local R = (Enum and Enum.SendAddonMessageResult) or {}
    if ok and (res == (R.AddonMessageThrottle or 3) or res == (R.ChannelThrottle or 8)
        or res == (R.AddOnMessageLockdown or 11)) then
        table.insert(queue, 1, { text = text, target = target, question = text:sub(1, 2) == "H?" })
    elseif text:sub(1, 2) == "H?" and not (ok and (res == nil or res == true or res == (R.Success or 0))) then
        asked[k or ""] = nil
    end
end

local function pump()
    if sending then return end
    local item = table.remove(queue, 1)
    if not item then return end
    sending = true
    send(item.text, item.target)
    C_Timer.After(GAP, function()
        sending = false
        pump()
    end)
end

--- `front`: next out. Questions from hovering go first, newest first -
--- in a crowd (Stormwind) the player you're looking at isn't stuck behind
--- the twenty you brushed past (Walord, 10-06). Full: the oldest waiting
--- question goes, and that player can be asked again later.
local function enqueue(text, target, front)
    local item = { text = text, target = target, question = text:sub(1, 2) == "H?", later = not front }
    if front then table.insert(queue, 1, item) else queue[#queue + 1] = item end
    if #queue > QUEUE_MAX then
        -- The oldest background question first (a nameplate from a while
        -- ago - they've likely walked on), else the last question waiting.
        local drop
        for i = 1, #queue do
            if queue[i].question and queue[i].later then drop = i break end
        end
        if not drop then
            drop = #queue
            while drop > 1 and not queue[drop].question do drop = drop - 1 end
        end
        local dropped = table.remove(queue, drop)
        if dropped.question then asked[keyOf(dropped.target) or ""] = nil end
    end
    pump()
end
P.QueueSize = function() return #queue end

--- Our answer: just "H!", or "H!" and every module with its version.
local function answer()
    if share() ~= "all" then return "H!" end
    local parts = {}
    for key, info in F.Registry:Iterate() do
        parts[#parts + 1] = key .. "=" .. tostring(info.version)
    end
    table.sort(parts)
    local text = "H!" .. table.concat(parts, ",")
    if #text > 250 then text = text:sub(1, 250):gsub(",[^,]*$", "") end
    return text
end

--- Ask a player whether they run ForeverForge. `name` as the game gives
--- it (whisperable). Quietly does nothing when sharing is off, for
--- yourself, or when they were asked (or answered) lately - unless
--- `force` (/forge peers ask / target: asked now, whatever the timer).
--- `later`: a background ask (see P.AskUnit) - it waits behind hovers.
function P.Ask(name, force, later)
    local key = keyOf(name)
    if not key or isMe(key) or share() == "none" or not P.Showing() then return end
    local now = time()
    if not force then
        if asked[key] and now - asked[key] < (known[key] and ASK_AGAIN or RETRY_UNANSWERED) then return end
        if known[key] and now - (known[key].at or 0) < ASK_AGAIN then return end
    end
    asked[key] = now
    P.askedCount = (P.askedCount or 0) + 1
    enqueue(share() == "all" and "H?a" or "H?u", name, not later)
end

--- A player unit we can ask: another player of our own faction (a hidden
--- whisper can't reach the other one).
local function askable(unit)
    if not unit or secret(unit) or not (UnitExists and UnitExists(unit)) then return false end
    local okP, isPlayer = pcall(UnitIsPlayer, unit)
    if not okP or secret(isPlayer) or not isPlayer then return false end
    local okM, me = pcall(UnitIsUnit, unit, "player")
    if not okM or secret(me) or me then return false end
    if UnitFactionGroup then
        local ok1, theirs = pcall(UnitFactionGroup, unit)
        local ok2, mine = pcall(UnitFactionGroup, "player")
        if ok1 and ok2 and theirs and mine and theirs ~= mine then return false end
    end
    return true
end
P.Askable = askable

--- Ask a player as they come into view - targeted, their nameplate shows,
--- they join your group - so the logo is usually there by the first hover
--- (Walord, 10-06: background asking is fine). Behind any hover in line.
function P.AskUnit(unit)
    if not P.Showing() or share() == "none" or not askable(unit) then return end
    local name = unitFullName(unit)
    if name then P.Ask(name, false, true) end
end

--------------------------------------------------------------- Receiving

local function parseModules(body)
    if not body or body == "" then return nil end
    local mods = {}
    for pair in string.gmatch(body, "[^,]+") do
        local k, v = pair:match("^(%w+)=([%w%.%-]+)$")
        if k then mods[k] = v end
    end
    return next(mods) and mods or nil
end

--- `replace`: an answer - its list (or none) replaces what we had, so a
--- list they stopped sharing goes. A question only says they use it.
local function remember(key, modules, sender, replace)
    local e = known[key] or {}
    e.at = time()
    e.name = sender or e.name   -- whisperable, for telling them of a change
    if replace then e.modules = modules elseif modules then e.modules = modules end
    known[key] = e
    F.Registry:Broadcast("FG_PEER", key)
    -- A tooltip open on them gets the logo now. RefreshData rebuilds it from
    -- the game's own hover info (our post-call runs again); SetUnit from
    -- here would make it an addon's tooltip, which the game then doesn't
    -- hide when the mouse leaves.
    if GameTooltip and GameTooltip:IsShown() and GameTooltip.GetUnit then
        local ok, _, unit = pcall(GameTooltip.GetUnit, GameTooltip)
        if ok and unit and not secret(unit) and keyOf(unitFullName(unit)) == key then
            if GameTooltip.RefreshData then
                pcall(GameTooltip.RefreshData, GameTooltip)
            else
                pcall(GameTooltip.SetUnit, GameTooltip, unit)
            end
        end
    end
end

function P.OnMessage(message, sender)
    if type(message) ~= "string" or message:sub(1, 1) ~= "H" then return end
    local key = keyOf(sender)
    if not key or isMe(key) then return end
    local kind = message:sub(2, 2)
    if kind == "?" then
        -- They asked: they run it, and said so ("u" / "a").
        remember(key, nil, sender, false)
        if share() ~= "none" then enqueue(answer(), sender, true) end
    elseif kind == "!" then
        remember(key, parseModules(message:sub(3)), sender, true)
    elseif kind == "-" then
        -- They switched sharing off: forget them.
        known[key] = nil
        F.Registry:Broadcast("FG_PEER", key)
    end
end

--- A version announcement (VersionCheck's "V:core=1.29.1,bags=...") heard
--- from someone in your group or guild. A core older than 1.30.0 can't
--- answer our question, so this is how we know it: the logo, no addon
--- list. A newer core answers for itself (as its setting says) - an entry
--- we only had from its old announcements is dropped, and it is asked.
local NEEDS_ASKING = "1.30.0"
function P.OnVersion(message, sender)
    local key = keyOf(sender)
    if not key or isMe(key) or type(message) ~= "string" then return end
    local core = message:match("^V:.-core=([%d%.]+)")
    if not core or not F.CompareVersions then return end
    local e = known[key]
    if F.CompareVersions(core, NEEDS_ASKING) >= 0 then
        if e and e.oldCore then
            known[key] = nil
            F.Registry:Broadcast("FG_PEER", key)
        end
        return
    end
    if e and not e.oldCore then return end   -- it answered us: that wins
    e = e or {}
    e.at, e.name, e.oldCore, e.modules = time(), sender, core, nil
    known[key] = e
    trace("older core " .. core .. " from [" .. tostring(sender) .. "]")
    F.Registry:Broadcast("FG_PEER", key)
end

--- "Let other players see" changed: tell the ForeverForge players we
--- already know right away (the latest 20), instead of them keeping the
--- old answer until they ask again (Walord, 10-04: sharing all addons only
--- showed after a restart). "Nothing" asks them to forget us.
function P.ShareChanged()
    local list = {}
    for _, e in pairs(known) do
        -- An older core can't read it.
        if e.name and not e.oldCore then list[#list + 1] = e end
    end
    table.sort(list, function(a, b) return (a.at or 0) > (b.at or 0) end)
    local text = share() == "none" and "H-" or answer()
    for i = 1, math.min(#list, QUEUE_MAX) do enqueue(text, list[i].name) end
    trace("sharing changed to " .. tostring(share()) .. ": told " .. math.min(#list, QUEUE_MAX) .. " player(s)")
end

--------------------------------------------------------------- Tooltips

--- The ForeverForge logo as an inline texture, to mark a name.
function P.Mark(size)
    size = size or 12
    return "|TInterface\\AddOns\\ForeverForge\\Media\\Textures\\Logo:" .. size .. ":" .. size .. "|t"
end

local NAMES = {
    core = "ForeverForge", auction = "Auction", bags = "Bags", skills = "Skill Tracker",
    infopanels = "Custom Info Panels", ui = "UI", training = "Training", macros = "Macros",
    lfg = "LFG Bulletin Board", mmt = "Mass Mail & Trade", fonts = "Fonts", sounds = "Sounds",
}

local function moduleName(key)
    local info = F.Registry and F.Registry:Get(key)
    return (info and info.name) or NAMES[key] or key
end

local TEAL = { 0.31, 0.84, 0.82 }
local DIM = { 0.53, 0.65, 0.71 }

-- The logo in the tooltip's top-right corner, bigger than the text
-- (Walord, 10-04: "there is always room in the top right corner"). If
-- the name line would run under it, the tooltip is made wide enough.
local LOGO_FILE = "Interface\\AddOns\\ForeverForge\\Media\\Textures\\Logo"
local LOGO_SIZE, LOGO_INSET = 22, 4
local LINES_BESIDE = 2   -- the logo's height reaches into the second line

local function hideCorner(tip)
    local t = tip.fgPeerLogo
    if t then t:Hide() end
    if tip.fgPeerMinWidth and tip.SetMinimumWidth then
        -- Back to what other code last set (ForeverForge UI: its own).
        tip.fgPeerSetting = true
        pcall(tip.SetMinimumWidth, tip, tip.fgMinWidthSeen or 0)
        tip.fgPeerSetting = nil
        tip.fgPeerMinWidth = nil
    end
end

local function cornerLogo(tip)
    if type(tip.GetFrameLevel) ~= "function" then return false end
    local t = tip.fgPeerLogo
    if not t then
        -- Its own little frame above the tooltip: a texture on the tooltip
        -- itself sits under the tooltip's background and skin frames, and
        -- didn't show in game (10-04).
        t = CreateFrame("Frame", nil, tip)
        t:SetSize(LOGO_SIZE, LOGO_SIZE)
        t:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -LOGO_INSET, -LOGO_INSET)
        t:SetFrameLevel((tip:GetFrameLevel() or 0) + 20)
        t:EnableMouse(false)
        local tex = t:CreateTexture(nil, "OVERLAY")
        tex:SetAllPoints(t)
        tex:SetTexture(LOGO_FILE)
        t.tex = tex
        tip.fgPeerLogo = t
        if tip.HookScript then
            pcall(tip.HookScript, tip, "OnTooltipCleared", hideCorner)
            pcall(tip.HookScript, tip, "OnHide", hideCorner)
        end
    end
    t:Show()
    -- No text may run under it: the lines beside it (the name and the one
    -- below, which the logo reaches) and any right-hand text on them, plus
    -- the logo - the box widens to fit (Walord: some tooltips do reach the
    -- right edge).
    local name = tip.GetName and tip:GetName()
    local ok, w = pcall(function()
        if not name then return nil end
        local widest
        for i = 1, LINES_BESIDE do
            local left, right = _G[name .. "TextLeft" .. i], _G[name .. "TextRight" .. i]
            local lw = (left and left:IsShown() and (left:GetText() or "") ~= "") and left:GetStringWidth() or 0
            local rw = (right and right:IsShown() and (right:GetText() or "") ~= "") and (right:GetStringWidth() + 20) or 0
            local line = lw + rw
            if line > 0 and (not widest or line > widest) then widest = line end
        end
        return widest
    end)
    if ok and type(w) == "number" and tip.SetMinimumWidth and not tip.fgPeerMinWidth then
        -- text starts 10 in; then a 6 gap, the logo and its inset.
        local need = math.ceil(10 + w + 6 + LOGO_SIZE + LOGO_INSET)
        -- Only ever wider than what other code asked for (the UI's 180).
        if need > (tip.fgMinWidthSeen or 0) then
            tip.fgPeerSetting = true
            pcall(tip.SetMinimumWidth, tip, need)
            tip.fgPeerSetting = nil
            tip.fgPeerMinWidth = need
        end
    end
    return true
end
P.CornerLogo = cornerLogo

--- A player we know uses ForeverForge: the logo in the tooltip's corner
--- (Walord, 10-04: the icon, not a line of text), and while Ctrl is held
--- the ForeverForge addons they use - the core left out, everyone who can
--- answer has it.
function P.AddTooltipLines(tip, name)
    if not (tip and tip.AddLine) or not P.Showing() then return false end
    local e = P.Get(name)
    if not e then return false end
    if P.lastLogo ~= name then
        P.lastLogo = name
        trace("logo on [" .. tostring(name) .. "] in " .. tostring(tip.GetName and tip:GetName() or "a tooltip"))
    end
    if not cornerLogo(tip) then
        -- A tooltip without named lines: the logo on a line of its own.
        tip:AddLine(P.Mark(14))
    end
    if IsControlKeyDown and IsControlKeyDown() then
        local list = {}
        for k, v in pairs(e.modules or {}) do
            if k ~= "core" then list[#list + 1] = { moduleName(k), v } end
        end
        table.sort(list, function(a, b) return a[1] < b[1] end)
        if e.oldCore then
            tip:AddLine("An older ForeverForge (core " .. e.oldCore .. ")", DIM[1], DIM[2], DIM[3])
        elseif #list > 0 then
            tip:AddLine("ForeverForge addons", TEAL[1], TEAL[2], TEAL[3])
            for _, m in ipairs(list) do
                if tip.AddDoubleLine then
                    tip:AddDoubleLine("  " .. m[1], m[2], DIM[1], DIM[2], DIM[3], 1, 1, 1)
                else
                    tip:AddLine("  " .. m[1] .. "  " .. m[2], DIM[1], DIM[2], DIM[3])
                end
            end
        elseif e.modules then
            tip:AddLine("Just the ForeverForge core", DIM[1], DIM[2], DIM[3])
        else
            tip:AddLine("They share only that they use ForeverForge", DIM[1], DIM[2], DIM[3])
        end
    end
    return true
end

local lastTip   -- the last player traced, so hovering doesn't flood the log

local function onUnitTooltip(tip, data)
    if not P.Showing() or type(tip) ~= "table" then return end
    -- The unit: the tooltip's own, else from the hover data's guid, else the
    -- mouseover (as the UI module does) - never a hidden ("secret") one.
    local unit
    if type(tip.GetUnit) == "function" then
        local ok, _, u = pcall(tip.GetUnit, tip)
        if ok and u and not secret(u) then unit = u end
    end
    if not unit and type(data) == "table" and data.guid and not secret(data.guid) and UnitTokenFromGUID then
        local ok, u = pcall(UnitTokenFromGUID, data.guid)
        if ok and u and not secret(u) then unit = u end
    end
    if not unit and UnitExists and UnitExists("mouseover") then unit = "mouseover" end
    if not unit then return end
    local okP, isPlayer = pcall(UnitIsPlayer, unit)
    if not okP or secret(isPlayer) or not isPlayer then return end
    local okM, me = pcall(UnitIsUnit, unit, "player")
    if okM and not secret(me) and me then return end
    local name = unitFullName(unit)
    if not name then
        trace("tooltip: the game hid this player's name from addons")
        return
    end
    if not P.AddTooltipLines(tip, name) then
        -- The other faction can't be asked.
        if not askable(unit) then return end
        -- Not known yet: ask (the answer adds the line to this tooltip).
        if lastTip ~= name then
            lastTip = name
            local first, second = UnitName(unit)
            trace("tooltip [" .. tostring(name) .. "] (UnitName: " .. tostring(first) .. " / " .. tostring(second) .. ") key [" .. tostring(keyOf(name)) .. "]")
        end
        P.Ask(name)
    end
end

--------------------------------------------------------------- Wiring

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        local reg = (F.API and F.API.RegisterAddonMessagePrefix) or (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix)
        if reg then pcall(reg, PREFIX) end
        F.RegisterEvents(frame, "CHAT_MSG_ADDON", "MODIFIER_STATE_CHANGED",
            "PLAYER_TARGET_CHANGED", "NAME_PLATE_UNIT_ADDED", "GROUP_ROSTER_UPDATE")
        if F.Registry and F.Registry.On then
            F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
                if moduleKey == "core" and path == "peers.share" then pcall(P.ShareChanged) end
            end)
        end
        -- Remember the minimum width other code gives the tooltip, so the
        -- logo's room is only ever added to it.
        if GameTooltip and GameTooltip.SetMinimumWidth and hooksecurefunc then
            hooksecurefunc(GameTooltip, "SetMinimumWidth", function(self, w)
                if not self.fgPeerSetting then self.fgMinWidthSeen = tonumber(w) or 0 end
            end)
        end
        -- A moment after login, so ours runs AFTER every other unit hook:
        -- ForeverForge UI's tooltip style clears the tooltip and builds it
        -- again in its own hook, which took the logo and the Ctrl list with
        -- it (10-04, seen in game).
        if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
            C_Timer.After(1, function()
                TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tip, data)
                    local ok, err = pcall(onUnitTooltip, tip, data)
                    if not ok then trace("tooltip error: " .. tostring(err)) end
                end)
                -- Every hover writes its own "logo on" line in the log.
                if GameTooltip and GameTooltip.HookScript then
                    GameTooltip:HookScript("OnHide", function() P.lastLogo = nil end)
                end
            end)
        end
        -- "No player named X is currently playing." after our own hidden
        -- question to someone who just left: not shown. Up to 30 s later
        -- (the beta's whispers can lag well past 5 s - MacDuff, 10-12),
        -- one message per question, so a whisper of yours to them after
        -- that still gets its answer.
        local fmt = _G.ERR_CHAT_PLAYER_NOT_FOUND_S
        if fmt and ChatFrame_AddMessageEventFilter then
            -- (The game's text has "%s" for the name: matched as "%%s". It was
            -- "%%%%s", which never matched, so these were never hidden.)
            local pattern = "^" .. fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
            ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
                if type(msg) ~= "string" then return false end
                local who = msg:match(pattern)
                local k = who and keyOf(who)
                local at = k and pinged[k]
                local hide = at ~= nil and GetTime() - at < 30
                if hide then
                    pinged[k] = nil
                    trace("not online: [" .. tostring(who) .. "]")
                end
                return hide
            end)
        end
    elseif event == "CHAT_MSG_ADDON" then
        local prefix, message, channel, sender = ...
        if prefix ~= PREFIX then return end
        if type(message) == "string" and message:sub(1, 1) == "H" then
            trace("got " .. message:sub(1, 12) .. " from [" .. tostring(sender) .. "] on " .. tostring(channel))
        end
        if channel == "WHISPER" then
            pcall(P.OnMessage, message, sender)
        elseif type(message) == "string" and message:sub(1, 2) == "V:" then
            pcall(P.OnVersion, message, sender)
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        pcall(P.AskUnit, "target")
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        pcall(P.AskUnit, (...))
    elseif event == "GROUP_ROSTER_UPDATE" then
        local raid = IsInRaid and IsInRaid()
        local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
        for i = 1, math.min(n, 40) do
            pcall(P.AskUnit, raid and ("raid" .. i) or ("party" .. i))
        end
    elseif event == "MODIFIER_STATE_CHANGED" then
        -- Ctrl shows or hides their addon list on an open player tooltip.
        local key = ...
        if (key == "LCTRL" or key == "RCTRL") and GameTooltip and GameTooltip:IsShown() and GameTooltip.GetUnit then
            local ok, _, unit = pcall(GameTooltip.GetUnit, GameTooltip)
            if ok and unit and not secret(unit) and P.Get(unitFullName(unit)) then
                if GameTooltip.RefreshData then
                    pcall(GameTooltip.RefreshData, GameTooltip)
                else
                    pcall(GameTooltip.SetUnit, GameTooltip, unit)
                end
            end
        end
    end
end)
