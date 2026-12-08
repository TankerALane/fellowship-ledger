-- Rested XP (2.0.0 Step 3, D-155): Core/Rested.lua, pure.
local H = ...
local ns = H.pureNamespace()
local R = ns.Rested
local L = { REST_LEVELS = "rested %s levels", REST_ONE = "rested %s level", REST_FULL = "fully rested (1.5 levels)" }
local T0 = 1800000000
local HOUR = 3600

H.test("rested: a reading as thousandths of the level", function()
    H.eq(R.Record(1000, 2000, T0, true).p, 500)
    H.eq(R.Record(1000, 2000, T0, true).resting, true)
    H.eq(R.Record(nil, 2000, T0, false).p, 0, "none")
    H.eq(R.Record(nil, 2000, T0, false).resting, nil)
    H.eq(R.Record(9000, 2000, T0).p, R.CAP, "never over the cap")
    H.eq(R.Record(100, 0, T0), nil, "the level's XP unknown")
    H.eq(R.Valid({ p = "x", at = T0 }), nil)
    H.eq(R.Valid({ p = 2000, at = T0 }).p, R.CAP)
    H.eq(R.Valid(nil), nil)
end)

H.test("rested: estimated offline at 5% of a level per 8 hours, a quarter when not resting", function()
    local inn = { p = 100, at = T0, resting = true }
    local field = { p = 100, at = T0 }
    H.eq(select(2, R.Estimate(inn, T0 + 60)), false, "a fresh reading is not an estimate")
    H.eq(R.Estimate(inn, T0 + 8 * HOUR), 150, "one bubble in 8 hours")
    H.eq(select(2, R.Estimate(inn, T0 + 8 * HOUR)), true)
    H.eq(R.Estimate(field, T0 + 32 * HOUR), 150, "a quarter of the rate")
    H.eq(R.Estimate(inn, T0 + 30 * 24 * HOUR), R.CAP, "capped at 150% of a level")
    H.eq(R.Estimate(inn, T0 + 8 * HOUR, true), 100, "in game: the last reading stands")
    H.eq(select(2, R.Estimate(inn, T0 + 8 * HOUR, true)), true, "but it is marked")
    -- Empty to full in an inn: 30 bubbles, 10 days.
    H.eq(R.FullAt({ p = 0, at = T0, resting = true }), T0 + 240 * HOUR)
    H.eq(R.FullAt({ p = R.CAP, at = T0 }), nil)
end)

H.test("rested: the text under the name", function()
    H.eq(R.Text({ p = 1204, at = T0 }, T0, false, L), "rested 1.20 levels", "Austin's report, 2026-12-08")
    H.eq(R.Text({ p = 50, at = T0 }, T0, false, L), "rested 0.05 levels", "one bubble")
    H.eq(R.Text({ p = 1000, at = T0 }, T0, false, L), "rested 1.00 level")
    H.eq(R.Text({ p = 600, at = T0, resting = true }, T0 + 16 * HOUR, false, L), "rested ~0.70 levels")
    H.eq(R.Text({ p = 1500, at = T0 }, T0, false, L), "fully rested (1.5 levels)")
    H.eq(R.Text({ p = 9, at = T0 }, T0, false, L), nil, "under 0.01 levels: nothing")
    H.eq(R.Levels(1234), "1.23"); H.eq(R.Levels(1239), "1.23", "rounded down"); H.eq(R.Levels(0), "0.00")
    H.eq(R.Text(nil, T0, false, L), nil, "unknown: nothing")
    H.eq(R.Percent({ p = 600, at = T0 }, T0), "60%")
    H.eq(R.Percent({ p = 600, at = T0 }, T0 + 8 * HOUR), "~61%", "12.5 thousandths more, not resting")
end)

H.test("rested: about to run out is told once, again only after two bubbles", function()
    local st = {}
    H.eq(R.LowDue(st, nil, 30), false, "the first reading only")
    H.eq(R.LowDue(st, 120, 60), false)
    H.eq(R.LowDue(st, 60, 40), true, "fell under one bubble")
    H.eq(R.LowDue(st, 40, 20), false, "once")
    H.eq(R.LowDue(st, 20, 0), false, "none left is not news either")
    H.eq(R.LowDue(st, 0, 60), false)
    H.eq(R.LowDue(st, 60, 40), false, "not back to two bubbles yet")
    H.eq(R.LowDue(st, 40, 120), false)
    H.eq(R.LowDue(st, 120, 40), true, "again after two bubbles")
    H.eq(R.LowDue({}, 60, 0), false, "used up at once (a quest turn-in): nothing left to warn about")
end)

H.test("rested: my other characters that filled up, once each", function()
    local chars = {
        ["Ann-R"] = { rested = { p = 1400, at = T0, resting = true } },       -- full after 16 hours
        ["Bob-R"] = { rested = { p = 100, at = T0, resting = true } },        -- not yet
        ["Cat-R"] = { rested = { p = 1500, at = T0 } },                       -- full when it logged out: no news
        ["Me-R"] = { rested = { p = 1400, at = T0, resting = true } },        -- the one I play
        ["Old-R"] = {},                                                       -- saved before 2.0.0
    }
    local now = T0 + 17 * HOUR
    local keys = R.NewlyFull(chars, "Me-R", now)
    H.eq(#keys, 1); H.eq(keys[1], "Ann-R")
    chars["Ann-R"].rested.told = chars["Ann-R"].rested.at
    H.eq(#R.NewlyFull(chars, "Me-R", now), 0, "told once")
    chars["Ann-R"].rested = { p = 1200, at = T0 + 20 * HOUR, resting = true } -- played again
    H.eq(#R.NewlyFull(chars, "Me-R", T0 + 70 * HOUR), 1, "a new reading: told again when it fills")
end)

H.test("rested: shared with friends as optional fields", function()
    local C = ns.Codec
    local c = { class = "HUNTER", race = "Orc", faction = "Horde", level = 18, lastSeen = T0, days = {}, levels = {}, sessions = {},
        xpp = 512, rested = { p = 600, at = T0 - 30, resting = true } }
    local d = C.DecodeData(C.EncodeData("Hawk-Realm", c, { levels = true }))
    H.eq(d.rested.p, 600); H.eq(d.rested.at, T0 - 30); H.eq(d.rested.resting, true)
    H.eq(d.xpp, 512, "the field before it is unchanged")
    H.eq(C.DecodeData(C.EncodeData("Hawk-Realm", c, {})).rested, nil, "not sent without levels")
    c.rested.resting = nil
    H.eq(C.DecodeData(C.EncodeData("Hawk-Realm", c, { levels = true })).rested.resting, nil)
    c.rested = nil
    H.eq(C.DecodeData(C.EncodeData("Hawk-Realm", c, { levels = true })).rested, nil, "none saved: none sent")
    -- Older senders (nine fields) and junk.
    H.eq(C.DecodeData("c,Hawk-Realm,HUNTER,Orc,Horde,18,500,ql,512").rested, nil)
    H.eq(C.DecodeData("c,Hawk-Realm,HUNTER,Orc,Horde,18,500,ql,512,abc,,").rested, nil)
    H.eq(C.DecodeData("c,Hawk-Realm,HUNTER,Orc,Horde,18,500,ql,512,9999,1,100").rested.p, R.CAP)
end)
