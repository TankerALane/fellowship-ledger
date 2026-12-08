# Review before 2.0.0 (2026-12-07)

Austin asked for this review (FELLOWSHIP_LEDGER_V2_PROMPT.md, Step 0) to be done before any 2.0.0 work. It covers the whole repo at 1.14.9.

How it was done:
- I read the protocol, the comms code and the docs myself.
- Three read-only reviewers each covered one part: trackers and core, the UI, and the tests, tooling and docs.
- I checked their most serious claims against the code before including them.
- All 441 unit tests pass, in about 8 s.
- Nothing here was run in game. File references are as of commit b8fda0a.

At the end there are **questions for Austin** that decide parts of the plan.

---

## 1. What works well and should stay

- **The pure/runtime split.** All 30+ pure modules are listed in `tests/harness.lua` and loaded in a strict environment. Time and date functions are passed in, so the logic tests cleanly. RunTimer, Leaderboard, Bests, Goals, Wings, DungeonLevels and the UI models (StatsModel, DungeonsModel, FriendsModel, ChainModel) are the pattern to copy for events.
- **The Compat layer and the verify table.** `Compat.Call`, `Try`, `Has` and `IsSecret`, plus VerifyChecks and the generated API-VERIFICATION table, are why two clients from one codebase work. Keep this exactly.
- **The protocol design** (`docs/PROTOCOL.md`):
  - One-letter types, `~` records and `,` fields, escaped values, chunking and reassembly.
  - Unknown record types and fields are ignored.
  - Flavor prefix plus flavor code, and friends only.
  - The token bucket, which holds in combat, encounters and lockdown.

  New message types fit in cleanly. An older client already drops a type it has no handler for (`Transport.lua:216`) without an error.
- **Relay and catch-up (D-124, D-128).** They are careful:
  - Hashes, not names, go out.
  - The owner gives consent and sends block hashes.
  - A relayed copy is kept only for characters the receiver already holds directly.

  This is the right base for spreading events.
- **The UI.** Pure models produce "grid" lines and `Table.lua` draws them. Colour and font work by role, so `W.ApplySkin` restyles open windows. There are shared widgets: Segmented, Switch (its state reads by knob side, not only colour), Card, Toggle "[x]", LevelRing and ScrollArea. Palette pushes class colours to 4.5:1 contrast. Toast writes each notice kind as a text label. Tab builds are wrapped in pcall.
- **The test harness.** It runs two or three mock clients over a fake network (`test_sync.lua`), covers tracking end to end, keeps the TOCs in step, and checks locale keys, purity and the chat-event allow-list.
- **Working habits.** One decision log, a verify report per client, and releases from tags with the changelog as the CurseForge file notes.

## 2. What I would change

### Bugs and risks found (fix early)
1. **One failed optional call switches off a whole tracker** (confirmed).
   - `Compat.Call("dungeons", "UnitGroupRolesAssigned", …)` (`Trackers/Dungeons.lua:46,73`) shares its feature name with the tracker. `Trackers.IsActive` checks `Compat.IsDisabled(id)`, so one error reading a party member's role stops all dungeon tracking for the session.
   - The same happens with `Store.Zone` and feature `"zones"` (`Core/Store.lua:184`). One failure turns off the zones tracker, and from then on every zone lookup returns nil for quests, deaths, loot and levels.
   - Fix: give optional lookups their own feature names (`dungeons.role`, `zone.lookup`).
2. **The privacy wording about run members is wrong** (confirmed). The comments say names are "never saved" (`Dungeons.lua:111,264`). In fact `currentRun.members` is saved in SavedVariables and the backup while the run is open (D-152 needs it). It is never sent to friends: `Codec.lua:280` copies only named fields. Fix the comment and record it in DECISIONS.
3. **The colorblind setting changes almost nothing.** It only switches graph series (`Graph.lua:131`). The `good`/`bad` roles stay green and red everywhere.
   - Some states show only by colour: a cleared run's stripe (`DungeonsModel:443`), a too-high required level (`ChainModel:452`), your own clear on a board (`LeaderboardTab:279`), and over-level on the Leaderboard (`:299`).
   - Events will lean on "can join / over-level / full", so fix the roles and add text or icon markers first.
