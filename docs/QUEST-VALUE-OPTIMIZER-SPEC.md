# Quest Value Optimizer

Zone Mode and Global Mode (Beta)

Status: specification for implementation. No runtime change ships with this document.

Author: Ed Draper. Product: Questmeister for WoW Forever (Interface 16001).

This document is the implementation contract for a unified quest-value view. It is written against the addon as it stands on `main` (Questmeister 0.3.0.0): Three Lanes, Zone Feed, the Logic optimizer, slash commands in `Slash.lua`, compiled quest tables, live player state, and the road, flight, and sea data that is still growing.

---

## 1. Overview

Questmeister already locates the player, ranks nearby quests, and walks the player through a four-part questing loop:

1. **Pick Up** quests worth taking (Zone Feed, current zone first).
2. **Questing** on log quests that still have work.
3. **Turn In** quests that are ready.
4. **Route** to the chosen stop (route picker, dotted path, Lodestar, route bar).

Three Lanes is the live panel for that loop. `/questmeister` and `/qm` are the slash surface. Lodestar is the always-on stack under the minimap.

The ranking the player sees today answers a local question: which quests near this position pay well for the time they take. Zone Feed scores each pickup as XP over minutes (objective formula or measured quest time, plus a travel leg). The Logic optimizer scores bundles as XP per minute, with travel charged once per loop, a farming baseline, chain value, guide favor, and hard rules.

Ed Draper's request is a second, world-scale question:

> Globally, given the travel time it takes to get there, what should I be doing for the best bang for the buck in time and XP?

The Quest Value Optimizer is the feature that answers that question without replacing the local loop. It has two modes:

- **Zone Mode.** Best quests near the player's current location. This is the default. It names and tightens the ranking Questmeister already does.
- **Global Mode (Beta).** Highest XP per hour across the world, with travel time from the player's current position charged against each hub or cluster. It ships labeled Beta because road and pathing travel-time data is still being collected.

Both modes share one value unit: XP per hour, shown as `XP/hr` (the same unit `/qm plan` already prints). Both modes read the same live state: position, level, faction, race, class, quest log, completed quests, and learned flight points.

Global Mode must stay useful on day one, when many legs still fall back to a padded straight line, and it must grow more accurate as road graphs, recorded walks, flight knowledge, and terrain gates fill in. Rankings, labels, and confidence cues are built so that growth does not require a new scoring model.

---

## 2. Goals and Non-Goals

### 2.1 Goals

- Give the player one switch between **near me** (Zone Mode) and **best XP/hr in the world after travel** (Global Mode, Beta).
- Rank by **XP per hour**, counting travel time from the live player position, not by raw XP and not by distance alone.
- **Amortize travel** across a hub or cluster: one trip that opens several quests must beat a single distant quest with the same XP, when the cluster's total time is lower.
- Reuse existing eligibility, rules, XP math, bundle scoring, flight knowledge, sea crossings, and route drawing. Do not invent a second quest database.
- Show travel minutes, XP/hr, and an estimate-confidence cue on every Global Mode row.
- Label Global Mode **Beta** on the panel, in chat, and in slash help, until the exit criteria in section 9 are met.
- Degrade in public: when road data is missing, say so, fall back in a defined order, and keep ranking rather than hiding the mode.
- Improve smoothly as road data grows. A newly recorded zone, a newly verified node, or a newly learned flight point changes travel minutes and confidence; it does not change the meaning of XP/hr.
- Keep slash commands on the existing `/questmeister` / `/qm` pattern: lowercase match, `on|off` where a toggle exists, bare command reports state, help lists every player command.
- Stay a guide. Questmeister never walks, fights, loots, or sends keystrokes.

### 2.2 Non-Goals

- Replacing Three Lanes, Lodestar, the route picker, or Zone Feed. Zone Mode is a named view of the local ranking, not a new panel family.
- Automating play or opening the world map for the player.
- Treating Global Mode as a full-release ranking while road coverage is sparse. The Beta label stays until section 9 says it can come off.
- Building a new road graph inside this feature. Road collection stays on the existing path: `/questmeister navrec`, `/questmeister navmark`, `tools/navgraph.py`, `RoadData.lua`, `RoadGraphData.lua`, `FlightData.lua`, and `tools/terrain_gate.py`.
- Ranking PvP, dungeon, raid, or elite quests by default. Existing hide rules stay: PvP hidden, elites hidden unless `/qm elites on`, dungeon and raid quests only when that setting is on.
- Reputation ranking in Global Mode at Beta launch. `/qm goal rep` remains a Zone Feed goal. Global Mode ranks for XP/hr. Reputation can join later if Zone Mode already has a stable rep path.
- Cross-realm or party coordination.
- Shipping this specification inside the CurseForge zip. Developer notes stay in the repository; player text stays in `README-public.md` and `CHANGELOG.md` when the feature ships.

---

## 3. The Two Modes

Default mode is **Zone**. The saved choice is per character, the same pattern as the optimizer-engine choice (`settings.engineByChar`). A character with no saved choice starts in Zone Mode.

### 3.1 Zone Mode: best quests near the player's current location

Zone Mode answers: given where I stand, which quests in reach are the best use of the next stretch of play?

**Scope**

- Current zone first, then a short list of nearby other zones, matching Zone Feed caps already in `ZoneFeed.lua`:
  - `ZONE_FEED_TOP_CURRENT = 8` recommendations for the current zone
  - `ZONE_FEED_TOP_OTHER = 3` recommendations per other zone
  - `ZONE_FEED_OTHER_ZONES = 4` other zones shown
- "Near" means the current `uiMapId` from `C_Map.GetBestMapForUnit("player")`, plus other zones whose travel leg is inside the local horizon. The optimizer already uses `Rules.defaults.horizonMin = 60` and `Stall.REACH_MIN = 15` minutes for in-reach pickups. Zone Mode keeps that local horizon: a quest whose travel leg alone exceeds 60 minutes is out of Zone Mode even if it is on the same continent.
- Quests already in the log stay in Questing and Turn In. Zone Mode ranks pickups and ready turn-ins the way Zone Feed and Three Lanes already do.

