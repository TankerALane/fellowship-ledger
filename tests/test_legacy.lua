-- WoW Forever's Legacy points (D-167): Core/Legacy.lua (pure), Well Rested in
-- Core/Rested.lua, the DATA records, merging a friend's, the Legacy tab, and the tracker
-- against the mock game.
local H = ...
local ns = H.pureNamespace()
local Lg, R, C, S, L = ns.Legacy, ns.Rested, ns.Codec, ns.StatsModel, ns.L
local Mock = dofile(H.ROOT .. "/tests/wowmock.lua")
local DATE = function(fmt, t) return os.date("!" .. fmt, t) end
local T0 = 1800000000
local HOUR = 3600

-- Austin's account, 2026-12-22: 6 of 65, three nodes, the four rewards of the track.
local function austin(at)
    return { points = 6, max = 65, at = at or T0, unspent = 0,
        nodes = { { tree = 1189, node = 30, name = "The Quick and the Dead", rank = 1, max = 2 },
            { tree = 1188, node = 10, name = "Well Rested", rank = 2, max = 5 },
            { tree = 1189, node = 20, name = "Gourmand", rank = 3, max = 3 } },
        rewards = { { level = 25, name = "Spectral Bear Cub" }, { level = 15, name = "Holstered Replica Ironforge Air Rifle" },
            { level = 40, name = "Spectral Bear Tabard" }, { level = 55, name = "Reins of the Spectral Bear" } } }
end

