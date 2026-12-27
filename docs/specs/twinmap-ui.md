# Twinmap UI

Twinmap is the desktop map app. Questmeister can feed it a quest panel, a Trip Guide, map pins, and a setup notice. Twinmap draws those surfaces. Questmeister sends data and answers clicks.

This page follows the 0.3.5.1 review build (commit `32f02b6`). The layout notes live in [the design spec](source/twinmap-panel-design-spec.md). Mockup **06** is the approved single panel. Mockups **07**, **08**, and **11** are phase-2 proposals awaiting approval. The review build already draws Next step, foldable zones, XP per minute, and the star; those pictures are still waiting on a yes.

Shared ranking, lanes, Nearby turn-ins, and character state are in [Shared behavior](shared-behavior.md). The in-game frames are in [In-game UI](ingame-ui.md).

## Status

| Item | State | Reason |
|---|---|---|
| One Questmeister panel in Twinmap, with Pick Up, Questing, and Turn In buttons | Built (0.3.5.0, single panel restored the same day; 0.3.5.1 keeps it) | The owner asked for one panel, not three. Mockup 06 is the approved single-panel picture. |
| All zones and Nearby turn-ins checkboxes | Built (0.3.5.0, Nearby reload and empty nearby in 0.3.5.1) | Scope and nearby routing belong on the panel. |
| Trip Guide | Built (0.3.5.0) | Twinmap's Guide panel can show the current trip steps. |
| Trip pins and pickup pins | Built (0.3.5.0) | Twinmap can draw Questmeister stops and pickup givers on its map. |
| Next step, Go, foldable zones, mode line, XP per minute, star | Built in the 0.3.5.1 review build (commit `d920a74` and later fixes through `32f02b6`) | The code and changelog include them. Mockups 07, 08, and 11 still await approval. |
| First-run setup nudge | Built (0.3.5.1, commit `56b123a`) | Twinmap does not add the panel by itself. |
| `/qm twinmap` | Built (0.3.5.1) | Prints character, registered, session ready, and last push. |
| One route line while Twinmap is guiding | Built (0.3.5.1, commit `d920a74`) | The game map pin stays off the current step so Twinmap can keep its guide line. |
| Character rebuild of Next step and Trip Guide | Built (0.3.5.1, commit `cdad51f`) | A new character must not keep the last character's step. |
| Fill Twinmap's own Next stop plate | Not possible | Addons cannot write that plate. It comes from Twinmap's saved route. Next step lives in the Questmeister panel. |
| Blue `#56B4FF` on Twinmap rows or the in-panel route | Not possible | Twinmap accepts theme tones only. There is no blue tone. The default accent is gold. |
| Guide me from the Twinmap panel | Planned | Same planned flow as Shared behavior. Twinmap has no Guide me control yet. |
| Approval of mockups 07, 08, and 11 | Planned | Those pictures are phase-2 proposals. Mockup 06 remains the approved single panel. |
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
7. A mode line, such as **Showing Turn In · 7 quests**.
8. Checkboxes **All zones** and **Nearby turn-ins**.
9. **Nothing ready nearby**, only when Nearby is on and nothing ready is close.
10. One foldable list per zone in the active lane.

On today's Twinmap, the active lane button is labeled with brackets, for example **`[ Turn In ]`**. Twinmap's button font has `[` and `]`. If Twinmap later supports joined buttons, the current lane is lit and the brackets are dropped. Clicking the lane that is already on does nothing.

A click can take up to about 5 seconds to reach the game, and a click made in combat waits. Lane and scope changes can wait that long.

### Next step

Next step is chosen from this character only, in this order:

1. The current trip or guide stop.
2. The first Best set turn-in.
3. The nearest ready turn-in.
4. The first quest still in progress.
5. The first pickup.

A leftover map pin is never the source. The row names the action and zone, such as **Turn in · Stormwind City**, shows XP when known, and uses Twinmap's accent tone. **Go** starts Questmeister's route to the step on the panel and keeps that quest on the route. If the step has no place, Go still goes to the objective, turn-in, or pickup for that same step.

After a character change or `/reload`, Next step is rebuilt from the logged-in character.

### Rows, color, XP, and the star

