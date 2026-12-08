-- UI/QuestFriends.lua
-- Friends on this quest (2.0.0 Step 4, D-156): which friends' characters have the quest
-- you are looking at in their shared quest log (D-087), only your faction.
--   The quest log: a small "Also on this quest" box beside it, for the selected quest.
--     A right-click (or left-click) on a name whispers or invites, as on the Friends tab
--     (D-108). The quest log differs between clients, so the box follows the first of
--     HOSTS that exists, and reads the selected quest by C_QuestLog.GetSelectedQuest or
--     GetQuestLogSelection. Nothing of the game's own quest log is changed.
--   A quest link's tooltip (chat, Questie): "Also on this: Hamlet (Grimwald), Ann".
--     By TooltipDataProcessor for quest tooltips where the client has it, and by a hook
--     after GameTooltip:SetHyperlink; the line is never added twice.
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

-- Quest logs, in the order tried. details: the part that must be shown (retail shows
-- the quest list and a quest's details in the same frame).
-- Forever and retail both use QuestMapFrame in the world map (Zonebound's NOTES.md,
-- from Questie's Forever code); QuestLogFrame is only for a classic-style client.
QF.HOSTS = {
    { name = "QuestMapFrame", details = function(f) return f.DetailsFrame end },       -- Forever and retail
    { name = "QuestLogFrame" },                                                       -- classic style
}

QF.host = nil        -- the host's name once attached
QF.selectBy = nil    -- "selected" | "selection": how the selected quest was last read
QF.tooltipHooks = {} -- "processor", "hyperlink"
QF.lastTooltip = nil -- { id, via, count, at }: the last quest tooltip seen (for /fl verify)

local function plain(v)
    if v == nil or ns.Compat.IsSecret(v) then return nil end
    return v
end

local function on()
    return ns.db and ns.db.settings.questFriends ~= false and ns.Store.char ~= nil
end

-- The quest the quest log shows, or nil.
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

local function buildBox(host)
    box = CreateFrame("Frame", nil, host)
    QF.box = box
    box:SetFrameStrata("HIGH")
    box:SetSize(200, 40)
    box:SetPoint("TOPLEFT", host, "TOPRIGHT", 4, -24)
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
    box:Hide()
end

function QF.Fill(list)
    if not box then return end
    if #list == 0 then box:Hide() return end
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
end

local function refresh(hostDef, host)
    if not on() then if box then box:Hide() end return end
    local details = hostDef.details and hostDef.details(host)
    if hostDef.details and not (details and details.IsShown and details:IsShown()) then box:Hide() return end
    QF.Fill(QF.Here(QF.SelectedQuest()))
end

local function attach()
    if QF.host then return true end
    for _, def in ipairs(QF.HOSTS) do
        local host = _G[def.name]
        if type(host) == "table" and type(host.GetObjectType) == "function" then
            buildBox(host)
            local watch = CreateFrame("Frame", nil, host)
            local wait = 0
            watch:SetScript("OnUpdate", function(_, elapsed)
                wait = wait - elapsed
                if wait > 0 then return end
                wait = QF.REFRESH
                local ok, err = pcall(refresh, def, host)
                if not ok then
                    watch:SetScript("OnUpdate", nil)
                    box:Hide()
                    QF.lastError = tostring(err)
                    ns.Log.Debug("quest friends box failed: %s", QF.lastError)
                end
            end)
            QF.host, QF.watch = def.name, watch
            return true
        end
    end
    return false
end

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
    local tip = _G.GameTooltip
    if type(tip) == "table" and type(tip.SetHyperlink) == "function" and type(_G.hooksecurefunc) == "function" then
        local ok = pcall(_G.hooksecurefunc, tip, "SetHyperlink", function(self, link)
            pcall(function()
                local id = type(link) == "string" and not ns.Compat.IsSecret(link) and tonumber(link:match("quest:(%d+)"))
                if id then QF.AddToTooltip(self, id, "hyperlink", true) end
            end)
        end)
        if ok then QF.tooltipHooks[#QF.tooltipHooks + 1] = "hyperlink" end
    end
end

-- Start ---------------------------------------------------------------------------------

local started = false
function QF.Start()
    if started then return end
    started = true
    hookTooltips()
    if not attach() then
        -- The quest log may load later (a load-on-demand part of the game's UI).
        ns.Events.On("ADDON_LOADED", "questFriends", function() attach() end)
    end
end
