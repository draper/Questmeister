-- Logic/Estimate.lua: the Estimator (OPTIMIZER.md 4, 6, 7). One quest at a time: expected XP at the
-- turn-in level, objective minutes from game-data counts and calibrated speeds, risk as minutes,
-- chain value at depth 1, the guide favor prior with its level fade, and a confidence. Pure Lua 5.1.
-- Quest value comes from game data, chain value and guide favor only. Play history enters only
-- through Logic/Learn.lua as execution speed.
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

local Estimate = {
    LAMBDA = 0.4,          -- chain value weight at depth 1 (start)
    REACH = 15,            -- minutes at which a follow-up's reach is half: 15 / (15 + leg)
    GREEN = 0.88,          -- Forever kill XP factor for lower-level (green) mobs (reported, start)
    DROP = 0.25,           -- default drop rate when game data has none (start)
    WAIT_SHARE = 0.1,      -- share of site time with no kill (start, until measured)
    RESPAWN = 300,         -- seconds for a spawn to come back (start, unverified)
    GAMMA = 0.5, ELITE_RISK = 3, RHO = 0.15,
    DEATH_MIN = 2.5,       -- corpse run plus recovery, minutes (start)
    TURNIN_FIXED = 1.0, PICKUP_FIXED = 0.5, PER_QUEST = 0.3,   -- stop minutes (start)
    RUN_YARDS_PER_MIN = 420, ROUTE_PAD = 1.3,                   -- straight-line fallback leg
    OTHER_CONTINENT = 22, UNKNOWN_LEG = 8,
}
Logic.Estimate = Estimate

-- Guide favor weights (OPTIMIZER.md 7.1). The table holds the nine pairs of two guides' answers;
-- the stored favor maps onto one row: both = picked/picked, one = picked/none,
-- skipped = skipped/none (one guide in use), none = none/none.
Estimate.FAVOR_PAIRS = {
    ["picked/picked"] = 1.25, ["picked/none"] = 1.15, ["picked/skipped"] = 1.05,
    ["skipped/picked"] = 1.05, ["none/picked"] = 1.15, ["skipped/skipped"] = 0.90,
    ["skipped/none"] = 0.95, ["none/skipped"] = 0.95, ["none/none"] = 1.00,
}
Estimate.FAVOR = {
    both = Estimate.FAVOR_PAIRS["picked/picked"], one = Estimate.FAVOR_PAIRS["picked/none"],
    skipped = Estimate.FAVOR_PAIRS["skipped/none"], absent = Estimate.FAVOR_PAIRS["skipped/skipped"],
    none = Estimate.FAVOR_PAIRS["none/none"],
}

Estimate.CURRENCY_XP = 0
-- A quest with no XP in the data whose level is far above the level it opens at (level 60 from
-- level 1 or 10), or a repeatable one: a currency, crate or profession quest.
function Estimate.CurrencyQuest(f)
    local ql, rl = f.level or 0, f.requiredLevel or 1
    if ql >= 60 and rl <= 10 then return true end
    if f.specialFlags and math.floor(f.specialFlags) % 2 == 1 and ql - rl >= 20 then return true end
    -- No XP in the data, and a level 60 quest or one far above the level it opens at: a
    -- currency, repeatable or event turn-in, not a quest that pays the XP of its level.
    local noXp = f.xp == nil or f.xp == 0
    if noXp and (ql >= 60 or ql - rl >= 15) then return true end
    return false
end

-- A quest with no XP and no objectives at all (no objective text and no objective places): an
-- empty repeatable or event shell that the data cannot describe.
function Estimate.EmptyShell(f)
    if not (f.xp == nil or f.xp == 0) then return false end
    if type(f.objectiveLines) == "string" and f.objectiveLines ~= "" then return false end
    for _, o in ipairs(f.objectives or {}) do
        if type(o.text) == "string" and o.text ~= "" then return false end
        if type(o.locations) == "table" and #o.locations > 0 then return false end
    end
    return true
end

Estimate.RED_GAP = 6       -- quest levels above the player at which a quest counts as red
Estimate.RED_FACTOR = 0.1  -- share of its XP a red quest keeps while it is not in the log

-- True when a quest not yet picked up is red for the player (6 or more levels above).
function Estimate.RedQuest(f, level, inLog)
    if inLog then return false end
    return type(f.level) == "number" and type(level) == "number" and f.level >= level + Estimate.RED_GAP
end

