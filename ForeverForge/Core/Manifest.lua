--[[---------------------------------------------------------------------------
    ForeverForge - Core/Manifest.lua

    The list of every module the suite has, whether or not it is installed
    here. This is what makes search able to answer "that setting lives in the
    Auction module, which you don't have" instead of silently finding nothing.

    KEEP THIS UPDATED. When a module gains a user-facing feature, add a
    keyword line for it. The version-bump routine should touch this file
    alongside the module's .toc, or search quietly goes stale.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local Manifest = {}
F.Manifest = Manifest

-- features: { name, path, keywords }
--   name     what the setting is called
--   path     breadcrumb shown in results
--   keywords extra words people might search instead of the name
local MODULES = {
    {
        key = "core",
        name = "Core",
        addonName = "ForeverForge",
        blurb = "Settings window, theme and shared services.",
        order = 1,
        features = {
            { name = "Save scope",        path = "Core \194\187 Footer",     keywords = "character default all profile scope" },
            { name = "Minimap button",    path = "Core \194\187 General",    keywords = "minimap icon button launcher" },
            { name = "Addon usage",       path = "Core \194\187 General",    keywords = "addon usage memory mem cpu performance stats minimap logo tooltip" },
            { name = "Skins",             path = "Core \194\187 General",    keywords = "skin skins theme look style blizzard classic default appearance colours colors frames reskin" },
            { name = "Window scale",      path = "Core \194\187 General",    keywords = "size scale zoom ui settings window small windows popups search import export setup discord" },
            { name = "Game UI scale", path = "Core \194\187 General", keywords = "ui scale interface size pixel perfect 4k uiscale" },
            { name = "Settings content size", path = "Core \194\187 General", keywords = "settings text size small shrink content font readable" },
            { name = "Automations",       path = "Core \194\187 Automations", keywords = "auto quest accept turn in vendor sell junk repair loot automation forever" },
            { name = "Alt + right-click opens settings", path = "Core \194\187 General", keywords = "alt right click quick settings find open jump shortcut hover outline" },
            { name = "/rl reloads the UI", path = "Core \194\187 General", keywords = "rl reload reloadui slash command shortcut" },
            { name = "Faster auto loot",  path = "Core \194\187 Automations", keywords = "faster fast speedy quick loot autoloot speed instant window bind pickup" },
            { name = "Bags full while looting", path = "Core \194\187 Automations", keywords = "loot bags full inventory couldn't take everything corpse message chat spam often off every time" },
            { name = "Shop window",       path = "Core \194\187 Automations", keywords = "vendor merchant shop window buy quantity bulk stack buyback rows page blizzard switch confirm expensive" },
            { name = "Version checking",  path = "Core \194\187 Updates",    keywords = "update version outdated peer guild" },
            { name = "Move Blizzard windows", path = "Core \194\187 Windows", keywords = "move unlock drag blizzard windows frames character vendor trainer professions mail bank position" },
            { name = "Auction sale sound", path = "Core \194\187 Auction house", keywords = "auction sold cash register sound" },
            { name = "World refresh notice", path = "Core \194\187 Tweaks", keywords = "world refresh layer layering shard group countdown refresh now" },
            { name = "Move Blizzard bags", path = "Core \194\187 Blizzard bags", keywords = "bags move unlock position" },
            { name = "Tips & shortcuts",   path = "Core \194\187 Tips & shortcuts", keywords = "tips shortcuts tricks hidden features how keys guide help new" },
            { name = "Import & export",    path = "Core \194\187 Import & export", keywords = "import export copy character profile share string transfer undo" },
            { name = "Errors & reports",   path = "Core \194\187 Errors & reports", keywords = "error errors bug bugs report crash lua problem broken blocked share discord help log" },
            { name = "Where to buy (vendor & shop finder)", path = "Core \194\187 Automations", keywords = "where to buy vendor vendors shop shops finder find merchant sells sold buy nearest map pin pet food meat fish bread cheese fruit fungus arrows bullets ammo food drink water alt v ffshop share" },
            { name = "Low pet food",       path = "Core \194\187 Tweaks",      keywords = "pet food hunter feed meat fish low warning diet happiness vendor" },
        },
    },
    {
        key = "bags",
        name = "Bags",
        addonName = "ForeverForge_Bags",
        blurb = "One bag window, sorted into sections by smart filters.",
        order = 10,
        features = {
            { name = "Quality borders",       path = "Bags \194\187 Item Quality", keywords = "rarity color border epic rare outline" },
            { name = "Border thickness",      path = "Bags \194\187 Item Quality", keywords = "thick thin width rarity border" },
            { name = "Thickness by rarity",   path = "Bags \194\187 Item Quality", keywords = "colorblind colour blind accessibility rarity" },
            { name = "Section layout",        path = "Bags \194\187 Sections",     keywords = "group category columns sort order" },
            { name = "Manual bag sorting",    path = "Bags \194\187 Sections",     keywords = "manual automatic uncategorized own sections file sorting mode drag title duplicates copies" },
            { name = "Stack identical items", path = "Bags \194\187 Stacking",     keywords = "merge stack combine virtual" },
            { name = "Merge free space",      path = "Bags \194\187 Stacking",     keywords = "empty slots free space merge" },
            { name = "Search bags",           path = "Bags \194\187 Search",       keywords = "find item highlight filter dim" },
            { name = "Junk handling",         path = "Bags \194\187 Selling",      keywords = "gray grey poor vendor junk sell" },
            { name = "Warn below vendor price", path = "Bags \194\187 Selling",    keywords = "vendor price warning auction undercut loss" },
            { name = "Bank window",           path = "Bags \194\187 Bank",         keywords = "bank vault tabs window replace convert sections warband account" },
        },
    },
    {
        key = "skills",
        name = "Skill Tracker",
        addonName = "ForeverForge_SkillTracker",
        blurb = "Grouped skill progress bars. Formerly Forever Skill Tracker.",
        order = 15,
        features = {
            { name = "Skill groups",      path = "Skill Tracker \194\187 Groups",  keywords = "skill professions weapons tracker groups add remove reorder" },
            { name = "Bars or text",      path = "Skill Tracker \194\187 Display", keywords = "skill bars text style mode headers lock position" },
            { name = "Bar size and font", path = "Skill Tracker \194\187 Size",    keywords = "skill width height spacing font size" },
            { name = "Bar texture and color", path = "Skill Tracker \194\187 Look", keywords = "skill texture atlas colour color font sharedmedia" },
            { name = "Default groups for new characters", path = "Skill Tracker \194\187 New characters", keywords = "skill default template new character" },
        },
    },
    {
        key = "infopanels",
        name = "Info Panels",
        addonName = "ForeverForge_CustomInfoPanels",
        blurb = "Horizontal and vertical info panels. Formerly Custom Info Panel.",
        order = 18,
        features = {
            { name = "Info panels",        path = "Info Panels \194\187 Panels", keywords = "info bar panel fps latency gold bags coords durability clock time" },
            { name = "Horizontal panel",   path = "Info Panels \194\187 Panels", keywords = "info bar horizontal rows slots spacer" },
            { name = "Vertical panel",     path = "Info Panels \194\187 Panels", keywords = "info vertical groups items stats" },
            { name = "Panel fonts and colors", path = "Info Panels \194\187 Panels", keywords = "info panel font colour color label value texture" },
        },
    },
    {
        key = "lfg",
        name = "LFG Bulletin Board",
        addonName = "ForeverForge_LFGBulletinBoard",
        blurb = "Groups from the LFG channels, sorted by dungeon. Formerly Improved LFG Bulletin Board.",
        order = 19,
        features = {
            { name = "LFG board",            path = "LFG Bulletin Board \194\187 General",  keywords = "lfg lfm group finder bulletin board dungeon party looking for" },
            { name = "Dungeon filters and keywords", path = "LFG Bulletin Board \194\187 Dungeons", keywords = "lfg dungeon filter keyword forever new hall of thanes dalaran alcaz blackmaw shaper" },
            { name = "Raid filters",         path = "LFG Bulletin Board \194\187 Raids",    keywords = "lfg raid onyxia hyjal barrow deeps molten core" },
            { name = "Guild recruitment",    path = "LFG Bulletin Board \194\187 Other",    keywords = "lfg guild recruiting recruit join" },
            { name = "Board network",        path = "LFG Bulletin Board \194\187 Board network", keywords = "lfg network share relay hidden channel realm wide other zones broadcast" },
            { name = "Chat spam filter",     path = "LFG Bulletin Board \194\187 Chat filter", keywords = "lfg spam boost carry services summon wts sell hide suppress chat" },
            { name = "Hover a post to invite, whisper or who", path = "LFG Bulletin Board \194\187 General", keywords = "lfg click hover buttons whisper who invite ignore ctrl shift" },
        },
    },
    {
        key = "auction",
        name = "Auction",
        addonName = "ForeverForge_Auction",
        blurb = "A faster auction house: instant browsing, upgrade comparison, one-click and bulk buying, rule-based posting.",
        order = 20,
        features = {
            { name = "Open with ForeverForge or Blizzard", path = "Auction \194\187 Window", keywords = "auction window blizzard switch default scale position" },
            { name = "Buy without the confirm popup", path = "Auction \194\187 Buying", keywords = "auction buy confirm popup verify skip double click fast" },
            { name = "Upgrade comparison",    path = "Auction \194\187 Upgrades", keywords = "auction upgrade compare stats dps armor stamina gear better" },
            { name = "Posting duration and undercut", path = "Auction \194\187 Posting", keywords = "auction post duration undercut lowest yourself minimum maximum" },
            { name = "Posting conditions",    path = "Auction \194\187 Posting conditions", keywords = "auction price condition vendor lowest average fixed multiply modifier floor" },
            { name = "Posting ignore list",   path = "Auction \194\187 Posting ignore list", keywords = "auction ignore exclude never post skip" },
            { name = "Bulk buy by price",     path = "Auction \194\187 Bulk buy tab", keywords = "auction bulk buy threshold disenchant enchanting mats cheap snipe" },
            { name = "Bait listings: flag, buy or price past", path = "Auction \194\187 Posting", keywords = "auction bait lowball buy percent over above past undercut trap" },
            { name = "What you paid (tooltip)", path = "Auction \194\187 Tooltip", keywords = "auction paid bought cost basis spent profit purchase price remember" },
        },
    },
    {
        key = "training",
        name = "Training",
        addonName = "ForeverForge_Training",
        blurb = "Trainers and professions: train everything, upcoming spells, talent resets, pre-picked talents, trainer finder, create all, recipe sources, one-click disenchant.",
        order = 24,
        features = {
            { name = "Straight to training",          path = "Training \194\187 Trainers",    keywords = "trainer gossip skip train chat" },
            { name = "Train everything",              path = "Training \194\187 Trainers",    keywords = "train all everything ranks nested cost trainer" },
            { name = "Talent reset",                  path = "Training \194\187 Trainers",    keywords = "reset unlearn talents class legacy respec wipe" },
            { name = "Trainer finder",                path = "Training \194\187 Trainers",    keywords = "trainer finder location map pin where" },
            { name = "Pre-pick talents",              path = "Training \194\187 Talents",     keywords = "talents plan pre-pick auto buy level up ding" },
            { name = "Profession window",             path = "Training \194\187 Professions", keywords = "profession crafting create all recipes window" },
            { name = "Where to get recipes",          path = "Training \194\187 Professions", keywords = "recipe source unlearned trainer vendor where" },
            { name = "Trade one-click cast",          path = "Training \194\187 Professions", keywords = "trade enchant pick lock will not be traded" },
            { name = "Cost & profit of a craft",      path = "Training \194\187 Professions", keywords = "craft cost profit reagents auction vendor disenchant money gold" },
            { name = "Disenchant list",               path = "Training \194\187 Disenchant",  keywords = "disenchant de enchanting ignore pass list" },
        },
    },
    {
        key = "macros",
        name = "Macros",
        addonName = "ForeverForge_Macros",
        blurb = "A macro window you can find things in: categories, search, and a builder that writes the code line by line.",
        order = 26,
        features = {
            { name = "Macro window",            path = "Macros \194\187 Macro window", keywords = "macro macros window category categories search find blizzard switch /macro" },
            { name = "Macro builder",           path = "Macros \194\187 Macro window", keywords = "macro build builder line cast spell rank highest target conditions mouseover modifier shift" },
        },
    },
    {
        key = "mmt",
        name = "Mass Mail & Trade",
        addonName = "ForeverForge_MassMailTrade",
        blurb = "Trade or mail stacks and stacks at once: a queue beside the trade window and mailbox, sent 6 slots (or 12 attachments) at a time.",
        order = 28,
        features = {
            { name = "Mass trade", path = "Mass Mail & Trade \194\187 Mass Trade", keywords = "trade mass bulk queue stacks split fill reopen partner bag slots" },
            { name = "Mass mail",  path = "Mass Mail & Trade \194\187 Mass Mail",  keywords = "mail mass bulk send queue attachments postage alt recipient" },
            { name = "Queue window", path = "Mass Mail & Trade \194\187 Queue window", keywords = "queue window columns pop out drawer arrow tab" },
        },
    },
    {
        key = "ui",
        name = "UI",
        addonName = "ForeverForge_UI",
        blurb = "Your whole interface in groups you arrange: unit frames, auras, bars and more. Replaces CustomUI.",
        order = 30,
        features = {
            { name = "Global look", path = "UI \194\187 Global", keywords = "font texture colour color class health power cast bar default number format" },
            { name = "Move everything", path = "UI \194\187 Global", keywords = "unlock lock move drag grid snap nudge arrows position layout" },
            { name = "Hide mode", path = "UI \194\187 Global", keywords = "hide show click hide things groups frames components pieces blizzard undo" },
            { name = "Preview frames", path = "UI \194\187 Global", keywords = "preview sample test mode show all frames placeholder" },
            { name = "Hide Blizzard frames", path = "UI \194\187 Blizzard frames", keywords = "hide blizzard default player target frame cast bar buffs" },
            { name = "Player / Target", path = "UI \194\187 UI Panels", keywords = "player target unit frame portrait health power cast name level focus pet target of target" },
            { name = "Health and power text", path = "UI \194\187 UI Panels", keywords = "health text max full percent current deficit tag power mana" },
            { name = "Text tags", path = "UI \194\187 UI Panels", keywords = "tag text elvui format name level class color colour health percent" },
            { name = "Buffs and debuffs", path = "UI \194\187 UI Panels", keywords = "auras buffs debuffs icons rows grow direction minimap" },
            { name = "World map follows you into new zones", path = "UI \194\187 Map & Quest Log", keywords = "world map zone change auto follow update switch leatrix" },
            { name = "Status icons", path = "UI \194\187 UI Panels", keywords = "combat resting leader raid marker icon" },
            { name = "Bar direction", path = "UI \194\187 UI Panels", keywords = "vertical horizontal fill reverse mirror orientation" },
            { name = "Custom groups", path = "UI \194\187 UI Panels", keywords = "add group new frame custom delete rename" },
        },
    },
    {
        key = "raid",
        name = "Raid",
        addonName = "ForeverForge_Raid",
        blurb = "Raid prep: a ready check for consumables, buffs, reagents, fire resistance and the Drakefire Amulet, and a raid week planner for every character.",
        order = 34,
        features = {
            { name = "Ready check",     path = "Raid \194\187 Ready check", keywords = "raid ready consumables flask elixir food potion buffs reagents durability" },
            { name = "Fire resistance and Drakefire Amulet", path = "Raid \194\187 Ready check", keywords = "onyxia fire resistance amulet attunement" },
            { name = "Raid week (lockouts)", path = "Raid \194\187 Raid week", keywords = "lockout saved instance reset team alts" },
        },
    },
    {
        key = "tweaks",
        name = "Tweaks",
        addonName = "ForeverForge_Tweaks",
        blurb = "Small quality-of-life changes, in the spirit of Leatrix.",
        order = 40,
        features = {
            { name = "Auto-repair at vendor", path = "Tweaks \194\187 Automation", keywords = "repair vendor gold automatic" },
            { name = "Sell junk at vendor",   path = "Tweaks \194\187 Automation", keywords = "junk gray grey poor sell vendor automatic" },
            { name = "Faster loot",           path = "Tweaks \194\187 Automation", keywords = "loot speed autoloot fast" },
            { name = "Hide talking head",     path = "Tweaks \194\187 Interface",  keywords = "talking head hide popup" },
        },
    },
}

local byKey = {}
for _, m in ipairs(MODULES) do byKey[m.key] = m end

function Manifest:All() return MODULES end
function Manifest:Get(key) return byKey[key] end

--- Every searchable feature, flattened, with its module attached.
function Manifest:Features()
    local out = {}
    for _, m in ipairs(MODULES) do
        for _, f in ipairs(m.features or {}) do
            out[#out + 1] = {
                name = f.name,
                path = f.path,
                keywords = f.keywords or "",
                moduleKey = m.key,
                moduleName = m.name,
                addonName = m.addonName,
                blurb = m.blurb,
            }
        end
    end
    return out
end