4. **The Confirm dialog and the big notice.** Escape does not close them, and their background follows the opacity slider, so they can be see-through (`Widgets.lua:507`, `Toast.lua:180`). Events will use both.
5. **Smaller issues:**
   - `Repair` looks up the last boss by the *current* map (`Dungeons.lua:690`).
   - `MergeSplits` waits for the open run only on an exact name match. "Scarlet Monastery" and "Scarlet Monastery: Library" don't match.
   - The boss dedupe key `"boss:nil"` can merge two kills that have no ID.
   - `test_details.lua:280` uses the real clock.
   - `build_release.py` falls back silently when CHANGELOG has no section for the tag, instead of failing.

### Structure
- **`Trackers/Dungeons.lua` (1,118 lines).** The run lifecycle has:
  - 6 ways to start;
  - 7 split reasons;
  - 5 after-the-fact fix-ups: DropBlips, MergeSplits passes 1–4, FixStarts, NameWings, Repair;
  - about 20 timing constants.

  Step 2 is the right call. See section 4 for the model I propose.
- **Duplicated logic:**
  - Loose dungeon-name matching is written 4 times: `sameDungeon`, `DungeonBosses.For`, `DungeonLevels.For`, `Wings.Split`.
  - The secret-value helper exists 3 times.
  - "Saved runs plus the open run" is gathered 4 times.
  - The `party1..4` loop appears 5 times.
  - In the UI: `RANGE_LABEL`, the folded-state code (Friends and Leaderboard), Leaderboard `entries()` (Dungeons and Leaderboard), the menu pattern (3 times), the floating-window position code (3 times), and a `seg()` helper in 6 files.
- **`UI/MeTab.lua` (678 lines)** holds the whole Quest chains view plus page widgets that the Friends and Dungeons tabs call into (`PageHead`, `PageViews`, `FillHead`, `RangeGroup`). Move the shared parts to a `UI/Page.lua`.
- **Locale.** The 4 English files are named after build phases (`enUS_Phase2`, `_Phase3`, `_Social`), not features.
  - 4 keys are defined twice and the later file wins silently: `STATS_COL_XP`, `STATS_COL_SHARE`, `CLASS_DEATHKNIGHT`, `CLASS_DEMONHUNTER`.
  - About 35 keys are unused (sampled by grep).
  - Some text bypasses `ns.L`: `FriendsModel.Ago` ("just now", "5m ago"), `GraphModel:66` " (partial)", `Format.LevelLine` "(total …)", `Init.lua:357`, and `QuestChains.lua:339` "Quest …".
  - Proposal: one file per feature, plus a test for unused and duplicate keys.
- **Migrations.** `Core/Migrations.lua` is still at version 1. Once-only fix-ups live in ad-hoc flags instead (`dungeonBlipsDropped`, `dungeonSplitsMerged`, `repairTried`, `plainDefault`, `lookMovedNotice`), and FixStarts and NameWings rescan every character on every login. 2.0.0 should move these into numbered migrations, which Step 6 needs anyway.
- **Mixed API call styles.** Store, Levels and Extras call some PASS APIs directly and others through Compat. That's low risk, but pick one rule: anything that can error goes through Compat with its own feature name.

### UI that feels crowded
- **The tab row.** Five tabs of 124 px. A sixth (Events) needs 796 px, but the window's minimum width is 700, so it overflows. See question Q3.
- **The Friends top row** holds ranges (288 px), This week, Collapse all, and a wrapping status in about 160 px at minimum width.
- **Settings pages** are a fixed 800 px wide and scroll only vertically, so they are cut off below about 830 px.
- **The Notices settings** already have 20 switches, and 2.0 adds 6 more. A single notice registry (kind, setting, label, toast colour, default) should build that page, instead of switches and gating spread across files.
- **Tables** scroll only by mouse wheel; there is no scrollbar. That matters for a list of events.

### Protocol and performance
- **Clock.** Everything uses the computer's clock (`time()`, `Sync.lua:32`). That is fine for your own data, but an event time is compared across computers. A friend whose PC clock is 10 minutes off gets the 15-minute reminder at the wrong moment. `GetServerTime` passes on both clients; use it for event times (section 4).
- **No protocol version check.** `chunk.proto` is parsed but never compared. That is fine for 2.0, which only adds types, but the rule "new types and fields only, never change a field's meaning" should be written down.
- **The Tirisfal door sampler** polls 4 times a second all session, for one dungeon (`Dungeons.lua:858`). Run it only while on map 1420.
- **Dead weight on Forever:**
  - Map-based wing detection: Forever gives no map inside dungeons.
  - Copy detection from creature GUIDs: they are secret there.

  Both still work on retail, so keep the code, but put it behind a check so it doesn't run where it can't fire.

