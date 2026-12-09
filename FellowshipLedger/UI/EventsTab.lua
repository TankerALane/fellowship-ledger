-- UI/EventsTab.lua
-- The Events tab (2.0.0, D-157): Upcoming and Past. On the left the list, on the right
-- the event that is open: when (in your local time), who made it, the level range, the
-- sign-ups by role and what you can do (sign up, change, withdraw; for your own events
-- edit, cancel, group up and confirm). "New event" opens the posting form.
-- Upcoming shows events of factions you play ("My factions"), or all of them ("All",
-- the others marked "Horde only"). Past can be narrowed to one friend.

local _, ns = ...
local L = ns.L
local W = ns.Widgets
local GE, EM = ns.GroupEvents, ns.EventsModel

local EventsTab = {}
ns.EventsTab = EventsTab

local state = { view = "upcoming", filter = "mine", friend = nil, selected = nil }
local ui = { rows = {}, lines = {}, actions = {} }
EventsTab.state, EventsTab.ui = state, ui -- for tests

EventsTab.LIST_W = 340

local function EB() return ns.EventBook end

-- The context EventsModel reads.
function EventsTab.Context()
    local eb = EB()
    return { book = eb.Book(), now = eb.ServerNow(), offset = eb.Offset(), me = eb.Me(), L = L, date = date,
        name = eb.Name, by = eb.ByText, myFactions = eb.MyFactions(),
        friendName = function(ledger)
            if ledger == eb.Me() then return nil end
            local _, f = eb.FriendBy(ledger)
            return f and f.name or nil
        end }
end

-- Past events narrowed to one friend: those they made or came to.
local function friendFilter()
    if not state.friend then return nil end
    local ledger = state.friend
    return function(e, k)
        if e.owner == ledger then return true end
        for _, s in pairs(EB().Book().signups[e.id] or {}) do
            if s.signer == ledger and s.status == "in" then
                for _, c in ipairs(k.came or {}) do if c.key == s.key then return true end end
            end
        end
        return false
    end
end

