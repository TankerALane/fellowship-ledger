-- Dungeon runs as pure logic (2.0.0, D-154): Core/DungeonRun.lua, Core/DungeonRules.lua
-- and Core/DungeonRepair.lua, with no game at all.
local H = ...
local ns = H.pureNamespace()
local Run, Rules, Repair = ns.DungeonRun, ns.DungeonRules, ns.DungeonRepair

local T0 = 1800000000
local DOOR_G = { map = 1420, x = 0.8480, y = 0.3037 }
local DOOR_L = { map = 1420, x = 0.8535, y = 0.3239 }

local function open(fields)
    local run = Run.New(T0, "The Deadmines", 36, 1, {})
    for k, v in pairs(fields or {}) do run[k] = v end
    return run
end

H.test("dungeon rules: the state of the open run", function()
    H.eq(Rules.State(nil), "none")
    H.eq(Rules.State(open()), "inside")
    H.eq(Rules.State(open({ outside = T0 + 10 })), "away")
    H.eq(Rules.State(open({ backAt = T0 + 10 })), "back")
end)

-- Coming in: one row per rule of OnEnter, in its order.
H.test("dungeon rules: coming in, each rule in order", function()
    local t = T0 + 600
    local function enter(fields, e)
        e = e or {}
        e.instanceID, e.now = e.instanceID or 36, e.now or t
        return Rules.OnEnter(fields and open(fields) or nil, e)
    end
    local rows = {
        { "no run",                     nil,                                                          {},                     "start" },
        { "reset (1)",                  { outside = t - 60, wasReset = true, lastSeen = t - 60 },     {},                     "close", "reset" },
        { "another dungeon (2)",        { outside = t - 60, lastSeen = t - 60 },                      { instanceID = 33 },    "close", nil },
        { "late (3)",                   { outside = t - 60, lastSeen = t - 1801 },                    {},                     "close", "late" },
        { "never left (4)",             { lastSeen = t - 5 },                                         {},                     "stay" },
        { "ran back after dying (5)",   { outside = t - 60, diedAt = t - 90, lastSeen = t - 60, members = { Ann = true } },
                                                                                                      { leader = "Bob", door = DOOR_L }, "back" },
        { "a leader from outside (6)",  { outside = t - 60, lastSeen = t - 60, members = { Ann = true, Tester = true } },
                                                                                                      { leader = "Bob" },     "close", "leader" },
        { "leader, realm missing (6)",  { outside = t - 60, lastSeen = t - 60, members = { ["Ann-Elsewhere"] = true } },
                                                                                                      { leader = "Ann" },     "back" },
        { "another wing's door (7)",    { outside = t - 60, lastSeen = t - 60, door = DOOR_G },        { door = DOOR_L },      "split", "door" },
        { "the same door (8)",          { outside = t - 60, lastSeen = t - 60, door = DOOR_G },        { door = DOOR_G },      "back" },
        { "no door known (8)",          { outside = t - 60, lastSeen = t - 60 },                      { door = DOOR_L },      "back" },
    }
    for _, r in ipairs(rows) do
        local action, why = enter(r[2], r[3])
        H.eq(action, r[4], r[1])
        H.eq(why, r[5], r[1] .. ": why")
    end
end)

H.test("dungeon rules: leaving", function()
    local t = T0 + 600
    H.eq(Rules.OnLeave(nil, t), nil)
    H.eq(Rules.OnLeave(open({ lastSeen = t - 5 }), t), "away")
    H.eq(Rules.OnLeave(open({ lastSeen = t - 5 }), t, true), nil, "just logged in: not believed (D-152)")
    H.eq(Rules.OnLeave(open({ lastSeen = t - 60, outside = t - 60 }), t), nil, "already away")
    H.eq(Rules.OnLeave(open({ lastSeen = t - 1801, outside = t - 1801 }), t), "close", "time to come back is over")
    H.eq(Rules.OnLeave(open({ lastSeen = t - 60, outside = t - 60, wasReset = true }), t), "close", "reset")
end)

H.test("dungeon rules: a death then leaving is a run-back for 15 minutes (D-152)", function()
    H.ok(Rules.RanBack(open({ diedAt = T0 + 100, outside = T0 + 130 })))
    H.ok(Rules.RanBack(open({ diedAt = T0 + 100, outside = T0 + 100 + Rules.DEATH_RELEASE })))
    H.ok(not Rules.RanBack(open({ diedAt = T0 + 100, outside = T0 + 101 + Rules.DEATH_RELEASE })), "too long after")
    H.ok(not Rules.RanBack(open({ diedAt = T0 + 100, outside = T0 + 50 })), "left before dying")
    H.ok(not Rules.RanBack(open({ outside = T0 + 50 })), "never died")
end)

