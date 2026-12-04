--[[---------------------------------------------------------------------------
    ForeverForge - Core/AuctionAlert.lua

    Plays a cash register when one of your auctions sells.

    Forever runs the modern auction house. A sale fires
    AUCTION_HOUSE_SHOW_NOTIFICATION (or the _FORMATTED_ variant) with
    notification = Enum.AuctionHouseNotification.AuctionSold, wherever you
    are. Blizzard's UI turns that into the "A buyer has been found for your
    auction of ..." line by writing straight into DEFAULT_CHAT_FRAME, so
    CHAT_MSG_SYSTEM never fires for it - the notification event is the real
    signal. (Checked against the Gethe wow-ui-source forever branch,
    Blizzard_Game EventRouting / ChatFrameUtil.)

    CHAT_MSG_SYSTEM matching is kept as a fallback for a client that does
    announce sales that way. Its pattern is built from the client's own
    ERR_AUCTION_SOLD_S, so it follows the game's language.

    Settings live in the core schema under "auction" (see Core/Init.lua).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local Alert = {}
F.AuctionAlert = Alert

local SOUND_FILE = F.MEDIA_PATH .. "Sounds\\CashRegister.ogg"
local COIN_SOUNDKIT = (SOUNDKIT and SOUNDKIT.LOOT_WINDOW_COIN_SOUND) or 120
local FALLBACK_FORMAT = "A buyer has been found for your auction of %s."

-- Several auctions can sell in the same instant. One ka-ching per burst.
local THROTTLE = 1.5
local lastPlayed = 0

------------------------------------------------------------------- Matching

--- Turn a printf-style global string into an anchored Lua pattern, with each
--- %s (or positional %1$s) becoming a capture.
local function toPattern(fmt)
    local p = fmt:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
    p = p:gsub("%%%d%%%$s", "(.+)")
    p = p:gsub("%%s", "(.+)")
    return "^" .. p .. "$"
end

local patterns = {}
do
    local seen = {}
    for _, fmt in ipairs({ _G.ERR_AUCTION_SOLD_S, FALLBACK_FORMAT }) do
        if type(fmt) == "string" and fmt ~= "" and not seen[fmt] then
            seen[fmt] = true
            patterns[#patterns + 1] = toPattern(fmt)
        end
    end
end

--- Returns the item text if `msg` is a "your auction sold" line, else nil.
function Alert:Match(msg)
    if type(msg) ~= "string" then return nil end
    -- The client can hand chat text over as a "secret" value that addon
    -- code may not read (indexing it is an error). A sale still sounds
    -- through the notification event, so a secret line is just skipped.
    if issecretvalue and issecretvalue(msg) then return nil end
    for _, pat in ipairs(patterns) do
        local item = msg:match(pat)
        if item then return item end
    end
    return nil
end

--------------------------------------------------------------------- Sound

local function store()
    return F.Config and F.Config:GetStore("core")
end

--- Play the chosen sound. `force` skips the enabled check and the throttle,
--- for the settings TEST button and /forge sale.
function Alert:Play(force)
    local s = store()
    if not force then
        if s and not s:Get("auction.saleSound", true) then return end
        local now = GetTime and GetTime() or 0
        if now - lastPlayed < THROTTLE then return end
        lastPlayed = now
    end

    local channel = (s and s:Get("auction.channel", "Master")) or "Master"
    local choice = (s and s:Get("auction.sound", "register")) or "register"

    if choice == "coins" and PlaySound then
        PlaySound(COIN_SOUNDKIT, channel)
        return
    end

    local ok = PlaySoundFile and PlaySoundFile(SOUND_FILE, channel)
    if not ok and PlaySound then
        -- Custom file missing or rejected: the coin jingle is better than silence.
        PlaySound(COIN_SOUNDKIT, channel)
    end
end

-------------------------------------------------------------------- Events

local SOLD = (Enum and Enum.AuctionHouseNotification
    and Enum.AuctionHouseNotification.AuctionSold) or 4

local frame = CreateFrame("Frame")
F.RegisterEvents(frame,
    "AUCTION_HOUSE_SHOW_NOTIFICATION",
    "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION",
    "CHAT_MSG_SYSTEM")

frame:SetScript("OnEvent", function(_, event, arg1)
    if event == "CHAT_MSG_SYSTEM" then
        if Alert:Match(arg1) then Alert:Play(false) end
    elseif arg1 == SOLD then
        -- Both notification events can fire for one sale; the throttle in
        -- Play() keeps that to a single ka-ching.
        Alert:Play(false)
    end
end)
