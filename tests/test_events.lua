-- Group events (2.0.0 Step 5, D-157): the rules (Core/GroupEvents.lua), the wire format
-- (Comms/EventCodec.lua), the list rows (UI/EventsModel.lua), three mock clients sharing
-- events, sign-ups and confirms, and the Events tab and dialogs loading.
local H = ...
local Mock = dofile(H.ROOT .. "/tests/wowmock.lua")

local NOW = os.time({ year = 2026, month = 12, day = 8, hour = 18 })
local DAY = 86400

-- Pure: rules ---------------------------------------------------------------------------

local function event(over)
    local e = { id = "abc-1", v = 1, owner = "abc", by = "Alice-Realm", byName = "Alice", kind = "dungeon",
        dungeon = "The Deadmines", at = NOW + DAY, faction = "Alliance", min = 17, max = 26, rule = "any",
        slots = { tank = 1, healer = 1, dps = 3 }, status = "open", made = NOW }
    for k, v in pairs(over or {}) do e[k] = v end
    return e
end

H.test("events: who may join (range, a few over, at level only, faction)", function()
    local GE = H.pureNamespace().GroupEvents
    local e = event()
    H.ok(GE.Fit({ level = 20, faction = "Alliance" }, e).ok)
    local over = GE.Fit({ level = 29, faction = "Alliance" }, e)
    H.ok(over.ok and over.over == 3, "3 over can join")
    local high = GE.Fit({ level = 31, faction = "Alliance" }, e)
    H.ok(not high.ok and high.why == "high" and high.top == 30)
    local low = GE.Fit({ level = 12, faction = "Alliance" }, e)
    H.ok(not low.ok and low.why == "low" and low.need == 17)
    H.eq(GE.Fit({ level = 20, faction = "Horde" }, e).why, "faction")
    local at = event({ rule = "at" })
    H.ok(not GE.Fit({ level = 27, faction = "Alliance" }, at).ok, "at level only: no one over")
    H.ok(GE.Fit({ faction = "Alliance" }, e).ok, "no level saved: not held back")
end)

H.test("events: my characters sorted, fitting first, with reasons", function()
    local ns = H.pureNamespace()
    local GE, L = ns.GroupEvents, ns.L
    local e = event()
    local sorted = GE.SortCharacters({
        { key = "Low-R", char = { level = 10, faction = "Alliance" } },
        { key = "Over-R", char = { level = 28, faction = "Alliance" } },
        { key = "Horde-R", char = { level = 20, faction = "Horde" } },
        { key = "Fit-R", char = { level = 20, faction = "Alliance" } },
    }, e)
    H.eq(sorted[1].key, "Fit-R")
    H.eq(sorted[2].key, "Over-R")
    H.eq(GE.FitText(sorted[2].fit, sorted[2].char, e, L), "Can join, 2 levels over")
    H.eq(GE.FitText({ ok = true, over = 1 }, { level = 27 }, e, L), "Can join, 1 level over", "one level, not levels")
    H.eq(GE.FitText(sorted[3].fit, sorted[3].char, e, L), "Horde")
    H.eq(GE.FitText(sorted[4].fit, sorted[4].char, e, L), "Level 10, needs 17+")
end)

H.test("events: no character fits, the nearest and how long at its usual pace", function()
    local GE = H.pureNamespace().GroupEvents
    local e = event({ min = 24, max = 32 })
    local best = GE.Closest({
        { key = "A", char = { level = 22, faction = "Alliance", xpp = 500 }, pace = 0.5625 }, -- 1.5 levels left
        { key = "B", char = { level = 18, faction = "Alliance" }, pace = 1 },
        { key = "H", char = { level = 23, faction = "Horde" }, pace = 1 },
    }, e)
    H.eq(best.key, "A")
    H.eq(best.gap, 2)
    H.eq(best.seconds, math.floor(1.5 / 0.5625 * 3600 + 0.5), "2h 40m")
    H.eq(GE.Closest({ { key = "H", char = { level = 40, faction = "Alliance" } } }, e), nil, "only over: nothing to level")
end)

