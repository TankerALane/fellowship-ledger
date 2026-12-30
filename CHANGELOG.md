# Changelog

## 2.3.3 - 2026-12-30

### Changed
- **Bag gold shows only your current faction.** Hovering your bags' money on an Alliance character lists only your Alliance characters' gold, and the total counts only them; the same for Horde.

## 2.3.2 - 2026-12-27

After updating, restart the game fully (not just /reload): this version adds a file.

### Added
- **Who earned each Legacy challenge, or who is closest (WoW Forever).** In the game's Legacy Challenges window, a line under each challenge says which of your characters earned it ("Earned by Aldra"), or which is closest to it ("Closest: Brannic, 43 / 45"). Professions count skill, classes count your highest character of that class, and other challenges say who earned them. Hover a challenge to see every character's progress. Off in Settings > Notices > Legacy Challenges.

## 2.3.1 - 2026-12-26

### Fixed
- **Loot value in a group.** Your share of coins someone else in the group looted now counts, and so do items you win on a Need or Greed roll. Money from a vendor, the mailbox, the auction house, a trade or a quest reward still does not.

## 2.3.0 - 2026-12-26

### Added
- **Type an event's time.** In the event form, type the time ("20:30", "8:30 PM", "8:07pm") instead of stepping it 15 minutes at a time. The - and + arrows still work.
- **Told when an event moves or is cancelled.** If you signed up for a friend's event and they move it to another day or time, or cancel it, a notice tells you (Settings > Notices > Moved or cancelled).
- **Mobs XP and loot value of a dungeon run.** The dungeon timer shows the XP from kills and the value of what you looted (coins plus what the items sell for at a vendor), filling in during the run. The Runs list and each run's page keep them, and friends see them when they hover your run. Runs from before this version show nothing.

### Fixed
- When a friend moved an event you had already been reminded about, you are now reminded again before the new time.

## 2.2.0 - 2026-12-23

After updating, restart the game fully (not just /reload): this version adds files.

### Added
- **Legacy points (WoW Forever).** A Legacy tile on the Me tab shows your points ("6 / 65") and how far the next reward is. Each character's page has a **Legacy** tab: your points, the reward track with what you have reached, and what your points are spent on in each tree. Legacy points are shared across your account, so every character shows the same. A notice tells you when you earn a point or reach a reward (Settings > Notices > Legacy points).
- **Friends' Legacy points.** Open a friend's character to see their Legacy tab, when they share it (Settings > Trackers > Legacy points) and run this version.

### Changed
- **Well Rested raises your rested XP.** With points in the Legacy node Well Rested, rested XP now builds that much faster and can go past 1.5 levels: 1.62 levels at rank 2. The ledger's "Zzz" figures, estimates and "fully rested" notices follow it, for your characters and your friends'.

### Fixed
- A Krol'dok Stronghold run now counts as cleared when Overlord Mugg dies.

## 2.1.0 - 2026-12-17

After updating, restart the game fully (not just /reload): this version adds files.

### Added
- **All your characters' gold, on your bags.** Hover the money at the bottom of your bags to see each character's gold, the one you are playing first, with a total. Characters you are not playing show their last known amount. The amounts stay on your computer and are never shared with friends. Turn it off with "All characters' gold" in Settings > Notices.

## 2.0.1 - 2026-12-16

### Changed
- **Sharing with friends is faster.** A sync no longer sends characters your friend already has, and the minute-by-minute update of the character you are playing carries only what changed (about 1 message instead of 15 for a level 40 character). Short messages go ahead of long catch-ups. Messages to Battle.net friends are now up to 4000 bytes instead of 200, so a full catch-up takes about half a minute instead of nearly three.
- Windows no longer show through each other in pieces. The goals tracker, dungeon timer and XP window sit under every window; the ledger window, the goals window, notices and event windows each have a layer of their own, and the one you click comes wholly to the front.

### Fixed
- **Missing friend data.** The update of the character a friend is playing counted as a full catch-up, so days they played on their other characters while you were offline were never asked for. A friend's character you never had now arrives in full, not only its last two days. Both of you need 2.0.1 for this.
- A Battle.net friend whose details had not loaded yet showed in `/fl comms` as "bn:" with no name; they are now skipped until their details arrive.

## 2.0.0 - 2026-12-10

After updating, restart the game fully (not just /reload): this version adds files.

### What's new
- **Group events.** Post a dungeon run, a questing session or anything else, and friends who run the ledger can sign up with any of their characters in a role. At the start you get a pop-up to invite or whisper everyone, and afterwards the ledger keeps a shared record of who came.
- **Rested XP** for every character, yours and your friends', shown as "Zzz 1.20" (levels of rested XP), with a notice when another character is fully rested and when yours is about to run out.
- **Friends on this quest.** A small box beside the quest log, and a line on quest links, names the friends on the same quest. Click a name to whisper or invite.
- **Dungeon runs are more reliable.** Dying, relogging, wing doors and resets no longer split or misname runs.

