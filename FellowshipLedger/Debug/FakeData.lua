-- Debug/FakeData.lua
-- PURE: no WoW globals. /fl fake builds a SEPARATE data set (FellowshipLedgerDB.fake)
-- with 90 days of history for three of "your" characters, three Battle.net friends
-- with several characters each and one character-only friend. It is deterministic
-- (same seed, same world) so screenshots are repeatable. Every record carries
-- fake = true, the window shows a "fake data" banner, and nothing in it is ever
-- tracked into or sent from: trackers write only to db.characters, and the
-- sharing code (Phase 3) reads only real data.

local _, ns = ...

local FakeData = {}
ns.FakeData = FakeData

FakeData.SEED = 20261104
FakeData.DAYS = 90
FakeData.REALM = "Fakerealm"

local ZONES = { "Elwynn Forest", "Westfall", "Redridge Mountains", "Duskwood", "Stranglethorn Vale", "Arathi Highlands",
    "The Hinterlands", "Tanaris", "Feralas", "Un'Goro Crater" }
local DUNGEONS = { "The Deadmines", "Wailing Caverns", "Shadowfang Keep", "Blackfathom Deeps", "Gnomeregan", "Scarlet Monastery" }
local FAKE_BOSSES = { "Grubjaw the Glutton", "Sister Vellis", "The Ashen Warden", "Old Mossback", "Kael the Hollow" }
local CLASSES = { "WARRIOR", "MAGE", "PRIEST", "ROGUE", "HUNTER", "DRUID", "PALADIN", "WARLOCK", "SHAMAN" }
local ROLES = { "TANK", "HEALER", "DAMAGER", "DAMAGER", "DAMAGER" }
-- Group members named on the Leaderboard (friends who run the ledger, D-115): the
-- fake friends' characters.
local PARTY_NAMES = { "Grimwald", "Vexa", "Brask", "Seraphel", "Okka", "Lune" }

