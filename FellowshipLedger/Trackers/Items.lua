-- Trackers/Items.lua
-- Notable item drops: green (quality 2) or better, from YOUR loot window only.
-- When the loot window opens, the slots are read (GetNumLootItems, GetLootSlotInfo,
-- GetLootSlotLink); an item counts once its slot is actually taken
-- (LOOT_SLOT_CLEARED). Group need/greed rolls are not covered. ITEM_PUSH was no
-- use here: on retail it carries only a bag slot and an icon (D-020).
-- In a group, a slot also clears when someone ELSE takes the item or wins its roll, so
-- an item counts only once it is really in your bags: its bag count (GetItemCount)
-- went up a moment after the slot cleared (D-125; a friend once got the notice for
-- an item Austin looted). Without a bag count, only solo loot counts.
-- Status "unverified": the loot functions are on the /fl verify list.
-- 2.3.0 (D-168): every item taken in a dungeon run, any quality, also adds its vendor
-- price times the number taken to the run's loot value, under the same bag check.
-- D-170: items won on a group roll never pass through your own loot window. Each item
-- put up for a roll (START_LOOT_ROLL) is remembered for ROLL_KEEP seconds; when that
-- item's bag count goes up (BAG_UPDATE_DELAYED), it was yours and counts like loot.
-- Locked loot slots (an item being rolled for) are skipped so a won roll counts once.

local _, ns = ...
local T = ns.Trackers
local Store, Days, Character = ns.Store, ns.Days, ns.Character

local Items = T.Define({ id = "items" })

Items.NOTABLE = 2 -- uncommon (green) and better
Items.EPIC = 4
local pending = {} -- slot -> { link, name, quality, quantity, id, before }
local rolls = {}   -- { link, name, quality, quantity, id, before, at, notable }
Items.ROLL_KEEP = 300 -- seconds a roll's item is watched for in the bags
Items.CHECKS = { 1, 3 } -- seconds after the slot cleared to look in the bags

-- How many of this item are in your bags, or nil when the game cannot say.
function Items.BagCount(id)
    if not id then return nil end
    for _, path in ipairs({ "C_Item.GetItemCount", "GetItemCount" }) do
        if ns.Compat.Has(path) then
            local ok, n = ns.Compat.Try(path, id)
            n = ok and T.Plain(n) or nil
            if type(n) == "number" then return n end
        end
    end
    return nil
end

local function inGroup()
    local ok, g = ns.Compat.Try("IsInGroup")
    return ok and T.Plain(g) == true
end

-- An item's vendor price in copper (sellPrice, the 11th value of GetItemInfo), or nil
-- when the game cannot say yet.
function Items.SellPrice(link)
    if not link then return nil end
    for _, path in ipairs({ "C_Item.GetItemInfo", "GetItemInfo" }) do
        if ns.Compat.Has(path) then
            local ok, _, _, _, _, _, _, _, _, _, _, price = ns.Compat.Try(path, link)
            price = ok and T.Plain(price) or nil
            if type(price) == "number" and price >= 0 then return price end
        end
    end
    return nil
end

local function scan()
    pending = {}
    local ok, n = ns.Compat.Call("items", "GetNumLootItems")
    for slot = 1, ok and (T.Plain(n) or 0) or 0 do
        -- GetLootSlotInfo: texture, name, quantity, currencyID, quality, locked, isQuestItem, questID, isActive
        local okInfo, _, name, quantity, currencyID, quality, locked = ns.Compat.Call("items", "GetLootSlotInfo", slot)
        local okLink, link = ns.Compat.Call("items", "GetLootSlotLink", slot)
        link, quality = okLink and T.Plain(link) or nil, okInfo and T.Plain(quality) or nil
        if link and type(quality) ~= "number" then
            local okQ, q = ns.Compat.Call("items", "C_Item.GetItemQualityByID", link)
            quality = okQ and T.Plain(q) or nil
        end
        local id = link and tonumber(link:match("item:(%d+)"))
        if okInfo and id and not T.Plain(currencyID) and T.Plain(locked) ~= true then
            local notable = type(quality) == "number" and quality >= Items.NOTABLE
            -- Not notable and not in a run: nothing to do with it.
            if notable or (Store.char and Store.char.currentRun) then
                pending[slot] = { link = link, name = T.Plain(name), quality = quality, quantity = T.Plain(quantity),
                    id = id, before = Items.BagCount(id), notable = notable }
            end
        end
    end