**What Zone Mode uses today, and must keep**

- Catalog build in batches of `ZONE_FEED_BATCH = 400` quest IDs per frame.
- Eligibility: required level, gray cutoff, faction, race, class, prerequisites, `available == "no"`, completed, suppressed, PvP, elites, dungeon toggle. Shared checks live in `Logic/Eligible.lua`, `Logic/Rules.lua`, and `ZF.filterCandidates`.
- XP: compiled `xp` when present; otherwise `Estimate.GuessXp` / `ZF.zoneFeedEstimateXP`. Currency, crate, and empty-shell quests stay at `CURRENCY_XP` (0) or 0.
- Time: objective formula (`2` minutes with no objectives, else `3 + 3` per objective) or `NAV.QT.minutesFor` once quest-time samples exist; plus travel from `ZF.travelMinutes`.
- Score: XP per minute, with the current Zone Feed multipliers (estimated XP `* 0.8`, hard quest `* 0.6`, red quest `* RED_FACTOR`, elite-last `* 0.3`, faded guide favor).
- Optimizer path when the engine is on: nearest `Opt.FACTS = 60` candidates, `Opt.CANDIDATES = 40` scored, bundles of up to `Bundles.MAX_QUESTS = 6`, farming baseline, hub-first steps.

**What Zone Mode adds**

- A visible mode name, so the player knows the list is local.
- XP/hr on the row (XP per minute times 60), beside the existing XP/min reason text, so Zone Mode and Global Mode share one unit.
- Travel minutes on the row, taken from the same leg Zone Feed already computes.
- No Beta badge. Zone Mode is the current product, named.

**Travel in Zone Mode**

Zone Mode may keep the current Zone Feed leg for same-map and same-continent ranking, because local distances are short and the existing tests cover that path. When a road plan is already available for the giver (Alliance, graph loaded, snap within `RR.MAX_SNAP_YD = 1500`), Zone Mode should prefer that plan's minutes so a cliff or a missing bridge is not scored as a straight walk. If the road plan is absent, keep `ZF.travelMinutes` and mark the leg with the confidence tier from section 6.

### 3.2 Global Mode (Beta): highest XP per hour across the world, travel counted

Global Mode answers: given the time to get there from where I stand, which hub or cluster is the best XP per hour in the world?

**Scope**

- Every eligible pickup in `QM.Data.Gen` (Manifest lists 6094 quests across the compiled zone tables), after the same hard rules as Zone Mode.
- Ready turn-ins already in the log, because a finished quest's remaining time is travel to the finisher plus `ZF.TURN_IN_MIN = 1`.
- Hubs and clusters, not only single quests. A hub is a giver, turn-in, flight master, or town node. A cluster is a set of quests whose sites lie within `Bundles.SITE_YARDS = 150` (or `SITE_MAP = 0.03` on one map without world positions).
- Other continents are in scope. Travel uses a faction-legal sea crossing from `QM.NAV_SEA` when docks have world positions (`Estimate.SeaLeg`); otherwise the existing flat charge (`ZF.OTHER_CONTINENT_MIN = 22` or `Estimate.OTHER_CONTINENT = 22`).
- Capitals (`Opt.CITY_MAPS`: 1453, 1454, 1455, 1456, 1457, 1458) are valid travel origins and hubs. They are not farm spots. The farming baseline in a capital already comes from a real spot elsewhere (`Opt.Baseline`).

**What Global Mode ranks**

Each candidate is a **trip**, not a lone quest row:

- A **cluster trip**: travel from the player to the hub, then the bundle loop (pickups, sites, turn-ins) scored by `Bundles.ScoreSet`, then optional travel onward is not charged until the player actually leaves.
- A **single-quest trip**: travel to the giver, work, travel to the turn-in, when no cluster beats that quest on its own.
- A **turn-in trip**: travel to the finisher for a ready log quest.

The list is ordered by trip XP/hr, highest first. The panel shows the top trips (default 8, matching the current-zone cap) with zone name, travel minutes, work minutes, XP, XP/hr, and confidence.

**Travel is mandatory in the score**

A hub on the other side of the world with high local XP/hr must lose to a nearer hub when the travel time wipes out the gain. The score is always:

```
xpPerHour = 60 * tripXp / (travelMinToHub + tripWorkMin)
```

`travelMinToHub` is the live leg from the player's current position. `tripWorkMin` is the bundle time with the hub-local legs, stops, risk minutes, and work, as `Bundles.ScoreSet` already computes. Travel to the hub is charged once per trip, not once per quest.

**Beta contract**

Global Mode is available at launch. It is never presented as finished pathing. Every Global Mode surface carries the Beta badge and a one-line note that travel times use the road data collected so far, with a straight-line fallback where a road is missing. Section 6 defines the fallback order and the confidence tiers.

**What Global Mode does not change**

- Clicking a row still routes through the existing picker (`Questmeister.RouteTo` / `NAV.PK`). Global Mode chooses the quest; it does not draw a second route system.
- Three Lanes still shows Pick Up, Questing, and Turn In. In Global Mode, Pick Up is filled from the global trip list (grouped by zone, current zone not forced first). Questing and Turn In stay log-driven.
- Lodestar keeps showing the next steps of the chosen route. It does not grow a world ranking of its own in Beta.

### 3.3 Mode comparison

| | Zone Mode | Global Mode (Beta) |
| --- | --- | --- |
| Question | Best quests near me | Best XP/hr in the world after travel |
| Default | Yes | No |
| Badge | None | Beta |
| Candidate set | Current zone + up to 4 other zones, local horizon | All eligible quests and ready turn-ins |
| Travel | Local leg; road plan when already available | Always from live position; road, flight, sea, then fallback |
| Unit of rank | Quest (Zone Feed) or bundle (engine) | Trip (cluster, single quest, or turn-in) |
| XP/hr shown | Yes | Yes |
| Confidence cue | Shown when the leg is not a road plan | Always shown |
| Farming baseline | Engine may still say farm here | Shown as a comparison row when farming beats the top trip |

