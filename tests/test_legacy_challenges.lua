-- Legacy Challenges (D-171): under each challenge in the game's window, which of my
-- characters earned it or which is closest (Core/Legacy.lua, pure), and the line on the
-- window's cards in the mock game (UI/LegacyChallenges.lua).
local H = ...
local ns = H.pureNamespace()
local Lg, L = ns.Legacy, ns.L
local Mock = dofile(H.ROOT .. "/tests/wowmock.lua")
local T0 = 1800000000

local CLASSES = { Hunter = "HUNTER", Priest = "PRIEST", Mage = "MAGE", Paladin = "PALADIN" }

-- Austin's characters, from his saved data (2026-12-27), cut down.
local function chars()
    return {
        ["Tarahallow-Soldecouple"] = { name = "Tarahallow", class = "PRIEST", level = 40,
            professions = { [333] = { name = "Enchanting", rank = 190 }, [197] = { name = "Tailoring", rank = 161 } },
            achievements = { { id = 62000, name = "Novice Priest", at = 100 }, { id = 62018, name = "Journeyman Enchanter", at = 200 } } },
        ["Tarahawk-Soldecouple"] = { name = "Tarahawk", class = "HUNTER", level = 43,
            professions = { [165] = { name = "Leatherworking", rank = 145 }, [393] = { name = "Skinning", rank = 271 } } },
        ["Penny-Spent"] = { name = "Penny", class = "HUNTER", level = 2 },
        ["Arcabekk-Soldecouple"] = { name = "Arcabekk", class = "MAGE", level = 17,
            professions = { [202] = { name = "Engineering", rank = 102 } } },
    }
end

local function info(t)
    t.completed = t.completed == true
    return t
end

local ENCH_150 = info({ id = 62018, category = "Enchanting", description = "Reach 150 skill in Enchanting for the first time.",
    completed = true, criteriaType = 7, assetID = 333, reqQuantity = 150 })
local ENCH_225 = info({ id = 62019, category = "Enchanting", description = "Reach 225 skill in Enchanting for the first time.",
    criteriaType = 7, assetID = 333, reqQuantity = 225 })
local HUNTER_25 = info({ id = 61989, category = "Hunter", description = "Reach level 25 for the first time on a Hunter.",
    completed = true, earnedBy = "Tarahawk", criteriaType = 5, reqQuantity = 25 })
local HUNTER_45 = info({ id = 61990, category = "Hunter", description = "Reach level 45 for the first time on a Hunter.",
    criteriaType = 5, reqQuantity = 45 })

local function line(i, c) return Lg.ChallengeLine(Lg.ChallengeStatus(i, CLASSES, c or chars()), i, L) end

H.test("legacy challenges: what each one asks for", function()
    local c = chars()
    local t = Lg.ChallengeTarget(HUNTER_45, CLASSES, c)
    H.eq(t.kind, "class"); H.eq(t.class, "HUNTER"); H.eq(t.need, 45)
    t = Lg.ChallengeTarget(ENCH_225, CLASSES, c)
    H.eq(t.kind, "prof"); H.eq(t.skill, 333); H.eq(t.need, 225)
    -- No criteria read: the number in the text, the category's name.
    t = Lg.ChallengeTarget({ category = "Leatherworking", description = "Reach 225 skill in Leatherworking for the first time." }, CLASSES, c)
    H.eq(t.kind, "prof"); H.eq(t.name, "leatherworking"); H.eq(t.need, 225)
    t = Lg.ChallengeTarget({ category = "hunter", description = "Reach level 60 for the first time on a Hunter." }, CLASSES, c)
    H.eq(t.kind, "class"); H.eq(t.need, 60, "any case")
    -- A skill challenge none of my characters has is still a profession, by its criteria.
    t = Lg.ChallengeTarget({ category = "Blacksmithing", criteriaType = 7, assetID = 164, reqQuantity = 150 }, CLASSES, c)
    H.eq(t.kind, "prof")
    H.eq(Lg.ChallengeTarget({ category = "Adventure", description = "Complete 5 dungeons." }, CLASSES, c).kind, "other")
    H.eq(Lg.ChallengeTarget(nil).kind, "other")
end)

