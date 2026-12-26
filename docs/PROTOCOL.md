# Sync protocol (version 1)

How Fellowship Ledger clients share data with friends. Code: `Comms/Codec.lua` (format), `Comms/Transport.lua` (send queue and receiving), `Comms/Sync.lua` (the conversation), `Comms/Friends.lua` (who counts as a friend) and `Comms/Merge.lua` (storing what arrives).

## Rules that never bend

- **Flavor separation.** Forever uses the prefix `FLDGF` and retail uses `FLDGR`. Every piece also carries a flavor code (`F` or `R`), and a piece whose code is not ours is dropped (`stats.dropped`). Battle.net friends are only messaged when their game account's `wowProjectID` equals our `WOW_PROJECT_ID`.
- **Friends only.** We only message, and only accept messages from, Battle.net friends whose WoW game account is online on our flavor, and character friends (`C_FriendList`). The exceptions are the party NAME note (accepted from the party or instance channel) and `/fl commtest` whispers to yourself. Everything else is ignored.
- **Block list.** Blocked BattleTags or `Name-Realm` keys get nothing, and anything they send is dropped.
- **Only shared data.** A character is announced only if it shares at least one tracker. DATA carries only the fields of shared trackers. Played and active time go along whenever the character shares anything. "Pause all sharing" announces no characters and sends no DATA, but still says hello and asks friends for theirs.
- **Never in combat.** The queue holds while `InCombatLockdown()` is true, during a boss encounter (`ENCOUNTER_START` to `ENCOUNTER_END`), while `C_ChatInfo.InChatMessagingLockdown()` is true, and for 30 s after an `AddOnMessageLockdown` result.
- **Never fake.** Only `db.characters` is read. The `/fl fake` set is never sent.
- **Never chat.** Only addon-message events are read: `BN_CHAT_MSG_ADDON` and `CHAT_MSG_ADDON` with our prefix.

## Wire format

Every addon message is one piece:

```
<proto>|<flavor>|<type>|<msgId>|<seq>|<total>|<payload piece>
1|R|D|3a17|2|9|...
```

- `type`: `H` HELLO, `Q` REQUEST, `D` DATA, `N` NAME, `T` TEST, `R` RELAY (1.11.0), `S` START (1.11.1), `C` CATCHUP (1.12.0), `B` / `A` Battle.net size test and its answer (2.0.1).
- `msgId`: hex, unique per sender session.
- `seq` and `total`: piece number and count. Pieces reassemble in any order, and duplicates are ignored. A half-received message is dropped after 120 s.
- **Piece size:** header included. Battle.net: 4000 bytes (2.0.1, D-165; `/fl bntest` showed 4078 arrives whole and larger is refused with `InvalidMessage`), set with `/fl comms bnsize N` (60 to 4078). Whispers and the group: 200 bytes, set with `/fl comms size N` (60 to 255). Receivers accept any size, so older versions read the bigger pieces.
- **Pacing:** the send allowance is 2 a second, burst 4; a piece costs one per 1000 bytes started, so a 4000-byte piece costs 4 (2 KB a second at most).

Payloads are records separated by `~`, fields by `,`. Any `% | , ; ~ = newline` inside a value is written as `%XX`. Unknown record types and field codes are ignored, so newer clients can add fields.

### HELLO (`H`)

```
h,<addonVersion>,<nameOptIn 0|1>,<wantReply 0|1>
c,<Name-Realm>,<CLASS>,<level>,<shareMask>,<lastSeen>      (one per sharing character)
x,<Name-Realm>                                             (1.0.1: one per character I removed)
f,relay,catchup                                            (1.11.0: relay = my data may be relayed, and I relay; 1.12.0: catchup = I hand friends their own characters back)
b,<hash>,<hash>,...                                        (1.11.0: hashes of what I blocked; never relay my data to them)
i,<ledgerId>                                               (2.0.0: my ledger ID, the owner of my group events; f gains "events": I take E, G and K)
```

