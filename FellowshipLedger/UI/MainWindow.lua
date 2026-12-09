-- UI/MainWindow.lua
-- The one tabbed window: Me, Friends, Events (2.0.0), Graphs, Dungeons, Leaderboard, and
-- Settings from a header button (1.13.0), beside the friends online and the last sync.
-- The main tabs share the width: up to TAB_W each, narrower in a narrow window, and a
-- label that does not fit ends with an ellipsis (D-153).
-- Movable, resizable, closes with Escape, scales; position and size are saved. Shows
-- a banner while fake data is on.

local _, ns = ...
local L = ns.L
local W = ns.Widgets

local Main = {}
ns.MainWindow = Main

Main.TABS = { "me", "friends", "events", "graphs", "dungeons", "leaderboard", "settings" }
Main.tabs = {}
Main.current = nil
Main.RESIZE_REDRAW = 0.1 -- seconds between redraws while resizing (10 per second)
Main.TAB_W, Main.TAB_H = 124, 30 -- the main tabs (1.13.1: were 100 x 24)

local FRAME_NAME = "FellowshipLedgerMainWindow"

local function savePosition(f)
    local point, _, relPoint, x, y = f:GetPoint(1)
    ns.db.settings.window = { point = point, relPoint = relPoint, x = x, y = y, w = f:GetWidth(), h = f:GetHeight() }
end

local function refreshCurrent()
    local tab = Main.current and Main.tabs[Main.current]
    if tab and tab.OnShow then tab.OnShow() end
end

local function build()
    local f = CreateFrame("Frame", FRAME_NAME, UIParent)
    local saved = ns.db.settings.window
    f:SetSize(saved and saved.w or 860, saved and saved.h or 540)
    if saved and saved.point then
        f:SetPoint(saved.point, UIParent, saved.relPoint, saved.x, saved.y)
    else
        f:SetPoint("CENTER")
    end
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        savePosition(self)
    end)
    f:SetScale(ns.db.settings.scale or 1)

    f:SetResizable(true)
    if f.SetResizeBounds then
        f:SetResizeBounds(700, 420, 1500, 1000)
    elseif f.SetMinResize then
        f:SetMinResize(700, 420)
    end
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    W.Background(grip, "accent", 0.8)
    -- While the corner is dragged, redraw at most every RESIZE_REDRAW seconds;
    -- redraw once more when it is let go. (Redrawing every frame made resizing laggy.)
    grip:SetScript("OnMouseDown", function()
        Main.sizing = true
        Main.sinceRedraw = 0
        f:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        Main.sizing = false
        Main.resizePending = false
        savePosition(f)
        refreshCurrent()
    end)
    grip:SetScript("OnUpdate", function(_, elapsed)
        if not Main.sizing then return end
        Main.sinceRedraw = (Main.sinceRedraw or 0) + (elapsed or 0)
        if Main.resizePending and Main.sinceRedraw >= Main.RESIZE_REDRAW then
            Main.sinceRedraw = 0
            Main.resizePending = false
            refreshCurrent()
        end
    end)

    W.Background(f, "bg")
    W.Border(f, "border", 2)

    local title = W.Text(f, "heading", "heading")
    title:SetPoint("TOPLEFT", 16, -12)
    title:SetText(L.ADDON_TITLE)

    Main.fakeBanner = W.Text(f, "small", "bad")
    Main.fakeBanner:SetPoint("LEFT", title, "RIGHT", 16, 0)
    Main.fakeBanner:SetText(L.FAKE_BANNER)

    -- The header (1.13.0): friends online and the last sync, then Sync, Settings and
    -- close on the right. Settings is a header button, not a tab.
    local close = W.Button(f, "X", 22, 22, function() f:Hide() end)
    close:SetPoint("TOPRIGHT", -8, -8)
    Main.settingsButton = W.Button(f, L.TAB_SETTINGS, 74, 20, function()
        if Main.current == "settings" then Main.Select(Main.lastTab or "me") else Main.Select("settings") end
    end)
    Main.settingsButton:SetPoint("RIGHT", close, "LEFT", -6, 0)
    Main.syncButton = W.Button(f, L.HEADER_SYNC, 56, 20, function()
        ns.FriendsTab.SyncNow()
        Main.UpdateHeader()
    end)
    Main.syncButton:SetPoint("RIGHT", Main.settingsButton, "LEFT", -6, 0)
    Main.status = W.Text(f, "small", "muted")
    Main.status:SetPoint("RIGHT", Main.syncButton, "LEFT", -10, 0)
    Main.status:SetPoint("LEFT", title, "RIGHT", 16, 0)
    Main.status:SetJustifyH("RIGHT")
    Main.status:SetWordWrap(false)

    for _, id in ipairs(Main.TABS) do
        local tab = Main.tabs[id] or {}
        Main.tabs[id] = tab
        if id == "settings" then
            tab.button = Main.settingsButton
        else
            -- Larger than the other buttons so the main tabs stand out (1.13.1, Austin).
            tab.button = W.Button(f, L["TAB_" .. id:upper()], Main.TAB_W, Main.TAB_H, function() Main.Click(id) end)
            W.SetTextStyle(tab.button.text, "large", "buttonText")
            tab.button.label = L["TAB_" .. id:upper()]
        end
        tab.panel = CreateFrame("Frame", nil, f)
        tab.panel:SetPoint("TOPLEFT", 12, -76)
        tab.panel:SetPoint("BOTTOMRIGHT", -12, 20)
        tab.panel:Hide()
        if tab.Build then
            local ok, err = pcall(tab.Build, tab.panel)
            if not ok then ns.Log.Warn(L.WINDOW_FAILED, id .. ": " .. tostring(err)) end
        else
            local msg = W.Text(tab.panel, "body", "muted")
            msg:SetPoint("TOPLEFT", 8, -8)
            msg:SetText(L["TAB_" .. id:upper() .. "_SOON"])
        end
    end

    Main.frame = f
    Main.LayoutTabs()
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, FRAME_NAME) end
    f:SetScript("OnShow", function() Main.Refresh() end)
    -- Keep the header's "online" and "synced" current while the window is open.
    ns.Events.Every(5, "header", function()
        if Main.frame and Main.frame:IsShown() then Main.UpdateHeader() end
    end)
    f:SetScript("OnSizeChanged", function()
        Main.LayoutTabs()
        if Main.sizing then Main.resizePending = true else refreshCurrent() end
    end)
    f:Hide()
    return f