---

## 4. Data Inputs

All inputs already exist in the addon. Global Mode adds a travel-time reader on top of them. It does not add a second copy of quest facts.

### 4.1 Existing quest data

Source of truth: `QM.Data.Own` over `QM.Data.Gen` (`Manifest.lua`, `Lookups.lua`, `Zone_*.lua`).

Row layout from `Manifest.lua`:

```
level|reqLevel|questZone|giver|turnin|objectives|giverNpc|turnInNpc|xp|available|levelBand|name|objectiveText|faction|races|classes|prereqsAll|prereqsAny|exclusive|tag
```

Spots are `map:x:y` with x and y in percent. `Own.Facts` decodes giver, turn-in, objectives, XP, faction, races, classes, prerequisites, exclusive groups, and tag.

Also used:

- `Data/AreaMaps.lua`: area ID to `uiMapId` (flight masters and docks).
- `Data/GuideFavorData.lua` and `Estimate.Favor`: faded guide multiplier.
- `Data/Rates.lua` and `Logic/Learn.lua`: calibrated kill, objective, travel, and death rates. Travel factor per zone multiplies a fallback leg (`ctx.travelFactor`).
- `QuestTimes.lua` (`QUESTMEISTER_DB.questTimes`): measured share-seconds, blended after `MINSAMPLES = 5`.
- `Data/History.lua`: play log, thinned positions, abandoned quests.

Catalog load stays sliced (`ZONE_FEED_BATCH`). Global Mode must not scan 6094 quests in one frame. Reuse the Zone Feed catalog, then score in slices (`Opt.SLICE_QUESTS = 4`, bus scheduler, about 1.5 ms per slice).

### 4.2 Live player position, level, and faction

Read through `Data/Game.lua` and `Data/Sources/Player.lua`, with Zone Feed helpers as the legacy path:

| Field | Source | Notes |
| --- | --- | --- |
| Map and position | `G.Spot()` / `ZF.zoneFeedPlayerSpot()` | `C_Map.GetBestMapForUnit("player")`, `GetPlayerMapPosition`. `(0,0)` is treated as unknown. |
| Zone map | `G.ZoneMap()` | Walks micro maps up to the zone. |
| World yards | `G.World` / `ZF.worldPos` | `C_Map.GetWorldPosFromMapPos`. Instance ID separates continents. |
| Level, XP, XP max, rested | `UnitLevel`, player XP APIs | `Estimate.LEVEL_XP` for levels 1-59. |
| Faction | `UnitFactionGroup` | `"A"` / `"H"` for flights and sea. Quest rows use `A`, `H`, or `AH`. |
| Race, class | Zone Feed identity helpers | Eligibility. |
| Quest log and progress | live log reader | In-log quests stay eligible. |
| Completed | completed-quest set | Prerequisites and exclusive groups. |
| Hidden / suppressed | Suppress store | Ready turn-ins stay visible. |
| Flight points known | taxi map on `TAXIMAP_OPENED`, saved per character | `RR.knownTaxi()` / `QUESTMEISTER_DB`. Unknown flights are not used once a cache exists. |
| Hearth | `Player.Read` | Optional later; Beta does not require hearth routing. |

Position unknown: both modes keep the last good ranking if one exists (Zone Feed already returns the cached result in combat). With no cache, show "position unknown" and do not invent a world origin.

Level-up, zone change, accept, turn-in, abandon, death, learned taxi, and a move of more than `Opt.FAR_YARDS = 300` from the next stop already replan the engine (`Opt.Trigger`, debounce 2 seconds). Global Mode uses the same triggers.

### 4.3 Road and pathing travel-time data (in progress)

Questmeister ships its own road data. Coverage is partial, and the code already treats it that way.

**`RoadData.lua` (`QM.NAV_ROADS`)**

Guide graph. Nodes are `{ uiMapID, x, y (0-100), label }`. Edges are walkable both ways. Zone quality is stored on `QM.NAV_ROADS.zones`:

- Recorded by walking: Darkshore `1439`, Ashenvale `1440`, Stonetalon `1442`.
- Approximate: the capital `1453`, Elwynn `1429`, Westfall `1436`, Redridge `1433`, Duskwood `1431`, Loch Modan `1432`, Dun Morogh `1426`, Wetlands `1437`.
- Other zones: no `RoadData` graph yet.

About 297 nodes on 11 maps. Better data comes from walking (`/questmeister navrec`, `/questmeister navmark`) and `tools/navgraph.py`.

**`RoadGraphData.lua` (`QM_ROAD_NODES`, `QM_ROAD_EDGES`)**

Travel-time graph used by `RoadRoute.lua`. Header: Eastern Kingdoms (Alliance). About 200 nodes on maps `1417`, `1418`, `1424`, `1426`, `1429`, `1431`, `1432`, `1433`, `1436`, `1437`, `1453`, `1455`. About 217 edges with `yd` walking distance and `danger` (highest hostile level near the segment). 49 nodes `verified=true`, 151 `verified=false`. Flight edges carry `fare` when yards are missing.

**`RoadRoute.lua`**

- Run speed `RR.RUN_YD_PER_MIN = 450`.
- Flight: `FLY_YD_PER_SEC = 25`, board `FLY_BOARD_SECS = 30`, overhead `FLIGHT_OVERHEAD_SECS = 30`, fare seconds `FLIGHT_FARE_SECS = 10`.
- Danger: foot hop with mob level more than `MARGIN = 3` above the character costs `DANGER_SECS = 12` extra seconds per level over the margin.
- Snap: no node within `MAX_SNAP_YD = 1500` means no road route.
- Road plans today run for Alliance only (`enabled()` returns false for Horde).
- A road plan is used for drawing when the target is on another map, or when the terrain gate flags the straight line (`RR.get`).
- Path result includes `secs`, `verified`, `startYd`, `endYd`, `saferSecs`.

