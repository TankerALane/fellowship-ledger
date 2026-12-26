-- Core/EventBook.lua
-- Group events at run time (2.0.0 Step 5, D-157): the saved book, posting, editing and
-- cancelling my events, signing up (with any of my characters), confirming, and the
-- timed parts: the reminder, the start pop-up, "Did this happen?" and the notices.
-- The rules are in Core/GroupEvents.lua (pure); sending is Comms/EventSync.lua.
--
-- Saved in db.groupEvents (the fake set's own book while /fl fake is on: nothing of it
-- is ever sent). Event times are SERVER time (GetServerTime): an appointment shared
-- between computers whose clocks can differ (REVIEW-2.0, section 4).

local _, ns = ...
local L = ns.L
local GE = ns.GroupEvents

local EB = {}
ns.EventBook = EB

EB.TICK = 20 -- seconds between looks at what is due

local function plain(v)
    if v == nil or ns.Compat.IsSecret(v) then return nil end
    return v
end

-- Server time, and how far the server's clock is from this computer's (server - local).
function EB.ServerNow()
    local ok, t = ns.Compat.Try("GetServerTime")
    t = ok and plain(t) or nil
    if type(t) == "number" and t > 0 then return math.floor(t) end
    return time()
end
function EB.Offset() return EB.ServerNow() - time() end

-- My ledger ID: the same on every computer of one Battle.net account (a hash of the
-- BattleTag, which is how Battle.net friends know me: "bn:<BattleTag>"), else one made
-- once for this ledger. Friends learn it from my HELLO (Comms/Sync.lua).
function EB.Me()
    if not ns.db then return nil end
    if ns.Data.IsFake() then return "fakeme" end
    if EB.me then return EB.me end
    local ok, _, tag = ns.Compat.Try("BNGetInfo")
    tag = ok and plain(tag) or nil
    if type(tag) == "string" and tag:find("#", 1, true) then
        ns.db.ledgerId = ns.Relay.Hash("bn:" .. tag)
    elseif not ns.db.ledgerId then
        ns.db.ledgerId = ns.Relay.Hash("ch:" .. tostring(ns.Store.key) .. ":" .. tostring(time()))
    end
    EB.me = ns.db.ledgerId
    return EB.me
end

-- A friend's ledger ID: from their HELLO, else (a Battle.net friend) from their tag.
function EB.FriendLedger(id, f)
    if f and f.ledgerId then return f.ledgerId end
    if type(id) == "string" and id:sub(1, 3) == "bn:" then return ns.Relay.Hash(id) end
    return nil
end

-- The friend (id, record) whose ledger ID this is, if they are a direct friend and not
-- blocked; nil otherwise.
function EB.FriendBy(ledger)
    if not ledger then return nil end
    for id, f in pairs(ns.Data.Friends() or {}) do
        if EB.FriendLedger(id, f) == ledger then
            if ns.FriendsModel.IsBlocked(ns.db.blocklist, f) then return nil end
            return id, f
        end
    end
    return nil
end

function EB.Book()
    if ns.Data.IsFake() then
        if not ns.db.fake.events and ns.FakeData then ns.FakeData.AddEvents(ns.db.fake, time()) end
        ns.db.fake.events = GE.Book(ns.db.fake.events)
        return ns.db.fake.events
    end
    ns.db.groupEvents = GE.Book(ns.db.groupEvents)
    return ns.db.groupEvents
end

