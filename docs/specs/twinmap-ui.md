# Twinmap UI

Twinmap is the desktop map app. Questmeister can feed it a quest panel, a Trip Guide, map pins, and a setup notice. Twinmap draws those surfaces. Questmeister sends data and answers clicks.

This page follows the 0.3.5.1 review build (commit `32f02b6`). The layout notes live in [the design spec](source/twinmap-panel-design-spec.md). The current layout is v6/v6b: Next step with Go on top, then Status/XP, the lane buttons, the mode line, the checkboxes, and the foldable zones with XP, XP per minute, and ★. Mockup **06** (v5) is superseded by v6/v6b. Mockups **07**, **08**, and **11** are current, pending live review. The multi-select and Guide me design (v7, mockups 12, 12b, and 12c) is a proposal, pending Ed's approval.

Shared ranking, lanes, Nearby turn-ins, and character state are in [Shared behavior](shared-behavior.md). The in-game frames are in [In-game UI](ingame-ui.md).

## Status

| Item | State | Reason |
|---|---|---|
| One Questmeister panel in Twinmap, with Pick Up, Questing, and Turn In buttons | Built (0.3.5.0, single panel restored the same day; 0.3.5.1 keeps it) | The owner asked for one panel, not three. Mockup 06 is the v5 single-panel picture, superseded by v6/v6b. |
| All zones and Nearby turn-ins checkboxes | Built (0.3.5.0, Nearby reload and empty nearby in 0.3.5.1) | Scope and nearby routing belong on the panel. |
| Trip Guide | Built (0.3.5.0) | Twinmap's Guide panel can show the current trip steps. |
| Trip Pins and Pickup Pins map layers | Built (0.3.5.0) | Questmeister registers these two map layers, and Twinmap draws them on its map. Panel blocks never draw on the map. |
| Next step, Go, foldable zones, mode line, XP per minute, star | Built in the 0.3.5.1 review build (commit `d920a74` and later fixes through `32f02b6`) | The code and changelog include them. Mockups 07, 08, and 11 are current, pending live review. |
| First-run setup nudge | Built (0.3.5.1, commit `56b123a`) | Twinmap does not add the panel by itself. |
| `/qm twinmap` | Built (0.3.5.1) | Prints character, registered, session ready, and last push. |
| One route line while Twinmap is guiding | Built (0.3.5.1, commit `d920a74`) | The game map pin stays off the current step so Twinmap can keep its guide line. |
| Character rebuild of Next step and Trip Guide | Built (0.3.5.1, commit `cdad51f`) | A new character must not keep the last character's step. |
| Fill Twinmap's own Next stop plate | Not possible | Addons cannot write that plate. It comes from Twinmap's saved route. Next step lives in the Questmeister panel. |
| Blue `#56B4FF` for Next step and the current Guide stop | Design target; needs an upstream Twinmap change | Twinmap accepts theme tones only. There is no blue tone. The shipping fallback is the accent tone, which is gold on the default theme. |
| Multi-select and Guide me from the Twinmap panel | Proposal, pending Ed's approval | See the v7 design section below. Twinmap has no Guide me control yet. |
| Live review of mockups 07, 08, and 11 | Pending | Those pictures show the current v6/v6b layout. Mockup 06 is superseded by v6/v6b. |
| Panel sets or workspaces | Not possible | Twinmap has an 8-panel limit and no panel sets or workspaces. |

## How the player adds it

Twinmap does not add Questmeister by itself. In the Twinmap app: **Edit layout > Add panel > From your addons > Questmeister**. Add **Guide** and **Next stop** as well. Guide shows the Trip Guide. Next stop is Twinmap's own route panel.

If Twinmap is not installed, Questmeister runs as usual and the bridge file does nothing.

## The Questmeister panel

The panel title is **Questmeister**. The about line says it pairs with Twinmap Guide and Next stop.

Top to bottom on the 0.3.5.1 review build:

1. Heading **Next step · Dynamic route**.
2. One row for the current best action, or **Nothing to do next.**
3. A **Go** button.
4. Level, XP, Ready XP, and Trip.
5. Progress toward the next level, with the level-ready and Best set note when they fit.
6. Lane buttons: **Pick Up**, **Questing**, **Turn In**. One lane at a time. Default is Turn In.
7. A mode line, such as **Showing Turn In · 7 quests** (accent tone). It sits between the lane buttons and the checkboxes, in place of the v5 spacer.
8. Checkboxes **All zones** and **Nearby turn-ins**.
9. **Nothing ready nearby**, only when Nearby is on and nothing ready is close.
10. One foldable list per zone in the active lane.

