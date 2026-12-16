-- Phase 2 UI against the mock: fake data in every view, skins, toasts, minimap,
-- welcome, options entry, quest chains (game data, Questie, neither).
local H = ...
local Mock = dofile(H.ROOT .. "/tests/wowmock.lua")

local RETAIL = { interface = 120105, tocFlavor = "Retail" }

local function boot(opts, db, backup)
    local env = Mock.new(opts or RETAIL)
    env.FellowshipLedgerDB = db
    env.FellowshipLedgerBackupDB = backup
    local ns = Mock.loadToc(H, env, "FellowshipLedger_Mainline.toc")
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.fire(env, "PLAYER_ENTERING_WORLD", true, false)
    Mock.runTimers(env)
    return env, ns
end

local function noErrors(env)
    local chat = table.concat(env.__state.chat, "\n")
    H.ok(not chat:find("failed") and not chat:find("problem") and not chat:find("could not"), chat)
end

H.test("fake data: every tab, range, chart and mode renders; real data untouched", function()
    local env, ns = boot()
    Mock.slash(env, "fake")
    noErrors(env)
    H.ok(env.FellowshipLedgerDB.fake, "fake set created")
    H.ok(env.FellowshipLedgerMainWindow:IsShown())
    H.ok(ns.MainWindow.fakeBanner:IsShown(), "fake banner shown")
    local real = 0
    for _ in pairs(env.FellowshipLedgerDB.characters) do real = real + 1 end
    H.eq(real, 1, "only the real character in real data")
    for _, tab in ipairs(ns.MainWindow.TABS) do ns.MainWindow.Select(tab) end
    for _, chart in ipairs(ns.GraphModel.CHARTS) do
        ns.MainWindow.Select("graphs")
        ns.GraphsTab.Refresh()
    end
    noErrors(env)
    -- export never contains fake characters
    Mock.slash(env, "export")
    H.ok(not ns.CopyWindow.text:find("Fakerealm", 1, true), "fake data is not exported")
    Mock.slash(env, "fake off")
    H.eq(env.FellowshipLedgerDB.fake, nil)
    H.ok(not ns.MainWindow.fakeBanner:IsShown())
end)