### Tests that are missing or weak
- **No test for an unknown message type** reaching an older client. Step 5 asks for one, and it should exist before the new types.
- **Never exercised:**
  - `Trackers/QuestRewards.lua`;
  - `UI/TooltipInfo.lua`;
  - `QUEST_DETAIL`, `QUEST_COMPLETE`, `FRIENDLIST_UPDATE`, `BN_FRIEND_ACCOUNT_ONLINE` and `BN_FRIEND_INFO_CHANGED` handlers;
  - `/fl sync` as a slash command.
- **The fake-network helpers** (`client()`, `network()`) are copied into 3 test files. Move them into `wowmock.lua` before adding events traffic.
- **wowmock gaps:**
  - Any unknown frame method returns a truthy object, so `GetChecked()` and `IsMouseOver()` are always true and wrong branches pass.
  - Cancelled tickers keep firing.
  - `GetTime` is a whole number.
- **`run_all.lua` is a hand-kept list.** A new test file that isn't added is silently skipped. Make it discover `test_*.lua` itself.

## 3. What I would remove or simplify

| Item | Why |
|---|---|
| `detailsLayout` (card or list for character details) | It doubles every detail layout path (DetailModel COLS, StatsModel.Wrap) for a taste setting. Keep card. |
| `dungeonTimerMine` setting | It repeats the timer's own "vs #1 / vs my best" switch. |
| `relayFriends` and `catchUpFromFriends` switches | Network internals few players understand. Fold them into "Pause all sharing", or move them under an Advanced card. |
| `colorblind` switch | Either make it real (item 3 above) or remove it, and make the safe palette the only palette. Today it promises something it doesn't do. |
| `welcomeEveryLogin`, `askStale` under "How notices show" | They aren't notices. Move them to General. |
| `sessionSummary` and `sessionRecap` | Two switches with near-identical names. Merge them, or rename them so the difference is clear. |
| `/fl comms`, `/fl friends`, `/fl commtest` | Merge into `/fl comms [friends|test|size N]`. |
| `/fl probe`, `/fl test`, `/fl fake`, `/fl shots` | Developer tools. Move them under `/fl dev …` so `/fl help` shrinks from 20 lines to about 12. `/fl test` largely repeats the unit tests plus verify. |
| `/fl version` | Repeats the verify header and the About page. Keep it only if you use it. |
| Dead code | `ChainModel.Lines` (about 110 lines, the pre-1.14 chain view, tests only), `FriendsModel.CompareLines`, `DungeonsModel.FriendBest`, `Goals.Label`, `ns.util.copy`, `Me.Ago`. All grep-confirmed. Unused exports in Dungeons (`SetWing`, `WingConfirmed`, `MarkStarted`). |
| `NO_WINGS` fallback | Only needed for a /reload right after 1.14.8. Replace it with one general "a file is missing: restart the game" guard for 2.0's new files. |
| `docs/REVIEW.md` | A dated 2026-11-04 snapshot, now wrong in places: it predates the switch images and the move to Plain as the default look. Mark it historical, or fold what still holds into this file. |
| `scripts/` folder | Holds one file. Move `curseforge_html.py` to `tools/`, and update the memory note and CURSEFORGE.md's comment. |

## 4. My view of the plan

### Step 1: stale information
This is all needed and cheap. Found so far:
- README says 1.7.0.
- ROADMAP marks 1.10.0 "not released" and lacks 1.2.2–1.7.2 and 1.11.0–1.14.9.
- CLAUDE.md says "v0.1.0 is a pre-release" and "Forever is not yet verified".
- ARCHITECTURE and TESTING stop around 1.9.
- RELEASING lists only retail 12.1.5.

The TOC notes and the in-game About and welcome text are current. One wording point: they say "never reads chat", while D-111 reads one system line. "Never reads player chat" is exact.

