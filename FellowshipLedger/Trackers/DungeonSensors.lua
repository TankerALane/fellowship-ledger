-- Trackers/DungeonSensors.lua
-- What the game says about dungeons and the group, for Trackers/Dungeons.lua (2.0.0,
-- D-154): the group, the leader, the encounter journal, the door walked through, the
-- room, and whether a run had already begun on entering. Reading only; the decisions
-- are in Core/DungeonRules.lua.
--
-- Optional lookups use their own Compat feature names ("dungeonRole", "dungeonLeader"),
-- so one failing call turns off that detail only, never the whole dungeons tracker
-- (Trackers.IsActive checks the tracker's own id).

local _, ns = ...
local T = ns.Trackers
local Store = ns.Store

local S = {}
ns.DungeonSensors = S

local function plain(v) return T.Plain(v) end

-- The four party units that exist now.
function S.PartyUnits()
    local out = {}
    for i = 1, 4 do
        local unit = "party" .. i
        local ok, exists = ns.Compat.Try("UnitExists", unit)
        if ok and plain(exists) then out[#out + 1] = unit end
    end
    return out
end

-- "Name-Realm" (or "Name") of a unit, nil when unknown, secret or not loaded yet
-- ("Unknown" right after a login, D-152).
function S.UnitKey(unit)
    local ok, name, realm = ns.Compat.Try("UnitName", unit)
    name, realm = ok and plain(name) or nil, ok and plain(realm) or nil
    if type(name) ~= "string" or name == "" then return nil end
    local unknown = _G.UNKNOWNOBJECT
    if name == "Unknown" or (type(unknown) == "string" and not ns.Compat.IsSecret(unknown) and name == unknown) then return nil end
    return (type(realm) == "string" and realm ~= "") and (name .. "-" .. realm) or name
end

-- Is this character one of my friends who runs the ledger (has said hello)?
local function isLedgerFriend(key)
    if not (key and ns.Friends and ns.Friends.byCharacter) then return false end
    local full = ns.Friends.FullName(key)
    local peer = full and ns.Friends.byCharacter[ns.Friends.Normalize(full)]
    local f = peer and ns.db.friends[peer.id]
    return f ~= nil and f.version ~= nil and not ns.Friends.IsBlocked(peer)
end

-- The group: class and role only. A name is kept ONLY for a player who runs the ledger
-- and opted in (the NAME note), or one of my ledger friends (D-115).
function S.Party()
    local party = {}
    for _, unit in ipairs(S.PartyUnits()) do
        local class = plain(select(2, UnitClass(unit)))
        local okRole, role = ns.Compat.Call("dungeonRole", "UnitGroupRolesAssigned", unit)
        local okPlayer, isPlayer = ns.Compat.Call("dungeonRole", "UnitIsPlayer", unit)
        local name = plain(UnitName(unit))
        local friend = isLedgerFriend(S.UnitKey(unit))
        local okLevel, level = ns.Compat.Try("UnitLevel", unit)
        level = okLevel and plain(level) or nil
        party[#party + 1] = {
            class = class,
            role = okRole and plain(role) or nil,
            npc = (okPlayer and plain(isPlayer) == false) or nil, -- follower-dungeon companion
            name = (friend or (ns.Sync and ns.Sync.IsOptedIn(name))) and name or nil,
            friend = friend or nil,
            level = (type(level) == "number" and level > 0) and level or nil,
        }
    end
    return party
end

-- Your own role, or nil when solo, unassigned or unknown.
function S.MyRole()
    local ok, role = ns.Compat.Call("dungeonRole", "UnitGroupRolesAssigned", "player")
    role = ok and plain(role) or nil
    if role == "TANK" or role == "HEALER" or role == "DAMAGER" then return role end
    return nil
end

-- Names of the group now (you included), for the run's members (D-113).
function S.MemberKeys()
    local out = {}
    local me = S.UnitKey("player")
    if me then out[#out + 1] = me end
    for _, unit in ipairs(S.PartyUnits()) do
        local key = S.UnitKey(unit)
        if key then out[#out + 1] = key end
    end
    return out
end

-- Plain names of the party now (for the group at the final boss, in memory only).
function S.PartyNames()
    local out = {}
    for _, unit in ipairs(S.PartyUnits()) do
        local ok, name = ns.Compat.Try("UnitName", unit)
        name = ok and plain(name) or nil
        if type(name) == "string" then out[name] = true end
    end
    return out
end

-- The group leader's key, or nil when solo, unknown or secret.
function S.LeaderKey()
    for _, unit in ipairs({ "player", "party1", "party2", "party3", "party4" }) do
        local okE, exists = true, true
        if unit ~= "player" then okE, exists = ns.Compat.Try("UnitExists", unit) end
        if okE and plain(exists) then
            local ok, lead = ns.Compat.Call("dungeonLeader", "UnitIsGroupLeader", unit)
            if ok and plain(lead) == true then return S.UnitKey(unit) end
        end
    end
    return nil
end

function S.InCombat(unit)
    local ok, fighting = ns.Compat.Try("UnitAffectingCombat", unit or "player")
    return ok and plain(fighting) == true
end

-- The instance: name, type, difficultyID, instanceID (plain values).
function S.Instance()
    local name, instanceType, difficultyID, _, _, _, _, instanceID = GetInstanceInfo()
    return plain(name), plain(instanceType), plain(difficultyID), plain(instanceID)
end

-- The map the player is on, or nil.
function S.MapNow()
    local ok, id = ns.Compat.Try("C_Map.GetBestMapForUnit", "player")
    id = ok and plain(id) or nil
    return type(id) == "number" and id > 0 and id or nil
end

function S.Room()
    local ok, room = ns.Compat.Try("GetSubZoneText")
    return ok and plain(room) or nil
end

-- The encounter journal (D-085) ---------------------------------------------------------

-- The journal's bosses for an instance: { { name, journalID, encounterID } } in order.
function S.JournalBosses(journalID)
    ns.Compat.Try("EJ_SelectInstance", journalID)
    local list = {}
    for i = 1, 40 do
        local ok, name, _, journalEncounterID, _, _, _, dungeonEncounterID = ns.Compat.Try("EJ_GetEncounterInfoByIndex", i, journalID)
        if not (ok and name) then ok, name, _, journalEncounterID, _, _, _, dungeonEncounterID = ns.Compat.Try("EJ_GetEncounterInfoByIndex", i) end
        if not (ok and plain(name)) then break end
        list[#list + 1] = { name = plain(name), journalID = plain(journalEncounterID), encounterID = plain(dungeonEncounterID) }
    end
    return list
end

-- Every instance in the journal: { { journalID, name } }.
function S.JournalList()
    local out = {}
    local okT, tiers = ns.Compat.Try("EJ_GetNumTiers")
    for tier = 1, (okT and type(tiers) == "number" and tiers > 0) and tiers or 1 do
        if okT then ns.Compat.Try("EJ_SelectTier", tier) end
        for _, raid in ipairs({ false, true }) do
            for i = 1, 200 do
                local ok, journalID, iname = ns.Compat.Try("EJ_GetInstanceByIndex", i, raid)
                if not ok or not journalID then break end
                out[#out + 1] = { journalID = plain(journalID), name = plain(iname) }
            end
        end
    end
    return out
end

function S.JournalByName(name)
    if type(name) ~= "string" or name == "" then return nil end
    for _, e in ipairs(S.JournalList()) do
        if ns.DungeonRun.SameDungeon(e.name, name) then return e.journalID end
    end
    return nil
end

local function lastOf(journalID)
    local list = S.JournalBosses(journalID)
    local last = list[#list]
    if not last then return nil end
    return last.encounterID or false, #list, last.name
end

-- The dungeon's final boss: lastEncounterID (false when the journal has no ID),
-- bossCount, how ("map" | "name"), lastBossName; or nil. byNameOnly: for a saved run,
-- whose dungeon is not where the player stands now.
function S.FindLastBoss(dungeonName, byNameOnly)
    local ejFrame = _G.EncounterJournal
    if ejFrame and ejFrame.IsShown and ejFrame:IsShown() then return nil end -- don't disturb an open journal
    if not byNameOnly then
        local mapID = S.MapNow()
        if mapID then
            local okJ, journalID = ns.Compat.Try("EJ_GetInstanceForMap", mapID)
            if okJ and journalID and journalID ~= 0 then
                local last, count, lastName = lastOf(journalID)
                if last ~= nil then return last, count, "map", lastName end
            end
        end
    end
    local journalID = S.JournalByName(dungeonName)
    if journalID then
        local last, count, lastName = lastOf(journalID)
        if last ~= nil then return last, count, "name", lastName end
    end
    return nil
end

-- Had the run begun before we came in (D-127)? Returns a partial reason or nil:
-- "bossDead" the game says a boss here is already dead; "combat" a group member in
-- this dungeon is already fighting.
function S.EntryState(run)
    local okL, _, _, _, done = ns.Compat.Try("GetInstanceLockTimeRemaining")
    done = okL and plain(done) or nil
    if type(done) == "number" and done > 0 then return "bossDead" end
    -- Is a group member in this dungeon? By map where the game gives one; Forever gives
    -- none inside dungeons, so else by the group roster's zone name.
    local mine = S.MapNow()
    local here
    if not mine and run.name then
        here = {}
        local okN, n = ns.Compat.Try("GetNumGroupMembers")
        for i = 1, math.min(okN and plain(n) or 0, 40) do
            local okR, name, _, _, _, _, _, zone = ns.Compat.Try("GetRaidRosterInfo", i)
            name, zone = okR and plain(name) or nil, okR and plain(zone) or nil
            if type(name) == "string" and zone == run.name then here[(name:match("^([^%-]+)"))] = true end
        end
    end
    for _, unit in ipairs(S.PartyUnits()) do
        local inside
        if mine then
            local okM, map = ns.Compat.Try("C_Map.GetBestMapForUnit", unit)
            inside = okM and plain(map) == mine
        elseif here then
            local okU, name = ns.Compat.Try("UnitName", unit)
            name = okU and plain(name) or nil
            inside = type(name) == "string" and here[name] == true
        end
        if inside and S.InCombat(unit) then return "combat" end
    end
    return nil
end

-- The door walked through (D-147) ---------------------------------------------------------

S.DOOR_FRESH = 120    -- seconds: the last spot outside still names the door
S.DOOR_SAMPLE = 0.25  -- seconds between looks at where the player stands outside
S.lastOutside = nil   -- { map, x, y, at }: in memory only

-- Where the player stands outside, only on a map with wing doors (Tirisfal Glades for
-- Scarlet Monastery): nowhere else does the door matter.
function S.SampleOutside()
    local okIn, inside = ns.Compat.Try("IsInInstance")
    if not okIn or plain(inside) then return end
    local map = S.MapNow()
    if not map or not (ns.Wings and ns.Wings.IsDoorMap(map)) then return end
    local okPos, pos = ns.Compat.Try("C_Map.GetPlayerMapPosition", map, "player")
    if not okPos or type(pos) ~= "table" or type(pos.GetXY) ~= "function" then return end
    local okXY, x, y = pcall(pos.GetXY, pos)
    x, y = okXY and plain(x) or nil, okXY and plain(y) or nil
    if type(x) ~= "number" or type(y) ~= "number" or (x <= 0 and y <= 0) then return end
    S.lastOutside = { map = map, x = x, y = y, at = Store.Now() }
end

-- The door just walked through: the last spot outside, if recent.
function S.DoorNow()
    local p = S.lastOutside
    if not p or Store.Now() - (p.at or 0) > S.DOOR_FRESH then return nil end
    return { map = p.map, x = p.x, y = p.y }
end
