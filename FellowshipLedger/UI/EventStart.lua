-- UI/EventStart.lua
-- Two dialogs for the creator of a group event (2.0.0, D-157):
--   ShowStart(e)  at the start time: who signed up, grouped by role. A friend on the
--                 character they signed up with gets Invite (and Invite all); one online
--                 on another character gets Whisper (sent only on a click, once per friend
--                 per event, then "Sent"); one offline is greyed with a silly line.
--   Ask(e)        an hour after the start (or at the next login): "Did this happen?" with
--                 a checklist of who came (filled from the recorded run for a dungeon),
--                 room to add late arrivals, and Happened / Didn't happen / Later.
-- Inviting a player is a protected call on some clients; when it fails, the
-- "/invite Name" lines are shown to copy (see VerifyChecks: m:events-invite).

local _, ns = ...
local L = ns.L
local W = ns.Widgets
local GE = ns.GroupEvents

local EventStart = {}
ns.EventStart = EventStart

EventStart.ROWS = 10
EventStart.last = nil -- for /fl verify: { at, what, ok }
local function EB() return ns.EventBook end

local function roleName(role) return L["EV_ROLE_" .. tostring(role or "any"):upper()] or tostring(role) end

-- The people signed up, as rows for the start pop-up: { s, state, peer, line } where
-- state is "me", "invite", "whisper", "sent" or "offline".
function EventStart.People(e)
    local book = EB().Book()
    local me = EB().Me()
    local st = book.state[e.id] or {}
    local out = {}
    for _, s in ipairs(GE.In(book.signups[e.id])) do
        local row = { s = s }
        if s.signer == me then
            row.state = "me"
        else
            local id, f = EB().FriendBy(s.signer)
            local peer = id and ns.Friends and ns.Friends.peers and ns.Friends.peers[id]
            row.peer, row.friend = peer, f
            if f and peer and ns.FriendsModel.IsPlaying(f, s.key) then
                row.state = "invite"
            elseif f and f.online and peer then
                row.state = (st.whispered and st.whispered[s.signer]) and "sent" or "whisper"
            else
                row.state = "offline"
                row.line = GE.OfflineLine(L.EV_OFFLINE_LINES, tostring(s.signer) .. e.id)
            end
        end
        out[#out + 1] = row
    end
    return out
end

-- The name to invite: what Battle.net reports they're playing, else the sign-up's key.
local function inviteName(row) return (row.peer and row.peer.character) or row.s.key end

local function copyInvites(names)
    local lines = {}
    for _, n in ipairs(names) do lines[#lines + 1] = "/invite " .. n end
    ns.CopyWindow:Show(L.EV_INVITE_COPY_TITLE, table.concat(lines, "\n"))
end

function EventStart.Invite(rows)
    local failed = {}
    for _, row in ipairs(rows) do
        if row.state == "invite" then
            local ok = row.peer and not row.peer.fake and ns.FriendsTab.Invite(row.peer)
            if not ok then failed[#failed + 1] = inviteName(row) end
        end
    end
    EventStart.last = { at = time(), what = "invite", ok = #failed == 0 }
    if #failed > 0 then copyInvites(failed) end
    return #failed == 0
end

function EventStart.Whisper(e, row)
    if row.state ~= "whisper" or not row.peer or row.peer.fake then return false end
    local text = GE.WhisperText(ns.db.settings.eventWhisperText or L.EV_WHISPER_TEXT, EB().Name(e), row.s.name or row.s.key,
        roleName(row.s.role))
    local ok = ns.InviteDialog.Whisper(row.peer, text)
    EventStart.last = { at = time(), what = "whisper", ok = ok }
    if ok then
        local st = EB().Book().state[e.id] or {}
        EB().Book().state[e.id] = st
        st.whispered = st.whispered or {}
        st.whispered[row.s.signer] = true
    else
        ns.Log.Warn(L.INVITE_FAILED, row.peer.name or "?")
    end
    return ok
end

-- Dialog parts both use -------------------------------------------------------------

local function frame(name, height)
    local d = CreateFrame("Frame", name, UIParent)
    d:SetSize(480, height)
    d:SetPoint("CENTER", 0, 60)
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
    d.title:SetPoint("RIGHT", -16, 0)
    d.title:SetWordWrap(false)
    d.sub = W.Text(d, "small", "muted")
    d.sub:SetPoint("TOPLEFT", 16, -36)
    d.sub:SetPoint("RIGHT", -16, 0)
    d.sub:SetWordWrap(true)
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, name) end
    d:Hide()
    return d
end

local function guarded(build)
    local ok, d = pcall(build)
    if not ok then
        ns.Log.Warn(L.WINDOW_FAILED, tostring(d))
        return nil
    end
    return d
end

-- The start pop-up ------------------------------------------------------------------

local start
local startEvent
local ask
local asking = { queue = {}, e = nil, ticks = {}, extra = {}, run = nil }
EventStart.asking = asking -- for tests

local function buildStart()
    local d = frame("FellowshipLedgerEventStart", 420)
    d.rows = {}
    for i = 1, EventStart.ROWS do
        local r = CreateFrame("Frame", nil, d)
        r:SetHeight(26)
        r:SetPoint("TOPLEFT", 16, -62 - (i - 1) * 28)
        r:SetPoint("RIGHT", -16, 0)
        r.role = W.Text(r, "small", "section")
        r.role:SetPoint("LEFT", 0, 0)
        r.role:SetWidth(60)
        r.name = W.Text(r, "body", "text")
        r.name:SetPoint("LEFT", 64, 0)
        r.name:SetWidth(150)
        r.name:SetWordWrap(false)
        r.line = W.Text(r, "small", "muted")
        r.line:SetPoint("LEFT", 220, 0)
        r.line:SetPoint("RIGHT", -100, 0)
        r.line:SetWordWrap(false)
        r.button = W.Button(r, "", 92, 22)
        r.button:SetPoint("RIGHT", 0, 0)
        d.rows[i] = r
    end
    d.inviteAll = W.Button(d, L.EV_INVITE_ALL, 140, 24, function()
        if startEvent then EventStart.Invite(EventStart.People(startEvent)) end
    end)
    d.inviteAll:SetPoint("BOTTOMLEFT", 16, 14)
    d.close = W.Button(d, L.CLOSE, 120, 24, function() d:Hide() end)
    d.close:SetPoint("BOTTOMRIGHT", -16, 14)
    return d
end

function EventStart.RefreshStart()
    local e = startEvent
    if not start or not e then return end
    start.title:SetText(string.format(L.EV_START_TITLE, EB().Name(e)))
    local rows = EventStart.People(e)
    start.sub:SetText(#rows > 0 and GE.SlotsText(e, GE.In(EB().Book().signups[e.id]), L) or L.EV_START_NOBODY)
    local invites = 0
    for i, r in ipairs(start.rows) do
        local row = rows[i]
        if row then
            local s = row.s
            r.role:SetText(ns.Format.Upper(roleName(s.role)))
            r.name:SetText(W.ClassName(s.name or s.key, s.class))
            r.button:SetScript("OnClick", nil)
            r.button:Show()
            if row.state == "me" then
                r.line:SetText(L.EV_START_YOU)
                r.button:Hide()
            elseif row.state == "invite" then
                invites = invites + 1
                r.line:SetText(L.EV_START_HERE)
                r.button.text:SetText(L.EV_INVITE)
                r.button:SetScript("OnClick", function() EventStart.Invite({ row }) end)
            elseif row.state == "whisper" then
                r.line:SetText(string.format(L.EV_START_ELSEWHERE, (row.peer and row.peer.character) or "?"))
                r.button.text:SetText(L.EV_WHISPER)
                r.button:SetScript("OnClick", function()
                    EventStart.Whisper(e, row)
                    EventStart.RefreshStart()
                end)
            elseif row.state == "sent" then
                r.line:SetText(string.format(L.EV_START_ELSEWHERE, (row.peer and row.peer.character) or "?"))
                r.button.text:SetText(L.EV_SENT)
            else
                r.line:SetText(row.line or L.EV_START_OFFLINE)
                r.button:Hide()
            end
            W.SetTextRole(r.name, row.state == "offline" and "muted" or "text")
            r:Show()
        else
            r:Hide()
        end
    end
    start.inviteAll:SetShown(invites > 1)
end

function EventStart.ShowStart(e)
    if not e then return end
    if not start then
        start = guarded(buildStart)
        if not start then return end
    end
    -- One of the two at a time: they sit in the same place (Austin, 2026-12-09). An
    -- unanswered "Did this happen?" is asked again (the Events tab's button, or the next login).
    if ask and ask:IsShown() then
        ask:Hide()
        asking.e, asking.queue = nil, {}
    end
    startEvent = e
    EventStart.RefreshStart()
    start:Show()
end

-- "Did this happen?" ------------------------------------------------------------------

-- The run summary saved with a confirm: { entered, clear (seconds), name }.
local function runSummary(r)
    if not r then return nil end
    local clear = tonumber(r.completedAt) and tonumber(r.entered) and r.completedAt - r.entered or nil
    return { entered = r.entered, clear = clear, name = r.name }
end

-- The people who came, from the ticks and the added names.
function EventStart.Came(e)
    local came = {}
    for _, s in ipairs(GE.In(EB().Book().signups[e.id])) do
        if asking.ticks[s.signer] then
            came[#came + 1] = { key = s.key, name = s.name, class = s.class, level = s.level, role = s.role }
        end
    end
    for _, name in ipairs(asking.extra) do came[#came + 1] = { key = name, name = name, role = "any" } end
    return came
end

local function nextAsk()
    if ask then ask:Hide() end
    local e = table.remove(asking.queue, 1)
    if e then EventStart.Ask(e) end
end

local function answer(happened)
    local e = asking.e
    if not e then return end
    EB().Confirm(e.id, happened, happened and EventStart.Came(e) or {}, happened and runSummary(asking.run) or nil)
    asking.e = nil
    nextAsk()
end
EventStart.Answer = answer

local function buildAsk()
    local d = frame("FellowshipLedgerEventAsk", 440)
    d.head = W.Text(d, "small", "section")
    d.head:SetPoint("TOPLEFT", 16, -80)
    d.head:SetText(ns.Format.Upper(L.EV_ASK_WHO))
    d.ticks = {}
    for i = 1, EventStart.ROWS do
        local t = W.Toggle(d, "", function() return false end, function() end, 420)
        t:SetPoint("TOPLEFT", 16, -98 - (i - 1) * 22)
        d.ticks[i] = t
    end
    d.add = W.Input(d, 240, 60)
    d.add:SetPoint("BOTTOMLEFT", 16, 54)
    d.addHint = W.Text(d, "small", "muted")
    d.addHint:SetPoint("BOTTOMLEFT", d.add, "TOPLEFT", 0, 4)
    d.addHint:SetText(L.EV_ASK_ADD_HINT)
    d.addButton = W.Button(d, L.EV_ASK_ADD, 120, 22, function()
        local name = GE.Clean(d.add:GetValue(), 60)
        if name and #asking.extra < 10 then
            asking.extra[#asking.extra + 1] = name
            d.add:SetText("")
            EventStart.RefreshAsk()
        end
    end)
    d.addButton:SetPoint("LEFT", d.add, "RIGHT", 8, 0)
    d.yes = W.Button(d, L.EV_HAPPENED, 130, 24, function() answer(true) end)
    d.yes:SetPoint("BOTTOMLEFT", 16, 14)
    d.no = W.Button(d, L.EV_DID_NOT_HAPPEN, 130, 24, function() answer(false) end)
    d.no:SetPoint("BOTTOM", 0, 14)
    d.later = W.Button(d, L.EV_LATER, 120, 24, function()
        if asking.e then EB().Later(asking.e.id) end
        asking.e = nil
        nextAsk()
    end)
    d.later:SetPoint("BOTTOMRIGHT", -16, 14)
    return d
end

function EventStart.RefreshAsk()
    local e = asking.e
    if not ask or not e then return end
    ask.title:SetText(string.format(L.EV_ASK_TITLE, EB().Name(e)))
    local when, rel = GE.When(e.at, EB().ServerNow(), EB().Offset(), date, L)
    local sub = when .. " (" .. rel .. ")"
    if asking.run then
        local r = runSummary(asking.run)
        sub = sub .. "\n" .. (r.clear and string.format(L.EV_ASK_RUN, r.name or "?", ns.Format.Duration(r.clear))
            or string.format(L.EV_ASK_RUN_OPEN, r.name or "?"))
    end
    ask.sub:SetText(sub)
    local items = {}
    for _, s in ipairs(GE.In(EB().Book().signups[e.id])) do
        items[#items + 1] = { label = string.format(L.EV_ASK_PERSON, s.name or s.key, roleName(s.role)), signer = s.signer }
    end
    for i, name in ipairs(asking.extra) do items[#items + 1] = { label = string.format(L.EV_ASK_ADDED, name), extra = i } end
    for i, t in ipairs(ask.ticks) do
        local item = items[i]
        if item then
            local label = item.label
            t:SetScript("OnClick", function(self)
                if item.signer then
                    asking.ticks[item.signer] = not asking.ticks[item.signer] or nil
                else
                    table.remove(asking.extra, item.extra)
                end
                EventStart.RefreshAsk()
            end)
            local on = item.extra ~= nil or asking.ticks[item.signer] == true
            t.text:SetText((on and "[x] " or "[ ] ") .. label)
            t:Show()
        else
            t:Hide()
        end
    end
    ask.head:SetShown(#items > 0)
end

function EventStart.Ask(e)
    if not e then return end
    if asking.e and asking.e.id ~= e.id then
        asking.queue[#asking.queue + 1] = e
        return
    end
    if not ask then
        ask = guarded(buildAsk)
        if not ask then return end
    end
    if start and start:IsShown() then start:Hide() end
    asking.e, asking.extra, asking.ticks = e, {}, {}
    asking.run = EB().FindRun(e)
    local me = EB().Me()
    local signups = EB().Book().signups[e.id]
    if asking.run then
        local myKeys = {}
        for _, item in ipairs(EB().MyCharacters()) do myKeys[item.key] = true end
        asking.ticks = GE.CameFromRun(signups, asking.run, me, myKeys)
    else
        for _, s in ipairs(GE.In(signups)) do asking.ticks[s.signer] = true end
    end
    EventStart.RefreshAsk()
    ask:Show()
end

function EventStart.Frames() return start, ask end