**CurseForge, what the repo shows:**
- The release upload never sends a description. `build_release.py` sends only the file, its changelog, display name, release type and game versions.
- The quoted old text ("early pre-release (0.x)… WoW Forever testing is underway") was never in the repo. `git log -S` finds nothing.

So it was typed into CurseForge by hand when the project was created in November, and only the CurseForge editor can change it. The most likely reasons the two pages differ:
1. **The project Summary** (a separate short field) still holds the 0.x text, and the slug page shows it prominently.
2. **The public page lags**, either from caching or because a description edit is waiting for moderation.
3. **You're seeing an old file's changelog**: 0.2.0's notes say "Tested on retail; WoW Forever testing still to come".

I can't check these from the repo. Step 1 should start with you telling me exactly where on the page the old text sits. This matters beyond looks: the in-game "Invite a friend" link points at that page (`Core/Invites.lua:15`).

### Step 2: reliable dungeon runs
Agree, and do it before events. The model I propose:

**One pure state machine,** `Dungeons/Machine.lua`. It is a `Step(run, event) → run, effects` function.
- States: `NONE`, `INSIDE`, `AWAY`, `BACK` (just came back, not yet confirmed), `CLOSED`.
- `completed` and `started` stay as flags.
- Events: Enter, Leave, Tick, Login, Fight, BossKill, FinderDone, Death, ResetLine, CopySeen, RoomSeen, ManualNew.
- `AWAY + Enter` follows **one ordered rule list**:
  1. reset → split;
  2. other dungeon → close;
  3. over 30 min → close ("late");
  4. ran back after a death → same run;
  5. another door → split;
  6. new leader → split;
  7. otherwise → `BACK`.
- `BACK` ends explicitly: the same copy or a new boss confirms `INSIDE`; a boss killed again, another wing's boss or a different copy splits.
- `Login` is an "unknown location" sub-state for 20 s.

**Modules:**
- **Pure:** `Dungeons/Names` (one name matcher for DungeonBosses, DungeonLevels and Wings), `Run` (shape, close, completion, clock start), `Machine`, `Evidence` (door, copy, reset line, group match), and `Repair` (all five fix-ups as one versioned migration).
- **Runtime:** `Journal` and `Sensors`.
- `Trackers/Dungeons.lua` becomes thin glue.

**Saved data:** runs keep every field they have today. Only the open-run working fields and the fix-up flags change, through one migration. A test loads a 1.14.9 saved file.

**Tests:** one table-driven test per `splitBy` reason, plus the D-150 to D-152 cases. They are easy to write against a pure machine.

Risk: this rewrites the most bug-prone code. It needs a week of real dungeons on Forever before 2.0 ships, not a single run.

### Step 3: rested XP
Simple, and it fits well. `GetXPExhaustion` already passes on both clients. Save `char.rested = { xp, max, at, resting }` in `Levels.lua`. Share it as a new optional field, like `xpp` (D-145).

**Needs verifying:**
- `IsResting` and `UPDATE_EXHAUSTION` (not in VerifyChecks yet).
- The Forever rates. The proposed 5%/8 h resting, a quarter of that outside, capped at 150%, is the classic rule.

Show offline estimates as "~" with "estimated" in the tooltip.

### Step 4: friends on this quest
Cheap. `char.logQuests` is already shared (D-087), and `FriendsModel.OnQuest` plus `ChainModel.WithText` already build "with Hamlet +2".

The quest tooltip and quest log hooks are new and need in-game checks; the item tooltip hook (`TooltipInfo.lua`) is the pattern. Right-click whisper and invite reuse `FriendsTab.Whisper`/`Invite`.

The faction and play-type filter depends on Step 5's finding (see play types below).

### Step 5: group events, what will work
- **New message types fit the protocol cleanly,** and 1.x clients drop unknown types without errors. The test can prove it.
- **Role slots, level range, over-level marking, and signing up with any own character.** All are local logic on data the addon already has: DungeonLevels, Character, and Goals pace for "about 2h 40m at your usual pace".
- **Linking a confirmed dungeon event to a recorded run** near that time works, once Step 2 makes runs reliable.

### Step 5, what worries me

