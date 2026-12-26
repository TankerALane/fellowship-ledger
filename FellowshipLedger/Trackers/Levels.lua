-- Trackers/Levels.lua
-- Time per level (active and total), XP per hour, zone, kills per level, XP gained.
-- Confirmed on retail: PLAYER_LEVEL_UP's first argument is the new level;
-- PLAYER_XP_UPDATE fires with "player".

local _, ns = ...
local L = ns.L
local T = ns.Trackers
local Store, Format = ns.Store, ns.Format

local lastXP, lastXPMax

-- Where XP came from (D-120). Seconds from GetTime (fractions matter here), else time().
local sources
local function clock()
    if type(GetTime) == "function" then
        local ok, t = pcall(GetTime)
        if ok and type(t) == "number" then return t end
    end
    return Store.Now()
end
-- Count each change, and keep it per level too (char.levelXP[level][source], D-120).
local function apply(changes)
    local char = Store.char
    for _, c in ipairs(changes) do
        Store.Count(c[1], c[2])
        local level, src = c[3], c[1]:match("^xp_(%a+)$")
        if char and type(level) == "number" and src then
            char.levelXP = char.levelXP or {}
            local t = char.levelXP[level] or {}
            char.levelXP[level] = t
            t[src] = math.max(0, (t[src] or 0) + c[2])
        end
        if src == "kill" and T.RunAdd then T.RunAdd("xp", c[2]) end -- Mob XP for the open run (D-168)
    end
end
-- A quest turn-in or discovery with its XP, or a kill by you or your group (Quests,
-- Extras). Safe to call before login and when the levels tracker is off.
function T.XPMark(kind, amount)
    if not (Store.char and ns.XPSources) then return end
    sources = sources or ns.XPSources.New()
    apply(ns.XPSources.Mark(sources, kind, amount, clock()))
end

local function newStart(char, level, partial)
    local clock = char.clock
    char.levelStart = {
        level = level,
        played = clock.played,
        active = clock.active,
        at = Store.Now(),
        kills = char.kills.total,
        xpMax = T.Plain(UnitXPMax("player")),
        -- partial: we did not see the start of this level, so its time is incomplete
        partial = partial or nil,
    }
end

local Levels = T.Define({ id = "levels" })

-- How far through the level, in thousandths (1.14.5, D-145), for the level ring. Kept
-- on the character (char.xpp) and shared with friends; nil at the level cap.
function Levels.SaveProgress(char, xp, xpMax, level)
    if not char then return end
    local maxLevel = ns.Merge and ns.Merge.maxLevel
    if type(xp) ~= "number" or type(xpMax) ~= "number" or xpMax <= 0 or (maxLevel and (level or 0) >= maxLevel) then
        char.xpp = nil
        return
    end
    char.xpp = math.max(0, math.min(999, math.floor(xp * 1000 / xpMax)))
end

-- Rested XP (2.0.0, D-155) ---------------------------------------------------------------
-- Read when logging in and out, on XP gains, and when the game says rested XP or resting
-- changed. Its own Compat features ("rested" for the lookups, "restedEvents" for the two
-- events), so a client without them loses rested XP only.

local lowState = {}         -- "about to run out": told this session (Rested.LowDue)
Levels.restedCheck = nil    -- at login: the estimate from the last logout and the reading (x:rested.rate)
local fullCheckAt = 0

local function notifyLow()
    if ns.db.settings.restedLow == false then return end
    ns.Toast.Show(L.REST_LOW_TITLE, { L.REST_LOW_TEXT }, { kind = "you", label = L.NOTICE_K_RESTED })
end

function Levels.SaveRested(char)
    if not char or ns.Compat.IsDisabled("rested") then return end
    local level = T.Plain(UnitLevel("player")) or char.level
    local maxLevel = ns.Merge and ns.Merge.maxLevel
    if maxLevel and (level or 0) >= maxLevel then
        char.rested = nil
        return
    end
    local ok, rested = ns.Compat.Call("rested", "GetXPExhaustion")
    if not ok then return end
    local okR, resting = ns.Compat.Call("rested", "IsResting")
    local before = char.rested and tonumber(char.rested.p)
    -- Well Rested (WoW Forever Legacy, D-167): the account's bonus raises the cap.
    local bonus = ns.Legacy and ns.Legacy.RestedBonus(ns.Legacy.Newest(ns.db.characters)) or 0
    local rec = ns.Rested.Record(T.Plain(rested), T.Plain(UnitXPMax("player")), Store.Now(), okR and T.Plain(resting) == true, bonus)
    if not rec then return end
    char.rested = rec
    if ns.Rested.LowDue(lowState, before, rec.p) then notifyLow() end
end

