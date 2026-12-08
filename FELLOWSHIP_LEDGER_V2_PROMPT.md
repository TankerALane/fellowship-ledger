# Fellowship Ledger 2.0.0: review, then build group events

You are working in `D:\Claude Code\fellowship_ledger` on Fellowship Ledger, my WoW addon (Decoupled Lane Studio). The current release is 1.14.9. This update is big enough to be **2.0.0**.

Follow every working rule in `CLAUDE.md`. Do not guess APIs: put them in `VerifyChecks.lua`, use `ns.Compat`, and keep "tested by unit tests" separate from "needs in-game testing by Austin". Keep pure modules pure. Every string goes through `ns.L`. Use no libraries and no chat or combat-log reading. Forever and retail never mix. Record each decision in `docs/DECISIONS.md`, continuing from the last D-number. Commit at the end of each step.

---

## Step 0: Review everything first, then stop

Before changing any code, read the whole repo:

- `CLAUDE.md`, `CLAUDE_CODE_PROMPT.md`, `README.md` and `CHANGELOG.md`
- everything in `docs/`, including DECISIONS, ARCHITECTURE, PROTOCOL, ROADMAP, REVIEW, TESTING, RELEASING and CURSEFORGE
- every file under `FellowshipLedger/`, `tests/`, `tools/` and `scripts/`

Then write `docs/REVIEW-2.0.md` with:

1. **What works well** and should stay as it is.
2. **What you would change**: structure, file size, duplicated logic, UI that feels crowded, protocol or performance concerns, and tests that are missing or weak.
3. **What you would remove or simplify**: features or settings that add complexity for little value, dead code, and debug commands that could be merged. Give a reason for each.
4. **Your view of the plan below**: what will work, what worries you, and anything you'd do differently. Pay particular attention to sending events by relay to offline friends, and to the message budget.
5. **A proposed order of work** for the 2.0.0 steps, with rough sizes.

**Stop after this step and wait for my answers.** Don't start Step 1 until I reply.

---

## Step 1: Fix the stale information

- **README:** the status line still says 1.7.0. Bring it up to date with the current features, and update it again for 2.0.0 at release time.
- **`docs/ROADMAP.md`:** 1.10.0 is still marked "not released", and the in-game checks are unticked (m:invite, m:bests, m:goals, m:leaderboard, m:dungeonlevels, m:goalstracker, m:dungeontimer). Add every release from 1.10 to 1.14.9. Ask me which of those in-game checks I've already done, and don't tick anything I haven't confirmed. Add a 2.0.0 section.
- **CurseForge:** the page at `curseforge.com/wow/addons/fellowship-ledger` still shows the old description ("early pre-release (0.x)... tested on retail, and WoW Forever testing is underway"). The page at `curseforge.com/projects/1784128` shows the newer one. Find out why: did the description update through the API fail, or is there a second description field? Fix `docs/CURSEFORGE.md` and `scripts/curseforge_html.py` if needed. Then tell me exactly what to paste or click. Don't publish anything without asking me first.
- Check the rest of the repo for other text that is out of date: TOC notes, the About tab and the welcome panel.

---

## Step 2: Make dungeon runs reliable

`Trackers/Dungeons.lua` is the largest file, at about 1,100 lines. Releases 1.14.7 to 1.14.9 were all fixes for runs being split or misnamed (deaths and running back, relogs, Scarlet Monastery wings). Group events will use these runs, so fix this first.

- **Split it into smaller pieces** with clear names: run start and end, wing and door detection, boss kills, merging split runs, and group make-up. Move as much as possible into pure modules that unit tests can cover.
- **Replace the special cases with one clear model.** At the moment there are four separate passes that join split runs, plus several grace windows. Put the run state machine in `docs/ARCHITECTURE.md`.
- **Turn the split cases from D-151 and D-152 into tests:** death and running back, a relog inside the dungeon, wing doors, a reset, and a leader whose name shows as "Unknown". Add a test for each `splitBy` reason.
- **Leave saved data alone:** runs already saved must keep loading exactly as before.

---

## Step 3: Rested XP

