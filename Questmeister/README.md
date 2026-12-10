# Questmeister

Quest optimizer for WoW Forever (official Blizzard, build 1.60.1, Interface 16001), shown in game as **Questmeister**. Split out of Grokbot Connect 0.6.10 on Dec 4 2026: the Zone Feed ranking (XP per minute, travel distance and zone proximity, route clustering with quest density, trip value), the Three Lanes panel (Pick Up, Questing, Turn In), the turn-in strip, navigation, the world map and minimap buttons, and the new route picker. Grokbot Connect keeps only telemetry.

Standalone addon, not a Questie plugin. Questie is read-only. Picked routes are planned and guided by Questmeister itself (own road graph, A*, dotted path on the world map, docked route bar); Shortest Path Forever (SPF) is optional: picks go to it only with `navOwn` off and its integration on, and the merged trip still uses it (`API.NavigateRoute`). No AceGUI, no bundled libraries, no keystroke injection. Not published anywhere yet.

## Work after 0.2.1 (Dec 5 2026, toc still 0.2.1)

Not tested in game yet. Syntax check and stubbed load test (including an A* and arrival test) on the box only.

- **Own navigation, phase 1** (`RoadData.lua`, `Guide.lua`, see SPEC "Questmeister's own navigation"): a pick starts Questmeister's guide. It plans each leg with A* over our own road graph for the capital, Elwynn, Westfall, Redridge and Duskwood (seeded from public Questie spawn coordinates; Redridge and Duskwood rough), draws the path as dots, and guides stop by stop in the docked bar (distance left, compass, Roads or Direct, progress). It updates when you start or stop moving, change zone, open the map, on quest events, when you click the bar, or with `/questmeister nav refresh`. No OnUpdate and no timer. It steps on at each road point, arrives at each stop, re-plans when you stray, and ends on arrival, pickup, objectives done (or moves on to the turn-in), turn-in, Clear or a new click. Off the graph it guides straight and says so. No flight paths, boats, zeppelins or minimap yet.
- `/questmeister nav [status | refresh | replan | stop | on | off | arrow on | arrow off | reload]`, `/questmeister navrec [on | off | clear]`, `/questmeister navmark [label]` (record road points for `tools/navgraph.py`).
- Settings (options page, Route picker): `navOwn` (default on: Questmeister guides picks; off: picks go to SPF when its integration is on) and `navLiveArrow` / `navDotPulse` (both default off: the live arrow under the bar, and a pulse along the picked dots; each uses a timer while a route is guided, waiting on a ruling about timers).
- **Dots-only look** (Robin's Dec 5 mockup, approved): routes are spaced dots only, no line, re-sampled in screen pixels on every redraw. Picked dots start 16 px ahead of the player and end 10 px before the diamond; target spacing 14 px (min 10), capped at about 60 with wider spacing on long routes; a dot sits on every path corner with 0.75x gaps on either side, merged if closer than 6 px. Picked dots grow from 4 to 7 px; fill opacity fades from 35% to 100% over the first quarter, with a 1 px dark ring (#0B0F14 at 85%) and the slot color fill. Previews are 3 px hollow rings with a faint 40% dark casing, 20 px spacing, 50% opacity, no growth or fade; on a pick the others are hidden (no fade timer). A three-dot glyph (small, medium, large, in the route color) sits to the left of the route number on the docked bar and on chooser rows. Each stop gets a tiny diamond pin with its number in an offset tag on a short leader, on an opaque backing, above Questie's icons (frame level 2100 or more). Route colors by slot: cyan, white, green, violet, pink. A flat route bar (`NavBar.lua`) docks top center 32 px down; its X hides it without stopping the route. `/run Questmeister.Picker.Lines()` counts Questmeister's dots and pins (it never draws a solid line). An optional pulse (one brighter, slightly larger dot that steps every 0.14 s) is off by default and uses a timer, same rules as the live arrow; `/questmeister nav pulse on` turns it on.
- Strip text trimmed: a single route has no filler label ("1 ~1.2 min straight-line, N"); the note line only speaks when something is missing.
- Pick Up "Same area" bars are segmented: one 19 px segment per 21 px row, 2 px apart, same colors, grouping and titles.

## Version 0.2.1 (Dec 4 2026): picker box, route control, previews over OpenMap, Pick Up area bands

Not tested in game yet. Syntax check and stubbed logic tests only on the box.

- The yellow route chooser box is gone for good (about 8:58 PM). A quest click lists its numbered routes in a compact strip at the bottom of the main Questmeister panel, under Pick Up and Questing (those lanes shrink while it shows): a route-colored number badge, the label, straight-line minutes and bearing. Clicking a row picks that route; the numbered map pins still work too. The strip's small X clears the routes and cancels Questmeister's Shortest Path route. All strip text is one line cut short inside the strip, with the full note in its tooltip. Hiding never wipes the routes, nothing is in UISpecialFrames, and opening the world map redraws the previews.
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
- Route picker (the picker model): see "Route picker" below.
- Includes the Grokbot Connect 0.6.11 layout (Dec 4 2026) in `Lanes.lua`: Questing cards 26 px (step 28), Turn In rows 24 px (step 26). Ranking code is unchanged. SPEC.md carries known bug 4 (Pick Up ranking ignores travel distance), documented only.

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
| `TerrainGate.lua` | Generated cliff mask (no heights) from the client's terrain files, `tools/terrain_gate.py` |
| `Guide.lua` | Own navigation: A*, stop-by-stop guide, recorder, optional live arrow |
| `Terrain.lua` | Terrain gate: a straight walk or approximate road edge over a cliff face is not allowed |
| `Slash.lua` | Options page, `/questmeister`, start-up and settings copy |
| `B*.xml` (key-assignment file) | Key-assignment entry, category tab "Questmeister" (auto-loaded, not in the TOC) |
| `media/qm-dot.tga`, `media/qm-ring.tga`, `media/qm-diamond.tga` | Our own filled dot, hollow ring, and pin diamond (white with alpha, tinted per route) |
| `qm-icon-64.tga` | Singularity Bang (byte copy of `gbc-icon-64.tga`) on the minimap and world map buttons |

Each moved file starts with a comment naming its 0.6.10 line range. Files share locals through the addon's private namespace table (`local _, QM = ...`); the import line at the top and the export lines at the bottom are split plumbing, not an API.

## Saved data

`QUESTMEISTER_DB` (file `SavedVariables\Questmeister.lua`): `settings`, `questPickList` (custom pick list, if any), `questTimes` (learned quest times), `migratedFromGrokbotConnect`. Trips, picker state and the Zone Feed cache are session-only.

The one-time copy of optimizer settings from Grokbot Connect's older saved data was removed in 0.2.6.8. Settings already copied into `QUESTMEISTER_DB` stay there. `/questmeister status` still reports that earlier copy if the saved marker is present.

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

The key-assignment file (`B*.xml` in this folder) registers `QUESTMEISTER_QUESTS` ("Toggle Quests (Three Lanes)") in its own "Questmeister" category, same pattern as Grokbot Connect 0.6.10, calling `Questmeister.ToggleMain()` — the same function the neon Q button uses. No key is pre-set. Grokbot Connect 0.7.0-dev has no key-assignment file any more; a key assigned to the old Grokbot Connect entry does not carry over.

## Route picker

Picker model (Dec 4 2026). With the picker on (default), a left click on a quest in Pick Up, Questing or Turn In:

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


## Work in 0.2.3 (Dec 5 2026)

Build stamp, load-time graph check, and a compressed road sampler. Local work only; not installed on a live client yet. Syntax check and stub tests on the box only. The first sampler pass in this release is a stub run, not a live walk.

- **Build stamp.** `QM.NAV_ROADS` now has `clientBuild` (the `GetBuildInfo` build at the time the data was written; currently 71309) plus the existing `version` integer (data version, still 2). Walk recordings in `QUESTMEISTER_DB.navRecord` get the same pair (`clientBuild`, `dataVer`) at the moment recording starts or a sample is stored.
- **Load-time check.** After `PLAYER_LOGIN`, a short `C_Timer.After` compares this client's `GetBuildInfo` build with the stamps on RoadData and on any stored recording. The existing graph resolve pass (`G.graph()`, the same one that counts "entries skipped" on `/questmeister nav status`) is rebuilt and run. If the builds do not match, or if any node or edge fails to resolve to a world position, Questmeister posts one quiet warning to the chat frame (`DEFAULT_CHAT_FRAME:AddMessage`, once per session). It never uses RaidWarning, UIErrorsFrame, or a banner at the top of the screen.
- **Sampler.** With `/questmeister navrec on`, a 1 s `C_Timer` ticker (never an OnUpdate script) stores compressed samples in `navRecord.packed`. Event points (start, stop, zone, mark) still go to `navRecord.pts` for `tools/navgraph.py`. Each sample logs uiMapID, map x/y, zone and subzone text, swim / fly / mount / closed-space flags when those APIs exist, and an ADT tile derived from world yards (64x64 tiles per continent, 533.33 yd each, centre offset 32). Height is stored only when `UnitPosition` returns a third number; if the client omits it or it is not a number, height is left empty. The 16001 client does not expose walkability or ADT surface flags; tile numbers are context only. Packed data is delta-encoded into a string, capped at 120000 characters and 5000 samples, and is called compressed.
- **Telemetry export (unconfirmed with Thomas).** No agreed pipeline or remote format was located in the repo or in Thomas's notes for these road samples. Grokbot Connect's `Telemetry` API is character snapshots only, and addons cannot open a network connection, so samples leave the client only via SavedVariables at logout or `/reload`. The export below is documented so a copy of `QUESTMEISTER_DB.navRecord` can be handed over; it is **unconfirmed with Thomas** and should not be treated as a locked spec.

### Compressed pack format (`navRecord.packed`, dataVer 1)

The string starts with a header, then records separated by `;`:

```
QM1|<dataVer>|<clientBuild>|<session>
;A,<t10>,<map>,<x10>,<y10>,<z10 or empty>,<col>,<row>,<flags>,<k>,<zoneIx>,<subIx>
;D,<dt10>,<dmap>,<dx10>,<dy10>,<zfield>,<dcol>,<drow>,<flags>,<k>,<zoneIx>,<subIx>
;S,<session>
```

`A` is an absolute sample (first of a session). `D` stores deltas from the previous sample (`zfield` / tile fields may be empty, a signed delta, or `A` plus an absolute value when the previous sample had no value). `S` starts a later session; the next sample is absolute. Units: `t10` is tenths of a second, `x10`/`y10` are map percent times 10 (same scale as `pts`), `z10` is height times 10. `k` is 0 tick, 1 start, 2 stop, 3 zone, 4 mark. Flags: 1 swim, 2 fly, 4 mounted, 8 closed-space, 16 height present. Zone and subzone names live in `navRecord.places` and are referred to by a 1-based slot (`0` means none / same as stored).

To export for Thomas: after `/reload`, copy the `["navRecord"]` table from `WTF/Account/<account>/SavedVariables/Questmeister.lua`. Leave `pts` as-is for `tools/navgraph.py`. Do not invent a remote endpoint.

### What a live 16001 run can and cannot capture

A live run (after an install that has not been requested) will capture 2D map position (`C_Map.GetBestMapForUnit` + `GetPlayerMapPosition`), uiMapID, `GetZoneText` / `GetSubZoneText`, ADT tile numbers derived from `C_Map.GetWorldPosFromMapPos` world yards, and `IsSwimming` / `IsFlying` / `IsMounted` / closed-space when those globals exist. Height is captured only if `UnitPosition("player")` returns a third number (classic-style order is y, x, z, instance); if z is missing, it is not stored, and if z is 0 it is stored but may be unused by the client. Walkability, collision traces, and real ADT surface flags are not available to addons on Interface 16001.

Run the stub tests with `lua5.1 tools/test_road_stamp.lua .` from the repo root (or pass the repo path). That file labels its capture as a stub run, not live data.


## Work in 0.2.4 (Dec 5 2026)

Neon chrome on the route bar, the next-step popup, Three Lanes, and the quest text reader. Local work only; not installed on a live client yet. Syntax check and stub tests on the box only. Preview PNGs are approximations drawn from the same slice math, not live screenshots.

- **Shared helper** `ApplyNeonChrome(frame, opts)` in `Chrome.lua`. Rim and glow art match Traymeister (`Questmeister/media/neon-rim.tga`, `neon-glow.tga`, generated from the same recipe). The glow 9-slice and idle outset match Traymeister.lua: slices 32 (1x units), idle outset **24**, glow alpha capped at **0.8**. Hover adds +2 (26) and a slightly brighter vertex. Selected adds +4 (28), a 1 px `#87CCFF` inner ring, and a 3 px left accent. Disabled hides the glow and sets rim alpha to 0.40. Frames shorter than 40 px (the collapsed route bar) scale outsets by `outset * height / 40`, rounded. State is a vertex / outset / show swap only. No OnUpdate.
- **Fills.** Route bar (the docked bar): light 73% (`rgba(16,22,28,0.73)`) with a text shadow. Next-step popup and the quest text reader: solid. Three Lanes: solid by default, with an optional 73% glass mode (`lanesGlass`, off by default, on the options page). Alpha is set on the fill texture only, never on the whole frame. No grid pane.
- **Three Lanes colour.** Gold is dropped everywhere except the top-pick star (`#F4C542`). Titles, tabs, zone headers, the selected row and the ready-to-level banner use cyan, steel or off-white. Elite is an orange `+` only. Lane headers stay cyan (Pick Up), violet (Questing) and green (Turn In). Tab hover: cyan wash and cyan border. Active tab: cyan border plus a 2 px underline. Row hover: cyan wash. Selected row: the wash plus a 1 px cyan inset. Scrollbar: 5 px steel track; thumb `#87CCFF` at rest, `#D7F3FF` with a short bloom on hover (texture swap). Fonts stay FRIZQT / ARIALN (title still uses MORPHEUS). The old 15 s saved-data `OnUpdate` is a `C_Timer` ticker, and thumb drag uses a ticker too.
- **Not in this pass.** The Lodestar wrap was skipped here and is built in 0.2.5. The old bottom-of-panel route chooser was already removed, so neon on "the route bar" applies to the docked `QuestmeisterNavBar` only. A full client restart is required for the new `Chrome.lua` toc entry and the new media files.



## Work in 0.2.5 (Dec 5 2026)

Lodestar V1: the minimized Pick Up / Questing / Turn In flow, as a stack under the minimap. Local work only; not installed on a live client yet. Syntax check and stub tests on the box only. The preview PNG is an approximation, not a live screenshot.

- **Panel.** `Lodestar.lua` (`QuestmeisterLodestar`) sits 18 px under the minimap cluster (`TOPRIGHT` to the cluster's `BOTTOMRIGHT`), never at the top of the screen. Strata is MEDIUM. It is the compact view of the three-lane flow: one row per tracked quest, default 3 (setting `lodestarRows`, 1 to 4). The guided or last-clicked quest occupies the 56 px top row; the rest are 26 px compact rows, nearest first.
- **Rows.** Each row uses its lane colour: Pick Up `#87CCFF`, Questing `#B8A6FF`, Turn In `#7ED4A0`. Compact rows show a 12x12 lane glyph (`media/glyph-pick.tga`, `glyph-quest.tga`, `glyph-turn.tga`, tinted with `SetVertexColor`). Every row has its own live arrow (`Interface\Minimap\MinimapArrow`, `SetRotation`) and a yards label. Arrows are re-aimed with `C_Timer.NewTicker(0.1)` while the panel is shown, never `OnUpdate`. Angle and yards reuse `G.compass` / `G.aimTexture` and `NAV.yards` (guided yards come from `G.BarInfo` when that quest is the active route). Fonts are FRIZQT on the top title and ARIALN elsewhere, with a 1 px black text shadow.
- **Click and close.** A row click parks Three Lanes beside the panel (`TOPRIGHT` to the panel's `TOPLEFT` at (-12, 0)), selects that quest, and starts its route through `NAV.TL.Select` (the real name for Robin's `Lanes:Select`). The panel owns no routing. Escape or the Three Lanes X closes Three Lanes only; the stack stays on that quest and the route keeps running.
- **Chrome.** `ApplyNeonChrome` with Light 73% fill on the wrap only: one rim and one glow, tray-matched glow numbers. Hover is a lane-colour wash on the row. While Three Lanes is open, the chosen row also gets a 3 px lane accent and the wrap uses the selected chrome state. Gold is only the top-pick star (`#F4C542`). Elite is an orange `+` only.
- **Coexistence with the docked route bar.** The NavBar is not removed. Default `navBarAt` stays `panel` (hangs under Three Lanes when that pane is open). When Lodestar is shown and the bar would otherwise hang under the minimap cluster, it hangs under Lodestar instead so the two do not overlap. `navBarAt = top` is unchanged. Settings: `lodestar` (on by default), `lodestarRows` (1 to 4, default 3). `/questmeister lodestar [on|off]`.
- **Not in this pass.** Pinned slots, flight and cross-zone wings, elite-variant chrome, a 0.12 s fade (alpha on the whole neon frame is not used), the hover menu, and shift-click skip. A full client restart is required for the new `Lodestar.lua` toc entry and the new glyph media files.

## Work in 0.2.5.9 (Dec 5 2026)

At login, after a short C_Timer delay so other addons can finish loading, Questmeister checks `QuestieFeedAdapter.Status()` and `C_AddOns.IsAddOnLoaded` for Questie and QuestieDB. If either is off, it prints one plain chat notice for the session (not saved) and never puts text at the top of the screen. Holiday and event quests stay out of the pick-up list by design.

## Work in 0.2.6.0 (Dec 5 2026)

Three Lanes can be left-dragged by its header band, and Lodestar can be left-dragged by the panel or any row. The neon Q toggle stays attached to Lodestar and travels with it. The new spot lasts for the session only: a /reload or relog puts both frames back at their defaults, which is how you put them back. Combat blocks the move. The client does not cache the spot, and no saved vars were added.

## Work in 0.2.6.1 (Dec 6 2026)

Right-click a quest row in Pick Up, Questing, Lodestar or the pick list for a small menu: **Suppress** (also Remove from trip when the quest is on the trip, and Cancel). A suppressed quest leaves Pick Up, Questing and Lodestar at once and stays gone across sessions. It is kept per character in `QUESTMEISTER_DB.suppressed["Name-Realm"][questID]` (the value is the quest title, for readable saved variables), because "too hard" depends on level and gear. The lists filter in the data layer before any row is laid out, so the pooled rows are reused as before. The menu is the stock dropdown and does not open in combat. A ready turn-in is never suppressed, so a finished quest is not lost.

The **Rescan** button beside the Three Lanes title is the only way back: it clears this character's whole suppressed set and repaints every list, so quests can be reconsidered (for example when a party makes a tough elite doable). There is no slash command for it. Test: `tools/test_suppress.lua`.

## Work in 0.2.6.2 (Dec 6 2026)

The neon Q button just left of Lodestar and the Questmeister key-assignment entry now call the same function, `Questmeister.ToggleMain`, so a key shows or hides the quest lists exactly as a click on Q does. The Q glyph also updates when the key is used. No key is pre-set. In game options, open the keys list and look under the Questmeister category for "Toggle Quests (Three Lanes)". The key-assignment file was already in the addon folder, so a /reload is enough. Test: `tools/test_q_toggle.lua`.

## Work in 0.2.6.3 (Dec 6 2026)

Route pins on the world map (pickup, turn-in and objective-group stops) are now a filled black circle with a white outer ring and a red number at the center. The diamond, the offset tag box and the lead line are gone. The picked pin is a little larger and has a thicker ring, but uses the same colors. Hover tooltips and click-to-pick are unchanged. The pins reuse `media/qm-dot` and `media/qm-ring`; no new media files were added, so a /reload is enough. Path dots, the minimap diamond and the route-bar badge were left alone. Test: `tools/test_route_pins.lua`.

## Work in 0.2.6.4 (Dec 6 2026)

0.2.6.3 drew pins, but they looked wrong: a huge soft white disc with a tiny black dot and a large red number. The cause was `media/qm-ring`, which is a thick hollow path-dot texture with a small hole, drawn on top of the black fill. At map zoom that white disc covered a large part of the map, so the pin seemed to be missing. Pins now use a new crisp circle, `media/qm-circle.tga`: a white disc under a black disc, leaving a 2 px ring, at 16 px (20 px when picked), the same canvas units the old diamonds used. The number is red, size 10, and sits in the black circle. One failed pin no longer stops the others. Because `qm-circle.tga` is a new file, a full client restart is needed, not just /reload. Test: `tools/test_route_pins.lua`.

## Work in 0.2.6.5 (Dec 6 2026)

A guided route from Menethil Harbor to Whelgar's Excavation Site ran round the south side of the central marsh, along the foot of the southern hills, and only then turned north. The cause was in `RoadData.lua`: the Menethil road nodes `wl_w2` (25.0, 66.5) and `wl_w3` (36.0, 64.5) sit on the south side of the marsh (they serve the Dun Algaz road), and the only link to Whelgar's (`wl_whel`, 39.0, 52.0) left from `wl_w3`. The dots are Questmeister's own road plan (`Guide.lua`, drawn by `Picker.lua`); Shortest Path Forever is not involved. Fix: one new edge, `wl_w1 wl_whel`, joining two nodes that were already in the file. No node was added, moved or removed, and no data came from Shortest Path Forever. The edge is a straight line over the open ground, so the Wetlands graph stays "approximate, low" until it is walked and recorded (`/questmeister navrec`, `tools/navgraph.py`). The Dun Algaz and Dun Modr roads are unchanged. Road data stamp unchanged (data version 2, client build 71309). Existing files only, so /reload is enough. Test: `tools/test_wetlands_route.lua`.

## Interfaces

Neither addon needs the other.

- **Questmeister reads Grokbot Connect** (`GrokbotConnect.Telemetry`, API_VERSION 1, read-only): `Snapshot(key)` as the last fallback for equipped item level (elite demotion), and `LastCapturedAt()` for the "Data saved N min ago" line in Three Lanes. Without Grokbot Connect those fall back to "none" and "No data saved yet".
- **Questmeister exposes** `Questmeister` (API_VERSION 1): `Version`, `ShowQuestLog`, `RefreshQuestLog`, `PrintQuestLog`, `ShowOldQuestList`, `RankQuestZones`, `ZoneFeed`, `ZoneFeedAdapter`, `RouteZoneFeedPick`, `RouteTo`, `RouteToQuestGiver`, `QuestPickList`, `SetQuestPickList`, `SelectQuestPick`, `ShowQuestPickList`, `RefreshQuestPickList`, `Trip`, `ClearTrip`, `OpenOptions`, `Picker.Open/Clear/Candidates`. These are the 0.6.10 `GrokbotConnect.*` functions under the new name. Grokbot Connect only calls `SlashCmdList.QUESTMEISTER` to forward old quest commands.

## What changed in the move (everything else is byte-for-byte the 0.6.10 code)

- Renames in moved code: `GrokbotConnect` to `Questmeister` (global table, frame names such as `QuestmeisterLanesFrame`, `QuestmeisterMinimapButton`, `QuestmeisterMapButton`, `QuestmeisterOptionsPanel`, the LibDBIcon name), "Grokbot Connect" to "Questmeister" (chat prefix, tooltips, SPF route owner), `/grokbotconnect` to `/questmeister`, the older Grokbot Connect saved-data name to `QUESTMEISTER_DB`, `NAV.GBC_MAP_ICON` to `NAV.QM_MAP_ICON` and the icon path.
- `PickList.lua`: the item-level fallback reads `GrokbotConnect.Telemetry.Snapshot` instead of Grokbot Connect's saved character snapshots.
- `Lanes.lua`: "Data saved" reads `GrokbotConnect.Telemetry.LastCapturedAt` instead of Grokbot Connect's saved capture time.
- `Panel.lua`: owns `questLogFrame`, `questLogSelectedID` and `questLogRefreshQueued` (declared in the quest log helpers before) and the repaint-on-quest-events frame (was after Three Lanes); `Navigation.lua` sets the highlighted quest through `setQuestLogSelectedID`.
- Options: Questmeister has its own options page (Integrations, the 0.6.10 navigation column, Route picker). Grokbot Connect's page lost those.

## Known issues carried over (not fixed in the split)

- `pickNeedsGroup` and the pick-list rank helper in `PickList.lua` call the dungeon-type helper (declared further down, around 0.6.10 line 6075) before it is declared, so they read a nil global (same in 0.6.10). Left as is: no behavior change in the split.
- `feed off` turns the Zone Feed off, which conflicts with the mandatory baseline. Kept for now; still open.

## Not tested in game

Everything above. Checked on the box: `luac5.1 -p`, TOC file lists, cross-addon globals, key-assignment XML and labels, icon TGA, and `tools/precheck_split.py`'s stubbed load test (both addons alone and together, settings copy, snapshot shape against 0.6.10, picker candidate labels). Real map drawing, `CreateLine` on Forever's map canvas, marker clicks and SPF hand-off need an in-game test.

## About screen (Dec 7 2026, toc stays at 0.2.6.5)

New `About.lua`: an About frame with the name and version (read from the toc with GetAddOnMetadata, so it stays right), a credits line (Author Ed Draper; description copy by Thomas; upload images by Robin; engineering by Dexter and Mallory), a one-line summary, a live Questie status (detected or not, with its version when the client gives one, and where to get it: CurseForge, extracted into `_forever_\Interface\AddOns`), and a CurseForge pointer. Open it by clicking the Questmeister title at the top of Three Lanes (hover brightens the title and shows "About Questmeister") or with `/questmeister about`. Bare `/qm` is unchanged. Esc or the X closes it. It sits mid-screen, has no OnUpdate, and will not open in combat. The CurseForge address is one constant, `QM.About.CURSEFORGE_URL` in `About.lua`, nil for now ("CurseForge page: coming soon"); once it is set, the frame shows a read-only box with the address selected for Ctrl+C. The title is a button over the title text; it takes the same session drag as the header, and the Rescan button beside it is untouched. New file, so a full client restart is needed. The toc version bump waits until ship time. Test: `tools/test_about.lua`.

## Work in 0.2.6.6 (Dec 7 2026): the Wetlands roads, and where a route starts

A screenshot showed a route from just north-east of Menethil Harbor to a pin south of Whelgar's. The dots first ran south to the town, then in one straight line over the hills to the pin. Two causes. (1) The Wetlands road nodes were hand-placed and most of them were not on the road: `wl_w1` sits in the bay, `wl_w2`, `wl_w3` and `wl_mid` in the Whelgar hills, and my 0.2.6.5 edge `wl_w1 wl_whel` was a straight line over open hills, not a road. (2) A route joined the graph at nodes only, and an off-road yard costs 1.6 road yards, so standing on a road a little past a node it was cheaper to go back to that node first.

Fix, data: the Wetlands roads are now traced from the game's own Wetlands map art (the tan road), mapped to zone coordinates with the Menethil Harbor flight point (9.5, 59.7), Dun Modr (49.9, 18.3) and Whelgar's (38.8, 52.4) as anchors and checked against Dun Algaz (55.7, 75.1). Gone: `wl_w1`, `wl_w2`, `wl_w3`, `wl_mid`, the old `wl_s1` to `wl_s3`, `wl_n1`, `wl_n2` and every old Wetlands edge. New: the east road `wl_e1` (10.0, 54.8) to `wl_e15` (47.5, 40.6) out of Menethil and along the south edge of the marsh, the junction `wl_j` (51.8, 41.7), the north road `wl_n1` to `wl_n10` (to Dun Modr and the Span) and the Dun Algaz road `wl_s1` to `wl_s12`. Whelgar's hangs off the east road by one spur, `wl_e13` (39.6, 38.9) to `wl_whel`, over open ground (360 yd); Dun Modr and the Span hang off the north road by short spurs. `wl_men`, `wl_whel`, `wl_algaz`, `wl_algaz_s`, `wl_modr` and `wl_span` did not move. The zone stays "approximate, low" until it is walked and recorded (`/questmeister navrec`). Road data stamp unchanged.

Fix, planner (`Guide.lua`, every zone): `G.near(p, other)` now ranks entry nodes by the whole detour (off-road yards to the node plus the node's distance to where the walk is going), and a new trim drops the first road node when you are already on the road past it (within 120 yd of the line to the next node). In the old code 15 of 87 road edges checked sent the walker back to the node to the rear first. The Wetlands also get the capital-wall off-road weight (3), so a route no longer cuts over the marsh or hills when a road is near. Existing files only, so /reload is enough. Test: `tools/test_wetlands_route.lua`.

## Work in 0.2.6.9 (Dec 7 2026): one short chat line when the route is planned again after going off route

Going off the route made the guide plan again from where the player stood and print "off the route, new route from here." That line said nothing about the destination, and a walk that drifts off the road several times printed it several times (4 times on one simulated zigzag walk). It is now one line that includes the next step, which names the destination: "Off route, new route from here. Next step: Kill Diseased Timber Wolf (3/8) near Wetlands." The same text is not printed again until the next step changes (kept per guided route in `st.straySaid`), so repeated straying while walking gets it once. The two error lines ("guide error", "live update stopped after an error") are unchanged. Only `Guide.lua` changed (`G.strayNotice`). Test: `tools/test_offroute_chat.lua`.

## Work in 0.2.7.0 (Dec 7 2026): routes do not start by walking back, and the first dots are not dark

Two world-map screenshots in Elwynn Forest. On the east road east of Goldshire (player about 45, 66, facing east, pin further east at about 52, 67) the dots began up and left of the player, toward Goldshire, then made a sharp hairpin and ran east to the pin. Between Goldshire and Northshire (player about 42, 62, pin about 49, 57) the route began with three dim dots to the south and east, then ran northeast to the pin.

Causes. (1) Start node choice: the route joined the road graph at a road node, so when the best node sat to the rear of the walker the first leg went back to it and then turned around. The 0.2.6.6 trim only dropped a rear node when the walker stood between it and the next node on the same road, and it ran before the goal was added, so a route with one road node and then the goal was never trimmed. On the current code that still happened just past the east road bend at `el_e1` (49, 65), where the route went west to `el_e1` and turned back east, and for standing points near Goldshire on the way to Northshire. The case B dots to the south came from the same gap in the code before 0.2.6.6, which began at the Goldshire node south of the walker. (2) The dot style: picked dots faded in from 35% fill with a 1 px dark ring at 85%, so the first dots looked dark or dim even when they were in the right place.

Fix, planner (`Guide.lua`, every zone): new `G.straightenStart(from, path)` runs after the goal is added. It drops the first road node when the route reaches it and then turns 90 degrees or more toward the next point, and that node lies within 120 yd of the straight line from the walker to the next point. Going straight to the next point is always shorter, and the cut is only that narrow strip, so no route gets longer. The earlier trim and the Elwynn farmland rule from `beec062` stay as they were.

Fix, dots (`Picker.lua`): picked dots fade in from 60% fill instead of 35%, over the first quarter of the path or the first 40 px, whichever is shorter, and the dark ring fades with the fill (85% x fill) instead of staying at 85%.

Test: `tools/test_route_start.lua` (both reported cases, sweeps of standing points along the east road and the Northshire road, the fade). Existing files only. Toc 0.2.7.0.

## Work in 0.2.7.4 (Dec 9 2026): shift-click the world map to route there, shift-click a quest for its text

Two feature requests from Ed (FR-1 and FR-2). Existing Lua files only and the toc Version, so /reload is enough. Not tested in game yet; stubbed tests on the box.

- **FR-1, map spot routes** (`Picker.lua`, `Guide.lua`): with the world map open, Shift + left click (no Ctrl or Alt) on the map routes to that spot. It is started as a one-stop pick, so it is planned and shown like any other route: road graph, dots on the map, the stop's diamond pin, minimap dots and the route bar. The chat line reads "Next step: Go to 42.0, 70.0 in Westfall (...)". The route ends when you arrive. The shown map id and the normalized cursor spot are read on mouse down, through post-hooks on the map's canvas container (HookScript), so the stock map click code runs first and unchanged, and a shift drag (pan) does nothing. A spot on a continent map is moved onto the zone map under it. A spot in another zone or on another continent routes the same way a cross-zone pick does. Questmeister still never opens the map itself. `/questmeister nav mapclick on|off` (default on); `nav status` shows it.
- **FR-2, quest text** (`Lanes.lua`, `Panel.lua`, `Lodestar.lua`, `Slash.lua`): Shift + left click on a quest row shows the quest's title, objectives and quest text in the existing quest text panel (centre of the screen, movable, X or Escape closes it). This now works in all three Three Lanes lanes (Pick Up was missing), the stack under the minimap, the zone-grouped quest log and the pick list. A plain click keeps its old behaviour. Text comes from the live quest log first, then Questie, then ForeverDB. A quest in the log whose log text is empty now falls through to Questie and ForeverDB instead of showing only its title.
- Known limits: on the stitched OpenMap canvas, a spot outside the shown map's own square is not routed (a chat line says so). A continent spot with no zone under it (the sea) gets a chat line and no route. A quest with no text in the log, Questie or ForeverDB shows "No quest text is available."
- Test: `tools/test_mapclick_text.lua` (map id and cursor spot to the route stop, shift only, drag, map switch during the click, toggle, continent map, arrival; quest text order log, Questie, ForeverDB, none; shift-click on every type of quest row).

## Work in 0.2.7.5 (Dec 9 2026): the world map shift-click hooks are attached more surely, and say what they see

Ed's report: after 0.2.7.4 a shift-click on the world map made no route. Nothing in the saved data or the logs showed an error, so this version attaches the click hooks in more ways and makes every outcome visible. Existing files only (`Picker.lua`, `Guide.lua`) and the toc Version, so /reload is enough.

- The hooks are post-hooks only. They now go on the map's canvas container two ways: HookScript on its mouse scripts (as before) and hooksecurefunc on its OnMouseDown and OnMouseUp methods, which other map addons call directly for some presses. A press seen by both counts once.
- If the world map or its container does not exist yet when Questmeister loads, the attach is tried again after 2 seconds (up to 6 times) and whenever the map is shown, instead of only on addon-loaded events.
- Every ignored shift + left click now prints one short chat line: Shift pressed after the button went down, or the mouse moved too far (a drag). Before, these were silent.
- `/questmeister nav mapclick` (no word after it) prints one line: on or off, which frame the hooks are attached to and how, how many shift + left presses and releases were seen, how many routes were started, and the last outcome. `/questmeister nav mapclick test` builds a route to the middle of the map the world map is on without any click, which shows whether the routing half works.
- Test: `tools/test_mapclick_text.lua` (both hooks on one press route once, either hook alone works, late Shift gives the hint, a drag gives its line, the status and test commands, and a container that shows up late).

## Work in 0.2.7.6 (Dec 9 2026): terrain gate, routes do not cross cliff faces

Two new Lua files (`TerrainGate.lua`, `Terrain.lua`) are added to the toc, so a full client restart is needed the first time; /reload does not load new files.

Elevation is a pass or block check for routes, nothing else. It is not a 3D map, heights never change a route's cost, and walked corridors stay the backbone.

- **Data** (`TerrainGate.lua`, generated by `tools/terrain_gate.py` from the root ADT files read out of the client, build 1.60.1.71139): which terrain tiles were read, and per 33.3 yd chunk which 4.17 yd quads are cliff faces. A quad is a cliff face when it is too steep to walk up (grade over tan 50 degrees, about 1.19) and its steep patch spans more than 5 yd of height. A gentle slope, a small step, a gap through a ridge and a terrain hole (mine and cave mouths, building floors) are not cliff faces. No heights are stored. About 45 KB.
- **Coverage**: 9 Eastern Kingdoms tiles (31-33 by 47-49): Northshire, Goldshire and the north of Elwynn, the city gate, the Valley of Heroes and the east of the capital (keep, Old Town, gryphon master). 23 of 287 road nodes. Ironforge, Dun Morogh, the Wetlands, Westfall, Redridge, Duskwood, the south and east of Elwynn, the west of the capital and every Kalimdor zone (Darkshore, Ashenvale, Stonetalon) have no terrain read: unknown, and routes there are exactly as before. Ironforge sits inside one large building model, so its terrain would not describe its streets even when read.
- **Routing** (`Terrain.lua`, hooks in `Guide.lua`): the way onto and off the roads skips a road node whose straight walk crosses a cliff face (if that leaves none, the list is as before); a straight walk to the goal over a cliff face is not offered (short direct walks, the no-graph straight line, the Elwynn farmland rule); the start trims (`straightenStart`, the snap onto the first road) never cut a corner over a cliff. An approximate road edge with a cliff face on it is closed unless `G.TERRAIN_OVER` lists a structure the terrain files do not hold (the bridge over the moat at the city gate, `sw_gate sw_voh`, is the one case today). Edges in zones marked "recorded" are never checked. The first and last 6 yd of a crossing are not checked, and a crossing that starts or ends on a cliff face is unknown (that point is in a mine, a cave, a building or on a bridge).
- **Safety**: at first use the gate compares the game's map to world conversion with three known spots (Northshire Abbey, Goldshire, the city gate) and stays off when any is over 25 yd out. `/questmeister nav status` shows one line about the gate; `/questmeister nav reload` checks again.
- **More terrain**: read more root ADT tiles out of the client on the PC (read-only), copy the root ADTs into one folder, run `python3 tools/terrain_gate.py --adt DIR --uimap UiMapAssignment.csv --roads RoadData.lua --out TerrainGate.lua --report report.txt`. Kalimdor tiles are named `kalimdor_A_B.adt` (instance 1).
- Test: `tools/test_terrain_gate.lua` (real map regions; the moat, Goldshire, unknown zones, closed and kept edges, the Northshire valley cliff, short walks, unchanged routes, a conversion mismatch). Road data stamps unchanged (data version 2, client build 71309).

## Work in 0.2.7.7 (Dec 9 2026): saved panel scale, `/questmeister scale`

Ed's report: on the laptop (14 inch, 2560x1600, 200 percent display scaling) the stack under the minimap (Lodestar) is too big to use, while the 27 inch monitors are right. Existing files only (`Core.lua`, `Slash.lua` and the nine panel files), so /reload is enough.

- **Command**: `/questmeister scale` prints the current value and usage; `scale <n>` sets it and applies it at once; `scale reset` returns to 1.0. A value up to 3 is a factor (0.75), above 3 is a percent (75 or 75%). Both are held to 0.5 to 1.5 (the reply says when it was held) and rounded to two places. Anything else is refused with the usage line.
- **Saved**: `QUESTMEISTER_DB.settings.uiScale` (default 1). SavedVariables live in each computer's own WTF folder, so the value is per computer without any extra work; the desktop stays at 1.0 until its own `scale` is run. A damaged or out-of-range saved value reads as 1.0.
- **Code** (`Core.lua`): `QM.parseScale`, `QM.getScale`, `QM.scaleFrame(f)` (SetScale, and SetClampedToScreen when the scale is not 1), `QM.applyScale()`, `QM.setScale`, `QM.resetScale`. `QM.scaleFrame` is called right after each panel is created, so lazily built panels pick the scale up; `QM.applyScale()` also runs at login and reload (the start-up timer in `Slash.lua`) and after each `scale` command.
- **Frames scaled**: `QuestmeisterLodestar`, `QuestmeisterLanesFrame`, `QuestmeisterQuestTextFrame`, `QuestmeisterQuestLogFrame`, `QuestmeisterQuestPickFrame`, `QuestmeisterNavBar`, `QuestmeisterTripFrame`, `QuestmeisterNavArrow`, `QuestmeisterAboutFrame`. Not scaled: the minimap route dots (children of Minimap), the world map layer, the pop-up beside a clicked row (it places itself from the cursor in screen units) and the secure target button. Anchors that hang from the minimap stay attached. A panel dragged this session keeps its spot on the screen when the scale changes (re-anchored to the screen corner).
- Test: `tools/test_scale.lua` (parsing, percent, clamping, saving, applying, late frames, dragged frames, reset, damaged saved values, every panel's creation code, toc version).