### Added
- **Events tab** (/fl events). **Upcoming** lists events soonest first, each with its time in your own time zone, level range, faction and how many are in. **Past** lists the events that happened, who came on which character and role, and for a dungeon its clear time; you can show one friend's events only. **My factions** hides events of a faction you don't play; **All** shows them greyed, marked "Horde only" or "Alliance only". On WoW Forever the game gives addons no way to tell play types (Normal, PvP, RP) apart, so a friend on another play type still sees your events and can sign up; check with each other before you meet.
- **Posting an event** (/fl event, or New event on the tab):
  - A **dungeon** from the ledger's own list, with its level range; one or more **quests** from your quest log, with a range of the quests' levels -3 to +4; or **anything else**, with a title. Change the range as you like.
  - The day and time, in your own time; friends see it in theirs.
  - **At level only** for XP runs or Leaderboard attempts: nobody over the range can sign up.
  - **Role slots**, 1 tank, 1 healer and 3 DPS for a dungeon. They are a guide, not a lock.
  - **You bring**: the character and role you are bringing, so friends see it. Or "Not joining" to only post.
  - Edit or cancel your own events.
- **Signing up** with any of your characters, not only the one you're on. Characters that fit come first. The rest are greyed with the reason, such as "level 18, needs 24+". A character up to 4 levels over the range can still join, marked "+3", with a note that a higher level takes a bigger share of the group's XP. When none fits, the ledger names your nearest character and about how long it would take at your usual pace, with **Add to session goals**.
- **Reminders**: notices for a new event from a friend, a sign-up to your event, 15 minutes before an event you're in, and when your event is full. Each has its own switch in Settings > Notices > Group events. Event notices stay on screen until you click them (right-click closes); in Settings, **Keep until clicked** off lets them fade like other notices, and **Event pop-ups** off hides them all.
- **At the start**, the creator gets a pop-up of who signed up, by role:
  - **Invite** (and **Invite all**) for friends on the character they signed up with. If the game refuses, the /invite lines are shown to copy.
  - **Whisper** for a friend online on another character: "Hi! The Deadmines is starting now. You signed up with Thorn as DPS. Log on to them and I'll invite you." Sent only when you click, once per friend, then the button says "Sent". Change the words in Settings > Notices.
  - Friends who are offline are greyed, with a silly line.
