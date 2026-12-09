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

-- One row of the Upcoming list. item: { event, greyed }.
function EM.UpcomingRow(item, ctx)
    local e, L = item.event, ctx.L
    local when, rel = GE.When(e.at, ctx.now, ctx.offset, ctx.date, L)
    local list = GE.In(ctx.book.signups[e.id])
    local marks = {}
    if e.status == "cancelled" then marks[#marks + 1] = L.EV_CANCELLED end
    if e.status == "open" and GE.IsFull(e, list) then marks[#marks + 1] = L.EV_FULL end
    local mine = EM.MyMark(e, ctx.book, ctx.me, L)
    if mine then marks[#marks + 1] = mine end
    local parts = { when .. " (" .. rel .. ")" }
    local range = EM.RangeText(e, L)
    if range then parts[#parts + 1] = range end
    local faction = EM.FactionText(e, ctx.myFactions, L)
    if faction then parts[#parts + 1] = faction end
    return {
        id = e.id,
        title = ctx.name(e),
        sub = table.concat(parts, "  |  "),
        by = ctx.by(e),
        slots = GE.SlotsText(e, list, L),
        marks = table.concat(marks, "  |  "),
        greyed = item.greyed or e.status == "cancelled",
        cancelled = e.status == "cancelled",
    }
end

function EM.PastRow(item, ctx)
    local e, k, L = item.event, item.confirm, ctx.L
    local when = ctx.date(L.EV_DATE_FORMAT, e.at - (ctx.offset or 0))
    local names = {}
    for _, c in ipairs(k.came or {}) do names[#names + 1] = c.name or c.key end
    local sub = string.format(L.EV_PAST_CAME, #names)
    if k.run and tonumber(k.run.clear) and k.run.clear > 0 then
        sub = sub .. "  |  " .. string.format(L.EV_PAST_CLEAR, ns.Format and ns.Format.Duration and ns.Format.Duration(k.run.clear) or tostring(k.run.clear))
    end
    return { id = e.id, title = ctx.name(e), sub = when .. "  |  " .. sub, by = ctx.by(e), slots = table.concat(names, ", "), marks = "" }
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
