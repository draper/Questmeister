# Questmeister (developer notes)

This file is for people working on the addon. It is not packed into the release zip. Player documentation is in `README-public.md`.

## Layout

- `Questmeister.toc`: load order. Every file the addon loads is listed there.
- `Core.lua`, `Slash.lua`: saved variables, settings, slash commands and start-up.
- `Lanes.lua`, `Lodestar.lua`, `PickList.lua`, `Panel.lua`, `Popup.lua`, `Chrome.lua`: panels and shared chrome.
- `Picker.lua`, `Guide.lua`, `NavBar.lua`, `Navigation.lua`, `RoadData.lua`, `RoadGraphData.lua`, `RoadRoute.lua`: route candidates, guided routes and the road graph, including the cliff-aware terrain gate.
- `Routing/SPF/`, `Routing/SPFAdapter.lua`, `Routing/TravelTime.lua`, `Routing/WalkPolyline.lua`: embedded walking grid, pathfinder, transport planner and hazard rules. TravelTime caches walk seconds for the optimizer, Zone Feed and trip order, and falls back to the straight-line estimate while a search is pending. WalkPolyline caches walking polylines for the world-map and minimap route dots, and keeps the previous route geometry while a search is pending, in combat, or unreachable. `/questmeister walkcheck` runs a hidden self-test.
- `Flight.lua`, `FlightData.lua`: flight points and flight legs.
- `ZoneFeed.lua`, `Logic/`: quest ranking and the optimizer.
- `Core/`, `Data/`: event bus, quest tables and generated zone data.

## Checks

`python3 tools/precheck.py` checks the toc, the shipped files and the changelog. `tools/test_*.lua` are stubbed Lua 5.1 tests; run each one with `lua5.1 tools/test_name.lua .` from the repository root.