**Terrain gate**

`tools/terrain_gate.py` builds a passability mask (cliff faces, known vs unknown tiles). The public readme states that cliff-aware routing is in place for the north of Elwynn Forest and the east of the capital, where terrain has been read. `Hero.flagged` is the runtime hook `RoadRoute` already calls. Where terrain is unread, a straight line may still cross a cliff.

**Straight-line fallbacks already in the tree**

These constants are not the same today. Global Mode must pick one travel reader and document the choice in code comments. Recommended: one `Value.Travel` helper that calls `RoadRoute` first, then `Estimate.Leg`, and never mixes Zone Feed's unpadded world yards with Estimate's padded yards in the same score.

| Reader | Run speed | Padding | Other continent | Unknown |
| --- | --- | --- | --- | --- |
| `ZF.travelMinutes` | 450 yd/min | none on world yards; same map `1 + dist * 3` | 22 min flat | 8 or 10 min |
| `Estimate.Leg` | 420 yd/min | `ROUTE_PAD = 1.3` | sea leg, else 22 min | 8 min |
| `RoadRoute` | 450 yd/min | walked yards on edges | flight hops on the graph | no plan |

Until the graphs cover a zone, Estimate's padded straight line is the honest fallback: real paths are longer than the straight line. Apply `Learn.Travel` zone factor on top, clamped 0.7-1.5 as Learn already does.

### 4.4 Flight paths and hubs

- `FlightData.lua` (`QM.NAV_FLIGHTS`): flight masters, zeppelin masters. Faction field `A`, `H`, or `AH`.
- `Flight.lua`: faction filter, nearest usable master, `MIN_WALK = 900` yards (closer stops are walked), `MAX_START = 2500` yards to the start master.
- `QM.NAV_SEA`: boat and zeppelin links (Booty Bay-Ratchet, Menethil-Auberdine, Menethil-Theramore, Grom'gol-Orgrimmar, Undercity-Orgrimmar, Grom'gol-Undercity), ride 4 minutes, `Estimate.SEA_WAIT = 2`.
- Graph flight nodes (`type="fp"`) on `RoadGraphData.lua` for Alliance Eastern Kingdoms.

A hub for Global Mode is any of: town node, flight master, cluster of givers within `SITE_YARDS`, or a turn-in NPC that serves several ready quests. Travel to a distant hub may be walk, flight (if the character knows the landing), or sea plus walk. The cheapest legal chain wins, using the same hop costs as `RR.hopCost` when the graph can snap both ends.

Horde characters at Beta launch: road graph plans are off. Global Mode still runs, on flight data, sea crossings, and the padded straight-line fallback, with confidence capped at the fallback tier until a Horde road graph ships.

### 4.5 Inputs Global Mode must not require

- A complete world road graph.
- Terrain read for every zone.
- Measured quest times for every quest ID.
- A known flight point at the destination (unknown flights stay unused once the taxi cache exists; the trip then walks or uses a known hub).

---

## 5. Ranking Algorithm

### 5.1 Value unit

Internal math stays XP per minute, matching `Estimate.Quest` and `Bundles.ScoreSet` (`xpPerMin = xp / minutes`). Display and Global Mode sort use XP per hour:

```
xpPerHour = xpPerMin * 60
```

`/qm plan` already prints `XP/hr`. Zone Feed rows today print `XP/min`. Both modes of this feature print `XP/hr` on the panel, and may keep `XP/min` in the `/qm feed why` detail line so old explanations stay readable.

### 5.2 Hard rules before any score

A quest that fails a rule is left out, with the rule name kept for `/qm value why`. Use `Rules.Check` and `Eligible.Check` as they stand:

- hidden, completed, required level, unavailable
- dungeon / raid unless the dungeon setting is on
- PvP unless `rules.pvp`
- elite unless elites are shown or `soloEliteMax` allows
- gray: `level - quest.level > grayCutoff` (default 5)
- prerequisites and exclusive groups
- missing materials (`Rules.NeedsMaterials`)
- faction, race, class (`Eligible.Check`)

Danger (`Rules.Danger` on deaths per hour) runs after the estimate, as the optimizer does today. A dangerous quest is filtered, not silently scored high.

### 5.3 XP

Reuse `Estimate.Quest` for one quest:

- Level share `Estimate.QuestShare` / `Estimate.QuestXp`
- Kill XP `Estimate.MobXp` with the Forever green factor `GREEN = 0.88`
- Rested doubles kill XP until the pool runs out
- Chain value at depth 1: `LAMBDA = 0.4`, reach half-life 15 minutes
- Red quest not in the log: `RED_GAP = 6`, `RED_FACTOR = 0.1`
- Currency and empty shells: 0 XP
- Missing compiled XP: `GuessXp`, and mark estimated

Trip XP is the sum of member quest XP plus shared kill XP from the bundle ledger (each kill counted once, as `Bundles.ScoreSet` already does).

### 5.4 Time

Trip minutes:

```
travelMinToHub     -- live leg, section 5.6
+ pickup and turn-in stops
+ objective work (calibrated speeds, respawn wait, WAIT_SHARE)
+ risk minutes (deaths * DEATH_MIN)
```

Work time is divided by faded guide favor `Gf`, matching `Estimate.Quest`. Travel is not divided by favor.

Minimum trip minutes: at least 1, so a zero-time divide cannot occur. Zone Feed already uses a 1 minute floor in spirit (`MINMIN = 1` on quest times).

### 5.5 Amortizing travel: clusters and hubs vs single quests

This is the core of "bang for the buck."

**Single quest, travel charged in full**

```
singleXpPerHour = 60 * questXp / (travelToGiver + questWorkMin)
```

A distant 1,000 XP quest with 25 minutes of travel and 10 minutes of work scores `60 * 1000 / 35 ≈ 1714 XP/hr`.

**Cluster, travel charged once**

Build candidate clusters the way the optimizer already builds bundles:

- Seed from the best local quests at a hub (`Bundles.SEEDS = 4`, `NEAR = 12`).
- Add a quest only when the bundle stays valid (follow-ups present, exclusive pairs absent).
- Cap `MAX_QUESTS = 6`.
- Score with `Bundles.ScoreSet` so shared sites, shared NPCs, and shared kills are not paid twice.
- Charge `travelMinToHub` once, from the player to the hub (nearest giver or flight landing of the cluster).

```
clusterXpPerHour = 60 * clusterXp / (travelMinToHub + clusterWorkMin)
```

Five quests that share a hub, 4,000 XP, 8 minutes travel, 40 minutes work: `60 * 4000 / 48 = 5000 XP/hr`. That cluster beats the single distant quest even if one of the five looks weak alone.

**Trip rule already in Bundles**

Keep `Bundles` trip rule (section 11.5 of the optimizer notes in `Bundles.lua`): a member whose removal saves mostly travel stays only if its own XP per minute clears the bundle rate. Global Mode applies that rule after travel to the hub is added, so a tag-along quest that exists only because the player is already going still has to earn its keep.

**Hub-first order**

Keep `Opt.HubFirst`: while the player stands at a hub (`SITE_YARDS`), due turn-ins at that hub come first, then pickups at that hub, before travel away. Global Mode uses the same order when the chosen trip's hub is the hub under the player's feet.

**Do not amortize across unrelated zones**

Travel is amortized inside one hub or cluster only. Two zones 20 minutes apart are two trips. A later phase may score a two-hub tour; Beta does not.

**Farming comparison**

Keep the farming baseline (`Opt.Baseline`, `Estimate.FarmRate`). If the best trip's XP/hr is below farming at the destination after travel, Global Mode says so and may list the farm spot, matching `/qm plan` ("no bundle beats farming"). Zone Mode keeps the current rule: a bundle under the local farming rate is not offered as a pick.

### 5.6 Travel time from the live position

`Value.Travel(from, to, ctx)` returns `{ minutes, how, confidence, yards?, verified? }`.

Order of trust:

1. **Road graph plan** (`RR.plan`) when the graph is loaded, faction is allowed, both ends snap within 1500 yards, and a path exists. Minutes = `plan.secs / 60`, plus snap yards at run speed. `how = "road"` if `plan.verified`, else `"road_est"`. Danger penalty from `RR.hopCost` is included in `secs`.
2. **Flight or sea chain** when the graph cannot snap, but a known flight or a faction sea link is cheaper than walking. Use `Flight.lua` rules and `Estimate.SeaLeg`. `how = "flight"` or `"sea"`.
3. **Partial road**: one end snaps, the other does not. Walk the snapped part on the graph, then pad the leftover straight line. `how = "partial"`.
4. **Padded straight line** (`Estimate.Leg` world yards, `ROUTE_PAD = 1.3`, zone travel factor). If the terrain gate flags the line, multiply by `TERRAIN_PENALTY` (start value `1.35`) or, when a road detour exists, use the detour even if snap is slightly over 1500 yards (cap 2000 yards for this case only). `how = "world"` or `"terrain"`.
5. **Same-map fallback** without world positions: Estimate's `1 + mapDist * 3`. `how = "map"`.
6. **Unknown**: `UNKNOWN_LEG = 8`. `how = "guess"`.

Horde, missing graph, or snap failure skip step 1 and start at step 2.

Cache legs per plan (`ctx.legCache`), as Estimate already does. Invalidate on position bucket change (Zone Feed already buckets position to 0.1 map units in its signature), level change, taxi learned, and road serial (`RR.serial`).

### 5.7 Tunable weights

Start values live in one table, `Logic/Value.lua` (new) or a `Value` section of `Logic/Settings.lua`. Slash can read them; changing them is a later options row, not a Beta requirement. Names and starts:

| Key | Start | Role |
| --- | --- | --- |
| `travelWeight` | `1.0` | Multiplies `travelMinToHub`. `1.0` means a travel minute costs the same as a work minute. Raise above 1 to prefer staying put. |
| `workWeight` | `1.0` | Multiplies work, stops, and risk. |
| `clusterBonus` | `1.0` | Multiplies cluster XP/hr after scoring. Leave at 1.0 at launch; clustering already wins by sharing travel. |
| `confidenceFloor` | `0.55` | Lowest multiplier applied to XP/hr from the confidence tier (section 6). Stops a guessed distant trip from outranking a measured local trip on optimistic travel. |
| `terrainPenalty` | `1.35` | Straight-line multiplier when the terrain gate flags a cliff or the tile is unread and the hop is longer than 400 yards. |
| `horizonSoft` | `90` | Minutes of travel at which Global Mode still lists a trip but marks it "long trip". |
| `topN` | `8` | Trips shown. |
| `stable` | `0.10` | Same as `Opt.STABLE`: a new top trip replaces the committed trip only when it is this much better. |

Score used for sort:

```
rankScore = xpPerHour * confidenceMul * clusterBonus
minutesForRate = travelWeight * travelMinToHub + workWeight * tripWorkMin
xpPerHour = 60 * tripXp / minutesForRate
```

At the start values, `rankScore` is XP/hr times confidence. That is the bang-for-the-buck number.

Weights are data, not hidden constants scattered across UI files. Tests pin the start values.

### 5.8 Sort and stability

1. Drop trips with `tripXp <= 0`.
2. Sort by `rankScore` descending, then by `travelMinToHub` ascending, then by stable quest ID order.
3. Apply `Opt.Keep`-style stability: keep the committed trip unless the new top is at least 10 percent better.
4. Exploration margin `Bundles.EXPLORE = 0.05` may keep a close second trip visible as "or", matching bundle listing.

### 5.9 Edge cases