H.test("legacy challenges: earned by, or the closest character", function()
    H.eq(line(ENCH_150), "Earned by Tarahallow", "seen earned by the ledger")
    H.eq(line(HUNTER_25), "Earned by Tarahawk", "the game's own answer")
    H.eq(line(ENCH_225), "Closest: Tarahallow, 190 / 225")
    H.eq(line(HUNTER_45), "Closest: Tarahawk, 43 / 45", "the highest Hunter, not Penny")
    -- The game's earnedBy wins over what the ledger saw, realm cut off.
    H.eq(line(info({ id = 62018, category = "Enchanting", completed = true, earnedBy = "Taraform-Soldecouple", criteriaType = 7, assetID = 333, reqQuantity = 150 })),
        "Earned by Taraform")
    -- Earned before the ledger and the game names nobody: someone who qualifies.
    local c = chars()
    c["Tarahallow-Soldecouple"].achievements = {}
    H.eq(line(ENCH_150, c), "Earned by Tarahallow")
    H.eq(line(info({ id = 62000, category = "Priest", completed = true, criteriaType = 5, reqQuantity = 25 }), {}), "Earned on your account")
    -- Nobody has it.
    H.eq(line(info({ id = 1, category = "Paladin", criteriaType = 5, reqQuantity = 25 })), "None of your characters is a Paladin")
    H.eq(line(info({ id = 2, category = "Blacksmithing", criteriaType = 7, assetID = 164, reqQuantity = 150 })), "None of your characters has Blacksmithing")
    -- Not marked earned yet, but a character is past it.
    H.eq(line(info({ id = 3, category = "Skinning", criteriaType = 7, assetID = 393, reqQuantity = 225 })), "Tarahawk already qualifies")
    -- Other challenges: only who earned them.
    H.eq(line(info({ id = 62031, category = "Adventure", completed = true })), "Earned on your account")
    H.eq(line(info({ id = 62032, category = "Adventure" })), nil)
end)

