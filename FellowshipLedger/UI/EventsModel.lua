-- UI/EventsModel.lua
-- PURE: no WoW globals. What the Events tab shows (2.0.0, D-157): the rows of the
-- Upcoming and Past lists and the lines of an opened event. Every state is written in
-- words, never shown by colour alone ("Horde only", "+3", "Full", "Cancelled").
--
-- ctx: { book, now (server), offset, me, L, date (os.date or the game's), name(e),
--        by(e), friendName(ledger) -> name or nil, myFactions = { Horde = true } }

local _, ns = ...
local GE = ns.GroupEvents

local EM = {}
ns.EventsModel = EM

local function roleName(L, role) return L["EV_ROLE_" .. tostring(role or "any"):upper()] or tostring(role) end

-- "Lv 24-32", "Lv 24+", "up to 32" or nil; "at level only" added when set.
function EM.RangeText(e, L)
    local text
    if e.min and e.max then text = string.format(L.EV_RANGE, e.min, e.max)
    elseif e.min then text = string.format(L.EV_RANGE_FROM, e.min)
    elseif e.max then text = string.format(L.EV_RANGE_TO, e.max) end
    if text and e.rule == "at" then text = text .. " " .. L.EV_AT_LEVEL_ONLY end
    return text
end

-- The faction badge: "Horde", or "Horde only" when none of my characters is Horde.
function EM.FactionText(e, myFactions, L)
    if not e.faction then return nil end
    local name = L["FACTION_" .. e.faction:upper()] or e.faction
    if myFactions and next(myFactions) ~= nil and not myFactions[e.faction] then return string.format(L.EV_FACTION_ONLY, name) end
    return name
end

-- My place in an event: "You made this", "You're in: Hamlet, tank", or nil.
function EM.MyMark(e, book, me, L)
    if e.owner == me then return L.EV_YOU_MADE end
    local s = book.signups[e.id] and book.signups[e.id][me]
    if s and s.status == "in" then return string.format(L.EV_YOU_IN, s.name or "?", roleName(L, s.role)) end
    return nil
end

-- The date block at a row's left: "WED", "09", "DEC" (local time).
local function chip(e, ctx)
    local t = e.at - (ctx.offset or 0)
    return { dow = ctx.date("%a", t), day = ctx.date("%d", t), mon = ctx.date("%b", t) }
end

-- One row of the Upcoming list. item: { event, greyed }. The row reads:
--   [date block]  title                                   TAG
--                 11:30 (in 10 min)  |  Level 17-26  |  Horde
--                 1/1 Tank, 0/1 Healer, 2/3 DPS
--                 By Grimwald (Fennick)
-- tag: one word or two for the state ("You're in", "Yours", "Full", "Cancelled",
-- "Horde only"); stripe: the colour role of the bar at the left edge.
function EM.UpcomingRow(item, ctx)
    local e, L = item.event, ctx.L
    local _, rel = GE.When(e.at, ctx.now, ctx.offset, ctx.date, L)
    local list = GE.In(ctx.book.signups[e.id])
    local parts = { ctx.date(L.EV_TIME_FORMAT, e.at - (ctx.offset or 0)) .. " (" .. rel .. ")" }
    local range = EM.RangeText(e, L)
    parts[#parts + 1] = range or L.EV_ANY_LEVEL
    local faction = EM.FactionText(e, ctx.myFactions, L)
    if faction then parts[#parts + 1] = faction end
    local mine = e.owner == ctx.me
    local s = ctx.book.signups[e.id] and ctx.book.signups[e.id][ctx.me]
    local isIn = s and s.status == "in"
    local full = e.status == "open" and GE.IsFull(e, list)
    local tag, stripe
    if e.status == "cancelled" then tag, stripe = L.EV_CANCELLED, "bad"
    elseif item.greyed then tag, stripe = faction, "muted"
    elseif full then tag, stripe = L.EV_FULL, isIn and "good" or "accent"
    elseif isIn then tag, stripe = L.EV_TAG_IN, "good"
    elseif mine then tag, stripe = L.EV_TAG_YOURS, "accent"
    else stripe = "rule" end
    local marks = {}
    if mine then marks[#marks + 1] = L.EV_YOU_MADE
    else marks[#marks + 1] = string.format(L.EV_BY, ctx.by(e)) end
    if isIn then marks[#marks + 1] = string.format(L.EV_TAG_AS, s.name or "?", roleName(L, s.role)) end
    return {
        id = e.id,
        title = ctx.name(e),
        chip = chip(e, ctx),
        sub = table.concat(parts, "  |  "),
        slots = GE.SlotsText(e, list, L),
        marks = table.concat(marks, "  |  "),
        by = ctx.by(e),
        tag = tag,
        stripe = stripe,
        greyed = item.greyed or e.status == "cancelled",
        cancelled = e.status == "cancelled",
    }
end

function EM.PastRow(item, ctx)
    local e, k, L = item.event, item.confirm, ctx.L
    local _, rel = GE.When(e.at, ctx.now or e.at, ctx.offset, ctx.date, L)
    local names = {}
    for _, c in ipairs(k.came or {}) do names[#names + 1] = c.name or c.key end
    local parts = { ctx.date(L.EV_TIME_FORMAT, e.at - (ctx.offset or 0)) .. " (" .. rel .. ")", string.format(L.EV_PAST_CAME, #names) }
    if k.run and tonumber(k.run.clear) and k.run.clear > 0 then
        parts[#parts + 1] = string.format(L.EV_PAST_CLEAR, ns.Format and ns.Format.Duration and ns.Format.Duration(k.run.clear) or tostring(k.run.clear))
    end
    return { id = e.id, title = ctx.name(e), chip = chip(e, ctx), sub = table.concat(parts, "  |  "), by = ctx.by(e),
        slots = table.concat(names, ", "), marks = e.owner == ctx.me and L.EV_YOU_MADE or string.format(L.EV_BY, ctx.by(e)),
        stripe = "good" }
end

-- The open event, laid out (the right side of the tab):
--   { title, meta, status = { text, role }, tiles = { { label, value, sub } } (three),
--     note, roster = { head, count, groups = { { label, count, people = { { name, class,
--     right, rightRole } }, open } } }, explain }
-- Upcoming events list who is in by role, with the open slots; past ones who came.
function EM.View(e, ctx)
    local L, book = ctx.L, ctx.book
    local localAt = e.at - (ctx.offset or 0)
    local _, rel = GE.When(e.at, ctx.now, ctx.offset, ctx.date, L)
    local v = { title = ctx.name(e), tiles = {}, roster = { groups = {} } }
    local meta = { L["EV_KIND_" .. e.kind:upper()] }
    meta[#meta + 1] = e.owner == ctx.me and L.EV_YOU_MADE or string.format(L.EV_BY, ctx.by(e))
    if e.zone then meta[#meta + 1] = string.format(L.EV_ZONE, e.zone) end
    v.meta = table.concat(meta, "  |  ")
    v.note = e.note
    local k = book.confirms[e.id]
    if e.status == "cancelled" then v.status = { text = L.EV_CANCELLED_LONG, role = "bad" }
    elseif k and k.happened then v.status = { text = L.EV_HAPPENED, role = "good" }
    elseif k then v.status = { text = L.EV_DID_NOT_HAPPEN, role = "muted" } end

    v.tiles[1] = { label = L.EV_TILE_WHEN, value = ctx.date(L.EV_DAY_FORMAT, localAt), sub = ctx.date(L.EV_TIME_FORMAT, localAt) .. " (" .. rel .. ")" }
    -- Under the title "Levels", just "22-30" (or "Level 22+", "Any level").
    local range = (e.min and e.max) and string.format("%d-%d", e.min, e.max) or EM.RangeText({ min = e.min, max = e.max }, L)
    v.tiles[2] = { label = L.EV_TILE_LEVELS, value = range or L.EV_ANY_LEVEL, sub = e.rule == "at" and L.EV_RULE_AT or L.EV_RULE_ANY }
    if k and k.happened and k.run and tonumber(k.run.clear) and k.run.clear > 0 and ns.Format and ns.Format.Duration then
        v.tiles[3] = { label = L.EV_TILE_CLEAR, value = ns.Format.Duration(k.run.clear), sub = k.run.name or e.dungeon or "" }
    else
        local faction = e.faction and (L["FACTION_" .. e.faction:upper()] or e.faction) or L.EV_FACTION_ANY
        local only = EM.FactionText(e, ctx.myFactions, L)
        v.tiles[3] = { label = L.EV_TILE_FACTION, value = faction, sub = (only and only ~= faction) and only or "" }
    end

    local function person(key, name, class, level, signer, over)
        local friend = ctx.friendName and signer and ctx.friendName(signer)
        local right = { string.format(L.EV_LEVEL_N, tonumber(level) or 0) }
        if over then right[#right + 1] = string.format(L.EV_OVER_MARK, over) end
        if signer == ctx.me then right[#right + 1] = L.EV_YOU
        elseif friend and friend ~= name then right[#right + 1] = friend end
        return { name = name or key or "?", class = class, right = table.concat(right, "  ") }
    end
    local order = { "tank", "healer", "dps", "any" }
    if k then
        v.roster.head = L.EV_CAME_HEAD
        v.roster.count = tostring(#(k.came or {}))
        local by = {}
        for _, c in ipairs(k.came or {}) do
            local r = c.role or "any"
            by[r] = by[r] or {}
            by[r][#by[r] + 1] = person(c.key, c.name, c.class, c.level)
        end
        for _, r in ipairs(order) do
            if by[r] then v.roster.groups[#v.roster.groups + 1] = { label = roleName(L, r), count = tostring(#by[r]), people = by[r], open = 0 } end
        end
        return v
    end
    local list = GE.In(book.signups[e.id])
    v.roster.head = L.EV_ROSTER_HEAD
    v.roster.count = GE.SlotsText(e, list, L)
    local by, over = {}, false
    for _, s in ipairs(list) do
        local fit = GE.Fit({ level = s.level, faction = s.faction }, e)
        if fit.over then over = true end
        local r = s.role or "any"
        by[r] = by[r] or {}
        by[r][#by[r] + 1] = person(s.key, s.name, s.class, s.level, s.signer, fit.over)
    end
    -- With slots: each role with its count and the open places ("any role" sign-ups are
    -- listed under Any role and fill what is left, as GE.IsFull counts them).
    local slots = e.slots
    for _, r in ipairs(order) do
        local people = by[r] or {}
        local need = slots and slots[r]
        if r == "any" then need = nil end
        if #people > 0 or (need and need > 0) then
            local open = need and math.max(0, need - #people) or 0
            v.roster.groups[#v.roster.groups + 1] = { label = roleName(L, r), count = need and string.format("%d/%d", #people, need) or tostring(#people),
                people = people, open = open }
        end
    end
    if #list == 0 and not slots then v.roster.empty = L.EV_NO_SIGNUPS end
    if over or (e.max and e.rule ~= "at") then v.explain = L.EV_OVER_EXPLAIN end
    return v
end

-- An event in short, for the This week panel and a friend's page. Returns two texts:
-- "The Deadmines  -  Posted, Grimwald, Tank" (what, then "Posted", their sign-up,
-- "2 in" or "Full") and "Tue 08 Dec 20:00 (in 2 days)". item: { event, made, signup, greyed }.
function EM.Short(item, ctx)
    local e, L = item.event, ctx.L
    local when, rel = GE.When(e.at, ctx.now, ctx.offset, ctx.date, L)
    local text = ctx.name(e)
    local extra = {}
    if item.made then extra[#extra + 1] = L.EV_SHORT_POSTED end
    if item.signup then
        extra[#extra + 1] = string.format(L.EV_SHORT_AS, item.signup.name or item.signup.key or "?", roleName(L, item.signup.role))
    end
    local list = GE.In(ctx.book.signups[e.id])
    if GE.IsFull(e, list) then extra[#extra + 1] = L.EV_FULL
    elseif not item.signup and not item.made then extra[#extra + 1] = string.format(L.EV_SHORT_COUNT, #list) end
    if item.greyed then extra[#extra + 1] = EM.FactionText(e, ctx.myFactions, L) end
    if #extra > 0 then text = text .. "  -  " .. table.concat(extra, ", ") end
    return text, when .. " (" .. rel .. ")"
end

-- The lines of an opened event: { { text, role = colour role, font } }.
function EM.Detail(e, ctx)
    local L, book = ctx.L, ctx.book
    local out = {}
    local function add(text, role, font) if text and text ~= "" then out[#out + 1] = { text = text, role = role or "text", font = font } end end
    local when, rel = GE.When(e.at, ctx.now, ctx.offset, ctx.date, L)
    add(ctx.name(e), "heading", "heading")
    add(L["EV_KIND_" .. e.kind:upper()] .. "  |  " .. string.format(L.EV_BY, ctx.by(e)), "muted", "small")
    if e.status == "cancelled" then add(L.EV_CANCELLED_LONG, "bad") end
    add(when .. " (" .. rel .. ")", "text")
    local range, faction = EM.RangeText(e, L), EM.FactionText(e, ctx.myFactions, L)
    add(table.concat({ range or L.EV_ANY_LEVEL, faction or nil }, "  |  "), "text")
    if e.zone then add(string.format(L.EV_ZONE, e.zone), "text") end
    if e.note then add(e.note, "muted") end
    local k = book.confirms[e.id]
    if k then
        add(k.happened and L.EV_HAPPENED or L.EV_DID_NOT_HAPPEN, "section", "small")
        for _, c in ipairs(k.came or {}) do
            add(string.format(L.EV_CAME_LINE, c.name or c.key, roleName(L, c.role), tonumber(c.level) or 0), "text")
        end
        if k.run and tonumber(k.run.clear) and k.run.clear > 0 and ns.Format and ns.Format.Duration then
            add(string.format(L.EV_RUN_LINE, k.run.name or e.dungeon or "?", ns.Format.Duration(k.run.clear)), "muted")
        end
        return out
    end
    local list = GE.In(book.signups[e.id])
    add(string.format(L.EV_SIGNUPS_HEAD, GE.SlotsText(e, list, L)), "section", "small")
    if #list == 0 then add(L.EV_NO_SIGNUPS, "muted") end
    local over = false
    for _, s in ipairs(list) do
        local fit = GE.Fit({ level = s.level, faction = s.faction }, e)
        local extra = fit.over and (" " .. string.format(L.EV_OVER_MARK, fit.over)) or ""
        if fit.over then over = true end
        local friend = ctx.friendName and ctx.friendName(s.signer)
        local who = s.name or s.key
        if s.signer == ctx.me then who = string.format(L.EV_YOU_NAME, who)
        elseif friend and friend ~= who then who = string.format(L.EV_NAME_FRIEND, who, friend) end
        add(string.format(L.EV_SIGNUP_LINE, roleName(L, s.role), who, tonumber(s.level) or 0) .. extra, "text")
    end
    if over or (e.max and e.rule ~= "at") then add(L.EV_OVER_EXPLAIN, "muted", "small") end
    return out
end

-- The calendar's month (the event form's date picker): 6 weeks of 7 days starting on
-- Sunday (Austin, 2026-12-09), around the 1st of month/year. timeFn/dateFn: os.time/os.date (or the game's
-- time/date, which take the same tables). Each cell: { y, m, d, at (noon that day, local),
-- inMonth }. Also: title ("December 2026") and the weekday names, Sunday first.
function EM.MonthGrid(year, month, timeFn, dateFn)
    -- Normalise month overflow (13 -> January next year).
    local first = timeFn({ year = year, month = month, day = 1, hour = 12 })
    local t = dateFn("*t", first)
    year, month = t.year, t.month
    local back = t.wday - 1 -- days since Sunday (wday: 1 = Sunday)
    local cells = {}
    for i = 0, 41 do
        local at = timeFn({ year = year, month = month, day = 1 - back + i, hour = 12 })
        local c = dateFn("*t", at)
        cells[#cells + 1] = { y = c.year, m = c.month, d = c.day, at = at, inMonth = c.month == month }
    end
    local names = {}
    for i = 1, 7 do names[i] = dateFn("%a", cells[i].at) end
    return { year = year, month = month, title = dateFn("%B %Y", first), days = names, cells = cells }
end

-- The same day? (two local times)
function EM.SameDay(a, b, dateFn)
    return a and b and dateFn("%Y-%m-%d", a) == dateFn("%Y-%m-%d", b) or false
end
