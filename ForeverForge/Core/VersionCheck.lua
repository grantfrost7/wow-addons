--[[---------------------------------------------------------------------------
    ForeverForge - Core/VersionCheck.lua

    Addons cannot make network requests, so there is no way to ask a server
    what the latest version is. What we can do is what DBM and BigWigs do:
    broadcast our version over the hidden addon channel and listen for anyone
    running something newer.

    Consequences worth knowing: a player who never groups may never learn an
    update exists, and we learn that something newer exists without learning
    what changed. It is a hint, not an update mechanism - CurseForge remains
    the thing that actually updates people.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local VC = {}
F.VersionCheck = VC

local PREFIX = "ForeverForge"
local newest = {}        -- moduleKey -> highest version string seen
local lastBroadcast = 0
local MIN_INTERVAL = 30  -- seconds between outgoing broadcasts

------------------------------------------------------------------------ Public

--- The newest version seen for a module, or nil if nobody has reported one
--- higher than ours.
function VC:NewerThanMine(moduleKey, mine)
    local seen = newest[moduleKey]
    if not seen or not mine then return nil end
    if F.CompareVersions(seen, mine) > 0 then return seen end
    return nil
end

function VC:Newest(moduleKey) return newest[moduleKey] end

------------------------------------------------------------------- Wire format

-- "V:core=1.2.0,bags=0.4.1"
local function buildPayload()
    local parts = {}
    for key, info in F.Registry:Iterate() do
        parts[#parts + 1] = key .. "=" .. tostring(info.version)
    end
    if #parts == 0 then return nil end
    return "V:" .. table.concat(parts, ",")
end

local function record(moduleKey, version)
    if not version or version == "" then return end
    local current = newest[moduleKey]
    if not current or F.CompareVersions(version, current) > 0 then
        newest[moduleKey] = version
        local info = F.Registry:Get(moduleKey)
        if info and F.CompareVersions(version, info.version) > 0 then
            F.Registry:Broadcast("FG_NEWER_VERSION", moduleKey, version, info.version)
        end
    end
end

local function parsePayload(text)
    if type(text) ~= "string" then return end
    local body = text:match("^V:(.+)$")
    if not body then return end
    for pair in string.gmatch(body, "[^,]+") do
        local key, version = pair:match("^(%w+)=([%d%.]+)$")
        if key and version then record(key, version) end
    end
end

--------------------------------------------------------------------- Broadcast

local function channelsToTry()
    local out = {}
    if IsInRaid and IsInRaid() then
        out[#out + 1] = "RAID"
    elseif IsInGroup and IsInGroup() then
        out[#out + 1] = "PARTY"
    end
    if IsInGuild and IsInGuild() then out[#out + 1] = "GUILD" end
    return out
end

-- The alt-aware 2.0 build in development (2026-10-11): it must not tell
-- players on 1.x that a "newer version" exists before 2.0 is out. Released
-- 2026-10-14, so false. Set it to true again only for a test-only build.
VC.PRERELEASE = false

function VC:Broadcast(force)
    if VC.PRERELEASE then return end
    local now = GetTime and GetTime() or 0
    if not force and (now - lastBroadcast) < MIN_INTERVAL then return end

    local payload = buildPayload()
    if not payload then return end

    local api = F.API
    if not api.SendAddonMessage then return end

    for _, channel in ipairs(channelsToTry()) do
        pcall(api.SendAddonMessage, PREFIX, payload, channel)
    end
    lastBroadcast = now
end

------------------------------------------------------------------------ Events

local frame = CreateFrame("Frame")

function VC:Enable()
    if F.API.RegisterAddonMessagePrefix then
        pcall(F.API.RegisterAddonMessagePrefix, PREFIX)
    end

    F.RegisterEvents(frame,
        "CHAT_MSG_ADDON",
        "PLAYER_ENTERING_WORLD",
        "GROUP_ROSTER_UPDATE",
        IsInGuild and "GUILD_ROSTER_UPDATE" or nil)

    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_ADDON" then
            local prefix, message, _, sender = ...
            if prefix ~= PREFIX then return end
            local me = UnitName("player")
            if sender and me and sender:match("^" .. me) then return end
            parsePayload(message)
        else
            -- Stagger so a zone-in does not fire every addon at once.
            if C_Timer and C_Timer.After then
                C_Timer.After(8, function() VC:Broadcast() end)
            else
                VC:Broadcast()
            end
        end
    end)
end
