--[[---------------------------------------------------------------------------
    ForeverForge - Core/Narrator.lua

    NPCs read their words aloud: gossip, quest text (the offer, progress and
    reward pages), quest greetings, and books and letters - in the game's
    own text-to-speech voices (Windows' voices on PC). A male NPC gets the
    voice you pick for men, a female NPC the one for women.

    The game has no "read quest text" option of its own (only chat), so this
    calls C_VoiceChat.SpeakText directly. Speech stops when the window
    closes, and a new page interrupts the last one.

    With Forever Voiceover installed (a separate addon with recorded race
    and gender voices), lines it has a recording for are left to it.

    Settings: core "narrate.*" (Automations page, NPCS).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge

local N = {}
F.Narrator = N

local function store() return F.Config and F.Config:GetStore("core") end
local function get(path, fallback)
    local s = store()
    if not s then return fallback end
    return s:Get(path, fallback)
end

--- The game's voices: { { voiceID, name }, ... } (empty when there's no TTS).
function N.Voices()
    local out = {}
    local V = C_VoiceChat
    if V and V.GetTtsVoices then
        local ok, list = pcall(V.GetTtsVoices)
        if ok and type(list) == "table" then
            for _, v in ipairs(list) do
                if v.voiceID then out[#out + 1] = { v.voiceID, v.name or ("Voice " .. v.voiceID) } end
            end
        end
    end
    return out
end

--- Settings dropdown values: "Game default" plus every voice.
function N.VoiceValues()
    local values = { { -1, "Game default" } }
    for _, v in ipairs(N.Voices()) do values[#values + 1] = v end
    return values
end

-- The game's own TTS voice choice (Options > Accessibility > Text to Speech).
local function gameVoice(alternate)
    if C_TTSSettings and C_TTSSettings.GetVoiceOptionID and Enum and Enum.TtsVoiceType then
        local ok, id = pcall(C_TTSSettings.GetVoiceOptionID,
            alternate and Enum.TtsVoiceType.Alternate or Enum.TtsVoiceType.Standard)
        if ok and id then return id end
    end
    local list = N.Voices()
    if #list == 0 then return nil end
    return list[alternate and math.min(2, #list) or 1][1]
end

local function voiceFor(unit)
    -- UnitSex: 2 = male, 3 = female, 1 = unknown.
    local sex = UnitSex and UnitSex(unit or "npc") or 1
    local female = sex == 3
    local id = tonumber(get(female and "narrate.femaleVoice" or "narrate.maleVoice", -1)) or -1
    if id >= 0 then return id end
    return gameVoice(female)
end

--- Text as it would be heard: no colour codes, links, icons or line breaks.
function N.Clean(text)
    if type(text) ~= "string" then return "" end
    if issecretvalue and issecretvalue(text) then return "" end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("|H.-|h(.-)|h", "%1")
    text = text:gsub("|T.-|t", ""):gsub("|A.-|a", "")
    text = text:gsub("|n", " "):gsub("[\r\n]+", " ")
    text = text:gsub("%s%s+", " ")
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

function N.Stop()
    if C_VoiceChat and C_VoiceChat.StopSpeakingText then pcall(C_VoiceChat.StopSpeakingText) end
end

--- Read text aloud in the NPC's voice. Returns true when it spoke.
function N.Speak(text, unit)
    if not get("narrate.enabled", false) then return false end
    text = N.Clean(text)
    if text == "" or not (C_VoiceChat and C_VoiceChat.SpeakText) then return false end
    local voice = voiceFor(unit)
    if not voice then return false end
    local rate = tonumber(get("narrate.rate", 0)) or 0          -- -10 .. 10
    local volume = tonumber(get("narrate.volume", 100)) or 100  -- 0 .. 100
    N.Stop()
    -- This client: (voiceID, text, rate, volume, overlap). Older clients had
    -- a destination argument after the text.
    local ok = pcall(C_VoiceChat.SpeakText, voice, text, rate, volume, false)
    if not ok then
        local dest = Enum and Enum.VoiceTtsDestination and Enum.VoiceTtsDestination.LocalPlayback or 1
        ok = pcall(C_VoiceChat.SpeakText, voice, text, dest, rate, volume)
    end
    return ok
end

--- The TEST VOICES button: a line in each voice.
function N.Test()
    if not (C_VoiceChat and C_VoiceChat.SpeakText) then
        F.Print("this game client has no text-to-speech.")
        return
    end
    local function say(female, text)
        local id = tonumber(get(female and "narrate.femaleVoice" or "narrate.maleVoice", -1)) or -1
        if id < 0 then id = gameVoice(female) end
        if not id then return end
        local rate = tonumber(get("narrate.rate", 0)) or 0
        local volume = tonumber(get("narrate.volume", 100)) or 100
        if not pcall(C_VoiceChat.SpeakText, id, text, rate, volume, true) then
            local dest = Enum and Enum.VoiceTtsDestination and Enum.VoiceTtsDestination.LocalPlayback or 1
            pcall(C_VoiceChat.SpeakText, id, text, dest, rate, volume)
        end
    end
    N.Stop()
    say(false, "Greetings, traveler. This is the voice for men.")
    C_Timer.After(3.5, function() say(true, "Well met! And this is the voice for women.") end)
end

------------------------------------------------------------------ Pages

-- Title, text and objectives as sentences: a full stop only where one is
-- missing (the voice pauses on it).
local function join(...)
    local out = ""
    for i = 1, select("#", ...) do
        local s = select(i, ...)
        if type(s) == "string" and s ~= "" then
            if out ~= "" then
                out = out .. (out:match("[%.!%?]%s*$") and " " or ". ")
            end
            out = out .. s
        end
    end
    return out
end

local function call(fn)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn)
    return ok and v or nil
end

------------------------------------------------------- Forever Voiceover

-- Forever Voiceover (ForeverVO, a separate addon) plays real recordings -
-- a voice per race and gender - for quests and gossip. With it installed,
-- a line it has a recording for is left to it; we speak the rest (and
-- books). It exports ForeverVO.Queue (IsPlaying, and an OnPlay callback).
local function fvo()
    local v = rawget(_G, "ForeverVO")
    if type(v) == "table" and type(v.Queue) == "table" then return v end
end
N.ForeverVO = fvo

local function recordingPlaying()
    local v = fvo()
    if not (v and v.Queue.IsPlaying) then return false end
    local ok, playing = pcall(v.Queue.IsPlaying, v.Queue)
    return ok and playing and true or false
end
N.RecordingPlaying = recordingPlaying

local function preferRecordings()
    return fvo() ~= nil and get("narrate.preferRecordings", true)
end

local hooked
local function hookForeverVO()
    local v = fvo()
    if hooked or not (v and v.Queue.RegisterCallback) then return end
    hooked = true
    -- A recording starting while we talk: ours stops.
    pcall(v.Queue.RegisterCallback, v.Queue, "OnPlay", function()
        if preferRecordings() then N.Stop() end
    end, N)
end

------------------------------------------------------------------ Events

local closedAt = 0      -- the last time an NPC or book window closed

-- Speak a page's text: at once, or - with Forever Voiceover - a moment
-- later, only if it didn't start a recording for it.
local function sayPage(text, unit, recordable)
    if not (recordable and preferRecordings()) then
        N.Speak(text, unit)
        return
    end
    local asked = GetTime()
    C_Timer.After(0.35, function()
        if closedAt >= asked or recordingPlaying() then return end
        N.Speak(text, unit)
    end)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "GOSSIP_SHOW", "GOSSIP_CLOSED", "QUEST_GREETING", "QUEST_DETAIL",
    "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_FINISHED", "ITEM_TEXT_READY", "ITEM_TEXT_CLOSED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then hookForeverVO() return end
    if not get("narrate.enabled", false) then return end
    if event == "GOSSIP_CLOSED" or event == "QUEST_FINISHED" or event == "ITEM_TEXT_CLOSED" then
        closedAt = GetTime()
        if not get("narrate.keepTalking", false) then N.Stop() end
        return
    end
    if event == "GOSSIP_SHOW" then
        if get("narrate.gossip", true) then
            sayPage(call(C_GossipInfo and C_GossipInfo.GetText), "npc", true)
        end
    elseif event == "QUEST_GREETING" then
        if get("narrate.gossip", true) then sayPage(call(GetGreetingText), "npc", true) end
    elseif event == "QUEST_DETAIL" then
        if get("narrate.quests", true) then
            sayPage(join(call(GetTitleText), call(GetQuestText), call(GetObjectiveText)), "npc", true)
        end
    elseif event == "QUEST_PROGRESS" then
        if get("narrate.quests", true) then sayPage(call(GetProgressText), "npc", true) end
    elseif event == "QUEST_COMPLETE" then
        if get("narrate.quests", true) then sayPage(call(GetRewardText), "npc", true) end
    elseif event == "ITEM_TEXT_READY" then
        if get("narrate.books", true) then
            -- A book has no speaker: the voice picked for men (or the game's).
            sayPage(call(ItemTextGetText), "player-none", false)
        end
    end
end)
