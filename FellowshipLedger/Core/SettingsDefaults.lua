-- Core/SettingsDefaults.lua
-- PURE: no WoW globals. Default settings, filled in without overwriting choices.

local _, ns = ...

local SettingsDefaults = {}
ns.SettingsDefaults = SettingsDefaults

SettingsDefaults.VALUES = {
    skin = "plain",           -- "plain" (the default since 1.13.1, D-131), "ledger" (parchment and gold) or "leather" (dark leather and gold)
    scale = 1.0,              -- window scale, 0.7 to 1.5
    fontSize = "normal",      -- "small" | "normal" | "large"
    classColors = true,       -- names in class colors (made readable on every skin)
    detailsLayout = "card",   -- an opened character on the Me tab: "card" (summary card) or "list" (sections)
    colorblind = true,        -- colorblind-safe graph palette (on by default: it costs nothing)
    toastsShown = true,       -- notices on screen at all (D-099)
    toastChat = true,         -- also write every notice to chat
    toastBundle = true,       -- friend notices that arrive together become one
    awayDigest = true,        -- "While you were away" at login, with friends' level gains
    sessionRecap = true,      -- "This session: ..." line on the Me tab
    tooltipInfo = true,       -- a ledger line in the game's tooltip on a friend's character
    bagGold = true,           -- all my characters' gold on the bags' money (D-166)
    legacyChallenges = true,  -- who earned each Legacy challenge, or who is closest (D-171, Forever)
    questFriends = true,      -- friends on this quest: beside the quest log and on quest links (D-156)
    levelToast = true,
    sessionSummary = true,    -- show last session's summary at login
    friendToasts = true,      -- friend milestone toasts: every 10 levels (Phase 3)
    friendToastsMaxLevel = true,     -- a friend reached the level cap (D-098)
    friendToastsChains = true,       -- a friend finished a quest chain
    friendToastsDungeons = true,     -- a friend cleared a dungeon not cleared before
    friendToastsProfessions = true,  -- a friend's profession reached 75 / 150 / 225 / 300
    friendToastsJoined = true,       -- a friend's first hello: they now run the ledger (D-099)
    friendToastsLoot = true,         -- a friend looted a blue or better item (D-105)
    weeklyRecap = true,              -- last week's recap after the weekly reset (D-109)
    dungeonTimer = true,             -- the dungeon timer inside dungeons (D-122; on by default, Austin)
    dungeonTimerMine = false,        -- compare with your own fastest clear instead of the Leaderboard's #1
    goalsTracker = true,             -- the small on-screen goals tracker once goals are started
    goalsTrackerPos = nil,           -- where it was dragged: { point, relativePoint, x, y }
    xpWindowPos = nil,               -- the /fl xp window's place (1.14.6, D-146)
    xpWindowSpan = "5m",             -- its choice: "1m" | "5m" | "10m"
    xpWindowSize = nil,              -- its size when resized: { width, height }
    friendsCollapsed = nil,          -- Friends tab: folded Battle.net friends, by id (1.14.0)
    goalsTrackerFolded = nil,        -- folded to one line (1.14.0)
    goals = false,                   -- suggest goals when a session starts (D-116; off unless asked for)
    bestToasts = true,
    eventToasts = true,              -- every event pop-up; off hides them all (D-161)
    eventSticky = true,              -- event notices stay until clicked instead of fading (D-161)
    eventNew = true,                 -- a friend posted a group event (2.0.0, D-157)
    eventSignup = true,              -- someone signed up to my event
    eventReminder = true,            -- 15 minutes before an event I'm in
    eventFull = true,                -- a banner when an event I'm in fills up
    eventChanged = true,             -- an event I signed up for moved or was cancelled (D-169)
    eventWhisperText = nil,          -- my own words for the start whisper (nil: the default)
    restedFull = true,               -- another of my characters is fully rested (D-155)
    restedLow = true,                -- rested XP is under one bubble while playing (D-155)
    legacyToasts = true,             -- Legacy points and rewards earned (WoW Forever, D-167)
    leaderToasts = true,             -- a run of yours made a top 5 on the Leaderboard (D-115)               -- a record of all your characters was beaten (D-115)
    sharingPaused = false,    -- master "pause all sharing"
    shareNameInDungeons = false, -- opt-in: party members who also run the ledger may see your name
    catchUpFromFriends = true, -- friends hand back what you played on another computer, and you theirs (D-128)
    relayFriends = true,      -- pass friends' newer data on between mutual friends, and take theirs (D-124)
    welcomeSeen = false,
    welcomeEveryLogin = true, -- show the welcome panel after every loading screen
    rememberTab = false,      -- open the window on the last tab used (default: always Me)
    askStale = true,          -- on a new character, offer to remove characters not played for 30 days
    debug = false,
}

SettingsDefaults.SCALE_MIN = 0.7
SettingsDefaults.SCALE_MAX = 1.5
SettingsDefaults.SCALE_STEP = 0.1
-- Background opacity (1.13.1, D-131): settings.opacity, nil = the look's own.
SettingsDefaults.OPACITY_MIN = 0.3
SettingsDefaults.OPACITY_MAX = 1.0
SettingsDefaults.OPACITY_STEP = 0.05

function SettingsDefaults.Ensure(settings)
    for k, v in pairs(SettingsDefaults.VALUES) do
        if settings[k] == nil then settings[k] = v end
    end
    -- 1.0.1 development builds briefly had a "parchment" skin; it is "ledger" again.
    if settings.skin == "parchment" then settings.skin = "ledger" end
    -- 1.13.1 (D-131): Plain is the default. Once, everyone still on Ledger (the old
    -- default) moves to Plain and is told how to switch back; Leather stays.
    if not settings.plainDefault then
        if settings.skin == "ledger" then
            settings.skin = "plain"
            settings.lookMovedNotice = true
        end
        settings.plainDefault = true
    end
    if settings.opacity ~= nil then settings.opacity = SettingsDefaults.ClampOpacity(settings.opacity) end
    settings.minimap = settings.minimap or {}
    if settings.minimap.angle == nil then settings.minimap.angle = 225 end
    if settings.minimap.hide == nil then settings.minimap.hide = false end
    return settings
end

function SettingsDefaults.ClampOpacity(v)
    v = math.floor((tonumber(v) or 1) * 20 + 0.5) / 20
    if v < SettingsDefaults.OPACITY_MIN then v = SettingsDefaults.OPACITY_MIN end
    if v > SettingsDefaults.OPACITY_MAX then v = SettingsDefaults.OPACITY_MAX end
    return v
end

function SettingsDefaults.ClampScale(v)
    v = math.floor((tonumber(v) or 1) * 10 + 0.5) / 10
    if v < SettingsDefaults.SCALE_MIN then v = SettingsDefaults.SCALE_MIN end
    if v > SettingsDefaults.SCALE_MAX then v = SettingsDefaults.SCALE_MAX end
    return v
end
