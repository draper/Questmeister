## Questmeister 0.3.0.0

First full update for WoW Forever (interface 16001). Questmeister now ships its own built-in quest data, road network and flight path data. No other addon is needed.

### What is new

- **Three Lanes:** Pick Up, Questing and Turn In, grouped by zone. Click a zone header to open or close it. The current zone opens first.
- **Quest ranking:** quests are scored by XP per minute, travel distance, how well they cluster with other quests nearby, chain follow-ups and leveling guide favor.
- **Cleaner lists:** quests you cannot take, PvP quests and elite quests are hidden by default. Turn elites on or off with /qm elites on or /qm elites off.
- **Hunting goal:** rank for XP with /qm goal xp, or for reputation with /qm goal rep followed by a faction name.
- **Routes:** click a quest to see candidate routes on the world map, pick one, and follow the dotted path and the route bar. Routes use roads and flight paths, and avoid cliff faces where the terrain has been read.
- **Lodestar:** a small tracker under the minimap that shows your next steps with the distance to each.
- **Quest details and hiding:** right-click a quest row to read its full text. Shift-click to open the Suppress menu and hide a quest. The Rescan button brings hidden quests back.
- **World map and size:** Shift + left click a spot on the open world map to route there. /qm scale changes the size of the panels.
- **Hotkey:** assign a key under the Questmeister category, "Toggle Quests (Three Lanes)". No key is set by default.

### Fixes

- Unavailable quests and quests from removed content no longer show up.
- Quests with no XP reward, over-level repeatables and red-level quests no longer rank near the top.
- Follow-up quests stay hidden until the earlier quest in the chain is done.
- Twilight Grove in Duskwood now routes out through the south exit.

### Changes

- The About screen is not part of this release.

### Commands

- /questmeister or /qm: main command. Run it on its own to list every command.
- /qmt: show or hide Three Lanes.

### Install

Extract the Questmeister folder into World of Warcraft/_forever_/Interface/AddOns, then fully restart the game once so the key assignment is picked up.