`shareMask` has one `0` or `1` per tracker, in `Core/TrackerList.lua` order.

`x` lists characters removed from the sender's ledger in the last 90 days; the receiver deletes them from that friend's record (D-071). Receivers older than 1.0.1 skip record types they do not know, so this needs no protocol version change. The sender's version in `h` also drives the update notice (D-069).

### REQUEST (`Q`)

```
q,<YYYY-MM-DD or empty>
v,<hash>,<lastSeen>          (1.11.0, only to friends whose HELLO had f,relay: one per friend character I hold)
m,<hash>,<lastSeen>          (1.12.0, once a session, only to friends whose HELLO had f,catchup: one per own character, lastSeen as at login)
m                            (1.12.0: the same with no characters listed: everything)
ev,<eventId>,<v>,<signupSum>,<confirmV>   (2.0.0, only to friends whose HELLO had f,events: one per group event I hold)
ow,<ledgerId>                (2.0.0: a ledger whose events I may hold: me and my direct friends)
```

"Send me everything from this day on." The requester asks from the day before the latest day it already holds for that friend, so today's partial numbers refresh; the first request is empty, meaning everything kept. The sender caps it at 90 days.

`w` (2.0.1, D-163): a bare `w`, then `w,<Name-Realm>,<seen>` for each of the friend's characters I hold, where `seen` is the `lastSeen` of the last full DATA I got for it (0 when unknown: it came before 2.0.1, or only by live updates or relays). The friend then skips a character whose `lastSeen` is not newer than `seen`, sends one with `seen > 0` from the day before `seen`, uses `q` for `seen = 0`, and sends one not listed in full (90 days). Without `w` (an older requester), every character goes from `q`.

### DATA (`D`), one per shared character

```
c,<Name-Realm>,<CLASS>,<race>,<faction>,<level>,<lastSeen>,<shareMask>,<xpp>,<rested>,<resting>,<restedAt>,<live>,<restedBonus>
   xpp: how far through the level in thousandths, only with levels shared, empty when unknown or at the cap (1.14.5, D-145; older receivers read the first eight fields)
   rested, resting, restedAt: rested XP in thousandths of a level (0 to 1500), "1" when the character was resting, and when it was read; only with levels shared, all three empty when unknown (2.0.0, D-155; older receivers stop at xpp). From 2.2.0 (D-167) rested can be over 1500, up to 3000, with Well Rested
   live: "1" on a live update (2.0.1, D-163)
   restedBonus: the account's Well Rested bonus in percent (WoW Forever Legacy; 2.2.0, D-167), empty when none: rested XP builds that much faster and its cap is that much higher (older receivers stop at live)
d,<YYYY-MM-DD>,<code>=<int>,...                                        day buckets
l,<toLevel>,<active>,<total>,<partial 0|1>,<at>                        level times (levels tracker)
lx,<level>,<quest>,<kill>,<explore>,<other>                             XP by source earned at that level (levels tracker; 1.9.0, D-120)
k,<chainKey>,<name>,<step>,<total>,<firstQuestID>,<firstName>,<startZone>,<source>   quest chains in progress (quests tracker)
p,<professionKey>,<name>,<rank>,<max>,<lastAt>   profession ranks (professions tracker; 1.2.0), or just "p" when there are none (1.4.0)
g,<points>,<max>,<at>,<unspent>   Legacy points (legacy tracker, WoW Forever only; 2.2.0, D-167): points, the most that can be earned so far (empty when unknown), when read, points left to spend (empty when unknown). Legacy is account-wide; every character carries the reading from when it was last played
gn,<tree>,<node>,<rank>,<max>,<name>   a Legacy node bought: tree 1187 Professions, 1188 Adventure, 1189 Progression; node ID (empty when unknown); ranks bought and the most; its name, escaped
gr,<level>,<name>   a reward on the Legacy track: the points it is reached at and its name, escaped
o,<questID>,<questID>,...   quest IDs in the log, or just "o" when it is empty (quests tracker; 1.2.1)
u,<entered>,<name>,<duration>,<completed>,<bosses>,<bossCount>,<deaths>   a finished dungeon run: entry time, dungeon, seconds inside, 1 if completed, bosses killed, bosses in it (0 = unknown), deaths; the newest 20 since `since` (dungeons tracker; 1.5.0, D-095). 1.7.0 (D-104) appends `,<clear>,<splits>`: seconds from entering to the final boss (0 = not cleared), and `<killedAt>/<fight>;...` per boss in kill order (seconds after entering / fight seconds, empty when unknown). Older receivers read only the first eight fields. 1.8.0 (Leaderboard, D-115) appends `,<bossNames>,<friends>,<levelMax>,<size>`: each split's boss name (`;`-separated, escaped); the names of group members who are the sender's friends and run the ledger (nobody else's name is ever sent); the group's highest level at the final boss (empty = unknown); and how many players were in the group (companions not counted). Older receivers read only the first ten fields. 1.11.1 (D-126) appends `,<startOffset>`: seconds after entering of the run's first fight, where its clock starts (empty = unknown); `<clear>` and the splits still count from entering, and newer receivers subtract the offset. Since 1.8.0 boss names are shared; the group's classes and roles still are not. 2.3.0 (D-168) appends `,<xp>,<loot>` as fields 17 and 18, after the 16th (`<partial>`, the reason code of a run not timed from the start): the XP from kills while inside, and the loot value in copper (coins looted plus the vendor price of items that reached the sender's bags); both empty for a run begun before 2.3.0. Older receivers read only the first 16 fields.
r,<at>,<level>,<killerLevel>,<killer>,<zone>   recent deaths: the newest 10 since `since`; killerLevel -1 = skull, empty = unknown (deaths tracker; 1.7.0, D-105)
i,<at>,<itemID>,<quality>,<count>,<zone>   notable loot, blue (quality 3) or better only: the newest 20 since `since`; the item ID only, the receiver's game gives the name and tooltip (items tracker; 1.7.0, D-105)
s,<start>,<played>,<active>,<levelStart>,<levelEnd>,<code>=<int>,...   last 60 sessions
```