-- Experience to the next level, levels 1-59 [Classic].
Estimate.LEVEL_XP = {
    400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400,
    16000, 17700, 19400, 21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400,
    44300, 47400, 50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700, 95800,
    101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200, 147500, 153900, 160400,
    167100, 173900, 180800, 187900, 195000, 202300, 209800,
}

-- ------------------------------------------------------------------ game rules

-- Share of quest XP at d = level - quest level (4.1); low quests lose full XP one level sooner.
function Estimate.QuestShare(d, level)
    if level and level < 10 then d = d + 1 end
    if d <= 5 then return 1 end
    if d == 6 then return 0.8 elseif d == 7 then return 0.6 elseif d == 8 then return 0.4
    elseif d == 9 then return 0.2 end
    return 0.1
end

function Estimate.QuestXp(base, level, questLevel)
    if not base then return 0 end
    local share = Estimate.QuestShare(level - (questLevel or level), level)
    if share >= 1 then return base end
    return math.floor(base * share / 5 + 0.5) * 5
end

function Estimate.ZD(level)
    if level <= 7 then return 5 elseif level <= 9 then return 6 elseif level <= 11 then return 7
    elseif level <= 15 then return 8 elseif level <= 19 then return 9 elseif level <= 29 then return 11
    elseif level <= 39 then return 12 elseif level <= 44 then return 13 elseif level <= 49 then return 14
    elseif level <= 54 then return 15 end
    return 16
end

function Estimate.GrayLevel(level)
    if level <= 5 then return 0 elseif level <= 39 then return level - math.floor(level / 10) - 5 end
    return level - math.floor(level / 5) - 1
end

-- XP for one kill of a level M mob at character level L (4.2, with the Forever green factor).
function Estimate.MobXp(M, L, elite)
    if not M or not L then return 0 end
    if M <= Estimate.GrayLevel(L) then return 0 end
    if M > L + 4 then M = L + 4 end       -- capped at M = L + 4 (OPTIMIZER.md 4.2)
    local base = 5 * M + 45
    local xp
    if M >= L then
        xp = base * (1 + 0.05 * math.min(M - L, 4))
    else
        xp = base * (1 - (L - M) / Estimate.ZD(L)) * Estimate.GREEN
    end
    if elite then xp = xp * 2 end
    return math.max(0, xp)
end

-- XP from the current point to the start of level target.
function Estimate.XpTo(level, xp, xpMax, target)
    local need = math.max(0, (xpMax or Estimate.LEVEL_XP[level] or 0) - (xp or 0))
    for l = level + 1, (target or level + 1) - 1 do need = need + (Estimate.LEVEL_XP[l] or 0) end
    return need
end

-- Today's guessed XP for a quest with no XP in game data (the Zone Feed formula).
function Estimate.GuessXp(questLevel, level)
    local q = questLevel or level
    local base = 40 + q * q * 2.6
    local mult = math.max(5, math.min(10, 2 * (q - level) + 20))
    return math.floor(base * mult / 10 / 5) * 5
end

-- ------------------------------------------------------------------ travel (routing as a black box)

function Estimate.Yards(a, b)
    local wa, wb = a and a.world, b and b.world
    if not (wa and wb) or wa.instance ~= wb.instance then return nil end
    local dx, dy = (wb.wx or 0) - (wa.wx or 0), (wb.wy or 0) - (wa.wy or 0)
    return math.sqrt(dx * dx + dy * dy)
end

Estimate.SEA_WAIT = 2   -- average wait for the boat or zeppelin, minutes (start)

local function worldYards(wa, wb)
    local dx, dy = (wb.wx or 0) - (wa.wx or 0), (wb.wy or 0) - (wa.wy or 0)
    return math.sqrt(dx * dx + dy * dy)
end

-- Minutes from a to b on the other continent by the cheapest boat or zeppelin: run to a dock on
-- a's continent, wait and ride, run from the far dock to b. ctx.crossings lists the crossings the
-- player's faction can use, docks stamped with world positions. nil when no crossing joins them.
function Estimate.SeaLeg(a, b, ctx)
    local list = ctx and ctx.crossings
    if type(list) ~= "table" or not (a.world and b.world) then return nil end
    local best
    for _, c in ipairs(list) do
        for _, pair in ipairs({ { c.a, c.b }, { c.b, c.a } }) do
            local from, to = pair[1], pair[2]
            local wf, wt = from and from.world, to and to.world
            if wf and wt and wf.instance == a.world.instance and wt.instance == b.world.instance then
                local run = (worldYards(a.world, wf) + worldYards(wt, b.world)) / Estimate.RUN_YARDS_PER_MIN * Estimate.ROUTE_PAD
                local m = 0.4 + run + Estimate.SEA_WAIT + (c.ride or 4)
                if not best or m < best then best = m end
            end
        end
    end
    return best
