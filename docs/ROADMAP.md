# Roadmap

Each phase is built and tested on both clients. The full scope is in `CLAUDE_CODE_PROMPT.md`, section 12.

## Phase 1: Foundation and local tracking

### Step 1.0: skeleton and verification (done)
- [x] git init, repo layout, license, docs, `CLAUDE.md`
- [x] Forever and Mainline TOCs, plus the fallback TOC
- [x] skeleton: namespace, locale, Compat guard, flavor detection, schema v1 and migration
- [x] `/fl verify` (190 checks, copy window, saved report), `/fl probe`, `/fl debug`, `/fl version`
- [x] `tools/sync.ps1` (dry run shown to Austin), `tools/run_tests.ps1`, `tools/gen_verify_doc.py`
- [x] `docs/API-VERIFICATION.md`
- [x] unit tests and runtime smoke tests: 54 passing under LuaJIT 2.1
- [x] first real sync to both clients
- [x] Austin: retail `/fl verify` report (2026-11-04), applied to `docs/API-VERIFICATION.md`
- [x] Austin: Forever `/fl verify` (2026-11-04, `docs/verify-reports/forever-2026-11-04*.txt`), applied to the Forever column
- Retail extras (`/fl probe`, a verify with a Battle.net friend in WoW) were not done; Forever is the focus. See "Still open" below.

### Step 1.1: retail results recorded (done)
### Step 1.2: pure core modules (done)
### Step 1.3: tracking (done)
- [x] DB per character, per-character backup every 10 minutes and at logout, restore prompt, `/fl restore`, `/fl export`
- [x] sessions (a reload does not split a session; offline more than 30 minutes starts a new one), active vs total time with a 5-minute idle cut-off
- [x] trackers: Levels, Quests, Dungeons, Gold, Professions, Deaths, Zones, Reputation, Kills, Flight paths, Achievements, Party level-ups
- [x] notable item drops and "what killed you": built in Phase 5
- [x] Track and Share flags per tracker per character (stored; the toggles UI is Phase 2)
- [x] Me tab with ranges, a sortable table and expandable per-level times
- [x] `/fl debug` event log window, `/fl test` in-game self-tests
- [x] Phase 1 done: no Lua errors in the verify passes on both clients, and in daily use on Forever since 2026-11-04

## Phase 2: Views, graphs and quest chains (done)
- [x] `/fl fake` and `/fl fake off`: a separate deterministic fake set (3 own characters, 3 Battle.net friends, 1 character friend, 90 days)
- [x] Me tab: ranges, an all-characters totals line, a sortable table, per-level times, and a quest-chains view
- [x] Friends tab: Battle.net friends grouped with their characters, character friends alone, ranges, last updated, Block
- [x] Graphs tab: levels per session, time per level, quests per day, gold per session and XP per hour, with tooltips
- [x] Quest chains: game data first, then Questie (guarded), else a plain answer; the recommended-addons panel
- [x] Notices: level-up, last-session summary at login, `/fl summary`
- [x] Settings tab: per-character Track/Share, pause all sharing, the dungeon-name opt-in, skin, scale, text size, colorblind palette, minimap toggle, notice options, block list, recommended addons, about
- [x] Ledger and Plain skins (restyle in place), the welcome panel, our own minimap button, the Options > AddOns page and the addon compartment entry
- [x] Tables, graphs and quest chains in use on Forever with real data (2026-11-04). A full `/fl fake` pass on both clients was not done; see "Still open".

## Phase 3: Friends and sharing (done)
- [x] Protocol v1: HELLO, REQUEST, DATA, NAME and TEST; compact escaped text; 200-byte pieces; reassembly (`docs/PROTOCOL.md`)
- [x] Friend discovery: Battle.net friends on the same `wowProjectID`, and character friends
- [x] Send queue with a rate limit, back-off and lockdown pause; nothing sent in combat or encounters
- [x] Share filter: per character and per tracker, pause all, never fake data; block list on send and receive
- [x] Friends tab with real data: grouped by Battle.net name, last updated, This week summary, Sync now, status line
- [x] Compare overlay on Graphs; friend milestone notices; dungeon-name opt-in (NAME note to the party)
- [x] `/fl sync`, `/fl comms`, `/fl comms size N`, `/fl commtest`
- [x] `/fl commtest` on both clients (retail and Forever, 2026-11-04)
- [x] Austin and Battle.net friends see each other's data on Forever (2026-11-04, 0.2.3). Forever/retail separation is covered by unit tests (separate prefixes and flavor codes); it has not been tried with a friend on the other flavor.

