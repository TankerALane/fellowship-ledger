# Fellowship Ledger

*A ledger of your characters' adventures, shared with your fellowship.*

Fellowship Ledger quietly records what each of your characters does: levels and the time each one took, quests, dungeons, gold, professions and more. It shows them in a window with tables and graphs, in three looks. Friends who also run the addon can share their ledgers with you, so you can see what each of you did today, this week or this month, and plan group events together.

An addon for World of Warcraft. It supports **WoW Forever** and **retail**, and keeps their data completely separate.

> Status: **2.0.0**, with group events, rested XP and friends on your quests. WoW Forever is the main target and is tested in game there, including sharing between Battle.net friends. Retail is supported too. See [CHANGELOG.md](CHANGELOG.md) for what each version added.

## What it tracks

| Tracker | What you see |
|---|---|
| Levels | Time per level as `1 -> 2: 10m 23s (total 14m 02s)`: active time (idle stretches over 5 minutes removed) and logged-in time; XP per hour and by source (quests, kills, exploration); the zone where you levelled; rested XP, estimated while you are away |
| Quests | Every turn-in (kept 30 days) and daily totals (kept 90 days); every quest the character has completed; quest chains: "step X of Y" from the game's data, or from Questie; quest details with objectives, start and end, levels and rewards |
| Dungeons | Every run: entered vs completed (final boss killed), clear time from the first fight, when each boss died and how long the fight took, deaths, group make-up (class and role only); Scarlet Monastery runs by wing |
| Gold | Net per session, split into loot, vendor, quest, mail, auction and other, with a "Total gained" for any range |
| Professions | Skill-ups, time to each point, current rank |
| Extras | Deaths with what killed you and both levels, notable loot (green or better), zones discovered, reputation gained, kills (rare, elite, creature type), flight paths, achievements, party level-ups |

Every tracker has its own **Track** and **Share** switch for each character, and all are on by default.

## The window

Type **`/fl`**, or click the minimap button.

- **Me:** totals for the range you pick (Today, 7 days, 30 days or All), then your characters in one sortable list, each with a ring showing how far through the level it is, its class and when you last played it. Click one to open its page, with tiles for its fastest and slowest levels, gold, played time and deaths, and its views as tabs: **Overview**, **XP** (by source, this session and recent levels), **Quests**, **Gold** (in, out and net by source), **Kills**, **Professions**, **All completed** and **Bests** (your personal records).
- **Quest chains** (a view on the Me tab): a list of the chains in your log (In your log) or that friends are on (Friends are on), each with its step and a progress bar. The chosen chain shows on the right: what to do next (turn in where, then pick up from whom), and all its quests, their levels and who starts each one, where, with map coordinates (from Questie). Click a quest for its details and rewards; hover a reward item for the game's own tooltip, as in your bags. A quest a friend also has shows "with Hamlet". Shift-click a quest or an item to link it in chat.
- **Friends:** friends who run the ledger, grouped under their Battle.net name, with a green dot and "playing" on the character they are on, sortable by any column. Fold a friend to one line, or **Collapse all**. Hover a character for details, or click it to open it like your own: their levels, totals, gold, kills, quest chains, profession ranks, dungeon runs with boss times, recent deaths and blue or better loot (whatever they share), and the quests in both your logs. **Right-click** a friend to whisper them or invite them to your group. **This week** and **Last week** put you and your friends side by side, with a crown on the best, under the upcoming group events, and **Sync** at the top of the window shares right away. While you are both online, updates arrive about once a minute. A friend you are never online with still reaches you through a friend you share, and friends hand back your own history that another computer missed. If a friend runs a newer version, you get one reminder to update.
- **Events** (`/fl events`): group events you and your friends post. **Upcoming** shows each one in your own time, with its level range, faction and who is in by role; **Past** keeps the ones that happened, who came and, for a dungeon, the clear time. Post a dungeon, quests or anything else with **New event** (`/fl event`), with a level range, role slots and the character you bring. Friends sign up with any of their characters: those that fit come first, and when none does, the ledger says how far your nearest one is at your usual pace. At the start you get a pop-up to invite everyone, or whisper a friend who is on another character, and afterwards you confirm who came. On WoW Forever the game gives addons no way to tell play types (Normal, PvP, RP) apart, so a friend on another play type still sees your events and can sign up; check with each other before you meet.
- **Graphs:** levels per session, time per level, quests per day, gold per session and XP per hour, with tooltips. Pick a character, and **Compare** with any other, yours or a friend's, from drop-downs grouped by friend.
- **Dungeons**, in three views: **By dungeon** (your best time and place on the Leaderboard; pick one for its runs, the fastest clears and your best run boss by boss), **Runs** (every run, cleared ones marked; pick one for its timeline, boss fights and group) and **Friends** (their totals). A run counts once you are inside 5 minutes or a boss dies, and its clock starts at the first fight.
- **Leaderboard:** the five fastest clears of each dungeon by you and your friends, and the fastest kill of each boss.
- **Settings**, in small tabs: tracking and sharing switches, the Plain (default), Ledger (parchment) or Leather (dark) look, background opacity up to fully solid, text size, scale, colorblind-safe colors (on by default), notices, the block list and recommended addons.

### Small windows