local function newRng(seed)
    local state = seed % 2147483647
    if state <= 0 then state = state + 2147483646 end
    local rng = {}
    function rng.float()
        state = (state * 16807) % 2147483647
        return (state - 1) / 2147483646
    end
    function rng.int(lo, hi) return lo + math.floor(rng.float() * (hi - lo + 1)) end
    function rng.pick(list) return list[rng.int(1, #list)] end
    return rng
end

local function makeCharacter(rng, spec, now, timeFn, dateFn)
    local Days, Character = ns.Days, ns.Character
    local c = Character.Ensure({}, now - FakeData.DAYS * 86400)
    c.fake = true
    c.name, c.realm, c.class, c.race, c.faction = spec.name, FakeData.REALM, spec.class, "Human", "Alliance"
    local level = spec.startLevel
    local played, active = 0, 0
    local sessionId = 0
    local todayKey = Days.Key(now, dateFn)
    for d = FakeData.DAYS - 1, 0, -1 do
        local dayKey = Days.Shift(todayKey, -d, timeFn, dateFn)
        if rng.float() < spec.playChance then
            local y, m, dd = dayKey:match("^(%d+)-(%d+)-(%d+)$")
            local start = timeFn({ year = tonumber(y), month = tonumber(m), day = tonumber(dd), hour = rng.int(9, 20), min = rng.int(0, 59) })
            for _ = 1, rng.int(1, 2) do
                if start > now then break end
                sessionId = sessionId + 1
                local sPlayed = rng.int(20, 180) * 60
                local sActive = math.floor(sPlayed * (0.72 + rng.float() * 0.24))
                local s = ns.Sessions.New(sessionId, start, { level = level, money = 0 })
                s.stop, s.played, s.active = start + sPlayed, sPlayed, sActive
                local function add(field, n)
                    if n and n ~= 0 then
                        ns.Sessions.Add(s, field, n)
                        Days.Add(c.days, dayKey, field, n)
                    end
                end
                add("played", sPlayed)
                add("active", sActive)
                -- Levels: slower as level rises.
                local perLevel = (6 + level * 1.6) * 60
                local gained = math.min(math.floor(sActive / perLevel), 70 - level)
                for i = 1, gained do
                    local lvlActive = math.floor(perLevel * (0.75 + rng.float() * 0.5))
                    c.levels[level + 1] = { from = level, to = level + 1, active = lvlActive,
                        total = math.floor(lvlActive * (1.05 + rng.float() * 0.3)), at = start + i * math.floor(sPlayed / (gained + 1)),
                        zone = ZONES[math.min(#ZONES, math.floor(level / 7) + 1)], xpPerHour = rng.int(8, 30) * 1000 }
                    level = level + 1
                end
                add("levels", gained)
                local quests = rng.int(1, 14)
                add("quests", quests)
                add("questsAccepted", quests + rng.int(0, 3))
                local xp = math.floor(sActive / 3600 * rng.int(8, 30) * 1000)
                add("xp", xp)
                -- Where it came from (D-120); no random draws, so the rest stays the same.
                local q = math.floor(xp * (0.40 + (sessionId % 5) * 0.04))
                local k = math.floor(xp * (0.30 + (sessionId % 3) * 0.05))
                local e = math.floor(xp * ((sessionId % 4 == 0) and 0.06 or 0.02))
                add("xp_quest", q); add("xp_kill", k); add("xp_explore", e); add("xp_other", xp - q - k - e)
                add("kills", rng.int(5, 90))
                if rng.float() < 0.15 then add("rareKills", 1) end
                add("eliteKills", rng.int(0, 4))
                add("deaths", rng.float() < 0.3 and rng.int(1, 2) or 0)
                add("skillUps", rng.int(0, 8))
                add("zonesNew", rng.float() < 0.2 and 1 or 0)
                add("repGained", rng.int(0, 1200))
                local loot, vendor, quest = rng.int(0, 400) * level, rng.int(0, 300) * level, quests * rng.int(20, 90) * level
                local spent = -rng.int(0, 700) * level
                add("money_loot", loot); add("money_vendor", vendor + spent); add("money_quest", quest)
                add("moneyIn", loot + vendor + quest); add("moneyOut", -spent); add("moneyNet", loot + vendor + quest + spent)
                if rng.float() < 0.15 then
                    local done = rng.float() < 0.8
                    add("dungeonsEntered", 1)
                    if done then add("dungeonsCompleted", 1) end
                    add("bossKills", done and 3 or 1) -- the made-up bosses below
                    local party = {}
                    for p = 1, 4 do party[p] = { class = rng.pick(CLASSES), role = ROLES[p + 1] or "DAMAGER" } end
                    c.dungeons[#c.dungeons + 1] = { name = rng.pick(DUNGEONS), entered = start + 600, left = start + 600 + rng.int(18, 55) * 60,
                        duration = rng.int(18, 55) * 60, deaths = rng.int(0, 3), completed = done or nil,
                        completedBy = done and "lastBoss" or nil, difficultyID = 1, party = party, bosses = {}, fake = true }
                    -- Made-up bosses (no random draws, so the rest of the fake set stays the same).
                    local run = c.dungeons[#c.dungeons]
                    run.xp, run.loot = run.duration * 4, run.duration * 9 -- Mobs XP and loot value (D-168), no random draws
                    local names = FAKE_BOSSES
                    local kills = done and 3 or 1
                    for k = 1, kills do
                        run.bosses[k] = { name = names[(#c.dungeons + k - 2) % #names + 1], at = run.entered + math.floor(run.duration * k / 3.4),
                            fight = 35 + ((#c.dungeons * 17 + k * 29) % 70) } -- made up, no random draws (D-104)
                    end
                    run.bossCount = 3
                    if done then run.completedAt = run.bosses[kills].at end
                    -- Levels and one or two named friends (D-115); no random draws.
                    local n = #c.dungeons
                    run.levelMax = level + n % 3
                    for p = 1, 4 do party[p].level = math.max(1, level - (n + p) % 3) end
                    party[1].name, party[1].friend = PARTY_NAMES[n % #PARTY_NAMES + 1], true
                    if n % 2 == 0 then party[2].name, party[2].friend = PARTY_NAMES[(n + 2) % #PARTY_NAMES + 1], true end
                end
                if d < 30 then
                    for q = 1, math.min(quests, 4) do
                        c.questLog[#c.questLog + 1] = { id = 90000 + sessionId * 10 + q, title = "A Task in " .. ZONES[rng.int(1, #ZONES)],
                            at = start + q * 300, xp = rng.int(200, 4000), money = rng.int(0, 5000) }
                    end
                end
                s.levelEnd = level
                c.sessions[#c.sessions + 1] = s
                played, active = played + sPlayed, active + sActive
                start = start + sPlayed + rng.int(60, 240) * 60
            end
        end
    end
    c.level = level
    c.xpp = (level * 137) % 1000 -- how far through the level, for the ring (D-145); no random draw
    -- XP by source per level (D-120), from each level's time and pace; no random draws.
    c.levelXP = {}
    for to, rec in pairs(c.levels) do
        local xp = math.floor((rec.xpPerHour or 10000) * (rec.active or 0) / 3600)
        local q = math.floor(xp * (0.35 + (to % 5) * 0.05))
        local k = math.floor(xp * (0.30 + (to % 3) * 0.06))
        local e = math.floor(xp * ((to % 4 == 0) and 0.08 or 0.02))
        c.levelXP[to - 1] = { quest = q, kill = k, explore = e, other = xp - q - k - e }
    end
    c.clock = { played = played, active = active, pending = 0, last = now, lastActivity = now }
    c.professions["fake1"] = { name = "Mining", rank = math.min(300, level * 5), max = 300, history = {}, lastAt = now - 86400 }
    c.professions["fake2"] = { name = "Cooking", rank = math.min(300, level * 3), max = 300, history = {}, lastAt = now - 3 * 86400 }
    c.lastSeen = now - rng.int(0, 3) * 86400
    -- Rested XP (D-155): read when last seen, some in an inn; no random draws.
    c.rested = { p = (level * 211) % 1400, at = c.lastSeen, resting = level % 3 ~= 0 or nil }
    -- Legacy points (WoW Forever, D-167): account-wide, so every fake character holds the
    -- same reading, the newest is shown; no random draws.
    c.legacy = { points = 12, max = 65, at = c.lastSeen, unspent = 1,
        nodes = { { tree = 1188, name = "Well Rested", rank = 2, max = 5 }, { tree = 1189, name = "Gourmand", rank = 3, max = 3 },
            { tree = 1189, name = "The Quick and the Dead", rank = 2, max = 2 }, { tree = 1187, name = "Deft Hands", rank = 4, max = 5 } },
        rewards = { { level = 15, name = "Holstered Replica Ironforge Air Rifle" }, { level = 25, name = "Spectral Bear Cub" },
            { level = 40, name = "Spectral Bear Tabard" }, { level = 55, name = "Reins of the Spectral Bear" } } }
    c.rested.b = 8
    -- A few quest chains in progress, deaths and notable loot, for previews.
    local chainNames = { "The Venture Co. Menace", "Defias Brotherhood", "Nesingwary's Expedition", "The Missing Diplomat", "Stalvan's Legacy" }
    for i = 1, rng.int(1, 3) do
        local name = chainNames[rng.int(1, #chainNames)]
        local total = rng.int(4, 12)
        c.chains["fake:" .. name] = { name = name, step = rng.int(1, total), total = total, firstQuestID = 990000 + i,
            firstName = "Into " .. ZONES[rng.int(1, #ZONES)], startZone = ZONES[rng.int(1, #ZONES)], source = "game" }
    end
    -- Oldest first, as the trackers append them. Enough of each that "Show all" appears.
    local deaths = rng.int(2, 9)
    for i = 1, deaths do
        local killed = rng.float() < 0.7
        local dLevel = math.max(1, level - (deaths - i))
        c.deathLog[#c.deathLog + 1] = { at = now - (deaths - i + 1) * 86400 - rng.int(0, 80000), zone = ZONES[rng.int(1, #ZONES)],
            level = dLevel, killer = killed and ("Gnoll " .. ({ "Brute", "Mystic", "Poacher" })[rng.int(1, 3)]) or nil,
            killerSpell = killed and "Melee" or nil, killerStatus = killed and "ok" or "none",
            killerLevel = killed and rng.float() < 0.6 and (dLevel + rng.int(0, 3)) or nil }
    end
    local loot = rng.int(3, 8)
    for i = 1, loot do
        c.items[#c.items + 1] = { at = now - (loot - i + 1) * 86400 - rng.int(0, 80000), name = ({ "Gnoll Hide Belt", "Cutthroat's Mantle",
            "Seer's Robe", "Ironforge Breastplate" })[rng.int(1, 4)], quality = rng.int(2, 4), zone = ZONES[rng.int(1, #ZONES)] }
    end
    return c
end

-- Group events (2.0.0, D-157) for every view of the Events tab: upcoming ones (one of
-- mine, one full, one of the other faction) and confirmed history. The fake set's own
-- book (Core/EventBook.lua): never sent. Fake friends' ledger IDs are "fake-l-<n>".
local function makeEvents(out, now)
    local book = { events = {}, signups = {}, confirms = {}, state = {} }
    local hour = now - now % 3600
    local function key(name) return ns.Character.Key(name, FakeData.REALM) end
    local function char(owner, name)
        if owner == "fakeme" then return out.characters[key(name)] end
        for _, f in pairs(out.friends) do
            if f.ledgerId == owner then return f.characters[key(name)] end
        end
    end
    local function lv(owner, name) local c = char(owner, name) return c and c.level or 20 end
    local n = 0
    local function event(owner, byName, fields)
        n = n + 1
        local e = { id = owner .. ":" .. n, v = 1, owner = owner, by = key(byName), byName = byName, status = "open",
            faction = "Alliance", rule = "any", made = now - 86400 }
        for k, v in pairs(fields) do e[k] = v end
        book.events[e.id] = e
        book.signups[e.id] = {}
        return e
    end
    -- A sign-up keeps the level the character had then: friends' characters are put
    -- inside the event's range, so the pictures show a group that fits.
    local function signup(e, signer, name, class, role)
        local level = lv(signer, name)
        if signer ~= "fakeme" and e.min and e.max then level = math.max(e.min, math.min(e.max, level)) end
        book.signups[e.id][signer] = { id = e.id, signer = signer, v = 1, key = key(name), name = name, class = class,
            level = level, faction = e.faction, role = role, status = "in" }
    end
    -- A dungeon for one of my characters' level (from DungeonLevels), not the one in
    -- `avoid`; else `name` with a range around the level. Returns name, min, max.
    local function dungeonFor(level, name, avoid)
        local levels = ns.DungeonLevels
        for _, n in ipairs(levels and levels.InRange(level) or {}) do
            if n ~= avoid then return n, levels.RANGES[n][1], levels.RANGES[n][2] end
        end
        return name, math.max(1, level - 3), level + 4
    end
    local cyndra, brannoc, aelwyn = lv("fakeme", "Cyndra"), lv("fakeme", "Brannoc"), lv("fakeme", "Aelwyn")
    local function confirm(e, run)
        local came = {}
        for _, s in pairs(book.signups[e.id]) do
            came[#came + 1] = { key = s.key, name = s.name, class = s.class, level = s.level, role = s.role }
        end
        table.sort(came, function(a, b) return a.name < b.name end)
        book.confirms[e.id] = { id = e.id, v = 1, happened = true, came = came, run = run }
    end
    local slots = { tank = 1, healer = 1, dps = 3 }
    -- Upcoming
    local sfkName, sfkMin, sfkMax = dungeonFor(cyndra, "Shadowfang Keep")
    local dmName, dmMin, dmMax = dungeonFor(brannoc, "The Deadmines", sfkName)
    local dm = event("fake-l-1", "Grimwald", { kind = "dungeon", dungeon = dmName, at = hour + 26 * 3600, min = dmMin, max = dmMax,
        slots = slots, note = "Bring water, we go fast." })
    signup(dm, "fake-l-1", "Grimwald", "PALADIN", "tank")
    signup(dm, "fakeme", "Brannoc", "WARRIOR", "dps")
    signup(dm, "fake-l-3", "Brask", "WARRIOR", "dps")
    local sfk = event("fake-l-2", "Vexa", { kind = "dungeon", dungeon = sfkName, at = hour + 5 * 3600, min = sfkMin, max = sfkMax, slots = slots })
    signup(sfk, "fake-l-2", "Vexa", "WARLOCK", "dps")
    signup(sfk, "fake-l-1", "Grimwald", "PALADIN", "tank")
    signup(sfk, "fake-l-3", "Lune", "PRIEST", "healer")
    signup(sfk, "fakeme", "Cyndra", "PRIEST", "dps")
    signup(sfk, "fake-l-4", "Wren", "ROGUE", "dps")
    local mine = event("fakeme", "Aelwyn", { kind = "free", title = "Questing night", at = hour + 3 * 86400 + 2 * 3600,
        min = math.max(1, aelwyn - 3), max = aelwyn + 4, note = "Every quest in our logs, start to end. Bring food." })
    signup(mine, "fakeme", "Aelwyn", "MAGE", "any")
    signup(mine, "fake-l-2", "Seraphel", "SHAMAN", "any")
    event("fake-l-3", "Okka", { kind = "dungeon", dungeon = "Razorfen Kraul", faction = "Horde", at = hour + 2 * 86400, min = 25, max = 35, slots = slots })
    -- Past, confirmed
    local past1 = event("fakeme", "Brannoc", { kind = "dungeon", dungeon = "The Deadmines", at = hour - 3 * 86400, min = 17, max = 26, slots = slots })
    for _, s in ipairs({ { "fakeme", "Brannoc", "WARRIOR", "tank" }, { "fake-l-3", "Lune", "PRIEST", "healer" },
        { "fake-l-1", "Grimwald", "PALADIN", "dps" }, { "fake-l-2", "Vexa", "WARLOCK", "dps" } }) do signup(past1, s[1], s[2], s[3], s[4]) end
    confirm(past1, { entered = past1.at + 600, clear = 2460, name = "The Deadmines" })
    local past2 = event("fake-l-1", "Grimwald", { kind = "dungeon", dungeon = "Wailing Caverns", at = hour - 9 * 86400, min = 15, max = 25, slots = slots })
    for _, s in ipairs({ { "fake-l-1", "Grimwald", "PALADIN", "tank" }, { "fakeme", "Cyndra", "PRIEST", "healer" },
        { "fake-l-3", "Brask", "WARRIOR", "dps" }, { "fake-l-2", "Seraphel", "SHAMAN", "dps" }, { "fake-l-4", "Wren", "ROGUE", "dps" } }) do
        signup(past2, s[1], s[2], s[3], s[4])
    end
    confirm(past2, { entered = past2.at + 900, clear = 3180, name = "Wailing Caverns" })
    local past3 = event("fake-l-3", "Brask", { kind = "free", title = "Fishing in Stranglethorn", zone = "Stranglethorn Vale", at = hour - 15 * 86400 })
    signup(past3, "fake-l-3", "Brask", "WARRIOR", "any")
    signup(past3, "fakeme", "Aelwyn", "MAGE", "any")
    confirm(past3, nil)
    return book
end

-- A fake set saved before 2.0.0 has no events: add them (and the ledger IDs they need).
function FakeData.AddEvents(fake, now)
    local i = 0
    local ids = {}
    for id in pairs(fake.friends or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        i = i + 1
        fake.friends[id].ledgerId = fake.friends[id].ledgerId or ("fake-l-" .. i)
    end
    fake.events = makeEvents(fake, now)
    return fake.events
end

-- Returns { characters = { [key] = char }, friends = { [id] = friend } }.
function FakeData.Generate(now, timeFn, dateFn, seed)
    local rng = newRng(seed or FakeData.SEED)
    local out = { characters = {}, friends = {}, createdAt = now, fake = true }
    local mine = {
        { name = "Aelwyn", class = "MAGE", startLevel = 1, playChance = 0.6 },
        { name = "Brannoc", class = "WARRIOR", startLevel = 12, playChance = 0.35 },
        { name = "Cyndra", class = "PRIEST", startLevel = 30, playChance = 0.25 },
    }
    for _, spec in ipairs(mine) do
        out.characters[ns.Character.Key(spec.name, FakeData.REALM)] = makeCharacter(rng, spec, now, timeFn, dateFn)
    end
    -- Personal bests (D-115), worked out from the fake history like Trackers/Records.lua does.
    if ns.Bests then
        out.bests = ns.Bests.New()
        for key, c in pairs(out.characters) do
            c.bests = ns.Bests.New()
            ns.Bests.Update(c.bests, c, key, false)
            ns.Bests.Update(out.bests, c, key, true)
        end
    end
    -- Online friends without the ledger, for the Friends tab's invite list (D-114).
    -- invitedAgo: seconds since the last invite (nil = never).
    out.invites = {
        { id = "fake-inv-1", kind = "bnet", name = "Rowan", character = "Ashbel-" .. FakeData.REALM },
        { id = "fake-inv-2", kind = "bnet", name = "Delphine", character = "Mirelle-" .. FakeData.REALM, invitedAgo = 2 * 86400 },
        { id = "fake-inv-3", kind = "char", name = "Corwin-" .. FakeData.REALM, character = "Corwin-" .. FakeData.REALM, invitedAgo = 17 * 86400 },
    }
    local friends = {
        { id = "fake-bn-1", kind = "bnet", name = "Fennick", tag = "Fennick#0001", online = true, playing = "Grimwald",
          chars = { { "Thistle", "DRUID", 5 }, { "Grimwald", "PALADIN", 20 }, { "Pip", "ROGUE", 1 } } },
        { id = "fake-bn-2", kind = "bnet", name = "Marisol", tag = "Marisol#0002", online = false,
          chars = { { "Seraphel", "SHAMAN", 15 }, { "Vexa", "WARLOCK", 34 } } },
        { id = "fake-bn-3", kind = "bnet", name = "Tobin", tag = "Tobin#0003", online = true, playing = "Lune",
          chars = { { "Hollin", "HUNTER", 1 }, { "Brask", "WARRIOR", 25 }, { "Lune", "PRIEST", 10 }, { "Okka", "MAGE", 40 } } },
        { id = "fake-char-1", kind = "char", name = "Wren-" .. FakeData.REALM, tag = "Wren-" .. FakeData.REALM, online = false,
          chars = { { "Wren", "ROGUE", 8 } } },
    }
    for _, f in ipairs(friends) do
        -- At least 1.7.0, so the fake friends show what 1.7.0 shares (D-104, D-105).
        local version = ns.VERSION
        if ns.Merge and ns.Merge.CompareVersions(version, "1.7.0") ~= 1 then version = "1.7.0" end
        local friend = { kind = f.kind, name = f.name, tag = f.tag, online = f.online, fake = true, version = version,
            playing = f.playing and ns.Character.Key(f.playing, FakeData.REALM) or nil,
            lastUpdated = now - rng.int(5, 3 * 24 * 60) * 60, characters = {} }
        for _, cs in ipairs(f.chars) do
            local spec = { name = cs[1], class = cs[2], startLevel = cs[3], playChance = 0.2 + rng.float() * 0.4 }
            local fc = makeCharacter(rng, spec, now, timeFn, dateFn)
            fc.mask = string.rep("1", #ns.TrackerList.ORDER) -- shares everything, so every friend view has data
            -- What a 1.5.0+ friend shares of their runs (D-095).
            fc.runs = {}
            for _, r in ipairs(fc.dungeons or {}) do
                -- Boss times as a 1.7.0 friend shares them (D-104); no random draws.
                local splits = {}
                for _, b in ipairs(r.bosses or {}) do splits[#splits + 1] = { at = b.at - r.entered, fight = b.fight } end
                -- Boss names, named friends, top level and size as a 1.8.0 friend shares them (D-115).
                local bossNames, names = {}, {}
                for _, b in ipairs(r.bosses or {}) do bossNames[#bossNames + 1] = b.name end
                for _, p in ipairs(r.party or {}) do if p.friend and p.name then names[#names + 1] = p.name end end
                fc.runs[#fc.runs + 1] = { name = r.name, entered = r.entered, duration = r.duration, completed = r.completed,
                    kills = #(r.bosses or {}), bossCount = r.bossCount, deaths = r.deaths,
                    clear = r.completedAt and (r.completedAt - r.entered) or nil, splits = splits,
                    bossNames = bossNames, names = names, levelMax = r.levelMax, size = 1 + #(r.party or {}),
                    xp = r.xp, loot = r.loot }
            end
            -- Blue or better loot as a 1.7.0 friend shares it (D-105); fake items keep their name.
            fc.loot = {}
            for _, it in ipairs(fc.items or {}) do
                if (it.quality or 0) >= 3 then
                    fc.loot[#fc.loot + 1] = { at = it.at, name = it.name, quality = it.quality, zone = it.zone, count = 1 }
                end
            end
            fc.items = nil
            if f.playing == cs[1] then
                -- On this character now: just played, and its data just arrived (shows "now").
                fc.lastSeen = now - 15
                friend.lastUpdated = now - 20
            elseif f.playing then
                fc.lastSeen = math.min(fc.lastSeen, now - 3600) -- their other characters: played earlier
            end
            friend.characters[ns.Character.Key(cs[1], FakeData.REALM)] = fc
        end
        out.friends[f.id] = friend
    end
    -- Ledger IDs (2.0.0), then the events themselves.
    for i, f in ipairs(friends) do out.friends[f.id].ledgerId = "fake-l-" .. i end
    out.events = makeEvents(out, now)
    return out
end