local function textOf(parts)
    local out = {}
    for _, p in ipairs(parts) do
        local row = {}
        for _, s in ipairs(p.segs or {}) do
            if s.bar then row[#row + 1] = string.format("bar%.2f", s.bar) elseif s.text ~= "" then row[#row + 1] = s.text end
        end
        out[#out + 1] = table.concat(row, " | ")
    end
    return table.concat(out, "\n")
end

H.test("legacy: a reading is checked, nodes and rewards sorted", function()
    local rec = Lg.Valid(austin())
    H.eq(rec.points, 6); H.eq(rec.max, 65); H.eq(rec.unspent, 0)
    H.eq(#rec.nodes, 3); H.eq(rec.nodes[1].name, "Well Rested", "by tree, then name")
    H.eq(rec.nodes[2].name, "Gourmand"); H.eq(rec.nodes[3].name, "The Quick and the Dead")
    H.eq(rec.rewards[1].level, 15); H.eq(rec.rewards[4].level, 55)
    H.eq(Lg.Valid(nil), nil); H.eq(Lg.Valid({ points = "x", at = T0 }), nil); H.eq(Lg.Valid({ points = 3 }), nil, "no time")
    local junk = Lg.Valid({ points = 3, max = 1, at = T0, nodes = { { tree = 5, name = "Nope", rank = 1 }, { tree = 1188, name = "", rank = 1 },
        { tree = 1188, name = "Ok", rank = 4, max = 2 }, "x" }, rewards = { { level = 15, name = "A" }, { level = 15, name = "B" }, { level = "z" } } })
    H.eq(junk.max, 3, "the maximum is at least the points")
    H.eq(#junk.nodes, 1, "unknown tree and empty name dropped"); H.eq(junk.nodes[1].max, 4, "max at least the rank")
    H.eq(#junk.rewards, 1, "one reward per level")
end)

H.test("legacy: the newest reading is the account's; spent, next reward, reached", function()
    local chars = { ["A-R"] = { legacy = austin(T0) }, ["B-R"] = { legacy = (function() local r = austin(T0 + 60); r.points = 7 return r end)() },
        ["C-R"] = {}, ["D-R"] = { legacy = { points = "bad" } } }
    local rec, key = Lg.Newest(chars)
    H.eq(key, "B-R"); H.eq(rec.points, 7)
    H.eq(Lg.Newest({}), nil)
    rec = Lg.Valid(austin())
    H.eq(Lg.Spent(rec), 6, "2 + 3 + 1, all of Austin's points")
    local nextReward, toGo = Lg.Next(rec)
    H.eq(nextReward.name, "Holstered Replica Ironforge Air Rifle"); H.eq(toGo, 9)
    H.eq(select(1, Lg.Reached(rec)), 0); H.eq(select(2, Lg.Reached(rec)), 4)
    rec.points = 55
    H.eq(Lg.Next(rec), nil, "every reward reached"); H.eq(Lg.Reached(rec), 4)
    local trees = Lg.ByTree(Lg.Valid(austin()))
    H.eq(#trees, 3); H.eq(trees[1].key, "PROFESSIONS"); H.eq(#trees[1].nodes, 0); H.eq(#trees[3].nodes, 2)
end)

H.test("legacy: Well Rested is 4% a rank, found by name until its node ID is known", function()
    local rec = Lg.Valid(austin())
    H.eq(Lg.WellRestedRank(rec), 2); H.eq(Lg.RestedBonus(rec), 8, "Austin's tooltip: rank 2, 8%")
    rec.nodes[1].rank = 3
    H.eq(Lg.RestedBonus(rec), 12, "rank 3: 12%, the tooltip's next rank")
    rec.nodes[1].name = "Bien reposé"
    H.eq(Lg.RestedBonus(rec), 0, "another language: no bonus rather than a wrong one")
    Lg.WELL_RESTED_NODE = 10
    H.eq(Lg.RestedBonus(rec), 12, "by node ID, any language")
    Lg.WELL_RESTED_NODE = nil
    H.eq(Lg.RestedBonus(nil), 0)
    local chars = { a = { rested = { p = 100, at = T0 } }, b = {}, c = { rested = { p = 5, at = T0, b = 8 } } }
    Lg.ApplyBonus(chars, 8)
    H.eq(chars.a.rested.b, 8); H.eq(chars.b.rested, nil)
    Lg.ApplyBonus(chars, 0)
    H.eq(chars.a.rested.b, nil); H.eq(chars.c.rested.b, nil)
end)

H.test("legacy: points and rewards gained since the last reading", function()
    local rec = Lg.Valid(austin())
    H.eq(Lg.Gains(nil, rec), nil, "first reading: nothing to tell")
    H.eq(Lg.Gains(6, rec), nil, "no change")
    H.eq(Lg.Gains(8, rec), nil, "fewer (a reset): nothing")
    local g = Lg.Gains(5, rec)
    H.eq(g.gained, 1); H.eq(#g.rewards, 0)
    rec.points = 26
    g = Lg.Gains(14, rec)
    H.eq(g.gained, 12); H.eq(#g.rewards, 2); H.eq(g.rewards[1].level, 15); H.eq(g.rewards[2].level, 25)
    H.eq(#Lg.Gains(15, rec).rewards, 1, "the reward at the old total was told already")
end)

H.test("rested with Well Rested: a higher cap, faster growth, shown in levels", function()
    H.eq(R.Cap(nil), 1500); H.eq(R.Cap(0), 1500); H.eq(R.Cap(8), 1620, "rank 2: 1.62 levels"); H.eq(R.Cap(20), 1800, "rank 5")
    local rec = R.Record(3240, 2000, T0, true, 8)
    H.eq(rec.p, 1620, "the game's 1.62 levels are kept"); H.eq(rec.b, 8)
    H.eq(R.Record(100, 2000, T0, true, 0).b, nil)
    H.eq(R.Valid({ p = 100, at = T0, b = "8" }).b, 8); H.eq(R.Valid({ p = 100, at = T0, b = -3 }).b, nil)
    local inn = { p = 100, at = T0, resting = true, b = 8 }
    H.eq(R.Estimate(inn, T0 + 8 * HOUR), 154, "8% faster: 54 thousandths in 8 hours, not 50")
    H.eq(R.Estimate(inn, T0 + 30 * 24 * HOUR), 1620, "up to 1.62 levels")
    H.eq(R.Estimate({ p = 100, at = T0, resting = true }, T0 + 30 * 24 * HOUR), 1500, "without it, 1.5")
    H.ok(not R.IsFull(1500, inn), "1.5 levels is not full with Well Rested")
    H.ok(R.IsFull(1620, inn)); H.ok(R.IsFull(1500, nil))
    local L2 = { REST_LEVELS = "Zzz %s", REST_FULL = "Zzz %s (full)" }
    H.eq(R.Text({ p = 1620, at = T0, b = 8 }, T0, false, L2), "Zzz 1.62 (full)")
    H.eq(R.Text({ p = 1500, at = T0, b = 8 }, T0, false, L2), "Zzz 1.50")
    H.eq(R.Text({ p = 1500, at = T0 }, T0, false, L2), "Zzz 1.5 (full)")
    H.eq(R.CapLevels(1500), "1.5"); H.eq(R.CapLevels(1620), "1.62"); H.eq(R.CapLevels(2000), "2"); H.eq(R.CapLevels(1800), "1.8")
    H.eq(R.FullAt({ p = 1500, at = T0, resting = true, b = 8 }) > T0, true, "not full yet at 1.5")
    H.eq(R.FullAt({ p = 1620, at = T0, b = 8 }), nil)
    -- A character fully rested at 1.5 before Well Rested was bought is told again later.
    local chars = { ["Ann-R"] = { rested = { p = 1500, at = T0, resting = true, b = 8 } } }
    H.eq(#R.NewlyFull(chars, "Me-R", T0 + 30 * HOUR), 1)
end)

H.test("legacy: shared in DATA only with Legacy shared, the rested bonus with levels", function()
    local c = { class = "HUNTER", race = "Orc", faction = "Horde", level = 18, lastSeen = T0, days = {}, levels = {}, sessions = {},
        rested = { p = 600, at = T0 - 30, resting = true, b = 8 }, legacy = austin() }
    local body = C.EncodeData("Hawk-Realm", c, { levels = true, legacy = true })
    local d = C.DecodeData(body)
    H.eq(d.rested.b, 8)
    H.eq(d.legacy.points, 6); H.eq(d.legacy.max, 65); H.eq(d.legacy.unspent, 0); H.eq(d.legacy.at, T0)
    H.eq(#d.legacy.nodes, 3); H.eq(d.legacy.nodes[1].name, "Well Rested"); H.eq(d.legacy.nodes[1].node, 10); H.eq(d.legacy.nodes[1].max, 5)
    H.eq(#d.legacy.rewards, 4); H.eq(d.legacy.rewards[1].name, "Holstered Replica Ironforge Air Rifle")
    H.eq(C.DecodeData(C.EncodeData("Hawk-Realm", c, { levels = true })).legacy, nil, "not sent without Legacy shared")
    H.ok(not C.EncodeData("Hawk-Realm", c, { levels = true }):find("~g", 1, true))
    -- Names with the separators survive.
    c.legacy.rewards[2].name = "A, B~C" -- the reward at 15, first once sorted
    H.eq(C.DecodeData(C.EncodeData("Hawk-Realm", c, { legacy = true })).legacy.rewards[1].name, "A, B~C")
    -- An older sender: thirteen fields, no Legacy records.
    H.eq(C.DecodeData("c,Hawk-Realm,HUNTER,Orc,Horde,18,500,ql,512,600,1,100,").rested.b, nil)
    H.eq(C.DecodeData("c,Hawk-Realm,HUNTER,Orc,Horde,18,500,ql,512,600,1,100,").legacy, nil)
    -- The Legacy share bit is last, so an older mask (13 trackers) has none.
    H.eq(ns.TrackerList.ORDER[#ns.TrackerList.ORDER].id, "legacy")
    H.ok(C.MaskToSet(string.rep("1", #ns.TrackerList.ORDER)).legacy)
    H.ok(not C.MaskToSet(string.rep("1", #ns.TrackerList.ORDER - 1)).legacy)
    -- Live updates send the Legacy records as one group.
    local groups = ns.Sync and ns.Sync.LiveGroups and ns.Sync.LiveGroups(C.EncodeData("Hawk-Realm", c, { legacy = true }))
    if groups then H.ok(groups.g and groups.g:find("gr,", 1, true) and groups.g:find("gn,", 1, true), "g, gn and gr together") end
end)

H.test("legacy: a friend's reading is merged, kept through live updates, gone when not shared", function()
    local f = ns.Merge.Friend({}, { id = "bn:Kim#1", kind = "bnet", name = "Kim", tag = "Kim#1", online = true })
    local c = { class = "HUNTER", race = "Orc", faction = "Horde", level = 18, lastSeen = T0, days = {}, levels = {}, sessions = {},
        legacy = austin(), flags = {} }
    ns.TrackerList.EnsureFlags(c)
    local shared = (C.SharedTrackers(c, false))
    H.ok(shared.legacy, "shared by default")
    ns.Merge.Data(f, C.DecodeData(C.EncodeData("Kim-R", c, shared)), "2027-01-15", "2026-10-15", T0)
    H.eq(f.characters["Kim-R"].legacy.points, 6)
    -- A live update that leaves Legacy out (unchanged) keeps it.
    local live = C.DecodeData(C.EncodeData("Kim-R", c, shared, "2027-01-15", true):gsub("~g[nr]?,[^~]*", ""))
    H.eq(live.legacy, nil)
    ns.Merge.Data(f, live, "2027-01-15", "2026-10-15", T0 + 60)
    H.eq(f.characters["Kim-R"].legacy.points, 6, "kept")
    -- An older reading does not replace a newer one.
    local old = austin(T0 - 600); old.points = 4
    c.legacy = old
    ns.Merge.Data(f, C.DecodeData(C.EncodeData("Kim-R", c, shared)), "2027-01-15", "2026-10-15", T0 + 120)
    H.eq(f.characters["Kim-R"].legacy.points, 6)
    c.flags.legacy.share = false
    ns.Merge.Data(f, C.DecodeData(C.EncodeData("Kim-R", c, (C.SharedTrackers(c, false)))), "2027-01-15", "2026-10-15", T0 + 180)
    H.eq(f.characters["Kim-R"].legacy, nil, "not shared any more: gone")
end)

H.test("legacy: the Legacy tab", function()
    local text = textOf(S.Legacy(Lg.Valid(austin()), L, DATE))
    H.ok(text:find("6 / 65", 1, true), text)
    H.ok(text:find("Next: Holstered Replica Ironforge Air Rifle | bar0.40 | 9 to go (at 15)", 1, true), text)
    H.ok(text:find("55 | Reins of the Spectral Bear | 49 to go", 1, true))
    H.ok(text:find("Adventure\nWell Rested | bar0.40 | 2 / 5", 1, true), text)
    H.ok(text:find("Progression\nGourmand | bar1.00 | 3 / 3", 1, true))
    H.ok(text:find("Professions\nNothing bought yet", 1, true))
    H.ok(text:find("6 spent, 0 to spend", 1, true))
    H.ok(text:find("Well Rested: rested XP builds 8% faster and fills up to 1.62 levels.", 1, true))
    H.ok(textOf(S.Legacy(nil, L, DATE)):find("No Legacy points read yet", 1, true))
    H.ok(textOf(S.Legacy(nil, L, DATE, { friend = true, shared = { legacy = true } })):find("2.2.0 or later", 1, true))
    H.ok(textOf(S.Legacy(Lg.Valid(austin()), L, DATE, { friend = true, shared = {} })):find("does not share", 1, true))
    local all = Lg.Valid(austin()); all.points = 60; all.max = 65
    H.ok(textOf(S.Legacy(all, L, DATE)):find("Every reward reached", 1, true))
    -- Retail has no Legacy tab.
    H.eq(S.TabsFor(S.TABS, "Retail")[#S.TabsFor(S.TABS, "Retail")], "bests")
    H.eq(S.TabsFor(S.TABS, "Forever")[#S.TABS], "legacy")
    H.eq(ns.TrackerList.Status(ns.TrackerList.byId.legacy, "Retail"), "unavailable")
    H.eq(ns.TrackerList.Status(ns.TrackerList.byId.legacy, "Forever"), "ready")
end)

-- The tracker in the mock game ------------------------------------------------------

local function boot(flavor, legacy, db)
    local retail = flavor == "Retail"
    local env = Mock.new({ interface = retail and 120105 or 16001, tocFlavor = flavor, now = T0,
        state = { legacy = legacy, xp = 100, xpMax = 2000, rested = 3000, resting = true } })
    env.FellowshipLedgerDB = db
    local ns_ = Mock.loadToc(H, env, retail and "FellowshipLedger_Mainline.toc" or "FellowshipLedger_Forever.toc")
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.fire(env, "PLAYER_ENTERING_WORLD", true, false)
    Mock.runTimers(env)
    return env, ns_
end

local function toasts(env)
    local n = 0
    for _, line in ipairs(env.__state.chat or {}) do if tostring(line):find("Legacy", 1, true) then n = n + 1 end end
    return n
end

H.test("legacy tracker: read at login like the game's window, Well Rested raises the rested cap", function()
    local env, ns_ = boot("Forever", austin())
    local c = ns_.Store.char
    H.ok(c.legacy, "read at login")
    H.eq(c.legacy.points, 6); H.eq(c.legacy.max, 65); H.eq(c.legacy.unspent, 0)
    H.eq(#c.legacy.nodes, 3, "only nodes bought"); H.eq(c.legacy.nodes[1].name, "Well Rested"); H.eq(c.legacy.nodes[1].node, 10)
    H.eq(#c.legacy.rewards, 4); H.eq(c.legacy.rewards[1].name, "Holstered Replica Ironforge Air Rifle")
    H.eq(c.rested.b, 8, "the account's bonus on the rested XP")
    H.eq(c.rested.p, 1500, "3000 of 2000 XP would be 1.5 levels; kept as read")
    -- Another character of mine gets the same bonus.
    H.eq(toasts(env), 0, "the first reading only learns")
    -- A point earned: a notice, and the new reading.
    env.__state.legacy.points = 7
    Mock.fire(env, "MAJOR_FACTION_RENOWN_LEVEL_CHANGED", 2802, 7, 6)
    Mock.runTimers(env)
    H.eq(c.legacy.points, 7)
    H.ok(Mock.chatContains(env, "Legacy point earned"), "notice")
    -- Another faction's renown: nothing read.
    env.__state.legacy.points = 15
    Mock.fire(env, "MAJOR_FACTION_RENOWN_LEVEL_CHANGED", 2600, 3, 2)
    Mock.runTimers(env)
    H.eq(c.legacy.points, 7)
    Mock.fire(env, "MAJOR_FACTION_RENOWN_LEVEL_CHANGED", 2802, 15, 7)
    Mock.runTimers(env)
    H.ok(Mock.chatContains(env, "Legacy reward unlocked"), "a reward")
end)

H.test("legacy tracker: notices can be turned off, and nothing on retail or before Legacy is unlocked", function()
    local env, ns_ = boot("Forever", austin())
    ns_.db.settings.legacyToasts = false
    env.__state.legacy.points = 7
    Mock.fire(env, "MAJOR_FACTION_RENOWN_LEVEL_CHANGED", 2802, 7, 6)
    Mock.runTimers(env)
    H.eq(ns_.Store.char.legacy.points, 7)
    H.ok(not Mock.chatContains(env, "Legacy point earned"))
    local _, none = boot("Forever", nil)
    H.eq(none.Store.char.legacy, nil, "renown 0: not unlocked")
    H.ok(not none.Compat.IsDisabled("legacy"))
    local _, retail = boot("Retail", austin())
    H.eq(retail.Store.char.legacy, nil, "retail: nothing read")
    for _, t in ipairs(retail.TrackerList.ORDER) do
        if t.id == "legacy" then H.eq(retail.TrackerList.Status(t, retail.Compat.flavor), "unavailable") end
    end
end)

H.test("legacy tracker: turned off, nothing is read", function()
    local env, ns_ = boot("Forever", nil)
    ns_.TrackerList.EnsureFlags(ns_.Store.char)
    ns_.Store.char.flags.legacy.track = false
    env.__state.legacy = austin()
    Mock.fire(env, "MAJOR_FACTION_RENOWN_LEVEL_CHANGED", 2802, 6, 5)
    Mock.runTimers(env)
    H.eq(ns_.Store.char.legacy, nil)
end)
