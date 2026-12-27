-- UI/SettingsTab.lua
-- Settings (1.14.0, D-133): small sub-tabs instead of one long page (Austin: "large
-- pages of words"): General, Look, Tracking & sharing, Notices, Block list, About.
-- Each page is a few titled cards of switch rows (a short label, a grey hint under it,
-- a switch on the right); the long explanations moved into hover tooltips.
-- Everything here edits ns.db.settings or a character's flags.
-- 2.0.0 (D-159): the pages are a list on the left, each with its state in words
-- ("26 of 31 on", "Sharing paused"), and the chosen page on the right under a title.
-- The cards flow to the width there (three columns of notices when wide, one when
-- narrow) instead of a fixed 800 px.

local _, ns = ...
local L = ns.L
local W = ns.Widgets

local SettingsTab = {}
ns.SettingsTab = SettingsTab

local ui = { toggles = {}, trackerRows = {}, blockRows = {}, pages = {}, counts = {}, layouts = {}, nav = {} }
SettingsTab.ui = ui -- for tests
local state = { charIndex = 1, page = "general" }
SettingsTab.state = state
local BLOCK_ROWS = 8
local QUESTIE_URL = "https://www.curseforge.com/wow/addons/questie"
local WIDTH = 800 -- the width cards are built at; SettingsTab.Layout sets the real one
local GAP = 10
SettingsTab.NAV_W = 190
SettingsTab.NAV_ROW_H = 46
SettingsTab.PAGE_Y = 52 -- where the page's cards start, under its title
SettingsTab.ONE_MAX = 760 -- a page of one card is no wider than this
SettingsTab.COL_MIN = 260 -- a column of notices is at least this wide (1.14.0 cards were 260)

SettingsTab.PAGES = { "general", "look", "tracking", "notices", "block", "about" }

local function S() return ns.db.settings end

local function shooting() return ns.Screenshots and ns.Screenshots.active end
local function characters() return shooting() and ns.Data.Characters() or ns.db.characters end

local function realCharacterKeys()
    local keys = {}
    for k in pairs(characters()) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
        if a == ns.Store.key then return true end
        if b == ns.Store.key then return false end
        return a < b
    end)
    return keys
end

local function selectedChar()
    local keys = realCharacterKeys()
    if state.charIndex > #keys then state.charIndex = 1 end
    local key = keys[state.charIndex]
    return key and characters()[key], key, #keys
end

local function readOnlyBox(parent, text, width)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(width, 20)
    box:SetAutoFocus(false)
    W.StyleEditBox(box, "small")
    W.Background(box, "panel")
    W.Border(box, "border", 1)
    box:SetTextInsets(4, 4, 0, 0)
    box:SetText(text)
    box:SetScript("OnTextChanged", function(self, userInput) if userInput then self:SetText(text) end end)
    box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return box
end

-- True if any tracker of this character has Share on.
function SettingsTab.AnySharing(char)
    for _, f in pairs(char.flags or {}) do
        if f.share ~= false then return true end
    end
    return false
end

local function tooltip(frame, title, text)
    if not text or text == "" then return end
    frame:SetScript("OnEnter", function(self) W.Tooltip(self, title, { text }) end)
    frame:SetScript("OnLeave", function() W.HideTooltip() end)
end

-- Show one page (sub-tab).
function SettingsTab.Show(page)
    if not ui.pages[page] then page = "general" end
    state.page = page
    for id, p in pairs(ui.pages) do p:SetShown(id == page) end
    SettingsTab.Refresh()
end