-- The rows of the list shown now: { row, event }.
function EventsTab.Rows()
    local ctx = EventsTab.Context()
    local out = {}
    if state.view == "past" then
        for _, item in ipairs(GE.Past(ctx.book, friendFilter())) do out[#out + 1] = { row = EM.PastRow(item, ctx), event = item.event } end
    else
        for _, item in ipairs(GE.Upcoming(ctx.book, ctx.now, state.filter, ctx.myFactions)) do
            out[#out + 1] = { row = EM.UpcomingRow(item, ctx), event = item.event }
        end
    end
    return out, ctx
end

-- Friends for the Past filter: everyone who made or came to a past event.
local function pastFriends()
    local items = { { id = false, label = L.EV_FILTER_EVERYONE } }
    local seen = {}
    for id, f in pairs(ns.Data.Friends() or {}) do
        local ledger = EB().FriendLedger(id, f)
        if ledger and not seen[ledger] then
            seen[ledger] = true
            items[#items + 1] = { id = ledger, label = f.name or id }
        end
    end
    table.sort(items, function(a, b)
        if a.id == false then return true end
        if b.id == false then return false end
        return a.label < b.label
    end)
    return items
end

-- "Fen and Wren use an older Fellowship Ledger and won't see events until they update."
function EventsTab.OlderText(names)
    if #names == 0 then return nil end
    local who
    if #names == 1 then who = names[1]
    elseif #names <= 3 then who = string.format(L.EV_OLDER_AND, table.concat(names, ", ", 1, #names - 1), names[#names])
    else who = string.format(L.EV_OLDER_MANY, #names) end
    return string.format(#names == 1 and L.EV_OLDER_ONE or L.EV_OLDER, who)
end

-- What I can do with the open event: { { label, fn } }.
function EventsTab.Actions(e)
    local eb, out = EB(), {}
    if not e then return out end
    local book = eb.Book()
    local mine = e.owner == eb.Me()
    local confirmed = book.confirms[e.id] ~= nil
    local now = eb.ServerNow()
    if e.status == "open" and not confirmed and now < e.at + GE.START_LATE then
        local s = eb.MySignup(e.id)
        local isIn = s and s.status == "in"
        out[#out + 1] = { label = isIn and L.EV_CHANGE or L.EV_SIGN_UP, fn = function() ns.EventSignup.Open(e.id) end }
        if isIn then out[#out + 1] = { label = L.EV_WITHDRAW, fn = function() eb.Withdraw(e.id) end } end
    end
    if mine and e.status == "open" and not confirmed then
        if now < e.at + GE.START_LATE then
            out[#out + 1] = { label = L.EV_EDIT, fn = function() ns.EventForm.Open(e.id) end }
            out[#out + 1] = { label = L.EV_GROUP_UP, fn = function() ns.EventStart.ShowStart(e) end }
            out[#out + 1] = { label = L.EV_CANCEL_EVENT, fn = function()
                W.Confirm(string.format(L.EV_CANCEL_CONFIRM, eb.Name(e)), L.EV_CANCEL_EVENT, L.CANCEL, function() eb.Cancel(e.id) end)
            end }
        end
        if now >= e.at then out[#out + 1] = { label = L.EV_ASK_BUTTON, fn = function() ns.EventStart.Ask(e) end } end
    end
    return out
end

-- Building ---------------------------------------------------------------------------

EventsTab.ROW_H = 72
EventsTab.ROW_GAP = 6
EventsTab.CHIP_W = 44
EventsTab.TILE_H = 50
EventsTab.PERSON_H = 22

local function tint(tex, role, alpha)
    local c = W.Color(role)
    tex:SetColorTexture(c[1], c[2], c[3], alpha or 1)
end

-- A row of the list: a stripe at the left edge, the date block, three lines of text
-- and a tag at the top right.
local function makeRow(parent)
    local r = CreateFrame("Button", nil, parent)
    r:SetHeight(EventsTab.ROW_H)
    r.bg = W.Background(r, "rowAlt")
    r.sel = W.Background(r, "accent", 0.14)
    r.sel:Hide()
    r.stripe = r:CreateTexture(nil, "ARTWORK")
    r.stripe:SetPoint("TOPLEFT", 0, 0)
    r.stripe:SetPoint("BOTTOMLEFT", 0, 0)
    r.stripe:SetWidth(3)
    r.chip = CreateFrame("Frame", nil, r)
    r.chip:SetSize(EventsTab.CHIP_W, EventsTab.ROW_H - 14)
    r.chip:SetPoint("LEFT", 10, 0)
    W.Background(r.chip, "panel")
    W.Border(r.chip, "rule", 1)
    r.dow = W.Text(r.chip, "small", "section")
    r.dow:SetPoint("TOP", 0, -4)
    r.dow:SetJustifyH("CENTER")
    r.day = W.Text(r.chip, "large", "heading")
    r.day:SetPoint("CENTER", 0, -1)
    r.day:SetJustifyH("CENTER")
    r.mon = W.Text(r.chip, "small", "muted")
    r.mon:SetPoint("BOTTOM", 0, 4)
    r.mon:SetJustifyH("CENTER")
    r.tag = W.Tag(r)
    r.tag:SetPoint("TOPRIGHT", -8, -9)
    local left = 10 + EventsTab.CHIP_W + 10
    r.title = W.Text(r, "body", "heading")
    r.title:SetPoint("TOPLEFT", left, -7)
    r.title:SetPoint("RIGHT", r.tag, "LEFT", -6, 0)
    r.title:SetWordWrap(false)
    r.sub = W.Text(r, "small", "text")
    r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -4)
    r.sub:SetPoint("RIGHT", -8, 0)
    r.sub:SetWordWrap(false)
    r.slots = W.Text(r, "small", "muted")
    r.slots:SetPoint("TOPLEFT", r.sub, "BOTTOMLEFT", 0, -3)
    r.slots:SetPoint("RIGHT", -8, 0)
    r.slots:SetWordWrap(false)
    r.marks = W.Text(r, "small", "muted")
    r.marks:SetPoint("TOPLEFT", r.slots, "BOTTOMLEFT", 0, -3)
    r.marks:SetPoint("RIGHT", -8, 0)
    r.marks:SetWordWrap(false)
    r:SetScript("OnClick", function(self)
        state.selected = self.id
        EventsTab.Refresh()
    end)
    return r
end

local function fillRow(r, row, on)
    r.id = row.id
    r.title:SetText(row.title)
    r.sub:SetText(row.sub)
    r.slots:SetText(row.slots ~= "" and row.slots or "")
    r.marks:SetText(row.marks or "")
    local c = row.chip or {}
    r.dow:SetText(ns.Format.Upper(c.dow or ""))
    r.day:SetText(c.day or "")
    r.mon:SetText(ns.Format.Upper(c.mon or ""))
    W.SetTextRole(r.title, row.greyed and "muted" or "heading")
    W.SetTextRole(r.sub, row.greyed and "muted" or "text")
    W.SetTextRole(r.day, row.greyed and "muted" or "heading")
    tint(r.stripe, row.stripe or "rule", row.greyed and 0.5 or 1)
    if row.tag then
        r.tag:SetLabel(row.tag)
        W.SetTextRole(r.tag.text, row.stripe == "good" and "good" or row.stripe == "bad" and "bad" or "section")
        r.tag:Show()
    else
        r.tag:Hide()
    end
    r.sel:SetShown(on)
end

-- A tile on the right: a small title, a value and a grey line.
local function makeTile(parent)
    local t = CreateFrame("Frame", nil, parent)
    t:SetHeight(EventsTab.TILE_H)
    W.Background(t, "rowAlt")
    W.Border(t, "rule", 1)
    t.label = W.Text(t, "small", "section")
    t.label:SetPoint("TOPLEFT", 8, -6)
    t.value = W.Text(t, "body", "text")
    t.value:SetPoint("TOPLEFT", t.label, "BOTTOMLEFT", 0, -3)
    t.value:SetPoint("RIGHT", -8, 0)
    t.value:SetWordWrap(false)
    t.sub = W.Text(t, "small", "muted")
    t.sub:SetPoint("TOPLEFT", t.value, "BOTTOMLEFT", 0, -2)
    t.sub:SetPoint("RIGHT", -8, 0)
    t.sub:SetWordWrap(false)
    return t
end

-- A line of the roster: a person (name in class colour, level and friend on the right)
-- or an open place.
local function makePerson(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetHeight(EventsTab.PERSON_H)
    p.bg = W.Background(p, "rowAlt")
    p.name = W.Text(p, "body", "text")
    p.name:SetPoint("LEFT", 10, 0)
    p.name:SetWordWrap(false)
    p.right = W.Text(p, "small", "muted")
    p.right:SetPoint("RIGHT", -10, 0)
    p.right:SetJustifyH("RIGHT")
    p.name:SetPoint("RIGHT", p.right, "LEFT", -8, 0)
    return p
end

local function build(panel)
    ui.panel = panel
    ui.view = W.Segmented(panel, { { id = "upcoming", label = L.EV_UPCOMING, width = 90 }, { id = "past", label = L.EV_PAST, width = 70 } },
        function(id)
            state.view, state.selected = id, nil
            EventsTab.Refresh()
        end)
    ui.view:SetPoint("TOPLEFT", 4, -2)
    ui.filter = W.Segmented(panel, { { id = "mine", label = L.EV_FILTER_MINE, width = 96 }, { id = "all", label = L.EV_FILTER_ALL, width = 50 } },
        function(id)
            state.filter = id
            EventsTab.Refresh()
        end)
    ui.filter:SetPoint("LEFT", ui.view, "RIGHT", 12, 0)
    ui.friend = W.Choice(panel, 170, pastFriends, function() return state.friend or false end, function(id)
        state.friend = id or nil
        EventsTab.Refresh()
    end)
    ui.friend:SetPoint("LEFT", ui.view, "RIGHT", 12, 0)
    ui.new = W.Button(panel, L.EV_NEW, 110, 22, function() ns.EventForm.Open(nil) end)
    ui.new:SetPoint("TOPRIGHT", -4, -1)

    ui.listScroll, ui.list = W.ScrollArea(panel)
    ui.listScroll:SetPoint("TOPLEFT", 0, -30)
    ui.listScroll:SetPoint("BOTTOMLEFT", 0, 0)
    -- Friends on an older ledger, who see no events (under the list when there are any).
    ui.older = W.Text(panel, "small", "muted")
    ui.older:SetPoint("BOTTOMLEFT", 4, 2)
    ui.older:SetWidth(EventsTab.LIST_W - 8)
    ui.older:SetWordWrap(true)
    ui.older:SetJustifyH("LEFT")
    ui.listScroll:SetWidth(EventsTab.LIST_W)
    ui.list:SetWidth(EventsTab.LIST_W)
    ui.empty = W.Text(ui.list, "body", "muted")
    ui.empty:SetPoint("TOPLEFT", 8, -8)
    ui.empty:SetWidth(EventsTab.LIST_W - 16)
    ui.empty:SetWordWrap(true)

    ui.detail = CreateFrame("Frame", nil, panel)
    ui.detail:SetPoint("TOPLEFT", EventsTab.LIST_W + 10, -30)
    ui.detail:SetPoint("BOTTOMRIGHT", 0, 0)
    W.Background(ui.detail, "panel")
    W.Border(ui.detail, "rule", 1)
    ui.detailScroll, ui.detailContent = W.ScrollArea(ui.detail)
    ui.detailScroll:SetPoint("TOPLEFT", 14, -12)
    ui.detailScroll:SetPoint("BOTTOMRIGHT", -14, 46)
    local c = ui.detailContent
    ui.dTitle = W.Text(c, "heading", "heading")
    ui.dTitle:SetWordWrap(true)
    ui.dMeta = W.Text(c, "small", "muted")
    ui.dMeta:SetWordWrap(true)
    ui.dStatus = W.Text(c, "small", "good")
    ui.dTiles = { makeTile(c), makeTile(c), makeTile(c) }
    ui.dNote = W.Text(c, "body", "text")
    ui.dNote:SetWordWrap(true)
    ui.dHead = W.Text(c, "small", "section")
    ui.dCount = W.Text(c, "small", "muted")
    ui.dCount:SetJustifyH("RIGHT")
    ui.dRule = W.Rule(c, "rule")
    ui.dEmpty = W.Text(c, "body", "muted")
    ui.dEmpty:SetWordWrap(true)
    ui.dExplain = W.Text(c, "small", "muted")
    ui.dExplain:SetWordWrap(true)
    ui.groupHeads, ui.people = {}, {}
    -- The buttons, on a bar along the bottom.
    ui.bar = W.Rule(ui.detail, "rule")
    ui.bar:SetPoint("BOTTOMLEFT", 1, 40)
    ui.bar:SetPoint("BOTTOMRIGHT", -1, 40)
    for i = 1, 5 do
        local btn = W.Button(ui.detail, "", 116, 24)
        btn:SetPoint("BOTTOMLEFT", 12 + (i - 1) * 122, 9)
        btn:Hide()
        ui.actions[i] = btn
    end
end

local function place(region, y, height, x, width)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", x or 0, -y)
    if width then region:SetWidth(width) end
    if height then region:SetHeight(height) end
end

local function textHeight(fs, min)
    local h = tonumber(fs:GetStringHeight()) or 0
    return math.max(min or 12, h)
end

local function showDetail(e, ctx)
    local width = math.max(240, (tonumber(ui.detail:GetWidth()) or 480) - 30)
    ui.detailContent:SetWidth(width)
    for _, h in ipairs(ui.groupHeads) do h.label:Hide(); h.count:Hide() end
    for _, p in ipairs(ui.people) do p:Hide() end
    local shown = e ~= nil
    for _, r in ipairs({ ui.dMeta, ui.dStatus, ui.dNote, ui.dHead, ui.dCount, ui.dRule, ui.dEmpty, ui.dExplain }) do r:Hide() end
    for _, t in ipairs(ui.dTiles) do t:SetShown(shown) end
    local y = 0
    if not e then
        place(ui.dTitle, 0, nil, 0, width)
        W.SetTextStyle(ui.dTitle, "body", "muted")
        ui.dTitle:SetText(state.view == "past" and L.EV_PICK_PAST or L.EV_PICK)
        ui.dTitle:Show()
        ui.detailContent:SetHeight(40)
    else
        local v = EM.View(e, ctx)
        W.SetTextStyle(ui.dTitle, "heading", "heading")
        place(ui.dTitle, y, nil, 0, width)
        ui.dTitle:SetText(v.title)
        ui.dTitle:Show()
        y = y + textHeight(ui.dTitle, 16) + 4
        place(ui.dMeta, y, nil, 0, width)
        ui.dMeta:SetText(v.meta)
        ui.dMeta:Show()
        y = y + textHeight(ui.dMeta) + 4
        if v.status then
            place(ui.dStatus, y, nil, 0, width)
            W.SetTextStyle(ui.dStatus, "small", v.status.role)
            ui.dStatus:SetText(ns.Format.Upper(v.status.text))
            ui.dStatus:Show()
            y = y + textHeight(ui.dStatus) + 4
        end
        y = y + 6
        local gap = 8
        local tw = math.floor((width - 2 * gap) / 3)
        for i, t in ipairs(ui.dTiles) do
            local tile = v.tiles[i] or {}
            place(t, y, EventsTab.TILE_H, (i - 1) * (tw + gap), tw)
            t.label:SetText(ns.Format.Upper(tile.label or ""))
            t.value:SetText(tile.value or "")
            t.sub:SetText(tile.sub or "")
        end
        y = y + EventsTab.TILE_H + 12
        if v.note then
            place(ui.dNote, y, nil, 0, width)
            ui.dNote:SetText(v.note)
            ui.dNote:Show()
            y = y + textHeight(ui.dNote, 14) + 12
        end
        -- Who is in (or who came), by role.
        place(ui.dHead, y, nil, 0)
        ui.dHead:SetText(ns.Format.Upper(v.roster.head or ""))
        ui.dHead:Show()
        ui.dCount:ClearAllPoints()
        ui.dCount:SetPoint("TOPRIGHT", ui.detailContent, "TOPRIGHT", 0, -y)
        ui.dCount:SetText(v.roster.count or "")
        ui.dCount:Show()
        y = y + textHeight(ui.dHead) + 4
        place(ui.dRule, y, 1, 0, width)
        ui.dRule:Show()
        y = y + 8
        if v.roster.empty then
            place(ui.dEmpty, y, nil, 0, width)
            ui.dEmpty:SetText(v.roster.empty)
            ui.dEmpty:Show()
            y = y + textHeight(ui.dEmpty, 14) + 8
        end
        local pi = 0
        for gi, g in ipairs(v.roster.groups) do
            local h = ui.groupHeads[gi]
            if not h then
                h = { label = W.Text(ui.detailContent, "small", "section"), count = W.Text(ui.detailContent, "small", "muted") }
                h.count:SetJustifyH("RIGHT")
                ui.groupHeads[gi] = h
            end
            place(h.label, y, nil, 2)
            h.label:SetText(ns.Format.Upper(g.label))
            h.label:Show()
            h.count:ClearAllPoints()
            h.count:SetPoint("TOPRIGHT", ui.detailContent, "TOPRIGHT", -2, -y)
            h.count:SetText(g.count or "")
            h.count:Show()
            y = y + textHeight(h.label) + 4
            local function line(name, class, right, open)
                pi = pi + 1
                local p = ui.people[pi]
                if not p then
                    p = makePerson(ui.detailContent)
                    ui.people[pi] = p
                end
                place(p, y, EventsTab.PERSON_H, 0, width)
                p.name:SetText(open and name or W.ClassName(name, class))
                W.SetTextStyle(p.name, open and "small" or "body", open and "muted" or "text")
                p.right:SetText(right or "")
                p.bg:SetShown(not open)
                p:Show()
                y = y + EventsTab.PERSON_H + 2
            end
            for _, person in ipairs(g.people) do line(person.name, person.class, person.right) end
            for _ = 1, g.open or 0 do line(L.EV_OPEN_SLOT, nil, nil, true) end
            y = y + 8
        end
        if v.explain then
            place(ui.dExplain, y, nil, 0, width)
            ui.dExplain:SetText(v.explain)
            ui.dExplain:Show()
            y = y + textHeight(ui.dExplain) + 6
        end
        ui.detailContent:SetHeight(math.max(10, y))
    end
    local actions = EventsTab.Actions(state.view == "upcoming" and e or nil)
    for i, btn in ipairs(ui.actions) do
        local a = actions[i]
        if a then
            btn.text:SetText(a.label)
            btn:SetScript("OnClick", function()
                local ok, err = pcall(a.fn)
                if not ok then ns.Log.Warn(L.WINDOW_FAILED, tostring(err)) end
                EventsTab.Refresh()
            end)
            btn:Show()
        else
            btn:Hide()
        end
    end
    ui.bar:SetShown(#actions > 0)
end

function EventsTab.Refresh()
    if not ui.panel then return end
    ui.view:Select(state.view)
    ui.filter:Select(state.filter)
    ui.filter:SetShown(state.view == "upcoming")
    ui.friend:SetShown(state.view == "past")
    ui.friend:Refresh()
    local older = EB().OlderFriends()
    local olderText = EventsTab.OlderText(older)
    ui.older:SetText(olderText or "")
    ui.older:SetShown(olderText ~= nil)
    ui.listScroll:ClearAllPoints()
    ui.listScroll:SetPoint("TOPLEFT", 0, -30)
    ui.listScroll:SetPoint("BOTTOMLEFT", 0, olderText and 44 or 0)
    local rows, ctx = EventsTab.Rows()
    local selected
    local step = EventsTab.ROW_H + EventsTab.ROW_GAP
    for i, item in ipairs(rows) do
        local r = ui.rows[i] or makeRow(ui.list)
        ui.rows[i] = r
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -(i - 1) * step)
        r:SetPoint("RIGHT", ui.list, "RIGHT", -4, 0)
        local on = state.selected == item.row.id
        if on then selected = item.event end
        fillRow(r, item.row, on)
        r:Show()
    end
    for i = #rows + 1, #ui.rows do ui.rows[i]:Hide() end
    ui.list:SetHeight(math.max(10, #rows * step))
    ui.empty:SetShown(#rows == 0)
    ui.empty:SetText(state.view == "past" and L.EV_NONE_PAST or L.EV_NONE_UPCOMING)
    if not selected and rows[1] and not state.selected then
        state.selected = rows[1].row.id
        return EventsTab.Refresh()
    end
    showDetail(selected, ctx)
end

-- Open the tab, on one event when given.
function EventsTab.Open(id)
    if id then
        local book = EB().Book()
        state.selected = id
        state.view = (book.confirms[id] and book.confirms[id].happened) and "past" or "upcoming"
        local e = book.events[id]
        if e and state.filter == "mine" and e.faction and not EB().MyFactions()[e.faction] then state.filter = "all" end
    end
    ns.MainWindow.Open("events")
end

ns.MainWindow.RegisterTab("events", build, function()
    local ok, err = pcall(EventsTab.Refresh)
    if not ok then ns.Log.Debug("events tab: %s", tostring(err)) end
end)