- **"Did this happen?"** after the start: tick who came (for a dungeon, filled in from the run the ledger recorded), add anyone who joined late, then **Happened**, **Didn't happen** or **Later**. A confirmed event is kept for good and shown on everyone's Past list. Events that didn't happen are cleared after a few days.
- **Upcoming events in This week** on the Friends tab, and on a friend's character page (the events they posted or joined). Click one to open it.
- Events reach friends who were offline when you posted the next time you, or a friend you both have, are online with them. Blocked friends never see your events, and "Pause all sharing" stops them too.
- The Events tab names friends who use an older ledger: they keep everything else, but see no events until they update.
- **Rested XP** on the Me and Friends lists and each character's page, in a rested blue: "Zzz 1.20", "Zzz ~1.20" while estimated (a character you aren't on), and "(full)" at the most. Friends see yours once you both run 2.0.0.
- Two notices, each with a switch in Settings > Notices: "<name> is fully rested" for another of your characters, and "Rested XP is about to run out" when under one bubble is left.
- **Friends on this quest**: "Also on this quest" beside the quest log (also beside Zonebound's quest log), and "Also on this:" on a quest link you hover or click, including Questie's links. Only friends of your faction, the one they're on first in green. A switch in Settings > Notices turns both off.
- /fl fake has made-up events and history, and /fl shots takes pictures of the Events tab.

### Changed
- The window's tabs share its width, and in a narrow window each label is shortened only as much as needed.

### Fixed
- **Dungeon runs**: the run rules were rebuilt as one set of states. Dying and running back, a relog inside, going through a wing door and a reset are each handled one way, and a missed boss or a misread group leader can no longer split a run. Runs already saved load exactly as before.
- A client missing one optional lookup (your group role, the group leader or the zone) loses only that, not the whole dungeon or zone tracking.
- After an update with only a /reload, a tracker that needs a new file stays off with one message to restart the game, instead of an error.

## 1.14.9 - 2026-12-02

### Fixed
- **Dying and running back no longer splits a dungeon run.** Coming back in from the graveyard is always the same run, even when the ledger read your door or your group leader's name wrong.
- **A logout or /reload inside a dungeon no longer splits the run.** Right after logging in, the game can briefly report that you are outside, with your group leader's name not loaded yet, and the ledger took that for a new group's dungeon. The run was split, and the part after the relog showed as a short clear without the *. Runs already split this way are joined once when you log in.

## 1.14.8 - 2026-11-24

After updating, restart the game fully (not just /reload): this version adds a file.

### Fixed
- **Scarlet Monastery runs are named by wing.** A Library run is "Scarlet Monastery: Library" and the dungeon timer compares it with your Library runs, not your fastest Graveyard. The wing comes from the door you walked through, the room you are in, or the first boss, and your earlier Scarlet Monastery runs are named from their bosses. Friends' runs from older versions are sorted by their bosses on the Leaderboard.
- **All four wings, Armory and Cathedral too.** Each wing's door is known, so the wing is named the moment you walk in; a room or the first boss corrects it if needed, and the ledger remembers the door you used.

## 1.14.7 - 2026-11-20

### Added
- **Start a new run from the dungeon timer.** If the ledger ever misses that a new run began, click New on the timer (or type /fl timer new) to end the run and start the clock again. If you came back in since your last boss, the old run ends when you left and the new one counts from your first fight back.

### Fixed
- **Going straight into another wing of Scarlet Monastery starts a new run.** The wings are one dungeon to the game, so the dungeon timer kept counting the last wing. A run now notices another wing by its map, by the door you walked through, or (once a wing is finished) by a boss from another wing.

## 1.14.6 - 2026-11-17

### Added
- **/fl xp**: a small window with your XP in the last 1, 5 or 10 minutes: the XP gained, XP per hour, how much of the level that is and how long the next level takes at that pace, over bars of XP across the time (hover a bar for its XP). Drag it anywhere and shrink it from the corner until only the buttons, the XP and the XP per hour are left; type /fl xp again to close it.

## 1.14.5 - 2026-11-17

### Added
- **Level rings show how far through the level a character is.** The circle round each level on the Me and Friends lists (and on a character's page) is 20 pieces, one for each bar of the XP bar, filling clockwise from a dot at the top. Friends' rings fill once they update to this version; until then, and at the level cap, the plain circle shows.

## 1.14.4 - 2026-11-17

### Fixed
- **Notices**: a long line that wrapped (a friend's milestone with a long name) no longer runs into the "Click to open" line under it; the notice grows to fit.

## 1.14.3 - 2026-11-17

### Fixed
- **Dungeon timer**: when the compared run was shared by several friends, each boss was counted once per friend, so your kills were compared with the wrong bosses and the timer could show you far behind while you were ahead.

## 1.14.2 - 2026-11-17

### Changed
- **Friends**: each friend's line starts with a green dot and says "online, playing Grimwald" when they are on, so you can see who is online even with the list folded. Offline friends get a grey dot and a grey line. The "old version" note is gone; a character's hover still shows the version.

## 1.14.1 - 2026-11-16

### Changed
- **Dungeon timer**: bosses are compared by the order they died in, not by name, so a different route still lines up: your 4th kill against the compared run's 4th kill, and the final boss always against its final boss. The same on a dungeon's page in the Dungeons tab.

### Fixed
- The session goals window (and the invite window) is solid, so the ledger behind it no longer shows through, whatever the background opacity.
- Text that was cut off: a run's boss count in Runs, "2nd fastest" in By dungeon, and the This week panel's titles.
- A dungeon's page says why your best clear is not among the fastest clears when someone in the group was over level.
- /fl shots: pictures are solid and show every friend and dungeon open, and the Friends list starts at the top.

## 1.14.0 - 2026-11-16

### Changed
- **Dungeons** is split into **By dungeon**, **Runs** and **Friends**. By dungeon lists each dungeon with your best time and your place on the Leaderboard; picking one shows its figures, the fastest clears, your best run boss by boss against #1, and your latest runs there. Runs lists every run with a green stripe when cleared; picking one shows the run start to finish, each boss fight, and who was in the group. Friends shows your friends' totals as before.
- **Notices** look different by kind: a coloured stripe and an icon (gold for you, blue for friends, green for goals, orange for dungeons), a small label over the title, a last line saying what a click opens, and a thin line along the bottom that runs down until the notice goes. A friend reaching the level cap, or a new #1 of yours on the Leaderboard, gets a larger notice in the middle that stays until you close it. A level-up also says how it compares with the level before.
- **Dungeon timer**: a large clock with the + or - in a coloured box, a bar with a tick for each boss (yours and the compared run's), the next boss with the compared run's time for it, and a switch between **#1** and **My best**. Once cleared it shows the run's place on the Leaderboard, how it compares with your best, and buttons to open the run or the Leaderboard.
- **Session goals** window redrawn: each goal is a row with a tick box, a bar of your usual session against the goal, and - and + beside its number. The bottom counts the goals picked and says about how long they take at your usual pace.
- **Goals tracker**: the done count in a ring, a button to fold it to one line, a tick on each bar showing where your usual pace would have you by now ("Ahead of your usual pace" or what is left under it), how long each finished goal took, and **Pick more goals** once all are done.
- **Friends**: characters in the same two-line rows, **This week** in a panel beside the list (the This week button hides it), and a friend's character opens as its own page like yours. Click a Battle.net friend's name line to fold their characters away to that one line (click again to open); **Collapse all** folds every friend (then **Open all**). Folds stay after a /reload; everyone is open to start with.
- **Me**: each character is two lines (its level in a ring, then class, faction and when it was last played) with six figures: Levels, Quests, Dungeons, Gold, Active, Deaths. Clicking one opens **its own page**: a Back button, its views as tabs, tiles (average, fastest and slowest level, gold, played, deaths), then the view. Faction, played time, kills and skill-ups are on the page.
- **Quest chains** is a list and a pane: the chains on the left, each with its step and a progress bar (In your log, Friends are on); the chosen one on the right with what to do next and all its quests.
- **Settings** is split into small tabs (General, Look, Tracking & sharing, Notices, Block list, About), each a few titled cards of switches with a short line under each. The longer explanations show when you hover.
- Dungeons, **With** column: your own role now counts, so a run you healed shows its healer. Runs from before this update work it out when the rest of a five-player group was one role short (the tooltip says so).
- Leaderboard: dungeons you fold stay folded after a /reload.

## 1.13.1 - 2026-11-15

### Added
- Settings > Appearance > **Background**: a slider for the window background, from see-through to fully solid (100%).

### Fixed
- A dungeon run's group no longer picks up someone invited after the final boss: a player of the same class and role who joined afterwards could take the name of one who had left.

### Changed
- **Plain** is the default look: it fits better with the game. If you were on Ledger (the old default), you move to Plain once, and chat says how to switch back (Settings > Look). Leather stays Leather.
- The Me tab's tiles are shorter and narrower, with smaller figures, and PLAYING is small text without a box.
- The main tabs are larger, with larger text, so they stand out from the other buttons.
- Leaderboard: the highest-level dungeon is on top. Click a dungeon's name to collapse it to one line with its fastest clear; **Collapse all** and **Open all** at the top right.
- Leaderboard: runs from before group levels were saved (before 1.8.0) used to count as at level. They now use the character's own level that day, shown as `level 16?`, so an over-levelled run no longer counts as at level. Hover a run to see why.

## 1.13.0 - 2026-11-15

### Changed
- A tidier window. The top shows how many friends are online and when you last synced, beside **Sync** and **Settings** (Settings is no longer a tab, and Sync replaces the Friends tab's "Sync now").
- Today / 7 days / 30 days / All are one joined set of buttons.
- The Me tab opens with tiles for the range you pick: levels, quests, dungeons, gold, played and deaths for all your characters (hover the gold for the full amount).
- Section titles (Recent levels, Runs, This week and others) are small capitals, and the character you are playing has a PLAYING tag.
- **This week** and **Last week** put you and your friends side by side with bars, and a crown on the best. The Leaderboard shows a bar for each clear and a crown on the fastest.

## 1.12.2 - 2026-11-13

### Fixed
- An unlearned profession is removed from the ledger (and from what friends see) instead of staying at its last rank. Learning one again starts from its new rank, and its skill-ups count again.

## 1.12.1 - 2026-11-13

### Fixed
- The sync status beside "Sync now" on the Friends tab wraps instead of running over the "This week" button.
- The dungeon timer closed with the x stays closed after a /reload (until the next run, or /fl timer).

## 1.12.0 - 2026-11-12

### Added
- Catching up between computers: the ledger is kept on each computer, so play on another one used to be missing. Friends (on 1.12.0 or later) now hand back what you share of your characters, and the ledger adds what this computer is missing: days, levels, dungeon runs, deaths, loot and sessions. Nothing here is replaced or deleted. A chat line says what was caught up. Settings > Sharing has the switch (on by default).

### Fixed
- A late message no longer makes a friend's "Last played" go back in time.

## 1.11.2 - 2026-11-12

### Changed
- A run not timed from the start shows just a * after its time, on the dungeon timer and in the ledger (the Leaderboard no longer puts one in the rank column too); hover for the reason.

## 1.11.1 - 2026-11-12

### Changed
- Dungeon timer and clear times start at the first fight in the dungeon (you entering combat, a kill by your group or a boss pull), not when you walk in. Until then the timer waits at 0:00 with "Starts at the first fight". The Dungeons tab, bests, the Leaderboard and friends (on 1.11.1 or later) count clears the same way. Runs from before keep their old times.
- Group members who run the ledger share one start for the run (the earliest any of them saw), so joining late or waiting while others clear does not shorten your time.
- A run not timed from the start is marked with a *: when nobody in the group with the ledger saw the start, and your group was already fighting when you came in, a boss was already dead, or your first fight was a boss (unless the boss and at least 5 other mobs died in that fight: a mass pull, timed from the pull). It is timed from when you entered, the reason shows on hover, and it does not count for bests, Leaderboard notices or the timer's #1.

### Fixed
- A dungeon run already going when the ledger was updated no longer starts its time again at the next fight; runs that did are repaired at login.
- Notable loot in a group: an item another player looted, or won the roll for, could be counted as yours when your loot window was open on the same body, so friends got a notice that you looted it. An item now counts only once it is in your bags.

## 1.11.0 - 2026-11-12

### Added
- **Progress passed on between mutual friends**: when you and a friend are never online at the same time, another friend you both share with passes on their newer progress, so you are no longer stuck with what you saw last time. You only get it for friends you already share with, a friend's tooltip says who passed it on, and their own data replaces it when you next meet. Nobody you blocked gets yours. Settings > Sharing can turn it off (both ways). Friends need 1.11.0 or later for this.

## 1.10.0 - 2026-11-11

### Added
- **Dungeon timer**: inside a dungeon, a small window shows the time into the run, each boss killed with its time, and whether you are ahead or behind the Leaderboard's #1 for that dungeon (click the bottom line, or use Settings, to compare with your own best instead). A running +/- beside the time shows how you stand against that run right now, turning red and counting up the moment you fall behind its next boss kill. It stops at the final boss. Drag it where you like; the x hides it for the run and `/fl timer` brings it back. On by default; Settings can turn it off.
- **Goals tracker**: once you start session goals, a small window on screen shows each goal with a progress bar; a reached goal moves to the bottom as one green line. Under the title it shows the session's played and active time. Drag it where you like (it stays there); the x hides it until your next goals, and `/fl goals tracker` brings it back. Settings can turn it off.

### Changed
- Dungeons tab and friends' Dungeons view: Time is the time to clear (it stops at the final boss), not the total time inside, and Average is the average clear time. An opened run still shows both.

## 1.9.0 - 2026-11-10

### Added
- **XP by source**: a new XP view on each character shows where this session's XP came from (for a character you are not on, its last session): quests, kills, exploration and other, with each one's share. The "This session" line says how much XP you gained and its biggest source. Friends on this version share it too. XP from before this update shows as "Not split". Under it, a By level table shows the last 5 levels (Show all for the rest), each with its XP and how much came from each source. The range buttons do not change this view.

### Fixed
- On WoW Forever, the first kill inside a dungeon turned kill tracking off until logout (the game hides monster IDs there), so kills stopped counting. Kills now keep counting; in dungeons the creature type and rank are skipped.

### Changed
- `/fl shots` also captures the Leaderboard, the Bests view, the invite list and invite window, the weekly panel and the goals window and the new XP view. `/fl fake` shows made-up data for all of them.

## 1.8.0 - 2026-11-10

### Added
- **Leaderboard tab**: each dungeon's five fastest clears by you and your friends (time, the group as one name and a count, with everyone on hover, date, the group's top level) and the fastest kill of each boss. At-level runs by default: nobody in the group more than 3 levels over the dungeon (The Deadmines 17-26: nobody above 29; ranges from the DungeonJournal addon). "All runs" shows the rest. A notice when a run of yours makes a top 5.
- **Personal bests**: a Bests view on each character: most quests, kills and XP in a day, longest session, most levels in a session, fastest clear of each dungeon, and the fastest time for each level across all your characters, with who holds each. Records are kept for good. A notice when you beat one.
- **Session goals** (off until you turn them on in Settings): after three sessions of 20 minutes or more, a new session suggests goals from your own pace: XP per hour (scaled to your level), levels, quests, a dungeon in your range and profession ranks. Change them with - and +. Progress shows on the Me tab, and the next login's summary says how it went. `/fl goals` opens it any time.
- **Invite a friend**: the Friends tab lists online friends who don't run the ledger yet. Invite opens a message you can edit, then sends it as one whisper. For a week after an invite there is no button, and the line always says when you last invited them. The section shows from login (it needs about a minute to learn who runs the ledger) and says so when there is nobody to invite.

### Changed
- Shared dungeon runs now include boss names, the group's top level and size, and the names of group members who are your friends and run the ledger (no one else's name is ever shared). Friends on older versions still show up on the Leaderboard, without boss times.

## 1.7.2 - 2026-11-09

### Fixed
- **Going out and back in after the last boss stays one run.** A new run now starts only when the dungeon was reset or you are in another leader's dungeon.
- Runs that 1.7.1 joined showed up twice on friends' screens (the joined run and its old second half). The old half is now removed when their data arrives.
- Runs where you went back in after the last boss are joined into that run once at login.
- A run shows **Completed** as soon as the last boss dies, even while you can still go back in, and friends see the clear right away.
- A new run also starts when you go back in under a group leader who was not in the run's group (another leader's copy of the dungeon).
- `/fl verify` shows how the dungeon copy and the group leader are read (for testing). On WoW Forever creature IDs are hidden inside dungeons, so the copy check does not work there; a reset by another player is caught when a boss of the run dies again.

## 1.7.1 - 2026-11-08

### Fixed
- **Dying in a dungeon no longer makes a second run.** Releasing, or going out to repair, and coming back within 30 minutes now continues the same run, with its bosses, deaths and time. Runs already split this way are joined once when you log in. If the dungeon was reset while you were out (a boss you killed dies again), that is still a new run.
- **Resets are caught**, by you or by your group leader: the game's "The Deadmines has been reset." line ends the paused run, so going back in is a new run. The ledger reads only that exact system line; it still never reads player chat.
- Settings no longer says "(not yet confirmed in-game)" next to Dungeons, Reputation, Flight paths and Notable items on WoW Forever, where all four are confirmed. On retail the note stays on Flight paths and Notable items until a retail player confirms them.

## 1.7.0 - 2026-11-07

### Added
- **Quest details**: in Quest chains, click a quest to open it: its objective, where it starts and ends, its levels, and what it gives: XP, money, reputation, the items you choose from and the items you also get (in their quality colors), and when you turned it in and what you got. XP for quests you have not picked up comes from Questie when it is installed. Item rewards show once you have had the quest in your log or seen it at the quest giver (the game only tells addons then); they are remembered for all your characters.
- **While you were away**: friend notices in the first two minutes after login become one notice titled "While you were away", which also lists the levels friends gained ("Cain (Hamlet) went from level 42 to 45").
- Friend notices that arrive together become one ("3 friend notices").
- **Click a friend notice** to open that friend's character on the Friends tab, on the right page (Quests for a finished chain, Dungeons for a clear, and so on). Right click just closes it.
- **A friend joined your ledger**: a notice the first time a friend's ledger says hello.
- **This session** line at the top of the Me tab: time played, levels, quests, dungeons, gold and deaths so far.
- **Tooltip line**: hover a friend's character in the world or in your group and the game's tooltip shows "Ledger: Hamlet's character, 12 quests and 2 dungeons this week".
- **Reward item tooltips**: in an opened quest, each reward item has its own line with its icon; hover it for the game's own tooltip with its stats, as in your bags. Shift-click links it in chat.
- **Boss times**: an opened dungeon run shows when each boss died and how long the fight took, and the clear time. Best is now the fastest clear, and a new **Friends' best** column shows your fastest friend (the faster one in green). Friends on this version share their boss times; hover one of their runs to see them.
- **Friends' deaths and loot**: a friend's Overview now also lists their recent deaths (what killed them, both levels, where) and their blue or better loot, with item tooltips. A new notice says when a friend loots a blue or better item (its own switch). Each follows the friend's Share switches for Deaths and Notable items; greens are never shared.
- Settings > Notices is split into three short groups: how notices show, your notices, and friend notices.
- **You both have this quest**: in Quest chains, a quest a friend also has shows "with Hamlet" (hover for who), and its details list them. A friend's Quests view starts with the quests in both your logs, and their row's tooltip counts them. Uses the quest logs friends already share, so it works with friends on 1.2.1 or later.
- **Shift-click a quest** in Quest chains or in a friend's "In both your quest logs" to link it in chat.
- **Right-click a friend** on the Friends tab to whisper them, or invite the character they are on to your group.
- **Weekly recap**: the first time you log in after the weekly reset (Tuesday morning), a notice shows last week for you and each friend: levels, quests, dungeons and time played. Click it for everyone; the Friends tab's "This week" panel now also has "Last week". It has its own switch under Settings > Notices.
- **Notable loot tooltips**: on an opened character, hover a looted item's name for the game's own tooltip; shift-click links it in chat.
- **Gold total**: the Gold page (yours and friends') now starts with a large "Total gained" (or "Total lost") for the chosen range, and the source table ends with a Net row.
- Settings > Notices: a switch for each of these, plus "Show notices on screen" (turn all on-screen notices off; chat still gets them) and "Also write notices in chat".

## 1.6.0 - 2026-11-06

### Added
- More friend notices, each with its own switch under Settings > Notices: a friend **reached the level cap**, **finished a quest chain**, **cleared a dungeon** (one you have not seen them clear) and a **profession reached 75, 150, 225 or 300**. Like the level notices, none fire the first time a friend's character reaches you. Dungeon clears need the friend on 1.5.0 or later.

### Fixed
- Quest chains: a single quest Questie could not answer (for example one of WoW Forever's own quests) turned the Questie lookup off for the whole session, so no chains showed until a reload. Now that quest just has no chain; only many failures turn it off. `/fl verify` (x:questie.db) lists the chain found for every quest in your log and the last failed query.

### Changed
- Quest chains: one line per quest in your log, named after the quest, with its chain's first quest after it ("The Family Crypt (chain: Speak with Sevren), step 2 of 2"). Before, each chain had one line named after its first quest, so a quest could seem missing, and two quests of one chain shared a line.
- Dungeons tab: your runs now come before your friends' totals, so a long friend list no longer pushes your runs off the screen.

## 1.5.1 - 2026-11-06

### Fixed
- The one-time cleanup of walk-in-and-out dungeon runs (1.5.0) only ran on the character you logged in with, so other characters kept theirs. It now runs on every character at login.
- Dungeons: "With" is now the group at the final boss. Before, it followed the group until you left the dungeon, so people leaving after the last boss dropped out of the run. Someone who joins mid-run still counts, and leaving after the first boss no longer shrinks the group.

## 1.5.0 - 2026-11-06

### Added
- **Dungeons tab**: every run of your characters (when, dungeon, character, time, bosses, deaths, who was with you by role, result), newest first. Click a run to see its bosses in the order they died, with the minutes after entering and the final boss marked. Above it: a summary per dungeon (runs, completed, best and average time, last run) and your friends' dungeon totals (entered, completed, bosses). Today / This week / This month / All and a character drop-down filter it. `/fl shots` takes a picture of it too.
- Friends tab: a **Dungeons** button on a friend's character shows their dungeon totals for the range and which dungeons they ran: when, time inside, bosses killed, deaths and whether they completed it (newest 15). Friends share this from 1.5.0; until then their page says so. Only that is shared: no boss names and nothing about who was in the group.

### Changed
- Much less sharing traffic: Battle.net's frequent "friend changed" events no longer send a hello to every online friend (most of whom do not run the ledger). Only friends who just came online or switched character are greeted then; login, the 15-minute sync, the Friends tab and Sync now still greet everyone.
- Dungeons: a run only counts once you have been inside for 5 minutes or a boss dies. Walking in and straight back out no longer adds an "entered" run, and such runs saved before are removed once (and taken off that day's count).

## 1.4.0 - 2026-11-06

### Changed
- Graphs: the character on show and Compare are now drop-downs. Your characters come first, then each Battle.net friend with their characters under their name, then other friends; Compare has "Compare off" on top. The < and > buttons still step through. Graphs opens on the character you are playing, and the character each friend is playing is marked "(playing)".
- Me tab: the character you are playing shows "(playing)".

### Fixed
- A friend's Professions tab said "Profession ranks arrive once this friend runs Fellowship Ledger 1.2.0 or later" for a friend on 1.2.0 or later whose character has no professions. It now says "This character has no professions." Characters with none now also say so to friends, so a friend who drops their last profession no longer keeps showing it.

## 1.3.0 - 2026-11-06

### Fixed
- The login message now says "/fl" opens the ledger and "/fl help" lists the commands (it said "/fl" for commands).
- "Sync now" (and `/fl sync`) always asks your friends for their latest data. Before, it quietly fetched nothing new if any sync had asked them in the last 5 minutes.

### Changed
- `/fl comms` opens a window you can copy from (Ctrl+A, Ctrl+C), instead of printing to chat. It also shows how many live updates went out since login, and which online friends run the ledger and what they are playing.
- Friends update much faster. The character you are playing sends its changes to friends who run the ledger every minute (only when something changed). The full sync of all your characters stays every 15 minutes. Friends send you these faster updates once they run 1.3.0; older versions still receive yours.
- Friends tab: the "Updated" column is now "Last played": when each character was last played. The character a friend is on shows "now" in green while its data is less than about a minute and a half old, otherwise the time. When their ledger last reached you is still on the friend's header row and in each row's tooltip.

## 1.2.2 - 2026-11-06

### Added
- `/fl shots` takes screenshots of every tab, in each skin, with made-up data, for the addon page.
- Friends tab: the character a friend is playing right now shows "(playing)" in green, sits first under their name, and its tooltip says "Playing this character now". All their characters are still listed and still update.

## 1.2.1 - 2026-11-05

### Changed
- Friends' quest chains no longer need Questie on the friend's side. Each character now also shares the quests in its log (with the Quests share switch), and your ledger works out the chains with your Questie. A friend without Questie shows up in "Chains your friends are on", "Friends on this chain" and their Quests tab, as soon as they run 1.2.1 or later.

## 1.2.0 - 2026-11-05

### Added
- Friends' characters open like yours: click one on the Friends tab for Overview (their levels, with Show all, and totals for the range: played, active, XP, quests, dungeons, deaths, kills, skill-ups, zones, reputation, flight paths, achievements, notable loot, party level-ups), Quests (counts and the chains they are on), Gold (by source), Kills and Professions. Parts a friend does not share say so.
- Professions now share each profession's name and rank, so friends can see where you are (with the Professions share switch). Friends see ranks once both of you run 1.2.0 or later.
- The Friends table has Played, Deaths, Kills and Skill-ups columns, like the Me tab.
- Hover a column header on the Me or Friends table to see what it counts. Dungeons shows "-" instead of 0/0 when none were entered.

### Fixed
- Dungeons on WoW Forever were entered but never completed: the boss list was not found when you zoned in. It is now retried during the run and looked up by the dungeon's name, and earlier runs where you killed the last boss are marked completed at the next login. WoW Forever's journal has no dungeon data, so the ledger now carries its own list of each dungeon's final boss.

## 1.1.0 - 2026-11-05

### Added
- An opened character on the Me tab has views along the top: **Overview** (the card as before), **Quests** (turn-ins with XP, gold and zone, newest first), **Gold** (in, out and net, and net by source: loot, vendor, quest, mail, auction, other), **Kills** (kills, rare and elite, and kills by creature type), **Professions** (rank, progress, points gained, and each profession's recent points with the active time each took) and **All completed** (every quest the character you are playing has completed, grouped by zone, with names from Questie). The Today / Week / Month / All buttons apply to them.
- Kills by creature type are now also counted per day, and quest turn-ins remember the zone.

### Changed
- Quest chains (Me tab > Quest chains) open into drop-downs. Click a chain for its quests with a check for done and an arrow for the one in your log, each quest's level and the level it needs (red if above yours), and who starts it, where and at which map coordinates. Hover a quest for where to turn it in. Long chains show the two quests before your step and three after, with Show all. Under the list: other quests the chain needs, and friends on the same chain and their step. Friends' chains you haven't started open to the quest to pick up next. The details come from Questie.

### Fixed
- A flight path discovered on a character's first visit to a flight master (since installing the ledger) was saved as already known and not counted. The game's "New flight path discovered!" message is now counted too, once, whether it comes before or after the flight map opens.
- The killer's level was missed when the game cleared your target as you died. Targets from the last 5 minutes are now remembered by name, so the level is found as long as you targeted the killer during the fight.

## 1.0.1 - 2026-11-05

### Added
- Faction column (Horde or Alliance) on the Me and Friends tables, next to Lvl.
- Class-colored character names. On the light Ledger look, colors are darkened just enough to read (priest white shows as grey). Turn them off in Settings.
- Update reminder: when a friend runs a newer Fellowship Ledger, one chat line per session says so. Friends on an older version are marked on the Friends tab.
- The Friends table sorts by any column; each friend's characters stay together under them.
- Hover a friend's character for level, race and class, faction, when they last played, when it was shared, and their addon version.
- Remove characters you no longer play: a Remove button in a character's expanded row on the Me tab, and on a new character a prompt listing characters you haven't played for 30 days. Friends drop removed characters at the next sync (friends on 1.0.1 or later).
- Deaths record the killer's level when the killer was your target when you died (otherwise "?").

### Changed
- Clicking a character on the Me tab opens a tidy summary card: levels recorded, average, fastest and slowest level, then the last 10 levels, last 5 deaths (with your level and theirs) and last 5 notable loot, each newest first with column headers and a **Show all** / **Show less** button. Prefer everything in one column? Settings > Character details > **List**.
- A new **Leather** look in Settings: dark leather with parchment-colored text and gold, so class colors show at nearly full strength. Ledger (parchment) stays the default.
- Sort direction is shown with a small arrow instead of "v" and "^".
- With no friends' ledgers yet, the Friends tab says how many friends are online on this version of WoW.
- Release workflows run on Ubuntu 24.04.

## 1.0.0 - 2026-11-04

First full release. Verified in-game on WoW Forever, the main target: tracking, quest chains with Questie, notable loot, deaths with what killed you, and sharing between friends over Battle.net, including friends that Forever's friends list shows with no character. Retail is verified too, except whether it shows or hides what killed you.

### Fixed
- Friends tab: "1 character", not "1 characters".

## 0.2.3 - 2026-11-04 (pre-release)

### Fixed
- WoW Forever: some Battle.net friends who are playing Forever show in the game's friends list with no character and level 0 (a known Forever friends-list problem), and the game reports their game version as unknown. They were skipped as "another game version". They are now included, so sharing can reach them. Forever and retail data still never mix.

## 0.2.2 - 2026-11-04 (pre-release)

Sharing fixes found while testing with friends on WoW Forever. Everyone sharing should update: friends on 0.2.1 or older may not answer.

### Fixed
- One failed send could switch sharing off for the rest of the session, so messages sat "waiting" and Sync now did nothing. A failed send now affects only that message.
- WoW Forever: characters show their first and last name ("Tarahallow Soldecouple"), for you and for friends.
- The Friends tab no longer draws its empty-state text over "This week".

### Added
- `/fl friends`: what the game reports about each friend and whether the ledger will message them, or why not.
- The Friends tab refreshes itself while open and says what is holding messages back. Sync now says how many friends it greeted.
- `/fl comms` lists anything switched off, the last send error, send results and the online friends it would message.

## 0.2.1 - 2026-11-04 (pre-release)

Verified in-game on WoW Forever.

### Fixed
- WoW Forever: messages from friends and from yourself were ignored, because Forever names the sender "Name Realm" (a space, not a hyphen) and reports realms by an internal ID. Names are now read in any form and compared without spaces or capitals, so sharing works on Forever.
- Character friends are whispered by the exact name the game lists.

## 0.2.0 - 2026-11-04 (pre-release)

Phase 5. Tested on retail; WoW Forever testing still to come.

### Added
- Friends' quest chains: chains your friends are on that you haven't started, and where each begins. Chains are shared only when you share Quests.
- Notable loot: green or better items you take from your loot window, with quality and zone.
- What killed you: the killing blow from the game's death recap, or "hidden" where the game keeps it secret.
- Retail 12.1.7 is declared, so the addon stays current when retail patches.

### Fixed
- The "install Questie" hint showed even when Questie was loaded.
- Graph axes: gold labels no longer wrap (+6g, -2g), and time axes use round steps (30m, 1h, 1h 30m).

## 0.1.0 - 2026-11-04 (pre-release)

First public pre-release. Verified on retail (12.1.5); WoW Forever verification and the two-client sharing test are still to come (see docs/ROADMAP.md).

### Added
- Repository layout, MIT license, docs and tooling.
- Addon skeleton that loads on WoW Forever (`FellowshipLedger_Forever.toc`, interface 16001) and retail (`FellowshipLedger_Mainline.toc`, interface 120105), plus a fallback TOC that only reports an unsupported client.
- `/fl verify`: checks 190 APIs, events and values and shows a copyable report, also saved in `FellowshipLedgerDB.verify`.
- `/fl probe`: counts which candidate events fire, with a few argument samples.
- SavedVariables persistence probe in both saved variables.
- Schema version 1 and a migration function.
- `tools/sync.ps1` (robocopy mirror of the addon folder only), `tools/run_tests.ps1`, `tools/gen_verify_doc.py`.
- Pure-Lua unit tests and runtime smoke tests against a mock WoW API.
- Tracking: sessions, played and active time, per-level times (`1 -> 2: 10m 23s (total 14m 02s)`), XP, quests, gold by source, dungeons (entered/completed, bosses, deaths, party class and role), professions, deaths, new zones, reputation, kills (type, rare and elite), flight paths, achievements, party level-ups.
- Per-tracker Track and Share flags per character, all on by default.
- Per-character backup with a restore prompt, plus `/fl restore`, `/fl export`, `/fl test` and the `/fl debug` event log window.
- Active time now drops a whole idle stretch once 5 minutes pass without activity, so AFK time shows (D-024).
- Real zone discoveries ("Discovered: <area>"); reputation read by faction ID, so gains under collapsed headers count; follower companions are no longer counted as party level-ups; dungeon difficulty is taken from the boss events; quest money is matched by amount.
- `/fl export` adds P lines (per profession: rank, max, points logged), boss count and how a dungeon counted as completed, and the partial-level flag.
- Phase 3: sharing with friends who run the ledger:
  - Battle.net and character friends, flavor-separated, with friends-only messaging.
  - Per-tracker and per-character sharing, honoured on send.
  - The block list.
  - The send queue with a rate limit and retries, holding during combat and boss fights.
  - The Friends tab with real data, a This week summary and Sync now.
  - The compare overlay on Graphs.
  - Friend milestone notices.
  - The dungeon-name opt-in.
  - `/fl sync`, `/fl comms` and `/fl commtest`.
- Phase 2:
  - `/fl fake` preview data.
  - The Friends and Graphs tabs.
  - Totals and a quest-chains view on the Me tab.
  - The Settings tab.
  - Ledger and Plain skins, text size, scale and the colorblind palette.
  - Level-up and session-summary notices, plus `/fl summary`.
  - The welcome panel, the minimap button, the Options page and the addon compartment entry.
  - Questie quest-chain lookup.
- The ledger window (`/fl`) with Me, Friends, Graphs and Settings tabs. The Me tab has ranges, a sortable table and per-level times.
