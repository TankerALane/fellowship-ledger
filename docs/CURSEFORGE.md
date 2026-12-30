<!-- To paste this into CurseForge, run: python -I scripts/curseforge_html.py
     It opens a page with "Copy summary" and "Copy description" buttons; CurseForge's editor keeps
     the formatting of text copied from a page (pasted Markdown shows raw ** characters).
     The CurseForge project description, kept here so it can be reviewed and updated with each release.
     Everything below the line is the page: the title heads the description, the italic line under it is the summary. -->

---

# Fellowship Ledger

*A ledger of your characters' adventures, shared with your fellowship.*

Fellowship Ledger quietly records what each of your characters does: every level and how long it took, quests, dungeons, gold, professions, deaths and more. Open it with **/fl** or the minimap button and see it all in tables and graphs, for today, this week, this month or all time.

Friends who also run the addon can share their ledgers with you. Open any of their characters to see their levels, totals, gold, kills, quest chains, dungeon runs and profession ranks. And with 2.0, you can plan **group events** together: post a run, and friends sign up with the character and role they're bringing.

Works on **WoW Forever** and **retail**, and keeps their data completely separate.

## Why Fellowship Ledger

- **A full history for every character.** Not just where everyone is today: the ledger keeps each character's whole story, level by level, with active time (idle stretches removed) next to logged-in time, so you can see how long each level really took.
- **Nothing to set up.** There is no group to create and no one to invite into it. Your Battle.net and character friends who run the addon simply appear, and each of you chooses, per character, what to share.
- **Your history follows you.** The ledger is saved on each computer, so play on a second computer used to be missing from the first. Friends now hand your shared history back, and the ledger fills in what this computer missed without replacing anything. Updates also pass between friends you have in common, so you stay current even when you are rarely online together.
- **Quick, complete sharing.** Only what changed goes out: a friend's ledger asks for exactly the days it is missing, characters it already has are skipped, and the character you are playing updates your friends about once a minute in one small message. A full catch-up with a Battle.net friend takes about half a minute.
- **Group events, made for friends.** Post a dungeon run, a questing session or anything else. Friends sign up with any of their characters, even one they aren't on, and see straight away which ones fit the level range. When none fits, the ledger says how far their nearest one is at their usual pace and can add it to their session goals. At the start, one click invites everyone, and afterwards the ledger keeps who came.
- **Built for dungeons.** A dungeon timer shows a big clock with how far ahead or behind you are, against your best clear or the fastest one among your friends, boss by boss, with the next boss and its time. Under it, the XP from mobs and the loot value of the run (coins plus what the items sell for) add up as you go. When you clear, it tells you where the run lands on the Leaderboard, which keeps the fastest clears for every dungeon.
- **Quiet and private.** It never reads player chat or the combat log, makes no internet connections, and is open source (MIT).

## What you can see

The window opens with your friends online and when you last synced at the top, beside **Sync** and **Settings**.