function SettingsTab.Refresh()
    if not ui.content then return end
    local char, key, count = selectedChar()
    if char then
        ui.shareAll.text:SetText(SettingsTab.AnySharing(char) and L.SHARING_OFF_CHARACTER or L.SHARING_ON_CHARACTER)
    end
    local shown = shooting() and char and char.name or (char and (char.display or char.name)) or key
    ui.charLabel:SetText(char and W.ClassName(shown or "", char.class) or L.SETTINGS_NO_CHARACTER)
    ui.charSub:SetText(char and string.format(L.SET_CHAR_LINE, tostring(char.level or "?"), state.charIndex, count) or "")
    for _, row in ipairs(ui.trackerRows) do
        local t = ns.TrackerList.byId[row.id]
        local unavailable = t.status == "unavailable"
        row.track:SetShown(char ~= nil)
        row.share:SetShown(char ~= nil)
        if char then
            row.track:SetDisabled(unavailable)
            row.share:SetDisabled(unavailable or not ns.TrackerList.IsTracking(char, row.id) or S().sharingPaused)
        end
        local status = L["STATUS_" .. ns.TrackerList.Status(t, ns.Compat.flavor):upper()]
        row.what:SetText(status ~= "" and status or (L["SET_WHAT_" .. row.id] or ""))
        W.SetTextRole(row.what, status ~= "" and "bad" or "muted")
    end
    for _, t in ipairs(ui.toggles) do t:Refresh() end
    -- "6 of 7 on" on each notices card.
    for _, c in ipairs(ui.counts) do
        local on = 0
        for _, f in ipairs(c.fields) do if S()[f] == true then on = on + 1 end end
        c.card.count:SetText(string.format(L.SET_COUNT_ON, on, #c.fields))
    end
    ui.skin:Select(S().skin)
    ui.font:Select(S().fontSize)
    ui.details:Select(S().detailsLayout or "card")
    ui.scaleLabel:SetText(string.format(L.SETTINGS_SCALE_VALUE, S().scale or 1))
    ui.opacity:SetValueQuiet(W.Opacity())
    ui.opacityValue:SetText(string.format(L.SETTINGS_OPACITY_VALUE, math.floor(W.Opacity() * 100 + 0.5)))
    -- Block list
    local tags = {}
    for tag in pairs(shooting() and {} or ns.db.blocklist) do tags[#tags + 1] = tag end -- no real names in screenshots
    table.sort(tags)
    for i, row in ipairs(ui.blockRows) do
        local tag = tags[i]
        row:SetShown(tag ~= nil)
        if tag then
            row.text:SetText(tag)
            row.button:SetScript("OnClick", function()
                ns.db.blocklist[tag] = nil
                ns.MainWindow.Refresh()
            end)
        end
    end
    ui.blockEmpty:SetShown(#tags == 0)
    ui.blockMore:SetShown(#tags > BLOCK_ROWS)
    ui.blockMore:SetText(string.format(L.BLOCK_MORE, #tags - BLOCK_ROWS))
    local questie = ns.QuestChains.QuestieState()
    ui.questieStatus:SetText(L["QUESTIE_" .. questie:upper()])
    -- The list of pages, the page's title, and its cards laid out to the width.
    local navInfo = SettingsTab.NavInfo(#tags, count)
    for i, id in ipairs(SettingsTab.PAGES) do
        local info = navInfo[id]
        ui.nav[i]:Fill({ id = id, title = L["SET_PAGE_" .. id:upper()], lines = { info.line },
            stripe = info.stripe }, id == state.page)
    end
    ui.pageTitle:SetText(L["SET_PAGE_" .. state.page:upper()])
    ui.pageMeta:SetText(L["SET_META_" .. state.page:upper()])
    SettingsTab.Layout()
end

local function onOff(v) return v and L.SET_ON or L.SET_OFF end

-- Each page's line in the list, and its stripe: sharing paused is red, on is green.
function SettingsTab.NavInfo(blocked, characterCount)
    local st = S()
    local on, all = 0, 0
    for _, c in ipairs(ui.counts) do
        for _, f in ipairs(c.fields) do
            all = all + 1
            if st[f] == true then on = on + 1 end
        end
    end
    local skin = L["SKIN_" .. tostring(st.skin or "ledger"):upper()] or tostring(st.skin)
    local font = L["FONT_" .. tostring(st.fontSize or "normal"):upper()] or tostring(st.fontSize)
    return {
        general = { line = string.format(L.SET_NAV_GENERAL, onOff(st.goals == true), onOff(st.dungeonTimer == true)) },
        look = { line = string.format(L.SET_NAV_LOOK, skin, font) },
        tracking = st.sharingPaused and { line = L.SET_NAV_PAUSED, stripe = "bad" }
            or { line = string.format(L.SET_NAV_SHARING, characterCount or 0), stripe = "good" },
        notices = { line = string.format(L.SET_COUNT_ON, on, all) },
        block = { line = (blocked or 0) == 0 and L.SET_NAV_NOBODY or string.format(L.SET_NAV_BLOCKED, blocked) },
        about = { line = string.format(L.SET_NAV_VERSION, tostring(ns.VERSION)) },
    }
end

-- The page's width: what the list leaves.
function SettingsTab.PageWidth()
    local w = ui.content and ui.content:GetWidth()
    if type(w) ~= "number" or w < 300 then w = 1000 end
    return math.max(260, w - SettingsTab.NAV_W - GAP - 4)
end

local function place(card, x, y, w)
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", x, -y)
    card:SetWidth(w)
    local h = card:GetHeight()
    return type(h) == "number" and h or 0
end

-- Cards in `n` columns, each card into the shortest column so far. Returns the height.
function SettingsTab.Columns(cards, width, n)
    local w = math.floor((width - (n - 1) * GAP) / n)
    local heights = {}
    for i = 1, n do heights[i] = 4 end
    for _, card in ipairs(cards) do
        local col = 1
        for i = 2, n do if heights[i] < heights[col] then col = i end end
        heights[col] = heights[col] + place(card, (col - 1) * (w + GAP), heights[col], w) + GAP
    end
    local h = 0
    for i = 1, n do h = math.max(h, heights[i]) end
    return h, w
end

-- How many columns fit `width` at COL_MIN each (at most `max`).
function SettingsTab.ColumnCount(width, max)
    local n = math.floor((width + GAP) / (SettingsTab.COL_MIN + GAP))
    return math.max(1, math.min(max or 3, n))
end

function SettingsTab.Layout()
    local width = SettingsTab.PageWidth()
    local f = ui.layouts[state.page]
    local page = ui.pages[state.page]
    if not f or not page then return end
    local content = page.content
    local h = f(width)
    content:SetWidth(width)
    content:SetHeight((h or 0) + 12)
end

-- A switch row for a settings field, added to a card. tip: the longer explanation on hover.
local function switchRow(card, label, hint, field, onChange, tip, shade, get, set)
    local r = W.SwitchRow(card, label, hint, get or function() return S()[field] == true end, set or function(v)
        S()[field] = v
        if onChange then onChange(v) end
        SettingsTab.Refresh()
    end)
    card:Add(r, nil, shade)
    tooltip(r, label, tip)
    ui.toggles[#ui.toggles + 1] = r
    return r
end

-- A card whose rows are { label, hint, field, onChange, tip }; with `counted`, its title
-- line says how many are on ("6 of 7 on").
local function switchCard(parent, title, width, rows, counted)
    local card = W.Card(parent, title, width)
    local fields = {}
    for i, r in ipairs(rows) do
        switchRow(card, r[1], r[2], r[3], r[4], r[5], i % 2 == 0)
        fields[#fields + 1] = r[3]
    end
    if counted then ui.counts[#ui.counts + 1] = { card = card, fields = fields } end
    return card:Finish()
end

-- A labelled line in a card (Look): the label on the left, the control placed by the caller.
local function labelLine(card, label, shade)
    local f = CreateFrame("Frame", nil, card)
    card:Add(f, 30, shade)
    local t = W.Text(f, "body", "text")
    t:SetPoint("LEFT", 10, 0)
    t:SetText(label)
    return f
end

local function newPage(panel, id)
    local scroll, content = W.ScrollArea(panel)
    scroll:SetPoint("TOPLEFT", SettingsTab.NAV_W + GAP, -SettingsTab.PAGE_Y)
    scroll:SetPoint("BOTTOMRIGHT", 0, 0)
    content:SetWidth(WIDTH)
    scroll:Hide()
    scroll.content = content
    ui.pages[id] = scroll
    return content
end

-- General ---------------------------------------------------------------------
local function buildGeneral(panel)
    local content = newPage(panel, "general")
    local half = (WIDTH - GAP) / 2
    local window = switchCard(content, L.SET_CARD_WINDOW, half, {
        { L.SET_REMEMBER_TAB, L.SET_REMEMBER_TAB_HINT, "rememberTab" },
    })
    local mm = switchRow(window, L.SET_MINIMAP, L.SET_MINIMAP_HINT, nil, nil, nil, true,
        function() return not S().minimap.hide end,
        function(v) S().minimap.hide = not v; ns.MinimapButton.Update() end)
    window:Finish()
    window:SetPoint("TOPLEFT", 0, -4)
    local goals = switchCard(content, L.SET_CARD_GOALS, half, {
        { L.SET_GOALS, L.SET_GOALS_HINT, "goals" },
        { L.SET_GOALS_TRACKER, L.SET_GOALS_TRACKER_HINT, "goalsTracker", function() ns.GoalsTracker.Refresh() end },
        { L.SET_TIMER, L.SET_TIMER_HINT, "dungeonTimer", function() ns.DungeonTimer.Refresh() end },
        { L.SET_TIMER_MINE, L.SET_TIMER_MINE_HINT, "dungeonTimerMine", function() ns.DungeonTimer.Refresh() end },
    })
    goals:SetPoint("TOPLEFT", half + GAP, -4)
    local rec = W.Card(content, L.SETTINGS_RECOMMENDED, WIDTH)
    local line = CreateFrame("Frame", nil, rec)
    rec:Add(line, 70)
    local q = W.Text(line, "body", "text")
    q:SetPoint("TOPLEFT", 10, -6)
    q:SetText(L.QUESTIE_LINE)
    ui.questieStatus = W.Text(line, "small", "muted")
    ui.questieStatus:SetPoint("LEFT", q, "RIGHT", 12, 0)
    local why = W.Text(line, "small", "muted")
    why:SetPoint("TOPLEFT", 10, -26)
    why:SetPoint("RIGHT", line, "RIGHT", -10, 0)
    why:SetWordWrap(true)
    why:SetText(L.QUESTIE_WHY)
    local url = readOnlyBox(line, QUESTIE_URL, 420)
    url:SetPoint("TOPLEFT", 10, -44)
    rec:Finish()
    ui.layouts.general = function(width)
        local y
        if SettingsTab.ColumnCount(width, 2) == 2 then
            local half = math.floor((width - GAP) / 2)
            y = 4 + math.max(place(window, 0, 4, half), place(goals, half + GAP, 4, half)) + GAP
        else
            local w = math.min(width, SettingsTab.ONE_MAX)
            y = 4 + place(window, 0, 4, w) + GAP
            y = y + place(goals, 0, y, w) + GAP
        end
        return y + place(rec, 0, y, math.min(width, SettingsTab.ONE_MAX * 1.3))
    end
    return mm
end

-- Look ------------------------------------------------------------------------
local function buildLook(panel)
    local content = newPage(panel, "look")
    local card = W.Card(content, L.SETTINGS_APPEARANCE, WIDTH)
    local X = 180
    local f = labelLine(card, L.SETTINGS_SKIN)
    ui.skin = W.Segmented(f, {
        { id = "plain", label = L.SKIN_PLAIN, width = 100 },
        { id = "ledger", label = L.SKIN_LEDGER, width = 100 },
        { id = "leather", label = L.SKIN_LEATHER, width = 100 },
    }, function(skin)
        S().skin = skin
        W.ApplySkin()
        SettingsTab.Refresh()
        ns.MainWindow.Refresh()
    end, 20)
    ui.skin:SetPoint("LEFT", X, 0)
    -- Background opacity (1.13.1, D-131): up to fully solid.
    f = labelLine(card, L.SETTINGS_OPACITY, true)
    local D = ns.SettingsDefaults
    ui.opacity = W.Slider(f, 220, D.OPACITY_MIN, D.OPACITY_MAX, D.OPACITY_STEP, function(v)
        S().opacity = D.ClampOpacity(v)
        W.ApplyOpacity()
        ui.opacityValue:SetText(string.format(L.SETTINGS_OPACITY_VALUE, math.floor(S().opacity * 100 + 0.5)))
    end)
    ui.opacity:SetPoint("LEFT", X, 0)
    ui.opacityValue = W.Text(f, "body", "text")
    ui.opacityValue:SetPoint("LEFT", ui.opacity, "RIGHT", 10, 0)
    f = labelLine(card, L.SETTINGS_SCALE)
    local function step(d)
        S().scale = ns.SettingsDefaults.ClampScale((S().scale or 1) + d)
        ns.MainWindow.ApplyScale()
        SettingsTab.Refresh()
    end
    local minus = W.Button(f, "-", 24, 20, function() step(-ns.SettingsDefaults.SCALE_STEP) end)
    minus:SetPoint("LEFT", X, 0)
    ui.scaleLabel = W.Text(f, "body", "text")
    ui.scaleLabel:SetPoint("LEFT", minus, "RIGHT", 12, 0)
    local plus = W.Button(f, "+", 24, 20, function() step(ns.SettingsDefaults.SCALE_STEP) end)
    plus:SetPoint("LEFT", minus, "RIGHT", 52, 0)
    f = labelLine(card, L.SETTINGS_FONT, true)
    ui.font = W.Segmented(f, {
        { id = "small", label = L.FONT_SMALL, width = 80 },
        { id = "normal", label = L.FONT_NORMAL, width = 80 },
        { id = "large", label = L.FONT_LARGE, width = 80 },
    }, function(size)
        S().fontSize = size
        W.ApplySkin()
        SettingsTab.Refresh()
        ns.MainWindow.Refresh()
    end, 20)
    ui.font:SetPoint("LEFT", X, 0)
    f = labelLine(card, L.SETTINGS_DETAILS)
    ui.details = W.Segmented(f, {
        { id = "card", label = L.DETAILS_CARD, width = 80 },
        { id = "list", label = L.DETAILS_LIST, width = 80 },
    }, function(layout)
        S().detailsLayout = layout
        SettingsTab.Refresh()
        ns.MainWindow.Refresh()
    end, 20)
    ui.details:SetPoint("LEFT", X, 0)
    switchRow(card, L.SET_CLASS_COLORS, L.SET_CLASS_COLORS_HINT, "classColors", function() ns.MainWindow.Refresh() end, nil, true)
    switchRow(card, L.SET_COLORBLIND, L.SET_COLORBLIND_HINT, "colorblind", function() ns.MainWindow.Refresh() end)
    card:Finish()
    ui.layouts.look = function(width) return 4 + place(card, 0, 4, math.min(width, SettingsTab.ONE_MAX)) end
end

-- Tracking & sharing ------------------------------------------------------------
local COL_TRACK, COL_SHARE, COL_WHAT = 180, 240, 296
local function buildTracking(panel)
    local content = newPage(panel, "tracking")
    local leftW = 500
    local card = W.Card(content, L.SET_CARD_TRACKERS, leftW)
    -- The character: < name > with its level and "1 of 6".
    local pick = CreateFrame("Frame", nil, card)
    card:Add(pick, 42)
    local prev = W.Button(pick, "<", 22, 22, function() state.charIndex = math.max(1, state.charIndex - 1); SettingsTab.Refresh() end)
    prev:SetPoint("LEFT", 10, 0)
    ui.charLabel = W.Text(pick, "body", "text")
    ui.charLabel:SetPoint("TOPLEFT", prev, "TOPRIGHT", 10, 3)
    ui.charLabel:SetWidth(156)
    ui.charLabel:SetWordWrap(false)
    ui.charSub = W.Text(pick, "small", "muted")
    ui.charSub:SetPoint("TOPLEFT", ui.charLabel, "BOTTOMLEFT", 0, -2)
    local nextB = W.Button(pick, ">", 22, 22, function() state.charIndex = state.charIndex + 1; SettingsTab.Refresh() end)
    nextB:SetPoint("LEFT", prev, "RIGHT", 176, 0) -- clear of the sharing button on a narrow page
    ui.shareAll = W.Button(pick, L.SHARING_OFF_CHARACTER, 220, 22, function()
        local c = selectedChar()
        if c then
            ns.TrackerList.EnsureFlags(c)
            local turnOn = not SettingsTab.AnySharing(c)
            for _, fl in pairs(c.flags) do fl.share = turnOn end
        end
        SettingsTab.Refresh()
    end)
    ui.shareAll:SetPoint("RIGHT", -10, 0)
    -- Column titles.
    local head = CreateFrame("Frame", nil, card)
    card:Add(head, 18)
    local function colTitle(text, x, w, justify)
        local t = W.Text(head, "small", "section")
        t:SetPoint("LEFT", x, 0)
        if w then t:SetWidth(w) end
        t:SetJustifyH(justify or "LEFT")
        t:SetText(ns.Format.Upper(text))
        return t
    end
    colTitle(L.SET_COL_TRACKER, 10)
    colTitle(L.TRACK, COL_TRACK - 10, W.SWITCH_W + 20, "CENTER")
    colTitle(L.SHARE, COL_SHARE - 10, W.SWITCH_W + 20, "CENTER")
    colTitle(L.SET_COL_WHAT, COL_WHAT)
    local i = 0
    for _, t in ipairs(ns.TrackerList.ORDER) do
      -- A tracker for the other client only (Legacy points: WoW Forever) is left out.
      if not (t.only and ns.Compat.flavor and ns.Compat.flavor ~= t.only) then
        i = i + 1
        local id = t.id
        local row = { id = id }
        local f = CreateFrame("Frame", nil, card)
        card:Add(f, 24, i % 2 == 0)
        local label = W.Text(f, "body", "text")
        label:SetPoint("LEFT", 10, 0)
        label:SetWidth(COL_TRACK - 16)
        label:SetText(L["TRACKER_" .. id])
        row.track = W.Switch(f, function()
            local c = selectedChar()
            return c ~= nil and ns.TrackerList.IsTracking(c, id)
        end, function(v)
            local c = selectedChar()
            if c then ns.TrackerList.EnsureFlags(c); c.flags[id].track = v end
            SettingsTab.Refresh()
        end)
        row.track:SetPoint("LEFT", COL_TRACK, 0)
        row.share = W.Switch(f, function()
            local c = selectedChar()
            return c ~= nil and c.flags and c.flags[id] and c.flags[id].share ~= false and true or false
        end, function(v)
            local c = selectedChar()
            if c then ns.TrackerList.EnsureFlags(c); c.flags[id].share = v end
        end)
        row.share:SetPoint("LEFT", COL_SHARE, 0)
        row.what = W.Text(f, "small", "muted")
        row.what:SetPoint("LEFT", COL_WHAT, 0)
        row.what:SetPoint("RIGHT", f, "RIGHT", -10, 0)
        row.what:SetWordWrap(false)
        row.note = row.what -- older name (tests)
        ui.trackerRows[#ui.trackerRows + 1] = row
        ui.toggles[#ui.toggles + 1] = row.track
        ui.toggles[#ui.toggles + 1] = row.share
      end
    end
    card:Finish()
    card:SetPoint("TOPLEFT", 0, -4)

    local rightW = WIDTH - leftW - GAP
    local share = W.Card(content, L.SET_CARD_SHARING, rightW)
    switchRow(share, L.SET_PAUSE_ALL, L.SET_PAUSE_ALL_HINT, "sharingPaused")
    switchRow(share, L.SET_SHARE_NAME, L.SET_SHARE_NAME_HINT, "shareNameInDungeons", nil, nil, true)
    switchRow(share, L.SET_RELAY, L.SET_RELAY_HINT, "relayFriends", nil, L.RELAY_FRIENDS_NOTE)
    switchRow(share, L.SET_CATCHUP, L.SET_CATCHUP_HINT, "catchUpFromFriends", nil, L.CATCHUP_FRIENDS_NOTE, true)
    share:Finish()
    share:SetPoint("TOPLEFT", leftW + GAP, -4)
    local how = W.Card(content, L.SET_CARD_HOW, rightW)
    local body = CreateFrame("Frame", nil, how)
    how:Add(body, 130)
    local t = W.Text(body, "small", "muted")
    t:SetPoint("TOPLEFT", 10, -6)
    t:SetPoint("RIGHT", body, "RIGHT", -10, 0)
    t:SetWordWrap(true)
    t:SetSpacing(2)
    t:SetText(L.SETTINGS_TRACKING_NOTE .. "\n\n" .. L.SHARING_NOT_LIVE)
    how:Finish()
    -- The trackers on the left; Sharing and How it works beside them, or under them.
    ui.layouts.tracking = function(width)
        local tw = math.min(width, 560)
        local rest = width - tw - GAP
        local th = place(card, 0, 4, tw)
        if rest >= 320 then
            local rw = math.min(rest, 420)
            local sh = place(share, tw + GAP, 4, rw)
            return 4 + math.max(th, sh + GAP + place(how, tw + GAP, 4 + sh + GAP, rw))
        end
        local y = 4 + th + GAP
        y = y + place(share, 0, y, tw) + GAP
        return y + place(how, 0, y, tw)
    end
end

-- Notices ---------------------------------------------------------------------
local function buildNotices(panel)
    local content = newPage(panel, "notices")
    local w = (WIDTH - 2 * GAP) / 3
    local show = switchCard(content, L.SET_CARD_SHOW, w, {
        { L.SET_ON_SCREEN, L.SET_ON_SCREEN_HINT, "toastsShown" },
        { L.SET_IN_CHAT, L.SET_IN_CHAT_HINT, "toastChat" },
        { L.SET_BUNDLE, L.SET_BUNDLE_HINT, "toastBundle" },
        { L.SET_AWAY, L.SET_AWAY_HINT, "awayDigest" },
        { L.SET_TOOLTIP, L.SET_TOOLTIP_HINT, "tooltipInfo" },
        { L.SET_BAG_GOLD, L.SET_BAG_GOLD_HINT, "bagGold" },
        { L.SET_QUEST_FRIENDS, L.SET_QUEST_FRIENDS_HINT, "questFriends" },
        { L.SET_LEGACY_CHALLENGES, L.SET_LEGACY_CHALLENGES_HINT, "legacyChallenges" },
        { L.SET_WELCOME, L.SET_WELCOME_HINT, "welcomeEveryLogin" },
        { L.SET_STALE, L.SET_STALE_HINT, "askStale" },
    }, true)
    show:SetPoint("TOPLEFT", 0, -4)
    local yours = switchCard(content, L.SETTINGS_TOASTS_YOURS, w, {
        { L.SET_LEVEL, L.SET_LEVEL_HINT, "levelToast" },
        { L.SET_SESSION, L.SET_SESSION_HINT, "sessionSummary" },
        { L.SET_RECAP, L.SET_RECAP_HINT, "sessionRecap", function() ns.MainWindow.Refresh() end },
        { L.SET_WEEKLY, L.SET_WEEKLY_HINT, "weeklyRecap" },
        { L.SET_BESTS, L.SET_BESTS_HINT, "bestToasts" },
        { L.SET_LEADER, L.SET_LEADER_HINT, "leaderToasts" },
        { L.SET_REST_FULL, L.SET_REST_FULL_HINT, "restedFull" },
        { L.SET_REST_LOW, L.SET_REST_LOW_HINT, "restedLow" },
        { L.SET_LEGACY, L.SET_LEGACY_HINT, "legacyToasts" },
    }, true)
    yours:SetPoint("TOPLEFT", w + GAP, -4)
    local friends = switchCard(content, L.SETTINGS_TOASTS_FRIENDS, w, {
        { L.SET_F_MILESTONES, L.SET_F_MILESTONES_HINT, "friendToasts" },
        { L.SET_F_MAX, L.SET_F_MAX_HINT, "friendToastsMaxLevel" },
        { L.SET_F_CHAINS, L.SET_F_CHAINS_HINT, "friendToastsChains" },
        { L.SET_F_DUNGEONS, L.SET_F_DUNGEONS_HINT, "friendToastsDungeons" },
        { L.SET_F_PROFS, L.SET_F_PROFS_HINT, "friendToastsProfessions" },
        { L.SET_F_LOOT, L.SET_F_LOOT_HINT, "friendToastsLoot" },
        { L.SET_F_JOINED, L.SET_F_JOINED_HINT, "friendToastsJoined" },
    }, true)
    friends:SetPoint("TOPLEFT", 2 * (w + GAP), -4)
    -- Group events (2.0.0, D-157): all event pop-ups, kept until clicked (D-161), four notices and the start whisper's words.
    local events = W.Card(content, L.SET_EVENTS, w)
    local evFields = { "eventToasts", "eventSticky", "eventNew", "eventSignup", "eventReminder", "eventFull", "eventChanged" }
    for i, r in ipairs({ { L.SET_EVENT_TOASTS, L.SET_EVENT_TOASTS_HINT }, { L.SET_EVENT_STICKY, L.SET_EVENT_STICKY_HINT },
        { L.SET_EVENT_NEW, L.SET_EVENT_NEW_HINT }, { L.SET_EVENT_SIGNUP, L.SET_EVENT_SIGNUP_HINT },
        { L.SET_EVENT_REMINDER, L.SET_EVENT_REMINDER_HINT }, { L.SET_EVENT_FULL, L.SET_EVENT_FULL_HINT },
        { L.SET_EVENT_CHANGED, L.SET_EVENT_CHANGED_HINT } }) do
        switchRow(events, r[1], r[2], evFields[i], nil, nil, i % 2 == 0)
    end
    ui.counts[#ui.counts + 1] = { card = events, fields = evFields }
    local wf = CreateFrame("Frame", nil, events)
    events:Add(wf, 92)
    local wl = W.Text(wf, "body", "text")
    wl:SetPoint("TOPLEFT", 10, -6)
    wl:SetText(L.SET_EVENT_WHISPER)
    local whisper = W.Input(wf, w - 90, 255, function(text)
        local clean = ns.GroupEvents.Clean(text, 255)
        S().eventWhisperText = (clean and clean ~= L.EV_WHISPER_TEXT) and clean or nil
    end)
    whisper:SetPoint("TOPLEFT", 10, -26)
    whisper:SetText(S().eventWhisperText or L.EV_WHISPER_TEXT)
    whisper:SetCursorPosition(0)
    ui.eventWhisper = whisper
    local reset = W.Button(wf, L.SET_EVENT_WHISPER_RESET, 60, 22, function()
        S().eventWhisperText = nil
        whisper:SetText(L.EV_WHISPER_TEXT)
        whisper:SetCursorPosition(0)
    end)
    reset:SetPoint("LEFT", whisper, "RIGHT", 6, 0)
    local wh = W.Text(wf, "small", "muted")
    wh:SetPoint("TOPLEFT", 10, -54)
    wh:SetPoint("RIGHT", wf, "RIGHT", -10, 0)
    wh:SetWordWrap(true)
    wh:SetText(L.SET_EVENT_WHISPER_HINT)
    events:Finish()
    -- Three columns when wide, down to one; events go under the shortest.
    ui.layouts.notices = function(width)
        local h, colW = SettingsTab.Columns({ show, yours, friends, events }, width, SettingsTab.ColumnCount(width, 3))
        whisper:SetWidth(colW - 90)
        return h
    end
end

-- Block list ------------------------------------------------------------------
local function buildBlock(panel)
    local content = newPage(panel, "block")
    local card = W.Card(content, L.SETTINGS_BLOCKLIST, WIDTH)
    local top = CreateFrame("Frame", nil, card)
    card:Add(top, 56)
    local note = W.Text(top, "small", "muted")
    note:SetPoint("TOPLEFT", 10, -6)
    note:SetPoint("RIGHT", top, "RIGHT", -10, 0)
    note:SetWordWrap(true)
    note:SetText(L.BLOCKLIST_NOTE)
    local input = CreateFrame("EditBox", nil, top)
    input:SetSize(220, 20)
    input:SetAutoFocus(false)
    W.StyleEditBox(input, "small")
    W.Background(input, "bg")
    W.Border(input, "border", 1)
    input:SetTextInsets(4, 4, 0, 0)
    input:SetPoint("TOPLEFT", 10, -28)
    local function addBlock()
        local tag = (input:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if tag ~= "" then ns.db.blocklist[tag] = true end
        input:SetText("")
        input:ClearFocus()
        ns.MainWindow.Refresh()
    end
    input:SetScript("OnEnterPressed", addBlock)
    input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local addB = W.Button(top, L.BLOCK, 80, 20, addBlock)
    addB:SetPoint("LEFT", input, "RIGHT", 8, 0)
    local empty = CreateFrame("Frame", nil, card)
    card:Add(empty, 22)
    ui.blockEmpty = W.Text(empty, "small", "muted")
    ui.blockEmpty:SetPoint("LEFT", 10, 0)
    ui.blockEmpty:SetText(L.BLOCKLIST_EMPTY)
    for i = 1, BLOCK_ROWS do
        local row = CreateFrame("Frame", nil, card)
        card:Add(row, 24, i % 2 == 0)
        row.text = W.Text(row, "body", "text")
        row.text:SetPoint("LEFT", 10, 0)
        row.button = W.Button(row, L.UNBLOCK, 80, 18)
        row.button:SetPoint("RIGHT", -10, 0)
        ui.blockRows[i] = row
    end
    local more = CreateFrame("Frame", nil, card)
    card:Add(more, 20)
    ui.blockMore = W.Text(more, "small", "muted")
    ui.blockMore:SetPoint("LEFT", 10, 0)
    card:Finish()
    ui.layouts.block = function(width) return 4 + place(card, 0, 4, math.min(width, SettingsTab.ONE_MAX)) end
end

-- About -----------------------------------------------------------------------
local function buildAbout(panel)
    local content = newPage(panel, "about")
    local card = W.Card(content, L.SETTINGS_ABOUT, WIDTH)
    local body = CreateFrame("Frame", nil, card)
    card:Add(body, 150)
    local about = W.Text(body, "body", "text")
    about:SetPoint("TOPLEFT", 10, -8)
    about:SetPoint("RIGHT", body, "RIGHT", -10, 0)
    about:SetWordWrap(true)
    about:SetText(string.format(L.ABOUT_TEXT, ns.VERSION))
    card:Finish()
    ui.layouts.about = function(width) return 4 + place(card, 0, 4, math.min(width, SettingsTab.ONE_MAX)) end
end

local function build(panel)
    ui.content = panel
    -- The list of pages.
    ui.tabs = { buttons = {} } -- older name (tests): buttons[id] are the list's rows
    for i, id in ipairs(SettingsTab.PAGES) do
        local r = W.ListRow(panel, SettingsTab.NAV_ROW_H, 1, function(pageId) SettingsTab.Show(pageId) end)
        r:SetPoint("TOPLEFT", 0, -2 - (i - 1) * (SettingsTab.NAV_ROW_H + 6))
        r:SetWidth(SettingsTab.NAV_W)
        r:Fill({ id = id, title = L["SET_PAGE_" .. id:upper()] }, false)
        r:Show()
        ui.nav[i] = r
        ui.tabs.buttons[id] = r
    end
    -- The page's title and one line on what it holds.
    ui.pageTitle = W.Text(panel, "heading", "heading")
    ui.pageTitle:SetPoint("TOPLEFT", SettingsTab.NAV_W + GAP + 2, -6)
    ui.pageMeta = W.Text(panel, "small", "muted")
    ui.pageMeta:SetPoint("TOPLEFT", ui.pageTitle, "BOTTOMLEFT", 0, -4)
    ui.pageMeta:SetPoint("RIGHT", panel, "RIGHT", -4, 0)
    ui.pageMeta:SetWordWrap(false)
    ui.minimap = buildGeneral(panel)
    buildLook(panel)
    buildTracking(panel)
    buildNotices(panel)
    buildBlock(panel)
    buildAbout(panel)
    SettingsTab.Show(state.page)
end

ns.MainWindow.RegisterTab("settings", build, function() SettingsTab.Show(state.page) end)