| Case | Behavior |
| --- | --- |
| Position unknown | No Global rank. Chat: position unknown. Zone Mode uses last cache or the same message. |
| Catalog still building | Same Zone Feed message: list fills in within a few seconds. |
| In combat | Return the last result, as `ZF.zoneFeedCompute` does. |
| Player in a capital | Rank trips out of the city. Farming baseline from a spot elsewhere. |
| Ready turn-in in another zone | Eligible as a turn-in trip. Travel to the finisher counts. |
| Quest in log, not complete | Not a Global pickup. Questing lane still shows it. |
| Follow-up locked | Hidden until the earlier quest is done, unless the earlier quest is in the same cluster (`after` / depth-1 follow-ups). |
| Red or hard quest | Keep current factors so they cannot top the list. |
| Estimated XP | Confidence drops one tier; Zone Feed `* 0.8` may remain on Zone Mode score. |
| Other continent, no legal sea | Flat 22 minutes, confidence `guess`, row says other continent. |
| Flight landing unknown | Do not use that flight. Walk or use a known hub. |
| Horde character | No Alliance road plan. Flight, sea, padded line. Beta note names the gap. |
| Snap over 1500 yards | No full road plan. Partial or straight-line path. |
| Terrain unread | Straight line allowed, `terrainPenalty` if hop > 400 yards, confidence not higher than `partial`. |
| Terrain flagged cliff | Prefer road detour; else apply `terrainPenalty` and mark `terrain`. |
| Single quest vs cluster at same hub | Cluster wins when its rankScore is higher. Show the cluster as one trip with member names. |
| All trips below farming | Say farming wins, with XP/hr, as `/qm plan` does. |
| Empty eligible set | "No quest trip to suggest from here." |
| Suppressed quest | Out of Pick Up, unless it is a ready turn-in. |
| Goal `rep` | Zone Mode may keep Zone Feed rep ranking. Global Mode stays on XP/hr and prints that Global Mode ranks for XP. |
| Dungeon toggle off | Dungeon quests stay out of both modes. |
| Two trips within 5 percent | Keep stable order; do not flicker the star on every position tick. Debounce 2 seconds. |

### 5.10 Worked comparison (for tests)

Player in Goldshire, level 12, Alliance, Elwynn roads present.

- Local cluster: 4 Elwynn quests, 2,200 XP, 6 min travel, 28 min work. Rate `60 * 2200 / 34 ≈ 3882 XP/hr`. Confidence `road` or `road_est`.
- Distant cluster: 5 Wetlands quests, 3,600 XP, 22 min travel, 36 min work. Rate `60 * 3600 / 58 ≈ 3724 XP/hr`. If the Wetlands graph is approximate, confidence `road_est` applies `confidenceMul` (section 6) and the local cluster stays first.
- Single Barrens quest: high XP, sea plus walk. Travel wipes the rate unless the local zones are dry.

Tests should pin at least these three shapes: local cluster beats distant cluster after travel; distant cluster wins when local quest XP is dry; guessed travel cannot outrank a road-timed local trip of similar raw rate.

---

## 6. Beta Labeling and Graceful Degradation

### 6.1 Explicit Beta badge and messaging

Global Mode is labeled Beta everywhere the player can see it:

- Mode switcher: `Global (Beta)`.
- Three Lanes summary line, while Global Mode is on: `Global Mode (Beta): XP/hr after travel. Road data is still growing.`
- Each Global Mode row: travel source in short form (`road`, `flight`, `sea`, `partial road`, `straight line`, `guess`).
- Slash: `/qm value global` prints `Global Mode (Beta) on.`
- `/qm` help lists `value global` with the Beta tag.
- First time a character turns Global Mode on: one chat notice with the same Beta sentence. Do not repeat every login; `/qm value status` repeats it on request.

Zone Mode has no Beta badge.

Player-facing sentences stay plain. No claim that travel times are complete. The public readme already says route data is rough in some zones; Global Mode uses the same honesty.

### 6.2 Confidence tiers

Every travel leg and every trip carries one tier. The trip tier is the worst leg tier on that trip (travel to hub, then hub-local legs).

| Tier | When | Cue on the row | `confidenceMul` start |
| --- | --- | --- | --- |
| `road` | Full `RR.plan`, path `verified`, both snaps within 1500 yards | `road` | `1.00` |
| `road_est` | Full plan, but any node unverified or zone marked approximate | `road est.` | `0.92` |
| `partial` | Partial graph, or flight/sea plus a known walk, or recorded `RoadData` zone without a `RoadGraphData` path | `partial` | `0.84` |
| `line` | Padded straight line, terrain not flagged | `straight line` | `0.72` |
| `terrain` | Straight line with unread terrain or a cliff flag | `rough terrain` | `0.64` |
| `guess` | Unknown leg, flat other-continent charge, missing world positions | `guess` | `0.55` |

`confidenceMul` never drops below `confidenceFloor` (0.55). A guess is still listed; it cannot look as sure as a road plan.

Recorded zones (`RoadData` quality `recorded`) may use tier `road` for guide legs even before every `RoadGraphData` node is verified, once a walked path exists between the snaps. Approximate zones stay at `road_est` until nodes are verified or a recording pass lands.

### 6.3 Fallback order (repeat)

Road graph, then flight or sea, then partial road, then padded straight line with terrain penalty, then guess. Never skip to guess while a cheaper honest leg exists. Never hide Global Mode because a zone has no road.

### 6.4 How accuracy improves as road data grows

The scoring formula does not change when data grows. Only `Value.Travel` answers change:

- A new node within 1500 yards turns a straight-line leg into a snap plus path.
- A verified node can lift `road_est` to `road`.
- A recorded walk (`navrec` / `navgraph.py`) fills `RoadData` and, after a graph build, `RoadGraphData`.
- A learned flight point opens a cheaper hub chain.
- A terrain read lets the gate flag cliffs, so the straight line is no longer trusted.
- `Learn.Travel` tightens the zone factor as measured legs accumulate (clamp 0.7-1.5).

When a data drop lands, bump `RR.serial` (or a `Value.travelRev`) so caches rebuild. The panel confidence cues move from `straight line` toward `road` with no mode change and no weight change.

### 6.5 Sparse-data rules at Beta launch

