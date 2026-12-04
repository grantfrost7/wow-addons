--[[---------------------------------------------------------------------------
    ForeverForge Frost - Board.lua

    A LIVE BOARD that fits on screen. ForeverForge docks the board under the
    auction window (above it when there's more room there), at its full
    height - with a tall, wide window it ran off the bottom of the screen.
    Here the board is cut to the room left on screen and its tiles sit in a
    scroll area with a scrollbar, so every row can be reached.

    The mouse wheel: while GO is on it only buys (Sniper.WheelTaken), so the
    scroll area never takes it then - use the scrollbar. With GO off the
    wheel scrolls the board (when it doesn't all fit); the "+N more" tile
    still shows ForeverForge's next page of tiles.
-------------------------------------------------------------------------------]]

if not (ForeverForge and ForeverForgeAuction and ForeverForgeAuction.LiveBoard and ForeverForgeAuction.Sniper) then return end

local A = ForeverForgeAuction
local LB = A.LiveBoard
local Sniper = A.Sniper

local PAD = 10            -- ForeverForge's board padding (UI/LiveBoard.lua)
local BAR_W = 20          -- room for the scrollbar when it shows
local SCREEN_MARGIN = 6   -- keep this far from the screen's edge
local MIN_GRID = 40       -- never squeeze the tile area below this

local scroll, adjusting

local function wheelTaken()
    return Sniper.WheelTaken and Sniper.WheelTaken() or false
end

--- Put the board's tile grid inside a scroll frame (once, after the board is built).
local function setup()
    local f, grid = LB.frame, LB.grid
    if scroll or not (f and grid and LB.top) then return end
    scroll = CreateFrame("ScrollFrame", "ForeverForgeFrostBoardScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(LB.top + 24))
    scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, PAD)
    grid:SetParent(scroll)
    grid:ClearAllPoints()
    grid:SetPoint("TOPLEFT")
    scroll:SetScrollChild(grid)
    grid:SetWidth(math.max(1, scroll:GetWidth() or 1))
    -- (The template's own wheel handler scrolls; it's only switched on when
    -- the wheel isn't buying - see fit().)
    scroll:EnableMouseWheel(false)
    if scroll.ScrollBar then scroll.ScrollBar:Hide() end
    LB.frostScroll = scroll
end

--- Room on screen for the board, in its own units, from where it's docked.
local function room(f)
    local s = (UIParent:GetEffectiveScale() or 1) / (f:GetEffectiveScale() or 1)
    local screenTop = (UIParent:GetTop() or 0) * s
    local point = f:GetPoint(1)
    if point == "TOPLEFT" or point == "TOPRIGHT" then
        return (f:GetTop() or 0) - SCREEN_MARGIN             -- docked under the window
    end
    return screenTop - (f:GetBottom() or 0) - SCREEN_MARGIN  -- docked above it
end

--- After ForeverForge's redraw (which sets the board's full height): cut it to
--- the screen and switch the scrollbar on when the rows don't all fit.
local function fit()
    if adjusting then return end
    setup()
    local f, grid = LB.frame, LB.grid
    if not (scroll and f and f:IsShown() and grid) then return end
    local natural = f:GetHeight() or 0
    local header = (LB.top or 0) + 24 + PAD
    local avail = room(f)
    local need = avail > 0 and natural > avail + 0.5
    if need then
        f:SetHeight(math.max(header + MIN_GRID, math.floor(avail)))
    end
    local childH = grid:GetHeight() or 0
    local visible = (f:GetHeight() or 0) - header
    local scrolls = childH > visible + 0.5
    -- Scrollbar room only while it's needed; the tiles re-flow to the width.
    scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -(PAD + (scrolls and BAR_W or 0)), PAD)
    local w = math.floor(scroll:GetWidth() or 0)
    local widthChanged = w > 0 and math.abs((grid:GetWidth() or 0) - w) >= 1
    if widthChanged then grid:SetWidth(w) end
    if scroll.ScrollBar then scroll.ScrollBar:SetShown(scrolls) end
    if not scrolls then scroll:SetVerticalScroll(0) end
    -- The wheel: never while it buys; otherwise it scrolls (not pages) when
    -- the rows don't fit.
    local taken = wheelTaken()
    scroll:EnableMouseWheel(scrolls and not taken)
    if scrolls then grid:EnableMouseWheel(false) end
    -- New width: lay the tiles out again for it (once).
    if widthChanged then
        adjusting = true
        pcall(LB.Refresh, LB)
        adjusting = false
    end
end
LB.FrostFit = fit

hooksecurefunc(LB, "Build", setup)
hooksecurefunc(LB, "Refresh", fit)
hooksecurefunc(LB, "Show", fit)
if LB.Place then
    -- place() is local in ForeverForge; LB.Place is the same function, used by others.
    hooksecurefunc(LB, "Place", fit)
end
-- GO / STOP changes who gets the wheel.
if Sniper.Start then hooksecurefunc(Sniper, "Start", function() C_Timer.After(0, fit) end) end
if Sniper.Stop then hooksecurefunc(Sniper, "Stop", function() C_Timer.After(0, fit) end) end
if Sniper.SetWatchOnly then hooksecurefunc(Sniper, "SetWatchOnly", function() C_Timer.After(0, fit) end) end
