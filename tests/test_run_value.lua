-- Mob XP and loot value of a dungeon run (2.3.0, D-168): counted while inside, kept on
-- the run, shared with friends under Dungeons, shown on the timer and the Dungeons tab.
local H = ...
local Mock = dofile(H.ROOT .. "/tests/wowmock.lua")

local RETAIL = { interface = 120105, tocFlavor = "Retail" }
local DEADMINES = { "The Deadmines", "party", 1, "Normal", 5, 0, false, 36 }
local ELWYNN = { "Elwynn Forest", "none", 0, "", 5, 0, false, 0 }

H.test("run value: new runs keep Mobs XP and loot value, older runs are left alone", function()
    local Run = H.pureNamespace().DungeonRun
    local run = Run.New(1000, "The Deadmines", 36, 1, {})
    H.eq(run.xp, 0); H.eq(run.loot, 0)
    H.ok(Run.Add(run, "xp", 120)); H.ok(Run.Add(run, "loot", 4852))
    H.eq(run.xp, 120); H.eq(run.loot, 4852)
    H.ok(Run.Add(run, "xp", -20), "XP moved to another source a moment later")
    H.eq(run.xp, 100)
    Run.Add(run, "xp", -500)
    H.eq(run.xp, 0, "never below 0")
    H.ok(not Run.Add(run, "gold", 5), "only xp and loot")
    H.ok(not Run.Add(run, "xp", 0/0), "not a number")
    run.outside = 1100
    H.ok(not Run.Add(run, "loot", 99), "nothing while outside")
    H.eq(run.loot, 4852)
    local old = { name = "The Deadmines", entered = 500, bosses = {} } -- begun before 2.3.0
    H.ok(not Run.Add(old, "xp", 50))
    H.eq(old.xp, nil, "no part of a run is shown")
end)