- Read rested XP for each character the same way `UI/GoalsWindow.lua` already does (`GetXPExhaustion` through `ns.Compat`). Save it at logout and during play, together with the time it was read and whether the character was resting.
- Show it on the Me and Friends lists and on each character's page, as bubbles (out of 20), or as a % of the level. While a character is offline, estimate its rested XP from where it logged out: 5% of a level per 8 hours when resting, a quarter of that when not, capped at 150% of a level. Check these rates for Forever, and mark the figure as an estimate.
- Share it with friends as a new optional field. A friend on an older version simply shows no rested XP.
- **Notices, each with its own switch in Settings > Notices:**
  - "Brannoc is fully rested"
  - "Rested XP is about to run out", shown when under 1 bubble is left while you're playing

---

## Step 4: Friends on this quest

- In the quest log, and in the quest tooltip where it can be added safely, add a line such as "Also on this: Hamlet (Grimwald), Ann". Use the quest logs friends already share (D-087).
- Right-click a name to whisper or invite, using the same code as the Friends tab (`C_PartyInfo.InviteUnit` / `InviteUnit`, D-108).
- Only show friends on the same flavor and faction, and on the same play type on Forever (see Step 5).
- Add a Settings switch for it.

---

## Step 5: Group events (the main 2.0.0 feature)

You can post an event, and friends who run the ledger sign up for a role. After the event, the creator confirms who came, and the event is kept as a shared history.

### Kinds of event
- **Dungeon:** you pick it from the addon's own dungeon list, and its level range comes from `DungeonLevels.lua`.
- **Quest or leveling session:** you pick a quest, or several quests, or a zone. The default range is the quest level **−3 to +4**, taken from the quest log or from Questie when it's installed.
- **Free text:** a title, an optional note, and an optional level range.
- The creator can change any default range.

### Who sees an event
- **All ledger friends:** Battle.net friends and character friends, on the same flavor (Forever or retail).
- **Faction:** every event has a **faction badge** (Horde or Alliance) taken from the posting character.
  - Friends whose characters are all the other faction still see the event. It's greyed out and marked "Horde only".
  - A filter at the top switches between **My factions** (the default) and **All**.
- **Forever play types:** Forever has no realms. It has play types (Normal, PvP, RP, RP-PvP), and characters on different play types can't trade.
  - Check in game whether characters on different play types can group. If they can't, events carry the play type and follow the same rule as faction. If they can, faction is the only limit.
  - On retail, check what cross-realm grouping allows and choose the matching rule.
  - Record what you found as a decision.
- **Blocked players** never see your events, and you never see theirs.
- **Pausing sharing** also stops events from going out.

### Spreading events to friends
- New protocol message types: event, sign-up, update or cancel, and confirmation. Document them in `docs/PROTOCOL.md`.
- Send events and sign-ups to online friends right away.
- Use the existing relay and catch-up (D-124, D-128) so friends who were offline get events when they log in.
- Each record carries the creator's ID and a version number. The newest version wins. Only the creator can edit or cancel an event.
- Respect the send queue's rate limits. Never send in combat.
- Friends on 1.x ignore the new message types without errors. Add a test for that.

### Posting an event
- Choose the kind, then the dungeon, quest or title, then the date and time.
- **Times:** store them as one absolute time and show them in each viewer's local time. Note that the server and computer clocks can differ; use the addon's existing clock handling.
- **Role slots:** the default is 1 tank, 1 healer and 3 DPS for a dungeon; any role for the others. The slots are a guide, not a lock. The creator can still fill the group however they like.
- **Level rule switch:** **Anyone welcome** (the default) or **At level only**, which is for XP runs or Leaderboard attempts.

### Signing up
- **Any character:** you can sign up with **any character you've played with Fellowship Ledger**, not just the one you're on. A notice that pops up on an alt still lets you sign up your main.
- **The character list** puts characters that fit first: faction, play type and level range. Characters that don't fit are greyed out with the reason, such as "Alliance" or "level 18, needs 24+".
- **Characters a few levels over the range:** up to **4 levels over** shows **green** with "Can join, a few levels over", and the character can sign up. The creator sees "+3" on their name. Explain somewhere in the UI that a higher-level member takes a bigger share of group XP. When the event is set to **At level only**, over-level characters can't sign up.
- **No character fits:** the addon suggests a way to get there, based on the character's usual pace (the data session goals already use). For example: "Brannoc is 22, needs 24: about 2h 40m at your usual pace, and the event is in 4 days." Add an **Add to session goals** button. If no character is close, say so plainly: "None of your Horde characters are near 24–32."
- **Answering:** a sign-up is a role plus a character. You can change it or withdraw.

