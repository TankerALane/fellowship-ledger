-- Comms/EventCodec.lua
-- PURE: no WoW globals. The wire format of group events (2.0.0, D-157; docs/PROTOCOL.md):
--   E  events     "e,<id>,<v>,<owner>,<by>,<byName>,<kind>,<at>,<faction>,<min>,<max>,<rule>,
--                  <slots t.h.d>,<status>,<made>,<title>,<dungeon>,<zone>,<quests a;b>,<note>"
--   G  sign-ups   "g,<id>,<signer>,<v>,<key>,<name>,<class>,<level>,<faction>,<role>,<status>"
--   K  confirms   "k,<id>,<v>,<happened 1|0>,<runEntered>,<runClear>,<runName>" and one
--                  "a,<key>,<name>,<class>,<level>,<role>" per person who came
-- Several records go in one message, separated by "~". In a REQUEST (added after the
-- records older versions read):
--   "ev,<id>,<v>,<sum>,<kv>"  an event I hold, its sign-ups' sum and its confirm's version
--   "ow,<ledgerId>"           a ledger whose events I may hold (a direct friend, or me)
-- Versions before 2.0.0 skip all of it: unknown message types and records are ignored.

local _, ns = ...
local Codec = ns.Codec

local EC = {}
ns.EventCodec = EC

local E, U = Codec.Escape, Codec.Unescape

local function split(s, sep)
    local out = {}
    for piece in (s .. sep):gmatch("(.-)" .. sep) do out[#out + 1] = piece end
    return out
end
local function num(v) return v ~= nil and v ~= "" and tostring(v) or "" end
local function opt(v) v = U(v or ""); return v ~= "" and v or nil end

local ROLE = { tank = "t", healer = "h", dps = "d", any = "a" }
local ROLE_BACK = { t = "tank", h = "healer", d = "dps", a = "any" }
local KIND = { dungeon = "d", quest = "q", free = "f" }
local KIND_BACK = { d = "dungeon", q = "quest", f = "free" }
local FACTION = { Horde = "H", Alliance = "A" }
local FACTION_BACK = { H = "Horde", A = "Alliance" }

function EC.EncodeEvent(e)
    local slots = e.slots and string.format("%d.%d.%d", e.slots.tank or 0, e.slots.healer or 0, e.slots.dps or 0) or ""
    local quests = {}
    for _, q in ipairs(e.quests or {}) do quests[#quests + 1] = tostring(q) end
    return table.concat({ "e", E(e.id), num(e.v), E(e.owner), E(e.by), E(e.byName), KIND[e.kind] or "f", num(e.at),
        FACTION[e.faction] or "", num(e.min), num(e.max), e.rule == "at" and "l" or "a", slots,
        e.status == "cancelled" and "c" or "o", num(e.made), E(e.title), E(e.dungeon), E(e.zone),
        table.concat(quests, ";"), E(e.note) }, ",")
end

function EC.EncodeSignup(s)
    return table.concat({ "g", E(s.id), E(s.signer), num(s.v), E(s.key), E(s.name), E(s.class), num(s.level),
        FACTION[s.faction] or "", ROLE[s.role] or "a", s.status == "out" and "o" or "i" }, ",")
end

function EC.EncodeConfirm(k)
    local recs = { table.concat({ "k", E(k.id), num(k.v), k.happened and "1" or "0", num(k.run and k.run.entered),
        num(k.run and k.run.clear), E(k.run and k.run.name) }, ",") }
    for _, c in ipairs(k.came or {}) do
        recs[#recs + 1] = table.concat({ "a", E(c.key), E(c.name), E(c.class), num(c.level), ROLE[c.role] or "a" }, ",")
    end
    return table.concat(recs, "~")
end

-- A list of records of one kind, joined for one message.
function EC.Join(list, encode)
    local parts = {}
    for _, r in ipairs(list or {}) do parts[#parts + 1] = encode(r) end
    return table.concat(parts, "~")
end

-- Decoding gives raw records; ns.GroupEvents.Valid* checks them.
function EC.Decode(body)
    local out = { events = {}, signups = {}, confirms = {} }
    local current
    for _, rec in ipairs(split(body or "", "~")) do
        local f = split(rec, ",")
        if f[1] == "e" and #f >= 20 then
            local quests = {}
            for q in (f[19] or ""):gmatch("(%d+)") do quests[#quests + 1] = tonumber(q) end
            local t, h, d = (f[13] or ""):match("^(%d+)%.(%d+)%.(%d+)$")
            out.events[#out.events + 1] = { id = U(f[2]), v = tonumber(f[3]), owner = U(f[4]), by = opt(f[5]),
                byName = opt(f[6]), kind = KIND_BACK[f[7]], at = tonumber(f[8]), faction = FACTION_BACK[f[9]],
                min = tonumber(f[10]), max = tonumber(f[11]), rule = f[12] == "l" and "at" or "any",
                slots = t and { tank = tonumber(t), healer = tonumber(h), dps = tonumber(d) } or nil,
                status = f[14] == "c" and "cancelled" or "open", made = tonumber(f[15]), title = opt(f[16]),
                dungeon = opt(f[17]), zone = opt(f[18]), quests = quests, note = opt(f[20]) }
        elseif f[1] == "g" and #f >= 11 then
            out.signups[#out.signups + 1] = { id = U(f[2]), signer = U(f[3]), v = tonumber(f[4]), key = U(f[5]),
                name = opt(f[6]), class = opt(f[7]), level = tonumber(f[8]), faction = FACTION_BACK[f[9]],
                role = ROLE_BACK[f[10]] or "any", status = f[11] == "o" and "out" or "in" }
        elseif f[1] == "k" and #f >= 7 then
            current = { id = U(f[2]), v = tonumber(f[3]), happened = f[4] == "1", came = {} }
            if tonumber(f[5]) then current.run = { entered = tonumber(f[5]), clear = tonumber(f[6]), name = opt(f[7]) } end
            out.confirms[#out.confirms + 1] = current
        elseif f[1] == "a" and current and #f >= 6 then
            current.came[#current.came + 1] = { key = U(f[2]), name = opt(f[3]), class = opt(f[4]), level = tonumber(f[5]),
                role = ROLE_BACK[f[6]] or "any" }
        end
    end
    return out
end

-- The REQUEST's event records: digest = { { id, v, sum, kv } }, owners = { ledgerId, ... }.
function EC.EncodeDigest(digest, owners)
    local recs = {}
    for _, d in ipairs(digest or {}) do
        recs[#recs + 1] = table.concat({ "ev", E(d.id), num(d.v), E(d.sum), num(d.kv or 0) }, ",")
    end
    for _, o in ipairs(owners or {}) do recs[#recs + 1] = "ow," .. E(o) end
    return table.concat(recs, "~")
end

-- From a REQUEST body: theirs = { [id] = { v, sum, kv } }, owners = { [ledgerId] = true },
-- and whether it had any event records at all (a ledger from before 2.0.0 has none).
function EC.DecodeDigest(body)
    local theirs, owners, any = {}, {}, false
    for _, rec in ipairs(split(body or "", "~")) do
        local f = split(rec, ",")
        if f[1] == "ev" and f[2] and f[2] ~= "" then
            theirs[U(f[2])] = { v = tonumber(f[3]) or 0, sum = U(f[4] or ""), kv = tonumber(f[5]) or 0 }
            any = true
        elseif f[1] == "ow" and f[2] and f[2] ~= "" then
            owners[U(f[2])] = true
            any = true
        end
    end
    return theirs, owners, any
end
