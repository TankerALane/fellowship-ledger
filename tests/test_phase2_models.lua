-- Pure Phase 2 models: fake data, graph scaling and series, friends grouping,
-- settings defaults, session summary, quest-chain logic, palettes, totals.
local H = ...

local NOW = os.time({ year = 2026, month = 11, day = 4, hour = 12 })

local function fake(ns) return ns.FakeData.Generate(NOW, os.time, os.date) end

H.test("fake data is deterministic, separate and complete", function()
    local ns = H.pureNamespace()
    local a, b = fake(ns), fake(ns)
    H.eq(ns.Export.Build(a, "x", "t"), ns.Export.Build(b, "x", "t"), "same seed, same world")
    local mine = 0
    for _, c in pairs(a.characters) do
        mine = mine + 1
        H.eq(c.fake, true)
        H.ok(#c.sessions > 10, "plenty of sessions")
        H.ok(next(c.levels), "levels recorded")
    end
    H.eq(mine, 3)
    local bnet, charOnly = 0, 0
    for _, f in pairs(a.friends) do
        H.eq(f.fake, true)
        local n = 0
        for _, c in pairs(f.characters) do n = n + 1; H.eq(c.fake, true) end
        if f.kind == "bnet" then
            bnet = bnet + 1
            H.ok(n >= 2, "several characters per Battle.net friend")
        else
            charOnly = charOnly + 1
        end
    end
    H.eq(bnet, 3)
    H.eq(charOnly, 1)
end)

H.test("fake data covers 90 days and its numbers add up", function()
    local ns = H.pureNamespace()
    local c = fake(ns).characters["Aelwyn-Fakerealm"]
    local oldest, newest = "9999", "0000"
    for key in pairs(c.days) do
        if key < oldest then oldest = key end
        if key > newest then newest = key end
    end
    H.ok(oldest >= ns.Days.Shift("2026-11-04", -89, os.time, os.date), "no older than 90 days: " .. oldest)
    H.ok(newest <= "2026-11-04")
    local dayPlayed, sessPlayed = 0, 0
    for _, d in pairs(c.days) do dayPlayed = dayPlayed + (d.played or 0) end
    for _, s in ipairs(c.sessions) do sessPlayed = sessPlayed + s.played end
    H.eq(dayPlayed, sessPlayed)
    local prev = 0
    for to = 2, c.level do
        H.ok(c.levels[to], "level " .. to .. " recorded")
        H.ok(c.levels[to].at >= prev, "levels in time order")
        prev = c.levels[to].at
    end
end)

H.test("nice axis scales", function()
    local G = H.pureNamespace().GraphModel
    local lo, hi, step = G.NiceScale(0, 7)
    H.eq(lo, 0); H.eq(hi, 8); H.eq(step, 2)
    lo, hi, step = G.NiceScale(-350, 1200)
    H.ok(lo <= -350 and hi >= 1200 and step > 0)
    H.eq((hi - lo) % step, 0)
    lo, hi = G.NiceScale(0, 0)
    H.ok(hi > lo, "empty data still has an axis")
    local layout = G.Layout({ { value = -50 }, { value = 150 } }, 200)
    H.ok(layout.zeroY > 0 and layout.zeroY < 200)
    local y, h = layout.bar(-50)
    H.ok(y < layout.zeroY and math.abs(y + h - layout.zeroY) < 1e-6, "negative bars hang below zero")
end)

H.test("the friends table sorts by any column and keeps characters under their friend", function()
    local ns = H.pureNamespace()
    local friends = {
        ["bn:A"] = { kind = "bnet", name = "Ann", characters = {
            ["Low-R"] = { name = "Low", level = 5, days = {} }, ["High-R"] = { name = "High", level = 50, days = {} } } },
        ["bn:B"] = { kind = "bnet", name = "Bea", characters = { ["Mid-R"] = { name = "Mid", level = 30, days = {} } } },
        ["ch:Solo-R"] = { kind = "char", name = "Solo-R", characters = { ["Solo-R"] = { name = "Solo", level = 40, days = {} } } },
        ["bn:E"] = { kind = "bnet", name = "Empty", characters = {} },
    }
    local function order(field, desc)
        local rows = ns.FriendsModel.Build(friends, {}, "all", "2026-11-04", os.time, os.date, field, desc)
        local out = {}
        for _, r in ipairs(rows) do out[#out + 1] = r.header and ("[" .. r.friend.name .. "]") or r.name end
        return table.concat(out, " ")
    end
    H.eq(order("level", true), "[Ann] High Low Solo [Bea] Mid [Empty]")
    H.eq(order("level", false), "[Ann] Low High [Bea] Mid Solo [Empty]")
    H.eq(order("name", false), "[Ann] High Low [Bea] Mid [Empty] Solo")
    H.eq(order(nil), "[Ann] High Low [Bea] Mid [Empty] Solo", "default: Battle.net first, by name")
end)

H.test("friend row tooltip: level, race and class, faction, times and their version", function()
    local ns = H.pureNamespace()
    local now = 100000
    local title, lines = ns.FriendsModel.Tooltip({ name = "Mid", level = 30 },
        { level = 30, race = "NightElf", class = "DEATHKNIGHT", lastSeen = now - 7200 },
        { lastUpdated = now - 300, version = "1.0.1" }, now, ns.L, "Alliance")
    H.eq(title, "Mid")
    H.eq(lines[1], "Level 30 Night Elf Death Knight")
    H.eq(lines[2], "Faction: Alliance")
    H.eq(lines[3], "Last played: 2h ago")
    H.eq(lines[4], "Shared with you: 5m ago")
    H.eq(lines[5], "Their Fellowship Ledger: 1.0.1")
    H.eq(ns.FriendsModel.TokenText(ns.L, "RACE_", "Scourge"), "Undead")
    H.eq(ns.FriendsModel.TokenText(ns.L, "CLASS_", "WARRIOR"), "Warrior")
    local _, few = ns.FriendsModel.Tooltip({ name = "X", level = 3 }, nil, nil, now, ns.L, "")
    H.eq(few[1], "Level 3")
    H.eq(#few, 4, "no faction or version lines when unknown (level, last played, shared, right-click hint)")
    H.eq(few[4], ns.L.TIP_RIGHT_CLICK)
    local _, withCommon = ns.FriendsModel.Tooltip({ name = "X", level = 3, common = 2 }, nil, nil, now, ns.L, "")
    H.eq(withCommon[4], "2 quest(s) in both your logs (see Quests)")
end)

H.test("graph series for every chart", function()
    local ns = H.pureNamespace()
    local c = fake(ns).characters["Aelwyn-Fakerealm"]
    for _, chart in ipairs(ns.GraphModel.CHARTS) do
        local pts = ns.GraphModel.Build(chart, c, "2026-11-04", os.time, os.date, 30)
        H.ok(#pts > 0 and #pts <= math.max(30, ns.GraphModel.MAX_POINTS), chart)
        for _, p in ipairs(pts) do H.ok(type(p.value) == "number" and p.label, chart .. " point shape") end
        H.ok(ns.GraphModel.FormatValue(chart, pts[1].value))
    end
    H.eq(#ns.GraphModel.QuestsPerDay(c, "2026-11-04", 30, os.time, os.date), 30)
    local tpl = ns.GraphModel.TimePerLevel({ levels = { [3] = { from = 2, to = 3, active = 60, total = 70, partial = true } } })
    H.eq(tpl[1].partial, true)
    H.eq(tpl[1].label, "3")
end)

H.test("friends are grouped, ordered and blockable", function()
    local ns = H.pureNamespace()
    local friends = fake(ns).friends
    local rows, hidden = ns.FriendsModel.Build(friends, {}, "all", "2026-11-04", os.time, os.date)
    H.eq(hidden, 0)
    H.ok(rows[1].header, "Battle.net friends come first, under a header")
    local headers, standalone = 0, 0
    for _, r in ipairs(rows) do
        if r.header then headers = headers + 1 elseif not r.indent then standalone = standalone + 1 end
    end
    H.eq(headers, 3)
    H.eq(standalone, 1, "the character-only friend stands alone")
    local blocked = { ["Fennick#0001"] = true, ["Wren-Fakerealm"] = true }
    local rows2, hidden2 = ns.FriendsModel.Build(friends, blocked, "all", "2026-11-04", os.time, os.date)
    H.eq(hidden2, 2)
    for _, r in ipairs(rows2) do
        H.ok(not (r.header and r.friend.name == "Fennick"), "blocked friend hidden")
        H.ok(r.name ~= "Wren", "blocked character friend hidden")
    end
    H.eq(ns.FriendsModel.Ago(1000, nil), "never")
    H.eq(ns.FriendsModel.Ago(1000, 990), "just now")
    H.eq(ns.FriendsModel.Ago(10000, 10000 - 7200), "2h ago")
end)

H.test("the character a friend is playing is marked and listed first", function()
    local ns = H.pureNamespace()
    local friends = fake(ns).friends
    local rows = ns.FriendsModel.Build(friends, {}, "all", "2026-11-04", os.time, os.date)
    local marked, afterHeader = {}, {}
    local last
    for _, r in ipairs(rows) do
        if r.playing then marked[#marked + 1] = r.name end
        if last and last.header and not r.header then afterHeader[last.friend.name] = r end
        last = r
    end
    H.eq(#marked, 2, "Fennick and Tobin are each on one character")
    H.eq(afterHeader.Fennick.name, "Grimwald", "the character being played comes first")
    H.eq(afterHeader.Tobin.name, "Lune", "even when another character has a higher level")
    H.ok(not afterHeader.Marisol.playing, "an offline friend plays nothing")
    -- Battle.net names may differ from keys in spaces, hyphens and case.
    H.ok(ns.FriendsModel.IsPlaying({ online = true, playing = "first last" }, "First-Last"))
    H.ok(not ns.FriendsModel.IsPlaying({ online = false, playing = "First-Last" }, "First-Last"))
    H.ok(not ns.FriendsModel.IsPlaying({ online = true }, "First-Last"))
    local _, lines = ns.FriendsModel.Tooltip({ name = "Lune", playing = true }, {}, {}, 1000, ns.L)
    H.ok(table.concat(lines, "|"):find(ns.L.TIP_PLAYING_NOW, 1, true), "tooltip says playing now")
end)

H.test("Last played says now only for a fresh update of the character being played", function()
    local ns = H.pureNamespace()
    local LP = ns.FriendsModel.LastPlayed
    H.eq((LP(10000, { playing = true, lastUpdated = 10000 - 30, lastSeen = 9000 })), "now")
    H.eq((LP(10000, { playing = true, lastUpdated = 10000 - 600, lastSeen = 10000 - 600 })), "10m ago", "stale: show the time")
    H.eq((LP(10000, { playing = nil, lastUpdated = 10000, lastSeen = 10000 - 7200 })), "2h ago", "another character: when it was played")
    H.eq((LP(10000, { lastSeen = nil })), "never")
    -- Sorting by the column puts the character being played first.
    local friends = fake(ns).friends
    local rows = ns.FriendsModel.Build(friends, {}, "all", "2026-11-04", os.time, os.date, "lastPlayed", true)
    for i, r in ipairs(rows) do
        if r.header and r.friend.name == "Tobin" then H.eq(rows[i + 1].name, "Lune") end
    end
end)

H.test("compare groups: yours, each Battle.net friend, then other friends", function()
    local ns = H.pureNamespace()
    local list = {
        { key = "Me-R", name = "Me", mine = true, playing = true },
        { key = "Alt-R", name = "alt", mine = true },
        { key = "bn:Zed#1/Zed-R", name = "Zed", friendId = "bn:Zed#1", friendKind = "bnet", owner = "Zed" },
        { key = "bn:Amy#1/Bo-R", name = "Bo", friendId = "bn:Amy#1", friendKind = "bnet", owner = "Amy", playing = true },
        { key = "bn:Amy#1/Al-R", name = "Al", friendId = "bn:Amy#1", friendKind = "bnet", owner = "Amy" },
        { key = "ch:Wren-R/Wren-R", name = "Wren", friendId = "ch:Wren-R", friendKind = "char", owner = "Wren-R" },
    }
    local g = ns.GraphModel.CompareGroups(list, "Me-R", ns.L)
    H.eq(#g, 4)
    H.eq(g[1].title, "Your characters"); H.eq(#g[1].items, 1, "the shown character is left out"); H.eq(g[1].items[1].label, "alt")
    H.eq(g[2].title, "Amy"); H.eq(g[2].items[1].label, "Al"); H.eq(g[2].items[2].label, "Bo"); H.ok(g[2].items[2].playing)
    H.eq(g[3].title, "Zed")
    H.eq(g[4].title, "Other friends"); H.eq(g[4].items[1].label, "Wren")
    H.eq(#ns.GraphModel.CompareGroups({}, nil, ns.L), 0)
end)

H.test("dungeons model: runs, per-dungeon summary, bosses, groups, friends' totals", function()
    local ns = H.pureNamespace()
    local M, L = ns.DungeonsModel, ns.L
    local E = os.time({ year = 2026, month = 11, day = 6, hour = 10, min = 2 })
    local chars = {
        ["Tara-R"] = { display = "Tara R", class = "PRIEST", dungeons = {
            { name = "Ruins of Lordaeron", entered = E, duration = 2675, completed = true, completedBy = "lastBoss",
              completedAt = E + 1860, deaths = 0, party = { { role = "DAMAGER" } },
              bosses = { { name = "Witherfang", at = E + 300 }, { name = "Rath'mael", at = E + 1860 } } },
            { name = "Ragefire Chasm", entered = E - 40000, duration = 2278, completed = true, deaths = 0,
              party = { { role = "TANK" }, { role = "DAMAGER" }, { role = "DAMAGER" } }, bosses = { {}, {}, {}, {} } },
            { name = "Ragefire Chasm", entered = E - 72000, duration = 2523, completed = true, deaths = 1, bosses = { {}, {}, {}, {} } },
        } },
        ["Alt-R"] = { display = "Alt R", dungeons = {}, currentRun = { name = "Wailing Caverns", entered = E + 100, pending = true } },
    }
    local runs = M.Runs(chars, nil, nil, os.date)
    H.eq(#runs, 3, "a pending run (not yet 5 minutes) is not listed")
    H.eq(runs[1].run.name, "Ruins of Lordaeron", "newest first")
    local sum = M.Summary(runs)
    H.eq(sum.completed, 3); H.eq(sum.bosses, 10); H.eq(sum.deaths, 1)
    local by = M.ByDungeon(runs)
    H.eq(by[1].name, "Ruins of Lordaeron")
    H.eq(by[2].runs, 2); H.eq(M.Minutes(by[2].best), "38m"); H.eq(M.Minutes(by[2].average), "40m")
    H.eq(M.Minutes(3700), "1h 02m"); H.eq(M.Minutes(nil), "-")
    H.eq(M.Group(runs[2].run.party, L), "1 tank, 2 damage")
    H.eq(M.Group(nil, L), "solo")
    local bosses = M.Bosses(runs[1].run)
    H.eq(bosses[1].offset, 300); H.ok(bosses[2].final, "the completing kill is the final boss"); H.ok(not bosses[1].final)
    -- A filter by day and by character.
    H.eq(#M.Runs(chars, nil, "2026-11-06", os.date), os.date("%Y-%m-%d", E - 40000) == "2026-11-06" and 2 or 1)
    H.eq(#M.Runs(chars, "Alt-R", nil, os.date), 0)
    -- Friends: day counts, blocked friends left out, only characters with dungeons.
    local friends = {
        ["bn:Ham#1"] = { name = "Hamlet", characters = {
            ["Al-R"] = { display = "Alastair Ratt", days = { ["2026-11-06"] = { dungeonsEntered = 2, bossKills = 7 } } },
            ["Ca-R"] = { display = "Cain Ratt", days = { ["2026-11-05"] = { dungeonsEntered = 1, dungeonsCompleted = 1, bossKills = 4 } } },
            ["No-R"] = { display = "Nobody", days = { ["2026-11-06"] = { quests = 3 } } } } },
        ["bn:Blk#1"] = { name = "Blocked", tag = "Blk#1", characters = { ["X-R"] = { days = { ["2026-11-06"] = { dungeonsEntered = 1 } } } } },
    }
    local blocked = function(f) return f.tag == "Blk#1" end
    local fr = M.FriendRows(friends, blocked, nil, "2026-11-06")
    H.eq(#fr, 2); H.eq(fr[1].name, "Alastair Ratt"); H.eq(fr[1].completed, 0); H.eq(fr[2].completed, 1)
    H.eq(#M.FriendRows(friends, blocked, "2026-11-06", "2026-11-06"), 1, "range")
    -- 1.14.0 (D-140): the run list and the chosen run's pane.
    local function texts(lines)
        local out = {}
        for _, l in ipairs(lines) do
            if l.text then out[#out + 1] = l.text end
            for _, sg in ipairs(l.segments or {}) do if sg.text then out[#out + 1] = sg.text end end
        end
        return table.concat(out, "|")
    end
    local picked = {}
    local list = M.RunListLines(runs, "Tara-R|" .. E, L, { dateFn = os.date, now = E + 4000,
        onSelect = function(k) picked[#picked + 1] = k end })
    H.eq(list[1].runKey, "Tara-R|" .. E); H.ok(list[1].shade, "the chosen run is shaded")
    list[4].onClick()
    H.eq(picked[1], runs[2].charKey .. "|" .. runs[2].run.entered, "a click picks a run")
    local all = texts(M.RunDetailLines(runs[1], { L = L, dateFn = os.date, now = E + 4000 }))
    H.ok(all:find("Rath'mael  -  final boss|31:00|-", 1, true), "bosses with the time after entering, no fight time without a pull: " .. all)
    H.ok(all:find("31:00", 1, true) and all:find(L.DUNGEONS_T_CLEARED_IN, 1, true), all)
    H.ok(all:find("D  Player", 1, true), "a player with no name or class: their role and 'Player': " .. all)
    -- Friends' totals view.
    H.ok(texts(M.FriendLines({ L = L, friends = friends, isBlocked = blocked, todayKey = "2026-11-06" })):find("Alastair Ratt", 1, true))
end)

H.test("boss times: clock, clear time, fight length, friends' best (D-104)", function()
    local ns = H.pureNamespace()
    local M, L = ns.DungeonsModel, ns.L
    H.eq(M.Clock(45), "0:45"); H.eq(M.Clock(1450), "24:10"); H.eq(M.Clock(3725), "1:02:05"); H.eq(M.Clock(nil), "-")
    local E = os.time({ year = 2026, month = 11, day = 6, hour = 10, min = 2 })
    local mine = { name = "Ragefire Chasm", entered = E, duration = 1800, completed = true, completedBy = "lastBoss", completedAt = E + 1500,
        bosses = { { name = "Oggleflint", at = E + 400, fight = 42 }, { name = "Bazzalan", at = E + 1500, fight = 95 } } }
    H.eq(M.ClearTime(mine), 1500)
    H.eq(M.ClearTime({ completed = true, clear = 900 }), 900, "a friend's shared clear time")
    H.eq(M.ClearTime({ completed = nil, completedAt = E + 5, entered = E }), nil, "not cleared")
    local chars = { ["Me-R"] = { display = "Me R", dungeons = { mine } } }
    local friends = {
        ["bn:Ham#1"] = { name = "Hamlet", characters = { ["Ca-R"] = { display = "Cain", runs = {
            { name = "Ragefire Chasm", entered = E - 100, duration = 1700, completed = true, clear = 1400 },
            { name = "Ragefire Chasm", entered = E - 50, duration = 1000, completed = nil } } } } },
        ["bn:Rom#1"] = { name = "Romadom", characters = { ["Ro-R"] = { runs = {
            { name = "Ragefire Chasm", entered = E - 100, duration = 1600, completed = true } } } } },
    }
    local best = M.FriendBest(friends, nil, nil, os.date)
    H.eq(best["Ragefire Chasm"].time, 1400); H.eq(best["Ragefire Chasm"].friend, "Hamlet", "clear time beats a longer stay inside")
    -- 1.14.0 (D-140): a dungeon's pane, and a run's.
    local runs = M.Runs(chars, nil, nil, os.date)
    local by = M.ByDungeon(runs)
    local function texts(lines)
        local out = {}
        for _, l in ipairs(lines) do for _, sg in ipairs(l.segments or {}) do if sg.text then out[#out + 1] = sg.text end end end
        return table.concat(out, "|")
    end
    local board = { clears = { { rank = 1, clear = 1400, lead = "Cain", names = { "Cain" }, size = 1 },
        { rank = 2, clear = 1500, lead = "Me R", names = { "Me R" }, size = 1, mine = true } } }
    local leader = { clear = 1400, lead = "Cain", splits = { Oggleflint = 300, Bazzalan = 1400 } }
    local all = texts(M.DungeonDetailLines(by[1], { L = L, board = board, leader = leader, entries = by[1].entries, dateFn = os.date }))
    H.ok(all:find("Runs|Cleared|Best|Average|Deaths|1|1|25:00|25:00|0", 1, true), "tiles, average of clear times: " .. all)
    H.ok(all:find("#1|Cain|23:20|#2|Me R|25:00", 1, true), "the Leaderboard's clears: " .. all)
    H.ok(all:find("Oggleflint|6:40|+1:40", 1, true) and all:find("Bazzalan|25:00|+1:40", 1, true), "splits against #1: " .. all)
    local list = M.DungeonListLines(by, { ["Ragefire Chasm"] = board }, "Ragefire Chasm", L, {})
    H.ok(texts(list):find("2nd fastest", 1, true), texts(list))
    H.ok(not all:find("is not on this list", 1, true), "your best is listed: no note")
    -- 1.14.1: your best beats the list but is not on it (over level): say why.
    local over = { clears = { { rank = 1, clear = 2400, lead = "Cain", names = { "Cain" }, size = 1 } } }
    local note = texts(M.DungeonDetailLines(by[1], { L = L, board = over, entries = by[1].entries, dateFn = os.date }))
    H.ok(note:find("Your best here, 25:00, is not on this list", 1, true), note)
    all = texts(M.RunDetailLines(runs[1], { L = L, dateFn = os.date, now = E + 4000, best = 1600 }))
    H.ok(all:find("25:00|-1:40|2 / 2", 1, true) or all:find("25:00|-1:40|2", 1, true), "cleared in, against your best: " .. all)
    H.ok(all:find("30m inside", 1, true), "the time inside too")
    H.ok(all:find("Oggleflint|6:40|0:42", 1, true) and all:find("Bazzalan  -  final boss|25:00|1:35", 1, true), all)
    -- 2.0.0 (D-159): list rows and heads for the tab; the panes can leave their head out.
    local row = M.DungeonRow(by[1], board, L)
    H.eq(row.title, "Ragefire Chasm"); H.eq(row.tag, "2nd fastest"); H.ok(row.lines[1]:find("Best 25:00", 1, true), row.lines[1])
    local head = M.DungeonHead(by[1], { L = L, board = board, dateFn = os.date, rangeText = "All" })
    H.eq(head.tiles[3].value, "25:00"); H.eq(head.tiles[3].sub, "#2 on the Leaderboard"); H.eq(head.tiles[2].sub, "100% of runs")
    local bare = texts(M.DungeonDetailLines(by[1], { L = L, board = board, leader = leader, entries = by[1].entries, dateFn = os.date, noHead = true }))
    H.ok(not bare:find("Ragefire Chasm|", 1, true) and bare:find("#1|Cain", 1, true), bare)
    local rrow = M.RunRow(runs[1], L, { dateFn = os.date, now = E + 4000 })
    H.eq(rrow.stripe, "good"); H.eq(rrow.lines[2], "2 bosses")
    local rhead = M.RunHead(runs[1], { L = L, dateFn = os.date, now = E + 4000, best = 1600 })
    H.eq(rhead.tiles[1].value, "25:00"); H.eq(rhead.tiles[2].value, "-1:40"); H.eq(rhead.tiles[3].sub, "Bazzalan")
    bare = texts(M.RunDetailLines(runs[1], { L = L, dateFn = os.date, now = E + 4000, best = 1600, noHead = true }))
    H.ok(not bare:find(L.DUNGEONS_T_CLEARED_IN, 1, true) and bare:find("Bazzalan", 1, true), bare)
end)

H.test("boss times are shared in the run record and old fields still read (D-104)", function()
    local ns = H.pureNamespace()
    local C = ns.Codec
    local E = 1700000000
    local char = { class = "MAGE", level = 20, days = {}, dungeons = {
        { name = "Ragefire Chasm", entered = E, duration = 1800, completed = true, completedAt = E + 1500, deaths = 1, bossCount = 2,
          bosses = { { at = E + 400, fight = 42 }, { at = E + 1500 } } } } }
    local shared = { dungeons = true, time = true }
    local body = C.EncodeData("Me-R", char, shared, nil)
    H.ok(body:find("u," .. E .. ",Ragefire Chasm,1800,1,2,2,1,1500,400/42;1500/", 1, true), body)
    local d = C.DecodeData(body)
    local r = d.runs[1]
    H.eq(r.clear, 1500); H.eq(#r.splits, 2); H.eq(r.splits[1].fight, 42); H.eq(r.splits[2].fight, nil); H.eq(r.splits[2].at, 1500)
    -- A 1.5.0 sender: eight fields only.
    d = C.DecodeData("c,X-R,MAGE,,,1,0,0000000000000~u," .. E .. ",RFC,600,1,3,3,0")
    H.eq(d.runs[1].clear, nil); H.eq(d.runs[1].splits, nil); H.eq(d.runs[1].kills, 3)
end)

H.test("settings defaults fill gaps and keep choices", function()
    local D = H.pureNamespace().SettingsDefaults
    local s = D.Ensure({ skin = "plain", colorblind = false })
    H.eq(s.skin, "plain")
    H.eq(s.colorblind, false)
    H.eq(s.levelToast, true)
    H.eq(s.shareNameInDungeons, false, "name sharing is opt-in")
    H.eq(s.sharingPaused, false)
    H.eq(s.minimap.angle, 225)
    H.eq(D.ClampScale(0.2), 0.7)
    H.eq(D.ClampScale(9), 1.5)
    H.eq(D.ClampScale(1.04), 1.0)
end)

H.test("session summary lines", function()
    local ns = H.pureNamespace()
    local s = { start = NOW, played = 3600, active = 3000, levelStart = 10, levelEnd = 12,
        counts = { levels = 2, quests = 5, moneyNet = 12345, dungeonsEntered = 1, dungeonsCompleted = 1 } }
    local title, lines = ns.Summary.Session(s, ns.L, os.date)
    H.ok(title:find("Session of 2026-11-04", 1, true), title)
    local text = table.concat(lines, "\n")
    H.ok(text:find("Played 1h 00m, active 50m 00s", 1, true), text)
    H.ok(text:find("2 level(s): 10 -> 12", 1, true))
    H.ok(text:find("+1g 23s 45c", 1, true))
    H.ok(text:find("1 completed of 1 entered", 1, true))
    H.ok(not text:find("death"), "zero counts are left out")
end)

H.test("quest chain steps and walking", function()
    local Q = H.pureNamespace().QuestChainLogic
    H.eq(select(1, Q.StepOf({ 5, 6, 7 }, 6)), 2)
    H.eq(select(2, Q.StepOf({ 5, 6, 7 }, 6)), 3)
    H.eq(Q.StepOf({ 5 }, 9), nil)
    local links = { [1] = { n = 2 }, [2] = { p = 1, n = 3 }, [3] = { p = 2 } }
    local chain = Q.Walk(2, function(id) return links[id].p end, function(id) return links[id].n end)
    H.eq(table.concat(chain, ","), "1,2,3")
    local loop = Q.Walk(1, function() return 1 end, function(id) return id == 1 and 2 or 1 end)
    H.eq(table.concat(loop, ","), "1,2", "loops stop")
end)

H.test("palettes cover every role; series cycle", function()
    local P = H.pureNamespace().Palette
    for name, set in pairs(P.SKINS) do
        for _, role in ipairs(P.ROLES) do H.ok(set[role], name .. " lacks " .. role) end
    end
    H.ok(P.Series(true, 1) ~= P.Series(true, 2))
    H.eq(P.Series(true, 7), P.Series(true, 1))
    H.eq(P.Color("nonsense", "text"), P.SKINS.ledger.text)
end)

H.test("totals line sums every character", function()
    local ns = H.pureNamespace()
    local rows = { { key = "a", level = 10, quests = 3, moneyNet = 50, dungeons = 1, dungeonsEntered = 2 },
                   { key = "b", level = 20, quests = 4, moneyNet = -20, dungeons = 0, dungeonsEntered = 1 } }
    local t = ns.MeModel.Totals(rows)
    H.eq(t.quests, 7)
    H.eq(t.moneyNet, 30)
    H.eq(ns.MeModel.FormatCell({ field = "dungeons", kind = "pair" }, t), "1/3")
    H.eq(ns.MeModel.FormatCell({ field = "dungeons", kind = "pair" }, { dungeons = 0, dungeonsEntered = 0 }), "-", "none entered")
    H.eq(ns.MeModel.FormatCell({ field = "dungeons", kind = "pair" }, { dungeons = 0, dungeonsEntered = 2 }), "0/2")
end)

H.test("faction column: Horde or Alliance per character, blank on the totals line", function()
    local ns = H.pureNamespace()
    local rows = ns.MeModel.Build({
        h = { name = "Grak", faction = "Horde", days = {} },
        a = { name = "Lia", faction = "Alliance", days = {} },
        old = { name = "Old", days = {} },
    }, "all", "2026-11-05", os.time, os.date)
    local col
    for _, c in ipairs(ns.MeModel.COLUMNS) do if c.field == "faction" then col = c end end
    H.ok(col, "the Me table has a Faction column")
    local byKey = {}
    for _, r in ipairs(rows) do byKey[r.key] = ns.MeModel.FormatCell(col, r) end
    H.eq(byKey.h, "Horde")
    H.eq(byKey.a, "Alliance")
    H.eq(byKey.old, "")
    H.eq(ns.MeModel.FormatCell(col, ns.MeModel.Totals(rows)), "")
end)

H.test("class colors are readable on every skin; priest is grey on ledger, white on the dark looks", function()
    local P = H.pureNamespace().Palette
    for class in pairs(P.CLASS) do
        for skin in pairs(P.SKINS) do
            local c = P.ClassColor(class, skin)
            H.ok(P.Contrast(c, P.Color(skin, "bg")) >= P.MIN_CONTRAST, class .. " on " .. skin)
        end
    end
    local priest = P.ClassColor("PRIEST", "ledger")
    H.ok(priest[1] < 0.6 and math.abs(priest[1] - priest[3]) < 0.01, "priest is a grey on ledger")
    H.eq(P.Code(P.ClassColor("PRIEST", "plain")), "|cffffffff")
    H.eq(P.Code(P.ClassColor("PRIEST", "leather")), "|cffffffff", "dark leather: priest stays white")
    H.ok(P.IsLight("ledger") and not P.IsLight("leather") and not P.IsLight("plain"))
    local S = H.pureNamespace().SettingsDefaults
    -- Plain is the default since 1.13.1 (D-131).
    local fresh = S.Ensure({})
    H.eq(fresh.skin, "plain", "Plain is the default")
    H.eq(fresh.lookMovedNotice, nil, "a new install is not told it moved")
    -- Once, a Ledger user (the old default) moves to Plain and is told; Leather stays.
    local old = S.Ensure({ skin = "ledger" })
    H.eq(old.skin, "plain"); H.eq(old.lookMovedNotice, true); H.eq(old.plainDefault, true)
    old.skin = "ledger"
    H.eq(S.Ensure(old).skin, "ledger", "choosing Ledger again sticks")
    H.eq(S.Ensure({ skin = "parchment", plainDefault = true }).skin, "ledger", "dev-build parchment becomes ledger")
    H.eq(S.Ensure({ skin = "leather" }).skin, "leather")
    H.eq(S.Ensure({ skin = "leather" }).lookMovedNotice, nil)
    -- Opacity: kept within 30% to 100%, in 5% steps; nil means the look's own.
    H.eq(S.Ensure({}).opacity, nil)
    H.eq(S.Ensure({ opacity = 1.4 }).opacity, 1); H.eq(S.Ensure({ opacity = 0.1 }).opacity, 0.3)
    H.eq(S.ClampOpacity(0.92), 0.9); H.eq(S.ClampOpacity(0.93), 0.95)
    H.eq(P.Code(P.ClassColor("MAGE", "plain")), "|cff3fc7eb", "already readable: unchanged")
    H.eq(P.ClassColor("NOTACLASS", "ledger"), nil)
    H.eq(P.ClassColor(nil, "ledger"), nil)
end)

H.test("every text color is readable on its skin background (4.5:1)", function()
    local P = H.pureNamespace().Palette
    for skin, set in pairs(P.SKINS) do
        for _, role in ipairs({ "text", "muted", "heading", "good", "bad" }) do
            local c = P.Contrast(set[role], set.bg)
            H.ok(c >= P.MIN_CONTRAST, string.format("%s %s on bg: %.2f", skin, role, c))
        end
    end
end)

H.test("count charts use whole-number steps; labels are spaced to fit", function()
    local G = H.pureNamespace().GraphModel
    local lo, hi, step = G.NiceScale(0, 2, 4, true)
    H.eq(step, 1); H.eq(lo, 0); H.eq(hi, 2)
    H.ok(G.IsInteger("levelsPerSession") and G.IsInteger("questsPerDay"))
    H.ok(not G.IsInteger("goldPerSession"))
    H.eq(G.LabelEvery(40, 2000), 1)
    H.eq(G.LabelEvery(40, 1900), 2)
    H.eq(G.LabelEvery(40, 800), 3)
    H.eq(G.LabelEvery(40, 0), 40)
end)

H.test("columns stretch, shrink, then drop from the right", function()
    local Lay = H.pureNamespace().Layout
    local cols = { { width = 150 }, { width = 50 }, { width = 50 }, { width = 50 } } -- 300 + 3 gaps = 312
    local w, n = Lay.FitColumns(cols, 400, 4)
    H.eq(n, 4)
    H.ok(w[1] > 150, "stretches when there is room")
    w, n = Lay.FitColumns(cols, 260, 4)
    H.eq(n, 4)
    local total = w[1] + w[2] + w[3] + w[4] + 12
    H.ok(total <= 260, "shrinks to fit: " .. total)
    w, n = Lay.FitColumns(cols, 160, 4)
    H.ok(n < 4 and w[4] == nil, "right-most columns dropped")
    local used = 0
    for i = 1, n do used = used + w[i] end
    H.ok(used + 4 * (n - 1) <= 160, "what remains fits")
    w, n = Lay.FitColumns(cols, 10, 4)
    H.eq(n, 1, "the name column is never dropped")
end)

H.test("axis labels are short and steps are round (gold, time)", function()
    local ns = H.pureNamespace()
    local F, G = ns.Format, ns.GraphModel
    H.eq(F.MoneyShort(60000, true), "+6g")
    H.eq(F.MoneyShort(25000, true), "+2.5g")
    H.eq(F.MoneyShort(-20000, true), "-2g")
    H.eq(F.MoneyShort(5000, true), "+50s")
    H.eq(F.MoneyShort(0, true), "0")
    H.eq(F.DurationShort(1800), "30m")
    H.eq(F.DurationShort(5400), "1h 30m")
    H.eq(F.DurationShort(7200), "2h")
    local lo, hi, step = G.NiceDurationScale(0, 7980) -- 2h 13m of data
    H.eq(step, 3600); H.eq(hi, 10800)
    lo, hi, step = G.NiceDurationScale(0, 2500)
    H.eq(step, 900, "15-minute steps")
    for v = lo, hi, step do H.ok(v % 60 == 0, "round minutes") end
    local layout = G.Layout({ { value = 7980 } }, 300, false, "duration")
    H.eq(layout.step, 3600)
    H.eq(G.FormatAxis("goldPerSession", 40000), "+4g")
    H.eq(G.FormatAxis("timePerLevel", 3600), "1h")
end)

H.test("an open run after the final boss shows Completed (D-112)", function()
    local ns = H.pureNamespace()
    local M, L = ns.DungeonsModel, ns.L
    local E = os.time({ year = 2026, month = 11, day = 9, hour = 10, min = 0 })
    local chars = { ["Tara-R"] = { display = "Tara R", dungeons = {},
        currentRun = { name = "Wailing Caverns", entered = E, lastSeen = E + 2000, completed = true, completedAt = E + 1900, bosses = {} } } }
    local function text()
        local out = {}
        local runs = M.Runs(chars, nil, nil, os.date, E + 2100)
        for _, l in ipairs(M.RunDetailLines(runs[1], { L = L, dateFn = os.date, now = E + 2100 })) do
            if l.text then out[#out + 1] = l.text end
            for _, sg in ipairs(l.segments or {}) do if sg.text then out[#out + 1] = sg.text end end
        end
        return table.concat(out, "|")
    end
    local all = text()
    local U = ns.Format.Upper
    H.ok(all:find(U(L.DUNGEONS_COMPLETED), 1, true) and not all:find(U(L.DUNGEONS_IN_PROGRESS), 1, true), all)
    chars["Tara-R"].currentRun.completed = nil
    all = text()
    H.ok(all:find(U(L.DUNGEONS_IN_PROGRESS), 1, true), all)
end)

H.test("By dungeon sorts by last run, name, most runs or fastest best", function()
    local M = H.pureNamespace().DungeonsModel
    local function list()
        return {
            { name = "b Cave", last = 300, runs = 1, best = nil },
            { name = "Abbey", last = 100, runs = 4, best = 900 },
            { name = "Crypt", last = 200, runs = 4, best = 600 },
        }
    end
    local function order(by)
        local out = {}
        for _, d in ipairs(M.SortDungeons(list(), by)) do out[#out + 1] = d.name end
        return table.concat(out, ",")
    end
    H.eq(order("last"), "b Cave,Crypt,Abbey")
    H.eq(order("name"), "Abbey,b Cave,Crypt", "A-Z ignoring case")
    H.eq(order("runs"), "Crypt,Abbey,b Cave", "most runs, ties by last run")
    H.eq(order("best"), "Crypt,Abbey,b Cave", "fastest first, no clear at the end")
    H.eq(order(nil), "b Cave,Crypt,Abbey", "the default is last run")
end)

H.test("graph tiles (D-159): figures from the points each chart draws", function()
    local ns = H.pureNamespace()
    local M, L = ns.GraphModel, ns.L
    local function texts(t)
        local out = {}
        for i, v in ipairs(t) do out[i] = v.label .. "=" .. v.text .. "/" .. v.sub end
        return table.concat(out, "; ")
    end
    local levels = { { label = "2", value = 600 }, { label = "3", value = 900 }, { label = "4", value = 120, partial = true } }
    H.eq(texts(M.Stats("timePerLevel", levels, L)),
        "Levels=3/1 partial; Average=12m 30s/A whole level; Fastest=10m 00s/Level 2; Slowest=15m 00s/Level 3",
        "a partial level is counted but not timed")
    local days = { { label = "12-01", value = 0, note = "2026-12-01" }, { label = "12-02", value = 5, note = "2026-12-02" },
        { label = "12-03", value = 2, note = "2026-12-03" } }
    H.eq(texts(M.Stats("questsPerDay", days, L, 3)),
        "Quests=7/Last 3 days; Average=2.3/A day; Best day=5/2026-12-02; Days with quests=2/Of 3")
    local sessions = { { label = "12-01", value = 2, note = "2026-12-01 20:00" }, { label = "12-02", value = 0, note = "2026-12-02 20:00" } }
    H.eq(texts(M.Stats("levelsPerSession", sessions, L)),
        "Sessions=2/On the chart; Levels=2/Over 2 sessions; Average=1/A session; Best=2/2026-12-01")
    local gold = { { value = 15000, note = "2026-12-01 20:00" }, { value = -5000, note = "2026-12-02 20:00" } }
    local g = M.Stats("goldPerSession", gold, L)
    H.eq(g[1].role, "good"); H.eq(g[4].sub, "2026-12-02"); H.eq(g[4].role, "bad")
    H.eq(M.Stats("goldPerSession", { gold[1] }, L)[4].sub, L.GRAPH_T_NO_LOSS)
    local xp = M.Stats("xpPerHour", { { value = 0, note = "2026-12-01 20:00" }, { value = 4000, note = "2026-12-02 20:00" } }, L)
    H.eq(xp[2].text, "4,000", "the average leaves out sessions without XP")
    H.eq(xp[4].sub, "2026-12-02")
    -- Nothing drawn: dashes, greyed.
    for _, chart in ipairs(M.CHARTS) do
        local t = M.Stats(chart, {}, L, 30)
        H.eq(#t, 4, chart)
        H.eq(t[2].text, "-", chart); H.eq(t[2].role, "muted", chart)
    end
end)
