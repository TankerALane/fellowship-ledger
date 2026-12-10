-- UI/GraphModel.lua
-- PURE: no WoW globals. Data series for the Graphs tab and axis scaling.
-- A series is a list of points { label, value, note } in display order.

local _, ns = ...

local GraphModel = {}
ns.GraphModel = GraphModel

GraphModel.CHARTS = { "levelsPerSession", "timePerLevel", "questsPerDay", "goldPerSession", "xpPerHour" }
GraphModel.KIND = {
    levelsPerSession = "number", timePerLevel = "duration", questsPerDay = "number",
    goldPerSession = "money", xpPerHour = "number",
}
GraphModel.MAX_POINTS = 40

-- "Nice" axis: a round maximum (1, 2, 2.5, 5 x 10^k) and tick step covering [lo, hi].
-- integer = true keeps the step a whole number (for counts), so labels never repeat.
function GraphModel.NiceScale(lo, hi, ticks, integer)
    ticks = ticks or 4
    lo, hi = math.min(lo or 0, 0), math.max(hi or 0, 0)
    if hi == lo then hi = lo + 1 end
    local raw = (hi - lo) / ticks
    local mag = 10 ^ math.floor(math.log10(raw))
    local step
    for _, m in ipairs({ 1, 2, 2.5, 5, 10 }) do
        step = m * mag
        if step >= raw then break end
    end
    if integer then step = math.max(1, math.ceil(step)) end
    local niceLo = math.floor(lo / step) * step
    local niceHi = math.ceil(hi / step) * step
    if niceHi == niceLo then niceHi = niceLo + step end
    return niceLo, niceHi, step
end

