-- Comms/EventSync.lua
-- Group events between friends (2.0.0, D-157; docs/PROTOCOL.md "Group events"):
--   * A new or changed record (an event, a sign-up, a confirm) goes at once to every
--     online friend whose ledger takes events (their HELLO has "f,...,events").
--   * Every REQUEST lists the events I hold ("ev": version, sign-ups' sum, confirm's
--     version) and the ledgers whose events I may hold ("ow": my direct friends and me).
--     The answer carries only what the asker lacks or holds older: events, all sign-ups
--     of an event whose sum differs, newer confirms.
--   * Relay: I pass on a friend's event only to someone who lists that friend as a
--     direct friend, only when the friend allows relaying and has not blocked them
--     (the D-124 rules). A friend of a friend never sees your event.
--   * Catch-up: friends hand my own events and sign-ups back to my other computer.
--   * Pausing sharing stops my events, sign-ups and confirms going out, relays included.
--   * Never sent: the /fl fake set; blocked friends get nothing and are not listened to.
-- Older versions never get E, G or K, and skip the REQUEST's event records.

local _, ns = ...
local EC, GE = ns.EventCodec, ns.GroupEvents
local Transport, Friends = ns.Transport, ns.Friends

local ES = {}
ns.EventSync = ES

ES.PER_MESSAGE = 4 -- records in one message (a few pieces each)
ES.stats = { sent = 0, received = 0, dropped = 0 }

local function paused() return ns.db.settings.sharingPaused end
local function EB() return ns.EventBook end

local function destFor(peer)
    return { transport = peer.transport, target = peer.target, peerId = peer.id }
end