**1. Spreading to offline friends (relay).**
- Today's relay passes on *per-character snapshots*, keyed by a character hash and `lastSeen`.
- Events are different: a record per event, plus one per sign-up, edited by different people.
- Delivery is best-effort by nature. An offline friend only gets an event when they are online at the same time as you or as a mutual friend who holds it. In a small friend group that may not happen before the event starts.

My proposal:
- **Two kinds of record, each with one owner:**
  - the **event**, owned by the creator: `eventId = creatorHash-counter`, plus a version;
  - each **sign-up**, owned by the signer, per event, with a version.

  The newest version per owner wins, and only the owner can change their record. This avoids the creator having to be online to accept sign-ups. Sign-ups spread the same way as events, and the creator's ledger simply shows them when they arrive.
- **Digests, not re-sends.** A REQUEST gains `e,<eventId>,<version>` and `g,<eventId>,<signerHash>,<version>` records. The answer carries only what the asker lacks. That keeps steady-state cost near zero.
- **Who may receive or keep a relayed event:** only someone whose ledger already has the creator as a direct friend, and who isn't in the creator's block hashes. These are the same rules as D-124's relay, so a friend-of-a-friend never sees your event.
- **Honest UI.** "Seen by" comes from friends' digests: a friend whose REQUEST lists the event has it. There's no promise that everyone got it.

**2. The message budget.**
- Today: 2 messages a second (bursts of 4), 200-byte pieces.
- Sizes: an event record is about 120–200 bytes (1–2 pieces); a sign-up about 60 bytes (1 piece).

Rules I'd set:
- Send a new or changed record once to each online ledger friend, then only through digests.
- Note: at most 140 characters. Title: at most 60.
- At most 10 upcoming events per creator, and at most 50 others' events kept.
- Upcoming events are dropped 1 day after their time unless confirmed.
- Digests list only upcoming events and the last 14 days of confirmed history.

With 10 online friends, posting an event costs about 20 messages over roughly 10 s. That is fine, and it waits out combat like everything else.

The real risk is *loops*: B relays to C, C relays back to B, repeated each hello. Version-and-digest comparison prevents that by design, and a test should prove a 3-client network settles with no further traffic.

**3. Clocks.**
- Store event times as **server epoch** (`GetServerTime`, PASS on both).
- Convert for display with `date()` plus the difference between the local and server clock.
- Never use a friend's own clock for when the event is.

The addon's existing `time()` is fine for runs, but not for an appointment shared across computers.

**4. Names and privacy.**
- Today the rule is "nobody's name is ever sent unless they are the sender's ledger friend".
- An event's sign-up list is seen by everyone the event reached, and those people aren't all friends with each other.

Proposal:
- A sign-up carries the signer's own chosen character. The signer sends it themselves, which is consent.
- Viewers who aren't friends of that signer see "a friend of <creator>" with the role and level, not the name.
- The confirmed history follows the same rule.

This needs your decision (Q6).

**5. Forever play types.**
- The addon doesn't represent play types at all, and I haven't found an API for them.
- On Forever the "realm" slot holds the character's last name (D-064).
- Before building the rule, check in game:
  1. what `GetRealmName()`, `GetNormalizedRealmName()` and Battle.net's `realmName` show on characters of different play types;
  2. whether characters on different play types can group.

Until that's known, events carry faction only, and the play-type badge waits.

**6. Invites and whispers.**
- `C_PartyInfo.InviteUnit` and `BNInviteFriend` pass on both clients. `InviteUnit` fails on both, so it's only a fallback.
- **Invite all** sends several invites from one click, which may be blocked as a protected action. That needs an in-game check.
- On Forever, names are "First Last", so invite by name may need the right format. The `/invite Name` copy fallback covers it.
- **Emoji** (🙂 📱) almost certainly show as empty boxes in WoW's chat and UI fonts. I'd use plain text, or check in game first.
- Sending a whisper on click is allowed by the project rules: we never *read* chat. It goes in DECISIONS as a new kind of outward action.

**7. Size.**
- Step 5 alone is bigger than any release so far:
  - 4 new message types;
  - a tab with 2 views;
  - a posting form, which needs a text input and a date/time picker (neither exists yet);
  - a sign-up dialog;
  - a start pop-up with per-row buttons;
  - a confirmation checklist;
  - 4 notices;
  - fake data and screenshots.
