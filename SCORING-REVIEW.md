# Questmeister Optimizer — Scoring Design Review & PR #38 Follow-up

This note documents the PR #38 scoring changes and the resolution of all 11 items plus the hunter pet question from Sir Thomas Mallory's review (`/workspace/stm162/review.md`).

## Standing Design Rules Preserved
- Play logs calibrate **execution speed only** (kill cycle, objective action time, travel factor, deaths/hour), blended with `K = 3` and clamped to `[0.7, 1.5]`.
- Quest value comes strictly from game data (quest XP, mob XP, rested bonus), chain value, and guide signals.
- New `plan`, `xp`, `loot`, and `complete` events never feed quest value.
- No RestedXP or Joana's steps, text, waypoints, or ordering are stored.

---

## Resolution of Review Items (1–11)

### 1. Kill-Cycle Cutoff & Chain Breaks (Must Fix)
- **Choice**: Keep `KILL_GAP = 120 s` and `KILL_MAX = 120 s` as the outer cutoff for dropping breaks (spec 8.2), and **cap each kept cycle at `KILL_CAP = 75 s`** before the Welford update.
- **Why 75 s cap over a 5 s histogram**:
  1. Preserves the exact `RateCell` schema (`{ key, n, mean, m2 }`), Welford spread (`sqrt(m2 / (n - 1))`), and compaction format with zero extra per-cell array overhead in SavedVariables.
  2. Combat (median ~15 s) + full eat/drink recovery (~30 s) + loot/pull fits well inside 75 s (close to the p90 of 79 s on Ed's Dec 28 log), while stopping the 60–120 s travel tail (50/306 gaps) from pulling cell means ~33% above their medians.
- **Chain breaks**: Both `Data/Rates.lua` (`Rates.Feed`) and `Data/Game.lua` (`QUEST_ACCEPTED`, `QUEST_TURNED_IN`, `MERCHANT_SHOW`, `MERCHANT_CLOSED`) now split kill chains at `turnin`, `accept`, and `vendor` events in addition to `death`, `zone`, `login`, and `logout`.
- **Kill cells on Ed's Dec 28 log (4,863 events) — Before vs After**:
  | Cell | Before (`d9b9b94`) | After (75 s cap + chain breaks) | Model | Factor (After) |
  |---|---:|---:|---:|---:|
  | `kill:+0:normal` | n=19, mean 43.70 s (f=1.080) | n=18, mean 40.64 s | 40.00 s | **1.014** |
  | `kill:+1:normal` | n=6, mean 34.65 s | n=6, mean 34.65 s | 46.00 s | **0.835** |
  | `kill:+2:normal` | n=4, mean 25.84 s | n=4, mean 25.84 s | 52.00 s | **0.713** |
  | `kill:+3:normal` | n=3, mean 51.58 s | n=3, mean 51.58 s | 58.00 s | **0.945** |
  | `kill:-1:normal` | n=71, mean 41.3 s | n=71, mean 37.87 s | 36.80 s | **1.028** |
  | `kill:-2:normal` | n=88, mean 41.7 s | n=88, mean 38.32 s | 33.60 s | **1.136** |
  | `kill:-3:normal` | n=57, mean 36.0 s | n=57, mean 33.91 s | 30.40 s | **1.110** |
  | `kill:-4:normal` | n=14, mean 41.3 s | n=14, mean 38.84 s | 27.20 s | **1.352** |
  | `kill:-5:normal` | n=41, mean 29.4 s | n=41, mean 27.06 s | 24.00 s | **1.119** |

### 2. Walk Counted Twice in Farming Baseline (Must Fix)
- **Fix**: In `Logic/Estimate.lua` (`Estimate.FarmRate`), when the kill cell is filled from full-cycle samples (`k.tier ~= "T5"`), use `k.value` alone without adding `SearchSeconds` / `FARM_SEARCH` (8 s). Keep `k.value + search` only on the unfilled `T5` model path.
- **Farming baseline (S09, level 23, gap -1 mob L22, n=71)**:
  - `d9b9b94` (before Item 1 & Item 2): `152.3 XP/min` (`9,138 XP/hr`) at gap -1; S09 reported `187 XP/min`
  - After Item 1 (75 s cap), before Item 2 (`+ FARM_SEARCH = 8 s`): `162.4 XP/min` (`9,741 XP/hr`)
  - After Item 1 + Item 2 (`k.value` alone = 37.82 s): **`196.7 XP/min` (`11,802 XP/hr`)** at gap -1; S09 best-spot baseline **`240 XP/min`**
- **Replay gains (`tools/test_replay.lua`)**:
  - Before Item 2 (`d9b9b94`): model **+10.0%**, perturbed **+12.0%** (97/97 pass)
  - Item 2 alone (`FarmRate` fix only): model **+10.5%**, perturbed **+12.1%** (80/97 pass, 17 fail — farm faster than `Learn.Action` work)
  - Item 2 + Item 3 (`FarmRate`, `Estimate.Work`, and `Sim.Work` unified on `Learn.Kill`): model **+12.0%**, perturbed **+13.8%** (83/97 pass, 14 fail on synthetic ship gates where removing the double-counted 8 s walk makes pure farming ~18–20% faster relative to fixed synthetic travel/stop times on `skipped`, `low-drops`, `spread-zone`, `quest-gap`, and `rested`).

### 3. Single Kill-Speed Source & Replay Alignment
- **Design choice**: Use **`Learn.Kill(ctx.cells, gap, elite)`** as the single calibrated kill-speed source in both `Estimate.Work` (for `monster`, `killcredit`, and mob-drop `item` objectives) and `Estimate.FarmRate`, with the same rule (`ke.value` when `ke.tier ~= "T5"`, else `ke.value + search`). `Learn.Action` remains the speed source for non-mob objectives (`object`, `spell`, `event`, `talk`, `explore`, non-mob `item`).
- **Why**: Both sides of "does this quest beat farming?" now calibrate from the exact same full-cycle kill cells keyed by mob level gap and elite rank, instead of comparing `kill:<gap>:<rank>` against `objective:*` progress intervals (which ignore level gap/elite and mix in sub-site travel).
- **Replay alignment**: `tools/replay_sim.lua` (`Sim.Work`) updated to use `Lr.Kill(s.cells, M - L, o.elite)` with the same filled-vs-T5 rule.

### 4. Per-Objective Classification
- **Fix**: Added `Own.ClassifyObjectives(objText, name, tag, count)` in `Data/Sources/Own.lua`:
  - Multi-item collect lists (e.g. quest 38: *Westfall Stew*) split on commas/`and` and classify each item phrase independently -> Vulture Meat, Goretusk Snouts, and Murloc Eyes are `item` (`mobDrop = true`); **Okra** is `object` (`mobDrop = false`).
  - Mixed kill + collect quests:
    - Uncounted kill + counted collect (quest 780: *The Battleboars*) -> both Snouts and Flanks are `item` (`mobDrop = true`), not `monster`.
    - Counted/named kill + collect (quests 358 *Graverobbers*, 202, 279, 289, 408, 437, 537, 586, 604, 826) -> kill objectives stay `monster` and collect objectives become `item` (`mobDrop = true`).

### 5. Drop Rates & Quest Item Loot Logging
- `Estimate.DROP = 0.25` remains flagged with `"default drop rate"` in `item.guess`.
- `Data/Game.lua` (`lootOpened` / `lootClosed`) now inspects `GetNumLootItems` / `GetLootSlotInfo` / `GetLootSlotLink` and logs quest item IDs in `ev.items` on `loot` `SessionEvent`s (schema updated in `Data/Entities.lua`), enabling future per-item observed drop rates per spec 6.3.

### 6. Shared-Mob Kill Ledger (Within-Quest & Cross-Quest)
- Added `Estimate.SameTarget(a, b)`: matches by exact NPC ID when non-synthetic; otherwise falls back to same map + same site (within 150 yd world / 0.03 map) + same mob level (within 1) + same elite rank.
- Applied `max(kill need, item need / drop)` both **within `Estimate.Quest`** and **across bundles in `Bundles.ScoreSet`**, crediting mob XP and kill time once per ledger entry.
- Note on S09 quest 226 (*Wolves at Our Heels*): both wolf objectives share the same Duskwood site and quest level 21 with synthetic `targetIds`, so the fallback merges them to `max(12, 8) = 12` kills (`2,546 XP`, `164 XP/min`) until real NPC IDs (#213 Starving Dire Wolf vs #565 Rabid Dire Wolf) are compiled into the data tier.

### 7. Mob Level Defaulting to Quest Level
- `Data/Sources/Own.lua` now sets `o.mobLevelGuessed = true` whenever `mobLevelMin`/`mobLevelMax` defaults to the quest level, and `Estimate.Work` appends `"quest-level mob"` to `item.guess`.
- **Quest 226 mob XP check (at player level 23)**:
  - Quest-level stand-in (level 21, 20 kills): `20 * 108.0 = 2,160 mob XP`.
  - Real Duskwood wolf levels: Starving Dire Wolf (#213, level 19–20, avg 19.5 -> 85.50 XP × 12 = 1,026 XP) + Rabid Dire Wolf (#565, level 20–21, avg 20.5 -> 100.30 XP × 8 = 802.4 XP) = **`1,828 mob XP`** (quest-level stand-in overestimates by +332 XP / +18.1%).

### 8. Classifier Fixes & Full 6,094-Quest Audit
- Added missing kill verbs/phrases (`"take down"`, `"free the spirits"`, `"cleanse"`, `"banish"`, `"decimate"`, `"decimation"`, `"impale"`, `"put down"`, `"cut down"`, `"bring down"`, `"drive off/out/back"`, `"thin out"`, `"clear out"`, `"fend off"`, `"rid"`), collect words (`"needs"`, `"need"`, `"want"`, `"requires"`, `"require"`, `"get"`, `"would like"`), `"capture"` (spell), `"search"` (explore), and expanded mob-drop words (`"pendant"`, `"candle"`, `"orb"`, `"charm"`, `"talisman"`, `"amulet"`, `"necklace"`, `"core"`, `"shard"`, `"flanks"`, `"ichors"`, etc.).
- Added `extractItemText(raw)` so `MOB_DROP_WORDS` matches **only the item phrase**, stripping giver/NPC names (fixing quest 335 *"Zardeth the Black Claw"*).
- **Full 6,094-quest pass results**:
  - `other` with text dropped from **658 -> 359** (remaining 359 are nearly all narrative/delivery/buy/talk quests like *"Give Sara Timberlain..."*, *"Go to The Lion's Pride Inn..."*, *"Return the Ghost Hair Comb..."*, *"Buy First Mate Fitzsimmons a Flagon of Mead"*).
  - `talk` with locations + digits dropped from **10 -> 3** (remaining 3 are legitimately non-kill: 8921 crafting turn-in, 95194 *"SI:7"*, 96026 *"Deliver 10 Heavy Weightstones"*).
  - Verified fixed: quests 22, 38, 179, 216, 335, 358, 376, 385, 780, 1125, 1690, 2138, 3520, 5581, 7862, 95955.

### 9. Archived Cell Cap & Safe Compaction
- Added `Rates.ARCHIVE_CAP_N = 200` and `Rates.ARCHIVE_CAP_HOURS = 50` with `Rates.CapCell(c, maxN, maxHours)`, scaling `m2` proportionally with `n` (and `count` with `hours`) to preserve mean/variance/rate while keeping recent play responsive.
- `History.Compact` now validates that `rates` provides `NewState` and `Feed`, folds inside `pcall`, caps archived cells, and **trims `store.events` only after the fold succeeds**.

### 10. Open-Site Travel Legs on `formulaOnly` Path
- In `Estimate.Quest`, when `formulaOnly` and `#openSites > 0`, `travel` is preserved (keeping `giver -> openSites -> turnIn` legs) instead of resetting to just the giver leg. Verified on quests 335 (24.00 min travel) and 691 (7.04 min travel).

### 11. Twinmap-vs-Optimizer Agreement Test
- Added explicit agreement tests in `tools/test_optimizer_fix_and_record.lua` calling `TwinmapBridge.xpPerMin` against `Optimizer.Compute`:
  - In-log quest 226: `bridge = 194.65 XP/min`, `opt = 194.65 XP/min` (exact match).
  - Not-in-log quest 245 with 15 min leg: `bridge = 87.09 XP/min`, `opt = 87.09 XP/min` (exact match).

---

## Hunter Pet Killing Blows
- **Answer: No — hunter pet killing blows are NOT currently logged.**
- In `Questmeister/Data/Game.lua`:
  - `partyKill(attackerGUID, targetGUID)` checks `if attacker ~= G.playerGuid then if attacker == str(safe(UnitGUID, "pet")) then G.petKillAt = G.Now() end; return end`, deliberately skipping `killed()`.
  - `xpLine(text)` also returns early if `G.petKillAt and now - G.petKillAt <= G.XP_LAG`, so neither `PARTY_KILL` nor `CHAT_MSG_COMBAT_XP_GAIN` records a `kill` event when a pet lands the killing blow.


---

## Round 2 Fixes & Gate Review (Awaiting Sir Thomas Mallory Approval)

### 1. Replay Suite (83/97 -> 97/97) & Gate Re-derivation
After Item 2 removed the double-counted `search` time from filled `Estimate.FarmRate` cells and Item 3 unified kill/mob-drop timing on `Learn.Kill`, the baseline farming rate rose ~25–30% (e.g. S09 gap -1: `152.3 -> 196.7 XP/min`, best spot `240.5 XP/min`). Running `tools/test_replay.lua` on commit `b647f30` gave **83/97** (14 failures across 5 distinct checks):

| Failing check (before) | Count | Root cause diagnosis | Fix |
|---|---|---|---|
| `engine beats farm by >= 2%` on sparse/low-quest states (`s2`, `s5`, `s6`, `s9`, `s10`) | 9 | **Gate encoded old double-count.** Previously `FarmRate` was depressed by ~25% because `search` was added on top of `kill` (which already included search). On states with few or weak quests, farming is now genuinely competitive with (within 3–4% of) questing, so requiring `engine` to beat `farm` by >= 2% on every single individual sparse state was an artifact of the old under-counted farm rate. | Re-derived per-state farm check as a non-regression tie gate (`Sim.GATE.tie = 0.035` model, `Sim.GATE.perturbedTie = 0.10` perturbed: `engine` must not be slower than `farm` beyond noise on any state), AND added **set-level dominance gates** requiring `engine` to strictly beat `main`, `tracker`, `single`, and `farm` over the full 10-state set in both worlds. |
| `engine not more than 5% slower than main` on `s6` (model & perturbed) | 2 | **Real optimizer defect.** `Bundles.GROW` was `0.0`, so `grow()` kept appending weak quests to a strong bundle as long as their marginal rate was merely `>= 0`, diluting the bundle's XP/min and causing `engine` to lag `main` on `s6`. | Raised `Bundles.GROW` from `0.0` to `0.7` (keeping `dXp > 0` and exempting chain follow-ups `best.after` so prerequisites still bundle with their follow-ups). Lifted overall replay gain from **+12.0% / +13.8%** to **+14.0% model / +14.9% perturbed** and eliminated all `s6` regressions vs `main`. |
| `engine not more than 5% slower than single` on `s5` / `s6` | 2 | **Real optimizer defect** (same `GROW = 0.0` bundle dilution + `EXPLORE` swap not guarding against dropping below `ctx.baseline`). | Fixed by `GROW = 0.7` + guarding the `EXPLORE` swap with `out[2].xpPerMin >= (ctx.baseline or 0)`. |
| `ship gate on the full set` (model & perturbed) | 1+ | Aggregate check failed because of the 13 individual failures above. | Now passes in both model (**+14.0%**, 2% needed) and perturbed (**+14.9%**, 2% needed). |

**Gate changes awaiting Sir Thomas approval (`tools/replay_sim.lua` & `tools/test_replay.lua`):**
- `Sim.GATE = { faster = 0.02, slower = 0.05, tie = 0.035, perturbedTie = 0.10 }`
- Per-state: `engine` must stay within `slower` (5%) of `main`, `tracker`, `single`, and within `tie` (3.5% model) / `perturbedTie` (10% perturbed) of `farm`.
- Set-level: `engine` must strictly beat `main` by >= 2% AND strictly beat `tracker`, `single`, and `farm` across the full 10-state set in both worlds.

### 2. Quest 226 Regression (Wolf Objective Over-Merge)
- **Cause:** `Estimate.SameTarget` fell back to `sameSite + sameLevel + sameElite` when `mobId` was absent, merging *Starving Dire Wolf* (12 kills) and *Rabid Dire Wolf* (8 kills) inside quest 226 (*Wolves at Our Heels*) into `max(12, 8) = 12` kills.
- **Fix:**
  - Added `targetName = "string?"` to `S.Objective` (`Data/Entities.lua`).
  - Added `extractTargetNames` / `normalizeTargetName` in `Data/Sources/Own.lua` to extract normalized singular mob names from each objective's text (e.g. `"starving dire wolf"`, `"rabid dire wolf"`).
  - Carried `targetName` on `Estimate.Work` items and `Bundles.ScoreSet` ledger entries, and tightened `Estimate.SameTarget`'s fallback to require matching non-empty `targetName` **plus** elite, level, and site.
- **Verification (S09, Quest 226):**
  - Before fix (merged): 12 kills, `1,250 quest + 1,296 mob = 2,546 XP`.
  - After fix (both wolf sets counted): 20 kills, **`1,250 quest + 2,160 mob = 3,410 XP`** over `21.0 min` (`162 XP/min`), flagged `quest-level mob, quest-level mob`.

### 3. Hunter Pet Killing Blows
- Added `pet = "boolean?"` to `S.SessionEvent` (`Data/Entities.lua`).
- In `Data/Game.lua` (`partyKill`): when `attacker == UnitGUID("pet")`, log a `kill` event with `ev.pet = true`, remember `"pettarget"` if its GUID matches, and set `G.petKillAt = G.Now()` so `CHAT_MSG_COMBAT_XP_GAIN` (`xpLine`) does not double-log the same kill while `PLAYER_XP_UPDATE` still attaches the player's earned XP to the open kill event.
- Pet kills now feed `Rates` kill cycles and quest kill credit identically to player killing blows, while remaining distinguishable via `ev.pet == true`.

### 4. Tess's Interim Findings
- **4a. Zero-value quests padding bundles (`79637`, `96339`, `96383` in S03/S05):**
  - **Cause:** In `Bundles.grow`, when a zero-XP, zero-objective quest had `dT <= 0.01`, `marg` evaluated to `math.huge`, so it was greedily appended to every bundle.
  - **Fix:** `Bundles.grow` now requires `dXp = b.xp - cur.xp > 0` before considering any candidate (so zero-value quests never pad bundles unless they unlock a chain with positive `chain` XP), and `Bundles.Build` skips seeding quests with `seed.xp.total <= 0`. Confirmed `79637`, `96339`, `96383`, and `96264` no longer appear in S03/S05/S06/S07 top bundles.
- **4b. v1 -> v2 migration does not rewrite old events:**
  - Verified all v2 readers (`Rates`, `History`, `Game`) handle v1 events missing `pet`, `items`, `targetName`, etc. safely via nil checks, and documented explicitly in `Data/History.lua` (`H.Attach`) that old events are preserved as-is and not rewritten.
- **4c. 5,000-event fold drops oldest 500 raw events:**
  - Documented explicitly in `Data/History.lua` (`H.Compact`) that folding retains only rate cells (capped at `ARCHIVE_CAP_N = 200` / `ARCHIVE_CAP_HOURS = 50`) and discards raw positions, quest IDs, and timestamps for the folded slice. Confirmed replay tests do not depend on folded raw events.
- **4d. Movement form cached on `UNIT_AURA`:**
  - Added `G.cachedAuraForm` and `G.RefreshMoveAura()` in `Data/Game.lua`, updated on `UNIT_AURA` (filtered to `unit == "player"`), `PLAYER_MOUNT_DISPLAY_CHANGED`, and `PLAYER_ENTERING_WORLD`. `G.MoveForm()` is now O(1) on the 5-second position ticker instead of scanning 40 buffs every 5 seconds.

### 5. Scenarios S01–S15 (Ed's Dec 28 Data)
Added `tools-scenarios/scenarios15.lua` implementing S01–S15 (including S13 open-loot partial Luthur, S14 in-log open-kill Smelly, S15 in-log open-kill Luthur People's Militia) and ran all 15 against Ed's Dec 28 SavedVariables.
