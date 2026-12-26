-- Core/DungeonRepair.lua
-- PURE: no WoW globals. Repairs to saved dungeon runs, once per character (2.0.0,
-- D-154). Each fixes runs saved by an older version; none changes a run saved by this
-- one. Before 2.0.0 these were separate passes, each with its own flag, and two of them
-- ran on every login.
--   DropBlips    walk-ins under 5 minutes from before that rule (D-093)
--   MergeSplits  runs split by a death, a relog or going back in, before those were one
--                run (D-110, D-112, D-152)
--   FixStarts    clocks started by a fight after an update mid-run (D-126)
--   NameWings    Scarlet Monastery runs from before wings were known (D-150)
-- char.dungeonFixes is the version of these repairs a character has had. The older
-- flags (dungeonBlipsDropped, dungeonSplitsMerged) are still written, so a 1.x ledger
-- opening the same saved data does not repeat its own passes.

local _, ns = ...

local Repair = {}
ns.DungeonRepair = Repair

Repair.VERSION = 1      -- everything up to 2.0.0
Repair.MERGE_PASS = 4   -- the last MergeSplits pass 1.x knew (dungeonSplitsMerged)
Repair.SPLIT_GAP = 120  -- pass 3 and 4: only pieces a loading screen apart

-- Take one off a run's day and session "entered" count. dateFn: os.date or date.
local function uncount(char, at, dateFn)
    local day = char.days and char.days[ns.Days.Key(at or 0, dateFn)]
    if day and (day.dungeonsEntered or 0) > 0 then day.dungeonsEntered = day.dungeonsEntered - 1 end
    for _, s in ipairs(char.sessions or {}) do
        local e = at or 0
        if s.counts and e >= (s.start or 0) and e <= (s.stop or e) then
            if (s.counts.dungeonsEntered or 0) > 0 then s.counts.dungeonsEntered = s.counts.dungeonsEntered - 1 end
            break
        end
    end
end

local function base(name)
    return ns.Wings and ns.Wings.Base(name) or name
end

-- Two pieces of one run: the same name, or the same dungeon with wings where one piece
-- has no wing yet ("Scarlet Monastery" and "Scarlet Monastery: Library").
local function sameName(a, b)
    if a == nil or b == nil then return false end
    if a == b then return true end
    local W = ns.Wings
    if not (W and W.Has(a)) or W.Base(a) ~= W.Base(b) then return false end
    return select(2, W.Split(a)) == nil or select(2, W.Split(b)) == nil
end

