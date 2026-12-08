-- Friends on this quest (2.0.0 Step 4, D-156): FriendsModel's pure part, then the
-- quest log box and the quest link tooltip through the mock game.
local H = ...
local Mock = dofile(H.ROOT .. "/tests/wowmock.lua")
local L = { QF_LINE = "Also on this: %s", QF_MORE = "%s +%d" }

local function friends()
    return {
        ["bn:Grim#1"] = { name = "Grimwald", online = true, playing = "Hamlet-Realm", characters = {
            ["Hamlet-Realm"] = { name = "Hamlet", faction = "Horde", logQuests = { 54, 99 } },
            ["Alt-Realm"] = { name = "Alt", faction = "Horde", logQuests = { 54 } },
            ["Ally-Realm"] = { name = "Ally", faction = "Alliance", logQuests = { 54 } },
        } },
        ["bn:Ann#1"] = { name = "Ann", online = false, characters = {
            ["Ann-Realm"] = { name = "Ann", faction = "Horde", logQuests = { 54 } },
            ["Old-Realm"] = { name = "Old", logQuests = { 54 } }, -- no faction saved: kept
        } },
        ["bn:Blk#1"] = { name = "Blocked", tag = "Blk#1", characters = {
            ["Bad-Realm"] = { name = "Bad", faction = "Horde", logQuests = { 54 } },
        } },
    }
end

