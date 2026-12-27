# In-game UI

This page is Questmeister's own WoW interface: the frames the game draws, the world-map route, slash commands, and settings. Twinmap's desktop panel is a separate surface and is described in [Twinmap UI](twinmap-ui.md). Shared ranking, lanes, and trips are in [Shared behavior](shared-behavior.md).

The description follows the code on this branch, addon version **0.3.5.1**.

## Status

| Item | State | Reason |
|---|---|---|
| Three Lanes panel with Zones and Global tabs | Built (0.3.0.0, Global tab 0.3.3.0) | This is the main quest list in the game. |
| Lodestar under the minimap, neon Q toggle, optional hotkey | Built (0.3.0.0) | Lodestar stays up. Three Lanes starts hidden at login. |
| Click to route, right-click details, shift-click hide, Rescan | Built (0.3.0.0) | These are the row actions on the in-game lists. |
| Route picker, dotted path, live arrow, minimap route | Built (0.3.0.0) | A quest click can offer routes, then guide the chosen one. |
| World-map route in `#56B4FF`, teardrop and numbered pins | Built (0.3.1.0, pin size 0.3.4.0, walking path 0.3.5.0) | The active pickup step uses that blue. Other lanes have their own colors. |
| Shift-click the open world map to route to a spot | Built (0.3.0.0) | Same routing path as `/qm nav <x> <y>`. |
| Zone clear review, Dungeons groups, Turn In footer | Built (0.3.1.0, Dungeons layout 0.3.2.0) | Questing can review a zone before abandoning. Turn In shows XP toward the next level. |
| Options panel and `/questmeister` / `/qm` / `/qmt` | Built (0.3.0.0, `/qm twinmap` in 0.3.5.1) | Settings live in the game options and in slash commands. |
| Walking path drawn from cached road geometry | Built (0.3.5.0) | The world map and minimap follow walkable ground when the path is ready. |
| About screen | Not possible in current releases | 0.3.0.0 left it out, and later releases did not add it. |
| Guide me multi-select on the in-game rows | Proposal, pending Ed's approval | See Shared behavior and the v7 design in Twinmap UI. Shift-click today hides a quest or links it in chat. |
| Addon walking the character along the route | Not possible | The route is dots and a bar. The player moves. |
| Opening the world map from the addon | Not possible | The game keeps that action with the player. |

## Three Lanes

The main frame is titled **Questmeister**. It has three columns, left to right: **Pick Up**, **Questing**, **Turn In**. Two tabs sit under the title: **Zones** and **Global**.

- **Zones.** Pick Up is a zone tree. The current zone opens first and is marked as current. Other zones start closed, with a count.
- **Global.** Pick Up becomes one **All quests** list, ranked, up to 40 rows. The header does not pretend to be the current zone.
- Questing and Turn In keep the full log on both tabs, with Attunements and Dungeons groups when they have rows.

Click a zone header to open or close it. Questing opens the zone of the suggested quest first. Distant Turn In zones with more than a few rows start closed.

The footer hint says: click a zone header to open or close it; Pick Up opens the current zone first; click a quest to route there; right-click for details; shift-click a Questing or Pick Up quest to hide it.

**Rescan** puts every suppressed quest back. When some are hidden, the button shows the count. **Show Elite Quests** is a pill on the panel and matches `/qm elites`.

The top pick in a list is starred. Elite rows carry a mark. The panel can be dragged by its header. That position lasts for the session.

Three Lanes always starts hidden at login. Lodestar is the always-on control.

## Lodestar, Q button, and hotkey

**Lodestar** sits under the minimap. It is on by default. It shows the current hero step and a few next rows, each with a lane color and a distance. A row click routes. Right-click opens details. Shift-click hides, except on Turn In.

The neon **Q** button next to Lodestar shows or hides Three Lanes. The same toggle is `/qmt`, `/qm toggle`, and the key named **Toggle Quests (Three Lanes)** under the Questmeister category. No key is set by default. A new key file needs a full game restart the first time.

