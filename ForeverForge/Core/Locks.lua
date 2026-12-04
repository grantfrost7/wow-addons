--[[---------------------------------------------------------------------------
    ForeverForge - Core/Locks.lua

    Lock / unlock everything at once (Olli 11-13: "In core, have an option
    to Lock/Unlock all frames for all modules, on top of the individual
    modules having their own lock options"). Each addon keeps its own lock;
    this flips all of them together:

      Skill Tracker   its bars              (skills  display.locked)
      Info Panels     the panels            (infopanels general.locked)
      Bags            the bag window        (bags    frame.locked)
      Auction         the mail gold panel   (auction mail.locked)
      Core            Blizzard's bags       (core    blizzBags.unlocked)
      ...and anything an addon registers itself (F.Locks:Register) - the
      UI module's move mode, so "unlock" lets you drag its frames too.

    Only installed addons count. The settings are written at the scope the
    settings window's SAVE TO is on, like any change you make there. Ways
    in: Settings » General » LOCK ALL / UNLOCK ALL, /forge lock, /forge
    unlock, and a key (Key Bindings » ForeverForge: "Lock or unlock all").

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local L = {}
F.Locks = L

-- { module, path, what it is, inverted (true: the setting says "unlocked") }
L.SETTINGS = {
    { "skills", "display.locked", "Skill Tracker bars" },
    { "infopanels", "general.locked", "Info Panels" },
    { "bags", "frame.locked", "the bag window" },
    { "auction", "mail.locked", "the mail gold panel" },
    { "core", "blizzBags.unlocked", "Blizzard's bags", true },
}

L.custom = {}   -- key -> { name, isLocked = fn() -> bool, set = fn(locked) }

--- An addon's own lock (one that isn't a plain setting).
function L:Register(key, def)
    if type(key) ~= "string" or type(def) ~= "table" or type(def.set) ~= "function" then return end
    self.custom[key] = def
end

local function present(module)
    if module == "core" then return true end
    return F.Registry and F.Registry.Get and F.Registry:Get(module) ~= nil
end

--- Every lock there is right now: { name, locked = bool }.
function L.List()
    local out = {}
    for _, s in ipairs(L.SETTINGS) do
        if present(s[1]) then
            local v = F.Config:GetStore(s[1]):Get(s[2], s[4] and false or false)
            local locked = (s[4] and not v) or (not s[4] and v and true) or false
            out[#out + 1] = { name = s[3], locked = locked, setting = s }
        end
    end
    for key, def in pairs(L.custom) do
        local ok, locked = pcall(def.isLocked or function() return nil end)
        out[#out + 1] = { name = def.name or key, locked = ok and locked and true or false, custom = def }
    end
    return out
end

--- "locked", "unlocked" or "mixed" (nil when there's nothing to lock).
function L.State()
    local list = L.List()
    if #list == 0 then return nil end
    local nLocked = 0
    for _, e in ipairs(list) do if e.locked then nLocked = nLocked + 1 end end
    if nLocked == #list then return "locked" end
    if nLocked == 0 then return "unlocked" end
    return "mixed"
end

--- Lock (true) or unlock (false) everything. Says what it did.
function L.SetAll(locked, quiet)
    locked = locked and true or false
    local names = {}
    for _, e in ipairs(L.List()) do
        if e.setting then
            local s = e.setting
            local value = locked
            if s[4] then value = not locked end
            F.Config:Write(s[1], s[2], value)
        elseif e.custom then
            pcall(e.custom.set, locked)
        end
        names[#names + 1] = e.name
    end
    if not quiet and #names > 0 then
        F.Print((locked and "locked: " or "unlocked: ") .. table.concat(names, ", ") .. ".")
    end
    return #names
end

--- Lock everything unless all of it is locked already (the key).
function L.Toggle()
    L.SetAll(L.State() ~= "locked")
end

BINDING_HEADER_FOREVERFORGE = BINDING_HEADER_FOREVERFORGE or "ForeverForge"
BINDING_NAME_FOREVERFORGE_LOCKALL = "Lock or unlock all ForeverForge frames"
