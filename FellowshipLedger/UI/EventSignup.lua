-- UI/EventSignup.lua
-- Signing up for a group event (2.0.0, D-157): with any character you've played with the
-- ledger, not only the one you're on. The characters that fit come first; those that
-- don't are greyed with the reason ("Alliance", "level 18, needs 24+"). Up to 4 levels
-- over the range can join ("Can join, a few levels over"), unless the event is "At level
-- only". When none fits, the nearest one and how long it would take at its usual pace,
-- with "Add to session goals" for the character you're on.

local _, ns = ...
local L = ns.L
local W = ns.Widgets
local GE = ns.GroupEvents

local EventSignup = {}
ns.EventSignup = EventSignup

EventSignup.ROWS = 8
local state = { id = nil, key = nil, role = "dps", offset = 0 }
EventSignup.state = state -- for tests
local d

local function EB() return ns.EventBook end

-- My characters for this event, sorted (GroupEvents.SortCharacters), each with its
-- usual pace (levels per active hour) for the suggestion.
function EventSignup.Characters(e)
    local list = {}
    for _, item in ipairs(EB().MyCharacters()) do
        list[#list + 1] = { key = item.key, char = item.char, pace = ns.Goals.Pace(item.char.levels, item.char.level) }
    end
    return GE.SortCharacters(list, e), list
end

-- The suggestion line when nothing fits, or nil.
function EventSignup.Suggestion(e, list)
    local best = GE.Closest(list, e)
    local faction = e.faction and (L["FACTION_" .. e.faction:upper()] or e.faction) or ""
    if not best then
        if not e.min then return nil end
        return string.format(L.EV_SUGGEST_NONE, faction, e.min, e.max or e.min), nil
    end
    local name = EB().CharName(best.key, best.char)
    local _, rel = GE.When(e.at, EB().ServerNow(), EB().Offset(), date, L)
    if best.seconds then
        return string.format(L.EV_SUGGEST_PACE, name, best.level, best.need, ns.Format.Duration(best.seconds), rel), best
    end
    return string.format(L.EV_SUGGEST_NO_PACE, name, best.level, best.need, rel), best
end

-- Add "gain N levels" to this session's goals (the character I'm on only).
function EventSignup.AddGoal(best)
    if not best or best.key ~= ns.Store.key or not ns.SessionGoals then return false end
    local done = tonumber(best.char.xpp) and best.char.xpp / 1000 or 0
    local target = math.max(0.5, math.floor((best.gap - done) * 2 + 0.5) / 2)
    local goal = { kind = "levels", target = target, on = true, rate = best.pace and best.pace / 3600 or nil }
    local set = ns.SessionGoals.Current()
    if set then
        local snap = ns.SessionGoals.Snapshot()
        set.list[#set.list + 1] = { kind = goal.kind, target = goal.target, rate = goal.rate,
            start = { levelPos = snap.levelPos, xp = snap.xp, quests = snap.quests, active = snap.active, at = snap.at, ranks = snap.ranks } }
        if ns.GoalsTracker then ns.GoalsTracker.Refresh() end
    else
        ns.SessionGoals.Begin({ goal })
    end
    ns.Log.Info(L.EV_GOAL_ADDED, target)
    return true
end

EventSignup.ROW_H = 26

local function build()
    d = W.Dialog("FellowshipLedgerEventSignup", 500, 0)
    local y = d.TOP
    d.head = W.SectionHead(d, L.EV_SIGNUP_CHARACTER)
    d.head:SetPoint("TOPLEFT", 16, -y)
    d.more = W.Button(d, L.EV_SIGNUP_MORE, 80, 18, function()
        state.offset = state.offset + EventSignup.ROWS
        EventSignup.Refresh()
    end)
    d.more:SetPoint("TOPRIGHT", -16, -(y - 3))
    y = y + 22
    d.rowsTop = y
    d.rows = {}
    for i = 1, EventSignup.ROWS do
        local r = CreateFrame("Button", nil, d)
        r:SetHeight(EventSignup.ROW_H - 2)
        r:SetPoint("TOPLEFT", 12, -y - (i - 1) * EventSignup.ROW_H)
        r:SetPoint("RIGHT", -12, 0)
        if i % 2 == 1 then W.Background(r, "rowAlt") end
        r.sel = W.Background(r, "accent", 0.18)
        r.sel:Hide()
        r.mark = W.Text(r, "body", "text")
        r.mark:SetPoint("LEFT", 8, 0)
        r.mark:SetWidth(24)
        r.name = W.Text(r, "body", "text")
        r.name:SetPoint("LEFT", 34, 0)
        r.name:SetWidth(230)
        r.name:SetWordWrap(false)
        r.why = W.Text(r, "small", "muted")
        r.why:SetPoint("RIGHT", -8, 0)
        r.why:SetJustifyH("RIGHT")
        r:SetScript("OnClick", function(self)
            if self.item and self.item.fit.ok then
                state.key = self.item.key
                EventSignup.Refresh()
            end
        end)
        d.rows[i] = r
    end
    d.suggest = W.Text(d, "small", "text")
    d.suggest:SetWordWrap(true)
    d.goal = W.Button(d, L.EV_ADD_GOAL, 170, 22, function()
        if EventSignup.AddGoal(d.best) then d.goal:Hide() end
    end)
    d.goal:SetPoint("TOPLEFT", d.suggest, "BOTTOMLEFT", 0, -6)
    d.roleHead = W.SectionHead(d, L.EV_SIGNUP_ROLE)
    d.role = W.Segmented(d, { { id = "tank", label = L.EV_ROLE_TANK, width = 80 }, { id = "healer", label = L.EV_ROLE_HEALER, width = 80 },
        { id = "dps", label = L.EV_ROLE_DPS, width = 80 }, { id = "any", label = L.EV_ROLE_ANY, width = 90 } }, function(id)
        state.role = id
        d.role:Select(id)
    end, 24)
    d.error = W.Text(d, "small", "bad")
    d.error:SetPoint("BOTTOMLEFT", 16, W.DIALOG_FOOT_H + 6)
    d.error:SetPoint("RIGHT", -16, 0)
    d.ok = W.Button(d, L.EV_SIGN_UP, 150, 26, function()
        local ok, err = EB().SignUp(state.id, state.key, state.role)
        if ok then d:Hide() else d.error:SetText(err or "") end
    end)
    d.ok:SetPoint("BOTTOMLEFT", 16, 10)
    d.cancel = W.Button(d, L.CANCEL, 120, 26, function() d:Hide() end)
    d.cancel:SetPoint("BOTTOMRIGHT", -16, 10)