Field codes:

| Code | Field | Tracker |
|---|---|---|
| `pl`, `ac` | played, active | time (shared if anything is) |
| `lv`, `xp` | levels, xp | levels |
| `qu`, `qa` | quests, questsAccepted | quests |
| `mn`, `mi`, `mo` | moneyNet, moneyIn, moneyOut | gold |
| `xq`, `xk`, `xe`, `xo` | XP from quests, kills, exploration, other (1.9.0, D-120; older clients ignore them) | levels |
| `ml`, `mv`, `mq`, `mm`, `ma`, `mx` | money from loot, vendor, quest, mail, auction, other | gold |
| `de`, `dc`, `bk` | dungeonsEntered, dungeonsCompleted, bossKills | dungeons |
| `su` | skillUps | professions |
| `dt` | deaths | deaths |
| `zn`, `zd` | zonesNew, zonesDiscovered | zones |
| `rg` | repGained | reputation |
| `kl`, `kr`, `ke` | kills, rareKills, eliteKills | kills |
| `fp` | flightPaths | flightPaths |
| `av` | achievements | achievements |
| `pu` | partyLevelUps | partyLevels |
| `in`, `ie` | itemsNotable, itemsEpic | items |

The receiver replaces each day, level and session it receives with the sender's version (the sender is authoritative), and keeps 90 days. Quest chains (`k`) describe what the character is on now, so the received set replaces the stored one. When the sender stops sharing Quests, the stored chains are cleared. Chain keys are `g:<questLineID>` (game data) or `q:<firstQuestID>` (Questie). Quest IDs in the log (`o`, from 1.2.1) are replaced on every DATA and cleared with chains; the receiver works out chains from them with its own game data or Questie and adds them to the chains the sender sent (sent chains win for the same key). Profession ranks (`p`, from 1.2.0) are replaced the same way and cleared when the sender stops sharing Professions; a bare `p` (1.4.0+) means the character has none. A receiver that gets no `p` at all from a friend on 1.2.0 or later shows "no professions"; only before 1.2.0 does it say the friend's version does not send them. 1.2.x receivers skip the bare `p`. Legacy points (`g`, `gn`, `gr`, from 2.2.0) are replaced by a newer reading, kept when a live update leaves them out, and cleared when the sender stops sharing Legacy. Dungeon runs (`u`, from 1.5.0) are merged by entry time (a DATA with fewer runs keeps the others), kept 90 days and at most 50, and cleared when the sender stops sharing Dungeons. Version 1 receivers that predate these records ignore them.

