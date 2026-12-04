--[[---------------------------------------------------------------------------
    ForeverForge - Core/Setup.lua

    Carry my setup: copy a whole UI setup - the suite's settings plus
    Blizzard's own - onto another character, on this account or any other.

    A setup is made of parts, each copied or left alone on its own:

      suite     every ForeverForge addon's settings (Config export/import)
      windows   where the suite's windows sit (each addon saves that in its
                own file, outside its settings) plus CustomUI's frames
      layout    the active Edit Mode layout (positions, sizes, scale, what's
                hidden) as Blizzard's own layout string
      options   game options: every console variable in the Game, Combat,
                Default and Sound groups that isn't at its default
      keys      keybindings, read key by key so spell / macro / item binds
                come along too, plus the UI module's own keys (its
                keybind mode keeps some in its settings)
      chat      chat windows: names, font size, which messages and channels
                each shows, plus the chat colours
      macros    account and character macros (off unless ticked)

    Every character's setup is saved while it plays, so another
    character on this account can copy it from a list. Across accounts the
    setup travels as a string ("kind=setup" in the header) that you paste.

    Applying first saves this character's own setup for Undo, waits for
    combat to end, and asks for a reload at the end: Edit Mode and the chat
    frames only pick the changes up cleanly after one.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge

local Setup = {}
F.Setup = Setup

Setup.PARTS = {
    { key = "suite",   name = "ForeverForge addons", default = true,
      desc = "Every installed suite addon's settings." },
    { key = "windows", name = "Window positions",    default = true,
      desc = "Where the bags, bank, auction, mail, LFG and Skill Tracker windows sit." },
    { key = "layout",  name = "Blizzard layout",     default = true,
      desc = "Edit Mode: where Blizzard's frames sit, their size and scale, what's hidden." },
    { key = "options", name = "Game options",        default = true,
      desc = "Interface, combat, camera, nameplate and sound options." },
    { key = "keys",    name = "Keybindings",         default = true,
      desc = "Every key bind: spells, macros and the UI's own keys too." },
    { key = "chat",    name = "Chat windows",        default = true,
      desc = "Chat tabs, what each shows, font size and chat colors." },
    { key = "macros",  name = "Macros",              default = false,
      desc = "Adds the macros you don't have yet. Existing ones stay as they are." },
}

local byKey = {}
for _, p in ipairs(Setup.PARTS) do byKey[p.key] = p end
function Setup:Part(key) return byKey[key] end

local function call(fn, ...)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

---------------------------------------------------------------------- suite

local suite = {}

function suite.capture()
    return F.Config:ExportData()
end

local function moduleName(key)
    local info = F.Registry:Get(key)
    if info and info.name then return info.name end
    local m = F.Manifest and F.Manifest:Get(key)
    return m and m.name or tostring(key)
end

--- Names joined: "Bags", "Bags and UI", "Bags, UI and Auction".
local function joinNames(names)
    if #names <= 1 then return names[1] or "" end
    return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
end