-- Saved runs plus the open one.
function Repair.AllRuns(char)
    local runs = {}
    for _, r in ipairs(char.dungeons or {}) do runs[#runs + 1] = r end
    if char.currentRun then runs[#runs + 1] = char.currentRun end
    return runs
end

function Repair.DropBlips(char, dateFn)
    if char.dungeonBlipsDropped then return 0 end
    char.dungeonBlipsDropped = true
    local dropped = 0
    local list = char.dungeons or {}
    for i = #list, 1, -1 do
        local run = list[i]
        if not run.completed and #(run.bosses or {}) == 0 and (run.duration or 0) < ns.DungeonRun.MIN_RUN_SECONDS then
            table.remove(list, i)
            dropped = dropped + 1
            uncount(char, run.entered, dateFn)
        end
    end
    return dropped
end

-- Join two saved runs of the same dungeon when the second began within the gap after
-- the first ended and no boss died in both (that would be a reset: two real runs).
-- Characters that had 1.x passes 1 and 2 only join pieces SPLIT_GAP apart. Waits while
-- the open run may be the next piece. Returns how many were joined.
function Repair.MergeSplits(char, dateFn)
    local done = char.dungeonSplitsMerged
    done = done == true and 1 or tonumber(done) or 0
    if done >= Repair.MERGE_PASS then return 0 end
    local maxGap = done >= 2 and Repair.SPLIT_GAP or ns.DungeonRun.RESUME_SECONDS
    local list = char.dungeons or {}
    local last, open = list[#list], char.currentRun
    if open and last and base(open.name) == base(last.name) and (open.entered or 0) - (last.left or 0) <= maxGap then
        return 0, true -- wait until the open run is saved
    end
    char.dungeonSplitsMerged = Repair.MERGE_PASS
    local merged = 0
    local i = 1
    while i < #list do
        local a, b = list[i], list[i + 1]
        local aEnd = a.left or ((a.entered or 0) + (a.duration or 0))
        local gap = (b.entered or 0) - aEnd
        local same = sameName(a.name, b.name) and (a.instanceID == nil or b.instanceID == nil or a.instanceID == b.instanceID)
        local repeated = false
        for _, x in ipairs(a.bosses or {}) do
            for _, y in ipairs(b.bosses or {}) do
                if (x.id ~= nil and x.id == y.id) or (x.id == nil and x.name ~= nil and x.name == y.name) then repeated = true end
            end
        end
        if same and gap >= 0 and gap <= maxGap and not repeated then
            for _, y in ipairs(b.bosses or {}) do a.bosses[#a.bosses + 1] = y end
            a.deaths = (a.deaths or 0) + (b.deaths or 0)
            for _, k in ipairs({ "xp", "loot" }) do -- D-168
                if a[k] ~= nil or b[k] ~= nil then a[k] = (a[k] or 0) + (b[k] or 0) end
            end
            a.left = b.left or ((b.entered or 0) + (b.duration or 0))
            a.duration = a.left - a.entered
            if not a.partyFrozen and #(b.party or {}) > 0 then a.party, a.role = b.party, b.role or a.role end
            if not a.completed then
                for _, k in ipairs({ "completed", "completedBy", "completedAt", "partyFrozen" }) do
                    if b[k] ~= nil then a[k] = b[k] end
                end
            end
            if a.started == nil then a.started, a.startedBy, a.partial = b.started, b.startedBy, b.partial end
            for _, k in ipairs({ "lastBossID", "lastBossName", "bossCount", "lookup", "wing", "wingBy" }) do
                if a[k] == nil then a[k] = b[k] end
            end
            if #(b.name or "") > #(a.name or "") then a.name = b.name end -- the piece that knew its wing
            if (a.difficultyID or 0) == 0 then a.difficultyID = b.difficultyID end
            table.remove(list, i + 1)
            uncount(char, b.entered, dateFn)
            merged = merged + 1
        else
            i = i + 1
        end
    end
    return merged
end

-- A start that came from a fight after an update mid-run, or after a boss the run had
-- already killed: back to counting from entering.
function Repair.FixStarts(char)
    local fixed = 0
    for _, r in ipairs(Repair.AllRuns(char)) do
        if r.started then
            local bad = not r.startTracked
            for _, b in ipairs(r.bosses or {}) do
                if b.at and b.at < r.started then bad = true end
            end
            if bad then
                r.started, r.bossFirst = nil, nil
                if r.partial == "boss" then r.partial = nil end
                fixed = fixed + 1
            end
        end
    end
    return fixed
end

-- Runs saved before wings were known: named by their wing from their bosses; an open
-- run with no boss yet, from its door. learnedFor(name): the account's learned doors.
function Repair.NameWings(char, learnedFor)
    local W, Run = ns.Wings, ns.DungeonRun
    if not W then return 0 end
    local named = 0
    for _, r in ipairs(Repair.AllRuns(char)) do
        if not r.wing and W.Has(r.name) then
            local names = {}
            for _, b in ipairs(r.bosses or {}) do names[#names + 1] = b.name end
            local w = W.FromBosses(r.name, names)
            if w then
                Run.SetWing(r, w, "saved")
            elseif r == char.currentRun then
                w = W.FromDoor(r.name, r.door, learnedFor and learnedFor(r.name))
                Run.SetWing(r, w, "door")
            end
            if w then named = named + 1 end
        end
    end
    return named
end

-- Every repair this character has not had yet. ctx = { dateFn, learnedFor }.
-- Returns what changed: { dropped, merged, starts, wings }, or nil when nothing ran.
function Repair.Apply(char, ctx)
    if (tonumber(char.dungeonFixes) or 0) >= Repair.VERSION then return nil end
    ctx = ctx or {}
    local out = {}
    out.dropped = Repair.DropBlips(char, ctx.dateFn)
    local merged, waiting = Repair.MergeSplits(char, ctx.dateFn)
    out.merged = merged
    out.starts = Repair.FixStarts(char)
    out.wings = Repair.NameWings(char, ctx.learnedFor)
    -- Waiting for the open run to be saved: the other repairs are done (each is safe to
    -- repeat), and the next login tries the join again.
    if not waiting then char.dungeonFixes = Repair.VERSION end
    return out
end