H.test("dungeon rules: a boss dying after coming back", function()
    local back = T0 + 1000
    local run = open({ backAt = back, bosses = { { id = 1, name = "Rhahk'Zor", at = T0 + 400 } } })
    H.eq(Rules.OnBoss(open(), 1, "Rhahk'Zor", 1), nil, "not back: nothing to decide")
    H.eq(select(2, Rules.OnBoss(run, 1, "Rhahk'Zor", 1)), "bossAgain", "killed before coming back, again: reset")
    H.eq(Rules.OnBoss(run, 5, "Sneed", 1), "confirm", "a new boss: the same run")
    local after = open({ backAt = back, bosses = { { id = 5, name = "Sneed", at = back + 30 } } })
    H.eq(Rules.OnBoss(after, 5, "Sneed", 1), nil, "seen since coming back: no news")
    -- Wings (D-147, D-150)
    local sm = Run.New(T0, "Scarlet Monastery", 189, 1, {})
    sm.bosses = { { id = 30, name = "Bloodmage Thalnos", at = T0 + 300 } }
    Run.SetWing(sm, "Graveyard", "boss")
    sm.backAt = back
    local action, why = Rules.OnBoss(sm, 31, "Houndmaster Loksey", 4)
    H.eq(action, "split"); H.eq(why, "boss", "another wing's boss")
    H.eq(Rules.OnBoss(sm, 29, "Interrogator Vishas", 4), "confirm", "the same wing")
    local done = Run.New(T0, "Scarlet Monastery", 189, 1, {})
    done.completed, done.backAt = true, back
    H.eq(select(2, Rules.OnBoss(done, 31, "Houndmaster Loksey", 4)), "boss", "finished, a new boss, several final bosses")
    H.eq(Rules.OnBoss(open({ completed = true, backAt = back }), 5, "Sneed", 1), "confirm", "one final boss: skipped before, killed after")
end)

H.test("dungeon rules: the copy of the dungeon (D-112)", function()
    H.eq(Rules.CopyOf("Creature-0-6825-36-2148-644-0000ABCDEF", 36), "6825-2148")
    H.eq(Rules.CopyOf("Creature-0-6825-37-2148-644-0000ABCDEF", 36), nil, "another map")
    H.eq(Rules.CopyOf("Player-6825-0ABC", 36), nil)
    H.eq(Rules.OnCopy(open(), "a"), "set")
    H.eq(Rules.OnCopy(open({ copy = "a" }), "a"), nil)
    H.eq(Rules.OnCopy(open({ copy = "a", backAt = T0 }), "a"), "confirm")
    H.eq(Rules.OnCopy(open({ copy = "a", backAt = T0 }), "b"), "split")
    H.eq(Rules.OnCopy(open({ copy = "a" }), "b"), nil, "not back: a stray GUID changes nothing")
    H.eq(Rules.OnCopy(open({ copy = "a", outside = T0 }), "b"), nil)
end)

H.test("dungeon run: counting and closing", function()
    local run = open()
    H.ok(not Run.BecameReal(run, T0 + 299))
    H.ok(Run.BecameReal(run, T0 + 300))
    H.ok(not Run.BecameReal(run, T0 + 400), "only once")
    local blip = open({ lastSeen = T0 + 120, outside = T0 + 120, members = { Ann = true }, maps = { [1] = true }, wingCheck = 1 })
    local countNow, keep = Run.Close(blip, T0 + 200)
    H.eq(countNow, false); H.eq(keep, false, "two minutes, no boss: not a run")
    H.eq(blip.members, nil, "names never kept on a closed run")
    H.eq(blip.maps, nil, "1.x working fields stripped too")
    local real = open({ lastSeen = T0 + 900 })
    countNow, keep = Run.Close(real, T0 + 1000)
    H.ok(countNow and keep)
    H.eq(real.left, T0 + 900, "ends when last seen inside")
    H.eq(real.duration, 900)
end)

