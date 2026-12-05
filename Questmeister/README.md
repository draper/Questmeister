# Questmeister

Quest optimizer for WoW Forever (official Blizzard, build 1.60.1, Interface 16001), shown in game as **Questmeister**. Split out of Grokbot Connect 0.6.10 on Dec 4 2026: the Zone Feed ranking (XP per minute, travel distance and zone proximity, route clustering with quest density, trip value), the Three Lanes panel (Pick Up, Questing, Turn In), the turn-in strip, navigation, the world map and minimap buttons, and the new route picker. Grokbot Connect keeps only telemetry.

Standalone addon, not a Questie plugin. Questie is read-only. Picked routes are planned and guided by Questmeister itself (own road graph, A*, dotted path on the world map, docked route bar); Shortest Path Forever (SPF) is optional: picks go to it only with `navOwn` off and its integration on, and the merged trip still uses it (`API.NavigateRoute`). No AceGUI, no bundled libraries, no keystroke injection. Not published anywhere yet.

## Work after 0.2.1 (Dec 5 2026, toc still 0.2.1)

Not tested in game yet. Syntax check and stubbed load test (including an A* and arrival test) on the box only.

- **Own navigation, phase 1** (`RoadData.lua`, `Guide.lua`, see SPEC "Questmeister's own navigation"): a pick starts Questmeister's guide. It plans each leg with A* over our own road graph for the capital, Elwynn, Westfall, Redridge and Duskwood (seeded from public Questie spawn coordinates; Redridge and Duskwood rough), draws the path as dots, and guides stop by stop in the docked bar (distance left, compass, Roads or Direct, progress). It updates when you start or stop moving, change zone, open the map, on quest events, when you click the bar, or with `/questmeister nav refresh`. No OnUpdate and no timer. It steps on at each road point, arrives at each stop, re-plans when you stray, and ends on arrival, pickup, objectives done (or moves on to the turn-in), turn-in, Clear or a new click. Off the graph it guides straight and says so. No flight paths, boats, zeppelins or minimap yet.
- `/questmeister nav [status | refresh | replan | stop | on | off | arrow on | arrow off | reload]`, `/questmeister navrec [on | off | clear]`, `/questmeister navmark [label]` (record road points for `tools/navgraph.py`).
- Settings (options page, Route picker): `navOwn` (default on: Questmeister guides picks; off: picks go to SPF when its integration is on) and `navLiveArrow` / `navDotPulse` (both default off: the live arrow under the bar, and a pulse along the picked dots; each uses a timer while a route is guided, waiting on Ed's ruling).
- **Dots-only look** (Ed approved Robin's Dec 5 mockup): routes are spaced dots only, no line, re-sampled in screen pixels on every redraw. Picked dots start 16 px ahead of the player and end 10 px before the diamond; target spacing 14 px (min 10), capped at about 60 with wider spacing on long routes; a dot sits on every path corner with 0.75x gaps on either side, merged if closer than 6 px. Picked dots grow from 4 to 7 px; fill opacity fades from 35% to 100% over the first quarter, with a 1 px dark ring (#0B0F14 at 85%) and the slot color fill. Previews are 3 px hollow rings with a faint 40% dark casing, 20 px spacing, 50% opacity, no growth or fade; on a pick the others are hidden (no fade timer). A three-dot glyph (small, medium, large, in the route color) sits to the left of the route number on the docked bar and on chooser rows. Each stop gets a tiny diamond pin with its number in an offset tag on a short leader, on an opaque backing, above Questie's icons (frame level 2100 or more). Route colors by slot: cyan, white, green, violet, pink. A flat route bar (`NavBar.lua`) docks top center 32 px down; its X hides it without stopping the route. `/run Questmeister.Picker.Lines()` counts Questmeister's dots and pins (it never draws a solid line). An optional pulse (one brighter, slightly larger dot that steps every 0.14 s) is off by default and uses a timer, same rules as the live arrow; `/questmeister nav pulse on` turns it on.
- Strip text trimmed: a single route has no filler label ("1 ~1.2 min straight-line, N"); the note line only speaks when something is missing.
- Pick Up "Same area" bars are segmented: one 19 px segment per 21 px row, 2 px apart, same colors, grouping and titles.

## Version 0.2.1 (Dec 4 2026): picker box, route control, previews over OpenMap, Pick Up area bands

Not tested in game yet. Syntax check and stubbed logic tests only on the box.

- The yellow route chooser box is gone for good (Ed, about 8:58 PM). A quest click lists its numbered routes in a compact strip at the bottom of the main Questmeister panel, under Pick Up and Questing (those lanes shrink while it shows): a route-colored number badge, the label, straight-line minutes and bearing. Clicking a row picks that route; the numbered map pins still work too. The strip's small X clears the routes and cancels Questmeister's Shortest Path route. All strip text is one line cut short inside the strip, with the full note in its tooltip. Hiding never wipes the routes, nothing is in UISpecialFrames, and opening the world map redraws the previews.
- Shortest Path routes are cancelled only on purpose: a new quest click, a pick right before its send, the Clear buttons, `/questmeister trip clear`, or the merged trip that sent the route emptying. Map events and the box hiding never cancel. A route sent by the picker is never cancelled by the trip logic.
- Every click on a numbered row or map pin prints exactly one chat line (sent, refused, not sent, or ignored with the reason). The pick is only recorded after Shortest Path Forever accepts it, and a Lua error inside a pick is printed instead of failing silently. `/run Questmeister.Picker.Pick(1)` picks route 1 for testing.
- The preview layer sits above OpenMap's stitched art (OpenMapAPI.ArtTopLevel, checked on every draw). On the stitched map, preview points up to one zone width past the shown map are placed with OpenMapAPI.CanvasFromWorldPos instead of being dropped.
- Pick Up groups quests whose givers stand relatively close (Robin's Option A): a dim "Same area" sub-header and a thin colored bar on the left of the group's rows, with the rest under "Scattered".

## Version 0.2.0 (Dec 4 2026): stale-route and preview fixes

Not tested in game yet. Syntax and stubbed load test only on the box.

- Clicking a quest now clears the previous click first (`PK.ClearAll`): picker previews, pins and box, the merged trip, and the Shortest Path Forever route owned by Questmeister (also the old owner name Grokbot Connect). `NAV.Clear` calls SPF `API.Cancel` directly.
- Picking a route always cancels the old SPF route before sending the new one. An emptied trip cancels its route.
- Questmeister never opens, toggles or switches the world map. Open the map yourself to see the previews.
- Preview lines retry (C_Timer.After, bounded) until the map layer has a size, and redraw on map show, map change and size change. The picker box reports "Drew N of M" from real counts.

## Version 0.1.0 (Dec 4 2026): first build after the split, with the route picker

Not tested in game yet. Built and checked on the box only (syntax, TOC files, cross-addon globals, stubbed load test).

- Everything that moved behaves as it did in Grokbot Connect 0.6.10, except the renames below and the route picker, which is on by default.
- Route picker (Ed's picker model): see "Route picker" below.
- Includes the Grokbot Connect 0.6.11 layout (Ed, Dec 4 2026) in `Lanes.lua`: Questing cards 26 px (step 28), Turn In rows 24 px (step 26). Ranking code is unchanged. SPEC.md carries known bug 4 (Pick Up ranking ignores travel distance), documented only.

## Install

Copy the `Questmeister` folder to `World of Warcraft\_forever_\Interface\AddOns\Questmeister`. The key-assignment XML is new, so a full client restart is needed the first time (`/reload` is not enough). Grokbot Connect is optional; install 0.7.0-dev of it at the same time so the quest commands are not doubled (0.6.10 still contains the old optimizer).

## Files (load order, from `Questmeister.toc`)

| File | What |
| --- | --- |
| `Core.lua` | Version, `QUESTMEISTER_DB`, defaults, shared helpers, key-assignment labels, read-only Grokbot Connect view, one-time settings copy |
| `Routing.lua` | SPF bridge: `Questmeister.RouteTo` |
| `SeenData.lua` | ForeverDB 0.80.0 player-seen quest spots (data) |
| `TurnIns.lua` | Turn-in and objective stop lookups |
| `PickList.lua` | Lakeshire pick list (`/questmeister picks`) and elite/gear helpers |
| `QuestLog.lua` | Zone grouping helpers for the live quest log |
| `ZoneFeed.lua` | Questie adapter (`QuestieFeedAdapter`, the only Questie reader), ranking, trip value, explain |
| `Panel.lua` | 0.5.0 single quest list, `Questmeister.ShowQuestLog`, repaint on quest events |
| `QuestTimes.lua` | Learned quest times (feed XP per minute) |
| `Lanes.lua` | Three Lanes panel |
| `Navigation.lua` | Merged trip, turn-in strip, auto turn-in |
| `Buttons.lua` | Options column, minimap button, world map button, navigation events |
| `Picker.lua` | Route picker (new) |
| `NavBar.lua` | Docked route bar (direction B) |
| `RoadData.lua` | Our own road graph seed (public coordinates; see SPEC) |
| `Guide.lua` | Own navigation: A*, stop-by-stop guide, recorder, optional live arrow |
| `Slash.lua` | Options page, `/questmeister`, start-up and settings copy |
| `B*.xml` (key-assignment file) | Key-assignment entry, category tab "Questmeister" (auto-loaded, not in the TOC) |
| `media/qm-dot.tga`, `media/qm-ring.tga`, `media/qm-diamond.tga` | Our own filled dot, hollow ring, and pin diamond (white with alpha, tinted per route) |
| `qm-icon-64.tga` | Singularity Bang (byte copy of `gbc-icon-64.tga`) on the minimap and world map buttons |

Each moved file starts with a comment naming its 0.6.10 line range. Files share locals through the addon's private namespace table (`local _, QM = ...`); the import line at the top and the export lines at the bottom are split plumbing, not an API.

## Saved data

`QUESTMEISTER_DB` (file `SavedVariables\Questmeister.lua`): `settings`, `questPickList` (custom pick list, if any), `questTimes` (learned quest times), `migratedFromGrokbotConnect`. Trips, picker state and the Zone Feed cache are session-only.

On the first load where Grokbot Connect's `EDDRAPER_DB` is present, Questmeister copies these settings once: `shortestPathIntegration`, `includeDungeonQuests`, `showEliteQuests`, all `nav*` settings, `minimapHide`, `minimapAngle`, `minimapLDB`, `zoneFeedGoal`, `zoneFeedGoalFaction`, plus `questPickList` and `questTimes`. It copies (deep copy) and never deletes or edits `EDDRAPER_DB`. `zoneFeed` is not copied: the Zone Feed is the mandatory baseline and starts on for every install. `/questmeister status` shows whether the copy ran.

## Commands

`/questmeister` with: `quests` (also `quest`, `log`, `questlog`, `lanes`), `quests old`, `quests print`, `quests elites [on|off]`, `quest N`, `picks` / `list`, `feed`, `feed N`, `feed why <questID>`, `feed status`, `feed on|off`, `goal xp`, `goal rep <faction>`, `picker`, `picker on|off`, `picker routes N` (1 to 5), `picker clear`, `trip`, `trip clear`, `trip reroute`, `trip show`, `strip`, `times`, `options`, `minimap [on|off]`, `status`, `verbose [off]`. These are the 0.6.10 `/grokbotconnect` quest words, unchanged apart from the command name.

No short alias yet: `/qm` and similar were not checked against other addons, so none is registered (open decision).

## Macros

Same rule as Grokbot Connect: the addon name goes only in the macro name, never in the macro text. The text calls the real command.

| Macro name | Macro text |
| --- | --- |
| `QM Quests` | `/questmeister quests` |
| `QM Picker` | `/questmeister picker` |
| `QM Trip` | `/questmeister trip` |

Questmeister does not create macros. An old `GBC Quests` macro (text `/grokbotconnect quests`) keeps working with Grokbot Connect 0.7.0-dev because it forwards quest words to Questmeister; rename it to `QM Quests` with `/questmeister quests`.

## Key assignment

The key-assignment file (`B*.xml` in this folder) registers `QUESTMEISTER_QUESTS` ("Toggle Quests (Three Lanes)") in its own "Questmeister" category, same pattern as Grokbot Connect 0.6.10, calling `Questmeister.ShowQuestLog()`. No key is pre-set. Grokbot Connect 0.7.0-dev has no key-assignment file any more; a key assigned to the old Grokbot Connect entry does not carry over.

## Route picker

Ed's picker model (Dec 4 2026). With the picker on (default), a left click on a quest in Pick Up, Questing or Turn In:

1. Builds the candidate routes, up to `pickerRoutes` (default 3; 1 to 5 on the options page or `/questmeister picker routes N`).
2. Opens the world map on the first candidate's map (out of combat only) and draws every candidate at once: a colored line from you to each destination, and a numbered marker on it. A small chooser lists them with a label, a straight-line time estimate and a compass direction.
3. Does nothing else. No candidate is preselected and nothing is sent to SPF.
4. When you click a marker or a chooser row, only that route is kept on the map and only that route goes to SPF (`Questmeister.RouteTo`; one stop, or two for "on the way to turn-in"). If the SPF integration is off or SPF is missing, the chooser says so and the line stays on the map.

Where candidates come from, labelled honestly:

- Questing: the first unfinished objective's spawn points from Questie (read-only), grouped into clusters (points within 120 yards of a cluster's first point). Labels: `nearest cluster`, `densest cluster (N spawns)`, `on the way to turn-in` (the cluster that makes you-to-cluster-to-finisher shortest, sent as two stops), `next nearest cluster`. When the nearest is also the densest the label says so.
- Pick Up and Turn In: every known spawn of the giver or finisher, grouped the same way: `nearest giver spot`, `next nearest giver spot` (turn-in spot for Turn In). One known spot gives one candidate, labelled `only known giver spot`.
- Every destination is a real spawn point (the cluster member closest to the cluster's middle), never an invented coordinate.
- The lines are straight-line previews. SPF's public API plans one path per request; Questmeister does not ask it for alternatives and copies none of its code. After a pick, SPF plans the actual walk.
- The minimap is not drawn on; the chooser shows a compass direction instead.
- With the picker off (`/questmeister picker off`), clicks build the 0.6.10 merged trip again. With it on, accepting a quest never auto-routes (`navAutoAfterAccept` is ignored).
- Explicit route commands still route straight away: `feed N`, `quest N`, the turn-in strip's Best set button.

## Interfaces

Neither addon needs the other.

- **Questmeister reads Grokbot Connect** (`GrokbotConnect.Telemetry`, API_VERSION 1, read-only): `Snapshot(key)` as the last fallback for equipped item level (elite demotion), and `LastCapturedAt()` for the "Data saved N min ago" line in Three Lanes. Without Grokbot Connect those fall back to "none" and "No data saved yet".
- **Questmeister exposes** `Questmeister` (API_VERSION 1): `Version`, `ShowQuestLog`, `RefreshQuestLog`, `PrintQuestLog`, `ShowOldQuestList`, `RankQuestZones`, `ZoneFeed`, `ZoneFeedAdapter`, `RouteZoneFeedPick`, `RouteTo`, `RouteToQuestGiver`, `QuestPickList`, `SetQuestPickList`, `SelectQuestPick`, `ShowQuestPickList`, `RefreshQuestPickList`, `Trip`, `ClearTrip`, `OpenOptions`, `Picker.Open/Clear/Candidates`. These are the 0.6.10 `GrokbotConnect.*` functions under the new name. Grokbot Connect only calls `SlashCmdList.QUESTMEISTER` to forward old quest commands.

## What changed in the move (everything else is byte-for-byte the 0.6.10 code)

- Renames in moved code: `GrokbotConnect` to `Questmeister` (global table, frame names such as `QuestmeisterLanesFrame`, `QuestmeisterMinimapButton`, `QuestmeisterMapButton`, `QuestmeisterOptionsPanel`, the LibDBIcon name), "Grokbot Connect" to "Questmeister" (chat prefix, tooltips, SPF route owner), `/grokbotconnect` to `/questmeister`, `EDDRAPER_DB` to `QUESTMEISTER_DB`, `NAV.GBC_MAP_ICON` to `NAV.QM_MAP_ICON` and the icon path.
- `PickList.lua`: the item-level fallback reads `GrokbotConnect.Telemetry.Snapshot` instead of `EDDRAPER_DB.characters`.
- `Lanes.lua`: "Data saved" reads `GrokbotConnect.Telemetry.LastCapturedAt` instead of `EDDRAPER_DB.lastCapturedAt`.
- `Panel.lua`: owns `questLogFrame`, `questLogSelectedID` and `questLogRefreshQueued` (declared in the quest log helpers before) and the repaint-on-quest-events frame (was after Three Lanes); `Navigation.lua` sets the highlighted quest through `setQuestLogSelectedID`.
- Options: Questmeister has its own options page (Integrations, the 0.6.10 navigation column, Route picker). Grokbot Connect's page lost those.

## Known issues carried over (not fixed in the split)

- `pickNeedsGroup` and the pick-list rank helper in `PickList.lua` call the dungeon-type helper (declared further down, around 0.6.10 line 6075) before it is declared, so they read a nil global (same in 0.6.10). Left as is: no behavior change in the split.
- `feed off` turns the Zone Feed off, which conflicts with the mandatory baseline. Kept for now; Ed to decide.

## Not tested in game

Everything above. Checked on the box: `luac5.1 -p`, TOC file lists, cross-addon globals, key-assignment XML and labels, icon TGA, and `tools/precheck_split.py`'s stubbed load test (both addons alone and together, settings copy, snapshot shape against 0.6.10, picker candidate labels). Real map drawing, `CreateLine` on Forever's map canvas, marker clicks and SPF hand-off need Ed's in-game test.