end

-- Minutes from a to b and how they were found: "walk" (cached walk or road time), "world"
-- (straight line, padded), "map" (same map, no world position), "other" (another continent)
-- or "guess". The zone's calibrated travel factor multiplies the leg. Only a fallback leg
-- (other, guess) marks a pick as a guess.
function Estimate.Leg(a, b, ctx)
    if not (a and b) then return Estimate.UNKNOWN_LEG, "guess" end
    -- Legs between the same two places are worked out once per plan.
    local cache = ctx and ctx.legCache
    local row = cache and cache[a]
    local hit = row and row[b]
    if hit then return hit[1], hit[2] end
    local minutes, how
    local yards = Estimate.Yards(a, b)
    -- Real walk or road time when the routing cache already has it. A pending,
    -- combat, or unreachable search leaves this nil and the straight line stands.
    local walked, walkHow
    if Estimate.WalkMinutes then walked, walkHow = Estimate.WalkMinutes(a, b, ctx) end
    if type(walked) == "number" then
        minutes, how = walked, walkHow or "walk"
    elseif yards then
        minutes, how = 0.2 + yards / Estimate.RUN_YARDS_PER_MIN * Estimate.ROUTE_PAD, "world"
    elseif a.world and b.world then
        local sea = Estimate.SeaLeg(a, b, ctx)
        if sea then
            minutes, how = sea, "sea"
        else
            minutes, how = Estimate.OTHER_CONTINENT, "other"
        end
    elseif a.uiMapId and a.uiMapId == b.uiMapId and a.x and b.x then
        local dx, dy = b.x - a.x, b.y - a.y
        minutes, how = 1 + math.sqrt(dx * dx + dy * dy) * 3, "map"
    else
        minutes, how = Estimate.UNKNOWN_LEG, "guess"
    end
    local f = ctx and ctx.travelFactor and ctx.travelFactor(b.uiMapId) or 1
    if cache then
        if not row then row = {} cache[a] = row end
        row[b] = { minutes * f, how }
    end
    return minutes * f, how
end

-- ------------------------------------------------------------------ objectives

local CLIENT_TYPE = { monster = "monster", killcredit = "monster", item = "item", object = "object",
                      spell = "event", event = "event", talk = "talk", explore = "event" }

local function mobLevel(o, f)
    if o.mobLevelMin or o.mobLevelMax then
        return ((o.mobLevelMin or o.mobLevelMax) + (o.mobLevelMax or o.mobLevelMin)) / 2
    end
    return f.level
end

-- The objective spawn nearest to ref (or the first one), as the place the work happens.
function Estimate.SiteOf(o, ref)
    local best, bestD
    for _, loc in ipairs(o.locations or {}) do
        local d = ref and Estimate.Yards(ref, loc)
        if not d and ref and loc.uiMapId == ref.uiMapId and loc.x and ref.x then
            d = math.sqrt((loc.x - ref.x) ^ 2 + (loc.y - ref.y) ^ 2) * 3000
        end
        d = d or 1e9
        if not bestD or d < bestD then best, bestD = loc, d end
    end
    return best
end

Estimate.SEARCH_MIN = 2      -- seconds between kills at the densest camps (start)
Estimate.SEARCH_MAX = 45     -- seconds between kills where spawns are far apart (start)
Estimate.SEARCH_PAD = 1.3    -- path longer than the straight line between spawns

-- Seconds walking between kills for an objective, from the spacing of its spawns in the game data
-- (mean nearest-neighbour distance, yards). The flat Learn.SEARCH when the spacing is unknown.
local function syntheticTarget(t)
    return type(t) ~= "string" or string.match(t, "^q%d+:%d+$") ~= nil
end

