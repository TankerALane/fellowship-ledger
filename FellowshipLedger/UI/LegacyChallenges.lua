-- UI/LegacyChallenges.lua
-- A line under each challenge in WoW Forever's Legacy Challenges window (D-171): which of
-- my characters earned it ("Earned by Tarahallow"), or which is closest ("Closest:
-- Arcabekk, 142 / 150"), and every character's progress on hover.
--
-- The window is LegacySystemFrame on Forever (Austin's mouse-over /run, 2026-12-27: a
-- card is an unnamed Button with .id = 61994, five frames inside LegacySystemFrame); the
-- game's achievement window is still watched in case a client uses it. The challenges
-- are achievements (Novice Priest 62000, Journeyman Enchanter 62018, recorded by the
-- achievements tracker). Cards are found without relying on one layout: any shown frame
-- inside the window that carries an achievement id (and, in the achievement window, its
-- ScrollBox or old buttons list first).
-- Only a FontString is added to a card and HookScript used; nothing of Blizzard's is
-- changed. Forever only; off with the "legacyChallenges" setting. On /fl verify
-- (x:legacych, m:legacych).

local _, ns = ...
local L = ns.L

local LC = {}
ns.LegacyChallenges = LC

LC.REFRESH = 0.3    -- seconds between looks at the open window
LC.CACHE = 10       -- seconds a challenge's details are kept
LC.WATCH = 1        -- seconds between checks that the window is open
LC.cards = 0        -- cards written on the last look, for /fl verify
LC.found = 0        -- cards found on the last look
LC.how = nil        -- how the cards were found: "scrollbox", "buttons", "children"

local cache = {}

local function plain(v)
    if v == nil or ns.Compat.IsSecret(v) then return nil end
    return v
end

local function enabled()
    return ns.db ~= nil and ns.db.settings.legacyChallenges ~= false and ns.Store.char ~= nil
        and ns.Compat.flavor == ns.FlavorLogic.FOREVER
end

local function try(path, ...)
    if not ns.Compat.Has(path) then return false end
    return ns.Compat.Try(path, ...)
end

-- Localized class name -> token, from the game's own tables.
local classes
local function classMap()
    if classes then return classes end
    classes = {}
    for _, key in ipairs({ "LOCALIZED_CLASS_NAMES_MALE", "LOCALIZED_CLASS_NAMES_FEMALE" }) do
        local t = _G[key]
        if type(t) == "table" then
            for token, name in pairs(t) do
                if type(name) == "string" then classes[name] = token end
            end
        end
    end
    return classes
end
LC.ClassMap = classMap

-- A challenge as the game describes it (see Legacy.ChallengeStatus).
function LC.Info(id)
    local now = ns.Store.Now()
    local c = cache[id]
    if c and now - c.at <= LC.CACHE then return c.info end
    -- GetAchievementInfo: id, name, points, completed, month, day, year, description,
    -- flags, icon, rewardText, isGuild, wasEarnedByMe, earnedBy
    local ok, _, name, _, completed, _, _, _, description, _, _, _, _, _, earnedBy = try("GetAchievementInfo", id)
    -- No name: not an achievement (a tab or other button with a small id).
    if not ok or plain(name) == nil then return nil end
    local info = { id = id, name = plain(name), completed = plain(completed) == true,
        description = plain(description), earnedBy = plain(earnedBy) }
    local okC, cat = try("GetAchievementCategory", id)
    cat = okC and plain(cat) or nil
    if cat then
        local okT, title = try("GetCategoryInfo", cat)
        info.category = okT and plain(title) or nil
    end
    -- GetAchievementCriteriaInfo: description, type, completed, quantity, reqQuantity,
    -- charName, flags, assetID
    local okN, n = try("GetAchievementNumCriteria", id)
    if okN and (tonumber(plain(n)) or 0) >= 1 then
        local okR, _, ctype, _, _, req, _, _, asset = try("GetAchievementCriteriaInfo", id, 1)
        if okR then
            info.criteriaType, info.reqQuantity, info.assetID = plain(ctype), plain(req), plain(asset)
        end
    end
    cache[id] = { at = now, info = info }
    return info
end

function LC.Status(id)
    local info = LC.Info(id)
    if not info then return nil end
    return ns.Legacy.ChallengeStatus(info, classMap(), ns.db.characters), info
end

-- The cards on screen: { frame, ... } each with a numeric .id.
local function hasId(f)
    return type(f) == "table" and type(rawget(f, "id")) == "number" and f.IsShown and f:IsShown()
end

-- The windows watched, by global name, first one open wins.
LC.WINDOWS = { "LegacySystemFrame", "AchievementFrame" }
LC.DEPTH = 8        -- frames deep a card may sit inside the window

function LC.Cards(frame, name)
    local list = {}
    local function walk(f, depth)
        if depth > LC.DEPTH or type(f) ~= "table" or type(f.GetChildren) ~= "function" then return end
        for _, child in ipairs({ f:GetChildren() }) do
            if hasId(child) then list[#list + 1] = child
            elseif type(child) == "table" and child.IsShown and child:IsShown() then walk(child, depth + 1) end
        end
    end
    if frame and name ~= "AchievementFrame" then
        walk(frame, 0)
        LC.how = "children of " .. tostring(name)
        return list
    end
    local page = _G.AchievementFrameAchievements
    local box = type(page) == "table" and page.ScrollBox
    if type(box) == "table" and type(box.ForEachFrame) == "function" then
        box:ForEachFrame(function(f) if hasId(f) then list[#list + 1] = f end end)
        LC.how = "scrollbox"
        return list
    end
    local container = _G.AchievementFrameAchievementsContainer
    if type(container) == "table" and type(container.buttons) == "table" then
        for _, f in ipairs(container.buttons) do if hasId(f) then list[#list + 1] = f end end
        LC.how = "buttons"
        return list
    end
    walk(page or _G.AchievementFrame, 0)
    LC.how = "children"
    return list
end

-- Every character's progress on hover.
local function tooltip(card)
    local tip = _G.GameTooltip
    if not tip or not enabled() or type(card.id) ~= "number" then return end
    local status = LC.Status(card.id)
    if not status or (not status.any and not status.seenBy) then return end
    if not tip:IsShown() or not tip:IsOwned(card) then
        tip:SetOwner(card, "ANCHOR_RIGHT")
        tip:SetText(L.LEGACY_CH_TIP_TITLE)
    else
        tip:AddLine(" ")
        tip:AddLine(L.LEGACY_CH_TIP_TITLE)
    end
    for i, r in ipairs(status.rows) do
        if i > ns.Legacy.CHALLENGE_ROWS then
            tip:AddLine(string.format(L.LEGACY_CH_TIP_MORE, #status.rows - i + 1), 0.6, 0.6, 0.6)
            break
        end
        local g = r.done and 1 or 0.82
        tip:AddDoubleLine(r.name, string.format(L.LEGACY_CH_TIP_ROW, math.min(r.have, r.need), r.need),
            1, 1, 1, r.done and 0.25 or 1, g, r.done and 0.25 or 1)
    end
    if status.seenBy then tip:AddLine(string.format(L.LEGACY_CH_TIP_SEEN, status.seenBy), 0.6, 0.6, 0.6) end
    tip:Show()
end

local function guarded(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then
            LC.lastError = tostring(err)
            ns.Log.Debug("legacy challenges failed: %s", LC.lastError)
        end
    end
end

-- The card's description text: a named field, else the FontString showing that text.
local function findDescription(card, text)
    local desc = rawget(card, "description") or rawget(card, "Description")
    if type(desc) == "table" then return desc end
    if type(text) ~= "string" or text == "" then return nil end
    local function look(f, depth)
        if type(f.GetRegions) == "function" then
            for _, r in ipairs({ f:GetRegions() }) do
                if type(r) == "table" and r.GetObjectType and r:GetObjectType() == "FontString"
                    and r.GetText and r:GetText() == text then return r end
            end
        end
        if depth < 3 and type(f.GetChildren) == "function" then
            for _, c in ipairs({ f:GetChildren() }) do
                local hit = type(c) == "table" and look(c, depth + 1)
                if hit then return hit end
            end
        end
    end
    return look(card, 0)
end

local function line(card, info)
    local fs = rawget(card, "flLegacyLine")
    if fs then return fs end
    fs = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    local desc = findDescription(card, info and info.description)
    fs:ClearAllPoints()
    if type(desc) == "table" and desc.GetObjectType then
        fs:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -6)
    else
        fs:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 90, 12)
    end
    fs:SetJustifyH("LEFT")
    fs:SetTextColor(0.6, 0.8, 1)
    rawset(card, "flLegacyLine", fs)
    if type(card.HookScript) == "function" then
        card:HookScript("OnEnter", guarded(function() tooltip(card) end))
        card:HookScript("OnLeave", guarded(function()
            local tip = _G.GameTooltip
            if tip and tip:IsOwned(card) then tip:Hide() end
        end))
    end
    return fs
end

function LC.Update(frame, name)
    local on = enabled()
    local n = 0
    local cards = LC.Cards(frame, name)
    LC.found = #cards
    LC.looks = (LC.looks or 0) + 1
    for _, card in ipairs(cards) do
        local text, info
        if on then
            local status
            status, info = LC.Status(card.id)
            text = status and ns.Legacy.ChallengeLine(status, info, L)
        end
        -- An open card shows the game's own details where the line would go.
        if rawget(card, "collapsed") == false then text = nil end
        local fs = (text or rawget(card, "flLegacyLine")) and line(card, info)
        if fs then
            fs:SetText(text or "")
            fs:SetShown(text ~= nil)
            if text then n = n + 1 end
        end
    end
    LC.cards = n
end

-- The windows are looked for by their global names every time: on Forever an
-- AchievementFrame existed at login but the Legacy Challenges window is LegacySystemFrame
-- (2026-12-27 reports), and a window may be made only when first opened.
local function frameNamed(name)
    local frame = _G[name]
    if type(frame) == "table" and type(frame.IsShown) == "function" then return frame end
    return nil
end

-- The open window, else the first that exists.
local function window()
    local first, firstName
    for _, name in ipairs(LC.WINDOWS) do
        local frame = frameNamed(name)
        if frame then
            if frame:IsShown() then return frame, name end
            if not first then first, firstName = frame, name end
        end
    end
    return first, firstName
end

local running = false
local function tick()
    local frame, name = window()
    if not frame or not frame:IsShown() then running = false return end
    LC.open = name
    guarded(LC.Update)(frame, name)
    ns.Events.After(LC.REFRESH, tick)
end

local function start()
    if running then return end
    cache = {}
    running = true
    tick()
end

local hookedFrames, hooked = {}, false
local function attach()
    for _, name in ipairs(LC.WINDOWS) do
        local frame = frameNamed(name)
        if frame and hookedFrames[name] ~= frame and type(frame.HookScript) == "function" then
            hookedFrames[name], hooked = frame, true
            LC.hooks = (LC.hooks or 0) + 1
            frame:HookScript("OnShow", function() start() end)
        end
        if frame and frame:IsShown() then start() end
    end
end

function LC.Start()
    if LC.started or ns.Compat.flavor ~= ns.FlavorLogic.FOREVER then return end
    LC.started = true
    attach()
    -- The achievement window loads on demand (Blizzard_AchievementUI).
    ns.Events.On("ADDON_LOADED", "legacyChallenges", function() attach() end)
    ns.Events.On("ACHIEVEMENT_EARNED", "legacyChallenges", function() LC.Forget() end)
    -- And a look once a second, in case the window opens without its OnShow reaching us.
    ns.Events.Every(LC.WATCH, "legacyChallenges", guarded(attach))
end

-- Achievements earned: the window shows the new state on its next look.
function LC.Forget() cache = {} end

-- For /fl verify.
function LC.Describe()
    local okAll = hooked and not LC.lastError
    local frame, name = window()
    return okAll, string.format("window %s (%s, hooked %d times, %s now, same frame %s, last open %s), looks %d, cards found by %s: %d, lines written %d%s",
        hooked and "hooked" or "not seen yet", tostring(name or "-"), LC.hooks or 0,
        frame and (frame:IsShown() and "open" or "closed") or "missing",
        tostring(frame ~= nil and frame == hookedFrames[name]), tostring(LC.open or "-"), LC.looks or 0,
        tostring(LC.how or "-"), LC.found, LC.cards, LC.lastError and ("; last error: " .. LC.lastError) or "")
end
