# Architecture

## One addon, two clients

The repo has one addon folder, `FellowshipLedger/`, with three TOC files:

| TOC | Loaded by | Interface | Loads |
|---|---|---|---|
| `FellowshipLedger_Forever.toc` | WoW Forever | 16001 | the full addon |
| `FellowshipLedger_Mainline.toc` | retail | 120105, 120107 | the full addon |
| `FellowshipLedger.toc` | any client that picked neither file | 00000 | a single "unsupported client" message |

Each flavor TOC carries `## X-Flavor: Forever` or `Retail`. At runtime `Compat.Detect()` works out the flavor from the interface number (`Compat/FlavorLogic.lua`) and compares it with the TOC's `X-Flavor`. A mismatch is reported in chat and in `/fl verify`.

### How Forever and retail data stay apart

1. **Saved data.** Each client has its own `WTF` folder (`_forever_\WTF`, `_retail_\WTF`), so the saved variables are separate files.
2. **Network.** Each flavor uses its own addon-message prefix (`FLDGF` for Forever, `FLDGR` for retail). Every payload also carries a one-letter flavor code, and the receiver drops any payload whose code does not match its own flavor (`FlavorLogic.Matches`).

## Namespace and load order

Every file gets `local ADDON_NAME, ns = ...` and hangs its module on `ns` (`ns.Compat`, `ns.Log`, ...). There are no globals except the saved variables (`FellowshipLedgerDB`, `FellowshipLedgerBackupDB`), the slash-command registration and the copy window's frame name, which `UISpecialFrames` needs so Escape closes it.

The load order is in the TOC. `Core/Namespace.lua` loads first and `Core/Init.lua` last.

## Pure and runtime modules

**Pure** modules never touch WoW globals at load time, and their functions take everything they need as arguments. They are unit-tested outside the game. The list lives in `tests/harness.lua` (`PURE_FILES`), and `test_purity.lua` loads each file in a strict environment that errors on any non-standard global.

Current pure modules:

| File | Purpose |
|---|---|
| `Core/Namespace.lua` | `ns`, small utilities (`pack`, `splitCommand`, `sortedKeys`) |
| `Locale/Locale.lua`, `Locale/enUS.lua` | `ns.L` with English fallback |
| `Core/Migrations.lua` | schema version and upgrade steps |
| `Compat/FlavorLogic.lua` | interface number to flavor, prefixes, flavor codes |
| `Debug/VerifyChecks.lua` | the list of things to verify (data only) |
| `Debug/VerifyReport.lua` | builds the verify report text |

Also pure: `Core/Clock.lua` (played and active time), `Core/Days.lua` (date buckets and ranges), `Core/Sessions.lua`, `Core/Format.lua`, `Core/TrackerList.lua` (trackers and Track/Share flags), `Core/Character.lua`, `Core/BackupLogic.lua`, `Core/GoldLogic.lua`, `Core/GoldList.lua` (every character's balance, for the bag tooltip), `Core/Legacy.lua` (WoW Forever's Legacy points and the Well Rested bonus, D-167), `Core/Export.lua` and `UI/MeModel.lua`.

**Runtime** modules talk to the game:
- `Core/Events.lua`: one event frame, with a pcall around each handler and the debug ring buffer.
- `Core/Store.lua`: the current character, clock, session, day counters, backup and restore.
- `Core/Activity.lua`: activity signals, the 30-second clock ticker and the 10-minute backup ticker.
- `Trackers/*.lua`: one tracker per id in `TrackerList`, each gated by its Track flag.
- `UI/*.lua`: the window and the Me tab.
- `Debug/*.lua`: verify, probe, copy and text windows, the event log and the self-test.
- `Compat/Compat.lua` and `Core/Init.lua`.

Phase 2 adds:
- **Pure:** `Core/SettingsDefaults.lua`, `Core/Summary.lua`, `Core/QuestChainLogic.lua`, `UI/Palette.lua` (skins and graph palettes), `UI/GraphModel.lua` (series and axis scaling), `UI/FriendsModel.lua` and `Debug/FakeData.lua`.
- **Runtime:** `Core/Data.lua` (real or fake data for the windows), `Trackers/QuestChains.lua`, `UI/Widgets.lua` (role-based styling), `UI/Table.lua`, `UI/Graph.lua`, the four tab files, `UI/Toast.lua`, `UI/MinimapButton.lua`, `UI/Welcome.lua` and `UI/OptionsPanel.lua`.

