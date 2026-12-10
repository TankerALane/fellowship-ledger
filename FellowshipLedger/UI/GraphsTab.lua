-- UI/GraphsTab.lua
-- Graphs tab: pick a character (yours or a friend's) and a chart: levels per
-- session, time per level, quests per day, gold per session, XP per hour. The chart's
-- figures sit over it as tiles (2.0.0, D-159).
-- Compare overlay: a second character as paired bars (Time per level, Quests per day).

local _, ns = ...
local L = ns.L
local W = ns.Widgets
local GraphModel = ns.GraphModel

local GraphsTab = {}
ns.GraphsTab = GraphsTab

-- shown / compare: character keys (Data.GraphableCharacters), so a choice stays on
-- the same character when friends' data arrives. shown nil = the one I am playing.
local state = { chart = "timePerLevel", shown = nil, days = 30, compare = nil }
local ui = {}

local function characters()
    return ns.Data.GraphableCharacters()
end

local function find(list, key)
    if not key then return nil end
    for i, e in ipairs(list) do if e.key == key then return i, e end end
    return nil
end

-- The character on show: the chosen one, else the one being played, else the first.
local function current(list)
    local i, e = find(list, state.shown)
    if i then return i, e end
    for j, x in ipairs(list) do if x.playing and x.mine then return j, x end end
    return (list[1] and 1 or nil), list[1]
end

local function itemText(item)
    return item.playing and (item.label .. " " .. L.FRIEND_PLAYING) or item.label
end

-- A drop-down of characters, grouped (GraphModel.CompareGroups). withOff adds
-- "Compare off" on top. Uses the game's menu (MenuUtil); if that is missing or
-- fails, the feature "graphs.menu" is turned off once and the caller falls back.
GraphsTab.menuStatus = nil -- for /fl verify (x:graphs.menu)
function GraphsTab.OpenMenu(owner, skipKey, withOff, selected, pick)
    if ns.Compat.IsDisabled("graphs.menu") then return false end
    local groups = GraphModel.CompareGroups(characters(), skipKey, L)
    local function fill(root)
        local n = 0
        if type(root.SetScrollMode) == "function" then root:SetScrollMode(480) end
        if withOff then
            root:CreateRadio(L.COMPARE_MENU_OFF, function() return selected() == nil end, function() pick(nil) end)
            n = n + 1
        end
        for gi, g in ipairs(groups) do
            if withOff or gi > 1 then root:CreateDivider() end
            root:CreateTitle(g.title)
            for _, item in ipairs(g.items) do
                local key = item.key
                root:CreateRadio(itemText(item), function() return selected() == key end, function() pick(key) end)
                n = n + 1
            end
        end
        return n
    end
    local ok = ns.Compat.Call("graphs.menu", "MenuUtil.CreateContextMenu", owner, function(_, root)
        local fine, n = pcall(fill, root)
        GraphsTab.menuStatus = { at = time(), ok = fine, items = fine and n or nil, err = not fine and tostring(n) or nil }
        if not fine then ns.Compat.Disable("graphs.menu", "menu could not be filled: " .. tostring(n)) end
    end)
    if not ok and not GraphsTab.menuStatus then
        GraphsTab.menuStatus = { at = time(), ok = false, err = tostring(ns.Compat.disabled["graphs.menu"]) }
    end
    return ok and not ns.Compat.IsDisabled("graphs.menu")
end

-- 2.0.0 (D-159): the charts as joined tabs, then one card: the chart's name and hint,
-- the character and Compare at the top right, four tiles, then the chart.
GraphsTab.TILES_Y = 56
GraphsTab.GRAPH_Y = 116
-- The head's buttons share the room the title leaves (the card is 700 px or wider);
-- their text stops at the edge with "..." rather than run out of the button.
GraphsTab.TITLE_MIN_W = 170
GraphsTab.CHAR_MAX_W, GraphsTab.COMPARE_MAX_W = 320, 280

local function fitText(b)
    b.text:ClearAllPoints()
    b.text:SetPoint("LEFT", 6, 0)
    b.text:SetPoint("RIGHT", -6, 0)
    b.text:SetWordWrap(false)
end

-- Button widths for a card `width` px wide: what is left after the title, the < >
-- buttons and the gaps, 55% to the character and 45% to Compare, each capped.
function GraphsTab.HeadWidths(width)
    width = tonumber(width)
    if not width or width < 100 then width = 800 end
    local room = width - 2 * ns.MeTab.PAD - GraphsTab.TITLE_MIN_W - 10 - (24 + 4 + 24 + 4) - 8
    local charW = math.min(GraphsTab.CHAR_MAX_W, math.floor(room * 0.55))
    local compareW = math.min(GraphsTab.COMPARE_MAX_W, room - charW)
    return math.max(120, charW), math.max(100, compareW)
end

GraphsTab.CHART_W = { levelsPerSession = 124, timePerLevel = 104, questsPerDay = 104, goldPerSession = 116, xpPerHour = 88 }

function GraphsTab.Refresh()
    if not ui.graph then return end
    local list = characters()
    local index, entry = current(list)
    ui.charts:Select(state.chart)
    ui.charButton.text:SetText(entry and string.format(L.GRAPH_CHARACTER, itemText({ label = entry.label, playing = entry.playing }), index, #list)
        or L.GRAPH_NO_CHARACTER)
    local key = "CHART_" .. state.chart:upper()
    ui.title:SetText(L[key])
    ui.meta:SetText(L[key .. "_HINT"])
    local width = ui.card:GetWidth()
    local charW, compareW = GraphsTab.HeadWidths(width)
    ui.charButton:SetWidth(charW)
    ui.compareButton:SetWidth(compareW)
    if not entry then
        ui.tiles:Fill(GraphModel.Stats(state.chart, {}, L, state.days), width)
        ui.compareButton.text:SetText(L.COMPARE_OFF)
        ui.graph:SetData({}, state.chart, 1, L.GRAPH_EMPTY)
        return
    end
    local points = GraphModel.Build(state.chart, entry.char, ns.Store.Today(), time, date, state.days)
    ui.tiles:Fill(GraphModel.Stats(state.chart, points, L, state.days), width)
    local series = 1
    for i, id in ipairs(GraphModel.CHARTS) do if id == state.chart then series = i end end
    -- Compare overlay: its legend (or why not) takes the hint's place.
    local _, other = find(list, state.compare)
    if other == entry then other = nil end
    local compare
    if other and GraphModel.CanCompare(state.chart) then
        compare = { points = GraphModel.Build(state.chart, other.char, ns.Store.Today(), time, date, state.days),
            nameA = entry.label, nameB = other.label }
        ui.meta:SetText(string.format(L.COMPARE_LEGEND, entry.label, other.label))
    elseif other then
        ui.meta:SetText(L.COMPARE_NOT_THIS_CHART)
    end
    ui.legend = ui.meta -- older name, kept for tests
    ui.compareButton.text:SetText(other and string.format(L.COMPARE_WITH, other.label) or L.COMPARE_OFF)
    ui.graph:SetData(points, state.chart, series, L.GRAPH_EMPTY, compare)
end

-- Step the shown character with < and > (wraps).
local function step(delta)
    local list = characters()
    local n = #list
    if n == 0 then return end
    local i = current(list) or 1
    state.shown = list[(i - 1 + delta) % n + 1].key
    GraphsTab.Refresh()
end

local function build(panel)
    local Me = ns.MeTab
    local items = {}
    for _, id in ipairs(GraphModel.CHARTS) do
        items[#items + 1] = { id = id, label = L["CHART_" .. id:upper()], width = GraphsTab.CHART_W[id] or 104 }
    end
    ui.charts = W.Segmented(panel, items, function(id)
        state.chart = id
        GraphsTab.Refresh()
    end, 20)
    ui.charts:SetPoint("TOPLEFT", 4, -2)
    ui.chartButtons = ui.charts.buttons
    -- The card.
    ui.card = CreateFrame("Frame", nil, panel)
    ui.card:SetPoint("TOPLEFT", 0, -30)
    ui.card:SetPoint("BOTTOMRIGHT", 0, 0)
    W.Background(ui.card, "panel")
    W.Border(ui.card, "rule", 1)
    -- Compare: a drop-down (Compare off, your characters, each Battle.net friend's
    -- characters, other friends). Without the game's menu it cycles as before.
    ui.compareButton = W.Button(ui.card, L.COMPARE_OFF, 190, 20, function(self)
        local list = characters()
        local _, entry = current(list)
        local shownKey = entry and entry.key
        if GraphsTab.OpenMenu(self, shownKey, true, function() return state.compare end, function(key)
            state.compare = key
            GraphsTab.Refresh()
        end) then return end
        -- Fallback: Off -> each other character -> Off.
        local i = find(list, state.compare) or 0
        repeat i = i + 1 until not list[i] or list[i].key ~= shownKey
        state.compare = list[i] and list[i].key or nil
        GraphsTab.Refresh()
    end)
    ui.compareButton:SetPoint("TOPRIGHT", -Me.PAD, -10)
    fitText(ui.compareButton)
    -- The shown character: a drop-down of every character, grouped like Compare.
    ui.charButton = W.Button(ui.card, "", 220, 20, function(self)
        GraphsTab.OpenMenu(self, nil, false, function()
            local _, e = current(characters())
            return e and e.key
        end, function(key)
            state.shown = key
            GraphsTab.Refresh()
        end)
    end)
    ui.charButton:SetPoint("RIGHT", ui.compareButton, "LEFT", -8, 0)
    fitText(ui.charButton)
    ui.charLabel = ui.charButton.text -- older name, kept for tests
    local nextB = W.Button(ui.card, ">", 24, 20, function() step(1) end)
    nextB:SetPoint("RIGHT", ui.charButton, "LEFT", -4, 0)
    local prev = W.Button(ui.card, "<", 24, 20, function() step(-1) end)
    prev:SetPoint("RIGHT", nextB, "LEFT", -4, 0)
    ui.title = W.Text(ui.card, "heading", "heading")
    ui.title:SetPoint("TOPLEFT", Me.PAD, -12)
    ui.title:SetPoint("RIGHT", prev, "LEFT", -10, 0)
    ui.title:SetJustifyH("LEFT")
    ui.title:SetWordWrap(false)
    ui.meta = W.Text(ui.card, "small", "muted")
    ui.meta:SetPoint("TOPLEFT", Me.PAD, -36)
    ui.meta:SetPoint("RIGHT", -Me.PAD, 0)
    ui.meta:SetJustifyH("LEFT")
    ui.meta:SetWordWrap(false)
    ui.legend = ui.meta
    ui.tiles = Me.TileRow(ui.card, 4)
    ui.tiles:SetPoint("TOPLEFT", Me.PAD, -GraphsTab.TILES_Y)
    ui.tiles:SetPoint("RIGHT", -Me.PAD, 0)
    ui.tileFrames = ui.tiles.frames
    ui.tiles:Show()
    ui.card:Show()

    local area = CreateFrame("Frame", nil, ui.card)
    area:SetPoint("TOPLEFT", 6, -GraphsTab.GRAPH_Y)
    area:SetPoint("BOTTOMRIGHT", -6, 6)
    ui.graph = ns.Graph.New(area)
end

GraphsTab.state, GraphsTab.ui = state, ui -- for tests

ns.MainWindow.RegisterTab("graphs", build, function() GraphsTab.Refresh() end)