### RELAY (`R`, 1.11.0, D-124)

A DATA body for another friend's character, sent in answer to the `v` records of a REQUEST when my copy is newer (its `lastSeen` is later). Hashes: 8 hex digits of djb2 over `FL:<Name-Realm>` (Comms/Relay.lua). Sent only for owners whose HELLO had `f,relay` and whose `b` list does not hold the asker's BattleTag or character; at most 10 per REQUEST, from the day before the asker's copy. The receiver keeps it only for a character it already holds from that friend directly, only when newer, and marks it as relayed until the friend's own DATA arrives. Older versions are never sent `R` and ignore `f`, `b` and `v`.

### CATCHUP (`C`, 1.12.0, D-128)

A DATA body for one of the asker's own characters, sent in answer to the `m` records of a REQUEST: each character I hold from the asker whose `lastSeen` is later than theirs, or that they did not list; at most 20, from the day before their `lastSeen` (everything for one they did not list). The receiver merges it into its own ledger without replacing anything (Comms/CatchUp.lua) and ignores characters it removed. Older versions never receive `C` and ignore `catchup` and `m`.

### START (`S`, 1.11.1, D-127)

```
s,<dungeon>,<secondsAgo>,<partial>,<ask 0|1>
```

Sent to `PARTY` or `INSTANCE_CHAT` (only when in a group): on entering a dungeon (ask = 1), when my run's clock starts (after combat ends), and in answer to an ask (at most every 10 s). secondsAgo: when my run started, counted back from queueing (empty when it has not); partial: my reason code when I did not see the start either. Taken from any group member for my open run of the same dungeon: the earliest start wins, at most 2 hours back; my own messages are ignored. The `u` record gains field 16, the run's partial reason (empty = timed from the start).

### Group events (`E`, `G`, `K`, 2.0.0, D-157)

```
E  e,<id>,<v>,<owner>,<by>,<byName>,<kind d|q|f>,<at>,<faction H|A>,<min>,<max>,<rule a|l>,<slots t.h.d>,<status o|c>,<made>,<title>,<dungeon>,<zone>,<quests a;b>,<note>
G  g,<id>,<signer>,<v>,<key>,<name>,<class>,<level>,<faction>,<role t|h|d|a>,<status i|o>
K  k,<id>,<v>,<happened 1|0>,<runEntered>,<runClear>,<runName>
   a,<key>,<name>,<class>,<level>,<role>        (one per person who came, after its k)
```

Up to 4 records per message. `at` is server time. `owner` and `signer` are ledger IDs (HELLO `i`). A record replaces the held one only when its `v` is higher. An event or confirm is taken from its owner, from a friend relaying a direct friend's event (relay on both ends), or, for my own, from a friend handing it back (catch-up on). A sign-up is taken for an event I hold. Blocked ledgers and characters are dropped. A change is sent at once to online friends whose HELLO had `f,...,events`. A REQUEST's `ev` and `ow` records are answered with the events, sign-ups (all of an event whose sum differs) and confirms the asker lacks, for ledgers it lists in `ow` only, at most 20 events. Older versions never get `E`, `G` or `K`, and skip `i`, `ev` and `ow`.

### NAME (`N`)

```
n,<Name-Realm>
```