Phase 3 adds `Comms/`:
- **Pure:** `Codec.lua` (wire format, share filter, chunking and reassembly), `Merge.lua` (storing friends' data, milestones, the weekly summary), `Relay.lua` (relaying between mutual friends, D-124), `CatchUp.lua` (catching up between computers, D-128) and `RateLimit.lua`.
- **Runtime:** `Friends.lua` (discovery and peers), `Transport.lua` (queue, send results, receiving) and `Sync.lua` (the HELLO, REQUEST and DATA conversation, the NAME note and `/fl commtest`).

1.8.0 adds (D-114 to D-117):
- **Pure:** `Core/Invites.lua` (who to invite, when last invited), `Core/Bests.lua` (personal records), `Core/DungeonLevels.lua` (level ranges, at-level test), `Core/Goals.lua` (goal suggestions and progress), `Core/Leaderboard.lua` (fastest clears and boss kills, merged across ledgers) and `Locale/enUS_Social.lua`.
- **XP by source (1.9.0, D-120):** `Core/XPSources.lua` (pure) decides where each XP gain came from. `Trackers/Levels.lua` reports each gain; Quests (turn-in XP), Extras (discovery XP, and every PARTY_KILL) report marks through `ns.Trackers.XPMark`. The XP view is `StatsModel.XP`.
- **Runtime:** `UI/InviteDialog.lua`, `Trackers/Records.lua` (keeps bests current), `UI/GoalsWindow.lua` (`ns.SessionGoals`) and `UI/LeaderboardTab.lua`.
- Saved: `db.invites[peerId]` (time of the last invite), `db.bests` and `char.bests`, `char.goals` (this session's goals and progress), `char.goalsSkipDay`.

Friends' data lives in `FellowshipLedgerDB.friends[peerId] = { kind, name, tag, online, lastUpdated, syncedThrough, nameOptIn, characters = { [Name-Realm] = { class, level, days, levels, sessions } } }`, the same character shape the windows already draw. See `docs/PROTOCOL.md`.

Every tracker writes numbers through `Store.Count(field, n)`, which adds them to today's bucket and to the current session at the same time.

Later releases added more modules than are listed here (among them Notices, Weekly, RunTimer, DungeonBosses, Wings, the Stats, Detail, Chain and Dungeons models, Layout, DungeonTimer, GoalsTracker, XPWindow, TooltipInfo and StalePrompt). `tests/harness.lua` (`PURE_FILES`) is the authoritative list of pure modules, and the TOC files list every module in load order. Dungeon runs are described below.

**Friends on this quest (2.0.0, D-156):** `UI/QuestFriends.lua` puts a small box beside the quest log and a line on quest link tooltips, from `FriendsModel.OnQuestHere` (pure: friends' shared quest logs, your faction, playing first).

**Group events (2.0.0, D-157):** `Core/GroupEvents.lua` (pure) holds the rules: who may join, slots, what is due (reminder, start, "Did this happen?"), keeping and clearing, what to send. `Comms/EventCodec.lua` (pure) is the wire format of `E`, `G`, `K` and the REQUEST's `ev` / `ow` records. `Core/EventBook.lua` keeps `db.groupEvents` (`events`, `signups`, `confirms`, `state`), posts, signs up and confirms, shows the notices and ticks every 20 s. `Comms/EventSync.lua` sends and receives. `UI/EventsModel.lua` (pure) makes the rows and detail lines for `UI/EventsTab.lua`; `UI/EventForm.lua`, `UI/EventSignup.lua` and `UI/EventStart.lua` are the dialogs.

**Rested XP (2.0.0, D-155):** `Core/Rested.lua` (pure) keeps the math: a record `{ p, at, resting }` (thousandths of a level, when read, resting then), the offline estimate, the text under a name and when each notice is due. `Trackers/Levels.lua` saves `char.rested` at login and logout, on XP gains and on `UPDATE_EXHAUSTION` / `PLAYER_UPDATE_RESTING`, and checks once a minute for other characters that filled up (`rested.told` marks one already told about). Friends' characters carry the same record (`Codec` fields 10 to 12, and 14 for the bonus). On WoW Forever, the Legacy node Well Rested adds `b` (percent) to the record: rested XP builds that much faster and its cap is that much over 1.5 levels (D-167).

**Legacy points (2.2.0, D-167, WoW Forever only):** `Trackers/Legacy.lua` reads the points (renown level of faction 2802), the most that can be earned (trait currency 4225), the reward track and the nodes bought in the three Legacy trees, the way the game's Legacy window does, a few seconds after login and when they change. The reading is `char.legacy` (`Core/Legacy.lua`, pure); Legacy is account-wide, so the newest reading among the characters is the account's. It shows as a tile on the Me tab and a Legacy tab on every character's page, mine and friends'; notices when points or rewards are earned; shared as `g`, `gn`, `gr` records with its own Track and Share switches (left out of Settings on retail).

## Dungeon runs

Since 2.0.0 (D-154) a dungeon run is handled by four files:

| File | Kind | Does |
|---|---|---|
| `Core/DungeonRun.lua` | pure | one run as a table: `New`, when it counts (`BecameReal`, 5 minutes or a boss), `Close`, the clock start (`MarkPartial`, `AdoptStart`) and its wing (`SetWing`, `WingConfirmed`) |
| `Core/DungeonRules.lua` | pure | the state machine below: `OnEnter`, `OnLeave`, `OnBoss`, `OnCopy` return what to do |
| `Core/DungeonRepair.lua` | pure | repairs to runs saved by older versions, once per character (`char.dungeonFixes`) |
| `Trackers/DungeonSensors.lua` | runtime | reads the game: the group and leader, the instance, the encounter journal, the door walked through, the room |

`Trackers/Dungeons.lua` joins them: it hears the events, asks the sensors, asks the rules, and does what they say. It lists the four in `Dungeons.requires`; if one is missing (an update added it and the game was only /reloaded, not restarted), `Trackers.RegisterAll` turns off the dungeons tracker with one message and everything else carries on.

### States

The open run is `char.currentRun`. Its state comes from its fields (`DungeonRules.State`):

```
          enter a dungeon                       leave
 none ─────────────────────▶ inside ─────────────────────────▶ away
  ▲                            ▲  ▲                              │
  │ close (30 min out,         │  │ confirm: the same copy seen, │ enter: back
  │ a reset, another dungeon)  │  │ or a new boss of this run    ▼
  └────────────────────────────┴──┴─────────────────────────── back
                                 split: a new run starts at backAt
```

- **inside**: in the dungeon. `lastSeen` moves forward.
- **away**: left (`run.outside`). The run is paused, not over, for up to `RESUME_SECONDS` (30 minutes).
- **back**: came back in (`run.backAt`) and not yet sure it is the same copy. A boss or a creature GUID settles it.

A closed run moves to `char.dungeons` and never changes again (only the one-time repairs touch saved runs).

### Coming in (`OnEnter`), in order

1. The run's dungeon was reset (the game's reset line, D-111): close, `reset`.
2. Another dungeon: close, no reason.
3. More than 30 minutes since last inside: close, `late`.
4. Never left: stay.
5. Left after dying in the run, within 15 minutes of the death (D-152): back, whatever else says.
6. The leader was not in the run's group (D-113): close, `leader`.
7. Through another wing's door (D-147): split, `door`.
8. Otherwise: back.

Leaving (`OnLeave`): away, or close once the 30 minutes are over or the dungeon was reset. For 20 seconds after a login the client's "not in a dungeon" is not believed (D-152).

### While back

- `OnBoss`: a boss this run killed before coming back dies again: split, `bossAgain`. A boss of another wing than the run's confirmed one, or a new boss in a finished dungeon with several final bosses: split, `boss`. Any other new boss: confirm.
- `OnCopy` (D-112): the first creature GUID of the dungeon sets the copy; the same copy confirms; another copy splits, `copy`.
- The timer's New button (`/fl timer new`, D-148): split, `newRun`.

A split closes the old run when it was last seen before coming back, and starts the new one at `backAt`. The new run's `splitBy` keeps the reason, so a report shows what split it.

### What is not a signal

The map inside a dungeon is not used (removed in 2.0.0): Forever gives none, and on retail Scarlet Monastery's wings are separate instances anyway. The door is read only on a map with wing doors (`Wings.IsDoorMap`, Tirisfal Glades).

### Repairs

`DungeonRepair.Apply` runs at login for every character whose `char.dungeonFixes` is below `Repair.VERSION`. It drops old walk-ins (D-093), joins runs split by a death, relog or going back in (D-110, D-112, D-152), resets clock starts from after an update (D-126) and names Scarlet Monastery runs by wing (D-150). It also writes the 1.x flags (`dungeonBlipsDropped`, `dungeonSplitsMerged`), so a 1.x ledger opening the same saved data does not repeat its own passes. While the open run may be the next piece of the last saved one it waits and tries again at the next login.

## The Compat rule

Any API that is not verified on both clients is called through `ns.Compat`:

- `Compat.Call(feature, "Path.To.Api", ...)` returns `ok, ...`. If the API is missing or throws, it disables `feature` once with a clear chat message, and later calls return `false` immediately. The rest of the addon keeps working.
- `Compat.Try(path, ...)` does the same without disabling anything. It is for diagnostics.
- `Compat.Has(path)` reports whether a function exists.
- `Compat.IsSecret(v)` and `Compat.Describe(v)` handle Midnight secret values safely.

## Saved variables

`FellowshipLedgerDB` is account-wide. Its top level (schema v1) is `schemaVersion`, `settings`, `characters["Name-Realm"]`, `friends`, `blocklist`, `dev` (diagnostics: persistence probe and event probe), `verify` (the last report), and since 1.8.0 `invites`, `bests` and since 1.14.8 `wingDoors`.

`FellowshipLedgerBackupDB` is **per character** (a different file on disk, see D-016): `{ savedAt, schemaVersion, key, character, settings, persistProbe }`.

Per character (`characters["Name-Realm"]`, shape in `Core/Character.lua`):

| Field | Contents | Kept |
|---|---|---|
| `name, realm, class, race, faction, level` | identity | always |
| `clock` | `{ played, active, last, lastActivity }`, all-time seconds | always |
| `levelStart` | snapshot taken when the current level began | always |
| `levels[to]` | `{ from, to, active, total, at, zone, mapID, xpPerHour, kills, partial }` | always |
| `days["YYYY-MM-DD"]` | counters: `played, active, levels, xp, quests, questsAccepted, moneyNet, moneyIn, moneyOut, money_<source>, dungeonsEntered, dungeonsCompleted, bossKills, deaths, kills, rareKills, eliteKills, skillUps, zonesNew, repGained, flightPaths, achievements, partyLevelUps` | 90 days |
| `sessions[]` | `{ id, start, stop, played, active, levelStart, levelEnd, moneyStart, moneyEnd, counts{...same fields as days} }` | 90 days |
| `questLog[]` | `{ id, title, at, xp, money }` | 30 days |
| `dungeons[]`, `currentRun` | `{ name, instanceID, difficultyID, entered, left, duration, deaths, bosses[], party[{class, role}], completed, completedBy }` | 90 days |
| `professions[skillLine]` | `{ name, rank, max, history[{rank, at, active}] }` | last 300 points |
| `deathLog, zones, reputation, kills, flightPaths, achievements, partyLevels` | extras | 90 days for logs |
| `flags[tracker]` | `{ track, share }`, both default true | always |
| `lastSeen, savedAt` | session split and backup comparison | always |

`Core/Migrations.lua` upgrades older tables step by step. A table from a newer build is left alone, so an older addon never damages newer data.

## Folder map

```
FellowshipLedger/
  Core/      Namespace, Log, Migrations, Store, Clock, Days, Sessions, the pure models, Init
  Locale/    Locale.lua + enUS.lua
  Compat/    FlavorLogic (pure), Compat (runtime guard), Unsupported (fallback TOC only)
  Debug/     VerifyChecks, VerifyReport, Verify, Probe, CopyWindow
  Trackers/  (Phase 1) Levels, Quests, Dungeons, Gold, Professions, Extras
  Comms/     (Phase 3) protocol, queue, Battle.net and whisper transports
  UI/        (Phase 1-2) window, tabs, tables, graphs, minimap button, skins
  media/     the addon and minimap icons, plus ring, switch, check, crown and arrow images drawn by tools/make_sort_arrow.py (TGA; no Blizzard art)
```
