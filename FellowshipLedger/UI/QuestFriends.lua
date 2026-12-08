-- UI/QuestFriends.lua
-- Friends on this quest (2.0.0 Step 4, D-156): which friends' characters have the quest
-- you are looking at in their shared quest log (D-087), only your faction.
--   The quest log: a small "Also on this quest" box beside it, for the selected quest.
--     A right-click (or left-click) on a name whispers or invites, as on the Friends tab
--     (D-108). The quest log differs between clients (and Zonebound replaces it), so
--     every one of HOSTS that exists is watched, and the box sits beside the open one.
--     Nothing of any quest log is changed.
--   A quest link's tooltip (chat, Questie): "Also on this: Hamlet (Grimwald), Ann".
--     By TooltipDataProcessor for quest tooltips where the client has it, and by a hook
--     after SetHyperlink on GameTooltip (hovered links) and ItemRefTooltip (a link clicked
--     in chat), and after SetItemRef (any chat link clicked); the line is never added twice. Questie's own quest links ("questie:<id>:",
--     not confirmed in game) are read too.
-- All of it is on the /fl verify list (x:questfriends), and off with the "questFriends"
-- setting.

local _, ns = ...
local L = ns.L
local W = ns.Widgets

local QF = {}
ns.QuestFriends = QF

QF.MAX_NAMES = 6         -- names in the box; then "+N more"
QF.TOOLTIP_NAMES = 3     -- names on the tooltip line
QF.REFRESH = 0.4         -- seconds between looks at the selected quest

local function plain(v)
    if v == nil or ns.Compat.IsSecret(v) then return nil end
    return v
end

