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

EventForm.TIME_STEP = 900 -- the time moves by 15 minutes (shift: 10 steps)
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

local LABEL_W = 110
local function row(parent, y, label)
    local t = W.Text(parent, "body", "muted")
    t:SetPoint("TOPLEFT", 16, y - 4)
    t:SetText(label)
    return t
end

local function build()
    d = CreateFrame("Frame", "FellowshipLedgerEventForm", UIParent)
    d:SetSize(520, 560)
    d:SetPoint("CENTER", 0, 40)
    d:SetFrameStrata("FULLSCREEN_DIALOG")
    d:EnableMouse(true)
    d:SetMovable(true)
    d:RegisterForDrag("LeftButton")
    d:SetScript("OnDragStart", d.StartMoving)
    d:SetScript("OnDragStop", d.StopMovingOrSizing)
    W.Background(d, "bg", 1)
    W.Border(d, "border", 2)
    d.title = W.Text(d, "heading", "heading")
    d.title:SetPoint("TOPLEFT", 16, -14)
    local x = 16 + LABEL_W
    local y = -44

    row(d, y, L.EV_FORM_KIND)
    d.kind = W.Segmented(d, { { id = "dungeon", label = L.EV_KIND_DUNGEON, width = 90 }, { id = "quest", label = L.EV_KIND_QUEST, width = 110 },
        { id = "free", label = L.EV_KIND_FREE, width = 90 } }, function(id)
        f.kind = id
        EventForm.ApplyDefaults()
        EventForm.Refresh()
    end, 22)
    d.kind:SetPoint("TOPLEFT", x, y)
    y = y - 32

    d.whatLabel = row(d, y, L.EV_FORM_DUNGEON)
    d.dungeon = W.Choice(d, 260, EventForm.Dungeons, function() return f.dungeon end, function(id)
        f.dungeon = id
        EventForm.ApplyDefaults()
        EventForm.Refresh()
    end)
    d.dungeon:SetPoint("TOPLEFT", x, y)
    d.quest = W.Choice(d, 230, EventForm.LogQuests, function() return f.pick end, function(id) f.pick = id end)
    d.quest:SetPoint("TOPLEFT", x, y)
    d.addQuest = W.Button(d, L.EV_FORM_ADD, 60, 22, function()
        if f.pick and #f.quests < EventForm.MAX_QUESTS then
            local have = false
            for _, q in ipairs(f.quests) do if q == f.pick then have = true end end
            if not have then f.quests[#f.quests + 1] = f.pick end
            EventForm.ApplyDefaults()
            EventForm.Refresh()
        end
    end)
    d.addQuest:SetPoint("LEFT", d.quest, "RIGHT", 6, 0)
    d.clearQuests = W.Button(d, L.EV_FORM_CLEAR, 60, 22, function()
        f.quests = {}
        EventForm.ApplyDefaults()
        EventForm.Refresh()
    end)
    d.clearQuests:SetPoint("LEFT", d.addQuest, "RIGHT", 6, 0)
    y = y - 26
    d.questList = W.Text(d, "small", "text")
    d.questList:SetPoint("TOPLEFT", x, y)
    d.questList:SetWidth(380)
    d.questList:SetWordWrap(true)
    y = y - 22

    d.zoneLabel = row(d, y, L.EV_FORM_ZONE)
    d.zone = W.Input(d, 260, 60, function(t) f.zone = t end)
    d.zone:SetPoint("TOPLEFT", x, y)
    y = y - 30

    row(d, y, L.EV_FORM_TITLE)
    d.titleBox = W.Input(d, 370, GE.TITLE_MAX, function(t) f.title = t end)
    d.titleBox:SetPoint("TOPLEFT", x, y)
    y = y - 30
    row(d, y, L.EV_FORM_NOTE)
    d.note = W.Input(d, 370, GE.NOTE_MAX, function(t) f.note = t end)
    d.note:SetPoint("TOPLEFT", x, y)
    y = y - 34

    row(d, y, L.EV_FORM_DAY)
    d.day = W.Stepper(d, 220, function() return date(L.EV_DAY_FORMAT, f.localAt) end, function(n) f.localAt = f.localAt + n * 86400 end)
    d.day:SetPoint("TOPLEFT", x, y)
    y = y - 28
    row(d, y, L.EV_FORM_TIME)
    d.time = W.Stepper(d, 220, function() return date(L.EV_TIME_FORMAT, f.localAt) end,
        function(n) f.localAt = f.localAt + n * EventForm.TIME_STEP end)
    d.time:SetPoint("TOPLEFT", x, y)
    y = y - 26
    d.timeHint = W.Text(d, "small", "muted")
    d.timeHint:SetPoint("TOPLEFT", x, y)
    d.timeHint:SetWidth(370)
    d.timeHint:SetJustifyH("LEFT")
    d.timeHint:SetText(L.EV_FORM_LOCAL)
    y = y - 22

    row(d, y, L.EV_FORM_LEVELS)
    d.minLevel = W.Stepper(d, 110, function() return f.min and tostring(f.min) or L.EV_FORM_NONE end, function(n)
        f.min = math.max(1, math.min(f.max or 80, (f.min or f.max or 10) + n))
    end)
    d.minLevel:SetPoint("TOPLEFT", x, y)
    d.maxLevel = W.Stepper(d, 110, function() return f.max and tostring(f.max) or L.EV_FORM_NONE end, function(n)
        f.max = math.max(f.min or 1, (f.max or f.min or 10) + n)
    end)
    d.maxLevel:SetPoint("LEFT", d.minLevel, "RIGHT", 10, 0)
    d.noLevels = W.Button(d, L.EV_FORM_ANY_LEVEL, 80, 22, function()
        f.min, f.max = nil, nil
        EventForm.Refresh()
    end)
    d.noLevels:SetPoint("LEFT", d.maxLevel, "RIGHT", 10, 0)
    y = y - 28
    d.rule = W.Toggle(d, L.EV_FORM_AT_LEVEL, function() return f.rule == "at" end, function(v) f.rule = v and "at" or "any" end, 360)
    d.rule:SetPoint("TOPLEFT", x, y)
    y = y - 30

    row(d, y, L.EV_FORM_ROLES)
    d.slotsOn = W.Toggle(d, L.EV_FORM_SLOTS, function() return f.slotsOn end, function(v)
        f.slotsOn = v
        EventForm.Refresh()
    end, 200)
    d.slotsOn:SetPoint("TOPLEFT", x, y)
    y = y - 24
    d.slotSteppers = {}
    for i, role in ipairs(GE.ROLES) do
        local s = W.Stepper(d, 120, function() return string.format("%d %s", (f.slots or {})[role] or 0, L["EV_ROLE_" .. role:upper()]) end,
            function(n)
                f.slots = f.slots or {}
                f.slots[role] = math.max(0, math.min(10, (f.slots[role] or 0) + (n > 0 and 1 or -1)))
            end)
        s:SetPoint("TOPLEFT", x + (i - 1) * 126, y)
        d.slotSteppers[role] = s
    end
    y = y - 32

    row(d, y, L.EV_FORM_BRING)
    d.bring = W.Choice(d, 260, EventForm.BringChoices, function() return f.bring or false end, function(id)
        f.bring = id or nil
        EventForm.Refresh()
    end)
    d.bring:SetPoint("TOPLEFT", x, y)
    y = y - 28
    d.bringRole = W.Segmented(d, { { id = "tank", label = L.EV_ROLE_TANK, width = 70 }, { id = "healer", label = L.EV_ROLE_HEALER, width = 70 },
        { id = "dps", label = L.EV_ROLE_DPS, width = 70 }, { id = "any", label = L.EV_ROLE_ANY, width = 80 } }, function(id)
        f.bringRole = id
        d.bringRole:Select(id)
    end, 22)
    d.bringRole:SetPoint("TOPLEFT", x, y)
    y = y - 30
    d.error = W.Text(d, "small", "bad")
    d.error:SetPoint("TOPLEFT", 16, y)
    d.error:SetPoint("RIGHT", -16, 0)

    d.post = W.Button(d, L.EV_POST, 140, 24, function()
        local e, err = EventForm.Post()
        if e then
            d:Hide()
            if ns.EventsTab then ns.EventsTab.Open(e.id) end
        else
            d.error:SetText(err or L.EV_ERR_INCOMPLETE)
        end
    end)
    d.post:SetPoint("BOTTOMLEFT", 16, 14)
    d.cancel = W.Button(d, L.CANCEL, 120, 24, function() d:Hide() end)
    d.cancel:SetPoint("BOTTOMRIGHT", -16, 14)
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "FellowshipLedgerEventForm") end
    d:Hide()
