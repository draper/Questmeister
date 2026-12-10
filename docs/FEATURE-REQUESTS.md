# Questmeister feature requests

## FR-1: Shift-click a spot on the world map to route there
- Requested by: Ed, Dec 9 2026, on a voice call about Duskwood and Westfall questing.
- Status: done in 0.2.7.4 (Dec 9 2026, branch rel-0.2.7.4), hooks made sturdier in 0.2.7.5.
- Ask: Shift-click any spot on the world map (for example Moonbrook on the Westfall map) and Questmeister builds a route to that point.
- The route is computed and shown the same way as existing Questmeister routes (road graph, minimap dots, destination diamond, nav bar).
- Notes:
  - Ed opens the map himself; Questmeister still never opens the world map on its own.
  - Ed compared it to Shortest Path Forever's shift-click behavior. Build it from scratch; copy no code or data from that addon.
  - Pick a modifier that doesn't clash with the stock map's shift-click (quest tracking, map pins) or other loaded addons.
- Built (0.2.7.4): with the map open, Shift + left click (no Ctrl or Alt) on the map canvas routes to that spot as a one-stop pick. The map id and the normalized cursor spot are read on mouse down; post-hooks only (HookScript on the canvas container), so the stock click code and clicks on map pins work as before. A spot on a continent map moves onto the zone map under it; a spot in another zone or on another continent routes like a cross-zone pick. The route ends on arrival. `/questmeister nav mapclick on|off` (default on). Code: `Picker.lua` (PK.hookMapClick, PK.RouteToSpot), `Guide.lua` (step line, arrival, slash). Test: `tools/test_mapclick_text.lua`.

## FR-2: Shift-click a quest in Questmeister to show its full quest text
- Requested by: Ed, Dec 9 2026, in chat at 4:40 PM CT.
- Status: done in 0.2.7.4 (Dec 9 2026, branch rel-0.2.7.4). Not installed yet.
- Ask: Shift-click a quest in Questmeister's list and it brings up that quest's full text (description and objectives).
- Built (0.2.7.4): Shift + left click (no Ctrl or Alt) on a quest row opens the quest text panel (title, objectives, quest text), in Three Lanes (all three lanes), the stack under the minimap, the zone-grouped quest log and the pick list. A plain click does what it did before. Text comes from the live quest log first, then Questie, then ForeverDB; with none, the panel says no quest text is available. The panel is the existing Three Lanes quest text panel (centre of the screen, movable, X or Escape closes it). Code: `Lanes.lua` (NAV.TL.shiftText, NAV.TL.wrapPickButtons, lookup order), `Panel.lua`, `Lodestar.lua`, `Slash.lua`. Test: `tools/test_mapclick_text.lua`.

## FR-3: Traymeister's tray must not cover Questmeister's next-step panel
- Requested by: Ed, Dec 9 2026, from a laptop screenshot shared at 8:25 PM CT.
- Status: open (fix request).
- Problem: on the laptop the open Traymeister tray (two columns of buttons, many empty slots) sits over the right edge of Questmeister's next-step panel.
- Ask: the tray should never cover Questmeister UI. Place or nudge it clear of the next-step panel and the other Questmeister frames.

## FR-4: Map coordinates show twice under the minimap
- Requested by: Ed, Dec 9 2026, from the same laptop screenshot.
- Status: open (fix request). Source of the second copy is under investigation.
- Problem: the player coordinates (43.8, 66.3 in the screenshot) are drawn twice, one line under the other, below the minimap.
- Ask: show the coordinates only once.

## FR-5: A saved panel scale for smaller, denser screens
- Requested by: Ed, Dec 9 2026, voice call at 8:30 PM CT.
- Status: done in 0.2.7.7 (Dec 9 2026). Committed locally; not pushed.
- Problem: on the laptop (14 inch, 2560x1600, 200 percent display scaling) the next-step panel under the minimap is too big to use. The 27 inch desktop monitors are fine and must keep their size.
- Built (0.2.7.7): `/questmeister scale <0.5 to 1.5, or 50 to 150 percent>` (`/qm scale` too), `scale` alone shows the value and usage, `scale reset` goes back to 1.0. Saved as `settings.uiScale` in that computer's SavedVariables, so each computer keeps its own value. Applied to Lodestar, Three Lanes, the quest log and pick list panels, the quest text panel, the route bar, the trip panel, the arrow and the About screen, now and at every login and reload. Code: `Core.lua`, `Slash.lua`. Test: `tools/test_scale.lua`.