H.test("run value: joined split runs add up their Mobs XP and loot value", function()
    local ns = H.pureNamespace()
    local a = { name = "The Deadmines", instanceID = 36, entered = 1000, duration = 600, left = 1600, deaths = 0,
        bosses = { { id = 1, name = "Rhahk'Zor", at = 1300 } }, xp = 1500, loot = 3000 }
    local b = { name = "The Deadmines", instanceID = 36, entered = 1700, duration = 600, left = 2300, deaths = 1,
        bosses = { { id = 5, name = "Sneed", at = 2000 } }, xp = 900, loot = 250 }
    local char = { dungeons = { a, b } }
    H.eq(ns.DungeonRepair.MergeSplits(char, os.date), 1)
    H.eq(#char.dungeons, 1)
    H.eq(char.dungeons[1].xp, 2400); H.eq(char.dungeons[1].loot, 3250)
end)

H.test("run value: shared with friends under Dungeons, empty for older runs (D-168)", function()
    local ns = H.pureNamespace()
    local C = ns.Codec
    local char = { class = "MAGE", level = 20, days = {}, dungeons = {
        { name = "The Deadmines", entered = 1000, duration = 1500, completed = true, completedAt = 2400, deaths = 0,
            bosses = {}, party = {}, xp = 6378, loot = 4852 },
        { name = "Wailing Caverns", entered = 5000, duration = 1200, deaths = 0, bosses = {}, party = {} } } }
    local body = C.EncodeData("Me-R", char, { dungeons = true }, nil)
    local runs = C.DecodeData(body).runs
    H.eq(#runs, 2)
    H.eq(runs[1].xp, 6378); H.eq(runs[1].loot, 4852)
    H.eq(runs[2].xp, nil, "a run begun before 2.3.0 sends nothing"); H.eq(runs[2].loot, nil)
    -- A relayed or caught-up copy keeps them.
    local own = ns.Relay.AsOwn({ runs = runs })
    H.eq(own.dungeons[1].xp, 6378); H.eq(own.dungeons[1].loot, 4852)
    -- Not shared: no run at all.
    local hidden = C.DecodeData(C.EncodeData("Me-R", char, { dungeons = false }, nil))
    H.eq(hidden.runs, nil)
    -- An older reader stops at field 16: the two new fields come last.
    local u = body:match("u,1000,[^~\n]*")
    H.ok(u ~= nil, "the run record")
    local f = {}
    for piece in (u .. ","):gmatch("(.-),") do f[#f + 1] = piece end
    H.eq(f[17], "6378"); H.eq(f[18], "4852"); H.eq(#f, 18)
end)

H.test("run value: the Runs list, the run page and a friend's run show them", function()
    local ns = H.pureNamespace()
    local L = ns.L
    local DM = ns.DungeonsModel
    local run = { name = "The Deadmines", entered = 1000, duration = 1800, completed = true, completedAt = 2800,
        started = 1000, deaths = 0, bosses = {}, party = {}, xp = 6378, loot = 4852 }
    local v = DM.Value(run, 1800)
    H.eq(v.xp, "6,378"); H.eq(v.loot, "48s 52c"); H.eq(v.perHour, 12756)
    H.eq(DM.Value({ entered = 1 }), nil, "nothing kept")
    local e = { charKey = "Me-R", char = { name = "Me" }, run = run }
    local row = DM.RunRow(e, L, { dateFn = os.date, now = 3000 })
    H.ok(row.lines[2]:find("6,378 XP", 1, true), row.lines[2])
    H.ok(row.lines[2]:find("48.5s", 1, true), row.lines[2])
    local text = {}
    for _, line in ipairs(DM.RunDetailLines(e, { L = L, dateFn = os.date, now = 3000, noHead = true })) do
        for _, s in ipairs(line.segments or {}) do if s.text then text[#text + 1] = s.text end end
    end
    local all = table.concat(text, "|")
    H.ok(all:find(L.DUNGEONS_T_XP, 1, true) and all:find("6,378", 1, true) and all:find("48s 52c", 1, true), all)
    -- An old run: no Mobs XP line on its page.
    local oldE = { charKey = "Me-R", char = { name = "Me" }, run = { name = "The Deadmines", entered = 1000, duration = 600, deaths = 0, bosses = {}, party = {} } }
    for _, line in ipairs(DM.RunDetailLines(oldE, { L = L, dateFn = os.date, now = 3000, noHead = true })) do
        for _, s in ipairs(line.segments or {}) do H.ok(s.text ~= L.DUNGEONS_T_XP, "no Mobs XP for an old run") end
    end
    -- A friend's run: hover shows them.
    local lines = ns.StatsModel.FriendDungeons({}, { { name = "The Deadmines", entered = 1000, duration = 1800, kills = 3,
        completed = true, xp = 6378, loot = 4852 } }, { dungeons = true }, L, os.date, "2.3.0", nil)
    local tipped
    for _, line in ipairs(lines) do
        if line.tooltip then
            local _, tip = line.tooltip()
            tipped = table.concat(tip, "|")
        end
    end
    H.ok(tipped and tipped:find("Mobs XP: 6,378", 1, true) and tipped:find("Loot value: 48s 52c", 1, true), tipped)
end)

local function boot()
    local env = Mock.new(RETAIL)
    local ns = Mock.loadToc(H, env, "FellowshipLedger_Mainline.toc")
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.fire(env, "PLAYER_ENTERING_WORLD", true, false)
    Mock.runTimers(env)
    return env, ns
end

local function go(env, where)
    env.__state.instance = where
    Mock.fire(env, "ZONE_CHANGED_NEW_AREA")
end

H.test("run value in the game: kill XP, looted coins and items add up inside the run only", function()
    local env, ns = boot()
    local st = env.__state
    local prices = { [2589] = 13, [100] = 250 }
    local bags = {}
    env.C_Item = {
        GetItemCount = function(id) return bags[id] or 0 end,
        GetItemInfo = function(link)
            local id = tonumber(tostring(link):match("item:(%d+)"))
            return "x", link, 1, 10, 1, "", "", 20, "", 0, prices[id]
        end,
    }
    st.ejInstance = 63
    st.ejBosses = { { name = "Rhahk'Zor", id = 1 }, { name = "Sneed", id = 5 }, { name = "Captain Cookie", id = 9 } }
    go(env, DEADMINES)
    local run = ns.Store.char.currentRun
    H.eq(run.xp, 0); H.eq(run.loot, 0)
    -- A kill, then the XP bar moves: Mobs XP.
    Mock.fire(env, "PARTY_KILL", "Player-1", "Creature-1")
    st.xp = (st.xp or 0) + 120
    Mock.fire(env, "PLAYER_XP_UPDATE", "player")
    H.eq(run.xp, 120, "kill XP")
    -- A quest turned in inside: not Mobs XP.
    Mock.advance(env, 10)
    Mock.fire(env, "QUEST_TURNED_IN", 42, 300, 0)
    st.xp = st.xp + 300
    Mock.fire(env, "PLAYER_XP_UPDATE", "player")
    H.eq(run.xp, 120, "quest XP is not from mobs")
    -- Coins from the loot window.
    Mock.advance(env, 10)
    Mock.fire(env, "LOOT_OPENED", true, false)
    st.money = (st.money or 0) + 52
    Mock.fire(env, "PLAYER_MONEY")
    H.eq(run.loot, 52, "looted coins")
    -- Items that reach the bags: vendor price times the number taken, any quality.
    st.loot = {
        { name = "Linen Cloth", quality = 1, quantity = 3, link = "|Hitem:2589|h[Linen Cloth]|h" },
        { name = "Gnoll Hide Belt", quality = 2, link = "|Hitem:100|h[Gnoll Hide Belt]|h" },
    }
    Mock.fire(env, "LOOT_OPENED", true, false)
    Mock.fire(env, "LOOT_SLOT_CLEARED", 1)
    Mock.fire(env, "LOOT_SLOT_CLEARED", 2)
    bags[2589], bags[100] = 3, 1
    Mock.advance(env, 5)
    Mock.fire(env, "LOOT_CLOSED")
    H.eq(run.loot, 52 + 3 * 13 + 250)
    H.eq(#ns.Store.char.items, 1, "notable loot still keeps only green and better")
    -- Spending money inside is not loot.
    Mock.fire(env, "MERCHANT_SHOW")
    st.money = st.money - 1000
    Mock.fire(env, "PLAYER_MONEY")
    Mock.fire(env, "MERCHANT_CLOSED")
    H.eq(run.loot, 341)
    -- The timer shows them.
    Mock.advance(env, 2)
    local f = ns.DungeonTimer.Frame()
    H.eq(f.value.xp:GetText(), "120"); H.eq(f.value.loot:GetText(), "3s 41c")
    -- Outside: nothing more is added to the run.
    go(env, ELWYNN)
    H.ok(run.outside ~= nil)
    Mock.fire(env, "PARTY_KILL", "Player-1", "Creature-2")
    st.xp = st.xp + 80
    Mock.fire(env, "PLAYER_XP_UPDATE", "player")
    H.eq(run.xp, 120, "not while outside")
end)

-- D-170: in a group, your share of coins someone else looted, and items you won on a roll.
local function groupRun()
    local env, ns = boot()
    local st = env.__state
    local prices = { [2589] = 13, [100] = 250, [200] = 1000 }
    local bags = {}
    env.C_Item = {
        GetItemCount = function(id) return bags[id] or 0 end,
        GetItemInfo = function(link)
            local id = tonumber(tostring(link):match("item:(%d+)"))
            return "x", link, 1, 10, 1, "", "", 20, "", 0, prices[id]
        end,
    }
    local rollItems = {}
    env.GetLootRollItemLink = function(id) return rollItems[id] and rollItems[id].link end
    env.GetLootRollItemInfo = function(id)
        local r = rollItems[id]
        if r then return 1, r.name, r.count or 1, r.quality end
    end
    env.IsInGroup = function() return true end
    st.money = st.money or 0
    go(env, DEADMINES)
    return env, ns, st, bags, rollItems, ns.Store.char.currentRun
end

H.test("run value in a group: your share of coins counts; vendor, mail, trade and quest money do not", function()
    local env, ns, st, _, _, run = groupRun()
    H.eq(run.loot, 0)
    -- Someone else loots a mob: your share arrives with no loot window open.
    st.money = st.money + 37
    Mock.fire(env, "PLAYER_MONEY")
    H.eq(run.loot, 37, "share of coins")
    for _, w in ipairs({ { "MERCHANT_SHOW", "MERCHANT_CLOSED" }, { "MAIL_SHOW", "MAIL_CLOSED" },
        { "TRADE_SHOW", "TRADE_CLOSED" }, { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" } }) do
        Mock.fire(env, w[1])
        st.money = st.money + 500
        Mock.fire(env, "PLAYER_MONEY")
        Mock.fire(env, w[2])
    end
    H.eq(run.loot, 37, "vendor, mail, trade, auction")
    -- Spending is never loot.
    st.money = st.money - 30
    Mock.fire(env, "PLAYER_MONEY")
    H.eq(run.loot, 37, "spending")
    -- A quest reward, the turn-in seen first, then the money.
    Mock.advance(env, 20)
    Mock.fire(env, "QUEST_TURNED_IN", 7, 0, 400)
    st.money = st.money + 400
    Mock.fire(env, "PLAYER_MONEY")
    H.eq(run.loot, 37, "quest money, turn-in first")
    -- The money first, then the turn-in: taken back out.
    Mock.advance(env, 20)
    st.money = st.money + 250
    Mock.fire(env, "PLAYER_MONEY")
    H.eq(run.loot, 287)
    Mock.fire(env, "QUEST_TURNED_IN", 8, 0, 250)
    H.eq(run.loot, 37, "quest money, money first")
    -- The Gold tab still splits by source as before.
    H.eq(ns.Store.session.counts.money_other, 37 + 500 - 30, "share, trade and spending, as before")
end)

H.test("run value in a group: an item won on a roll counts once; a lost roll and others' loot do not", function()
    local env, ns, st, bags, rollItems, run = groupRun()
    -- Two items go up for a roll; the loot window shows them locked.
    rollItems[1] = { link = "|Hitem:200|h[Blade]|h", name = "Blade", quality = 2 }
    rollItems[2] = { link = "|Hitem:100|h[Belt]|h", name = "Belt", quality = 2 }
    Mock.fire(env, "START_LOOT_ROLL", 1, 60)
    Mock.fire(env, "START_LOOT_ROLL", 2, 60)
    st.loot = {
        { name = "Blade", quality = 2, link = rollItems[1].link, locked = true },
        { name = "Belt", quality = 2, link = rollItems[2].link, locked = true },
        { name = "Linen Cloth", quality = 1, quantity = 2, link = "|Hitem:2589|h[Linen Cloth]|h" },
    }
    Mock.fire(env, "LOOT_OPENED", false, false)
    Mock.fire(env, "LOOT_SLOT_CLEARED", 3)
    bags[2589] = 2
    Mock.advance(env, 5)
    H.eq(run.loot, 26, "the cloth from your own window")
    -- You win the Blade: it lands in your bags and its loot slot clears.
    bags[200] = 1
    Mock.fire(env, "LOOT_SLOT_CLEARED", 1)
    Mock.fire(env, "BAG_UPDATE_DELAYED")
    Mock.advance(env, 5)
    Mock.fire(env, "BAG_UPDATE_DELAYED")
    H.eq(run.loot, 1026, "won roll counted once")
    -- Someone else wins the Belt.
    Mock.fire(env, "LOOT_SLOT_CLEARED", 2)
    Mock.fire(env, "BAG_UPDATE_DELAYED")
    Mock.fire(env, "LOOT_CLOSED")
    H.eq(run.loot, 1026, "lost roll")
    local names = {}
    for _, it in ipairs(ns.Store.char.items) do names[#names + 1] = it.name end
    H.eq(table.concat(names, ","), "Blade", "a won green is kept as notable loot")
    -- A Belt you loot yourself later, while the roll is still watched: counted once, by the window.
    st.loot = { { name = "Belt", quality = 2, link = rollItems[2].link } }
    Mock.fire(env, "LOOT_OPENED", false, false)
    Mock.fire(env, "LOOT_SLOT_CLEARED", 1)
    bags[100] = 1
    Mock.advance(env, 5)
    Mock.fire(env, "BAG_UPDATE_DELAYED")
    H.eq(run.loot, 1276, "not counted again by the roll")
    -- After ROLL_KEEP the roll is forgotten.
    Mock.advance(env, ns.Trackers.byId.items.ROLL_KEEP + 1)
    Mock.fire(env, "BAG_UPDATE_DELAYED")
    H.eq(#ns.Trackers.byId.items.Rolls(), 0)
end)
