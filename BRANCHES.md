# Branch tracking

This file tracks drift between the two lines of Questmeister history. They have NOT been merged.

| Branch | Role | Addon version | Notes |
| --- | --- | --- | --- |
| main | Old GitHub line | 0.2.7.7 (last commit 20246b7, Dec 9 2026) | Predates the installed desktop code. Left untouched. |
| desktop-0.2.7.13 | Canonical desktop line | 0.2.7.13 | Snapshot of the installed addon folder (kept in the Questmeister/ folder here), taken from Ed-Desktop. Includes the frame-inspector library scaffold under Questmeister/Libs/AddonInspector (to be renamed Debugmeister in 0.2.7.14, which lives in its own repo). |
| cursor/release-workflow-e304 | Release workflow experiment | n/a | Tag-triggered release workflow only. |
| qm-fix-rows | Older fix branch | 0.2.5.3 | Historical. |
| questmeister-lodestar-v2 | Experimental | 0.2.5.4-v2exp | Historical. |

## Known drift to resolve later

- Version numbers collide: main says 0.2.7.7 while the desktop code is already past it, so the same 0.2.7.x number can mean different code on the two lines. A 0.2.8.0 number reported elsewhere was not found in this repo's history and needs checking before any merge.
- Files on main that are absent from the installed desktop folder: About.lua, Terrain.lua, TerrainGate.lua. Files on the desktop line that main lacks: InspectHost.lua, Libs/AddonInspector/*, media/glyph-wing.tga.
- The tools/ and docs/ folders are carried over from main and were not refreshed from the desktop.

## Rule

Do not merge these lines until Ed decides how. The desktop line is canonical (local-first); main stays as it is.