-- My other characters that filled up while I play this one: one notice for them all.
function Levels.CheckFull(now)
    if ns.db.settings.restedFull == false then return end
    local keys = ns.Rested.NewlyFull(ns.db.characters, Store.key, now)
    if #keys == 0 then return end
    local names = {}
    for _, key in ipairs(keys) do
        local c = ns.db.characters[key]
        c.rested.told = c.rested.at
        names[#names + 1] = c.display or c.name or key
    end
    local title = #names == 1 and string.format(L.REST_FULL_ONE, names[1]) or L.REST_FULL_MANY
    local one = #names == 1 and ns.db.characters[keys[1]].rested
    local text = one and string.format(L.REST_FULL_TEXT, ns.Rested.CapLevels(ns.Rested.CapOf(ns.Rested.Valid(one))))
    ns.Toast.Show(title, one and { text } or names, { kind = "you", label = L.NOTICE_K_RESTED })
end

local restedEventsOn = false
local function restedEvents()
    if restedEventsOn then return end
    restedEventsOn = true
    local function save()
        if T.IsActive("levels") and not ns.Compat.IsDisabled("restedEvents") then Levels.SaveRested(Store.char) end
    end
    ns.Events.On("UPDATE_EXHAUSTION", "restedEvents", save)
    ns.Events.On("PLAYER_UPDATE_RESTING", "restedEvents", save)
end

function Levels:OnTick()
    local now = Store.Now()
    if now - fullCheckAt < 60 then return end
    fullCheckAt = now
    Levels.CheckFull(now)
end

function Levels:OnLogout()
    Levels.SaveRested(Store.char)
end

function Levels:OnLogin()
    local char = Store.char
    -- How the estimate from the last logout compares with the game's figure now.
    local last = ns.Rested.Valid(char.rested)
    restedEvents()
    Levels.SaveRested(char)
    if last and char.rested and char.rested.at - last.at >= 3600 then
        Levels.restedCheck = { hours = (char.rested.at - last.at) / 3600, resting = last.resting, before = last.p,
            expected = (ns.Rested.Estimate(last, char.rested.at, false)), actual = char.rested.p }
    end
    local level = T.Plain(UnitLevel("player")) or char.level
    local ls = char.levelStart
    if not ls or ls.level ~= level then
        newStart(char, level, (T.Plain(UnitXP("player")) or 0) > 0 or level > 1)
    end
    lastXP, lastXPMax = T.Plain(UnitXP("player")), T.Plain(UnitXPMax("player"))
    Levels.SaveProgress(char, lastXP, lastXPMax, level)
end

Levels.events.PLAYER_LEVEL_UP = function(_, newLevel)
    local char = Store.char
    newLevel = T.Plain(newLevel)
    if type(newLevel) ~= "number" then newLevel = (char.level or 0) + 1 end
    if T.Dedupe("levelup:" .. newLevel, 10) then return end
    Store.Touch() -- a level-up is activity; commits pending time first

    local ls = char.levelStart or {}
    local clock = char.clock
    local zone, mapID = Store.Zone()
    local rec = {
        from = newLevel - 1,
        to = newLevel,
        active = clock.active - (ls.active or clock.active),
        total = clock.played - (ls.played or clock.played),
        at = Store.Now(),
        zone = zone,
        mapID = mapID,
        partial = (ls.partial or ls.level ~= newLevel - 1) or nil,
    }
    if T.IsActive("kills") and ls.kills then rec.kills = char.kills.total - ls.kills end
    if not rec.partial and ls.xpMax then rec.xpPerHour = Format.PerHour(ls.xpMax, rec.active) end
    char.levels[newLevel] = rec
    char.level = newLevel
    Store.session.levelEnd = newLevel
    Store.Count("levels")
    newStart(char, newLevel, false)
    Levels.SaveProgress(char, 0, 1, newLevel) -- the ring starts again at the top
    -- UnitXPMax may still report the old level during the event; read it again shortly.
    ns.Events.After(2, function()
        if char.levelStart and char.levelStart.level == newLevel then
            char.levelStart.xpMax = T.Plain(UnitXPMax("player"))
        end
    end)

    local line = Format.LevelLine(rec) .. (rec.partial and (" " .. L.PARTIAL) or "")
    if ns.db.settings.levelToast ~= false then
        -- 1.14.0 (D-139): against the level before, when both are full times.
        local lines = { line }
        local prev = char.levels[newLevel - 1]
        if not rec.partial and prev and not prev.partial and tonumber(prev.active) and prev.active > 0 then
            local d = rec.active - prev.active
            if math.abs(d) >= 60 then
                lines[2] = string.format(d < 0 and L.LEVEL_FASTER or L.LEVEL_SLOWER, Format.DurationShort(math.abs(d)))
            end
        end
        local key = Store.key
        ns.Toast.Show(string.format(L.LEVEL_UP_TITLE, newLevel), lines, { kind = "you", label = L.NOTICE_K_LEVEL,
            icon = tostring(newLevel), action = L.NOTICE_ACT_LEVELS,
            onClick = function() if ns.MeTab and ns.MeTab.OpenView then ns.MeTab.OpenView(key, "xp") end end })
    else
        ns.Log.Info(L.LEVEL_UP_TOAST, line)
    end
end

Levels.events.PLAYER_XP_UPDATE = function(_, unit)
    if unit ~= "player" then return end
    Store.Touch()
    Levels.SaveRested(Store.char)
    local xp, xpMax = T.Plain(UnitXP("player")), T.Plain(UnitXPMax("player"))
    if not xp or not xpMax then return end
    if lastXP and lastXPMax then
        local gained
        local level = T.Plain(UnitLevel("player")) or (Store.char and Store.char.level)
        local before -- XP that finished the previous level, when it wrapped
        if xp >= lastXP then
            gained = xp - lastXP
        else
            before = lastXPMax - lastXP
            gained = before + xp -- wrapped past a level
        end
        if gained > 0 then
            Store.Count("xp", gained)
            -- The last 10 minutes of gains, for /fl xp (1.14.6, D-146).
            if Store.char then Store.char.xpRecent = ns.XPRecent.Add(Store.char.xpRecent, Store.Now(), gained) end
            if ns.XPWindow then pcall(ns.XPWindow.Refresh) end
            sources = sources or ns.XPSources.New()
            local now = clock()
            if before and before > 0 then
                apply(ns.XPSources.Gain(sources, before, now, level and level - 1))
                apply(ns.XPSources.Gain(sources, xp, now, level))
            else
                apply(ns.XPSources.Gain(sources, gained, now, level))
            end
        end
    end
    lastXP, lastXPMax = xp, xpMax
    Levels.SaveProgress(Store.char, xp, xpMax, T.Plain(UnitLevel("player")) or (Store.char and Store.char.level))
end