end

local function record(item)
    if not item.notable then return end
    local char = Store.char
    local zone = Store.Zone()
    char.items[#char.items + 1] = { at = Store.Now(), link = item.link, name = item.name, quality = item.quality,
        quantity = item.quantity, zone = zone }
    Days.PruneList(char.items, "at", Store.Now(), Character.LIST_KEEP_SECONDS)
    Store.Count("itemsNotable")
    if item.quality >= Items.EPIC then Store.Count("itemsEpic") end
end

-- Taken and in your bags: a notable item is kept, and its vendor value goes to the
-- open run's loot value (D-168). The price is read now, a moment after looting, when
-- the game has the item's details.
local function taken(item)
    record(item)
    local count = math.max(1, tonumber(item.quantity) or 1)
    if T.RunAdd then
        local price = Items.SellPrice(item.link)
        if price and price > 0 then T.RunAdd("loot", price * count) end
    end
    -- The same item looted while a roll for it is open: that roll must not take it.
    for _, r in ipairs(rolls) do
        if r ~= item and r.id == item.id and r.before then r.before = r.before + count end
    end
end

-- An item put up for a group roll (D-170). Its link and details are read now; the
-- roll functions are optional, so a client without them only misses won rolls.
local function try(path, ...)
    if not ns.Compat.Has(path) then return false end
    return ns.Compat.Try(path, ...)
end
Items.events.START_LOOT_ROLL = function(_, rollID)
    rollID = T.Plain(rollID)
    if rollID == nil then return end
    local okL, link = try("GetLootRollItemLink", rollID)
    link = okL and T.Plain(link) or nil
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
    local before = id and Items.BagCount(id)
    if not before then return end
    -- GetLootRollItemInfo: texture, name, count, quality, ...
    local okI, _, name, quantity, quality = try("GetLootRollItemInfo", rollID)
    quality = okI and T.Plain(quality) or nil
    rolls[#rolls + 1] = { link = link, id = id, before = before, at = Store.Now(),
        name = okI and T.Plain(name) or nil, quantity = okI and T.Plain(quantity) or nil, quality = quality,
        notable = type(quality) == "number" and quality >= Items.NOTABLE }
end

-- Bags changed: a watched roll item whose count went up was won by you.
Items.events.BAG_UPDATE_DELAYED = function()
    if #rolls == 0 then return end
    local now, kept = Store.Now(), {}
    for _, r in ipairs(rolls) do
        local n = now - r.at <= Items.ROLL_KEEP and Items.BagCount(r.id)
        if n and n > r.before then
            r.before = n
            taken(r)
        elseif n then
            r.before = math.min(r.before, n) -- one sold or used meanwhile
            kept[#kept + 1] = r
        end
    end
    rolls = kept
end
function Items.Rolls() return rolls end

Items.events.LOOT_READY = scan
Items.events.LOOT_OPENED = scan
Items.events.LOOT_SLOT_CLEARED = function(_, slot)
    slot = T.Plain(slot)
    local item = slot and pending[slot]
    if not item then return end
    pending[slot] = nil
    if item.before == nil then
        -- No bag count: only when nobody else could have taken it.
        if not inGroup() then taken(item) end
        return
    end
    local done = false
    for _, wait in ipairs(Items.CHECKS) do
        ns.Events.After(wait, function()
            if done then return end
            local now = Items.BagCount(item.id)
            if now and now > item.before then
                done = true
                taken(item)
            end
        end)
    end
end
Items.events.LOOT_CLOSED = function() pending = {} end