end

-- The width of each main tab in a window `width` px wide with `count` tabs (pure).
Main.TAB_GAP = 6
function Main.TabWidth(width, count)
    local room = (tonumber(width) or 860) - 32 - Main.TAB_GAP * (count - 1)
    return math.max(40, math.min(Main.TAB_W, math.floor(room / count)))
end

-- Place the main tabs across the window; labels that do not fit are shortened.
function Main.LayoutTabs()
    local f = Main.frame
    if not f then return end
    local list = {}
    for _, id in ipairs(Main.TABS) do
        local tab = Main.tabs[id]
        if id ~= "settings" and tab and tab.button then list[#list + 1] = tab end
    end
    local w = Main.TabWidth(f:GetWidth(), #list)
    local x = 16
    for _, tab in ipairs(list) do
        tab.button:SetWidth(w)
        tab.button:ClearAllPoints()
        tab.button:SetPoint("TOPLEFT", f, "TOPLEFT", x, -38)
        tab.button.text:SetText(W.FitText(tab.button.text, tab.button.label, w - 10))
        x = x + w + Main.TAB_GAP
    end
end

-- onReselect (2.0.0): what a click on the tab you are already on does (Me and Friends:
-- back to the list from a page).
function Main.RegisterTab(id, buildFn, onShow, onReselect)
    Main.tabs[id] = Main.tabs[id] or {}
    Main.tabs[id].Build = buildFn
    Main.tabs[id].OnShow = onShow
    Main.tabs[id].OnReselect = onReselect
end

-- A main tab's button.
function Main.Click(id)
    local tab = Main.tabs[id]
    if Main.current == id and tab and tab.OnReselect then
        tab.OnReselect()
    else
        Main.Select(id)
    end
end

function Main.Ensure()
    if Main.frame then return true end
    local ok, result = pcall(build)
    if not ok then
        ns.Log.Warn(L.WINDOW_FAILED, tostring(result))
        return false
    end
    Main.frame = result
    Main.Select(Main.current or "me")
    return true
end

-- The header line: friends online and the last sync (fake data says so instead).
function Main.HeaderText()
    if ns.Screenshots and ns.Screenshots.active then return "" end
    if ns.Data.IsFake() then return "" end -- the banner beside the title says so
    return ns.FriendsModel.HeaderStatus(ns.db.friends, ns.db.blocklist, ns.Sync and ns.Sync.lastSyncAt, time(), L)
end

function Main.UpdateHeader()
    if not Main.status then return end
    local ok, text = pcall(Main.HeaderText)
    Main.status:SetText(ok and text or "")
end

-- Redraw the visible tab, the header and the fake-data banner.
function Main.Refresh()
    if not Main.frame then return end
    Main.fakeBanner:SetShown(ns.Data.IsFake() and not (ns.Screenshots and ns.Screenshots.active))
    Main.UpdateHeader()
    refreshCurrent()
end

function Main.Select(id)
    -- Settings' button goes back to the tab you were on.
    if id ~= "settings" then Main.lastTab = id end
    Main.current = id
    if not Main.frame then return end
    for tabId, tab in pairs(Main.tabs) do
        if tab.panel then tab.panel:SetShown(tabId == id) end
        if tab.button then tab.button:SetSelected(tabId == id) end
    end
    Main.Refresh()
end

-- The tab to show when the window opens without a specific tab: Me, unless the
-- "open on the last tab" setting is on.
function Main.DefaultTab()
    if ns.db.settings.rememberTab and Main.current then return Main.current end
    return "me"
end

function Main.Toggle(tabId)
    if not Main.Ensure() then return end
    if Main.frame:IsShown() and (not tabId or tabId == Main.current) then
        Main.frame:Hide()
    else
        Main.frame:Show()
        Main.Select(tabId or Main.DefaultTab())
    end
end

function Main.Open(tabId)
    if not Main.Ensure() then return end
    Main.frame:Show()
    Main.Select(tabId or Main.DefaultTab())
end

function Main.ApplyScale()
    if Main.frame then Main.frame:SetScale(ns.db.settings.scale or 1) end
end
