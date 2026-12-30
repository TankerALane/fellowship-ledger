-- UI/BagGold.lua
-- All my characters' gold in a tooltip on the money at the bottom of the bags (D-166),
-- only those of the faction being played (D-172).
--
-- From Blizzard's UI source (the same on Forever 1.60.1.71427 and retail 12.1.7.71423),
-- on the /fl verify list (x:baggold, m:baggold):
--  * The money is ContainerFrame1.MoneyFrame (separate backpack) and
--    ContainerFrameCombinedBags.MoneyFrame (combined bag).
--  * Its coins are buttons that take the mouse (a click picks money up); the frame
--    around them does not. So the coins and the frame are each hooked, and the frame
--    gets mouse motion only: its clicks keep going where they went before.
--  * When the amount is too wide, Blizzard hides the small coins, sets
--    moneyFrame.showTooltip and shows the full amount in GameTooltip, owned by the
--    copper coin. Our list then goes under that line instead of replacing it.
-- Only HookScript is used, and nothing is written on Blizzard's frames. Without the
-- frames (a bag addon replaced them) nothing happens. Off with the "bagGold" setting.

local _, ns = ...
local L = ns.L

local BagGold = {}
ns.BagGold = BagGold

BagGold.FRAMES = { "ContainerFrame1.MoneyFrame", "ContainerFrameCombinedBags.MoneyFrame" }
BagGold.COINS = { "GoldButton", "SilverButton", "CopperButton" }
BagGold.hooked = {}  -- path -> number of coins hooked, for /fl verify
BagGold.over = nil   -- the money frame the mouse is on

local added = false  -- our lines were put under Blizzard's own tooltip

local function enabled()
    return ns.db ~= nil and ns.db.settings.bagGold ~= false and ns.Store.char ~= nil
end

local function owned(tip, frame)
    return frame ~= nil and tip:IsOwned(frame) and true or false
end

-- Always the real characters: these are the game's own bags, also while /fl fake is on.
-- Only the current character's faction: Horde gold is no use on an Alliance character.
function BagGold.List()
    local ok, money = ns.Compat.Try("GetMoney")
    local char = ns.Store.char
    return ns.GoldList.Build(ns.db.characters, ns.Store.key, ok and ns.Trackers.Plain(money) or nil,
        nil, char and char.faction)
end

-- A name in the game's own class color: tooltips are dark in every look.
local function className(row)
    local hex = ns.db.settings.classColors and ns.Palette.CLASS[row.class]
    return hex and ("|cff" .. hex .. row.name .. "|r") or row.name
end

local function fill(frame)
    local tip = _G.GameTooltip
    if not tip or not enabled() then return end
    local list = BagGold.List()
    if #list.rows == 0 then return end
    local Money = ns.Format.Money
    added = frame.showTooltip and tip:IsShown() and owned(tip, frame.CopperButton) or false
    if added then
        tip:AddLine(" ")
        tip:AddLine(L.BAG_GOLD_TITLE)
    else
        tip:SetOwner(frame, "ANCHOR_TOPRIGHT", 0, 2)
        tip:SetText(L.BAG_GOLD_TITLE)
    end
    for _, row in ipairs(list.rows) do
        tip:AddDoubleLine(className(row), Money(row.copper), 1, 1, 1, 1, 1, 1)
    end
    if list.more > 0 then tip:AddLine(string.format(L.BAG_GOLD_MORE, list.more), 0.6, 0.6, 0.6) end
    tip:AddDoubleLine(L.BAG_GOLD_TOTAL, Money(list.total), 1, 0.82, 0, 1, 1, 1)
    tip:Show()
end

-- An error in a hook on Blizzard's frames must never reach the player.
local function guarded(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then
            BagGold.lastError = tostring(err)
            ns.Log.Debug("bag gold failed: %s", BagGold.lastError)
        end
    end
end

local function enter(frame)
    BagGold.over = frame
    fill(frame)
end

local function leave(frame)
    BagGold.over = nil
    local tip = _G.GameTooltip
    if tip and (owned(tip, frame) or (added and owned(tip, frame.CopperButton))) then tip:Hide() end
    added = false
end

-- Money changed while the tooltip is open: write it again. Blizzard's own line is
-- asked for again first, when there was one.
function BagGold.Refresh()
    local frame, tip = BagGold.over, _G.GameTooltip
    if not frame or not tip or not tip:IsShown() then return end
    if added and owned(tip, frame.CopperButton) then
        if frame.showTooltip then ns.Compat.Try("MoneyFrame_OnEnter", frame) end
        fill(frame)
    elseif owned(tip, frame) then
        fill(frame)
    end
end

local function hook(path)
    local frame = ns.Compat.Resolve(path)
    if BagGold.hooked[path] or type(frame) ~= "table" or type(frame.HookScript) ~= "function" then return end
    local onEnter = guarded(function() enter(frame) end)
    local onLeave = guarded(function() leave(frame) end)
    local coins = 0
    for _, key in ipairs(BagGold.COINS) do
        local coin = frame[key]
        if type(coin) == "table" and type(coin.HookScript) == "function" then
            coin:HookScript("OnEnter", onEnter)
            coin:HookScript("OnLeave", onLeave)
            coins = coins + 1
        end
    end
    BagGold.hooked[path] = coins
    -- The space beside the coins: motion only, and only where clicks can be kept as
    -- they were (hooking a mouse script may switch both on).
    if type(frame.SetMouseMotionEnabled) == "function" and type(frame.SetMouseClickEnabled) == "function"
        and type(frame.IsMouseClickEnabled) == "function" then
        local clicks = frame:IsMouseClickEnabled()
        frame:HookScript("OnEnter", onEnter)
        frame:HookScript("OnLeave", onLeave)
        frame:SetMouseMotionEnabled(true)
        frame:SetMouseClickEnabled(clicks)
    end
end

function BagGold.Start()
    if BagGold.started then return end
    BagGold.started = true
    local any = false
    for _, path in ipairs(BagGold.FRAMES) do
        local ok, err = pcall(hook, path)
        if not ok then BagGold.lastError = tostring(err) end
        any = any or BagGold.hooked[path] ~= nil
    end
    if not any then return end
    -- On the next frame, so the bag has its new amount too.
    ns.Events.On("PLAYER_MONEY", "bagGold", function()
        if BagGold.over then ns.Events.After(0, guarded(BagGold.Refresh)) end
    end)
end

-- For /fl verify: what was hooked, never any amount.
function BagGold.Describe()
    local parts, all = {}, true
    for _, path in ipairs(BagGold.FRAMES) do
        local coins = BagGold.hooked[path]
        if coins ~= #BagGold.COINS then all = false end
        local frame = ns.Compat.Resolve(path)
        local motion, clicks = "?", "?"
        if type(frame) == "table" and type(frame.IsMouseMotionEnabled) == "function" and type(frame.IsMouseClickEnabled) == "function" then
            motion, clicks = tostring(frame:IsMouseMotionEnabled()), tostring(frame:IsMouseClickEnabled())
        end
        parts[#parts + 1] = string.format("%s: %s, motion=%s clicks=%s", path, coins and (coins .. " coins") or "missing", motion, clicks)
    end
    if BagGold.lastError then parts[#parts + 1] = "last error: " .. BagGold.lastError end
    return all and not BagGold.lastError, table.concat(parts, "; ")
end
