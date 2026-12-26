-- Core/GroupEvents.lua
-- PURE: no WoW globals. Group events (2.0.0 Step 5, D-157): the records, who may join
-- with which character, role slots, what is due when, what is kept, and what to send.
--
-- Three kinds of record, each with one owner, each versioned (the newest wins):
--   event   { id, v, owner, by, byName, kind, title, dungeon, quests, zone, note, at,
--             faction, min, max, rule, slots, status, made }
--             owner: the creator's ledger ID; by: the posting character's key;
--             kind: "dungeon" | "quest" | "free"; at: the start, in SERVER time;
--             rule: "any" (anyone welcome) | "at" (at level only); slots: { tank, healer,
--             dps } or nil (any role); status: "open" | "cancelled"
--   sign-up { id (the event's), signer, v, key, name, class, level, faction, role, status }
--             signer: the signer's ledger ID (one sign-up per person per event);
--             role: "tank" | "healer" | "dps" | "any"; status: "in" | "out"
--   confirm { id (the event's), v, happened, came = { { key, name, class, level, role } },
--             run = { entered, clear, name } or nil }
-- Only the owner changes a record: the creator owns the event and its confirm, each
-- signer owns their sign-up, so the creator need not be online to get sign-ups (D-153).
--
-- A book is { events = { [id] = event }, signups = { [id] = { [signer] = sign-up } },
-- confirms = { [id] = confirm }, state = { [id] = { reminded, started, asked, ... } } }.

local _, ns = ...

local GE = {}
ns.GroupEvents = GE

GE.TITLE_MAX = 60
GE.NOTE_MAX = 140
GE.MAX_OWN = 10           -- upcoming events one creator may have
GE.MAX_OTHERS = 50        -- others' events kept
GE.OVER = 4               -- levels over the range that can still join, unless "at level only"
GE.QUEST_BELOW, GE.QUEST_ABOVE = 3, 4 -- a quest event's default range around the quest level
GE.REMIND = 900           -- the reminder, before the start
GE.START_LATE = 7200      -- the start pop-up is not shown more than this after the start
GE.ASK_AFTER = 3600       -- "Did this happen?" this long after the start (or at a later login)
GE.KEEP_UNCONFIRMED = 3 * 86400 -- events never confirmed, or that did not happen, go after this
GE.KEEP_CANCELLED = 86400
GE.DIGEST_DAYS = 14       -- confirmed events listed in a REQUEST
GE.MAX_SEND = 20          -- events sent in answer to one REQUEST
GE.ROLES = { "tank", "healer", "dps" }
GE.DUNGEON_SLOTS = { tank = 1, healer = 1, dps = 3 }

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- Text a player typed, made safe to show and send: no colour or link codes, no line
-- breaks, trimmed and cut to max letters (bytes; a cut never splits a letter).
function GE.Clean(text, max)
    local s = trim(tostring(text or ""):gsub("|", "/"):gsub("[%c]", " "):gsub("%s%s+", " "))
    if max and #s > max then
        local cut = max
        while cut > 0 and s:byte(cut + 1) and s:byte(cut + 1) >= 128 and s:byte(cut + 1) < 192 do cut = cut - 1 end
        s = trim(s:sub(1, cut))
    end
    return s
end

-- A new event's ID: the owner's ledger ID and the time in base 36.
function GE.NewId(owner, now)
    local n, out, digits = math.floor(tonumber(now) or 0), "", "0123456789abcdefghijklmnopqrstuvwxyz"
    repeat
        local d = n % 36
        out = digits:sub(d + 1, d + 1) .. out
        n = math.floor(n / 36)
    until n == 0
    return tostring(owner) .. "-" .. out
end

-- The default level range: a dungeon's own (DungeonLevels), or around the quests'
-- levels (-3 to +4). levels: the quests' levels. Returns min, max or nil.
function GE.DefaultRange(kind, dungeon, levels)
    if kind == "dungeon" then
        local r = ns.DungeonLevels and ns.DungeonLevels.For(dungeon)
        if r then return r[1], r[2] end
        return nil
    end
    if kind == "quest" then
        local lo, hi
        for _, l in ipairs(levels or {}) do
            l = tonumber(l)
            if l and l > 0 then
                lo = (not lo or l < lo) and l or lo
                hi = (not hi or l > hi) and l or hi
            end
        end
        if lo then return math.max(1, lo - GE.QUEST_BELOW), hi + GE.QUEST_ABOVE end
    end
    return nil
end

function GE.DefaultSlots(kind)
    if kind ~= "dungeon" then return nil end
    return { tank = GE.DUNGEON_SLOTS.tank, healer = GE.DUNGEON_SLOTS.healer, dps = GE.DUNGEON_SLOTS.dps }
end

local KINDS = { dungeon = true, quest = true, free = true }
local ROLE_OK = { tank = true, healer = true, dps = true, any = true }
local FACTIONS = { Horde = true, Alliance = true }
local function int(v) v = tonumber(v); return v and math.floor(v) or nil end
local function str(v, max) if type(v) ~= "string" then return nil end v = GE.Clean(v, max); return v ~= "" and v or nil end

-- An event checked (from a friend, or saved data): a clean copy, or nil.
function GE.Valid(e)
    if type(e) ~= "table" then return nil end
    local id, v, at = str(e.id, 40), int(e.v), int(e.at)
    if not id or not v or v < 1 or not at or at <= 0 or not KINDS[e.kind] then return nil end
    local owner = str(e.owner, 16)
    if not owner then return nil end
    local out = { id = id, v = v, owner = owner, by = str(e.by, 60), byName = str(e.byName, 60), kind = e.kind,
        title = str(e.title, GE.TITLE_MAX), dungeon = str(e.dungeon, 60), zone = str(e.zone, 60),
        note = str(e.note, GE.NOTE_MAX), at = at, faction = FACTIONS[e.faction] and e.faction or nil,
        min = int(e.min), max = int(e.max), rule = e.rule == "at" and "at" or "any",
        status = e.status == "cancelled" and "cancelled" or "open", made = int(e.made) }
    if out.min and out.min < 1 then out.min = 1 end
    if out.min and out.max and out.max < out.min then out.min, out.max = out.max, out.min end
    local quests = {}
    for _, q in ipairs(type(e.quests) == "table" and e.quests or {}) do
        q = int(q)
        if q and q > 0 and #quests < 10 then quests[#quests + 1] = q end
    end
    out.quests = #quests > 0 and quests or nil
    if type(e.slots) == "table" then
        local s = { tank = int(e.slots.tank) or 0, healer = int(e.slots.healer) or 0, dps = int(e.slots.dps) or 0 }
        for k, n in pairs(s) do s[k] = math.max(0, math.min(40, n)) end
        if s.tank + s.healer + s.dps > 0 then out.slots = s end
    end
    if not out.title and not out.dungeon and not out.quests then return nil end
    return out
end

function GE.ValidSignup(s)
    if type(s) ~= "table" then return nil end
    local id, signer, v, key = str(s.id, 40), str(s.signer, 16), int(s.v), str(s.key, 60)
    if not id or not signer or not v or v < 1 or not key then return nil end
    return { id = id, signer = signer, v = v, key = key, name = str(s.name, 60), class = str(s.class, 20),
        level = int(s.level), faction = FACTIONS[s.faction] and s.faction or nil,
        role = ROLE_OK[s.role] and s.role or "any", status = s.status == "out" and "out" or "in" }
end

function GE.ValidConfirm(k)
    if type(k) ~= "table" then return nil end
    local id, v = str(k.id, 40), int(k.v)
    if not id or not v or v < 1 then return nil end
    local came = {}
    for _, c in ipairs(type(k.came) == "table" and k.came or {}) do
        local key = type(c) == "table" and str(c.key, 60)
        if key and #came < 40 then
            came[#came + 1] = { key = key, name = str(c.name, 60), class = str(c.class, 20), level = int(c.level),
                role = ROLE_OK[c.role] and c.role or "any" }
        end
    end
    local run
    if type(k.run) == "table" and int(k.run.entered) then
        run = { entered = int(k.run.entered), clear = int(k.run.clear), name = str(k.run.name, 60) }
    end
    return { id = id, v = v, happened = k.happened == true, came = came, run = run }
end

-- Is `new` newer than what is held?
function GE.Newer(old, new)
    return new ~= nil and (old == nil or (tonumber(new.v) or 0) > (tonumber(old.v) or 0))
end

-- The book, with its four tables made sure of.
function GE.Book(t)
    t = type(t) == "table" and t or {}
    t.events, t.signups, t.confirms, t.state = t.events or {}, t.signups or {}, t.confirms or {}, t.state or {}
    return t
end

-- What an event is called: its title, else the dungeon, else "Quest: <first quest>".
function GE.Name(e, L, questName)
    if e.title then return e.title end
    if e.dungeon then return e.dungeon end
    if e.quests and e.quests[1] then
        local n = questName and questName(e.quests[1])
        return n and string.format(L.EV_QUEST_NAMED, n) or L.EV_KIND_QUEST
    end
    return L.EV_UNTITLED
end

-- Who may join ---------------------------------------------------------------------------

-- Can this character join? char: { level, faction }. Returns a result:
--   { ok = true }                       fits
--   { ok = true, over = n }             n levels over the range (1 to OVER), "anyone welcome"
--   { ok = false, why = "faction" }     the other faction
--   { ok = false, why = "low", need }   under the range
--   { ok = false, why = "high", top }   over it: more than OVER, or any with "at level only"
-- A character with no level saved fits; one with no faction saved is not held back.
function GE.Fit(char, e)
    if e.faction and char.faction and char.faction ~= e.faction then return { ok = false, why = "faction" } end
    local level = tonumber(char.level)
    if not level then return { ok = true } end
    if e.min and level < e.min then return { ok = false, why = "low", need = e.min } end
    if e.max and level > e.max then
        local over = level - e.max
        if e.rule ~= "at" and over <= GE.OVER then return { ok = true, over = over } end
        return { ok = false, why = "high", top = e.rule == "at" and e.max or e.max + GE.OVER }
    end
    return { ok = true }
end

-- My characters for the sign-up list: those that fit first (in range before over the
-- range), then the rest, each group nearest the range first. chars: { { key, char } }.
function GE.SortCharacters(chars, e)
    local function rank(fit) if not fit.ok then return 3 end return fit.over and 2 or 1 end
    local function distance(c)
        local l = tonumber(c.level) or 0
        if e.min and l < e.min then return e.min - l end
        if e.max and l > e.max then return l - e.max end
        return 0
    end
    local out = {}
    for _, item in ipairs(chars or {}) do
        local fit = GE.Fit(item.char, e)
        out[#out + 1] = { key = item.key, char = item.char, fit = fit, rank = rank(fit), distance = distance(item.char) }
    end
    table.sort(out, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.distance ~= b.distance then return a.distance < b.distance end
        return tostring(a.key) < tostring(b.key)
    end)
    return out
end

-- The reason a character cannot join, as text: "Alliance", "level 18, needs 24+",
-- "level 40, up to 32". factionName: the event's faction for the reader.
function GE.FitText(fit, char, e, L)
    if fit.ok and fit.over then return fit.over == 1 and L.EV_FIT_OVER_ONE or string.format(L.EV_FIT_OVER, fit.over) end
    if fit.ok then return nil end
    if fit.why == "faction" then return string.format(L.EV_FIT_FACTION, L["FACTION_" .. tostring(char.faction):upper()] or tostring(char.faction)) end
    if fit.why == "low" then return string.format(L.EV_FIT_LOW, tonumber(char.level) or 0, fit.need) end
    return string.format(L.EV_FIT_HIGH, tonumber(char.level) or 0, fit.top)
end

-- No character fits: the nearest one under the range and how long it would take at its
-- usual pace (levels per active hour). Returns { key, level, need, seconds } or nil.
-- chars: { { key, char, pace } }.
function GE.Closest(chars, e)
    if not e.min then return nil end
    local best
    for _, item in ipairs(chars or {}) do
        local c = item.char
        local level = tonumber(c.level)
        if level and level < e.min and not (e.faction and c.faction and c.faction ~= e.faction) then
            local gap = e.min - level
            if not best or gap < best.gap then best = { key = item.key, char = c, level = level, need = e.min, gap = gap, pace = item.pace } end
        end
    end
    if not best then return nil end
    if best.pace and best.pace > 0 then
        local done = tonumber(best.char.xpp) and best.char.xpp / 1000 or 0
        best.seconds = math.floor((best.gap - done) / best.pace * 3600 + 0.5)
    end
    return best
end

-- Sign-ups ------------------------------------------------------------------------------

-- The people in, in role order (tank, healer, dps, any), each role by name.
local ROLE_ORDER = { tank = 1, healer = 2, dps = 3, any = 4 }
function GE.In(signups)
    local out = {}
    for _, s in pairs(signups or {}) do if s.status == "in" then out[#out + 1] = s end end
    table.sort(out, function(a, b)
        local ra, rb = ROLE_ORDER[a.role] or 5, ROLE_ORDER[b.role] or 5
        if ra ~= rb then return ra < rb end
        return tostring(a.name or a.key) < tostring(b.name or b.key)
    end)
    return out
end

function GE.RoleCounts(list)
    local n = { tank = 0, healer = 0, dps = 0, any = 0, total = 0 }
    for _, s in ipairs(list or {}) do
        n[s.role] = (n[s.role] or 0) + 1
        n.total = n.total + 1
    end
    return n
end

-- Every slot taken? "Any role" sign-ups fill whatever is left. Events without slots are
-- never full (the slots are a guide, not a lock).
function GE.IsFull(e, list)
    if not e.slots then return false end
    local n = GE.RoleCounts(list)
    local spare = n.any
    for _, role in ipairs(GE.ROLES) do
        local short = (e.slots[role] or 0) - (n[role] or 0)
        if short > 0 then
            spare = spare - short
            if spare < 0 then return false end
        end
    end
    return true
end

-- "1/1 tank, 0/1 healer, 2/3 dps" or "4 signed up".
function GE.SlotsText(e, list, L)
    local n = GE.RoleCounts(list)
    if not e.slots then return string.format(n.total == 1 and L.EV_SIGNED_ONE or L.EV_SIGNED_MANY, n.total) end
    local parts = {}
    for _, role in ipairs(GE.ROLES) do
        if (e.slots[role] or 0) > 0 then
            parts[#parts + 1] = string.format(L.EV_SLOT, n[role] or 0, e.slots[role], L["EV_ROLE_" .. role:upper()])
        end
    end
    if n.any > 0 then parts[#parts + 1] = string.format(L.EV_SLOT_ANY, n.any) end
    return table.concat(parts, ", ")
end

-- Lists ---------------------------------------------------------------------------------

-- Upcoming events (open or cancelled, not yet past their start by more than the start
-- window), soonest first. filter: "mine" (only factions I have characters of) or "all".
-- myFactions: { Horde = true, ... }. Each item: { event, greyed } (greyed = the other
-- faction, shown "Horde only").
function GE.Upcoming(book, now, filter, myFactions)
    local out = {}
    for _, e in pairs(book.events or {}) do
        local confirm = book.confirms and book.confirms[e.id]
        if not confirm and e.at + GE.START_LATE >= now then
            local other = e.faction and myFactions and next(myFactions) ~= nil and not myFactions[e.faction]
            if not (other and filter ~= "all") then out[#out + 1] = { event = e, greyed = other or false } end
        end
    end
    table.sort(out, function(a, b)
        if a.event.at ~= b.event.at then return a.event.at < b.event.at end
        return a.event.id < b.event.id
    end)
    return out
end

-- Past events that happened (confirmed), newest first. friendOwner: only those this
-- ledger ID made or came to (nil = all). came(confirm, owner) tells whether they came.
function GE.Past(book, friendFilter)
    local out = {}
    for id, k in pairs(book.confirms or {}) do
        local e = book.events and book.events[id]
        if e and k.happened and (not friendFilter or friendFilter(e, k)) then out[#out + 1] = { event = e, confirm = k } end
    end
    table.sort(out, function(a, b)
        if a.event.at ~= b.event.at then return a.event.at > b.event.at end
        return a.event.id < b.event.id
    end)
    return out
end

-- Upcoming open events one person made or is signed up for (a friend's page), soonest
-- first. Each item: { event, made = true } or { event, signup }.
function GE.ForLedger(book, now, ledger)
    local out = {}
    if not ledger then return out end
    for _, e in pairs(book.events or {}) do
        if e.status == "open" and e.at + GE.START_LATE >= now and not (book.confirms or {})[e.id] then
            local s = book.signups and book.signups[e.id] and book.signups[e.id][ledger]
            if e.owner == ledger then out[#out + 1] = { event = e, made = true, signup = s and s.status == "in" and s or nil }
            elseif s and s.status == "in" then out[#out + 1] = { event = e, signup = s } end
        end
    end
    table.sort(out, function(a, b)
        if a.event.at ~= b.event.at then return a.event.at < b.event.at end
        return a.event.id < b.event.id
    end)
    return out
end

-- Upcoming events one creator has (for MAX_OWN).
function GE.OwnUpcoming(book, owner, now)
    local n = 0
    for _, e in pairs(book.events or {}) do
        if e.owner == owner and e.status == "open" and e.at >= now and not (book.confirms or {})[e.id] then n = n + 1 end
    end
    return n
end

-- Keeping ---------------------------------------------------------------------------------

-- Drop what is no longer kept: cancelled events a day after their time; events never
-- confirmed, or that did not happen, KEEP_UNCONFIRMED after it; others' upcoming events
-- beyond MAX_OTHERS (the furthest off first). Confirmed events that happened are kept
-- for good (like personal bests). Returns how many events went.
function GE.Prune(book, now, me)
    local gone = {}
    for id, e in pairs(book.events) do
        local k = book.confirms[id]
        if e.status == "cancelled" and now > e.at + GE.KEEP_CANCELLED then
            gone[#gone + 1] = id
        elseif not (k and k.happened) and now > e.at + GE.KEEP_UNCONFIRMED then
            gone[#gone + 1] = id
        end
    end
    for _, id in ipairs(gone) do book.events[id] = nil end
    local others = {}
    for id, e in pairs(book.events) do
        if e.owner ~= me and not book.confirms[id] then others[#others + 1] = e end
    end
    if #others > GE.MAX_OTHERS then
        table.sort(others, function(a, b) return a.at < b.at end)
        for i = GE.MAX_OTHERS + 1, #others do
            book.events[others[i].id] = nil
            gone[#gone + 1] = others[i].id
        end
    end
    for id in pairs(book.signups) do if not book.events[id] then book.signups[id] = nil end end
    for id in pairs(book.confirms) do if not book.events[id] then book.confirms[id] = nil end end
    for id in pairs(book.state) do if not book.events[id] then book.state[id] = nil end end
    return #gone
end

-- What is due ----------------------------------------------------------------------------

-- Am I in this event (any of my sign-ups is in), or did I make it?
function GE.Mine(book, e, me)
    if e.owner == me then return true end
    local s = book.signups[e.id] and book.signups[e.id][me]
    return s ~= nil and s.status == "in"
end

-- What to do now, each once: { remind = { events }, start = { events }, ask = { events } }.
--   remind: events I am in or made, REMIND before the start
--   start:  my events at their start (not more than START_LATE after it), for the pop-up
--   ask:    my events ASK_AFTER after the start (or at login after it, login = true),
--           not confirmed, until KEEP_UNCONFIRMED; "Later" snoozes to the next login
-- Marks what it returns as done in book.state.
function GE.Due(book, now, me, login)
    local out = { remind = {}, start = {}, ask = {} }
    for id, e in pairs(book.events) do
        local st = book.state[id] or {}
        book.state[id] = st
        if e.status == "open" then
            if not st.reminded and now >= e.at - GE.REMIND and now < e.at and GE.Mine(book, e, me) then
                st.reminded = true
                out.remind[#out.remind + 1] = e
            end
            if e.owner == me and not st.started and now >= e.at and now < e.at + GE.START_LATE then
                st.started = true
                out.start[#out.start + 1] = e
            end
            if e.owner == me and not book.confirms[id] and now >= e.at and now < e.at + GE.KEEP_UNCONFIRMED then
                local ready = now >= e.at + GE.ASK_AFTER or (login and now >= e.at)
                if ready and (not st.asked or (login and st.later)) then
                    st.asked, st.later = true, nil
                    out.ask[#out.ask + 1] = e
                end
            end
        end
    end
    for _, list in pairs(out) do table.sort(list, function(a, b) return a.at < b.at end) end
    return out
end

-- Became full now (was not at the last look). Marks it.
function GE.NewlyFull(book, e)
    local st = book.state[e.id] or {}
    book.state[e.id] = st
    local full = GE.IsFull(e, GE.In(book.signups[e.id]))
    if full and not st.full then
        st.full = true
        return true
    end
    if not full then st.full = nil end
    return false
end

-- Sending ---------------------------------------------------------------------------------

-- A short sum of an event's sign-ups and their versions, so two ledgers can tell
-- whether they hold the same sign-ups without listing them.
function GE.SignSum(signups)
    local parts = {}
    for signer, s in pairs(signups or {}) do parts[#parts + 1] = signer .. ":" .. tostring(s.v) end
    if #parts == 0 then return "0" end
    table.sort(parts)
    local h = 5381
    local text = table.concat(parts, ";")
    for i = 1, #text do h = (h * 33 + text:byte(i)) % 4294967296 end
    return string.format("%x", h)
end

-- What a REQUEST lists: upcoming events and those confirmed in the last DIGEST_DAYS.
-- { { id, v, sum, kv } }.
function GE.Digest(book, now)
    local out = {}
    for id, e in pairs(book.events) do
        local k = book.confirms[id]
        if (not k and e.at + GE.KEEP_UNCONFIRMED >= now) or (k and e.at + GE.DIGEST_DAYS * 86400 >= now) then
            out[#out + 1] = { id = id, v = e.v, sum = GE.SignSum(book.signups[id]), kv = k and k.v or 0 }
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

-- What to send to a friend who sent `theirs` ({ [id] = { v, sum, kv } }) and lists the
-- ledgers they hold directly (`owners`: set of ledger IDs, their own included).
-- mayShare(event): may this event go to them at all (my own, or the owner lets it be
-- relayed and has not blocked them). Returns { events, signups, confirms }.
function GE.ToSend(book, now, theirs, owners, mayShare)
    local out = { events = {}, signups = {}, confirms = {} }
    local list = {}
    for _, d in ipairs(GE.Digest(book, now)) do
        local e = book.events[d.id]
        if owners[e.owner] and mayShare(e) then list[#list + 1] = { e = e, d = d } end
    end
    table.sort(list, function(a, b) return a.e.at < b.e.at end)
    for _, item in ipairs(list) do
        if #out.events >= GE.MAX_SEND then break end
        local t = theirs[item.e.id]
        if not t or (t.v or 0) < item.e.v then out.events[#out.events + 1] = item.e end
        if not t or t.sum ~= item.d.sum then
            for _, s in pairs(book.signups[item.e.id] or {}) do out.signups[#out.signups + 1] = s end
        end
        local k = book.confirms[item.e.id]
        if k and (not t or (t.kv or 0) < k.v) then out.confirms[#out.confirms + 1] = k end
    end
    table.sort(out.signups, function(a, b)
        if a.id ~= b.id then return a.id < b.id end
        return a.signer < b.signer
    end)
    return out
end

-- Words -----------------------------------------------------------------------------------

-- The whisper to a friend on another character (D-153: plain words, no emoji). template
-- has {event}, {character} and {role}.
function GE.WhisperText(template, eventName, character, roleName)
    local function plain(s) return (tostring(s or "?"):gsub("%%", "%%%%")) end
    local text = tostring(template or "")
    text = text:gsub("{event}", plain(eventName)):gsub("{character}", plain(character)):gsub("{role}", plain(roleName))
    return GE.Clean(text, 255)
end

-- One of the offline lines, the same for one person every time (lines: a list).
function GE.OfflineLine(lines, seed)
    if type(lines) ~= "table" or #lines == 0 then return "" end
    local h = 0
    for i = 1, #tostring(seed or "") do h = (h * 31 + tostring(seed):byte(i)) % 1000003 end
    return lines[h % #lines + 1]
end

-- When, for the reader: their local time. at: server time; offset: server - local
-- seconds. dateFn: os.date or the game's date. Returns "Sat 12 Dec 20:00", and how far
-- off: "in 3 days", "in 2h 10m", "in 5 min", "started 10 min ago", "2 days ago".
function GE.When(at, serverNow, offset, dateFn, L)
    local localAt = at - (offset or 0)
    local text = dateFn(L.EV_DATE_FORMAT, localAt)
    local d = at - serverNow
    local rel
    if d >= 2 * 86400 then rel = string.format(L.EV_IN_DAYS, math.floor(d / 86400))
    elseif d >= 3600 then rel = string.format(L.EV_IN_HOURS, math.floor(d / 3600), math.floor((d % 3600) / 60))
    elseif d > 0 then rel = string.format(L.EV_IN_MINUTES, math.max(1, math.ceil(d / 60)))
    elseif -d < 3600 then rel = string.format(L.EV_STARTED_MIN, math.max(0, math.floor(-d / 60)))
    elseif -d < 2 * 86400 then rel = string.format(L.EV_AGO_HOURS, math.floor(-d / 3600))
    else rel = string.format(L.EV_AGO_DAYS, math.floor(-d / 86400)) end
    return text, rel
end

-- A typed time (D-169): "20:30", "8:30 PM", "8:07pm", "830pm", "8 pm", "2030", "8.30".
-- Returns hour (0-23) and minute, or nil when it is not a time.
function GE.ParseTime(text)
    if type(text) ~= "string" then return nil end
    local t = text:lower():gsub("%s+", ""):gsub("%.m%.?$", "m")
    local ampm
    t = t:gsub("([ap])m?$", function(x) ampm = x return "" end)
    local h, m
    local a, b = t:match("^(%d%d?)[:%.h](%d%d)$")
    if a then
        h, m = tonumber(a), tonumber(b)
    elseif t:match("^%d%d%d%d?$") then
        h, m = tonumber(t:sub(1, #t - 2)), tonumber(t:sub(-2))
    elseif t:match("^%d%d?$") then
        h, m = tonumber(t), 0
    else
        return nil
    end
    if m > 59 then return nil end
    if ampm then
        if h < 1 or h > 12 then return nil end
        if h == 12 then h = 0 end
        if ampm == "p" then h = h + 12 end
    elseif h > 23 then
        return nil
    end
    return h, m
end

-- What changed between two versions of an event that people signed up to need to hear
-- about (D-169): "cancelled", "moved" (day or time), or nil (nothing, or only words).
function GE.Change(old, new)
    if type(old) ~= "table" or type(new) ~= "table" then return nil end
    if new.status == "cancelled" and old.status ~= "cancelled" then return "cancelled" end
    if new.status == "open" and old.at ~= new.at then return "moved" end
    return nil
end

-- The run this dungeon event became: a run of that dungeon entered from an hour before
-- the start to four hours after it, the nearest to the start. runs: a character's
-- dungeons list. Returns the run or nil.
function GE.FindRun(runs, e)
    if e.kind ~= "dungeon" or not e.dungeon then return nil end
    local base = ns.Wings and ns.Wings.Base or function(n) return n end
    local best, bestGap
    for _, r in ipairs(runs or {}) do
        local entered = tonumber(r.entered)
        if entered and r.name and base(r.name) == base(e.dungeon) and entered >= e.at - 3600 and entered <= e.at + 4 * 3600 then
            local gap = math.abs(entered - e.at)
            if not bestGap or gap < bestGap then best, bestGap = r, gap end
        end
    end
    return best
end

-- Ticks for the checklist from a run's group: sign-ups whose character name is in the
-- run's party (names kept for ledger friends), and mine. Returns { [signer] = true }.
function GE.CameFromRun(signups, run, me, myKeys)
    local names = {}
    for _, p in ipairs(run and run.party or {}) do
        if type(p.name) == "string" then names[(p.name:match("^([^%-%s]+)") or p.name):lower()] = true end
    end
    local out = {}
    for signer, s in pairs(signups or {}) do
        if s.status == "in" then
            local short = tostring(s.name or s.key):match("^([^%-%s]+)")
            if (short and names[short:lower()]) or (signer == me and myKeys and myKeys[s.key]) then out[signer] = true end
        end
    end
    return out
end
