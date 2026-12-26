-- Trackers/Dungeons.lua
-- Dungeon runs: the game's events in, the run's state machine applied, counts and
-- notices out (2.0.0, D-154). The pieces:
--   Core/DungeonRun.lua      a run's shape, counting, closing, clock start, wing (pure)
--   Core/DungeonRules.lua    when a run continues, splits or closes (pure)
--   Core/DungeonRepair.lua   once-only repairs to runs saved by older versions (pure)
--   Trackers/DungeonSensors.lua  what the game says (group, leader, journal, door)
-- A run is completed when the dungeon's last boss dies (from the encounter journal, or
-- Core/DungeonBosses.lua where the journal is empty, as on Forever) or the dungeon
-- finder says so. The group is kept as class and role only.

local _, ns = ...
local T = ns.Trackers
local Store, Days, Character = ns.Store, ns.Days, ns.Character

local Dungeons = T.Define({ id = "dungeons" })
-- Files this tracker needs. A file added in an update loads only after a full game
-- restart, not a /reload: without them the tracker stays off and says so (D-154).
Dungeons.requires = { "DungeonRun", "DungeonRules", "DungeonRepair", "DungeonSensors", "Wings" }

local function Run() return ns.DungeonRun end
local function Rules() return ns.DungeonRules end
local function S() return ns.DungeonSensors end

-- Exports kept for /fl verify, the timer, Sync and the tests.
function Dungeons.InGroup(members, key) return Rules().InGroup(members, key) end
function Dungeons.OtherDoor(a, b) return Rules().OtherDoor(a, b) end
function Dungeons.CopyOf(guid, mapID) return Rules().CopyOf(guid, mapID) end
function Dungeons.ResetName(message, template) return Rules().ResetName(message, template) end
function Dungeons.SampleOutside() return S().SampleOutside() end
Dungeons.MIN_RUN_SECONDS = 300

-- For /fl verify.
ns.DungeonJournalBosses = function(id) return S().JournalBosses(id) end
ns.DungeonJournalList = function() return S().JournalList() end
ns.DungeonJournalByName = function(name) return S().JournalByName(name) end
ns.DungeonFindLastBoss = function(name) return S().FindLastBoss(name) end

-- Mob XP and loot value for the open run (D-168), from Levels (kill XP), Gold (coins
-- looted) and Items (vendor value of what reached your bags).
function T.RunAdd(field, n)
    local run = T.IsActive("dungeons") and Store.char and Store.char.currentRun
    if not run or not ns.DungeonRun then return false end
    return Run().Add(run, field, n)
end

-- Doors learned on this account (D-151): ns.db.wingDoors[dungeon][wing] = { map, x, y }.
local function learnedDoors(name, create)
    local db = ns.db
    if not db or type(name) ~= "string" then return nil end
    local base = ns.Wings.Base(name)
    if create then
        db.wingDoors = db.wingDoors or {}
        db.wingDoors[base] = db.wingDoors[base] or {}
    end
    return db.wingDoors and db.wingDoors[base]
end
Dungeons.LearnedDoors = learnedDoors

local function setWing(run, wing, by)
    Run().SetWing(run, wing, by, (by == "boss" or by == "room") and run and run.door and learnedDoors(run.name, true) or nil)
end

-- The room the player stands in names the wing, for a run not sure of it yet.
local function roomWing(run)
    if not run or Run().WingConfirmed(run) or run.outside or not ns.Wings.Has(run.name) then return end
    setWing(run, ns.Wings.FromRoom(run.name, S().Room()), "room")
end

-- Who was in the run (D-113), to tell on coming back whether the leader is from it.
-- Not after the final boss: someone who joins then was not in the run.
local function noteMembers(run)
    if not run or run.outside or run.partyFrozen then return end
    run.members = run.members or {}
    for _, key in ipairs(S().MemberKeys()) do run.members[key] = true end
end

local function setParty(run, party)
    if #party == 0 then return end
    run.party = party
    run.role = S().MyRole() or run.role
end

local function countIfReady(run, t)
    if Run().BecameReal(run, t) then Store.Count("dungeonsEntered") end
end

-- The final boss (D-085), retried while the run has no boss list.
local RETRIES = 10
local function ensureLastBoss(run)
    if not run or run.lastBossID or run.lastBossName or (run.lookups or 0) >= RETRIES then return end
    run.lookups = (run.lookups or 0) + 1
    local last, count, how, lastName = S().FindLastBoss(run.name)
    if last ~= nil then run.lastBossID, run.bossCount, run.lookup, run.lastBossName = last or nil, count, how, lastName end
end

