-- Core/DungeonRun.lua
-- PURE: no WoW globals. One dungeon run as a table: its shape, when it counts, how it
-- closes, its clock start and its wing (2.0.0, D-154). The rules for when a run
-- continues, splits or closes are in Core/DungeonRules.lua; the game is read in
-- Trackers/DungeonSensors.lua and Trackers/Dungeons.lua joins them up.
--
-- Saved run fields (kept exactly as 1.x wrote them, docs/ARCHITECTURE.md):
--   entered (its identity), name, instanceID, difficultyID, left, duration, lastSeen,
--   deaths, bosses{id,name,at,fight}, party{class,role,npc,name,friend,level}, role,
--   completed, completedBy, completedAt, partyFrozen, levelMax, started, startedBy,
--   startTracked, partial, startShared, lastBossID, lastBossName, bossCount, lookup,
--   repairTried, wing, wingBy, splitBy, combatIn, xp, loot.

local _, ns = ...

local Run = {}
ns.DungeonRun = Run

Run.RESUME_SECONDS = 1800  -- back in the same dungeon within this continues the run (D-110)
Run.MIN_RUN_SECONDS = 300  -- a walk in and out under this, with no boss, is not a run (D-093)
Run.START_MAX_AGE = 7200   -- a group member's start older than this is ignored (D-127)

-- Fields that only mean something while the run is open; Close strips them. Names
-- (members) live on the open run in this computer's saved data only, so a relog keeps
-- them (D-152); they are never sent to friends and never kept on a closed run.
Run.OPEN_ONLY = { "pull", "outside", "backAt", "seenBefore", "wasReset", "copy", "door", "backDoor",
    "fightBack", "diedAt", "members", "bossFirst", "lookups", "maps", "wingCheck" }

-- Mob XP and loot value (D-168): added while inside an open run. A run begun before
-- 2.3.0 has no xp or loot field and is left alone, so it never shows a part of a run.
-- field: "xp" or "loot" (copper). n may be negative (XP moved to another source
-- a moment later); the total never goes below 0. Returns true when added.
function Run.Add(run, field, n)
    if type(run) ~= "table" or run.outside or (field ~= "xp" and field ~= "loot") then return false end
    if type(run[field]) ~= "number" or type(n) ~= "number" or n ~= n or n == 0 then return false end
    run[field] = math.max(0, run[field] + math.floor(n + 0.5))
    return true
end

-- Loose dungeon-name match: the journal's name and the instance name may differ in case
-- or by a prefix or suffix, so either containing the other counts.
function Run.SameDungeon(a, b)
    if type(a) ~= "string" or type(b) ~= "string" or a == "" or b == "" then return false end
    a, b = a:lower(), b:lower()
    return a == b or a:find(b, 1, true) ~= nil or b:find(a, 1, true) ~= nil
end

local function wings() return ns.Wings end

-- A new run. opts: party, role, lastBossID, lastBossName, bossCount, lookup, door.
function Run.New(t, name, instanceID, difficultyID, opts)
    opts = opts or {}
    return {
        name = name,
        instanceID = instanceID,
        difficultyID = difficultyID,
        entered = t,
        lastSeen = t,
        deaths = 0,
        bosses = {},
        party = opts.party or {},
        role = opts.role,
        lastBossID = opts.lastBossID or nil,
        lastBossName = opts.lastBossName,
        bossCount = opts.bossCount,
        lookup = opts.lookup,
        lookups = 1,
        pending = true,      -- counted as entered after 5 minutes or a boss kill
        startTracked = true, -- run.started is set at the first fight (D-126)
        door = opts.door,    -- the door walked through (D-147)
        xp = 0,              -- XP from kills inside, and coins plus vendor value looted (D-168)
        loot = 0,
    }
end

-- A run counts once it lasts 5 minutes or a boss dies (Austin, 2026-11-06).
function Run.Qualifies(run, t)
    return #(run.bosses or {}) > 0 or (t - (run.entered or t)) >= Run.MIN_RUN_SECONDS
end

-- Does the run count now? Returns true once, when it just started to (the caller adds
-- one to the day's "entered" count).
function Run.BecameReal(run, t)
    if run and run.pending and Run.Qualifies(run, t) then
        run.pending = nil
        return true
    end
    return false
end

-- Close a run at `now` (when it was last seen inside). Returns countNow, keep:
-- countNow when it only now counts as entered, keep false for a walk in and out.
function Run.Close(run, now)
    run.left = run.lastSeen or now
    run.duration = run.left - run.entered
    for _, k in ipairs(Run.OPEN_ONLY) do run[k] = nil end
    local countNow = Run.BecameReal(run, run.left)
    return countNow, not run.pending
end

-- Not timed from the start (D-127): marked with a reason, the clock counts from entering.
function Run.MarkPartial(run, why)
    if not run or run.partial or run.startShared then return end
    run.partial = why
    if not run.started then run.started, run.startedBy = run.entered, why end
end

-- A group member's ledger says this run began at `at` (D-127). The earliest start heard
-- wins. Returns true when the start moved.
function Run.AdoptStart(run, name, at, partial, from, now)
    local W = wings()
    local base = W and W.Base or function(n) return n end
    if not (run and type(name) == "string" and base(run.name) == base(name) and not run.outside and type(at) == "number") then return false end
    if at > now + 5 or now - at > Run.START_MAX_AGE then return false end
    if run.started and at >= run.started - 2 then
        -- About the same start, seen from the beginning by them: no mark.
        if not partial and run.partial and math.abs(at - run.started) <= 5 then run.partial, run.startShared = nil, from end
        return false
    end
    run.started, run.partial, run.startShared, run.startedBy = at, partial, from, "shared"
    return true
end

-- Has a boss died since the run came back in?
function Run.BossSinceBack(run)
    if not (run and run.backAt) then return false end
    for _, b in ipairs(run.bosses or {}) do
        if (b.at or 0) >= run.backAt then return true end
    end
    return false
end

-- Wings (D-150, D-151) ---------------------------------------------------------------

-- Is the run's wing known for sure (not only guessed from the door)?
function Run.WingConfirmed(run)
    if not run or not run.wing then return false end
    if run.wingBy ~= "door" then return true end
    local W = wings()
    for _, b in ipairs(run.bosses or {}) do
        if W and W.FromBoss(run.name, b.name) == run.wing then return true end
    end
    return false
end

-- Name the run by its wing. by: "door" | "boss" | "room" | "saved". A door guess is
-- corrected by a boss or room until a boss of its own wing confirms it. learned: the
-- account's learned doors for this dungeon (created on demand by the caller), or nil.
function Run.SetWing(run, wing, by, learned)
    local W = wings()
    if not run or not wing or not W then return end
    if run.wing ~= wing then
        if run.wing and (by == "door" or Run.WingConfirmed(run)) then return end
        run.wing, run.wingBy = wing, by
        run.name = W.Name(W.Base(run.name), wing)
    elseif run.wingBy == "door" and by ~= "door" then
        run.wingBy = by -- the door's guess, now confirmed
    end
    -- A boss or the room says which wing: the door walked through is its door (D-151).
    if (by == "boss" or by == "room") and run.door and learned then
        W.Learn(run.name, wing, run.door, learned)
    end
end

-- The highest known level in the group at the final boss (D-115), or nil.
function Run.LevelMax(myLevel, party)
    local top = tonumber(myLevel)
    for _, p in ipairs(party or {}) do
        if not p.npc and p.level and (not top or p.level > top) then top = p.level end
    end
    return top
end