- XP sits on the right: `+975 XP`, or `~+` when estimated. Unknown XP is left blank.
- XP per minute sits in the note, as a whole number such as `96 XP/min`. A long note still keeps the rate.
- The single best XP-per-minute row in the current lane is prefixed with a star.
- Ready turn-ins and Best set rows use the good tone. Elite rows use the warn tone. A row with no location is dimmed and says **No location**.
- The active stop uses accent, because Twinmap has no blue tone.
- A row with a place can be clicked to show that spot on Twinmap's map. Twinmap adds distance and a direction arrow.

Questing rows can show objective progress. Pick Up notes carry rank and travel minutes. Dungeon pickups are capped at 5. Attunements and Dungeons stay as their own zone lists when they have rows.

### Foldable zones

Each zone is a titled list with a stable key, so Twinmap can remember the fold. The titles are Twinmap's small list headers. At 640 px and wider, Twinmap may place those lists in two columns. The review build accepts that native layout.

The panel can show up to 22 zone lists. The nearby empty note uses one of those slots. Twinmap's own caps still apply: 30 blocks, 200 rows in a list, 12 buttons and boxes, 24 KB.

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

Two pin lists can appear on Twinmap's map: **Trip Pins** for the current trip, and **Pickup Pins** for Zone Feed givers.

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
| [06](mockups/06-twinmap-final-single-panel.png) | Approved single panel: stats first, lane buttons, All zones, Nearby turn-ins, serif zone headings. |
| [07](mockups/07-twinmap-phase2-next-step.png) | Phase-2 proposal: Next step and Go on top. Awaiting approval. |
| [08](mockups/08-twinmap-phase2-collapsible-zones.png) | Phase-2 proposal: foldable zones. Awaiting approval. |
| [11](mockups/11-twinmap-phase2-xp-star-collapsible-zones.png) | Phase-2 proposal: XP per minute, star, foldable zones. Awaiting approval. |

The 0.3.5.1 review build follows the phase-2 stack more closely than mockup 06: Next step first, foldable zone lists, mode line, XP per minute, and the star. Mockup 06 remains the last approved picture.

## Known limits

- Addons can't fill Twinmap's Next stop plate. That plate comes from Twinmap's own saved route. Questmeister's Next step is a block on the Questmeister panel, and the Trip Guide is a separate Guide panel.
- Twinmap's saved route and pins in `kept.json` are account-wide. A new character can still see the previous character's Next stop and pins until Twinmap keys that file per character. Questmeister cannot clear or replace that file.
- Twinmap's in-game inbox replays pins at login. That is an upstream bug. A pin the app has already sent can be drawn again after login. `/reload` or a character change does not remove that cached pin. Questmeister does not write the inbox.
- There are no panel sets or workspaces, only an 8-panel limit. Questmeister, Guide, Next stop, and the pin lists all count toward the panels the player adds.
- The route color in-panel uses theme tones only. There is no blue tone. Accent on the default theme is gold. The in-game route keeps `#56B4FF`.
- The star may draw as a box if the client font has no star glyph. It lives in one constant so it can be removed.
- Twinmap folds a list only when the list has a title. Older serif zone headings do not fold.
- Twinmap notices stop at 100 characters.
- If Questmeister is fully disabled for a character, it cannot replace what Twinmap last received.
- Questmeister trips are session-only. Nearby turn-ins after a reload starts from the saved checkbox, not from the trip that existed before the reload.

## Change log

### Dec 27 2026

- Wrote this Twinmap spec from the 0.3.5.1 review build and the design sources.
- Recorded Next step, Go, foldable zones, mode line, XP per minute, star, one route line, setup nudge, `/qm twinmap`, character rebuild, realm-name wait, and late clicks.
- Recorded mockup 06 as approved, and mockups 07, 08, and 11 as phase-2 proposals awaiting approval.
- Recorded the Twinmap limits: Next stop plate, account-wide `kept.json`, inbox pin replay at login, 8-panel limit, theme tones only, and the star as a possible box.

### Dec 26 2026

- 0.3.5.0 added the Questmeister Twinmap panel, Three Lanes switching, All zones, Nearby turn-ins, and the Trip Guide.
- The listing was briefly split into three panels, then restored to one Questmeister panel with lane buttons.
- Twinmap Settings titles for the guide and pin lists were shortened.

### Dec 20 2026 to Dec 25 2026

- No Twinmap panel shipped in 0.3.0.0 through 0.3.4.0. Those releases built the shared quest lists and the in-game route that Twinmap later reused.
