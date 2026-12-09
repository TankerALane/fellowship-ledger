-- UI/LeaderboardTab.lua
-- Leaderboard tab (D-115): for each dungeon the five fastest clears by you and your
-- friends (time, group, date, the group's top level), and the fastest kill of each
-- boss. At-level runs only by default; "All runs" shows the rest. A run of yours that
-- makes a top 5 gives a notice (Settings > Your notices).
-- 2.0.0 (D-159): the dungeons in a list on the left (each with its #1 and your place),
-- the chosen one on the right: tiles, then the top 5 and the boss kills.

local _, ns = ...
local L = ns.L
local W = ns.Widgets
local Leaderboard = ns.Leaderboard

local LeaderboardTab = {}
ns.LeaderboardTab = LeaderboardTab

local state = { all = false, selected = nil, open = nil } -- open: the clear shown boss by boss (its finishedAt)
local ui = { rows = {} }
LeaderboardTab.state, LeaderboardTab.ui = state, ui -- for tests
LeaderboardTab.LIST_W = 300
LeaderboardTab.ROW_H = 58

local splitLines -- below
local function seg(x, w, text, role, font, align)
    return { x = x, w = w, text = text or "", role = role or "text", font = font or "body", align = align }
end

local function entries(fake)
    local chars = fake and ns.Data.Characters() or ns.db.characters
    local friends = fake and ns.Data.Friends() or ns.db.friends
    return Leaderboard.Entries(chars, friends, function(f, key) return ns.FriendsModel.IsBlocked(ns.db.blocklist, f, key) end,
        function(_, c) return c.display or c.name end)
end

-- Every run as a Leaderboard entry, real data (for the dungeon timer, D-122).
function LeaderboardTab.Entries() return entries(false) end

function LeaderboardTab.Board()
    return Leaderboard.Build(entries(ns.Data.IsFake()), not state.all)
end

-- A clear boss by boss: each boss in the order it died, when (from the clock's start),
-- the time since the kill before, and the fight with a bar (the longest fight fills it).
splitLines = function(out, splits, clear)
    local F = ns.Format
    out[#out + 1] = { kind = "grid", shade = true, segments = { seg(.06, .05, "#", "muted", "small"), seg(.11, .30, L.LEADER_SPLIT_BOSS, "muted", "small"),
        seg(.43, .12, L.LEADER_SPLIT_AT, "muted", "small", "RIGHT"), seg(.57, .12, L.LEADER_SPLIT_GAP, "muted", "small", "RIGHT"),
        seg(.71, .10, L.LEADER_SPLIT_FIGHT, "muted", "small", "RIGHT") } }
    local longest = 0
    for _, sp in ipairs(splits) do if (sp.fight or 0) > longest then longest = sp.fight end end
    for i, sp in ipairs(splits) do
        local last = i == #splits and clear and math.abs(sp.at - clear) <= 5
        local segments = { seg(.06, .05, tostring(sp.n), "muted"), seg(.11, .30, sp.name .. (last and ("  -  " .. L.LEADER_SPLIT_FINAL) or ""), last and "good" or "text"),
            seg(.43, .12, F.Duration(sp.at), "text", nil, "RIGHT"), seg(.57, .12, "+" .. F.Duration(sp.gap), "muted", nil, "RIGHT"),
            seg(.71, .10, sp.fight and F.Duration(sp.fight) or "-", "text", nil, "RIGHT") }
        if sp.fight and longest > 0 then segments[#segments + 1] = { x = .83, w = .15, bar = sp.fight / longest } end
        out[#out + 1] = { kind = "grid", shade = true, segments = segments }
    end
    if clear and splits[#splits] and splits[#splits].at < clear - 5 then
        out[#out + 1] = { kind = "grid", shade = true, segments = { seg(.11, .89, string.format(L.LEADER_SPLIT_AFTER, F.Duration(clear - splits[#splits].at)), "muted", "small") } }
    end
end

-- One open dungeon: the column labels, its clears (bar, crown on #1) and its bosses.
local function dungeonLines(out, d, crown, good)
    local F = ns.Format
    out[#out + 1] = { kind = "grid", segments = { seg(0, .5, ns.Format.Upper(L.LEADER_TOP5), "section", "small"),
        seg(.5, .5, L.LEADER_SPLIT_HINT, "muted", "small", "RIGHT") } }
    out[#out + 1] = { kind = "grid", segments = { seg(0, .05, "#", "muted", "small"), seg(.06, .12, L.LEADER_COL_TIME, "muted", "small"),
        seg(.33, .39, L.LEADER_COL_GROUP, "muted", "small"), seg(.73, .12, L.LEADER_COL_DATE, "muted", "small"),
        seg(.86, .14, L.LEADER_COL_LEVELS, "muted", "small") }, rules = { { 0, 1 } } }
    -- The bar (1.13.0): the fastest clear fills it, slower ones fill less (fastest / this).
    local fastest
    for _, e in ipairs(d.clears) do
        if (e.clear or 0) > 0 and (not fastest or e.clear < fastest) then fastest = e.clear end
    end
    for _, e in ipairs(d.clears) do
        local group = Leaderboard.Group(e, L)
        if e.mine then group = good .. group .. "|r" end
        local tip = function()
            local lines = Leaderboard.Members(e, L)
            if e.partial or e.levelGuess or not e.levelMax then
                lines = { unpack(lines) }
                if e.partial then lines[#lines + 1] = ns.DungeonsModel.PartialText(e.partial, L) end
                if e.levelGuess and e.levelMax then
                    lines[#lines + 1] = L.LEADER_LEVEL_GUESS_TIP
                elseif not e.levelMax then
                    lines[#lines + 1] = L.LEADER_LEVEL_UNKNOWN_TIP
                end
            end
            return L.LEADER_GROUP_TIP, lines
        end
        local top = e.rank == 1 and not e.partial
        local rank = e.partial and "" or ((top and (crown .. " ") or "") .. tostring(e.rank))
        local segments = { seg(0, .05, rank, top and "heading" or "text"),
            seg(.06, .12, F.Duration(e.clear) .. (e.partial and "*" or ""), top and "good" or "text"), seg(.33, .39, group),
            seg(.73, .12, date("%m-%d", e.finishedAt), "muted"),
            seg(.86, .14, e.levelMax and string.format(e.levelGuess and L.LEADER_LEVEL_GUESS or L.LEADER_LEVEL, e.levelMax) or "-",
                e.atLevel and "muted" or "bad") }
        if fastest and (e.clear or 0) > 0 then segments[#segments + 1] = { x = .19, w = .13, bar = fastest / e.clear } end
        -- A click opens the clear boss by boss under it (again to close).
        local isOpen = state.open == e.finishedAt
        local splits = Leaderboard.Splits(e)
        local line = { kind = "grid", tooltip = tip, segments = segments, shade = isOpen or nil, clear = e }
        if #splits > 0 then
            line.onClick = function()
                state.open = (state.open ~= e.finishedAt) and e.finishedAt or nil
                LeaderboardTab.Refresh()
            end
        end
        out[#out + 1] = line
        if isOpen then splitLines(out, splits, e.clear) end
    end
    if #d.bosses > 0 then
        out[#out + 1] = { kind = "grid", segments = {} }
        out[#out + 1] = { kind = "grid", segments = { seg(0, 1, ns.Format.Upper(L.LEADER_BOSSES), "section", "small") }, rules = { { 0, 1 } } }
        for _, b in ipairs(d.bosses) do
            out[#out + 1] = { kind = "grid", tooltip = function() return b.name, Leaderboard.Members(b.entry, L) end, segments = { seg(.06, .30, b.name), seg(.37, .12, F.Duration(b.fight), "text", nil, "RIGHT"),
                seg(.52, .34, Leaderboard.Group(b.entry, L), "muted"), seg(.86, .14, date("%m-%d", b.entry.finishedAt), "muted") } }
        end
    end
    out[#out + 1] = { kind = "grid", segments = {} }
end

-- The chosen dungeon (or the first one).
function LeaderboardTab.Selected(board)
    board = board or LeaderboardTab.Board()
    for _, d in ipairs(board) do if d.dungeon == state.selected then return d end end
    return board[1]
end

-- The right side's table lines for the chosen dungeon: its top 5 (bars, crown on #1)
-- and its fastest boss kills.
function LeaderboardTab.Lines()
    local board = LeaderboardTab.Board()
    local out = {}
    if #board == 0 then
        out[#out + 1] = { kind = "grid", segments = { seg(0, 1, state.all and L.LEADER_EMPTY_ALL or L.LEADER_EMPTY, "muted") } }
        return out
    end
    local d = LeaderboardTab.Selected(board)
    dungeonLines(out, d, ns.DetailModel.IconCode("crown", W.Color("section")), ns.Palette.Code(W.Color("good")))
    return out
end

-- My best clear in a dungeon's top 5: the entry, or nil.
local function myBest(d)
    for _, e in ipairs(d.clears) do if e.mine and not e.partial then return e end end
    return nil
end

-- One dungeon in the list: its range and clears, its #1, and my place as a tag.
function LeaderboardTab.Row(d)
    local first = d.clears[1]
    local mine = myBest(d)
    local lines = {
        first and string.format(L.LEADER_ROW_TOP, ns.Format.Duration(first.clear) .. (first.partial and "*" or ""), Leaderboard.Group(first, L)) or "",
        (d.range and string.format(L.LEADER_ROW_RANGE, d.range[1], d.range[2]) .. "  |  " or "") .. string.format(L.LEADER_ROW_CLEARS, #d.clears),
    }
    return { id = d.dungeon, title = d.dungeon, lines = lines,
        tag = mine and string.format(L.LEADER_TAG_YOU, mine.rank) or nil,
        tagRole = mine and mine.rank == 1 and "good" or "section",
        stripe = mine and (mine.rank == 1 and "good" or "accent") or "rule" }
end

function LeaderboardTab.Refresh()
    if not ui.table then return end
    ui.which:Select(state.all and "all" or "level")
    local board = LeaderboardTab.Board()
    local d = LeaderboardTab.Selected(board)
    state.selected = d and d.dungeon or nil
    local step = LeaderboardTab.ROW_H + 6
    for i, dd in ipairs(board) do
        local r = ui.rows[i] or W.ListRow(ui.list, LeaderboardTab.ROW_H, 2, function(id)
            state.selected, state.open = id, nil
            LeaderboardTab.Refresh()
        end)
        ui.rows[i] = r
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -(i - 1) * step)
        r:SetPoint("RIGHT", ui.list, "RIGHT", -4, 0)
        r:Fill(LeaderboardTab.Row(dd), dd == d)
        r:Show()
    end
    for i = #board + 1, #ui.rows do ui.rows[i]:Hide() end
    ui.list:SetHeight(math.max(10, #board * step))
    ui.empty:SetShown(#board == 0)
    ui.empty:SetText(state.all and L.LEADER_EMPTY_ALL or L.LEADER_EMPTY)
    ui.detail:SetShown(d ~= nil)
    if d then
        ui.title:SetText(d.dungeon)
        ui.meta:SetText((d.range and string.format(L.LEADER_ROW_RANGE, d.range[1], d.range[2]) .. "  |  " or "")
            .. (state.all and L.LEADER_ALL_RUNS or string.format(L.LEADER_AT_LEVEL_NOTE, ns.DungeonLevels.OVER)))
        local first, mine = d.clears[1], myBest(d)
        if first then
            ui.tiles[1]:Set(L.LEADER_TILE_FASTEST, ns.Format.Duration(first.clear) .. (first.partial and "*" or ""),
                Leaderboard.Group(first, L) .. "  |  " .. date("%m-%d", first.finishedAt), "good")
        else
            ui.tiles[1]:Set(L.LEADER_TILE_FASTEST, "-", "")
        end
        if mine then
            ui.tiles[2]:Set(L.LEADER_TILE_YOURS, ns.Format.Duration(mine.clear), string.format(L.LEADER_TILE_RANK, mine.rank),
                mine.rank == 1 and "good" or "text")
        else
            ui.tiles[2]:Set(L.LEADER_TILE_YOURS, L.LEADER_TILE_NOT_TOP, L.LEADER_TILE_NOT_TOP_SUB, "muted")
        end
        local fastestBoss
        for _, b in ipairs(d.bosses) do if not fastestBoss or b.fight < fastestBoss.fight then fastestBoss = b end end
        ui.tiles[3]:Set(L.LEADER_TILE_BOSSES, tostring(#d.bosses),
            fastestBoss and string.format(L.LEADER_TILE_QUICKEST, fastestBoss.name, ns.Format.Duration(fastestBoss.fight)) or "")
        local width = math.max(240, (tonumber(ui.detail:GetWidth()) or 600) - 28)
        local tw = math.floor((width - 16) / 3)
        for i, t in ipairs(ui.tiles) do
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", 14 + (i - 1) * (tw + 8), -56)
            t:SetWidth(tw)
        end
    end
    ui.table:SetLines(LeaderboardTab.Lines())
end

-- A run of mine just completed (Trackers/Dungeons.lua): a notice if it made a top 5.
function LeaderboardTab.CheckRun(run)
    if ns.Data.IsFake() or ns.db.settings.leaderToasts == false or not (run and run.completedAt and run.name) then return nil end
    if run.partial then return nil end -- not timed from the start (D-127)
    local board = Leaderboard.Build(entries(false), true)
    local rank, e = Leaderboard.RankOf(board, run.name, run.completedAt)
    if not rank then return nil end
    -- 1.14.0 (D-139): a new #1 gets the big notice in the middle.
    ns.Toast.Show(rank == 1 and L.LEADER_NEW_TOP or L.LEADER_TOAST_TITLE,
        { string.format(L.LEADER_TOAST, rank, run.name, ns.Format.Duration(e.clear)) },
        { kind = "dungeon", label = L.NOTICE_K_LEADER, icon = "#" .. rank, big = rank == 1, button = L.TAB_LEADERBOARD,
            action = L.NOTICE_ACT_LEADER, onClick = function() ns.MainWindow.Open("leaderboard") end })
    return rank
end

local function build(panel)
    ui.which = W.Segmented(panel, { { id = "level", label = L.LEADER_AT_LEVEL, width = 130 },
        { id = "all", label = L.LEADER_ALL_RUNS, width = 90 } }, function(id)
        state.all = id == "all"
        LeaderboardTab.Refresh()
    end)
    ui.which:SetPoint("TOPLEFT", 4, -2)
    ui.levelButton, ui.allButton = ui.which.buttons.level, ui.which.buttons.all
    ui.intro = W.Text(panel, "small", "muted")
    ui.intro:SetPoint("LEFT", ui.which, "RIGHT", 12, 0)
    ui.intro:SetPoint("RIGHT", panel, "TOPRIGHT", -4, -12)
    ui.intro:SetJustifyH("LEFT")
    ui.intro:SetText(string.format(L.LEADER_INTRO, ns.DungeonLevels.OVER))

    ui.listScroll, ui.list = W.ScrollArea(panel)
    ui.listScroll:SetPoint("TOPLEFT", 0, -30)
    ui.listScroll:SetPoint("BOTTOMLEFT", 0, 0)
    ui.listScroll:SetWidth(LeaderboardTab.LIST_W)
    ui.list:SetWidth(LeaderboardTab.LIST_W)
    ui.empty = W.Text(panel, "body", "muted")
    ui.empty:SetPoint("TOPLEFT", 8, -40)
    ui.empty:SetPoint("RIGHT", -8, 0)
    ui.empty:SetWordWrap(true)

    ui.detail = CreateFrame("Frame", nil, panel)
    ui.detail:SetPoint("TOPLEFT", LeaderboardTab.LIST_W + 10, -30)
    ui.detail:SetPoint("BOTTOMRIGHT", 0, 0)
    W.Background(ui.detail, "panel")
    W.Border(ui.detail, "rule", 1)
    ui.title = W.Text(ui.detail, "heading", "heading")
    ui.title:SetPoint("TOPLEFT", 14, -12)
    ui.title:SetPoint("RIGHT", -14, 0)
    ui.title:SetWordWrap(false)
    ui.meta = W.Text(ui.detail, "small", "muted")
    ui.meta:SetPoint("TOPLEFT", ui.title, "BOTTOMLEFT", 0, -4)
    ui.meta:SetPoint("RIGHT", -14, 0)
    ui.tiles = { W.Tile(ui.detail), W.Tile(ui.detail), W.Tile(ui.detail) }
    ui.tableFrame = CreateFrame("Frame", nil, ui.detail)
    ui.tableFrame:SetPoint("TOPLEFT", 6, -116)
    ui.tableFrame:SetPoint("BOTTOMRIGHT", -6, 6)
    ui.table = ns.Table.New(ui.tableFrame, { { label = "", width = 100 } }, { top = 0 })
    ui.table:SetHeadersShown(false)
end

ns.MainWindow.RegisterTab("leaderboard", build, function() LeaderboardTab.Refresh() end)
