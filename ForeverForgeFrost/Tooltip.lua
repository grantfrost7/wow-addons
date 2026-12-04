--[[---------------------------------------------------------------------------
    ForeverForge Frost - Tooltip.lua

    Item tooltips: the expected disenchant value of a green armor piece or
    weapon (required level 21-60) with the Arcane Salvager buff, after the 5%
    AH cut - the DE Values tab's number for its kind and level, priced from
    the latest mat scan. One line; hold Shift for the breakdown. The value
    turns amber, marked "old prices", once a mat price is over 30 min old.
-------------------------------------------------------------------------------]]

if not (ForeverForge and ForeverForgeAuction and ForeverForgeFrost) then return end

local A = ForeverForgeAuction
local Frost = ForeverForgeFrost

local TIPS = { GameTooltip = true, ItemRefTooltip = true }
local HEAD = "|cff66ccff"
local DIM = "|cff8a9ba8"
local WARN = "|cffffbf40"

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

local function ago(at)
    if not at then return "never" end
    local s = time() - at
    if s < 60 then return "just now" end
    if s < 3600 then return math.floor(s / 60) .. " min ago" end
    if s < 86400 then return math.floor(s / 3600) .. " h ago" end
    return math.floor(s / 86400) .. " d ago"
end

local function addLines(tip, itemID)
    if Frost.DB().tooltip == false then return end
    local value, _, range = Frost.ItemValue(itemID)
    if not value then return end
    local _, fresh = Frost.RangeValue(range)

    tip:AddLine(" ")
    tip:AddDoubleLine(HEAD .. "Frost DE value|r " .. DIM .. "(Salvager, after 5% cut)|r"
        .. (fresh and "" or (" " .. WARN .. "old prices|r")),
        fresh and A.Money(value) or (WARN .. A.MoneyPlain(value) .. "|r"))

    if IsShiftKeyDown() then
        tip:AddLine(DIM .. "  " .. Frost.KIND[range.kind].label .. ", required level " .. range.min .. "-" .. range.max
            .. " (item level " .. range.ilvl .. "), per disenchant:|r")
        for _, term in ipairs(range.terms) do
            local price, at = Frost.MatPrice(term[1])
            tip:AddDoubleLine(string.format("%s    %.2f x %s|r", DIM, term[2], Frost.MAT_NAME[term[1]]),
                price and (A.MoneyPlain(math.floor(price * term[2] + 0.5)) .. DIM .. "  (" .. A.MoneyPlain(price)
                    .. " ea, " .. ago(at) .. ")|r") or "-")
        end
    end
end

local function onItem(tip, data)
    if type(tip) ~= "table" or type(tip.GetName) ~= "function" or not TIPS[tip:GetName() or ""] then return end
    local link, id
    if type(tip.GetItem) == "function" then
        local _
        _, link, id = tip:GetItem()
    end
    id = id or (data and data.id)
    if not id and type(link) == "string" and not secret(link) then id = tonumber(link:match("item:(%d+)")) end
    if type(id) ~= "number" or secret(id) then return end
    addLines(tip, id)
    tip:Show()
end

local P = TooltipDataProcessor
local T = Enum and Enum.TooltipDataType
if P and P.AddTooltipPostCall and T and T.Item then
    P.AddTooltipPostCall(T.Item, function(tip, data) pcall(onItem, tip, data) end)
else
    for name in pairs(TIPS) do
        local tip = _G[name]
        if tip and tip.HookScript then
            tip:HookScript("OnTooltipSetItem", function(self) pcall(onItem, self, nil) end)
        end
    end
end

-- (Shift needs no handler of ours: the game redraws bag tooltips while you
-- hover, and ForeverForge Auction redraws item tooltips on Shift, which runs
-- the post-call above again.)

-- /fffrost tooltip: turn the lines on or off. /fffrost width ...: Wide.lua.
SLASH_FFFROST1 = "/fffrost"
SlashCmdList.FFFROST = function(msg)
    msg = strtrim(msg or ""):lower()
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    if cmd == "tooltip" then
        local db = Frost.DB()
        db.tooltip = db.tooltip == false
        Frost.Say("disenchant value on item tooltips " .. (db.tooltip and "ON" or "OFF") .. ".")
    elseif cmd == "width" and Frost.WidthCommand then
        Frost.WidthCommand(rest)
    else
        Frost.Say("commands: /fffrost tooltip (toggle the DE value on item tooltips) | "
            .. "/fffrost width 50-100 or off (auction window width, % of the screen)")
    end
end