On today's Twinmap, the active lane button is labeled with brackets, for example **`[ Turn In ]`**, because Twinmap's button font (Marcellus) has `[` and `]` but not `▸` or `◂`. If Twinmap later supports joined buttons, the current lane is lit and the brackets are dropped. Clicking the lane that is already on does nothing.

A click can take up to about 5 seconds to reach the game, and a click made in combat waits. Lane and scope changes can wait that long.

### Next step

Next step is chosen from this character only, in this order:

1. The current trip or guide stop.
2. The first Best set turn-in.
3. The nearest ready turn-in.
4. The first quest still in progress.
5. The first pickup.

A leftover map pin is never the source. The row names the action and zone, such as **Turn in · Stormwind City**, shows XP when known, and uses Twinmap's accent tone. The design target for the Next step row is blue `#56B4FF`, which needs an upstream Twinmap change. The shipping fallback is the accent tone (gold), because panels only take theme tones. **Go** starts Questmeister's route to the step on the panel and keeps that quest on the route. If the step has no place, Go still goes to the objective, turn-in, or pickup for that same step.

After a character change or `/reload`, Next step is rebuilt from the logged-in character.

### Rows, color, XP, and the star

- XP sits on the right: `+975 XP`, or `~+` when estimated. Unknown XP is left blank.
- XP per minute sits in the note, as a whole number such as `96 XP/min`. A long note still keeps the rate.
- The single best XP-per-minute row in the current lane is prefixed with a star.
- Ready turn-ins and Best set rows use the good tone. Elite rows use the warn tone. A row with no location is dimmed and says **No location**.
- The active stop uses the accent tone (gold), because Twinmap has no blue tone. Blue `#56B4FF` is the design target and needs an upstream Twinmap change.
- A row with a place can be clicked to show that spot on Twinmap's map. Twinmap adds distance and a direction arrow.

Questing rows can show objective progress. Pick Up notes carry rank and travel minutes. Dungeon pickups are capped at 5. Attunements and Dungeons stay as their own zone lists when they have rows.

### Foldable zones

Each zone is a titled foldable list with a stable key, so Twinmap can remember the fold. The titles are Twinmap's small list headers. At 640 px and wider, Twinmap may place those lists in two columns. The review build accepts that native layout.

Each zone takes one block. The panel can show up to 22 zone lists. With the two fixed blocks of the v7 proposal (the pick count line and the Guide me / Clear picks buttons), the cap becomes 20. The nearby empty note uses one of those slots. Twinmap's own caps still apply: 30 blocks, 200 rows in a list, 12 buttons and boxes, 24 KB.

### Empty and off states

| Case | What the panel shows |
|---|---|
| Nothing to send yet | Questmeister has no quests to show yet. |
| Zone lane with no rows | Nothing here in that zone. Check All zones to see every zone. |
| Global Turn In empty | Nothing ready to turn in. |
| Global Questing empty | No active quests. |
| Global Pick Up empty | No pickups available. |
| Game not connected | The game is not connected. |
| Questmeister off for this character | Questmeister isn't running on that name. Enable it and type /reload. |

## Trip Guide, pins, and one route line

Questmeister registers a **Trip Guide**. It lists the current trip stops and marks which step is current. Completing or arriving at a step updates the live guide. The guide id includes the character key, so a new character gets a new guide.

Panel blocks never draw on the map. Questmeister registers two map layers, which Twinmap draws on its map: **Trip Pins** for the current trip, and **Pickup Pins** for Zone Feed givers.

While the bridge is running, Questmeister does not put the game map pin, or a waypoint-addon pin, on the current step. Twinmap can then keep one guide line. A pin Questmeister already owned is cleared. A pin the player set is left alone. Questmeister's own in-game dots are unchanged.

## Notices and first-run setup

If the Questmeister panel is missing after the bridge and the Twinmap app are both ready, Questmeister prints one chat line and posts one Twinmap notice:

- Chat: `Add Questmeister in Twinmap: Edit layout > Add panel > From your addons > Questmeister. Add Guide and Next stop too.`
- Notice: `Edit layout > Add panel > From your addons > Questmeister. Add Guide and Next stop too.`

The notice is the shorter line because Twinmap notices stop at 100 characters. The nudge happens at most once a session, and stops for good after the panel has been shown. That shown flag is saved account-wide, because the Twinmap layout is kept by the app.

The nudge waits until Twinmap is connected. A hidden panel while the app is not listening does not count as a missing layout.

## `/qm twinmap`

`/qm twinmap` prints four lines:

- the character key, or the player name if the realm is not ready;
- whether the bridge is registered;
- whether the session is ready, with a reason if it is not;
- the last push time and what was pushed.

If Twinmap is absent, the command says the Twinmap bridge is not running.

## Bridge transport

The bridge talks only to Twinmap's version 1 addon API. It registers as Questmeister, then offers the panel, the Trip Guide, and the two pin lists.

- Twinmap builds a panel only while that panel is open. Questmeister skips panel rebuilds when nothing is listening. Pin lists still refresh when they are shown.
- Updates are gathered for about a second. Nothing is sent during combat; waiting updates go out when combat ends.
- Quest log, accept, abandon, turn-in, zone, XP, and level changes refresh the panel. Walking does not. Twinmap works out distances itself.
- A loading screen clears a pin Questmeister owned and leaves the panel and Trip Guide up. Logout stands the bridge down.
- Zoning keeps the session ready and refreshes the panel if it is shown.

Lane, All zones, and Nearby turn-ins are saved per character. Until the realm name is known, those choices are not loaded from the old account-wide keys. A click in that gap is kept and applied when the key is ready.

## Mockups

| Mockup | Role |
|---|---|
| [06](mockups/06-twinmap-final-single-panel.png) | v5 single panel: stats first, lane buttons, All zones, Nearby turn-ins, serif zone headings. Superseded by v6/v6b. The lane buttons are drawn as red Twinmap buttons with a `• ` prefix on the active lane (`• Turn In`); the current marker is `[ Turn In ]`, and the red selected-button look is the future target for Twinmap's native lit button state. |
| [07](mockups/07-twinmap-phase2-next-step.png) | Current, pending live review: Next step and Go on top. Its serif zone headings were replaced by the titled foldable lists in 08 and 11. |
| [08](mockups/08-twinmap-phase2-collapsible-zones.png) | Current, pending live review: foldable zones, `[ Turn In ]`, and the mode line. |
| [11](mockups/11-twinmap-phase2-xp-star-collapsible-zones.png) | Current, pending live review: XP per minute, ★, and foldable zones. |
| [12](mockups/12-twinmap-multiselect-picking.png) | v7 proposal, pending Ed's approval: picking, with nothing picked (Guide me off) beside 3 picked (Guide me on). |
| [12b](mockups/12b-twinmap-multiselect-guide-active.png) | v7 proposal, pending Ed's approval: after Guide me (3), with the Twinmap Guide, stop 1 of 3. |
| [12c](mockups/12c-twinmap-multiselect-advanced.png) | v7 proposal, pending Ed's approval: after the first turn-in, the next pick moves up into Next step, stop 2 of 3. |

The 0.3.5.1 review build draws the v6/v6b layout: Next step first, foldable zone lists, the mode line, XP per minute, and the star. Mockup 06 (v5) is superseded by v6/v6b.

## Design: v7 Multi-select + Guide me (Ed, Dec 27, 3:12 PM call)

**Status: proposal, pending Ed's approval.** Nothing visual from this section is installed until Ed approves the mockups.

Ed asked for multi-select quests and a **Guide me** button in the Questmeister panel, building on the v5/v6b single panel. The player picks several quests in the quest list. **Guide me** sends them to the Twinmap Guide in nearest-first order. As each one is finished, the next moves up into Next step. Ed's request named shift-click as the picking gesture; which gesture picks is an open decision (see Open decisions).

Sources checked on Dec 27, 2026: Twinmap `origin/main` at `6577538` (1.14.0; the panel, row and button code is unchanged from the `src/main/` copy), and Questmeister `main` at `32f02b6` (`Questmeister/TwinmapBridge.lua`).

