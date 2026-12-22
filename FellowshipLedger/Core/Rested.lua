-- Core/Rested.lua
-- PURE: no WoW globals. Rested XP (2.0.0 Step 3, D-155): how it is kept, estimated while
-- a character is offline, shown and when its notices are due.
--
-- A record (char.rested, and a friend's character's .rested) is
--   { p = rested XP in thousandths of the level, at = when it was read,
--     resting = true when the character was resting (in an inn or a city) then,
--     b = Well Rested bonus in percent (WoW Forever Legacy, D-167; nil = none) }
-- A bubble is a twentieth of a level, so 50 thousandths; full is 150% of a level, and
-- Well Rested raises that by its percent (rank 2: 8%, so 1620, 1.62 levels) and makes it
-- grow that much faster (Rested.Cap, Rested.Rate).
--
-- Offline it grows by 5% of a level per 8 hours while resting, a quarter of that when
-- not, up to the cap. These are the classic and retail rates; Forever's are checked in
-- game (x:rested.rate) and the figure is always marked as an estimate.

local _, ns = ...

local Rested = {}
ns.Rested = Rested

Rested.BUBBLE = 50                         -- thousandths of a level in one bubble
Rested.CAP = 1500                          -- 150% of a level, without Well Rested
Rested.MAX = 3000                          -- no reading is kept above this
Rested.PER_SECOND = 50 / (8 * 3600)        -- resting: one bubble per 8 hours
Rested.AWAY_FACTOR = 0.25                  -- not resting: a quarter of that
Rested.FRESH = 120                         -- a reading this recent is not an estimate
Rested.LOW = 50                            -- "about to run out": under one bubble
Rested.LOW_AGAIN = 100                     -- told again only after it is back to two bubbles

local function bonusOf(b)
    b = tonumber(b)
    if not b or b <= 0 then return nil end
    return math.min(100, math.floor(b))
end

-- The most rested XP for a Well Rested bonus (percent): 1500, 1620 at 8%.
function Rested.Cap(b)
    return math.floor(Rested.CAP * (100 + (bonusOf(b) or 0)) / 100 + 0.5)
end

-- A record's cap. A reading above the worked-out cap (the game knows better) is the cap.
function Rested.CapOf(rec)
    local cap = Rested.Cap(rec and rec.b)
    if rec and type(rec.p) == "number" and rec.p > cap then return rec.p end
    return cap
end

-- How fast it grows offline, thousandths per second.
function Rested.Rate(rec)
    return Rested.PER_SECOND * (rec.resting and 1 or Rested.AWAY_FACTOR) * (100 + (bonusOf(rec.b) or 0)) / 100
end

-- Rested XP read from the game (GetXPExhaustion, nil when none) and the level's XP, as a
-- record. nil when the level's XP is unknown (or at the level cap: the caller's check).
-- bonus: the account's Well Rested percent (nil or 0 = none).
function Rested.Record(rested, xpMax, at, resting, bonus)
    if type(xpMax) ~= "number" or xpMax <= 0 or type(at) ~= "number" then return nil end
    local xp = type(rested) == "number" and rested > 0 and rested or 0
    local p = math.max(0, math.min(Rested.MAX, math.floor(xp * 1000 / xpMax + 0.5)))
    return { p = p, at = at, resting = resting == true or nil, b = bonusOf(bonus) }
end

-- A record checked: { p, at, resting } with sane values, or nil (from saved data or a friend).
function Rested.Valid(rec)
    if type(rec) ~= "table" then return nil end
    local p, at = tonumber(rec.p), tonumber(rec.at)
    if not p or not at or p < 0 or at <= 0 then return nil end
    return { p = math.min(Rested.MAX, math.floor(p)), at = at, resting = rec.resting == true or nil, b = bonusOf(rec.b) }
end

-- Rested XP now, in thousandths, and whether that is an estimate. playing: the character
-- is in game now, so its rested XP is being used, not growing: the last reading stands.
function Rested.Estimate(rec, now, playing)
    rec = Rested.Valid(rec)
    if not rec then return nil, false end
    local gone = (now or rec.at) - rec.at
    if gone <= Rested.FRESH then return rec.p, false end
    if playing then return rec.p, true end
    return math.min(Rested.CapOf(rec), math.floor(rec.p + gone * Rested.Rate(rec))), true
end

function Rested.Bubbles(p) return math.floor((p or 0) / Rested.BUBBLE) end
-- Full: at the cap (rec: the record, for its Well Rested bonus; nil = 1.5 levels).
function Rested.IsFull(p, rec) return (p or 0) >= Rested.CapOf(rec) end

-- When an offline character will be fully rested (epoch seconds), or nil (already, or unknown).
function Rested.FullAt(rec)
    rec = Rested.Valid(rec)
    local cap = Rested.CapOf(rec)
    if not rec or rec.p >= cap then return nil end
    return rec.at + math.ceil((cap - rec.p) / Rested.Rate(rec))
end

-- Thousandths of a level as levels with two decimals, rounded down: 1204 -> "1.20".
function Rested.Levels(p)
    local h = math.floor((p or 0) / 10)
    return string.format("%d.%02d", math.floor(h / 100), h % 100)
end

-- A cap as levels, without trailing zeros: 1500 -> "1.5", 1620 -> "1.62", 2000 -> "2".
function Rested.CapLevels(p)
    local s = Rested.Levels(p):gsub("0+$", ""):gsub("%.$", "")
    return s
end

-- The short text under a character's name, in levels (Austin, 2026-12-08; a bubble is
-- 0.05 levels, full is 1.5, more with Well Rested): "Zzz 1.20", "Zzz ~1.20" for an
-- estimate, "Zzz 1.5 (full)" ("Zzz 1.62 (full)"), or nil when there is none to show.
-- Shown in the rested blue (Palette "rested"). L: REST_LEVELS ("Zzz %s"), REST_FULL ("Zzz %s (full)").
function Rested.Text(rec, now, playing, L)
    local p, estimated = Rested.Estimate(rec, now, playing)
    if not p then return nil end
    if Rested.IsFull(p, Rested.Valid(rec)) then return string.format(L.REST_FULL, Rested.CapLevels(Rested.CapOf(Rested.Valid(rec)))) end
    if p < 10 then return nil end
    local shown = (estimated and "~" or "") .. Rested.Levels(p)
    return string.format(L.REST_LEVELS, shown)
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
        if rec and c.rested.told ~= rec.at and rec.p < Rested.CapOf(rec) then
            local p = Rested.Estimate(rec, now, false)
            if Rested.IsFull(p, rec) then out[#out + 1] = key end
        end
    end
    table.sort(out)
    return out
end
