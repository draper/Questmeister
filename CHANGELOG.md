## Questmeister 0.3.5.2

This update adds a pickup note for Bodyguard for Hire, fixes when Crystal in the Mountains appears, and stops Questmeister from printing a chat message each time it automatically replans your route.

**Important: fully quit and restart World of Warcraft after installing this update. A /reload is not enough, because this release adds a new addon file.**

### What is new

- **Bodyguard for Hire:** the compass, quest tooltips, and Twinmap now explain that Cork Gizelton travels with his caravan in Desolace and offers this quest only while his caravan is stopped east of Kormek's Hut. If the road is empty, wait for him there.

### Fixes

- **Crystal in the Mountains:** this quest no longer appears as a pickup at Kolkar Village. It stays out of Pick Up until you have the Pendant of Myzrael in your bags. Once you use the pendant, Questmeister guides you to the turn-in in Arathi Highlands.
- **Off-route chat:** leaving your route no longer prints "Off route, new route from here" in chat. Questmeister still finds a new route automatically from where you are.

### Install

Extract the Questmeister folder into World of Warcraft/_forever_/Interface/AddOns, then fully quit and restart the game.

## Questmeister 0.3.5.1

The Twinmap panel now starts with the next step, keeps one lane at a time, and lets each zone fold. The second-screen map keeps one route line to the current step.

**Important: fully quit and restart World of Warcraft after installing this update. A /reload is not enough, because this release adds new addon files.**

### Highlights

- **Twinmap Next stop:** on Twinmap versions that support routes from addons, Next stop follows Questmeister routes and Guide me steps.
- **Skyborne:** Skyborne characters see the quests available to their faction.
- **Route control:** each route has one owner, so a route you start stays in place instead of being replaced by automatic routing.
- **Faction quests:** quests for the opposite faction are hidden.
- **Guide me:** Shift-click quests to pick several and get a route through them.
- **Twinmap panel:** the panel matches the in-game quest tracker.

### What is new

- **Next Step:** the Twinmap panel starts with the best next quest, what to do, the zone, the XP, and a Go button that starts the route.
- **Foldable zones:** each zone is its own list, so you can fold the zones you are not using.
- **Ready and elite colors:** ready turn-ins and the best set are green. Elite quests are amber.
- **XP per minute:** quest rows can show XP per minute, and the best rate in the lane is marked.

### Fixes

- **Twinmap setup:** if the Questmeister panel is not in the Twinmap layout, chat and a Twinmap notice say how to add it, with Guide and Next stop.
- **Character switch:** Twinmap Next step and the Trip Guide rebuild from the character who is logged in. A leftover trip, guide step, or Questmeister waypoint from the previous character is not reused. If Questmeister is not running on this character, the panel says so and asks you to enable it and type /reload. `/qm twinmap` prints the bridge state.
- **Nearby turn-ins:** the Twinmap checkbox stays on after a /reload, and the nearby turn-in is routed again. If nothing ready is nearby, it stays on and the panel says Nothing ready nearby.
- **Next Step Go:** Go starts the route to the step shown on the panel and keeps that quest on the route. If that step has no place, Go still goes to the objective, turn-in, or pickup for that step.
- **XP per minute:** the rate stays on the row when the rest of the note is long, and it uses the quests you already have.
- **One route line:** while Twinmap is guiding the trip, Questmeister no longer places the game map pin on the current step, so Twinmap can keep its blue guide line.
- **Lane buttons:** the active lane is marked on the button row, and a line under it says which lane is showing and how many quests it has. On a Twinmap that supports joined buttons, the current lane is lit instead.
- **Twinmap parity:** Next step follows the in-game tracker. Turn In and Questing list the same quests as the game. The Zones and Global tabs set the Pick Up scope. An active trip shows on the panel. The panel rebuilds after a pick, a trip change, zoning, and quest progress.
- **Header:** the Three Lanes header says Live quest log. If the panel cannot draw the quest log, it says Quest log unavailable.
- **Faction:** Pick Up, Guide me, and the Twinmap panel wait until the character's faction is known, then hide the other faction's quests. Library books use the Stormwind librarian for Alliance and the Undercity librarian for Horde. Switching characters reads the new faction and drops the previous turn-in cache.

### Install

Extract the Questmeister folder into World of Warcraft/_forever_/Interface/AddOns, then fully quit and restart the game.

## Questmeister 0.3.5.0

**Twinmap Forever integration is here**—along with a built-in walking and road routing engine that draws blue route lines along real roads and walkable terrain on both your world map and minimap.

**Important: fully quit and restart World of Warcraft after installing this update. A /reload is not enough. This release adds new addon files and a new addon icon, and the game only loads those at startup.**

### Highlight: Native Twinmap Forever Integration

- **Questmeister panel inside Twinmap:** Open Questmeister directly as a native Twinmap panel—no separate window juggling required.
- **Full Three-Lane workflow in one panel:** Switch cleanly between **Pick Up**, **Questing**, and **Turn In** right from the top bar, with your level and XP progress strip always visible.
- **Smart filters and zone grouping:** Toggle **All zones** and **Nearby turn-ins** independently, with quests neatly grouped under zone headings.
- **Live Trip Guide HUD:** Keep your active trip steps visible in Twinmap's Guide HUD (`me:Guide`) while you quest.