H.test("quest friends: my faction only, playing first, blocked left out", function()
    local FM = H.pureNamespace().FriendsModel
    local list = FM.OnQuestHere(friends(), { ["Blk#1"] = true }, 54, "Horde")
    local names = {}
    for i, w in ipairs(list) do names[i] = FM.QuestFriendName(w) end
    H.eq(table.concat(names, ", "), "Hamlet (Grimwald), Ann, Old (Ann), Alt (Grimwald)", "playing first, then by friend")
    H.eq(list[1].playing, true, "the character Grimwald is on now")
    H.eq(list[2].playing, nil)
    H.eq(#FM.OnQuestHere(friends(), {}, 54, "Alliance"), 2, "Ally, and Old (faction unknown)")
    H.eq(#FM.OnQuestHere(friends(), {}, 77, "Horde"), 0)
end)

H.test("quest friends: the tooltip line", function()
    local FM = H.pureNamespace().FriendsModel
    local list = FM.OnQuestHere(friends(), { ["Blk#1"] = true }, 54, "Horde")
    H.eq(FM.QuestFriendsLine(list, L, 3), "Also on this: Hamlet (Grimwald), Ann, Old (Ann) +1")
    H.eq(FM.QuestFriendsLine({ list[1] }, L, 3), "Also on this: Hamlet (Grimwald)")
    H.eq(FM.QuestFriendsLine({}, L, 3), nil)
end)

local function bootWithLog()
    local env = Mock.new({ interface = 120105, tocFlavor = "Retail" })
    env.CreateFrame("Frame", "QuestLogFrame")
    env.QuestLogFrame:Show()
    env.__state.questLog = { { 54, "Report to Goldshire" }, { 77, "Lost Necklace" } }
    local selected = 2 -- the first quest (line 1 is the zone header)
    env.GetQuestLogSelection = function() return selected end
    local ns = Mock.loadToc(H, env, "FellowshipLedger_Mainline.toc")
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.fire(env, "PLAYER_ENTERING_WORLD", true, false)
    Mock.runTimers(env)
    ns.Store.char.faction = "Horde"
    for k, v in pairs(friends()) do ns.db.friends[k] = v end
    return env, ns, function(i) selected = i end
end

local function tick(ns, host)
    local w = ns.QuestFriends.watches[host or "QuestLogFrame"]
    local fn = w:GetScript("OnUpdate")
    H.ok(fn, "the box still updates: " .. tostring(ns.QuestFriends.lastError))
    if fn then fn(w, 1) end
end

H.test("quest friends: the box beside the quest log follows the selected quest", function()
    local env, ns, select = bootWithLog()
    local QF = ns.QuestFriends
    H.eq(table.concat(QF.hosts, ","), "QuestLogFrame", "no world map quest log and no Zonebound here")
    tick(ns)
    H.eq(QF.selectBy, "selection", "this client has no GetSelectedQuest")
    H.ok(QF.box:IsShown(), "shown for a quest friends also have")
    H.ok(QF.box.rows[1].text:GetText():find("Hamlet (Grimwald)", 1, true), "playing first, in green")
    H.ok(QF.box.rows[1].text:GetText():find("|cff", 1, true))
    H.eq(QF.box.rows[1].entry.friendId, "bn:Grim#1", "a click opens Grimwald's menu")
    local where = QF.Describe()
    H.ok(where:find("QuestLogFrame open", 1, true), where)
    H.ok(where:find("owner QuestLogFrame", 1, true), where)
    H.ok(where:find("last filled with 5 names", 1, true), where)
    local list = QF.Here(54)
    H.eq(#list, 5, "Hamlet, Alt, Ann, Old and the blocked friend's Bad (no blocklist here)")
    ns.db.blocklist["Blk#1"] = true
    H.eq(#QF.Here(54), 4)
    select(3) -- Lost Necklace: nobody
    tick(ns)
    H.ok(not QF.box:IsShown(), "hidden for a quest nobody else has")
    H.eq(#QF.Here(QF.SelectedQuest()), 0)
    -- Retail's GetSelectedQuest wins when there is one.
    env.C_QuestLog.GetSelectedQuest = function() return 54 end
    H.eq(QF.SelectedQuest(), 54); H.eq(QF.selectBy, "selected")
    -- Switched off: nothing.
    ns.db.settings.questFriends = false
    H.eq(#QF.Here(54), 0)
    H.ok(not Mock.chatContains(env, "attempt to"))
end)

H.test("quest friends: a quest link's tooltip gets the line once", function()
    local env, ns = bootWithLog()
    ns.db.blocklist["Blk#1"] = true
    local tip, lines = env.GameTooltip, {}
    tip.GetName = function() return "GameTooltip" end
    tip.NumLines = function() return #lines end
    tip.AddLine = function(_, text)
        lines[#lines + 1] = text
        env["GameTooltipTextLeft" .. #lines] = { GetText = function() return text end }
    end
    H.ok(#ns.QuestFriends.tooltipHooks >= 1)
    tip:SetHyperlink("quest:54:12")
    H.eq(lines[1], "Also on this: Hamlet (Grimwald), Ann, Old (Ann) +1")
    H.eq(ns.QuestFriends.lastTooltip.via, "hyperlink")
    ns.QuestFriends.AddToTooltip(tip, 54, "processor", false)
    H.eq(#lines, 1, "never twice (the processor and the hook can both see one tooltip)")
    tip:SetHyperlink("item:1234")
    H.eq(#lines, 1, "only quest links")
    H.eq(ns.QuestFriends.lastLink.kind, "item", "the last link kind is kept for /fl verify")
end)

H.test("quest friends: quest links, Questie's too, and a link clicked in chat (ItemRefTooltip)", function()
    local env, ns = bootWithLog()
    ns.db.blocklist["Blk#1"] = true
    local QF = ns.QuestFriends
    H.eq(QF.LinkQuest("quest:54:12"), 54)
    H.eq(QF.LinkQuest("|cffffff00|Hquest:54:12|h[Bounty]|h|r"), 54)
    H.eq(QF.LinkQuest("questie:54:Player-1-0001"), 54)
    local id, kind = QF.LinkQuest("item:1234:0")
    H.eq(id, nil); H.eq(kind, "item")
    H.eq(QF.LinkQuest("nonsense"), nil)
    -- ItemRefTooltip (a link clicked in chat) is hooked too.
    local ref, lines = env.ItemRefTooltip, {}
    do
        ref.GetName = function() return "ItemRefTooltip" end
        ref.NumLines = function() return #lines end
        ref.AddLine = function(_, text)
            lines[#lines + 1] = text
            env["ItemRefTooltipTextLeft" .. #lines] = { GetText = function() return text end }
        end
        local found = false
        for _, h in ipairs(QF.tooltipHooks) do if h == "itemref" then found = true end end
        H.ok(found, "itemref hook in")
        ref:SetHyperlink("questie:54:Player-1-0001")
        H.eq(lines[1], "Also on this: Hamlet (Grimwald), Ann, Old (Ann) +1")
        H.eq(QF.lastTooltip.via, "itemref")
        -- A click shown some other way (an addon's own tooltip): SetItemRef still sees it.
        lines = {}
        env.SetItemRef("questie:54:Player-1-0001", "[Bounty]", "LeftButton")
        H.eq(QF.lastLink.via, "click")
        Mock.runTimers(env)
        H.eq(lines[1], "Also on this: Hamlet (Grimwald), Ann, Old (Ann) +1")
        H.eq(QF.lastTooltip.via, "click")
        env.SetItemRef("item:12:0", "[Thing]", "LeftButton")
        H.eq(QF.lastLink.kind, "item")
    end
end)

H.test("quest friends: a client without the quest log lookups or frames shows nothing, no error", function()
    local env = Mock.new({ interface = 120105, tocFlavor = "Retail" })
    local ns = Mock.loadToc(H, env, "FellowshipLedger_Mainline.toc")
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.fire(env, "PLAYER_ENTERING_WORLD", true, false)
    Mock.runTimers(env)
    H.eq(#ns.QuestFriends.hosts, 0, "no quest log frame: no box")
    H.eq(ns.QuestFriends.box, nil)
    H.eq(ns.QuestFriends.SelectedQuest(), nil)
    H.ok(not Mock.chatContains(env, "friends on quests"), "no startup warning")
end)

H.test("quest friends: beside Zonebound's quest log when it offers ZoneboundAPI, and only then", function()
    local env, ns = bootWithLog()
    local QF = ns.QuestFriends
    -- Zonebound loads (its window is built at its login): picked up, the game's log stays watched.
    local zbFrame = env.CreateFrame("Frame", "ZoneboundQuestLog")
    zbFrame:Show()
    local shown = 54
    env.ZoneboundAPI = { version = 1, GetLogFrame = function() return zbFrame end,
        GetSelectedQuest = function() return shown end }
    QF.Attach()
    H.eq(table.concat(QF.hosts, ","), "QuestLogFrame,Zonebound")
    tick(ns, "Zonebound")
    H.eq(QF.selectBy, "Zonebound", "Zonebound's selection, not the game's")
    H.ok(QF.box:IsShown()); H.eq(QF.box.owner, "Zonebound")
    shown = nil -- Zonebound closed
    tick(ns, "Zonebound")
    H.ok(not QF.box:IsShown())
    -- Closing Zonebound's window hides a box that was beside it.
    shown = 54
    tick(ns, "Zonebound")
    QF.watches.Zonebound:GetScript("OnHide")()
    H.ok(not QF.box:IsShown())
    -- A broken API: that host stops, nothing else does, no error in chat.
    env.ZoneboundAPI.GetSelectedQuest = function() error("boom") end
    tick(ns, "Zonebound")
    H.ok(not QF.box:IsShown())
    tick(ns, "QuestLogFrame")
    H.ok(QF.box:IsShown(), "the game's quest log still works")
    H.ok(not Mock.chatContains(env, "attempt to"))
end)

H.test("quest friends: an API that is not Zonebound's shape is ignored", function()
    local env, ns = bootWithLog()
    env.ZoneboundAPI = { version = 1 } -- no functions
    ns.QuestFriends.Attach()
    H.eq(table.concat(ns.QuestFriends.hosts, ","), "QuestLogFrame")
end)