function suite.apply(data, rep)
    -- Only the addons installed here: another player's string can hold
    -- settings for addons this player doesn't have (2.9.6). Those are left
    -- out - and said so - rather than kept for an addon that isn't there.
    local use, missing = {}, {}
    for key, v in pairs(data) do
        if type(v) == "table" then
            if F.Registry:Get(key) then use[key] = v
            else missing[#missing + 1] = moduleName(key) end
        end
    end
    F.Config:Import(use, nil, rep.label)
    -- Setup keeps its own undo; the suite-only one would undo half of it.
    F.Config:ClearUndo()
    rep.done[#rep.done + 1] = "ForeverForge addons"
    if #missing > 0 then
        table.sort(missing)
        rep.skipped[#rep.skipped + 1] = joinNames(missing) .. " settings (not installed or turned off)"
    end
end

-------------------------------------------------------------------- windows

-- Positions each addon keeps in its own saved table rather than in its
-- settings: table name -> the keys that hold placement. A key the source
-- doesn't have travels as false, so the copy clears it (default spot).
-- `addon` owns the table: its windows are only copied when it's loaded.
local WINDOW_KEYS = {
    { sv = "ForeverForgeBagsCharDB",         keys = { "pos", "bankPos" },      addon = "ForeverForge_Bags",             name = "Bags" },
    { sv = "ForeverForgeSkillTrackerCharDB", keys = { "pos", "hidden" },       addon = "ForeverForge_SkillTracker",     name = "Skill Tracker" },
    { sv = "ForeverForgeAuctionCharDB",      keys = { "pos", "mailPos" },      addon = "ForeverForge_Auction",          name = "Auction" },
    { sv = "ForeverForgeLFGDB",              keys = { "board" },               addon = "ForeverForge_LFGBulletinBoard", name = "LFG Bulletin Board" },
    { sv = "CustomUIDB",                     keys = { "positions", "scale" },  addon = "CustomUI",                      name = "CustomUI" },
}

local function addonLoaded(w)
    local fn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if type(fn) == "function" then
        local ok, loaded = pcall(fn, w.addon)
        if ok then return loaded and true or false end
    end
    return type(_G[w.sv]) == "table"
end

local windows = {}

function windows.capture()
    local out = {}
    for _, w in ipairs(WINDOW_KEYS) do
        local t = _G[w.sv]
        if type(t) == "table" then
            local entry = {}
            for _, k in ipairs(w.keys) do
                local v = t[k]
                if v == nil then entry[k] = false
                else entry[k] = F.CopyTable(v) end
            end
            out[w.sv] = entry
        end
    end
    return out
end

function windows.apply(data, rep)
    local n, missing = 0, {}
    for _, w in ipairs(WINDOW_KEYS) do
        local entry = data[w.sv]
        if type(entry) == "table" and not addonLoaded(w) then
            missing[#missing + 1] = w.name
        elseif type(entry) == "table" then
            if type(_G[w.sv]) ~= "table" then _G[w.sv] = {} end
            local t = _G[w.sv]
            for _, k in ipairs(w.keys) do
                local v = entry[k]
                if v == false then t[k] = nil
                elseif v ~= nil then t[k] = F.CopyTable(v) end
            end
            n = n + 1
        end
    end
    if #missing > 0 then
        rep.skipped[#rep.skipped + 1] = joinNames(missing) .. " window positions (not installed or turned off)"
    end
    if n == 0 then return end
    -- Each addon places its windows as it loads.
    rep.reload = true
    rep.done[#rep.done + 1] = "Window positions"
end

--------------------------------------------------------------------- layout

local layout = {}
local CHARACTER_LAYOUT = (Enum and Enum.EditModeLayoutType and Enum.EditModeLayoutType.Character) or 2
local MAX_LAYOUTS = (Constants and Constants.EditModeConsts and Constants.EditModeConsts.EditModeMaxLayoutsPerType) or 5

local function presetCount()
    local ok, n = pcall(function() return #EditModePresetLayoutManager:GetCopyOfPresetLayouts() end)
    return (ok and type(n) == "number") and n or 2
end

local function editModeReady()
    return C_EditMode and C_EditMode.GetLayouts and C_EditMode.ConvertLayoutInfoToString
        and C_EditMode.ConvertStringToLayoutInfo and C_EditMode.SaveLayouts
end

function layout.capture()
    if not editModeReady() then return nil end
    local ok, li = pcall(C_EditMode.GetLayouts)
    if not ok or type(li) ~= "table" or not li.activeLayout then return nil end
    local presets = presetCount()
    local active = li.activeLayout
    if active <= presets then return { preset = active, index = active } end
    local info = li.layouts and li.layouts[active - presets]
    if not info then return nil end
    local ok2, str = pcall(C_EditMode.ConvertLayoutInfoToString, info)
    if not ok2 or type(str) ~= "string" then return nil end
    return { name = info.layoutName, str = str, index = active }
end

function layout.apply(data, rep)
    if not editModeReady() then
        rep.skipped[#rep.skipped + 1] = "Blizzard layout (Edit Mode isn't available)"
        return
    end
    local presets = presetCount()

    -- Undo, or a preset (Modern / Classic): just switch back to it.
    if data.preset or (rep.undo and data.index) then
        call(C_EditMode.SetActiveLayout, data.preset or data.index)
        rep.reload = true
        rep.done[#rep.done + 1] = "Blizzard layout"
        return
    end

    local ok, info = pcall(C_EditMode.ConvertStringToLayoutInfo, data.str or "")
    if not ok or type(info) ~= "table" then
        rep.skipped[#rep.skipped + 1] = "Blizzard layout (the layout in it couldn't be read)"
        return
    end
    local li = C_EditMode.GetLayouts()
    li.layouts = li.layouts or {}

    -- Saved as a character layout under the source's name; one already
    -- called that is replaced, so importing twice doesn't pile up copies.
    local name = data.name or "ForeverForge"
    if C_EditMode.IsValidLayoutName and not C_EditMode.IsValidLayoutName(name) then name = "ForeverForge" end
    info.layoutName, info.layoutType = name, CHARACTER_LAYOUT

    local slot, count = nil, 0
    for i, l in ipairs(li.layouts) do
        if l.layoutType == CHARACTER_LAYOUT then
            count = count + 1
            if l.layoutName == name then slot = i end
        end
    end
    if not slot then
        if count >= MAX_LAYOUTS then
            rep.skipped[#rep.skipped + 1] = "Blizzard layout (this character already has "
                .. MAX_LAYOUTS .. " layouts - delete one in Edit Mode and try again)"
            return
        end
        li.layouts[#li.layouts + 1] = info
        slot = #li.layouts
    else
        li.layouts[slot] = info
    end
    li.activeLayout = slot + presets

    if not pcall(C_EditMode.SaveLayouts, li) then
        rep.skipped[#rep.skipped + 1] = "Blizzard layout (the game refused it)"
        return
    end
    call(C_EditMode.SetActiveLayout, slot + presets)
    rep.reload = true
    rep.done[#rep.done + 1] = "Blizzard layout (\"" .. name .. "\")"
end

-------------------------------------------------------------------- options

local options = {}

-- Console groups that hold what a player sets up: Combat 3, Game 4,
-- Default 5, Sound 7. Graphics, network and debug stay per machine.
local OPTION_GROUPS = { [3] = true, [4] = true, [5] = true, [7] = true }

-- Per machine, per install or per account identity: never copied.
local SKIP_PATTERNS = {
    "[Dd]river", "[Dd]evice", "^Sound_Output", "^Sound_Input", "^portal$", "^realm",
    "^account", "^lastCharacter", "^agentUID", "^launcher", "^textLocale$",
    "^audioLocale$", "^locale$", "^gx", "^graphics", "^RenderScale", "^lastAddon",
    "^serverAlert", "^ChatAmbience", "^VoiceChat", "^install", "^lastSelected",
}

local function skipped(name)
    for _, p in ipairs(SKIP_PATTERNS) do
        if name:find(p) then return true end
    end
    return false
end

local function allCommands()
    local fn = (C_Console and C_Console.GetAllCommands) or ConsoleGetAllCommands
    local ok, list = call(fn)
    return ok and type(list) == "table" and list or {}
end

local function cvarInfo(name)
    local fn = (C_CVar and C_CVar.GetCVarInfo) or GetCVarInfo
    local ok, value, default, _, _, locked, secure, readOnly = call(fn, name)
    if not ok or value == nil then return nil end
    if locked or secure or readOnly then return nil end
    return value, default
end

--- name -> { value, default } for every option that travels.
local function relevantOptions()
    local out = {}
    for _, c in ipairs(allCommands()) do
        local name = c.command
        if c.commandType == 0 and OPTION_GROUPS[c.category] and type(name) == "string" and not skipped(name) then
            local value, default = cvarInfo(name)
            if value ~= nil then out[name] = { value, default } end
        end
    end
    return out
end
Setup._relevantOptions = relevantOptions

function options.capture()
    local out = {}
    for name, v in pairs(relevantOptions()) do
        if v[1] ~= v[2] then out[name] = tostring(v[1]) end
    end
    return out
end

function options.apply(data, rep)
    local set = (C_CVar and C_CVar.SetCVar) or SetCVar
    local changed, failed = 0, 0
    -- Options the source left at default go back to default here too, so
    -- the result matches the source.
    for name, v in pairs(relevantOptions()) do
        local want = data[name]
        if want == nil then want = v[2] end
        if want ~= nil and tostring(want) ~= tostring(v[1]) then
            if call(set, name, tostring(want)) then changed = changed + 1 else failed = failed + 1 end
        end
    end
    rep.reload = true
    rep.done[#rep.done + 1] = "Game options (" .. changed .. " changed)"
    if failed > 0 then rep.skipped[#rep.skipped + 1] = failed .. " game options the game wouldn't change" end
end

----------------------------------------------------------------------- keys

local keybinds = {}

local BASE_KEYS = {
    "`", "-", "=", "[", "]", "\\", ";", "'", ",", ".", "/",
    "BACKSPACE", "TAB", "SPACE", "ENTER", "ESCAPE", "INSERT", "DELETE", "HOME", "END",
    "PAGEUP", "PAGEDOWN", "UP", "DOWN", "LEFT", "RIGHT", "CAPSLOCK", "PRINTSCREEN",
    "NUMLOCK", "SCROLLLOCK", "PAUSE",
    "NUMPADDIVIDE", "NUMPADMULTIPLY", "NUMPADMINUS", "NUMPADPLUS", "NUMPADDECIMAL", "NUMPADENTER",
    "BUTTON1", "BUTTON2", "BUTTON3", "BUTTON4", "BUTTON5",
    "MOUSEWHEELUP", "MOUSEWHEELDOWN",
}
for c = string.byte("A"), string.byte("Z") do BASE_KEYS[#BASE_KEYS + 1] = string.char(c) end
for n = 0, 9 do
    BASE_KEYS[#BASE_KEYS + 1] = tostring(n)
    BASE_KEYS[#BASE_KEYS + 1] = "NUMPAD" .. n
end
-- F13-F24 and mouse buttons 6-31 too (2.9.10, Krowe): gaming mice and
-- keypads. A spell or macro bound there is only found by asking the key.
for n = 1, 24 do BASE_KEYS[#BASE_KEYS + 1] = "F" .. n end
for n = 6, 31 do BASE_KEYS[#BASE_KEYS + 1] = "BUTTON" .. n end

local MODIFIERS = { "", "SHIFT-", "CTRL-", "ALT-", "CTRL-SHIFT-", "ALT-SHIFT-", "ALT-CTRL-", "ALT-CTRL-SHIFT-" }

-- Never unbound, whatever the source says: losing these locks you out.
local KEEP = { ESCAPE = true, BUTTON1 = true, BUTTON2 = true }

-- This character's bindings, saved as its own: other characters keep theirs.
local CHARACTER_BINDINGS = (Enum and Enum.BindingSet and Enum.BindingSet.Character) or 2

-- The UI module's own keys (its keybind mode, on a slot Blizzard has no
-- binding for) live in its settings, not in Blizzard's bindings. They
-- travel in the keys part under this name, so "Keybindings" alone brings
-- every key along (2.9.10, Krowe: none of his keys came over).
local UI_BINDS = "_uiBinds"
Setup.UI_BINDS = UI_BINDS
local UI_KEY = "ui"

--- The UI module points keys at its buttons with override bindings, and
--- its buttons are numbered per character: a copied binding to one would
--- press a different button here. Never copied (the UI makes its own).
local function uiOverride(action)
    return action:find("^CLICK ForeverForgeUI") ~= nil
end

--- What a key is bound to (its base binding, not an override), or nil.
local function actionAt(key)
    local ok, action = call(GetBindingAction, key)
    if ok and type(action) == "string" and action ~= "" then return action end
    return nil
end

--- key -> action for every bound key (base bindings, no overrides).
local function currentBinds()
    local out = {}
    local function look(key)
        if type(key) ~= "string" or key == "" or out[key] then return end
        local action = actionAt(key)
        if action and not uiOverride(action) then out[key] = action end
    end
    for _, m in ipairs(MODIFIERS) do
        for _, k in ipairs(BASE_KEYS) do look(m .. k) end
    end
    -- Keys bound to named commands that aren't in the list above: every
    -- key of each command (GetBinding names two at most).
    local okN, n = call(GetNumBindings)
    n = (okN and tonumber(n)) or 0
    for i = 1, n do
        local ok, command, _, key1, key2 = call(GetBinding, i)
        if ok and type(command) == "string" and command ~= "" then
            look(key1)
            look(key2)
            local okK, list = call(function() return { GetBindingKey(command) } end)
            if okK then
                for _, k in ipairs(list) do look(k) end
            end
        end
    end
    return out
end
Setup._currentBinds = currentBinds

local function uiLoaded()
    return F.Registry:Get(UI_KEY) ~= nil
end

local function uiBinds()
    local b = F.Config:GetStore(UI_KEY):Get("binds")
    return type(b) == "table" and F.CopyTable(b) or {}
end

function keybinds.capture()
    local out = currentBinds()
    if uiLoaded() then out[UI_BINDS] = uiBinds() end
    return out
end

local function sameValue(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if not sameValue(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

--- "SPELL Fireball(Rank 2)" and "SPELL fireball" read the same: the game
--- may spell a name its own way when it stores it.
local function plain(action)
    return (action:lower():gsub("%(.-%)", ""):gsub("%s+", " "):gsub("%s+$", ""))
end

--- Bind one key (action nil: unbind it). True only when the game took
--- it: the setter didn't refuse (a spell this character doesn't know) and
--- the key reads back bound to it. 2.9.9 returned pcall's "ok", so every
--- refused key counted as changed.
local function bind(key, action)
    local ok, res
    if action == nil then
        ok, res = call(SetBinding, key)
    else
        local spell = action:match("^SPELL (.+)$")
        local macro = action:match("^MACRO (.+)$")
        local item = action:match("^ITEM (.+)$")
        local button, mouse = action:match("^CLICK ([^:]+):?(.*)$")
        if spell and SetBindingSpell then ok, res = call(SetBindingSpell, key, spell)
        elseif macro and SetBindingMacro then ok, res = call(SetBindingMacro, key, macro)
        elseif item and SetBindingItem then ok, res = call(SetBindingItem, key, item)
        elseif button and SetBindingClick then ok, res = call(SetBindingClick, key, button, mouse ~= "" and mouse or nil)
        else ok, res = call(SetBinding, key, action) end
    end
    if not ok or res == false then return false end
    if type(GetBindingAction) ~= "function" then return true end
    local got = actionAt(key)
    if action == nil then return got == nil end
    return got ~= nil and (got == action or plain(got) == plain(action))
end

--- Make this character's keys the ones in `data`: what changed, what was
--- already the same, and the keys the game refused.
local function applyBinds(data)
    local have = currentBinds()
    local res = { changed = 0, same = 0, failed = {} }
    for key in pairs(have) do
        if data[key] == nil and not KEEP[key] then
            if bind(key, nil) then res.changed = res.changed + 1
            else res.failed[#res.failed + 1] = key end
        end
    end
    for key, action in pairs(data) do
        if type(action) == "string" and key ~= UI_BINDS and not uiOverride(action) then
            if have[key] == action then res.same = res.same + 1
            elseif bind(key, action) then res.changed = res.changed + 1
            else res.failed[#res.failed + 1] = key end
        end
    end
    table.sort(res.failed)
    return res
end

--- Has the game finished loading this character's bindings? A brand-new
--- character reads the Default set (0) until then (seen by ForeverDual-
--- Gathering during the intro); the load then replaces every key bound.
local function bindingSet()
    local ok, set = call(GetCurrentBindingSet)
    return ok and tonumber(set) or nil
end

-- Keys copied before that load are put back when it lands: for a while
-- after the copy, each BINDINGS_LOADED that changed them re-applies the
-- copy. Not while Blizzard's keybinding windows are open (the player
-- switching sets himself), and never after GUARD_SECONDS.
local GUARD_SECONDS, EARLY_SECONDS = 120, 60
local guard
local bindingsSeen, loginAt = false, nil
local function clock() return GetTime and GetTime() or 0 end

local function blizzardKeysOpen()
    for _, name in ipairs({ "SettingsPanel", "QuickKeybindFrame", "KeyBindingFrame" }) do
        local f = _G[name]
        if type(f) == "table" and f.IsShown and f:IsShown() then return true end
    end
    return false
end

local keyWatch = CreateFrame("Frame")
F.RegisterEvents(keyWatch, "BINDINGS_LOADED", "PLAYER_LOGIN")
keyWatch:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then loginAt = clock() return end
    if event == "BINDINGS_LOADED" then bindingsSeen = true end
    if event == "PLAYER_REGEN_ENABLED" then self:UnregisterEvent("PLAYER_REGEN_ENABLED") end
    local g = guard
    if not g then return end
    if clock() > g.stop then guard = nil return end
    if blizzardKeysOpen() then return end
    if InCombatLockdown and InCombatLockdown() then
        pcall(self.RegisterEvent, self, "PLAYER_REGEN_ENABLED")
        return
    end
    local res = applyBinds(g.data)
    if res.changed > 0 then
        call(SaveBindings, CHARACTER_BINDINGS)
        if not g.told then
            g.told = true
            F.Print("the game loaded this character's own keys after the setup copy - your copied keybindings are back.")
        end
    end
end)

local function plural(n, one, many) return n .. " " .. (n == 1 and one or many) end

--- "BUTTON8, CTRL-F13 and 3 more"
local function someKeys(list)
    local shown = {}
    for i = 1, math.min(#list, 6) do shown[i] = list[i] end
    local s = table.concat(shown, ", ")
    if #list > 6 then s = s .. " and " .. (#list - 6) .. " more" end
    return s
end

function keybinds.apply(data, rep)
    local setBefore = bindingSet()
    local res = applyBinds(data)

    -- The UI module's own keys: replaced whole, on this character. Its
    -- settings change makes it point the keys at its buttons again.
    local ui, uiKeys = data[UI_BINDS], nil
    if type(ui) == "table" then
        if uiLoaded() then
            uiKeys = 0
            for _, list in pairs(ui) do
                if type(list) == "table" then uiKeys = uiKeys + #list end
            end
            if not sameValue(uiBinds(), ui) then
                F.Config:Write(UI_KEY, "binds", next(ui) and F.CopyTable(ui) or nil, "char")
            end
        else
            rep.skipped[#rep.skipped + 1] = "the UI module's own keys (UI not installed or turned off)"
        end
    end

    -- Saved as this character's bindings. When it was on the account's,
    -- saving them as its own switches it over (Blizzard's "Character
    -- specific keybindings" box does the same).
    call(SaveBindings, CHARACTER_BINDINGS)

    local line = res.changed .. " changed, " .. res.same .. " already the same"
    if uiKeys then line = line .. ", plus " .. plural(uiKeys, "UI key", "UI keys") end
    rep.done[#rep.done + 1] = "Keybindings (" .. line .. ")"
    if #res.failed > 0 then
        rep.skipped[#rep.skipped + 1] = plural(#res.failed, "keybinding", "keybindings")
            .. " the game wouldn't set (" .. someKeys(res.failed)
            .. " - a spell or macro this character doesn't have?)"
    end
    -- (Still loading - set 0 - is the guard's job below, not a failure.)
    local setAfter = bindingSet()
    if setAfter and setAfter ~= CHARACTER_BINDINGS and setBefore ~= 0 then
        rep.skipped[#rep.skipped + 1] = "saving the keybindings (the game kept its own set - they may be gone after you log out)"
    end

    -- Copied before the game loaded this character's own keys: watch for
    -- that load and put the copy back.
    if setBefore == 0 or (not bindingsSeen and loginAt and clock() - loginAt < EARLY_SECONDS) then
        guard = { data = data, stop = clock() + GUARD_SECONDS }
    end
end

----------------------------------------------------------------------- chat

local chat = {}
local COMBAT_LOG = 2

local function windowCount() return NUM_CHAT_WINDOWS or 10 end

local function chatFrame(i) return _G["ChatFrame" .. i] end

local function windowInfo(i)
    local ok, name, size, _, _, _, _, shown, locked, docked = call(GetChatWindowInfo, i)
    if not ok or not name or name == "" then return nil end
    return name, size, shown, locked, docked
end

local function inUse(i)
    local name, _, shown, _, docked = windowInfo(i)
    return name and (i <= COMBAT_LOG or shown or (docked and docked ~= 0)) and true or false
end

local function listOf(...)
    local t = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if v ~= nil then t[#t + 1] = v end
    end
    return t
end

function chat.capture()
    local windows = {}
    for i = 1, windowCount() do
        if inUse(i) then
            local name, size, shown, locked, docked = windowInfo(i)
            local w = { id = i, name = name, size = size, locked = locked and true or false,
                        docked = (docked and docked ~= 0) and docked or false }
            -- A free-floating window's spot (fractions of the screen) and size.
            local okP, point, x, y = call(GetChatWindowSavedPosition, i)
            if okP and point then w.pos = { point, x, y } end
            local okD, width, height = call(GetChatWindowSavedDimensions, i)
            if okD and width and height then w.dim = { width, height } end
            local ok, msgs = call(function() return listOf(GetChatWindowMessages(i)) end)
            w.msgs = ok and msgs or {}
            -- Channels come back as name, zone id, name, zone id ...
            local ok2, raw = call(function() return { GetChatWindowChannels(i) } end)
            w.chans = {}
            if ok2 then
                for j = 1, #raw, 2 do
                    if type(raw[j]) == "string" then w.chans[#w.chans + 1] = raw[j] end
                end
            end
            windows[#windows + 1] = w
        end
    end

    local colors = {}
    if type(ChatTypeInfo) == "table" then
        for kind, info in pairs(ChatTypeInfo) do
            if type(kind) == "string" and type(info) == "table" and info.r then
                colors[kind] = { r = info.r, g = info.g, b = info.b, cls = info.colorNameByClass and true or false }
            end
        end
    end
    return { windows = windows, colors = colors }
end

local function setupWindow(frame, w, isCombatLog)
    if not frame then return end
    if FCF_SetWindowName then call(FCF_SetWindowName, frame, w.name) end
    if FCF_SetChatWindowFontSize and w.size then call(FCF_SetChatWindowFontSize, nil, frame, w.size) end
    if isCombatLog then return end
    if frame.RemoveAllMessageGroups then
        call(frame.RemoveAllMessageGroups, frame)
        for _, g in ipairs(w.msgs or {}) do call(frame.AddMessageGroup, frame, g) end
    end
    if frame.RemoveAllChannels then
        call(frame.RemoveAllChannels, frame)
        for _, c in ipairs(w.chans or {}) do call(frame.AddChannel, frame, c) end
    end
end

-- Docked into the General tab bar, or free-floating where the source had
-- it. General itself is placed by Edit Mode (the layout part).
local function placeWindow(frame, id, w)
    if not frame or id == 1 then return end
    if w.docked then
        if not frame.isDocked and FCF_DockFrame then call(FCF_DockFrame, frame, w.docked) end
    else
        if FCF_UnDockFrame then call(FCF_UnDockFrame, frame) end
        if w.pos and SetChatWindowSavedPosition then call(SetChatWindowSavedPosition, id, w.pos[1], w.pos[2], w.pos[3]) end
        if w.dim and SetChatWindowSavedDimensions then call(SetChatWindowSavedDimensions, id, w.dim[1], w.dim[2]) end
        if SetChatWindowShown then call(SetChatWindowShown, id, true) end
        if FCF_RestorePositionAndDimensions then call(FCF_RestorePositionAndDimensions, frame) end
    end
    if SetChatWindowLocked and w.locked ~= nil then call(SetChatWindowLocked, id, w.locked and true or false) end
end

function chat.apply(data, rep)
    local wanted = {}
    for _, w in ipairs(data.windows or {}) do wanted[#wanted + 1] = w end
    table.sort(wanted, function(a, b) return (a.id or 99) < (b.id or 99) end)

    -- General and Combat Log always exist; the extra tabs are rebuilt in
    -- order so they come out in the same order as the source's.
    for i = windowCount(), COMBAT_LOG + 1, -1 do
        if inUse(i) and FCF_Close then call(FCF_Close, chatFrame(i)) end
    end

    local made = 0
    for _, w in ipairs(wanted) do
        if w.id and w.id <= COMBAT_LOG then
            setupWindow(chatFrame(w.id), w, w.id == COMBAT_LOG)
            placeWindow(chatFrame(w.id), w.id, w)
        elseif FCF_OpenNewWindow then
            local nextId = FCF_GetNextOpenChatWindowIndex and FCF_GetNextOpenChatWindowIndex()
            if nextId then
                call(FCF_OpenNewWindow, w.name, true)
                setupWindow(chatFrame(nextId), w, false)
                placeWindow(chatFrame(nextId), nextId, w)
                made = made + 1
            else
                rep.skipped[#rep.skipped + 1] = "chat tab \"" .. tostring(w.name) .. "\" (no free chat window)"
            end
        end
    end

    for kind, c in pairs(data.colors or {}) do
        if ChangeChatColor and c.r then call(ChangeChatColor, kind, c.r, c.g, c.b) end
        if SetChatColorNameByClass then call(SetChatColorNameByClass, kind, c.cls and true or false) end
    end
    rep.reload = true
    rep.done[#rep.done + 1] = "Chat windows (" .. (#wanted) .. " tabs)"
end

--------------------------------------------------------------------- macros

local macros = {}
local ACCOUNT_SLOTS = MAX_ACCOUNT_MACROS or 120

function macros.capture()
    local ok, numAccount, numChar = call(GetNumMacros)
    if not ok then return nil end
    local out = {}
    local function add(i, perChar)
        local ok2, name, icon, body = call(GetMacroInfo, i)
        if ok2 and name then out[#out + 1] = { name = name, icon = icon, body = body or "", char = perChar } end
    end
    for i = 1, numAccount or 0 do add(i, false) end
    for i = ACCOUNT_SLOTS + 1, ACCOUNT_SLOTS + (numChar or 0) do add(i, true) end
    return out
end

function macros.apply(data, rep)
    local have = {}
    for _, m in ipairs(macros.capture() or {}) do have[m.name] = true end
    local made, full = 0, 0
    for _, m in ipairs(data) do
        if type(m) == "table" and m.name and not have[m.name] then
            if call(CreateMacro, m.name, m.icon or "INV_MISC_QUESTIONMARK", m.body or "", m.char and true or nil) then
                made = made + 1
                have[m.name] = true
            else
                full = full + 1
            end
        end
    end
    rep.done[#rep.done + 1] = "Macros (" .. made .. " added)"
    if full > 0 then rep.skipped[#rep.skipped + 1] = full .. " macros (no room left)" end
end

------------------------------------------------------------------- Engine

local IMPL = { suite = suite, windows = windows, layout = layout, options = options, keys = keybinds, chat = chat, macros = macros }

-- The order parts are copied in: macros before keys, so a key bound to a
-- macro the copy adds finds it (2.9.9 added the macros last, and every
-- such key was refused). The keys after the suite settings, so the UI's
-- own keys in the keys part have the last word.
local APPLY_ORDER = { "suite", "windows", "layout", "options", "macros", "keys", "chat" }

--- This character's setup: { partKey = data } for the parts asked for
--- (all of them when `parts` is nil).
function Setup:Capture(parts)
    local out = {}
    for _, p in ipairs(self.PARTS) do
        if not parts or parts[p.key] then
            local ok, data = pcall(IMPL[p.key].capture)
            if ok and data ~= nil then out[p.key] = data end
        end
    end
    return out
end

--- Parts ticked by default.
function Setup:DefaultParts()
    local t = {}
    for _, p in ipairs(self.PARTS) do t[p.key] = p.default end
    return t
end

local pending
local waiter = CreateFrame("Frame")
waiter:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
    local job = pending
    pending = nil
    if job then Setup:Apply(job.data, job.parts, job.label, job.opts) end
end)

--- Copy `data` (a Capture() result) onto this character, for the parts
--- ticked in `parts`. opts.undo marks an undo (no new undo is saved);
--- opts.done(report) is called when finished. In combat it waits.
function Setup:Apply(data, parts, label, opts)
    opts = opts or {}
    if InCombatLockdown and InCombatLockdown() then
        pending = { data = data, parts = parts, label = label, opts = opts }
        waiter:RegisterEvent("PLAYER_REGEN_ENABLED")
        F.Print("copying the setup when combat ends.")
        return nil
    end

    local rep = { label = label or "a setup", done = {}, skipped = {}, undo = opts.undo }
    local chosen = {}
    for _, p in ipairs(self.PARTS) do
        if parts[p.key] and data[p.key] ~= nil then chosen[p.key] = true end
    end

    if not opts.undo then
        local before = self:Capture(chosen)
        before.macros = nil  -- added macros aren't taken away again
        local c = ForeverForgeCharDB
        if type(c) == "table" then
            c.setupUndo = { stamp = time and time() or 0, label = rep.label, data = before }
        end
    end

    for _, key in ipairs(APPLY_ORDER) do
        if chosen[key] then
            local ok, err = pcall(IMPL[key].apply, data[key], rep)
            if not ok then rep.skipped[#rep.skipped + 1] = byKey[key].name .. " (error: " .. tostring(err) .. ")" end
        end
    end

    if opts.done then opts.done(rep) end
    return rep
end

function Setup:CanUndo()
    local c = ForeverForgeCharDB
    return type(c) == "table" and type(c.setupUndo) == "table"
end

function Setup:UndoInfo()
    return ForeverForgeCharDB and ForeverForgeCharDB.setupUndo
end

function Setup:Undo(done)
    local u = self:UndoInfo()
    if type(u) ~= "table" then return nil end
    local parts = {}
    for k in pairs(u.data or {}) do parts[k] = true end
    ForeverForgeCharDB.setupUndo = nil
    return self:Apply(u.data or {}, parts, "your setup from before", { undo = true, done = done })
end

--------------------------------------------------------------- Strings

--- A setup as a paste-able string: FORGE2 (packed, about a sixth of the
--- size) when the game can pack it, else FORGE1 (Serialize.Share).
--- `who`: whose setup it is (another character's saved one), else this one.
function Setup:Encode(data, who)
    local names = {}
    for _, p in ipairs(self.PARTS) do
        if data[p.key] ~= nil then names[#names + 1] = p.key end
    end
    return F.Serialize.Share(data, {
        kind = "setup",
        who = who or F.CharacterName() or "?",
        ver = F.VERSION,
        parts = table.concat(names, ","),
    })
end

--- data, meta from a pasted string - or nil and a reason. An older
--- settings-only string reads as a setup holding just the suite part.
--- A cut-off string is refused whole (third return: info.cutoff).
function Setup:Decode(text)
    local data, meta, info = F.Serialize.Decode(text)
    if not data then return nil, meta, info end
    if meta.kind ~= "setup" then
        return { suite = data }, meta, info
    end
    -- An older string (no end marker): its parts are written in name
    -- order, so a part it lists that's missing - when it would come after
    -- every part that arrived - means the paste stopped before it.
    if not info.size and type(meta.parts) == "string" then
        local lastHere
        for key in pairs(data) do
            if type(key) == "string" and (not lastHere or key > lastHere) then lastHere = key end
        end
        for key in meta.parts:gmatch("[^,]+") do
            if data[key] == nil and lastHere and key > lastHere then
                info.cutoff = true
                return nil, F.Serialize.CutOffMessage(info.length), info
            end
        end
    end
    local out = {}
    for _, p in ipairs(self.PARTS) do
        if data[p.key] ~= nil then out[p.key] = data[p.key] end
    end
    if not next(out) then return nil, "That string doesn't hold a setup.", info end
    return out, meta, info
end

------------------------------------------------------------- Snapshots

-- Every character's setup, saved while it plays (see Lifecycle), account-wide:
-- ForeverForgeDB.setups[playerKey] = { stamp, class, level, name, format, data }
--
-- FORMAT goes up whenever a part is added or captures more. A snapshot
-- with an older format was saved before that, so it can be missing what
-- a newer one holds; the copy window says so until that character logs
-- in again and saves a fresh one.
Setup.FORMAT = 4
-- 3: saved while playing, never at logout - by then the game hands back
--    the default Edit Mode layout, so format 2 snapshots hold "Modern".
-- 4: keys hold the UI module's own keys, mouse buttons 6+ and F13-F24
--    (2.9.10, Krowe).

local function store()
    if type(ForeverForgeDB) ~= "table" then return nil end
    ForeverForgeDB.setups = ForeverForgeDB.setups or {}
    return ForeverForgeDB.setups
end

function Setup:Snapshot()
    local s = store()
    if not s then return end
    local name = F.CharacterName()
    if not name then return end
    local _, class = UnitClass("player")
    s[F.PlayerKey()] = {
        stamp = time and time() or 0,
        name = name,
        class = class,
        level = UnitLevel("player"),
        format = self.FORMAT,
        data = self:Capture(),
    }
end

--- Other characters' saved setups, newest first:
--- { key, name, class, level, stamp, outdated }
function Setup:Characters()
    local s = store() or {}
    local me = F.PlayerKey()
    local out = {}
    for key, snap in pairs(s) do
        if key ~= me and type(snap) == "table" and type(snap.data) == "table" then
            out[#out + 1] = { key = key, name = snap.name or key, class = snap.class,
                              level = snap.level, stamp = snap.stamp or 0,
                              outdated = (tonumber(snap.format) or 1) < self.FORMAT }
        end
    end
    table.sort(out, function(a, b) return a.stamp > b.stamp end)
    return out
end

function Setup:CharacterData(key)
    local s = store()
    local snap = s and s[key]
    return snap and snap.data
end

------------------------------------------------------------ Lifecycle

-- True when this character had no ForeverForge data before this login;
-- set by Init before the config layer creates it.
Setup.freshCharacter = false

local NEW_CHARACTER_LEVEL = 10

-- The snapshot is taken while playing: 8 s and 30 s after login, then
-- after anything it holds changes, and when the copy or export window
-- opens. It reads every option and key, so a change only marks it out of
-- date: it is taken once nothing has changed for QUIET seconds (tweaking
-- settings or dragging windows keeps pushing it back), and never in combat.
-- Never at logout - by then C_EditMode reports the default layout (and
-- chat is half torn down), so a logout snapshot copied "Modern" instead
-- of the real layout.
local QUIET = 45
local dirty = false
local lastChange = 0
local checkQueued = false

local function now() return GetTime and GetTime() or 0 end

local function inCombat()
    return InCombatLockdown and InCombatLockdown() and true or false
end

--- Take the snapshot now if anything changed since the last one.
local function snapshotIfDirty()
    if not dirty or inCombat() then return end
    dirty = false
    pcall(Setup.Snapshot, Setup)
end
Setup.SnapshotIfDirty = snapshotIfDirty

local function checkQuiet()
    checkQueued = false
    if not dirty then return end
    local wait = QUIET - (now() - lastChange)
    -- Still changing, or in a fight: look again later.
    if wait > 0 or inCombat() then
        checkQueued = true
        C_Timer.After(wait > 0 and wait or QUIET, checkQuiet)
        return
    end
    snapshotIfDirty()
end

local function queueSnapshot()
    dirty = true
    lastChange = now()
    if checkQueued or not (C_Timer and C_Timer.After) then return end
    checkQueued = true
    C_Timer.After(QUIET, checkQuiet)
end
Setup.QueueSnapshot = queueSnapshot

local CHANGE_EVENTS = {
    "EDIT_MODE_LAYOUTS_UPDATED", "UPDATE_BINDINGS", "BINDINGS_LOADED", "CVAR_UPDATE",
    "UPDATE_CHAT_WINDOWS", "UPDATE_FLOATING_CHAT_WINDOWS", "UPDATE_CHAT_COLOR",
    "UPDATE_MACROS",
}

local life = CreateFrame("Frame")
F.RegisterEvents(life, "PLAYER_LOGIN")
life:SetScript("OnEvent", function(_, event)
    if event ~= "PLAYER_LOGIN" then
        queueSnapshot()
        return
    end
    -- Login: snapshot once everything has loaded, then follow changes.
    -- A new character is offered the copy window.
    F.RegisterEvents(life, unpack(CHANGE_EVENTS))
    F.Registry:On("FG_SETTING_CHANGED", queueSnapshot)
    -- Saving in Edit Mode doesn't always raise an event of its own.
    if EventRegistry and EventRegistry.RegisterCallback then
        pcall(EventRegistry.RegisterCallback, EventRegistry, "EditMode.SavedLayouts", queueSnapshot, Setup)
        pcall(EventRegistry.RegisterCallback, EventRegistry, "EditMode.Exit", queueSnapshot, Setup)
    end
    -- Opening the copy or export window brings this character's saved
    -- setup up to date. Not the first-login offer: a few seconds in, Edit
    -- Mode's layouts may not have arrived yet.
    if F.SetupWindow and hooksecurefunc then
        pcall(hooksecurefunc, F.SetupWindow, "ShowCopy", function(_, firstLogin)
            if not firstLogin then snapshotIfDirty() end
        end)
        pcall(hooksecurefunc, F.SetupWindow, "ShowExport", snapshotIfDirty)
    end
    if C_Timer and C_Timer.After then
        -- Twice: Edit Mode's layouts can arrive late on a slow login.
        C_Timer.After(8, function() pcall(Setup.Snapshot, Setup) end)
        C_Timer.After(30, function() pcall(Setup.Snapshot, Setup) end)
        if Setup.freshCharacter and (UnitLevel("player") or 99) <= NEW_CHARACTER_LEVEL
            and F.Config:GetStore("core"):Get("general.offerSetup", true) then
            C_Timer.After(3, function()
                if F.SetupWindow then F.SetupWindow:ShowCopy(true) end
            end)
        end
    end
end)