Mockups (1400 px wide, 410 px panels, same pipeline, fonts and colours as 06 and 11):
- [`12-twinmap-multiselect-picking.png`](mockups/12-twinmap-multiselect-picking.png): nothing picked (Guide me disabled) beside 3 picked (Guide me enabled).
- [`12b-twinmap-multiselect-guide-active.png`](mockups/12b-twinmap-multiselect-guide-active.png): after Guide me (3). Questmeister panel and Twinmap Guide panel, stop 1 of 3.
- [`12c-twinmap-multiselect-advanced.png`](mockups/12c-twinmap-multiselect-advanced.png): The Missing Diplomat turned in. The Doomed Fleet has moved up into Next step, stop 2 of 3.

### API finding: can the player shift-click a quest row in a Twinmap panel? No.

- A list row's fields are `key`, `what`, `count`, `value`, `note`, `progress`, `tone`, `done`, `place` and `group` (`app/src/shared/ext.ts:287`). There is no click key, no selected or lit field, and no modifier field.
- A row becomes a button only when it has `place`, and that click only shows the place on Twinmap's map (`app/src/renderer/src/Ext.svelte:216-222`). It never reaches the addon.
- Only buttons and boxes send a click back, as `act(key, on)` (`ext.ts:153`, `:478-483`). The click carries no Shift, Ctrl or Alt state.
- Buttons have no disabled field: an action is `{ key, label, check, on }` (`ext.ts:155-160`). Twinmap's stylesheet has a dim disabled look (`.btn:disabled`, `ui.css:541-547`), but no panel field turns it on.
- `pick = true` on an `actions` block lights the chosen button of one choice (`docs/api.md:202`). It does not apply to list rows.
- So the look of the picks (markers, count, Guide me, Clear picks, Guide steps, Next step) can ship today. **Picking by a modified click on a Twinmap row needs an upstream Twinmap change** (see Upstream asks).

### Selection state on quest rows

- Marker at the start of the row name, in `what.text`: `[ ]` when not picked, `[x]` when picked. `[`, `]` and `x` are in Barlow Semi Condensed and Marcellus. `●`, `○`, `✓` and `☑` are in neither, so they are not used.
- With the star: `[x] ★ The Missing Diplomat`. The pick marker comes first, then the star.
- `what = { quest = qid, text = "[x] ★ The Missing Diplomat" }` when picked, `text = "[ ] ★ The Missing Diplomat"` when not. Rows keep their XP in `value`, their `Best set · N XP/min` note and their tone.
- The mockups also tint picked rows with a faint blue wash. That is a design target only; the markers carry the state on their own.
- The mockups show the markers on every quest row while the Turn In lane is shown, so the player can see that rows can be picked. Whether they also show in Pick Up and Questing is an open decision.

Count line, a `text` block, placed after the checkbox block and before the Guide me buttons:
- 0 picked: `text = "Shift-click quests to pick them"`, `tone = "dim"`. The wording follows the gesture; if Ctrl-click is chosen, it reads "Ctrl-click quests to pick them".
- N picked, not yet guiding: `text = "3 picked"`, `tone = "accent"`. `1 picked` for one.
- Guiding: `text = "3 picked · guiding nearest first"`, `tone = "accent"`. After a quest is finished: `"2 picked · guiding nearest first"`.

### Guide me and Clear picks

One `actions` block after the count line, before the first zone list:

| State | Items |
|---|---|
| 0 picked | `{ key = "guide-me", label = "Pick quests to guide" }`, `{ key = "clear-picks", label = "Clear picks" }`. Both drawn dim (disabled look, upstream). |
| N picked | `{ key = "guide-me", label = "Guide me (3)" }`, `{ key = "clear-picks", label = "Clear picks" }`. Normal buttons. |
| Guiding | Same as N picked, with the count of picks still to do: `"Guide me (2)"` in 12c. Pressing it again re-orders the remaining picks nearest first from where the player is now. |

- Until Twinmap can disable a button, the shippable fallback is: with 0 picked, keep the button labelled `"Pick quests to guide"` in its normal look; a press returns `false, "Pick quests first."`, and Twinmap shows that line under the buttons. Clear picks with 0 picked returns `false, "No picks to clear."`.
- `act("guide-me")`: order the picked quests nearest first from the player's position, make them Questmeister's guided route, send them as the steps of Questmeister's Guide (`me:Guide`, `TwinmapBridge.lua:2962-2971`), and set Next step to the first.
- `act("clear-picks")`: clear every pick, end the picked route if one is running, and return Next step and the Guide to Questmeister's normal dynamic route.
- Like every click, these can take up to about 5 s and wait out combat.

