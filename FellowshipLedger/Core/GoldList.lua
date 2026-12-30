-- Core/GoldList.lua
-- PURE: no WoW globals. The list of my characters' gold for the bags' money tooltip
-- (D-166): which characters are known, in which order, cut to a length, and the total.
--
-- char.balance = { copper, at }: the character's money when this computer last read it
-- (Trackers/Gold.lua). It stays on this computer: never in a message to friends, and
-- not in /fl export (tests/test_bag_gold.lua checks both).

local _, ns = ...

local GoldList = {}
ns.GoldList = GoldList

GoldList.MAX_ROWS = 15 -- characters listed, the current one included

-- Remember a reading. copper: a plain number, or nil when the game gave none.
function GoldList.Save(char, copper, at)
    if not char or type(copper) ~= "number" then return false end
    char.balance = { copper = copper, at = at }
    return true
end

-- The last known money of a character, or nil when there is none. Without a saved
-- balance: its newest session's end, or that session's start (moneyEnd is only set when
-- money changed). Sessions handed back by a friend (recovered, D-128) were played on
-- another computer and never carry money, so they are passed over.
function GoldList.Balance(char)
    if type(char) ~= "table" then return nil end
    local b = char.balance
    if type(b) == "table" and type(b.copper) == "number" then return b.copper end
    local sessions = char.sessions or {}
    for i = #sessions, 1, -1 do
        local s = sessions[i]
        if not s.recovered then
            if type(s.moneyEnd) == "number" then return s.moneyEnd end
            if type(s.moneyStart) == "number" then return s.moneyStart end
            return nil
        end
    end
    return nil
end

-- characters: my own (db.characters). currentKey: the one being played; currentCopper:
-- its money right now (nil: use what is saved). max: rows to list (MAX_ROWS).
-- faction: the current character's faction ("Alliance", "Horde"); characters recorded
-- with another faction are left out, list and total alike (gold cannot cross factions;
-- Austin, 2026-12-30). A character with no recorded faction is kept, and the current
-- one always is.
-- Returns { rows = { { key, name, class, copper, current } }, more, total }: the current
-- character first, then the most gold first; more = known characters not listed; total
-- covers every known one, listed or not. Characters with no known amount are left out.
function GoldList.SameFaction(c, faction)
    if type(faction) ~= "string" or faction == "" then return true end
    local f = type(c) == "table" and c.faction
    return type(f) ~= "string" or f == "" or f == faction
end

function GoldList.Build(characters, currentKey, currentCopper, max, faction)
    local all, total = {}, 0
    for key, c in pairs(characters or {}) do
        local current = key == currentKey
        local copper = (current or GoldList.SameFaction(c, faction))
            and (current and type(currentCopper) == "number" and currentCopper or GoldList.Balance(c)) or nil
        if copper then
            all[#all + 1] = { key = key, name = c.display or c.name or key, class = c.class, copper = copper, current = current }
            total = total + copper
        end
    end
    table.sort(all, function(a, b)
        if a.current ~= b.current then return a.current end
        if a.copper ~= b.copper then return a.copper > b.copper end
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)
    local rows = {}
    for i = 1, math.min(#all, max or GoldList.MAX_ROWS) do rows[i] = all[i] end
    return { rows = rows, more = #all - #rows, total = total }
end