end

function EventForm.Refresh()
    if not d then return end
    d.kind:Select(f.kind)
    local isDungeon, isQuest = f.kind == "dungeon", f.kind == "quest"
    d.whatLabel:SetText(isDungeon and L.EV_FORM_DUNGEON or isQuest and L.EV_FORM_QUESTS or "")
    d.dungeon:SetShown(isDungeon)
    d.dungeon:Refresh()
    d.quest:SetShown(isQuest)
    d.quest:Refresh()
    d.addQuest:SetShown(isQuest)
    d.clearQuests:SetShown(isQuest)
    local names = {}
    for _, id in ipairs(f.quests) do
        local info = questInfo(id)
        names[#names + 1] = info.name or ("#" .. id)
    end
    d.questList:SetText(isQuest and (#names > 0 and table.concat(names, ", ") or L.EV_FORM_NO_QUESTS) or "")
    d.zoneLabel:SetShown(isQuest)
    d.zone:SetShown(isQuest)
    d.titleBox:SetText(f.title or "")
    d.note:SetText(f.note or "")
    d.zone:SetText(f.zone or "")
    d.day:Refresh()
    d.time:Refresh()
    d.minLevel:Refresh()
    d.maxLevel:Refresh()
    d.rule:Refresh()
    d.slotsOn:Refresh()
    for _, s in pairs(d.slotSteppers) do
        s:Refresh()
        s:SetShown(f.slotsOn)
    end
    d.bring:Refresh()
    d.bringRole:SetShown(f.bring ~= nil)
    d.bringRole:Select(f.bringRole or "any")
    d.error:SetText("")
    d.title:SetText(f.id and L.EV_FORM_EDIT_TITLE or L.EV_FORM_TITLE_NEW)
    d.post.text:SetText(f.id and L.EV_SAVE or L.EV_POST)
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
    EventForm.Refresh()
    d:Show()
end

function EventForm.Frame() return d end
