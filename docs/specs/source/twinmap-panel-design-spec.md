# Questmeister Three Lanes panel in Twinmap Forever: layout and UX spec

For: the Twinmap bridge (`TwinmapBridge.lua`), for Ed's approval.
Sources checked on Dec 26, 2026:
- `catubba/twinmap-forever` `main` at `a83a358`: `docs/api.md`, `docs/api/twinmap.lua`, `addon/TwinmapForever/Api.lua`, `app/src/shared/ext.ts`, `app/src/renderer/src/Ext.svelte`, `ui.css`, `themes/*.css`, `Map.svelte`.
- `draper/Questmeister` `main` at `e0c2d4e` (0.3.4.0): `Lanes.lua`, `ZoneFeed.lua`, `QuestLog.lua`, `Panel.lua`, `Navigation.lua`, `TurnIns.lua`.
- No branch or PR in `draper/Questmeister` contains `TwinmapBridge` or `TwinmapAPI` yet, so this spec assumes a new optional file listed last in the `.toc`.

Mockup: `01-twinmap-quest-listing-panel.png`

**Current design (Dec 27, 2026):** the v6/v6b single panel. Top to bottom: Next step with Go, Status/XP (`stats` and `progress`), the lane buttons with the active lane shown as `[ Turn In ]`, the mode line `Showing <Lane> · N quests`, the All zones and Nearby turn-ins checkboxes, and one titled foldable list per zone with XP, XP per minute and ★. Mockup 06 (v5) is superseded by v6/v6b. Mockups 07, 08 and 11 are current, pending live review. The v7 multi-select and Guide me section is a proposal, pending Ed's approval. Sections 2 to 8, the Global vs. Zone Split note, and v2 to v4 are superseded and kept in the [History (superseded)](#history-superseded) appendix at the end.

---

## 1. What TwinmapAPI.v1 actually gives a panel

Twinmap draws every addon panel itself. The addon sends data only: "never frames, textures, HTML or colours" (`docs/api.md`). So this spec sets **field values**, not pixels. Sizes, fonts and colours below describe what Twinmap's own renderer does with those values, taken from `Ext.svelte` and the theme CSS.

### Entry points
| Call | Use |
|---|---|
| `TwinmapAPI.v1` | `nil` when Twinmap is not installed. Return early. |
| `api.Register("Questmeister")` | Returns `me`. The folder name. |
| `me:Panel("three-lanes", def)` | `def`: `title` (required), `build` (required), `about`, `empty`, `act`. |
| `panel:Changed()` | Says the data moved. Free to call. `build` runs at most once a second, only while the panel is open somewhere. |
| `panel:IsShown()` | Skip building when nothing is listening. |
| `api.Has("panel")`, `api.Has("actions")` | Feature checks, better than comparing `api.version`. |
| `.toc` | `## OptionalDeps: TwinmapForever` |

The player adds the panel in the app: Edit layout > Add panel > From your addons. Nothing is built or sent until then.

### Blocks `build` may return
| `type` | Fields (bold = required) | How Twinmap draws it |
|---|---|---|
| `stats` | **`items`**: up to 12 of { **`label`**, **`value`**, `note`, `tone` } | A wrapping row of label-over-value tiles. Value is 19 px semibold (16 px compact). |
| `progress` | **`what`**, **`progress`**, `note`, `tone` | Label left, `n / m` right, a 6 px bar under, a small note under that. |
| `list` | **`key`**, **`rows`**, `title`, `empty` | `title` becomes an uppercase heading with the row count and a fold control. **The player folds it, and the app remembers the fold.** |
| `heading` | **`text`** | Gold heading. |
| `text` | **`text`**, `tone` | A paragraph. |
| `table` | **`key`**, **`columns`**, **`rows`**, `title`, `empty` | Not used here. |
| `actions` | **`items`**: { **`key`**, **`label`**, `check`, `on` } | Buttons, then boxes. Shown only when the panel has `act`. |

### A row of a list
| Field | Meaning and rendering |
|---|---|
| **`key`** | Stable identity (quest ID). Up to 40 characters. Only changed rows are resent, so keys must not be positions. |
| **`what`** | The name. A string, or `{ quest = id, text = "Title" }`. A quest value shows its `text`; without `text` it shows "Quest <id>". Quests get **no icon**. |
| `count` | "x3" after the name. Not used. |
| `value` | Right-aligned value. |
| `progress` | `{ have, need }`: "6 / 10" at the right plus a 2 px fill line along the bottom of the row. |
| `note` | One short grey line under the name. Beside the name when the panel is 420 px or wider. |
| `tone` | `"good"`, `"warn"`, `"bad"`, `"dim"`, `"accent"`. Colours the note if there is one, else the right value, else the name, and draws a 3 px bar at the left edge of the row. `"dim"` greys the whole row. |
| `done` | `true`: green tick at the right, name dimmed. |
| `place` | `{ map = uiMapID, x = 0..1, y = 0..1 }`. **The row becomes a button: a click shows the place on Twinmap's map.** Twinmap also adds the distance and a direction arrow at the right, worked out in the app. |
| `group` | Rows with the same `group` sit under that heading, in the order the groups first appear. **Group headings are labels only. They do not fold.** |

### Limits (from `docs/api.md`, same numbers in `ext.ts`)
| | |
|---|---|
| Panel | 30 blocks, 200 rows per list, 12 buttons and boxes, 24 KB |
| Link | About 2 KB a second shared by all addons. First send is whole, then only changed rows. Nothing is sent during combat. |
| `build` | At most once a second, 5 ms budget. |
| Clicks | The game reads the app every 5 s (1.5 s in a dungeon), so a button click takes up to about 5 s. A click during combat waits for combat to end, up to a minute, then is dropped. |
| Text | 60 characters for a title, label, stat note or `group`; 200 for a note; 600 for a `text` block. |
| Over a limit | The panel is cut and says so at its foot. It does not disappear. |

### Host behaviour that shapes the layout
- **Wide panels:** lists that follow each other are set side by side in **two** columns when the panel is 640 px or wider (`Ext.svelte`, `.pair`). Three lists would split 2 + 1.
- **Stale data:** when the game is not talking, or during combat, a line under the title says how old the data is. Twinmap writes it; we send nothing.
- **Titles:** the panel band shows the panel title and "Questmeister".
- **Colours are the theme's.** Default theme `twinmap`: ground `#211b16` to `#15110e`, text `#f3ead9`, dim text `#b9a88c`, headings `#eacba4`, `good` `#5fe35a`, `warn` `#ffb86b`, `bad` `#ff5a4d`, `accent` = the player's accent (default `#eacba4`). Font: Barlow Semi Condensed, titles in Marcellus.
- **Journey line:** on the map, a walk is a dashed gold line (`Map.svelte`). Panel blocks never draw on the map. Questmeister registers the Trip Pins and Pickup Pins map layers, which Twinmap draws.

---

## v5: Final Shippable Single-Panel Spec (Ed, Dec 26)

**Status: superseded by v6/v6b.** v5 set the single panel with the lane buttons Pick Up | Questing | Turn In. The current layout adds Next step with Go on top, the mode line in place of the v5 spacer, and titled foldable zone lists in place of the serif headings over untitled lists. See v6 and v6b below.

Ed finalized this on the live call. It uses one panel, `me:Panel("three-lanes", { title = "Questmeister", ... })`, and only blocks that Twinmap 1.13 draws today.

Mockup: `06-twinmap-final-single-panel.png` (900×1150, one 410 px panel centered). Superseded by v6/v6b (mockups 07, 08 and 11).

> Note on mockup 06: the lane buttons are drawn as red Twinmap buttons, and the active lane carries a `• ` prefix (`• Turn In`). The current active-lane marker is `[ Turn In ]` (v6b). The red selected-button look is the future target for Twinmap's native lit button state.