### Reminders and the start pop-up
- **Notices**, each with its own switch:
  - a new event from a friend
  - a sign-up to your event
  - a reminder **15 minutes before** an event you joined or created
  - a "group is full" banner when every slot is filled
- **At the start time, the creator gets a pop-up** grouped by role, showing each person's character, class and level:
  - **Online friends on the signed-up character:** an **Invite** button, plus **Invite all**. Use the same invite code as the Friends tab. If Forever blocks the call, the button copies `/invite Name` and tells you how to paste it. Add this to VerifyChecks.
  - **Friends online on a different character:** for example "On Grimwald, signed up as Thorn", with a **Whisper** button. One click sends a ready-made message as a Battle.net whisper, or a normal whisper to a character friend:
    > Hey! The Deadmines run is starting. You signed up as Thorn (DPS). Can you swap over? 🙂

    The message fills in the event name, the character and the role. It's sent **only on click**, once per friend per event, and then the button shows "Sent ✓". I can edit the wording in Settings.
  - **Offline friends:** greyed out, with a silly line chosen from a few, such as "Offline. Time to reach out IRL. 📱", "Not in game. Try a carrier pigeon.", or "Offline. Go knock on their door."

### Confirming and history
- **After the start time,** the creator is asked "Did this happen?" with three choices: **Happened**, **Didn't happen**, or **Later**. Ask again at the next login until the creator answers, for up to a few days.
- **Happened** opens a checklist of everyone who signed up. The creator ticks who came and can add friends who joined late.
  - **Dungeon events:** fill the checklist from the group the ledger recorded for a run of that dungeon near that time, and link the event to that run.
- **The confirmed record goes to everyone who attended,** the same way as other data, relay included, so it appears in each attendee's ledger as well.
- **New Events tab with Upcoming and Past views:**
  - **Past:** the date, what it was, who came on which character and role, and for dungeons the clear time and a link to the run. You can filter by friend.
  - **How long it's kept:** forever, like personal bests. Events that are never confirmed, or are marked "didn't happen", are cleared after a few days.

### Where it goes in the UI
- Add a main **Events** tab. Fit it into the window's existing looks (Plain, Ledger and Leather), its text size and scale, and the colorblind palette. Every state must be readable without relying on color: green "can join" also needs text or an icon.
- Show upcoming events on a friend's character page and in the **This week** panel.
- Add `/fl event` (and `/fl events`) to open the tab, and include them in `/fl help`.
- Extend `/fl fake` with made-up events and history so every view can be previewed and screenshotted (`/fl shots`).

---

## Step 6: 2.0.0 release work

- **Version and data:** bump every TOC and the release metadata to **2.0.0**. Add a saved-data migration in `Core/Migrations.lua` with a test that loads saved data from 1.14.9.
- **Friends on older versions:** a friend still on 1.x keeps working for everything they already had. Point the update notice at 2.0.0 and mention events.
- **Changelog:** write a 2.0.0 entry in the existing plain-language style, with a short "What's new" for players at the top.
- **README, CurseForge text and screenshots:** update the README and `docs/CURSEFORGE.md`, and add screenshots of Events (with fake data) through `tools/crop_shots.py`.
- **ROADMAP:** add a 2.0.0 section with an in-game checklist for me, following the existing format (m:rested, m:questfriends, m:events-post, m:events-relay, m:events-invite, m:events-whisper, m:events-confirm, plus the play-type grouping check).
- **Before publishing:** ask me before tagging, pushing, or uploading to CurseForge.

---

## Out of scope

- **Recipes and crafting:** they belong in Tradebook, not here.
- **Blizzard Web API data**, of any kind.
- **Guild sharing:** it stays parked.
- **Level goals with deadlines:** session goals already cover this.
- **Marking levels gained in one big quest turn-in.**

## Background: what similar addons do (Dec 2026)

- **Questing Together (Forever):** a dungeon page showing which friends are ready or still need quests, and a "Waiting" ready check for a dungeon with a minimum level.
- **Together:** friends on the same quest, and run scheduling with role sign-ups.
- **XPLedger:** a rested XP alert.

Use these for ideas only, and keep Fellowship Ledger's own look and its privacy rules.
