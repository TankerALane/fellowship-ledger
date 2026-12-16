-- Faster and complete sharing (2.0.1, D-163): live updates do not count as caught up,
-- a REQUEST lists what it holds of each character, unchanged characters are skipped,
-- live updates carry only what changed, and short messages go ahead of bulk DATA.
local H = ...
local Mock = dofile(H.ROOT .. "/tests/wowmock.lua")

local NOW = os.time({ year = 2026, month = 12, day = 15, hour = 18 })
local DAY = 86400

local function deepcopy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = deepcopy(v) end
    return out
end

-- Pure: the wire format ------------------------------------------------------------------

H.test("sync speed codec: the live flag, slim in HELLO, and what a REQUEST holds", function()
    local ns = H.pureNamespace()
    local C = ns.Codec
    local c = { class = "MAGE", level = 12, lastSeen = 100, days = { ["2026-12-15"] = { quests = 2 } } }
    local shared = { time = true, quests = true }
    H.eq(C.DecodeData(C.EncodeData("A-R", c, shared, nil, true)).live, true)
    H.eq(C.DecodeData(C.EncodeData("A-R", c, shared, nil)).live, nil, "not live by default")
    H.eq(C.DecodeHello(C.EncodeHello({ version = "2.0.1", characters = {}, slim = true })).slim, true)
    H.eq(C.DecodeHello(C.EncodeHello({ version = "2.0.0", characters = {} })).slim, nil)
    local q = C.DecodeRequest(C.EncodeRequest("2026-12-10", nil, nil, { { key = "Bob-Realm", seen = 500 }, { key = "Odd,Name~x", seen = 0 } }))
    H.eq(q.since, "2026-12-10", "older senders still read q")
    H.eq(q.have["Bob-Realm"], 500)
    H.eq(q.have["Odd,Name~x"], 0, "keys are escaped")
    H.ok(C.DecodeRequest(C.EncodeRequest(nil, nil, nil, {})).have, "a bare w: I hold none of yours")
    H.eq(C.DecodeRequest(C.EncodeRequest("2026-12-10")).have, nil, "an older requester lists nothing")
end)

H.test("sync speed: a live update leaves out quests it did not change; a full one replaces them", function()
    local ns = H.pureNamespace()
    local C, M = ns.Codec, ns.Merge
    local friend = { characters = {} }
    local shared = { time = true, quests = true }
    local c = { class = "MAGE", level = 12, lastSeen = 100, days = {}, chains = { x = { name = "X", step = 1, total = 3 } }, logQuests = { 5 } }
    M.Data(friend, C.DecodeData(C.EncodeData("A-R", c, shared, nil)), "2026-12-15", "2026-09-17", NOW)
    H.ok(friend.characters["A-R"].chains.x)
    -- A slim live body: only the c record.
    local live = C.EncodeData("A-R", c, shared, "2026-12-15", true):match("^[^~]+")
    M.Data(friend, C.DecodeData(live), "2026-12-15", "2026-09-17", NOW)
    H.ok(friend.characters["A-R"].chains.x, "kept")
    H.eq(friend.characters["A-R"].logQuests[1], 5)
    -- A full DATA with an empty log clears them, as before.
    c.chains, c.logQuests = {}, {}
    M.Data(friend, C.DecodeData(C.EncodeData("A-R", c, shared, nil)), "2026-12-15", "2026-09-17", NOW)
    H.eq(next(friend.characters["A-R"].chains), nil)
end)

-- Two clients -------------------------------------------------------------------------

local ACCOUNTS = { Alice = 1, Bob = 2 }

local function client(name)
    local bn = {}
    for other in pairs(ACCOUNTS) do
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
    return env, ns
end

