-- UI/MeModel.lua
-- PURE: no WoW globals. Turns saved character records into rows for the Me tab
-- table: one row per character, summed over a date range, sortable.

local _, ns = ...

local MeModel = {}
ns.MeModel = MeModel

-- Columns in display order. `field` is the row key; `kind` picks the formatter.
MeModel.COLUMNS = {
    { field = "name", label = "COL_CHARACTER", kind = "text", width = 150 },
    { field = "level", label = "COL_LEVEL", kind = "number", width = 42 },
    { field = "faction", label = "COL_FACTION", kind = "faction", width = 62 },
    { field = "levels", label = "COL_LEVELS", kind = "number", width = 52 },
    { field = "quests", label = "COL_QUESTS", kind = "number", width = 54 },
    { field = "dungeons", label = "COL_DUNGEONS", kind = "pair", width = 70 },
    { field = "moneyNet", label = "COL_GOLD", kind = "money", width = 104 },
    { field = "played", label = "COL_PLAYED", kind = "duration", width = 70 },
    { field = "active", label = "COL_ACTIVE", kind = "duration", width = 70 },
    { field = "deaths", label = "COL_DEATHS", kind = "number", width = 50 },
    { field = "kills", label = "COL_KILLS", kind = "number", width = 50 },
    { field = "skillUps", label = "COL_SKILLUPS", kind = "number", width = 54 },
}

-- The Me list's columns (1.14.0, D-135): the name (with its level in a ring and a grey
-- line under it), then six figures. Faction, played, kills and skill-ups are on the
-- character's page. COLUMNS stays the full set (tiles, totals, formatting).
MeModel.LIST_FIELDS = { "name", "levels", "quests", "dungeons", "moneyNet", "active", "deaths" }
MeModel.LIST_WIDTHS = { name = 220, moneyNet = 110 }
function MeModel.ListColumns()
    local out = {}
    for _, field in ipairs(MeModel.LIST_FIELDS) do
        for _, col in ipairs(MeModel.COLUMNS) do
            if col.field == field then
                out[#out + 1] = { field = col.field, label = col.label, kind = col.kind,
                    width = MeModel.LIST_WIDTHS[field] or math.max(col.width, 64) }
            end
        end
    end
    return out
end

-- "Priest  -  Alliance  -  played 3h ago" under a character's name. L: CLASS_<TOKEN>,
-- FACTION_*; ago(at) -> "3h ago" or nil. Without a known class or faction those parts
-- are left out.
function MeModel.SubText(row, L, ago, playing)
    local parts = {}
    local class = row.class and rawget(L, "CLASS_" .. tostring(row.class))
    if class then parts[#parts + 1] = class end
    if row.faction then
        local f = ({ Horde = "FACTION_HORDE", Alliance = "FACTION_ALLIANCE", Neutral = "FACTION_NEUTRAL" })[row.faction]
        parts[#parts + 1] = f and L[f] or tostring(row.faction)
    end
    if row.restedText then parts[#parts + 1] = row.restedText end
    if not playing and ago then
        local when = ago(row.lastSeen)
        if when then parts[#parts + 1] = string.format(L.ME_PLAYED_AGO, when) end
    end
    return table.concat(parts, "  -  ")
end

-- "Zzz 1.20" (or "Zzz ~1.20" estimated while offline, D-155) for a row, or nil: none,
-- unknown (a friend on an older version) or at the level cap. playing: in game now.
-- color: a "|cffRRGGBB" code to show it in (the skin's rested blue), or nil.
function MeModel.RestedText(row, now, playing, L, color)
    local maxLevel = ns.Merge and ns.Merge.maxLevel
    if not (row and row.rested and ns.Rested) or (maxLevel and (row.level or 0) >= maxLevel) then return nil end
    local text = ns.Rested.Text(row.rested, now, playing, L)
    if text and color then text = color .. text .. "|r" end
    return text
end

-- How far through the level (1.14.5, D-145): 0 to 1 from c.xpp (thousandths, saved for
-- my characters and shared by friends on 1.14.5+), nil when unknown or at the level cap.
function MeModel.Progress(c, maxLevel)
    local xpp = c and tonumber(c.xpp)
    if not xpp or xpp < 0 then return nil end
    if maxLevel and (c.level or 0) >= maxLevel then return nil end
    return math.min(1, xpp / 1000)
end

-- characters: db.characters; range: "today" | "week" | "month" | "all"
function MeModel.Build(characters, range, todayKey, timeFn, dateFn)
    local Days = ns.Days
    local from = Days.RangeStart(range, todayKey, timeFn, dateFn)
    local rows = {}
    for key, c in pairs(characters or {}) do
        local sum = Days.Sum(c.days or {}, from, todayKey)
        rows[#rows + 1] = {
            key = key,
            name = c.display or c.name or key,
            class = c.class,
            faction = c.faction,
            lastSeen = c.lastSeen,
            level = c.level or 0,
            progress = MeModel.Progress(c, ns.Merge and ns.Merge.maxLevel),
            rested = c.rested, -- rested XP (D-155); shown by MeModel.RestedText
            levels = sum.levels or 0,
            quests = sum.quests or 0,
            dungeons = sum.dungeonsCompleted or 0,
            dungeonsEntered = sum.dungeonsEntered or 0,
            moneyNet = sum.moneyNet or 0,
            played = sum.played or 0,
            active = sum.active or 0,
            deaths = sum.deaths or 0,
            kills = sum.kills or 0,
            skillUps = sum.skillUps or 0,
        }
    end
    return rows
end

function MeModel.Sort(rows, field, descending)
    table.sort(rows, function(a, b)
        local x, y = a[field], b[field]
        if x == y then return tostring(a.key) < tostring(b.key) end
        if type(x) ~= type(y) then x, y = tostring(x), tostring(y) end
        if descending then return x > y end
        return x < y
    end)
    return rows
end

-- UnitFactionGroup's English token -> locale key. Anything else (an old record
-- without a faction, or a faction we do not know) shows as-is or blank.
local FACTION_KEYS = { Horde = "FACTION_HORDE", Alliance = "FACTION_ALLIANCE", Neutral = "FACTION_NEUTRAL" }

function MeModel.FormatCell(col, row)
    local v = row[col.field]
    if col.kind == "faction" then
        if type(v) ~= "string" then return "" end
        local key = FACTION_KEYS[v]
        return (key and ns.L and ns.L[key]) or v
    end
    if col.kind == "money" then return ns.Format.Money(v, true) end
    if col.kind == "duration" then return ns.Format.Duration(v) end
    -- Dungeons: completed/entered; "-" when none was entered (D-084).
    if col.kind == "pair" then
        if (row.dungeonsEntered or 0) == 0 and (row.dungeons or 0) == 0 then return "-" end
        return tostring(row.dungeons) .. "/" .. tostring(row.dungeonsEntered)
    end
    return tostring(v)
end

-- Sum of every numeric column over the rows (the "All characters" line).
function MeModel.Totals(rows)
    local total = { name = "", level = 0 }
    for _, r in ipairs(rows) do
        for k, v in pairs(r) do
            if type(v) == "number" and k ~= "level" then total[k] = (total[k] or 0) + v end
        end
    end
    for _, col in ipairs(MeModel.COLUMNS) do
        if col.kind ~= "text" and col.kind ~= "faction" and total[col.field] == nil then total[col.field] = 0 end
    end
    total.dungeonsEntered = total.dungeonsEntered or 0
    return total
end
