-- Trackers/Legacy.lua
-- WoW Forever's Legacy points (D-167): the points, the most that can be earned, the
-- reward track and the nodes bought in the three Legacy trees, read the way the game's own
-- Legacy window does (Blizzard_LegacySystem, Forever 1.60.1). Points and the trees were
-- read with /run on Forever (Austin, 2026-12-22: "6 65", and Well Rested 2/5, Gourmand
-- 3/3, The Quick and the Dead 1/2). Retail has no Legacy: nothing is read there.
-- The record is kept on the character being played (Core/Legacy.lua); Legacy is
-- account-wide, so the newest one is the account's.

local _, ns = ...
local T = ns.Trackers
local Store = ns.Store
local L = ns.L

local Tracker = T.Define({ id = "legacy", requires = { "Legacy" } })
ns.LegacyTracker = Tracker

local function plain(v) return T.Plain(v) end
local function num(v)
    v = plain(v)
    return type(v) == "number" and v or nil
end

-- One call through the Compat guard: a missing or failing API turns Legacy off with one
-- message, never a Lua error.
local function call(path, ...)
    local r = ns.util.pack(ns.Compat.Call("legacy", path, ...))
    if not r[1] then return nil end
    return unpack(r, 2, r.n)
end

-- The reward track: { { level, name }, ... }. Several rewards at one level are joined.
local function rewards(faction)
    local out = {}
    local levels = call("C_MajorFactions.GetRenownLevels", faction)
    if type(levels) ~= "table" then return out end
    for _, info in ipairs(levels) do
        local level = type(info) == "table" and num(info.level)
        if level then
            local names = {}
            local list = call("C_MajorFactions.GetRenownRewardsForLevel", faction, level)
            for _, r in ipairs(type(list) == "table" and list or {}) do
                local n = type(r) == "table" and plain(r.name)
                if type(n) == "string" and n ~= "" then names[#names + 1] = n end
            end
            if #names > 0 then out[#out + 1] = { level = level, name = table.concat(names, ", ") } end
        end
    end
    return out
end

local function spellName(spellID)
    if not spellID then return nil end
    local ok, n = ns.Compat.Try("C_Spell.GetSpellName", spellID)
    n = ok and plain(n)
    return type(n) == "string" and n ~= "" and n or nil
end

-- The nodes bought in one tree, and the points left to spend (nil when unknown).
local function tree(treeID, out)
    local configID = num(call("C_Traits.GetConfigIDByTreeID", treeID))
    if not configID then return nil end
    local unspent
    local info = call("C_Traits.GetTreeCurrencyInfo", configID, treeID, false)
    if type(info) == "table" and type(info[1]) == "table" then unspent = num(info[1].quantity) end
    local nodes = call("C_Traits.GetTreeNodes", treeID)
    for _, nodeID in ipairs(type(nodes) == "table" and nodes or {}) do
        local n = call("C_Traits.GetNodeInfo", configID, nodeID)
        local rank = type(n) == "table" and num(n.ranksPurchased)
        local entryID = rank and rank > 0 and type(n.activeEntry) == "table" and num(n.activeEntry.entryID)
        if entryID then
            local entry = call("C_Traits.GetEntryInfo", configID, entryID)
            local defID = type(entry) == "table" and num(entry.definitionID)
            local def = defID and call("C_Traits.GetDefinitionInfo", defID)
            local name = type(def) == "table" and (plain(def.overrideName) or spellName(num(def.spellID)))
            if type(name) == "string" and name ~= "" then
                out[#out + 1] = { tree = treeID, node = num(nodeID), name = name, rank = rank, max = num(n.maxRanks) }
            end
        end
    end
    return unspent
end

-- The whole reading, or nil (no Legacy here: retail, or not unlocked yet).
function Tracker.Read(now)
    local Legacy = ns.Legacy
    local points = num(call("C_MajorFactions.GetCurrentRenownLevel", Legacy.FACTION))
    if not points or points <= 0 then return nil end
    local rec = { points = points, at = now, nodes = {}, rewards = rewards(Legacy.FACTION) }
    rec.max = num(call("C_Traits.GetMaxAvailableTraitCurrency", Legacy.CURRENCY, false))
    -- The game shares one point pool across the trees; take it from the first tree read.
    for _, t in ipairs(Legacy.TREES) do
        local unspent = tree(t.id, rec.nodes)
        if rec.unspent == nil then rec.unspent = unspent end
    end
    return Legacy.Valid(rec)
end

local function openPage()
    if ns.MeTab and ns.MeTab.OpenView then ns.MeTab.OpenView(Store.key, "legacy") end
end

-- Points and rewards earned since the last reading on this account.
local function notify(gains, rec)
    if not gains or ns.db.settings.legacyToasts == false then return end
    for _, r in ipairs(gains.rewards) do
        ns.Toast.Show(L.LEGACY_REWARD_TITLE, { r.name, string.format(L.LEGACY_REWARD_TEXT, r.level) },
            { kind = "you", label = L.NOTICE_K_LEGACY, action = L.NOTICE_ACT_LEGACY, onClick = openPage })
    end
    if #gains.rewards > 0 then return end
    local title = gains.gained == 1 and L.LEGACY_POINT_TITLE or string.format(L.LEGACY_POINTS_TITLE, gains.gained)
    local lines = { rec.max and string.format(L.LEGACY_NOW_OF, rec.points, rec.max) or string.format(L.LEGACY_NOW, rec.points) }
    local nextReward, toGo = ns.Legacy.Next(rec)
    if nextReward then lines[#lines + 1] = string.format(L.LEGACY_NEXT, nextReward.name, nextReward.level, toGo) end
    ns.Toast.Show(title, lines, { kind = "you", label = L.NOTICE_K_LEGACY, action = L.NOTICE_ACT_LEGACY, onClick = openPage })
end

-- Read and keep. quiet: no notices (the first reading at login only learns).
function Tracker.Scan(quiet)
    local char = Store.char
    if not char or not T.IsActive("legacy") or ns.Compat.flavor ~= ns.FlavorLogic.FOREVER then return end
    local before = ns.Legacy.Newest(ns.db.characters)
    local rec = Tracker.Read(Store.Now())
    if not rec then return end
    char.legacy = rec
    -- Legacy is account-wide: the account's Well Rested bonus goes to every character's
    -- rested XP, and the one being played is read again with it.
    ns.Legacy.ApplyBonus(ns.db.characters, ns.Legacy.RestedBonus(rec))
    local levels = T.byId.levels
    if levels and levels.SaveRested and T.IsActive("levels") then levels.SaveRested(char) end
    if not quiet then notify(ns.Legacy.Gains(before and before.points, rec), rec) end
    if ns.MainWindow and ns.MainWindow.Refresh then ns.MainWindow.Refresh() end
end

-- Changes come in bursts (one trait change fires several events): read once, a moment later.
local pending = false
local function later(quiet)
    if pending then return end
    pending = true
    ns.Events.After(1, function()
        pending = false
        Tracker.Scan(quiet)
    end)
end

function Tracker:OnLogin()
    -- The trees and the reward track may load a few seconds after login. Points earned
    -- while logged out are told about at the first reading.
    ns.Events.After(5, function() Tracker.Scan(false) end)
end

Tracker.events.MAJOR_FACTION_RENOWN_LEVEL_CHANGED = function(_, factionID)
    if plain(factionID) == ns.Legacy.FACTION then later(false) end
end
Tracker.events.TRAIT_CONFIG_UPDATED = function() later(true) end
Tracker.events.TRAIT_TREE_CURRENCY_INFO_UPDATED = function() later(true) end