- If fewer than half of the top 8 trips have tier `road` or `road_est`, the summary line adds: `Most travel times here are estimates.`
- A trip with tier `guess` never receives the top-pick star unless every listed trip is `guess`.
- Zone Mode remains the default, so a new player is not dropped into Beta ranking.
- `/qm value status` prints coverage: maps with a road graph, recorded vs approximate, taxi cache present or not, and the share of the last Global list that used each tier.

### 6.6 What Beta must not do

- Must not present straight-line minutes as road minutes.
- Must not use an unknown flight.
- Must not rank a Horde character on the Alliance-only graph.
- Must not drop the Beta label because one continent looks complete.

---

## 7. UI / Panel Integration

### 7.1 Where it lives

Three Lanes (`Lanes.lua`, frame `QuestmeisterLanesFrame`, 860 x 570) is the live panel. Header band today: title, Rescan, Zones / Class tabs, level key, Show Elite pill, summary line at y = -88, then three lanes.

Add a mode switcher on that header band, same chrome as the Zones / Class tabs (`tabButton` pattern: wash, underline, click sets mode):

- `Zone` (default)
- `Global (Beta)`

Place the switcher on the tab row, to the right of Class, or on the summary row if the tab row is full. Do not add a fourth lane. Do not open a new top-level frame for Beta.

The summary line shows mode, top trip XP/hr, and the Beta sentence when Global Mode is on.

### 7.2 Beta badge

A small text badge `BETA` in the Global tab label (`Global (Beta)` is enough if space is tight). Color: existing steel or gold star color, not a new palette. Tooltip on the Global tab:

```
Global Mode (Beta): ranks quest trips by XP per hour after travel from where you stand. Travel uses Questmeister road, flight, and sea data, and a straight-line estimate where a road is missing. Accuracy rises as road data grows.
```

### 7.3 Row content

Pick Up rows in both modes show:

- Quest or cluster title (cluster: hub name plus quest count, member names on the tooltip)
- Zone
- Level box (existing)
- Travel minutes (`~N min travel`)
- XP/hr
- Confidence cue (Global Mode always; Zone Mode when the leg is not `road`)
- Top-pick star on the best row, same star as today (`XP per minute` key text becomes `XP/hr` on the key box, or keep both units on the key)

Tooltip adds: XP, work minutes, travel `how`, confidence tier, and the Beta note in Global Mode.

Click: existing select and route. Right-click: quest details. Shift-click: pick the quest for Guide me. With a chat box open, Shift-click links the quest and does not pick. Ctrl-Shift-click: Suppress.

### 7.4 Confidence cue

Short text on the row, not a color-only signal. Optional tint: cyan for `road`, steel for `partial` / `line`, mute for `guess`. The words stay, so the cue is readable without color.

### 7.5 Other live views

- **Lodestar:** unchanged in Beta, except the hero line may show `Global (Beta)` when that mode chose the routed quest.
- **Route picker and dotted path:** unchanged. Travel minutes on the picker stay route minutes.
- **Quest log / old list:** no Global ranking. `/qm quests old` stays the old list.
- **Class tab:** unchanged. Class quests stay on that tab.
- **Options panel:** one checkbox `Start in Global Mode (Beta)` is optional. Slash and the header switcher are enough for launch.
- **Combat:** do not rebuild the Global list in combat; keep the last paint, matching Zone Feed.

### 7.6 Empty and error states

- Building catalog: existing Zone Feed sentence.
- Position unknown: `Questmeister cannot read your position, so Global Mode is paused.`
- No trips: `No quest trip beats the current options from here.`
- Engine or data error: keep the quest log visible, same as the Zone Feed error path in `Panel.lua`.

### 7.7 Scale and chrome

Honor `/qm scale`. Use `NAV.TL.fs`, neon chrome, and existing lane colors. Global Mode does not recolor the three lanes.

---

## 8. Slash Command Additions

Conventions from `Slash.lua`:

- `/questmeister` and `/qm` share one handler.
- Input is trimmed and lowercased, except coordinate routes which keep raw label text.
- Bare `/qm` prints the help line.
- A bare toggle command reports state; `on` / `off` change it.
- Chat prefix: `|cff88ccffQuestmeister|r `.
- Player commands belong in the help line and, when the feature ships, in `README-public.md`. Developer-only commands stay off the public readme (`tools/precheck.py` already enforces that split).

### 8.1 New commands

| Command | Action |
| --- | --- |
| `/qm value` | Report mode, top trip or top Zone pick, XP/hr, travel minutes, confidence. Does not change mode. |
| `/qm value zone` | Switch to Zone Mode. Print `Zone Mode on.` Refresh Three Lanes. |
| `/qm value global` | Switch to Global Mode (Beta). Print `Global Mode (Beta) on. Travel uses road data collected so far.` Refresh Three Lanes. |
| `/qm value status` | Mode, Beta note if Global, catalog state, position known or not, road coverage summary, confidence mix of the last list. |
| `/qm value why <questID>` | Explain one quest: rules, XP, work minutes, travel minutes and `how`, confidence tier, cluster membership, rankScore. Same role as `/qm feed why`. |
| `/qm value print` | Print the current mode's top list to chat (Zone: current zone picks; Global: top trips). |

`/qm value` with an unknown tail prints:

```
usage: /questmeister value [zone|global|status|print|why <questID>]
```

### 8.2 Help line

Append to the existing help string in `Slash.lua`:

```
value [zone|global|status|print|why <questID>]
```

Keep `/qm feed`, `/qm goal`, `/qm plan`, and `/qm engine` as they are. Zone Feed commands still work in Zone Mode. In Global Mode, `/qm feed` may print the Zone Feed list with a note that the panel is in Global Mode.

### 8.3 Saved state

- `settings.valueModeByChar[characterKey] = "zone" | "global"`
- Missing key means `"zone"`.
- `/reload` restores the character's mode.
- Do not write ranking results to `QUESTMEISTER_DB`. Zone Feed already keeps results in a session cache; Global Mode does the same.