-- Friends whose ledger is older than group events (before 2.0.0): they keep everything
-- else, but see no events (D-157). Names, sorted; blocked friends left out.
EB.EVENTS_VERSION = "2.0.0"
function EB.OlderFriends()
    local out = {}
    if ns.Data.IsFake() then return out end
    for _, f in pairs(ns.Data.Friends() or {}) do
        if f.version and not ns.FriendsModel.IsBlocked(ns.db.blocklist, f)
            and ns.Merge.CompareVersions(f.version, EB.EVENTS_VERSION) == -1 then
            out[#out + 1] = f.name or "?"
        end
    end
    table.sort(out)
    return out
end

-- My characters, { { key, char } } sorted by key; and the factions I play.
function EB.MyCharacters()
    local out = {}
    for key, c in pairs(ns.Data.Characters() or {}) do out[#out + 1] = { key = key, char = c } end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end
function EB.MyFactions()
    local set = {}
    for _, item in ipairs(EB.MyCharacters()) do
        if item.char.faction then set[item.char.faction] = true end
    end
    return set
end

-- A character's name to show ("Hamlet Ratt" on Forever).
function EB.CharName(key, c)
    return (c and (c.display or c.name)) or tostring(key):match("^([^%-]+)") or tostring(key)
end

-- Who made an event, for the reader: me, or "Character (Friend)".
function EB.ByText(e)
    if e.owner == EB.Me() then return string.format(L.EV_BY_ME, e.byName or "?") end
    local _, f = EB.FriendBy(e.owner)
    local friend = f and f.name
    if friend and e.byName and friend ~= e.byName then return string.format(L.EV_BY_FRIEND, e.byName, friend) end
    return e.byName or friend or "?"
end

-- An event's name. Quest names come from Questie or the game.
function EB.Name(e)
    return GE.Name(e, L, function(id)
        local ok, info = pcall(ns.QuestChains.QuestInfo, id)
        return ok and type(info) == "table" and info.name or nil
    end)
end

local function refresh()
    if ns.MainWindow and ns.MainWindow.frame and ns.MainWindow.frame:IsShown() then ns.MainWindow.Refresh() end
end
EB.Refresh = refresh

local function send(kind, records)
    if ns.EventSync and not ns.Data.IsFake() then ns.EventSync.Broadcast(kind, records) end
end

-- Posting -----------------------------------------------------------------------------

-- Post a new event, or change one of mine (fields.id set). fields: kind, title, dungeon,
-- quests, zone, note, at (server time), min, max, rule, slots. Returns the event, or
-- nil and a message.
function EB.Post(fields)
    local me = EB.Me()
    local book = EB.Book()
    local now = EB.ServerNow()
    local old = fields.id and book.events[fields.id]
    if old and old.owner ~= me then return nil, L.EV_ERR_NOT_YOURS end
    if not old and GE.OwnUpcoming(book, me, now) >= GE.MAX_OWN then return nil, string.format(L.EV_ERR_TOO_MANY, GE.MAX_OWN) end
    if not fields.at or fields.at < now - 300 then return nil, L.EV_ERR_PAST end
    local char = ns.Store.char or {}
    local e = GE.Valid({ id = old and old.id or GE.NewId(me, now), v = old and old.v + 1 or 1, owner = me,
        by = old and old.by or ns.Store.key, byName = old and old.byName or EB.CharName(ns.Store.key, char),
        kind = fields.kind, title = fields.title, dungeon = fields.dungeon, quests = fields.quests, zone = fields.zone,
        note = fields.note, at = fields.at, faction = old and old.faction or char.faction, min = fields.min,
        max = fields.max, rule = fields.rule, slots = fields.slots, status = "open", made = old and old.made or now })
    if not e then return nil, L.EV_ERR_INCOMPLETE end
    book.events[e.id] = e
    if old then
        local st = book.state[e.id]
        if st and old.at ~= e.at then st.reminded, st.started, st.asked = nil, nil, nil end
    end
    send("E", { e })
    refresh()
    return e
end

function EB.Cancel(id)
    local book = EB.Book()
    local e = book.events[id]
    if not e or e.owner ~= EB.Me() then return false end
    e.status, e.v = "cancelled", e.v + 1
    send("E", { e })
    refresh()
    return true
end

-- Signing up ---------------------------------------------------------------------------

function EB.MySignup(id)
    local s = EB.Book().signups[id]
    return s and s[EB.Me()]
end

-- Sign up (or change it) with one of my characters and a role. Returns true, or false
-- and a message (that character cannot join).
function EB.SignUp(id, key, role)
    local book = EB.Book()
    local e = book.events[id]
    local c = (ns.Data.Characters() or {})[key]
    if not e or not c then return false, L.EV_ERR_GONE end
    if e.status ~= "open" then return false, L.EV_CANCELLED end
    local fit = GE.Fit(c, e)
    if not fit.ok then return false, GE.FitText(fit, c, e, L) end
    local me = EB.Me()
    book.signups[id] = book.signups[id] or {}
    local old = book.signups[id][me]
    local s = GE.ValidSignup({ id = id, signer = me, v = old and old.v + 1 or 1, key = key, name = EB.CharName(key, c),
        class = c.class, level = c.level, faction = c.faction, role = role, status = "in" })
    book.signups[id][me] = s
    send("G", { s })
    EB.CheckFull(e)
    refresh()
    return true
end

function EB.Withdraw(id)
    local s = EB.MySignup(id)
    if not s or s.status == "out" then return false end
    s.status, s.v = "out", s.v + 1
    send("G", { s })
    EB.CheckFull(EB.Book().events[id])
    refresh()
    return true
end

-- Confirming ---------------------------------------------------------------------------

-- The creator answers "Did this happen?". came: { { key, name, class, level, role } }
-- (ticked sign-ups and anyone added); run: the recorded run it became, if any.
function EB.Confirm(id, happened, came, run)
    local book = EB.Book()
    local e = book.events[id]
    if not e or e.owner ~= EB.Me() then return false end
    local old = book.confirms[id]
    local k = GE.ValidConfirm({ id = id, v = old and old.v + 1 or 1, happened = happened, came = came or {},
        run = run and { entered = run.entered, clear = run.clear, name = run.name } or nil })
    book.confirms[id] = k
    send("K", { k })
    refresh()
    return true
end

-- "Later": asked again at the next login.
function EB.Later(id)
    local st = EB.Book().state[id]
    if st then st.later = true end
end

-- The recorded run this dungeon event became, from any of my characters.
function EB.FindRun(e)
    local best
    for _, item in ipairs(EB.MyCharacters()) do
        local r = GE.FindRun(item.char.dungeons, e)
        if r and (not best or math.abs(r.entered - e.at) < math.abs(best.entered - e.at)) then best = r end
    end
    return best
end

-- Notices -----------------------------------------------------------------------------

local function on(setting) return ns.db.settings[setting] ~= false end

local function open(id)
    return function() if ns.EventsTab and ns.EventsTab.Open then ns.EventsTab.Open(id) end end
end

-- eventToasts turns every event pop-up off; eventSticky keeps them on screen until
-- clicked instead of fading like other notices (Austin, 2026-12-10, D-161).
function EB.Notice(setting, title, lines, id, kind)
    if not (on("eventToasts") and on(setting)) then return end
    local sticky = on("eventSticky")
    ns.Toast.Show(title, lines, { kind = kind or "friend", label = L.NOTICE_K_EVENT, sticky = sticky,
        action = sticky and L.EV_NOTICE_OPEN_STICKY or L.EV_NOTICE_OPEN, onClick = open(id) })
end

-- A new event from a friend (called by EventSync for an event not held before).
function EB.NewFromFriend(e)
    if e.status ~= "open" or e.at < EB.ServerNow() then return end
    local when, rel = GE.When(e.at, EB.ServerNow(), EB.Offset(), date, L)
    EB.Notice("eventNew", string.format(L.EV_NOTICE_NEW, EB.ByText(e)), { EB.Name(e) .. " - " .. when .. " (" .. rel .. ")" }, e.id)
end

-- A friend's event I hold changed (EventSync, D-169). Its reminder and start follow a
-- new time; and if I am signed up, a moved day or time, or a cancel, is told.
function EB.Changed(old, e)
    local change = GE.Change(old, e)
    if not change or e.owner == EB.Me() then return end
    local book = EB.Book()
    if change == "moved" then
        local st = book.state[e.id]
        if st then st.reminded, st.started, st.asked = nil, nil, nil end
    end
    local mine = book.signups[e.id] and book.signups[e.id][EB.Me()]
    if not (mine and mine.status == "in") then return end
    local now = EB.ServerNow()
    if change == "cancelled" then
        if old.at < now then return end -- long over: nothing to tell
        EB.Notice("eventChanged", string.format(L.EV_NOTICE_CANCELLED, EB.Name(e)), { string.format(L.EV_NOTICE_CANCELLED_BY, EB.ByText(e)) }, e.id)
        return
    end
    if e.at < now then return end
    local when, rel = GE.When(e.at, now, EB.Offset(), date, L)
    local was = GE.When(old.at, now, EB.Offset(), date, L)
    EB.Notice("eventChanged", string.format(L.EV_NOTICE_MOVED, EB.Name(e)),
        { string.format(L.EV_NOTICE_MOVED_TEXT, when, rel), string.format(L.EV_NOTICE_MOVED_WAS, was) }, e.id)
end

-- Someone signed up to my event (a sign-up that was not in before).
function EB.SignedUp(e, s)
    if e.owner ~= EB.Me() or s.signer == EB.Me() then return end
    EB.Notice("eventSignup", string.format(L.EV_NOTICE_SIGNUP, s.name or "?", EB.Name(e)),
        { string.format(L.EV_NOTICE_SIGNUP_ROLE, L["EV_ROLE_" .. tostring(s.role):upper()] or s.role, tonumber(s.level) or 0,
            GE.SlotsText(e, GE.In(EB.Book().signups[e.id]), L)) }, e.id)
end

-- Every slot of an event I made or joined just got filled: a banner.
function EB.CheckFull(e)
    if not e or e.status ~= "open" then return end
    local book = EB.Book()
    if GE.NewlyFull(book, e) and GE.Mine(book, e, EB.Me()) and on("eventToasts") and on("eventFull") then
        ns.Toast.Show(string.format(L.EV_FULL_TITLE, EB.Name(e)), { L.EV_FULL_TEXT }, { kind = "goal", big = true,
            label = L.NOTICE_K_EVENT, button = L.EV_NOTICE_OPEN_BUTTON, onClick = open(e.id), iconTex = "check" })
    end
end

-- What is due --------------------------------------------------------------------------

function EB.Tick(login)
    if not ns.db or ns.Data.IsFake() then return end
    local book = EB.Book()
    local now = EB.ServerNow()
    local me = EB.Me()
    GE.Prune(book, now, me)
    local due = GE.Due(book, now, me, login)
    for _, e in ipairs(due.remind) do
        local _, rel = GE.When(e.at, now, EB.Offset(), date, L)
        EB.Notice("eventReminder", string.format(L.EV_NOTICE_REMIND, EB.Name(e)), { rel }, e.id, "you")
    end
    for _, e in ipairs(due.start) do
        if ns.EventStart then ns.EventStart.ShowStart(e) end
    end
    for _, e in ipairs(due.ask) do
        if ns.EventStart then ns.EventStart.Ask(e) end
    end
end

local started = false
function EB.Start()
    if started then return end
    started = true
    EB.Me()
    ns.Events.After(15, function() pcall(EB.Tick, true) end)
    ns.Events.Every(EB.TICK, "groupEvents", function() pcall(EB.Tick, false) end)
end
