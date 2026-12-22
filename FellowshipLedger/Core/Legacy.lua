-- Core/Legacy.lua
-- PURE: no WoW globals. WoW Forever's Legacy points (D-167): how they are kept, checked,
-- compared and what they do to rested XP.
--
-- Legacy points are account-wide (Austin, 2026-12-22: every character shows the same
-- number). The game keeps them as the renown level of a hidden faction (2802); the most
-- that can be earned so far is a trait currency's maximum (4225); points are spent in
-- three trait trees. All read by Trackers/Legacy.lua, the same way the game's own
-- Legacy window does (Blizzard_LegacySystem, Forever 1.60.1).
--
-- A record (char.legacy, and a friend's character's .legacy) is
--   { points, max, at = when it was read, unspent (nil when unknown),
--     nodes = { { tree, node, name, rank, max }, ... },   -- bought only
--     rewards = { { level, name }, ... } }                -- the reward track, by level
-- Every character keeps the reading from when it was last played, so the newest one
-- (Legacy.Newest) is the account's.

local _, ns = ...

local Legacy = {}
ns.Legacy = Legacy

Legacy.FACTION = 2802          -- LEGACY_REWARD_TRACK_FACTION_ID: its renown level is the points
Legacy.CURRENCY = 4225         -- LEGACY_POINTS_TRAIT_CURRENCY_ID: its maximum is what can be earned
-- The trees, in the game's order; key names the locale string (LEGACY_TREE_<KEY>).
Legacy.TREES = {
    { id = 1187, key = "PROFESSIONS" },
    { id = 1188, key = "ADVENTURE" },
    { id = 1189, key = "PROGRESSION" },
}
Legacy.TREE_KEY = {}
for _, t in ipairs(Legacy.TREES) do Legacy.TREE_KEY[t.id] = t.key end

-- Well Rested (Adventure tree): rank 2 "accumulates 8% faster and your rested experience
-- cap is increased by 8%", next rank 12% (Austin's tooltip, 2026-12-22): 4% a rank.
-- Found by its node ID once /fl verify has reported it (x:legacy); until then by its
-- English name, so other languages get no bonus rather than a wrong one.
Legacy.WELL_RESTED_NODE = nil
Legacy.WELL_RESTED_NAME = "Well Rested"
Legacy.WELL_RESTED_TREE = 1188
Legacy.PER_RANK = 4

Legacy.MAX_NODES = 60
Legacy.MAX_REWARDS = 40
Legacy.MAX_NAME = 80