-- Ledgers whose events I may hold: me, and my direct friends who are not blocked.
function ES.Owners()
    local out = { EB().Me() }
    for id, f in pairs(ns.db.friends or {}) do
        local ledger = EB().FriendLedger(id, f)
        if ledger and not ns.FriendsModel.IsBlocked(ns.db.blocklist, f) then out[#out + 1] = ledger end
    end
    table.sort(out)
    return out
end

-- The REQUEST's event records (Sync.RequestFrom adds them for friends who take events).
function ES.Digest()
    if not ns.db or ns.Data.IsFake() then return "" end
    local book = GE.Book(ns.db.groupEvents)
    ns.db.groupEvents = book
    return EC.EncodeDigest(GE.Digest(book, EB().ServerNow()), ES.Owners())
end

-- May this event go to peer? Mine always; peer's own back to them (catch-up); another
-- friend's only when relaying is on, that friend allows it and has not blocked peer.
function ES.MayShare(peer)
    return function(e)
        if e.owner == EB().Me() then return true end
        local id, f = EB().FriendBy(e.owner)
        if not f then return false end
        if id == peer.id then return true end
        if not ns.Sync.RelayOn() or not f.relay then return false end
        return not ns.Relay.BlockedByOwner(f, peer)
    end
end

local function sendList(peer, kind, list, encode)
    local n = 0
    for i = 1, #list, ES.PER_MESSAGE do
        local chunk = {}
        for j = i, math.min(#list, i + ES.PER_MESSAGE - 1) do chunk[#chunk + 1] = list[j] end
        local body = kind == "K" and EC.Join(chunk, EC.EncodeConfirm) or EC.Join(chunk, encode)
        n = n + Transport.Send(destFor(peer), kind, body)
        ES.stats.sent = ES.stats.sent + #chunk
    end
    return n
end

-- Answer a REQUEST's event records (Sync's Q handler).
function ES.Answer(peer, body)
    if not ns.db or paused() or Friends.IsBlocked(peer) then return 0 end
    local theirs, owners, any = EC.DecodeDigest(body)
    if not any then return 0 end
    local book = GE.Book(ns.db.groupEvents)
    ns.db.groupEvents = book
    local out = GE.ToSend(book, EB().ServerNow(), theirs, owners, ES.MayShare(peer))
    local n = sendList(peer, "E", out.events, EC.EncodeEvent)
    n = n + sendList(peer, "G", out.signups, EC.EncodeSignup)
    n = n + sendList(peer, "K", out.confirms, EC.EncodeConfirm)
    return n
end

-- A new or changed record of mine, to every online friend who takes events.
function ES.Broadcast(kind, records)
    if not ns.db or paused() or ns.Data.IsFake() then return 0 end
    local encode = kind == "E" and EC.EncodeEvent or kind == "G" and EC.EncodeSignup or EC.EncodeConfirm
    local n = 0
    for id, peer in pairs(Friends.peers) do
        local f = ns.db.friends[id]
        if peer.online and peer.target and f and f.events and not Friends.IsBlocked(peer) then
            n = n + sendList(peer, kind, records, encode)
        end
    end
    return n
end

-- Receiving ------------------------------------------------------------------------------

-- Is this ledger one I do not listen to (a blocked friend's)?
local function blockedLedger(ledger)
    for id, f in pairs(ns.db.friends or {}) do
        if EB().FriendLedger(id, f) == ledger and ns.FriendsModel.IsBlocked(ns.db.blocklist, f) then return true end
    end
    return false
end

-- May I keep a record owned by `owner` that came from peer? From the owner directly;
-- relayed for a direct friend's (relaying on); my own back from a friend (catch-up on).
function ES.Accepts(peer, owner)
    if blockedLedger(owner) then return false end
    local f = ns.db.friends[peer.id]
    if EB().FriendLedger(peer.id, f) == owner then return true end
    if owner == EB().Me() then return ns.Sync.CatchUpOn() end
    return ns.Sync.RelayOn() and EB().FriendBy(owner) ~= nil
end

local function realBook()
    ns.db.groupEvents = GE.Book(ns.db.groupEvents)
    return ns.db.groupEvents
end

local function onEvents(peer, body)
    local got = EC.Decode(body)
    local book = realBook()
    for _, raw in ipairs(got.events) do
        local e = GE.Valid(raw)
        if e and ES.Accepts(peer, e.owner) and GE.Newer(book.events[e.id], e) then
            local before = book.events[e.id]
            book.events[e.id] = e
            ES.stats.received = ES.stats.received + 1
            if e.owner ~= EB().Me() then
                if before == nil then EB().NewFromFriend(e) else EB().Changed(before, e) end -- moved or cancelled (D-169)
            end
        else
            ES.stats.dropped = ES.stats.dropped + 1
        end
    end
    EB().Refresh()
end

local function onSignups(peer, body)
    local got = EC.Decode(body)
    local book = realBook()
    for _, raw in ipairs(got.signups) do
        local s = GE.ValidSignup(raw)
        local e = s and book.events[s.id]
        local okSigner = s and not blockedLedger(s.signer) and not (ns.db.blocklist or {})[s.key]
            and (s.signer ~= EB().Me() or ns.Sync.CatchUpOn())
        local list = e and book.signups[s.id]
        if e and okSigner and GE.Newer(list and list[s.signer], s) then
            book.signups[s.id] = list or {}
            local before = book.signups[s.id][s.signer]
            book.signups[s.id][s.signer] = s
            ES.stats.received = ES.stats.received + 1
            if s.status == "in" and not (before and before.status == "in") then EB().SignedUp(e, s) end
            EB().CheckFull(e)
        else
            ES.stats.dropped = ES.stats.dropped + 1
        end
    end
    EB().Refresh()
end

local function onConfirms(peer, body)
    local got = EC.Decode(body)
    local book = realBook()
    for _, raw in ipairs(got.confirms) do
        local k = GE.ValidConfirm(raw)
        local e = k and book.events[k.id]
        if e and ES.Accepts(peer, e.owner) and GE.Newer(book.confirms[k.id], k) then
            book.confirms[k.id] = k
            ES.stats.received = ES.stats.received + 1
        else
            ES.stats.dropped = ES.stats.dropped + 1
        end
    end
    EB().Refresh()
end

Transport.handlers.E = function(peer, body) if ns.db then onEvents(peer, body) end end
Transport.handlers.G = function(peer, body) if ns.db then onSignups(peer, body) end end
Transport.handlers.K = function(peer, body) if ns.db then onConfirms(peer, body) end end
