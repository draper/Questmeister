# Shared behavior

Questmeister helps a WoW Forever character choose the next useful quest and get there. The in-game frames and the Twinmap panel both read the same quest list, ranking, trip, and travel times. This page is that shared core.

Addon version on this branch: **0.3.5.1**. Last tagged release: **0.3.5.0**.

## Status

| Item | State | Reason |
|---|---|---|
| Built-in quest data, roads, and flight paths | Built (0.3.0.0) | The addon ships its own tables. No other quest addon is required. |
| Eligibility: completed, level, faction, race, class, chains, PvP, elites, unavailable quests | Built (0.3.0.0) | Pick Up hides quests the character cannot take. |
| Item-started quests stay off Pick Up until the starter item is in the bags | Built (0.3.4.0, kept in 0.3.5.0) | A bag item such as Merrick's Bow should not send the player looking for a giver. |
| XP-per-minute ranking with travel, clustering, chain follow-ups, and guide favor | Built (0.3.0.0) | This is the Pick Up score both surfaces use. |
| Hunting goal `/qm goal xp` and `/qm goal rep` | Built as a saved setting (0.3.0.0) | The command stores the goal and the panel can name it. Ranking still uses XP per minute. See Known limits. |
| Zones and Global pickup lists | Built (0.3.3.0) | Global ranks the same eligible pickups from every zone. |
| Three lanes: Pick Up, Questing, Turn In | Built (0.3.0.0) | One loop: take, do, hand in. |
| Dungeons and Attunements groups | Built (0.3.1.0, Dungeons split across lanes in 0.3.2.0) | Those quests sit in the lane where the player acts on them. |
| Walking and road travel times, world-map route | Built (0.3.1.0, walking engine 0.3.5.0) | Travel minutes feed ranking and trip order. |
| Nearby turn-ins on Twinmap | Built (0.3.5.0 as a nearest-turn-in action, checkbox and reload in 0.3.5.1, commit `32f02b6`) | The checkbox routes the closest ready turn-in and survives `/reload`. |
| Per-character Twinmap choices, trip cleared on a real character change, kept across `/reload` | Built (0.3.5.1, commit `32f02b6`) | A new character should not inherit the last character's trip. |
| Realm name wait, and a click made before the realm name arrives | Built (0.3.5.1, commit `32f02b6`) | The character key is `Name-Realm`. A blank realm is not a key. |
| Guide me: pick several quests, press Guide me, follow them in proximity order, advance Next step as each one finishes | Planned | The owner asked for this flow. It is not in the code, the changelog, or the tests yet. |
| Reputation ranking that actually reorders Pick Up | Planned | `/qm goal rep` is documented as a ranking switch. The score function does not read the goal. |
| Automating movement, combat, loot, or key presses | Not possible | Questmeister is a guide. The player still walks, fights, and talks to NPCs. |
| Opening the world map for the player | Not possible | The game does not let an addon open that map. |

## Quest data and tiers

Questmeister carries a compiled quest table of **6094** quests. Each row holds level, required level, zone, giver, turn-in, objectives, XP, availability, faction, race, class, prerequisites, and a tag such as elite, PvP, dungeon, or raid. Spots are map coordinates. Live facts come from the character: quest log, completed quests, bags, position, and known flight paths.

The lists the player sees are filtered in layers:

1. **Already done or already in the log.** Completed quests leave Pick Up. Quests in the log move to Questing or Turn In.
2. **Cannot take.** Wrong level, faction, race, or class; missing prerequisite; exclusive choice already made; marked unavailable or from removed content.
3. **Hidden by default.** PvP quests. Elite quests, until `/qm elites on`. Dungeon and raid quests, until "Include dungeon and raid quests" is on.
4. **Item-started.** A quest that begins from a bag item stays off Pick Up until that item is held. After accept, Questing and Turn In work as usual.
5. **Suppressed.** Shift-click hide is per character. Rescan on Three Lanes puts them back.
6. **Gray and red.** Quests far below the character drop out of Pick Up. Quests a few levels above stay, with a lower score. Quests six or more levels above keep only a small share of their score.

Follow-up quests stay hidden until the earlier quest in the chain is done.