Block order, top to bottom:
1. `stats`: Level 33, XP `5,030 / 58,600` (9%), Ready XP `+6,900` (6 checked, `tone = "good"`), Trip `Stop 1 of 1` (The Missing Diplomat, `tone = "accent"`).
2. `progress`: `To level 34`, `{ 5030, 58600 }`.
3. One `actions` block with the three native lane buttons, left to right in Questmeister's classic Three Lanes order: **Pick Up | Questing | • Turn In**. The active lane carries the `• ` prefix, because buttons have no active state of their own.
   - `{ key = "lane-pick", label = "Pick Up" }`
   - `{ key = "lane-quest", label = "Questing" }`
   - `{ key = "lane-turn", label = "• Turn In" }`
4. Spacer: `{ type = "text", text = "\u00A0" }`, meant to add a blank line between the two `actions` blocks. Superseded: the mode line `Showing <Lane> · N quests` (`tone = "accent"`) now sits between the buttons and the checkboxes (v6b).
5. A second `actions` block with two slim checkboxes: `{ key = "scope-global", label = "All zones", check = true, on = ... }` and `{ key = "nearby-turnins", label = "Nearby turn-ins", check = true, on = ... }`.
6. For each zone: `{ type = "heading", text = zoneName }` (bold gold serif, 16 px Marcellus), then an untitled `{ type = "list", ... }`. Zones: Stormwind City, Wetlands, Hillsbrad Foothills, Arathi Highlands, Desolace, The Barrens.
   - Green `Best set` notes on the 6 checked turn-ins: The Missing Diplomat, The Doomed Fleet, Southshore, Vahlarriel's Search, Wharfmaster Dizzywig, Goblin Sponsorship.
   - Craftsman's Writ: Explosive Sheep has unknown XP, so its value is left out. No `? XP`.

Block budget: 5 fixed blocks + 2 per zone. Six zones = 17 blocks, and 13 zones = 31, which is one over the 30-block cap. Cap at 12 zones (29 blocks) when the spacer is a block of its own.

**Caveat on the spacer (checked in Twinmap 1.13 source):** the app reads a `text` block with `said(...)`, which trims the string, and JavaScript's `trim()` removes `\u00A0`. A text of only `\u00A0` comes back empty, the required `text` field fails, and the block is dropped (`blockOf(b) ?? {}`). So the nbsp spacer adds no gap in Twinmap 1.13. The mockup draws the requested ~19 px gap anyway. A text holding only `\u200B` (zero-width space) survives `trim()` and would draw a blank line of 6 + 21 + 6 = 33 px, but that is a workaround and has not been tested in the live app. Without any spacer, the two `actions` blocks already sit 8 px + 8 px of padding apart.

## v6 Phase 2: Next Step, collapsible sections, next-stop colour (first usable set, Dec 27)

Source files: Twinmap 1.14.0 (`v1.14.0` tag), saved under `src/main/`. Questmeister `main`, saved as `qm-main/TwinmapBridge.lua`. The XP, XP-per-minute and star rows come in a second pass.

### API finding: can an addon fill Twinmap's Next stop panel? No.

- The addon surfaces are `me:Panel`, `me:Feed`, `me:Guide`, `me:Marks` and `me:Notice` (`docs_api_twinmap.lua:189-210`). None of them is a route or next-stop surface.
- The Next stop band draws a `Route` and a `Band` (`app_src_renderer_src_NextStop.svelte:24-25`). The band shows the stop name, "n of of", distance, direction and minutes (`app_src_shared_route.ts:159-173`). That route is Twinmap's own route of stops, not guide data.
- The guide path feeds the **Guide panel**: Twinmap already reads the guides of several other addons by itself, through this same surface (`docs_api.md:93`; `me:Guide` at `docs_api_twinmap.lua:197-199`). Questmeister already registers one: `me:Guide(GUIDE_KEY, ...)` with `Bridge.buildGuide()` (`qm-main/TwinmapBridge.lua:2000-2004`, `228`).
- So the shippable Next Step is the top block of the Questmeister panel. The Next stop panel version is a future upstream ask (`10-twinmap-phase2-next-stop-future.png`).

### Next Step block (shippable), mockups 07 and 07b

The heading reads **"Next step · Dynamic route"**, as drawn in the mockups and in the v6b block list.

```lua
{ type = "heading", text = "Next step" },
{ type = "list", key = "next-step", rows = {
  { key = "next", what = { quest = qid, text = "The Missing Diplomat" },
    note = "Turn in · Stormwind City", value = "+250 XP",
    place = { map = 1453, x = ..., y = ... } },   -- place adds the distance and arrow
} },
{ type = "actions", items = { { key = "go-next", label = "Go" } } },
-- then the v5 blocks: stats, progress, lane buttons, checkboxes, zones
```

- "Dynamic route" sits beside "Next step" in the heading in the mockup. A `heading` is one plain text, so it can be part of that text. It labels Questmeister as an optimizer-driven route beside the human-written guides.
- `Go` calls `act("go-next")`, and Questmeister starts its route to the stop, the same as its in-game next step. Like every click, it can take about 5 s and does not run in combat.
- Block budget: v5 used 3 fixed blocks plus 2 per zone (no spacer, since the nbsp spacer is dropped). Next Step adds 3, so 6 + 2 per zone. 12 zones = 30, which is exactly the cap.

### Collapsible sections, mockups 08, 08b and 09

- Only a list or table **with a `title`** folds. Its title is drawn as `.lt` with the row count and a plus/minus icon (`app_src_renderer_src_Ext.svelte:199-203`). The fold is stored per panel and list key in `localStorage` (`:2-13`), so a stable per-zone `key` keeps each zone's fold. `docs_api.md:243` says the same.
- `heading` blocks, `group` labels and the panel title (on desktop) do not fold. Folds cannot nest: a folded list hides only its own rows.
- **Collapsible zones (08):** keep the lane buttons, and make each zone a titled list: `{ type = "list", key = "z-turn-" .. zoneKey, title = zoneName, rows = ... }`. The zone title becomes `.lt` (13 px bold uppercase gold) instead of the approved serif `heading`. That is the trade for folding.
- **Collapsible lanes (09, dropped in v6b):** one titled list per lane, `{ title = "Turn In" }`, `{ title = "Questing" }`, `{ title = "Pick Up" }`, with zones as `group` labels (13 px gold at 85%). This replaces the lane buttons. The Questing 10 and Pick Up 14 counts in 09 are carried from the v4 example, not live data.
- Wide panels: lists that follow each other are grouped (`Ext.svelte:113-120`) and set side by side at 640 px and up (`:813-820`). Titled zone lists follow each other, so at 680 px they would form two columns. At the time of v6, **mockup 08b did not draw that pairing**; it showed one column. To keep one column, put a block that is not a list between zones, which costs blocks, or accept two columns. v6b accepts the two-column layout, and 08b was re-rendered with it.

### Next-stop colour

The brief asks for the active or next stop in blue `#56B4FF`, never gold, and the route line in `#7CC8FF` with a `#0A1424` outline. Addons cannot set colours: a row's `tone` is one of `"good"`, `"warn"`, `"bad"`, `"dim"`, `"accent"` (`docs_api_twinmap.lua:28`), and the theme picks the colour. `accent` is the gold `#eacba4`. There is no blue tone, and no addon control over the route line. The mockups draw the blue as the design target. Getting it on screen needs a Twinmap change. The shipping fallback for the Next step row and the current Guide stop is the `accent` tone (gold), because panels only take theme tones.

### Mockups