### Next step block while guiding

Same three blocks as v6 (`heading`, `list` `next-step`, `actions` Go). Only the row note changes, to show the place in the picked route:
- 12b: `note = "Turn in · Stormwind City · Picked 1 of 3"`, `value = "+250 XP"`, `tone = "accent"` (blue in the mockup, as in 07 and 11).
- 12c, after quest 1 is done: `what.text = "The Doomed Fleet"`, `note = "Turn in · Wetlands · Picked 2 of 3"`, `value = "+1,200 XP"`.
- `Go` still starts Questmeister's route to the stop.
- The Trip stat follows: `Stop 1 of 3` / `Stop 2 of 3`, with the current quest under it.
- Colour: the design target for the Next step row is blue `#56B4FF`, which needs an upstream Twinmap change. The shipping fallback is the `accent` tone (gold), because panels only take theme tones.

### Twinmap Guide panel

Questmeister's Guide (`me:Guide`) is the Twinmap Guide panel. While a picked route runs:
- `title = "Picked quests · Dynamic route"`, `group = "Quests"`. The band reads `Guide` with `Step 1 of 3` at the right; the line under it reads `QUESTMEISTER  Quests` and `0 done`.
- One step per picked quest, nearest first. `title` = quest name. One line: `kind = "turnin"`, `text = "Turn in · Stormwind City · +250 XP"`. `place` = the turn-in place.
- `live.states`: finished quests `"done"`, the current one `"current"`, the rest `"next"`. `live.current` = the current step number.
- Nearest-first order in the mockups follows the distances shown: The Missing Diplomat (88 yd), The Doomed Fleet (5,180 yd), Southshore (8,057 yd). Example order.
- The current step is drawn in gold by Twinmap (`Guide.svelte` `.step.current`). Blue `#56B4FF` is the design target; gold is the shipping fallback until Twinmap changes.

### Block list and budget

```lua
{ type = "heading", text = "Next step · Dynamic route" },                         -- 1
{ type = "list", key = "next-step", rows = { nextStepRow } },                       -- 2
{ type = "actions", items = { { key = "go-next", label = "Go" } } },               -- 3
{ type = "stats", items = { Level, XP, Ready XP, Trip } },                          -- 4
{ type = "progress", what = "To level 34", progress = { 5030, 58600 } },            -- 5
{ type = "actions", items = { lane buttons } },                                     -- 6
{ type = "text", text = "Showing Turn In · 7 quests", tone = "accent" },            -- 7
{ type = "actions", items = { All zones, Nearby turn-ins } },                       -- 8
{ type = "text", text = "3 picked", tone = "accent" },                              -- 9  new
{ type = "actions", items = {                                                      -- 10 new
  { key = "guide-me", label = "Guide me (3)" },
  { key = "clear-picks", label = "Clear picks" } } },
-- per zone: { type = "list", key = "z-turn-" .. zoneKey, title = zoneName, rows = zoneRows }
```

Fixed blocks go from 8 to 10. With 6 zones that is 16 blocks. Zone cap under the 30-block limit: 20 (down from 22). Buttons and boxes: 3 lane buttons + Go + Guide me + Clear picks + 2 boxes = 8 of 12.

### Click behaviour

| Click | Today | Wanted |
|---|---|---|
| Click a quest row in Twinmap | Shows the place on Twinmap's map. | Unchanged. |
| Shift-click a quest row in Twinmap | Same as click: shows the place on the map. Nothing reaches the addon. | Toggles the pick on that quest, and the row shows `[x]` or `[ ]`. Needs the upstream row-click change. |
| Ctrl-click a quest row in the game | Not used for picking today. | Proposed picking gesture (open decision). |
| Guide me (N) | Works: button click reaches `act`. | Orders picks nearest first and starts the picked route. |
| Clear picks | Works: button click reaches `act`. | Clears picks and ends the picked route. |
| Go | Works. | Starts the route to the current Next step. |

In Questmeister's own in-game windows, shift-click hides a quest (Suppress), or links it in chat when a chat box is open. That is why Ctrl-click is proposed for picking.

### Open decisions

