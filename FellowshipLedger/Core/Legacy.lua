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

-- Legacy Challenges (D-171) ---------------------------------------------------------
-- The game's Legacy Challenges window lists achievements ("Novice Hunter": reach level 25
-- on a Hunter; "Journeyman Enchanter": reach 150 Enchanting). Under each one the ledger
-- says which of my characters earned it, or which is closest. Everything it needs about
-- a challenge comes from the game (Legacy.ChallengeInfo in UI/LegacyChallenges.lua):
--   info = { id, category, description, completed, earnedBy, criteriaType, assetID, reqQuantity }
Legacy.CRITERIA_LEVEL = 5   -- ACHIEVEMENT_CRITERIA_TYPE_REACH_LEVEL
Legacy.CRITERIA_SKILL = 7   -- ACHIEVEMENT_CRITERIA_TYPE_REACH_SKILL_LEVEL (assetID = skill line)
Legacy.CHALLENGE_ROWS = 8   -- characters on the hover list

local function lower(s) return type(s) == "string" and s:lower() or nil end

local function skillOf(c, skill, name)
    local profs = type(c.professions) == "table" and c.professions or nil
    if not profs then return nil end
    local p = skill and profs[skill]
    if type(p) ~= "table" and name then
        for _, q in pairs(profs) do
            if type(q) == "table" and lower(q.name) == name then p = q break end
        end
    end
    return type(p) == "table" and tonumber(p.rank) or nil
end

-- What a challenge asks for: { kind = "class", class = "HUNTER", need = 25 },
-- { kind = "prof", skill = 333, name = "enchanting", need = 150 } or { kind = "other" }.
-- classes: localized class name (any case) -> class token. A class challenge sits in a
-- category named after the class; a profession one asks for a skill level, or sits in a
-- category named after a profession one of my characters has.
function Legacy.ChallengeTarget(info, classes, characters)
    if type(info) ~= "table" then return { kind = "other" } end
    local cat = lower(info.category)
    local req = tonumber(info.reqQuantity)
    local need = (req and req > 1) and req or tonumber((info.description or ""):match("(%d+)"))
    local token
    for name, t in pairs(classes or {}) do
        if lower(name) == cat then token = t break end
    end
    if token and need then return { kind = "class", class = token, need = need } end
    local skill = info.criteriaType == Legacy.CRITERIA_SKILL and tonumber(info.assetID) or nil
    if skill and skill <= 0 then skill = nil end
    local isProf = skill ~= nil
    if not isProf and cat then
        for _, c in pairs(characters or {}) do
            if type(c) == "table" and skillOf(c, nil, cat) then isProf = true break end
        end
    end
    if isProf and need then return { kind = "prof", skill = skill, name = cat, need = need } end
    return { kind = "other" }
end

-- My characters against a challenge:
--   { target, earnedBy = name or nil, meets = { names }, closest = row or nil,
--     rows = { { name, class, have, need, done } } best first, any = some character qualifies }
-- earnedBy: the game's own answer (an account-wide achievement names the character that
-- earned it) first, else who was playing when the ledger saw it earned.
function Legacy.ChallengeStatus(info, classes, characters)
    local target = Legacy.ChallengeTarget(info, classes, characters)
    local out = { target = target, meets = {}, rows = {} }
    local game = type(info) == "table" and info.earnedBy
    if type(game) == "string" and game ~= "" then out.earnedBy = game:match("^([^%-]+)") or game end
    local seen
    for _, c in pairs(characters or {}) do
        if type(c) == "table" and type(c.name) == "string" then
            for _, a in ipairs(type(c.achievements) == "table" and c.achievements or {}) do
                if type(a) == "table" and a.id == info.id and (not seen or (a.at or 0) < seen) then
                    seen, out.seenBy = a.at or 0, c.name
                end
            end
            local have
            if target.kind == "class" and c.class == target.class then have = tonumber(c.level)
            elseif target.kind == "prof" then have = skillOf(c, target.skill, target.name) end
            if have then
                local row = { name = c.name, class = c.class, have = have, need = target.need,
                    done = have >= target.need, level = tonumber(c.level) or 0 }
                out.rows[#out.rows + 1] = row
                if row.done then out.meets[#out.meets + 1] = c.name end
            end
        end
    end
    out.earnedBy = out.earnedBy or out.seenBy
    table.sort(out.rows, function(a, b)
        if a.have ~= b.have then return a.have > b.have end
        if a.level ~= b.level then return a.level > b.level end
        return a.name < b.name
    end)
    table.sort(out.meets)
    for _, r in ipairs(out.rows) do
        if not r.done then out.closest = r break end
    end
    out.any = #out.rows > 0
    return out
end

-- The line under a challenge, or nil for nothing to say. L: the locale table.
function Legacy.ChallengeLine(status, info, L)
    if type(status) ~= "table" then return nil end
    local done = type(info) == "table" and info.completed == true
    if done or status.earnedBy then
        local who = status.earnedBy or status.meets[1]
        return who and string.format(L.LEGACY_CH_EARNED, who) or L.LEGACY_CH_EARNED_ACCOUNT
    end
    local t = status.target
    if t.kind == "other" then return nil end
    if status.closest then
        return string.format(L.LEGACY_CH_CLOSEST, status.closest.name, status.closest.have, status.closest.need)
    end
    if #status.meets > 0 then return string.format(L.LEGACY_CH_READY, status.meets[1]) end
    local what = type(info) == "table" and info.category or "?"
    return string.format(t.kind == "class" and L.LEGACY_CH_NONE_CLASS or L.LEGACY_CH_NONE_PROF, what)
end
