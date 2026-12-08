-- Core/Rested.lua
-- PURE: no WoW globals. Rested XP (2.0.0 Step 3, D-155): how it is kept, estimated while
-- a character is offline, shown and when its notices are due.
--
-- A record (char.rested, and a friend's character's .rested) is
--   { p = rested XP in thousandths of the level (0 to 1500), at = when it was read,
--     resting = true when the character was resting (in an inn or a city) then }
-- A bubble is a twentieth of a level, so 50 thousandths; full is 150% of a level.
--
-- Offline it grows by 5% of a level per 8 hours while resting, a quarter of that when
-- not, up to the cap. These are the classic and retail rates; Forever's are checked in
-- game (x:rested.rate) and the figure is always marked as an estimate.

local _, ns = ...

local Rested = {}
ns.Rested = Rested

Rested.BUBBLE = 50                         -- thousandths of a level in one bubble
Rested.CAP = 1500                          -- 150% of a level
Rested.PER_SECOND = 50 / (8 * 3600)        -- resting: one bubble per 8 hours
Rested.AWAY_FACTOR = 0.25                  -- not resting: a quarter of that
Rested.FRESH = 120                         -- a reading this recent is not an estimate
Rested.LOW = 50                            -- "about to run out": under one bubble
Rested.LOW_AGAIN = 100                     -- told again only after it is back to two bubbles

-- Rested XP read from the game (GetXPExhaustion, nil when none) and the level's XP, as a
-- record. nil when the level's XP is unknown (or at the level cap: the caller's check).
function Rested.Record(rested, xpMax, at, resting)
    if type(xpMax) ~= "number" or xpMax <= 0 or type(at) ~= "number" then return nil end
    local xp = type(rested) == "number" and rested > 0 and rested or 0
    local p = math.max(0, math.min(Rested.CAP, math.floor(xp * 1000 / xpMax + 0.5)))
    return { p = p, at = at, resting = resting == true or nil }
end

-- A record checked: { p, at, resting } with sane values, or nil (from saved data or a friend).
function Rested.Valid(rec)
    if type(rec) ~= "table" then return nil end
    local p, at = tonumber(rec.p), tonumber(rec.at)
    if not p or not at or p < 0 or at <= 0 then return nil end
    return { p = math.min(Rested.CAP, math.floor(p)), at = at, resting = rec.resting == true or nil }
end

-- Rested XP now, in thousandths, and whether that is an estimate. playing: the character
-- is in game now, so its rested XP is being used, not growing: the last reading stands.
function Rested.Estimate(rec, now, playing)
    rec = Rested.Valid(rec)
    if not rec then return nil, false end
    local gone = (now or rec.at) - rec.at
    if gone <= Rested.FRESH then return rec.p, false end
    if playing then return rec.p, true end
    local rate = Rested.PER_SECOND * (rec.resting and 1 or Rested.AWAY_FACTOR)
    return math.min(Rested.CAP, math.floor(rec.p + gone * rate)), true
end

function Rested.Bubbles(p) return math.floor((p or 0) / Rested.BUBBLE) end
function Rested.IsFull(p) return (p or 0) >= Rested.CAP end

-- When an offline character will be fully rested (epoch seconds), or nil (already, or unknown).
function Rested.FullAt(rec)
    rec = Rested.Valid(rec)
    if not rec or rec.p >= Rested.CAP then return nil end
    local rate = Rested.PER_SECOND * (rec.resting and 1 or Rested.AWAY_FACTOR)
    return rec.at + math.ceil((Rested.CAP - rec.p) / rate)
end

-- Thousandths of a level as levels with two decimals, rounded down: 1204 -> "1.20".
function Rested.Levels(p)
    local h = math.floor((p or 0) / 10)
    return string.format("%d.%02d", math.floor(h / 100), h % 100)
end

-- The short text under a character's name, in levels (Austin, 2026-12-08; a bubble is
-- 0.05 levels, full is 1.5): "rested 1.20 levels", "rested ~1.20 levels" for an
-- estimate, "fully rested (1.5 levels)", or nil when there is none to show.
-- L: REST_LEVELS ("rested %s levels"), REST_ONE ("rested %s level"), REST_FULL.
function Rested.Text(rec, now, playing, L)
    local p, estimated = Rested.Estimate(rec, now, playing)
    if not p then return nil end
    if Rested.IsFull(p) then return L.REST_FULL end
    if p < 10 then return nil end
    local shown = (estimated and "~" or "") .. Rested.Levels(p)
    return string.format(p >= 1000 and p < 1010 and L.REST_ONE or L.REST_LEVELS, shown)
end

-- The same as a % of the level (for a tooltip or the character page): "60%", "~60%".
function Rested.Percent(rec, now, playing)
    local p, estimated = Rested.Estimate(rec, now, playing)
    if not p then return nil end
    return (estimated and "~" or "") .. math.floor(p / 10) .. "%"
end

-- "Rested XP is about to run out": while playing, it fell under one bubble. state is
-- kept by the caller between readings ({ told = true } once told). Returns true when the
-- notice is due now.
function Rested.LowDue(state, before, after)
    if type(after) ~= "number" then return false end
    if state.told then
        if after >= Rested.LOW_AGAIN then state.told = nil end
        return false
    end
    if type(before) == "number" and before >= Rested.LOW and after < Rested.LOW and after > 0 then
        state.told = true
        return true
    end
    return false
end

-- My other characters that are now fully rested and not yet told about: { key, ... },
-- sorted. A character is told about once per logout (rec.told = rec.at); playing it again
-- gives a new reading, so a new notice the next time it fills up. characters: db.characters.
function Rested.NewlyFull(characters, currentKey, now)
    local out = {}
    for key, c in pairs(characters or {}) do
        local rec = key ~= currentKey and Rested.Valid(c.rested)
        if rec and c.rested.told ~= rec.at and rec.p < Rested.CAP then
            local p = Rested.Estimate(rec, now, false)
            if Rested.IsFull(p) then out[#out + 1] = key end
        end
    end
    table.sort(out)
    return out
end