Sent to `PARTY` or `INSTANCE_CHAT` while in a dungeon run, only if the sender ticked "Share my name in friends' dungeon records". At most one a minute. A receiver stores a party member's name in its dungeon record only for members who sent this. Everyone else stays class and role only.

### TEST (`T`)

```
t,<id>,<size>,<padding>
```

Sent only by `/fl commtest`, as whispers to yourself.

### Battle.net size test (`B`) and answer (`A`), 2.0.1 (D-164)

```
b,<id>,<size>,<padding of x>
a,<id>,<size>,<bytes that arrived>,<1 whole | 0 not>
```

Sent only by `/fl bntest`, as one Battle.net message each (never split into pieces, up to 8000 bytes). The friend's ledger answers each `B` with an `A` through the normal queue. Older versions ignore both.

## The conversation

```
A -> B   HELLO(wantReply=1)
B -> A   HELLO(wantReply=0) + REQUEST(since)
A -> B   DATA x (A's sharing characters)
A -> B   REQUEST(since)          (A got B's HELLO)
B -> A   DATA x (B's sharing characters)
```

**Repeats:**
- A HELLO goes to the same friend at most once a minute (unless "Sync now" forces it).
- A REQUEST goes at most once every 5 minutes.

**Triggers:**
- 10 s after login
- 5 s after a Battle.net friend comes online, and 10 s after friend-list changes (throttled; `BN_FRIEND_INFO_CHANGED` fired about 300 times an hour on retail, 140 in a Forever session). From 1.5.0 these two only greet friends who came online on this game version or switched character since the last look (D-092).
- opening the Friends tab
- "Sync now" or `/fl sync`
- every 15 minutes (a full sync of every character)

**Live update, 2.0.1 (D-163):** the `c` record's 13th field is `1`. A 2.0.1 receiver does not move "synced through" on for it and does not count it as held in full. To a friend whose HELLO has `f,...,slim`, only the records that changed since the last live update to them go: `c` always, then each group (days, levels `l`+`lx`, quests `k`+`o`, Legacy `g`+`gn`+`gr`, professions, runs, deaths, loot, sessions) only if it changed. A slim receiver keeps quests a live update leaves out; everything else in DATA was already merged, not replaced.

**Live update (1.3.0+, D-090):** every minute, the character being played sends today's DATA to each online friend who runs the ledger (has sent a HELLO), unasked, when it changed since the last one sent to them (`lastSeen` alone does not count). Receivers merge it like any DATA, so older versions accept it too.

## Send queue

- **Token bucket:** 2 messages a second, bursts of 4 (`Comms/RateLimit.lua`), pumped every 0.25 s.
- **Order (2.0.1, D-163):** short messages (HELLO, REQUEST, events, NAME, START) first, then live updates, then DATA, RELAY and CATCHUP; first in, first out within each.
- **Throttled** (`AddonMessageThrottle` or `ChannelThrottle`): retried after 2, 4, 8 … up to 60 s, and dropped after 6 tries.
- **`AddOnMessageLockdown`:** the whole queue pauses for 30 s.
- **`TargetOffline`:** everything queued for that friend is dropped.
- **Any other failure:** that message is dropped.

`/fl comms` prints the counters.

## Still to discover (in-game)

- **Real size limits.** `C_ChatInfo.SendAddonMessage` is widely known to allow 255 bytes; `/fl commtest` measures it. `C_BattleNet.SendGameData` takes 4078 bytes on Forever (`/fl bntest`, both directions, 2026-12-16).
- **Real rate limits.** The defaults are deliberately gentle.
- **Receive event arguments.** `BN_CHAT_MSG_ADDON` is coded as (prefix, text, channel, senderGameAccountID) and `CHAT_MSG_ADDON` as (prefix, text, channel, sender, ...). `/fl commtest` reports the argument types it sees.
- **Trial accounts** cannot send on Forever. The ledger detects `IsTrialAccount()` / `IsVeteranTrialAccount()` and stays receive-only.