Attunements sit as their own group on Questing. Dungeons sit in the lane that matches progress: not picked up, in progress, or ready to turn in.

## Ranking

Pick Up ranks by **XP per minute**. Minutes are the work time of the objectives plus travel to the giver. Measured quest times replace the formula when the character has a history. Travel uses the walking engine when a time is cached, then same-map, world, or other-continent fallbacks.

The score then:

- drops a little when XP is only a level estimate;
- drops more for hard quests (three or more levels above);
- drops sharply for red quests;
- sends elites to the back when they are shown;
- lifts or lowers a quest that leveling guides favor.

The star on a list marks the top XP-per-minute pick.

A second, fuller optimizer can plan bundles of quests, count chain unlocks, and reorder the tracker. It is on by default and can be switched per character with `/qm engine on` or `/qm engine off`. The lists both surfaces show still come from the Zone Feed score above.

Turn-in value uses the same idea: travel to the finisher plus a short hand-in.

## Route optimizer and travel estimates

A click on a quest can start a route. With the route picker on (the default), Questmeister draws up to three candidate routes on the world map and starts the best one. The player can pick another. With the picker off, clicks join one merged trip.

Trip rules:

- Each selected quest is one stop: giver for a pickup, next objective for a quest in progress, finisher for a ready turn-in.
- The last quest clicked is the first stop. The rest chain after it, shortest travel first.
- Ready turn-ins whose NPCs stand close together become one stop.
- The trip, the selection, and the Turn In checkboxes last for the session. `/reload` clears them. Settings stay.

Travel uses Questmeister's road graph, walking grid, and flight paths. Routes follow roads where a zone has them, use known flights, and avoid cliff faces where the terrain has been read. The Stonetalon climb to Gerenzo Wrenchwhistle goes by the Cragpool Lake trail start first.

Where a road is missing, a route can be longer or odder than the path the player knows. During combat, or while a walk is still being computed, the map keeps the last drawn path or a simpler fallback.

## Lanes and scope

The three lanes are the same on both surfaces:

| Lane | What it lists |
|---|---|
| Pick Up | Quests the character can take, ranked. |
| Questing | Log quests that still have work. |
| Turn In | Log quests ready to hand in, grouped by the turn-in zone. |

**In the game**, Three Lanes shows all three columns. The **Zones** tab groups Pick Up by zone, current zone first. The **Global** tab replaces Pick Up with one "All quests" list, ranked, up to 40 rows. Questing and Turn In still show the full log, including Attunements and Dungeons.

**In Twinmap**, one lane shows at a time. **All zones** is the Global scope. With All zones off, Pick Up shows the current zone, up to 8 picks. With All zones on, Pick Up uses the same Global ranking, up to 40 picks, grouped back into zones, at most 12 pickup zones, plus up to 5 dungeon pickups.

While Three Lanes is open, the in-game zone tree can list every zone that has picks. The older single list still keeps a short other-zone cap.

## Nearby turn-ins

Nearby turn-ins is a Twinmap checkbox. It is always on the Questmeister panel, beside All zones.

When it is turned on, Questmeister remembers the current trip, finds the closest ready turn-in that has a location, prefers one on the current map, and starts that route. When it is turned off, the earlier trip comes back.

The choice is saved per character. After `/reload`, a saved Nearby turn-ins mode routes the nearby turn-in again. If the quest log is not ready on the first try, it tries again. If nothing ready is nearby, the checkbox stays on and the panel says **Nothing ready nearby**.

The in-game Turn In lane still groups ready quests by zone and travel time. The Nearby checkbox itself lives on the Twinmap panel.

## Per-character state

The character key is the player name and realm, `Name-Realm`.

| What | Kept across `/reload` | On a real character change |
|---|---|---|
| Settings, panel scale, elites, hunting goal, picker, Lodestar | Yes | Scale and most settings are shared on this computer. The optimizer engine choice is per character. |
| Suppressed quests | Yes, per character | The new character has its own hide list. |
| Twinmap lane, All zones, Nearby turn-ins | Yes, per character | The new character starts from its own saved choices, or from Turn In / this zone / Nearby off. |
| Twinmap "panel has been shown" flag | Yes, account-wide | The Twinmap layout belongs to the app, so this flag is not per character. |
| Trip, selection, guide step, Nearby session | No | Cleared. Next step and the Trip Guide rebuild from the character who is logged in. |
| Questmeister map pin | Cleared if Questmeister owned it | A leftover pin from the previous character is dropped. A pin the player set is left alone. |

