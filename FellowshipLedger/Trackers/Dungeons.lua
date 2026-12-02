-- Trackers/Dungeons.lua
-- Dungeon runs: entered and completed are counted separately. A run is completed
-- when the dungeon's last boss (from the encounter journal) dies, or when the
-- dungeon finder reports completion. Party make-up is stored as class and role only.
-- ENCOUNTER_END works on Forever (2026-11-05); the journal lookup by map did not on the
-- first run there, so it is retried and falls back to the dungeon's name (D-085).

local _, ns = ...
local T = ns.Trackers
local Store, Days, Character = ns.Store, ns.Days, ns.Character

local Dungeons = T.Define({ id = "dungeons" })
local RESUME_SECONDS = 1800 -- re-entering the same instance within this continues the run
local unitKey -- below

-- Core/Wings.lua (D-150), or a stand-in that knows no wings: a file added in an update
-- loads only after a full game restart, not a /reload, and runs must go on without it.
local NO_WINGS = {
    Base = function(name) return name end,
    Name = function(base) return base end,
    Has = function() return false end,
    FromDoor = function() return nil end,
    FromBoss = function() return nil end,
    FromRoom = function() return nil end,
    FromBosses = function() return nil end,
    Learn = function() return false end,
}
local function Wings() return ns.Wings or NO_WINGS end

-- Is this character ("Name" or "Name-Realm") one of my friends who runs the ledger
-- (has said hello)? Battle.net friends by the character they are on, character
-- friends by name.
local function isLedgerFriend(key)
    if not (key and ns.Friends and ns.Friends.byCharacter) then return false end
    local full = ns.Friends.FullName(key)
    local peer = full and ns.Friends.byCharacter[ns.Friends.Normalize(full)]
    local f = peer and ns.db.friends[peer.id]
    return f ~= nil and f.version ~= nil and not ns.Friends.IsBlocked(peer)
end

local function partySnapshot()
    local party = {}
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists(unit) then
            local class = T.Plain(select(2, UnitClass(unit)))
            local okRole, role = ns.Compat.Call("dungeons", "UnitGroupRolesAssigned", unit)
            local okPlayer, isPlayer = ns.Compat.Call("dungeons", "UnitIsPlayer", unit)
            -- A name is stored ONLY if that player runs the ledger and sent us their
            -- "share my name in dungeon records" opt-in (Comms/Sync.lua NAME note), or is
            -- one of my friends who runs the ledger (Leaderboard, D-115: `friend`; only
            -- these names are ever shared, and only with my friends).
            local name = T.Plain(UnitName(unit))
            local friend = isLedgerFriend(unitKey(unit))
            local okLevel, level = ns.Compat.Try("UnitLevel", unit)
            level = okLevel and T.Plain(level) or nil
            party[#party + 1] = {
                class = class,
                role = okRole and T.Plain(role) or nil,
                npc = (okPlayer and T.Plain(isPlayer) == false) or nil, -- follower-dungeon companion
                name = (friend or (ns.Sync and ns.Sync.IsOptedIn(name))) and name or nil,
                friend = friend or nil,
                level = (type(level) == "number" and level > 0) and level or nil,
            }
        end
    end
    return party
end

-- Your own role in the group (Austin, 2026-11-15: "With" showed no healer on a run
-- he healed). nil when solo, unassigned ("NONE") or unknown.
local function myRole()
    local ok, role = ns.Compat.Call("dungeons", "UnitGroupRolesAssigned", "player")
    role = ok and T.Plain(role) or nil
    if role == "TANK" or role == "HEALER" or role == "DAMAGER" then return role end
    return nil
end

-- The group as it is now, with your own role beside it.
local function setParty(run, party)
    if #party == 0 then return end
    run.party = party
    run.role = myRole() or run.role
end

-- "Name-Realm" (or "Name") of a unit, nil when unknown or secret.
function unitKey(unit)
    local ok, name, realm = ns.Compat.Try("UnitName", unit)
    name, realm = ok and T.Plain(name) or nil, ok and T.Plain(realm) or nil
    if type(name) ~= "string" or name == "" then return nil end
    -- Right after a login the client names group members "Unknown" until their data
    -- arrives (D-152): that is no name.
    local unknown = _G.UNKNOWNOBJECT
    if name == "Unknown" or (type(unknown) == "string" and not ns.Compat.IsSecret(unknown) and name == unknown) then return nil end
    return (type(realm) == "string" and realm ~= "") and (name .. "-" .. realm) or name
end

-- Is `key` one of the run's members? The realm is not always given (it can be missing
-- right after a login), so "Ann" and "Ann-Elsewhere" are the same person here (D-152).
function Dungeons.InGroup(members, key)
    if type(members) ~= "table" or type(key) ~= "string" then return false end
    if members[key] then return true end
    local short = key:match("^([^%-]+)")
    for k in pairs(members) do
        if type(k) == "string" and k:match("^([^%-]+)") == short then return true end
    end
    return false
end

-- Who was in the run (D-113): you and everyone in the group while you were inside.
-- Only to tell, when you come back in, whether the leader is from this run's group;
-- cleared when the run closes, never shared.
local function noteMembers(run)
    -- Frozen at the final boss: someone who joins afterwards was not in the run
    -- (Austin, 2026-11-15: a mage invited after the dungeon showed in its group).
    if not run or run.outside or run.partyFrozen then return end
    run.members = run.members or {}
    local me = unitKey("player")
    if me then run.members[me] = true end
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists(unit) then
            local key = unitKey(unit)
            if key then run.members[key] = true end
        end
    end
end

-- The group leader's key, or nil when solo, unknown or secret.
local function leaderKey()
    for _, unit in ipairs({ "player", "party1", "party2", "party3", "party4" }) do
        if unit == "player" or UnitExists(unit) then
            local ok, lead = ns.Compat.Call("dungeonLeader", "UnitIsGroupLeader", unit)
            if ok and T.Plain(lead) == true then return unitKey(unit) end
        end
    end
    return nil