**Me**: totals for the range you pick at the top, then all your characters in one sortable list, each with its level, class and when you last played it. Click one to open its own page, with tiles for its fastest and slowest levels, gold, played time and deaths, and its views as tabs:
- **Overview**: average, fastest and slowest level, recent levels, deaths (with your level and the killer's) and notable loot. Show it as a card or a list.
- **XP**: where your XP came from (quests, kills, exploration) this session and for recent levels.
- **Quests**: turn-ins with XP, gold and zone.
- **Gold**: in, out and net, by source (loot, vendor, quests, mail, auction).
- **Kills**: by creature type, plus rares and elites.
- **Professions**: rank, progress and how long each recent point took.
- **All completed**: every quest the character has finished, grouped by zone.
- **Bests**: your personal records.

**Quest chains**: every chain in your quest log in a list, each with its step and a progress bar. Pick one to see what to do next, all its quests, their levels, which ones you've done, and who starts each one and where, with map coordinates. It also lists chains your friends are on that you haven't started, and which friends are on the same chain as you.

**Friends**: friends who run the ledger, grouped under their Battle.net name. Fold a friend down to one line, or **Collapse all** to find someone quickly. Open any of their characters just like your own, with whatever they choose to share. **This week**, in a panel beside them, shows the upcoming group events and puts you and your friends side by side, with a crown on the best. Each character shows its **rested XP** ("Zzz 1.20"), estimated while it is offline. Right-click a friend to whisper or invite them.

**Events**: upcoming group events in your own time, with the level range, faction and who is in by role, and past events with who came on which character and, for a dungeon, the clear time. (WoW Forever doesn't let addons see play types, so check you're on the same one before you meet.)
- **Post** a dungeon (its level range filled in), quests from your log (their levels -3 to +4), or anything else. Set the day and time (type any time, like 8:07 PM or 20:30), role slots (1 tank, 1 healer, 3 DPS for a dungeon, as a guide), **At level only** for XP runs, and the character you bring.
- **Sign up** with any character. Those that fit come first; the rest say why, like "level 18, needs 24+". A few levels over the range can still join, marked "+3".
- **Reminders** for a new event, a sign-up, 15 minutes before, and a full group, each with its own switch. If you're signed up and the host moves or cancels the event, you're told, with the old time beside the new one.
- **At the start**, a pop-up by role: **Invite** for friends on the right character, **Whisper** (one click, once) for a friend on another, and a silly line for friends who are offline.
- **Afterwards**, tick who came (filled in from the recorded run for a dungeon) and the event is kept on everyone's Past list.

**Graphs**: levels per session, time per level, quests per day, gold per session and XP per hour. **Compare** puts any two characters side by side, yours or a friend's.

**Dungeons**, in three views:
- **By dungeon**: each dungeon with your best time and your place on the Leaderboard. Pick one for its runs, best, average and deaths, the fastest clears, your best run boss by boss against #1, and your recent runs there.
- **Runs**: every run, cleared ones marked in green, with its mobs XP and loot value. Pick one to see it start to finish, each boss fight, XP per hour, and who was in the group with their roles.
- **Friends**: your friends' dungeon totals. Hover a friend's run to see its mobs XP and loot value.

**Leaderboard**: the five fastest clears of each dungeon by you and your friends, and the fastest kill of each boss.

**Session goals**: pick a few goals when you log in (levels, quests, XP per hour, a dungeon, a profession rank). Each one shows against your usual session, and the window says about how long they will take. A small tracker follows them, shows whether you are ahead of your usual pace, and folds to one line.

**Friends on this quest**: a small box beside the quest log (the game's, or Zonebound's) names the friends on the selected quest, and quest links get an "Also on this:" line. Click a name to whisper or invite.

**Legacy points** (WoW Forever): a tile on your Me tab shows your Legacy points and how far the next reward is. Each character's **Legacy** tab shows the reward track, what you have reached, and what your points are spent on in each tree, and a notice tells you when you earn a point or reach a reward. Open a friend's character to see their Legacy points too, if they share them. With points in **Well Rested**, the rested XP shown for your characters and your friends' goes past 1.5 levels, up to 1.8 at full rank.

**Legacy Challenges** (WoW Forever): in the game's Legacy Challenges window, a line under each challenge says which of your characters earned it ("Earned by Aldra") or which is closest ("Closest: Brannic, 190 / 225"). Professions count skill and classes count level. Hover a challenge to see every character's progress.

**Gold on your bags**: hover the money at the bottom of your bags to see the gold of every character on the same faction, the one you're playing first, with a total. Your Horde gold never shows on an Alliance character, and the other way round. Characters you aren't playing show their last known amount. The list stays on your computer and is never shared, and you can turn it off in Settings.

**Notices**: level-ups (and how they compare with the level before), friends' milestones, finished goals, new records, a character fully rested and group events pop up in their own colour, and a click opens the page behind them. The big moments, like a friend reaching the level cap or a new #1 on the Leaderboard, get a larger notice.

**Settings**, in small tabs: a Track and a Share switch for every tracker on every character, three looks (Plain, Ledger, Leather), background opacity up to fully solid, text size, scale, colorblind-safe colors, notices, and a block list.

## What it tracks

- **Levels**: time per level, both active time (idle stretches removed) and logged-in time, XP per hour and by source, the zone you levelled in, and rested XP
- **Quests**: turn-ins, daily totals and quest chains
- **Dungeons**: entered and completed, clear time from the first fight, each boss, deaths, mobs XP, loot value, and your group's classes and roles
- **Gold**: net per session, split by source
- **Legacy points** (WoW Forever): points, rewards reached and the nodes you bought, plus who earned each Legacy challenge or is closest
- **Professions**: skill-ups, current rank and time per point
- **Extras**: deaths and what killed you, notable loot, zones discovered, reputation, kills, flight paths, achievements and party level-ups

## Privacy

- Never reads player chat or the combat log, and makes no internet connections.
- Shares only with your Battle.net and character friends who also run Fellowship Ledger on the same game, and only what each character allows.
- One click pauses all sharing. Blocked players are never sent anything and never shown.

## Recommended

**Questie** gives fuller quest-chain information, especially on WoW Forever. Fellowship Ledger works without it. Only one of you needs it: with Questie you see your friends' chains even if they don't have it, and a friend with Questie shares their chains with you even if you don't.

## Commands

- **/fl**: open or close the ledger
- **/fl summary**: your last session at a glance
- **/fl sync**: share with online friends now
- **/fl events**: the Events tab; **/fl event** posts a new event
- **/fl goals**: this session's goals
- **/fl timer**: show the dungeon timer again; **/fl timer new** starts a new dungeon run
- **/fl xp**: a small window with your XP in the last 1, 5 or 10 minutes: the total, XP per hour, and how long the next level takes at that pace
- **/fl fake**: try every view with made-up data (never shared)
- **/fl export**: all your data as text you can copy

Found a bug or have an idea? Open an issue on GitHub: https://github.com/TankerALane/fellowship-ledger

*Fellowship Ledger is an addon for World of Warcraft. It is not affiliated with or endorsed by Blizzard Entertainment. MIT license.*
