--[[---------------------------------------------------------------------------
    ForeverForge - Core/Serialize.lua

    Settings as a line of text, for sharing between players.

        FORGE1;@who=Walord Icyhot;@ver=1.15.0;bags.layout.slotSize=n30;...

    Each entry is a path and a typed value: n number, b boolean (b1/b0),
    s string, t empty table. Path segments are table keys; a numeric key is
    written #17056. Anything that could be mistaken for syntax is
    percent-encoded - including |, which WoW edit boxes refuse outright.

    Decoding is a plain parser. A string pasted in from someone else is never
    run as code.

    Cut-off pastes (2.9.6): a long string - a whole setup is ~110,000
    characters - can arrive only in part (a preview of the file, a paste
    limit). Strings made since 2.9.6 say how long they are at the front
    (@size=) and end with ;@end=<entries before it>, so a missing tail is
    caught wherever the cut falls. For older strings a broken LAST entry
    means "cut off". Either way nothing is read, so a cut-off string is
    never half applied. Older cores read the two new entries as plain
    information and ignore them.

    FORGE2 (2.9.6): the same FORGE1 text, packed to about a sixth of its
    size so a whole setup fits where a paste stops at ~50,000 characters:

        FORGE2:<Base64( zlib( FORGE1 text ) )>

    zlib = C_EncodingUtil.CompressString(text, Enum.CompressionMethod.Zlib,
    OptimizeForSize) - RFC 1950, the same as Python's zlib.compress, so a
    string can be packed outside the game (D:/AddonVersions/Tools/
    setup_to_forge2.py). Base64 is the Standard RFC 4648 alphabet with
    padding (Python's base64.b64encode). zlib's checksum catches a cut-off
    or damaged paste. Unpacked, it is read exactly like FORGE1. Sharing
    (Serialize.Share) writes FORGE2 when the game can pack it and read it
    back, else FORGE1. Cores before 2.9.6 can't read FORGE2.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local Serialize = {}
F.Serialize = Serialize

local HEADER = "FORGE1"
local HEADER2 = "FORGE2:"
local MAX_PACKED = 4000000   -- characters of FORGE2 text read at most
local MAX_ENTRIES = 20000
local MAX_DEPTH = 24

local function esc(s)
    return (tostring(s):gsub("[%%%.;=#|%c]", function(c)
        return string.format("%%%02X", string.byte(c))
    end))
end

local function unesc(s)
    return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function number(v)
    if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
    return string.format("%.10g", v)
end

local function sortedKeys(t)
    local keys = {}
    for k in pairs(t) do
        if type(k) == "string" or type(k) == "number" then keys[#keys + 1] = k end
    end
    table.sort(keys, function(a, b)
        if type(a) ~= type(b) then return type(a) == "number" end
        return a < b
    end)
    return keys
end

--- @param data  { moduleKey = settingsTable, ... }
--- @param meta  { who = , ver = , ... } shown to whoever imports it
function Serialize.Encode(data, meta)
    local parts = { HEADER }
    for _, k in ipairs(sortedKeys(meta or {})) do
        parts[#parts + 1] = "@" .. esc(k) .. "=" .. esc(meta[k])
    end

    local function walk(t, prefix, depth)
        if depth > MAX_DEPTH then return end
        for _, k in ipairs(sortedKeys(t)) do
            local v = t[k]
            local seg = type(k) == "number" and ("#" .. number(k)) or esc(k)
            local path = prefix and (prefix .. "." .. seg) or seg
            local tv = type(v)
            if tv == "table" then
                if next(v) == nil then parts[#parts + 1] = path .. "=t"
                else walk(v, path, depth + 1) end
            elseif tv == "number" then
                parts[#parts + 1] = path .. "=n" .. number(v)
            elseif tv == "boolean" then
                parts[#parts + 1] = path .. "=b" .. (v and "1" or "0")
            elseif tv == "string" then
                parts[#parts + 1] = path .. "=s" .. esc(v)
            end
        end
    end
    walk(data or {}, nil, 1)

    -- The end marker counts the entries before it (the header included);
    -- @size is the whole string's length, so a cut-off paste can say how
    -- much of it arrived. (@size goes in with the other @ entries - counted
    -- in the end marker's number, and the length it states counts itself.)
    parts[#parts + 1] = "@end=" .. (#parts + 1)
    local rest = #table.concat(parts, ";")
    local size = rest + #";@size=" + #tostring(rest)
    if #tostring(size) ~= #tostring(rest) then size = size + 1 end
    table.insert(parts, 2, "@size=" .. size)
    return table.concat(parts, ";")
end

------------------------------------------------------------- FORGE2

local function codec()
    local E = C_EncodingUtil
    if type(E) == "table" and E.CompressString and E.DecompressString
        and E.EncodeBase64 and E.DecodeBase64 then return E end
end

local function zlibMethod()
    return (Enum and Enum.CompressionMethod and Enum.CompressionMethod.Zlib) or 1
end

local function smallest()
    return (Enum and Enum.CompressionLevel and Enum.CompressionLevel.OptimizeForSize) or 2
end

--- FORGE2 text -> the FORGE1 text inside, or nil and why ("nocodec" when
--- this game can't unpack it, "damaged" otherwise).
function Serialize.Unpack(str)
    local body = tostring(str or ""):sub(#HEADER2 + 1):gsub("%s", "")
    if body == "" or #body > MAX_PACKED or body:find("[^%w%+/=]") or #body % 4 ~= 0 then
        return nil, "damaged"
    end
    local E = codec()
    if not E then return nil, "nocodec" end
    local ok, packed = pcall(E.DecodeBase64, body)
    if not ok or type(packed) ~= "string" or packed == "" then return nil, "damaged" end
    local ok2, text = pcall(E.DecompressString, packed, zlibMethod())
    if not ok2 or type(text) ~= "string" or text:sub(1, #HEADER + 1) ~= HEADER .. ";" then
        return nil, "damaged"
    end
    return text
end

--- FORGE1 text -> FORGE2, or nil when this game can't pack it (or the
--- packed string wouldn't read back the same).
function Serialize.Pack(text)
    local E = codec()
    if not E or type(text) ~= "string" or text:sub(1, #HEADER + 1) ~= HEADER .. ";" then return nil end
    local ok, packed = pcall(E.CompressString, text, zlibMethod(), smallest())
    if not ok or type(packed) ~= "string" or packed == "" then return nil end
    local ok2, b64 = pcall(E.EncodeBase64, packed)
    if not ok2 or type(b64) ~= "string" or b64 == "" or b64:find("[^%w%+/=]") then return nil end
    local out = HEADER2 .. b64
    if Serialize.Unpack(out) ~= text then return nil end
    return out
end

--- The string to share: FORGE2 when this game can pack it, else FORGE1.
function Serialize.Share(data, meta)
    local text = Serialize.Encode(data, meta)
    return Serialize.Pack(text) or text
end

--- 12345 -> "12,345"
local function commas(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

--- What to say when only part of a string arrived. `pasted`: characters
--- that did; `whole`: how long the string is, when it says so.
function Serialize.CutOffMessage(pasted, whole)
    pasted = tonumber(pasted) or 0
    whole = tonumber(whole)
    local how
    if whole and whole > pasted then
        how = "This string looks cut off: only " .. commas(pasted) .. " of its " .. commas(whole)
            .. " characters were pasted."
    else
        how = "This string looks cut off: only part of it was pasted (" .. commas(pasted) .. " characters arrived)."
    end
    local size = whole or pasted
    local long = size >= 10000
        and (" It's long (about " .. commas(math.floor(size / 1000 + 0.5) * 1000) .. " characters): ")
        or " "
    return how .. long .. "Open the .txt file, press Ctrl+A then Ctrl+C, and paste again."
end

local function setAt(root, segments, value)
    local node = root
    for i = 1, #segments - 1 do
        local k = segments[i]
        if type(node[k]) ~= "table" then node[k] = {} end
        node = node[k]
    end
    node[segments[#segments]] = value
end

--- Returns data, meta, info - or nil, a reason and info. info: { length =
--- characters read, size = the length the string says it has (2.9.6 on),
--- cutoff = true when only part of the string arrived }.
function Serialize.Decode(str)
    if type(str) ~= "string" then return nil, "Nothing to read." end
    -- Line breaks and a doubled pipe are what copying can add; neither is
    -- ever part of a real string.
    str = str:gsub("[\r\n]", ""):gsub("||", "|"):match("^%s*(.-)%s*$")
    local info = { length = #str }

    if str:sub(1, #HEADER2) == HEADER2 then
        if str:find(HEADER2, #HEADER2 + 1, true) then
            return nil, "That's two strings pasted one after the other. Clear the box and paste just one.", info
        end
        local text, why = Serialize.Unpack(str)
        if not text then
            if why == "nocodec" then
                return nil, "This game can't unpack that string (it needs WoW's C_EncodingUtil).", info
            end
            info.cutoff = true
            return nil, "This string looks cut off or damaged (" .. commas(info.length)
                .. " characters pasted) - copy the whole file again: open the .txt file, press Ctrl+A then Ctrl+C, and paste again.", info
        end
        -- Unpacked: read just like a FORGE1 string. (info.length stays
        -- what was pasted.)
        info.packed, info.unpacked = true, #text
        str = text
    elseif str:sub(1, #HEADER + 1) ~= HEADER .. ";" and str ~= HEADER then
        return nil, "That isn't a ForeverForge settings string.", info
    end

    -- Pasted twice: the second header follows straight on (";" can't be
    -- inside a value - it is always escaped).
    if str:find(HEADER .. ";@", 2, true) then
        return nil, "That's two strings pasted one after the other. Clear the box and paste just one.", info
    end
    local entries = {}
    for entry in str:gmatch("[^;]+") do
        entries[#entries + 1] = entry
        if #entries > MAX_ENTRIES + 2 then return nil, "That string is too long to be settings.", info end
    end
    local last = #entries

    local function cutOff(whole)
        info.cutoff = true
        return nil, Serialize.CutOffMessage(info.length, whole), info
    end

    local data, meta = {}, {}
    local function damaged(count)
        -- Only the last entry broken: the paste stopped part-way through it.
        if count == last then return cutOff(tonumber(meta.size)) end
        return nil, "The string is damaged (entry " .. count .. ").", info
    end

    local endAt
    for count = 2, last do
        local entry = entries[count]
        local path, value = entry:match("^([^=]+)=(.*)$")
        if not path then return damaged(count) end

        if path:sub(1, 1) == "@" then
            local key = unesc(path:sub(2))
            if key == "end" then endAt = endAt or count end
            meta[key] = unesc(value)
        else
            local segments = {}
            for seg in path:gmatch("[^%.]+") do
                local n = seg:match("^#(%-?[%d%.eE%+%-]+)$")
                segments[#segments + 1] = n and tonumber(n) or unesc(seg)
            end
            if #segments == 0 or #segments > MAX_DEPTH then return damaged(count) end

            local kind, raw = value:sub(1, 1), value:sub(2)
            local v
            if kind == "n" then v = tonumber(raw)
            elseif kind == "b" then v = (raw == "1")
            elseif kind == "s" then v = unesc(raw)
            elseif kind == "t" then v = {}
            end
            if v == nil then return damaged(count) end
            setAt(data, segments, v)
        end
    end
    if last - 1 > MAX_ENTRIES then return nil, "That string is too long to be settings.", info end

    -- A string that says how long it is (2.9.6 on) must end with its end
    -- marker, counting every entry before it.
    local size = tonumber(meta.size)
    if size or meta["end"] then
        if endAt ~= last or tonumber(meta["end"]) ~= last - 1 then
            if size and #str < size then return cutOff(size) end
            if not endAt then return cutOff(size) end
            return nil, "The string is damaged (it doesn't end the way it started).", info
        end
    end
    info.size = size
    meta.size, meta["end"] = nil, nil

    if next(data) == nil then return nil, "That string has no settings in it.", info end
    return data, meta, info
end
