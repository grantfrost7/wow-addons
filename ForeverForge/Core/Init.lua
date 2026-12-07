--[[---------------------------------------------------------------------------
    ForeverForge - Core/Init.lua

    Bootstrap: bring the config layer up, register the core's own settings,
    start version broadcasting, and wire the slash commands.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media

F.VERSION = (F.API.GetAddOnMetadata and F.API.GetAddOnMetadata(ADDON, "Version")) or "2.9.17"

------------------------------------------------------------------ Core schema

-- The upgrade stat choices and defaults (Core/Upgrade.lua, loaded first).
-- A choice with `head` starts a group: a caption row in the list
-- (header = true, not something to pick).
local function upgradeStats()
    local out = {}
    for _, s in ipairs(F.Upgrade and F.Upgrade.STATS or {}) do
        if s.head then out[#out + 1] = { nil, s.head, header = true } end
        out[#out + 1] = { s.key, s.name }
    end
    return out
end

local function upgradeRank(i)
    local rank = F.Upgrade and F.Upgrade.DEFAULT_RANK
    return rank and rank[i] or ({ "dpsarmor", "sta", "main" })[i]
end

-- Core's alt rows on pages other than Your characters: account-wide like
-- every alt setting, and greyed out while "Alt-aware features" is off
-- (UI/AltsPage.lua, loaded first). Without that page: a plain row.
local function altRow(o)
    local P = F.AltsPage
    if P and P.MasterOn and o.enabledIf == nil then o.enabledIf = P.MasterOn end
    if P and P.Shared then return P.Shared(o) end
    return o
end

------------------------------------------- Stats for another character

-- Core » Upgrades » STATS TO COMPARE can edit an alt's three stats (plan
-- GEAR-03): "Stats for:" picks whose (nil = this character, the
-- settings as before); the three rows then read and write that alt's
-- (F.Alts:Stats / SetStats - never another character's own settings).
-- Not saved: closing the settings window goes back to this character.
local statsFor = nil
local statsHideHooked = false

local function statsAlts()
    local A = F.Alts
    if not (A and A.List and A.SetStats and A.Stats and A.Enabled and A:Enabled()) then return nil end
    return A
end

--- Your alts whose gear was read (so their stats mean something).
local function statsCandidates()
    local A = statsAlts()
    local out = {}
    if not A then return out end
    local ok, rows = pcall(A.List, A, {})
    for _, row in ipairs(ok and type(rows) == "table" and rows or {}) do
        local okA, _, state = pcall(A.Age, A, row.key, "equip")
        -- Not a linked account's characters: their stats are set there
        -- (F.Alts:SetStats refuses a counts-only record).
        if okA and state ~= "never" and state ~= "counts" and not row.account and not row.countsOnly then
            out[#out + 1] = row
        end
    end
    return out
end

--- The alt being edited, or nil (this character).
local function statsKey()
    if not statsFor then return nil end
    for _, row in ipairs(statsCandidates()) do
        if row.key == statsFor then return statsFor end
    end
    statsFor = nil
    return nil
end
F.UpgradeStatsFor = function() return statsKey() end   -- for the tests
F.SetUpgradeStatsFor = function(key) statsFor = key end

local function statDefault(i)
    local rank = F.Upgrade and F.Upgrade.DEFAULT_RANK
    return rank and rank[i] or ({ "dpsarmor", "sta", "main" })[i]
end

--- One stat row's get / set: this character's setting, or the alt's.
local function statGet(i)
    return function(store)
        local key = statsKey()
        if not key then return store:Get("upgrades.stat" .. i, statDefault(i)) end
        local st = F.Alts:Stats(key)
        local v = st and st["s" .. i]
        if v == nil then v = statDefault(i) end
        return v
    end
end

local function statSet(i)
    return function(store, v)
        local key = statsKey()
        if not key then
            store:Set("upgrades.stat" .. i, v)
            return
        end
        local A = F.Alts
        local st = A:Stats(key) or {}
        local picks = { st.s1, st.s2, st.s3 }
        for j = 1, 3 do if picks[j] == nil then picks[j] = statDefault(j) end end
        picks[i] = v
        local ok, done = pcall(A.SetStats, A, key, picks[1], picks[2], picks[3])
        if not (ok and done) then
            F.Print("Couldn't save the stats for " .. A:Name(key, { plain = true }) .. ".")
        end
    end
end

local STATS_ROW_H = 34

--- "Stats for: [This character v]  Saved by Brandy Mae 3d ago  USE CLASS
--- DEFAULT" - only once one of your alts has had its gear read.
local function buildStatsFor(parent)
    local A = statsAlts()
    local list = statsCandidates()
    if not A or #list == 0 then return nil end
    local SF = F.Settings and F.Settings.frame
    if not statsHideHooked and SF and SF.HookScript then
        statsHideHooked = true
        SF:HookScript("OnHide", function() statsFor = nil end)
    end
    local W = F.Widgets
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(STATS_ROW_H - 6)
    local key = statsKey()
    local title = M:Label(holder, "Stats for", "body", 12, M.color.text)
    title:SetPoint("LEFT", holder, "LEFT", 10, 0)
    local me = F.CharacterName and F.CharacterName() or "you"
    local dd
    dd = W:Dropdown(holder, {
        width = 220, height = 24, compact = true,
        items = function()
            local out = { { key = false, name = "This character - " .. me, selected = key == nil } }
            for _, row in ipairs(statsCandidates()) do
                out[#out + 1] = { key = row.key, name = A:Name(row), meta = A.ClassLevel and A:ClassLevel(row.key) or nil,
                    selected = row.key == key }
            end
            return out
        end,
        onSelect = function(item)
            statsFor = item.key or nil
            if F.Settings and F.Settings.BuildPane then F.Settings:BuildPane(true) end
        end,
        tooltipTitle = "Stats for",
        tooltipBody = "Whose three stats the rows below set. Pick an alt to set its stats from here: it takes them into its own settings at its next login.",
    })
    dd:SetSelected(key and A:Name(key) or ("This character - " .. me))
    dd:SetPoint("LEFT", title, "RIGHT", 10, 0)
    holder.dropdown = dd
    if key then
        local st = A:Stats(key)
        local saved = "Class default"
        if st and st.at then
            local by = (st.by == "self" or st.by == key) and A:Name(key, { plain = true })
                or (st.by and A:Name(st.by, { plain = true })) or "?"
            saved = "Saved by " .. by .. " " .. A:Ago(st.at)
        end
        local note = M:Label(holder, saved, "body", 11, M.color.textDim)
        note:SetPoint("LEFT", dd, "RIGHT", 10, 0)
        note:SetWordWrap(false)
        holder.note = note
        local reset = W:Button(holder, "USE CLASS DEFAULT", "ghost", 150, 22)
        reset:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
        reset:SetScript("OnClick", function()
            A:SetStats(key, nil, nil, nil)
            if F.Settings and F.Settings.BuildPane then F.Settings:BuildPane(true) end
        end)
        W.AttachTooltip(reset, "Use class default", "Forget the stats set for " .. A:Name(key, { plain = true })
            .. ": its gear is judged on " .. "the default ranking again.")
        holder.reset = reset
    end
    return holder
end
F.BuildUpgradeStatsFor = buildStatsFor   -- for the tests

local CORE_SCHEMA = {
    {
        key = "general",
        name = "General",
        desc = "How the suite behaves as a whole.",
        options = {
            {
                key = "general.skin", type = "select", default = "blizzard",
                values = F.Media.LOOKS,   -- every registered skin (Core/Media.lua, Skins/)
                name = "Skin",
                desc = "How every ForeverForge window looks. ForeverForge is the suite's own look; WoW Forever matches the game's own windows (bronze frames, gold titles, red buttons), WoW Classic the original game's; and more. The UI module can pick its own on its Global page. Changes after a reload (you'll be asked).",
                keywords = "skin skins theme look style blizzard classic default appearance colours colors frames reskin",
            },
            {
                key = "general.lockAll", type = "action", text = "LOCK ALL", variant = "ghost", width = 110,
                name = "Lock or unlock every ForeverForge frame",
                desc = "Each addon still has its own lock; this flips all of them at once: Skill Tracker's bars, Info Panels, the bag window, the auction mail gold panel, Blizzard's bags, and the UI module's frames (UNLOCK ALL puts them in move mode). Also /forge lock, /forge unlock, and a key of your own (Key Bindings \194\187 AddOns \194\187 ForeverForge).",
                keywords = "lock unlock all frames move drag position every module bars panels bags windows",
                onClick = function() if F.Locks then F.Locks.SetAll(true) end end,
            },
            {
                key = "general.unlockAll", type = "action", text = "UNLOCK ALL", variant = "ghost", width = 110,
                name = "Unlock every ForeverForge frame",
                desc = "Unlocks all of them so you can drag them where you want; LOCK ALL (above) when you're done.",
                keywords = "unlock all frames move drag position every module",
                onClick = function() if F.Locks then F.Locks.SetAll(false) end end,
            },
            {
                key = "general.coreExtras", type = "toggle", default = false,
                name = "Core extras",
                desc = "The core's own changes to the game: automations (shop, repairs, quests, auto loot), tweaks, the shop window, chat cleanup, low supply warnings, item tooltip lines, yes/no boxes at the mouse and the like. Off: only your installed ForeverForge addons change the game - every one of those reads as off (greyed out below) while the settings you chose are kept, so turning this back on restores them. What an installed addon uses stays on: upgrade arrows (Bags, UI) and the sale alert (Auction). Some take effect after a reload.",
                keywords = "core extras features turn off all disable only modules minimal plain vanilla blizzard default automations tweaks",
            },
            {
                key = "general.highContrast", type = "toggle", default = false,
                name = "High contrast text",
                desc = "Brighter text in every ForeverForge window: the grey and dim lines (hints, captions, notes, prices' details) become nearly as bright as the main text, and the backgrounds a touch darker. Works with every skin. Changes after a reload (you'll be asked). For bigger text: \"Text size\" below (every window and the UI's frames at once; FAR swaps it).",
                keywords = "high contrast text bright brighter readable read eyes vision grey gray dim faint accessibility colorblind legible",
            },
            -- One text size for the whole suite (Waywatcher 11-22): Core/Scale.lua
            -- F.TextSize, Media M:ApplyFont.
            {
                key = "general.textSizeQuick", type = "custom",
                name = "Text size",
                desc = "Bigger text in every ForeverForge window and on the UI module's frames, bars and tooltips, for playing further from the screen. Windows keep their size (rows grow a little to fit). FAR swaps between Normal and your size; so do /forge bigtext and a key of your own (Key Bindings \194\187 AddOns \194\187 ForeverForge: Toggle large text). Each addon's own text sizes stay as you set them; this multiplies them.",
                keywords = "text size font bigger larger large far close readable read eyes vision accessibility tv couch distance zoom bigtext big text",
                build = function(row) return F.TextSize.BuildRow(row) end,
            },
            {
                key = "general.textSize", type = "slider", default = 100,
                min = F.TextSize.MIN, max = F.TextSize.MAX, step = F.TextSize.STEP, unit = "%",
                indent = true,
                name = "Custom text size",
                desc = "Any size in between: 100% is Normal. Applied when you let go of the slider.",
                keywords = "text size font custom percent bigger smaller readable",
            },
            -- One font everywhere (xseta 11-24): Core/Media.lua F.GlobalFontPath.
            {
                key = "general.font", type = "font", inherit = "Each skin's own fonts",
                name = "Font in every window",
                desc = "One font for every ForeverForge window and the UI module's frames, bars and tooltips - pick a more readable one if you like (Lexend and Atkinson Hyperlegible come with ForeverForge Fonts). Any font a SharedMedia font addon adds is in the list too. Takes hold after a reload (you'll be asked).",
                keywords = "font global every window readable accessibility dyslexia lexend atkinson hyperlegible typeface sharedmedia",
            },
            {
                key = "general.skinNotice", type = "toggle", default = false,
                name = "Skins notice at login",
                desc = "Show the \"Skins are now available\" box when you log in, with a button to switch.",
                keywords = "skin skins notice popup login reminder welcome",
            },
            {
                key = "general.quickSettings", type = "toggle", default = false,
                name = "Alt + right-click opens settings",
                desc = "Hold Alt and anything of ForeverForge's under the mouse gets an outline and its name - a unit frame's power bar, an action bar, the bag window. Alt + right-click it and this window opens right at its settings. (Alt + left-click keeps doing what it did: self-cast on action bars.)",
                keywords = "alt right click quick settings find open jump shortcut hover outline",
            },
            {
                key = "general.popupAtMouse", type = "toggle", default = false,
                name = "Yes/no boxes at the mouse",
                desc = "Blizzard's confirm boxes - replace this enchant, delete this item, bind it to you - open just above your mouse instead of at the top of the screen, with Yes and No right under your pointer. Always kept wholly on screen (near the top they open below the mouse). Only boxes that come up right after a click move; ones that turn up on their own, like a group invite, stay at the top.",
                keywords = "popup confirm dialog yes no box mouse cursor enchant replace delete bind static move position",
            },
            {
                key = "general.minimapButton", type = "toggle", default = true,
                name = "Minimap button",
                desc = "Show a button on the minimap that opens this window.",
                keywords = "minimap icon launcher button",
            },
            {
                key = "general.usageMinimap", type = "toggle", default = true,
                name = "Usage in minimap tooltip",
                desc = "Hovering the minimap button lists the memory and CPU each ForeverForge addon is using, plus your other addons combined.",
                keywords = "addon usage memory mem cpu performance stats minimap tooltip",
            },
            {
                key = "general.usageLogo", type = "toggle", default = true,
                name = "Usage on the settings logo",
                desc = "Hovering the ForeverForge logo in this window's top-left corner shows the same usage figures.",
                keywords = "addon usage memory mem cpu performance stats logo header tooltip",
            },

            {
                key = "general.openOnEsc", type = "toggle", default = true,
                name = "Close with Escape",
                desc = "Let Escape close the settings window.",
                keywords = "escape close keybind",
            },
            {
                key = "general.offerSetup", type = "toggle", default = false,
                name = "Offer my setup on new characters",
                desc = "A new character's first login opens a window to copy your UI from another character, or paste one from another account.",
                keywords = "setup copy clone profile alt new character import export layout keybinds",
            },
            F.Options.Scale("general.scale", {
                preset = "settings",
                name = "Window scale",
                desc = "Size of the settings window and every settings-like window the suite opens (search, import and export, carry my setup, the move and hide tools...).",
                keywords = "size scale zoom",
            }),
            {
                key = "general.uiScale", type = "custom",
                name = "Game UI scale",
                desc = "The size of the whole game interface, bags and all. Goes lower than Blizzard's own slider (which stops at 0.64). PIXEL picks the sharpest setting for your screen.",
                keywords = "ui scale interface size pixel perfect 4k resolution uiscale",
                build = function(row) return F.UIScale:BuildRow(row) end,
            },
            F.Options.ContentScale("general.contentScale", {
                name = "Settings content size",
                desc = "Shrinks or grows everything on the right of this window: text, sliders, toggles. The list on the left keeps its size.",
                keywords = "settings size text small large shrink font scale content 4k readable",
            }),
            {
                key = "general.density", type = "segmented", default = "compact",
                values = { { "compact", "Compact" }, { "comfortable", "Roomy" } },
                name = "Settings text size",
                desc = "Compact fits more options on each page. Roomy is the larger layout from before 1.17. The list on the left keeps its size either way.",
                keywords = "density compact roomy font text size small large spacing settings layout",
            },
            -- Which chat tab our own lines go to (YourSin 11-24): F.ChatOut
            -- (Core/Compat.lua). Kept by the tab's name, its number as the
            -- fallback; "" = the main chat (as before).
            F.Options.Header("CHAT", { key = "general.chatHead", keywords = "chat tab window messages lines print" }),
            {
                key = "general.chatTab", type = "select", default = "", width = 220,
                values = function(store)
                    local out = { { "", "Main chat (default)" } }
                    local cur = store and store.Get and store:Get("general.chatTab", "") or ""
                    local seen = false
                    for _, w in ipairs(F.ChatWindows and F.ChatWindows() or {}) do
                        out[#out + 1] = { w.name, w.name }
                        if w.name == cur then seen = true end
                    end
                    -- The picked tab isn't open under that name any more.
                    if type(cur) == "string" and cur ~= "" and not seen then
                        local gone = not F.ChatOut or F.ChatOut() == DEFAULT_CHAT_FRAME
                        out[#out + 1] = { cur, cur .. (gone and " (closed: main chat)" or " (renamed)") }
                    end
                    return out
                end,
                set = function(store, v)
                    if F.SetChatOut then F.SetChatOut(v) else store:Set("general.chatTab", v or "") end
                end,
                name = "ForeverForge messages go to",
                desc = "Make a tab first: right-click a chat tab \194\187 Create New Window, name it (e.g. Addons).",
                keywords = "chat tab window messages lines print output where general spam own addon foreverforge channel frame",
            },
            {
                key = "general.chatTabCreate", type = "action", text = "CREATE 'FOREVERFORGE' TAB", variant = "ghost", width = 230,
                indent = true,
                name = "Or make one for them",
                desc = "A new chat tab named ForeverForge with nothing else in it, and our messages go there. Not in a fight.",
                keywords = "chat tab window create new foreverforge messages",
                onClick = function()
                    local ok, why = F.ChatOutCreateTab()
                    if ok then
                        F.Print("messages go to this tab now (Settings \194\187 Core \194\187 General \194\187 CHAT).")
                    elseif why == "combat" then
                        F.Print("chat tab: try again once this fight is over.")
                    elseif why == "full" then
                        F.Print("every chat window is in use: close one, or pick a tab you have.")
                    else
                        F.Print("couldn't make the chat tab. Right-click a chat tab \194\187 Create New Window instead.")
                    end
                end,
            },
            -- zagara1 (CurseForge 11-24): stay out of ForeverForgeNet (Core/Net.lua).
            {
                key = "general.netChannel", type = "toggle", default = true,
                name = "Join the ForeverForge channel",
                desc = "ForeverForge users find each other in a hidden chat channel, ForeverForgeNet, to share auction prices, shops and LFG posts (by addon whispers - nothing shows in your chat). Off: you leave it and don't join again. Those shared prices, shops and LFG posts then mostly stop reaching you, and yours stop reaching others.",
                keywords = "foreverforgenet channel join leave network share sharing chat channel auto join net",
            },
        },
    },
    {
        key = "tips",
        name = "Tips & shortcuts",
        desc = "The best features in every ForeverForge addon and how to reach them. Pin the ones you use to find them on PINNED. Also in #feature-guide on our Discord.",
        options = F.Tips:Options(),
        headerControl = function(parent) return F.Tips:HeaderControl(parent) end,
    },
    -- The error log (Core/Errors.lua + UI/ErrorsPage.lua, 2.8.0): its entry
    -- in the list carries a red count of new errors.
    {
        key = "errors",
        name = "Errors & reports",
        desc = "Every ForeverForge error and blocked action, in one place - never in chat. Share them with us in two clicks.",
        badge = function() return F.Errors and F.Errors.UnviewedCount() or 0 end,
        hidden = not F.ErrorsPage,
        options = F.ErrorsPage and F.ErrorsPage:Options() or {},
    },
    {
        key = "autoQuest",
        name = "Automations",
        desc = "The small chores done for you: straight to the shop, junk sold, repairs, auto loot - and quests picked up and handed in. Hold the pause key at an NPC to do it yourself.",
        options = F.Options.Join({
            F.Options.Header("VENDORS", { key = "auto.headVendors", keywords = "vendor merchant shop" }),
            {
                key = "auto.skipGossip", type = "toggle", default = true,
                name = "Straight to the shop",
                desc = "An NPC who sells things opens the shop at once, without the extra \"let me browse your goods\" click.",
                keywords = "vendor merchant gossip skip browse goods shop open automatic click",
            },
            {
                key = "auto.skipGossipMode", type = "select", default = "only",
                requires = "auto.skipGossip",
                values = {
                    { "only",   "Only if that's all they offer" },
                    { "always", "Whenever they sell things" },
                },
                name = "Which NPCs",
                desc = "Some NPCs sell things AND offer more. \"Only if that's all\" leaves those to you; either way, hold the pause key to see the options. Innkeepers are never skipped, so you can always set your hearthstone.",
                keywords = "innkeeper hearthstone gossip options vendor only always",
            },
            {
                key = "auto.sellJunk", type = "toggle", default = true,
                name = "Sell junk",
                desc = "Gray items are sold when a shop opens.",
                keywords = "sell junk grey gray poor trash vendor automatic",
            },
            {
                key = "auto.repair", type = "toggle", default = true,
                name = "Repair",
                desc = "Everything you have on and in your bags is repaired when a shop that repairs opens.",
                keywords = "repair durability armor automatic vendor",
            },
            {
                key = "auto.repairGuild", type = "select", default = "own",
                requires = "auto.repair",
                values = {
                    { "own",   "My own gold" },
                    { "guild", "Guild bank first" },
                },
                name = "Pay with",
                desc = "Guild bank first uses guild repair money when your rank is allowed it, and your own gold otherwise.",
                keywords = "guild bank repair funds gold",
            },
            {
                key = "auto.report", type = "toggle", default = true,
                name = "Say what it did",
                desc = "A line in chat with what the junk sold for and what the repair cost.",
                keywords = "report chat message junk repair gold",
            },
            {
                key = "vendor.window.open", type = "select", default = "ours",
                values = { { "last", "The one I used last" }, { "ours", "ForeverForge" }, { "blizzard", "Blizzard's" } },
                name = "Shop window",
                desc = "Our shop window: buy any amount at once (AMOUNT on the item you point at), mouse-wheel pages, buyback, sell junk and repair buttons. Either window has a button to switch to the other (WOW UI on ours, ForeverForge on Blizzard's), and switching changes this setting: the window you switch to opens next time too.",
                keywords = "vendor merchant shop window blizzard switch open buy quantity bulk stack buyback",
            },
            {
                key = "vendor.window.rows", type = "slider", default = 6,
                min = 4, max = 10, step = 1,
                requires = "vendor.window.open",
                name = "Rows per page",
                desc = "Two items to a row. Blizzard's window shows 5; more rows means less page turning.",
                keywords = "vendor merchant rows items page size grid",
            },
            F.Options.Scale("vendor.window.scale", {
                requires = "vendor.window.open",
                name = "Shop window scale",
                desc = "Grows or shrinks the shop window from its top-left corner.",
                keywords = "vendor merchant scale size zoom window",
            }),
            {
                key = "vendor.buy.confirmAbove", type = "select", default = "150",
                requires = "vendor.window.open",
                values = {
                    { "never", "Never" },
                    { "10",    "10 gold or more" },
                    { "50",    "50 gold or more" },
                    { "150",   "150 gold or more (like Blizzard)" },
                    { "500",   "500 gold or more" },
                },
                name = "Ask before a right-click buy of",
                desc = "Right-clicking something this expensive in our shop window asks first. Things bought with tokens always ask; the quantity window's BUY button is its own confirmation.",
                keywords = "vendor merchant confirm expensive buy popup high cost",
            },
            {
                key = "vendor.window.reset", type = "action", text = "RESET", variant = "ghost", width = 120,
                requires = "vendor.window.open",
                name = "Reset shop window position",
                desc = "Put the shop window back at the top left of the screen.",
                keywords = "vendor merchant reset position move lost",
                onClick = function() F.Vendor.Window:ResetPosition() end,
            },
        }, F.Vendor.SchemaOptions(),
        -- Where to buy (UI/ShopFinder.lua + Core/Shops.lua, 2.9.0).
        F.ShopFinder and F.ShopFinder.SchemaOptions() or {}, {
            F.Options.Header("LOOTING", { key = "auto.headLooting", keywords = "loot" }),
            {
                key = "auto.autoLoot", type = "toggle", default = true,
                name = "Auto loot",
                desc = "Everything in a corpse or chest goes straight to your bags. This is the game's own Auto Loot option (Options \194\187 Controls), here for convenience: clicking it switches the game's. Faster auto loot below works whenever the game auto loots, and has its own switch.",
                keywords = "auto loot autoloot corpse chest pick up",
            },
            {
                key = "auto.fastLoot", type = "toggle", default = true,
                name = "Faster auto loot",
                desc = "Takes everything in one go the instant the corpse's contents arrive, instead of item by item, and skips the loot window when it isn't needed. The window still opens when something needs you: bags too full, a group roll, master loot, a bind-on-pickup item. Type /forge loot to see how long your last loots took.",
                keywords = "faster fast speedy quick loot autoloot speed instant window",
            },
            {
                key = "auto.fastLootBop", type = "toggle", default = false, requires = "auto.fastLoot",
                name = "Take bind-on-pickup items when solo",
                desc = "When you are not in a group, bind-on-pickup items are taken without asking - they could only ever go to you. Off, the game asks first and the loot window opens.",
                keywords = "bind on pickup bop soulbound confirm loot solo ask popup",
            },
            -- Core/FastLoot.lua (FL.SayFull, 2.9.5, Parzival 11-19).
            {
                key = "auto.lootFullGap", type = "slider", default = 4, requires = "auto.fastLoot",
                labels = F.FastLoot and F.FastLoot.FULL_GAP_LABELS
                    or { "Every time", "Every 10 sec", "Every 30 sec", "Once a minute", "Every 2 min", "Every 5 min", "Every 10 min", "Off" },
                valueWidth = 96, width = 280,
                name = "Bags full while looting",
                desc = "How often chat says \"couldn't take everything - the rest is still on the corpse\" when your bags are full while looting: at most once in this time for each reason. All the way right turns it off; all the way left says it on every corpse.",
                keywords = "loot bags full inventory couldn't take everything corpse message chat spam often off every time once a minute throttle",
            },
            F.Options.Header("QUESTS", { key = "auto.headQuests", keywords = "quest" }),
            {
                key = "autoQuest.enabled", type = "toggle", default = false,
                name = "Automate quests",
                desc = "Accept and turn in quests automatically when you talk to a quest giver.",
                keywords = "auto quest accept turn in complete hand in automate autoquest faq",
            },
            {
                key = "autoQuest.accept", type = "toggle", default = true,
                requires = "autoQuest.enabled",
                name = "Accept new quests",
                desc = "Pick up quests NPCs offer, and quests your group members share with you. Stops and tells you when the quest log is full.",
                keywords = "auto accept pick up new quest shared share party group",
            },
            -- Core/AutoQuest.lua, "Share quests / join escorts" (Walord 11-07):
            -- kept together, right under accepting.
            {
                key = "autoQuest.share", type = "select", default = "off",
                values = {
                    { "off",   "Off" },
                    { "party", "In a party" },
                    { "raid",  "In a party or raid" },
                },
                name = "Share quests you accept",
                desc = "Every quest you accept goes to your group by itself, a moment later - only to those who don't have it yet. Members with ForeverForge's Automate quests on take it right away. A quest someone shared with you isn't shared back, and the game's \"already on that quest\" lines stay out of chat. Works with Automate quests off too.",
                keywords = "share quest party raid group push auto share accept others friends multibox",
            },
            {
                key = "autoQuest.escort", type = "toggle", default = true,
                requires = "autoQuest.enabled",
                name = "Join escort quests",
                desc = "When someone in your group starts an escort (\"X has started this quest. Do you want to join?\"), say yes for you - unless your quest log is full or you hold the pause key.",
                keywords = "escort quest join accept confirm party group started",
            },
            {
                key = "autoQuest.turnIn", type = "toggle", default = true,
                requires = "autoQuest.enabled",
                name = "Turn in finished quests",
                desc = "Hand in quests you have finished. Unfinished ones are skipped, so they don't block the rest of the NPC's list.",
                keywords = "auto turn in complete hand in finish quest",
            },
            {
                key = "autoQuest.forever", type = "select", default = "none",
                requires = "autoQuest.enabled",
                values = {
                    { "none",   "Leave to me" },
                    { "turnin", "Turn in only" },
                    { "all",    "Accept and turn in" },
                },
                name = "Forever's new quests",
                desc = "Quests Forever added that were not in the original game. Leave to me automates original quests only.",
                keywords = "forever custom new quests classic only filter",
            },
            {
                key = "autoQuest.reward", type = "select", default = "manual",
                requires = "autoQuest.enabled",
                parent = "autoQuest.turnIn",   -- redrawn when Turn in changes
                enabledIf = function(s) return s:Get("autoQuest.turnIn", true) end,
                values = {
                    { "manual", "Let me pick" },
                    { "value",  "Highest sell price" },
                    { "upgrade", "Best upgrade" },
                },
                name = "Reward choice",
                desc = "When a quest offers a choice of rewards: stop and let you choose, take the one worth the most at a vendor, or take the biggest upgrade for you (the highest sell price when none is an upgrade).",
                keywords = "quest reward choice pick select sell price vendor value upgrade best gear",
            },
            -- Core/AutoQuest.lua (AQ.AltReward): only asked when Auto quest
            -- picks a reward itself (turning in, Reward choice not "Let me
            -- pick"), so the row is active only then. Its own enabledIf, which
            -- altRow keeps, adds the alt master switch; the parent line redraws
            -- it when Reward choice changes.
            altRow({
                key = "autoQuest.altRewards", type = "toggle", default = true,
                requires = "autoQuest.enabled",
                parent = "autoQuest.reward",
                enabledIf = function(s)
                    return s:Get("alts.enabled", true) ~= false and s:Get("autoQuest.turnIn", true)
                        and s:Get("autoQuest.reward", "manual") ~= "manual"
                end,
                name = "Stop for rewards your alts could use",
                desc = "When Reward choice picks for you and a reward is an upgrade for one of your alts (and none is for you), Auto quest leaves the pick to you and says which alt it suits.",
                keywords = "auto quest reward choice alt alts upgrade stop pick other characters",
            }),
            -- Core/AutoQuest.lua (plan WORLD-03): opt-in. When nothing is an
            -- upgrade for you, take the bind-on-equip reward that is one for
            -- your focus alt (instead of stopping) and say so.
            altRow({
                key = "autoQuest.altRewardPick", type = "toggle", default = false,
                requires = "autoQuest.enabled",
                parent = "autoQuest.reward",
                enabledIf = function(s)
                    return s:Get("alts.enabled", true) ~= false and s:Get("autoQuest.turnIn", true)
                        and s:Get("autoQuest.reward", "manual") ~= "manual"
                end,
                name = "Take rewards for your focus alt",
                desc = "When no reward is an upgrade for you but a bind-on-equip one is for your focus alt, Auto quest takes that one and says \"took Robe of Power for Brandy Mae\". Off: it stops and lets you pick.",
                keywords = "auto quest reward choice alt alts focus take pick upgrade boe other characters",
            }),
            {
                key = "autoQuest.skipTrivial", type = "toggle", default = false,
                requires = "autoQuest.enabled",
                name = "Skip gray quests",
                desc = "Don't pick up quests that are gray (trivial) for your level.",
                keywords = "grey gray trivial low level skip quests",
            },
            {
                key = "autoQuest.vendor", type = "toggle", default = true,
                requires = "autoQuest.enabled",
                name = "Open the vendor afterwards",
                desc = "At a vendor who also has quests, sort the quests out first, then open the shop.",
                keywords = "vendor merchant shop buy sell open quest",
            },
            {
                key = "autoQuest.bypass", type = "select", default = "shift",
                values = {
                    { "shift", "Shift" },
                    { "ctrl",  "Ctrl" },
                    { "alt",   "Alt" },
                    { "none",  "None" },
                },
                name = "Hold to pause",
                desc = "Hold this key while talking to an NPC to do everything on this page yourself: quests, the shop, junk and repairs.",
                keywords = "bypass modifier pause shift ctrl alt skip automation",
            },
            {
                key = "autoQuest.debug", type = "toggle", default = false,
                requires = "autoQuest.enabled",
                name = "Explain in chat",
                desc = "Print what auto quest is doing and why. For tracking down a quest it gets wrong.",
                keywords = "debug chat log explain auto quest",
            },
            F.Options.Header("NPCS", { key = "auto.headNpcs", keywords = "npc portrait voice talk read aloud" }),
            {
                key = "general.npcBust", type = "toggle", default = false,
                name = "Portrait flies in",
                desc = "When you talk to a shopkeeper or trainer, their 3D bust flies from where you clicked them into the window's portrait.",
                keywords = "npc portrait bust model animation fly zoom vendor merchant trainer",
            },
            {
                key = "narrate.enabled", type = "toggle", default = false,
                name = "Read NPC text aloud",
                desc = "NPCs speak their words in the game's text-to-speech voices: gossip, quest text and books. Stops when the window closes.",
                keywords = "voice tts text to speech read aloud narrate narration quest gossip book accessibility",
            },
            {
                key = "narrate.maleVoice", type = "select", default = -1, requires = "narrate.enabled",
                values = function() return F.Narrator.VoiceValues() end,
                name = "Voice for men",
                desc = "The voice male NPCs (and books) read in. Game default = Options > Accessibility > Text to Speech.",
                keywords = "voice male man tts",
            },
            {
                key = "narrate.femaleVoice", type = "select", default = -1, requires = "narrate.enabled",
                values = function() return F.Narrator.VoiceValues() end,
                name = "Voice for women",
                desc = "The voice female NPCs read in. Game default = the game's alternate voice.",
                keywords = "voice female woman tts",
            },
            {
                key = "narrate.rate", type = "slider", default = 0, min = -10, max = 10, step = 1,
                requires = "narrate.enabled",
                name = "Reading speed",
                desc = "0 is normal; lower is slower.",
                keywords = "voice speed rate tts",
            },
            {
                key = "narrate.volume", type = "slider", default = 100, min = 0, max = 100, step = 5, unit = "%",
                requires = "narrate.enabled",
                name = "Voice volume",
                keywords = "voice volume loud tts",
            },
            {
                key = "narrate.gossip", type = "toggle", default = true, requires = "narrate.enabled",
                name = "Read greetings and gossip",
                keywords = "voice gossip greeting tts",
            },
            {
                key = "narrate.quests", type = "toggle", default = true, requires = "narrate.enabled",
                name = "Read quest text",
                desc = "The offer, progress and reward pages.",
                keywords = "voice quest tts",
            },
            {
                key = "narrate.books", type = "toggle", default = true, requires = "narrate.enabled",
                name = "Read books and letters",
                keywords = "voice book letter plaque item text tts",
            },
            {
                key = "narrate.preferRecordings", type = "toggle", default = true, requires = "narrate.enabled",
                name = "Let Forever Voiceover speak first",
                desc = "With the Forever Voiceover addon installed, lines it has a real recording for (a voice per race and gender) play that instead; the rest are read here.",
                keywords = "voice forever voiceover recording race gender forevervo fvo",
            },
            {
                key = "narrate.keepTalking", type = "toggle", default = false, requires = "narrate.enabled",
                name = "Keep reading after the window closes",
                desc = "Off: closing the window (or auto quest finishing it) stops the voice.",
                keywords = "voice stop close tts",
            },
            {
                key = "narrate.test", type = "action", text = "TEST VOICES", requires = "narrate.enabled",
                name = "Try the voices",
                desc = "Reads a line in the voice for men, then the one for women.",
                keywords = "voice test tts",
                onClick = function() F.Narrator.Test() end,
            },
        }),
    },
    {
        -- Core/Tweaks.lua and Core/Supplies.lua.
        key = "tweaks",
        name = "Tweaks",
        desc = "Small changes to how the game behaves. Each is off until you turn it on, except the flight timer, the world refresh notice, the marks on Forever's new quests, the low supply warnings, keeping your best ammo loaded and the class buff and XP food reminders.",
        options = {
            F.Options.Header("OTHER PLAYERS", { key = "tweaks.headPlayers", keywords = "duel resurrect summon" }),
            {
                key = "tweaks.declineDuels", type = "toggle", default = false,
                name = "Decline duels",
                desc = "Duel requests are turned down for you. A line in chat says who asked.",
                keywords = "duel decline refuse block auto pvp challenge request",
            },
            {
                key = "tweaks.acceptRes", type = "toggle", default = false,
                name = "Accept resurrection",
                desc = "A player's resurrection is accepted for you as soon as the game allows it. If they are still in a fight, or ForeverForge can't tell exactly who they are (someone in your group, your target or focus, or under the mouse), it waits for your click, so you don't stand up in the middle of a fight.",
                keywords = "resurrect resurrection res rez revive accept auto dead death",
            },
            {
                key = "tweaks.acceptSummon", type = "toggle", default = false,
                name = "Accept summons",
                desc = "A summon is accepted 3 seconds after it comes in, so you can still see it and decline. In combat it waits until the fight is over.",
                keywords = "summon summoning warlock meeting stone accept auto ritual",
            },
            F.Options.Header("FLIGHTS", { key = "tweaks.headFlights", keywords = "flight taxi gryphon wind rider" }),
            {
                -- Core/FlightTimer.lua.
                key = "tweaks.flightTimer", type = "toggle", default = true,
                name = "Flight timer",
                desc = "On a flight, a small window shows where you're going and how long until you land. A route you haven't flown before counts up instead, and its time is saved when you land, so next time it counts down. Drag the window to move it.",
                keywords = "flight timer taxi gryphon wind rider flight master countdown arrive land stopwatch travel",
            },
            {
                key = "tweaks.flightReset", type = "action", text = "RESET", variant = "ghost", width = 120,
                requires = "tweaks.flightTimer",
                name = "Put the flight timer back",
                desc = "Moves the window back to the top of the screen.",
                keywords = "flight timer position reset move",
                onClick = function() F.Config:GetStore("core"):Set("tweaks.flightPos", nil) end,
            },
            {
                -- Core/WorldRefresh.lua.
                key = "tweaks.worldRefresh", type = "toggle", default = true,
                name = "World refresh notice",
                desc = "Group with someone on another layer and the game counts down to moving you to theirs. Instead of Blizzard's small note above the chat, the countdown shows at the top center of the screen with a REFRESH NOW button, to move at once (out of combat).",
                keywords = "world refresh layer layering shard phase group party countdown refresh now move",
            },
            F.Options.Header("SCREEN", { key = "tweaks.headScreen", keywords = "error camera zoom" }),
            {
                key = "tweaks.hideErrors", type = "toggle", default = false,
                name = "Hide combat error spam",
                desc = "The red \"Not enough rage\", \"Ability is not ready yet\", \"Out of range\" and \"You are facing the wrong way\" messages stop showing in the middle of the screen, voice lines too. Quest progress and other messages still show.",
                keywords = "error errors red message spam hide not enough rage energy mana range facing cooldown uierrorsframe",
            },
            {
                key = "tweaks.hideErrorsWhich", type = "select", default = "combat",
                requires = "tweaks.hideErrors",
                values = {
                    { "combat", "Only combat errors" },
                    { "all",    "Every red error" },
                },
                name = "Which errors",
                desc = "Every red error also hides ones like \"Inventory is full\". Quest progress and other yellow messages always show.",
                keywords = "error errors red all every combat",
            },
            {
                key = "tweaks.cameraZoom", type = "custom",
                name = "Camera zoom",
                desc = "How far the mouse wheel zooms the camera out, from first person to as far as the game allows - past the end of Blizzard's own slider. DEFAULT puts Blizzard's distance back.",
                keywords = "camera zoom distance max maximum far out view scroll wheel first person",
                height = function() return 50 end,
                build = function(row) return F.Tweaks.BuildCameraRow(row) end,
            },
            {
                -- Core/Tweaks.lua (2.9.0).
                key = "tweaks.lootSparkles", type = "toggle", default = false,
                name = "Loot sparkles",
                desc = "Quest items you can loot sparkle again, as in the original game, so you don't walk past them (quest givers sparkle too - the game uses one setting for both). WoW Forever draws an outline on them instead and shows the outline or the sparkle, never both, so this turns the game's Outline Mode off while it's on - also a second after a graphics preset puts the outline back. Off: your outline setting comes back; the game only drops the sparkle after you restart it (a /reload isn't enough).",
                keywords = "loot sparkle sparkles glitter shine glow quest item object outline mode highlight graphics lootable find",
            },
            F.Options.Header("QUESTS", { key = "tweaks.headQuests", keywords = "quest level forever new" }),
            {
                key = "tweaks.questLevels", type = "toggle", default = false,
                name = "Quest levels in NPC windows",
                desc = "The quests an NPC offers show their level in front of the name: \"[12] The Defias Brotherhood\".",
                keywords = "quest level levels gossip greeting npc list number",
            },
            {
                -- Core/QuestMarks.lua (2.9.0).
                key = "tweaks.foreverQuests", type = "toggle", default = true,
                name = "Mark Forever's new quests",
                desc = "Quests that are new in WoW Forever - not in the original game - get a small purple diamond and a faint purple band in your quest log and in the lists of quests NPCs offer. The game numbers every original quest below 10,000 and Forever's own far above, so this is always right.",
                keywords = "forever new quest quests mark marker tint color purple diamond quest log gossip greeting npc list original classic",
            },
            {
                -- UI/LibraryBooks.lua + Core/Library.lua (2.9.0).
                key = "tweaks.libraryBooks", type = "action", text = "OPEN", variant = "ghost", width = 120,
                name = "Library books",
                desc = "WoW Forever's collectible books: which you've turned in, which are in your bags, where to find the rest (SHOW ME puts a map pin on it) and the neck, ring and other rewards for 10, 20, 25 and 35 books. Also /forge books, /ffbooks or the minimap button's right-click menu.",
                keywords = "library book books collect collection librarian friend of the library garion wendell owen thadd neck ring reward tracker",
                onClick = function() if F.LibraryBooks then F.LibraryBooks:Open() end end,
            },
            F.Options.Header("LOW SUPPLY WARNINGS", { key = "supply.head", keywords = "low supply supplies warning ammo reagent durability load slot pet food" }),
            {
                key = "supply.ammo", type = "toggle", default = true,
                name = "Low ammo",
                desc = "A note on screen and in chat when your arrows or bullets run low (bows, guns and crossbows). Once as they run low and once after you log in. In a fight it waits until the fight is over.",
                keywords = "ammo ammunition arrows bullets quiver low warning hunter bow gun crossbow",
            },
            {
                key = "supply.ammoBelow", type = "slider", default = 200,
                min = 50, max = 1000, step = 50,
                requires = "supply.ammo",
                name = "Ammo warning below",
                desc = "The UI module's Shoot pill turns its ammo count amber below this too.",
                keywords = "ammo arrows bullets threshold count low",
            },
            {
                key = "supply.loadAmmo", type = "toggle", default = true,
                name = "Keep your best ammo loaded",
                desc = "A bow, gun or crossbow only shoots the ammo in the ammo slot of your character screen. When that slot is empty, your arrows or bullets there run out, or you carry better ones, the best you can use goes in for you, with a line in chat. In a fight it waits until the fight is over.",
                keywords = "ammo ammunition arrows bullets slot load loaded equip best better hunter bow gun crossbow character screen",
            },
            -- Core/Supplies.lua (SU.PetFood, 2.9.0): food your pet eats.
            {
                key = "supply.petFood", type = "toggle", default = true,
                name = "Low pet food",
                desc = "Hunters: a note on screen and in chat when the food your pet eats runs low in your bags (counted while your pet is out - the game says what it can eat). The chat line names the nearest vendor known to sell food it eats (Where to buy, Alt-V). Once as it runs low and once after you log in. In a fight it waits until the fight is over.",
                keywords = "pet food hunter feed pet meat fish bread cheese fruit fungus low warning diet happiness happy vendor shop",
            },
            {
                key = "supply.petFoodBelow", type = "slider", default = 10,
                min = 2, max = 60, step = 1,
                requires = "supply.petFood",
                name = "Pet food warning below",
                keywords = "pet food threshold count low hunter",
            },
            {
                key = "supply.reagents", type = "toggle", default = true,
                name = "Low reagents",
                desc = "Soul shards for warlocks, and the reagents for spells you know: an Ankh for Reincarnation, Runes of Teleportation, Flash Powder for Vanish and the like.",
                keywords = "reagent reagents soul shard shards ankh rune teleportation flash powder symbol divinity seed low warning",
            },
            {
                key = "supply.reagentsBelow", type = "slider", default = 3,
                min = 1, max = 20, step = 1,
                requires = "supply.reagents",
                name = "Reagent warning below",
                keywords = "reagent shards threshold count low",
            },
            {
                key = "supply.durability", type = "toggle", default = true,
                name = "Worn gear",
                desc = "A note when something you wear is about to break, so you can repair first.",
                keywords = "durability repair broken worn gear armor low warning",
            },
            {
                key = "supply.durabilityBelow", type = "slider", default = 25,
                min = 5, max = 75, step = 5, unit = "%",
                requires = "supply.durability",
                name = "Durability warning below",
                keywords = "durability repair threshold percent low",
            },
            -- Core/Supplies.lua (SU.AltDurabilityLine): once per login.
            altRow({
                key = "supply.altDurability", type = "toggle", default = true,
                requires = "supply.durability",
                name = "Say when an alt's gear is worn",
                desc = "Once at login: which of your alts had gear under the warning above when last played.",
                keywords = "durability repair alt alts gear worn broken login other characters",
            }),
            {
                key = "supply.check", type = "action",
                text = "CHECK NOW", variant = "ghost", width = 120,
                name = "Check my supplies",
                desc = "Shows every warning that applies right now.",
                keywords = "low supply check test ammo reagents durability",
                onClick = function() F.Supplies.CheckNow() end,
            },
            -- Core/Reminders.lua (2.9.10, Wohee): class buffs and XP food.
            F.Options.Header("REMINDERS", { key = "tweaks.headRemind", keywords = "reminder buff missing self buff class xp food well fed" }),
            {
                key = "tweaks.buffRemind", type = "toggle", default = true,
                name = "Class buff reminders",
                desc = "A note on screen and in chat when a buff your class keeps up is missing: an Aspect, Arcane Intellect and an Armor, Power Word: Fortitude and Inner Fire, Mark of the Wild, a Blessing and an Aura, Lightning or Water Shield, poison on a rogue's weapons. Only spells you know. Once as it goes missing and once after you log in. Never while you're mounted, dead, on a flight or in a vehicle, and a few seconds after a loading screen or coming back to life.",
                keywords = "buff reminder missing self buff aspect arcane intellect armor frost ice mage molten demon skin fel fortitude inner fire mark of the wild thorns blessing aura righteous fury lightning water shield battle shout poison rogue",
            },
            {
                key = "tweaks.buffPick", type = "custom", requires = "tweaks.buffRemind",
                name = "Buffs to remind you of",
                desc = "Your class's buffs. Untick one to never hear about it. The optional ones are off until you tick them.",
                keywords = "buff reminder which tick optional thorns righteous fury battle shout tank",
                height = function() return F.Reminders.PickRowHeight() end,
                build = function(row) return F.Reminders.BuildPickRow(row) end,
            },
            {
                key = "tweaks.buffRemindRested", type = "toggle", default = true, requires = "tweaks.buffRemind",
                name = "Not while resting in a city or inn",
                desc = "No buff reminders while the game says you're resting.",
                keywords = "buff reminder resting city inn town quiet",
            },
            {
                key = "tweaks.buffRemindFights", type = "toggle", default = false, requires = "tweaks.buffRemind",
                name = "Also in fights (needs the buff tracked in /cdm and ForeverForge UI)",
                desc = "No addon can read your buffs in a fight on WoW Forever. Blizzard's Cooldown Manager still shows the buffs you track in it (/cdm » Tracked Buffs), and ForeverForge UI reads those as on or off - so a tracked buff that drops mid-fight gets a note. Buffs not tracked there are never mentioned in a fight.",
                keywords = "buff reminder combat fight cdm cooldown manager tracked buffs procs",
            },
            {
                key = "tweaks.buffRemindSound", type = "toggle", default = false, requires = "tweaks.buffRemind",
                name = "Play a sound with buff reminders",
                keywords = "buff reminder sound alert",
            },
            {
                key = "tweaks.buffRemindCheck", type = "action", requires = "tweaks.buffRemind",
                text = "CHECK NOW", variant = "ghost", width = 120,
                name = "Check my buffs",
                desc = "Names every buff on your list that's missing right now (out of combat).",
                keywords = "buff reminder check test missing",
                onClick = function()
                    local said, why = F.Reminders.Check(true)
                    if not said then
                        F.Print(why == "combat" and "buff reminders: try again once this fight is over."
                            or ("buff reminders: not now (" .. tostring(why) .. ")."))
                    elseif #said == 0 then
                        F.Print("no buffs missing.")
                    end
                end,
            },
            {
                key = "tweaks.xpFood", type = "toggle", default = true,
                name = "XP food reminder",
                desc = "When you carry food that gives Forever's experience buff (Well Fed) and you don't have it, a small note with a button: click it to eat the cheapest one you carry. Out of combat and not resting only; it hides in a fight, when you're fed, and while eating.",
                keywords = "xp food experience buff well fed eat reminder button bonus leveling",
            },
            {
                key = "tweaks.xpFoodBelowMax", type = "toggle", default = true, requires = "tweaks.xpFood",
                name = "Only below the top level",
                keywords = "xp food max level cap",
            },
            {
                key = "tweaks.xpFoodSound", type = "toggle", default = false, requires = "tweaks.xpFood",
                name = "Play a sound with the XP food reminder",
                keywords = "xp food sound alert",
            },
        },
    },
    {
        -- Core/Upgrade.lua, Core/Inventory.lua and Core/Accounts.lua.
        key = "upgrades",
        name = "Upgrades",
        desc = "Arrows on gear that beats what you wear, the stats that decide it, and who else of your characters has an item - on this account and your others.",
        options = {
            F.Options.Header("UPGRADE ARROWS", { key = "upgrades.head", keywords = "upgrade arrow better gear" }),
            {
                key = "upgrades.bags", type = "toggle", default = true,
                name = "Show upgrade arrows in bags",
                desc = "A green arrow on gear in your bags that is better than what you wear and that you can wear now. Judged on the stats ranked below.",
                keywords = "upgrade arrow green bags better gear stats compare equip",
            },
            {
                key = "upgrades.quests", type = "toggle", default = true,
                name = "Show upgrade arrows on quest rewards",
                desc = "The same arrows on the rewards in the quest window and the quest log.",
                keywords = "upgrade arrow green quest reward choice better gear",
            },
            -- Core/AutoQuest.lua (F.WorldAlts:RewardFor).
            altRow({
                key = "upgrades.questAlts", type = "toggle", default = true,
                name = "Show which of your alts a quest reward suits",
                desc = "A small arrow in the alt's color on a quest reward that suits your focus alt, or the alt it's the biggest upgrade for. Point at the reward for the alt's name. Bind-on-pickup rewards only count for an alt that hasn't done the quest.",
                keywords = "quest reward alt alts upgrade badge arrow focus other characters",
            }),
            -- ForeverForge Bags (Widgets/ItemButton.lua): the focus alt's arrow.
            altRow({
                key = "upgrades.bagsFocus", type = "toggle", default = true,
                name = "Arrows for your focus alt in the bags",
                desc = "A second, smaller arrow in your focus alt's class color on bag items that are an upgrade for it (Core \194\187 Your characters \194\187 Focus alt). Point at the item for the alt and what it would replace.",
                keywords = "upgrade arrow focus alt alts bags class color second other characters",
            }),
            {
                key = "upgrades.worse", type = "toggle", default = false,
                name = "Red arrows on worse gear",
                desc = "Also a red down arrow on gear that is worse than what you wear.",
                keywords = "downgrade arrow red worse gear",
            },
            -- Moved here from Auction's settings (1.28): the bags, quest
            -- rewards, Auto quest and Auction's upgrade columns all use them.
            F.Options.Header("STATS TO COMPARE", { key = "upgrades.statsHead", keywords = "upgrade stat rank priority" }),
            {
                key = "upgrades.statsFor", type = "custom", bare = true, fullWidth = true,
                name = "Stats for",
                keywords = "upgrade stat rank priority alt alts other character stats for warlock spell power class default",
                height = function() return (#statsCandidates() > 0) and STATS_ROW_H or 0 end,
                build = function(row) return buildStatsFor(row) end,
            },
            {
                key = "upgrades.stat1", type = "select", default = upgradeRank(1), values = upgradeStats(),
                get = statGet(1), set = statSet(1),
                name = "First stat",
                desc = "Decides better or worse. DPS / Armor uses DPS for weapons and armor for everything else. When it's a tie, the second stat decides, then the third. Spell damage by school (Fire, Frost, Shadow...) also counts damage for all spells, read from the item's text.",
                keywords = "upgrade stat rank priority first dps armor arrow auction compare spell damage school fire frost arcane shadow nature holy resistance",
            },
            {
                key = "upgrades.stat2", type = "select", default = upgradeRank(2), values = upgradeStats(),
                get = statGet(2), set = statSet(2),
                name = "Second stat",
                keywords = "upgrade stat rank priority second stamina arrow auction compare spell damage school resistance",
            },
            {
                key = "upgrades.stat3", type = "select", default = upgradeRank(3), values = upgradeStats(),
                get = statGet(3), set = statSet(3),
                name = "Third stat",
                keywords = "upgrade stat rank priority third strength agility intellect main arrow auction compare spell damage school resistance",
            },
            F.Options.Header("YOUR OTHER CHARACTERS", { key = "inventory.head", keywords = "alt alts characters count" }),
            -- 2.0: "Show items on your other characters in tooltips"
            -- (inventory.tooltip) moved to Your characters » Tooltips as
            -- alts.tooltip; a saved "off" carries over once (Core/AltTooltip.lua).
            {
                key = "alts.open", type = "action", text = "YOUR CHARACTERS", variant = "ghost", width = 170,
                name = "Your characters",
                desc = "Which characters count, your bank character, how far ahead gear for each alt counts and its color in the bags - on their own page.",
                keywords = "alt alts characters other characters bank alt mule include level window color manage",
                onClick = function() if F.AltsPage then F.AltsPage:Open() end end,
            },
            -- Core/Accounts.lua.
            F.Options.Header("OTHER ACCOUNTS", { key = "accounts.head", keywords = "account accounts other second alt link sync" }),
            {
                key = "accounts.list", type = "custom", bare = true, fullWidth = true,
                name = "Linked accounts",
                keywords = "account accounts other linked rename unlink refresh characters gold",
                height = function() return F.Accounts:PanelHeight() end,
                build = function(row) return F.Accounts:BuildPanel(row) end,
            },
            {
                key = "accounts.link", type = "action", text = "LINK ANOTHER ACCOUNT", variant = "primary", width = 220,
                name = "Link another account",
                desc = "Shows a code. With a character of each account online - of the same faction, since addon messages don't cross factions - type this character's name and the code on the other account. You only do this once.",
                keywords = "account accounts link code other second pair connect",
                onClick = function() F.Accounts:ShowLinkCode() end,
            },
            {
                key = "accounts.enter", type = "action", text = "ENTER A LINK CODE", width = 220,
                name = "Enter a link code",
                desc = "On the other account: the name of the character showing the code, then the code. Use a character of the same faction as that one.",
                keywords = "account accounts link code enter type other pair connect",
                onClick = function() F.Accounts:ShowEnterCode() end,
            },
            {
                key = "accounts.copy", type = "action", text = "COPY MY CHARACTERS", width = 220,
                name = "Copy my characters",
                desc = "A line of text with this account's characters, their gold and item counts, to paste on your other account. No link needed, and it works across factions.",
                keywords = "account accounts copy export string characters gold other",
                onClick = function() F.Accounts:ShowCopy() end,
            },
            {
                key = "accounts.paste", type = "action", text = "PASTE FROM ANOTHER ACCOUNT", width = 240,
                name = "Paste from another account",
                desc = "Paste what COPY MY CHARACTERS gave on the other account. Pasting again later updates it.",
                keywords = "account accounts paste import string characters gold other",
                onClick = function() F.Accounts:ShowPaste() end,
            },
            {
                key = "accounts.sync", type = "toggle", default = false,
                name = "Sync with linked accounts automatically",
                desc = "Whenever a character of the same faction on a linked account is online at the same time as you, the two swap gold and item counts in the background. Off: only pasting updates them.",
                keywords = "account accounts sync automatic link update other",
            },
            -- Core/Accounts.lua (sync v2). The copy window names this row
            -- ("turn off sharing character details").
            altRow({
                key = "accounts.syncDetails", type = "toggle", default = true,
                name = "Share character details",
                desc = "Linked accounts also get each character's gear, level, free bag space, professions, mailbox counts, auctions and macro names, each with how old it is. Off: gold and item counts only, as before.",
                keywords = "account accounts sync share details gear professions mail auctions alt alts linked",
            }),
            altRow({
                key = "accounts.syncFull", type = "toggle", default = false,
                requires = "accounts.syncDetails",
                name = "Also share reputation, quests and known recipes",
                desc = "Turn this on on both accounts. Adds each character's reputation, open quests and the recipes it knows. Completed quests, letters, macro text and item names are never shared.",
                keywords = "account accounts sync full share reputation quests recipes alt alts linked",
            }),
        },
    },
    -- Core/Alts.lua + UI/AltsPage.lua (2.0 alt-aware, Walord 10-11): every
    -- alt setting, account-wide; modules ask core and keep none of their own.
    {
        key = "alts",
        name = "Your characters",
        desc = "Your other characters on this faction: which ones count, your bank character, gear for each alt and how old their info is. Shared by every character on this account.",
        hidden = not F.AltsPage,
        options = F.AltsPage and F.AltsPage:Options() or {},
    },
    -- Core/ItemTooltip.lua + UI/ItemTooltipPage.lua (Tybo + Walord, 10-06).
    {
        key = "itemTooltip",
        name = "Item tooltip",
        desc = "Build every item tooltip your way, line by line: what shows, when, in what order, with dividers, fonts and colors - and extra lines the suite has data for.",
        options = {
            {
                key = "itemtip.enabled", type = "toggle", default = false,
                name = "Build your own item tooltip",
                desc = "Every item's tooltip, line by line: hide what you don't need (two-hand, damage, durability, item level...), show some only while you hold Ctrl, durability only when damaged and requirements only when you don't meet them, move lines up or down, add dividers, fonts and colors, and extra lines like the vendor price the server really pays. It starts out exactly like Blizzard's. Off: Blizzard's tooltip as always. Comparison tooltips, recipes and items with gem sockets keep Blizzard's.",
                keywords = "item tooltip build custom lines hide remove order move divider font color durability requirements item level damage two-hand slot binds sell price vendor flavor ctrl",
            },
            {
                key = "itemtip.rows", type = "custom", bare = true, fullWidth = true, parent = "itemtip.enabled",
                name = "Item tooltip lines",
                keywords = "item tooltip lines rows order divider extra vendor price disenchant upgrade item id",
                height = function() return F.ItemTooltip and F.ItemTooltip.EditorHeight and F.ItemTooltip.EditorHeight() or 30 end,
                build = function(row) return F.ItemTooltip.BuildEditor(row) end,
            },
        },
    },
    -- Forever beta only: delete this page (and Core/BetaTest.lua) after it.
    {
        key = "betaTest",
        name = "Beta test",
        desc = "Things that only matter while Forever is in beta.",
        options = {
            {
                key = "betaTest.smallReporter", type = "toggle", default = false,
                name = "Small bug reporter",
                desc = "Blizzard's big Issue Reporter box becomes one small i button. Click it to report a bug; drag it anywhere.",
                keywords = "beta issue reporter bug report feedback small icon ptr",
            },
        },
    },
    {
        key = "windows",
        name = "Windows",
        desc = "Move Blizzard's windows: drag one by its title bar and it opens there from then on. And fade windows while you move, so you can see where you're going.",
        -- RESET first, then fading (it was missed at the bottom of the long
        -- window list), then unlocking Blizzard's windows.
        options = (function()
            local win, reset, out = F.Windows.SchemaOptions(), nil, {}
            for _, o in ipairs(win) do if o.key == "windows.reset" then reset = o end end
            if reset then out[#out + 1] = reset end
            for _, o in ipairs(F.MoveFade.SchemaOptions()) do out[#out + 1] = o end
            -- The note under a roll's item (Core/LootRoll.lua), right after
            -- the group loot roll's preview (or its row).
            local caption = {
                key = "lootRoll.altCaption", type = "toggle", default = true, indent = true,
                name = "Notes on loot rolls",
                desc = "One line under the item on a group loot roll: an upgrade for you, an upgrade for one of your alts, an alt whose profession uses it, or one who can disenchant it. Nothing about alts on bind-on-pickup loot.",
                keywords = "loot roll group need greed note caption upgrade alt alts profession disenchant",
            }
            for _, o in ipairs(win) do if o ~= reset then out[#out + 1] = o end end
            local at
            for i, o in ipairs(out) do
                if o.key == "windows.lootPreview" or (o.key == "windows.grouploot" and not at) then at = i end
            end
            if at then table.insert(out, at + 1, caption) else out[#out + 1] = caption end
            return out
        end)(),
    },
    {
        key = "updates",
        name = "Updates",
        desc = "Addons cannot reach the internet, so update hints come from other players running the suite.",
        options = {
            {
                key = "updates.peerCheck", type = "toggle", default = false,
                name = "Version checking",
                desc = "Compare versions with guild and group members and flag when someone has a newer build.",
                keywords = "update version outdated peer guild party",
            },
            {
                key = "updates.announce", type = "toggle", default = false,
                name = "Announce in chat",
                desc = "Print a chat message when a newer version is seen, not just the header pip.",
                keywords = "chat message notify update",
            },
        },
    },
    {
        key = "players",
        name = "Other players",
        desc = "See who else uses ForeverForge - handy when you're looking for a group (Krowe's idea).",
        options = {
            {
                key = "peers.share", type = "select", default = "user",
                values = { { "user", "That I use ForeverForge" }, { "all", "Which ForeverForge addons I use" }, { "none", "Nothing" } },
                name = "Let other players see",
                desc = "What your addon tells another ForeverForge player who asks - with a hidden addon message, never in chat. \"Which ForeverForge addons I use\" also lists them, with their versions. \"Nothing\" doesn't answer, and doesn't ask others either.",
                keywords = "share privacy other players who uses foreverforge group lfg",
            },
            {
                key = "peers.show", type = "toggle", default = false,
                name = "Show who uses ForeverForge",
                desc = "The ForeverForge logo in the corner of the tooltip of a player who uses it, and by their name on their LFG Bulletin Board posts. Hold Ctrl over them to see which ForeverForge addons they use, when they share that.",
                keywords = "tooltip mark lfg bulletin board group who uses foreverforge ctrl",
            },
            -- Help map WoW Forever (Core/Survey.lua): only once it's released.
            F.Survey and F.Survey.SchemaOption and F.Survey.SchemaOption() or nil,
        },
    },
    {
        key = "chatClean",
        name = "Chat cleanup",
        desc = "Hide politics, real-world news and talk that has nothing to do with the game from Trade, General, Say and Yell - in your chat only (Walord's idea). Plus a soft ignore: someone hidden in those chats while their whispers, guild, party and raid chat still come through.",
        options = {
            {
                key = "chatClean.enabled", type = "toggle", default = true,
                name = "Hide junk chat",
                desc = "Lines the rules below catch are hidden from your chat windows - the game's channels (General, Trade, LocalDefense...) and Say / Yell. Never whispers, guild, officer, party, raid, your own lines or channels you made. Nobody else is affected and nothing is reported.",
                keywords = "chat filter spam junk politics trade general hide block clean channel",
            },
            {
                key = "chatClean.sayYell", type = "toggle", default = true, requires = "chatClean.enabled",
                name = "Also in Say and Yell",
                desc = "The rules work on Say and Yell too (the town noise). Chat bubbles over heads still show - the game draws those. Off-topic and follow-ups stay with the channels, so role-play in Say is left alone.",
                keywords = "chat say yell town filter",
            },
            {
                key = "chatClean.exempt", type = "toggle", default = true, requires = "chatClean.enabled",
                name = "Never hide friends, guild and my group",
                desc = "Lines from your friends, guildmates and the people in your group are never hidden by the rules (soft ignore still applies to who you put on it).",
                keywords = "chat filter friends guild group party exempt",
            },
            {
                key = "chatClean.ownCrafts", type = "toggle", default = false,
                name = "Only my crafting in chat",
                desc = "Blizzard's Tradeskills chat is all or nothing. With this on, chat windows that show Tradeskills show only what YOU make (\"You create Linen Bandage.\"), not what everyone around you is making. Windows with Tradeskills off stay as they are.",
                keywords = "chat crafting craft tradeskills tradeskill create creates profession others spam",
            },
            F.Options.Header("RULES", { key = "chatClean.headRules", keywords = "chat rules words politics news slurs gold sellers links" }),
            {
                key = "chatClean.rules", type = "custom", bare = true, fullWidth = true, parent = "chatClean.enabled",
                name = "Rules and their words",
                keywords = "chat rules words politics news real world slurs hate gold sellers links game words",
                height = function() return F.ChatClean and F.ChatClean.RulesHeight and F.ChatClean.RulesHeight() or 30 end,
                build = function(row) return F.ChatClean.BuildRules(row) end,
            },
            {
                key = "chatClean.rants", type = "toggle", default = true, requires = "chatClean.enabled",
                name = "Hide long off-topic lines",
                desc = "A long line in Trade or General with nothing about the game in it - no item link, no LF / WTS, no class, dungeon, zone, gold, quest, level or profession word (or one of your game words above). Short chat (\"lol nice\", \"gz\") is never touched.",
                keywords = "chat off topic rant long political argument filter",
            },
            {
                key = "chatClean.rantWords", type = "slider", default = 12, min = 6, max = 30, step = 1, requires = "chatClean.rants",
                name = "Long means at least",
                desc = "How many words make a line long enough to be hidden as off-topic.",
                keywords = "chat off topic words length",
            },
            {
                key = "chatClean.followUps", type = "toggle", default = true, requires = "chatClean.enabled",
                name = "Hide the rest of the argument",
                desc = "Someone just hidden for politics, the news or off-topic: for 5 minutes, their channel lines (4+ words) that aren't about the game are hidden too.",
                keywords = "chat follow up argument reply filter",
            },
            F.Options.Header("WATCHING IT", { key = "chatClean.headWatch", keywords = "chat log hidden show troubleshoot" }),
            {
                key = "chatClean.echo", type = "toggle", default = false, requires = "chatClean.enabled",
                name = "Show each hidden line in chat",
                desc = "For checking the rules: every hidden line is printed as a ForeverForge line (in the chat tab picked in General \194\187 CHAT, the main chat unless you changed it), with the rule and word that caught it. Leave it off for the real thing - on, the junk just moves from Trade to our line.",
                keywords = "chat show hidden echo print troubleshoot debug",
            },
            {
                key = "chatClean.keepLog", type = "toggle", default = true, requires = "chatClean.enabled",
                name = "Keep a log of hidden lines",
                desc = "The last 500 hidden lines, kept with your settings (saved when you log out or /reload), so you can check later that nothing good was hidden.",
                keywords = "chat log hidden keep saved",
            },
            {
                key = "chatClean.log", type = "custom", bare = true, fullWidth = true,
                name = "Hidden lines",
                keywords = "chat log hidden lines last blocked",
                height = function() return F.ChatClean and F.ChatClean.LogHeight and F.ChatClean.LogHeight() or 30 end,
                build = function(row) return F.ChatClean.BuildLog(row) end,
            },
            F.Options.Header("SOFT IGNORE", { key = "chatClean.headSoft", keywords = "soft ignore player mute" }),
            {
                key = "chatClean.soft", type = "custom", bare = true, fullWidth = true,
                name = "Soft-ignored players",
                keywords = "soft ignore player mute hide trade general say yell whisper guild group",
                height = function() return F.ChatClean and F.ChatClean.SoftHeight and F.ChatClean.SoftHeight() or 30 end,
                build = function(row) return F.ChatClean.BuildSoft(row) end,
            },
        },
    },
    {
        key = "auction",
        name = "Auction house",
        desc = "Alerts for your own auctions.",
        options = {
            {
                key = "auction.saleSound", type = "toggle", default = true,
                name = "Cash register when an auction sells",
                desc = "Plays when the game reports one of your auctions has sold, wherever you are.",
                keywords = "auction ah sold sale sound cash register ka-ching money gold",
            },
            {
                key = "auction.sound", type = "select", default = "register",
                values = {
                    { "register", "Cash register" },
                    { "coins",    "Coin jingle" },
                },
                name = "Sound",
                desc = "The ForeverForge cash register, or Blizzard's loot coin jingle.",
                keywords = "auction sound register coins jingle",
            },
            {
                key = "auction.channel", type = "select", default = "Master",
                values = {
                    { "Master", "Master" },
                    { "SFX",    "Sound effects" },
                },
                name = "Volume channel",
                desc = "Master still plays with sound effects turned off.",
                keywords = "auction volume channel master sfx effects",
            },
            {
                key = "auction.test", type = "action",
                text = "TEST", variant = "ghost", width = 120,
                name = "Test the sound",
                desc = "Play it now with the settings above. Also /forge sale.",
                keywords = "auction test sound preview",
                onClick = function() F.AuctionAlert:Play(true) end,
            },
        },
    },
    {
        key = "blizzBags",
        name = "Blizzard bags",
        desc = "Move the game's own bag windows.",
        options = {
            {
                key = "blizzBags.unlocked", type = "toggle", default = false,
                name = "Unlock bags to move them",
                desc = "While on, drag any bag window to move the whole stack. Turn off to lock it in place. Also /forge bags.",
                keywords = "bags bag move unlock lock drag position backpack container",
            },
            {
                key = "blizzBags.reset", type = "action",
                text = "RESET", variant = "ghost", width = 120,
                name = "Reset bag position",
                desc = "Put the bags back in Blizzard's bottom-right corner. Also /forge bags reset.",
                keywords = "bags reset position default corner",
                onClick = function() F.BlizzardBags:Reset() end,
            },
        },
    },
    {
        key = "transfer",
        name = "Import & export",
        desc = "Copy settings from another character, or share them as text. Imports only ever change this character.",
        options = {
            {
                key = "transfer.panel", type = "custom", bare = true, fullWidth = true,
                name = "Import and export",
                keywords = "import export copy share profile character string transfer backup undo",
                height = function() return F.Transfer:PanelHeight() end,
                build = function(row) return F.Transfer:BuildPanel(row) end,
            },
        },
    },
    {
        key = "search",
        name = "Search",
        desc = "How the search box in the header behaves.",
        options = {
            {
                key = "search.showMissing", type = "toggle", default = true,
                name = "Include modules I don't have",
                desc = "Show matches from suite modules that aren't installed, so you can find out they exist.",
                keywords = "missing not installed discover results",
            },
        },
    },
}

-- One click to clear the screen (UI/ShowHide.lua; linda535 11-10): its rows
-- go into General, after "Usage on the settings logo".
do
    local SH = F.ShowHide
    local rows = SH and SH.Options and SH.Options() or {}
    for _, group in ipairs(CORE_SCHEMA) do
        if group.key == "general" and type(group.options) == "table" then
            local at = #group.options + 1
            for n, o in ipairs(group.options) do if o.key == "general.usageLogo" then at = n + 1 break end end
            for n, o in ipairs(rows) do table.insert(group.options, at + n - 1, o) end
        end
    end
end

--------------------------------------------------------------------- Bootstrap

--- The three upgrade stats moved from Auction's settings (upgrade.stat1-3)
--- to Core » Upgrades (upgrades.stat1-3) in 1.28. Copied once, straight in
--- the saved tables before core registers so the first read sees them: the
--- account default with the first character to load, and each character's
--- own pick the first time that character loads. Auction's old values are
--- left where they were.
--- Returns true when anything was copied.
local function moveUpgradeStats()
    local copied = false
    local function copy(settings)
        if type(settings) ~= "table" or type(settings.auction) ~= "table" then return end
        for i = 1, 3 do
            local v = F.GetPath(settings.auction, "upgrade.stat" .. i)
            if v ~= nil then
                if type(settings.core) ~= "table" then settings.core = {} end
                if F.GetPath(settings.core, "upgrades.stat" .. i) == nil then
                    F.SetPath(settings.core, "upgrades.stat" .. i, v)
                    copied = true
                end
            end
        end
    end
    local d = ForeverForgeDB
    if type(d) == "table" and not d.upgradeStatsMoved then
        copy(d.defaults)
        d.upgradeStatsMoved = true
    end
    local c = ForeverForgeCharDB
    if type(c) == "table" and not c.upgradeStatsMoved then
        copy(c.settings)
        c.upgradeStatsMoved = true
    end
    return copied
end

local loader = CreateFrame("Frame")
F.RegisterEvents(loader, "ADDON_LOADED", "PLAYER_LOGIN")

loader:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        -- Before the config layer creates it: no data yet = new to us.
        F.Setup.freshCharacter = (ForeverForgeCharDB == nil)
        -- Nothing saved at all yet: ForeverForge is new on this account.
        local freshInstall = type(ForeverForgeDB) ~= "table" or next(ForeverForgeDB) == nil
        F.Config:Initialize()

        -- Skins default (1.26.3): new installs start on the Blizzard skin;
        -- an account that already had ForeverForge keeps the look it had.
        -- Pinned once, as the account default, only where nothing chose a
        -- skin yet - a character's own pick is left alone.
        local d = ForeverForgeDB
        if type(d) == "table" and not d.skinDefaultSet then
            if not freshInstall then
                d.defaults = d.defaults or {}
                d.defaults.core = d.defaults.core or {}
                if F.GetPath(d.defaults.core, "general.skin") == nil then
                    F.SetPath(d.defaults.core, "general.skin", "forge")
                end
            end
            d.skinDefaultSet = true
        end

        moveUpgradeStats()

        F.Registry:Register("core", {
            name = "Core",
            version = F.VERSION,
            order = 1,
            schema = CORE_SCHEMA,
            addonName = ADDON,
        })

        -- The skin, now: after every core file, before any module's files
        -- and before any window exists. It holds until the next reload.
        M:ApplyLook(F.Config:GetStore("core"):Get("general.skin", "blizzard"))
        if F.Config:GetStore("core"):Get("general.highContrast", false) and M.ApplyContrast then
            M:ApplyContrast()
        end
        -- The text size (Waywatcher 11-22), before any window or module
        -- sizes a font: Core/Scale.lua F.TextSize.
        if F.TextSize then F.TextSize.Apply(true) end

    elseif event == "PLAYER_LOGIN" then
        F.Config:LateCheck()
        -- Settings that arrived late (LateCheck took a new table) get the
        -- upgrade stats copied now, not next session.
        if moveUpgradeStats() then
            F.Registry:Broadcast("FG_SETTING_CHANGED", "core", nil, nil)
        end
        if M.lookFailed then
            F.Print("the WoW Forever skin needs art this game client doesn't have (" .. M.lookFailed
                .. "), so ForeverForge's own look is on. /forge skin lists what's missing.")
        elseif F.Config:GetStore("core"):Get("general.skin", "blizzard") ~= M.look then
            -- The settings file arrived after load (see Config:LateCheck).
            F.Print("your skin setting loaded late - /reload to put it on.")
        end
        -- RELOAD UI in the settings: back where you were, once the
        -- modules have built their pages.
        C_Timer.After(1.5, function() pcall(F.Settings.RestorePlace, F.Settings) end)

        local store = F.Config:GetStore("core")
        if store:Get("updates.peerCheck", true) then
            F.VersionCheck:Enable()
        end

        F.Registry:On("FG_NEWER_VERSION", function(moduleKey, seen, mine)
            if F.Config:GetStore("core"):Get("updates.announce", false) then
                local info = F.Registry:Get(moduleKey)
                F.Print(string.format("%s %s is out (you have %s).",
                    info and info.name or moduleKey, seen, mine))
            end
        end)

    end
end)

------------------------------------------------------------------ Escape close

-- Escape closes the settings window through our own catcher, wired when
-- the window is made (UI/Settings.lua, F.CloseOnEscape) and following
-- "Close with Escape". It is never put in the game's UISpecialFrames: the
-- game reading our window's name there made bag items blocked after the
-- bank (Kerwyn 11-20).

--- The suite-wide way in, shared by /forge and the minimap button: opens on
--- Core, or closes if Core is already showing.
function F.ToggleSettings()
    F.Settings:Create()
    F.Settings:Toggle()
end

----------------------------------------------------------------- Slash command

-- /rl: a shortcut for /reload (CustomUI and Leatrix Plus had it; with
-- those off, it lives here).
SLASH_FOREVERFORGERELOAD1 = "/rl"
SlashCmdList["FOREVERFORGERELOAD"] = function() ReloadUI() end

-- /forge find and /forge alts <part> are handled below; UI/AltsFind.lua
-- wraps the command itself only for a core without this flag.
F.slashFindNative = true

SLASH_FOREVERFORGE1 = "/forge"
SLASH_FOREVERFORGE2 = "/ff"
SLASH_FOREVERFORGE3 = "/foreverforge"

SlashCmdList["FOREVERFORGE"] = function(msg)
    local input = string.gsub(msg or "", "^%s*(.-)%s*$", "%1")   -- as typed (names)
    msg = string.lower(input)

    if msg == "setup" or msg == "copy" then
        F.SetupWindow:ShowCopy(false)
        return
    end

    if msg == "setup export" or msg == "export" then
        F.SetupWindow:ShowExport()
        return
    end

    -- Far / Close text (Waywatcher 11-22): Normal <-> your text size.
    if msg == "bigtext" or msg == "big" or msg == "far" or msg == "close" then
        if F.TextSize then F.TextSize.Toggle() end
        return
    end

    if msg == "resetscale" then
        local n = F.Scale.ResetAll()
        F.Print("window scale back to 100%" .. (n > 0 and (" (and " .. n .. " other scale setting" .. (n == 1 and "" or "s") .. " back to default)") or "")
            .. "; the settings window is back in the middle of the screen. Windows are also kept smaller than your screen.")
        return
    end

    if msg == "discord" then
        F.Community:ShowDiscord()
        return
    end

    if msg == "thanks" then
        F.Community:ShowDiscord()
        return
    end

    if msg == "popup" or msg == "popups" then
        local P = F.PopupAtMouse
        if not P then
            F.Print("yes/no boxes at the mouse: not loaded. It's a new file - exit and restart the game (a /reload doesn't pick up new files).")
            return
        end
        F.Print("yes/no boxes at the mouse: " .. (P.Enabled() and "ON" or "OFF (Core » General)")
            .. ". " .. (P.Status and P.Status() or ""))
        return
    end

    -- Help map WoW Forever: what's waiting and delivered; dev on|off, send,
    -- log, notice, clear.
    if msg == "survey" or msg:match("^survey ") then
        if not F.Survey then
            F.Print("survey: not loaded. It's a new file - exit and restart the game (a /reload doesn't pick up new files).")
            return
        end
        F.Survey.Slash(msg:match("^survey%s+(.+)$"))
        return
    end

    -- Chat cleanup: /forge softignore [name], /forge unignore name,
    -- /forge chatclean (what was hidden this session).
    local ccCmd = msg:match("^(%a+)")
    if ccCmd == "softignore" or ccCmd == "unignore" or ccCmd == "chatclean" then
        if not F.ChatClean then
            F.Print("chat cleanup: not loaded. It's a new file - exit and restart the game (a /reload doesn't pick up new files).")
            return
        end
        F.ChatClean.Slash(ccCmd, input:match("^%S+%s+(.+)$"))
        return
    end

    -- The sharing network (Core/Net.lua): /forge net, /forge net debug on|off,
    -- /forge net log. Silent unless debugging is turned on here.
    if msg == "net" or msg:match("^net ") then
        if not F.Net then
            F.Print("net: not loaded. It's a new file - exit and restart the game (a /reload doesn't pick up new files).")
            return
        end
        F.Net.Slash(msg:match("^net%s+(.+)$"))
        return
    end

    -- Who uses ForeverForge: settings, who is known, the last steps.
    -- "/forge peers ask <name>" asks someone by name; "target" asks your target.
    if msg == "peers" or msg:match("^peers ") then
        local P = F.Peers
        if not P then
            F.Print("other players: not loaded. It's a new file - exit and restart the game (a /reload doesn't pick up new files).")
            return
        end
        local arg = msg:match("^peers%s+(.+)$")
        if arg == "target" then
            local n = UnitExists and UnitExists("target") and P.UnitFullName("target")
            if not n then F.Print("other players: target a player first.") return end
            -- Asked now, whatever the half-hour timer says; an answer shows
            -- up as "got H!" in /forge peers within a second or two.
            local was = P.AskedAt(n)
            P.Ask(n, true)
            F.Print("other players: asked [" .. n .. "]" .. (P.Get(n) and " (already known)" or "")
                .. ((was and not P.Get(n)) and (" - last asked " .. date("%H:%M", was) .. ", no answer then") or "")
                .. ". Type /forge peers in a few seconds: a \"got H!\" line means they run ForeverForge 1.30.0 or newer.")
            return
        elseif arg and arg:match("^ask%s+") then
            -- The name as typed (keeps its capitals and surname).
            local n = (input or ""):match("[Aa][Ss][Kk]%s+(.+)$")
            if n then P.Ask(n, true) F.Print("other players: asked [" .. n .. "].") end
            return
        end
        -- Plain words first (Walord 10-06: the step log read like a list of
        -- ForeverForge users). The step log is /forge peers log.
        local store = F.Config:GetStore("core")
        local names = {}
        for k, e in pairs(P.known) do
            names[#names + 1] = (e.name or k) .. (e.oldCore and (" (older core " .. e.oldCore .. ")") or "")
        end
        table.sort(names)
        F.Print("ForeverForge users found this session: " .. #names .. (#names > 0 and (" - " .. table.concat(names, ", ")) or "")
            .. ". Asked " .. (P.askedCount or 0) .. " player(s) so far; only those who answer show the logo.")
        if arg == "log" then
            F.Print("other players: share = " .. tostring(store:Get("peers.share", "user"))
                .. ", show = " .. tostring(store:Get("peers.show", true))
                .. ", you = [" .. tostring(P.UnitFullName("player")) .. "]"
                .. (P.QueueSize and (", waiting to ask " .. P.QueueSize()) or ""))
            F.Print("Last steps (\"sent H?\" = asked, \"got H!\" = they answered):")
            for _, line in ipairs(P.log) do F.Print("  " .. line) end
        else
            F.Print("Step by step: /forge peers log")
        end
        return
    end

    -- Blizzard's group loot roll box, shown with a sample item (and moved).
    if msg == "roll" or msg == "lootroll" or msg == "loot roll" then
        if F.LootRoll then
            F.LootRoll:TogglePreview()
        else
            F.Print("loot roll preview: not loaded. It's a new file - exit and restart the game (a /reload doesn't pick up new files).")
        end
        return
    end

    -- The beta ends: how to save your setup and bring it back at launch.
    if msg == "save" or msg == "beta" or msg == "launch" then
        if F.BetaEnd then F.BetaEnd:Show(true) end
        return
    end

    if msg == "skin" or msg == "skins" then
        local names = {}
        for _, k in ipairs(M.SKIN_ORDER) do names[#names + 1] = k end
        F.Print("skin: " .. M:Skin().name .. " - change it in Core \194\187 General \194\187 Skin, or /forge skin "
            .. table.concat(names, " | ") .. ".")
        local missing = M:MissingArt()
        if #missing > 0 then
            F.Print("Blizzard art this client is missing: " .. table.concat(missing, ", "))
        end
        return
    end

    local wantSkin = msg:match("^skin (%S+)$")
    if wantSkin and wantSkin ~= "notice" then
        if wantSkin == "foreverforge" then wantSkin = "forge" end
        if not M.skins[wantSkin] then
            F.Print("no skin called \"" .. wantSkin .. "\". /forge skin lists them.")
            return
        end
        F.Config:Write("core", "general.skin", wantSkin, "all")
        return
    end

    if msg == "skin notice" then
        if F.SkinNotice then F.SkinNotice:Show(true) end
        return
    end

    if msg == "status" then
        F.Print("version " .. F.VERSION)
        F.Print("save scope: " .. F.Config:GetScopeName())
        F.Print("modules registered: " .. F.Registry:Count())
        F.Print("load count: " .. tostring(F.Config.loadCount))

        for _, line in ipairs(F.Config:DescribeStorage()) do F.Print(line) end

        local missing = {}
        for event in pairs(F.missingEvents or {}) do missing[#missing + 1] = event end
        if #missing > 0 then
            table.sort(missing)
            F.Print("events this client does not have: " .. table.concat(missing, ", "))
        end
        return
    end

    if msg == "version" or msg == "versions" then
        for key, info in F.Registry:Iterate() do
            local newer = F.VersionCheck:NewerThanMine(key, info.version)
            F.Print(string.format("%s %s%s", info.name, info.version,
                newer and (" |cffE8B54A(" .. newer .. " seen)|r") or ""))
        end
        return
    end

    -- Every ForeverForge frame at once (Olli 11-13).
    if msg == "lock" or msg == "unlock" or msg == "lockall" or msg == "unlockall" then
        if F.Locks then F.Locks.SetAll(msg == "lock" or msg == "lockall") end
        return
    end

    if msg == "bags" or msg == "bags unlock" or msg == "bags lock" then
        local want
        if msg == "bags unlock" then want = true
        elseif msg == "bags lock" then want = false
        else want = not F.Config:GetStore("core"):Get("blizzBags.unlocked", false) end
        F.BlizzardBags:SetUnlocked(want)
        F.Print(want and ("bags " .. M.cc("4FD6D2") .. "unlocked|r - drag any bag window to move them. /forge bags to lock.")
                      or "bags locked in place.")
        return
    end

    if msg == "bags reset" then
        F.BlizzardBags:Reset()
        F.Print("bags back in the default corner.")
        return
    end

    if msg == "quest" or msg == "quests" then
        F.Settings:Create()
        F.Settings:Show("core", "autoQuest")
        return
    end

    if msg == "usage" or msg == "mem" or msg == "memory" then
        F.Usage:Print()
        return
    end
    if msg == "usage all" or msg == "mem all" or msg == "memory all" then
        F.Usage:Print(true)
        return
    end

    if msg == "export" then
        F.Transfer:ShowExport(nil)
        return
    end

    if msg == "import" then
        F.Transfer:ShowImport()
        return
    end

    -- The Characters window (UI/AltsFind.lua): "/forge find linen",
    -- "/forge make <item>" (who can make it), "/forge alts
    -- find|view|item|profs|roster|foryou|size ...". Handed the input as typed, so
    -- names and links keep their case. Before the plain "alts" below.
    if msg == "find" or msg:match("^find%s") or msg:match("^alts?%s+%S") or msg:match("^characters%s+%S")
        or msg:match("^chars%s+%S") or msg == "make" or msg:match("^make%s") then
        local AF = F.AltsFind
        if AF and AF.Slash then
            local ok, done = pcall(AF.Slash, input)
            if ok and done then return end
        elseif msg == "find" or msg:match("^find%s") then
            F.Print("the Characters window is a new file - exit and restart the game (a /reload doesn't pick up new files).")
            return
        end
    end

    -- The 2.0 "Calling all alt lovers!" box again (UI/AltsWelcome.lua).
    if msg == "welcome" then
        if F.AltsWelcome then F.AltsWelcome:Show(true) end
        return
    end

    -- Core » Your characters.
    if msg == "alts" or msg == "alt" or msg == "characters" or msg == "chars" then
        F.Settings:Create()
        if F.AltsPage then F.AltsPage:Open() else F.Settings:Show("core", "upgrades") end
        return
    end

    -- Where to buy (UI/ShopFinder.lua): /forge shops [text], /forge shops status.
    local shopCmd = msg:match("^(%a+)")
    if shopCmd == "shops" or shopCmd == "shop" or shopCmd == "vendors" or shopCmd == "buy" then
        local SF = F.ShopFinder
        if not SF then
            F.Print("where to buy: not loaded. It's a new file - exit and restart the game (a /reload doesn't pick up new files).")
            return
        end
        SF.Slash(input:match("^%S+%s+(.+)$"))
        return
    end

    -- Library books (UI/LibraryBooks.lua).
    if msg == "books" or msg == "book" or msg == "library" then
        if F.LibraryBooks then F.LibraryBooks:Toggle()
        else F.Print("library books: a new file - exit and restart the game (a /reload doesn't pick up new files).") end
        return
    end

    -- Core » Errors & reports.
    if msg == "errors" or msg == "error" or msg == "bugs" or msg == "bug" or msg == "report" then
        F.Settings:Create()
        if F.ErrorsPage then F.ErrorsPage.Open() else F.Settings:Show("core") end
        return
    end

    if msg == "transfer" or msg == "profiles" then
        F.Settings:Create()
        F.Settings:Show("core", "transfer")
        return
    end

    if msg == "sale" or msg == "kaching" then
        F.AuctionAlert:Play(true)
        return
    end

    if msg == "loot" then
        F.FastLoot.Report()
        return
    end

    if msg == "reset" then
        F.Print("use the RESET button in the settings footer - it respects the save scope you picked.")
        return
    end

    F.ToggleSettings()
end