- `07-twinmap-phase2-next-step.png`: 900×1280, 410 px panel, Next Step on top. Current, pending live review (Next step on top). Its serif zone headings were replaced by the titled foldable lists in 08 and 11.
- `07b-twinmap-phase2-next-step-wide.png`: 1000×1280, 680 px panel.
- `08-twinmap-phase2-collapsible-zones.png`: 1400×1300, all zones open, and three zones folded.
- `08b-twinmap-phase2-collapsible-zones-wide.png`: 1100×1300, 680 px.
- `09-twinmap-phase2-collapsible-lanes.png`: 900×1300, stacked lanes, Questing and Pick Up folded. Dropped in v6b.
- `10-twinmap-phase2-next-stop-future.png`: 900×520, Next stop panel concept, upstream ask.

## v6b: Decisions, active-lane marker, XP per minute and star (Dec 27)

**Status: current design, pending live review** (mockups 07, 08 and 11).

### Decisions

- Use collapsible zones (08) and keep the lane buttons.
- At 640 px and up, accept Twinmap's native two-column layout.
- Drop 09 (collapsible lanes). The file stays on disk but is not part of the design.
- `Go` starts Questmeister's route to the stop.

### Active lane marker

- Twinmap's Marcellus font has no `▸` (U+25B8) or `◂` (U+25C2). Checked in `Marcellus-Regular.ttf`: neither glyph is in its character map, and `[` and `]` are. So the active button label is **`[ Turn In ]`**, not `▸ Turn In ◂`. Buttons use Marcellus (`--display`).
- Labels: `Pick Up`, `Questing`, `[ Turn In ]`. For the other lanes the active label is `[ Pick Up ]` or `[ Questing ]`. This replaces the faint `• ` prefix (`ACTIVE_MARK`, `qm-main/TwinmapBridge.lua:550`).
- Mode line directly under the button row, before the checkbox block: `{ type = "text", text = "Showing Turn In · 7 quests", tone = "accent" }`. Other lanes: `Showing Questing · N quests`, `Showing Pick Up · N quests`. A `text` block is one paragraph (`Ext.svelte` `.text`, padding 6 px 16 px), and `accent` colours it gold (`Ext.svelte` `.text.tone`). A `stats` block would draw a label and a big value, which is heavier than needed. The mode line replaces the v5 spacer between the buttons and the checkboxes.

### Block lists and counts

Collapsible zones with Next Step, mode line, XP per minute and star:

```lua
{ type = "heading", text = "Next step · Dynamic route" },                         -- 1
{ type = "list", key = "next-step", rows = { nextStepRow } },                       -- 2
{ type = "actions", items = { { key = "go-next", label = "Go" } } },               -- 3  Go starts Questmeister's route
{ type = "stats", items = { Level, XP, Ready XP, Trip } },                          -- 4
{ type = "progress", what = "To level 34", progress = { 5030, 58600 } },            -- 5
{ type = "actions", items = {                                                      -- 6
  { key = "lane-pick",  label = "Pick Up" },
  { key = "lane-quest", label = "Questing" },
  { key = "lane-turn",  label = "[ Turn In ]" } } },
{ type = "text", text = "Showing Turn In · 7 quests", tone = "accent" },            -- 7
{ type = "actions", items = {                                                      -- 8
  { key = "scope-global", label = "All zones", check = true, on = true },
  { key = "nearby-turnins", label = "Nearby turn-ins", check = true, on = true } } },
-- per zone, one block:
{ type = "list", key = "z-turn-" .. zoneKey, title = zoneName, rows = zoneRows },
```