end

-- Place what comes under the character rows: n rows shown (at least 3), then the
-- suggestion (with room for its button when shown), the role, and the dialog's height.
local function layout(n, suggest, goal)
    local y = d.rowsTop + math.max(3, n) * EventSignup.ROW_H + 8
    d.suggest:ClearAllPoints()
    d.suggest:SetPoint("TOPLEFT", 16, -y)
    d.suggest:SetPoint("RIGHT", -16, 0)
    if suggest then
        y = y + math.max(14, tonumber(d.suggest:GetStringHeight()) or 14) + 6
        if goal then y = y + 30 end
        y = y + 6
    end
    d.roleHead:ClearAllPoints()
    d.roleHead:SetPoint("TOPLEFT", 16, -y)
    y = y + 24
    d.role:ClearAllPoints()
    d.role:SetPoint("TOPLEFT", 16, -y)
    y = y + 34
    d:SetHeight(y + 18 + d.BOTTOM)
end

function EventSignup.Refresh()
    local e = state.id and EB().Book().events[state.id]
    if not d or not e then return end
    d.title:SetText(string.format(L.EV_SIGNUP_TITLE, EB().Name(e)))
    local when, rel = GE.When(e.at, EB().ServerNow(), EB().Offset(), date, L)
    d.sub:SetText(when .. " (" .. rel .. ")" .. (ns.EventsModel.RangeText(e, L) and ("  |  " .. ns.EventsModel.RangeText(e, L)) or ""))
    local sorted, list = EventSignup.Characters(e)
    if state.offset >= #sorted then state.offset = 0 end
    local anyFits = false
    for _, item in ipairs(sorted) do if item.fit.ok then anyFits = true end end
    for i, r in ipairs(d.rows) do
        local item = sorted[i + state.offset]
        r.item = item
        if item then
            local c = item.char
            local label = string.format(L.EV_SIGNUP_CHAR, W.ClassName(EB().CharName(item.key, c), c.class), tonumber(c.level) or 0)
            if item.key == ns.Store.key then label = label .. "  " .. L.EV_SIGNUP_PLAYING end
            r.name:SetText(label)
            W.SetTextRole(r.name, item.fit.ok and "text" or "muted")
            local why = GE.FitText(item.fit, c, e, L)
            r.why:SetText(why or L.EV_FIT_OK)
            W.SetTextRole(r.why, item.fit.ok and "good" or "muted")
            local picked = state.key == item.key
            r.sel:SetShown(picked)
            r.mark:SetText(item.fit.ok and (picked and "[x]" or "[ ]") or "")
            r:Show()
        else
            r:Hide()
        end
    end
    d.more:SetShown(#sorted > EventSignup.ROWS)
    local text, best = nil, nil
    if not anyFits then text, best = EventSignup.Suggestion(e, list) end
    d.best = best
    d.suggest:SetText(text or (e.max and L.EV_OVER_EXPLAIN or ""))
    local goal = best ~= nil and best.key == ns.Store.key and best.gap ~= nil
    d.goal:SetShown(goal)
    layout(math.min(EventSignup.ROWS, #sorted - state.offset), (d.suggest:GetText() or "") ~= "", goal)
    d.role:Select(state.role)
    d.ok:SetShown(anyFits)
    d.ok.text:SetText(EB().MySignup(state.id) and EB().MySignup(state.id).status == "in" and L.EV_SAVE or L.EV_SIGN_UP)
    d.error:SetText("")
end

function EventSignup.Open(id)
    local e = EB().Book().events[id]
    if not e then return end
    if not d then
        local ok, err = pcall(build)
        if not ok then
            ns.Log.Warn(L.WINDOW_FAILED, tostring(err))
            d = nil
            return
        end
    end
    state.id, state.offset = id, 0
    local mine = EB().MySignup(id)
    local sorted = EventSignup.Characters(e)
    state.key = mine and mine.status == "in" and mine.key or nil
    if not state.key then
        -- The character I'm on when it fits, else the first that fits.
        for _, item in ipairs(sorted) do
            if item.fit.ok and item.key == ns.Store.key then state.key = item.key end
        end
        if not state.key and sorted[1] and sorted[1].fit.ok then state.key = sorted[1].key end
    end
    state.role = mine and mine.role or (e.slots and "dps" or "any")
    EventSignup.Refresh()
    d:Show()
end

function EventSignup.Frame() return d end