-- Every message sent, by type letter, during the run.
local function network(clients, seconds, log)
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
                if log then log[#log + 1] = { from = from, text = m.text } end
                for _, to in ipairs(clients) do
                    if m.kind == "bn" and m.target == to.__state.myGameAccount then
                        Mock.fire(to, "BN_CHAT_MSG_ADDON", m.prefix, m.text, "WHISPER", from.__state.myGameAccount)
                    end
                end
            end
        end
    end
end

local function resync(clients, seconds, log)
    for _, c in ipairs(clients) do
        local S = c.__ns.Sync
        S.lastHello, S.lastRequest = {}, {}
    end
    for _, c in ipairs(clients) do c.__ns.Sync.SyncAll(true) end
    network(clients, seconds or 90, log)
end

-- Bob has an alt he played 5 days ago, with days Alice never got.
local function withAlt(B)
    local db = B.FellowshipLedgerDB
    local alt = deepcopy(db.characters["Bob-Realm"])
    alt.level, alt.lastSeen = 9, NOW - 5 * DAY
    alt.days = { [os.date("%Y-%m-%d", NOW - 5 * DAY)] = { quests = 7 }, [os.date("%Y-%m-%d", NOW - 6 * DAY)] = { quests = 3 } }
    db.characters["Bobalt-Realm"] = alt
end

H.test("sync speed network: a friend's alt Alice lacks comes in full; live updates do not move synced-through", function()
    local A = client("Alice")
    local B = client("Bob")
    -- Alice already has Bob's main from before, synced through today (the old way: a live
    -- update had moved it on), but not the alt.
    resync({ A, B })
    local fa = A.FellowshipLedgerDB.friends
    local id = next(fa)
    H.ok(id and fa[id].characters["Bob-Realm"], "Bob's main arrived")
    H.ok(fa[id].characters["Bob-Realm"].fullSeen, "held in full from a 2.0.1 sender")
    withAlt(B)
    resync({ A, B })
    local alt = fa[id].characters["Bobalt-Realm"]
    H.ok(alt, "the alt arrived")
    H.eq(alt.days[os.date("%Y-%m-%d", NOW - 6 * DAY)].quests, 3, "with its older days, not only from yesterday")
    -- Live update: today only; synced-through stays where it was.
    fa[id].syncedThrough = "2026-12-01"
    B.FellowshipLedgerDB.characters["Bob-Realm"].days[B.__ns.Store.Today()] = { quests = 1 }
    B.__ns.Sync.lastLive = {}
    B.__ns.Sync.SendLive()
    network({ A, B }, 20)
    H.eq(fa[id].syncedThrough, "2026-12-01", "a live update is not a catch-up")
end)

H.test("sync speed network: unchanged characters are skipped; live updates send only what changed", function()
    local A = client("Alice")
    local B = client("Bob")
    withAlt(B)
    resync({ A, B })
    -- Nothing changed: the next sync sends no DATA for the alt (only the main, whose
    -- lastSeen moves as it is played).
    local S = B.__ns.Sync
    local before = S.skipped or 0
    resync({ A, B })
    H.ok((S.skipped or 0) > before, "the alt was skipped")
    -- Live: the first carries everything, the next only the c record and the changed day.
    local c = B.FellowshipLedgerDB.characters["Bob-Realm"]
    for lvl = 2, 19 do c.levels[lvl] = { from = lvl - 1, to = lvl, active = 600, total = 900, at = NOW - lvl } end
    S.lastLive, S.liveGroups = {}, {}
    local log = {}
    c.days[B.__ns.Store.Today()] = { quests = 1 }
    S.SendLive()
    network({ A, B }, 20, log)
    local first = 0
    for _, m in ipairs(log) do if m.from == B and m.text:match("^%d+|%a|D|") then first = first + 1 end end
    log = {}
    c.days[B.__ns.Store.Today()] = { quests = 2 }
    S.SendLive()
    network({ A, B }, 20, log)
    local second = 0
    for _, m in ipairs(log) do if m.from == B and m.text:match("^%d+|%a|D|") then second = second + 1 end end
    H.ok(first > second and second >= 1, "slim: " .. first .. " pieces, then " .. second)
    local id = next(A.FellowshipLedgerDB.friends)
    local got = A.FellowshipLedgerDB.friends[id].characters["Bob-Realm"]
    H.eq(got.days[A.__ns.Store.Today()].quests, 2, "the change arrived")
    H.ok(got.levels[19], "the levels sent before are kept")
end)

