-- End-to-end tracking against the mock client: login, time, level-ups, quests,
-- gold, dungeons, kills, sessions across reloads, backup and restore, commands.
-- Proves the code paths and the bookkeeping; real-client behaviour is on Austin's checklist.
local H = ...
local Mock = dofile(H.ROOT .. "/tests/wowmock.lua")

local function boot(opts, db, backup)
    local env = Mock.new(opts)
    env.FellowshipLedgerDB = db
    env.FellowshipLedgerBackupDB = backup
    local ns = Mock.loadToc(H, env, "FellowshipLedger_Mainline.toc")
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.fire(env, "PLAYER_ENTERING_WORLD", true, false)
    Mock.runTimers(env)
    return env, ns
end

local RETAIL = { interface = 120105, tocFlavor = "Retail" }

local function reboot(env, opts, gap)
    Mock.fire(env, "PLAYER_LOGOUT")
    local o = {}
    for k, v in pairs(opts or RETAIL) do o[k] = v end
    o.now = env.__state.now + (gap or 5)
    return boot(o, env.FellowshipLedgerDB, env.FellowshipLedgerBackupDB)
end

local function char(env) return env.FellowshipLedgerDB.characters["Tester-TestRealm"] end
local function today(env) return char(env).days[os.date("%Y-%m-%d", env.__state.now)] or {} end

