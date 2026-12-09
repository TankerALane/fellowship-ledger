-- Invite a friend (Core/Invites.lua, D-114), session goals (Core/Goals.lua, D-116),
-- personal bests (Core/Bests.lua) and the Leaderboard (Core/Leaderboard.lua, D-115).
local H = ...

-- Invite a friend ------------------------------------------------------------------

H.test("invites: online friends who never said hello, blocked ones left out, by name", function()
    local I = H.pureNamespace().Invites
    local peers = {
        ["bn:Zed#1"] = { kind = "bnet", name = "Zed", online = true, target = 11, character = "Zz-R" },
        ["bn:Amy#1"] = { kind = "bnet", name = "amy", online = true, target = 12 }, -- no character: D-066
        ["bn:Led#1"] = { kind = "bnet", name = "Ledger", online = true, target = 13 },
        ["bn:Off#1"] = { kind = "bnet", name = "Off", online = false },
        ["ch:Bob-R"] = { kind = "char", name = "Bob-R", online = true, target = "Bob", character = "Bob-R" },
        ["bn:Blk#1"] = { kind = "bnet", name = "Blk", online = true, target = 14 },
    }
    local friends = { ["bn:Led#1"] = { version = "1.7.2" }, ["bn:Zed#1"] = { characters = {} } }
    local list = I.Candidates(peers, friends, function(p) return p.name == "Blk" end)
    H.eq(#list, 3)
    H.eq(list[1].name, "amy"); H.eq(list[1].unknownGame, true, "Battle.net friend without a character")
    H.eq(list[2].name, "Bob-R"); H.eq(list[2].unknownGame, nil)
    H.eq(list[3].name, "Zed", "a stored friend that never said hello is still a candidate")
end)

H.test("invites: a week without the button, then the time still shows", function()
    local ns = H.pureNamespace()
    local I, L = ns.Invites, ns.L
    local now = 1800000000
    H.eq(I.Status(nil, now), nil)
    local s = I.Status(now - 3 * 86400, now)
    H.eq(s.waiting, true)
    H.eq(I.Line({ name = "Hamlet" }, s, L), "Hamlet - invited 3 days ago")
    s = I.Status(now - 15 * 86400, now)
    H.eq(s.waiting, false, "after a week Invite is back")
    H.eq(I.Line({ name = "Hamlet", character = "Cain-R" }, s, L), "Hamlet (Cain-R) - invited 2 weeks ago")
    H.eq(I.Ago(3600, L), "today"); H.eq(I.Ago(86400, L), "1 day ago"); H.eq(I.Ago(90 * 86400, L), "3 months ago")
    H.eq(I.Status(now - I.COOLDOWN, now).waiting, false, "exactly a week")
end)

H.test("invites: the message is one line, no escape codes, at most 255 characters", function()
    local ns = H.pureNamespace()
    local I = ns.Invites
    H.eq(I.Clean("  hi\nthere |cffff0000red  "), "hi there /cffff0000red")
    H.eq(I.Clean("   "), nil)
    H.eq(#I.Clean(string.rep("a", 400)), 255)
    H.ok(#ns.L.INVITE_MESSAGE <= I.MAX_LETTERS, "the default text fits in one whisper")
    H.eq(I.Clean(ns.L.INVITE_MESSAGE), ns.L.INVITE_MESSAGE, "the default text needs no cleaning")
end)

-- Personal bests --------------------------------------------------------------------

local function fmt(ns) return { Duration = ns.Format.Duration, Number = ns.Format.Number } end

H.test("bests: the first fill is quiet, a beaten record of another day is reported", function()
    local ns = H.pureNamespace()
    local B, L = ns.Bests, ns.L
    local store = B.New()
    local a = { days = { ["2026-11-01"] = { quests = 20, kills = 50 } },
        levels = { [10] = { active = 1800, at = 1 }, [11] = { active = 30, at = 2 }, [12] = { active = 900, partial = true } },
        sessions = { { start = 100, active = 3600, counts = { levels = 2 } } },
        dungeons = { { name = "The Deadmines", entered = 1000, completed = true, completedAt = 2500 } } }
    H.eq(#B.Update(store, a, "A-R", true), 0, "first fill")
    store.filled = true
    H.eq(store.level[10].value, 1800); H.eq(store.level[11], nil, "too fast to be real"); H.eq(store.level[12], nil, "partial")
    H.eq(store.dungeon["The Deadmines"].value, 1500)
    -- Another character, another day: quests and level 10 beaten, kills not.
    local b = { days = { ["2026-11-05"] = { quests = 25, kills = 10 } }, levels = { [10] = { active = 1500, at = 3 } },
        dungeons = { { name = "The Deadmines", entered = 0, completed = true, completedAt = 1400 } } }
    local beaten = B.Update(store, b, "B-R", true)
    H.eq(#beaten, 3)
    local text = {}
    for _, x in ipairs(beaten) do text[#text + 1] = B.Text(x, L, fmt(ns)) end
    table.sort(text)
    H.eq(text[1], "25 quests in one day (best was 20)")
    H.eq(text[2], "Level 10 in 25m 00s, 5m 00s faster than your best")
    H.eq(text[3], "The Deadmines cleared in 23m 20s, 1m 40s faster than your best")
    H.eq(store.day.quests.holder, "B-R")
end)

H.test("bests: a record growing within its own day or session is not a new one", function()
    local B = H.pureNamespace().Bests
    local store = B.New()
    local c = { days = { ["2026-11-05"] = { quests = 5 } }, sessions = { { start = 100, active = 600, counts = {} } } }
    B.Update(store, c, "A-R")
    store.filled = true
    c.days["2026-11-05"].quests = 9
    c.sessions[1].active = 900
    H.eq(#B.Update(store, c, "A-R"), 0, "same day, same session")
    H.eq(store.day.quests.value, 9, "but the record moves up")
    c.days["2026-11-06"] = { quests = 10 }
    H.eq(#B.Update(store, c, "A-R"), 1, "a new day beats it")
end)

H.test("bests: rows show this character, all characters and the holder", function()
    local ns = H.pureNamespace()
    local B, L = ns.Bests, ns.L
    local all, mine = B.New(), B.New()
    local me = { days = { d = { quests = 4 } }, levels = { [5] = { active = 600 } } }
    me.days = { ["2026-11-02"] = { quests = 4 } }
    B.Update(mine, me, "Me-R", false)
    B.Update(all, me, "Me-R", true)
    B.Update(all, { days = { ["2026-11-03"] = { quests = 9 } } }, "Alt-R", true)
    local rows = B.Rows(mine, all, L, fmt(ns), function() return "x" end, me.levels)
    local quests, level
    for _, r in ipairs(rows) do
        if r.label == "Quests" then quests = r end
        if r.label == "Level 4 -> 5" then level = r end
    end
    H.eq(quests.mine, "4"); H.eq(quests.all, "9"); H.eq(quests.holder, "Alt-R"); H.eq(quests.when, "2026-11-03")
    H.eq(quests.mineIsAll, nil)
    H.eq(level.mine, "10m 00s"); H.eq(level.mineIsAll, true)
    H.eq(mine.level[5], nil, "a character's own store has no level records")
    for _, f in ipairs(B.DAY_FIELDS) do
        H.ok(ns.L["BEST_DAY_" .. f:upper()] and ns.L["BESTS_DAY_" .. f:upper()], "strings for " .. f)
    end
end)

H.test("bests in the mock client: filled at login, a beaten record gives one notice", function()
    local Mock = dofile(H.ROOT .. "/tests/wowmock.lua")
    local env = Mock.new({ interface = 120105, tocFlavor = "Retail" })
    env.FellowshipLedgerDB = { settings = { askStale = false, welcomeEveryLogin = false, sessionSummary = false } }
    local ns = Mock.loadToc(H, env, "FellowshipLedger_Mainline.toc")
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.runTimers(env)
    H.ok(ns.db.bests and ns.db.bests.filled, "filled at login")
    -- An old day with 2 quests, then 3 today: a new record.
    ns.Store.char.days["2026-10-01"] = { quests = 2 }
    H.eq(#ns.Records.Check(), 0, "an old day that nobody saw before is not a beaten record")
    ns.Store.Count("quests", 3)
    local beaten = ns.Records.Check()
    H.eq(#beaten, 1)
    H.eq(beaten[1].key, "quests")
    H.eq(#ns.Records.Check(), 0, "not again for the same day")
    H.eq(ns.Store.char.bests.day.quests.value, 3, "the character's own store too")
end)

-- Session goals ---------------------------------------------------------------------

local function sessions(n, active, counts)
    local list = {}
    for i = 1, n do list[i] = { start = i * 10000, active = active, counts = counts or { quests = 10, levels = 1, skillUps = 6 } } end
    return list
end

H.test("goals: ready after 3 sessions of 20+ active minutes, the current one not counted", function()
    local G = H.pureNamespace().Goals
    local list = sessions(2, 1500)
    list[#list + 1] = { start = 99, active = 600, counts = {} } -- too short
    H.eq(G.Ready(list, nil), false)
    list[#list + 1] = { start = 500, active = 5000, counts = {} }
    H.eq(G.Ready(list, 500), false, "the session being played")
    H.eq(G.Ready(list, nil), true)
    local _, n = G.Ready(list, 500)
    H.eq(n, 2)
end)

H.test("goals: XP per hour follows the part of a level per hour, so it grows with the level", function()
    local G = H.pureNamespace().Goals
    -- Levels near 10 took 30 minutes each: 2 levels per hour.
    local levels = { [9] = { active = 1800 }, [10] = { active = 1800 }, [30] = { active = 7200 }, [8] = { active = 900, partial = true } }
    H.eq(G.Pace(levels, 10), 2)
    H.eq(G.Pace(levels, 30), 0.5, "only levels within 5")
    H.eq(G.Pace({ [50] = { active = 3600 } }, 10), 1, "falls back to any full level")
    local low = G.Suggest({ level = 10, xpMax = 7000, sessions = sessions(3, 3600), levels = levels })
    local high = G.Suggest({ level = 10, xpMax = 70000, sessions = sessions(3, 3600), levels = levels })
    H.eq(low[1].kind, "xphour"); H.eq(low[1].target, 14000)
    H.eq(high[1].target, 140000, "ten times the XP per level, ten times the goal")
    H.eq(low[2].kind, "levels"); H.eq(low[2].target, 2, "2 levels an hour in a typical 1-hour session")
    H.eq(low[3].kind, "quests"); H.eq(low[3].target, 11, "usual 10, a little more")
    H.eq(#G.Suggest({ level = 60, maxLevel = 60, xpMax = 0, sessions = sessions(3, 3600), levels = levels }), 1,
        "at the level cap: only quests")
end)

H.test("goals: a dungeon in range not yet cleared, professions not maxed", function()
    local ns = H.pureNamespace()
    local G, DL = ns.Goals, ns.DungeonLevels
    H.eq(DL.InRange(20)[1], "Hall of Thanes")
    local list = G.Suggest({ level = 20, sessions = sessions(3, 3600), dungeons = DL.InRange(20),
        cleared = { ["Hall of Thanes"] = true },
        professions = { [164] = { name = "Blacksmithing", rank = 100, max = 150 }, [186] = { name = "Mining", rank = 150, max = 150 } } })
    local kinds = {}
    for _, g in ipairs(list) do kinds[g.kind] = g end
    H.eq(kinds.dungeon.name, "Ruins of Lordaeron", "Hall of Thanes was cleared; lowest range next")
    H.eq(kinds.dungeon.on, false, "not ticked by default")
    H.eq(kinds.profession.name, "Blacksmithing"); H.eq(kinds.profession.target, 106)
    H.eq(G.Adjust(kinds.profession, -1), 105)
    for _ = 1, 10 do G.Adjust(kinds.profession, -1) end
    H.eq(kinds.profession.target, 101, "never below one point up")
    for _ = 1, 100 do G.Adjust(kinds.profession, 1) end
    H.eq(kinds.profession.target, 150, "never above the cap")
end)

H.test("goals: progress, the Me tab line and the results at the next login", function()
    local ns = H.pureNamespace()
    local G, L = ns.Goals, ns.L
    local f = { Number = ns.Format.Number }
    local start = { levelPos = 10.5, xp = 1000, quests = 2, active = 100, at = 50, ranks = { [164] = 100 } }
    local set = { list = {
        { kind = "xphour", target = 10000, start = start },
        { kind = "levels", target = 1, start = start },
        { kind = "quests", target = 5, start = start },
        { kind = "dungeon", name = "The Deadmines", target = 1, start = start },
        { kind = "profession", key = 164, name = "Blacksmithing", target = 105, start = start } } }
    local now = { levelPos = 11.6, xp = 7000, quests = 6, active = 1900, cleared = { ["The Deadmines"] = 40 }, ranks = { [164] = 105 } }
    local v, d = G.Progress(set.list[1], now)
    H.eq(v, 12000); H.eq(d, true)
    v, d = G.Progress(set.list[4], now)
    H.eq(d, false, "a clear before the goals started does not count")
    now.cleared["The Deadmines"] = 60
    H.eq(select(2, G.Progress(set.list[4], now)), true)
    H.eq(G.Line(set, now, L, f), "Goals (4 of 5 done): (done) XP per hour 12,000 / 10,000; (done) Levels 1.1 / 1.0; "
        .. "Quests 4 / 5; (done) Clear The Deadmines; (done) Blacksmithing 105 / 105")
    local early = { levelPos = 10.5, xp = 1500, quests = 2, active = 400, ranks = {} }
    H.eq(select(2, G.Progress(set.list[1], early)), false, "XP per hour waits for 10 active minutes")
    set.last = { { value = 12000, done = true }, { value = 0.4 } }
    local res = G.Results({ list = { set.list[1], set.list[2] }, last = set.last }, L, f)
    H.eq(res[1], "Goals: 1 of 2 done"); H.eq(res[3], "  Levels 0.4 / 1.0")
    for _, k in ipairs({ "GOAL_HINT_XPHOUR", "GOAL_HINT_XPHOUR_RESTED", "GOAL_HINT_LEVELS", "GOAL_HINT_QUESTS",
        "GOAL_HINT_DUNGEON", "GOAL_HINT_PROFESSION" }) do H.ok(rawget(L, k), k) end
end)

H.test("goals in the mock client: off by default, /fl goals waits for 3 sessions, then Start", function()
    local Mock = dofile(H.ROOT .. "/tests/wowmock.lua")
    local env = Mock.new({ interface = 120105, tocFlavor = "Retail" })
    env.FellowshipLedgerDB = { settings = { askStale = false, welcomeEveryLogin = false, sessionSummary = false } }
    local ns = Mock.loadToc(H, env, "FellowshipLedger_Mainline.toc")
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.runTimers(env)
    H.eq(ns.db.settings.goals, false, "off by default")
    Mock.slash(env, "goals")
    H.ok(Mock.chatContains(env, "3 sessions of 20 minutes or more (0 so far)"), "says why")
    local char = ns.Store.char
    for i = 1, 3 do table.insert(char.sessions, 1, { start = i, stop = i, active = 3600, played = 3600, counts = { quests = 8 } }) end
    char.levels[2] = { active = 600 }
    H.eq(ns.SessionGoals.Open(true), true, "the window opens")
    ns.SessionGoals.Begin(ns.Goals.Suggest(ns.SessionGoals.Info()))
    local set = ns.SessionGoals.Current()
    H.ok(set and #set.list >= 2, "goals set for this session")
    ns.Store.Count("quests", 20)
    ns.SessionGoals.Tick()
    H.ok(ns.SessionGoals.Line():find("Quests 20 / 9", 1, true), ns.SessionGoals.Line())
    H.eq(#ns.SessionGoals.ResultsFor(ns.Store.session) > 0, true, "results for the summary")
end)

-- Leaderboard -----------------------------------------------------------------------

local T0 = 1800000000

-- One of my runs: entered at T0 + off, clear seconds, party and bosses.
local function myRun(name, off, clear, extra)
    local r = { name = name, entered = T0 + off, completed = true, completedAt = T0 + off + clear, bosses = {}, party = {} }
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end

H.test("leaderboard: one run seen by me and a friend is shown once, with both names", function()
    local ns = H.pureNamespace()
    local LB, L = ns.Leaderboard, ns.L
    local chars = { ["Me-R"] = { name = "Austin", dungeons = {
        myRun("The Deadmines", 0, 1500, { levelMax = 21, party = { { class = "ROGUE", name = "Cain", friend = true, level = 21 },
            { class = "MAGE" }, { class = "PRIEST" }, { class = "WARRIOR", npc = true } },
            bosses = { { name = "Rhahk'Zor", fight = 40, at = T0 + 300 }, { name = "Edwin VanCleef", fight = 130, at = T0 + 1500 } } }),
    } } }
    -- Hamlet's Cain was in that run: he entered 2 minutes later, and shares the same final boss.
    local friends = { ["bn:Ham#1"] = { name = "Hamlet", characters = { ["Cain-R"] = { name = "Cain", runs = {
        { name = "The Deadmines", entered = T0 + 120, completed = true, clear = 1380, size = 4, levelMax = 21, names = { "Austin" },
          splits = { { at = 170, fight = 35 }, { at = 1380, fight = 130 } }, bossNames = { "Rhahk'Zor", "Edwin VanCleef" } },
    } } } } }
    local board = LB.Build(LB.Entries(chars, friends), true)
    H.eq(#board, 1)
    local d = board[1]
    H.eq(#d.clears, 1, "one run, not two")
    local e = d.clears[1]
    H.eq(e.clear, 1500, "the longest report: joining late does not make a run faster")
    H.eq(LB.Group(e, L), "Austin +3", "my character leads; the companion is not counted")
    local m = LB.Members(e, L)
    H.eq(m[1], "Austin"); H.eq(m[2], "Cain"); H.eq(m[3], "and 2 other players")
    H.eq(e.mine, true)
    H.eq(d.bosses[1].name, "Rhahk'Zor"); H.eq(d.bosses[1].fight, 35, "the fastest kill of each boss")
    H.eq(d.bosses[2].name, "Edwin VanCleef", "bosses in the order they die")
    H.eq(d.range[1], 17)
end)

H.test("leaderboard: top 5 by clear time, over-level runs only under All runs", function()
    local ns = H.pureNamespace()
    local LB = ns.Leaderboard
    local runs = {}
    for i = 1, 7 do runs[i] = myRun("The Deadmines", i * 86400, 1000 + i * 100, { levelMax = 22 }) end
    runs[8] = myRun("The Deadmines", 9 * 86400, 600, { levelMax = 30 }) -- 4 over 26: a carry
    runs[9] = myRun("The Deadmines", 10 * 86400, 700, { levelMax = 29 }) -- 3 over: still at level
    runs[10] = myRun("The Deadmines", 11 * 86400, 30) -- too short to be a real clear
    runs[11] = myRun("Some New Dungeon", 12 * 86400, 900, { levelMax = 60 }) -- no range known: always counts
    local chars = { ["Me-R"] = { name = "Austin", dungeons = runs } }
    local board = LB.Build(LB.Entries(chars, {}), true)
    H.eq(board[1].dungeon, "The Deadmines"); H.eq(board[2].dungeon, "Some New Dungeon", "unlisted dungeons last")
    local c = board[1].clears
    H.eq(#c, 5); H.eq(c[1].clear, 700); H.eq(c[1].rank, 1); H.eq(c[2].clear, 1100); H.eq(c[5].clear, 1400)
    local all = LB.Build(LB.Entries(chars, {}), false)
    H.eq(all[1].clears[1].clear, 600); H.eq(all[1].clears[1].atLevel, false)
    H.eq(LB.RankOf(board, "The Deadmines", T0 + 10 * 86400 + 700), 1)
    H.eq(LB.RankOf(board, "The Deadmines", T0 + 7 * 86400 + 1700), nil, "6th is off the board")
    H.eq(ns.DungeonLevels.AtLevel("The Deadmines", nil), true, "unknown level counts")
    H.eq(ns.DungeonLevels.AtLevel("Scarlet Monastery: Armory", 45), true)
    H.eq(ns.DungeonLevels.AtLevel("Scarlet Monastery: Armory", 46), false)
    H.eq(ns.DungeonLevels.AtLevel("Scarlet Monastery Armory", 46), false, "punctuation does not matter")
    H.eq(ns.DungeonLevels.AtLevel("Scarlet Monastery", 48), true, "the whole name: its widest range")
    H.eq(ns.DungeonLevels.For("The Deadmines")[2], 26, "from the DungeonJournal addon")
    H.eq(ns.DungeonLevels.For("Ruins of Lordaeron")[1], 15)
end)

H.test("leaderboard: blocked friends and friends without the new fields", function()
    local ns = H.pureNamespace()
    local LB, L = ns.Leaderboard, ns.L
    local old = { name = "Wailing Caverns", entered = T0, completed = true, clear = 1800 } -- a 1.7.x friend
    local friends = {
        ["bn:Ham#1"] = { name = "Hamlet", tag = "Ham#1", characters = { ["Cain-R"] = { name = "Cain", runs = { old } } } },
        ["bn:Blk#1"] = { name = "Blk", tag = "Blk#1", characters = { ["X-R"] = { name = "X", runs = {
            { name = "Wailing Caverns", entered = T0 + 9999, completed = true, clear = 900 } } } } },
    }
    local board = LB.Build(LB.Entries({}, friends, function(f) return f.tag == "Blk#1" end), true)
    H.eq(#board[1].clears, 1)
    H.eq(LB.Group(board[1].clears[1], L), "Cain"); H.eq(#board[1].bosses, 0, "no boss names from older versions")
end)

H.test("leaderboard: clocks minutes apart are still one run; two runs in a row are not", function()
    local ns = H.pureNamespace()
    local LB, L = ns.Leaderboard, ns.L
    -- Kal's computer runs 5 minutes behind mine: his report finishes 300 s "earlier".
    local chars = { ["Me-R"] = { name = "Tara", dungeons = {
        myRun("Ruins of Lordaeron", 0, 1654, { party = { { name = "Kal", friend = true }, { name = "Zer", friend = true } } }) } } }
    local friends = { ["bn:Kal#1"] = { name = "Kal", characters = { ["Kal-R"] = { name = "Kal", runs = {
        { name = "Ruins of Lordaeron", entered = T0 - 300, completed = true, clear = 1652, names = { "Zer" }, size = 3 },
        -- the same group straight after: a second run, not the same one
        { name = "Ruins of Lordaeron", entered = T0 + 1400, completed = true, clear = 1640, names = { "Zer" }, size = 3 } } } } } }
    local board = LB.Build(LB.Entries(chars, friends), true)
    local c = board[1].clears
    H.eq(#c, 2)
    local mine = c[1].mine and c[1] or c[2]
    H.eq(mine.clear, 1654); H.eq(LB.Group(mine, L), "Tara +2", "my character leads the merged run")
    -- A stranger's run at the same moment with no one in common stays separate.
    friends["bn:Kal#1"].characters["Kal-R"].runs[2] = { name = "Ruins of Lordaeron", entered = T0 - 300, completed = true,
        clear = 1650, names = {}, size = 5 }
    friends["bn:Kal#1"].characters["Kal-R"].runs[1].names = { "Zer" }
    local other = { ["bn:Bo#1"] = { name = "Bo", characters = { ["Bo-R"] = { name = "Bo", runs = {
        { name = "Ruins of Lordaeron", entered = T0 - 200, completed = true, clear = 1655, size = 5 } } } } } }
    for k, v in pairs(other) do friends[k] = v end
    H.eq(#LB.Build(LB.Entries(chars, { ["bn:Bo#1"] = other["bn:Bo#1"] }), true)[1].clears, 2, "no one in common")
end)

H.test("leaderboard in the mock client: the tab draws, a top-5 clear gives a notice", function()
    local Mock = dofile(H.ROOT .. "/tests/wowmock.lua")
    local env = Mock.new({ interface = 120105, tocFlavor = "Retail" })
    env.FellowshipLedgerDB = { settings = { askStale = false, welcomeEveryLogin = false, sessionSummary = false } }
    local ns = Mock.loadToc(H, env, "FellowshipLedger_Mainline.toc")
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.runTimers(env)
    local now = env.__state.now
    local run = { name = "The Deadmines", entered = now - 1500, completed = true, completedAt = now, bosses = {}, party = {}, levelMax = 20 }
    table.insert(ns.Store.char.dungeons, run)
    H.eq(ns.LeaderboardTab.CheckRun(run), 1)
    H.ok(Mock.chatContains(env, "#1 on The Deadmines, cleared in 25m 00s"), "the notice")
    ns.MainWindow.Open("leaderboard")
    local seen = {}
    for _, line in ipairs(ns.LeaderboardTab.ui.table.lines) do
        for _, s in ipairs(line.segments or {}) do if s.text then seen[#seen + 1] = s.text end end
    end
    local text = table.concat(seen, " | ")
    H.ok(text:find("25m 00s", 1, true), text)
    H.eq(ns.LeaderboardTab.ui.title:GetText(), "The Deadmines")
    H.ok(ns.LeaderboardTab.ui.meta:GetText():find("Levels 17-26", 1, true), ns.LeaderboardTab.ui.meta:GetText())
    H.ok(ns.LeaderboardTab.Row(ns.LeaderboardTab.Selected()).tag == "You #1", "my place as a tag")
    ns.db.settings.leaderToasts = false
    H.eq(ns.LeaderboardTab.CheckRun(run), nil, "the switch turns it off")
end)

-- Goals tracker (UI/GoalsTracker.lua, D-121) ----------------------------------------

H.test("goals: progress as a fraction for the tracker's bars", function()
    local G = H.pureNamespace().Goals
    H.eq(G.Fraction({ kind = "quests", target = 8 }, 2, false), 0.25)
    H.eq(G.Fraction({ kind = "quests", target = 8 }, 12, false), 1)
    H.eq(G.Fraction({ kind = "levels", target = 1.5 }, 0.75, false), 0.5)
    H.eq(G.Fraction({ kind = "dungeon", target = 1 }, 0, false), 0)
    H.eq(G.Fraction({ kind = "dungeon", target = 1 }, 1, true), 1)
    H.eq(G.Fraction({ kind = "profession", target = 150, start = { rank = 100 } }, 125, false), 0.5)
    H.eq(G.Fraction({ kind = "profession", target = 150, start = { ranks = { mining = 140 } }, key = "mining" }, 145, false), 0.5)
end)

H.test("goals tracker: shows started goals, follows progress, moves, closes and comes back", function()
    local Mock = dofile(H.ROOT .. "/tests/wowmock.lua")
    local env = Mock.new({ interface = 120105, tocFlavor = "Retail" })
    local ns = Mock.loadToc(H, env, "FellowshipLedger_Mainline.toc")
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.fire(env, "PLAYER_ENTERING_WORLD", true, false)
    Mock.runTimers(env)
    local T = ns.GoalsTracker
    H.ok(not T.Frame() or not T.Frame():IsShown(), "nothing before goals are started")
    ns.SessionGoals.Begin({ { kind = "quests", target = 2, on = true }, { kind = "levels", target = 1, on = false } })
    local f = T.Frame()
    H.ok(f and f:IsShown(), "shown once goals start")
    local function title() return f.title:GetText() end
    H.eq(title(), "Session goals (0 of 1)", "only the ticked goal")
    ns.Store.session.played, ns.Store.session.active = 4320, 3480
    T.Refresh()
    H.eq(f.time:GetText(), ns.Format.Duration(4320) .. " played  -  " .. ns.Format.Duration(3480) .. " active", "session time")
    Mock.fire(env, "QUEST_TURNED_IN", 54, 450, 75)
    env.__state.now = env.__state.now + 10
    Mock.fire(env, "QUEST_TURNED_IN", 55, 450, 75)
    T.Refresh()
    H.eq(title(), "All goals done! (1 of 1)")
    -- Reached goals move to the bottom, as one line without a bar.
    local lines = T.Lines({ { kind = "quests", target = 1, start = { quests = 0 } }, { kind = "quests", target = 50, start = { quests = 0 } },
        { kind = "levels", target = 5, start = { levelPos = 0 } } }, { quests = 3, levelPos = 1 })
    H.eq(#lines, 3)
    H.eq(lines[1].done, false); H.eq(lines[2].done, false)
    H.eq(lines[3].done, true, "the reached goal last")
    H.ok(lines[3].text:find("3 / 1", 1, true), lines[3].text)
    H.ok(not lines[3].text:find(ns.L.GOAL_DONE_MARK, 1, true), "no done mark in the tracker")
    H.eq(lines[1].fraction, 3 / 50)
    -- Dragging keeps the place.
    f:GetScript("OnDragStop")(f)
    H.eq(ns.db.settings.goalsTrackerPos[1], "CENTER")
    -- Closed: stays closed through refreshes and the minute tick, back with /fl goals tracker.
    T.Close()
    H.ok(not f:IsShown())
    ns.SessionGoals.Tick(); T.Refresh()
    H.ok(not f:IsShown(), "stays closed")
    Mock.slash(env, "goals tracker")
    H.ok(f:IsShown(), "back with /fl goals tracker")
    -- The setting turns it off.
    ns.db.settings.goalsTracker = false
    T.Refresh()
    H.ok(not f:IsShown(), "off in Settings")
    Mock.slash(env, "goals tracker")
    H.ok(Mock.chatContains(env, "turned off in Settings"))
    ns.db.settings.goalsTracker = true
    -- Fake data never shows your real goals' tracker.
    ns.Data.EnableFake(); T.Refresh()
    H.ok(not f:IsShown(), "hidden with fake data")
    ns.Data.DisableFake(); T.Refresh()
    H.ok(f:IsShown())
end)

-- 1.14.0 (D-137): the redrawn goals window and tracker -----------------------------

H.test("goals: usual, best and pace for the window's bars, the estimate and the tracker's tick", function()
    local ns = H.pureNamespace()
    local G, L = ns.Goals, ns.L
    local levels = { [9] = { active = 1800 }, [10] = { active = 1800 } }
    local list = G.Suggest({ level = 10, xpMax = 7000, sessions = sessions(3, 3600), levels = levels })
    local by = {}
    for _, g in ipairs(list) do by[g.kind] = g end
    H.eq(by.levels.usual, 1); H.eq(by.levels.best, 1); H.eq(by.levels.rate, 2 / 3600)
    H.eq(by.quests.usual, 10); H.eq(by.quests.rate, 30 / (3 * 3600))
    H.eq(by.xphour.usual, 14000)
    local u, t = G.Scale(by.quests)
    H.ok(u < t and t < 1, "the target (11) past your usual (10), inside the bar")
    H.eq(G.Scale({ kind = "dungeon", target = 1 }), nil, "no bar for a dungeon")
    -- Levels 2 at 2 an hour: 1 hour; quests 11 at 10 an hour: 66 minutes. The slowest.
    H.eq(math.floor(G.Estimate(list) + 0.5), 3960)
    by.quests.on = false
    H.eq(G.Estimate(list), 3600, "only ticked goals")
    -- Half an hour in, quests at 10 an hour should be at 5 of 11.
    local g = { kind = "quests", target = 11, rate = 10 / 3600, start = { quests = 0, active = 0 } }
    H.eq(G.Expected(g, { active = 1800 }), 5 / 11)
    H.eq(select(1, G.PaceNote(g, 6, false, { active = 1800 }, L)), L.GOAL_PACE_AHEAD)
    local note, role = G.PaceNote(g, 3, false, { active = 1800 }, L)
    H.eq(note, "8 to go"); H.eq(role, "muted")
    H.eq(G.PaceNote(g, 11, true, { active = 1800 }, L), nil, "nothing once done")
    H.eq(G.KindLabel({ kind = "quests" }, L), "Turn in quests")
    H.eq(G.KindLabel({ kind = "profession", name = "Mining" }, L), "Mining to")
    H.eq(G.Value({ kind = "levels", target = 1.5 }, { Number = ns.Format.Number }), "1.5")
end)

H.test("goals window: rows tick and change, the foot counts them; the tracker folds and says how long goals took", function()
    local Mock = dofile(H.ROOT .. "/tests/wowmock.lua")
    local env = Mock.new({ interface = 120105, tocFlavor = "Retail" })
    env.FellowshipLedgerDB = { settings = { askStale = false, welcomeEveryLogin = false, sessionSummary = false } }
    local ns = Mock.loadToc(H, env, "FellowshipLedger_Mainline.toc")
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.runTimers(env)
    local char = ns.Store.char
    for i = 1, 3 do table.insert(char.sessions, 1, { start = i, stop = i, active = 3600, played = 3600, counts = { quests = 8 } }) end
    H.eq(ns.SessionGoals.Open(true), true)
    local f, rows = ns.SessionGoals.Frame(), ns.SessionGoals.rows
    H.eq(f.title:GetText(), "Today's goals")
    H.ok(f.sub:GetText():find("from your last 3 sessions", 1, true), f.sub:GetText())
    local qi
    for i, r in ipairs(rows) do if r:IsShown() and r.label:GetText() == "Turn in quests" then qi = i end end
    H.ok(qi, "a quests row")
    local r = rows[qi]
    H.eq(r.value:GetText(), "9")
    r.plus:GetScript("OnClick")(r.plus)
    H.eq(r.value:GetText(), "10", "+ raises it")
    H.ok(f.picked:GetText():find("picked", 1, true), f.picked:GetText())
    H.ok(f.about:GetText():find("About", 1, true), "an estimate from the quest pace: " .. tostring(f.about:GetText()))
    r:GetScript("OnClick")(r)
    H.ok(not r.check:IsShown(), "a click on the row unticks it")
    r:GetScript("OnClick")(r)
    H.ok(r.check:IsShown())
    f.start:GetScript("OnClick")(f.start)
    local set = ns.SessionGoals.Current()
    H.ok(set and #set.list >= 1, "started")
    -- The tracker: fold to one line and back.
    local T = ns.GoalsTracker
    local tf = T.Frame()
    H.ok(tf:IsShown())
    tf.fold:GetScript("OnClick")(tf.fold)
    H.eq(ns.db.settings.goalsTrackerFolded, true)
    H.ok(tf.title:GetText():find("^Goals 0 / "), tf.title:GetText())
    H.ok(not tf.time:IsShown(), "folded: one line")
    tf.fold:GetScript("OnClick")(tf.fold)
    H.eq(ns.db.settings.goalsTrackerFolded, nil)
    -- Reach every goal: each says how long it took; the frame offers more.
    ns.Store.session.active = (ns.Store.session.active or 0) + 600
    for _, g in ipairs(set.list) do
        if g.kind == "quests" then ns.Store.Count("quests", g.target)
        elseif g.kind == "levels" then g.target = 0.01; char.level = (char.level or 1) end
    end
    local only = {}
    for _, g in ipairs(set.list) do if g.kind == "quests" then only[#only + 1] = g end end
    set.list = only
    ns.SessionGoals.Tick()
    H.ok(set.last[1].took and set.last[1].took >= 600, "took kept: " .. tostring(set.last[1].took))
    T.Refresh()
    H.ok(tf.doneFrame:IsShown() and tf.more:IsShown(), "all done: green, Pick more goals")
    local lines = T.Lines(set.list, ns.SessionGoals.Snapshot(), set.last)
    H.eq(lines[1].took, set.last[1].took)
end)