## Phase 5: Finish the brief (done; 1.0.0 released 2026-11-04)
- [x] Friends' quest chains: chains shared with Quests, and "chains your friends are on that you haven't started", with where each begins
- [x] Notable item drops from your own loot window (green or better), shown in the character's expanded row
- [x] What killed you, from the death recap; stored as hidden if the game makes it secret
- [x] Retail 12.1.7 declared in the TOC and the release versions
- [x] Forever: notable loot and deaths with the killer and spell from the death recap, confirmed in the Me tab (2026-11-04, D-067)
- [x] Forever verification pass and two-client test (2026-11-04)
- [x] 1.0.0 released 2026-11-04 (GitHub Release and CurseForge Release)

## Phase 4: Polish and release (done)
- [x] Accessibility and performance review (`docs/REVIEW.md`)
- [x] README; release script, CI and release workflows, `.pkgmeta` note (`docs/RELEASING.md`)
- [x] CurseForge name check: no existing "Fellowship Ledger" found (D-054)
- [x] `/fl commtest` on retail: whispers up to 255 bytes arrive; argument order confirmed
- [x] Screenshots for the README (Austin)
- [x] Full verification pass on Forever (2026-11-04): `/fl verify`, `/fl test`, `/fl commtest`, tracking, Questie chains
- [x] Two-client sharing test on Forever (2026-11-04, 0.2.3): Austin and a Battle.net friend shared ledgers over Battle.net, with the friend affected by Forever's friends-list problem (project id 0, D-066)
- [x] GitHub repository https://github.com/TankerALane/fellowship-ledger (public), CI green, `v0.1.0` published as a pre-release (2026-11-04)
- [x] CurseForge project created by Austin (ID 1784128), ID in both TOCs
- [x] 0.1.0 uploaded to CurseForge by hand; `CF_API_KEY` secret added and checked (token accepted; 12.1.5 and Forever 1.60.1 both listed)

## 1.0.1 (released 2026-11-05)
- [x] Faction column on the Me and Friends tables
- [x] Update notice from friends' versions, and an "old version" mark on the Friends tab
- [x] Class-colored names (Settings toggle, on by default; readable on the parchment skin)
- [x] Leather look (dark) as a Settings choice; Ledger parchment stays the default
- [x] Sortable Friends table, characters kept under their friend
- [x] Arrow images for the sort direction
- [x] Tooltip on a friend's character row
- [x] Friends tab empty state that says how many friends are online on this version
- [x] Remove characters you no longer play: a Remove button, a prompt on a new character, and removal on friends' copies
- [x] Roadmap cleanup; release runner pinned to Ubuntu 24.04
- [x] Character details on the Me tab: summary card (default) or list, last 10 levels / 5 deaths / 5 loot with Show all, killer level when targeted

## 1.1.0 (released 2026-11-05)
- [x] Killer level from recent targets (D-077)
- [x] Quest chain drop-downs with levels, starters, zones and coordinates (D-078, D-079)
- [x] Flight paths counted from the discovery message (D-080)
- [x] Character detail views: Quests, Gold, Kills, Professions, All completed (D-081)

## 1.2.0 (released 2026-11-05)
- [x] Friends' characters open like your own, with profession ranks shared (D-083)
- [x] Column header hover text; Dungeons shows "-" when none entered (D-084)
- [x] Dungeon completion on WoW Forever: journal retries, then our own final-boss list (D-085, D-086)

## 1.2.1 (released 2026-11-05)
- [x] Quest logs shared, so friends' chains are worked out with your own Questie (D-087)

## Still open (needs a second player or a retail session)
- [ ] Retail: one death, to see whether the killer is readable or secret
- [ ] Character-friend (whisper) sharing with a second player
- [x] Sharing across factions (Horde and Alliance Battle.net friends), verified on Forever 2026-11-06
- [ ] `/fl fake` pass on both clients; retail `/fl probe`
- [x] 1.6.0 with friends on Forever (2026-11-07): friend notices for chains, dungeon clears and professions, friends' shared dungeon runs, friends' quest chains and profession ranks
- [ ] Friend level-cap notice: fires when a friend reaches 60 (GetMaxLevelForPlayerExpansion returns 60; no friend has reached it yet)

