# Questmeister product specs

These pages describe Questmeister for WoW Forever (interface 16001) as the owner would use it. Design and behavior come first. File names appear only where they help find the code.

The addon version on this branch is **0.3.5.1**. The last tagged release is **0.3.5.0**. Version 0.3.5.1 is the Twinmap review build on pull request 28 and is not tagged yet.

| Spec | What it covers |
|---|---|
| [Shared behavior](shared-behavior.md) | Quest data, ranking, routes, lanes, Nearby turn-ins, per-character state, and the planned Guide me flow. Both the in-game frames and Twinmap use this. |
| [In-game UI](ingame-ui.md) | Questmeister's own WoW frames, the world-map route in `#56B4FF`, slash commands, and settings. |
| [Twinmap UI](twinmap-ui.md) | The Twinmap desktop panel, Trip Guide, Next step, notices, first-run setup, `/qm twinmap`, and the bridge. |

## Sources

- `CHANGELOG.md`, git history, and the Lua tests under `tools/`.
- The live addon under `Questmeister/`.
- Twinmap layout notes and mockups:
  - [Design spec](source/twinmap-panel-design-spec.md)
  - [06 v5 single panel](mockups/06-twinmap-final-single-panel.png), superseded by v6/v6b.
  - [07 Next step](mockups/07-twinmap-phase2-next-step.png), [08 foldable zones](mockups/08-twinmap-phase2-collapsible-zones.png), and [11 XP, star, and foldable zones](mockups/11-twinmap-phase2-xp-star-collapsible-zones.png) show the current v6/v6b layout, pending live review.
  - [12 picking](mockups/12-twinmap-multiselect-picking.png), [12b guide active](mockups/12b-twinmap-multiselect-guide-active.png), and [12c first quest done](mockups/12c-twinmap-multiselect-advanced.png) show the v7 multi-select and Guide me proposal, pending Ed's approval.

Player install text stays in `Questmeister/README-public.md`. Release notes stay in `CHANGELOG.md`.