- **Dungeon timer:** inside a dungeon, a big clock with how far ahead or behind you are against your best clear or the Leaderboard's #1, boss by boss, with the next boss and its time. **New** starts a new run if the ledger missed one.
- **Session goals:** pick a few goals when you log in (levels, quests, XP per hour, a dungeon, a profession rank), each shown against your usual session; a small tracker follows them.
- **Recent XP** (`/fl xp`): your XP in the last 1, 5 or 10 minutes, XP per hour, and how long the next level takes at that pace.
- **Friends on this quest:** beside the quest log (also beside Zonebound's), a small box names the friends on the selected quest; a quest link's tooltip gets an "Also on this:" line. Click a name to whisper or invite.

### Notices

Small notices, each with its own switch under Settings > Notices:

- **Yours:** level-ups, another character fully rested, rested XP about to run out, a session summary, and a **weekly recap** the first time you log in after the weekly reset (you and each friend: levels, quests, dungeons, time played).
- **Friends':** reaching level 10, 20, ... and the level cap, finishing a quest chain, clearing a dungeon, profession milestones, looting a blue or better item, and joining your ledger.
- **Group events:** a new event from a friend, a sign-up to your event, a reminder 15 minutes before, and your event being full.
- Notices that arrive together become one, those from while you were offline become one "While you were away", and clicking a friend's notice opens their character on the right page. Hovering a friend's character in the world adds a "Ledger:" line to the game's tooltip.

### Screenshots

These use made-up preview data, in the three looks: Ledger, Leather and Plain.

| | |
|---|---|
| ![Events tab: upcoming group events with who has signed up in each role](assets/screenshots/20-events-upcoming-ledger.png) | ![Dungeons tab: a run start to finish, boss by boss](assets/screenshots/07-dungeons-ledger.png) |
| **Events:** group events friends have posted, with who is in for each role | **Dungeons:** a run start to finish, each boss and the group |
| ![Me tab: a character's page with tiles, recent levels, deaths and notable loot](assets/screenshots/01-me-card-ledger.png) | ![Friends tab: a friend's character opened like your own](assets/screenshots/03-friends-card-plain.png) |
| **Me:** a character's page, with its figures as tiles | **Friends:** a friend's character, opened like your own |
| ![Quest chains: quests shared with friends first, with who has them](assets/screenshots/06-me-chains-plain.png) | ![Leaderboard: the fastest clears by you and your friends](assets/screenshots/08-leaderboard-leather.png) |
| **Quest chains:** quests you share with friends first, and each step | **Leaderboard:** the fastest clears by you and your friends |
| ![Graphs: time per level with its figures](assets/screenshots/04-graphs-ledger.png) | ![Settings: Track and Share for each tracker](assets/screenshots/15-settings-tracking-plain.png) |
| **Graphs:** time per level, one of five graphs | **Settings:** Track and Share for each tracker |
| ![Signing up to an event: pick a character and a role](assets/screenshots/22-signup-plain.png) | ![Past events: who came, and the clear time](assets/screenshots/21-events-past-leather.png) |
| **Signing up:** pick a character and a role | **Past events:** who came, on which character, and the clear time |

## Commands

| Command | What it does |
|---|---|
| `/fl` | Open or close the ledger |
| `/fl summary` | Your last session's summary (`/fl summary now` for this one) |
| `/fl export` | All your data as text you can copy and keep |
| `/fl sync` | Share with online friends now |
| `/fl events` | The Events tab (`/fl event` posts a new one) |
| `/fl goals` | This session's goals (`/fl goals tracker` shows the tracker again) |
| `/fl timer` | Show the dungeon timer again (`/fl timer new` starts a new run) |
| `/fl xp` | The recent XP window |
| `/fl fake` / `/fl fake off` | Preview every view with made-up data (never shared) |
| `/fl welcome` | Show the welcome panel |
| `/fl restore` | Restore this character from its backup |
| `/fl shots` | Screenshots of every tab with made-up data |
| `/fl version` | Version and client details |
| `/fl help` | Every command |
| `/fl verify`, `/fl test`, `/fl friends`, `/fl commtest`, `/fl comms`, `/fl probe`, `/fl debug` | Diagnostics |

## Privacy

- The ledger **never reads player chat or the combat log**, and makes **no network connections**. (The one system line it reads is "<dungeon> has been reset.", to spot a reset.)
- Sharing goes only to your Battle.net and character friends who also run Fellowship Ledger on the same game client, and only for the trackers each character allows. One click pauses all sharing.
- Blocked players are never sent anything and never shown.
- Party members appear by name in your dungeon records only if they run the ledger and opted in.
- A backup of each character is kept in that character's own saved-variables file.

## Recommended

**Questie** adds fuller quest-chain information, especially on WoW Forever. Fellowship Ledger works without it.

## Development

The repo is laid out in [CLAUDE.md](CLAUDE.md), the design in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and the sync format in [docs/PROTOCOL.md](docs/PROTOCOL.md). Tests use LuaJIT: `luajit tests/run_all.lua`. Releasing is covered in [docs/RELEASING.md](docs/RELEASING.md).

## License

MIT, © Decoupled Lane Studio. See [LICENSE](LICENSE). Fellowship Ledger is not affiliated with or endorsed by Blizzard Entertainment.