local function tail(points)
    local n = #points
    if n <= GraphModel.MAX_POINTS then return points end
    local out = {}
    for i = n - GraphModel.MAX_POINTS + 1, n do out[#out + 1] = points[i] end
    return out
end

local function shortDate(epoch, dateFn)
    return dateFn("%m-%d", epoch)
end

function GraphModel.LevelsPerSession(char, dateFn)
    local pts = {}
    for _, s in ipairs(char.sessions or {}) do
        pts[#pts + 1] = { label = shortDate(s.start, dateFn), value = (s.counts and s.counts.levels) or 0,
            note = dateFn("%Y-%m-%d %H:%M", s.start) }
    end
    return tail(pts)
end

function GraphModel.TimePerLevel(char)
    local levels = {}
    for to in pairs(char.levels or {}) do levels[#levels + 1] = to end
    table.sort(levels)
    local pts = {}
    for _, to in ipairs(levels) do
        local r = char.levels[to]
        pts[#pts + 1] = { label = tostring(to), value = r.active or 0, partial = r.partial,
            note = ns.Format.LevelLine(r) .. (r.partial and " (partial)" or "") }
    end
    return tail(pts)
end

-- Quests per day over the range ending todayKey (days with no quests are zero).
function GraphModel.QuestsPerDay(char, todayKey, days, timeFn, dateFn)
    local pts = {}
    for i = (days or 30) - 1, 0, -1 do
        local key = ns.Days.Shift(todayKey, -i, timeFn, dateFn)
        local day = char.days and char.days[key]
        pts[#pts + 1] = { label = key:sub(6), value = day and day.quests or 0, note = key }
    end
    return pts
end

function GraphModel.GoldPerSession(char, dateFn)
    local pts = {}
    for _, s in ipairs(char.sessions or {}) do
        pts[#pts + 1] = { label = shortDate(s.start, dateFn), value = (s.counts and s.counts.moneyNet) or 0,
            note = dateFn("%Y-%m-%d %H:%M", s.start) }
    end
    return tail(pts)
end

function GraphModel.XpPerHour(char, dateFn)
    local pts = {}
    for _, s in ipairs(char.sessions or {}) do
        local xp = s.counts and s.counts.xp or 0
        local rate = ns.Format.PerHour(xp, s.active) or 0
        pts[#pts + 1] = { label = shortDate(s.start, dateFn), value = rate, note = dateFn("%Y-%m-%d %H:%M", s.start) }
    end
    return tail(pts)
end

function GraphModel.Build(chart, char, todayKey, timeFn, dateFn, days)
    if chart == "levelsPerSession" then return GraphModel.LevelsPerSession(char, dateFn) end
    if chart == "timePerLevel" then return GraphModel.TimePerLevel(char) end
    if chart == "questsPerDay" then return GraphModel.QuestsPerDay(char, todayKey, days, timeFn, dateFn) end
    if chart == "goldPerSession" then return GraphModel.GoldPerSession(char, dateFn) end
    if chart == "xpPerHour" then return GraphModel.XpPerHour(char, dateFn) end
    return {}
end

-- Count charts (whole numbers) get whole-number axis steps.
function GraphModel.IsInteger(chart)
    return chart == "levelsPerSession" or chart == "questsPerDay"
end

-- How many x labels fit: at least LABEL_PX pixels per label.
GraphModel.LABEL_PX = 48
function GraphModel.LabelEvery(n, width)
    local fit = math.max(1, math.floor((width or 0) / GraphModel.LABEL_PX))
    return math.max(1, math.ceil(n / fit))
end

-- Axis labels: short and round (tooltips use FormatValue).
function GraphModel.FormatAxis(chart, v)
    local kind = GraphModel.KIND[chart]
    if kind == "duration" then return ns.Format.DurationShort(v) end
    if kind == "money" then return ns.Format.MoneyShort(v, true) end
    return ns.Format.Number(v)
end

function GraphModel.FormatValue(chart, v)
    local kind = GraphModel.KIND[chart]
    if kind == "duration" then return ns.Format.Duration(v) end
    if kind == "money" then return ns.Format.Money(v, true) end
    return ns.Format.Number(v)
end

-- Bar geometry for a plot `height` pixels tall: returns zeroY and a function value -> (y, h).
-- Round steps for time axes: 1, 2, 5, 10, 15, 20, 30 minutes, then hours.
GraphModel.DURATION_STEPS = { 60, 120, 300, 600, 900, 1200, 1800, 3600, 5400, 7200, 10800, 14400, 21600, 43200, 86400 }

function GraphModel.NiceDurationScale(lo, hi, ticks)
    ticks = ticks or 4
    lo, hi = math.min(lo or 0, 0), math.max(hi or 0, 0)
    if hi == lo then hi = lo + 60 end
    local raw = (hi - lo) / ticks
    local step
    for _, s in ipairs(GraphModel.DURATION_STEPS) do
        if s >= raw then step = s break end
    end
    step = step or math.ceil(raw / 86400) * 86400
    return math.floor(lo / step) * step, math.ceil(hi / step) * step, step
end

-- kind: "duration" uses round time steps; integer keeps whole-number steps.
function GraphModel.Layout(points, height, integer, kind)
    local lo, hi = 0, 0
    for _, p in ipairs(points) do
        if p.value < lo then lo = p.value end
        if p.value > hi then hi = p.value end
    end
    local niceLo, niceHi, step
    if kind == "duration" then
        niceLo, niceHi, step = GraphModel.NiceDurationScale(lo, hi, 4)
    else
        niceLo, niceHi, step = GraphModel.NiceScale(lo, hi, 4, integer)
    end
    local span = niceHi - niceLo
    local zeroY = (0 - niceLo) / span * height
    local function bar(v)
        local h = math.abs(v) / span * height
        if v >= 0 then return zeroY, h end
        return zeroY - h, h
    end
    return { lo = niceLo, hi = niceHi, step = step, zeroY = zeroY, bar = bar }
end

-- Compare overlay: only charts whose x axis means the same thing for both
-- characters (level number, calendar day) can be compared.
GraphModel.COMPARABLE = { timePerLevel = true, questsPerDay = true }

function GraphModel.CanCompare(chart)
    return GraphModel.COMPARABLE[chart] == true
end

-- The Compare menu's groups, from Data.GraphableCharacters entries (skipKey: the
-- character on show, which is left out). Your characters first, then each
-- Battle.net friend under their name, then character-only friends together.
-- Returns { { title, items = { { key, label } } } }; empty groups are left out.
function GraphModel.CompareGroups(list, skipKey, L)
    local mine, other, byFriend, friends = {}, {}, {}, {}
    for _, e in ipairs(list or {}) do
        if e.key ~= skipKey then
            local item = { key = e.key, label = e.name or e.label, playing = e.playing }
            if e.mine then
                mine[#mine + 1] = item
            elseif e.friendKind == "bnet" then
                local g = byFriend[e.friendId]
                if not g then
                    g = { title = e.owner or e.friendId, items = {} }
                    byFriend[e.friendId] = g
                    friends[#friends + 1] = g
                end
                g.items[#g.items + 1] = item
            else
                other[#other + 1] = item
            end
        end
    end
    local function byLabel(a, b) return string.lower(a.label) < string.lower(b.label) end
    table.sort(friends, function(a, b) return string.lower(a.title) < string.lower(b.title) end)
    local groups = {}
    if #mine > 0 then groups[#groups + 1] = { title = L.COMPARE_GROUP_MINE, items = mine } end
    for _, g in ipairs(friends) do
        table.sort(g.items, byLabel)
        groups[#groups + 1] = g
    end
    if #other > 0 then
        table.sort(other, byLabel)
        groups[#groups + 1] = { title = L.COMPARE_GROUP_OTHER, items = other }
    end
    return groups
end

-- Line two series up by label. Returns rows { label, note, a, b, partialA, partialB }
-- (a or b nil where that character has no point). Level labels sort numerically.
function GraphModel.Align(a, b)
    local byLabel, order = {}, {}
    local function add(points, side)
        for _, p in ipairs(points or {}) do
            local row = byLabel[p.label]
            if not row then
                row = { label = p.label, note = p.note }
                byLabel[p.label] = row
                order[#order + 1] = row
            end
            row[side] = p.value
            row["partial" .. side:upper()] = p.partial
        end
    end
    add(a, "a")
    add(b, "b")
    local numeric = true
    for _, row in ipairs(order) do if not tonumber(row.label) then numeric = false end end
    if numeric then
        table.sort(order, function(x, y) return tonumber(x.label) < tonumber(y.label) end)
    else
        table.sort(order, function(x, y) return tostring(x.note or x.label) < tostring(y.note or y.label) end)
    end
    while #order > GraphModel.MAX_POINTS do table.remove(order, 1) end
    return order
end

-- 2.0.0 (D-159): the four tiles over a chart, from the points it draws.
-- Returns { { label, text, sub, full, role } x4 }. Notes are dates ("2026-12-07 21:14"
-- for a session, "2026-12-07" for a day); a level's label is its number.
local function day(p) return p and p.note and tostring(p.note):sub(1, 10) or "" end

function GraphModel.Stats(chart, points, L, days)
    points = points or {}
    local F = ns.Format
    local function value(v)
        -- An average of a count keeps one decimal (0.4 levels a session, not 0).
        if GraphModel.KIND[chart] == "number" and v ~= math.floor(v) and math.abs(v) < 100 then
            return string.format("%.1f", v)
        end
        return GraphModel.FormatValue(chart, v)
    end
    local function short(v)
        if GraphModel.KIND[chart] == "money" then return F.MoneyShort(v, true) end
        return value(v)
    end
    local function tile(label, v, sub, role)
        if v == nil then return { label = label, text = "-", sub = sub or "", role = "muted" } end
        return { label = label, text = short(v), sub = sub or "", full = value(v), role = role }
    end
    local n, sum, hi, lo, count = #points, 0, nil, nil, 0
    for _, p in ipairs(points) do
        sum = sum + p.value
        if p.value ~= 0 then count = count + 1 end
        if not hi or p.value > hi.value then hi = p end
        if not lo or p.value < lo.value then lo = p end
    end
    if chart == "timePerLevel" then
        local whole, partial, total, fast, slow = 0, 0, 0, nil, nil
        for _, p in ipairs(points) do
            if p.partial then
                partial = partial + 1
            else
                whole, total = whole + 1, total + p.value
                if not fast or p.value < fast.value then fast = p end
                if not slow or p.value > slow.value then slow = p end
            end
        end
        return {
            { label = L.GRAPH_T_LEVELS, text = tostring(n), role = n > 0 and "text" or "muted",
              sub = partial > 0 and string.format(L.GRAPH_T_PARTIAL, partial) or L.GRAPH_T_ALL_WHOLE },
            tile(L.GRAPH_T_AVERAGE, whole > 0 and total / whole or nil, L.GRAPH_T_A_LEVEL),
            tile(L.GRAPH_T_FASTEST, fast and fast.value, fast and string.format(L.GRAPH_T_LEVEL, fast.label), "good"),
            tile(L.GRAPH_T_SLOWEST, slow and slow.value, slow and string.format(L.GRAPH_T_LEVEL, slow.label)),
        }
    end
    if chart == "questsPerDay" then
        return {
            { label = L.GRAPH_T_QUESTS, text = F.Number(sum), sub = string.format(L.GRAPH_T_LAST_DAYS, days or n),
              role = sum > 0 and "text" or "muted" },
            tile(L.GRAPH_T_AVERAGE, n > 0 and sum / n or nil, L.GRAPH_T_A_DAY),
            tile(L.GRAPH_T_BEST_DAY, hi and hi.value > 0 and hi.value or nil, hi and hi.value > 0 and day(hi) or "", "good"),
            { label = L.GRAPH_T_ACTIVE_DAYS, text = tostring(count), sub = string.format(L.GRAPH_T_OF, n),
              role = count > 0 and "text" or "muted" },
        }
    end
    -- Per session: levels, gold, XP an hour.
    local sessions = { label = L.GRAPH_T_SESSIONS, text = tostring(n), sub = L.GRAPH_T_SHOWN,
        role = n > 0 and "text" or "muted" }
    if chart == "goldPerSession" then
        return {
            tile(L.GRAPH_T_NET, n > 0 and sum or nil, string.format(L.GRAPH_T_OVER, n), sum > 0 and "good" or sum < 0 and "bad" or "text"),
            tile(L.GRAPH_T_AVERAGE, n > 0 and sum / n or nil, L.GRAPH_T_A_SESSION),
            tile(L.GRAPH_T_BEST, hi and hi.value > 0 and hi.value or nil, hi and hi.value > 0 and day(hi) or "", "good"),
            tile(L.GRAPH_T_WORST, lo and lo.value < 0 and lo.value or nil, lo and lo.value < 0 and day(lo) or L.GRAPH_T_NO_LOSS, "bad"),
        }
    end
    if chart == "xpPerHour" then
        local rated, rsum = 0, 0
        for _, p in ipairs(points) do if p.value > 0 then rated, rsum = rated + 1, rsum + p.value end end
        local last = points[n]
        return {
            sessions,
            tile(L.GRAPH_T_AVERAGE, rated > 0 and rsum / rated or nil, L.GRAPH_T_WITH_XP),
            tile(L.GRAPH_T_BEST, hi and hi.value > 0 and hi.value or nil, hi and hi.value > 0 and day(hi) or "", "good"),
            tile(L.GRAPH_T_LATEST, last and last.value, last and day(last) or ""),
        }
    end
    -- levelsPerSession
    return {
        sessions,
        tile(L.GRAPH_T_LEVELS, n > 0 and sum or nil, string.format(L.GRAPH_T_OVER, n)),
        tile(L.GRAPH_T_AVERAGE, n > 0 and sum / n or nil, L.GRAPH_T_A_SESSION),
        tile(L.GRAPH_T_BEST, hi and hi.value > 0 and hi.value or nil, hi and hi.value > 0 and day(hi) or "", "good"),
    }
end