1. **Where picking happens.** Until Twinmap supports row clicks, picking may happen in the in-game quest list instead of the Twinmap panel.
2. **Which gesture picks.** Ctrl-click is proposed, because Shift-click already hides a quest in the game.
3. **Lanes.** Whether the pick markers (`[ ]` / `[x]`) show in all three lanes, or only in Turn In as the mockups show.
4. **Upstream asks (Twinmap).**
   - Row clicks sent to the addon, with the modifier keys held (`shift`, `ctrl`). A list row field such as `act = "pick:<questID>"` would send the row click to the panel's `act`. A plain click could keep showing the place, and the picking gesture would toggle the pick.
   - A disabled field on buttons: `disabled = true` on an action item, drawn with Twinmap's existing `.btn:disabled` look and not clickable.
   - Blue `#56B4FF` instead of gold for the route line, the current Guide step and the next stop. Already known from v6.
   - Optional: a selected state on list rows, a `selected = true` row field drawn as a lit row, so the pick does not have to live in the name text.

### Example values

XP values are Ed's Level 33 data (XP 5,030 / 58,600). XP/min values are examples: The Missing Diplomat 96, The Doomed Fleet 63, Southshore 31, Vahlarriel's Search 74, Wharfmaster Dizzywig 88, Goblin Sponsorship 52. In 12c the XP, Ready XP and progress stay at the Level 33 example values; the live build would update them after the turn-in.

## Known limits

- Addons can't fill Twinmap's Next stop plate. That plate comes from Twinmap's own saved route. Questmeister's Next step is a block on the Questmeister panel, and the Trip Guide is a separate Guide panel.
- Twinmap's saved route and pins in `kept.json` are account-wide. A new character can still see the previous character's Next stop and pins until Twinmap keys that file per character. Questmeister cannot clear or replace that file.
- Twinmap's in-game inbox replays pins at login. That is an upstream bug. A pin the app has already sent can be drawn again after login. `/reload` or a character change does not remove that cached pin. Questmeister does not write the inbox.
- There are no panel sets or workspaces, only an 8-panel limit. Questmeister, Guide, Next stop, and the pin lists all count toward the panels the player adds.
- The route and current-stop color in Twinmap uses theme tones only. There is no blue tone. Accent on the default theme is gold, which is the shipping fallback. Blue `#56B4FF` is the design target and needs an upstream Twinmap change. The in-game route keeps `#56B4FF`.
- The star may draw as a box if the client font has no star glyph. It lives in one constant so it can be removed.
- Twinmap folds a list only when the list has a title. Older serif zone headings do not fold.
- Twinmap notices stop at 100 characters.
- If Questmeister is fully disabled for a character, it cannot replace what Twinmap last received.
- Questmeister trips are session-only. Nearby turn-ins after a reload starts from the saved checkbox, not from the trip that existed before the reload.

## Change log

### Dec 27 2026

- Applied the design rulings: v6/v6b is the current layout, mockup 06 is superseded by v6/v6b, and mockups 07, 08, and 11 are current, pending live review. Recorded blue `#56B4FF` as the design target with the accent tone (gold) as the shipping fallback, the zone cap of 22 (20 with v7), the mode line in place of the v5 spacer, the map layers wording, and `[ Turn In ]` as the active-lane marker.
- Added the v7 multi-select and Guide me design section and mockups 12, 12b, and 12c as a proposal, pending Ed's approval.
- Wrote this Twinmap spec from the 0.3.5.1 review build and the design sources.
- Recorded Next step, Go, foldable zones, mode line, XP per minute, star, one route line, setup nudge, `/qm twinmap`, character rebuild, realm-name wait, and late clicks.
- Recorded the Twinmap limits: Next stop plate, account-wide `kept.json`, inbox pin replay at login, 8-panel limit, theme tones only, and the star as a possible box.

### Dec 26 2026

- 0.3.5.0 added the Questmeister Twinmap panel, Three Lanes switching, All zones, Nearby turn-ins, and the Trip Guide.
- The listing was briefly split into three panels, then restored to one Questmeister panel with lane buttons.
- Twinmap Settings titles for the guide and pin lists were shortened.

### Dec 20 2026 to Dec 25 2026

- No Twinmap panel shipped in 0.3.0.0 through 0.3.4.0. Those releases built the shared quest lists and the in-game route that Twinmap later reused.
