-- All my characters' gold on the bags' money (D-166): the pure list (Core/GoldList.lua),
-- saving balances, the tooltip through mock bags, and that no balance ever leaves this
-- computer in a message or in /fl export.
local H = ...
local Mock = dofile(H.ROOT .. "/tests/wowmock.lua")

local NOW = os.time({ year = 2026, month = 12, day = 17, hour = 12 })

local function keys(list)
    local out = {}
    for i, r in ipairs(list.rows) do out[i] = r.key end
    return table.concat(out, ",")
end

-- Pure ------------------------------------------------------------------------------

H.test("gold list: current character first, then most gold, with the total", function()
    local G = H.pureNamespace().GoldList
    local chars = {
        ["A-R"] = { name = "A", class = "MAGE", balance = { copper = 500, at = 1 } },
        ["B-R"] = { name = "B", balance = { copper = 100, at = 1 } },
        ["C-R"] = { name = "C", display = "C Last", balance = { copper = 900, at = 1 } },
        ["E-R"] = { name = "E", balance = { copper = 500, at = 1 } },
    }
    local list = G.Build(chars, "B-R", 150)
    H.eq(keys(list), "B-R,C-R,A-R,E-R", "equal amounts by name")
    H.eq(list.rows[1].copper, 150, "the live amount wins over the saved one")
    H.eq(list.rows[1].current, true)
    H.eq(list.rows[2].name, "C Last")
    H.eq(list.rows[3].class, "MAGE")
    H.eq(list.total, 2050); H.eq(list.more, 0)
    H.eq(G.Build(chars, "B-R", nil).rows[1].copper, 100, "no live amount: the saved one")
    H.eq(#G.Build({}, "B-R", 5).rows, 0)
    H.eq(G.Build(nil, nil, nil).total, 0)
end)

H.test("gold list: without a balance, the newest session; with neither, left out", function()
    local G = H.pureNamespace().GoldList
    H.eq(G.Balance({ sessions = { { moneyStart = 1, moneyEnd = 2 }, { moneyStart = 30, moneyEnd = 40 } } }), 40)
    H.eq(G.Balance({ sessions = { { moneyStart = 1, moneyEnd = 2 }, { moneyStart = 30 } } }), 30, "money never changed")
    H.eq(G.Balance({ sessions = { { moneyStart = 1, moneyEnd = 0 } } }), 0, "spent it all: a known 0")
    H.eq(G.Balance({ balance = { copper = 7, at = 1 }, sessions = { { moneyStart = 30 } } }), 7, "the saved balance wins")
    H.eq(G.Balance({ balance = { copper = 0, at = 1 }, sessions = { { moneyStart = 30 } } }), 0, "also when it is 0")
    H.eq(G.Balance({ sessions = { { moneyStart = 30 }, { recovered = true } } }), 30, "a session handed back by a friend has no money")
    H.eq(G.Balance({ sessions = {} }), nil); H.eq(G.Balance({}), nil); H.eq(G.Balance(nil), nil)
    local list = G.Build({ ["A-R"] = { name = "A", balance = { copper = 5 } }, ["B-R"] = { name = "B", sessions = { {} } } }, "A-R", 5)
    H.eq(keys(list), "A-R", "unknown is left out, not 0"); H.eq(list.more, 0)
end)

H.test("gold list: only the current character's faction (D-172)", function()
    local G = H.pureNamespace().GoldList
    local chars = {
        ["A-R"] = { name = "A", faction = "Alliance", balance = { copper = 500 } },
        ["H-R"] = { name = "H", faction = "Horde", balance = { copper = 900 } },
        ["N-R"] = { name = "N", balance = { copper = 7 } },
        ["A2-R"] = { name = "A2", faction = "Alliance", balance = { copper = 40 } },
    }
    local list = G.Build(chars, "A-R", 500, nil, "Alliance")
    H.eq(keys(list), "A-R,A2-R,N-R", "no Horde; an unknown faction is kept")
    H.eq(list.total, 547, "Horde gold is not in the total"); H.eq(list.more, 0)
    list = G.Build(chars, "H-R", 900, nil, "Horde")
    H.eq(keys(list), "H-R,N-R"); H.eq(list.total, 907)
    H.eq(G.Build(chars, "A-R", 500).total, 1447, "no faction known: everyone")
    chars["A-R"].faction = "Horde"
    H.eq(keys(G.Build(chars, "A-R", 500, nil, "Alliance")), "A-R,A2-R,N-R", "the current one always")
end)

H.test("gold list: a long list is cut, and the total still covers everyone", function()
    local G = H.pureNamespace().GoldList
    local chars = {}
    for i = 1, 20 do chars[string.format("C%02d-R", i)] = { name = "C" .. i, balance = { copper = i } } end
    chars["Unknown-R"] = { name = "Unknown" }
    local list = G.Build(chars, "C01-R", 1, 5)
    H.eq(keys(list), "C01-R,C20-R,C19-R,C18-R,C17-R", "the current one stays, however poor")
    H.eq(list.more, 15, "the unknown one is not counted"); H.eq(list.total, 210)
    H.eq(#G.Build(chars, "C01-R", 1).rows, G.MAX_ROWS)
end)

H.test("gold list: a removed character is gone", function()
    local ns = H.pureNamespace()
    local db = { characters = { ["A-R"] = { name = "A", balance = { copper = 5 } }, ["B-R"] = { name = "B", balance = { copper = 9 } } } }
    ns.Character.Remove(db, "B-R", NOW)
    local list = ns.GoldList.Build(db.characters, "A-R", 5)
    H.eq(keys(list), "A-R"); H.eq(list.total, 5)
end)

H.test("gold list: an unreadable amount is not saved over a known one", function()
    local G = H.pureNamespace().GoldList
    local c = {}
    H.ok(G.Save(c, 12, 34)); H.eq(c.balance.copper, 12); H.eq(c.balance.at, 34)
    H.ok(not G.Save(c, nil, 99)); H.eq(c.balance.copper, 12); H.eq(c.balance.at, 34)
end)

-- Mock bags ---------------------------------------------------------------------------

-- A frame whose hooks and mouse state behave like the game's.
local function mouseFrame(motion, clicks)
    local f = Mock.makeFrame("Frame")
    f._motion, f._clicks = motion, clicks
    function f:HookScript(script, fn)
        local old = self._scripts[script]
        self._scripts[script] = old and function(...) old(...) fn(...) end or fn
        self._motion, self._clicks = true, true -- the worst case: a mouse script takes both
    end
    function f:SetMouseMotionEnabled(v) self._motion = v end
    function f:SetMouseClickEnabled(v) self._clicks = v end
    function f:IsMouseMotionEnabled() return self._motion end
    function f:IsMouseClickEnabled() return self._clicks end
    function f:On(script) if self._scripts[script] then self._scripts[script](self) end end
    return f
end

local function moneyFrame(env)
    local m = mouseFrame(false, false)
    m.showTooltip = false
    m.clicked = 0
    for _, key in ipairs({ "GoldButton", "SilverButton", "CopperButton" }) do
        local coin = mouseFrame(true, true)
        m[key] = coin
        coin._scripts.OnEnter = function() env.MoneyFrame_OnEnter(m) end
        coin._scripts.OnLeave = function() if m.showTooltip then env.GameTooltip:Hide() end end
        coin._scripts.OnClick = function() m.clicked = m.clicked + 1 end
    end
    return m
end

local function boot(opts)
    opts = opts or {}
    local retail = opts.flavor == "Retail"
    local env = Mock.new({ interface = retail and 120105 or 16001, tocFlavor = opts.flavor or "Forever", now = NOW, state = { money = 421005 } })
    local tip = env.GameTooltip
    tip.lines = {}
    function tip:SetOwner(o) self.owner, self.lines, self._shown = o, {}, false end
    function tip:IsOwned(o) return self.owner == o end
    function tip:SetText(t) self.lines = { t } end
    function tip:AddLine(t) self.lines[#self.lines + 1] = t end
    function tip:AddDoubleLine(a, b) self.lines[#self.lines + 1] = a .. " = " .. b end
    tip.owner = false
    env.MoneyFrame_OnEnter = function(m)
        if m.showTooltip then
            tip:SetOwner(m.CopperButton); tip:AddLine("Blizzard " .. env.GetMoney()); tip:Show()
        end
    end
    if not opts.noBags then
        env.ContainerFrame1 = { MoneyFrame = moneyFrame(env) }
        env.ContainerFrameCombinedBags = { MoneyFrame = moneyFrame(env) }
    end
    env.FellowshipLedgerDB = opts.db
    local ns = Mock.loadToc(H, env, retail and "FellowshipLedger_Mainline.toc" or "FellowshipLedger_Forever.toc", opts.skip)
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.fire(env, "PLAYER_ENTERING_WORLD", true, false)
    Mock.runTimers(env)
    return env, ns, tip
end

local function addAlts(ns)
    ns.db.characters["Alt-R"] = { name = "Alt", class = "ROGUE", balance = { copper = 187500, at = NOW }, days = {}, sessions = {} }
    ns.db.characters["Old-R"] = { name = "Old", class = "PRIEST", days = {}, sessions = { { start = 1, moneyStart = 300 } } }
    ns.db.characters["None-R"] = { name = "None", days = {}, sessions = {} }
end

H.test("balances are saved at login and when money changes", function()
    local env, ns = boot()
    H.eq(ns.Store.char.balance.copper, 421005); H.eq(ns.Store.char.balance.at, NOW)
    env.__state.money, env.__state.now = 421105, NOW + 60
    Mock.fire(env, "PLAYER_MONEY")
    H.eq(ns.Store.char.balance.copper, 421105); H.eq(ns.Store.char.balance.at, NOW + 60)
    H.eq(ns.Store.session.counts.moneyNet, 100, "gold is still counted as before")
end)

H.test("gold is still counted when the new files are missing until a restart", function()
    local env, ns = boot({ skip = { ["Core/GoldList.lua"] = true } })
    env.__state.money = 421105
    Mock.fire(env, "PLAYER_MONEY")
    H.eq(ns.Store.session.counts.moneyNet, 100); H.eq(ns.Store.session.moneyEnd, 421105)
end)

for _, flavor in ipairs({ "Forever", "Retail" }) do
    H.test("bag gold tooltip on " .. flavor .. ": coins and the space beside them, both bags", function()
        local env, ns, tip = boot({ flavor = flavor })
        addAlts(ns)
        for _, m in ipairs({ env.ContainerFrame1.MoneyFrame, env.ContainerFrameCombinedBags.MoneyFrame }) do
            for _, part in ipairs({ m, m.GoldButton, m.SilverButton, m.CopperButton }) do
                part:On("OnEnter")
                H.ok(tip:IsShown())
                H.eq(#tip.lines, 5, table.concat(tip.lines, " / "))
                H.eq(tip.lines[1], "Gold")
                H.ok(tip.lines[2]:find("|cff3FC7EBTester", 1, true) and tip.lines[2]:find("42g 10s 05c", 1, true), tip.lines[2])
                H.ok(tip.lines[3]:find("|cffFFF468Alt|r = 18g 75s 00c", 1, true), tip.lines[3])
                H.ok(tip.lines[4]:find("Old|r = 3s 00c", 1, true), tip.lines[4])
                H.eq(tip.lines[5], "Total = 60g 88s 05c")
                part:On("OnLeave")
                H.ok(not tip:IsShown(), "hidden on leave")
            end
            H.eq(m._motion, true); H.eq(m._clicks, false, "clicks beside the coins go to the bag, as before")
            m.GoldButton:On("OnClick")
            H.eq(m.clicked, 1, "clicking the money still picks it up")
        end
        local ok, detail = ns.BagGold.Describe()
        H.ok(ok, detail); H.ok(not detail:find("421005", 1, true), "no amount in a report")
    end)
end

H.test("bag gold tooltip: an Alliance character shows no Horde gold (D-172)", function()
    local env, ns, tip = boot()
    addAlts(ns)
    ns.db.characters["Alt-R"].faction = "Alliance"
    ns.db.characters["Orc-R"] = { name = "Orc", class = "WARRIOR", faction = "Horde", balance = { copper = 990000, at = NOW }, days = {}, sessions = {} }
    H.eq(ns.Store.char.faction, "Alliance")
    env.ContainerFrameCombinedBags.MoneyFrame.GoldButton:On("OnEnter")
    local all = table.concat(tip.lines, " / ")
    H.ok(not all:find("Orc", 1, true), all)
    H.ok(all:find("Alt", 1, true), all)
    H.eq(tip.lines[#tip.lines], "Total = 60g 88s 05c", "the Horde gold is not in the total")
end)

H.test("bag gold tooltip follows money while open, and only while open", function()
    local env, ns, tip = boot()
    local m = env.ContainerFrameCombinedBags.MoneyFrame
    m.GoldButton:On("OnEnter")
    env.__state.money = 10000
    Mock.fire(env, "PLAYER_MONEY"); Mock.runTimers(env)
    H.ok(tip.lines[2]:find("1g 00s 00c", 1, true), tip.lines[2]); H.eq(#tip.lines, 3, "written again, not added to")
    m.GoldButton:On("OnLeave")
    Mock.fire(env, "PLAYER_MONEY"); Mock.runTimers(env)
    H.ok(not tip:IsShown(), "does not come back by itself")
    -- Another tooltip took over (the mouse left without telling us): hands off.
    m.GoldButton:On("OnEnter")
    tip:SetOwner("someone else"); tip:SetText("Sword"); tip:Show()
    env.__state.money = 20000
    Mock.fire(env, "PLAYER_MONEY"); Mock.runTimers(env)
    H.eq(table.concat(tip.lines), "Sword")
    m.GoldButton:On("OnLeave")
    H.ok(tip:IsShown(), "someone else's tooltip is not hidden")
end)

H.test("bag gold goes under Blizzard's own full-amount line when there is one", function()
    local env, ns, tip = boot()
    local m = env.ContainerFrame1.MoneyFrame
    m.showTooltip = true
    m.GoldButton:On("OnEnter")
    H.eq(tip.lines[1], "Blizzard 421005"); H.eq(tip.lines[3], "Gold")
    H.ok(tip:IsOwned(m.CopperButton), "their place on screen is kept")
    env.__state.money = 20000
    Mock.fire(env, "PLAYER_MONEY"); Mock.runTimers(env)
    H.eq(tip.lines[1], "Blizzard 20000"); H.eq(#tip.lines, 5, table.concat(tip.lines, " / "))
    m.GoldButton:On("OnLeave")
    H.ok(not tip:IsShown())
    m:On("OnEnter")
    H.eq(tip.lines[1], "Gold", "beside the coins theirs does not show: ours alone")
end)

H.test("bag gold: switched off, long lists, and no bag frames", function()
    local env, ns, tip = boot()
    H.eq(ns.db.settings.bagGold, true, "on by default")
    for i = 1, 20 do ns.db.characters["X" .. i .. "-R"] = { name = "X" .. i, balance = { copper = i, at = 1 }, days = {}, sessions = {} } end
    local m = env.ContainerFrame1.MoneyFrame
    m:On("OnEnter")
    H.eq(tip.lines[#tip.lines - 1], "and 6 more"); H.eq(#tip.lines, 1 + 15 + 2)
    m:On("OnLeave")
    ns.db.settings.bagGold = false
    m:On("OnEnter"); H.ok(not tip:IsShown())
    local env2, ns2 = boot({ noBags = true })
    H.eq(next(ns2.BagGold.hooked), nil); H.eq(ns2.BagGold.lastError, nil)
    H.ok(not Mock.chatContains(env2, "gold on the bags"), "no message either")
    local ok = ns2.BagGold.Describe()
    H.eq(ok, false)
end)

-- Privacy -----------------------------------------------------------------------------
-- Amounts no other number could match.
local SECRET = { balance = 918273645, start = 827364519, stop = 736451928 }

local function plant(char)
    char.balance = { copper = SECRET.balance, at = NOW }
    for _, s in ipairs(char.sessions or {}) do s.moneyStart, s.moneyEnd = SECRET.start, SECRET.stop end
end

local function clean(text, where)
    for what, n in pairs(SECRET) do H.ok(not text:find(tostring(n), 1, true), what .. " found in " .. where) end
end

H.test("no balance in shared data, relayed copies or /fl export", function()
    local ns = H.pureNamespace()
    local shared = {}
    for _, t in ipairs(ns.TrackerList.ORDER) do shared[t.id] = true end
    shared.time = true
    local char = ns.Character.Ensure({ class = "MAGE", level = 9, lastSeen = NOW, name = "A",
        days = { ["2026-12-17"] = { moneyNet = 5, played = 60 } }, sessions = { { start = NOW - 60, stop = NOW, played = 60, counts = { moneyNet = 5 } } } }, NOW)
    plant(char)
    for _, live in ipairs({ false, true }) do
        local body = ns.Codec.EncodeData("A-R", char, shared, nil, live)
        H.ok(body:find("~s,", 1, true), "the session itself is sent")
        clean(body, "DATA")
        local copy = ns.Codec.DecodeData(body)
        H.eq(copy.balance, nil)
        copy.balance = { copper = SECRET.balance }
        clean(ns.Codec.EncodeData("A-R", ns.Relay.AsOwn(copy), shared, nil), "a copy sent on")
    end
    clean(ns.Export.Build({ characters = { ["A-R"] = char } }, "Forever", "now"), "/fl export")
end)

local function client(name, myId, others)
    local bn = {}
    for tag, id in pairs(others) do
        bn[#bn + 1] = { battleTag = tag .. "#1", games = { { gameAccountID = id, characterName = tag, realmName = "Realm", wowProjectID = 1 } } }
    end
    local env = Mock.new({ interface = 120105, tocFlavor = "Retail", now = NOW, playerName = name, realm = "Realm", projectID = 1,
        bnFriends = bn, charFriends = {}, state = { money = SECRET.balance } })
    env.__state.myGameAccount = myId
    local ns = Mock.loadToc(H, env, "FellowshipLedger_Mainline.toc")
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.fire(env, "PLAYER_ENTERING_WORLD", true, false)
    local types, bodies = {}, {}
    local send = ns.Transport.Send
    ns.Transport.Send = function(dest, mtype, body, ...)
        types[mtype] = true
        bodies[#bodies + 1] = body
        return send(dest, mtype, body, ...)
    end
    env.out = { types = types, bodies = bodies, ns = ns }
    return env, ns
end

local function network(clients, seconds)
    for _ = 1, seconds do
        for _, c in ipairs(clients) do
            local st = c.__state
            st.now = st.now + 1
            for _, t in ipairs(st.tickers) do if t.seconds <= 1 or st.now % t.seconds == 0 then t.fn() end end
            Mock.runDueTimers(c)
        end
        for _, from in ipairs(clients) do
            local sent = from.__state.sent
            from.__state.sent = {}
            for _, m in ipairs(sent) do
                for _, to in ipairs(clients) do
                    if m.kind == "bn" and m.target == to.__state.myGameAccount then
                        Mock.fire(to, "BN_CHAT_MSG_ADDON", m.prefix, m.text, "WHISPER", from.__state.myGameAccount)
                    end
                end
            end
        end
    end
end

H.test("no balance in any message between friends, catching up included", function()
    local A, nsA = client("Alice", 1, { Bob = 2 })
    local B, nsB = client("Bob", 2, { Alice = 1 })
    local all = { A, B }
    plant(nsA.Store.char); plant(nsB.Store.char)
    nsA.db.characters["Alt-Realm"] = nsA.BackupLogic.DeepCopy(nsA.Store.char)
    network(all, 120)
    -- Alice's copy of her alt is lost (another computer): Bob hands his back.
    local _, friend = next(nsB.db.friends)
    H.ok(friend and friend.characters["Alt-Realm"], "Bob holds Alice's alt")
    for _, c in pairs(friend.characters) do H.eq(c.balance, nil, "nothing arrived"); plant(c) end
    nsA.db.characters["Alt-Realm"] = nil
    A.__state.money = SECRET.stop
    Mock.fire(A, "PLAYER_MONEY")
    for _, e in ipairs(all) do
        local S = e.out.ns.Sync
        S.lastHello, S.lastRequest, S.askedMine = {}, {}, {}
        S.SyncAll(true)
    end
    network(all, 180)
    local seen = {}
    for _, e in ipairs(all) do
        for t in pairs(e.out.types) do seen[t] = true end
        clean(table.concat(e.out.bodies, "\n"), "a message")
    end
    H.ok(seen.H and seen.Q and seen.D, "hello, request and data went out")
    H.ok(seen.C, "a catch-up went out")
    H.eq((nsA.db.characters["Alt-Realm"] or {}).balance, nil, "a character handed back has no balance")
end)