| Layout | Fixed blocks | Per zone | 6 zones | Zone cap under 30 |
|---|---|---|---|---|
| Collapsible zones (08, 08b, 11, 11b), current | 8 | 1 titled list | 14 | 22 (20 with v7's two fixed blocks) |
| Serif zone headings (07, 07b), superseded by the titled foldable lists | 8 | 2 (heading + untitled list) | 20 | 11 |

### XP, XP per minute and star

Row fields used (`docs/api/twinmap.lua:31-41`): `what`, `value`, `note`, `tone`, `place`. No colours, no HTML.

- XP stays in `value`: `+250 XP`, `+1,200 XP`, and so on, Ed's Level 33 numbers. Craftsman's Writ: Explosive Sheep has no XP, so no value and no XP/min.
- XP per minute goes in `note`, after `Best set`: `note = "Best set · 96 XP/min"`. A row with no Best set would use `note = "96 XP/min"`. Putting it in `value` beside the XP would crowd the distance on the right.
- Star: `what = { quest = qid, text = "★ The Missing Diplomat" }`. `text` is shown when given (`ExtValue.svelte:42`). ★ (U+2605) is not in Barlow Semi Condensed or Marcellus, so it is drawn from a fallback font. Check it on Ed's machines.
- Tone stays as before: `good` for Best set rows, which colours the note green, so the XP/min in that note is green too.

Field name and format in the optimizer:
- `xpPerMin = minutes > 0 and xp / minutes or 0` (`Questmeister/Logic/Estimate.lua:530`).
- Zone Feed shows it as `string.format("%d XP/min", math.floor(xpPerMin + 0.5))` (`Questmeister/ZoneFeed.lua:613` and `701`). The panel should use the same whole-number `N XP/min` format.

**Example values:** no Level 33 optimizer output for these turn-ins was available. The XP/min figures in 11 and 11b are examples: The Missing Diplomat 96, The Doomed Fleet 63, Southshore 31, Vahlarriel's Search 74, Wharfmaster Dizzywig 88, Goblin Sponsorship 52. The ★ on The Missing Diplomat follows from those example values. The mockup legend says so.

### Wide panels

At 680 px the titled zone lists form two columns: Stormwind City, Wetlands and Hillsbrad Foothills on the left; Arathi Highlands, Desolace and The Barrens on the right. Each column is about 340 px. Because the panel is over 420 px, the note sits beside the name (`Ext.svelte:735`), so in the left column names and notes are cut with an ellipsis: "The Missing …", "Best se…", "31 XP…". The right column fits, except where a note is long. Seen in 08b and 11b. This is Twinmap's native layout, accepted by decision, but the cut text is worth a look.

### Mockups

- `07-twinmap-phase2-next-step.png`, `07b-twinmap-phase2-next-step-wide.png`: re-rendered with `[ Turn In ]` and the mode line.
- `08-twinmap-phase2-collapsible-zones.png`, `08b-twinmap-phase2-collapsible-zones-wide.png`: re-rendered with `[ Turn In ]` and the mode line; 08b now shows the two-column layout.
- `11-twinmap-phase2-xp-star-collapsible-zones.png`: 1400×1300, two 410 px panels, all open and two zones folded, with XP, example XP/min and ★.
- `11b-twinmap-phase2-xp-star-wide-two-column.png`: 1100×1300, 680 px, two columns.

Mockups 07, 08 and 11 are current, pending live review. Mockup 06 (v5) is superseded by v6/v6b.

## v7 Multi-select + Guide me (Ed, Dec 27, 3:12 PM call)

**Status: proposal, pending Ed's approval.** Nothing visual from this section is installed until Ed approves the mockups.

Ed asked for multi-select quests and a **Guide me** button in the Questmeister panel, building on the v5/v6b single panel. The player picks several quests in the quest list. **Guide me** sends them to the Twinmap Guide in nearest-first order. As each one is finished, the next moves up into Next step. Ed's request named shift-click as the picking gesture; which gesture picks is an open decision (see Open decisions).

Sources checked on Dec 27, 2026: Twinmap `origin/main` at `6577538` (1.14.0; the panel, row and button code is unchanged from the `src/main/` copy), and Questmeister `main` at `32f02b6` (`Questmeister/TwinmapBridge.lua`).

Mockups (1400 px wide, 410 px panels, same pipeline, fonts and colours as 06 and 11):
- [`12-twinmap-multiselect-picking.png`](../mockups/12-twinmap-multiselect-picking.png): nothing picked (Guide me disabled) beside 3 picked (Guide me enabled).
- [`12b-twinmap-multiselect-guide-active.png`](../mockups/12b-twinmap-multiselect-guide-active.png): after Guide me (3). Questmeister panel and Twinmap Guide panel, stop 1 of 3.
- [`12c-twinmap-multiselect-advanced.png`](../mockups/12c-twinmap-multiselect-advanced.png): The Missing Diplomat turned in. The Doomed Fleet has moved up into Next step, stop 2 of 3.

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

---

## History (superseded)

These sections describe earlier layouts: the v1 stacked lanes with no buttons, the two-panel Global vs. Zone split, the v2 narrow vertical panel, the v3 three-panel zero-button tabs, and the v4 single-panel zero-button layout. They are kept for reference only. The current design is v6/v6b above, and v7 is a proposal pending Ed's approval.

## 2. Structure: level-up strip on top, then three lanes

```
[ band: Quest Listing ...................... Questmeister ]
  stats     Level | XP | Ready turn-in XP | Trip
  progress  To level 31        18,420 / 31,800
            note: Best set ... / LEVEL-READY ...
  list turn     TURN IN    n     (zone groups by turn-in zone)
  text          Route: stop 1 of 3 ...          <- only while a trip exists; also keeps the lanes stacked
  list quest    QUESTING   n     (zone groups by quest log zone)
  text          " "                              <- keeps the lanes stacked on wide panels
  list pick     PICK UP    n     (zone groups, current zone first)
```

**Level-up strip: pinned at the top, above the three lanes.** `stats` and `progress` are not lists, so they are never folded and never moved into the column layout. Level, XP, ready XP and trip state are read first, the same job the Turn In footer does in the game (`NAV.TL.buildFigures`, `NAV.levelText`).

| stats item | label | value | note | tone | Source |
|---|---|---|---|---|---|
| 1 | `Level` | `st.level` | | | `NAV.stripState` |
| 2 | `XP` | `"18,420 / 31,800"` | percent, e.g. `"58%"` | | `st.xp`, `st.xpMax` |
| 3 | `Ready XP` | `"+4,650"` | `"3 checked"` | `good` when checked XP reaches the target | `st.checkedXP`, `st.checkedN` |
| 4 | `Trip` | `"Stop 1 of 3"` or `"None"` | first stop title, up to 60 characters | `accent` while a trip exists | `NAV.trip.stops`, `NAV.trip.levelAt` |

`progress`: `what = "To level 31"` (`"To two levels"` when `st.nextCap`), `progress = { st.xp, st.xpMax }`, `note` = `NAV.levelText(st)` with the colour codes removed, plus the Best set sentence from `NAV.paintStripText` when it fits in 200 characters. `tone = "good"` when `NAV.levelText` says LEVEL-READY, otherwise no tone.
Max level (`st.status == "max"`): `progress` is left out and the stats note says "Max level". XP unreadable: leave `progress` out, `XP` value `"?"`.

### Lane order: Turn In, Questing, Pick Up
Chosen over the in-game left-to-right order (Pick Up, Questing, Turn In) because the panel is a vertical stack:
1. Turn In follows straight on from the level-up strip, which is about turn-in XP. The ready quests and the XP they give read as one unit.
2. Turn-in ready is the most valuable thing to act on, so it sits highest.
3. Questing is current work, Pick Up is future work, so they follow in that order.
The lane titles are the same words as in the game, so nothing has to be relearned.

### Keeping the lanes stacked
Because consecutive lists go side by side at 640 px and wider, put one `text` block between lanes. Between Turn In and Questing, use it for the route line when a trip exists (`"Route: stop 1 of 3, Elixir of Pain. Level up at stop 2."`, `tone = "accent"`). Otherwise, and always between Questing and Pick Up, send `text = " "`. A single space passes the validator, which only drops empty strings, and draws as an empty paragraph of about 21 px. This is a rendering side effect, not a documented spacer, so check it in the app once. If it ever stops working the panel still reads correctly, only in columns.

---

## 3. Rows, groups and status colours

### Turn In (`key = "turn"`, title `"Turn In"`)
- Source: ready rows, `questReadyForTurnIn(row)`, grouped by `QM.TurnGroups.build(...)`: the zone where each quest is turned in, the player's zone first, then by travel minutes.
- `group`: zone name, with the travel note when known: `"Hillsbrad Foothills · here"`, `"Alterac Mountains · ~6 min"`. Group headings do not fold, so this note replaces the in-game header's right-hand travel note.
- `what`: `{ quest = qid, text = title }`.
- `value`: `"+975 XP"`, or `"? XP"`.
- `note`: `TG.subLine(e)` (NPC and town), shortened. Prefixes, in priority order: `"Active stop · "`, `"Stop 3 · "`, `"Best set · "`.
- `place`: `e.place.dest` (`{ map, x, y }`, 0..1). Leave it out when the spot is unknown.

### Questing (`key = "quest"`, title `"Questing"`)
- Source: `QM.prepareQuestLogGroups()` groups, rows that are **not** ready for turn-in, same as `NAV.TL.paintQuest`. Keep the pinned Attunements and Dungeons groups as their own `group` names (`"Attunements"`, `"Dungeons"`) above the zones when they have rows.
- `group`: `g.zone`, current zone first.
- `progress`: the summed objective counts behind `NAV.TL.progress(row)`, as `{ have, need }`. For event-like objectives with no count, leave `progress` out and put the short objective text in `note`.
- `note`: first unfinished objective text, or `"Active stop · ..."`.
- `place`: `NAV.objectiveStop(row, here)` gives `{ map, x, y }` (0..1).

### Pick Up (`key = "pick"`, title `"Pick Up"`)
- Source: `ZoneFeed` picks as merged by `prepareQuestLogGroups`: `g.recs` entries without `turnin`. Keep the Zone Feed caps: 8 for the current zone, 3 per other zone, 4 other zones. Dungeon picks go under group `"Dungeons"`.
- `group`: zone name; current zone first, then Zone Feed order.
- `value`: `"+875 XP"`, with `~` when estimated.
- `note`: `"#1 · ~7 min"`, from `rec.rank` and `rec.minutes`. Add `"Elite"` when `rec.isElite`.
- `place`: `NAV.TL.giverPoint(rec)`, which already turns the giver's map percent into 0..1.

### Status colours
| State | Fields | Seen as (default theme) |
|---|---|---|
| Active stop (first trip stop) | `tone = "accent"`, note starts `"Active stop · "` | Accent left bar, accent note. Matches the gold journey line on the map without adding a new colour. |
| Later trip stop | no tone, note starts `"Stop n · "` | Grey note. |
| Turn-in ready | `tone = "good"` | Green left bar, green XP value. |
| Turn-in ready and in Best set | `tone = "good"`, note starts `"Best set · "` | Same green, words say why. |
| In progress | no tone, `progress = { have, need }` | Normal text, count and bottom fill line. |
| Objectives done | `done = true` only if a quest is complete but not classed ready. Normally such quests are in Turn In. | Green tick, dimmed name. |
| Pick Up | no tone | Normal text. |
| Elite pick or elite quest | `tone = "warn"` | Amber left bar and note. |
| No known location | `tone = "dim"`, note ends `" · no location"`, no `place` | Grey row, not clickable. |
| Level-ready (strip) | progress `tone = "good"` | Green numbers. |

Do not use `bad` (red). Nothing in the three lanes is an error, and red is kept free for Twinmap's own warnings.

`value` and `progress` share the right side with the distance Twinmap adds for rows with `place`. Keep `value` short (`"+1,250 XP"` at most) so the distance stays on one line in a 320 to 420 px panel.

---

## 4. Action buttons: use 0 of 12

Decision: **no `actions` block and no `act` function in v1.**

Why:
- A button click takes up to about 5 s to reach the game, and a click during combat can be dropped after a minute. A row with `place` pans the map inside the app, straight away, with no trip to the game.
- Every candidate action is either already covered or not worth a slow round trip:
  - "Show on map": covered by `place` on each row.
  - "Set route target" / "Track": would change the in-game route from the second screen after a delay, and could surprise the player mid-route. Questmeister already routes from clicks in the game.
  - "Refresh": not needed. `Changed()` keeps the panel current.
  - "Show elite quests": a box would work, but it is a setting that belongs in the game.
- No `act` means Twinmap shows no buttons, and the 12-slot budget stays untouched.

Later, only if Ed asks: one box, `{ key = "elites", label = "Show elite quests", check = true, on = ... }`, 1 of 12 slots. It is not time-critical, so the delay is acceptable.

---

## 5. Payload and bandwidth

- **Blocks:** 3 lists + 2 strip blocks + up to 2 separators = 7 of 30.
- **Row caps:** Turn In all ready quests (log holds about 20 to 25). Questing all visible log quests. Pick Up at most 8 + 4 × 3 = 20, the Zone Feed caps. Worst case about 70 rows, far below 200 per list.
- **Text rules:** quest titles as the game gives them. Notes at most about 48 characters, cut with `ZF.truncate`. No distances in notes, because Twinmap adds them. No colour codes, textures or links; Twinmap strips them anyway.
- **Size estimate:** a row is about 110 to 170 bytes. A full panel is about 8 to 11 KB on first send, under half of 24 KB.
- **Cadence:** call `panel:Changed()` on quest log changes, quest accepted or turned in, XP change, level up, zone change, trip selection change, and suppression changes. Do **not** call it on player movement: Twinmap works out distances itself. Do not call it on a timer.
- **Diff hygiene:** row keys are quest IDs (`"t:"`/`"q:"`/`"p:"` prefixes are not needed, keys only need to be unique within a list). Round `minutes` to whole minutes so small changes do not resend rows. `build` returns a new table every time.
- **Combat:** Twinmap holds updates until combat ends. The Zone Feed already returns its cached result in combat. Build from cached data; do not start new route calculations inside `build`.

---

## 6. Map and journey line

- A click on a row with `place` shows that spot on Twinmap's 2D/3D map. It is local to the app and instant. This is the panel's only interaction in v1.
- The active stop row uses `accent`, the same family as the dashed gold journey line, so the eye links the row to the line.
- The Trip stat and the route line name the first stop, so the panel says where the journey line leads.
- `me:Marks` could add a Questmeister layer of pins, and `me:Guide` could show the trip as guide steps. Neither is part of this panel. Treat both as optional later work.
- Not supported by `TwinmapAPI.v1`: custom row colours, badges or icons of our own, highlighting a map pin from the panel, folding zone groups, a three-column layout, or sticky lane headers. None of these are assumed.

---

## 7. Empty and edge states
| Case | Panel |
|---|---|
| Questmeister has nothing yet | `build` returns `{}`; panel `empty = "Questmeister has no quests to show yet."` |
| Zone Feed still loading | Pick Up list with no rows, `empty = "Zone Feed is reading Questmeister's quest list."` |
| Nothing ready to turn in | Turn In `empty = "Nothing ready to turn in."` |
| No quests in progress | Questing `empty = "No quests in progress."` |
| No picks | Pick Up `empty = "No pickups found nearby."` |
| No trip | Trip stat `"None"`; no route line. |
| Elites hidden in the game | Same rows hidden as in the game's lanes. |
| Twinmap missing | Bridge returns at once; Questmeister unchanged. |

---

## 8. Example payload (Lua, real `TwinmapAPI.v1` fields)

Illustrative values. Field names and shapes are from `docs/api.md`.

```lua
local api = TwinmapAPI and TwinmapAPI.v1
if not api then return end
local me = api.Register("Questmeister")
if not me then return end

local panel = me:Panel("three-lanes", {
  title = "Quest Listing",
  about = "Questmeister's Three Lanes: Turn In, Questing and Pick Up, with the level-up strip.",
  empty = "Questmeister has no quests to show yet.",
  build = function()
    -- st = NAV.stripState, trip = NAV.trip. Build fresh tables on every call.
    return {
      { type = "stats", items = {
        { label = "Level", value = 30 },
        { label = "XP", value = "18,420 / 31,800", note = "58%" },
        { label = "Ready XP", value = "+4,650", note = "3 checked", tone = "good" },
        { label = "Trip", value = "Stop 1 of 3", note = "Elixir of Pain", tone = "accent" },
      } },
      { type = "progress", what = "To level 31", progress = { 18420, 31800 },
        note = "Level-ready: 1,270 to spare. Best set (3 quests) +4,650.", tone = "good" },

      { type = "list", key = "turn", title = "Turn In", empty = "Nothing ready to turn in.", rows = {
        { key = 545, what = { quest = 545, text = "Elixir of Pain" }, value = "+975 XP",
          note = "Active stop · Stanley · Tarren Mill", tone = "accent",
          group = "Hillsbrad Foothills · here", place = { map = 1424, x = 0.326, y = 0.352 } },
        { key = 522, what = { quest = 522, text = "Syndicate Assassins" }, value = "+1,250 XP",
          note = "Best set · Magistrate Henry Maleb · Southshore", tone = "good",
          group = "Hillsbrad Foothills · here", place = { map = 1424, x = 0.489, y = 0.587 } },
      } },

      { type = "text", text = "Route: stop 1 of 3, Elixir of Pain. Level up at stop 2.", tone = "accent" },

      { type = "list", key = "quest", title = "Questing", empty = "No quests in progress.", rows = {
        { key = 556, what = { quest = 556, text = "Stone Tokens" }, progress = { 6, 10 },
          note = "Stop 2 · Weathered stone tokens",
          group = "Hillsbrad Foothills", place = { map = 1424, x = 0.352, y = 0.604 } },
        { key = 546, what = { quest = 546, text = "Souvenirs of Death" }, progress = { 17, 30 },
          note = "Hillsbrad human skulls",
          group = "Hillsbrad Foothills", place = { map = 1424, x = 0.441, y = 0.419 } },
      } },

      { type = "text", text = " " },

      { type = "list", key = "pick", title = "Pick Up", empty = "No pickups found nearby.", rows = {
        { key = 536, what = { quest = 536, text = "Down the Coast" }, value = "+875 XP",
          note = "#1 · ~7 min", group = "Hillsbrad Foothills",
          place = { map = 1424, x = 0.514, y = 0.586 } },
        { key = 544, what = { quest = 544, text = "Prison Break In" }, value = "+980 XP",
          note = "#2 · ~9 min", group = "Hillsbrad Foothills",
          place = { map = 1424, x = 0.489, y = 0.587 } },
      } },
    }
  end,
})

-- From Questmeister's existing refresh points (quest log, XP, zone, trip changes):
-- panel:Changed()
```

Map IDs and coordinates in the example are placeholders for layout only. Use the real `uiMapID` and 0..1 coordinates from Questmeister's stops.

### Implementation gotchas
1. `place` in Lua is 0..1. Twinmap converts to percent itself (`Api.lua`, `Place`). Zone Feed giver spots are in percent: use `NAV.TL.giverPoint(rec)`.
2. Coordinates outside 0..1 are dropped silently, and the row loses its click.
3. `{ quest = id }` without `text` shows "Quest <id>". Always give `text`.
4. Group headings cannot fold. Keep lists short with the row caps instead.
5. List titles fold, and the app remembers the fold per list.
6. Consecutive lists go into two columns at 640 px and wider. Keep the separator `text` blocks.
7. `false` equals a missing field, so `tone = ready and "good"` is fine.
8. `v1` is beta: names may still change until it is declared final.

---

## Global vs. Zone Split (Dec 26 update)

**Recommended UX: Option 1 — Two native `TwinmapAPI.v1` panels** (canonical pattern in `TwinmapForever_Example/Example.lua`).

Why Two Panels beats a 1-panel toggle:
- **Instant switching (0 s) & works in combat:** Switching between Zone and Global happens locally inside Twinmap with zero ~5 s round-trip latency and no dropped clicks in combat.
- **Second-screen flexibility:** Ed can tab between them or dock both side-by-side.
- **Zero action-button slots used (`0 / 12`)** and smaller per-panel payloads (~3–4 KB Zone, ~7–10 KB Global; both well under 24 KB).

### Panel 1: `me:Panel("zone-quests", { title = "Zone Quests", … })`
- **Level-up strip (pinned top):** `stats` (`Level`, `XP`, `Ready XP`, `Trip`) + `progress` (`To level N` + level-ready / Best set note).
- **Turn In:** ready turn-ins in the current zone only (sorted with Active Stop first, then Best set).
- *`text` separator* (active route summary line when a trip exists, else single space).
- **Questing:** current-zone quests from `QM.prepareQuestLogGroups()`.
- *`text` separator*.
- **Pick Up:** current-zone `ZoneFeed.lua` picks only (cap 8).
- **Empty state:** `"No quests in <Zone>. Switch to Global Quests to see other zones."`
- **Status tones:** unchanged (`accent` = active stop, `good` = turn-in ready / Best set, neutral + `progress` = in progress, `warn` = elite, `dim` = no location).

### Panel 2: `me:Panel("global-quests", { title = "Global Quests", … })`
- **Global summary strip (pinned top):** `stats` (`Level`, `Ready XP` across all zones, `Quest Log` e.g. `14 / 20`, `Zones` e.g. `4`) + `progress` (`To level N`).
- **Turn In:** all ready turn-ins across all zones, `group` by turn-in zone with travel time (`Hillsbrad Foothills · here`, `Alterac Mountains · ~6 min`), current zone first.
- *`text` separator* (route summary line).
- **Questing:** all active quests across all zones from `QM.prepareQuestLogGroups()`, `group` by zone, current zone first.
- *`text` separator*.
- **Pick Up:** `ZoneFeed.lua` picks across zones (`group` by zone; cap 8 current zone + 3 each for up to 4 other zones).

### Fallback (if Ed explicitly prefers Option 2: Single Panel with Toggle)
- Keep one `me:Panel("three-lanes", { title = "Quest Listing", … })` and spend **1 of 12** action slots on a `checkbox` right under the level-up strip: `key = "scope_global"`, `label = "Show all zones (Global)"` (default `false` = Zone only).
- Trade-off to note for Ed: toggling takes up to ~5 s and pauses during combat.


---

## v2: Narrow Vertical Single-Lane Panel (Ed's direction, Dec 26 voice call)

This section replaces the v1 layout in sections 2 to 5 and the "Global vs. Zone Split" note above. Row fields, tones and limits from section 1 still apply.

Checked for v2: `docs/api.md`, `Ext.svelte`, `shared/ext.ts` and `ui.css` are identical in tag `v1.13.0` (the version Ed reviewed) and current `main` (`b7f21c4`, release 1.14.0). PR #18 (`cursor/twinmap-forever-bridge-727e`) already has `Questmeister/TwinmapBridge.lua`, panel key `"three-lanes"`, title `"Questmeister"`, with all three lanes stacked and no `act`.

Mockups:
- `02-twinmap-vertical-narrow-panel.png` (1920×1200): map on the left, 390 px panel on the right, Turn In · Global.
- `02b-twinmap-vertical-states.png` (1920×1080): (A) Turn In · Global, (B) Questing · Zone (Duskwood), (C) Pick Up · Global.

### v2.1 Goals
- One narrow vertical panel, about 380 to 400 px wide, docked on the right. The map keeps about 78 to 80% of a 1920 px screen (390 / 1920 leaves 79.7%).
- 390 px is well under Twinmap's 640 px breakpoint, so the panel is always a single vertical column.
- Only one lane is shown at a time. The lane and the Zone / Global scope are chosen with buttons at the top.

### v2.2 The `actions` block, as Twinmap renders it
Schema (`docs/api.md`, `ext.ts`):
```lua
{ type = "actions", items = {
  { key = "lane-turn", label = "Turn In" },              -- button
  { key = "scope-zone", label = "Zone", check = true, on = false }, -- checkbox
} }
```
- `key` (required): unique across the whole panel, not just the block. A repeated key is dropped.
- `label` (required): up to 60 characters.
- `check = true`: draws a checkbox instead of a button. `on = true` ticks it.
- At most 12 buttons and boxes per panel, counted across all `actions` blocks.
- The panel needs `act = function(key, on)`, otherwise no buttons are shown.

Renderer (`Ext.svelte`, `ui.css`):
- Buttons come first on a wrapping row (`flex-wrap: wrap`, 8 px gap). Checkboxes come after them, **each on its own full-width line**. So a checkbox cannot sit beside the lane buttons. Use buttons for Zone / Global.
- A button is 28 px tall, with 12 px side padding, in Marcellus 14 px, red with a bronze edge.
- **Buttons have no active or selected state.** `Ext.svelte` never sets `aria-pressed`, and the API has no field for it. While a click is waiting, the button shows animated dots and ignores further clicks.
- Button widths measured in Marcellus 14 px: Turn In 70, Questing 82, Pick Up 72, Zone 59, Global 65 px.
- Inside a 390 px panel (358 px of content width), all five buttons need 380 px, so they wrap. With one `actions` block the wrap falls badly: Turn In, Questing, Pick Up and Zone on the first line, Global alone on the second.
- **Decision: two stacked `actions` blocks.** The first holds the three lane buttons, the second holds Zone and Global. Each block lays out its own row, so the pairing holds at any width from 380 to 400 px. Both blocks count toward the same 12-slot limit.

Active choice: put `"• "` (U+2022 and a space) in front of the active lane's label and the active scope's label, for example `"• Turn In"`. With the bullet, Turn In is 82 px, so the three lane buttons need about 252 px and still fit on one line. The list title also repeats the state, for example `"Turn In · Global"`.

Latency: a click reaches the game in up to about 5 s (1.5 s in a dungeon). A click made during combat waits for combat to end, up to a minute, and is then dropped. The panel is rebuilt after `act` runs. Lane and scope changes are not time-critical, so this is acceptable, but Ed should know switching is not instant.

### v2.3 Block order
```
[ band: Questmeister ............................ Questmeister ]
  actions   [• Turn In] [Questing] [Pick Up]
  actions   [Zone] [• Global]
  stats     Level | XP | Ready XP | Trip
  progress  To level 31            18,420 / 31,800
  list      the active lane only, title "Turn In · Global"
```
Five blocks. No separator `text` blocks are needed, because only one list is sent.

At 390 px the four `stats` tiles wrap: Level, XP and Ready XP on the first line, Trip on the second. This is Twinmap's own wrapping and reads fine.

List titles: `"Turn In · Zone"`, `"Turn In · Global"`, `"Questing · Zone"`, `"Questing · Global"`, `"Pick Up · Zone"`, `"Pick Up · Global"`. Keep the list `key` stable per lane (`"turn"`, `"quest"`, `"pick"`), so a player's fold choice stays with that lane.

Below 420 px Twinmap puts a row's `note` under its name, so notes do not squeeze titles at 390 px.

### v2.4 State and `act`
- `Bridge.lane`: `"turn"` (default), `"quest"` or `"pick"`.
- `Bridge.scope`: `"zone"` (default, same as the in-game Zones tab) or `"global"`.
- Session only. Optionally save both in `QUESTMEISTER_DB` so they survive `/reload`.
- `act(key)`: set the matching lane or scope, then return. Twinmap rebuilds the panel after `act`. Clicking the choice that is already active does nothing. An unknown key returns `false, "Unknown button"`.

### v2.5 Zone vs. Global rules
| Lane | Zone | Global |
|---|---|---|
| Turn In | Ready turn-ins whose turn-in zone is the player's current zone (`g.here` from `QM.TurnGroups.build`). | All ready turn-ins, grouped by turn-in zone, current zone first, then by travel minutes. |
| Questing | Log quests not ready for turn-in, in the current zone. Attunements stay on top when present. | All log quests not ready for turn-in, grouped by zone, current zone first. Attunements and Dungeons groups as in the game. |
| Pick Up | Current-zone Zone Feed picks, up to 8 (`ZF.ZONE_FEED_TOP_CURRENT`). | `NAV.TL.globalPicks`: every ranked pickup from every zone, sorted by score, up to 40 as in the game. Group by zone in that rank order, so the best zone comes first. Then the Dungeons group. |

Empty Zone lane: `"Nothing here in <Zone>. Press Global to see every zone."`

### v2.6 Polish fixes from the live capture
1. **Turn In notes.** Drop the zone and subzone from each row's `note`; the `group` heading already names the zone.
   - Best set row: `note = "Best set"`, `tone = "good"`.
   - Any other row: `note = nil`.
   - Active stop: `tone = "accent"` and no note. If the active stop is also in the Best set, keep `"Best set"` and use `tone = "accent"`.
   - No known location: `tone = "dim"`, `note = "No location"`. This is the only other note.
   - In PR #18 this means changing `prefixNote`, the `"Best set · " .. sub` line, and the `good` tone for ordinary ready rows.
2. **Pick Up Dungeons group.** Show at most 5 dungeon pickups. Sort by travel cost (`cost`: 0 when inside or near the entrance, else 1), then by quest level, then by quest ID. Dungeons outside the player's level range are already left out by `DG.collectForLane("pick")`. Group heading: `"Dungeons"`. In Zone scope, leave the Dungeons group out unless the player is in a dungeon.
3. **Unknown XP.** When XP is unknown, leave `value` out instead of sending `"? XP"`. In PR #18, `xpValue` returns `"? XP"` when `xp` is nil; return `nil` instead. Estimated XP keeps its `"~+"` prefix.

### v2.7 Payload budget
- One lane per send. Typical: 5 to 15 rows, about 1.5 to 3 KB. Global Pick Up at its 40-row cap plus 5 dungeon rows: about 5 to 6 KB, still well under 24 KB.
- Switching lane or scope replaces the list. Twinmap sends the new rows; the old lane's rows leave.
- `Changed()` triggers stay as in v1: quest log, XP, level, zone, trip and suppression changes. A lane or scope click rebuilds through `act` itself.

### v2.8 Example payload (Lua, Turn In · Global)
```lua
local lane, scope = "turn", "global"   -- Bridge.lane, Bridge.scope

local function mark(on, label) return on and ("• " .. label) or label end

local panel = me:Panel("three-lanes", {
  title = "Questmeister",
  about = "Questmeister's Three Lanes: Turn In, Questing and Pick Up, by zone or globally.",
  empty = "Questmeister has no quests to show yet.",
  build = function()
    local blocks = {
      { type = "actions", items = {
        { key = "lane-turn",  label = mark(lane == "turn",  "Turn In") },
        { key = "lane-quest", label = mark(lane == "quest", "Questing") },
        { key = "lane-pick",  label = mark(lane == "pick",  "Pick Up") },
      } },
      { type = "actions", items = {
        { key = "scope-zone",   label = mark(scope == "zone",   "Zone") },
        { key = "scope-global", label = mark(scope == "global", "Global") },
      } },
      { type = "stats", items = {
        { label = "Level", value = 30 },
        { label = "XP", value = "18,420 / 31,800", note = "58%" },
        { label = "Ready XP", value = "+4,650", note = "3 checked", tone = "good" },
        { label = "Trip", value = "Stop 1 of 3", note = "Elixir of Pain", tone = "accent" },
      } },
      { type = "progress", what = "To level 31", progress = { 18420, 31800 },
        note = "Level-ready: 1,270 to spare. Best set (3 quests) +4,650.", tone = "good" },
    }
    -- Build only the active lane, filtered by scope.
    if lane == "turn" then
      blocks[#blocks + 1] = { type = "list", key = "turn",
        title = scope == "global" and "Turn In · Global" or "Turn In · Zone",
        empty = "Nothing ready to turn in.",
        rows = {
          { key = 545, what = { quest = 545, text = "Elixir of Pain" }, value = "+975 XP",
            tone = "accent", group = "Hillsbrad Foothills · here",
            place = { map = 1424, x = 0.326, y = 0.352 } },
          { key = 522, what = { quest = 522, text = "Syndicate Assassins" }, value = "+1,250 XP",
            note = "Best set", tone = "good", group = "Hillsbrad Foothills · here",
            place = { map = 1424, x = 0.489, y = 0.587 } },
          { key = 523, what = { quest = 523, text = "Dangerous!" }, value = "+1,150 XP",
            note = "Best set", tone = "good", group = "Hillsbrad Foothills · here",
            place = { map = 1424, x = 0.489, y = 0.587 } },
          { key = 504, what = { quest = 504, text = "Crushridge Bounty" }, value = "+1,275 XP",
            note = "Best set", tone = "good", group = "Alterac Mountains · ~6 min",
            place = { map = 1416, x = 0.632, y = 0.207 } },
        } }
    elseif lane == "quest" then
      blocks[#blocks + 1] = Bridge.questList(scope)   -- rows as in v1 section 3
    else
      blocks[#blocks + 1] = Bridge.pickList(scope)    -- Dungeons capped at 5; value nil when XP unknown
    end
    return Bridge.enforceCaps(blocks)
  end,
  act = function(key)
    if key == "lane-turn" then lane = "turn"
    elseif key == "lane-quest" then lane = "quest"
    elseif key == "lane-pick" then lane = "pick"
    elseif key == "scope-zone" then scope = "zone"
    elseif key == "scope-global" then scope = "global"
    else return false, "Unknown button" end
  end,
})
```
Map IDs and coordinates are placeholders. Use the real `uiMapID` and 0..1 values.

Buttons used: 5 of 12.

### v2.9 Not supported by TwinmapAPI.v1
- A selected or pressed look on a button. The `"• "` label prefix is the substitute.
- Instant lane or scope switching. Buttons go through the game, up to about 5 s.
- Placing a checkbox beside buttons. Checkboxes always take their own line.
- Setting the panel width from the addon. The player sizes the panel in Edit layout; 380 to 400 px is the recommended width.

---

## v3: Zero-Button Tabs + Serif Zone Headings (Ed's Approved Final — Dec 26)

Ed reviewed the 3-up hierarchy mockup (`03-twinmap-hierarchy-explorations.png`) and approved **Option C's zero-button Twinmap tabs + Option B's bold gold serif zone headings**, plus a slim checkbox for **Nearby turn-ins**.

### 1. Three Native `TwinmapAPI.v1` Panels (Zero Red Buttons)
Register three panels under the Questmeister provider so Ed can group them into native Twinmap layout tabs once in **Edit layout** (instant 0 s switching, works in combat, zero red action buttons):
- `me:Panel("turn-in", { title = "Turn In", … })`
- `me:Panel("questing", { title = "Questing", … })`
- `me:Panel("pick-up", { title = "Pick Up", … })`

### 2. Block Order Inside Each Panel (Status First)
1. **Level-up strip:** `stats` (`Level`, `XP`, `Ready XP`, `Trip`) + `progress` (`To level N` + Best-set summary).
2. **Slim checkbox bar (`actions`, checkboxes ONLY — zero buttons):**
   - On all 3 panels: `{ key = "scope-global", label = "All zones", check = true, on = state.global }` (shared `state.global` across all 3 panels so toggling Global stays consistent across tabs).
   - On **Turn In** panel: `{ key = "nearby-turnins", label = "Nearby turn-ins", check = true, on = state.nearbyTurnIns }` (replaces the old chunky `Nearest Turn-In` red button with a slim native checkbox).
3. **Zone sections (Bold Gold Serif Headings — Option B):**
   - For each zone in the active scope, emit:
     1. `{ type = "heading", text = zoneName }` (renders in Twinmap's 16 px Marcellus gold serif — the most prominent header in `Ext.svelte`, and automatically breaks `.pair` so the panel stays strictly single-column vertical at every width, even >= 640 px).
     2. `{ type = "list", key = zoneKey, rows = zoneRows }` (untitled `list` block — no `title`, no redundant `group` on rows).
   - Empty state when a lane has no rows in current zone: single untitled `list` with `empty = "Nothing here in " .. currentZone .. ". Check All zones to see every zone."`.
   - Respect Twinmap's 30-block ceiling: `stats` (1) + `progress` (1) + `actions` (1) = 3 header blocks, leaving 27 blocks = up to **13 zones** (`heading` + `list` per zone) per panel — plenty for Turn In and Questing; for Global Pick Up, cap at top 12 zones + `Dungeons` (13 total, 29 blocks max).

### 3. Kept Polish Rules
- **Turn In row notes:** `"Best set"` (green `good`) only, empty otherwise (`"No location"` only if coords missing). Active stop uses `accent` tone.
- **Pick Up:** `Dungeons` group capped at top 5 (nearest entrance first, then quest level; hidden in Zone scope unless inside a dungeon), and omit unknown XP instead of showing `? XP`.


---

## v4: Single-Panel Zero-Button Layout (Ed, Dec 26)

Ed tested the v3 three-panel build and does not want three separate panels in Twinmap's Add panel menu. v4 goes back to **one** panel, `me:Panel("three-lanes", { title = "Questmeister", ... })`, and keeps the v3 styling: no red buttons, status first, bold gold serif zone headings (`heading`, 16 px Marcellus) over untitled `list` blocks, and slim checkboxes.

Mockup: `04-twinmap-single-panel-zero-buttons.png` (1400×1150, two 410 px panels).

Renderer facts that matter here (`Ext.svelte`):
- Each checkbox (`.acts .choice`) takes its own full-width line, 26 px tall. Five checkboxes take about 5 × 26 + gaps, roughly 150 px.
- Checkboxes are independent on/off boxes. Twinmap has no radio control. "Only one lane at a time" is enforced by the addon in `act`.
- Every checkbox click goes to the game: up to about 5 s, and a click made in combat can be dropped.
- A `heading` between lists keeps the panel in one column at every width.

### Option 1: Checkbox lane switcher, one lane at a time (recommended default)

Block order:
1. `stats`: Level, XP, Ready XP, Trip.
2. `progress`: To level N.
3. One `actions` block with checkboxes only:
   - `{ key = "lane-turn",  label = "Turn In (7)",   check = true, on = lane == "turn" }`
   - `{ key = "lane-quest", label = "Questing (10)",  check = true, on = lane == "quest" }`
   - `{ key = "lane-pick",  label = "Pick Up (14)",   check = true, on = lane == "pick" }`
   - `{ key = "scope-global", label = "All zones", check = true, on = scope == "global" }`
   - `{ key = "nearby-turnins", label = "Nearby turn-ins", check = true, on = nearby }`. Show it only while Turn In is the active lane, or always; always is simpler and keeps the layout steady.
   - Counts in the labels are the lane totals, so the other lanes' sizes are visible without opening them.
4. For each zone in the active lane and scope: `{ type = "heading", text = zoneName }` then an untitled `{ type = "list", key = "z-" .. lane .. "-" .. zoneKey, rows = ... }`.

Lane checkboxes behave like radio buttons:
- Checking another lane makes it the active lane. The old lane's box shows unticked after the rebuild.
- Unticking the active lane does nothing: `return false, "One lane stays on"`, or simply ignore it. One lane is always on.
- Multi-select (several lanes ticked and shown together) is not recommended: it duplicates Option 2 and makes the lane boxes ambiguous.

Block budget: 3 fixed blocks + 2 per zone. Up to 13 zones = 29 blocks, under 30. The mockup's Turn In lane has 6 zones = 15 blocks. For Global Pick Up, cap at the top 12 zones plus `Dungeons` (13).

Cost: switching lanes or scope is a checkbox click, so up to about 5 s, and it waits out combat.

### Option 2: Stacked lanes + 2 scope checkboxes (fallback, no lane switching)

Block order:
1. `stats` + `progress`.
2. One `actions` block: `scope-global` ("All zones") and `nearby-turnins` ("Nearby turn-ins").
3. All three lanes stacked, Turn In, then Questing, then Pick Up.

Two ways to draw the lanes:
- **Strongest hierarchy (chosen for the mockup):** for each zone in each lane, `{ type = "heading", text = "Turn In — Stormwind City" }` plus an untitled `list`. Every header is 16 px gold serif. Cost: 3 + 2 per lane-zone. Up to 13 lane-zones = 29 blocks. With many zones across three lanes this can pass 13, so cap the total lane-zones at 13, dropping the lowest-ranked Pick Up zones first.
- **Fewest blocks:** one lane `heading` (`"Turn In"`) plus one `list` per lane whose rows carry zone `group` labels. 3 + 2 × 3 = 9 blocks. But zone names then use `.group`: 13 px, gold at 85% opacity, the weakest header style, which is what Ed asked to make more pronounced.

Cost: no lane switching at all, so no switching delay. The panel is longer and needs scrolling, and the block budget is shared by all three lanes.

### Kept from v3
- Turn In notes: `"Best set"` in `good` green only; otherwise no note (`"No location"` only when coordinates are missing). Active stop uses `accent`.
- Pick Up: `Dungeons` capped at the top 5; leave `value` out when XP is unknown instead of `? XP`.
- `place` on rows for instant map panning inside the app.

### Example (Option 1, Turn In checked)
```lua
local lane, scope, nearby = "turn", "global", true

local function laneBox(key, name, n)
  return { key = key, label = name .. " (" .. n .. ")", check = true, on = lane == key:sub(6) }
end

local panel = me:Panel("three-lanes", {
  title = "Questmeister",
  build = function()
    local blocks = {
      { type = "stats", items = {
        { label = "Level", value = 33 },
        { label = "XP", value = "5,030 / 58,600", note = "9%" },
        { label = "Ready XP", value = "+6,900", note = "6 checked", tone = "good" },
        { label = "Trip", value = "Stop 1 of 1", note = "The Missing Diplomat", tone = "accent" },
      } },
      { type = "progress", what = "To level 34", progress = { 5030, 58600 } },
    }
    local boxes = {
      laneBox("lane-turn", "Turn In", 7),
      laneBox("lane-quest", "Questing", 10),
      laneBox("lane-pick", "Pick Up", 14),
      { key = "scope-global", label = "All zones", check = true, on = scope == "global" },
    }
    if lane == "turn" then
      boxes[#boxes + 1] = { key = "nearby-turnins", label = "Nearby turn-ins", check = true, on = nearby }
    end
    blocks[#blocks + 1] = { type = "actions", items = boxes }
    for _, z in ipairs(Bridge.zonesFor(lane, scope, nearby)) do   -- at most 13 zones
      blocks[#blocks + 1] = { type = "heading", text = z.name }
      blocks[#blocks + 1] = { type = "list", key = "z-" .. lane .. "-" .. z.key, rows = z.rows }
    end
    return Bridge.enforceCaps(blocks)
  end,
  act = function(key, on)
    if key == "lane-turn" or key == "lane-quest" or key == "lane-pick" then
      if not on then return false, "One lane stays on" end
      lane = key:sub(6)
    elseif key == "scope-global" then
      scope = on and "global" or "zone"
    elseif key == "nearby-turnins" then
      nearby = on and true or false
    else
      return false, "Unknown box"
    end
  end,
})
```
