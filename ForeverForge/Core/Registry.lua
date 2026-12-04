--[[---------------------------------------------------------------------------
    ForeverForge - Core/Registry.lua

    Modules announce themselves here. The registry knows three different
    things, and the settings window needs all of them:

        registered  - loaded and talking to us
        installed   - present in the AddOns folder, possibly disabled
        known       - in the manifest, whether or not it is on this machine

    It also carries the tiny message bus the suite uses instead of wiring
    modules to each other directly.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local Registry = {}
F.Registry = Registry

local modules = {}      -- key -> info
local order = {}         -- sorted keys
local listeners = {}     -- event -> { fn, ... }

--------------------------------------------------------------------- Messages

function Registry:On(event, fn)
    listeners[event] = listeners[event] or {}
    table.insert(listeners[event], fn)
end

function Registry:Broadcast(event, ...)
    local list = listeners[event]
    if not list then return end
    for _, fn in ipairs(list) do
        local ok, err = pcall(fn, ...)
        if not ok then
            -- Into the error log (Settings » Errors & reports), not chat.
            if F.Errors then F.Errors.Caught(event .. " listener", err) end
        end
    end
end

------------------------------------------------------------------- Schema help

--- Walk a settings schema and build the flat default table Config wants.
local function defaultsFromSchema(schema)
    local out = {}
    if type(schema) ~= "table" then return out end
    for _, category in ipairs(schema) do
        for _, opt in ipairs(category.options or {}) do
            -- A get/set option stores its value itself (CIP's per-panel
            -- fields, a hidden flag): no default at its pseudo-key.
            if opt.key ~= nil and opt.default ~= nil and not opt.set and opt.type ~= "header" then
                F.SetPath(out, opt.key, opt.default)
            end
        end
    end
    return out
end
Registry.DefaultsFromSchema = defaultsFromSchema

------------------------------------------------------------------ Registration

--- @param key    short id, e.g. "bags"
--- @param info   { name, version, order, schema, addonName }
function Registry:Register(key, info)
    info = info or {}
    info.key = key
    info.name = info.name or key
    info.version = info.version or "0.0.0"
    info.order = info.order or 50
    info.schema = info.schema or {}
    info.addonName = info.addonName or ("ForeverForge_" .. key)

    modules[key] = info
    info.store = F.Config:RegisterNamespace(key, defaultsFromSchema(info.schema))

    order = {}
    for k in pairs(modules) do order[#order + 1] = k end
    table.sort(order, function(a, b)
        local ma, mb = modules[a], modules[b]
        if ma.order ~= mb.order then return ma.order < mb.order end
        return ma.name < mb.name
    end)

    self:Broadcast("FG_MODULE_REGISTERED", key, info)
    return info.store
end

function Registry:Get(key) return modules[key] end

function Registry:Iterate()
    local i = 0
    return function()
        i = i + 1
        local key = order[i]
        if key then return key, modules[key] end
    end
end

function Registry:Count()
    return #order
end

------------------------------------------------------------- Install detection

local installedCache, installedCacheAt = nil, 0

--- Every addon whose folder name starts with ForeverForge, with its enabled
--- state. A module that is installed but disabled still shows in the picker,
--- greyed, so its settings doing nothing is explained rather than mysterious.
function Registry:ScanInstalled(force)
    local now = GetTime and GetTime() or 0
    if installedCache and not force and (now - installedCacheAt) < 5 then
        return installedCache
    end

    local found = {}
    local api = F.API
    local count = api.GetNumAddOns and api.GetNumAddOns() or 0

    for i = 1, count do
        local name = api.GetAddOnInfo and api.GetAddOnInfo(i)
        if name and name:find("^ForeverForge") then
            local enabled = true
            if api.IsAddOnLoaded then
                enabled = api.IsAddOnLoaded(name) and true or false
            end
            local version = api.GetAddOnMetadata and api.GetAddOnMetadata(name, "Version")
            found[name] = { name = name, loaded = enabled, version = version }
        end
    end

    installedCache, installedCacheAt = found, now
    return found
end

function Registry:IsInstalled(addonName)
    local list = self:ScanInstalled()
    return list[addonName] ~= nil
end

--- Status for the module picker: "active" | "disabled" | "missing".
function Registry:StatusOf(key)
    local info = modules[key]
    if info then return "active" end

    local manifest = F.Manifest and F.Manifest:Get(key)
    local addonName = (manifest and manifest.addonName) or ("ForeverForge_" .. key)
    if self:IsInstalled(addonName) then return "disabled" end
    return "missing"
end