### Highlight: Built-In Walking & Road Routing

- **Real roads and walkable terrain:** Questmeister now includes a standalone walking pathfinding engine that powers travel-time estimates and smarter trip ordering across zones.
- **Blue world-map and minimap route lines:** Routes now follow real roads and walkable paths on both your world map and minimap, keeping Questmeister's signature blue route styling with instant fallback during combat or while computing.
- **Nearest Turn-In:** New quick action to route straight to your closest ready turn-in.

### More Additions & Fixes

- **Addon icon:** Added the Questmeister crest icon to the in-game addon list.
- **Item-started quests:** Hides quests started by an item from Pick Up until you hold the starter item.
- **Gerenzo Wrenchwhistle route fix:** Routes the Stonetalon climb via the Cragpool Lake trail start (66.4, 37.7) before Gerenzo (63.9, 39.9).
- **License:** Updated to GPL-3.0.

### Install

Extract the Questmeister folder into World of Warcraft/_forever_/Interface/AddOns, then fully restart the game. A /reload will not load the new files and textures.

## Questmeister 0.3.4.0

World-map route pins now stay at their normal size when the map is zoomed, maximized, or switched.

A /reload is enough after updating. This release adds no new files or textures, so a full game restart is not needed.

### Fixes

- **World-map pins:** the teardrop, numbered route circles, and their numbers now stay at the intended size on the zone and continent maps. They no longer grow with map zoom, maximize, or a map switch, and they stay on the same map spots.
- **Item-started quests:** Pick Up no longer lists quests that start from a bag item, such as Merrick's Bow in Duskwood, until that starter item is in your bags. After you accept the quest, Questing and Turn In still work as usual.

### Install

Extract the Questmeister folder into World of Warcraft/_forever_/Interface/AddOns, then type /reload in game.

## Questmeister 0.3.3.0

The second Three Lanes tab now reads Global and ranks available pickups from every zone, using the same eligibility and scoring as the Zones tab.

A /reload is enough after updating. This release adds no new files or textures, so a full game restart is not needed.

### What is new

- **Global tab:** the second Three Lanes tab now reads Global. It ranks available pickups from every zone with the same eligibility and scoring the Zones tab already uses.
- **Full quest log on Global:** on the Global tab, the Questing and Turn In columns show the full quest log, including dungeon and attunement groups.

### Install

Extract the Questmeister folder into World of Warcraft/_forever_/Interface/AddOns, then type /reload in game.

## Questmeister 0.3.2.0

The Dungeons group now spreads across all three columns, so every dungeon quest sits in the column where you act on it.

A /reload is enough after updating. This release adds no new files or textures, so a full game restart is not needed.

### What is new

- **Dungeons in all three columns:** every dungeon quest lives in exactly one column. Quests you have not picked up are in Pick Up, active incomplete quests are in Questing, and completed quests are in Turn In. Turn In rows include checkboxes, level badges and NPC and zone lines, and their XP counts toward the Turn In total and the Next level footer.
- **Pick Up for untouched dungeons:** a dungeon with no quests picked up appears only in Pick Up, with its quest count and a giver subline.
- **Partial dungeons:** Pick Up shows only the quests you have not picked up, with a compact remaining count, while Questing keeps the dungeon progress bar.

### Fixes

- The Dungeons group is now aligned flush left with the zone headers in all three columns and tinted to each column accent color.
- The Dungeons group hides itself whenever a column has no matching dungeon quests, so there are no empty headers.

### Install

Extract the Questmeister folder into World of Warcraft/_forever_/Interface/AddOns, then type /reload in game.

## Questmeister 0.3.1.0

Routes now follow the roads and terrain of the whole world, and the quest lists get smarter about when to leave a zone.

**Important: fully quit and restart World of Warcraft after installing this update. A /reload is not enough. This release adds new addon files and new map pin textures, and the game only loads those at startup.**

### What is new

- **World-yard routing:** routes now follow the road and terrain network across Kalimdor and the Eastern Kingdoms, on both the world map and the minimap.
- **New route pins:** the active step is marked with a teardrop pin, and the other stops on your route use round numbered pins.
- **More roads:** road data now covers 19 more zones, plus road links across zone borders, so long trips between zones follow real roads.
- **Smart zone clear:** each Questing zone header shows a verdict: Keep, Drop or Your call, so you can tell at a glance whether a zone is worth finishing before you move on.
- **Dungeons group:** a new Dungeons group under Attunements, with a notification when you reach the level for a dungeon.

### Fixes

- Attunement prerequisites are corrected, including the Dalaran follow-up quests.
- The Turn In "Next level" footer now shows the right information.
- Dungeons sub-headers are cleaner and easier to read.

### Install

Extract the Questmeister folder into World of Warcraft/_forever_/Interface/AddOns, then fully restart the game. A /reload will not load the new files and textures.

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
