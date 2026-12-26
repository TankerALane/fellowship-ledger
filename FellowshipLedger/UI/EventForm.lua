-- UI/EventForm.lua
-- Posting a group event, or changing one of mine (2.0.0, D-157). The kind first, then
-- the dungeon (from the ledger's own list), the quests (from the quest log) or a title,
-- then the day and time in your local time (kept as server time), the level range (the
-- dungeon's, or the quests' levels -3 to +4; yours to change), "At level only", and the
-- role slots (1 tank, 1 healer, 3 dps for a dungeon; any role otherwise), and which of
-- my characters I bring and in what role (Austin, 2026-12-09): I go on the sign-up list
-- when I post, so friends see who and what I bring.

local _, ns = ...
local L = ns.L
local W = ns.Widgets
local GE = ns.GroupEvents

local EventForm = {}
ns.EventForm = EventForm

EventForm.TIME_STEP = 900 -- the arrows move the time by 15 minutes (shift: 10 steps); any minute can be typed (D-169)
EventForm.MAX_QUESTS = 5

local f = { kind = "dungeon", quests = {} } -- the form's values; localAt is local time
EventForm.values = f -- for tests
local d -- the dialog

local function EB() return ns.EventBook end

-- The dungeons, lowest first, with their range: { { id, label } }.
function EventForm.Dungeons()
    local out = {}
    for name, r in pairs(ns.DungeonLevels.RANGES) do out[#out + 1] = { id = name, label = string.format(L.EV_DUNGEON_ITEM, name, r[1], r[2]), min = r[1] } end
    table.sort(out, function(a, b)
        if a.min ~= b.min then return a.min < b.min end
        return a.id < b.id
    end)
    return out
end

local function questInfo(id)
    local ok, info = pcall(ns.QuestChains.QuestInfo, id)
    return ok and type(info) == "table" and info or {}
end

-- The quests in my log: { { id, label, level } }.
function EventForm.LogQuests()
    local out = {}
    local char = ns.Store.char
    for _, id in ipairs(char and char.logQuests or {}) do
        local info = questInfo(id)
        out[#out + 1] = { id = id, label = info.level and string.format(L.EV_QUEST_ITEM, info.name or ("#" .. id), info.level) or (info.name or ("#" .. id)),
            level = info.level }
    end
    table.sort(out, function(a, b) return (a.level or 0) < (b.level or 0) end)
    return out
end

-- My characters I can bring: the posting character's faction (an event's faction is
-- the poster's), highest level first, with "Not joining" first. { { id, label } }.
function EventForm.BringChoices()
    local out = { { id = false, label = L.EV_BRING_NONE } }
    local faction = (ns.Store.char or {}).faction
    local list = {}
    for _, item in ipairs(EB().MyCharacters()) do
        local c = item.char
        if not faction or not c.faction or c.faction == faction then list[#list + 1] = item end
    end
    table.sort(list, function(a, b)
        if (a.char.level or 0) ~= (b.char.level or 0) then return (a.char.level or 0) > (b.char.level or 0) end
        return a.key < b.key
    end)
    for _, item in ipairs(list) do
        out[#out + 1] = { id = item.key, label = string.format(L.EV_BRING_ITEM, EB().CharName(item.key, item.char), tonumber(item.char.level) or 0) }
    end
    return out
end

-- The default range for what is picked now.
function EventForm.ApplyDefaults()
    local levels = {}
    for _, id in ipairs(f.quests) do levels[#levels + 1] = questInfo(id).level end
    f.min, f.max = GE.DefaultRange(f.kind, f.dungeon, levels)
    f.slotsOn = f.kind == "dungeon"
    f.slots = GE.DefaultSlots("dungeon")
end

-- The next whole hour after an hour from now, as local time.
local function defaultStart(nowLocal)
    return (math.floor(nowLocal / 3600) + 2) * 3600
end

-- The fields as EventBook.Post takes them.
function EventForm.Fields()
    local title = GE.Clean(f.title, GE.TITLE_MAX)
    return { id = f.id, kind = f.kind, title = title ~= "" and title or nil,
        dungeon = f.kind == "dungeon" and f.dungeon or nil,
        quests = f.kind == "quest" and #f.quests > 0 and f.quests or nil,
        zone = f.kind == "quest" and GE.Clean(f.zone, 60) ~= "" and GE.Clean(f.zone, 60) or nil,
        note = GE.Clean(f.note, GE.NOTE_MAX) ~= "" and GE.Clean(f.note, GE.NOTE_MAX) or nil,
        at = f.localAt + EB().Offset(), min = f.min, max = f.max, rule = f.rule,
        slots = f.slotsOn and f.slots or nil }
end

-- A typed time (D-169): the same day at that hour and minute. Returns true when it was
-- a time; otherwise the last good time stays and the hint says how to type one.
function EventForm.TypeTime(text)
    local h, m = GE.ParseTime(text)
    f.timeBad = h == nil or nil
    if h then
        local t = date("*t", f.localAt)
        f.localAt = time({ year = t.year, month = t.month, day = t.day, hour = h, min = m, sec = 0 })
        if d then d.date.text:SetText(date(L.EV_DAY_FORMAT, f.localAt)) end
    end
    if d then
        d.timeHint:SetText(f.timeBad and L.EV_ERR_TIME or L.EV_FORM_LOCAL)
        W.SetTextRole(d.timeHint, f.timeBad and "bad" or "muted")
    end
    return h ~= nil
end

-- The time box shows the time (not while it is being typed in, unless asked).
function EventForm.ShowTime(force)
    if not (d and d.timeBox) then return end
    if force or not d.timeBox:HasFocus() then
        d.timeBox:SetText(date(L.EV_TIME_FORMAT, f.localAt))
        f.timeBad = nil
        d.timeHint:SetText(L.EV_FORM_LOCAL)
        W.SetTextRole(d.timeHint, "muted")
    end
end

-- The character I bring must be able to join the event as it will be. Returns the
-- reason it cannot, or nil.
function EventForm.BringProblem()
    if not f.bring then return nil end
    local c = (ns.Data.Characters() or {})[f.bring]
    if not c then return L.EV_ERR_GONE end
    local fields = EventForm.Fields()
    local e = { min = fields.min, max = fields.max, rule = fields.rule, faction = (ns.Store.char or {}).faction }
    local fit = GE.Fit(c, e)
    if fit.ok then return nil end
    return string.format(L.EV_BRING_CANNOT, EB().CharName(f.bring, c), GE.FitText(fit, c, e, L))
end

-- Post (or save) the event, then put me on its list with the character I bring, or take
-- me off it ("Not joining"). Returns the event, or nil and a message.
function EventForm.Post()
    if f.timeBad then return nil, L.EV_ERR_TIME end
    local problem = EventForm.BringProblem()
    if problem then return nil, problem end
    local e, err = EB().Post(EventForm.Fields())
    if not e then return nil, err end
    local mine = EB().MySignup(e.id)
    if f.bring then
        if not (mine and mine.status == "in" and mine.key == f.bring and mine.role == f.bringRole) then
            local ok, why = EB().SignUp(e.id, f.bring, f.bringRole or "any")
            if not ok and why then ns.Log.Warn("%s", why) end
        end
    elseif mine and mine.status == "in" then
        EB().Withdraw(e.id)
    end
    return e
end

-- Building -----------------------------------------------------------------------------

local X = 130          -- where the fields start (labels on the left)
EventForm.WIDTH = 560
local rows = {}        -- the form's rows, top to bottom: { frame, shown = fn, height }
local cal              -- the calendar

-- A row of the form: a frame across the dialog, with an optional label on the left.
-- Its widgets are its children, so hiding the row hides them. shown(): whether it
-- takes space now (nil: always).
local function newRow(height, label, shown)
    local r = CreateFrame("Frame", nil, d)
    r:SetHeight(height)
    if label then
        r.label = W.Text(r, "body", "muted")
        r.label:SetPoint("TOPLEFT", 20, -4)
        r.label:SetText(label)
    end
    rows[#rows + 1] = { frame = r, shown = shown, height = height }
    return r
end

local function sectionRow(text)
    local r = newRow(28)
    r.head = W.SectionHead(r, text)
    r.head:SetPoint("TOPLEFT", 16, -8)
    return r
end

-- Place the rows that are shown, one under the other, and fit the dialog's height.
local function layout()
    local y = d.TOP
    for _, row in ipairs(rows) do
        local on = row.shown == nil or row.shown()
        row.frame:SetShown(on)
        if on then
            row.frame:ClearAllPoints()
            row.frame:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -y)
            row.frame:SetPoint("RIGHT", d, "RIGHT", 0, 0)
            y = y + row.height
        end
    end
    d:SetHeight(y + 22 + d.BOTTOM)
end
EventForm.Layout = layout -- for tests

-- The calendar ---------------------------------------------------------------------------

local CELL_W, CELL_H = 34, 24

local function calPick(c)
    local cur = date("*t", f.localAt)
    f.localAt = time({ year = c.y, month = c.m, day = c.d, hour = cur.hour, min = cur.min })
    cal:Hide()
    EventForm.Refresh()
end

function EventForm.RefreshCalendar()
    if not cal or not cal:IsShown() then return end
    local g = ns.EventsModel.MonthGrid(cal.year, cal.month, time, date)
    cal.year, cal.month = g.year, g.month
    cal.title:SetText(g.title)
    for i, name in ipairs(g.days) do cal.names[i]:SetText(ns.Format.Upper(name)) end
    local today = date("%Y-%m-%d")
    for i, b in ipairs(cal.cells) do
        local c = g.cells[i]
        local key = string.format("%04d-%02d-%02d", c.y, c.m, c.d)
        local past = key < today
        local picked = ns.EventsModel.SameDay(c.at, f.localAt, date)
        b.cell = c
        b.past = past
        b.text:SetText(tostring(c.d))
        W.SetTextRole(b.text, picked and "heading" or (past or not c.inMonth) and "muted" or "text")
        b.pick:SetShown(picked)
        b.today:SetShown(key == today)
        b.text:SetAlpha(past and 0.45 or 1)
    end
end

local function buildCalendar(anchor)
    cal = CreateFrame("Frame", nil, d)
    cal:SetFrameLevel((tonumber(d:GetFrameLevel()) or 1) + 30)
    cal:SetSize(7 * CELL_W + 16, 30 + 18 + 6 * CELL_H + 40)
    cal:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
    cal:EnableMouse(true)
    W.Background(cal, "bg", 1)
    W.Border(cal, "border", 1)
    cal.prev = W.Button(cal, "<", 24, 20, function()
        cal.month = cal.month - 1
        if cal.month < 1 then cal.month, cal.year = 12, cal.year - 1 end
        EventForm.RefreshCalendar()
    end)
    cal.prev:SetPoint("TOPLEFT", 8, -6)
    cal.next = W.Button(cal, ">", 24, 20, function()
        cal.month = cal.month + 1
        if cal.month > 12 then cal.month, cal.year = 1, cal.year + 1 end
        EventForm.RefreshCalendar()
    end)
    cal.next:SetPoint("TOPRIGHT", -8, -6)
    cal.title = W.Text(cal, "body", "heading")
    cal.title:SetPoint("TOP", 0, -9)
    cal.title:SetJustifyH("CENTER")
    cal.names, cal.cells = {}, {}
    for i = 1, 7 do
        local t = W.Text(cal, "small", "section")
        t:SetPoint("TOPLEFT", 8 + (i - 1) * CELL_W, -34)
        t:SetWidth(CELL_W)
        t:SetJustifyH("CENTER")
        cal.names[i] = t
    end
    for i = 1, 42 do
        local b = CreateFrame("Button", nil, cal)
        b:SetSize(CELL_W - 2, CELL_H - 2)
        b:SetPoint("TOPLEFT", 9 + ((i - 1) % 7) * CELL_W, -50 - math.floor((i - 1) / 7) * CELL_H)
        b.hover = W.Background(b, "rowAlt")
        b.pick = W.Background(b, "accent", 0.45)
        b.pick:Hide()
        -- Today: a bar under the number (a shape, not only a colour).
        b.today = b:CreateTexture(nil, "ARTWORK")
        b.today:SetHeight(2)
        b.today:SetPoint("BOTTOMLEFT", 6, 2)
        b.today:SetPoint("BOTTOMRIGHT", -6, 2)
        W.Fill(b.today, "section")
        b.today:Hide()
        b.text = W.Text(b, "body", "text")
        b.text:SetPoint("CENTER", 0, 1)
        b.text:SetJustifyH("CENTER")
        b:SetScript("OnClick", function(self)
            if self.cell and not self.past then calPick(self.cell) end
        end)
        cal.cells[i] = b
    end
    cal.today = W.Button(cal, L.EV_CAL_TODAY, 80, 22, function()
        local now = date("*t")
        cal.year, cal.month = now.year, now.month
        calPick({ y = now.year, m = now.month, d = now.day })
    end)
    cal.today:SetPoint("BOTTOMLEFT", 8, 8)
    cal.close = W.Button(cal, L.CLOSE, 80, 22, function() cal:Hide() end)
    cal.close:SetPoint("BOTTOMRIGHT", -8, 8)
    cal:Hide()
end

function EventForm.ToggleCalendar()
    if not cal then return end
    if cal:IsShown() then cal:Hide() return end
    local t = date("*t", f.localAt)
    cal.year, cal.month = t.year, t.month
    cal:Show()
    EventForm.RefreshCalendar()
end
function EventForm.Calendar() return cal end

-- Building -----------------------------------------------------------------------------

local function build()
    d = W.Dialog("FellowshipLedgerEventForm", EventForm.WIDTH, 600)
    d.sub:SetText(L.EV_FORM_SUB)
    rows = {}
    local isQuest = function() return f.kind == "quest" end

    -- What
    sectionRow(L.EV_SECTION_WHAT)
    local r = newRow(32, L.EV_FORM_KIND)
    d.kind = W.Segmented(r, { { id = "dungeon", label = L.EV_KIND_DUNGEON, width = 100 }, { id = "quest", label = L.EV_KIND_QUEST, width = 100 },
        { id = "free", label = L.EV_KIND_FREE, width = 100 } }, function(id)
        f.kind = id
        EventForm.ApplyDefaults()
        EventForm.Refresh()
    end, 22)
    d.kind:SetPoint("TOPLEFT", X, 0)

    r = newRow(32, L.EV_FORM_DUNGEON, function() return f.kind == "dungeon" end)
    d.dungeon = W.Choice(r, 300, EventForm.Dungeons, function() return f.dungeon end, function(id)
        f.dungeon = id
        EventForm.ApplyDefaults()
        EventForm.Refresh()
    end)
    d.dungeon:SetPoint("TOPLEFT", X, 0)

    r = newRow(28, L.EV_FORM_QUESTS, isQuest)
    d.quest = W.Choice(r, 250, EventForm.LogQuests, function() return f.pick end, function(id) f.pick = id end)
    d.quest:SetPoint("TOPLEFT", X, 0)
    d.addQuest = W.Button(r, L.EV_FORM_ADD, 66, 22, function()
        if f.pick and #f.quests < EventForm.MAX_QUESTS then
            local have = false
            for _, q in ipairs(f.quests) do if q == f.pick then have = true end end
            if not have then f.quests[#f.quests + 1] = f.pick end
            EventForm.ApplyDefaults()
            EventForm.Refresh()
        end
    end)
    d.addQuest:SetPoint("LEFT", d.quest, "RIGHT", 6, 0)
    d.clearQuests = W.Button(r, L.EV_FORM_CLEAR, 66, 22, function()
        f.quests = {}
        EventForm.ApplyDefaults()
        EventForm.Refresh()
    end)
    d.clearQuests:SetPoint("LEFT", d.addQuest, "RIGHT", 6, 0)
    r = newRow(22, nil, isQuest)
    d.questList = W.Text(r, "small", "text")
    d.questList:SetPoint("TOPLEFT", X, -2)
    d.questList:SetWidth(EventForm.WIDTH - X - 20)
    d.questList:SetWordWrap(false)

    r = newRow(32, L.EV_FORM_ZONE, isQuest)
    d.zone = W.Input(r, 300, 60, function(t) f.zone = t end)
    d.zone:SetPoint("TOPLEFT", X, 0)

    r = newRow(32, L.EV_FORM_TITLE)
    d.titleBox = W.Input(r, EventForm.WIDTH - X - 20, GE.TITLE_MAX, function(t) f.title = t end)
    d.titleBox:SetPoint("TOPLEFT", X, 0)
    r = newRow(34, L.EV_FORM_NOTE)
    d.note = W.Input(r, EventForm.WIDTH - X - 20, GE.NOTE_MAX, function(t) f.note = t end)
    d.note:SetPoint("TOPLEFT", X, 0)

    -- When
    sectionRow(L.EV_SECTION_WHEN)
    r = newRow(30, L.EV_FORM_DAY)
    d.date = W.Button(r, "", 150, 22, function() EventForm.ToggleCalendar() end)
    d.date:SetPoint("TOPLEFT", X, 0)
    d.date.text:ClearAllPoints()
    d.date.text:SetPoint("LEFT", 8, 0)
    d.date.text:SetJustifyH("LEFT")
    d.date.arrow = W.Text(d.date, "small", "muted")
    d.date.arrow:SetPoint("RIGHT", -6, 0)
    d.date.arrow:SetText(L.EV_CAL_OPEN)
    d.timeLabel = W.Text(r, "body", "muted")
    d.timeLabel:SetPoint("LEFT", d.date, "RIGHT", 18, 0)
    d.timeLabel:SetText(L.EV_FORM_TIME)
    d.time = W.Stepper(r, 140, function() return date(L.EV_TIME_FORMAT, f.localAt) end,
        function(n)
            f.localAt = f.localAt + n * EventForm.TIME_STEP
            EventForm.Refresh()
        end)
    d.time:SetPoint("LEFT", d.timeLabel, "RIGHT", 10, 0)
    -- The time can be typed (D-169): a box in place of the stepper's text, read as it is
    -- typed; the arrows still step it. A time it cannot read keeps the last good one.
    d.time.text:Hide()
    d.timeBox = W.Input(d.time, 140 - 52, 12, function(text) EventForm.TypeTime(text) end)
    d.timeBox:SetPoint("LEFT", d.time.minus, "RIGHT", 4, 0)
    d.timeBox:SetPoint("RIGHT", d.time.plus, "LEFT", -4, 0)
    d.timeBox:SetJustifyH("CENTER")
    d.timeBox:SetScript("OnEditFocusLost", function() EventForm.ShowTime() end)
    d.timeBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    local stepperRefresh = d.time.Refresh
    function d.time:Refresh()
        stepperRefresh(self)
        f.timeBad = nil
        EventForm.ShowTime()
    end
    r = newRow(22)
    d.timeHint = W.Text(r, "small", "muted")
    d.timeHint:SetPoint("TOPLEFT", X, -2)
    d.timeHint:SetWidth(EventForm.WIDTH - X - 20)
    d.timeHint:SetText(L.EV_FORM_LOCAL)

    -- Who
    sectionRow(L.EV_SECTION_WHO)
    r = newRow(30, L.EV_FORM_LEVELS)
    d.minLevel = W.Stepper(r, 110, function() return f.min and tostring(f.min) or L.EV_FORM_NONE end, function(n)
        f.min = math.max(1, math.min(f.max or 80, (f.min or f.max or 10) + n))
    end)
    d.minLevel:SetPoint("TOPLEFT", X, 0)
    d.dash = W.Text(r, "body", "muted")
    d.dash:SetPoint("LEFT", d.minLevel, "RIGHT", 4, 0)
    d.dash:SetText("-")
    d.maxLevel = W.Stepper(r, 110, function() return f.max and tostring(f.max) or L.EV_FORM_NONE end, function(n)
        f.max = math.max(f.min or 1, (f.max or f.min or 10) + n)
    end)
    d.maxLevel:SetPoint("LEFT", d.minLevel, "RIGHT", 14, 0)
    d.noLevels = W.Button(r, L.EV_FORM_ANY_LEVEL, 70, 22, function()
        f.min, f.max = nil, nil
        EventForm.Refresh()
    end)
    d.noLevels:SetPoint("LEFT", d.maxLevel, "RIGHT", 10, 0)
    r = newRow(26)
    d.rule = W.Toggle(r, L.EV_FORM_AT_LEVEL, function() return f.rule == "at" end, function(v) f.rule = v and "at" or "any" end, 380)
    d.rule:SetPoint("TOPLEFT", X, 0)
    r = newRow(26, L.EV_FORM_ROLES)
    d.slotsOn = W.Toggle(r, L.EV_FORM_SLOTS, function() return f.slotsOn end, function(v)
        f.slotsOn = v
        EventForm.Refresh()
    end, 300)
    d.slotsOn:SetPoint("TOPLEFT", X, 0)
    r = newRow(30, nil, function() return f.slotsOn end)
    d.slotSteppers = {}
    for i, role in ipairs(GE.ROLES) do
        local st = W.Stepper(r, 128, function() return string.format("%d %s", (f.slots or {})[role] or 0, L["EV_ROLE_" .. role:upper()]) end,
            function(n)
                f.slots = f.slots or {}
                f.slots[role] = math.max(0, math.min(10, (f.slots[role] or 0) + (n > 0 and 1 or -1)))
            end)
        st:SetPoint("TOPLEFT", X + (i - 1) * 134, 0)
        d.slotSteppers[role] = st
    end
    r = newRow(32, L.EV_FORM_BRING)
    d.bring = W.Choice(r, 300, EventForm.BringChoices, function() return f.bring or false end, function(id)
        f.bring = id or nil
        EventForm.Refresh()
    end)
    d.bring:SetPoint("TOPLEFT", X, 0)
    r = newRow(30, nil, function() return f.bring ~= nil end)
    d.bringRole = W.Segmented(r, { { id = "tank", label = L.EV_ROLE_TANK, width = 72 }, { id = "healer", label = L.EV_ROLE_HEALER, width = 72 },
        { id = "dps", label = L.EV_ROLE_DPS, width = 72 }, { id = "any", label = L.EV_ROLE_ANY, width = 84 } }, function(id)
        f.bringRole = id
        d.bringRole:Select(id)
    end, 22)
    d.bringRole:SetPoint("TOPLEFT", X, 0)

    buildCalendar(d.date)

    -- Footer
    d.error = W.Text(d, "small", "bad")
    d.error:SetPoint("BOTTOMLEFT", 20, W.DIALOG_FOOT_H + 8)
    d.error:SetPoint("RIGHT", -20, 0)
    d.post = W.Button(d, L.EV_POST, 150, 26, function()
        local e, err = EventForm.Post()
        if e then
            d:Hide()
            if ns.EventsTab then ns.EventsTab.Open(e.id) end
        else
            d.error:SetText(err or L.EV_ERR_INCOMPLETE)
        end
    end)
    d.post:SetPoint("BOTTOMLEFT", 16, 10)
    d.cancel = W.Button(d, L.CANCEL, 120, 26, function() d:Hide() end)
    d.cancel:SetPoint("BOTTOMRIGHT", -16, 10)
    d:SetScript("OnHide", function() if cal then cal:Hide() end end)
end

function EventForm.Refresh()
    if not d then return end
    d.kind:Select(f.kind)
    d.dungeon:Refresh()
    d.quest:Refresh()
    local names = {}
    for _, id in ipairs(f.quests) do
        local info = questInfo(id)
        names[#names + 1] = info.name or ("#" .. id)
    end
    d.questList:SetText(#names > 0 and table.concat(names, ", ") or L.EV_FORM_NO_QUESTS)
    W.SetTextRole(d.questList, #names > 0 and "text" or "muted")
    d.titleBox:SetText(f.title or "")
    d.note:SetText(f.note or "")
    d.zone:SetText(f.zone or "")
    d.date.text:SetText(date(L.EV_DAY_FORMAT, f.localAt))
    d.time:Refresh()
    d.minLevel:Refresh()
    d.maxLevel:Refresh()
    d.rule:Refresh()
    d.slotsOn:Refresh()
    for _, st in pairs(d.slotSteppers) do st:Refresh() end
    d.bring:Refresh()
    d.bringRole:Select(f.bringRole or "any")
    d.error:SetText("")
    d.title:SetText(f.id and L.EV_FORM_EDIT_TITLE or L.EV_FORM_TITLE_NEW)
    d.post.text:SetText(f.id and L.EV_SAVE or L.EV_POST)
    layout()
    EventForm.RefreshCalendar()
end

-- Open the form: empty for a new event, or filled with one of mine (id).
function EventForm.Open(id)
    if not d then
        local ok, err = pcall(build)
        if not ok then
            ns.Log.Warn(L.WINDOW_FAILED, tostring(err))
            d = nil
            return
        end
    end
    for k in pairs(f) do f[k] = nil end
    local e = id and EB().Book().events[id]
    if e and e.owner == EB().Me() then
        f.id, f.kind, f.title, f.dungeon, f.zone, f.note = e.id, e.kind, e.title, e.dungeon, e.zone, e.note
        f.quests = { unpack(e.quests or {}) }
        f.localAt = e.at - EB().Offset()
        f.min, f.max, f.rule = e.min, e.max, e.rule
        f.slotsOn = e.slots ~= nil
        f.slots = e.slots and { tank = e.slots.tank, healer = e.slots.healer, dps = e.slots.dps } or GE.DefaultSlots("dungeon")
        local mine = EB().MySignup(e.id)
        if mine and mine.status == "in" then f.bring, f.bringRole = mine.key, mine.role end
    else
        f.kind, f.quests, f.rule = "dungeon", {}, "any"
        f.localAt = defaultStart(time())
        local char = ns.Store.char
        local fitting = char and char.level and ns.DungeonLevels.InRange(char.level) or {}
        f.dungeon = fitting[1] or EventForm.Dungeons()[1].id
        EventForm.ApplyDefaults()
        -- I bring the character I am on, by default.
        if ns.Store.key and (ns.Data.Characters() or {})[ns.Store.key] then f.bring = ns.Store.key end
        f.bringRole = "dps"
    end
    if cal then cal:Hide() end
    EventForm.Refresh()
    d:Show()
end

function EventForm.Frame() return d end