H.test("graphs draw one bar per point for each chart", function()
    local env, ns = boot()
    Mock.slash(env, "fake")
    ns.MainWindow.Select("graphs")
    local list = ns.Data.GraphableCharacters()
    H.ok(#list >= 3 + 10, "own and friends' characters are graphable")
    for _, chart in ipairs(ns.GraphModel.CHARTS) do
        local pts = ns.GraphModel.Build(chart, list[1].char, ns.Store.Today(), env.time, env.date, 30)
        local area = ns.MainWindow.frame
        local g = ns.Graph.New(area)
        g:SetData(pts, chart, 1, "empty")
        local shown = 0
        for _, b in ipairs(g.bars) do if b:IsShown() then shown = shown + 1 end end
        local nonZero = false
        for _, p in ipairs(pts) do if p.value ~= 0 then nonZero = true end end
        H.eq(shown, nonZero and #pts or 0, chart)
    end
    noErrors(env)
end)

H.test("skins, text sizes and scale apply without errors", function()
    local env, ns = boot()
    Mock.slash(env, "fake")
    for _, skin in ipairs({ "plain", "ledger", "leather" }) do
        for _, size in ipairs({ "small", "normal", "large" }) do
            env.FellowshipLedgerDB.settings.skin = skin
            env.FellowshipLedgerDB.settings.fontSize = size
            ns.Widgets.ApplySkin()
            for _, tab in ipairs(ns.MainWindow.TABS) do ns.MainWindow.Select(tab) end
        end
    end
    env.FellowshipLedgerDB.settings.scale = 1.3
    ns.MainWindow.ApplyScale()
    noErrors(env)
end)

H.test("welcome panel shows every load until its box is unticked; sharing switch", function()
    local env, ns = boot()
    local w = env.FellowshipLedgerWelcome
    H.ok(w and w:IsShown(), "welcome shown")
    -- sharing switch: off, then back on
    w.share:GetScript("OnClick")(w.share)
    H.eq(env.FellowshipLedgerDB.settings.sharingPaused, true)
    H.eq(w.share.text:GetText(), "Turn sharing back on")
    w.share:GetScript("OnClick")(w.share)
    H.eq(env.FellowshipLedgerDB.settings.sharingPaused, false)
    -- seen before: still shows on the next load
    env.FellowshipLedgerDB.settings.welcomeSeen = true
    Mock.fire(env, "PLAYER_LOGOUT")
    local env2 = boot(RETAIL, env.FellowshipLedgerDB, env.FellowshipLedgerBackupDB)
    H.ok(env2.FellowshipLedgerWelcome:IsShown(), "shown again on the next load")
    -- untick the box: not shown on the next load
    local box = env2.FellowshipLedgerWelcome.every
    box:GetScript("OnClick")(box)
    H.eq(env2.FellowshipLedgerDB.settings.welcomeEveryLogin, false)
    Mock.fire(env2, "PLAYER_LOGOUT")
    local env3 = boot(RETAIL, env2.FellowshipLedgerDB, env2.FellowshipLedgerBackupDB)
    H.ok(not (env3.FellowshipLedgerWelcome and env3.FellowshipLedgerWelcome:IsShown()), "not shown once unticked")
end)

H.test("minimap button, options page and compartment entry", function()
    local env, ns = boot()
    local b = env.FellowshipLedgerMinimapButton
    H.ok(b and b:IsShown(), "minimap button shown")
    b:GetScript("OnClick")(b, "LeftButton")
    H.ok(env.FellowshipLedgerMainWindow:IsShown(), "left click opens")
    b:GetScript("OnClick")(b, "RightButton")
    H.eq(ns.MainWindow.current, "settings", "right click opens settings")
    env.FellowshipLedgerDB.settings.minimap.hide = true
    ns.MinimapButton.Update()
    H.ok(not b:IsShown(), "can be hidden")
    H.eq(#env.__state.settingsCategories, 1)
    H.ok(env.__state.settingsCategories[1].registered)
    H.eq(#env.__state.compartment, 1)
end)

H.test("event notices stay until clicked; can fade like others; can be turned off (D-161)", function()
    local env, ns = boot()
    local S, EB, L = ns.db.settings, ns.EventBook, ns.L
    local function shown()
        local out = {}
        for _, f in pairs(ns.Toast.Pool()) do if f:IsShown() then out[#out + 1] = f end end
        return out
    end
    local function tick(f, s) f:GetScript("OnUpdate")(f, s) end
    H.eq(S.eventToasts, true); H.eq(S.eventSticky, true)
    EB.Notice("eventNew", "New event", { "Questing" }, "e1")
    local f = shown()[1]
    H.ok(f and f.stays, "kept until clicked")
    H.eq(f.action:GetText(), L.EV_NOTICE_OPEN_STICKY)
    tick(f, 60)
    H.ok(f:IsShown(), "still there a minute later")
    -- Ordinary notices fill the other slots and come and go; the event one stays.
    for i = 1, 4 do ns.Toast.Show("Level " .. i, { "x" }, { kind = "you" }) end
    H.ok(f:IsShown() and f.stays, "not replaced while other slots can be")
    f:GetScript("OnMouseUp")(f, "RightButton")
    H.ok(not f:IsShown(), "right-click closes it")
    -- Off: it fades like the others.
    for _, t in pairs(ns.Toast.Pool()) do t:Hide() end
    S.eventSticky = false
    EB.Notice("eventNew", "New event", { "Questing" }, "e1")
    f = shown()[1]
    H.ok(f and not f.stays)
    H.eq(f.action:GetText(), L.EV_NOTICE_OPEN)
    tick(f, ns.Toast.SHOW_SECONDS + 1)
    H.ok(not f:IsShown(), "faded")
    -- Event pop-ups off: nothing at all.
    S.eventToasts = false
    EB.Notice("eventNew", "New event", { "Questing" }, "e1")
    H.eq(#shown(), 0)
end)

H.test("level-up toast and session summary at the next login", function()
    local env, ns = boot()
    Mock.fire(env, "PLAYER_LEVEL_UP", 13)
    H.ok(Mock.chatContains(env, "Level 13!"), "toast echoed to chat")
    -- 1.14.0 (D-139): the notice's stripe, label, icon and click line.
    local t = ns.Toast.Pool()[1]
    H.ok(t and t:IsShown(), "on screen")
    H.eq(t.label:GetText(), ns.Format.Upper(ns.L.NOTICE_K_LEVEL))
    H.eq(t.icon.text:GetText(), "13")
    H.eq(t.action:GetText(), ns.L.NOTICE_ACT_LEVELS)
    -- A level a few minutes quicker than the one before says so.
    ns.Store.char.levels[13].active, ns.Store.char.levels[13].partial = 1800, nil
    ns.Store.char.levelStart.active = ns.Store.char.clock.active - 1200
    ns.Store.char.levelStart.partial = nil
    Mock.fire(env, "PLAYER_LEVEL_UP", 14)
    H.ok(Mock.chatContains(env, "10m faster than the level before"), "compared with level 13")
    -- 1.14.4: a long body line wraps; the click line goes below it, not on top.
    local f = ns.Toast.Pool()[1]
    local short = ns.Toast.Fill(f, "T", "Short line", { kind = "friend", label = "X", icon = "30", action = "Click" })
    local long = ns.Toast.Fill(f, "T", string.rep("Tarahawk (Kalimdorian) reached level 30! ", 3), { kind = "friend", label = "X", icon = "30", action = "Click" })
    H.ok(long >= short + 2 * ns.Toast.LINE_H, "a wrapped line makes the notice taller: " .. short .. " vs " .. long)
    H.eq(ns.Toast.TextHeight({}, "a\nb", 300), 2 * ns.Toast.LINE_H, "line breaks still count")
    H.eq(ns.Toast.TextHeight({ GetStringHeight = function() return 31 end }, "a", 300), 31, "the game's measure wins")
    -- A big notice stays until closed.
    ns.Toast.Show("A new #1!", { "#1 on X" }, { kind = "dungeon", big = true, icon = "#1", onClick = function() end })
    H.ok(ns.Toast.Big():IsShown(), "the big notice")
    ns.Toast.Big().dismiss:GetScript("OnClick")(ns.Toast.Big().dismiss)
    H.ok(not ns.Toast.Big():IsShown(), "dismissed")
    env.__state.speed = 7
    Mock.advance(env, 600)
    Mock.fire(env, "PLAYER_LOGOUT")
    local opts = { interface = 120105, tocFlavor = "Retail", now = env.__state.now + 3600 }
    local env2 = boot(opts, env.FellowshipLedgerDB, env.FellowshipLedgerBackupDB)
    H.ok(Mock.chatContains(env2, "Session of"), "previous session summarised")
    H.ok(Mock.chatContains(env2, "2 level(s)"), "both level-ups (13 and 14)")
    Mock.slash(env2, "summary")
    noErrors(env2)
end)

H.test("quest chains: game data, then Questie, then a plain answer", function()
    local env, ns = boot()
    local e = ns.QuestChains.ForLog()
    H.eq(e[1].step, 1); H.eq(e[1].total, 3); H.eq(e[1].source, "game")
    env.__state.noQuestLines = true
    e = ns.QuestChains.ForLog()
    H.eq(e[1].step, nil, "neither source")
    env.__state.questieLoaded = true
    env.__state.questie = { [53] = { next = 54, name = "Start Here" }, [54] = { pre = 53, next = 60 }, [60] = { pre = 54 } }
    local entries, state = ns.QuestChains.ForLog()
    H.eq(state, "ready")
    H.eq(entries[1].source, "questie")
    H.eq(entries[1].step, 2); H.eq(entries[1].total, 3)
    H.eq(entries[1].chainName, "Start Here")
    ns.MainWindow.Open("me")
    ns.MeTab.Refresh()
    noErrors(env)
end)

H.test("quest chains: one quest Questie cannot answer does not turn Questie off", function()
    local env, ns = boot()
    env.__state.noQuestLines = true
    env.__state.questieLoaded = true
    env.__state.questie = { [355] = { name = "Speak with Sevren" }, [408] = { pre = 355, name = "The Family Crypt" } }
    env.__state.questieErrorFor = { [95314] = true }
    H.eq(ns.QuestChains.Lookup(95314), nil, "the failing quest has no chain")
    H.eq(ns.QuestChains.QuestieState(), "ready", "Questie stays on")
    local e = ns.QuestChains.Lookup(408)
    H.ok(e, "The Family Crypt still found")
    H.eq(e.step, 2); H.eq(e.total, 2); H.eq(e.firstName, "Speak with Sevren")
    H.ok(ns.QuestChains.questieErrors >= 1, "counted")
    H.ok(ns.QuestChains.questieLastError:find("95314", 1, true))
    -- Many failures in one session do turn it off.
    for id = 1, ns.QuestChains.MAX_QUESTIE_ERRORS do env.__state.questieErrorFor[id] = true; ns.QuestChains.Lookup(id) end
    H.eq(ns.QuestChains.QuestieState(), "broken")
end)

H.test("quest chains: one line per quest in the log, named after the quest", function()
    local env, ns = boot()
    local st = env.__state
    st.noQuestLines, st.questieLoaded = true, true
    st.questie = { [355] = { name = "Speak with Sevren" }, [408] = { pre = 355, name = "The Family Crypt" },
        [427] = { name = "At War With The Scarlet Crusade", next = 370 }, [370] = { pre = 427, next = 374 }, [374] = { pre = 370 } }
    st.questLog = { { 408, "The Family Crypt" }, { 370, "At War With The Scarlet Crusade" }, { 374, "Proof of Demise" },
        { 405, "The Prodigal Lich" } }
    local view = ns.MeTab.ChainView()
    H.eq(#view.mine, 4, "every quest in the log has a line")
    local names = {}
    for _, c in ipairs(view.mine) do names[#names + 1] = c.known and c.name or ("?" .. c.title) end
    H.eq(names[3], "The Family Crypt  (chain: Speak with Sevren)", table.concat(names, " | "))
    H.eq(names[2], "Proof of Demise  (chain: At War With The Scarlet Crusade)")
    H.eq(names[4], "?The Prodigal Lich", "a quest with no chain still shows")
    -- Two quests of one chain: the chain opens under the first line only.
    ns.MeTab.state.chainOpen["q:427"] = true
    view = ns.MeTab.ChainView()
    local opened = 0
    for _, c in ipairs(view.mine) do if c.open then opened = opened + 1 end end
    H.eq(opened, 1)
    ns.MainWindow.Open("me")
    ns.MeTab.state.mode = "chains"
    ns.MeTab.Refresh()
    noErrors(env)
end)

H.test("quest chain drop-down: Questie levels, starters and zones in the Me tab", function()
    local env, ns = boot()
    local st = env.__state
    st.noQuestLines = true
    st.questieLoaded = true
    st.level = 12
    st.areas = { [40] = "Westfall" }
    st.questieNPCs = { [234] = { name = "Gryan Stoutmantle", spawns = { [40] = { { 56, 47 } } } } }
    st.questieItems = { [1307] = { name = "Gold Pickup Schedule" } }
    st.questie = {
        [53] = { next = 54, name = "Start Here", level = 10, req = 8, startedBy = { { 234 } } },
        [54] = { pre = 53, next = 60, name = "Middle", level = 12, req = 10, finishedBy = { { 234 } } },
        [60] = { pre = 54, name = "The End", level = 15, req = 13, startedBy = { nil, nil, { 1307 } }, preGroup = { 88 } },
        [88] = { name = "Side Quest" },
    }
    st.completed = { [53] = true }
    ns.MainWindow.Open("me")
    ns.MeTab.state.mode = "chains"
    ns.MeTab.Refresh()
    local view = ns.MeTab.ChainView()
    H.eq(#view.mine, 1)
    H.eq(view.mine[1].key, "q:53")
    ns.MeTab.state.chainOpen["q:53"] = true
    view = ns.MeTab.ChainView()
    local q = view.mine[1].details.quests
    H.eq(q[1].status, "done"); H.eq(q[2].status, "log"); H.eq(q[3].status, nil)
    H.eq(q[1].start.name, "Gryan Stoutmantle"); H.eq(q[1].start.zone, "Westfall")
    H.eq(q[1].start.x, 56); H.eq(q[1].start.y, 47)
    H.eq(q[3].start.kind, "item"); H.eq(q[3].req, 13)
    H.eq(view.mine[1].details.also[1].name, "Side Quest")
    ns.MeTab.Refresh()
    noErrors(env)
end)

H.test("a broken Questie never breaks the ledger", function()
    local env, ns = boot()
    env.__state.noQuestLines = true
    env.__state.questieLoaded = true
    env.__state.questieBroken = true
    local entries, state = ns.QuestChains.ForLog()
    H.eq(state, "broken")
    H.eq(entries[1].step, nil)
    Mock.slash(env, "verify")
    H.ok(env.FellowshipLedgerDB.verify.text:find("FAIL x:questie.db: state=broken", 1, true))
    noErrors(env)
end)

H.test("blocking from the Friends tab hides the friend", function()
    local env, ns = boot()
    Mock.slash(env, "fake")
    ns.FriendsTab.Block("Tobin#0003")
    H.eq(env.FellowshipLedgerDB.blocklist["Tobin#0003"], true)
    for _, entry in ipairs(ns.Data.GraphableCharacters()) do H.ok(entry.owner ~= "Tobin", "blocked friend not graphable") end
    noErrors(env)
end)

H.test("self-test still passes with Phase 2 loaded", function()
    local env = boot()
    Mock.slash(env, "test")
    H.ok(Mock.chatContains(env, "Self-test: 9 of 9 passed."))
end)

H.test("graph labels: old labels never linger after a redraw", function()
    local env, ns = boot()
    local area = ns.MainWindow.Ensure() and ns.MainWindow.frame
    local g = ns.Graph.New(area)
    local many, few = {}, {}
    for i = 1, 40 do many[i] = { label = "L" .. i, value = i % 3 } end
    for i = 1, 10 do few[i] = { label = "S" .. i, value = 1 } end
    g.plot:SetWidth(1900)
    g:SetData(many, "levelsPerSession", 1, "")
    g.plot:SetWidth(500)
    g:SetData(few, "levelsPerSession", 1, "")
    local shown = 0
    for idx, x in pairs(g.xlabels) do
        if x:IsShown() then
            shown = shown + 1
            H.ok(idx <= 10, "label from the old chart still shown at " .. idx)
            H.ok(x:GetText():find("^S"), "stale text " .. tostring(x:GetText()))
        end
    end
    H.ok(shown >= 1 and shown <= math.floor(500 / ns.GraphModel.LABEL_PX), "labels fit the width: " .. shown)
    local values = {}
    for _, grid in ipairs(g.grid) do
        if grid.label:IsShown() then
            local t = grid.label:GetText()
            H.ok(not values[t], "repeated axis label " .. t)
            values[t] = true
        end
    end
end)

H.test("per-character sharing button switches all off, then all on", function()
    local env, ns = boot()
    ns.MainWindow.Open("settings")
    local c = env.FellowshipLedgerDB.characters["Tester-TestRealm"]
    H.ok(ns.SettingsTab.AnySharing(c))
    for _, f in pairs(c.flags) do f.share = false end
    H.ok(not ns.SettingsTab.AnySharing(c))
    c.flags.levels.share = true
    H.ok(ns.SettingsTab.AnySharing(c))
end)

H.test("/fl welcome reopens the panel; startup failures are reported", function()
    local env, ns = boot()
    env.FellowshipLedgerWelcome:Hide()
    Mock.slash(env, "welcome")
    H.ok(env.FellowshipLedgerWelcome:IsShown())
    -- a failing startup step says so in chat instead of failing silently
    local env2 = Mock.new(RETAIL)
    local ns2 = Mock.loadToc(H, env2, "FellowshipLedger_Mainline.toc")
    ns2.Welcome.MaybeShow = function() error("boom") end
    Mock.fire(env2, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env2, "PLAYER_LOGIN")
    Mock.fire(env2, "PLAYER_ENTERING_WORLD", true, false)
    Mock.runTimers(env2)
    H.ok(Mock.chatContains(env2, "The welcome panel could not start: "), table.concat(env2.__state.chat, "\n"))
end)

H.test("tables fit the window; the Block button has its own space", function()
    local env, ns = boot()
    Mock.slash(env, "fake")
    ns.MainWindow.Select("me")
    local panel = ns.MainWindow.tabs.me.panel
    local columns = {}
    for _, col in ipairs(ns.MeModel.COLUMNS) do columns[#columns + 1] = { label = col.label, width = col.width } end
    local tbl = ns.Table.New(panel, columns, { top = 30 })
    panel:SetWidth(450)
    tbl:SetLines({ { kind = "row", cells = { "a", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10" } } })
    local right = 4
    for c, h in ipairs(tbl.headers) do
        if h:IsShown() then right = right + tbl.widths[c] + 4 end
    end
    H.ok(right <= 450, "columns end inside the panel: " .. right)
    H.ok(not tbl.headers[#tbl.headers]:IsShown(), "the last column is hidden when narrow")
    local withButtons = ns.Table.New(panel, columns, { top = 30, actions = true })
    withButtons:SetLines({})
    local used = 4
    for c in ipairs(columns) do if withButtons.widths[c] then used = used + withButtons.widths[c] + 4 end end
    H.ok(used <= 450 - 80, "space kept for the Block button: " .. used)
end)

H.test("the sorted column shows an arrow image, not a letter", function()
    local env, ns = boot()
    ns.MainWindow.Open("me")
    local panel = ns.MainWindow.tabs.me.panel
    local sort = { field = "level", desc = true }
    local tbl = ns.Table.New(panel, { { label = "Name", width = 100, field = "name" }, { label = "Lvl", width = 40, field = "level" } },
        { top = 30, sortState = function() return sort.field, sort.desc end })
    tbl:SetLines({})
    H.eq(tbl.headers[2].text:GetText(), "Lvl")
    H.ok(tbl.headers[2].arrow:IsShown(), "arrow on the sorted column")
    H.ok(not tbl.headers[1].arrow:IsShown(), "no arrow elsewhere")
    sort.field = "name"
    tbl:SetLines({})
    H.ok(tbl.headers[1].arrow:IsShown() and not tbl.headers[2].arrow:IsShown(), "arrow follows the sort")
end)

H.test("the window opens on Me unless 'open on the last tab' is on", function()
    local env, ns = boot()
    ns.MainWindow.Open("graphs")
    ns.MainWindow.frame:Hide()
    ns.MainWindow.Toggle()
    H.eq(ns.MainWindow.current, "me")
    env.FellowshipLedgerDB.settings.rememberTab = true
    ns.MainWindow.Open("friends")
    ns.MainWindow.frame:Hide()
    ns.MainWindow.Toggle()
    H.eq(ns.MainWindow.current, "friends")
end)

H.test("resizing defers redraws until the corner is let go", function()
    local env, ns = boot()
    ns.MainWindow.Open("me")
    local f = ns.MainWindow.frame
    local calls = 0
    local original = ns.MeTab.Refresh
    ns.MeTab.Refresh = function() calls = calls + 1; original() end
    ns.MainWindow.tabs.me.OnShow = function() ns.MeTab.Refresh() end
    ns.MainWindow.sizing = true
    for _ = 1, 20 do f:GetScript("OnSizeChanged")(f) end
    H.eq(calls, 0, "no redraw per resize step")
    H.ok(ns.MainWindow.resizePending)
    ns.MainWindow.sizing = false
    f:GetScript("OnSizeChanged")(f)
    H.eq(calls, 1)
    ns.MeTab.Refresh = original
end)

H.test("a new character offers to remove characters not played for 30 days; Done keeps the rest", function()
    local now = os.time({ year = 2026, month = 11, day = 4, hour = 12 })
    local day = 86400
    -- The welcome panel is off here; with it on, the prompt waits for it to close.
    local db = { settings = { welcomeEveryLogin = false }, characters = {
        ["Gone-TestRealm"] = { name = "Gone", level = 20, class = "PRIEST", lastSeen = now - 90 * day },
        ["Old-TestRealm"] = { name = "Old", level = 10, class = "ROGUE", lastSeen = now - 40 * day },
        ["Recent-TestRealm"] = { name = "Recent", level = 30, lastSeen = now - 5 * day },
        ["Kept-TestRealm"] = { name = "Kept", level = 5, lastSeen = now - 60 * day, keep = true },
    } }
    local env, ns = boot(RETAIL, db)
    local f
    for _, frame in pairs(env.__state.frames) do if frame._name == "FellowshipLedgerStalePrompt" then f = frame end end
    H.ok(f and f:IsShown(), "prompt shown on the new character")
    H.ok(f.rows[1]:IsShown() and f.rows[2]:IsShown() and not f.rows[3]:IsShown(), "two stale characters listed")
    H.ok(f.rows[1].text:GetText():find("Gone", 1, true), "longest first: " .. f.rows[1].text:GetText())
    f.rows[1].button:GetScript("OnClick")()
    H.eq(ns.db.characters["Gone-TestRealm"], nil, "removed")
    H.ok(ns.db.removed["Gone-TestRealm"], "remembered for friends")
    f.done:GetScript("OnClick")()
    H.ok(not f:IsShown())
    H.eq(ns.db.characters["Old-TestRealm"].keep, true, "the rest are kept and not asked about again")
    H.eq(#ns.Character.Stale(ns.db.characters, ns.Store.key, now), 0)
end)

H.test("no prompt on a character the ledger already knows, or with the setting off", function()
    local now = os.time({ year = 2026, month = 11, day = 4, hour = 12 })
    local db = { characters = {
        ["Tester-TestRealm"] = { name = "Tester", level = 12, lastSeen = now - 100 },
        ["Old-TestRealm"] = { name = "Old", level = 10, lastSeen = now - 40 * 86400 },
    } }
    local env = boot(RETAIL, db)
    for _, frame in pairs(env.__state.frames) do
        H.ok(not (frame._name == "FellowshipLedgerStalePrompt" and frame:IsShown()), "not shown for a known character")
    end
    local env2 = boot(RETAIL, { settings = { askStale = false }, characters = {
        ["Old-TestRealm"] = { name = "Old", level = 10, lastSeen = now - 40 * 86400 } } })
    for _, frame in pairs(env2.__state.frames) do
        H.ok(not (frame._name == "FellowshipLedgerStalePrompt" and frame:IsShown()), "not shown when turned off")
    end
end)

H.test("Remove on the Me tab: confirm first, never the current character", function()
    local now = os.time({ year = 2026, month = 11, day = 4, hour = 12 })
    local env, ns = boot(RETAIL, { settings = { askStale = false }, characters = {
        ["Alt-TestRealm"] = { name = "Alt", level = 3, lastSeen = now - 86400 } } })
    ns.MeTab.Remove(ns.Store.key)
    H.ok(ns.db.characters[ns.Store.key], "the character you are on is never removed")
    ns.MeTab.ConfirmRemove("Alt-TestRealm", "Alt")
    H.ok(ns.db.characters["Alt-TestRealm"], "nothing removed before the confirm")
    local dialog = env.FellowshipLedgerDialog
    for _, frame in pairs(env.__state.frames) do if frame._name == "FellowshipLedgerDialog" then dialog = frame end end
    dialog.yes:GetScript("OnClick")()
    H.eq(ns.db.characters["Alt-TestRealm"], nil)
    H.ok(Mock.chatContains(env, "Removed Alt-TestRealm"))
end)

H.test("the new-character prompt waits for the welcome panel to close", function()
    local now = os.time({ year = 2026, month = 11, day = 4, hour = 12 })
    local env, ns = boot(RETAIL, { characters = { ["Old-TestRealm"] = { name = "Old", level = 10, lastSeen = now - 40 * 86400 } } })
    H.ok(ns.Welcome.IsShown(), "welcome panel up")
    H.ok(not ns.StalePrompt.IsShown(), "prompt waits")
    for _, frame in pairs(env.__state.frames) do if frame._name == "FellowshipLedgerWelcome" then frame:Hide() end end
    Mock.runTimers(env)
    H.ok(ns.StalePrompt.IsShown(), "prompt after the welcome panel closes")
end)

H.test("/fl shots: every planned picture with fake data, then settings put back", function()
    local env, ns = boot()
    local taken, seen = 0, {}
    env.Screenshot = function()
        taken = taken + 1
        seen[#seen + 1] = { tab = ns.MainWindow.current, skin = ns.db.settings.skin, layout = ns.db.settings.detailsLayout,
            range = ns.MeTab.state.range,
            fake = ns.Data.IsFake(), banner = ns.MainWindow.fakeBanner:IsShown() }
    end
    ns.db.settings.skin, ns.db.settings.detailsLayout = "leather", "list"
    ns.MeTab.state.range = "today"
    ns.db.blocklist["Someone#1234"] = true
    Mock.slash(env, "shots")
    for _ = 1, 5 do Mock.runTimers(env) end
    noErrors(env)
    H.eq(taken, #ns.Screenshots.PLAN, "one picture per step: " .. table.concat(env.__state.chat, " | "))
    H.eq(#ns.db.dev.shots.steps, taken, "a record per picture")
    local cards, lists, opened = 0, 0, false
    for i, s in ipairs(seen) do
        H.eq(s.tab, ns.Screenshots.PLAN[i].tab)
        H.eq(s.skin, ns.Screenshots.PLAN[i].skin)
        H.ok(s.fake and not s.banner, "fake data without the banner")
        H.eq(s.range, "all", "the All range")
        if ns.Screenshots.PLAN[i].open then
            opened = true
            if s.layout == "card" then cards = cards + 1 else lists = lists + 1 end
        end
    end
    H.ok(opened and cards > 0 and lists > 0, "a card and a list")
    local skins = {}
    for _, s in ipairs(seen) do skins[s.skin] = true end
    H.ok(skins.ledger and skins.leather and skins.plain, "every skin")
    H.eq(ns.db.settings.skin, "leather", "skin back")
    H.eq(ns.db.settings.detailsLayout, "list", "layout back")
    H.eq(ns.MeTab.state.range, "today", "range back")
    H.ok(not ns.Data.IsFake(), "fake data off again")
    H.ok(not ns.Screenshots.active)
    H.ok(Mock.chatContains(env, "Screenshots done"))
end)

H.test("/fl shots: the 1.8.0 pictures have something to show, and fake friends are never whispered", function()
    local env, ns = boot()
    local seen = {}
    env.Screenshot = function()
        local step = ns.Screenshots.PLAN[#seen + 1]
        local info = { step = step, opacity = ns.db.settings.opacity, folded = next(ns.db.settings.friendsCollapsed or {}),
            friendsTop = ns.FriendsTab.ui.table and ns.FriendsTab.ui.table.offset }
        if step.tab == "leaderboard" then info.board = ns.LeaderboardTab.Board() end
        if step.invites then info.lines = ns.FriendsTab.Lines() end
        if step.window == "goals" then info.shown = ns.SessionGoals.Frame() and ns.SessionGoals.Frame():IsShown() end
        if step.window == "invite" then info.shown = ns.InviteDialog.Frame() and ns.InviteDialog.Frame():IsShown() end
        if step.window == "signup" then info.shown = ns.EventSignup.Frame() and ns.EventSignup.Frame():IsShown() end
        if step.eventsView then info.events = #ns.EventsTab.Rows() end
        seen[#seen + 1] = info
    end
    local whispers = 0
    env.BNSendWhisper = function() whispers = whispers + 1 end
    env.SendChatMessage = function() whispers = whispers + 1 end
    ns.db.settings.opacity, ns.db.settings.friendsCollapsed = 0.5, { x = true }
    Mock.slash(env, "shots")
    for _ = 1, 5 do Mock.runTimers(env) end
    noErrors(env)
    H.eq(#seen, #ns.Screenshots.PLAN, "every step took its picture")
    for _, info in ipairs(seen) do
        if info.step.eventsView then H.ok(info.events > 0, "fake events in " .. info.step.eventsView) end
        H.eq(info.opacity, 1, "solid in every picture (1.14.1)")
        H.eq(info.folded, nil, "nobody folded")
        if info.step.tab == "friends" and not info.step.invites and info.friendsTop then
            H.eq(info.friendsTop, 0, "the Friends list from the top")
        end
    end
    local checked = {}
    for i, info in ipairs(seen) do
        local step = info.step
        if step.tab == "leaderboard" then
            H.ok(#info.board > 0, "fake runs on the Leaderboard")
            local named = false
            for _, d in ipairs(info.board) do
                for _, e in ipairs(d.clears) do if #e.names > 1 then named = true end end
            end
            H.ok(named, "groups with named friends")
            checked.leaderboard = true
        elseif step.window then
            H.ok(info.shown, step.window .. " window shown")
            H.ok(ns.db.dev.shots.steps[i].rect == nil or ns.db.dev.shots.steps[i].window == step.window, "window step recorded")
            checked[step.window] = true
        elseif step.invites then
            local group = false
            for _, l in ipairs(info.lines) do
                if l.kind == "group" and l.text:find("not using the ledger", 1, true) then group = true end
            end
            H.ok(group, "the invite section with fake friends")
            checked.invites = true
        end
    end
    H.ok(checked.leaderboard and checked.goals and checked.invite and checked.invites, "every new picture checked")
    -- The fake bests view has records.
    ns.Data.EnableFake()
    local rows = ns.Bests.Rows(nil, ns.db.fake.bests, ns.L, { Duration = ns.Format.Duration, Number = ns.Format.Number }, env.date)
    local any = false
    for _, r in ipairs(rows) do if not r.section then any = true end end
    H.ok(any, "fake personal bests")
    -- Send on a fake friend never whispers.
    H.eq(ns.InviteDialog.Send({ id = "fake-inv-1", kind = "bnet", name = "Rowan", character = "Ashbel-Fakerealm", bnetAccountID = 5, fake = true }, "hi"), false)
    H.eq(whispers, 0, "no whisper to a made-up friend")
    ns.Data.DisableFake()
    H.ok(not ns.SessionGoals.Frame():IsShown() and not ns.InviteDialog.Frame():IsShown(), "windows closed afterwards")
    H.eq(ns.FriendsTab.state.weekly, true, "weekly panel put back as it was (shown, 1.14.0)")
    H.eq(ns.db.settings.opacity, 0.5, "the player's opacity is put back (shots are solid, 1.14.1)")
    H.eq(ns.db.settings.friendsCollapsed.x, true, "and their folded friends")
end)

H.test("/fl shots: no Screenshot function, one message and nothing changed", function()
    local env, ns = boot()
    env.Screenshot = nil
    Mock.slash(env, "shots")
    H.ok(Mock.chatContains(env, "no Screenshot function"))
    H.ok(not ns.Data.IsFake() and not ns.Screenshots.active)
end)

-- A stand-in for the game's menu: records what the drop-down was filled with.
local function fakeMenu(env)
    local rec = { items = {} }
    env.MenuUtil = { CreateContextMenu = function(owner, gen)
        rec.items = {}
        local root = {}
        function root:CreateTitle(t) rec.items[#rec.items + 1] = { kind = "title", text = t } end
        function root:CreateDivider() rec.items[#rec.items + 1] = { kind = "divider" } end
        function root:CreateRadio(t, isSel, set) rec.items[#rec.items + 1] = { kind = "radio", text = t, isSel = isSel, set = set } end
        gen(owner, root)
    end }
    return rec
end

local function find(rec, kind, text)
    for _, it in ipairs(rec.items) do
        if it.kind == kind and it.text:find(text, 1, true) then return it end
    end
end

H.test("layers: each kind of window has its own draw layer; windows come wholly to the front (D-162)", function()
    local env, ns = boot()
    local W = ns.Widgets
    ns.MainWindow.Open("me")
    H.eq(ns.MainWindow.frame:GetFrameStrata(), "HIGH")
    ns.Toast.Show("T", { "x" }, { kind = "you" })
    H.eq(ns.Toast.Pool()[1]:GetFrameStrata(), "FULLSCREEN", "notices above the ledger window, never mixed with it")
    local seen = {}
    for kind, strata in pairs(W.LAYERS) do
        H.ok(not seen[strata], "one layer per kind: " .. kind); seen[strata] = true
    end
    -- A window is made toplevel and raised when shown; the HUD is neither.
    local hooks, top, raised = {}, false, 0
    local fake = { SetFrameStrata = function(self, s) self.s = s end, SetToplevel = function(_, v) top = v end,
        HookScript = function(_, name, fn) hooks[name] = fn end, Raise = function() raised = raised + 1 end }
    W.Layer(fake, "popup")
    H.eq(fake.s, "DIALOG"); H.eq(top, true)
    hooks.OnShow(fake)
    H.eq(raised, 1)
    hooks, top = {}, false
    W.Layer(fake, "hud")
    H.eq(fake.s, "LOW"); H.eq(top, false); H.eq(hooks.OnShow, nil)
end)

H.test("a drop-down opened from a dialog is raised above it (the event form's You bring)", function()
    local env, ns = boot()
    local rec = fakeMenu(env)
    local strata
    local inner = env.MenuUtil.CreateContextMenu
    env.MenuUtil.CreateContextMenu = function(owner, gen)
        inner(owner, gen)
        return { SetFrameStrata = function(_, s) strata = s end }
    end
    local picked = "a"
    local parent = env.CreateFrame("Frame", nil, env.UIParent)
    local c = ns.Widgets.Choice(parent, 200, function() return { { id = "a", label = "First" }, { id = "b", label = "Second" } } end,
        function() return picked end, function(id) picked = id end)
    c:GetScript("OnClick")(c)
    H.eq(#rec.items, 2)
    H.eq(strata, "TOOLTIP")
    -- A menu without SetFrameStrata (or none returned) is left alone.
    env.MenuUtil.CreateContextMenu = function(owner, gen) inner(owner, gen) end
    c:GetScript("OnClick")(c)
    H.eq(#rec.items, 2)
end)

H.test("graphs: grouped drop-downs for the character and Compare; opens on the played character", function()
    local env, ns = boot()
    local rec = fakeMenu(env)
    ns.MainWindow.Open("graphs")
    local G = ns.GraphsTab
    H.ok(G.ui.charButton.text:GetText():find("(playing)", 1, true), "opens on the played character: " .. tostring(G.ui.charButton.text:GetText()))
    Mock.slash(env, "fake")
    ns.MainWindow.Select("graphs")
    -- Compare: off on top, then your characters, each Battle.net friend, other friends.
    G.ui.compareButton:GetScript("OnClick")(G.ui.compareButton)
    H.eq(rec.items[1].text, "Compare off")
    H.ok(rec.items[1].isSel(), "off is selected to start")
    local titles = {}
    for _, it in ipairs(rec.items) do if it.kind == "title" then titles[#titles + 1] = it.text end end
    H.eq(table.concat(titles, ","), "Your characters,Fennick,Marisol,Tobin,Other friends")
    H.ok(find(rec, "radio", "Lune (playing)"), "a friend's played character is marked")
    find(rec, "radio", "Grimwald").set()
    H.ok(G.ui.compareButton.text:GetText():find("Grimwald", 1, true), G.ui.compareButton.text:GetText())
    H.ok(G.menuStatus and G.menuStatus.ok, "menu status kept for /fl verify")
    -- The shown character's drop-down has the same groups, without Compare off.
    G.ui.charButton:GetScript("OnClick")(G.ui.charButton)
    H.ok(not find(rec, "radio", "Compare off"))
    find(rec, "radio", "Wren").set()
    H.ok(G.ui.charButton.text:GetText():find("Wren", 1, true), G.ui.charButton.text:GetText())
    noErrors(env)
end)

H.test("graphs (D-159): charts as joined tabs, a card with the chart's name, tiles and the compare legend", function()
    local env, ns = boot()
    Mock.slash(env, "fake")
    ns.MainWindow.Select("graphs")
    local G = ns.GraphsTab
    H.ok(G.ui.card:IsShown() and G.ui.tiles:IsShown(), "the card and its tiles")
    for _, chart in ipairs(ns.GraphModel.CHARTS) do
        G.ui.chartButtons[chart]:GetScript("OnClick")()
        H.eq(G.state.chart, chart)
        H.ok(G.ui.chartButtons[chart].selected, "the chart's tab is chosen")
        H.eq(G.ui.title:GetText(), ns.L["CHART_" .. chart:upper()])
        H.eq(G.ui.meta:GetText(), ns.L["CHART_" .. chart:upper() .. "_HINT"])
        H.ok(G.ui.tileFrames[1].label:GetText() ~= "", "tiles filled for " .. chart)
    end
    G.ui.chartButtons.timePerLevel:GetScript("OnClick")()
    H.eq(G.ui.tileFrames[3].label:GetText(), "FASTEST")
    -- The head's buttons fit beside the title at any width (Austin: the name ran out).
    for _, w in ipairs({ 700, 900, 1400 }) do
        local c, k = G.HeadWidths(w)
        H.ok(2 * ns.MeTab.PAD + G.TITLE_MIN_W + 10 + 56 + 8 + c + k <= w, "fits at " .. w)
    end
    H.eq(select(1, G.HeadWidths(1400)), G.CHAR_MAX_W, "capped when wide")
    -- Compare: the legend takes the hint's place; on a chart it cannot compare, it says so.
    local list = ns.Data.GraphableCharacters()
    local shown = G.ui.charButton.text:GetText()
    for _, e in ipairs(list) do if not shown:find(e.label, 1, true) then G.state.compare = e.key break end end
    G.Refresh()
    H.ok(G.ui.meta:GetText():find("Left bars", 1, true), G.ui.meta:GetText())
    G.ui.chartButtons.goldPerSession:GetScript("OnClick")()
    H.eq(G.ui.meta:GetText(), ns.L.COMPARE_NOT_THIS_CHART)
    noErrors(env)
end)

H.test("graphs: without the game's menu, Compare cycles as before", function()
    local env, ns = boot()
    env.MenuUtil = nil
    Mock.slash(env, "fake")
    ns.MainWindow.Select("graphs")
    local G = ns.GraphsTab
    G.state.compare = nil
    G.ui.compareButton:GetScript("OnClick")(G.ui.compareButton)
    H.ok(G.state.compare ~= nil, "cycled to a character")
    H.ok(ns.Compat.IsDisabled("graphs.menu"), "menu turned off once")
end)

H.test("Me tab marks the character being played", function()
    local env, ns = boot()
    ns.MainWindow.Open("me")
    local found = false
    for _, line in ipairs(ns.MeTab.ui.table.lines) do
        if line.kind == "row" and line.tag == "Playing" then found = true end
    end
    H.ok(found, "a Playing tag on my character (1.13.0)")
    local shownTag = false
    for _, w in pairs(ns.MeTab.ui.table.widgets) do
        if w:IsShown() and w.tag:IsShown() and w.tag.text:GetText() == "PLAYING" then shownTag = true end
    end
    H.ok(shownTag, "drawn as a boxed PLAYING tag")
end)

H.test("1.13.0 look: header status and buttons, joined ranges, tiles, section titles", function()
    local env, ns = boot()
    ns.MainWindow.Open("me")
    local Main = ns.MainWindow
    H.eq(Main.status:GetText(), "No ledger friends yet")
    ns.db.friends["bn:A#1"] = { kind = "bnet", name = "A", online = true, characters = {} }
    ns.db.friends["bn:B#2"] = { kind = "bnet", name = "B", characters = {} }
    ns.Sync.lastSyncAt = env.time() - 120
    Main.UpdateHeader()
    H.eq(Main.status:GetText(), "1 of 2 friends online, synced 2m ago")
    -- Settings is a header button: it opens Settings and goes back to the tab you were on.
    Main.Select("dungeons")
    Main.settingsButton:GetScript("OnClick")()
    H.eq(Main.current, "settings")
    H.ok(Main.settingsButton.selected, "drawn chosen")
    Main.settingsButton:GetScript("OnClick")()
    H.eq(Main.current, "dungeons", "back to Dungeons")
    -- Joined range buttons: one chosen at a time.
    Main.Select("me")
    local Me = ns.MeTab
    Me.ui.rangeButtons.week:GetScript("OnClick")()
    H.eq(Me.state.range, "week")
    H.ok(Me.ui.rangeButtons.week.selected and not Me.ui.rangeButtons.today.selected)
    -- Tiles over the table, and the table moved down under them.
    H.ok(Me.ui.tiles:IsShown(), "tiles shown")
    H.eq(Me.ui.tileFrames[1].label:GetText(), "LEVELS")
    H.eq(Me.ui.table.opts.top, Me.LIST_TILES_Y + Me.TILE_H + 10 - 6)
    H.ok(Me.ui.card:IsShown() and Me.ui.title:GetText() == "Your characters", "the card and its title")
    Me.state.mode = "chains"; Me.Refresh()
    H.ok(not Me.ui.tiles:IsShown(), "no tiles over Quest chains")
    H.ok(not Me.ui.card:IsShown(), "no card over Quest chains")
    Me.state.mode = "characters"; Me.Refresh()
    -- Sync in the header runs without error.
    Main.syncButton:GetScript("OnClick")()
end)

H.test("Dungeons tab: a list and a pane per view, a run's bosses, friends, character drop-down (D-140)", function()
    local env, ns = boot()
    Mock.slash(env, "fake")
    ns.MainWindow.Select("dungeons")
    local D = ns.DungeonsTab
    H.eq(D.state.view, "dungeons")
    -- 2.0.0 (D-159): rows on the left, a head with tiles on the right.
    local function shownRows()
        local out = {}
        for _, r in ipairs(D.ui.rows) do if r:IsShown() then out[#out + 1] = r end end
        return out
    end
    H.ok(#shownRows() > 1, "dungeons listed")
    H.ok(#D.ui.detail.lines > 6, "the chosen dungeon's pane")
    H.eq(D.ui.title:GetText(), D.state.dungeon)
    H.ok(D.ui.dTiles:IsShown() and not D.ui.rTiles:IsShown(), "the dungeon's five tiles")
    H.eq(D.ui.dTiles.frames[3].label:GetText(), "BEST")
    H.ok(D.state.dungeon ~= nil, "the first dungeon chosen")
    local function texts(t)
        local out = {}
        for _, l in ipairs(t.lines) do for _, sg in ipairs(l.segments or {}) do if sg.text then out[#out + 1] = sg.text end end end
        return table.concat(out, "|")
    end
    H.ok(texts(D.ui.detail):find(ns.L.DUNGEONS_FASTEST, 1, true), texts(D.ui.detail))
    -- The sort choice: over the list in By dungeon only; Name sorts A-Z.
    H.ok(D.ui.sortBar:IsShown(), "the sort bar")
    H.eq(D.ui.sortButton.text:GetText(), "Last run")
    D.state.sort = "name"
    D.Refresh()
    H.eq(D.ui.sortButton.text:GetText(), "Name")
    local names = {}
    for _, r in ipairs(shownRows()) do names[#names + 1] = r.id end
    for i = 2, #names do H.ok(names[i - 1]:lower() <= names[i]:lower(), "A-Z: " .. table.concat(names, ", ")) end
    D.state.sort = "last"
    D.Refresh()
    -- Runs: pick another run; its bosses show.
    D.ui.views.buttons.runs:GetScript("OnClick")()
    H.eq(D.state.view, "runs")
    local other
    for _, r in ipairs(shownRows()) do if r.id ~= D.state.run then other = r break end end
    H.ok(other, "another run to pick")
    other:GetScript("OnClick")(other)
    H.eq(D.state.run, other.id)
    other.runKey = other.id
    H.ok(D.ui.rTiles:IsShown() and not D.ui.dTiles:IsShown(), "the run's four tiles")
    H.ok(not D.ui.sortBar:IsShown(), "no sort bar over the runs")
    H.ok(texts(D.ui.detail):find(ns.L.DUNGEONS_BOSS_HEAD, 1, true), "the run's bosses: " .. texts(D.ui.detail))
    -- Friends: their totals in one table.
    D.ui.views.buttons.friends:GetScript("OnClick")()
    H.ok(D.ui.friends:IsShown() and not D.ui.split:IsShown(), "friends view")
    -- The dungeon timer's "Open the run".
    D.OpenRun(other.runKey)
    H.eq(D.state.view, "runs"); H.eq(D.state.run, other.runKey)
    H.ok(D.ui.summary:GetText():find("runs", 1, true), D.ui.summary:GetText())
    -- Without the game's menu the character button cycles through characters with runs.
    env.MenuUtil = nil
    D.ui.charButton:GetScript("OnClick")(D.ui.charButton)
    D.ui.sortButton:GetScript("OnClick")(D.ui.sortButton)
    H.eq(D.state.sort, "name", "the sort button cycles without the menu")
    H.ok(D.state.char ~= nil, "picked a character")
    for _, range in ipairs(ns.Days.RANGES) do
        D.state.range = range
        D.Refresh()
    end
    noErrors(env)
end)

H.test("Quest chains as a list and a pane: the chosen chain, its next step and every quest", function()
    local env, ns = boot()
    local st = env.__state
    st.noQuestLines = true
    st.questieLoaded = true
    st.level = 12
    st.areas = { [40] = "Westfall" }
    st.questieNPCs = { [234] = { name = "Gryan Stoutmantle", spawns = { [40] = { { 56, 47 } } } } }
    st.questie = {
        [53] = { next = 54, name = "Start Here", level = 10, req = 8, startedBy = { { 234 } } },
        [54] = { pre = 53, next = 60, name = "Middle", level = 12, req = 10, finishedBy = { { 234 } } },
        [60] = { pre = 54, name = "The End", level = 15, req = 13, startedBy = { { 234 } } },
    }
    st.completed = { [53] = true }
    ns.MainWindow.Open("me")
    local Me = ns.MeTab
    Me.state.mode = "chains"
    Me.Refresh()
    H.ok(Me.ui.chains:IsShown() and Me.ui.chainTabs:IsShown(), "list and pane shown")
    H.ok(not Me.ui.ranges:IsShown(), "no range buttons over the chains")
    H.eq(Me.ui.chainTabs.buttons.mine.text:GetText(), "In your log  1")
    -- The list: the chain is chosen by default, with its step and a progress bar.
    local list = Me.ui.chainList.lines
    H.eq(list[1].chainId, "m|q:53|54")
    H.ok(list[1].shade, "the chosen chain is shaded")
    local stepSeg
    for _, sg in ipairs(list[2].segments) do if sg.text == "step 2 of 3" then stepSeg = sg end end
    H.ok(stepSeg, "step 2 of 3 in the list")
    -- The pane: name, Step 2 of 3, Next (turn in Middle to Gryan), then every quest.
    local texts = {}
    for _, line in ipairs(Me.ui.chainDetail.lines) do
        for _, sg in ipairs(line.segments or {}) do if sg.text and sg.text ~= "" then texts[#texts + 1] = sg.text end end
    end
    local all = table.concat(texts, " | ")
    H.ok(all:find("Step 2 of 3", 1, true), all)
    H.ok(all:find("Finish \"Middle\" and turn it in: Gryan Stoutmantle, Westfall", 1, true), all)
    H.ok(all:find("Then \"The End\" from Gryan Stoutmantle", 1, true), all)
    H.ok(all:find("Start Here", 1, true) and all:find("The End", 1, true), "every quest listed")
    -- Friends are on: an empty list says so.
    Me.ui.chainTabs.buttons.friends:GetScript("OnClick")()
    H.eq(Me.state.chainList, "friends")
    H.ok(Me.ui.chainList.lines[#Me.ui.chainList.lines].text, "a note when no friend chain")
    Me.state.mode = "characters"; Me.Refresh()
    H.ok(not Me.ui.chains:IsShown(), "hidden again on the characters")
    noErrors(env)
end)