local function int(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= v then return nil end
    v = math.floor(v)
    if (lo and v < lo) or (hi and v > hi) then return nil end
    return v
end

local function name(v)
    if type(v) ~= "string" or v == "" then return nil end
    return v:sub(1, Legacy.MAX_NAME)
end

-- A record checked: sane numbers, known trees, nodes and rewards sorted; nil when unusable
-- (from saved data or a friend).
function Legacy.Valid(rec)
    if type(rec) ~= "table" then return nil end
    local points, at = int(rec.points, 0, 100000), int(rec.at, 1)
    if not points or not at then return nil end
    local max = int(rec.max, 0, 100000)
    local out = { points = points, max = max and math.max(max, points) or nil, at = at, unspent = int(rec.unspent, 0, 100000),
        nodes = {}, rewards = {} }
    for _, n in ipairs(type(rec.nodes) == "table" and rec.nodes or {}) do
        local tree, rank = int(type(n) == "table" and n.tree), int(type(n) == "table" and n.rank, 1, 1000)
        if tree and Legacy.TREE_KEY[tree] and rank and name(n.name) and #out.nodes < Legacy.MAX_NODES then
            local nmax = int(n.max, 1, 1000)
            out.nodes[#out.nodes + 1] = { tree = tree, node = int(n.node, 1), name = name(n.name), rank = rank,
                max = nmax and math.max(nmax, rank) or rank }
        end
    end
    table.sort(out.nodes, function(a, b)
        if a.tree ~= b.tree then return a.tree < b.tree end
        return a.name < b.name
    end)
    local seen = {}
    for _, r in ipairs(type(rec.rewards) == "table" and rec.rewards or {}) do
        local level = int(type(r) == "table" and r.level, 1, 100000)
        if level and name(r.name) and not seen[level] and #out.rewards < Legacy.MAX_REWARDS then
            seen[level] = true
            out.rewards[#out.rewards + 1] = { level = level, name = name(r.name) }
        end
    end
    table.sort(out.rewards, function(a, b) return a.level < b.level end)
    return out
end

-- The newest reading among characters ({ [key] = char }): the account's. Returns rec, key.
function Legacy.Newest(characters)
    local best, bestKey
    for key, c in pairs(characters or {}) do
        local rec = type(c) == "table" and Legacy.Valid(c.legacy)
        if rec and (not best or rec.at > best.at or (rec.at == best.at and tostring(key) < tostring(bestKey))) then
            best, bestKey = rec, key
        end
    end
    return best, bestKey
end

-- Points spent: the ranks bought.
function Legacy.Spent(rec)
    local n = 0
    for _, node in ipairs(rec and rec.nodes or {}) do n = n + node.rank end
    return n
end

-- The next reward ({ level, name }) and how many points to go, or nil when every reward
-- is reached (or none is known).
function Legacy.Next(rec)
    for _, r in ipairs(rec and rec.rewards or {}) do
        if r.level > rec.points then return r, r.level - rec.points end
    end
    return nil
end

-- Rewards reached, and of how many.
function Legacy.Reached(rec)
    local n = 0
    for _, r in ipairs(rec and rec.rewards or {}) do if r.level <= rec.points then n = n + 1 end end
    return n, #(rec and rec.rewards or {})
end

-- Well Rested's rank (0 when not bought).
function Legacy.WellRestedRank(rec)
    for _, n in ipairs(rec and rec.nodes or {}) do
        if (Legacy.WELL_RESTED_NODE and n.node == Legacy.WELL_RESTED_NODE)
            or (n.tree == Legacy.WELL_RESTED_TREE and n.name == Legacy.WELL_RESTED_NAME) then
            return n.rank
        end
    end
    return 0
end

-- The rested XP bonus in percent: faster and a higher cap (Core/Rested.lua). 0 when none.
function Legacy.RestedBonus(rec)
    return math.min(100, Legacy.WellRestedRank(rec) * Legacy.PER_RANK)
end

-- What changed since the points known before (nil: none known, so nothing to tell):
-- { gained = n, rewards = { reward, ... } } or nil when there is nothing new.
function Legacy.Gains(before, rec)
    before = tonumber(before)
    if not before or not rec or rec.points <= before then return nil end
    local out = { gained = rec.points - before, rewards = {} }
    for _, r in ipairs(rec.rewards) do
        if r.level > before and r.level <= rec.points then out.rewards[#out.rewards + 1] = r end
    end
    return out
end

-- The bought nodes by tree, in the game's order: { { tree, key, nodes = {...} }, ... }.
function Legacy.ByTree(rec)
    local out = {}
    for _, t in ipairs(Legacy.TREES) do
        local list = {}
        for _, n in ipairs(rec and rec.nodes or {}) do if n.tree == t.id then list[#list + 1] = n end end
        out[#out + 1] = { tree = t.id, key = t.key, nodes = list }
    end
    return out
end

-- Legacy is account-wide: every one of my characters' rested XP gets the account's
-- Well Rested bonus (rested.b, percent), so their estimates and caps agree.
function Legacy.ApplyBonus(characters, bonus)
    bonus = tonumber(bonus) or 0
    for _, c in pairs(characters or {}) do
        if type(c) == "table" and type(c.rested) == "table" then c.rested.b = bonus > 0 and bonus or nil end
    end
end