H.test("sync speed: short messages and live updates go ahead of bulk DATA", function()
    local env, ns = client("Alice")
    local T = ns.Transport
    T.queue = {}
    local dest = { transport = "bn", target = 2 }
    T.Send(dest, "D", string.rep("x", 600))
    T.Send(dest, "D", "live", T.LIVE)
    T.Send(dest, "H", "h,2.0.1,0,1")
    T.Send(dest, "D", "more bulk")
    local order = {}
    for _, q in ipairs(T.queue) do order[#order + 1] = q.prio end
    H.eq(order[1], T.SMALL)
    H.eq(order[2], T.LIVE)
    for i = 3, #order do H.eq(order[i], T.BULK) end
    H.ok(T.queue[#T.queue].text:find("more bulk", 1, true), "same order within bulk")
end)

-- /fl bntest (D-164) -------------------------------------------------------------------

H.test("/fl bntest: the friend answers with what arrived; the report shows each size", function()
    local A = client("Alice")
    local B = client("Bob")
    network({ A, B }, 30) -- hello: each learns the other runs the ledger
    -- This network cuts Battle.net messages past 4078 bytes and loses those past 6000.
    local send = A.C_BattleNet.SendGameData
    A.C_BattleNet.SendGameData = function(id, prefix, text)
        if #text > 6000 then return 0 end
        return send(id, prefix, text:sub(1, 4078))
    end
    Mock.slash(A, "bntest bob")
    network({ A, B }, 60)
    local text = A.FellowshipLedgerDB.dev.bntest
    H.ok(text, "report kept")
    H.ok(text:find("friend Bob", 1, true), text)
    H.ok(text:find("255 bytes: sent Success, arrived whole", 1, true), text)
    H.ok(text:find("4078 bytes: sent Success, arrived whole", 1, true), text)
    H.ok(text:find("4096 bytes: sent Success, arrived as 4078 bytes", 1, true), text)
    H.ok(text:find("8000 bytes: sent Success, no answer", 1, true), text)
    H.ok(text:find("largest that arrived whole: 4078", 1, true), text)
    H.eq(A.__ns.CopyWindow.text, text, "shown in the copy window")
end)

H.test("/fl bntest: no friend online who runs the ledger", function()
    local A = client("Alice")
    Mock.slash(A, "bntest")
    H.ok(Mock.chatContains(A, "No Battle.net friend who runs Fellowship Ledger is online"))
    H.eq(A.__ns.Sync.bnTest, nil)
end)

-- Bigger Battle.net pieces (D-165) ------------------------------------------------------

H.test("Battle.net pieces are up to 4000 bytes; whispers and the group stay at 255 or less", function()
    local env, ns = client("Alice")
    local T, C = ns.Transport, ns.Codec
    T.queue = {}
    local body = string.rep("y", 9000)
    H.eq(T.Send({ transport = "bn", target = 2 }, "D", body), 3, "9000 bytes in 3 Battle.net pieces")
    for _, q in ipairs(T.queue) do H.ok(#q.text <= 4000, "piece " .. #q.text) end
    T.queue = {}
    H.ok(T.Send({ transport = "whisper", target = "Bob-Realm" }, "D", body) >= 45, "whispers keep 200-byte pieces")
    for _, q in ipairs(T.queue) do H.ok(#q.text <= 255) end
    T.queue = {}
    H.ok(T.Send({ transport = "group", target = "PARTY" }, "D", body) >= 45)
    -- The setting, clamped to what arrived whole.
    Mock.slash(env, "comms bnsize 9999")
    H.eq(env.FellowshipLedgerDB.settings.commsChunkBn, C.BN_MAX_CHUNK)
    Mock.slash(env, "comms bnsize 200")
    H.eq(T.ChunkSize("bn"), 200, "back to small pieces if ever needed")
    H.eq(T.ChunkSize("whisper"), 200)
end)

H.test("a big piece costs more of the send allowance", function()
    local ns = H.pureNamespace()
    local R = ns.RateLimit
    local b = R.New(2, 4, 0)
    H.ok(R.Take(b, 0, 4), "a full bucket sends one 4000-byte piece")
    H.ok(not R.Take(b, 0, 1), "then nothing")
    H.ok(not R.Take(b, 1.5, 4), "3 tokens after 1.5 s: not yet")
    H.ok(R.Take(b, 2, 4), "4 tokens after 2 s")
    H.ok(R.Take(b, 2.5, 1) , "small messages need only one")
    H.ok(R.Take(R.New(2, 4, 0), 0, 99), "a cost above the burst is capped, never stuck")
end)

H.test("two clients share in full over 4000-byte Battle.net pieces", function()
    local A = client("Alice")
    local B = client("Bob")
    local c = B.FellowshipLedgerDB.characters["Bob-Realm"]
    for d = 0, 59 do c.days[os.date("%Y-%m-%d", NOW - d * DAY)] = { quests = d + 1, kills = 10 * d, played = 600 } end
    local log = {}
    network({ A, B }, 60, log)
    local big = 0
    for _, m in ipairs(log) do if #m.text > 255 then big = big + 1 end end
    local id = next(A.FellowshipLedgerDB.friends)
    H.ok(id and A.FellowshipLedgerDB.friends[id].characters["Bob-Realm"], "Bob's character arrived")
    H.ok(big >= 1, "bigger pieces were used")
    local got = A.FellowshipLedgerDB.friends[id].characters["Bob-Realm"]
    H.eq(got.days[os.date("%Y-%m-%d", NOW)].quests, 1, "today arrived")
end)

H.test("a Battle.net friend whose BattleTag has not loaded yet is skipped, not listed as 'bn:'", function()
    local env, ns = client("Alice")
    table.insert(env.__state.bnFriends, { battleTag = "", games = { { gameAccountID = 97, characterName = "Who", realmName = "Realm", wowProjectID = 1 } } })
    ns.Friends.Refresh()
    H.eq(ns.Friends.peers["bn:"], nil)
    H.ok(ns.Friends.peers["bn:Bob#1"], "the others are still there")
end)