-- Quest logs the box can sit beside. Every one that exists is watched; the box goes
-- beside whichever is open. frame(): the window, or nil; details: the part that must be
-- shown (retail shows the quest list and a quest's details in the same frame); select:
-- the quest it shows, when the game's selection is not it.
--   QuestMapFrame   Forever and retail, in the world map (Zonebound's NOTES.md, from
--                   Questie's Forever code)
--   QuestLogFrame   a classic-style client
--   Zonebound       Austin's quest log addon, which replaces the game's: only when it is
--                   loaded and offers ZoneboundAPI (its D38). Nothing here needs it.
local function zoneboundAPI()
    local api = _G.ZoneboundAPI
    if type(api) ~= "table" or type(api.GetLogFrame) ~= "function" or type(api.GetSelectedQuest) ~= "function" then return nil end
    return api
end

QF.HOSTS = {
    { name = "QuestMapFrame", frame = function() return _G.QuestMapFrame end,
        details = function(f) return f.DetailsFrame end },
    { name = "QuestLogFrame", frame = function() return _G.QuestLogFrame end },
    { name = "Zonebound",
        frame = function() local api = zoneboundAPI(); return api and api.GetLogFrame() or nil end,
        select = function()
            local api = zoneboundAPI()
            local ok, id = pcall(api and api.GetSelectedQuest or error)
            id = ok and plain(id) or nil
            return type(id) == "number" and id > 0 and id or nil
        end },
}

QF.hosts = {}        -- names of the quest logs watched
QF.watches = {}      -- name -> its watcher frame
QF.selectBy = nil    -- "selected" | "selection" | a host's name: how the selected quest was last read
QF.tooltipHooks = {} -- "processor", "hyperlink"
QF.lastTooltip = nil -- { id, via, count, at }: the last quest tooltip seen (for /fl verify)
QF.lastLink = nil    -- { kind, via, at }: the last link of any kind shown (for /fl verify)
QF.lastSeen = nil    -- { id, host, at }: the last quest the box looked up beside an open log

local function on()
    return ns.db and ns.db.settings.questFriends ~= false and ns.Store.char ~= nil
end

-- The quest the game's quest log shows, or nil.
function QF.SelectedQuest()
    local ok, id = ns.Compat.Try("C_QuestLog.GetSelectedQuest")
    id = ok and plain(id) or nil
    if type(id) == "number" and id > 0 then QF.selectBy = "selected" return id end
    local okI, index = ns.Compat.Try("GetQuestLogSelection")
    index = okI and plain(index) or nil
    if type(index) ~= "number" or index <= 0 then return nil end
    local okG, info = ns.Compat.Try("C_QuestLog.GetInfo", index)
    if not okG or type(info) ~= "table" or info.isHeader then return nil end
    id = plain(info.questID)
    if type(id) == "number" and id > 0 then QF.selectBy = "selection" return id end
    return nil
end

-- Friends' characters on quest `id`, my faction only (FriendsModel.OnQuestHere).
function QF.Here(id)
    if type(id) ~= "number" or not on() then return {} end
    return ns.FriendsModel.OnQuestHere(ns.Data.Friends(), ns.db.blocklist, id, ns.Store.char.faction)
end

-- The box beside the quest log ------------------------------------------------------------

local box

local function openMenu(btn)
    local w = btn.entry
    if not w then return end
    if ns.FriendsTab and ns.FriendsTab.OpenMenu then
        ns.FriendsTab.OpenMenu(btn, w.friendId, ns.FriendsModel.QuestFriendName(w), w.playing, w.character)
    end
end

local function buildBox()
    box = CreateFrame("Frame", nil, UIParent)
    QF.box = box
    box:SetFrameStrata("DIALOG") -- above a quest log window (Zonebound's is HIGH)
    box:SetSize(200, 40)
    box:SetClampedToScreen(true)
    W.Background(box, "bg", 0.95)
    W.Border(box, "border", 1)
    box.title = W.Text(box, "small", "heading")
    box.title:SetPoint("TOPLEFT", 8, -6)
    box.title:SetText(L.QF_TITLE)
    box.rows = {}
    for i = 1, QF.MAX_NAMES do
        local b = CreateFrame("Button", nil, box)
        b:SetHeight(16)
        b:SetPoint("TOPLEFT", 8, -6 - 14 - (i - 1) * 16)
        b:SetPoint("RIGHT", box, "RIGHT", -8, 0)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b.text = W.Text(b, "small", "text")
        b.text:SetAllPoints()
        b.text:SetWordWrap(false)
        b:SetScript("OnClick", openMenu)
        b:SetScript("OnEnter", function(self)
            if not self.entry then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(ns.FriendsModel.QuestFriendName(self.entry))
            if self.entry.playing then GameTooltip:AddLine(L.QF_PLAYING, 0.4, 0.85, 0.5) end
            GameTooltip:AddLine(L.QF_HINT, 0.8, 0.8, 0.8)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b.entry = false
        box.rows[i] = b
    end
    box.more = W.Text(box, "small", "muted")
    box.owner = false
    box:Hide()
end

-- Show `list` in the box, beside `host` (the quest log window it belongs to).
function QF.Fill(list, host, owner)
    if not box then return end
    if #list == 0 then
        if not owner or box.owner == owner then box:Hide() end
        return
    end
    if host then
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", host, "TOPRIGHT", 4, -24)
    end
    box.owner = owner or false
    local shown = math.min(#list, QF.MAX_NAMES)
    local good = ns.Palette.Code(W.Color("good"))
    for i, b in ipairs(box.rows) do
        local w = list[i]
        b.entry = i <= shown and w or false
        if b.entry then
            local name = ns.FriendsModel.QuestFriendName(w)
            b.text:SetText(w.playing and (good .. name .. "|r") or name)
            b:Show()
        else
            b:Hide()
        end
    end
    local height = 6 + 14 + shown * 16 + 6
    if #list > shown then
        box.more:ClearAllPoints()
        box.more:SetPoint("TOPLEFT", 8, -6 - 14 - shown * 16)
        box.more:SetText(string.format(L.QF_MORE_NAMES, #list - shown))
        box.more:Show()
        height = height + 14
    else
        box.more:Hide()
    end
    box:SetHeight(height)
    box:Show()
    QF.lastFill = { count = #list, owner = box.owner, at = time() }
end

-- For /fl verify: each watched quest log (shown or not) and where the box is.
function QF.Describe()
    local parts = {}
    for _, def in ipairs(QF.HOSTS) do
        local w = QF.watches[def.name]
        if w then
            local okH, host = pcall(def.frame)
            local shown = okH and type(host) == "table" and host.IsVisible and host:IsVisible()
            local d = ""
            if def.details and okH and type(host) == "table" then
                local det = def.details(host)
                d = type(det) == "table" and (", details " .. (det:IsShown() and "shown" or "hidden")) or ", no details part"
            end
            parts[#parts + 1] = def.name .. " " .. (shown and "open" or "closed") .. d
        end
    end
    local b = "no box"
    if box then
        local function n(v) v = tonumber(v); return v and math.floor(v) or "?" end
        local l, t = box:GetLeft(), box:GetTop()
        b = string.format("box %s, owner %s, at %s,%s, %sx%s", box:IsVisible() and "visible" or (box:IsShown() and "shown, parent hidden" or "hidden"),
            tostring(box.owner), n(l), n(t), n(box:GetWidth()), n(box:GetHeight()))
    end
    local f = QF.lastFill
    if f then b = b .. string.format("; last filled with %d names for %s, %ds ago", f.count, tostring(f.owner), time() - f.at) end
    return table.concat(parts, "; ") .. "; " .. b
end

local function refresh(def, host)
    if not on() then box:Hide() return end
    -- The details part, where the host has one: no box while it is hidden. A client
    -- without it (Forever's world map log may differ) shows the box for the selection.
    local details = def.details and def.details(host)
    if type(details) == "table" and details.IsShown and not details:IsShown() then
        QF.Fill({}, host, def.name)
        return
    end
    local id
    if def.select then
        id = def.select()
        if id then QF.selectBy = def.name end
    else
        id = QF.SelectedQuest()
    end
    if id then QF.lastSeen = { id = id, host = def.name, at = time() } end
    QF.Fill(QF.Here(id), host, def.name)
end

local function watch(def, host)
    local w = CreateFrame("Frame", nil, host) -- shown only while its quest log is
    local wait = 0
    w:SetScript("OnUpdate", function(_, elapsed)
        wait = wait - elapsed
        if wait > 0 then return end
        wait = QF.REFRESH
        local ok, err = pcall(refresh, def, host)
        if not ok then
            w:SetScript("OnUpdate", nil)
            if box.owner == def.name then box:Hide() end
            QF.lastError = def.name .. ": " .. tostring(err)
            ns.Log.Debug("quest friends box failed: %s", QF.lastError)
        end
    end)
    w:SetScript("OnHide", function() if box and box.owner == def.name then box:Hide() end end)
    QF.watches[def.name] = w
    QF.hosts[#QF.hosts + 1] = def.name
end

-- Watch every quest log that exists now and is not watched yet.
local function attach()
    for _, def in ipairs(QF.HOSTS) do
        if not QF.watches[def.name] then
            local ok, host = pcall(def.frame)
            if ok and type(host) == "table" and type(host.GetObjectType) == "function" then
                if not box then buildBox() end
                watch(def, host)
            end
        end
    end
end
QF.Attach = attach

-- Quest tooltips ------------------------------------------------------------------------

local function hasLine(tip, text)
    local name = tip.GetName and tip:GetName()
    local n = tip.NumLines and tip:NumLines() or 0
    if type(name) ~= "string" then return false end
    for i = 1, n do
        local fs = _G[name .. "TextLeft" .. i]
        if fs and fs.GetText and fs:GetText() == text then return true end
    end
    return false
end

-- Add the line for quest `id` to tooltip `tip`. Returns true when one was added.
function QF.AddToTooltip(tip, id, via, show)
    if type(tip) ~= "table" or type(id) ~= "number" or not on() then return false end
    local list = QF.Here(id)
    QF.lastTooltip = { id = id, via = via, count = #list, at = time() }
    local line = ns.FriendsModel.QuestFriendsLine(list, L, QF.TOOLTIP_NAMES)
    if not line or hasLine(tip, line) then return false end
    tip:AddLine(line, 0.88, 0.70, 0.29, true) -- the light gold of the ledger's chat lines
    if show and tip.Show then tip:Show() end
    return true
end

-- The quest in a link ("quest:54:12", "|Hquest:54:12|h[...]|h", or Questie's
-- "questie:54:..."), and the link's kind ("quest", "item", "questie", ...).
function QF.LinkQuest(link)
    local body = link:match("|H([^|]+)|h") or link
    local kind, rest = body:match("^(%a+):(.*)$")
    if not kind then return nil, nil end
    local id = (kind == "quest" or kind == "questie") and tonumber(rest:match("^(%d+)")) or nil
    return id, kind
end

local function hookTooltips()
    local processor = _G.TooltipDataProcessor
    local questType = type(_G.Enum) == "table" and type(_G.Enum.TooltipDataType) == "table" and _G.Enum.TooltipDataType.Quest
    if type(processor) == "table" and type(processor.AddTooltipPostCall) == "function" and type(questType) == "number" then
        local ok = pcall(processor.AddTooltipPostCall, questType, function(tip, data)
            pcall(function()
                local id = type(data) == "table" and plain(data.id) or nil
                QF.AddToTooltip(tip, tonumber(id), "processor", false)
            end)
        end)
        if ok then QF.tooltipHooks[#QF.tooltipHooks + 1] = "processor" end
    end
    for _, h in ipairs({ { "GameTooltip", "hyperlink", true }, { "ItemRefTooltip", "itemref", false } }) do
        local tip = _G[h[1]]
        if type(tip) == "table" and type(tip.SetHyperlink) == "function" and type(_G.hooksecurefunc) == "function" then
            local ok = pcall(_G.hooksecurefunc, tip, "SetHyperlink", function(self, link)
                pcall(function()
                    if type(link) ~= "string" or ns.Compat.IsSecret(link) then return end
                    local id, kind = QF.LinkQuest(link)
                    QF.lastLink = { kind = kind or "?", via = h[2], at = time() }
                    if id then QF.AddToTooltip(self, id, h[2], h[3]) end
                end)
            end)
            if ok then QF.tooltipHooks[#QF.tooltipHooks + 1] = h[2] end
        end
    end
    -- Every link clicked in chat goes through SetItemRef, even one an addon shows its own
    -- way (Questie's quest links, it seems: on Forever a click reached neither hook above,
    -- 2026-12-08). After the click, once the clicked-link tooltip is filled, add the line.
    if type(_G.SetItemRef) == "function" and type(_G.hooksecurefunc) == "function" then
        local ok = pcall(_G.hooksecurefunc, "SetItemRef", function(link)
            pcall(function()
                if type(link) ~= "string" or ns.Compat.IsSecret(link) then return end
                local id, kind = QF.LinkQuest(link)
                QF.lastLink = { kind = kind or "?", via = "click", at = time() }
                if not id then return end
                ns.Events.After(0, function()
                    local tip = _G.ItemRefTooltip
                    if type(tip) == "table" and tip.IsShown and tip:IsShown() then QF.AddToTooltip(tip, id, "click", true) end
                end)
            end)
        end)
        if ok then QF.tooltipHooks[#QF.tooltipHooks + 1] = "click" end
    end
end

-- Start ---------------------------------------------------------------------------------

local started = false
function QF.Start()
    if started then return end
    started = true
    hookTooltips()
    attach()
    -- A quest log may come later: a load-on-demand part of the game's UI, or Zonebound
    -- building its window at its own login.
    ns.Events.On("ADDON_LOADED", "questFriends", function() attach() end)
    ns.Events.After(3, attach)
end