H.test("events: slots, full, and the counts line", function()
    local ns = H.pureNamespace()
    local GE, L = ns.GroupEvents, ns.L
    local e = event()
    local list = { { role = "tank", status = "in" }, { role = "healer", status = "in" }, { role = "dps", status = "in" },
        { role = "dps", status = "in" } }
    H.ok(not GE.IsFull(e, list))
    H.eq(GE.SlotsText(e, list, L), "1/1 Tank, 1/1 Healer, 2/3 DPS")
    list[#list + 1] = { role = "any", status = "in" }
    H.ok(GE.IsFull(e, list), "any role fills the last dps")
    H.eq(GE.SlotsText(event({ slots = false }), list, L), "5 signed up")
    local none = event()
    none.slots = nil
    H.ok(not GE.IsFull(none, list), "no slots: never full")
end)

H.test("events: what is due happens once (reminder, start, ask, later)", function()
    local GE = H.pureNamespace().GroupEvents
    local book = GE.Book({})
    local e = event({ owner = "me", id = "me-1" })
    book.events[e.id] = e
    local d = GE.Due(book, e.at - 600, "me", false)
    H.eq(#d.remind, 1)
    H.eq(#GE.Due(book, e.at - 500, "me", false).remind, 0, "once")
    d = GE.Due(book, e.at + 10, "me", false)
    H.eq(#d.start, 1)
    H.eq(#d.ask, 0, "not asked straight away")
    H.eq(#GE.Due(book, e.at + 3700, "me", false).ask, 1)
    H.eq(#GE.Due(book, e.at + 3800, "me", false).ask, 0, "asked once")
    book.state[e.id].later = true
    H.eq(#GE.Due(book, e.at + 7200, "me", false).ask, 0, "later: not until the next login")
    H.eq(#GE.Due(book, e.at + 7200, "me", true).ask, 1, "asked again at login")
    -- Someone else's event: a reminder if I signed up, never the start or the question.
    local other = event({ owner = "f", id = "f-1" })
    book.events[other.id] = other
    H.eq(#GE.Due(book, other.at - 600, "me", false).remind, 0, "not mine")
    book.signups[other.id] = { me = { signer = "me", status = "in" } }
    book.state[other.id] = nil
    d = GE.Due(book, other.at - 600, "me", false)
    H.eq(#d.remind, 1)
    d = GE.Due(book, other.at + 3700, "me", true)
    H.eq(#d.start + #d.ask, 0)
end)

H.test("events: keeping and clearing (confirmed kept, others cleared)", function()
    local GE = H.pureNamespace().GroupEvents
    local book = GE.Book({})
    book.events.a = event({ id = "a", at = NOW })
    book.events.b = event({ id = "b", at = NOW })
    book.events.c = event({ id = "c", at = NOW, status = "cancelled" })
    book.confirms.a = { id = "a", v = 1, happened = true, came = {} }
    book.signups.b = { x = { status = "in" } }
    H.eq(GE.Prune(book, NOW + DAY + 10, "me"), 1, "the cancelled one after a day")
    H.eq(GE.Prune(book, NOW + 4 * DAY, "me"), 1, "unconfirmed after a few days")
    H.ok(book.events.a, "confirmed: kept for good")
    H.eq(book.signups.b, nil, "its sign-ups go with it")
end)

H.test("events: what to send (only what they lack, only what may be shared)", function()
    local GE = H.pureNamespace().GroupEvents
    local book = GE.Book({})
    book.events.a = event({ id = "a", owner = "me", v = 3 })
    book.events.b = event({ id = "b", owner = "friend", v = 1 })
    book.signups.a = { s1 = { id = "a", signer = "s1", v = 2, status = "in" } }
    local all = function() return true end
    local out = GE.ToSend(book, NOW, {}, { me = true, friend = true }, all)
    H.eq(#out.events, 2)
    H.eq(#out.signups, 1)
    local theirs = { a = { v = 3, sum = GE.SignSum(book.signups.a), kv = 0 }, b = { v = 1, sum = "0", kv = 0 } }
    out = GE.ToSend(book, NOW, theirs, { me = true, friend = true }, all)
    H.eq(#out.events + #out.signups + #out.confirms, 0, "they hold the same: nothing")
    out = GE.ToSend(book, NOW, {}, { me = true }, all)
    H.eq(#out.events, 1, "not a ledger they hold directly: never sent")
    out = GE.ToSend(book, NOW, {}, { me = true, friend = true }, function(e) return e.owner == "me" end)
    H.eq(#out.events, 1, "not shareable: never sent")
end)

H.test("events: whisper words, offline lines, times", function()
    local ns = H.pureNamespace()
    local GE, L = ns.GroupEvents, ns.L
    local text = GE.WhisperText(L.EV_WHISPER_TEXT, "The Deadmines", "Brannoc", "Tank")
    H.ok(text:find("The Deadmines", 1, true) and text:find("Brannoc", 1, true) and text:find("Tank", 1, true), text)
    H.eq(GE.WhisperText("{event} 100%", "a%b", "x", "y"), "a%b 100%", "percent signs kept")
    H.eq(GE.OfflineLine(L.EV_OFFLINE_LINES, "bob"), GE.OfflineLine(L.EV_OFFLINE_LINES, "bob"), "the same line each time")
    for _, line in ipairs(L.EV_OFFLINE_LINES) do
        H.ok(not line:find("[\240-\244]"), "no emoji: " .. line)
    end
    H.ok(not L.EV_WHISPER_TEXT:find("[\240-\244]"), "no emoji in the whisper")
    local _, rel = GE.When(NOW + 4 * DAY, NOW, 0, os.date, L)
    H.eq(rel, "in 4 days")
    _, rel = GE.When(NOW + 2 * 3600 + 40 * 60, NOW, 0, os.date, L)
    H.eq(rel, "in 2h 40m")
    _, rel = GE.When(NOW - 600, NOW, 0, os.date, L)
    H.eq(rel, "started 10 min ago")
    local shown = GE.When(NOW, NOW + 3600, 3600, os.date, L)
    H.eq(shown, os.date(L.EV_DATE_FORMAT, NOW - 3600), "server time shown in local time")
end)

H.test("events: the run an event became, and who came from it", function()
    local ns = H.pureNamespace()
    local GE = ns.GroupEvents
    local e = event()
    local runs = { { name = "The Deadmines", entered = e.at - 7200 }, { name = "The Deadmines", entered = e.at + 600,
        party = { { name = "Bob" }, { name = "Carol-Realm" } } }, { name = "Wailing Caverns", entered = e.at } }
    local r = GE.FindRun(runs, e)
    H.eq(r.entered, e.at + 600)
    local signups = { b = { status = "in", name = "Bob", key = "Bob-Realm" }, d = { status = "in", name = "Dan", key = "Dan-Realm" },
        me = { status = "in", name = "Me", key = "Me-Realm" } }
    local came = GE.CameFromRun(signups, r, "me", { ["Me-Realm"] = true })
    H.ok(came.b and came.me and not came.d)
    H.eq(GE.FindRun(runs, event({ kind = "free", title = "x" })), nil)
end)

H.test("events: checked on the way in (bad records dropped, long text cut)", function()
    local GE = H.pureNamespace().GroupEvents
    H.eq(GE.Valid(event({ kind = "raid" })), nil)
    H.eq(GE.Valid(event({ at = "soon" })), nil)
    local nameless = event()
    nameless.dungeon = nil
    H.eq(GE.Valid(nameless), nil, "nothing to name it by")
    local long = GE.Valid(event({ title = string.rep("x", 200), note = "a|cffff0000b" }))
    H.eq(#long.title, GE.TITLE_MAX)
    H.eq(long.note, "a/cffff0000b", "no escape codes")
    local swapped = GE.Valid(event({ min = 30, max = 20 }))
    H.ok(swapped.min == 20 and swapped.max == 30)
end)

-- Pure: wire format ---------------------------------------------------------------------

H.test("events codec: events, sign-ups and confirms round-trip", function()
    local ns = H.pureNamespace()
    local EC, GE = ns.EventCodec, ns.GroupEvents
    local e = GE.Valid(event({ title = "Dead, mines~ at 8", note = "Bring water, please", quests = { 101, 202 }, kind = "quest" }))
    local s = GE.ValidSignup({ id = e.id, signer = "bob", v = 2, key = "Bob-Realm", name = "Bob", class = "WARRIOR", level = 20,
        faction = "Alliance", role = "tank" })
    local k = GE.ValidConfirm({ id = e.id, v = 1, happened = true, run = { entered = NOW, clear = 1500, name = "The Deadmines" },
        came = { { key = "Bob-Realm", name = "Bob", class = "WARRIOR", level = 20, role = "tank" }, { key = "Late", role = "any" } } })
    local body = EC.EncodeEvent(e) .. "~" .. EC.EncodeSignup(s) .. "~" .. EC.EncodeConfirm(k)
    local got = EC.Decode(body)
    local e2 = GE.Valid(got.events[1])
    for _, f in ipairs({ "id", "v", "owner", "kind", "at", "faction", "min", "max", "rule", "status", "title", "note", "dungeon" }) do
        H.eq(e2[f], e[f], f)
    end
    H.eq(e2.quests[2], 202)
    H.eq(e2.slots.dps, 3)
    local s2 = GE.ValidSignup(got.signups[1])
    H.eq(s2.role, "tank")
    H.eq(s2.level, 20)
    local k2 = GE.ValidConfirm(got.confirms[1])
    H.ok(k2.happened)
    H.eq(k2.run.clear, 1500)
    H.eq(#k2.came, 2)
    H.eq(k2.came[2].key, "Late")
end)

H.test("events codec: older versions skip the new REQUEST records and the HELLO flag", function()
    local ns = H.pureNamespace()
    local C, EC = ns.Codec, ns.EventCodec
    local q = C.EncodeRequest("2026-12-01", { { hash = "0000abcd", lastSeen = 5 } })
    local plain = C.DecodeRequest(q)
    local with = C.DecodeRequest(q .. "~" .. EC.EncodeDigest({ { id = "x-1", v = 2, sum = "ff", kv = 0 } }, { "abc" }))
    H.eq(with.since, plain.since)
    H.eq(with.known["0000abcd"], 5)
    local theirs, owners, any = EC.DecodeDigest(q)
    H.ok(not any and next(theirs) == nil and next(owners) == nil, "an old REQUEST has no event records")
    local h = C.DecodeHello(C.EncodeHello({ version = "2.0.0", characters = {}, events = true, ledgerId = "abc" }))
    H.ok(h.events and h.ledgerId == "abc")
    local old = C.DecodeHello(C.EncodeHello({ version = "1.14.9", characters = {} }))
    H.ok(not old.events and not old.ledgerId)
end)

-- Three clients -------------------------------------------------------------------------

local ACCOUNTS = { Alice = 1, Bob = 2, Carol = 3 }

local function client(name, opts)
    opts = opts or {}
    local bn = {}
    for _, other in ipairs({ "Alice", "Bob", "Carol" }) do
        if other ~= name then
            bn[#bn + 1] = { battleTag = other .. "#1", games = { { gameAccountID = ACCOUNTS[other], characterName = other,
                realmName = "Realm", wowProjectID = 1 } } }
        end
    end
    local env = Mock.new({ interface = 120105, tocFlavor = "Retail", now = NOW, playerName = name, realm = "Realm", projectID = 1,
        bnFriends = bn, charFriends = {} })
    env.__state.myGameAccount = ACCOUNTS[name]
    env.__state.bnTag = name .. "#1"
    env.__state.level = 20
    local ns = Mock.loadToc(H, env, "FellowshipLedger_Mainline.toc")
    env.__ns = ns
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.fire(env, "PLAYER_ENTERING_WORLD", true, false)
    env.FellowshipLedgerDB.settings.welcomeEveryLogin = false
    local c = env.FellowshipLedgerDB.characters[name .. "-Realm"]
    c.level, c.faction = 20, "Alliance"
    if opts.setup then opts.setup(env) end
    return env, ns
end

local function network(clients, seconds)
    for _ = 1, seconds or 60 do
        for _, c in ipairs(clients) do
            local st = c.__state
            st.now = st.now + 1
            for _, t in ipairs(st.tickers) do
                if t.seconds <= 1 or (st.now % t.seconds) == 0 then t.fn() end
            end
            Mock.runDueTimers(c)
        end
        for _, from in ipairs(clients) do
            local out = from.__state.sent
            from.__state.sent = {}
            for _, m in ipairs(out) do
                for _, to in ipairs(clients) do
                    if m.kind == "bn" and m.target == to.__state.myGameAccount then
                        Mock.fire(to, "BN_CHAT_MSG_ADDON", m.prefix, m.text, "WHISPER", from.__state.myGameAccount)
                    end
                end
            end
        end
    end
end

local function resync(clients, seconds)
    for _, c in ipairs(clients) do
        local S = c.__ns.Sync
        S.lastHello, S.lastRequest = {}, {}
    end
    for _, c in ipairs(clients) do c.__ns.Sync.SyncAll(true) end
    network(clients, seconds or 60)
end

local function post(env, over)
    local ns = env.__ns
    local fields = { kind = "dungeon", dungeon = "The Deadmines", at = ns.EventBook.ServerNow() + DAY, min = 17, max = 26,
        rule = "any", slots = ns.GroupEvents.DefaultSlots("dungeon") }
    for k, v in pairs(over or {}) do fields[k] = v end
    local e, err = ns.EventBook.Post(fields)
    H.ok(e, tostring(err))
    return e
end

local function held(env, id) return env.FellowshipLedgerDB.groupEvents and env.FellowshipLedgerDB.groupEvents.events[id] end

local function eventMessages(env)
    local n = 0
    for _, m in ipairs(env.__state.sent) do
        local t = m.text:match("^%d+|%a|(%a)|")
        if t == "E" or t == "G" or t == "K" then n = n + 1 end
    end
    return n
end

H.test("events network: a posted event reaches friends, a sign-up reaches the creator", function()
    local A, B, C = client("Alice"), client("Bob"), client("Carol")
    network({ A, B, C }, 60)
    H.ok(A.FellowshipLedgerDB.friends["bn:Bob#1"].events, "Bob's HELLO says he takes events")
    local e = post(A)
    network({ A, B, C }, 30)
    H.ok(held(B, e.id), "Bob has it")
    H.ok(held(C, e.id), "Carol has it")
    H.eq(held(B, e.id).owner, A.__ns.EventBook.Me())
    H.ok(B.__ns.EventBook.Me() ~= A.__ns.EventBook.Me(), "different ledgers")
    H.ok(B.__ns.EventSignup and B.__ns.EventBook.SignUp(e.id, "Bob-Realm", "tank"))
    network({ A, B, C }, 30)
    local s = A.FellowshipLedgerDB.groupEvents.signups[e.id]
    H.ok(s and s[B.__ns.EventBook.Me()], "Alice has Bob's sign-up")
    H.eq(s[B.__ns.EventBook.Me()].role, "tank")
    -- Alice changes the time: the newer version wins everywhere.
    local e2 = post(A, { id = e.id, at = e.at + 3600 })
    H.eq(e2.v, 2)
    network({ A, B, C }, 30)
    H.eq(held(B, e.id).at, e.at + 3600)
    H.eq(held(C, e.id).v, 2)
    -- Only the owner may change it: Bob's copy cannot be posted as an edit.
    local _, err = B.__ns.EventBook.Post({ id = e.id, kind = "dungeon", dungeon = "The Deadmines", at = e.at + 7200 })
    H.eq(err, B.__ns.L.EV_ERR_NOT_YOURS)
    -- Settled: further rounds send no event records at all.
    resync({ A, B, C }, 120)
    for _, c in ipairs({ A, B, C }) do c.__state.sent = {} end
    resync({ A, B, C }, 5)
    for _, c in ipairs({ A, B, C }) do
        H.eq(eventMessages(c), 0, "nothing more to send")
    end
end)

H.test("events network: a friend offline at posting gets it later, from the owner or a mutual friend", function()
    local A, B, C = client("Alice"), client("Bob"), client("Carol")
    network({ A, B, C }, 60)
    -- Bob is away; Alice posts with only Carol online.
    local e = post(A)
    network({ A, C }, 30)
    H.ok(held(C, e.id))
    H.eq(held(B, e.id), nil)
    -- Alice logs off; Bob comes back while Carol is on.
    B.__state.now, C.__state.now = A.__state.now + 600, A.__state.now + 600
    resync({ B, C })
    H.ok(held(B, e.id), "Carol passed Alice's event on to Bob")
end)

H.test("events network: blocked, paused, a friend of a friend, and an older ledger", function()
    -- Bob blocked Alice: he takes nothing of hers.
    local A, B, C = client("Alice"), client("Bob", { setup = function(env)
        env.FellowshipLedgerDB.blocklist["Alice#1"] = true
    end }), client("Carol")
    network({ A, B, C }, 60)
    local e = post(A)
    network({ A, B, C }, 30)
    H.eq(held(B, e.id), nil, "blocked: not kept")
    H.ok(held(C, e.id))
    -- Alice pauses sharing: her next event goes nowhere.
    A.FellowshipLedgerDB.settings.sharingPaused = true
    local quiet = post(A, { at = e.at + 600 })
    network({ A, B, C }, 30)
    H.eq(held(C, quiet.id), nil, "paused: not sent")
    A.FellowshipLedgerDB.settings.sharingPaused = false
    -- A friend of a friend: Carol never passes Alice's event to someone who does not list Alice.
    local CS = C.__ns
    local stranger = { id = "bn:Zed#1", kind = "bnet", transport = "bn", target = 99, online = true }
    local before = #C.__state.sent
    CS.EventSync.Answer(stranger, CS.EventCodec.EncodeDigest({}, { "zzzz" }))
    H.eq(#C.__state.sent, before, "nothing for a stranger's ledger list")
    -- An older ledger (no "events" flag): Alice sends it no event records.
    A.FellowshipLedgerDB.friends["bn:Carol#1"].events = nil
    A.__state.sent = {}
    post(A, { at = e.at + 1200 })
    for _, m in ipairs(A.__state.sent) do
        H.ok(not (m.target == ACCOUNTS.Carol and m.text:match("^%d+|%a|[EGK]|")), "no E/G/K to an older ledger")
    end
end)

H.test("events network: older clients ignore E, G and K", function()
    local A, B = client("Alice"), client("Bob")
    network({ A, B }, 60)
    -- Bob as a 1.x client: no handlers for the new types.
    local T = B.__ns.Transport
    T.handlers.E, T.handlers.G, T.handlers.K = nil, nil, nil
    local e = post(A)
    local ok = pcall(network, { A, B }, 30)
    H.ok(ok, "no error")
    H.eq(held(B, e.id), nil)
end)

H.test("events network: start, confirm, and the record goes to who came", function()
    local A, B, C = client("Alice"), client("Bob"), client("Carol")
    network({ A, B, C }, 60)
    local e = post(A, { at = A.__ns.EventBook.ServerNow() + 1200 })
    network({ A, B, C }, 20)
    B.__ns.EventBook.SignUp(e.id, "Bob-Realm", "dps")
    network({ A, B, C }, 20)
    -- The start: Alice's pop-up lists Bob, on the character he signed up with.
    for _, c in ipairs({ A, B, C }) do c.__state.now = e.at + 5 end
    network({ A, B, C }, 40)
    local start = A.__ns.EventStart.Frames()
    H.ok(start and start:IsShown(), "the start pop-up")
    local rows = A.__ns.EventStart.People(e)
    H.eq(#rows, 1)
    H.ok(rows[1].state == "invite" or rows[1].state == "whisper" or rows[1].state == "offline", rows[1].state)
    -- An hour later: "Did this happen?", answered yes with Bob ticked.
    for _, c in ipairs({ A, B, C }) do c.__state.now = e.at + 3700 end
    network({ A, B, C }, 40)
    local _, ask = A.__ns.EventStart.Frames()
    H.ok(ask and ask:IsShown(), "asked")
    H.ok(A.__ns.EventStart.asking.ticks[B.__ns.EventBook.Me()], "Bob ticked (no run recorded: all sign-ups)")
    A.__ns.EventStart.Answer(true)
    network({ A, B, C }, 20)
    local k = B.FellowshipLedgerDB.groupEvents.confirms[e.id]
    H.ok(k and k.happened, "Bob has the confirmed record")
    H.eq(k.came[1].key, "Bob-Realm")
    local past = B.__ns.GroupEvents.Past(B.FellowshipLedgerDB.groupEvents)
    H.eq(#past, 1, "in Bob's past events")
    -- Kept for good; an unconfirmed one is cleared.
    for _, c in ipairs({ A, B }) do c.__state.now = e.at + 30 * DAY end
    B.__ns.EventBook.Tick(false)
    H.ok(held(B, e.id), "confirmed: kept")
end)

-- UI ------------------------------------------------------------------------------------

H.test("events UI: the tab, the form and the sign-up dialog open and fill", function()
    local A = client("Alice")
    local ns = A.__ns
    local e = post(A)
    ns.EventsTab.Open(e.id)
    H.ok(ns.MainWindow.frame:IsShown())
    H.eq(ns.MainWindow.current, "events")
    ns.EventForm.Open(nil)
    H.ok(ns.EventForm.Frame() and ns.EventForm.Frame():IsShown(), table.concat(A.__state.chat, " | "))
    ns.EventForm.Open(e.id)
    ns.EventSignup.Open(e.id)
    local d = ns.EventSignup.Frame()
    H.ok(d and d:IsShown())
    H.eq(ns.EventSignup.state.key, "Alice-Realm", "the character I'm on, when it fits")
    -- A Horde event: no character fits, and the suggestion says so.
    local h = post(A, { min = 24, max = 32, at = e.at + 600 })
    h.faction = "Horde"
    ns.EventSignup.Open(h.id)
    H.eq(ns.EventSignup.state.key, nil)
    local text = ns.EventSignup.Suggestion(h, select(2, ns.EventSignup.Characters(h)))
    H.ok(text and text:find("None of your Horde characters", 1, true), tostring(text))
    -- An Alliance one out of reach: the nearest character and its pace.
    local far = post(A, { min = 24, max = 32, at = e.at + 1200 })
    local line, best = ns.EventSignup.Suggestion(far, select(2, ns.EventSignup.Characters(far)))
    H.ok(line:find("is 20, needs 24", 1, true), line)
    H.ok(ns.EventSignup.AddGoal(best), "added to session goals")
    local set = ns.SessionGoals.Current()
    H.ok(set and set.list[#set.list].kind == "levels")
    -- The tab in each view, unguarded (its own refresh is wrapped in pcall in game).
    local st = ns.EventsTab.state
    for _, view in ipairs({ "upcoming", "past" }) do
        for _, filter in ipairs({ "mine", "all" }) do
            st.view, st.filter = view, filter
            ns.EventsTab.Refresh()
        end
    end
    st.view, st.selected = "upcoming", e.id
    ns.EventsTab.Refresh()
    ns.EventStart.ShowStart(e)
    ns.EventStart.Ask(e)
    ns.EventStart.Answer(true)
    st.view, st.selected = "past", e.id
    ns.EventsTab.Refresh()
    H.ok(not Mock.chatContains(A, "could not be built"), "every window built")
    -- /fl events and /fl event
    Mock.slash(A, "events")
    Mock.slash(A, "event")
    Mock.slash(A, "help")
    H.ok(Mock.chatContains(A, "/fl events"), "in /fl help")
end)

H.test("events UI: tabs share the width and long labels end with an ellipsis", function()
    local A = client("Alice")
    local Main = A.__ns.MainWindow
    H.eq(Main.TabWidth(860, 6), Main.TAB_W, "a wide window: full width")
    local narrow = Main.TabWidth(600, 6)
    H.ok(narrow < Main.TAB_W and narrow >= 40)
    H.ok(6 * narrow + 5 * Main.TAB_GAP <= 600 - 32, "they fit")
    H.eq(A.__ns.Widgets.ELLIPSIS, "\226\128\166")
end)

H.test("events: a friend's upcoming events, and an event in short", function()
    local ns = H.pureNamespace()
    local GE, EM, L = ns.GroupEvents, ns.EventsModel, ns.L
    local book = GE.Book()
    local made = event({ id = "abc-1", owner = "abc" })
    local joined = event({ id = "def-1", owner = "def", at = NOW + 3600 })
    local other = event({ id = "def-2", owner = "def", at = NOW + 7200 })
    local gone = event({ id = "abc-2", owner = "abc", status = "cancelled" })
    local old = event({ id = "abc-3", owner = "abc", at = NOW - 3 * DAY })
    for _, e in ipairs({ made, joined, other, gone, old }) do book.events[e.id] = e end
    book.signups["def-1"] = { abc = { id = "def-1", signer = "abc", key = "Hamlet-Realm", name = "Hamlet", role = "tank", status = "in" } }
    book.signups["def-2"] = { abc = { id = "def-2", signer = "abc", key = "Hamlet-Realm", name = "Hamlet", role = "dps", status = "out" } }
    local items = GE.ForLedger(book, NOW, "abc")
    H.eq(#items, 2, "made and joined; not withdrawn, cancelled or past")
    H.eq(items[1].event.id, "def-1", "soonest first")
    H.eq(#GE.ForLedger(book, NOW, nil), 0)
    local ctx = { book = book, now = NOW, offset = 0, me = "zzz", L = L, date = os.date,
        name = function(e) return GE.Name(e, L) end, by = function() return "?" end, myFactions = { Alliance = true } }
    local what, when = EM.Short(items[1], ctx)
    H.ok(what:find("The Deadmines", 1, true) and what:find("Hamlet, Tank", 1, true), what)
    H.ok(when:find("in 1h", 1, true), when)
    H.ok(EM.Short(items[2], ctx):find("Posted", 1, true))
    H.ok(EM.Short({ event = other }, ctx):find("0 in", 1, true), "someone else's: how many are in")
end)

H.test("events UI: fake events fill every view, This week and a friend's page", function()
    local A = client("Alice")
    local ns = A.__ns
    Mock.slash(A, "fake")
    H.ok(ns.Data.IsFake())
    local book = ns.EventBook.Book()
    local st = ns.EventsTab.state
    st.view, st.filter = "upcoming", "mine"
    H.ok(#ns.EventsTab.Rows() >= 3, "upcoming events")
    st.filter = "all"
    local greyed = false
    for _, r in ipairs(ns.EventsTab.Rows()) do if r.row.greyed then greyed = true end end
    H.ok(greyed, "one of the other faction")
    st.view = "past"
    H.ok(#ns.EventsTab.Rows() >= 3, "past events")
    for _, view in ipairs({ "upcoming", "past" }) do
        st.view, st.selected = view, ns.EventsTab.Rows()[1].event.id
        ns.EventsTab.Refresh()
    end
    H.ok(next(book.confirms) ~= nil)
    -- This week: an Upcoming events section with lines that open the tab.
    ns.MainWindow.Open("friends")
    ns.FriendsTab.state.weekly = true
    ns.FriendsTab.Refresh()
    local lines, found = ns.FriendsTab.ui.weekTable.lines, nil
    for _, l in ipairs(lines) do if l.onClick and l.kind == "group" and l.text then found = found or l end end
    H.ok(found, "an event in This week")
    found.onClick()
    H.eq(ns.MainWindow.current, "events")
    -- Fennick's page: the events Grimwald posted and joined.
    ns.FriendsTab.OpenPage("fake-bn-1|" .. A.__ns.Character.Key("Grimwald", ns.FakeData.REALM))
    ns.MainWindow.Open("friends")
    ns.FriendsTab.Refresh()
    local text = {}
    for _, l in ipairs(ns.FriendsTab.ui.table.lines) do if l.text then text[#text + 1] = l.text end end
    text = table.concat(text, " | ")
    H.ok(text:find("Upcoming events", 1, true) and text:find("Posted", 1, true) and text:find("Grimwald, Tank", 1, true), text)
    H.ok(not Mock.chatContains(A, "could not be built"), "every window built")
end)

H.test("events UI: a fake set saved before 2.0.0 gets its events", function()
    local A = client("Alice")
    local ns = A.__ns
    Mock.slash(A, "fake")
    ns.db.fake.events = nil
    for _, f in pairs(ns.db.fake.friends) do f.ledgerId = nil end
    ns.EventsTab.state.view = "past"
    H.ok(#ns.EventsTab.Rows() >= 3, "past events")
    H.eq(ns.db.fake.friends["fake-bn-1"].ledgerId, "fake-l-1")
end)

H.test("events UI: the creator brings a character and a role when posting", function()
    local A = client("Alice")
    local ns = A.__ns
    local F, EB = ns.EventForm, ns.EventBook
    F.Open(nil)
    local f = F.values
    H.eq(f.bring, "Alice-Realm", "the character I'm on, by default")
    f.min, f.max, f.bringRole = 15, 25, "tank"
    local e = assert(F.Post())
    local s = EB.MySignup(e.id)
    H.ok(s and s.status == "in" and s.key == "Alice-Realm" and s.role == "tank", "on the list when posted")
    -- Editing: change the role; then "Not joining" takes me off.
    F.Open(e.id)
    H.eq(f.bring, "Alice-Realm")
    f.bringRole = "healer"
    F.Post()
    H.eq(EB.MySignup(e.id).role, "healer")
    F.Open(e.id)
    f.bring = nil
    F.Post()
    H.eq(EB.MySignup(e.id).status, "out")
    -- A character the levels shut out: not posted, and it says why.
    F.Open(nil)
    f.min, f.max = 40, 50
    local none, err = F.Post()
    H.eq(none, nil)
    H.ok(err and err:find("can't join", 1, true), tostring(err))
    H.ok(#F.BringChoices() >= 2, "Not joining and my character")
end)

H.test("events UI: the start pop-up and Did this happen? are never open together", function()
    local A = client("Alice")
    local ns = A.__ns
    local e = post(A)
    ns.EventStart.ShowStart(e)
    ns.EventStart.Ask(e)
    local start, ask = ns.EventStart.Frames()
    H.ok(ask:IsShown() and not start:IsShown(), "asking closes the start pop-up")
    ns.EventStart.ShowStart(e)
    H.ok(start:IsShown() and not ask:IsShown(), "the start pop-up closes the question")
    H.eq(ns.EventStart.asking.e, nil, "asked again later")
    ns.EventStart.Ask(e)
    H.ok(ask:IsShown(), "and it can be asked again")
end)

H.test("events UI: friends on an older ledger are named on the Events tab", function()
    local A = client("Alice")
    local ns = A.__ns
    local friends = ns.Data.Friends()
    friends["bn:Old#1"] = { kind = "bnet", name = "Old", version = "1.14.9", characters = {} }
    friends["bn:New#1"] = { kind = "bnet", name = "New", version = "2.0.0", characters = {} }
    friends["bn:Unknown#1"] = { kind = "bnet", name = "Unknown", characters = {} }
    local older = ns.EventBook.OlderFriends()
    H.eq(#older, 1)
    H.eq(older[1], "Old")
    H.ok(ns.EventsTab.OlderText(older):find("Old uses an older", 1, true))
    H.ok(ns.EventsTab.OlderText({ "A", "B", "C" }):find("A, B and C use", 1, true))
    H.ok(ns.EventsTab.OlderText({ "A", "B", "C", "D" }):find("4 friends use", 1, true))
    H.eq(ns.EventsTab.OlderText({}), nil)
    ns.EventsTab.Open()
    ns.EventsTab.Refresh()
end)

H.test("events: the open event laid out (tiles, roles with open places, who came)", function()
    local ns = H.pureNamespace()
    local GE, EM, L = ns.GroupEvents, ns.EventsModel, ns.L
    local book = GE.Book()
    local e = event({ owner = "me" })
    book.events[e.id] = e
    book.signups[e.id] = {
        a = { id = e.id, signer = "a", key = "Tank-R", name = "Tank", class = "WARRIOR", level = 20, faction = "Alliance", role = "tank", status = "in" },
        b = { id = e.id, signer = "b", key = "Dps-R", name = "Dps", class = "MAGE", level = 28, faction = "Alliance", role = "dps", status = "in" },
    }
    local ctx = { book = book, now = NOW, offset = 0, me = "me", L = L, date = os.date,
        name = function(x) return GE.Name(x, L) end, by = function() return "?" end, myFactions = { Alliance = true },
        friendName = function(l) return l == "b" and "Bea" or nil end }
    local v = EM.View(e, ctx)
    H.eq(#v.tiles, 3)
    H.eq(v.tiles[1].label, L.EV_TILE_WHEN)
    H.eq(v.tiles[2].sub, L.EV_RULE_ANY)
    local byLabel = {}
    for _, g in ipairs(v.roster.groups) do byLabel[g.label] = g end
    H.eq(byLabel[L.EV_ROLE_TANK].count, "1/1")
    H.eq(byLabel[L.EV_ROLE_TANK].open, 0)
    H.eq(byLabel[L.EV_ROLE_HEALER].open, 1, "the healer's place is open")
    H.eq(byLabel[L.EV_ROLE_DPS].open, 2)
    local dps = byLabel[L.EV_ROLE_DPS].people[1]
    H.ok(dps.right:find("Level 28", 1, true) and dps.right:find("+2", 1, true) and dps.right:find("Bea", 1, true), dps.right)
    H.ok(v.explain, "over-level explained")
    local row = EM.UpcomingRow({ event = e }, ctx)
    H.eq(row.tag, L.EV_TAG_YOURS)
    H.ok(row.chip.day and row.chip.mon)
    -- Confirmed: who came, and the clear time as a tile.
    book.confirms[e.id] = { id = e.id, happened = true, came = { { key = "Tank-R", name = "Tank", level = 20, role = "tank" } },
        run = { clear = 2460, name = "The Deadmines" } }
    v = EM.View(e, ctx)
    H.eq(v.roster.head, L.EV_CAME_HEAD)
    H.eq(v.tiles[3].label, L.EV_TILE_CLEAR)
    H.eq(v.status.text, L.EV_HAPPENED)
end)

H.test("events: the calendar's month grid", function()
    local EM = H.pureNamespace().EventsModel
    local g = EM.MonthGrid(2026, 12, os.time, os.date)
    H.eq(#g.cells, 42)
    H.eq(os.date("*t", g.cells[1].at).wday, 1, "starts on a Sunday")
    -- 1 December 2026 is a Tuesday: the first cells are 29 and 30 November.
    H.eq(g.cells[1].d, 29)
    H.eq(g.cells[1].inMonth, false)
    H.eq(g.cells[3].d, 1)
    H.ok(g.cells[3].inMonth)
    local n = 0
    for _, c in ipairs(g.cells) do if c.inMonth then n = n + 1 end end
    H.eq(n, 31)
    local jan = EM.MonthGrid(2026, 13, os.time, os.date)
    H.eq(jan.year, 2027)
    H.eq(jan.month, 1)
    H.ok(EM.SameDay(g.cells[3].at, os.time({ year = 2026, month = 12, day = 1, hour = 23 }), os.date))
end)

H.test("events UI: the form's calendar picks a day and keeps the time", function()
    local A = client("Alice")
    local ns = A.__ns
    local F = ns.EventForm
    F.Open(nil)
    local f = F.values
    local before = os.date("*t", f.localAt)
    F.ToggleCalendar()
    local cal = F.Calendar()
    H.ok(cal:IsShown())
    -- A day in the next month: always in the future.
    cal.next:GetScript("OnClick")(cal.next)
    local target
    for _, b in ipairs(cal.cells) do if b.cell.inMonth and b.cell.d == 15 then target = b end end
    target:GetScript("OnClick")(target)
    local after = os.date("*t", f.localAt)
    H.eq(after.day, 15)
    H.eq(after.hour, before.hour, "the time is kept")
    H.eq(after.min, before.min)
    H.ok(not cal:IsShown(), "closes after a pick")
    -- A past day cannot be picked.
    F.ToggleCalendar()
    cal.prev:GetScript("OnClick")(cal.prev)
    cal.prev:GetScript("OnClick")(cal.prev)
    local at = f.localAt
    cal.cells[10]:GetScript("OnClick")(cal.cells[10])
    H.eq(f.localAt, at, "a past day is ignored")
    -- The rows: the Dungeon view has no quest rows; Quests does.
    local d = F.Frame()
    local dungeonH = d:GetHeight()
    d.kind.buttons.quest:GetScript("OnClick")(d.kind.buttons.quest)
    H.ok(d:GetHeight() > dungeonH, "taller with the quest rows: " .. dungeonH .. " -> " .. d:GetHeight())
end)

-- Typed times and notices for moved or cancelled events (D-169) -------------------------

H.test("events: a typed time is read in the usual ways", function()
    local GE = H.pureNamespace().GroupEvents
    local rows = {
        { "20:30", 20, 30 }, { "8:30 PM", 20, 30 }, { "8:07pm", 20, 7 }, { "830pm", 20, 30 }, { "8 pm", 20, 0 },
        { "2030", 20, 30 }, { "8.30", 8, 30 }, { "12am", 0, 0 }, { "12:15 PM", 12, 15 }, { "0:05", 0, 5 },
        { " 9:45 a.m. ", 9, 45 }, { "7", 7, 0 }, { "23:59", 23, 59 },
    }
    for _, r in ipairs(rows) do
        local h, m = GE.ParseTime(r[1])
        H.eq(h, r[2], r[1]); H.eq(m, r[3], r[1] .. " minutes")
    end
    for _, bad in ipairs({ "", "25:00", "13pm", "0am", "8:60", "noon", "8:3", "12345", "8:30xm" }) do
        H.eq(GE.ParseTime(bad), nil, bad)
    end
end)

H.test("events: what a change means for those signed up", function()
    local GE = H.pureNamespace().GroupEvents
    local e = { status = "open", at = 1000, title = "A" }
    H.eq(GE.Change(e, { status = "open", at = 1900, title = "A" }), "moved")
    H.eq(GE.Change(e, { status = "open", at = 1000, title = "B" }), nil, "only words changed")
    H.eq(GE.Change(e, { status = "cancelled", at = 1000 }), "cancelled")
    H.eq(GE.Change({ status = "cancelled", at = 1000 }, { status = "cancelled", at = 1000 }), nil, "already cancelled")
    H.eq(GE.Change(nil, e), nil)
end)

H.test("events network: a moved or cancelled event is told to those signed up only", function()
    local A, B, C = client("Alice"), client("Bob"), client("Carol")
    local shown = { B = {}, C = {} }
    for key, env in pairs({ B = B, C = C }) do
        local Toast = env.__ns.Toast
        local real = Toast.Show
        Toast.Show = function(title, lines, opts)
            shown[key][#shown[key] + 1] = { title = title, lines = lines }
            return real(title, lines, opts)
        end
    end
    network({ A, B, C }, 60)
    local e = post(A)
    network({ A, B, C }, 30)
    H.ok(B.__ns.EventBook.SignUp(e.id, "Bob-Realm", "tank"))
    network({ A, B, C }, 30)
    -- Bob was already reminded; the new time reminds him again.
    B.FellowshipLedgerDB.groupEvents.state[e.id] = { reminded = true }
    shown.B, shown.C = {}, {}
    post(A, { id = e.id, at = e.at + 1800 })
    network({ A, B, C }, 30)
    H.eq(#shown.B, 1, "Bob signed up: told")
    H.ok(shown.B[1].title:find("Moved", 1, true), shown.B[1].title)
    H.ok(table.concat(shown.B[1].lines, " "):find("Was ", 1, true), "says the old time")
    H.eq(#shown.C, 0, "Carol did not sign up: not told")
    H.eq(B.FellowshipLedgerDB.groupEvents.state[e.id].reminded, nil, "reminded again at the new time")
    -- Only the words change: nobody is told.
    shown.B = {}
    post(A, { id = e.id, at = e.at + 1800, title = "Bring potions" })
    network({ A, B, C }, 30)
    H.eq(#shown.B, 0)
    -- The switch off: not told.
    B.FellowshipLedgerDB.settings.eventChanged = false
    post(A, { id = e.id, at = e.at + 3600 })
    network({ A, B, C }, 30)
    H.eq(#shown.B, 0, "switched off")
    B.FellowshipLedgerDB.settings.eventChanged = nil
    -- Cancelled: told.
    H.ok(A.__ns.EventBook.Cancel(e.id))
    network({ A, B, C }, 30)
    H.eq(#shown.B, 1)
    H.ok(shown.B[1].title:find("Cancelled", 1, true), shown.B[1].title)
    H.eq(#shown.C, 0)
end)

H.test("events UI: the time can be typed, any minute", function()
    local A = client("Alice")
    local F = A.__ns.EventForm
    F.Open(nil)
    local f = F.values
    local day = os.date("*t", f.localAt)
    local d = F.Frame()
    H.eq(d.timeBox:GetText(), os.date("%H:%M", f.localAt), "the box shows the time")
    H.ok(F.TypeTime("8:07 PM"))
    local t = os.date("*t", f.localAt)
    H.eq(t.hour, 20); H.eq(t.min, 7); H.eq(t.day, day.day, "the same day")
    -- Not a time: the last good one stays, the hint says how, and it is not posted.
    H.ok(not F.TypeTime("25:00"))
    H.eq(os.date("*t", f.localAt).min, 7)
    H.eq(d.timeHint:GetText(), A.__ns.L.EV_ERR_TIME)
    local e, err = F.Post()
    H.eq(e, nil); H.eq(err, A.__ns.L.EV_ERR_TIME)
    -- The arrows still step 15 minutes and put the time back in the box.
    d.time.plus:GetScript("OnClick")(d.time.plus)
    H.eq(os.date("*t", f.localAt).min, 22)
    H.eq(d.timeBox:GetText(), os.date("%H:%M", f.localAt))
    H.eq(d.timeHint:GetText(), A.__ns.L.EV_FORM_LOCAL)
    H.ok(F.TypeTime("2030"))
    local posted = assert(F.Post())
    H.eq(os.date("*t", posted.at - A.__ns.EventBook.Offset()).hour, 20)
end)

