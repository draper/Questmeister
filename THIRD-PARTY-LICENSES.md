# Third-party licenses

Questmeister includes a walking grid, pathfinder, transport planner, and hazard
rules derived from Shortest Path Forever.

## Shortest Path Forever routing engine and walk-grid data

- Project: Shortest Path Forever
- Author: Cillian Berragan
- Source: https://github.com/cjber/shortest-path-forever
- License: GNU General Public License, version 3 or later (GPL-3.0-or-later)
- Files: `Questmeister/Routing/SPF/`

Copyright (C) Cillian Berragan

This program is free software: you can redistribute it and/or modify it under
the terms of the GNU General Public License as published by the Free Software
Foundation, either version 3 of the License, or (at your option) any later
version.

The full GPL version 3 text is in `LICENSE`.

The embedded copy uses a Questmeister-private namespace and walk-grid table. It
does not publish or read Shortest Path Forever's addon globals.

## InFlight flight durations

Flight durations in `Questmeister/Routing/SPF/Data/Taxi.lua` include measured
times from InFlight.

- Source: https://github.com/LudiusMaximus/InFlight
- License: MIT
- Copyright (c) 2009-2024 TotalPackage, 2022 Deranjata, 2025-2026 LudiusMaximus

The MIT notice is retained in that data file.