H.test("legacy challenges: the hover list, best first", function()
    local s = Lg.ChallengeStatus(HUNTER_45, CLASSES, chars())
    H.eq(#s.rows, 2)
    H.eq(s.rows[1].name, "Tarahawk"); H.eq(s.rows[2].name, "Penny")
    H.ok(not s.rows[1].done)
    s = Lg.ChallengeStatus(HUNTER_25, CLASSES, chars())
    H.ok(s.rows[1].done and not s.rows[2].done)
    H.eq(s.meets[1], "Tarahawk")
end)

-- The game's window in the mock -----------------------------------------------------

local ACH = {
    [62018] = { "Journeyman Enchanter", true, "Reach 150 skill in Enchanting for the first time.", "", 7, 333, 150, 10 },
    [62019] = { "Expert Enchanter", false, "Reach 225 skill in Enchanting for the first time.", "", 7, 333, 225, 10 },
    [61990] = { "Experienced Hunter", false, "Reach level 45 for the first time on a Hunter.", "", 5, 0, 45, 11 },
}

local function boot(flavor)
    local retail = flavor == "Retail"
    local env = Mock.new({ interface = retail and 120105 or 16001, tocFlavor = flavor, now = T0 })
    env.FellowshipLedgerDB = nil
    env.LOCALIZED_CLASS_NAMES_MALE = { HUNTER = "Hunter", PRIEST = "Priest", MAGE = "Mage" }
    env.GetAchievementInfo = function(id)
        local a = ACH[id]
        if not a then return nil end
        return id, a[1], 10, a[2], 1, 1, 26, a[3], 0, 1, "", false, false, a[4]
    end
    env.GetAchievementCategory = function(id) return ACH[id] and ACH[id][8] end
    env.GetCategoryInfo = function(cat) return ({ [10] = "Enchanting", [11] = "Hunter" })[cat], 5 end
    env.GetAchievementNumCriteria = function() return 1 end
    env.GetAchievementCriteriaInfo = function(id)
        local a = ACH[id]
        return a[3], a[5], a[2], 0, a[7], "", 0, a[6]
    end
    local cards = {}
    for _, id in ipairs({ 62018, 62019, 61990 }) do
        local card = Mock.makeFrame("Button")
        card.id = id
        card.description = Mock.makeFrame("FontString")
        card:Show()
        cards[#cards + 1] = card
    end
    local window = Mock.makeFrame("Frame", "AchievementFrame")
    window:Show()
    env.AchievementFrame = window
    env.AchievementFrameAchievements = { ScrollBox = { ForEachFrame = function(_, fn) for _, c in ipairs(cards) do fn(c) end end } }
    local ns_ = Mock.loadToc(H, env, retail and "FellowshipLedger_Mainline.toc" or "FellowshipLedger_Forever.toc")
    Mock.fire(env, "ADDON_LOADED", "FellowshipLedger")
    Mock.fire(env, "PLAYER_LOGIN")
    Mock.fire(env, "PLAYER_ENTERING_WORLD", true, false)
    -- My characters.
    local db = ns_.db.characters
    local me = ns_.Store.char
    me.class, me.level = "PRIEST", 40
    me.professions[333] = { name = "Enchanting", rank = 190 }
    db["Tarahawk-Soldecouple"] = { name = "Tarahawk", class = "HUNTER", level = 43, professions = {} }
    Mock.runTimers(env)
    return env, ns_, cards
end

local function text(card)
    local fs = rawget(card, "flLegacyLine")
    return fs and fs:IsShown() and fs:GetText() or nil
end

H.test("legacy challenges window: a line under each card, off with the setting, nothing on retail", function()
    local env, ns_, cards = boot("Forever")
    local LC = ns_.LegacyChallenges
    LC.Update()
    H.eq(LC.how, "scrollbox")
    H.eq(text(cards[1]), "Earned by " .. ns_.Store.char.name, "earned; the game names nobody, so one who qualifies")
    H.eq(text(cards[2]), "Closest: " .. ns_.Store.char.name .. ", 190 / 225")
    H.eq(text(cards[3]), "Closest: Tarahawk, 43 / 45")
    H.eq(LC.cards, 3)
    -- The game says who earned it.
    ACH[62018][4] = "Tarahallow"
    LC.Forget()
    LC.Update()
    H.eq(text(cards[1]), "Earned by Tarahallow")
    -- An open card shows the game's details instead.
    cards[2].collapsed = false
    LC.Update()
    H.eq(text(cards[2]), nil)
    cards[2].collapsed = nil
    -- Off in Settings: the lines go.
    ns_.db.settings.legacyChallenges = false
    LC.Update()
    H.eq(text(cards[1]), nil); H.eq(text(cards[3]), nil)
    local ok, detail = LC.Describe()
    H.ok(ok, detail)
    -- Retail: never started.
    local _, nsR, cardsR = boot("Retail")
    H.ok(not nsR.LegacyChallenges.started)
    nsR.LegacyChallenges.Update()
    H.eq(text(cardsR[1]), nil)
    ACH[62018][4] = ""
end)

H.test("legacy challenges window: found again when the game makes a new one after login (old-style buttons list)", function()
    local env, ns_ = boot("Forever")
    local LC = ns_.LegacyChallenges
    -- Forever, 2026-12-27: the AchievementFrame seen at login was not the window later shown.
    env.AchievementFrame:Hide()
    env.AchievementFrameAchievements = nil
    local card = Mock.makeFrame("Button")
    card.id = 61990
    card.description = Mock.makeFrame("FontString")
    card.collapsed = true
    card:Show()
    env.AchievementFrameAchievementsContainer = { buttons = { card } }
    local window = Mock.makeFrame("Frame", "AchievementFrame")
    env.AchievementFrame = window
    Mock.advance(env, 2, 1)
    H.eq(text(card), nil, "closed: nothing looked at")
    window:Show()
    Mock.advance(env, 2, 1)
    H.eq(LC.how, "buttons")
    H.eq(text(card), "Closest: Tarahawk, 43 / 45")
    local ok, detail = LC.Describe()
    H.ok(ok and detail:find("hooked 2 times", 1, true) and detail:find("same frame true", 1, true), detail)
end)

H.test("legacy challenges window: LegacySystemFrame, a card five frames deep with no description field", function()
    local env, ns_ = boot("Forever")
    local LC = ns_.LegacyChallenges
    -- Forever, 2026-12-27: the achievement window is never shown; the challenges are in
    -- LegacySystemFrame, each card an unnamed Button with .id, inside four unnamed frames.
    env.AchievementFrame:Hide()
    local function kids(f, list) f.GetChildren = function() return unpack(list) end end
    local desc = Mock.makeFrame("FontString")
    desc.GetObjectType = function() return "FontString" end
    desc:SetText(ACH[61990][3])
    local card = Mock.makeFrame("Button")
    card.id = 61990
    card.GetRegions = function() return desc end
    kids(card, {})
    card:Show()
    local tab = Mock.makeFrame("Button")    -- a tab with a small id: not an achievement
    tab.id = 2
    tab:Show()
    local inner = card
    for _ = 1, 4 do
        local f = Mock.makeFrame("Frame")
        kids(f, { inner })
        f:Show()
        inner = f
    end
    local window = Mock.makeFrame("Frame", "LegacySystemFrame")
    kids(window, { tab, inner })
    env.LegacySystemFrame = window
    Mock.advance(env, 2, 1)
    H.eq(text(card), nil, "closed: nothing looked at")
    window:Show()
    Mock.advance(env, 2, 1)
    H.eq(LC.how, "children of LegacySystemFrame")
    H.eq(LC.found, 2, "the card and the tab carry ids")
    H.eq(LC.cards, 1, "only the achievement gets a line")
    H.eq(text(card), "Closest: Tarahawk, 43 / 45")
    H.eq(rawget(tab, "flLegacyLine"), nil)
    local ok, detail = LC.Describe()
    H.ok(ok and detail:find("LegacySystemFrame, hooked", 1, true) and detail:find("open now", 1, true), detail)
end)
