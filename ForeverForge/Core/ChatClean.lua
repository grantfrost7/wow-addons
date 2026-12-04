--[[---------------------------------------------------------------------------
    ForeverForge - Core/ChatClean.lua

    Chat cleanup (Walord, 10-17): Trade and General were full of politics
    and talk with nothing to do with the game. This hides it - in YOUR
    chat window only, the way Blizzard's chat lets every addon filter what
    it shows. Nobody else is affected, nothing is reported or sent.

      Rules        word lists, each on/off, edited on Core » Chat cleanup:
                   Politics, Real-world news, Slurs and hate, Gold sellers
                   and links. Words: comma separated; a * on the end also
                   catches longer words ("politic*" = politics, political).
      Safe lines   a line with an item / spell / quest link, LF / LFG / LFM,
                   WTS / WTB / WTT, guild or recruiting words is about the
                   game: Politics, Real-world and links leave it alone.
                   Slurs and gold-seller words are hidden anyway.
      Off-topic    a long line in Trade / General (12+ words) with nothing
                   about the game in it (classes, dungeons, zones, gold,
                   quests, levels... and your own "game words").
      Follow-ups   someone just hidden for politics, the news or off-topic:
                   for 5 minutes their channel lines that aren't about the
                   game are hidden too (the rest of the argument).
      Where        the game's channels (General, Trade, LocalDefense...),
                   and Say / Yell (a switch). Never whispers, guild,
                   officer, party, raid, your own lines or channels you
                   made yourself. Friends, guildmates and your group are
                   never hidden (a switch).
      Soft ignore  a player hidden in channels, Say, Yell and emotes only:
                   their whispers, guild, party and raid chat still come
                   through, so grouping with them later works. Right-click
                   their name, or /forge softignore First Surname.

    Watching it: every hidden line goes into a log (the last 500, saved
    with your settings - ForeverForgeDB.chatClean.log - so it can be read
    outside the game), and "Show each hidden line in chat" (off by default:
    on, the junk would just move from Trade to our line) prints them for
    troubleshooting.

    Chat bubbles over heads (Say / Yell) aren't chat lines; the game shows
    those whatever addons do.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge

local CC = {}
F.ChatClean = CC

CC.LOG_MAX = 500
CC.FOLLOW_SECONDS = 300
CC.session = { hidden = 0, soft = 0, byRule = {} }

------------------------------------------------------------------ Rules

CC.RULES = {
    {
        key = "politics", name = "Politics", safe = true,
        desc = "Parties, politicians, elections and the hot-button topics.",
        words = "trump, trumps, trumper*, biden, kamala, obama, democrat*, republican*, liberal*, libtard*, conservative*, "
            .. "maga, magat*, leftist*, right winger*, left winger*, rightwing*, leftwing*, antifa, election*, ballot*, congress*, senate, senator*, "
            .. "president*, politic*, socialis*, communis*, fascis*, marxis*, abortion*, pro life, pro choice, gun control, "
            .. "2nd amendment, second amendment, immigra*, deport*, illegals, tariff*, gop, dnc, rnc, supreme court, "
            .. "impeach*, white house, nazi*, dictator*, propaganda",
    },
    {
        key = "world", name = "Real-world news", safe = true, gameSafe = true,
        desc = "Wars, countries in the news, the pandemic, the media. A line that's also about the game (\"no russian servers?\") stays.",
        words = "israel*, palestin*, gaza, hamas, ukrain*, russia*, putin, zelensky*, netanyahu, iran, covid*, vaccin*, "
            .. "pandemic, genocide*, war crime*, terroris*, cnn, fox news, msnbc, mainstream media, school shooting, "
            .. "mass shooting, climate change, global warming, flat earth, 9 11, inflation, recession, stock market, "
            .. "crypto*, bitcoin, nft, nfts",
    },
    {
        key = "slurs", name = "Slurs and hate",
        desc = "Hidden even in a line about the game.",
        words = "nigger*, nigga*, faggot*, fag, fags, retard*, tranny*, trannies, kike*, spic, spics, chink*, coon, coons",
    },
    {
        key = "recruit", name = "Guild recruiting", off = true,
        desc = "Guild recruitment ads in Trade, General and Say/Yell. Hidden even though they're about the game.",
        words = "recruiting, recruit*, now recruiting, is recruiting, looking for members, lf members, lfm guild, join our guild, join us, "
            .. "guild is looking, new guild, active guild, casual guild, raiding guild, guild recruit*, whisper for invite, /w for inv, "
            .. "w/ for invite, accepting members, all levels welcome, all classes welcome",
    },
    {
        key = "mine", name = "My own words",
        desc = "Your own words: a line with any of them is hidden, even when it's about the game. Comma separated; a * on the end catches longer words.",
        words = "", empty = true,
    },
    {
        key = "spam", name = "Gold sellers and links", links = true,
        desc = "Gold-selling words always; a web address unless the line is about the game (a guild's Discord) or it's a game site (Wowhead, Wago, CurseForge...).",
        words = "cheap gold, gold4, buy gold, gold for sale, fast delivery, g2g, igvault, mmogah, playerauctions, "
            .. "eldorado gg, u7buy, overgear, safe gold, gold store, gold shop, live chat, refund if, not delivered, "
            .. "real humans, real players, our team will, discord seller, fast leveling, mythic store, mythicstore, "
            .. "forevergold",
    },
}
CC.byKey = {}
for _, r in ipairs(CC.RULES) do CC.byKey[r.key] = r end

-- Names for the log's own rules.
CC.NAMES = { rants = "Off-topic", followup = "Follow-up", soft = "Soft ignore",
    politics = "Politics", world = "Real-world news", slurs = "Slurs and hate", recruit = "Guild recruiting", mine = "My own words", spam = "Gold sellers and links" }

-- Words that make a line about the game (with your own on top).
CC.GAME_WORDS = "lf, lfg, lfm, lf1m, lf2m, lf3m, lf4m, wts, wtb, wtt, pst, guild*, recruit*, dungeon*, raid*, quest*, group*, "
    .. "inv, invite*, tank*, heal*, dps, lvl*, level*, ding, gold, ah, auction*, craft*, enchant*, ench, prof*, mats, "
    .. "buy*, sell*, price*, cheap, boost*, run, runs, carry, summon*, port, portal*, mount*, pet, pets, bag*, gear, item*, "
    .. "loot*, drop*, boss*, mob*, spell*, talent*, spec, respec, xp, exp, server*, realm*, launch*, patch*, beta, blizz*, "
    .. "addon*, ui, macro*, bank*, mail*, vendor*, npc*, pvp, duel*, bg, battleground*, honor, rep, reputation, faction*, "
    .. "alliance, horde, forever, legacy, renown, hearth*, flight*, fp, stack*, ore, herb*, leather*, cloth, linen, wool, "
    .. "silk, bandage*, potion*, pot, pots, flask*, elixir*, food, water, skill*, skinning, mining, miner, alchem*, "
    .. "blacksmith*, bs, leatherwork*, lw, tailor*, engineer*, engi, fishing, cooking, first aid, warrior*, war, "
    .. "paladin*, pally, pallies, hunter*, hunt, rogue*, priest*, shaman*, sham, mage*, warlock*, lock, druid*, human*, "
    .. "dwarf*, dwarves, gnome*, elf, elves, night elf, orc*, troll*, tauren, undead, forsaken, deadmines, dm, vc, "
    .. "wailing caverns, wc, rfc, ragefire, sfk, shadowfang, stockade, stocks, bfd, blackfathom, gnomer*, rfk, razorfen, "
    .. "sm, scarlet, uldaman, ulda, zf, zul*, mara, maraudon, sunken temple, brd, brs, lbrs, ubrs, strat*, scholo*, "
    .. "dire maul, ony*, molten core, mc, elwynn, westfall, redridge, duskwood, stormwind, sw, ironforge, darnassus, "
    .. "orgrimmar, org, undercity, uc, thunder bluff, tb, barrens, ashenvale, stonetalon, loch modan, wetlands, "
    .. "hillsbrad, arathi, stranglethorn, stv, durotar, mulgore, tirisfal, silverpine, darkshore, teldrassil, dun morogh, "
    .. "wow, warcraft, classic, retail, character*, toon*, alt, alts, main, weapon*, armor, armour, sword*, staff, "
    .. "staves, bow, bows, gun, guns, shield*, ring, rings, trinket*, cloak*, helm*, boots, gloves, bracer*, belt*, "
    .. "leggings, chest, robe*, wand*, ammo, arrow*, bullet*, grind*, farm*, camp*, spawn*, rare, elite*, instance*, "
    .. "queue*, hc, heroic, wipe*, aggro, pull*, cc, sheep, buff*, debuff*, rez, res, ress, corpse, spirit healer, "
    .. "graveyard, gy, repair*, durability, trainer*, recipe*, pattern*, schematic*, formula*, plans, "
    -- (added from the first log, 10-17)
    .. "game, games, gamer*, play, playing, played, playable, release*, expansion*, xpac*, datacenter*, "
    .. "rename*, name change, lotus, black lotus, arcanite, thorium, mithril, rag, ragnaros, sulfuras, "
    .. "thunderfury, ashbringer, nefarian, nef, bis, boat*, zeppelin*, zep, zeps, tram, deeprun, starter*, "
    .. "zone*, area, dalaran, city, cities, capital*, goblin*, race*, gem*, socket*, endgame, end game, "
    .. "warbank, tcg, legion, wotlk, wrath, tbc, burning crusade, cata, cataclysm, mop, pandaria, wod, "
    .. "draenor, bfa, shadowlands, dragonflight, tww, vanilla, sod, hardcore, era, skyborne, emote*, "
    .. "murloc*, kobold*, defias, hogger, van cleef, vancleef"

local SAFE_WORDS = "lf, lfg, lfm, lf1m, lf2m, lf3m, lf4m, wts, wtb, wtt, pst, guild*, recruit*"

-- Sites that are about the game: a link to them is fine.
CC.GAME_SITES = { "wowhead", "wago", "curseforge", "warcraftlogs", "icy-veins", "icy veins", "blizzard",
    "battle.net", "classicdb", "wowpedia", "warcraft.wiki", "warcraftwiki" }

---------------------------------------------------------------- Storage

--- Account-wide: the log, the soft-ignore list, the edited word lists.
function CC.Data()
    if type(ForeverForgeDB) ~= "table" then ForeverForgeDB = {} end
    local d = ForeverForgeDB.chatClean
    if type(d) ~= "table" then
        d = {}
        ForeverForgeDB.chatClean = d
    end
    d.log = type(d.log) == "table" and d.log or {}
    d.soft = type(d.soft) == "table" and d.soft or {}
    d.words = type(d.words) == "table" and d.words or {}
    return d
end

local function setting(k, default)
    local s = F.Config and F.Config:GetStore("core")
    local v = s and s:Get("chatClean." .. k)
    if v == nil then return default end
    return v
end
CC.Setting = setting

--- A rule's words as typed (yours, or the shipped list).
function CC.Words(key)
    local own = CC.Data().words[key]
    if type(own) == "string" and own:match("%S") then return own end
    if key == "game" then return "" end
    local r = CC.byKey[key]
    return r and r.words or ""
end

function CC.SetWords(key, text)
    if type(text) ~= "string" or not text:match("%S") then text = nil end
    local r = CC.byKey[key]
    if r and text and text == r.words then text = nil end
    CC.Data().words[key] = text
    CC.compiled = nil
end

----------------------------------------------------------------- Matching

--- Lower case, links down to their names, colours out, everything that
--- isn't a letter or a digit a space - with a space at each end, so a
--- word is " word ".
function CC.Clean(msg)
    local s = tostring(msg or "")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "")
    s = string.lower(s)
    s = s:gsub("'", "")
    s = s:gsub("[^%w]+", " ")
    return " " .. s:gsub("^ +", ""):gsub(" +$", "") .. " "
end

local function compileList(text)
    local out = {}
    for item in tostring(text or ""):gmatch("[^,]+") do
        local w = item:match("^%s*(.-)%s*$")
        if w ~= "" then
            local prefix = w:sub(-1) == "*"
            if prefix then w = w:sub(1, -2) end
            w = CC.Clean(w):match("^ (.-) $") or ""
            if w ~= "" then out[#out + 1] = { w = w, find = " " .. w .. (prefix and "" or " "), shown = item:match("^%s*(.-)%s*$") } end
        end
    end
    return out
end

local function compile()
    local c = { rules = {} }
    for _, r in ipairs(CC.RULES) do c.rules[r.key] = compileList(CC.Words(r.key)) end
    c.game = compileList(CC.GAME_WORDS .. ", " .. CC.Words("game"))
    c.safe = compileList(SAFE_WORDS)
    CC.compiled = c
    return c
end

--- The first word of `list` in the cleaned line, or nil.
local function hit(list, clean)
    for _, e in ipairs(list) do
        if string.find(clean, e.find, 1, true) then return e.shown end
    end
    return nil
end
CC.Hit = function(text, clean) return hit(compileList(text), clean or "") end

local function wordCount(clean)
    local n = 0
    for _ in clean:gmatch("%S+") do n = n + 1 end
    return n
end

-- Links that are the game's own: an item, a spell, a quest, a profession...
local GAME_LINKS = { item = true, spell = true, enchant = true, quest = true, trade = true, talent = true,
    achievement = true, currency = true, battlepet = true, mount = true, journal = true, instancelock = true,
    keystone = true, toy = true, transmogappearance = true, transmogillusion = true, outfit = true,
    conduit = true, azessence = true, mawpower = true, dungeonScore = true, levelup = true, worldmap = true }

local webAddress   -- (below)

--- A real game link in the line (not a link whose text is an ad with a
--- web address - gold sellers dress whole ads up as links, Walord 10-17).
local function gameLink(msg)
    for kind, text in tostring(msg):gmatch("|H(%w+):.-|h(.-)|h") do
        if GAME_LINKS[kind] and not webAddress(text) then return true end
    end
    return false
end

--- About the game: a real game link, LF / WTS / guild words.
local function isSafe(msg, clean, c)
    if tostring(msg):find("|H", 1, true) and gameLink(msg) then return true end
    return hit(c.safe, clean) ~= nil
end

local function aboutGame(msg, clean, c)
    if isSafe(msg, clean, c) then return true end
    if hit(c.game, clean) then return true end
    if clean:find(" %d+ ?[gsc] ") or clean:find(" %d+[gsc] ") then return true end   -- 5g, 20 s
    return false
end

--- A web address that isn't a game site.
function webAddress(msg)
    -- The text people see, link text included (the ads hide in there).
    local low = string.lower((tostring(msg):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")))
    local url = low:match("https?://%S+") or low:match("www%.%S+")
        or low:match("[%w%-]+%.com%f[%A]") or low:match("[%w%-]+%.net%f[%A]") or low:match("[%w%-]+%.org%f[%A]")
        or low:match("[%w%-]+%.gg%f[%A]") or low:match("[%w%-]+%.io%f[%A]") or low:match("[%w%-]+%.xyz%f[%A]")
        or low:match("[%w%-]+%.shop%f[%A]") or low:match("[%w%-]+%.ru%f[%A]")
    if not url then return nil end
    for _, site in ipairs(CC.GAME_SITES) do
        if low:find(site, 1, true) then return nil end
    end
    return url
end

---------------------------------------------------------------- Players

local function nameKey(name)
    if type(name) ~= "string" or name == "" then return nil end
    name = name:gsub("%-[^%s%-]+$", "")          -- "-Realm" off
    return string.lower((name:gsub("^%s+", ""):gsub("%s+$", "")))
end
CC.NameKey = nameKey

--- Friends, guildmates and your group (never hidden by the rules).
local function known(guid)
    if type(guid) ~= "string" or guid == "" then return false end
    if C_FriendList and C_FriendList.IsFriend and C_FriendList.IsFriend(guid) then return true end
    if C_BattleNet and C_BattleNet.GetGameAccountInfoByGUID and C_BattleNet.GetGameAccountInfoByGUID(guid) then return true end
    if IsGuildMember and IsGuildMember(guid) then return true end
    if IsGUIDInGroup and IsGUIDInGroup(guid) then return true end
    return false
end
CC.Known = known

------------------------------------------------------------ Soft ignore

function CC.IsSoftIgnored(name)
    local k = nameKey(name)
    return k ~= nil and CC.Data().soft[k] ~= nil
end

function CC.SoftIgnore(name)
    local k = nameKey(name)
    if not k then return false end
    local shown = name:gsub("%-[^%s%-]+$", "")
    CC.Data().soft[k] = { name = shown, at = time() }
    F.Print("soft-ignoring " .. shown .. ": hidden in Trade, General, Say, Yell and emotes. Whispers, guild, party and raid still come through. /forge softignore lists them.")
    if F.Registry and F.Registry.Broadcast then F.Registry:Broadcast("FG_SOFTIGNORE_CHANGED") end
    return true
end

function CC.Unignore(name)
    local k = nameKey(name)
    local e = k and CC.Data().soft[k]
    if not e then return false end
    CC.Data().soft[k] = nil
    F.Print("no longer soft-ignoring " .. (e.name or name) .. ".")
    if F.Registry and F.Registry.Broadcast then F.Registry:Broadcast("FG_SOFTIGNORE_CHANGED") end
    return true
end

--- { { key, name, at }, ... } newest first.
function CC.SoftList()
    local out = {}
    for k, e in pairs(CC.Data().soft) do out[#out + 1] = { key = k, name = e.name or k, at = e.at or 0 } end
    table.sort(out, function(a, b) return a.at > b.at end)
    return out
end

-------------------------------------------------------------------- Judge

local caughtAt = {}   -- name key -> when they were last hidden for a topic

local EMOTES = { CHAT_MSG_EMOTE = true, CHAT_MSG_TEXT_EMOTE = true }
local SAYS = { CHAT_MSG_SAY = true, CHAT_MSG_YELL = true }

--- Should this line be hidden? Returns rule key and the word that caught
--- it ("" for the off-topic rules), or nil.
function CC.Judge(event, msg, author, zoneID, guid)
    if type(msg) ~= "string" or msg == "" then return nil end
    if issecretvalue and (issecretvalue(msg) or issecretvalue(author) or issecretvalue(guid)) then return nil end
    if not setting("enabled", true) then return nil end
    if guid and UnitGUID and guid == UnitGUID("player") then return nil end
    local channel = event == "CHAT_MSG_CHANNEL"
    if not (channel or SAYS[event] or EMOTES[event]) then return nil end

    if CC.IsSoftIgnored(author) then return "soft", "" end
    if EMOTES[event] then return nil end
    if channel and (tonumber(zoneID) or 0) == 0 then return nil end   -- a channel someone made
    if SAYS[event] and not setting("sayYell", true) then return nil end
    if setting("exempt", true) and known(guid) then return nil end

    local c = CC.compiled or compile()
    local clean = CC.Clean(msg)
    local safe = isSafe(msg, clean, c)
    local who = nameKey(author)
    for _, r in ipairs(CC.RULES) do
        if setting("rule." .. r.key, not r.off) then
            local w = hit(c.rules[r.key], clean)
            if w and r.gameSafe and not safe and aboutGame(msg, clean, c) then w = nil end
            if w and not (r.safe and safe) then
                if who then caughtAt[who] = GetTime() end
                return r.key, w
            end
            if r.links and not safe then
                local url = webAddress(msg)
                if url then return r.key, url end
            end
        end
    end
    if not channel then return nil end

    local game = aboutGame(msg, clean, c)
    if game then return nil end
    local n = wordCount(clean)
    if setting("followUps", true) and who and caughtAt[who] and GetTime() - caughtAt[who] < CC.FOLLOW_SECONDS and n >= 4 then
        return "followup", ""
    end
    if setting("rants", true) and n >= (tonumber(setting("rantWords", 12)) or 12) then
        return "rants", ""
    end
    return nil
end

--------------------------------------------------------------------- Log

local function channelLabel(event, chanStr, chanNum, chanName)
    if event == "CHAT_MSG_CHANNEL" then
        local name = (chanName and chanName ~= "" and chanName) or (chanStr and chanStr:gsub("^%d+%.%s*", "")) or "Channel"
        name = tostring(name):gsub(" %- .*$", "")
        return (chanNum and chanNum ~= 0 and (chanNum .. ". ") or "") .. name
    end
    return ({ CHAT_MSG_SAY = "Say", CHAT_MSG_YELL = "Yell", CHAT_MSG_EMOTE = "Emote", CHAT_MSG_TEXT_EMOTE = "Emote" })[event] or event
end

--- The line as plain text (links as [their name], no colours).
local function plain(msg)
    return (tostring(msg):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""))
end

local function record(rule, word, event, msg, author, chanStr, chanNum, chanName)
    local s = CC.session
    if rule == "soft" then s.soft = s.soft + 1 return end
    s.hidden = s.hidden + 1
    s.byRule[rule] = (s.byRule[rule] or 0) + 1
    local entry = {
        t = time(), ch = channelLabel(event, chanStr, chanNum, chanName),
        who = tostring(author or "?"):gsub("%-[^%s%-]+$", ""), rule = rule, word = word ~= "" and word or nil,
        msg = plain(msg),
    }
    if setting("keepLog", true) then
        local log = CC.Data().log
        log[#log + 1] = entry
        while #log > CC.LOG_MAX do table.remove(log, 1) end
    end
    if setting("echo", false) then
        local why = CC.NAMES[rule] or rule
        if entry.word then why = why .. ": " .. entry.word end
        -- The chat tab ForeverForge's lines go to (core General » CHAT).
        local out = F.ChatOut and F.ChatOut() or DEFAULT_CHAT_FRAME
        out:AddMessage("|cff4FD6D2FF hid|r |cff8a96a0[" .. entry.ch .. "] " .. entry.who .. ":|r "
            .. entry.msg .. " |cff6b7780(" .. why .. ")|r")
    end
end

--------------------------------------------------------------------- Filter

-- Every chat window runs the filter for the same line: decide once a line.
local lastLine, lastHide

function CC.Filter(_, event, msg, author, _, chanStr, _, _, zoneID, chanNum, chanName, _, lineID, guid)
    if lineID and lineID == lastLine then return lastHide end
    local ok, rule, word = pcall(CC.Judge, event, msg, author, zoneID, guid)
    local hide = false
    if ok and rule then
        hide = true
        pcall(record, rule, word, event, msg, author, chanStr, chanNum, chanName)
    end
    lastLine, lastHide = lineID, hide
    return hide
end

--- For the LFG board: would this channel post be hidden?
function CC.Hides(msg, author, guid, zoneID)
    local ok, rule = pcall(CC.Judge, "CHAT_MSG_CHANNEL", msg, author, zoneID or 1, guid)
    return ok and rule ~= nil
end

do
    local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or _G.ChatFrame_AddMessageEventFilter
    if type(add) == "function" then
        for _, e in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_TEXT_EMOTE" }) do
            pcall(add, e, CC.Filter)
        end
    end
end

------------------------------------------------------------ Your crafts

-- "Only my crafting" (Walord, 11-06): Blizzard's Tradeskills chat setting
-- is all or nothing - your own "You create Linen Bandage." or everyone
-- around you too. With this on, a window that shows Tradeskills shows
-- only yours; windows with it off stay as they are (the game never sends
-- them the line). A line that can't be read (secret) is left alone.
local function isMine(msg, author)
    local first = _G.TRADESKILL_LOG_FIRSTPERSON
    if type(first) == "string" then
        local pat = "^" .. first:gsub("%%s", "\0"):gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0"):gsub("%z", ".+") .. "$"
        if msg:find(pat) then return true end
    elseif msg:find("^You ") then
        return true
    end
    if type(author) == "string" and author ~= "" then
        local who = author:gsub("%-[^%s%-]+$", "")
        local name, surname = UnitName("player")
        if who == name then return true end
        if type(surname) == "string" and who == (name .. " " .. surname) then return true end
        if F.CharacterName and who == F.CharacterName() then return true end
    end
    return false
end

function CC.CraftFilter(_, _, msg, author)
    if not setting("ownCrafts", false) then return false end
    if type(msg) ~= "string" or (issecretvalue and (issecretvalue(msg) or issecretvalue(author))) then return false end
    local ok, mine = pcall(isMine, msg, author)
    if not ok then return false end
    return not mine
end
CC.IsMyCraft = isMine

do
    local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or _G.ChatFrame_AddMessageEventFilter
    if type(add) == "function" then pcall(add, "CHAT_MSG_TRADESKILLS", CC.CraftFilter) end
end

-------------------------------------------------------------- Right-click

-- "Soft ignore" on a player's right-click menu (their name in chat, their
-- portrait, your target).
local function addMenu(tag)
    if not (Menu and Menu.ModifyMenu) then return end
    pcall(Menu.ModifyMenu, tag, function(_, root, ctx)
        -- A secret name, server or unit (a target the game hides from
        -- addons) can't be compared: no soft ignore there (Koala, 11-10).
        local function secret(v) return issecretvalue ~= nil and issecretvalue(v) or false end
        local name = ctx and ctx.name
        if secret(name) or type(name) ~= "string" or name == "" then return end
        if secret(ctx.server) or secret(ctx.unit) then return end
        if ctx.unit and UnitIsUnit then
            local me = UnitIsUnit(ctx.unit, "player")
            if secret(me) or me then return end
        end
        if ctx.unit and UnitIsPlayer then
            local pc = UnitIsPlayer(ctx.unit)
            if secret(pc) or not pc then return end
        end
        local full = (ctx.server and ctx.server ~= "") and (name .. "-" .. ctx.server) or name
        root:CreateDivider()
        if CC.IsSoftIgnored(full) then
            root:CreateButton("Stop soft-ignoring", function() CC.Unignore(full) end)
        else
            root:CreateButton("Soft ignore (ForeverForge)", function() CC.SoftIgnore(full) end)
        end
    end)
end
for _, tag in ipairs({ "MENU_UNIT_FRIEND", "MENU_UNIT_PLAYER", "MENU_UNIT_TARGET", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER" }) do
    addMenu(tag)
end

------------------------------------------------------------------- Slash

--- /forge softignore [name]   /forge unignore name   /forge chatclean
function CC.Slash(cmd, arg)
    if cmd == "softignore" then
        if arg and arg ~= "" then
            if CC.IsSoftIgnored(arg) then CC.Unignore(arg) else CC.SoftIgnore(arg) end
            return
        end
        local list = CC.SoftList()
        if #list == 0 then
            F.Print("soft ignore: nobody yet. Right-click a name in chat, or /forge softignore First Surname.")
            return
        end
        local names = {}
        for _, e in ipairs(list) do names[#names + 1] = e.name end
        F.Print("soft-ignoring (" .. #list .. "): " .. table.concat(names, ", ") .. ". /forge softignore Name again to stop.")
    elseif cmd == "unignore" then
        if not CC.Unignore(arg or "") then F.Print("soft ignore: " .. tostring(arg) .. " isn't on the list.") end
    else
        local s = CC.session
        local parts = {}
        for k, n in pairs(s.byRule) do parts[#parts + 1] = (CC.NAMES[k] or k) .. " " .. n end
        F.Print("chat cleanup: " .. (setting("enabled", true) and "on" or "OFF") .. ". Hidden this session: " .. s.hidden
            .. (#parts > 0 and (" (" .. table.concat(parts, ", ") .. ")") or "") .. ", soft-ignored lines: " .. s.soft
            .. ". The log keeps the last " .. CC.LOG_MAX .. " (Core \194\187 Chat cleanup).")
    end
end

F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
    if moduleKey == "core" and type(path) == "string" and path:find("^chatClean") then CC.compiled = nil end
end)
