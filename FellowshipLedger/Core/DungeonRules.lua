-- Core/DungeonRules.lua
-- PURE: no WoW globals. When a dungeon run continues, splits or closes: one state
-- machine (2.0.0, D-154; docs/ARCHITECTURE.md "Dungeon runs"). Before 2.0.0 these rules
-- were spread through Trackers/Dungeons.lua and grew one release at a time (D-110 to
-- D-113, D-147, D-152).
--
-- States of the open run (char.currentRun):
--   none    no open run
--   inside  in the dungeon
--   away    left it (run.outside = when); paused, not over (D-110)
--   back    came back in (run.backAt) and not yet sure it is the same copy; ends when
--           a creature of the same copy is seen or a boss this run never killed dies
-- A closed run is moved to char.dungeons and never changes again.
--
-- Each function takes the run and what the game said, and returns what to do; the
-- caller (Trackers/Dungeons.lua) does it. Every split or close carries a reason
-- (run.splitBy on the new run): reset, late, leader, door, bossAgain, boss, copy,
-- newRun. A different dungeon closes the run with no reason.

local _, ns = ...

local Rules = {}
ns.DungeonRules = Rules

Rules.DEATH_RELEASE = 900 -- seconds from a death to leaving that still counts as a release (D-152)
Rules.LOGIN_GRACE = 20    -- seconds after a login when "not in a dungeon" is not believed (D-152)

local function Run() return ns.DungeonRun end

function Rules.State(run)
    if not run then return "none" end
    if run.outside then return "away" end
    if run.backAt then return "back" end
    return "inside"
end

-- Evidence ------------------------------------------------------------------------------

-- Is `key` one of the run's members? "Ann" and "Ann-Elsewhere" are the same person:
-- the realm can be missing right after a login (D-152).
function Rules.InGroup(members, key)
    if type(members) ~= "table" or type(key) ~= "string" then return false end
    if members[key] then return true end
    local short = key:match("^([^%-]+)")
    for k in pairs(members) do
        if type(k) == "string" and k:match("^([^%-]+)") == short then return true end
    end
    return false
end

-- Two doors { map, x, y }: true when both are known on the same map and further apart
-- than half the gap between two Scarlet Monastery portals (D-147).
function Rules.OtherDoor(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or a.map == nil or a.map ~= b.map then return false end
    local dx, dy = (a.x or 0) - (b.x or 0), (a.y or 0) - (b.y or 0)
    local radius = ns.Wings and ns.Wings.DOOR_RADIUS or 0.0035
    return math.sqrt(dx * dx + dy * dy) > radius
end

-- Which copy of the dungeon a creature's GUID is from (D-112): Creature-0-<server>-
-- <map>-<zoneUID>-..., "<server>-<zoneUID>". Only creatures of mapID count.
function Rules.CopyOf(guid, mapID)
    if type(guid) ~= "string" then return nil end
    local kind, server, map, zone = guid:match("^(%a+)%-%d+%-(%d+)%-(%d+)%-(%d+)%-")
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    if mapID ~= nil and tonumber(map) ~= mapID then return nil end
    return server .. "-" .. zone
end

-- The dungeon named by the game's "<dungeon> has been reset." line (D-111), or nil.
function Rules.ResetName(message, template)
    if type(message) ~= "string" or type(template) ~= "string" then return nil end
    local s, e = template:find("%s", 1, true)
    if not s then return nil end
    local function esc(x) return (x:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
    return message:match("^" .. esc(template:sub(1, s - 1)) .. "(.+)" .. esc(template:sub(e + 1)) .. "$")
end

-- Did the player leave because they died in the run (released, then ran back)?
function Rules.RanBack(run)
    return run ~= nil and run.outside ~= nil and run.diedAt ~= nil and run.outside >= run.diedAt
        and run.outside - run.diedAt <= Rules.DEATH_RELEASE
end

-- Transitions ---------------------------------------------------------------------------

-- In a dungeon (an instance of type "party"). e = { instanceID, now, leader (key or
-- nil), door ({ map, x, y } or nil) }. Returns action, why:
--   "start"           no open run: start one
--   "close", why      close the open run and start a new one now
--   "stay"            still inside the same run
--   "back"            came back into the same run
--   "split", why      came back, but it is another run: it began on coming back
-- The rules, in order:
--   1. the run's dungeon was reset (the reset line)          close  "reset"
--   2. another dungeon                                        close  (no reason)
--   3. more than RESUME_SECONDS since last inside             close  "late"
--   4. never left                                             stay
--   5. left because they died, and ran back                   back   (whatever else says)
--   6. a leader who was not in the run's group                close  "leader" (D-113)
--   7. through another wing's door                            split  "door"   (D-147)
--   8. otherwise                                              back
function Rules.OnEnter(run, e)
    if not run then return "start" end
    if run.wasReset then return "close", "reset" end
    if run.instanceID ~= e.instanceID then return "close", nil end
    if e.now - (run.lastSeen or run.entered) > Run().RESUME_SECONDS then return "close", "late" end
    if not run.outside then return "stay" end
    if Rules.RanBack(run) then return "back" end
    if e.leader and run.members and next(run.members) ~= nil and not Rules.InGroup(run.members, e.leader) then
        return "close", "leader"
    end
    if Rules.OtherDoor(run.door, e.door) then return "split", "door" end
    return "back"
end

-- Not in a dungeon. Returns "close" (the time to come back is over, or it was reset),
-- "away" (just left: pause it) or nil (nothing to do). justLoggedIn: the client can say
-- "not in a dungeon" for a moment after a login while it is (D-152).
function Rules.OnLeave(run, now, justLoggedIn)
    if not run then return nil end
    if run.wasReset or now - (run.lastSeen or run.entered) > Run().RESUME_SECONDS then return "close" end
    if not run.outside and not justLoggedIn then return "away" end
    return nil
end

-- A boss died. finals: how many final bosses the dungeon has (several for one with
-- wings). Returns "split", why; or "confirm" (back, and this is the same run); or nil.
--   a boss this run killed before it came back died again: it was reset   "bossAgain"
--   a boss of another wing than the run's confirmed one                   "boss" (D-150)
--   back in a finished dungeon with wings, a boss this run never killed   "boss" (D-147)
function Rules.OnBoss(run, id, name, finals)
    if not (run and run.backAt) then return nil end
    local seen = false
    for _, b in ipairs(run.bosses or {}) do
        if id ~= nil and b.id == id and (b.at or 0) < run.backAt then return "split", "bossAgain" end
        if (id ~= nil and b.id == id) or (b.name ~= nil and b.name == name) then seen = true end
    end
    if seen then return nil end
    local W = ns.Wings
    local bossWing = W and W.FromBoss(run.name, name)
    if Run().WingConfirmed(run) and bossWing ~= nil and bossWing ~= run.wing then return "split", "boss" end
    if run.completed and (finals or 0) > 1 then return "split", "boss" end
    return "confirm"
end

-- A creature of this dungeon was seen; copy from CopyOf. Returns "set" (first copy
-- seen), "confirm" (the same copy: back in the same run), "split" (back in a new copy:
-- a reset or another leader's instance, D-112) or nil.
function Rules.OnCopy(run, copy)
    if not run or run.outside or not copy then return nil end
    if not run.copy then return "set" end
    if copy == run.copy then return run.backAt and "confirm" or nil end
    if run.backAt then return "split" end
    return nil
end