## 1.8.0 (released 2026-11-10)
Released once the D-112/D-113 group checks pass. Unit and mock-client tests pass; the in-game checks are below.
- [x] **Invite a friend** (D-114, D-117)
- [x] **Personal bests** (D-115, D-117): a Bests view on each character, records kept for good
- [x] **Session goals** (D-116, D-117): off by default
- [x] **Dungeon Leaderboard** (D-115, D-117): a Leaderboard tab
- [x] Austin, in game: `/fl verify` on both clients (new: BNSendWhisper, C_ChatInfo.SendChatMessage, SendChatMessage), then m:invite, m:bests, m:goals, m:leaderboard, m:dungeonlevels
  - [x] Forever `/fl verify` (2026-11-10): the three whisper APIs exist
  - [x] Friends tab invite section (2026-11-10): shows from login with the one-minute checking line, a gap above it, and redraws itself after the minute
  - [x] Retail `/fl verify` (2026-11-10, after copying the branch to retail): same 11 known failures as Forever, all with fallbacks
  - [x] Sending an invite (m:invite); m:bests, m:goals, m:leaderboard, m:dungeonlevels (the range shows under the dungeon's name), confirmed by Austin 2026-12-07
- [x] CurseForge address for Copy link confirmed by Austin; dungeon level ranges taken from the DungeonJournal addon (D-118)

## 1.9.0 (released 2026-11-10)
- [x] **XP by source** (D-120): an XP view on each character (yours and friends') with Quests, Kills, Exploration and Other, and the biggest source on the "This session" line; a By level table (each level's XP and source shares)
- [x] Austin, in game (2026-11-10): m:xpsources (kill, turn in a quest, discover an area, then open your character > XP; after a level-up the By level table has both levels)

## 1.10.0 (released 2026-11-11)
- [x] **Goals tracker** (D-121): a small movable window with each session goal and a progress bar
- [x] **Dungeon timer** (D-122): time into the run, boss times, ahead/behind the Leaderboard's #1 or your own best
- [x] Austin, in game: m:goalstracker, m:dungeontimer (confirmed 2026-12-07)

## 1.11.0 to 1.11.2 (released 2026-11-12)
- [x] **Relay between mutual friends** (D-124): a friend you are never online with reaches you through a friend you share
- [x] **Clock from the first fight** (D-126) and **group start, * for runs not timed from the start** (D-127)
- [x] **Loot counts once it reaches your bags** (D-125)
- [ ] Relay with three players on 1.11+ (a relayed update arrives; the "via" tooltip)

## 1.12.0 to 1.12.2 (released 2026-11-12 and 13)
- [x] **Catching up between computers** (D-128): friends hand back your own history that another computer missed
- [x] The dungeon timer stays closed after a /reload; an unlearned profession is removed (D-129)
- [ ] Catch-up seen with two computers and a friend on 1.12+

## 1.13.0 and 1.13.1 (released 2026-11-15)
- [x] **A tidier window** (D-130) and **Plain as the default look**, with background opacity (D-131)
- [x] m:look (all three looks) and m:opacity (confirmed 2026-12-07)

## 1.14.0 to 1.14.6 (released 2026-11-16 and 17)
- [x] **Window redesign** (D-132 to D-141): Settings sub-tabs, chains pane, character pages, goals window and tracker, dungeon timer redraw, notices redraw, Dungeons tab in three views, Friends fold
- [x] **Boss times by kill order** (D-143), **friends online dot** (D-144), **level rings** (D-145), **/fl xp** (D-146)
- [x] Austin, in game (confirmed 2026-12-07): m:timer2, m:notices2, m:dungeons2, m:xpwindow, m:levelring
- [x] m:settingspages, m:chainpane, m:charpage, m:myrole, m:goalswin, m:friendsonline, m:noticewrap (confirmed 2026-12-07)

## 1.14.7 to 1.14.9 (released 2026-11-20 to 2026-12-02)
- [x] **Another Scarlet Monastery wing is a new run** (D-147) and a **New** button on the timer (D-148)
- [x] **Runs named by wing**, all four doors measured (D-150, D-151)
- [x] **A relog, or dying and running back, keeps one run** (D-152)
- [x] Austin, in game (confirmed 2026-12-07): m:wingname, m:newrun, m:relogrun, the 3-piece Library run joined
- [x] m:smwings (finish one wing, walk straight into another: a new run; confirmed 2026-12-07)

## 2.0.0 (release work, plan in docs/REVIEW-2.0.md, decisions D-153 on)
- [x] Step 1: stale information (README, ROADMAP, CurseForge, docs)
- [x] Step 2: reliable dungeon runs (pure modules, one state machine, versioned repairs; D-154)
- [x] Austin, in game, after a full restart (new files): m:runs2 (Ruins of Lordaeron, 2026-12-08: out and back in, then died and ran back, still one run, split by=nil; every character got dungeonFixes=1)
- [ ] m:runs2boss: back in, then a boss dies: `/fl verify` shows state=inside (not checked yet: too low for the boss)
- [x] Step 3: rested XP, shared, with two notices (D-155)
- [x] m:rested shown under the names (Austin, 2026-12-08; then made shorter: "Zzz 1.20" in blue) and the two switches in Settings > Notices
- [ ] Note for a good play session: play until rested XP is under 0.05 levels: "Rested XP is about to run out" once
- [x] x:rested.rate in an inn: 3.4 h, 1.10 times the estimate, PASS (2026-12-08)
- [ ] x:rested.rate outside an inn: needs a character with more than a few XP of growth (a level 1 character for 4.6 h was only +5 against +7 thousandths, too little to judge; the check now says INFO for that). Log a higher character out outside a town for 8 h or more, then /fl verify
- [x] An alt fills up to 1.5 while you play another: "<name> is fully rested" once (Austin, 2026-12-08: worked)
- [x] A friend on 2.0.0: their characters show "Zzz" on the Friends tab (Austin, 2026-12-08: QueenKLane's Aeloria, "Zzz 0.87" in blue, shared over Battle.net)
- [x] Step 4: friends on this quest (D-156)
- [x] Austin, in game: x:questfriends (2026-12-08: the box beside Zonebound's log read quest 1048; a clicked Questie quest link got the line through SetItemRef, 4 friends)
- [x] m:questfriends with a friend (QueenKLane's second PC, 2026-12-08): the box beside Zonebound's log for Verog the Dervish, the friend online in green, and the tooltip line on a clicked link
- [x] m:questfriends, the rest: a click on a name gives Whisper and Invite, the Settings switch hides the box (Austin, 2026-12-08)
  - 2026-12-08 first check: logs and hooks found, but no quest read and no tooltip seen; ItemRefTooltip (clicked links) and Questie links added, check again
  - 2026-12-08 second check: the box read quest 1048 beside Zonebound's log (works); a clicked quest link still reached no hook, so SetItemRef is hooked too, check again
- [x] Step 5: group events (D-157)
  - [x] Slice 1: post, edit, cancel; spread, relay and catch-up (E, G, K, HELLO i, REQUEST ev/ow); the Events tab (Upcoming, Past, My factions / All); sign up with any character; the four notices; the start pop-up (Invite, Invite all, Whisper, offline lines); "Did this happen?"; settings; /fl event, /fl events (unit tests and three mock clients)
  - [x] Slice 2: upcoming events on a friend's page and in the This week panel; /fl fake events and history; /fl shots (m:events-week)
  - [x] Slice 3 (from the first test between two PCs): the creator brings a character and role (D-158); the start pop-up and "Did this happen?" never overlap
  - [x] Austin, in game, 2026-12-09 with a second PC: m:events-post, -signup, -invite, -whisper, -confirm (the event reached the other PC, the sign-up came back, Invite and Whisper worked, Past shows on both)
  - [x] Austin, in game, 2026-12-10: m:events-relay (a friend offline at posting got it on logging in; the notice stayed until right-clicked, D-161)
  - [x] Austin, in game, 2026-12-10: m:events-notices (each switch, Keep until clicked off fades, Event pop-ups off shows none), -week (This week and a friend's page)
- [x] Step 6: release work
  - [x] Version 2.0.0 in every TOC and Core/Namespace.lua; saved-data migration 2 (the events book) with tests that load 1.14.9 data
  - [x] Friends on 1.x: they keep everything else; the Events tab names them ("won't see events until they update"). Their own update notice is in their 1.x code and fires on its own when a 2.0.0 friend says hello
  - [x] CHANGELOG (with "What's new"), README, docs/CURSEFORGE.md, TOC notes
  - [x] Event windows: one dialog look, the form in What / When / Who, a calendar (weeks start Sunday); the Events tab with date blocks, tags and a roster by role
  - [x] Tab revamp (D-159), one at a time, each checked in game: Leaderboard (done), Me (done), Friends (done), Dungeons (done), Graphs (done), Settings (done)
  - [x] Screenshots (2026-12-09, 22 pictures; the CurseForge gallery is uploaded by Austin): Austin runs /fl shots, /reload, then python tools/crop_shots.py; Claude adds the pictures to README and CurseForge
  - [x] Tag v2.0.0, push, CurseForge (released 2026-12-10, CurseForge file 10195513)

### 2.0.0 in-game checklist
- [x] m:rested (Zzz under the names, both switches; the fully rested notice)
- [x] m:questfriends (the box beside the quest log, the tooltip line, Whisper and Invite, the switch)
- [x] m:events-post, m:events-signup, m:events-invite, m:events-whisper, m:events-confirm (two PCs, 2026-12-09)
- [x] m:events-relay: a friend offline at posting gets the event later (2026-12-10)
- [x] Drop-downs in the event form draw on top of it; event notices stay until clicked (D-161), right-click closes (2026-12-10)
- [x] m:events-notices, m:events-week (2026-12-10)
- [x] m:migrate: after updating to 2.0.0 (full restart), the ledger opens with every character, run and setting as before (2026-12-10)
- [x] Play types (D-160): they cannot group, and Forever gives no play type to read (GetRealmID() is 0). 2.0.0 limits events by faction only; a known gap

## 2.0.1 (released 2026-12-16)

- [x] D-161 event notices stay until clicked, with switches (in game 2026-12-10)
- [x] m:layers (D-162): nothing shows through in pieces; a clicked window comes wholly to the front; the tracker, timer and XP window sit under the game's windows (2026-12-16)
- [x] m:syncspeed (D-163): characters the friend has are skipped (13), live updates go as one small message (two PCs, 2026-12-16)
- [x] m:bnsize (D-164): Battle.net messages up to 4078 bytes arrive whole, both directions (2026-12-16)
- [x] m:bnpieces (D-165): sharing in 4000-byte pieces, 40 sent, no retries or failures (2026-12-16)
- [x] A Battle.net friend with an empty BattleTag no longer shows as "bn:" (unit test)

## 2.1.0 (released 2026-12-17)

- [x] m:baggold (D-166): all characters' gold on the bags' money (Austin checked it in game, 2026-12-17)

## 2.2.0 (released 2026-12-23)

- [x] m:legacy (D-167): Legacy points on the Me tab and each character's Legacy tab, notices, a friend's Legacy tab, Well Rested raising the rested cap (Austin checked it in game, 2026-12-23)
- [ ] x:legacy: /fl verify on Forever, to read the Well Rested node ID (then set `Legacy.WELL_RESTED_NODE`) (still open after the release; Well Rested is matched by its English name until then)
- [ ] Krol'dok Stronghold cleared at Overlord Mugg, seen in a real run

## 2.3.0 (released 2026-12-26, before these were seen in game)

- [ ] x:sellprice: /fl verify on Forever, an item's vendor price (C_Item.GetItemInfo's 11th value)
- [ ] m:evtime (D-169): type an event's time (8:07 PM, 20:30); a bad time is refused with a hint; the arrows still step 15 minutes
- [ ] m:evchanged (D-169): a friend on 2.3.0 signed up to my event gets "Moved" when I change its time and "Cancelled" when I cancel; a friend not signed up gets nothing
- [ ] m:runvalue (D-168): Mobs XP and Loot value on the dungeon timer during a run, close to Dungeon Journal's figures; then in the Runs list and on the run's page; a friend on 2.3.0 sees them when hovering the run

## 2.3.1 (released 2026-12-26, before this was seen in game)

- [ ] m:runvalue (D-170): in a group run, Loot value includes your share of coins others loot and items you win on a roll; START_LOOT_ROLL, GetLootRollItemLink and GetLootRollItemInfo in /fl verify on Forever

## 2.3.2 (released 2026-12-27)

- [x] x:legacych (D-171): the window is LegacySystemFrame; Journeyman Enchanter read as a skill challenge (type 7, asset 2940, 150) and Novice Hunter as a level one (Austin, 2026-12-27)
- [ ] m:legacych (D-171): lines seen on Enchanting (Earned by Tarahallow; Closest: Tarahallow, 190 / 225 and 190 / 300), placed well (Austin, 2026-12-27); still to see: Experienced Hunter 43 / 45, every character on hover, the line hidden on an open card, off in Settings

## 2.3.3 (released 2026-12-30, before this was seen in game)

- [ ] m:baggold (D-172): on an Alliance character the bags' money lists no Horde character and the total leaves their gold out; the same on a Horde character

## Next

## Possible additions (not scheduled)
- [ ] **Guild sharing** (optional, off by default): share a summary over the guild addon channel. It would help spread the addon, but guildmates are often not Battle.net or character friends, so it is not the best way to grow it; kept for later (Austin, 2026-11-09). Privacy questions to settle before any work starts.