The thin **route bar** is off by default and stays hidden while Lodestar is on. It shows the guided step, distance, and a dotted progress track. Closing the bar leaves the route running. `/qm nav stop` ends the route.

## Row actions

| Action | Result |
|---|---|
| Left click a quest | With the picker on, candidate routes appear and the best starts. With the picker off, the quest joins the merged trip. |
| Right click a quest | A details card with the full quest text. |
| Shift-click, chat box closed | Suppress menu on Pick Up and Questing. The quest leaves those lists for this character. |
| Shift-click, chat box open | The quest is linked in chat. |
| Click a zone or group header | Open or close that group. |

A next-step popup can appear beside the clicked row or map pin. It is on by default.

## World map route

The guided path is a chain of dots on the world map and the minimap. Pickup and the active step use **`#56B4FF`**. Questing uses a violet. Turn In uses a green. Dungeons headers in Pick Up use the same pickup blue.

The current stop is a teardrop pin. Later stops are numbered circles. Those pins keep their intended size when the map is zoomed, maximized, or switched.

Before a route is chosen, the picker can draw straight preview lines and numbered circles. After the choice, the guided path follows roads and walkable ground when that geometry is ready. In combat, or while the walk is still computing, the last path or a simpler fallback stays on the map.

The minimap shows the same route as dots, a destination diamond, and an edge marker. Panel scale does not change the minimap route.

With the world map open, **Shift + left click** on a spot routes there. `/qm nav mapclick off` turns that off.

While Twinmap is guiding, Questmeister leaves the game map pin off the current step so Twinmap can keep its own guide line. Questmeister's own dots and pins in the game are unchanged. That rule is described with the Twinmap bridge.

## Other in-game frames

**Turn In footer.** XP bar, Best set, checkboxes, and a Next level line. Auto-pick follows the best set until the player edits the checks.

**Zone clear.** Each Questing zone header has **Clear…**. The review panel shows Keep, Your call, or Drop. Nothing is abandoned until the player confirms, one quest per click. The review is blocked in combat.

**Dungeons.** A Dungeons group in each lane, plus a notice when the character reaches a dungeon level.

**Minimap button.** Left-click opens Three Lanes. Right-click opens options. It can be hidden.

**Older lists.** `/qm quests old` opens the old single list. `/qm picks` or `/qm list` opens the pick list. `/qm quest N` selects a pick-list row and routes to its giver.

**Live arrow.** A small arrow follows the guided route. It is on by default.

## Slash commands

`/questmeister` and `/qm` are the same command. Alone, they list the commands. `/qmt` toggles Three Lanes.

Player commands:

| Command | What it does |
|---|---|
| `quests`, `toggle`, `/qmt` | Open or hide Three Lanes. |
| `elites on` / `off` | Show or hide elite quests. |
| `goal xp` / `goal rep <faction>` | Save the hunting goal. |
| `scale <0.5 to 1.5>` / `scale reset` | Size of Questmeister's panels. |
| `picker on` / `off` / `routes <1-5>` / `clear` | Route picker. |
| `nav mapclick on` / `off` | World-map shift-click routing. |
| `nav <x> <y>` or `route <x> <y>` | Route to coordinates in the current zone. |
| `nav stop` / `replan` / `roads` / `flights` / `arrow` / `minimap` / `popup` | Guide controls. |
| `lodestar on` / `off` | Lodestar panel. |
| `routebar on` / `off` | Thin route bar. |
| `minimap on` / `off` | Minimap button. |
| `trip`, `trip clear`, `trip reroute` | Trip readout and reset. |
| `options` / `settings` | Options panel. |
| `feed`, `feed why <questID>`, `feed status` | Zone Feed print and explain. |
| `engine on` / `off`, `plan`, `audit` | Fuller optimizer. |
| `twinmap` | Twinmap bridge state. See Twinmap UI. |
| `version` / `status` | Version and picker state. |

There are also older or diagnostic commands: `quests old`, `quests print`, `picks`, `quest N`, `strip`, `times`, `verbose`, `walkcheck`, `navdebug`, `mapdebug`, `navrec`, `navmark`, `npcs`.