-- Austin's Library run from 1.14.8 (D-152): died twice, released, ran back. Three saved
-- pieces a loading screen apart are one run; a later reset run stays separate.
H.test("dungeon repair: the Library run split by deaths is joined once (D-151, D-152)", function()
    local day = os.date("%Y-%m-%d", T0)
    local LIB = "Scarlet Monastery: Library"
    local char = {
        days = { [day] = { dungeonsEntered = 4 } }, sessions = {},
        dungeonBlipsDropped = true, dungeonSplitsMerged = 3,
        dungeons = {
            { name = LIB, instanceID = 189, entered = T0, left = T0 + 700, duration = 700, deaths = 1, bosses = {} },
            { name = LIB, instanceID = 189, entered = T0 + 760, left = T0 + 1300, duration = 540, deaths = 1,
              bosses = { { id = 31, name = "Houndmaster Loksey", at = T0 + 1000 } } },
            { name = LIB, instanceID = 189, entered = T0 + 1360, left = T0 + 1700, duration = 340, deaths = 0,
              completed = true, completedBy = "lastBoss", wing = "Library", wingBy = "boss",
              bosses = { { id = 32, name = "Arcanist Doan", at = T0 + 1650 } } },
            { name = LIB, instanceID = 189, entered = T0 + 1800, left = T0 + 2600, duration = 800, deaths = 0,
              bosses = { { id = 31, name = "Houndmaster Loksey", at = T0 + 2000 } } }, -- reset: Loksey again
        },
    }
    local out = Repair.Apply(char, { dateFn = os.date })
    H.eq(out.merged, 2)
    H.eq(#char.dungeons, 2)
    local run = char.dungeons[1]
    H.eq(run.duration, 1700); H.eq(run.deaths, 2); H.eq(#run.bosses, 2)
    H.ok(run.completed); H.eq(run.wing, "Library")
    H.eq(char.days[day].dungeonsEntered, 2)
    H.eq(char.dungeonFixes, Repair.VERSION)
    H.eq(char.dungeonSplitsMerged, Repair.MERGE_PASS, "1.x's own flag too")
    H.eq(Repair.Apply(char, { dateFn = os.date }), nil, "only once")
end)

H.test("dungeon repair: waits while the open run may be the next piece", function()
    local char = { days = {}, sessions = {}, dungeonBlipsDropped = true, dungeonSplitsMerged = 3,
        dungeons = { { name = "Scarlet Monastery: Library", entered = T0, left = T0 + 700, duration = 700, bosses = {} } },
        currentRun = { name = "Scarlet Monastery", entered = T0 + 760, lastSeen = T0 + 800, bosses = {} } }
    local out = Repair.Apply(char, { dateFn = os.date })
    H.eq(out.merged, 0)
    H.eq(char.dungeonFixes, nil, "tried again at the next login")
    char.dungeons[#char.dungeons + 1], char.currentRun = char.currentRun, nil
    char.dungeons[2].left, char.dungeons[2].duration = T0 + 800, 40
    H.eq(Repair.Apply(char, { dateFn = os.date }).merged, 1)
    H.eq(char.dungeons[1].name, "Scarlet Monastery: Library", "keeps the name that knew its wing")
    H.eq(char.dungeonFixes, Repair.VERSION)
end)

-- A character saved by 1.14.9, which had every repair already: loads exactly as saved.
H.test("dungeon repair: saved data from 1.14.9 is left exactly as it was", function()
    local function saved()
        return {
            days = { ["2026-12-01"] = { dungeonsEntered = 3 } }, sessions = {},
            dungeonBlipsDropped = true, dungeonSplitsMerged = 4,
            dungeons = {
                { name = "The Deadmines", instanceID = 36, entered = T0, left = T0 + 1500, duration = 1500, deaths = 0,
                  started = T0 + 20, startedBy = "combat", startTracked = true, completed = true, completedBy = "lastBoss",
                  bosses = { { id = 9, name = "Captain Cookie", at = T0 + 1400, fight = 90 } }, party = { { class = "MAGE" } } },
                { name = "The Deadmines", instanceID = 36, entered = T0 + 1560, left = T0 + 2400, duration = 840, deaths = 1,
                  splitBy = "copy", bosses = { { id = 1, name = "Rhahk'Zor", at = T0 + 1800 } } },
                { name = "Scarlet Monastery: Armory", instanceID = 189, entered = T0 + 5000, left = T0 + 6200, duration = 1200,
                  deaths = 0, wing = "Armory", wingBy = "door", bosses = {} },
            },
        }
    end
    local char, before = saved(), saved()
    Repair.Apply(char, { dateFn = os.date })
    char.dungeonFixes = nil
    for i, r in ipairs(before.dungeons) do
        for k, v in pairs(r) do
            if type(v) ~= "table" then H.eq(char.dungeons[i][k], v, i .. "." .. k) end
        end
        H.eq(#char.dungeons[i].bosses, #r.bosses)
    end
    H.eq(#char.dungeons, 3)
    H.eq(char.days["2026-12-01"].dungeonsEntered, 3)
end)