H.test("login creates the character, a session and starts tracking", function()
    local env, ns = boot(RETAIL)
    H.ok(not Mock.chatContains(env, "could not start"), table.concat(env.__state.chat, "\n"))
    local c = char(env)
    H.ok(c, "character record")
    H.eq(c.class, "MAGE")
    H.eq(c.level, 12)
    H.eq(#c.sessions, 1)
    H.eq(c.flags.levels.track, true)
    H.eq(c.flags.levels.share, true)
    H.eq(ns.Store.key, "Tester-TestRealm")
end)

H.test("moving keeps time active; a quiet stretch over 5 minutes is removed", function()
    local env = boot(RETAIL)
    env.__state.speed = 7
    Mock.advance(env, 600)
    env.__state.speed = 0
    Mock.advance(env, 1200)
    local d = today(env)
    H.eq(d.played, 1800)
    H.eq(d.active, 600, "the 20 quiet minutes are removed entirely")
    local s = char(env).sessions[1]
    H.eq(s.played, 1800)
    H.eq(s.active, 600)
end)

H.test("level up records active and total time with zone and toast", function()
    local env = boot(RETAIL)
    -- The ledger joined mid-level 12 (xp > 0): that level is partial. Play through 13 cleanly.
    Mock.fire(env, "PLAYER_LEVEL_UP", 13, 87)
    env.__state.level = 13
    env.__state.speed = 7
    Mock.advance(env, 623)
    env.__state.speed = 0
    env.__state.afk = true
    Mock.fire(env, "PLAYER_FLAGS_CHANGED", "player")
    Mock.advance(env, 219)
    Mock.fire(env, "PLAYER_LEVEL_UP", 14, 87)
    local c = char(env)
    H.ok(c.levels[13].partial, "first level seen mid-way is partial")
    local r = c.levels[14]
    H.eq(r.from, 13)
    H.eq(r.active, 623, "active stops when AFK starts")
    H.eq(r.total, 842)
    H.eq(r.zone, "Elwynn Forest")
    H.eq(r.partial, nil)
    H.ok(Mock.chatContains(env, "Level 14! - 13 -> 14: 10m 23s (total 14m 02s)"))
    H.eq(today(env).levels, 2)
    H.eq(c.sessions[1].levelEnd, 14)
    Mock.fire(env, "PLAYER_LEVEL_UP", 14, 87) -- duplicate event is ignored
    H.eq(today(env).levels, 2)
end)

H.test("XP gains are counted, including across a level wrap", function()
    local env = boot(RETAIL)
    env.__state.xp = 800
    Mock.fire(env, "PLAYER_XP_UPDATE", "player")
    env.__state.xp, env.__state.xpMax = 100, 2500
    Mock.fire(env, "PLAYER_XP_UPDATE", "player")
    Mock.fire(env, "PLAYER_XP_UPDATE", "target")
    H.eq(today(env).xp, 500 + 1300)
    -- How far through the level, for the ring (1.14.5, D-145): 100 of 2500.
    H.eq(char(env).xpp, 40)
end)

H.test("quest turn-ins are logged once with their title", function()
    local env = boot(RETAIL)
    Mock.fire(env, "QUEST_TURNED_IN", 54, 450, 75)
    Mock.fire(env, "QUEST_TURNED_IN", 54, 450, 75)
    local log = char(env).questLog
    H.eq(#log, 1)
    H.eq(log[1].title, "Report to Goldshire")
    H.eq(log[1].xp, 450)
    H.eq(today(env).quests, 1)
    Mock.fire(env, "QUEST_TURNED_IN", 99, 0, 0)
    H.eq(char(env).questLog[2].title, "Quest 99")
end)

H.test("gold is split by source, and late quest money is moved to quest", function()
    local env = boot(RETAIL)
    local st = env.__state
    Mock.fire(env, "MERCHANT_SHOW")
    st.money = st.money + 300
    Mock.fire(env, "PLAYER_MONEY")
    Mock.fire(env, "MERCHANT_CLOSED")
    Mock.fire(env, "LOOT_READY", true)
    st.money = st.money + 50
    Mock.fire(env, "PLAYER_MONEY")
    Mock.fire(env, "LOOT_CLOSED")
    st.now = st.now + 10
    st.money = st.money + 75 -- money arrives before the turn-in event
    Mock.fire(env, "PLAYER_MONEY")
    Mock.fire(env, "QUEST_TURNED_IN", 54, 0, 75)
    st.money = st.money - 20
    Mock.fire(env, "PLAYER_MONEY")
    local d = today(env)
    H.eq(d.money_vendor, 300)
    H.eq(d.money_loot, 50)
    H.eq(d.money_quest, 75)
    H.eq(d.money_other, -20)
    H.eq(d.moneyNet, 405)
    H.eq(d.moneyIn, 425)
    H.eq(d.moneyOut, 20)
end)

H.test("Track off stops collection for that tracker only", function()
    local env = boot(RETAIL)
    char(env).flags.quests.track = false
    Mock.fire(env, "QUEST_TURNED_IN", 54, 0, 0)
    H.eq(#char(env).questLog, 0)
    H.eq(today(env).quests, nil)
    Mock.fire(env, "PLAYER_LEVEL_UP", 13)
    H.eq(today(env).levels, 1)
end)

H.test("reload continues the session; 30+ minutes offline starts a new one", function()
    local env = boot(RETAIL)
    Mock.advance(env, 120)
    env = reboot(env, RETAIL, 10)
    H.eq(#char(env).sessions, 1)
    env = reboot(env, RETAIL, 1801 + 60)
    H.eq(#char(env).sessions, 2)
    H.eq(char(env).sessions[2].id, 2)
end)

H.test("logout writes a per-character backup; a wiped ledger offers restore", function()
    local env, ns = boot(RETAIL)
    Mock.fire(env, "QUEST_TURNED_IN", 54, 0, 0)
    Mock.fire(env, "PLAYER_LOGOUT")
    local backup = env.FellowshipLedgerBackupDB
    H.eq(backup.key, "Tester-TestRealm")
    H.ok(backup.character.questLog[1], "backup holds the quest log")
    H.ok(backup.persistProbe and backup.persistProbe.loads >= 1, "persistence probe kept")

    local wiped = { schemaVersion = 1, settings = {}, characters = {}, friends = {}, blocklist = {}, dev = {} }
    local env2, ns2 = boot(RETAIL, wiped, backup)
    H.eq(ns2.Store.backupState, "missing")
    H.ok(Mock.chatContains(env2, "looks empty, but a backup from"))
    H.ok(env2.FellowshipLedgerDialog and env2.FellowshipLedgerDialog:IsShown(), "restore dialog shown")
    ns2.Store.Restore()
    H.eq(#char(env2).questLog, 1)
    H.ok(Mock.chatContains(env2, "Backup restored"))
end)

H.test("dungeon: entered, bosses, last boss completes, party class and role only", function()
    local env, ns = boot(RETAIL)
    local st = env.__state
    st.units.party1 = { class = "PRIEST", role = "HEALER", level = 20 }
    st.units.party2 = { class = "WARRIOR", role = "TANK", level = 21 }
    st.ejInstance = 63
    st.ejBosses = { { name = "Rhahk'Zor", id = 1 }, { name = "Captain Cookie", id = 9 } }
    st.instance = { "The Deadmines", "party", 1, "Normal", 5, 0, false, 36 }
    Mock.fire(env, "PLAYER_ENTERING_WORLD", false, false)
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
    H.eq(today(env).dungeonsEntered, nil, "not counted until 5 minutes or a boss kill")
    local run = char(env).currentRun
    H.eq(run.lastBossID, 9)
    H.eq(run.party[1].class, "PRIEST")
    H.eq(run.party[1].role, "HEALER")
    H.eq(run.party[1].name, nil)
    Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    H.eq(today(env).dungeonsEntered, 1, "a boss kill makes it a run")
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
    H.eq(today(env).dungeonsEntered, 1, "re-check in the same instance does not count twice")
    H.ok(not run.completed)
    Mock.fire(env, "PLAYER_DEAD")
    H.eq(run.bosses[1].fight, nil, "no pull seen, no fight length")
    Mock.advance(env, 600)
    Mock.fire(env, "ENCOUNTER_START", 9, "Captain Cookie", 1, 5)
    Mock.advance(env, 30)
    Mock.fire(env, "ENCOUNTER_END", 9, "Captain Cookie", 1, 5, 0) -- wipe: not a kill
    H.ok(not run.completed)
    Mock.advance(env, 120)
    Mock.fire(env, "ENCOUNTER_START", 9, "Captain Cookie", 1, 5)
    Mock.advance(env, 75)
    Mock.fire(env, "ENCOUNTER_END", 9, "Captain Cookie", 1, 5, 1)
    H.ok(run.completed)
    H.eq(run.bosses[2].fight, 75, "fight length from the last pull to the kill (D-104)")
    H.eq(run.pull, nil)
    H.eq(run.completedBy, "lastBoss")
    st.instance = { "Westfall", "none", 0, "", 5, 0, false, 0 }
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
    H.ok(char(env).currentRun, "completed, but leaving only pauses it (D-112)")
    Mock.advance(env, 1801)
    ns.Trackers.byId.dungeons:OnTick()
    local done = char(env).dungeons[1]
    H.eq(done.name, "The Deadmines")
    H.eq(done.deaths, 1)
    H.eq(#done.bosses, 2)
    H.ok(done.duration >= 600)
    H.eq(today(env).dungeonsCompleted, 1)
    H.eq(today(env).deaths, 1)
    H.eq(char(env).currentRun, nil)
end)

H.test("dungeon: in and straight out is not a run; 5 minutes is; old blips are cleaned", function()
    local env, ns = boot(RETAIL)
    local st = env.__state
    local outside = { "Tirisfal Glades", "none", 0, "", 5, 0, false, 0 }
    st.instance = { "Ruins of Lordaeron", "party", 1, "Normal", 5, 0, false, 2999 }
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
    Mock.advance(env, 30)
    st.instance = outside
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
    H.eq(#(char(env).dungeons or {}), 0, "walked in and out: no run saved")
    H.eq(today(env).dungeonsEntered, nil, "and nothing counted")
    -- In for 6 minutes, no boss: counts once it passes 5 minutes, and is saved.
    st.instance = { "Ruins of Lordaeron", "party", 1, "Normal", 5, 0, false, 2999 }
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
    for _ = 1, 12 do
        Mock.advance(env, 30)
        ns.Trackers.byId.dungeons:OnTick()
    end
    H.eq(today(env).dungeonsEntered, 1, "counted after 5 minutes")
    st.instance = outside
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
    H.eq(#(char(env).dungeons or {}), 0, "left but not completed: paused, not saved yet (D-110)")
    Mock.advance(env, 1801)
    ns.Trackers.byId.dungeons:OnTick()
    H.eq(#char(env).dungeons, 1, "saved once the time to come back has passed")
    H.eq(char(env).currentRun, nil)
    -- Saved data from before the rule: a 1-second run is dropped once, and uncounted.
    local c = char(env)
    local D = ns.Trackers.byId.dungeons
    local day = ns.Days.Key(env.time(), env.date)
    c.dungeonBlipsDropped = nil
    table.insert(c.dungeons, 1, { name = "Ruins of Lordaeron", entered = env.time() - 60, duration = 1, bosses = {} })
    c.days[day].dungeonsEntered = 2
    H.eq(D.DropBlips(c), 1)
    H.eq(#c.dungeons, 1, "the real run stays")
    H.eq(c.days[day].dungeonsEntered, 1)
    H.eq(D.DropBlips(c), 0, "only once")
end)

local DEADMINES = { "The Deadmines", "party", 1, "Normal", 5, 0, false, 36 }
local WESTFALL = { "Westfall", "none", 0, "", 5, 0, false, 0 }
local function deadmines(env)
    local st = env.__state
    st.ejInstance = 63
    st.ejBosses = { { name = "Rhahk'Zor", id = 1 }, { name = "Sneed", id = 5 }, { name = "Captain Cookie", id = 9 } }
    st.instance = DEADMINES
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
end
local function waitOut(env, ns)
    Mock.advance(env, 1801)
    ns.Trackers.byId.dungeons:OnTick()
end
local function go(env, where, secs)
    if secs then Mock.advance(env, secs) end
    env.__state.instance = where
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
end

H.test("dungeon: dying, releasing outside and running back is one run (D-110)", function()
    local env, ns = boot(RETAIL)
    local enteredAt = env.time()
    deadmines(env)
    Mock.advance(env, 400)
    Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    Mock.fire(env, "PLAYER_DEAD")
    go(env, WESTFALL, 20)                      -- released: the graveyard is outside
    H.ok(char(env).currentRun, "still open while outside")
    H.eq(#(char(env).dungeons or {}), 0)
    go(env, DEADMINES, 240)                     -- ran back in
    Mock.advance(env, 600)
    Mock.fire(env, "ENCOUNTER_END", 5, "Sneed", 1, 5, 1)
    Mock.fire(env, "PLAYER_DEAD")
    go(env, WESTFALL, 10)
    Mock.fire(env, "PLAYER_DEAD")               -- died again on the way back: not in the dungeon
    go(env, DEADMINES, 200)
    Mock.advance(env, 500)
    Mock.fire(env, "ENCOUNTER_END", 9, "Captain Cookie", 1, 5, 1)
    go(env, WESTFALL, 60)
    waitOut(env, ns)
    local runs = char(env).dungeons
    H.eq(#runs, 1, "one run")
    H.eq(#runs[1].bosses, 3)
    H.eq(runs[1].deaths, 2)
    H.ok(runs[1].completed)
    H.eq(runs[1].entered, enteredAt)
    H.eq(runs[1].outside, nil, "no working fields saved")
    H.eq(runs[1].backAt, nil)
    H.eq(today(env).dungeonsEntered, 1)
    H.eq(today(env).dungeonsCompleted, 1)
    H.eq(char(env).currentRun, nil)
end)

H.test("dungeon: back after more than 30 minutes, or into another dungeon, is a new run", function()
    local env, ns = boot(RETAIL)
    deadmines(env)
    Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    go(env, WESTFALL, 60)
    go(env, DEADMINES, 1900)
    H.eq(#char(env).dungeons, 1, "the first run closed")
    Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    go(env, WESTFALL, 60)
    go(env, { "Shadowfang Keep", "party", 1, "Normal", 5, 0, false, 33 }, 60)
    H.eq(#char(env).dungeons, 2, "entering another dungeon closes the paused one")
    H.eq(char(env).currentRun.name, "Shadowfang Keep")
    H.eq(today(env).dungeonsEntered, 2)
    -- A paused run with nobody coming back closes on the minute tick.
    go(env, WESTFALL, 400)
    Mock.advance(env, 1801)
    ns.Trackers.byId.dungeons:OnTick()
    H.eq(#char(env).dungeons, 3)
end)

H.test("dungeon: a boss killed again after coming back means a reset: two runs", function()
    local env = boot(RETAIL)
    deadmines(env)
    Mock.advance(env, 300)
    Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    Mock.fire(env, "ENCOUNTER_END", 5, "Sneed", 1, 5, 1)
    go(env, WESTFALL, 100)
    local back = env.time() + 120
    go(env, DEADMINES, 120)
    Mock.advance(env, 300)
    Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    local runs = char(env).dungeons
    H.eq(#runs, 1, "the first run closed")
    H.eq(#runs[1].bosses, 2)
    H.eq(runs[1].duration, 400, "ended when we last left")
    local cur = char(env).currentRun
    H.eq(cur.entered, back, "the new run began when we came back")
    H.eq(#cur.bosses, 1)
    H.eq(cur.bosses[1].name, "Rhahk'Zor")
    H.eq(today(env).dungeonsEntered, 2)
end)

H.test("dungeon: a reset by you or the leader ends the paused run (D-111)", function()
    local env, ns = boot(RETAIL)
    local D = ns.Trackers.byId.dungeons
    H.eq(D.ResetName("The Deadmines has been reset.", "%s has been reset."), "The Deadmines")
    H.eq(D.ResetName("Hamlet has come online.", "%s has been reset."), nil)
    H.eq(D.ResetName("The Deadmines has been reset", "%s has been reset."), nil, "exact text only")
    H.eq(D.ResetName("x", nil), nil)
    deadmines(env)
    Mock.advance(env, 400)
    Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    go(env, WESTFALL, 60)
    Mock.fire(env, "CHAT_MSG_SYSTEM", "Hamlet has come online.")
    Mock.fire(env, "CHAT_MSG_SYSTEM", "Shadowfang Keep has been reset.")
    H.ok(char(env).currentRun, "other lines and other dungeons change nothing")
    Mock.fire(env, "CHAT_MSG_SYSTEM", "The Deadmines has been reset.")
    H.eq(char(env).currentRun, nil, "the leader's reset closes the paused run")
    H.eq(#char(env).dungeons, 1)
    H.eq(char(env).dungeons[1].wasReset, nil, "no working fields saved")
    go(env, DEADMINES, 60)
    Mock.advance(env, 300)
    Mock.fire(env, "ENCOUNTER_END", 5, "Sneed", 1, 5, 1)
    H.eq(#char(env).dungeons, 1)
    H.eq(#char(env).currentRun.bosses, 1, "back in after a reset: a new run, even before a repeated boss")
    H.eq(today(env).dungeonsEntered, 2)
end)

local function guid(map, zone, npc) return string.format("Creature-0-6825-%d-%d-%d-0000ABCDEF", map, zone, npc or 1000) end

H.test("dungeon copy: read from a creature GUID, this dungeon's map only (D-112)", function()
    local _, ns = boot(RETAIL)
    local D = ns.Trackers.byId.dungeons
    H.eq(D.CopyOf("Creature-0-6825-36-2148-644-0000ABCDEF", 36), "6825-2148")
    H.eq(D.CopyOf("Vehicle-0-6825-36-2148-644-0000ABCDEF", 36), "6825-2148")
    H.eq(D.CopyOf("Creature-0-6825-0-2-1501-879D7EE3DD", 36), nil, "a creature outside, on another map")
    H.eq(D.CopyOf("Player-6921-00217B17", 36), nil)
    H.eq(D.CopyOf("Pet-0-6825-36-2148-644-0100ABCDEF", 36), nil)
    H.eq(D.CopyOf(nil, 36), nil)
end)

H.test("dungeon: out and back in after the final boss, same copy, is one run (D-112)", function()
    local env, ns = boot(RETAIL)
    deadmines(env)
    Mock.fire(env, "PARTY_KILL", "Player-1", guid(36, 2148))
    Mock.advance(env, 600)
    Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    Mock.fire(env, "ENCOUNTER_END", 5, "Sneed", 1, 5, 1)
    Mock.advance(env, 600)
    Mock.fire(env, "ENCOUNTER_END", 9, "Captain Cookie", 1, 5, 1)
    H.ok(char(env).currentRun.completed)
    go(env, WESTFALL, 30)
    go(env, DEADMINES, 360)                     -- 6 minutes out, then back in
    env.__state.guid.target = guid(36, 2148)
    Mock.fire(env, "PLAYER_TARGET_CHANGED")
    Mock.advance(env, 60)
    go(env, WESTFALL, 0)
    waitOut(env, ns)
    H.eq(#char(env).dungeons, 1, "one run")
    H.eq(today(env).dungeonsEntered, 1)
    H.eq(char(env).dungeons[1].copy, nil, "the copy is not saved")
end)

H.test("dungeon: back in to a new copy (a reset by anyone, or another leader) is a new run", function()
    local env = boot(RETAIL)
    deadmines(env)
    Mock.fire(env, "PARTY_KILL", "Player-1", guid(36, 2148))
    Mock.advance(env, 600)
    Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    Mock.advance(env, 600)
    Mock.fire(env, "ENCOUNTER_END", 9, "Captain Cookie", 1, 5, 1)
    go(env, WESTFALL, 30)
    local back = env.time() + 120
    go(env, DEADMINES, 120)                     -- no reset line reached us
    Mock.advance(env, 20)
    Mock.fire(env, "PARTY_KILL", "Player-1", guid(36, 3301))
    local runs = char(env).dungeons
    H.eq(#runs, 1, "the first run closed")
    H.ok(runs[1].completed)
    H.eq(runs[1].duration, 1230, "ended when we last left")
    local cur = char(env).currentRun
    H.eq(cur.entered, back, "the new run began when we came back")
    H.eq(cur.copy, "6825-3301")
    Mock.fire(env, "PARTY_KILL", "Player-1", guid(36, 3301))
    H.eq(#char(env).dungeons, 1, "the same new copy changes nothing")
    Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    H.eq(#char(env).dungeons, 1, "no second split on the boss")
    H.eq(#char(env).currentRun.bosses, 1)
    H.eq(today(env).dungeonsEntered, 2)
end)

H.test("friend runs: a piece inside another run of the same dungeon is dropped", function()
    local _, ns = boot(RETAIL)
    local list = {
        { name = "Wailing Caverns", entered = 1000, duration = 4842 },
        { name = "Wailing Caverns", entered = 3580, duration = 2260 },  -- a joined-away piece
        { name = "Ragefire Chasm", entered = 4000, duration = 600 },    -- another dungeon: kept
        { name = "Wailing Caverns", entered = 7000, duration = 2000 },
    }
    H.eq(ns.Merge.DropInside(list), 1)
    H.eq(#list, 3)
    H.eq(list[2].name, "Ragefire Chasm")
    H.eq(list[3].entered, 7000)
end)

H.test("dungeon: runs split by a death before 1.7.1 are joined once at login", function()
    local T0 = os.time({ year = 2026, month = 11, day = 7, hour = 18 })
    local db = { characters = { ["Alt-Elsewhere"] = { name = "Alt", realm = "Elsewhere",
        days = { ["2026-11-07"] = { dungeonsEntered = 4, dungeonsCompleted = 1 } }, sessions = {}, levels = {},
        dungeonBlipsDropped = true, dungeons = {
            { name = "The Deadmines", instanceID = 36, entered = T0, left = T0 + 900, duration = 900, deaths = 1,
              bosses = { { id = 1, name = "Rhahk'Zor", at = T0 + 400 } }, party = { { class = "PRIEST" } } },
            { name = "The Deadmines", instanceID = 36, entered = T0 + 1100, left = T0 + 2500, duration = 1400, deaths = 0,
              completed = true, completedBy = "lastBoss", completedAt = T0 + 2400,
              bosses = { { id = 5, name = "Sneed", at = T0 + 1500 }, { id = 9, name = "Captain Cookie", at = T0 + 2400 } },
              party = { { class = "PRIEST" }, { class = "MAGE" } } },
            -- A reset: Rhahk'Zor again, so a real second run
            { name = "The Deadmines", instanceID = 36, entered = T0 + 2700, left = T0 + 4000, duration = 1300, deaths = 0,
              bosses = { { id = 1, name = "Rhahk'Zor", at = T0 + 3000 } } },
            -- Over 30 minutes later: separate
            { name = "The Deadmines", instanceID = 36, entered = T0 + 6000, left = T0 + 7000, duration = 1000, deaths = 0,
              bosses = { { id = 5, name = "Sneed", at = T0 + 6500 } } },
        } } } }
    local env = boot(RETAIL, db)
    local alt = env.FellowshipLedgerDB.characters["Alt-Elsewhere"]
    H.eq(#alt.dungeons, 3)
    local a = alt.dungeons[1]
    H.eq(#a.bosses, 3)
    H.eq(a.deaths, 1)
    H.ok(a.completed)
    H.eq(a.completedAt, T0 + 2400)
    H.eq(a.duration, 2500)
    H.eq(#a.party, 2)
    H.eq(alt.days["2026-11-07"].dungeonsEntered, 3)
    H.ok(alt.dungeonSplitsMerged)
    H.eq(env.FellowshipLedgerDB.characters["Alt-Elsewhere"].dungeons[2].entered, T0 + 2700)
end)

H.test("dungeon: pass 2 joins going back in after the final boss, even after pass 1 ran", function()
    local T0 = os.time({ year = 2026, month = 11, day = 8, hour = 1, min = 12 })
    local db = { characters = { ["Alt-Elsewhere"] = { name = "Alt", realm = "Elsewhere",
        days = { ["2026-11-08"] = { dungeonsEntered = 2, dungeonsCompleted = 1 } }, sessions = {}, levels = {},
        dungeonBlipsDropped = true, dungeonSplitsMerged = true, dungeons = {
            { name = "Ruins of Lordaeron", entered = T0, left = T0 + 1652, duration = 1652, deaths = 0, completed = true,
              completedAt = T0 + 1600, partyFrozen = true, party = { { class = "PRIEST" }, { class = "MAGE" } },
              bosses = { { id = 1, at = T0 + 300 }, { id = 2, at = T0 + 900 }, { id = 3, at = T0 + 1600 } } },
            { name = "Ruins of Lordaeron", entered = T0 + 1920, left = T0 + 2100, duration = 180, deaths = 0,
              party = { { class = "HUNTER" } }, bosses = { { id = 7, at = T0 + 2000 } } },
        } } } }
    local env = boot(RETAIL, db)
    local alt = env.FellowshipLedgerDB.characters["Alt-Elsewhere"]
    H.eq(#alt.dungeons, 1, "the 3-minute piece after the clear is joined")
    H.ok(alt.dungeons[1].completed)
    H.eq(alt.dungeons[1].completedAt, T0 + 1600, "the clear time is unchanged")
    H.eq(alt.dungeons[1].party[1].class, "PRIEST", "the frozen group stays")
    H.eq(alt.days["2026-11-08"].dungeonsEntered, 1)
    H.eq(alt.dungeonSplitsMerged, 4)
end)

H.test("dungeon blips are cleaned on every character at login, not only the one playing", function()
    local T0 = os.time({ year = 2026, month = 11, day = 6, hour = 0, min = 20 })
    local db = { characters = { ["Alt-Elsewhere"] = { name = "Alt", realm = "Elsewhere", days = { ["2026-11-06"] = { dungeonsEntered = 2 } },
        sessions = {}, levels = {}, dungeons = {
            { name = "Ruins of Lordaeron", entered = T0, duration = 1, bosses = {} },
            { name = "Ruins of Lordaeron", entered = T0 + 36000, duration = 2675, completed = true, bosses = { { name = "Rath'mael" } } },
        } } } }
    local env = boot(RETAIL, db)
    local alt = env.FellowshipLedgerDB.characters["Alt-Elsewhere"]
    H.eq(#alt.dungeons, 1, "the 1-second run on a character not logged in is gone")
    H.eq(alt.dungeons[1].duration, 2675)
    H.eq(alt.days["2026-11-06"].dungeonsEntered, 1)
    H.ok(alt.dungeonBlipsDropped)
end)

H.test("dungeon group: someone who joins after the final boss never takes a member's place", function()
    -- Austin, 2026-11-15: a mage left after the run and Zeryssa (a mage who shares her
    -- name) was invited; her name went onto the run in the other mage's place.
    local env, ns = boot(RETAIL)
    local st = env.__state
    st.units.party1 = { class = "WARRIOR", role = "TANK", level = 27, name = "Cain" }
    st.units.party2 = { class = "MAGE", role = "DAMAGER", level = 31, name = "Othermage" }
    st.units.party3 = { class = "PRIEST", role = "HEALER", level = 28, name = "Healer" }
    st.units.player = st.units.player or {}
    st.units.player.role = "DAMAGER" -- your own role is saved with the run (Austin, 2026-11-15)
    st.ejInstance = 63
    st.ejBosses = { { name = "Rhahk'Zor", id = 1 }, { name = "Captain Cookie", id = 9 } }
    st.instance = { "The Deadmines", "party", 1, "Normal", 5, 0, false, 36 }
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
    local run = char(env).currentRun
    Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    Mock.advance(env, 600)
    Mock.fire(env, "ENCOUNTER_END", 9, "Captain Cookie", 1, 5, 1)
    H.ok(run.completed)
    H.eq(run.party[2].name, nil, "the mage shares no name")
    H.eq(run.role, "DAMAGER", "your role is saved")
    -- The mage leaves; Zeryssa (a mage who shares her name) joins.
    ns.Sync.optedIn.Zeryssa = true
    st.units.party2 = { class = "MAGE", role = "DAMAGER", level = 31, name = "Zeryssa" }
    Mock.fire(env, "GROUP_ROSTER_UPDATE")
    H.eq(run.party[2].name, nil, "Zeryssa was not in the run")
    H.eq(run.members and run.members["Zeryssa"], nil, "nor among its members")
    -- The healer, who was in the run, shares a name late: that still fills in.
    ns.Sync.optedIn.Healer = true
    Mock.fire(env, "GROUP_ROSTER_UPDATE")
    H.eq(run.party[3].name, "Healer", "a late opt-in from someone in the run")
end)

H.test("dungeon group: joins count, leaving after a boss does not shrink it, frozen at the final boss", function()
    local env, ns = boot(RETAIL)
    local st = env.__state
    st.units.party1 = { class = "PRIEST", role = "HEALER", level = 20 }
    st.ejInstance = 63
    st.ejBosses = { { name = "Rhahk'Zor", id = 1 }, { name = "Captain Cookie", id = 9 } }
    st.instance = { "The Deadmines", "party", 1, "Normal", 5, 0, false, 36 }
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
    local run = char(env).currentRun
    H.eq(#run.party, 1)
    st.units.party2 = { class = "WARRIOR", role = "TANK", level = 21 }
    Mock.fire(env, "GROUP_ROSTER_UPDATE")
    H.eq(#run.party, 2, "a late arrival joins the run's group")
    Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    st.units.party2 = nil
    Mock.fire(env, "GROUP_ROSTER_UPDATE")
    H.eq(#run.party, 2, "leaving after a boss does not shrink it")
    st.units.party2 = { class = "MAGE", role = "DAMAGER", level = 20 }
    st.units.party3 = { class = "ROGUE", role = "DAMAGER", level = 20 }
    Mock.fire(env, "GROUP_ROSTER_UPDATE")
    H.eq(#run.party, 3, "joins still count")
    Mock.advance(env, 600)
    Mock.fire(env, "ENCOUNTER_END", 9, "Captain Cookie", 1, 5, 1)
    H.ok(run.completed)
    H.eq(#run.party, 3, "the group at the final boss")
    st.units.party1, st.units.party2, st.units.party3 = nil, nil, nil
    Mock.fire(env, "GROUP_ROSTER_UPDATE")
    st.units.party1 = { class = "HUNTER", role = "DAMAGER", level = 30 }
    Mock.fire(env, "GROUP_ROSTER_UPDATE")
    H.eq(#run.party, 3, "frozen after the final boss: the group breaking up or a new one changes nothing")
    H.eq(run.party[1].class, "PRIEST")
    st.instance = { "Westfall", "none", 0, "", 5, 0, false, 0 }
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
    Mock.advance(env, 1801)
    ns.Trackers.byId.dungeons:OnTick()
    H.eq(#char(env).dungeons[1].party, 3, "saved with that group")
end)

H.test("deaths: killer level from the target, or a recent target if it was cleared", function()
    local env = boot(RETAIL)
    local st = env.__state
    st.recaps = { [1] = { { timestamp = 5, sourceName = "Gnoll Brute", spellName = "Melee", amount = 40 } } }
    st.units.target = { name = "Gnoll Brute", level = 14 }
    Mock.fire(env, "PLAYER_DEAD")
    Mock.advance(env, 2)
    local log = char(env).deathLog
    H.eq(log[#log].killer, "Gnoll Brute")
    H.eq(log[#log].killerLevel, 14, "target at death")

    -- Targeted earlier, but the game cleared the target as you died.
    st.units.target = { name = "Elite Ogre", level = 16 }
    Mock.fire(env, "PLAYER_TARGET_CHANGED")
    st.units.target = nil
    st.recaps[2] = { { timestamp = 9, sourceName = "Elite Ogre", spellName = "Smash", amount = 90 } }
    Mock.advance(env, 30)
    Mock.fire(env, "PLAYER_DEAD")
    Mock.advance(env, 2)
    H.eq(log[#log].killer, "Elite Ogre")
    H.eq(log[#log].killerLevel, 16, "recent target")

    -- Someone never targeted: no level.
    st.recaps[3] = { { timestamp = 3, sourceName = "Hidden Rogue", spellName = "Stab", amount = 70 } }
    Mock.advance(env, 30)
    Mock.fire(env, "PLAYER_DEAD")
    Mock.advance(env, 2)
    H.eq(log[#log].killer, "Hidden Rogue")
    H.eq(log[#log].killerLevel, nil)
end)

H.test("flight paths: discovery message counts once, before or after the map, even on a first visit", function()
    local env = boot(RETAIL)
    local st = env.__state
    local function fps() return char(env).flightPaths end
    -- First visit ever, message first: the node you stand at is new, the rest a baseline.
    st.taxiNodes = { { nodeID = 1, name = "Sentinel Hill", state = 0 }, { nodeID = 2, name = "Stormwind", state = 1 },
        { nodeID = 3, name = "Far Away", state = 2 } }
    Mock.fire(env, "UI_INFO_MESSAGE", 300, "New flight path discovered!")
    Mock.fire(env, "TAXIMAP_OPENED")
    H.eq(today(env).flightPaths, 1)
    H.eq(fps()["1"].baseline, nil); H.eq(fps()["2"].baseline, true); H.eq(fps()["3"], nil)

    -- Map first, then the message: still one.
    Mock.advance(env, 60)
    st.taxiNodes = { { nodeID = 4, name = "Lakeshire", state = 0 }, { nodeID = 1, name = "Sentinel Hill", state = 1 } }
    Mock.fire(env, "TAXIMAP_OPENED")
    Mock.fire(env, "UI_INFO_MESSAGE", 300, "New flight path discovered!")
    H.eq(today(env).flightPaths, 2)

    -- No message (missed): the map alone counts it; reopening counts nothing.
    Mock.advance(env, 60)
    st.taxiNodes = { { nodeID = 5, name = "Darkshire", state = 0 } }
    Mock.fire(env, "TAXIMAP_OPENED")
    Mock.fire(env, "TAXIMAP_OPENED")
    H.eq(today(env).flightPaths, 3)
end)

H.test("flight paths: a first map visit without the message is only a baseline", function()
    local env = boot(RETAIL)
    env.__state.taxiNodes = { { nodeID = 1, name = "Sentinel Hill", state = 0 } }
    Mock.fire(env, "TAXIMAP_OPENED")
    H.eq(today(env).flightPaths, nil)
    H.eq(char(env).flightPaths["1"].baseline, true)
end)

H.test("dungeons: no journal by map, found by name; last boss completes the run", function()
    local env = boot(RETAIL)
    local st = env.__state
    st.ejInstance = nil -- the map lookup gives nothing (Forever, 2026-11-05)
    st.ejList = { { id = 226, name = "Ragefire Chasm" } }
    st.ejBosses = { { name = "Oggleflint", id = 2732 }, { name = "Bazzalan", id = 2735 } }
    st.instance = { "Ragefire Chasm", "party", 1, "Normal", 5, 0, false, 389 }
    Mock.fire(env, "PLAYER_ENTERING_WORLD", false, false)
    local run = char(env).currentRun
    H.eq(run.lastBossID, 2735); H.eq(run.lookup, "name")
    Mock.fire(env, "ENCOUNTER_END", 2732, "Oggleflint", 1, 5, 1)
    H.ok(not run.completed)
    Mock.fire(env, "ENCOUNTER_END", 2735, "Bazzalan", 1, 5, 1)
    H.ok(run.completed); H.eq(run.completedBy, "lastBoss")
    H.eq(today(env).dungeonsCompleted, 1)
end)

H.test("dungeons: the boss list is retried during the run when it was not known on entry", function()
    local env = boot(RETAIL)
    local st = env.__state
    st.instance = { "Ragefire Chasm", "party", 1, "Normal", 5, 0, false, 389 }
    Mock.fire(env, "PLAYER_ENTERING_WORLD", false, false)
    local run = char(env).currentRun
    H.eq(run.lastBossID, nil, "nothing known yet")
    st.ejList = { { id = 226, name = "Ragefire Chasm" } }
    st.ejBosses = { { name = "Oggleflint", id = 2732 }, { name = "Bazzalan", id = 2735 } }
    Mock.advance(env, 31)
    H.eq(run.lastBossID, 2735, "found on a later tick")
end)

H.test("dungeons: loose journal name, and a last boss known only by name", function()
    local env = boot(RETAIL)
    local st = env.__state
    st.ejList = { { id = 226, name = "Ragefire Chasm (Orgrimmar)" } }
    st.ejBosses = { { name = "Oggleflint" }, { name = "Bazzalan" } } -- no encounter IDs from the journal
    st.instance = { "Ragefire Chasm", "party", 1, "Normal", 5, 0, false, 389 }
    Mock.fire(env, "PLAYER_ENTERING_WORLD", false, false)
    local run = char(env).currentRun
    H.eq(run.lastBossID, nil); H.eq(run.lastBossName, "Bazzalan")
    Mock.fire(env, "ENCOUNTER_END", 2735, "Bazzalan", 1, 5, 1)
    H.ok(run.completed, "completed by the boss's name")
end)

H.test("dungeons: empty journal (WoW Forever), the final-boss list completes the run", function()
    local env = boot(RETAIL)
    local st = env.__state
    st.instance = { "Ragefire Chasm", "party", 1, "Normal", 5, 0, false, 389 }
    Mock.fire(env, "PLAYER_ENTERING_WORLD", false, false)
    local run = char(env).currentRun
    H.eq(run.lastBossID, nil); H.eq(run.lastBossName, nil)
    Mock.fire(env, "ENCOUNTER_END", 2732, "Oggleflint", 1, 5, 1)
    H.ok(not run.completed)
    Mock.fire(env, "ENCOUNTER_END", 2735, "Bazzalan", 1, 5, 1)
    H.ok(run.completed, "Bazzalan is Ragefire Chasm's final boss")
    H.eq(today(env).dungeonsCompleted, 1)
end)

H.test("dungeons: a run an earlier repair already tried is completed from the list", function()
    local env = boot(RETAIL)
    local st = env.__state
    local c = char(env)
    local killAt = st.now - 600
    c.dungeons[#c.dungeons + 1] = { name = "Ragefire Chasm", instanceID = 389, entered = killAt - 2000, repairTried = 2, party = {},
        bosses = { { id = 2732, name = "Oggleflint", at = killAt - 900 }, { id = 2735, name = "Bazzalan", at = killAt } } }
    env = reboot(env)
    local run = char(env).dungeons[#char(env).dungeons]
    H.ok(run.completed); H.eq(run.repairTried, 3)
    H.eq(char(env).days[os.date("%Y-%m-%d", killAt)].dungeonsCompleted, 1)
end)

H.test("dungeons: a saved run without a boss list is repaired at login", function()
    local env = boot(RETAIL)
    local st = env.__state
    local c = char(env)
    local killAt = st.now - 3600
    c.dungeons[#c.dungeons + 1] = { name = "Ragefire Chasm", instanceID = 389, entered = killAt - 2000, left = killAt + 60,
        deaths = 1, party = {}, bosses = { { id = 2732, name = "Oggleflint", at = killAt - 900 }, { id = 2735, name = "Bazzalan", at = killAt } } }
    c.dungeons[#c.dungeons + 1] = { name = "Unknown Place", entered = killAt, bosses = { { id = 9, at = killAt } }, party = {} }
    env = reboot(env, { interface = 120105, tocFlavor = "Retail", state = {
        ejList = { { id = 226, name = "Ragefire Chasm" } },
        ejBosses = { { name = "Oggleflint", id = 2732 }, { name = "Bazzalan", id = 2735 } } } })
    c = char(env)
    local rfc, other
    for _, r in ipairs(c.dungeons) do if r.name == "Ragefire Chasm" then rfc = r elseif r.name == "Unknown Place" then other = r end end
    H.ok(rfc.completed, "repaired"); H.eq(rfc.completedAt, killAt)
    H.eq(c.days[os.date("%Y-%m-%d", killAt)].dungeonsCompleted, 1, "counted on the day of the kill")
    H.ok(not other.completed, "a dungeon the journal does not know stays as it was")
    H.eq(other.repairTried, 3)
end)

H.test("kills: only your own, with type and rare/elite when targeted", function()
    local env = boot(RETAIL)
    local st = env.__state
    st.guid.player = "Player-1"
    st.guid.target = "Creature-7"
    st.units.target = { ctype = "Beast", classification = "rareelite" }
    Mock.fire(env, "PARTY_KILL", "Player-1", "Creature-7")
    Mock.fire(env, "PARTY_KILL", "Player-2", "Creature-8")
    Mock.fire(env, "PARTY_KILL", "Player-1", "Creature-9")
    local k = char(env).kills
    H.eq(k.total, 2)
    H.eq(k.byType.Beast, 1)
    H.eq(k.rare, 1)
    H.eq(k.elite, 1)
    H.eq(today(env).kills, 2)
end)

H.test("extras: zones, achievements, party level-ups, reputation", function()
    local env = boot(RETAIL)
    local st = env.__state
    H.eq(today(env).zonesNew, 1, "login zone counts once")
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
    H.eq(today(env).zonesNew, 1)
    Mock.fire(env, "ACHIEVEMENT_EARNED", 6, false)
    Mock.fire(env, "ACHIEVEMENT_EARNED", 7, true)
    H.eq(char(env).achievements[1].name, "Achievement 6")
    H.eq(today(env).achievements, 1)
    st.units.party1 = { class = "PRIEST", level = 20 }
    Mock.fire(env, "GROUP_ROSTER_UPDATE")
    st.units.party1.level = 21
    Mock.fire(env, "UNIT_LEVEL", "party1")
    Mock.fire(env, "UNIT_LEVEL", "target")
    H.eq(char(env).partyLevels[1].level, 21)
    H.eq(char(env).partyLevels[1].class, "PRIEST")
    H.eq(today(env).partyLevelUps, 1)
    st.factions = { { factionID = 72, name = "Stormwind", currentStanding = 100, isHeader = false } }
    env = reboot(env)
    st = env.__state
    st.factions = { { factionID = 72, name = "Stormwind", currentStanding = 100, isHeader = false } }
    Mock.fire(env, "PLAYER_LOGIN") -- re-read baseline with factions present
    Mock.runTimers(env)
    st.factions[1].currentStanding = 350
    Mock.fire(env, "UPDATE_FACTION")
    Mock.runTimers(env)
    H.eq(today(env).repGained, 250)
    H.eq(char(env).reputation["72"].gained, 250)
end)

H.test("professions: login adopts ranks, later gains count with timing", function()
    local env = boot(RETAIL)
    local st = env.__state
    st.profRank = 15
    env.GetProfessions = function() return 1 end
    env.GetProfessionInfo = function() return "Mining", 0, st.profRank, 75, 0, 0, 186 end
    env = reboot(env)
    st = env.__state
    st.profRank = 15
    env.GetProfessions = function() return 1 end
    env.GetProfessionInfo = function() return "Mining", 0, st.profRank, 75, 0, 0, 186 end
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.runTimers(env)
    local p = char(env).professions["186"]
    H.eq(p.rank, 15)
    st.speed = 7
    Mock.advance(env, 90)
    st.profRank = 17
    for _ = 1, 5 do Mock.fire(env, "SKILL_LINES_CHANGED") end
    Mock.runTimers(env)
    H.eq(p.rank, 17)
    H.eq(#p.history, 2)
    H.eq(p.history[1].active, 90)
    H.eq(today(env).skillUps, 2)
end)

H.test("professions: an unlearned one is deleted, a new one added, a relearned one starts over", function()
    local env = boot(RETAIL)
    local st = env.__state
    -- Mining 120 and Herbalism 90.
    st.profs = { { "Mining", 120, 186 }, { "Herbalism", 90, 182 } }
    st.profFail = false
    local function install(e)
        e.GetProfessions = function()
            local s = e.__state
            return s.profs[1] and 1 or nil, s.profs[2] and 2 or nil
        end
        e.GetProfessionInfo = function(i)
            local s = e.__state
            if s.profFail and i == 2 then return nil end -- not loaded yet
            local p = s.profs[i]
            return p[1], 0, p[2], 150, 0, 0, p[3]
        end
    end
    install(env)
    Mock.fire(env, "SKILL_LINES_CHANGED"); Mock.runTimers(env)
    local profs = char(env).professions
    H.ok(profs["186"] and profs["182"], "both seen")
    -- A read that fails part-way deletes nothing.
    st.profFail = true
    Mock.fire(env, "SKILL_LINES_CHANGED"); Mock.runTimers(env)
    H.ok(profs["186"] and profs["182"], "a failed read keeps both")
    st.profFail = false
    -- Unlearn Herbalism and learn Skinning at 1.
    st.profs = { { "Mining", 120, 186 }, { "Skinning", 1, 393 } }
    Mock.fire(env, "SKILL_LINES_CHANGED"); Mock.runTimers(env)
    H.eq(profs["182"], nil, "Herbalism deleted")
    H.eq(profs["393"].rank, 1, "Skinning added")
    H.eq(profs["186"].rank, 120, "Mining kept")
    -- Unlearn Mining and learn it again at once: back at 1, and gains count from there.
    st.profs = { { "Mining", 1, 186 }, { "Skinning", 1, 393 } }
    Mock.fire(env, "SKILL_LINES_CHANGED"); Mock.runTimers(env)
    H.eq(profs["186"].rank, 1, "relearned Mining starts over")
    H.eq(#profs["186"].history, 0)
    st.profs[1][2] = 3
    Mock.fire(env, "SKILL_LINES_CHANGED"); Mock.runTimers(env)
    H.eq(profs["186"].rank, 3); H.eq(#profs["186"].history, 2, "the two new points count")
    -- An empty list at login is not trusted (the game may not have loaded it yet) ...
    st.profs = {}
    Mock.fire(env, "PLAYER_LOGIN"); Mock.runTimers(env)
    H.ok(char(env).professions["186"], "kept through an empty read at login")
    -- ... but later it means both were unlearned.
    Mock.fire(env, "SKILL_LINES_CHANGED"); Mock.runTimers(env)
    H.eq(next(char(env).professions), nil, "both unlearned: none left")
end)

H.test("commands: window, export, self-test, debug log, restore", function()
    local env, ns = boot(RETAIL)
    Mock.fire(env, "QUEST_TURNED_IN", 54, 0, 0)
    Mock.slash(env, "")
    H.ok(env.FellowshipLedgerMainWindow and env.FellowshipLedgerMainWindow:IsShown(), "window opens")
    Mock.slash(env, "")
    H.ok(not env.FellowshipLedgerMainWindow:IsShown(), "and toggles closed")
    Mock.slash(env, "export")
    H.ok(ns.CopyWindow.text:find("\nQ | Tester-TestRealm | ", 1, true), ns.CopyWindow.text)
    Mock.slash(env, "test")
    H.ok(Mock.chatContains(env, "Self-test: 9 of 9 passed."), ns.CopyWindow.text)
    Mock.slash(env, "debug")
    Mock.fire(env, "PLAYER_TARGET_CHANGED")
    H.ok(#ns.Events.log >= 1)
    H.ok(env.FellowshipLedgerEventLog and env.FellowshipLedgerEventLog:IsShown())
    Mock.fire(env, "CHAT_MSG_ADDON", "FLDGR", "secret text", "WHISPER", "X")
    for _, e in ipairs(ns.Events.log) do H.ok(not tostring(e.args):find("secret text", 1, true), "addon messages not logged") end
    Mock.slash(env, "help")
    H.ok(Mock.chatContains(env, "/fl export"))
    H.ok(not Mock.chatContains(env, "failed:"), table.concat(env.__state.chat, "\n"))
end)

H.test("Me tab model sums ranges per character", function()
    local env, ns = boot(RETAIL)
    Mock.fire(env, "QUEST_TURNED_IN", 54, 0, 0)
    local c = char(env)
    c.days["2026-10-01"] = { quests = 5 }
    local rows = ns.MeModel.Build(env.FellowshipLedgerDB.characters, "today", ns.Store.Today(), env.time, env.date)
    H.eq(rows[1].quests, 1)
    rows = ns.MeModel.Build(env.FellowshipLedgerDB.characters, "all", ns.Store.Today(), env.time, env.date)
    H.eq(rows[1].quests, 6)
    local lv = ns.DetailModel.Data({ levels = { [3] = { from = 2, to = 3, active = 60, total = 90, zone = "Elwynn" } } }, ns.L, os.date).levels.rows[1]
    H.eq(lv.level, "2 -> 3"); H.eq(lv.active, "1m 00s"); H.eq(lv.played, "1m 30s"); H.eq(lv.zone, "Elwynn")
end)

H.test("retail findings: follower companions, difficulty 0 on entry, discoveries", function()
    local env = boot(RETAIL)
    local st = env.__state
    st.units.party1 = { class = "PRIEST", role = "HEALER", level = 16, npc = true }
    st.units.party2 = { class = "MAGE", role = "DAMAGER", level = 16 }
    Mock.fire(env, "GROUP_ROSTER_UPDATE")
    st.units.party1.level, st.units.party2.level = 17, 17
    Mock.fire(env, "UNIT_LEVEL", "party1")
    Mock.fire(env, "UNIT_LEVEL", "party2")
    H.eq(today(env).partyLevelUps, 1, "companions are not counted")

    st.instance = { "The Nokhud Offensive", "party", 0, "", 5, 0, false, 2516 }
    Mock.fire(env, "PLAYER_ENTERING_WORLD", false, false)
    local run = char(env).currentRun
    H.eq(run.difficultyID, 0)
    H.eq(run.party[1].npc, true)
    H.eq(run.party[2].npc, nil)
    Mock.fire(env, "ENCOUNTER_START", 2637, "Granyth", 1, 5)
    H.eq(run.difficultyID, 1, "taken from the encounter")

    Mock.fire(env, "UI_INFO_MESSAGE", 408, "Discovered: Ruins of Zul'Kunda")
    Mock.fire(env, "UI_INFO_MESSAGE", 408, "Discovered: Ruins of Zul'Kunda")
    Mock.fire(env, "UI_INFO_MESSAGE", 312, "Bloodscalp Scout slain: 1/7")
    Mock.fire(env, "UI_INFO_MESSAGE", 999, "Discovered Booty Bay: 1,250 experience gained")
    local d = char(env).discoveries
    H.eq(#d, 2)
    H.eq(d[1].name, "Ruins of Zul'Kunda")
    H.eq(d[2].name, "Booty Bay")
    H.eq(today(env).zonesDiscovered, 2)
end)

H.test("reputation under a collapsed header is still counted", function()
    local Mock2 = Mock
    local env = boot(RETAIL)
    local st = env.__state
    st.factions = { { factionID = 67, name = "Horde", isHeader = true, currentStanding = 0 } }
    st.hiddenFactions = { { factionID = 530, name = "Darkspear Trolls", isHeader = false, currentStanding = 3000 } }
    Mock2.fire(env, "PLAYER_LOGIN") -- rescan faction IDs with the factions present
    Mock2.runTimers(env)
    st.hiddenFactions[1].currentStanding = 3250
    Mock2.fire(env, "UPDATE_FACTION")
    Mock2.runTimers(env)
    H.eq(today(env).repGained, 250)
    H.eq(char(env).reputation["530"].name, "Darkspear Trolls")
end)

H.test("export carries professions and dungeon details", function()
    local env, ns = boot(RETAIL)
    local c = char(env)
    c.professions["186"] = { name = "Mining", rank = 40, max = 75, history = { {}, {}, {} }, lastAt = 123 }
    c.dungeons[1] = { entered = 1, name = "Nokhud", difficultyID = 1, completed = true, duration = 986, deaths = 0,
        bosses = { {}, {}, {}, {} }, completedBy = "lastBoss" }
    Mock.slash(env, "export")
    local text = ns.CopyWindow.text
    H.ok(text:find("\nP | Tester-TestRealm | Mining | 40 | 75 | 3 | 123", 1, true), text)
    H.ok(text:find("\nR | Tester-TestRealm | 1 | Nokhud | 1 | 1 | 986 | 0 | 4 | lastBoss", 1, true), text)
end)

H.test("unsupported or newer data: no tracking, no errors", function()
    local env, ns = boot({ interface = 11509 })
    H.eq(ns.tracking, nil)
    H.eq(next(env.FellowshipLedgerDB.characters), nil)
    local env2, ns2 = boot(RETAIL, { schemaVersion = 99, settings = {}, characters = {}, dev = {} })
    H.eq(ns2.tracking, nil)
    H.ok(Mock.chatContains(env2, "newer version"))
end)

H.test("dungeon: back in under a leader from outside the run's group is a new run (D-113)", function()
    local env, ns = boot(RETAIL)
    local st = env.__state
    st.units.party1 = { class = "PRIEST", role = "HEALER", level = 20, name = "Ann" }
    st.leader = "party1"
    deadmines(env)
    Mock.advance(env, 400)
    Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    Mock.fire(env, "ENCOUNTER_END", 9, "Captain Cookie", 1, 5, 1)
    local first = char(env).currentRun
    H.ok(first.completed and first.members.Ann and first.members.Tester, "the run's group: you and Ann")
    -- Out and back with the same leader: the same run.
    go(env, WESTFALL, 60)
    go(env, DEADMINES, 60)
    H.eq(char(env).currentRun, first)
    -- Leader passed to you: you were in the run, so still the same run.
    go(env, WESTFALL, 60)
    st.leader = "player"
    go(env, DEADMINES, 60)
    H.eq(char(env).currentRun, first)
    -- A new group, led by Bob, who was not in the run: his copy, so a new run.
    go(env, WESTFALL, 60)
    st.units.party1 = { class = "MAGE", role = "DAMAGER", level = 20, name = "Bob" }
    st.leader = "party1"
    H.ok(not first.members.Bob, "joining while outside does not add to the run's group")
    go(env, DEADMINES, 60)
    local now = char(env).currentRun
    H.ok(now ~= first, "a new run")
    H.eq(#char(env).dungeons, 1); H.ok(char(env).dungeons[1].completed)
    H.eq(char(env).dungeons[1].members, nil, "names are not kept in the saved run")
    H.ok(now.members.Bob)
    -- Solo (no leader): no change.
    go(env, WESTFALL, 60)
    st.units.party1, st.leader = nil, nil
    go(env, DEADMINES, 60)
    H.eq(char(env).currentRun, now)
end)

-- A logout or /reload inside a dungeon: at PLAYER_LOGIN the client can still say
-- "not in a dungeon", and group members' names can read "Unknown" until their data
-- arrives. `setup(st)` runs before PLAYER_LOGIN, `inside` after it.
local function relogInside(env, where, setup, inside)
    Mock.fire(env, "PLAYER_LOGOUT")
    local o = {}
    for k, v in pairs(RETAIL) do o[k] = v end
    o.now = env.__state.now + 30
    local e = Mock.new(o)
    e.FellowshipLedgerDB, e.FellowshipLedgerBackupDB = env.FellowshipLedgerDB, env.FellowshipLedgerBackupDB
    local ns = Mock.loadToc(H, e, "FellowshipLedger_Mainline.toc")
    if setup then setup(e.__state) end
    Mock.fire(e, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(e, "PLAYER_LOGIN")
    e.__state.instance = where
    if inside then inside(e.__state) end
    Mock.fire(e, "PLAYER_ENTERING_WORLD", false, true)
    Mock.fire(e, "ZONE_CHANGED_NEW_AREA")
    Mock.runTimers(e)
    return e, ns
end

H.test("dungeon: a relog inside, with the leader's name not yet known, is the same run (D-152)", function()
    local env = boot(RETAIL)
    local st = env.__state
    st.units.party1 = { class = "PRIEST", role = "HEALER", level = 20, name = "Ann" }
    st.leader = "party1"
    local enteredAt = env.time()
    deadmines(env)
    Mock.advance(env, 300)
    Mock.fire(env, "PLAYER_REGEN_DISABLED")
    Mock.advance(env, 60)
    -- Austin, 2026-12-02: a relog in the Library, then a short "clear" with no *.
    local e = relogInside(env, DEADMINES,
        function(s) s.units.party1 = { class = "PRIEST", role = "HEALER", level = 20, name = "Unknown" }; s.leader = "party1" end)
    local c = e.FellowshipLedgerDB.characters["Tester-TestRealm"]
    H.eq(#(c.dungeons or {}), 0, "no run closed by the relog")
    H.eq(c.currentRun.entered, enteredAt)
    H.eq(c.currentRun.backAt, nil, "a relog is not walking back in")
    e.__state.units.party1.name = "Ann"
    Mock.advance(e, 600)
    Mock.fire(e, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    Mock.fire(e, "ENCOUNTER_END", 9, "Captain Cookie", 1, 5, 1)
    H.eq(#(c.dungeons or {}), 0)
    H.ok(c.currentRun.completed)
    H.eq(c.currentRun.entered, enteredAt, "one run, timed from the first fight before the relog")
    H.eq(c.currentRun.started, enteredAt + 300)
end)

H.test("dungeon: the leader is matched with or without a realm; an unknown name is no new leader (D-152)", function()
    local env, ns = boot(RETAIL)
    local st = env.__state
    st.units.party1 = { class = "PRIEST", role = "HEALER", level = 20, name = "Ann" }
    st.leader = "party1"
    deadmines(env)
    local first = char(env).currentRun
    first.members = { ["Tester"] = true, ["Ann-Elsewhere"] = true } -- names read with a realm before
    go(env, WESTFALL, 60)
    go(env, DEADMINES, 60)
    H.eq(char(env).currentRun, first, "Ann without her realm is Ann")
    go(env, WESTFALL, 60)
    st.units.party1.name = "Unknown"
    go(env, DEADMINES, 60)
    H.eq(char(env).currentRun, first, "a name the client has not loaded tells nothing")
    go(env, WESTFALL, 60)
    st.units.party1.name = "Bob"
    go(env, DEADMINES, 60)
    H.ok(char(env).currentRun ~= first, "Bob was not in the run: a new run")
    H.eq(ns.Trackers.byId.dungeons.InGroup({ ["Ann-Elsewhere"] = true }, "Ann"), true)
    H.eq(ns.Trackers.byId.dungeons.InGroup({ ["Ann"] = true }, "Ann-Elsewhere"), true)
    H.eq(ns.Trackers.byId.dungeons.InGroup({ ["Ann-Elsewhere"] = true }, "Bob"), false)
end)

H.test("dungeon: a run split by a relog is joined once at login (D-152)", function()
    local T0 = os.time({ year = 2026, month = 12, day = 2, hour = 12, min = 15 })
    local db = { characters = { ["Alt-Elsewhere"] = { name = "Alt", realm = "Elsewhere",
        days = { ["2026-12-02"] = { dungeonsEntered = 2, dungeonsCompleted = 1 } }, sessions = {}, levels = {},
        dungeonBlipsDropped = true, dungeonSplitsMerged = 2, dungeons = {
            { name = "Scarlet Monastery: Library", instanceID = 189, entered = T0, left = T0 + 303, duration = 303,
              started = T0 + 165, startedBy = "combat", startTracked = true, deaths = 0, bosses = {}, wing = "Library", wingBy = "door" },
            { name = "Scarlet Monastery: Library", instanceID = 189, entered = T0 + 320, left = T0 + 1400, duration = 1080,
              started = T0 + 330, startedBy = "combat", startTracked = true, deaths = 0, completed = true, completedBy = "lastBoss", completedAt = T0 + 1300,
              bosses = { { id = 446, name = "Houndmaster Loksey", at = T0 + 600 }, { id = 447, name = "Arcanist Doan", at = T0 + 1300 } } },
            -- Over 2 minutes apart: left alone by this pass
            { name = "Scarlet Monastery: Library", instanceID = 189, entered = T0 + 1700, left = T0 + 2000, duration = 300,
              deaths = 0, bosses = {} },
        } } } }
    local env = boot(RETAIL, db)
    local alt = env.FellowshipLedgerDB.characters["Alt-Elsewhere"]
    H.eq(#alt.dungeons, 2)
    local a = alt.dungeons[1]
    H.eq(a.entered, T0)
    H.eq(a.started, T0 + 165, "timed from the first fight before the relog")
    H.ok(a.completed)
    H.eq(a.completedAt, T0 + 1300)
    H.eq(#a.bosses, 2)
    H.eq(alt.days["2026-12-02"].dungeonsEntered, 1)
    H.eq(alt.dungeonSplitsMerged, 4)
end)

-- Scarlet Monastery: four wings in one instance on Forever (D-147).
local SCARLET = { "Scarlet Monastery", "party", 1, "Normal", 5, 0, false, 189 }
local TIRISFAL = { "Tirisfal Glades", "none", 0, "", 5, 0, false, 0 }
local function wings(env, opts)
    local st = env.__state
    st.map, st.pos = nil, nil
    env.IsInInstance = function() return st.instance[2] ~= "none" end
    env.C_Map.GetBestMapForUnit = function() return st.map end
    if opts.positions then
        env.C_Map.GetPlayerMapPosition = function()
            local p = st.pos
            return p and { GetXY = function() return p[1], p[2] end } or nil
        end
    end
end
-- Stand outside at a door (Tirisfal map 1420), then walk in onto `map` (nil: unknown).
local function through(env, ns, door, map, secs)
    local st = env.__state
    go(env, TIRISFAL, secs)
    st.map, st.pos = 1420, door
    ns.Trackers.byId.dungeons.SampleOutside()
    st.map = map
    go(env, SCARLET, 5)
end
local GRAVEYARD_DOOR, LIBRARY_DOOR = { 0.8480, 0.3037 }, { 0.8535, 0.3239 }

H.test("dungeon: Scarlet Monastery, another wing's door is a new run; the same door is not (D-147)", function()
    local env, ns = boot(RETAIL)
    local D = ns.Trackers.byId.dungeons
    wings(env, { positions = true })
    H.eq(D.OtherDoor({ map = 1420, x = 0.848, y = 0.3037 }, { map = 1420, x = 0.855, y = 0.3037 }), true, "portals 0.007 apart")
    H.eq(D.OtherDoor({ map = 1420, x = 0.848, y = 0.3037 }, { map = 1420, x = 0.849, y = 0.304 }), false)
    H.eq(D.OtherDoor({ map = 1420, x = 0.848, y = 0.3 }, { map = 1458, x = 0.2, y = 0.3 }), false, "other maps: unknown")
    H.eq(D.OtherDoor(nil, { map = 1420, x = 0.8, y = 0.3 }), false)
    through(env, ns, GRAVEYARD_DOOR, nil, 0)
    local first = char(env).currentRun
    H.ok(first.door and first.door.map == 1420, "the door is kept while the run is open")
    Mock.advance(env, 300)
    Mock.fire(env, "PLAYER_DEAD")
    through(env, ns, GRAVEYARD_DOOR, nil, 30) -- died, ran back through the same door
    H.eq(char(env).currentRun, first, "the same run")
    Mock.advance(env, 300)
    Mock.fire(env, "ENCOUNTER_END", 30, "Bloodmage Thalnos", 1, 5, 1)
    H.ok(first.completed)
    through(env, ns, LIBRARY_DOOR, nil, 240) -- 4 minutes later, the Library
    local back = env.time()
    local runs = char(env).dungeons
    H.eq(#runs, 1, "the Graveyard run closed")
    H.eq(runs[1].door, nil, "no door saved")
    H.eq(runs[1].maps, nil)
    local cur = char(env).currentRun
    H.ok(cur ~= first, "a new run")
    H.eq(cur.entered, back, "began coming in")
    H.eq(cur.started, nil, "its clock starts at the first fight")
    H.eq(#cur.bosses, 0)
    H.eq(today(env).dungeonsEntered, 1, "the new run counts once it qualifies")
end)

H.test("dungeon: Scarlet Monastery, the map inside does not split a run (D-154)", function()
    local env, ns = boot(RETAIL)
    wings(env, {})
    through(env, ns, nil, 302, 0)
    local first = char(env).currentRun
    Mock.advance(env, 300)
    Mock.fire(env, "ENCOUNTER_END", 30, "Bloodmage Thalnos", 1, 5, 1)
    through(env, ns, nil, 303, 60) -- out to sell, back on another map
    Mock.advance(env, 2)
    Mock.runTimers(env)
    H.eq(char(env).currentRun, first, "the map is not a wing signal any more")
    H.eq(first.maps, nil, "and no maps are kept")
end)

H.test("dungeon: back in a finished wing dungeon, a boss the run never killed is a new run (D-147)", function()
    local env, ns = boot(RETAIL)
    wings(env, {})
    through(env, ns, nil, nil, 0)
    Mock.advance(env, 300)
    Mock.fire(env, "ENCOUNTER_END", 30, "Bloodmage Thalnos", 1, 5, 1)
    through(env, ns, nil, nil, 60)
    Mock.advance(env, 120)
    Mock.fire(env, "ENCOUNTER_END", 31, "Houndmaster Loksey", 1, 5, 1)
    H.eq(#char(env).dungeons, 1, "the Graveyard run closed")
    H.eq(#char(env).currentRun.bosses, 1)
    H.eq(char(env).currentRun.bosses[1].name, "Houndmaster Loksey")
    -- A dungeon with one final boss: a boss skipped before and killed after is the same run.
    go(env, WESTFALL, 60)
    deadmines(env)
    Mock.advance(env, 300)
    Mock.fire(env, "ENCOUNTER_END", 12, "Edwin VanCleef", 1, 5, 1) -- the list's final boss (the map is unknown here)
    local dm = char(env).currentRun
    H.ok(dm.completed)
    go(env, WESTFALL, 60)
    go(env, DEADMINES, 60)
    Mock.fire(env, "ENCOUNTER_END", 5, "Sneed", 1, 5, 1)
    H.eq(char(env).currentRun, dm, "still one run")
end)

H.test("dungeon: a new run by hand from the timer (D-148)", function()
    local env, ns = boot(RETAIL)
    local D = ns.Trackers.byId.dungeons
    H.eq(select(2, D.NewRun()), "noRun")
    deadmines(env)
    Mock.advance(env, 400)
    Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
    go(env, WESTFALL, 60)
    H.eq(select(2, D.NewRun()), "outside", "only inside")
    -- Back in, no boss since: the old run ends when we left, the new one starts on coming back.
    local left = char(env).currentRun.lastSeen
    go(env, DEADMINES, 120)
    local back = env.time()
    Mock.advance(env, 30)
    Mock.fire(env, "PLAYER_REGEN_DISABLED")
    local fight = env.time()
    Mock.advance(env, 60)
    H.eq(D.NewRun(), true)
    local runs = char(env).dungeons
    H.eq(#runs, 1, "the old run saved")
    H.eq(runs[1].left, left, "ended when we left")
    H.eq(runs[1].fightBack, nil, "no working fields saved")
    local cur = char(env).currentRun
    H.eq(cur.entered, back)
    H.eq(cur.started, fight, "its clock from the first fight since coming back")
    -- No coming back: both now, the clock at the next fight.
    Mock.advance(env, 300)
    Mock.fire(env, "ENCOUNTER_END", 5, "Sneed", 1, 5, 1)
    Mock.advance(env, 10)
    Mock.slash(env, "timer new")
    H.ok(Mock.chatContains(env, "Started a new dungeon run"), "/fl timer new says so")
    H.eq(#char(env).dungeons, 2)
    H.eq(char(env).currentRun.entered, env.time())
    H.eq(char(env).currentRun.started, nil)
    H.eq(#char(env).currentRun.bosses, 0)
end)

H.test("dungeon: a run keeps what started its clock (D-149)", function()
    local env, ns = boot(RETAIL)
    env.UnitAffectingCombat = function(unit) return unit == "player" end
    deadmines(env)
    local run = char(env).currentRun
    H.eq(run.combatIn, true, "in combat on coming in")
    H.eq(run.started, nil)
    Mock.advance(env, 20)
    Mock.fire(env, "PLAYER_REGEN_DISABLED")
    H.eq(run.startedBy, "combat")
    local env2 = boot(RETAIL)
    deadmines(env2)
    H.eq(char(env2).currentRun.combatIn, nil)
    Mock.fire(env2, "PARTY_KILL", "Player-1-1", "Creature-0-1-36-1-123-1")
    H.eq(char(env2).currentRun.startedBy, "kill")
end)

H.test("dungeon: a Scarlet Monastery run is named by its wing (D-150)", function()
    local env, ns = boot(RETAIL)
    local D = ns.Trackers.byId.dungeons
    wings(env, { positions = true })
    through(env, ns, LIBRARY_DOOR, nil, 0)
    H.eq(char(env).currentRun.name, "Scarlet Monastery: Library", "by the door")
    H.eq(char(env).currentRun.wing, "Library")
    -- No door known: the first boss names it.
    go(env, TIRISFAL, 60)
    waitOut(env, ns)
    env.__state.instance = SCARLET
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
    H.eq(char(env).currentRun.name, "Scarlet Monastery")
    Mock.advance(env, 200)
    Mock.fire(env, "ENCOUNTER_END", 31, "Herod", 1, 5, 1)
    H.eq(char(env).currentRun.name, "Scarlet Monastery: Armory")
    H.ok(char(env).currentRun.completed, "Herod ends the Armory")
    -- Runs saved before: named from their bosses, once.
    local c = char(env)
    table.insert(c.dungeons, { name = "Scarlet Monastery", entered = env.time() - 9000, duration = 900, bosses = { { name = "Houndmaster Loksey", at = 1 } } })
    table.insert(c.dungeons, { name = "Scarlet Monastery", entered = env.time() - 8000, duration = 900, bosses = {} })
    H.eq(D.NameWings(c), 1)
    H.eq(c.dungeons[#c.dungeons - 1].name, "Scarlet Monastery: Library")
    H.eq(c.dungeons[#c.dungeons].name, "Scarlet Monastery", "no boss: left alone")
    H.eq(D.NameWings(c), 0)
end)

H.test("dungeon: a boss or the room corrects a wing guessed from the door (D-150)", function()
    local env, ns = boot(RETAIL)
    wings(env, { positions = true })
    through(env, ns, GRAVEYARD_DOOR, nil, 0) -- read as the Graveyard's door
    local run = char(env).currentRun
    H.eq(run.name, "Scarlet Monastery: Graveyard")
    H.eq(run.wingBy, "door")
    Mock.advance(env, 200)
    Mock.fire(env, "ENCOUNTER_END", 446, "Houndmaster Loksey", 1, 5, 1)
    H.eq(char(env).currentRun, run, "the same run")
    H.eq(run.name, "Scarlet Monastery: Library", "the Library's boss corrects it")
    H.eq(run.wingBy, "boss")
    -- Once a boss names it, nothing renames it.
    env.GetSubZoneText = function() return "Chamber of Atonement" end
    ns.Trackers.byId.dungeons:OnTick()
    H.eq(run.name, "Scarlet Monastery: Library")
    -- The room corrects a door guess too.
    local env2, ns2 = boot(RETAIL)
    wings(env2, { positions = true })
    env2.GetSubZoneText = function() return "Athenaeum" end
    through(env2, ns2, GRAVEYARD_DOOR, nil, 0)
    H.eq(char(env2).currentRun.name, "Scarlet Monastery: Library", "the room, at once")
    H.eq(char(env2).currentRun.wingBy, "room")
end)

H.test("dungeon: a new file missing after an update and a /reload turns off dungeons only, with one message (D-154)", function()
    for _, missing in ipairs({ "Core/Wings.lua", "Core/DungeonRules.lua", "Core/DungeonRun.lua", "Core/DungeonRepair.lua", "Trackers/DungeonSensors.lua" }) do
        local env = Mock.new(RETAIL)
        local ns = Mock.loadToc(H, env, "FellowshipLedger_Mainline.toc", { [missing] = true })
        Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
        Mock.fire(env, "PLAYER_LOGIN")
        Mock.fire(env, "PLAYER_ENTERING_WORLD", true, false)
        Mock.runTimers(env)
        H.ok(ns.Compat.IsDisabled("dungeons"), missing .. ": the dungeons tracker is off")
        H.ok(not ns.Compat.IsDisabled("deaths"), missing .. ": the rest carries on")
        H.ok(Mock.chatContains(env, "a /reload is not enough"), missing .. ": says to restart the game")
        go(env, SCARLET, 5)
        Mock.advance(env, 300)
        Mock.fire(env, "ENCOUNTER_END", 30, "Bloodmage Thalnos", 1, 5, 1)
        Mock.runTimers(env)
        H.eq(char(env).currentRun, nil, missing .. ": no run")
        H.ok(not Mock.chatContains(env, "attempt to"), missing .. ": no Lua error")
    end
end)

H.test("dungeon: an open run with no wing is named from its door at login (D-150)", function()
    local env, ns = boot(RETAIL)
    local c = char(env)
    c.currentRun = { name = "Scarlet Monastery", entered = env.time() - 60, lastSeen = env.time(), bosses = {}, deaths = 0,
        door = { map = 1420, x = 0.8537, y = 0.3236 } } -- Austin's Library door, 2026-11-24
    H.eq(ns.Trackers.byId.dungeons.NameWings(c), 1)
    H.eq(c.currentRun.name, "Scarlet Monastery: Library")
    H.eq(c.currentRun.wingBy, "door")
end)

H.test("dungeon: a boss teaches the ledger its wing's door (D-151)", function()
    local env, ns = boot(RETAIL)
    local D = ns.Trackers.byId.dungeons
    wings(env, { positions = true })
    local armoryDoor = { 0.8510, 0.3110 } -- off the Cathedral's known door: no wing from it yet
    through(env, ns, armoryDoor, nil, 0)
    H.eq(char(env).currentRun.name, "Scarlet Monastery", "no wing from an unknown door")
    Mock.advance(env, 300)
    Mock.fire(env, "ENCOUNTER_END", 450, "High Inquisitor Fairbanks", 1, 5, 1)
    H.eq(char(env).currentRun.name, "Scarlet Monastery: Cathedral")
    local learned = D.LearnedDoors("Scarlet Monastery")
    H.ok(learned and learned.Cathedral and math.abs(learned.Cathedral.x - 0.8510) < 1e-6, "the Cathedral's door learned")
    -- Next time that door alone names the wing.
    go(env, TIRISFAL, 0)
    Mock.advance(env, 1900) -- gone longer than the 30 minutes: the next time in is a new run
    through(env, ns, armoryDoor, nil, 0)
    H.eq(#char(env).dungeons, 1)
    H.eq(char(env).currentRun.name, "Scarlet Monastery: Cathedral")
    H.eq(char(env).currentRun.wingBy, "door")
end)

H.test("dungeon: dying and running back is the same run, whatever the door or leader read (D-152)", function()
    local env, ns = boot(RETAIL)
    wings(env, { positions = true })
    local st = env.__state
    st.units.party1 = { class = "PRIEST", role = "HEALER", level = 20, name = "Ann" }
    st.leader = "party1"
    through(env, ns, LIBRARY_DOOR, nil, 0)
    local first = char(env).currentRun
    Mock.advance(env, 120)
    Mock.fire(env, "ENCOUNTER_END", 446, "Houndmaster Loksey", 1, 5, 1)
    Mock.fire(env, "PLAYER_DEAD")
    -- Austin, 2026-12-02: two deaths split a Library run in three. Back as a ghost with
    -- a door read off by a step and the leader's name not loaded:
    st.units.party1.name = "Somebody"
    through(env, ns, GRAVEYARD_DOOR, nil, 60)
    H.eq(char(env).currentRun, first, "a run back from the graveyard is the same run")
    H.eq(#(char(env).dungeons or {}), 0)
    -- Walking out alive through another wing's door is still a new run (D-147).
    st.units.party1.name = "Ann"
    through(env, ns, GRAVEYARD_DOOR, nil, 60)
    H.ok(char(env).currentRun ~= first, "no death: another door is another wing")
    H.eq(char(env).currentRun.splitBy, "door", "the new run says why")
end)

H.test("dungeon: the join of split runs waits while the open run may be the next piece (D-152)", function()
    local T0 = os.time({ year = 2026, month = 12, day = 2, hour = 12, min = 15 })
    local lib = "Scarlet Monastery: Library"
    local db = { characters = { ["Alt-Elsewhere"] = { name = "Alt", realm = "Elsewhere",
        days = { ["2026-12-02"] = { dungeonsEntered = 2, dungeonsCompleted = 1 } }, sessions = {}, levels = {},
        dungeonBlipsDropped = true, dungeonSplitsMerged = 3, dungeons = {
            { name = lib, instanceID = 189, entered = T0, left = T0 + 1853, duration = 1853, started = T0 + 165,
              startedBy = "combat", startTracked = true, deaths = 2, bosses = { { id = 446, name = "Houndmaster Loksey", at = T0 + 737 } } },
        },
        currentRun = { name = lib, instanceID = 189, entered = T0 + 1929, lastSeen = T0 + 2693, started = T0 + 2286,
            startTracked = true, deaths = 0, bosses = { { id = 447, name = "Arcanist Doan", at = T0 + 2646 } } },
    } } }
    local env, ns = boot(RETAIL, db)
    local alt = env.FellowshipLedgerDB.characters["Alt-Elsewhere"]
    H.eq(alt.dungeonSplitsMerged, 3, "not yet: the open run is the next piece")
    -- Once it is saved (the Austin case: the 6-minute Doan "clear"), pass 4 joins it.
    alt.dungeons[2], alt.currentRun = alt.currentRun, nil
    alt.dungeons[2].left, alt.dungeons[2].duration = T0 + 2693, 764
    alt.dungeons[2].completed, alt.dungeons[2].completedAt = true, T0 + 2646
    H.eq(ns.Trackers.byId.dungeons.MergeSplits(alt), 1)
    H.eq(#alt.dungeons, 1)
    H.eq(alt.dungeons[1].started, T0 + 165)
    H.ok(alt.dungeons[1].completed)
    H.eq(alt.dungeonSplitsMerged, 4)
end)

-- Every reason a run is split or closed on coming back (D-154), through the tracker:
-- the new run's splitBy says why. (reset: see the pure rules test; a reset closes the
-- paused run at once, outside, so the next run simply starts.)
H.test("dungeon: each split reason is written on the new run (D-154)", function()
    local cases = {
        late = function(env) -- logged out inside, back inside 35 minutes later
            deadmines(env); Mock.advance(env, 400)
            Mock.fire(env, "PLAYER_LOGOUT")
            local again = Mock.new({ interface = 120105, tocFlavor = "Retail", now = env.__state.now + 2100 })
            again.FellowshipLedgerDB = env.FellowshipLedgerDB
            again.__state.instance = DEADMINES
            local ns2 = Mock.loadToc(H, again, "FellowshipLedger_Mainline.toc")
            Mock.fire(again, "ADDON_LOADED", "FellowshipLedger")
            Mock.fire(again, "PLAYER_LOGIN")
            Mock.fire(again, "PLAYER_ENTERING_WORLD", true, false)
            Mock.runTimers(again)
            return again, ns2
        end,
        leader = function(env)
            local st = env.__state
            st.units.party1 = { class = "PRIEST", role = "HEALER", level = 20, name = "Ann" }
            st.leader = "party1"
            deadmines(env); Mock.advance(env, 400)
            go(env, WESTFALL, 0)
            st.units.party1 = { class = "MAGE", role = "DAMAGER", level = 20, name = "Bob" }
            go(env, DEADMINES, 60)
        end,
        door = function(env, ns)
            wings(env, { positions = true })
            through(env, ns, GRAVEYARD_DOOR, nil, 0); Mock.advance(env, 400)
            through(env, ns, LIBRARY_DOOR, nil, 60)
        end,
        bossAgain = function(env)
            deadmines(env); Mock.advance(env, 400)
            Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
            go(env, WESTFALL, 0); go(env, DEADMINES, 60); Mock.advance(env, 120)
            Mock.fire(env, "ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        end,
        boss = function(env, ns)
            wings(env, {})
            through(env, ns, nil, nil, 0); Mock.advance(env, 300)
            Mock.fire(env, "ENCOUNTER_END", 29, "Interrogator Vishas", 1, 5, 1) -- the Graveyard, confirmed
            through(env, ns, nil, nil, 60); Mock.advance(env, 120)
            Mock.fire(env, "ENCOUNTER_END", 31, "Houndmaster Loksey", 1, 5, 1) -- a Library boss
        end,
        copy = function(env)
            deadmines(env)
            Mock.fire(env, "PARTY_KILL", "Player-1", guid(36, 2148)); Mock.advance(env, 400)
            go(env, WESTFALL, 0); go(env, DEADMINES, 60); Mock.advance(env, 20)
            Mock.fire(env, "PARTY_KILL", "Player-1", guid(36, 3301))
        end,
        newRun = function(env, ns)
            deadmines(env); Mock.advance(env, 400)
            H.eq(ns.Trackers.byId.dungeons.NewRun(), true)
        end,
    }
    for why, steps in pairs(cases) do
        local env, ns = boot(RETAIL)
        local env2 = steps(env, ns)
        env = env2 or env
        H.eq(#char(env).dungeons, 1, why .. ": the first run closed")
        H.eq(char(env).currentRun and char(env).currentRun.splitBy, why, why .. ": the new run says why")
        H.eq(char(env).dungeons[1].splitBy, nil, why .. ": the first run has no reason")
        H.ok(not Mock.chatContains(env, "attempt to"), why .. ": no Lua error")
    end
    -- Another dungeon: closed with no reason.
    local env = boot(RETAIL)
    deadmines(env); Mock.advance(env, 400)
    go(env, WESTFALL, 0); go(env, SCARLET, 60)
    H.eq(#char(env).dungeons, 1)
    H.eq(char(env).currentRun.splitBy, nil)
end)

-- Rested XP (2.0.0 Step 3, D-155) ----------------------------------------------------------

H.test("rested: saved at login, on changes and at logout; the low notice once", function()
    local env = boot(RETAIL)
    local st = env.__state
    st.rested, st.resting = 300, true
    Mock.fire(env, "UPDATE_EXHAUSTION")
    local c = char(env)
    H.eq(c.rested.p, 150, "300 of 2000 XP"); H.eq(c.rested.resting, true)
    H.eq(c.rested.at, env.time())
    st.resting = false
    Mock.fire(env, "PLAYER_UPDATE_RESTING")
    H.eq(c.rested.resting, nil)
    -- Killing things uses it up: under one bubble (100 XP here) is told once.
    st.rested, st.xp = 120, st.xp + 180
    Mock.fire(env, "PLAYER_XP_UPDATE", "player")
    H.ok(not Mock.chatContains(env, "about to run out"))
    st.rested, st.xp = 60, st.xp + 60
    Mock.fire(env, "PLAYER_XP_UPDATE", "player")
    H.ok(Mock.chatContains(env, "Rested XP is about to run out"))
    st.rested = 20
    env.__state.chat = {}
    Mock.fire(env, "PLAYER_XP_UPDATE", "player")
    H.ok(not Mock.chatContains(env, "about to run out"), "once")
    -- Logout keeps the last reading for the estimate.
    Mock.advance(env, 30)
    st.rested, st.resting = 25, true
    Mock.fire(env, "PLAYER_LOGOUT")
    H.eq(c.rested.p, 13); H.eq(c.rested.resting, true); H.eq(c.rested.at, env.time())
end)

H.test("rested: the low notice can be switched off", function()
    local env = boot(RETAIL)
    env.FellowshipLedgerDB.settings.restedLow = false
    local st = env.__state
    st.rested = 300
    Mock.fire(env, "UPDATE_EXHAUSTION")
    st.rested = 60
    Mock.fire(env, "UPDATE_EXHAUSTION")
    H.ok(not Mock.chatContains(env, "about to run out"))
end)

H.test("rested: another of my characters filled up while I play (once, with a switch)", function()
    local env = boot(RETAIL)
    local db = env.FellowshipLedgerDB
    db.characters["Brannoc-TestRealm"] = { name = "Brannoc", realm = "TestRealm", class = "WARRIOR", level = 20, days = {},
        rested = { p = 1490, at = env.time() - 3600, resting = true } }
    db.characters["Wren-TestRealm"] = { name = "Wren", realm = "TestRealm", class = "MAGE", level = 30, days = {},
        rested = { p = 100, at = env.time() - 3600, resting = true } }
    Mock.advance(env, 6 * 3600) -- ticks run: Brannoc fills up
    H.ok(Mock.chatContains(env, "Brannoc is fully rested"))
    H.ok(not Mock.chatContains(env, "Wren is fully rested"))
    H.eq(db.characters["Brannoc-TestRealm"].rested.told, db.characters["Brannoc-TestRealm"].rested.at)
    env.__state.chat = {}
    Mock.advance(env, 3600)
    H.ok(not Mock.chatContains(env, "fully rested"), "once")
    -- Switched off: not told.
    db.settings.restedFull = false
    db.characters["Wren-TestRealm"].rested = { p = 1490, at = env.time() - 3600, resting = true }
    Mock.advance(env, 6 * 3600)
    H.ok(not Mock.chatContains(env, "Wren is fully rested"))
end)

H.test("rested: shown under the name, estimated for a character not in game", function()
    local env, ns = boot(RETAIL)
    local L = ns.L
    local now = env.time()
    local row = { level = 20, rested = { p = 600, at = now } }
    H.eq(ns.MeModel.RestedText(row, now, true, L), "Zzz 0.60")
    H.eq(ns.MeModel.RestedText({ level = 20, rested = { p = 600, at = now - 16 * 3600, resting = true } }, now, false, L), "Zzz ~0.70")
    H.eq(ns.MeModel.RestedText(row, now, true, L, "|cff6aa8ff"), "|cff6aa8ffZzz 0.60|r", "in the rested blue")
    H.eq(ns.MeModel.RestedText({ level = 20 }, now, false, L), nil, "a friend on an older version")
    ns.Merge.maxLevel = 20
    H.eq(ns.MeModel.RestedText(row, now, true, L), nil, "none at the level cap")
    row.restedText = "Zzz 0.60"
    H.ok(ns.MeModel.SubText(row, L, nil, true):find("Zzz 0.60", 1, true))
end)

H.test("rested: a client without the rested lookups loses only that", function()
    local env, ns = boot(RETAIL)
    env.GetXPExhaustion = nil
    Mock.fire(env, "PLAYER_XP_UPDATE", "player")
    H.ok(ns.Compat.IsDisabled("rested"))
    H.ok(not ns.Compat.IsDisabled("levels"), "levels still tracked")
    H.ok(not Mock.chatContains(env, "attempt to"))
end)

H.test("rested: x:rested.rate passes near the estimate and does not judge tiny growth", function()
    local _, ns = boot(RETAIL)
    local check = ns.Verify.custom["x:rested.rate"]
    local lv = ns.Trackers.byId.levels
    -- Austin's inn reading, 2026-12-08: 3.4 h, 570 -> 590, estimated 588.
    lv.restedCheck = { hours = 3.4, resting = true, before = 570, expected = 588, actual = 590 }
    H.eq((check()), "PASS")
    -- His level 1 character outside, 4.6 h: +5 against +7 is whole XP points, not a rate.
    lv.restedCheck = { hours = 4.6, resting = false, before = 0, expected = 7, actual = 5 }
    local status, detail = check()
    H.eq(status, "INFO"); H.ok(detail:find("too little growth", 1, true))
    -- A real miss still fails.
    lv.restedCheck = { hours = 8, resting = true, before = 100, expected = 150, actual = 110 }
    H.eq((check()), "FAIL")
end)

H.test("2.0.0: saved data from 1.14.9 loads, migrates and is kept", function()
    local T0 = os.time({ year = 2026, month = 12, day = 1, hour = 18 })
    local db = { schemaVersion = 1, settings = { skin = "leather", detailsLayout = "list" },
        characters = { ["Alt-Elsewhere"] = { name = "Alt", realm = "Elsewhere", level = 22, class = "MAGE", faction = "Alliance",
            days = { ["2026-12-01"] = { quests = 7, dungeonsEntered = 1 } }, sessions = {}, levels = {},
            dungeonBlipsDropped = true, dungeonSplitsMerged = true,
            dungeons = { { name = "The Deadmines", instanceID = 36, entered = T0, left = T0 + 2400, duration = 2400, deaths = 0,
                completed = true, completedBy = "lastBoss", completedAt = T0 + 2300,
                bosses = { { id = 9, name = "Captain Cookie", at = T0 + 2300 } } } } } },
        friends = { ["bn:Fen#1"] = { kind = "bnet", name = "Fen", version = "1.14.9", characters = { ["Grim-Realm"] = { level = 20 } } } },
        blocklist = {}, dev = {} }
    local env, ns = boot(RETAIL, db)
    local saved = env.FellowshipLedgerDB
    H.eq(saved.schemaVersion, 2)
    H.ok(not ns.dbIsNewer)
    H.eq(type(saved.groupEvents.events), "table")
    local alt = saved.characters["Alt-Elsewhere"]
    H.eq(alt.level, 22)
    H.eq(#alt.dungeons, 1)
    H.eq(alt.dungeons[1].completedAt, T0 + 2300)
    H.eq(alt.days["2026-12-01"].quests, 7)
    H.eq(saved.settings.skin, "leather")
    H.eq(saved.friends["bn:Fen#1"].characters["Grim-Realm"].level, 20)
    -- The events tab opens on it.
    ns.EventsTab.Open()
    H.eq(ns.MainWindow.current, "events")
end)
