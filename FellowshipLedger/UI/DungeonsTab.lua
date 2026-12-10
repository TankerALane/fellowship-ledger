-- UI/DungeonsTab.lua
-- Dungeons tab (D-094; redrawn in 1.14.0, D-140): three views as joined tabs, By
-- dungeon, Runs and Friends, with the range buttons and a character drop-down. By
-- dungeon and Runs are a list on the left and the chosen one on the right (like Quest
-- chains); Friends is the friends' totals. The lines come from UI/DungeonsModel.lua.

local _, ns = ...
local L = ns.L
local W = ns.Widgets
local DM = ns.DungeonsModel

local DungeonsTab = {}
ns.DungeonsTab = DungeonsTab

-- expanded: kept for /fl shots (an opened run there is the chosen run now).
local state = { range = "all", char = nil, view = "dungeons", sort = "last", dungeon = nil, run = nil, expanded = {} }
local ui = {}
DungeonsTab.state, DungeonsTab.ui = state, ui -- for tests
DungeonsTab.LIST_W = 320
DungeonsTab.SUMMARY_MIN_W = 900
local RANGE_LABEL = { today = "RANGE_TODAY", week = "RANGE_WEEK", month = "RANGE_MONTH", all = "RANGE_ALL" }

local function charLabel(key)
    local c = key and ns.Data.Characters()[key]
    if not c then return L.DUNGEONS_ALL_CHARS end
    local text = c.display or c.name or key
    if key == ns.Store.key and not ns.Data.IsFake() then text = text .. " " .. L.FRIEND_PLAYING end
    return text
end

-- My characters that have runs, A-Z.
local function charsWithRuns()
    local keys = {}
    for key, c in pairs(ns.Data.Characters()) do
        if #(c.dungeons or {}) > 0 or (c.currentRun and not c.currentRun.pending) then keys[#keys + 1] = key end
    end
    table.sort(keys, function(a, b) return charLabel(a):lower() < charLabel(b):lower() end)
    return keys
end

local function pick(key)
    state.char = key
    DungeonsTab.Refresh()
end

-- The game's menu (verified on Forever and retail via x:graphs.menu); without it
-- the button cycles All -> each character -> All.
function DungeonsTab.OpenCharMenu(owner)
    local keys = charsWithRuns()
    if not ns.Compat.IsDisabled("graphs.menu") then
        local ok = ns.Compat.Call("graphs.menu", "MenuUtil.CreateContextMenu", owner, function(_, root)
            local fine, err = pcall(function()
                root:CreateRadio(L.DUNGEONS_ALL_CHARS, function() return state.char == nil end, function() pick(nil) end)
                root:CreateDivider()
                for _, key in ipairs(keys) do
                    root:CreateRadio(charLabel(key), function() return state.char == key end, function() pick(key) end)
                end
            end)
            if not fine then ns.Compat.Disable("graphs.menu", "menu could not be filled: " .. tostring(err)) end
        end)
        if ok and not ns.Compat.IsDisabled("graphs.menu") then return end
    end
    local i = 0
    for j, key in ipairs(keys) do if key == state.char then i = j end end
    pick(keys[i + 1])
end

local function nameOf(text, class) return W.ClassName(text, class) end
local function isBlocked(f, key) return ns.FriendsModel.IsBlocked(ns.db.blocklist, f, key) end

-- My runs in the range (and for the chosen character), newest first.
function DungeonsTab.Runs()
    local today = ns.Store.Today()
    return DM.Runs(ns.Data.Characters(), state.char, ns.Days.RangeStart(state.range, today, time, date), date, time())
end

-- Every run as a Leaderboard entry, built fresh each time (joining runs changes them).
local function entries()
    local fake = ns.Data.IsFake()
    local chars = fake and ns.Data.Characters() or ns.db.characters
    local friends = fake and ns.Data.Friends() or ns.db.friends
    local ok, list = pcall(ns.Leaderboard.Entries, chars, friends, isBlocked, function(_, c) return c.display or c.name end)
    return ok and list or {}