local function sitesOverlap(a, b)
    if not a or not b then return false end
    if a.uiMapId and b.uiMapId and a.uiMapId ~= b.uiMapId then return false end
    if a.world and b.world and a.world.instanceId == b.world.instanceId
       and a.world.x and b.world.x then
        local dx, dy = a.world.x - b.world.x, a.world.y - b.world.y
        return dx * dx + dy * dy <= 150 * 150
    end
    if a.x and b.x and a.y and b.y then
        local dx, dy = a.x - b.x, a.y - b.y
        return dx * dx + dy * dy <= 0.03 * 0.03
    end
    return false
end

-- Whether two kill/mob-drop work items target the same mobs: exact NPC id when real,
-- otherwise same site, same mob level (within 1), same elite rank, and overlapping area.
function Estimate.SameTarget(a, b)
    if not a or not b then return false end
    if not syntheticTarget(a.target) and not syntheticTarget(b.target) then
        return a.target == b.target
    end
    -- Fallback for synthetic targetIds: require the same normalized mob name plus elite, level, and site.
    -- Never merge two objectives whose mob names differ (e.g. quest 226 Starving vs Rabid Dire Wolves).
    if type(a.targetName) ~= "string" or a.targetName == "" or a.targetName ~= b.targetName then
        return false
    end
    if (a.elite == true) ~= (b.elite == true) then return false end
    if type(a.mobLevel) == "number" and type(b.mobLevel) == "number"
       and math.abs(a.mobLevel - b.mobLevel) > 1 then
        return false
    end
    return sitesOverlap(a.site, b.site)
end

function Estimate.SearchSeconds(o)
    local y = o and o.spawnSpacingYards
    if type(y) ~= "number" or y <= 0 then return Logic.Learn.SEARCH end
    local sec = y * Estimate.SEARCH_PAD / 7
    if sec < Estimate.SEARCH_MIN then sec = Estimate.SEARCH_MIN end
    if sec > Estimate.SEARCH_MAX then sec = Estimate.SEARCH_MAX end
    return sec
end