## Settings

Settings are saved in `QUESTMEISTER_DB`. The options panel is under the game's addon options, or `/qm options`. Minimap right-click opens the same panel.

The panel shows the version and this note: quest ranking, Three Lanes, and the route picker; the ranking baseline is always on; `/questmeister feed why <questID>` explains a score.

Checkboxes and fields include:

- Include dungeon and raid quests (off by default).
- Click quests to build one trip.
- Route to a new quest's objective.
- New quest goes first.
- Auto turn-in after talking to the NPC.
- Show the trip readout.
- Log re-check interval, and turn-in group radius.
- Auto-pick the best set, and target two levels.
- Show elite quests.
- Show the minimap button.
- Three Lanes glass fill.
- Lodestar, and how many Lodestar rows.
- Route picker on, and how many routes to draw.
- Native guiding, live arrow, minimap route, flights, popup, route pulse.

Panel scale is saved on this computer, from 0.5 to 1.5. It sizes Lodestar, Three Lanes, the old lists, the route bar, the details card, and the live arrow. It does not size the world-map layer or the minimap route.

## Design: Guide me picking in the game (v7 proposal)

**Status: proposal, pending Ed's approval.** The full v7 design is in [Twinmap UI](twinmap-ui.md#design-v7-multi-select--guide-me-ed-dec-27-312-pm-call).

- Twinmap 1.14 does not send a click on a quest row in its panel back to the addon, with or without a modifier key. Until Twinmap supports row clicks, picking for Guide me may happen in the in-game quest list (Three Lanes and Lodestar).
- Which gesture picks is an open decision. Ctrl-click is proposed, because Shift-click already hides a quest in the game (or links it in chat when a chat box is open).
- Whether the pick boxes (the `[ ]` / `[x]` markers) show in all three lanes is an open decision.
- The in-game world-map route already uses `#56B4FF`. In Twinmap, blue for Next step, the current Guide stop, and the route is the design target and needs an upstream Twinmap change; the shipping fallback there is the accent tone (gold).

## Known limits

- Questmeister never walks, fights, loots, or sends keystrokes.
- It does not open the world map.
- Route data is still rough in some zones. Missing roads make longer or odder paths.
- Cliff avoidance works where the terrain has been read.
- The suppress menu does not open in combat. Rescan is the undo.
- Global Pick Up shows at most 40 rows.
- Picker preview lines are straight until the guide plans the real path.
- Three Lanes position is not saved across `/reload`.
- The About screen is not in the current releases.
- A first install, or a release that adds files or textures, needs a full game restart. 0.3.5.1 adds no new files, so `/reload` is enough after that update.
- `/qm twinmap` is an in-game command, but the Twinmap panel itself is not an in-game frame.

## Change log

### Dec 27 2026

- Added the Guide me picking design note for the v7 proposal, pending Ed's approval, with the open decisions on where picking happens and which gesture picks.
- Wrote this in-game spec from the 0.3.5.1 code on the Twinmap review branch.
- Recorded `/qm twinmap` as the in-game diagnostic for the bridge.
- Recorded that 0.3.5.1 leaves the game map pin off the current step while Twinmap is guiding, and leaves Questmeister's own route drawing in place.

### Dec 26 2026

- 0.3.5.0 added the walking path on the world map and minimap, the addon list icon, and a full-restart install note for the new files.
- Twinmap integration arrived in the same release; the in-game frames stayed.

### Dec 25 2026

- 0.3.4.0 kept world-map pins at their intended size while the map zooms, maximizes, or switches.

### Dec 22 2026

- 0.3.3.0 renamed the second Three Lanes tab to Global and ranked pickups from every zone.

### Dec 21 2026

- 0.3.1.0 added world-yard routes, teardrop and numbered pins, zone clear, and the Dungeons group.
- 0.3.2.0 placed Dungeons in all three columns.

### Dec 20 2026

- 0.3.0.0 shipped Three Lanes, Lodestar, the route picker, slash commands, scale, the hotkey category, shift-click map routing, details, suppress, and Rescan. The About screen was left out.