end

-- The Leaderboard's boards (at level), by dungeon.
local function boards()
    local okB, board = pcall(ns.Leaderboard.Build, entries(), true)
    local by = {}
    for _, d in ipairs(okB and board or {}) do by[d.dungeon] = d end
    return by
end

-- Open one of my runs on Runs (the dungeon timer's "Open the run", a recent run).
-- key: "charKey|entered", or just the entered time of a run of the character played.
function DungeonsTab.OpenRun(key)
    if type(key) == "number" then key = tostring(ns.Store.key) .. "|" .. tostring(key) end
    state.view, state.run, state.range, state.char = "runs", key, "all", nil
    ns.MainWindow.Open("dungeons")
    DungeonsTab.Refresh()
end

-- By dungeon's sort choice (2.0.0): the game's menu, else the button cycles them.
local SORT_LABEL = { last = "DUNGEONS_SORT_LAST", name = "DUNGEONS_SORT_NAME", runs = "DUNGEONS_SORT_RUNS",
    best = "DUNGEONS_SORT_BEST" }
local function pickSort(id)
    state.sort = id
    DungeonsTab.Refresh()
end

function DungeonsTab.OpenSortMenu(owner)
    if not ns.Compat.IsDisabled("graphs.menu") then
        local ok = ns.Compat.Call("graphs.menu", "MenuUtil.CreateContextMenu", owner, function(_, root)
            local fine, err = pcall(function()
                for _, id in ipairs(DM.SORTS) do
                    root:CreateRadio(L[SORT_LABEL[id]], function() return state.sort == id end, function() pickSort(id) end)
                end
            end)
            if not fine then ns.Compat.Disable("graphs.menu", "menu could not be filled: " .. tostring(err)) end
        end)
        if ok and not ns.Compat.IsDisabled("graphs.menu") then return end
    end
    local i = 0
    for j, id in ipairs(DM.SORTS) do if id == state.sort then i = j end end
    pickSort(DM.SORTS[i % #DM.SORTS + 1])
end

local function selectView(id)
    state.view = id
    DungeonsTab.Refresh()
end

-- 2.0.0 (D-159): the list as rows like the Leaderboard's; the pane a title, a grey line,
-- a state word, tiles, then the table.
DungeonsTab.ROW_H = 58
DungeonsTab.TABLE_Y = 116
DungeonsTab.SORT_H = 28

local function fillList(items, selected, rowOf)
    local step = DungeonsTab.ROW_H + 6
    for i, item in ipairs(items) do
        local r = ui.rows[i] or W.ListRow(ui.list, DungeonsTab.ROW_H, 2, function(id)
            if state.view == "runs" then state.run = id else state.dungeon = id end
            DungeonsTab.Refresh()
        end)
        ui.rows[i] = r
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -(i - 1) * step)
        r:SetPoint("RIGHT", ui.list, "RIGHT", -4, 0)
        local data = rowOf(item)
        r:Fill(data, data.id == selected)
        r:Show()
    end
    for i = #items + 1, #ui.rows do ui.rows[i]:Hide() end
    ui.list:SetHeight(math.max(10, #items * step))
    ui.listEmpty:SetShown(#items == 0)
end

-- The pane's head: title, grey line, state word and the tiles (dungeon: 5, run: 4).
local function fillHead(head)
    ui.title:SetShown(head ~= nil)
    ui.meta:SetShown(head ~= nil)
    ui.state:SetShown(head ~= nil)
    local useRun = state.view == "runs"
    ui.dTiles:SetShown(head ~= nil and not useRun)
    ui.rTiles:SetShown(head ~= nil and useRun)
    ui.tableFrame:ClearAllPoints()
    ui.tableFrame:SetPoint("TOPLEFT", 6, head and -DungeonsTab.TABLE_Y or -8)
    ui.tableFrame:SetPoint("BOTTOMRIGHT", -6, 6)
    if not head then return end
    ui.title:SetText(head.title)
    ui.meta:SetText(head.note and (head.meta .. "  |  " .. head.note) or head.meta)
    ui.state:SetText(head.status or "")
    W.SetTextRole(ui.state, head.statusRole or "section")
    local tiles = {}
    for i, t in ipairs(head.tiles) do tiles[i] = { label = t.label, text = t.value, sub = t.sub, role = t.role } end
    local row = useRun and ui.rTiles or ui.dTiles
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", ns.MeTab.PAD, -56)
    row:SetPoint("TOPRIGHT", -ns.MeTab.PAD, -56)
    row:Fill(tiles, ui.detailCard:GetWidth())
end

function DungeonsTab.Refresh()
    if not ui.list then return end
    for range, b in pairs(ui.rangeButtons) do b:SetSelected(range == state.range) end
    if state.char and not ns.Data.Characters()[state.char] then state.char = nil end
    ui.charButton.text:SetText(charLabel(state.char))
    local runs = DungeonsTab.Runs()
    local sum = DM.Summary(runs)
    ui.summary:SetText(string.format(L.DUNGEONS_SUMMARY, sum.runs, sum.completed, sum.bosses, sum.deaths))
    -- The summary only when the window is wide enough for it beside the buttons.
    local pw = ui.panel:GetWidth()
    ui.summary:SetShown(type(pw) ~= "number" or pw >= DungeonsTab.SUMMARY_MIN_W)
    local by = DM.SortDungeons(DM.ByDungeon(runs, time()), state.sort)
    -- The sort bar sits over the list in By dungeon only.
    local sorting = state.view == "dungeons"
    ui.sortBar:SetShown(sorting)
    ui.sortButton.text:SetText(L[SORT_LABEL[state.sort] or "DUNGEONS_SORT_LAST"])
    local listTop = sorting and -DungeonsTab.SORT_H or 0
    ui.listScroll:SetPoint("TOPLEFT", 0, listTop)
    ui.listEmpty:SetPoint("TOPLEFT", 8, listTop - 10)
    ui.views.buttons.dungeons.text:SetText(string.format(L.DUNGEONS_VIEW_BY, #by))
    ui.views.buttons.runs.text:SetText(string.format(L.DUNGEONS_VIEW_RUNS, #runs))
    ui.views:Select(state.view)
    local split = state.view ~= "friends"
    local rangeText = L[RANGE_LABEL[state.range] or "RANGE_ALL"]
    ui.split:SetShown(split)
    ui.friends:SetShown(not split)
    if state.view == "friends" then
        local today = ns.Store.Today()
        ui.friendsMeta:SetText(string.format(L.DUNGEONS_FRIENDS_META, rangeText))
        ui.friendTable:SetLines(DM.FriendLines({ L = L, friends = ns.Data.Friends(), isBlocked = isBlocked,
            fromKey = ns.Days.RangeStart(state.range, today, time, date), todayKey = today, nameOf = nameOf }))
        return
    end
    if state.view == "runs" then
        -- An opened run from before (/fl shots, D-094's expanded) becomes the chosen one.
        for k in pairs(state.expanded) do state.run = k; state.expanded[k] = nil end
        local chosen
        for _, e in ipairs(runs) do if DM.RunKey(e) == state.run then chosen = e end end
        chosen = chosen or runs[1]
        state.run = chosen and DM.RunKey(chosen) or nil
        local opts = { nameOf = nameOf, dateFn = date, now = time() }
        fillList(runs, state.run, function(e) return DM.RunRow(e, L, opts) end)
        -- Your fastest other clear of the same dungeon, for "vs your best".
        local best
        if chosen then
            for _, e in ipairs(DM.Runs(ns.Data.Characters(), nil, nil, date, time())) do
                local t = e.run.name == chosen.run.name and e ~= chosen and DM.ClearTime(e.run)
                if t and DM.RunKey(e) ~= state.run and (not best or t < best) then best = t end
            end
        end
        local o = { L = L, nameOf = nameOf, dateFn = date, now = time(), best = best, noHead = true }
        fillHead(chosen and DM.RunHead(chosen, o) or nil)
        ui.detail:SetLines(DM.RunDetailLines(chosen, o))
        return
    end
    local chosen
    for _, d in ipairs(by) do if d.name == state.dungeon then chosen = d end end
    chosen = chosen or by[1]
    state.dungeon = chosen and chosen.name or nil
    local boardOf = boards()
    fillList(by, state.dungeon, function(d) return DM.DungeonRow(d, boardOf[d.name], L) end)
    local leader
    if chosen then
        local ok, t = pcall(ns.RunTimer.Target, entries(), chosen.name, "leader", nil)
        leader = ok and t or nil
    end
    fillHead(chosen and DM.DungeonHead(chosen, { L = L, board = boardOf[chosen.name], dateFn = date, rangeText = rangeText }) or nil)
    ui.detail:SetLines(DM.DungeonDetailLines(chosen, { L = L, board = chosen and boardOf[chosen.name], leader = leader,
        entries = chosen and chosen.entries, nameOf = nameOf, dateFn = date, noHead = true,
        onRun = function(key) state.view, state.run = "runs", key; DungeonsTab.Refresh() end,
        onAllRuns = function() state.view = "runs"; DungeonsTab.Refresh() end }))
end

local function build(panel)
    local Me = ns.MeTab
    ui.views = W.Segmented(panel, {
        { id = "dungeons", label = string.format(L.DUNGEONS_VIEW_BY, 0), width = 104 },
        { id = "runs", label = string.format(L.DUNGEONS_VIEW_RUNS, 0), width = 72 },
        { id = "friends", label = L.DUNGEONS_VIEW_FRIENDS, width = 70 },
    }, selectView, 20)
    ui.views:SetPoint("TOPLEFT", 4, -2)
    ui.ranges = Me.RangeGroup(panel, function(range)
        state.range = range
        DungeonsTab.Refresh()
    end, 58)
    ui.ranges:SetPoint("LEFT", ui.views, "RIGHT", 10, 0)
    ui.rangeButtons = ui.ranges.buttons
    ui.charButton = W.Button(panel, L.DUNGEONS_ALL_CHARS, 150, 20, function(self) DungeonsTab.OpenCharMenu(self) end)
    ui.charButton:SetPoint("LEFT", ui.ranges, "RIGHT", 10, 0)
    ui.panel = panel
    ui.summary = W.Text(panel, "small", "muted")
    ui.summary:SetPoint("TOPRIGHT", -4, -6)
    ui.summary:SetJustifyH("RIGHT")
    -- The list and the pane.
    ui.split = CreateFrame("Frame", nil, panel)
    ui.split:SetPoint("TOPLEFT", 0, -30)
    ui.split:SetPoint("BOTTOMRIGHT", 0, 0)
    ui.rows = {}
    ui.listScroll, ui.list = W.ScrollArea(ui.split)
    ui.sortBar = CreateFrame("Frame", nil, ui.split)
    ui.sortBar:SetPoint("TOPLEFT", 0, 0)
    ui.sortBar:SetSize(DungeonsTab.LIST_W, DungeonsTab.SORT_H)
    ui.sortLabel = W.Text(ui.sortBar, "small", "muted")
    ui.sortLabel:SetPoint("LEFT", 4, 2)
    ui.sortLabel:SetText(L.DUNGEONS_SORT)
    ui.sortButton = W.Button(ui.sortBar, L.DUNGEONS_SORT_LAST, 130, 20, function(self) DungeonsTab.OpenSortMenu(self) end)
    ui.sortButton:SetPoint("LEFT", ui.sortLabel, "RIGHT", 8, 0)
    ui.listScroll:SetPoint("TOPLEFT", 0, 0)
    ui.listScroll:SetPoint("BOTTOMLEFT", 0, 0)
    ui.listScroll:SetWidth(DungeonsTab.LIST_W)
    ui.list:SetWidth(DungeonsTab.LIST_W)
    ui.listEmpty = W.Text(ui.split, "body", "muted")
    ui.listEmpty:SetPoint("TOPLEFT", 8, -10)
    ui.listEmpty:SetWidth(DungeonsTab.LIST_W - 16)
    ui.listEmpty:SetWordWrap(true)
    ui.listEmpty:SetText(L.DUNGEONS_NO_RUNS)
    ui.detailCard = CreateFrame("Frame", nil, ui.split)
    ui.detailCard:SetPoint("TOPLEFT", DungeonsTab.LIST_W + 10, 0)
    ui.detailCard:SetPoint("BOTTOMRIGHT", 0, 0)
    W.Background(ui.detailCard, "panel")
    W.Border(ui.detailCard, "rule", 1)
    ui.state = W.Text(ui.detailCard, "small", "section")
    ui.state:SetPoint("TOPRIGHT", -Me.PAD, -16)
    ui.title = W.Text(ui.detailCard, "heading", "heading")
    ui.title:SetPoint("TOPLEFT", Me.PAD, -12)
    ui.title:SetPoint("RIGHT", ui.state, "LEFT", -10, 0)
    ui.title:SetWordWrap(false)
    ui.meta = W.Text(ui.detailCard, "small", "muted")
    ui.meta:SetPoint("TOPLEFT", ui.title, "BOTTOMLEFT", 0, -4)
    ui.meta:SetPoint("RIGHT", -Me.PAD, 0)
    ui.meta:SetWordWrap(false)
    ui.dTiles = Me.TileRow(ui.detailCard, 5)
    ui.rTiles = Me.TileRow(ui.detailCard, 4)
    ui.tableFrame = CreateFrame("Frame", nil, ui.detailCard)
    ui.tableFrame:SetPoint("TOPLEFT", 6, -DungeonsTab.TABLE_Y)
    ui.tableFrame:SetPoint("BOTTOMRIGHT", -6, 6)
    ui.detail = ns.Table.New(ui.tableFrame, { { label = "", width = 100 } }, { top = 0 })
    ui.detail:SetHeadersShown(false)
    -- Friends: a card with a title and one table.
    ui.friends = CreateFrame("Frame", nil, panel)
    ui.friends:SetPoint("TOPLEFT", 0, -30)
    ui.friends:SetPoint("BOTTOMRIGHT", 0, 0)
    W.Background(ui.friends, "panel")
    W.Border(ui.friends, "rule", 1)
    ui.friendsTitle = W.Text(ui.friends, "heading", "heading")
    ui.friendsTitle:SetPoint("TOPLEFT", Me.PAD, -12)
    ui.friendsTitle:SetText(L.DUNGEONS_FRIENDS_TITLE)
    ui.friendsMeta = W.Text(ui.friends, "small", "muted")
    ui.friendsMeta:SetPoint("TOPLEFT", ui.friendsTitle, "BOTTOMLEFT", 0, -4)
    ui.friendsMeta:SetPoint("RIGHT", -Me.PAD, 0)
    local body = CreateFrame("Frame", nil, ui.friends)
    body:SetPoint("TOPLEFT", 6, -52)
    body:SetPoint("BOTTOMRIGHT", -6, 6)
    ui.friendTable = ns.Table.New(body, { { label = "", width = 100 } }, { top = 0 })
    ui.friendTable:SetHeadersShown(false)
    ui.friends:Hide()
end

ns.MainWindow.RegisterTab("dungeons", build, function() DungeonsTab.Refresh() end)