`/reload` is the same character. Saved Twinmap choices come back. The trip does not. Nearby turn-ins can start a new nearby route from the saved checkbox.

A loading screen is not a character change. Twinmap stays ready across zoning.

If the player name is known and the realm name is still blank, Questmeister waits. It does not load or save the old account-wide Twinmap choices. A lane, All zones, or Nearby click made in that gap is kept. When the realm name arrives, that click is applied, and the saved choices the player did not touch stay as they were.

If Questmeister is turned off for a character, its files do not load, so it cannot replace what Twinmap last received. The panel says **Questmeister isn't running on** that name and **Enable it and type /reload**.

The first character to load after the per-character change copies any older account-wide Twinmap choices once. A later character starts from the defaults.

## Planned Guide me flow

This flow is planned. It is not in the addon today.

1. The player picks several quests. The request named shift-click; the picking gesture is an open decision, and Ctrl-click is proposed because shift-click already hides a quest in the game.
2. The player presses **Guide me**.
3. Those quests go into the guide in proximity order: the closest useful stop first, then the next nearest, and so on.
4. Each completed quest advances the guide. The finished quest leaves the head of the list, and **Next step** shows the new current stop.

Today, shift-click on a quest row hides the quest, or links it in chat if a chat box is open. A plain click routes one quest. The trip can hold several selected quests, ordered from the last click. There is no Guide me button, and shift-click does not build a multi-quest guide.

The v7 design is a proposal, pending Ed's approval. Its open decisions are listed in [Twinmap UI](twinmap-ui.md#design-v7-multi-select--guide-me-ed-dec-27-312-pm-call): where picking happens until Twinmap supports row clicks, which gesture picks, whether the pick markers show in all three lanes, and the upstream Twinmap asks.

## Known limits

- `/qm goal rep` saves a reputation goal and the feed can print it. Pick Up ranking still uses XP per minute.
- Trips do not survive `/reload`. After a reload, turning Nearby turn-ins off restores the trip that was selected when the saved mode came back, not a trip from before the reload.
- Road and terrain coverage is still uneven. Travel minutes and drawn paths are only as good as that data.
- The Zone Feed catalog builds over a few seconds after login. Until then Pick Up can say it is still reading the quest list.
- Combat freezes new ranking work and new walk searches. Cached lists stay up.
- An addon cannot start an NPC conversation. Auto turn-in runs only after the player opens the dialog, and a reward choice waits for the player.
- Guide me is planned and has no in-game or Twinmap control yet.

## Change log

### Dec 27 2026

- Wrote this shared spec from the 0.3.5.1 review build (commit `32f02b6`) and the design sources added the same day (commit `fda4aa2`).
- Recorded Nearby turn-ins reload, character-switch clearing, realm-name wait, and clicks made before the realm name arrives.
- Recorded Guide me as planned: shift-click several quests, Guide me, proximity order, each finish advances Next step.

### Dec 26 2026

- 0.3.5.0 shipped the walking engine, live travel times, Twinmap Nearby / nearest turn-in routing, item-started Pick Up hide, and the Gerenzo trail-start route.
- Twinmap Settings titles for the guide and pin lists were shortened.

### Dec 25 2026

- 0.3.4.0 kept item-started quests off Pick Up until the starter item is held.

### Dec 22 2026

- 0.3.3.0 added the Global pickup ranking, using the same eligibility and score as Zones.

### Dec 21 2026

- 0.3.1.0 moved routing onto the world road and terrain graph, added smart zone-clear verdicts, and added the Dungeons group.
- 0.3.2.0 split Dungeons across Pick Up, Questing, and Turn In.

### Dec 20 2026

- 0.3.0.0 shipped the built-in quest data, Three Lanes, XP-per-minute ranking, trip routing, suppress and Rescan, and the hunting-goal commands.
