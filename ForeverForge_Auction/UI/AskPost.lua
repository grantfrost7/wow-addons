--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/AskPost.lua

    After an automatic post from ForeverForge Bags (its sections set to the
    auction house - see A.AutoPost in Post.lua): once everything that passed
    your posting conditions is posted, each item they turned down is offered
    here, one at a time - the item, why it didn't post, and POST (at the
    price it would have had) or SKIP.

    POST is a real click, so it can post straight away (the server wants a
    click for every post).

    In Blizzard's skin it is the game's dialog frame with a gold heading;
    ForeverForge's draws it with an amber edge.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local M, W = F.Media, F.Widgets
local A = ForeverForgeAuction
local Post = A.Post

local Ask = {}
A.AskPost = Ask

local box

--- The next turned-down item still to ask about, and how many are left.
function Ask.Next()
    if not Post.only or Post.busy or Post.pendingPost then return nil, 0 end
    local ready, pricing = Post:Counts()
    if ready > 0 or pricing > 0 then return nil, 0 end
    local first, n = nil, 0
    for _, e in ipairs(Post.entries) do
        if e.state == "skipped" and not e.userSkipped and not e.asked then
            n = n + 1
            first = first or e
        end
    end
    return first, n
end

local function build()
    if box then return box end
    local host = A.Window.frame
    local b = F.NewFrame("Frame", "ForeverForgeAuctionAskPost", host)
    b:SetSize(360, 172)
    b:SetPoint("CENTER", host, "CENTER", 0, 0)
    b:SetFrameStrata("DIALOG")
    b:SetToplevel(true)
    b:EnableMouse(true)
    local blizz = A.BLIZZ
    if blizz then
        M:CreatePanel(b, "dialog")
    else
        M:CreatePanel(b, "window")
        M:SetPanelBorderColor(b, M.rgb("E8B54A"))
    end
    b:Hide()

    b.head = M:Label(b, "DIDN'T POST BY ITSELF", "display", 12, blizz and M.color.title or M.rgb("E8B54A"))
    b.head:SetPoint("TOPLEFT", b, "TOPLEFT", 14, -12)
    b.left = A.Kit.Caption(b, "", 10)
    b.left:SetPoint("TOPRIGHT", b, "TOPRIGHT", -14, -13)

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(32, 32)
    b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 14, -34)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    b.name = M:Label(b, "", "body", 14, M.color.text)
    b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 10, -1)
    b.name:SetPoint("RIGHT", b, "RIGHT", -14, 0)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)

    b.count = M:Label(b, "", "body", 11, M.color.textDim)
    b.count:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -3)

    b.reason = M:Label(b, "", "body", 12, M.color.textDim)
    b.reason:SetPoint("TOPLEFT", b.icon, "BOTTOMLEFT", 0, -10)
    b.reason:SetPoint("RIGHT", b, "RIGHT", -14, 0)
    b.reason:SetJustifyH("LEFT")
    b.reason:SetWordWrap(true)

    b.post = W:Button(b, "POST", "primary", 180, 28)
    b.post:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 14, 12)
    b.skip = W:Button(b, "SKIP", "ghost", 90, 28)
    b.skip:SetPoint("LEFT", b.post, "RIGHT", 8, 0)

    b.post:SetScript("OnClick", function()
        local e = b.entry
        if not (e and e.suggested) then return end
        e.asked = true
        -- Its own price, as if you'd typed it; this click posts it.
        Post:SetManualPrice(e, e.suggested)
        Post.selected = e
        Post:Next()
        Ask.Refresh()
    end)
    b.skip:SetScript("OnClick", function()
        if b.entry then b.entry.asked = true end
        Ask.Refresh()
    end)

    box = b
    return b
end

function Ask.Refresh()
    if not (A.Window and A.Window.frame and A.Window.frame:IsShown()) then
        if box then box:Hide() end
        return
    end
    local e, n = Ask.Next()
    if not e then
        if box then box:Hide() end
        return
    end
    local b = build()
    b.entry = e
    b.icon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    local c = M.quality and M.quality[e.quality or 1]
    b.name:SetText(e.name or "?")
    if c then b.name:SetTextColor(c[1], c[2], c[3]) end
    b.count:SetText(string.format("%d in your bags", e.count or 0))
    b.left:SetText(n > 1 and string.format("%d LEFT", n) or "LAST ONE")
    b.reason:SetText(e.reason or "Your posting conditions turned it down.")
    if e.suggested then
        b.post:SetText("POST AT " .. A.MoneyPlain(e.suggested))
        b.post:SetEnabledState(true)
    else
        b.post:SetText("NO PRICE")
        b.post:SetEnabledState(false)
    end
    b:Show()
end

A:On("POST_CHANGED", function() Ask.Refresh() end)
A:On("CLOSED", function() if box then box:Hide() end end)