- I'd build it in slices that each work end to end, and keep a working build at each commit:
  1. post + spread + list;
  2. sign-up;
  3. notices and the start pop-up;
  4. confirm and history.
- If time runs short, 2.0.0 could ship slices 1–3, with confirmation and history in 2.1.0.

### Step 6
Fine as written. One addition: run a two-client in-game check of events (you and a friend) before the release, because unit tests can't show Battle.net delivery timing.

## 5. Proposed order of work

Sizes are rough: S = under a day, M = 1–3 days, L = 3–6 days of work, before in-game checks.

| # | Step | Size | Notes |
|---|---|---|---|
| 1 | Stale text, ROADMAP history, CurseForge finding | S | Needs your list of in-game checks you have done (Q1), and where the old CurseForge text appears (Q2). |
| 2a | Quick fixes from section 2: Compat feature names, Escape and solid background for Confirm and the big notice, `ns.L` gaps, the privacy comment | S | Small, and they protect everything after. |
| 2b | Test groundwork: shared fake network in wowmock, `run_all` auto-discovery, the unknown-type test, the mock fixes | S | Needed by 2c and 5. |
| 2c | Dungeons split into pure modules + state machine + Migrations v2 + a test loading 1.14.9 saved data | L | Then a week of real runs on Forever in parallel with steps 3–4. |
| 3 | Rested XP (data, share field, display, two notices) | M | VerifyChecks: `IsResting`, `UPDATE_EXHAUSTION`. |
| 4 | Friends on this quest | S–M | The tooltip and quest log hooks need in-game checks. |
| 4b | UI groundwork: `W.Input`, a date/time stepper, the notice registry, a colour-plus-marker fix for `good`/`bad`, the tab-row decision (Q3) | M | Before events, so events uses them. |
| 5a | Events: records, protocol (E/G types, digests), pure EventsModel, Events tab (Upcoming), posting | L | The play-type check result decides the filter. |
| 5b | Sign-ups: any own character, fit and over-level rules, pace suggestion, Add to session goals | M | |
| 5c | Notices and the start pop-up (Invite, Invite all, Whisper, offline lines) | M | Invite all and Forever names need in-game checks. |
| 5d | Confirm and history (checklist, linking to a run, Past view, filter by friend) | M | Could move to 2.1.0. |
| 5e | `/fl fake` events, `/fl shots`, Events on friend pages and This week | S | |
| 6 | Version 2.0.0, migration test, changelog, README, CurseForge text, ROADMAP checklist, two-client test, then ask before publishing | S–M | |

Removals from section 3 fit into 2a (dead code, locale tidy-up) and 4b (settings and notice registry). I'd only do the ones you agree to (Q5).

## 6. Questions for Austin

1. **In-game checks already done?** Which of these have you seen working: m:invite, m:bests, m:goals, m:leaderboard, m:dungeonlevels, m:goalstracker, m:dungeontimer, and the 1.11–1.14 ones (m:timer2, m:notices2, m:dungeons2, m:xpwindow, m:levelring, m:smwings, m:wingname, m:newrun, m:relogrun)? I'll only tick what you confirm.
2. **CurseForge:** where exactly does the old text appear on `curseforge.com/wow/addons/fellowship-ledger`? Is it the short line under the name (the Summary), the main Description, or a file's changelog? A screenshot or the first words of each is enough.
3. **Where does Events go in the tab row?** Six tabs overflow at the minimum window width. Choose one:
   - (a) fold Leaderboard into Dungeons as a fourth view, keeping 5 tabs (my recommendation: it already repeats the Dungeons "Fastest" section);
   - (b) narrower tabs;
   - (c) move Graphs into Me and Friends.
4. **Sign-ups owned by the signer** (section 4, point 1) instead of the creator accepting them. OK?
5. **Which removals from section 3 do you agree to?** Any you want to keep?
6. **Names in sign-ups:** may every viewer of an event see every signed-up character's name, or only names of their own friends, with others shown as "a friend of <creator>"?
7. **Emoji in the whisper and offline lines:** drop them, or keep them and check in game first?
8. **Scope:** should all of Step 5 ship in 2.0.0, or may confirmation and history (5d) move to 2.1.0 if it runs long?
9. **Play types:** can you check the play-type grouping in game early (section 4, point 5), so the faction and play-type rule is settled before 5a?