-- Work items for the objectives still to do. Each: { objNo, type, target, kills, actions, need,
-- secPerKill, secPerAction, seconds, mobLevel, elite, site, guess = { why... }, rate = RateEstimate }.
-- Returns items and formula minutes when counts are unknown (today's formula for the rest).
function Estimate.Work(f, ctx)
    local items, formulaMin, why, openSites = {}, 0, {}, {}
    local L = ctx.level
    local have = ctx.progress and ctx.progress[f.questId]
    local ref = (ctx.inLog and ctx.inLog[f.questId]) and ctx.position or f.giver or ctx.position
    for i, o in ipairs(f.objectives or {}) do
        if o.type ~= "reputation" then
            local k = tonumber(o.n) or i   -- objective number, which can skip (1 and 3)
            local need = o.count
            local got = have and tonumber(have[k]) or 0
            -- A bundled plural trophy can be listed by the client as one item; still count each mob.
            local trophyKills = o.type == "item" and tonumber(o.trophyKills) or nil
            if trophyKills and trophyKills > 1 then
                -- The client can list each head as its own objective while our data bundles them.
                local slots, idx = {}, k
                while #slots < trophyKills do
                    local occupied = false
                    for j, other in ipairs(f.objectives or {}) do
                        if other ~= o and (tonumber(other.n) or j) == idx then occupied = true end
                    end
                    if not occupied then slots[#slots + 1] = idx end
                    idx = idx + 1
                end
                local separate = need ~= nil and need > 0 and need < trophyKills
                if have then
                    for j = 2, #slots do
                        if tonumber(have[slots[j]]) ~= nil then separate = true end
                    end
                end
                if separate then
                    local perHead = (need and need > 0 and need < trophyKills) and need or 1
                    local finished = 0
                    for j = 1, #slots do
                        local value = have and tonumber(have[slots[j]]) or 0
                        if value >= perHead then finished = finished + 1 end
                    end
                    got = finished
                end
                if not need or (need > 0 and need < trophyKills) or separate then
                    need = trophyKills
                end
            end
            if not need then
                formulaMin = formulaMin + 3
                why["no objective count"] = true
                local site = Estimate.SiteOf(o, ref)
                if site then openSites[#openSites + 1] = site end
            elseif got < need then
                local left = need - got
                local M = mobLevel(o, f)
                local gap = (M or L) - L
                local fromMobs = (o.type == "monster" or o.type == "killcredit")
                                 or (o.type == "item" and (o.mobLevelMin or o.mobLevelMax) ~= nil)
                local Lr = Logic.Learn
                local item = { objNo = k, type = o.type, need = left, mobLevel = M, elite = o.elite == true,
                               target = (o.targetIds and o.targetIds[1]) or ("q" .. f.questId .. ":" .. k), targetName = o.targetName,
                               site = Estimate.SiteOf(o, ref), spawnCount = o.spawnCount, guess = {} }
                if fromMobs then
                    if o.mobLevelGuessed or (not o.mobLevelMin and not o.mobLevelMax) then
                        item.guess[#item.guess + 1] = "quest-level mob"
                    end
                    local search = Estimate.SearchSeconds(o)
                    local ke = Lr.Kill(ctx.cells, gap, item.elite, search)
                    -- Single kill-speed source shared with FarmRate and replay. The full-cycle kill
                    -- prior (walk and search included) is adjusted for this camp's spacing and is the
                    -- same value used with no samples.
                    local tk = ke.value
                    item.search = search
                    local drop = 1
                    if o.type == "item" then
                        drop = o.dropRate or Estimate.DROP
                        if not o.dropRate then item.guess[#item.guess + 1] = "default drop rate" end
                    end
                    item.kills = left / drop
                    local lootPad = o.type == "item" and Lr.MODEL_ACTION.item or 0
                    local val = tk / drop + lootPad
                    local model = ke.model / drop + lootPad
                    item.rate = {
                        key = ke.key,
                        tier = ke.tier,
                        model = model,
                        measured = ke.measured and (ke.measured / drop + lootPad) or nil,
                        n = ke.n,
                        factor = ke.factor,
                        value = val,
                        spread = ke.spread or 0,
                    }
                    item.secPerKill = tk + lootPad * drop
                else
                    item.kills = 0
                    item.rate = Lr.Action(ctx.cells, ctx.who, ctx.uiMapId, L, CLIENT_TYPE[o.type] or "none")
                end
                item.actions = left
                item.seconds = left * item.rate.value
                -- Contested spawns: more kills than spawns waits for respawns.
                local S = o.spawnCount
                local k = item.kills > 0 and item.kills or (o.type == "object" and left or 0)
                if S and S > 0 and k > S then
                    item.wait = (k - S) * Estimate.RESPAWN / S
                    item.seconds = item.seconds + item.wait
                end
                if item.rate.tier == "T4" or item.rate.tier == "T5" then item.guess[#item.guess + 1] = "model speeds" end
                -- Several trophies from the same named mob need only that one kill.
                local shared = o.trophyShared
                local previous
                if shared then
                    for _, it in ipairs(items) do
                        if it.trophyShared == shared then previous = it break end
                    end
                end
                if shared then item.trophyShared = shared end
                if previous then
                    if (item.kills or 0) > (previous.kills or 0) then
                        for idx, it in ipairs(items) do
                            if it == previous then items[idx] = item break end
                        end
                    end
                else
                    items[#items + 1] = item
                end
            end
        end
    end
    return items, formulaMin, why, openSites
end

-- Deaths per hour while doing one work item, and its risk minutes (6.5).
function Estimate.Risk(item, ctx)
    local h0 = ctx.deathRate or Logic.Learn.H0
    local gap = (item.mobLevel or ctx.level) - ctx.level
    local pack = math.min(2, (item.spawnCount or 0) / 20)
    local h = h0 * math.exp(Estimate.GAMMA * math.max(0, gap - 1)) * (item.elite and Estimate.ELITE_RISK or 1)
              * (1 + Estimate.RHO * pack)
    if not item.kills or item.kills <= 0 then h = h0 * 0.25 end    -- clicks and talks: little danger
    local exposed = (item.seconds or 0) / 60
    return h, h * exposed / 60 * Estimate.DEATH_MIN
end

-- ------------------------------------------------------------------ guide favor

-- Levels between level and a "21-25" band (0 inside it).
local function bandGap(level, band)
    local lo, hi = string.match(band or "", "^(%d+)%-(%d+)$")
    lo, hi = tonumber(lo), tonumber(hi)
    if not lo then return 0 end
    if level < lo then return lo - level elseif level > hi then return level - hi end
    return 0
end

-- G and the faded G' for a quest (7.1). When a guide favor table is active (favorActive) and a
-- quest has no row, treat it as absent from both guides (negative score adjustment) rather than
-- hiding it.
-- When row is nil, questLevel stands in as a one-level band so the
-- "absent" adjustment still fades back to 1 four levels away from the quest's own level.
function Estimate.Favor(row, level, favorActive, questLevel)
    local favor = (row and row.favor) or (favorActive and "absent") or "none"
    local G = Estimate.FAVOR[favor] or 1
    local band = row and row.levelBand
    if not band and row == nil and type(questLevel) == "number" and questLevel > 0 then
        band = string.format("%d-%d", questLevel, questLevel)
    end
    local faded = 1 + (G - 1) * math.max(0, 1 - bandGap(level, band) / 4)
    return favor, G, faded
end

-- ------------------------------------------------------------------ chain value

-- XP a quest opens at depth 1: lambda * reach * follow-up XP, best branch only among exclusive
-- follow-ups. A follow-up that is done, in the log, hidden or ruled out is worth 0. skip is a
-- set of quests already counted as real XP (the bundle's own quests).
function Estimate.Chain(f, ctx, skip)
    -- The follow-ups' values depend on the state only, so they are worked out once per plan.
    ctx.chainCache = ctx.chainCache or {}
    local values = ctx.chainCache[f.questId]
    if not values then
        values = Estimate.ChainValues(f, ctx)
        ctx.chainCache[f.questId] = values
    end
    local total = 0
    for u, v in pairs(values) do
        if not (skip and skip[u]) then
            local beaten = false
            for _, x in ipairs(v.facts.exclusive or {}) do
                local w = values[x]
                if w and not (skip and skip[x]) and (w.value > v.value or (w.value == v.value and x < u)) then beaten = true end
            end
            if not beaten then total = total + v.value end
        end
    end
    return total
end

-- Follow-up id -> { value, facts } for the follow-ups a quest opens that the character could take.
function Estimate.ChainValues(f, ctx)
    local values = {}
    local done
    for _, u in ipairs(f.unlocks or {}) do
        local fu = ctx.facts and ctx.facts[u]
        if fu and not (ctx.inLog and ctx.inLog[u]) then
            if not done then
                done = { [f.questId] = true }
                for id in pairs(ctx.completed or {}) do done[id] = true end
            end
            local ok = Logic.Rules.Check(fu, { level = ctx.level, completed = done, inLog = {}, hidden = ctx.hidden },
                                         ctx.rules)
            if not ok and fu.requiredLevel and fu.requiredLevel == ctx.level + 1 then
                ok = Logic.Rules.Check(fu, { level = ctx.level + 1, completed = done, inLog = {}, hidden = ctx.hidden },
                                       ctx.rules)
            end
            if ok then
                local leg = Estimate.Leg(f.turnIn or f.giver, fu.giver, ctx)
                local xp = Estimate.QuestXp(fu.xp or Estimate.GuessXp(fu.level, ctx.level), ctx.level, fu.level)
                values[u] = { value = Estimate.LAMBDA * (Estimate.REACH / (Estimate.REACH + leg)) * xp, facts = fu }
            end
        end
    end
    return values
end

-- ------------------------------------------------------------------ one quest

-- The QuestScore for one quest on its own (OPTIMIZER.md 6, ARCHITECTURE.md 4.4). ctx carries the
-- state: level, xp, xpMax, rested, position, uiMapId, cells, who, favor, progress, inLog,
-- complete, completed, hidden, facts, rules, legMinutes (questId -> routed minutes to the giver).
function Estimate.Quest(f, ctx)
    local id = f.questId
    local L = ctx.level
    local inLog = ctx.inLog and ctx.inLog[id]
    local complete = ctx.complete and ctx.complete[id]
    local why = {}
    local base = f.xp
    if not base then
        if Estimate.CurrencyQuest(f) then
            -- Faction-currency, crate and profession quests carry a level of 60 from level 1 and
            -- pay reputation or items, not the XP of a level 60 quest.
            base = Estimate.CURRENCY_XP
            why[#why + 1] = "XP unknown, kept low"
        else
            base = Estimate.GuessXp(f.level, L)
            why[#why + 1] = "estimated XP"
        end
        if not inLog and Estimate.EmptyShell(f) then
            base = 0
            why[#why + 1] = "no XP and no objectives"
        end
    end
    local questXp = Estimate.QuestXp(base, L, f.level)
    local items, formulaMin, missing, openSites = {}, 0, {}, {}
    if not complete then items, formulaMin, missing, openSites = Estimate.Work(f, ctx) end
    for w in pairs(missing) do why[#why + 1] = w end

    -- Legs: player -> giver (routing's answer when Data had one) -> sites -> turn-in.
    local travel, legGuess = 0, false
    local at = ctx.position
    if not inLog and f.giver then
        local m, how = ctx.legMinutes and ctx.legMinutes[id], "routed"
        if not m then m, how = Estimate.Leg(at, f.giver, ctx) end
        travel = travel + m
        legGuess = legGuess or how == "guess" or how == "other"
        at = f.giver
    end
    local objectiveSec, mobXp, riskMin, deathsPerHour, spreadSum, tiers = 0, 0, 0, 0, 0, {}
    local seenSite = {}
    -- Within-quest kill ledger: objectives targeting the same mobs share kills via max(need, item/drop).
    local ledger = {}
    for _, item in ipairs(items) do
        if item.site and not seenSite[item.site] then
            seenSite[item.site] = true
            local m, how = Estimate.Leg(at, item.site, ctx)
            travel = travel + m
            legGuess = legGuess or how == "guess" or how == "other"
            at = item.site
        end
        if (item.kills or 0) > 0 then
            local entry
            for _, t in ipairs(ledger) do
                if Estimate.SameTarget(item, t) then entry = t break end
            end
            if not entry then
                entry = { target = item.target, targetName = item.targetName, site = item.site, mobLevel = item.mobLevel, elite = item.elite,
                          spawnCount = item.spawnCount, kills = item.kills, sec = item.secPerKill or 0,
                          spread = item.rate.spread or 0 }
                ledger[#ledger + 1] = entry
            elseif item.kills > entry.kills then
                entry.kills, entry.sec, entry.spread = item.kills, item.secPerKill or 0, item.rate.spread or 0
            end
        else
            objectiveSec = objectiveSec + item.seconds
            local h, r = Estimate.Risk(item, ctx)
            riskMin = riskMin + r
            deathsPerHour = math.max(deathsPerHour, h)
            spreadSum = spreadSum + item.rate.spread * item.seconds
        end
        tiers[#tiers + 1] = item.rate.tier
        for _, g in ipairs(item.guess) do why[#why + 1] = g end
    end
    for _, t in ipairs(ledger) do
        local sec = t.kills * t.sec
        local S = t.spawnCount
        if S and S > 0 and t.kills > S then sec = sec + (t.kills - S) * Estimate.RESPAWN / S end
        objectiveSec = objectiveSec + sec
        mobXp = mobXp + t.kills * Estimate.MobXp(t.mobLevel, L, t.elite)
        local h, r = Estimate.Risk({ kills = t.kills, mobLevel = t.mobLevel, elite = t.elite,
                                     spawnCount = S, seconds = sec }, ctx)
        riskMin = riskMin + r
        deathsPerHour = math.max(deathsPerHour, h)
        spreadSum = spreadSum + t.spread * sec
    end
    for _, site in ipairs(openSites) do
        if site and not seenSite[site] then
            seenSite[site] = true
            local m, how = Estimate.Leg(at, site, ctx)
            travel = travel + m
            legGuess = legGuess or how == "guess" or how == "other"
            at = site
        end
    end
    if f.turnIn then
        local m, how = Estimate.Leg(at, f.turnIn, ctx)
        travel = travel + m
        legGuess = legGuess or how == "guess" or how == "other"
    end
    if legGuess then why[#why + 1] = "routing fallback" end
    local objectiveMin = objectiveSec / 60 / (1 - Estimate.WAIT_SHARE)
    local stopsMin = Estimate.TURNIN_FIXED + Estimate.PER_QUEST
                     + ((not inLog) and (Estimate.PICKUP_FIXED + Estimate.PER_QUEST) or 0)
    local formulaOnly = #items == 0 and not complete and formulaMin > 0
    if formulaOnly or (#items == 0 and not complete and #(f.objectives or {}) == 0) then
        -- No counts at all: today's formula (2 min with no objectives, else 3 + 3 per objective).
        -- When open objective sites exist (e.g. quests 335, 691), keep the giver -> openSites -> turnIn
        -- travel legs already summed above; otherwise use just the leg to the giver.
        objectiveMin = (#(f.objectives or {}) == 0) and 2 or (3 + formulaMin)
        if #openSites == 0 then
            local leg = (not inLog) and ((ctx.legMinutes and ctx.legMinutes[id]) or Estimate.Leg(ctx.position, f.giver, ctx)) or 0
            travel = leg
        end
        stopsMin, riskMin = 0, 0
        tiers[#tiers + 1] = "T5"
        spreadSum = objectiveMin * 60
    else
        objectiveMin = objectiveMin + formulaMin
    end
    local favor, G, Gf = Estimate.Favor(ctx.favor and ctx.favor[id], L, ctx.favorActive, f.level)
    local work = objectiveMin + riskMin
    local minutes = travel + stopsMin + work / Gf
    local chain = Estimate.Chain(f, ctx)
    -- Rested doubles kill XP until the pool runs out (4.4).
    local restBonus = math.min(mobXp, ctx.rested or 0)
    local xp = questXp + mobXp + restBonus + chain
    local worst = "T1"
    for _, t in ipairs(tiers) do if t > worst then worst = t end end
    if #tiers == 0 then worst = complete and "T1" or "T5" end
    local spread = objectiveSec > 0 and spreadSum / objectiveSec or (Logic.Learn.SPREAD[worst] or 1)
    local guess = worst == "T4" or worst == "T5" or #why > 0
    if complete and not legGuess and #why == 0 then guess = false end
    -- Red quests not yet picked up: far above the player, slow and risky, so they keep a
    -- small share of their XP and cannot outrank quests near the player's level.
    if Estimate.RedQuest(f, L, inLog) then
        questXp = questXp * Estimate.RED_FACTOR
        xp = questXp + (mobXp + restBonus + chain) * Estimate.RED_FACTOR
        why[#why + 1] = "red, level " .. tostring(f.level)
    end
    local score = {
        questId = id, name = f.name, level = f.level,
        xp = { base = base, levelShare = Estimate.QuestShare(L - (f.level or L), L), quest = questXp,
               chain = chain, mobShare = mobXp + restBonus, total = xp },
        minutes = { objective = objectiveMin, travelShare = travel, turnin = stopsMin, risk = riskMin,
                    total = minutes },
        risk = { deathsPerHour = deathsPerHour, deathCostMin = Estimate.DEATH_MIN },
        guide = { questId = id, favor = favor, G = G, Gfaded = Gf },
        speeds = { tier = worst, n = 0, k = Logic.Learn.K },
        confidence = { spread = spread, guess = guess, why = why },
        xpPerMin = minutes > 0 and xp / minutes or 0,
        items = items, openSites = #openSites > 0 and openSites or nil,
        inLog = inLog and true or false, complete = complete and true or false,
        formula = formulaOnly or nil,
    }
    for _, item in ipairs(items) do score.speeds.n = score.speeds.n + (item.rate.n or 0) end
    return score
end

-- ------------------------------------------------------------------ mob farming

-- XP per minute farming mobs of level M (6.9): full-cycle kill time, walk and search included.
-- A character with at least three qualifying farming sessions whose calibration passes uses its
-- farming active fraction. Everyone else uses WAIT_SHARE. Quest objective time keeps WAIT_SHARE.
-- The rested pool lifts it as in 4.4.
function Estimate.FarmRate(M, elite, ctx, o)
    local L = ctx.level
    local search = o and Estimate.SearchSeconds(o) or nil
    local k = Logic.Learn.Kill(ctx.cells, M - L, elite, search)
    -- Same kill-speed source as Estimate.Work and replay: Learn.Kill shrinks a measured cell
    -- toward the full-cycle kill prior by n / (n + KILL_K). With no samples that prior is used unchanged.
    -- Only a character whose calibration passes uses its shrunk active fraction, with the same
    -- measured kill time that the calibration gate checks. No-data and uncalibrated characters
    -- use WAIT_SHARE.
    local sec = k.value
    local frac = 1 - Estimate.WAIT_SHARE
    local char = ctx.who and ctx.who.char
    local calibrated = false
    if type(char) == "string" and char ~= "" then
        local cal = Logic.Learn.FarmCalibration(ctx.cells, char, Estimate.MobXp)
        if cal.pass and type(cal.fraction) == "number" and cal.fraction == cal.fraction and cal.fraction > 0 then
            frac = cal.fraction
            calibrated = true
        end
    end
    local rate
    if calibrated then
        rate = Logic.Learn.FarmRateAt(k, M, L, elite, frac, Estimate.MobXp)
    else
        sec = sec / frac
        rate = Estimate.MobXp(M, L, elite) / sec * 60
    end
    local hour = rate * 60
    if (ctx.rested or 0) > 0 and hour > 0 then rate = rate * (1 + math.min(1, ctx.rested / hour)) end
    return rate, k
end