end

-- Journal lookup of the final boss's encounter ID (D-085). First by the map you are
-- on; if that gives nothing (Forever's first Ragefire Chasm run, 2026-11-05), by the
-- dungeon's name in the journal's instance lists, which also works after the run.
-- Returns lastEncounterID, bossCount, how ("map" | "name") or nil.
-- The journal's bosses for an instance: { { name, journalID, encounterID } } in order.
-- The encounter ID (7th value) is what ENCOUNTER_END reports; some clients leave it
-- empty, so the boss's name is kept too and either can match (D-085).
function ns.DungeonJournalBosses(journalID)
    ns.Compat.Try("EJ_SelectInstance", journalID)
    local list = {}
    for i = 1, 40 do
        local ok, name, _, journalEncounterID, _, _, _, dungeonEncounterID = ns.Compat.Try("EJ_GetEncounterInfoByIndex", i, journalID)
        if not (ok and name) then ok, name, _, journalEncounterID, _, _, _, dungeonEncounterID = ns.Compat.Try("EJ_GetEncounterInfoByIndex", i) end
        if not (ok and T.Plain(name)) then break end
        list[#list + 1] = { name = T.Plain(name), journalID = T.Plain(journalEncounterID), encounterID = T.Plain(dungeonEncounterID) }
    end
    return list
end

local function journalBosses(journalID)
    local list = ns.DungeonJournalBosses(journalID)
    local last = list[#list]
    if not last then return nil end
    return last.encounterID or false, #list, last.name
end

-- Loose match: the journal's name and the instance name may differ in case or by a
-- prefix or suffix, so either containing the other counts.
local function sameDungeon(a, b)
    if type(a) ~= "string" or type(b) ~= "string" or a == "" or b == "" then return false end
    a, b = a:lower(), b:lower()
    return a == b or a:find(b, 1, true) ~= nil or b:find(a, 1, true) ~= nil
end

-- Every instance in the journal: { { journalID, name } } (for matching and /fl verify).
function ns.DungeonJournalList()
    local out = {}
    local okT, tiers = ns.Compat.Try("EJ_GetNumTiers")
    for tier = 1, (okT and type(tiers) == "number" and tiers > 0) and tiers or 1 do
        if okT then ns.Compat.Try("EJ_SelectTier", tier) end
        for _, raid in ipairs({ false, true }) do
            for i = 1, 200 do
                local ok, journalID, iname = ns.Compat.Try("EJ_GetInstanceByIndex", i, raid)
                if not ok or not journalID then break end
                out[#out + 1] = { journalID = T.Plain(journalID), name = T.Plain(iname) }
            end
        end
    end
    return out
end

function ns.DungeonJournalByName(name)
    if type(name) ~= "string" or name == "" then return nil end
    for _, e in ipairs(ns.DungeonJournalList()) do
        if sameDungeon(e.name, name) then return e.journalID end
    end
    return nil
end

-- Returns lastEncounterID (false when the journal has no ID for it), bossCount, how,
-- lastBossName; or nil when the journal does not know the dungeon.
local function findLastBoss(dungeonName)
    local ejFrame = _G.EncounterJournal
    if ejFrame and ejFrame.IsShown and ejFrame:IsShown() then return nil end -- don't disturb an open journal
    local okMap, mapID = ns.Compat.Try("C_Map.GetBestMapForUnit", "player")
    if okMap and mapID then
        local okJ, journalID = ns.Compat.Try("EJ_GetInstanceForMap", mapID)
        if okJ and journalID and journalID ~= 0 then
            local last, count, lastName = journalBosses(journalID)
            if last ~= nil then return last, count, "map", lastName end
        end
    end
    local journalID = ns.DungeonJournalByName(dungeonName)
    if journalID then
        local last, count, lastName = journalBosses(journalID)
        if last ~= nil then return last, count, "name", lastName end
    end
    return nil
end

-- Is this kill the run's last boss? By encounter ID, or by name when the journal had no ID.
-- Is this kill the run's last boss? From the journal (by encounter ID, or by name when
-- it had no ID), or from our own final-boss list (Core/DungeonBosses.lua, D-086), which
-- is what WoW Forever needs: its journal is empty.
local function isLastBoss(run, encounterID, encounterName)
    if run.lastBossID and encounterID == run.lastBossID then return true end
    if run.lastBossName ~= nil and type(encounterName) == "string" and encounterName:lower() == run.lastBossName:lower() then
        return true
    end
    return ns.DungeonBosses.IsFinal(run.name, encounterName)
end
ns.DungeonFindLastBoss = findLastBoss -- for /fl verify

-- Retry while the run has no boss list (the map can be unknown right at loading).
local RETRIES = 10
local function ensureLastBoss(run)
    if not run or run.lastBossID or run.lastBossName or (run.lookups or 0) >= RETRIES then return end
    run.lookups = (run.lookups or 0) + 1
    local last, count, how, lastName = findLastBoss(run.name)
    if last ~= nil then run.lastBossID, run.bossCount, run.lookup, run.lastBossName = last or nil, count, how, lastName end
end

-- A run counts once it lasts 5 minutes or a boss dies (Austin, 2026-11-06): walking in
-- and straight back out is not a run. Until then it is "pending": not counted, and
-- dropped if it ends that way. Runs saved before this have no pending flag.
local MIN_RUN_SECONDS = 300
local function qualifies(run, t)
    return #(run.bosses or {}) > 0 or (t - (run.entered or t)) >= MIN_RUN_SECONDS
end
local function countIfReady(run, t)
    if run and run.pending and qualifies(run, t) then
        run.pending = nil
        Store.Count("dungeonsEntered")
    end
end

local function closeRun(char)
    local run = char.currentRun
    if not run then return end
    run.left = run.lastSeen or Store.Now()
    run.duration = run.left - run.entered
    run.pull, run.outside, run.backAt, run.seenBefore, run.wasReset, run.copy = nil, nil, nil, nil, nil, nil
    run.door, run.maps, run.wingCheck, run.fightBack, run.backDoor = nil, nil, nil, nil, nil -- only while the run is open (D-147, D-148)
    run.diedAt = nil
    run.members = nil -- names are kept only while the run is open, never saved with it
    countIfReady(run, run.left)
    if run.pending then -- in and out: not a run
        char.currentRun = nil
        return
    end
    char.dungeons[#char.dungeons + 1] = run
    char.currentRun = nil
    Days.PruneList(char.dungeons, "entered", Store.Now(), Character.LIST_KEEP_SECONDS)
end

-- Not timed from the start (D-127, Austin: someone could clear to the boss and the
-- boss would give a 10 s clear). When no group member who runs the ledger saw the
-- start either, the run is marked (run.partial, a reason code), its clock counts from
-- entering, and it shows with a * and does not count for bests or as the timer's #1.
-- Reasons: "combat" a group member in this dungeon was already fighting when you came
-- in; "bossDead" the game says a boss here is already dead (saved dungeons only);
-- "boss" your first fight was a boss. A start shared by the group clears it.
function Dungeons.MarkPartial(run, why)
    if not run or run.partial or run.startShared then return end
    run.partial = why
    if not run.started then run.started, run.startedBy = run.entered, why end
end

-- At entering: a boss already dead, or a group member here already in combat.
function Dungeons.EntryCheck(run)
    if not run or run.started then return end
    -- GetInstanceLockTimeRemaining: lockTimeLeft, isPreviousInstance, encountersTotal, encountersComplete.
    local okL, _, _, _, done = ns.Compat.Try("GetInstanceLockTimeRemaining")
    done = okL and T.Plain(done) or nil
    if type(done) == "number" and done > 0 then return Dungeons.MarkPartial(run, "bossDead") end
    -- Is a group member in this dungeon? By map where the game gives one; Forever gives
    -- none inside dungeons (verify 2026-11-12), so else by the group roster's zone name
    -- (GetRaidRosterInfo: name, rank, subgroup, level, class, fileName, zone, ...).
    local okMe, mine = ns.Compat.Try("C_Map.GetBestMapForUnit", "player")
    mine = okMe and T.Plain(mine) or nil
    local here
    if not mine and run.name then
        here = {}
        local okN, n = ns.Compat.Try("GetNumGroupMembers")
        for i = 1, math.min(okN and T.Plain(n) or 0, 40) do
            local okR, name, _, _, _, _, _, zone = ns.Compat.Try("GetRaidRosterInfo", i)
            name, zone = okR and T.Plain(name) or nil, okR and T.Plain(zone) or nil
            if type(name) == "string" and zone == run.name then here[(name:match("^([^%-]+)"))] = true end
        end
    end
    for i = 1, 4 do
        local unit = "party" .. i
        local okE, exists = ns.Compat.Try("UnitExists", unit)
        if okE and T.Plain(exists) then
            local inside
            if mine then
                local okM, map = ns.Compat.Try("C_Map.GetBestMapForUnit", unit)
                inside = okM and T.Plain(map) == mine
            elseif here then
                local okU, name = ns.Compat.Try("UnitName", unit)
                name = okU and T.Plain(name) or nil
                inside = type(name) == "string" and here[name] == true
            end
            local okC, fighting = ns.Compat.Try("UnitAffectingCombat", unit)
            if inside and okC and T.Plain(fighting) == true then
                return Dungeons.MarkPartial(run, "combat")
            end
        end
    end
end

-- A group member's ledger says this run began at `at` (D-127; Comms/Sync.lua). The
-- earliest start heard wins; partial: their reason when they did not see it either.
-- Returns true when the start moved.
Dungeons.START_MAX_AGE = 7200
function Dungeons.AdoptStart(name, at, partial, from)
    local run = Store.char and Store.char.currentRun
    local now = Store.Now()
    if not (run and type(name) == "string" and Wings().Base(run.name) == Wings().Base(name) and not run.outside and type(at) == "number") then return false end
    if at > now + 5 or now - at > Dungeons.START_MAX_AGE then return false end
    if run.started and at >= run.started - 2 then
        -- About the same start, seen from the beginning by them: no mark.
        if not partial and run.partial and math.abs(at - run.started) <= 5 then run.partial, run.startShared = nil, from end
        return false
    end
    run.started, run.partial, run.startShared, run.startedBy = at, partial, from, "shared"
    return true
end

-- Another wing (D-147). Scarlet Monastery's four wings are one instance on Forever
-- (instance 189, one name), and its creature GUIDs are hidden, so going straight
-- from one wing into the next looked like coming back into the same run. As in
-- ForeverDungeonJournal (Systems/ScarletWing.lua), the wing shows two ways:
--   the map: each wing has its own (302 to 305), when the client reports it;
--   the door: the wings' portals stand side by side, about 0.007 of the Tirisfal
--   map apart, so where the player last stood outside names the door used.
-- Coming back in on a map this run never saw, or through another door, is a new
-- run. Dying and running back uses the same door and lands on the entrance map.
Dungeons.DOOR_APART = 0.0035 -- map distance between two doors (half the portals' gap)
Dungeons.DOOR_FRESH = 120    -- seconds: the last spot outside still names the door
Dungeons.DOOR_SAMPLE = 0.25  -- seconds between looks at where the player stands outside
Dungeons.lastOutside = nil   -- { map, x, y, at }: in memory only
Dungeons.DEATH_RELEASE = 900 -- seconds from a death to leaving that still counts as a release (D-152)

-- Two doors, { map, x, y }: true when both are known on the same map and far apart.
function Dungeons.OtherDoor(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or a.map == nil or a.map ~= b.map then return false end
    local dx, dy = (a.x or 0) - (b.x or 0), (a.y or 0) - (b.y or 0)
    return math.sqrt(dx * dx + dy * dy) > Dungeons.DOOR_APART
end

-- The door just walked through: the last spot outside, if recent.
local function doorNow()
    local p = Dungeons.lastOutside
    if not p or Store.Now() - (p.at or 0) > Dungeons.DOOR_FRESH then return nil end
    return { map = p.map, x = p.x, y = p.y }
end

-- Where the player stands outside (any dungeon's door is somewhere outside).
function Dungeons.SampleOutside()
    local okIn, inside = ns.Compat.Try("IsInInstance")
    if not okIn or T.Plain(inside) then return end
    local okMap, map = ns.Compat.Try("C_Map.GetBestMapForUnit", "player")
    map = okMap and T.Plain(map) or nil
    if type(map) ~= "number" then return end
    local okPos, pos = ns.Compat.Try("C_Map.GetPlayerMapPosition", map, "player")
    if not okPos or type(pos) ~= "table" or type(pos.GetXY) ~= "function" then return end
    local okXY, x, y = pcall(pos.GetXY, pos)
    x, y = okXY and T.Plain(x) or nil, okXY and T.Plain(y) or nil
    if type(x) ~= "number" or type(y) ~= "number" or (x <= 0 and y <= 0) then return end
    Dungeons.lastOutside = { map = map, x = x, y = y, at = Store.Now() }
end

-- The map the player is on now, or nil.
local function mapNow()
    local ok, id = ns.Compat.Try("C_Map.GetBestMapForUnit", "player")
    id = ok and T.Plain(id) or nil
    return type(id) == "number" and id > 0 and id or nil
end

-- Remember a map this run has been on (not while a wing check waits for the map).
local function noteMap(run)
    if not run or run.outside or run.wingCheck then return end
    local m = mapNow()
    if m then
        run.maps = run.maps or {}
        run.maps[m] = true
    end
end

-- Name the run by its wing (D-150): "Scarlet Monastery" -> "Scarlet Monastery: Library".
-- Once only; the final boss is then that wing's (Core/DungeonBosses.lua).
-- by: what told it, "door" | "boss" | "room" | "saved". The door is only a guess from
-- where the player stood outside: a boss or room of another wing corrects it while
-- the run has killed none of its wing's bosses (Austin, 2026-11-24: in the Library,
-- the timer showed the Graveyard).
local function wingConfirmed(run)
    if not run or not run.wing then return false end
    if run.wingBy ~= "door" then return true end
    for _, b in ipairs(run.bosses or {}) do
        if Wings().FromBoss(run.name, b.name) == run.wing then return true end
    end
    return false
end
Dungeons.WingConfirmed = wingConfirmed

-- Doors learned on this account (D-151): ns.db.wingDoors[dungeon][wing] = { map, x, y }.
local function learnedDoors(name, create)
    local db = ns.db
    if not db or type(name) ~= "string" then return nil end
    local base = Wings().Base(name)
    if create then
        db.wingDoors = db.wingDoors or {}
        db.wingDoors[base] = db.wingDoors[base] or {}
    end
    return db.wingDoors and db.wingDoors[base]
end
Dungeons.LearnedDoors = learnedDoors

local function setWing(run, wing, by)
    if not run or not wing then return end
    if run.wing ~= wing then
        if run.wing and (by == "door" or wingConfirmed(run)) then return end
        run.wing, run.wingBy = wing, by
        run.name = Wings().Name(Wings().Base(run.name), wing)
    elseif run.wingBy == "door" and by ~= "door" then
        run.wingBy = by -- the door's guess, now confirmed
    end
    -- A boss or the room says which wing: the door walked through is its door (D-151).
    if (by == "boss" or by == "room") and run.door then
        Wings().Learn(run.name, wing, run.door, learnedDoors(run.name, true))
    end
end
Dungeons.SetWing = setWing

-- The room the player stands in names the wing, for a run that has none yet.
local function roomWing(run)
    if not run or wingConfirmed(run) or run.outside or not Wings().Has(run.name) then return end
    local ok, room = ns.Compat.Try("GetSubZoneText")
    room = ok and T.Plain(room) or nil
    setWing(run, Wings().FromRoom(run.name, room), "room")
end

-- door: the door walked through, when known before (a run split on coming back).
local function startRun(char, t, name, instanceID, difficultyID, door)
    local lastBoss, bossCount, how, lastName = findLastBoss(name)
    char.currentRun = {
        name = name,
        instanceID = instanceID,
        difficultyID = difficultyID,
        entered = t,
        lastSeen = t,
        deaths = 0,
        bosses = {},
        party = partySnapshot(),
        role = myRole(),
        lastBossID = lastBoss or nil,
        lastBossName = lastName,
        bossCount = bossCount,
        lookup = how,
        lookups = 1,
        pending = true, -- counted as entered after 5 minutes or a boss kill
        startTracked = true, -- run.started is set at the first fight (D-126)
        door = door or doorNow(), -- the door walked through (D-147)
    }
    noteMembers(char.currentRun)
    local run = char.currentRun
    noteMap(run)
    setWing(run, Wings().FromDoor(name, run.door, learnedDoors(name)), "door") -- D-150
    roomWing(run)
    -- Already in combat on coming in (a mob followed you to the door)? D-149.
    local okC, fighting = ns.Compat.Try("UnitAffectingCombat", "player")
    if okC and T.Plain(fighting) == true then run.combatIn = true end
    -- Did the run start before we came in (D-127)? Now, and once more when the group's
    -- details have arrived. And ask group members who run the ledger when theirs began.
    Dungeons.EntryCheck(run)
    ns.Events.After(2, function() if Store.char and Store.char.currentRun == run then Dungeons.EntryCheck(run) end end)
    if ns.Sync and ns.Sync.AskStart then ns.Sync.AskStart(run) end
    return run
end

-- Leaving the dungeon only pauses the run (D-110): dying and running back, or going
-- out to repair, is still one run. Coming back into the same dungeon within
-- RESUME_SECONDS of last being inside continues it, completed or not (Austin,
-- 2026-11-08: a new run needs a reset or another leader's instance, D-112). It closes
-- when that time passes (checked here, each minute and at login), when another
-- dungeon is entered, on a reset line, or when coming back finds a new copy of the
-- dungeon (seeCopy) or a boss killed again.
local splitAtBack -- below

-- Back in: is this a map the run never saw (another wing, D-147)? Tried at once and
-- twice more, as the map can be unknown right after the loading screen.
Dungeons.WING_TRIES = 3
local function wingCheck(run)
    if not run or not run.wingCheck or not Store.char or Store.char.currentRun ~= run then return end
    local m = mapNow()
    if not m then
        run.wingCheck = run.wingCheck > 1 and run.wingCheck - 1 or nil
        return
    end
    run.wingCheck = nil
    if run.backAt and run.maps and next(run.maps) ~= nil and not run.maps[m] then
        splitAtBack(run, "map")
        return
    end
    noteMap(run)
end

local function check()
    local char = Store.char
    local t = Store.Now()
    local name, instanceType, difficultyID, _, _, _, _, instanceID = GetInstanceInfo()
    instanceType, instanceID = T.Plain(instanceType), T.Plain(instanceID)
    local run = char.currentRun
    if instanceType == "party" then
        -- Back in with a leader who was not in this run's group: their dungeon, so a new
        -- run (Austin, 2026-11-08; D-113). Solo or an unknown leader: no change.
        -- Back from a death (released, ran back from the graveyard): the same run, whatever
        -- the door or the leader's name says (D-152, Austin 2026-12-02: two deaths split a
        -- Library run in three).
        local ranBack = run and run.outside and run.diedAt and run.outside >= run.diedAt
            and run.outside - run.diedAt <= Dungeons.DEATH_RELEASE
        local lead = run and run.outside and not ranBack and leaderKey()
        local newLeader = lead and run.members and next(run.members) ~= nil and not Dungeons.InGroup(run.members, lead)
        if run and not run.wasReset and not newLeader and run.instanceID == instanceID and t - (run.lastSeen or run.entered) <= RESUME_SECONDS then
            if run.outside then
                -- Back in: remember when, in case a reset shows this is a new run.
                run.outside = nil
                run.backAt, run.seenBefore, run.fightBack = t, run.lastSeen, nil
                -- Through another door: another wing, a new run (D-147).
                local door = doorNow()
                run.backDoor = door
                run.diedAt = nil
                if not ranBack and Dungeons.OtherDoor(run.door, door) then
                    splitAtBack(run, "door")
                    return
                end
                if not run.door then run.door = door end
                -- On a map this run never saw: now, or once the map is known.
                run.wingCheck = Dungeons.WING_TRIES
                wingCheck(run)
                ns.Events.After(2, function() wingCheck(run) end)
                ns.Events.After(5, function() wingCheck(run) end)
            end
            run.lastSeen = t
            countIfReady(run, t)
            noteMap(run)
            return
        end
        local why = run and (run.wasReset and "reset" or newLeader and "leader" or run.instanceID == instanceID and "late" or nil)
        closeRun(char)
        local new = startRun(char, t, T.Plain(name), instanceID, T.Plain(difficultyID))
        new.splitBy = why -- why the last run of this dungeon ended here, for /fl verify and saved data
    elseif run then
        if run.wasReset or t - (run.lastSeen or run.entered) > RESUME_SECONDS then
            closeRun(char)
        elseif not run.outside and not Dungeons.JustLoggedIn() then
            run.outside = t
        end
    end
end

-- Just after a login or /reload the client can say "not in a dungeon" for a moment
-- while it is (Austin, 2026-12-02: a relog in the Library made coming back "in" under
-- an "Unknown" leader, so a new run and a short clear with no *). An open run is not
-- marked outside until LOGIN_GRACE has passed; the next check after that does it.
Dungeons.LOGIN_GRACE = 20
Dungeons.loginAt = nil
function Dungeons.JustLoggedIn()
    return Dungeons.loginAt ~= nil and Store.Now() - Dungeons.loginAt < Dungeons.LOGIN_GRACE
end

-- Coming back found a different dungeon: the old run ended when we last left, and a
-- new one began when we came back in. Returns the new run.
-- why: what told it ("door" | "map" | "boss" | "copy" | "newRun"), kept on the new run.
function splitAtBack(run, why)
    local char = Store.char
    local backAt = run.backAt
    run.lastSeen = run.seenBefore or run.lastSeen
    run.pull = nil
    closeRun(char)
    local _, _, diff = GetInstanceInfo()
    local new = startRun(char, backAt, Wings().Base(run.name), run.instanceID, T.Plain(diff) or run.difficultyID, run.backDoor)
    new.lastSeen = Store.Now()
    new.splitBy = why
    return new
end

-- The timer's "new run" button and /fl timer new (D-148): for when the ledger missed
-- that a new run began. Inside the dungeon only. Since coming back in with no boss
-- killed: the old run ends when we last left and the new one begins on coming back,
-- its clock from the first fight since then (or the next one). Otherwise both now.
-- Returns true, or false and why ("noRun" | "outside").
function Dungeons.NewRun()
    local char = Store.char
    local run = char and char.currentRun
    if not run then return false, "noRun" end
    local name, instanceType, difficultyID, _, _, _, _, instanceID = GetInstanceInfo()
    if T.Plain(instanceType) ~= "party" or run.outside then return false, "outside" end
    local bossSinceBack = false
    for _, b in ipairs(run.bosses or {}) do
        if run.backAt and (b.at or 0) >= run.backAt then bossSinceBack = true end
    end
    if run.backAt and not bossSinceBack then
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
        startRun(char, t, T.Plain(name), T.Plain(instanceID), T.Plain(difficultyID))
    end
    if char.timerClosedFor then char.timerClosedFor = nil end
    return true
end

local function complete(run, how)
    if run.completed then return end
    countIfReady(run, Store.Now())
    if run.pending then -- completed without a kill (a reward) still makes it a run
        run.pending = nil
        Store.Count("dungeonsEntered")
    end
    run.completed = true
    run.completedBy = how
    run.completedAt = Store.Now()
    -- The group at the final boss is the run's group: groups often break up before
    -- anyone leaves the dungeon (Austin, 2026-11-06). Frozen from here on.
    setParty(run, partySnapshot())
    run.partyFrozen = true
    -- Who was in the group at the final boss, in memory only (never saved): a name
    -- opt-in that arrives later may be filled in only for one of them.
    Dungeons.frozenWith = { entered = run.entered, names = {} }
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists(unit) then
            local ok, name = ns.Compat.Try("UnitName", unit)
            name = ok and T.Plain(name) or nil
            if type(name) == "string" then Dungeons.frozenWith.names[name] = true end
        end
    end
    -- The group's highest level at the final boss, for the Leaderboard's at-level
    -- filter (D-115). Unknown levels are left out; nil when none is known.
    local top = tonumber(Store.char and Store.char.level)
    for _, p in ipairs(run.party or {}) do
        if not p.npc and p.level and (not top or p.level > top) then top = p.level end
    end
    run.levelMax = top
    Store.Count("dungeonsCompleted")
    if ns.LeaderboardTab and ns.LeaderboardTab.CheckRun then
        ns.Events.After(2, function() pcall(ns.LeaderboardTab.CheckRun, run) end)
    end
end

Dungeons.MIN_RUN_SECONDS = MIN_RUN_SECONDS

-- Runs saved without a boss list (D-085): look the list up by the dungeon's name now,
-- and if the last boss is among the kills, the run was completed (counted on the day
-- of that kill).
local REPAIR_VERSION = 3
function Dungeons.Repair(char)
    local fixed = 0
    for _, run in ipairs(char.dungeons or {}) do
        -- repairTried: the version of this repair that last looked (3 = final-boss list, D-086).
        if not run.completed and #(run.bosses or {}) > 0 and (run.repairTried or 0) ~= REPAIR_VERSION then
            run.repairTried = REPAIR_VERSION
            local last, count, how, lastName = findLastBoss(run.name)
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

-- Take one off a run's day and session "entered" count.
local function uncount(char, at)
    local day = char.days and char.days[Days.Key(at or 0, date)]
    if day and (day.dungeonsEntered or 0) > 0 then day.dungeonsEntered = day.dungeonsEntered - 1 end
    for _, s in ipairs(char.sessions or {}) do
        local e = at or 0
        if s.counts and e >= (s.start or 0) and e <= (s.stop or e) then
            if (s.counts.dungeonsEntered or 0) > 0 then s.counts.dungeonsEntered = s.counts.dungeonsEntered - 1 end
            break
        end
    end
end

-- Once per character: drop saved runs from before the 5-minute rule that were only
-- a walk in and out (under 5 minutes, no boss, not completed), and take them back
-- off that day's and that session's "entered" count.
function Dungeons.DropBlips(char)
    if char.dungeonBlipsDropped then return 0 end
    char.dungeonBlipsDropped = true
    local dropped = 0
    local list = char.dungeons or {}
    for i = #list, 1, -1 do
        local run = list[i]
        if not run.completed and #(run.bosses or {}) == 0 and (run.duration or 0) < MIN_RUN_SECONDS then
            table.remove(list, i)
            dropped = dropped + 1
            uncount(char, run.entered)
        end
    end
    return dropped
end

-- Once per character (D-110): before 1.7.1, leaving the dungeon (a death and a
-- release, or going out to repair) closed the run, so coming back made a second one.
-- Join two saved runs of the same dungeon when the second began within
-- RESUME_SECONDS of the first ending, and no boss died in both (that would be a
-- reset, so two real runs). Pass 1 (1.7.1) joined only unfinished first halves; pass 2
-- (1.7.2, D-112) also joins going back in after the final boss. Pass 3 (1.14.9,
-- D-152) joins a run a relog split: on characters that had passes 1 and 2, only
-- pieces under SPLIT_GAP apart (the relog's loading screen), nothing else.
-- Pass 4 (same day): pass 3 skipped a piece still open at login (Austin's 6-minute
-- Library "clear"); a pass now waits while the open run could be the next piece.
local MERGE_PASS = 4
local SPLIT_GAP = 120
function Dungeons.MergeSplits(char)
    local done = char.dungeonSplitsMerged
    done = done == true and 1 or tonumber(done) or 0
    if done >= MERGE_PASS then return 0 end
    local maxGap = done >= 2 and SPLIT_GAP or RESUME_SECONDS
    local list = char.dungeons or {}
    local last, open = list[#list], char.currentRun
    if open and last and open.name == last.name and (open.entered or 0) - (last.left or 0) <= maxGap then
        return 0 -- the open run may be the next piece: wait until it is saved
    end
    char.dungeonSplitsMerged = MERGE_PASS
    local merged = 0
    -- Forwards, so each piece is compared with everything already joined before it.
    local i = 1
    while i < #list do
        local a, b = list[i], list[i + 1]
        local aEnd = a.left or ((a.entered or 0) + (a.duration or 0))
        local gap = (b.entered or 0) - aEnd
        local same = a.name ~= nil and a.name == b.name and (a.instanceID == nil or b.instanceID == nil or a.instanceID == b.instanceID)
        local repeated = false
        for _, x in ipairs(a.bosses or {}) do
            for _, y in ipairs(b.bosses or {}) do
                if (x.id ~= nil and x.id == y.id) or (x.id == nil and x.name ~= nil and x.name == y.name) then repeated = true end
            end
        end
        if same and gap >= 0 and gap <= maxGap and not repeated then
            for _, y in ipairs(b.bosses or {}) do a.bosses[#a.bosses + 1] = y end
            a.deaths = (a.deaths or 0) + (b.deaths or 0)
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
            if (a.difficultyID or 0) == 0 then a.difficultyID = b.difficultyID end
            table.remove(list, i + 1)
            uncount(char, b.entered)
            merged = merged + 1
        else
            i = i + 1
        end
    end
    return merged
end

-- Runs begun before the first-fight start (D-126) that a fight after an update gave a
-- start anyway (a build of 2026-11-12): back to counting from entering. Also any start
-- after a boss the run had already killed.
function Dungeons.FixStarts(char)
    local fixed = 0
    local runs = {}
    for _, r in ipairs(char.dungeons or {}) do runs[#runs + 1] = r end
    if char.currentRun then runs[#runs + 1] = char.currentRun end
    for _, r in ipairs(runs) do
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

-- Runs saved before wings were known (D-150): named by their wing from their bosses.
function Dungeons.NameWings(char)
    local runs = {}
    for _, r in ipairs(char.dungeons or {}) do runs[#runs + 1] = r end
    if char.currentRun then runs[#runs + 1] = char.currentRun end
    local named = 0
    for _, r in ipairs(runs) do
        if not r.wing and Wings().Has(r.name) then
            local names = {}
            for _, b in ipairs(r.bosses or {}) do names[#names + 1] = b.name end
            local w = Wings().FromBosses(r.name, names)
            if w then
                setWing(r, w, "saved")
            elseif r == char.currentRun then
                w = Wings().FromDoor(r.name, r.door, learnedDoors(r.name)) -- an open run with no boss yet: its door
                setWing(r, w, "door")
            end
            if w then named = named + 1 end
        end
    end
    return named
end

function Dungeons:OnLogin()
    -- Every character on this account, not only the one logging in: a character
    -- not played since the update would otherwise keep its old walk-in runs.
    for _, c in pairs(ns.db.characters or {}) do Dungeons.DropBlips(c); Dungeons.MergeSplits(c); Dungeons.FixStarts(c); Dungeons.NameWings(c) end
    Dungeons.loginAt = Store.Now()
    check()
    Dungeons.Repair(Store.char)
    -- Where the player stands outside, for the door of the next dungeon (D-147).
    if not Dungeons.sampler then
        Dungeons.sampler = ns.Events.Every(Dungeons.DOOR_SAMPLE, "dungeonDoor", Dungeons.SampleOutside) or true
    end
end

function Dungeons:OnTick()
    local run = Store.char.currentRun
    if run then
        local _, instanceType = GetInstanceInfo()
        if T.Plain(instanceType) == "party" and not run.outside then
            run.lastSeen = Store.Now()
            countIfReady(run, run.lastSeen)
            ensureLastBoss(run)
            noteMembers(run)
            noteMap(run)
            roomWing(run)
        else
            check() -- outside: close the run once the time to come back has passed
        end
    end
end

Dungeons.events.PLAYER_ENTERING_WORLD = function() check() end
Dungeons.events.ZONE_CHANGED_NEW_AREA = function() check() end

-- Group changes during a run. Joins always count (a late arrival was in the run);
-- after the first boss, someone leaving no longer shrinks the group; once the
-- run is completed the group is frozen, and only a name opt-in that arrives late
-- is filled in (matched by class and role), and only for a player who was in the
-- group at the final boss (Dungeons.frozenWith; after a /reload, none is filled in).
-- Before, a player of the same class and role who joined after the run took the
-- place of the one who left (Austin, 2026-11-15).
local function refreshParty()
    local run = Store.char and Store.char.currentRun
    if not run then return end
    noteMembers(run) -- a late arrival is part of this run's group
    local party = partySnapshot()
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

-- GetInstanceInfo reported difficulty 0 on entry in the retail run; the encounter
-- events carry the real difficulty, so fill it in from them.
local function noteDifficulty(run, difficultyID)
    difficultyID = T.Plain(difficultyID)
    if run and type(difficultyID) == "number" and difficultyID > 0 and (run.difficultyID or 0) == 0 then
        run.difficultyID = difficultyID
    end
end

-- The run's clock starts at the first fight inside (D-126, Austin: "the dungeon timer
-- shouldn't start until someone starts killing"): you entering combat or a kill by your
-- group. The clear time counts from here too. A boss as the first fight means the way
-- to it was cleared without you (D-127): the clock counts from entering, marked *.
-- A boss in the very first fight (Austin, 2026-11-12: "a major pull that has the boss
-- in the first pull with all the other trash"): marked and timed from entering at
-- first, but kills are counted until that fight ends. MASS_PULL_KILLS kills in it (the
-- boss and at least 5 others; bosses often come with a few adds, Austin) show a mass pull, not a cleared way: the mark goes and
-- the clock starts at the pull.
Dungeons.MASS_PULL_KILLS = 6
-- how: what started it, kept on the run as run.startedBy (D-149: "combat" the game
-- said you entered combat, "kill" something died, "boss" a boss pull). For telling
-- why a clock started when it should not have.
local function markStarted(run, at, how)
    if not run or run.started or run.outside then return end
    -- A run already going when the ledger was updated keeps counting from entering
    -- (Austin, 2026-11-12: updating mid-run started his clock again at the next fight).
    if not run.startTracked then return end
    if how == "boss" then
        Dungeons.MarkPartial(run, "boss")
        if run.partial == "boss" then run.bossFirst = { at = at or Store.Now(), kills = 0 } end
        return
    end
    run.started, run.startedBy = at or Store.Now(), how
    if ns.Sync and ns.Sync.ShareStart then ns.Sync.ShareStart(run) end
end
Dungeons.MarkStarted = markStarted

-- A kill during a first fight that began with a boss: enough of them, and it was a mass pull.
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

-- That first fight is over: no more counting.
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
    encounterID = T.Plain(encounterID)
    if T.Dedupe("boss:" .. tostring(encounterID), 10) then return end
    local t = Store.Now()
    -- A boss this run already killed died again: the dungeon was reset while we were
    -- out, so the old run ended when we left and a new one began when we came back.
    if run.backAt then
        local seen = false
        for _, b in ipairs(run.bosses) do
            if encounterID ~= nil and b.id == encounterID and (b.at or 0) < run.backAt then
                run = splitAtBack(run, "bossAgain")
                seen = nil
                break
            end
            if (encounterID ~= nil and b.id == encounterID) or (b.name ~= nil and b.name == T.Plain(encounterName)) then seen = true end
        end
        -- Back in after finishing a dungeon with wings (several final bosses), and a
        -- boss this run never killed died: another wing, so a new run (D-147). For
        -- when neither the map nor the door told the wings apart.
        -- Or a boss of another wing than the run's (D-150).
        local bossWing = Wings().FromBoss(run.name, T.Plain(encounterName))
        local otherWing = wingConfirmed(run) and bossWing ~= nil and bossWing ~= run.wing
        if seen == false and (otherWing or (run.completed and #(ns.DungeonBosses.For(Wings().Base(run.name)) or {}) > 1)) then
            run = splitAtBack(run, "boss")
        end
    end
    setWing(run, Wings().FromBoss(run.name, T.Plain(encounterName)), "boss") -- D-150
    -- Fight length: from this encounter's pull to the kill (D-104); nil without a pull.
    local fight = pull and pull.at and (pull.id == nil or pull.id == encounterID) and t - pull.at or nil
    if fight and (fight < 0 or fight > 3600) then fight = nil end
    markStarted(run, fight and (t - fight) or t, "boss")
    run.bosses[#run.bosses + 1] = { id = encounterID, name = T.Plain(encounterName), at = t, fight = fight }
    if not run.partyFrozen then
        setParty(run, partySnapshot()) -- the group that killed this boss
    end
    countIfReady(run, Store.Now())
    Store.Count("bossKills")
    if not run.lastBossID and not run.lastBossName then run.lookups = 0; ensureLastBoss(run) end
    if isLastBoss(run, encounterID, T.Plain(encounterName)) then complete(run, "lastBoss") end
end

Dungeons.events.LFG_COMPLETION_REWARD = function()
    local run = Store.char.currentRun
    if run then complete(run, "finder") end
end

-- A reset by you or by your group leader (D-111). The game says so only in a system
-- line, "<dungeon> has been reset." (INSTANCE_RESET_SUCCESS). This is the one chat
-- event the ledger reads (Austin, 2026-11-08): system messages only, never player
-- chat; every line that is not that exact text is ignored at once, and nothing from
-- it is kept but the fact that this run's dungeon was reset.
function Dungeons.ResetName(message, template)
    if type(message) ~= "string" or type(template) ~= "string" then return nil end
    local s, e = template:find("%s", 1, true)
    if not s then return nil end
    local function esc(x) return (x:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
    return message:match("^" .. esc(template:sub(1, s - 1)) .. "(.+)" .. esc(template:sub(e + 1)) .. "$")
end

Dungeons.events.CHAT_MSG_SYSTEM = function(_, message)
    local run = Store.char and Store.char.currentRun
    if not run then return end
    if ns.Compat.IsSecret(message) then return end
    local template = _G.INSTANCE_RESET_SUCCESS
    if ns.Compat.IsSecret(template) then return end
    local name = Dungeons.ResetName(message, template)
    if not name or not sameDungeon(name, run.name) then return end
    run.wasReset = true
    check() -- outside (it always is, a reset fails with anyone inside): closes the run now
end

-- Which copy of the dungeon we are in (D-112). A creature's GUID reads
-- Creature-0-<server>-<map>-<zoneUID>-<npcID>-<spawnUID>; the server and zone UID
-- name this copy. A reset (by anyone) or another leader's instance is a new copy,
-- so this needs no chat. Only creatures of this dungeon's map count; nothing but the
-- "<server>-<zoneUID>" pair is kept, and only while the run is open.
function Dungeons.CopyOf(guid, mapID)
    if type(guid) ~= "string" then return nil end
    local kind, server, map, zone = guid:match("^(%a+)%-%d+%-(%d+)%-(%d+)%-(%d+)%-")
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    if mapID ~= nil and tonumber(map) ~= mapID then return nil end
    return server .. "-" .. zone
end
Dungeons.lastCopy = nil -- for /fl verify: { copy, guidMap, runMap, at }
-- For /fl verify (Austin's 1.7.1 check saw no creature after two kills): how far each
-- creature got, by source and by the step that stopped it. Counts only, this session.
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
    local copy = Dungeons.CopyOf(guid, run.instanceID)
    Dungeons.lastCopy = { copy = copy, guid = guid:match("^%a+%-%d+%-%d+%-(%d+)"), kind = guid:match("^(%a+)%-"),
        runMap = run.instanceID, at = Store.Now() }
    if not copy then return stat("notThisMap") end
    stat("ok")
    if not run.copy then
        run.copy = copy
    elseif copy == run.copy then
        run.backAt, run.seenBefore = nil, nil -- back in the same copy: the same run
    elseif run.backAt then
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