-- Is this kill the run's last boss? From the journal (by ID, or by name when it had no
-- ID), or our own final-boss list (D-086).
local function isLastBoss(run, encounterID, encounterName)
    if run.lastBossID and encounterID == run.lastBossID then return true end
    if run.lastBossName ~= nil and type(encounterName) == "string" and encounterName:lower() == run.lastBossName:lower() then
        return true
    end
    return ns.DungeonBosses.IsFinal(run.name, encounterName)
end

-- Opening and closing ------------------------------------------------------------------

local function closeRun(char)
    local run = char.currentRun
    if not run then return end
    local countNow, keep = Run().Close(run, Store.Now())
    if countNow then Store.Count("dungeonsEntered") end
    char.currentRun = nil
    if not keep then return end -- in and out: not a run
    char.dungeons[#char.dungeons + 1] = run
    Days.PruneList(char.dungeons, "entered", Store.Now(), Character.LIST_KEEP_SECONDS)
end

-- Did the run begin before we came in (D-127)?
function Dungeons.EntryCheck(run)
    if not run or run.started then return end
    local why = S().EntryState(run)
    if why then Run().MarkPartial(run, why) end
end

-- door: the door walked through, when known before (a run split on coming back).
local function startRun(char, t, name, instanceID, difficultyID, door)
    local lastBoss, bossCount, how, lastName = S().FindLastBoss(name)
    local run = Run().New(t, name, instanceID, difficultyID, {
        party = S().Party(), role = S().MyRole(),
        lastBossID = lastBoss, lastBossName = lastName, bossCount = bossCount, lookup = how,
        door = door or S().DoorNow(),
    })
    char.currentRun = run
    noteMembers(run)
    setWing(run, ns.Wings.FromDoor(name, run.door, learnedDoors(name)), "door") -- D-150
    roomWing(run)
    if S().InCombat("player") then run.combatIn = true end -- a mob followed you in (D-149)
    -- Did the run start before we came in? Now, and once more when the group's details
    -- have arrived. And ask group members who run the ledger when theirs began.
    Dungeons.EntryCheck(run)
    ns.Events.After(2, function() if Store.char and Store.char.currentRun == run then Dungeons.EntryCheck(run) end end)
    if ns.Sync and ns.Sync.AskStart then ns.Sync.AskStart(run) end
    return run
end

-- Came back, and it is another run: the old one ended when we last left, the new one
-- began on coming back. Returns the new run.
local function splitAtBack(run, why)
    local char = Store.char
    local backAt = run.backAt or Store.Now()
    run.lastSeen = run.seenBefore or run.lastSeen
    closeRun(char)
    local _, _, diff = S().Instance()
    local new = startRun(char, backAt, ns.Wings.Base(run.name), run.instanceID, diff or run.difficultyID, run.backDoor)
    new.lastSeen = Store.Now()
    new.splitBy = why
    return new
end

-- Back in the same run.
local function comeBack(run, t, door)
    run.outside = nil
    run.backAt, run.seenBefore, run.fightBack = t, run.lastSeen, nil
    run.backDoor, run.diedAt = door, nil
    if not run.door then run.door = door end
end

-- Sure it is the same run after coming back: no longer "back" (DungeonRules).
local function confirmBack(run)
    run.backAt, run.seenBefore, run.backDoor = nil, nil, nil
end

-- Just after a login or /reload the client can say "not in a dungeon" for a moment.
Dungeons.loginAt = nil
function Dungeons.JustLoggedIn()
    return Dungeons.loginAt ~= nil and Store.Now() - Dungeons.loginAt < Rules().LOGIN_GRACE
end

-- Where are we? Applies DungeonRules.OnEnter / OnLeave.
local function check()
    local char = Store.char
    local t = Store.Now()
    local name, instanceType, difficultyID, instanceID = S().Instance()
    local run = char.currentRun
    if instanceType == "party" then
        local door = S().DoorNow()
        local leader = run and run.outside and not Rules().RanBack(run) and S().LeaderKey() or nil
        local action, why = Rules().OnEnter(run, { instanceID = instanceID, now = t, leader = leader, door = door })
        if action == "start" or action == "close" then
            closeRun(char)
            local new = startRun(char, t, name, instanceID, difficultyID)
            new.splitBy = why
            return
        end
        if action == "back" or action == "split" then comeBack(run, t, door) end
        if action == "split" then
            splitAtBack(run, why)
            return
        end
        run.lastSeen = t
        countIfReady(run, t)
    elseif run then
        local action = Rules().OnLeave(run, t, Dungeons.JustLoggedIn())
        if action == "close" then
            closeRun(char)
        elseif action == "away" then
            run.outside = t
        end
    end
end

-- The timer's New button and /fl timer new (D-148): for when the ledger missed that a
-- new run began. Inside only. Back in with no boss since: the old run ends when we left
-- and the new one begins on coming back, its clock from the first fight since then.
-- Otherwise both now. Returns true, or false and why ("noRun" | "outside").
function Dungeons.NewRun()
    local char = Store.char
    local run = char and char.currentRun
    if not run then return false, "noRun" end
    local name, instanceType, difficultyID, instanceID = S().Instance()
    if instanceType ~= "party" or run.outside then return false, "outside" end
    if run.backAt and not Run().BossSinceBack(run) then
        local fight = run.fightBack
        local new = splitAtBack(run, "newRun")
        if fight and new.startTracked and not new.started then
            new.started, new.startedBy = fight, "newRun"
            if ns.Sync and ns.Sync.ShareStart then ns.Sync.ShareStart(new) end
        end
    else
        local t = Store.Now()
        run.lastSeen = t
        closeRun(char)
        startRun(char, t, name, instanceID, difficultyID).splitBy = "newRun"
    end
    if char.timerClosedFor then char.timerClosedFor = nil end
    return true
end

-- A group member's ledger says when this run began (D-127; Comms/Sync.lua).
function Dungeons.AdoptStart(name, at, partial, from)
    return Run().AdoptStart(Store.char and Store.char.currentRun, name, at, partial, from, Store.Now())
end

local function complete(run, how)
    if run.completed then return end
    countIfReady(run, Store.Now())
    if run.pending then -- completed without a kill (a reward) still makes it a run
        run.pending = nil
        Store.Count("dungeonsEntered")
    end
    run.completed, run.completedBy, run.completedAt = true, how, Store.Now()
    -- The group at the final boss is the run's group, frozen from here on.
    setParty(run, S().Party())
    run.partyFrozen = true
    -- Who was in the group at the final boss, in memory only: a name opt-in that
    -- arrives later may be filled in only for one of them.
    Dungeons.frozenWith = { entered = run.entered, names = S().PartyNames() }
    run.levelMax = Run().LevelMax(Store.char and Store.char.level, run.party)
    Store.Count("dungeonsCompleted")
    if ns.LeaderboardTab and ns.LeaderboardTab.CheckRun then
        ns.Events.After(2, function() pcall(ns.LeaderboardTab.CheckRun, run) end)
    end
end

-- Saved runs ---------------------------------------------------------------------------

-- Runs saved without a boss list (D-085): look it up by the dungeon's name, and if the
-- last boss is among the kills the run was completed (counted on that kill's day).
local REPAIR_VERSION = 3
function Dungeons.Repair(char)
    local fixed = 0
    for _, run in ipairs(char.dungeons or {}) do
        if not run.completed and #(run.bosses or {}) > 0 and (run.repairTried or 0) ~= REPAIR_VERSION then
            run.repairTried = REPAIR_VERSION
            local last, count, how, lastName = S().FindLastBoss(run.name, true) -- by name: not where we stand
            if last ~= nil then
                run.lastBossID, run.bossCount, run.lookup, run.lastBossName = last or nil, count, how, lastName
            end
            for _, b in ipairs(run.bosses) do
                if isLastBoss(run, b.id, b.name) then
                    run.completed, run.completedBy, run.completedAt = true, "lastBoss", b.at
                    Days.Add(char.days, Days.Key(b.at or Store.Now(), date), "dungeonsCompleted", 1)
                    fixed = fixed + 1
                    break
                end
            end
        end
    end
    return fixed
end

-- The once-only repairs of Core/DungeonRepair.lua, also callable one by one (tests).
local function repairCtx() return { dateFn = date, learnedFor = function(name) return learnedDoors(name) end } end
function Dungeons.DropBlips(char) return ns.DungeonRepair.DropBlips(char, date) end
function Dungeons.MergeSplits(char) return (ns.DungeonRepair.MergeSplits(char, date)) end
function Dungeons.FixStarts(char) return ns.DungeonRepair.FixStarts(char) end
function Dungeons.NameWings(char) return ns.DungeonRepair.NameWings(char, repairCtx().learnedFor) end

function Dungeons:OnLogin()
    -- Every character on this account, not only the one logging in.
    for _, c in pairs(ns.db.characters or {}) do ns.DungeonRepair.Apply(c, repairCtx()) end
    Dungeons.loginAt = Store.Now()
    check()
    Dungeons.Repair(Store.char)
    -- Where the player stands outside, for the wing door (D-147).
    if not Dungeons.sampler then
        Dungeons.sampler = ns.Events.Every(S().DOOR_SAMPLE, "dungeonDoor", S().SampleOutside) or true
    end
end

function Dungeons:OnTick()
    local run = Store.char.currentRun
    if not run then return end
    local _, instanceType = S().Instance()
    if instanceType == "party" and not run.outside then
        run.lastSeen = Store.Now()
        countIfReady(run, run.lastSeen)
        ensureLastBoss(run)
        noteMembers(run)
        roomWing(run)
    else
        check() -- outside: close the run once the time to come back has passed
    end
end

Dungeons.events.PLAYER_ENTERING_WORLD = function() check() end
Dungeons.events.ZONE_CHANGED_NEW_AREA = function() check() end

-- Group changes during a run. Joins always count; after the first boss, someone
-- leaving no longer shrinks the group; once completed the group is frozen, and only a
-- late name opt-in is filled in, for a player who was there at the final boss.
local function refreshParty()
    local run = Store.char and Store.char.currentRun
    if not run then return end
    noteMembers(run)
    local party = S().Party()
    if run.partyFrozen then
        local was = Dungeons.frozenWith
        local names = was and was.entered == run.entered and was.names or {}
        for _, p in ipairs(party) do
            if p.name and names[p.name] then
                for _, q in ipairs(run.party or {}) do
                    if not q.name and q.class == p.class and q.role == p.role then q.name = p.name break end
                end
            end
        end
        return
    end
    if #(run.bosses or {}) > 0 and #party < #(run.party or {}) then return end
    setParty(run, party)
end
Dungeons.events.GROUP_ROSTER_UPDATE = refreshParty
ns.DungeonsRefreshParty = refreshParty -- called when a party member's name opt-in arrives

-- GetInstanceInfo can report difficulty 0 on entry; the encounter events carry the real one.
local function noteDifficulty(run, difficultyID)
    difficultyID = T.Plain(difficultyID)
    if run and type(difficultyID) == "number" and difficultyID > 0 and (run.difficultyID or 0) == 0 then
        run.difficultyID = difficultyID
    end
end

-- The clock (D-126, D-127, D-149) ------------------------------------------------------
-- It starts at the first fight inside: you entering combat ("combat") or a kill by
-- your group ("kill"). A boss as the first fight means the way was cleared without you:
-- timed from entering and marked *, unless MASS_PULL_KILLS die in that fight ("massPull").
Dungeons.MASS_PULL_KILLS = 6
local function markStarted(run, at, how)
    if not run or run.started or run.outside then return end
    -- A run already going when the ledger was updated keeps counting from entering.
    if not run.startTracked then return end
    if how == "boss" then
        Run().MarkPartial(run, "boss")
        if run.partial == "boss" then run.bossFirst = { at = at or Store.Now(), kills = 0 } end
        return
    end
    run.started, run.startedBy = at or Store.Now(), how
    if ns.Sync and ns.Sync.ShareStart then ns.Sync.ShareStart(run) end
end

local function countFirstFightKill(run)
    local first = run and run.bossFirst
    if not first then return end
    first.kills = first.kills + 1
    if first.kills >= Dungeons.MASS_PULL_KILLS and run.partial == "boss" then
        run.partial, run.bossFirst = nil, nil
        run.started, run.startedBy = first.at, "massPull"
        if ns.Sync and ns.Sync.ShareStart then ns.Sync.ShareStart(run) end
    end
end

Dungeons.events.PLAYER_REGEN_ENABLED = function()
    local run = Store.char and Store.char.currentRun
    if run then run.bossFirst = nil end
end

Dungeons.events.PLAYER_REGEN_DISABLED = function()
    local run = Store.char and Store.char.currentRun
    markStarted(run, nil, "combat")
    -- The first fight since coming back in, for a new run started by hand (D-148).
    if run and run.backAt and not run.outside and not run.fightBack then run.fightBack = Store.Now() end
end

-- Bosses ---------------------------------------------------------------------------------

Dungeons.events.ENCOUNTER_START = function(_, encounterID, _, difficultyID)
    local run = Store.char.currentRun
    markStarted(run, nil, "boss")
    noteDifficulty(run, difficultyID)
    ensureLastBoss(run)
    -- The pull, for the fight length (D-104). A wipe and a new pull start it again.
    if run then run.pull = { id = T.Plain(encounterID), at = Store.Now() } end
end

Dungeons.events.ENCOUNTER_END = function(_, encounterID, encounterName, difficultyID, _, success)
    local run = Store.char.currentRun
    noteDifficulty(run, difficultyID)
    if not run then return end
    local pull = run.pull
    run.pull = nil
    if T.Plain(success) ~= 1 then return end
    encounterID, encounterName = T.Plain(encounterID), T.Plain(encounterName)
    -- Some events fire twice; by ID, or by name when there is no ID.
    if T.Dedupe("boss:" .. tostring(encounterID or encounterName), 10) then return end
    local t = Store.Now()
    local finals = #(ns.DungeonBosses.For(ns.Wings.Base(run.name)) or {})
    local action, why = Rules().OnBoss(run, encounterID, encounterName, finals)
    if action == "split" then
        run = splitAtBack(run, why)
    elseif action == "confirm" then
        confirmBack(run)
    end
    setWing(run, ns.Wings.FromBoss(run.name, encounterName), "boss") -- D-150
    -- Fight length: from this encounter's pull to the kill (D-104); nil without a pull.
    local fight = pull and pull.at and (pull.id == nil or pull.id == encounterID) and t - pull.at or nil
    if fight and (fight < 0 or fight > 3600) then fight = nil end
    markStarted(run, fight and (t - fight) or t, "boss")
    run.bosses[#run.bosses + 1] = { id = encounterID, name = encounterName, at = t, fight = fight }
    if not run.partyFrozen then setParty(run, S().Party()) end -- the group that killed this boss
    countIfReady(run, t)
    Store.Count("bossKills")
    if not run.lastBossID and not run.lastBossName then run.lookups = 0; ensureLastBoss(run) end
    if isLastBoss(run, encounterID, encounterName) then complete(run, "lastBoss") end
end

Dungeons.events.LFG_COMPLETION_REWARD = function()
    local run = Store.char.currentRun
    if run then complete(run, "finder") end
end

-- A reset by you or your group leader (D-111): the game says so only in a system line,
-- "<dungeon> has been reset." (INSTANCE_RESET_SUCCESS). The one chat event the ledger
-- reads: any line that is not that exact text is ignored at once.
Dungeons.events.CHAT_MSG_SYSTEM = function(_, message)
    local run = Store.char and Store.char.currentRun
    if not run then return end
    if ns.Compat.IsSecret(message) then return end
    local template = _G.INSTANCE_RESET_SUCCESS
    if ns.Compat.IsSecret(template) then return end
    local name = Rules().ResetName(message, template)
    if not name or not Run().SameDungeon(name, run.name) then return end
    run.wasReset = true
    check() -- outside (a reset fails with anyone inside): closes the run now
end

-- Which copy of the dungeon (D-112), from a creature's GUID (hidden inside Forever
-- dungeons, so there this never tells anything). Counts for /fl verify, this session.
Dungeons.lastCopy = nil
Dungeons.copyStats = {}
local function stat(key) Dungeons.copyStats[key] = (Dungeons.copyStats[key] or 0) + 1 end

local function seeCopy(guid, source)
    stat(source)
    local run = Store.char and Store.char.currentRun
    if not run then return stat("noRun") end
    if run.outside then return stat("outside") end
    if guid == nil then return stat("nilGuid") end
    if ns.Compat.IsSecret(guid) then return stat("secret") end
    if type(guid) ~= "string" then return stat("notText") end
    local copy = Rules().CopyOf(guid, run.instanceID)
    Dungeons.lastCopy = { copy = copy, guid = guid:match("^%a+%-%d+%-%d+%-(%d+)"), kind = guid:match("^(%a+)%-"),
        runMap = run.instanceID, at = Store.Now() }
    if not copy then return stat("notThisMap") end
    stat("ok")
    local action = Rules().OnCopy(run, copy)
    if action == "set" then
        run.copy = copy
    elseif action == "confirm" then
        confirmBack(run)
    elseif action == "split" then
        splitAtBack(run, "copy").copy = copy
    end
end

Dungeons.events.PARTY_KILL = function(_, _, target)
    seeCopy(target, "kill")
    local run = Store.char and Store.char.currentRun
    markStarted(run, nil, "kill")
    countFirstFightKill(run)
end
Dungeons.events.PLAYER_TARGET_CHANGED = function()
    if not (Store.char and Store.char.currentRun) then return end
    local ok, guid = ns.Compat.Try("UnitGUID", "target")
    if ok then seeCopy(guid, "target") else stat("guidFailed") end
end

Dungeons.events.PLAYER_DEAD = function()
    local run = Store.char.currentRun
    if run and not run.outside then
        run.deaths = run.deaths + 1 -- not a death out in the world
        run.diedAt = Store.Now()     -- to know a run back from the graveyard (D-152)
    end
end
