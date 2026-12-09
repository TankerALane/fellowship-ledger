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

EventsTab.LIST_W = 330
EventsTab.ROW_H = 60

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

local function makeRow(parent)
    local r = CreateFrame("Button", nil, parent)
    r:SetHeight(EventsTab.ROW_H)
    r.bg = W.Background(r, "rowAlt")
    r.sel = W.Background(r, "accent", 0.3)
    r.sel:Hide()
    r.title = W.Text(r, "body", "heading")
    r.title:SetPoint("TOPLEFT", 8, -5)
    r.title:SetPoint("RIGHT", -8, 0)
    r.title:SetWordWrap(false)
    r.sub = W.Text(r, "small", "muted")
    r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
    r.sub:SetPoint("RIGHT", -8, 0)
    r.sub:SetWordWrap(false)
    r.slots = W.Text(r, "small", "text")
    r.slots:SetPoint("TOPLEFT", r.sub, "BOTTOMLEFT", 0, -3)
    r.slots:SetPoint("RIGHT", -8, 0)
    r.slots:SetWordWrap(false)
    r.marks = W.Text(r, "small", "section")
    r.marks:SetPoint("TOPLEFT", r.slots, "BOTTOMLEFT", 0, -3)
    r.marks:SetPoint("RIGHT", -8, 0)
    r.marks:SetWordWrap(false)
    r:SetScript("OnClick", function(self)
        state.selected = self.id
        EventsTab.Refresh()
    end)
    return r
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
    ui.detailScroll:SetPoint("TOPLEFT", 10, -10)
    ui.detailScroll:SetPoint("BOTTOMRIGHT", -10, 40)
    for i = 1, 5 do
        local b = W.Button(ui.detail, "", 116, 22)
        b:SetPoint("BOTTOMLEFT", 10 + (i - 1) * 122, 10)
        b:Hide()
        ui.actions[i] = b
    end
end

local function showDetail(e, ctx)
    for _, fs in ipairs(ui.lines) do fs:Hide() end
    local width = math.max(200, (tonumber(ui.detail:GetWidth()) or 400) - 30)
    ui.detailContent:SetWidth(width)
    local lines = e and EM.Detail(e, ctx) or { { text = state.view == "past" and L.EV_PICK_PAST or L.EV_PICK, role = "muted" } }
    local y = 0
    for i, line in ipairs(lines) do
        local fs = ui.lines[i]
        if not fs then
            fs = W.Text(ui.detailContent, "body", "text")
            fs:SetWordWrap(true)
            ui.lines[i] = fs
        end
        W.SetTextStyle(fs, line.font or "body", line.role or "text")
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", 0, -y)
        fs:SetWidth(width)
        fs:SetText(line.text)
        fs:Show()
        local h = tonumber(fs:GetStringHeight()) or 14
        y = y + math.max(14, h) + (line.font == "heading" and 6 or 4)
    end
    ui.detailContent:SetHeight(math.max(10, y))
    local actions = EventsTab.Actions(state.view == "upcoming" and e or nil)
    for i, b in ipairs(ui.actions) do
        local a = actions[i]
        if a then
            b.text:SetText(a.label)
            b:SetScript("OnClick", function()
                local ok, err = pcall(a.fn)
                if not ok then ns.Log.Warn(L.WINDOW_FAILED, tostring(err)) end
                EventsTab.Refresh()
            end)
            b:Show()
        else
            b:Hide()
        end
    end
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
    for i, item in ipairs(rows) do
        local r = ui.rows[i] or makeRow(ui.list)
        ui.rows[i] = r
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -(i - 1) * (EventsTab.ROW_H + 4))
        r:SetPoint("RIGHT", ui.list, "RIGHT", -4, 0)
        r.id = item.row.id
        r.title:SetText(item.row.title)
        r.sub:SetText(item.row.sub)
        r.slots:SetText(item.row.slots ~= "" and item.row.slots or item.row.by)
        r.marks:SetText(item.row.marks ~= "" and item.row.marks or string.format(L.EV_BY, item.row.by))
        W.SetTextRole(r.title, item.row.greyed and "muted" or "heading")
        local on = state.selected == item.row.id
        if on then selected = item.event end
        r.sel:SetShown(on)
        r:Show()
    end
    for i = #rows + 1, #ui.rows do ui.rows[i]:Hide() end
    ui.list:SetHeight(math.max(10, #rows * (EventsTab.ROW_H + 4)))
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