### 8.4 Relation to existing optimizer commands

`/qm plan` remains the engine plan for the local loop. `/qm value` is the player-facing value view. When the engine is on, Zone Mode's top pick should not contradict `/qm plan` without a printed reason (stability hold, farming baseline, or confidence). Global Mode may disagree with `/qm plan` because `/qm plan` is local; `/qm value status` can say `engine plan is local; Global Mode counts travel to other zones.`

---

## 9. Phased Rollout Plan

Road data is the long pole. The product can ship the two modes before the graph is world-complete, as long as Beta labeling and fallbacks are real.

### Phase 0: specification (this document)

- Spec merged under `docs/`.
- No toc, slash, or panel change.

### Phase 1: Zone Mode named, Global Mode skeleton

- Mode switcher and saved mode.
- Zone Mode: current ranking, plus XP/hr and travel minutes on the row.
- Slash: `value`, `value zone`, `value global`, `value status`.
- Global Mode can rank with Estimate legs only, fully labeled Beta, confidence `line` / `guess`.
- Tests: mode save, slash usage, Zone Mode matches current Zone Feed order on a pinned fixture.

### Phase 2: Global Mode Beta with clusters and travel reader

- `Value.Travel` with the fallback order in section 5.6.
- Cluster trips via existing Bundles.
- Confidence tiers and cues.
- `/qm value why` and `/qm value print`.
- Slice the global scan; stay inside the frame budget.
- Tests: amortization, Horde fallback, unknown position, combat cache, other continent.

### Phase 3: road and flight in the score

- Alliance Global legs use `RR.plan` when snaps succeed.
- Known flights and sea crossings enter `Value.Travel`.
- Terrain penalty when the gate flags a line.
- Status command prints coverage.
- Tests: `tools/test_road_route.lua` fixtures reused for travel minutes; Wetlands and Duskwood routes already have tests.

### Phase 4: road-data maturation

- Recording passes for zones still approximate or missing.
- Horde road graph, so Horde Global Mode can leave the fallback-only cap.
- More `verified=true` nodes; confidence mix on `/qm value status` should move toward `road`.
- Terrain gate expanded past Elwynn north and the east of the capital.
- No Beta exit yet unless section 9.6 is met.

### Phase 5: full release of Global Mode

Beta label comes off only when all of these hold:

- Road or recorded coverage for the leveling zones of both factions that Global Mode commonly recommends (at least the zones that appear in the top trips of the replay fixtures).
- Horde Global Mode can take a road or recorded plan, not only a straight line.
- In replay fixtures, median travel-minute error against recorded walks is within 20 percent on covered zones.
- Fewer than 25 percent of top-8 Global trips on those fixtures use tier `line`, `terrain`, or `guess`.
- Public readme and changelog describe Global Mode without the Beta tag.
- `/qm value status` no longer prints the Beta sentence.

Until then, every Global Mode surface keeps the Beta label, even if one faction's graph looks strong.

### 9.1 Rollout rules

- Default remains Zone Mode through Phase 5.
- A data-only road update does not need a scoring change.
- A scoring-weight change needs a changelog line and a test pin.
- Do not bump the toc version for the spec-only merge.

### 9.2 Suggested implementation map

| Piece | Where |
| --- | --- |
| Travel reader, tiers, weights, trip rank | new `Questmeister/Logic/Value.lua` (pure Lua 5.1) |
| Catalog and eligibility | `ZoneFeed.lua`, `Logic/Rules.lua`, `Logic/Eligible.lua` |
| Bundle / cluster score | `Logic/Bundles.lua`, `Logic/Estimate.lua` |
| Road minutes | `RoadRoute.lua`, `RoadGraphData.lua`, `RoadData.lua` |
| Flights and sea | `Flight.lua`, `FlightData.lua` |
| Panel switcher, badge, row fields | `Lanes.lua` |
| Slash | `Slash.lua` |
| Player state | `Data/Game.lua`, `Data/Sources/Player.lua` |
| Tests | `tools/test_value_zone.lua`, `tools/test_value_global.lua`, travel fixtures |
| Player text at ship | `README-public.md`, `CHANGELOG.md` |

Load order: `Logic/Value.lua` after `Logic/Optimizer.lua` and before `Core/Boot.lua`, and only once the file is listed in `Questmeister.toc`.

### 9.3 Checks before a runtime merge

From the repository root:

```
python3 tools/precheck.py
for t in tools/test_*.lua; do lua5.1 "$t" . || break; done
```

New tests must cover both modes, Beta strings, confidence tiers, and the fallback order. Public readme text must not list developer commands.

---

## Appendix A. Existing constants the implementation should reuse

- Zone Feed run speed 450 yd/min; other continent 22 min; turn-in 1 min.
- Estimate run speed 420 yd/min; `ROUTE_PAD` 1.3; `UNKNOWN_LEG` 8; `SEA_WAIT` 2.
- RoadRoute run speed 450 yd/min; snap 1500 yards; danger 12 seconds per level over margin 3.
- Optimizer: 40 scored, 60 facts, debounce 2 s, far replan 300 yards / 30 s, level band 2, stable 0.10.
- Bundles: 6 quests, 5 bundles, site 150 yards.
- Rules: gray cutoff 5, horizon 60 min, max deaths per hour 1, flights on, dungeons off, elites off.
- Stall reach 15 min.
- Three Lanes caps: 8 / 3 / 4.
- Quest times: 5 samples before the speed factor, blend K = 2.

## Appendix B. Glossary

- **Trip:** one ranked unit in Global Mode: cluster, single quest, or ready turn-in, with travel from the live position.
- **Hub:** town, flight master, or giver cluster the trip travels to.
- **XP/hr:** XP per hour, `60 * XP / minutes`.
- **Confidence tier:** how the travel minutes were obtained (`road` through `guess`).
- **Zone Mode:** local ranking near the player.
- **Global Mode (Beta):** world ranking by XP/hr after travel.
