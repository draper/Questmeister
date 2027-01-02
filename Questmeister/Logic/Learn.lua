-- Logic/Learn.lua: execution calibration only (OPTIMIZER.md 7.2-7.3). Pure Lua 5.1.
-- Turns the RateCells Data sends (RatesLoaded) into calibrated speeds: kill seconds by level gap and
-- elite rank, seconds per objective action, travel factor per zone and deaths per hour. Every
-- speed blends measured and model values, (n * measured + k * model) / (n + k), and is clamped to
-- 0.7-1.5 times the model. Nothing here ever says whether a quest or a zone is good.
-- Key formats match Data/Rates.lua, which writes the cells.
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

local Learn = {
    K = 3,               -- pseudo-samples on the model side (start)
    MIN = 0.7, MAX = 1.5,
    FILL = 3,            -- samples a cell needs before it is used (3 timed runs, OPTIMIZER.md 3.2)
    SPREAD = { T1 = 0.2, T2 = 0.35, T3 = 0.5, T4 = 0.7, T5 = 1.0 },   -- start spreads by tier
}
Logic.Learn = Learn

function Learn.Band(level)
    level = tonumber(level) or 1
    local lo = math.floor((level - 1) / 5) * 5 + 1
    if lo < 1 then lo = 1 end
    return lo .. "-" .. (lo + 4)
end

function Learn.KillKey(gap, elite)
    gap = math.floor((gap or 0) + 0.5)
    if gap < -5 then gap = -5 elseif gap > 5 then gap = 5 end
    return string.format("kill:%+d:%s", gap, elite and "elite" or "normal")
end
function Learn.TravelKey(uiMapId) return "travel:" .. tostring(uiMapId or 0) end
function Learn.DeathKey(uiMapId, level) return "deaths:" .. tostring(uiMapId or 0) .. ":" .. Learn.Band(level) end

-- Objective cells, most specific first: T1 char + map + band + talents + type, T2 char + map +
-- band, T3 char + band, T4 class + band.
function Learn.ObjectiveKeys(char, uiMapId, level, talents, objType, class)
    local band = Learn.Band(level)
    return {
        table.concat({ "objective", tostring(char or "?"), tostring(uiMapId or 0), band,
                       tostring(talents or "?"), tostring(objType or "none") }, ":"),
        table.concat({ "objective2", tostring(char or "?"), tostring(uiMapId or 0), band }, ":"),
        table.concat({ "objective3", tostring(char or "?"), band }, ":"),
        table.concat({ "objective4", tostring(class or "?"), band }, ":"),
    }
end

-- key -> cell from a RateCell list (or a key-keyed table).
function Learn.Cells(list)
    local out = {}
    for k, c in pairs(type(list) == "table" and list or {}) do
        if type(c) == "table" and type(c.key) == "string" then out[c.key] = c
        elseif type(k) == "string" and type(c) == "table" then out[k] = c end
    end
    return out
end

local function measured(c)
    if type(c) ~= "table" then return nil, 0 end
    if c.hours ~= nil then
        if (c.hours or 0) <= 0 then return nil, 0 end
        return (c.count or 0) / c.hours, math.floor(c.hours)
    end
    local n = tonumber(c.n or 0)
    if not n or n ~= n or n <= 0 or n == math.huge then return nil, 0 end
    local m = tonumber(c.mean)
    if not m or m ~= m or m == math.huge or m == -math.huge then return nil, 0 end
    return m, n
end

-- One RateEstimate: the blend of a cell and the model, clamped. tier names the cell used.
function Learn.Blend(cell, model, tier, k)
    k = k or Learn.K
    local m, n = measured(cell)
    local factor, clamped = 1, false
    if m and model and model > 0 and n > 0 then
        local raw = (n * (m / model) + k) / (n + k)
        factor = raw
        if raw < Learn.MIN then factor, clamped = Learn.MIN, true
        elseif raw > Learn.MAX then factor, clamped = Learn.MAX, true end
    else
        n = 0
    end
    local spread = Learn.SPREAD[tier] or 1
    if n >= 3 and cell and type(cell.m2) == "number" and type(cell.n) == "number" and cell.n > 1 and m and m > 0 then
        spread = math.min(spread, math.sqrt(cell.m2 / (cell.n - 1)) / m)
    end
    return { model = model, measured = m, n = n, k = k, factor = factor, value = (model or 0) * factor,
             tier = tier, clamped = clamped, spread = spread, key = cell and cell.key or nil }
end

-- The most specific filled cell among keys (T1 first), else the model (T5).
function Learn.Estimate(cells, keys, model, fill)
    fill = fill or Learn.FILL
    for i, key in ipairs(keys or {}) do
        local c = cells and cells[key]
        local _, n = measured(c)
        if n >= fill then return Learn.Blend(c, model, "T" .. i) end
    end
    return Learn.Blend(nil, model, "T5")
end

-- Full-cycle kill prior at a level gap: 40 s at an even level, including combat, recovery,
-- looting, walking and searching between kills. It is not a combat-only model time.
-- Calibrated against Ed's log: even-level mean 40.27 s, n=27, Dec 31 2026.
function Learn.ModelKillSeconds(gap, elite)
    gap = gap or 0
    local s
    if gap >= 0 then s = 40 * (1 + 0.15 * math.min(gap, 5)) else s = 40 * math.max(0.6, 1 + 0.08 * gap) end
    if elite then s = s * 2.5 end
    return s
end

-- Model seconds per non-kill objective action by type (start values). Kill and item objectives
-- take their model from the kill time and the drop rate (Logic/Estimate.lua).
Learn.MODEL_ACTION = { object = 12, spell = 10, event = 45, talk = 20, explore = 20, none = 20, item = 4 }
Learn.SEARCH = 8     -- typical walking and search already included in the full-cycle kill prior

-- The calibrated speeds one estimate needs, as RateEstimates.
-- Kill speed uses one shrinkage rule for every sample count: weight n / (n + KILL_K) on the
-- measured cell, the rest on the full-cycle kill prior. KILL_K is set from the kill cells: within-cell CV is
-- about 0.53, and the spread of reliable cell factors around the model is about 0.15, so
-- k = (0.53 / 0.15)^2 is about 12. A cell with no samples stays the model (T5).
-- The no-data value and the shrinkage prior must be the same number, in the same units as the
-- data. The former "model 40 plus search 8" double-counted the walk, because 40 s is already a
-- full-cycle kill prior. A camp whose spacing differs from the typical one changes only by that
-- difference.
-- The confidence tier changes from T5 to T3 at the first sample, even when that sample equals the
-- prior and the estimated kill time does not change.
Learn.KILL_K = 12

-- Farming active fraction: chain time divided by merged farming-session time.
-- The pooled prior comes from the logged sessions (9 sessions, logs through Dec 31 2026).
-- A character's own sessions shrink toward that prior by n / (n + 12).
Learn.ACTIVE_PRIOR = 0.7518
Learn.ACTIVE_K = 12
Learn.FARM_PREFIX = "farmactive:"

local function farmNum(v)
    local x = tonumber(v)
    if x and x == x and x ~= math.huge and x ~= -math.huge then return x end
    return nil
end

local function farmCell(cells, key)
    if type(cells) ~= "table" then return nil end
    local direct = cells[key]
    if type(direct) == "table" then return direct end
    for _, c in pairs(cells) do
        if type(c) == "table" and c.key == key then return c end
    end
    return nil
end

function Learn.ActiveFraction(cells, char)
    local prior = Learn.ACTIVE_PRIOR
    if type(char) ~= "string" or char == "" then return prior, 0, nil end
    local c = farmCell(cells, Learn.FARM_PREFIX .. char)
    if type(c) ~= "table" then return prior, 0, nil end
    local sessions, chain, span = farmNum(c.sessions), farmNum(c.chain), farmNum(c.span)
    if not sessions or not chain or not span then return prior, 0, nil end
    if sessions < 1 or chain < 0 or span <= 0 or chain > span * 1.001 then return prior, 0, nil end
    local raw = chain / span
    if raw > 1 then raw = 1 end
    local shrunk = (sessions * raw + Learn.ACTIVE_K * prior) / (sessions + Learn.ACTIVE_K)
    return shrunk, sessions, raw
end

-- A character uses its active fraction only after at least four qualifying sessions and only
-- when the per-mob rate that FarmRate applies reproduces its logged kill-only rate within 10%,
-- for all sessions and with each single session left out. Otherwise farming uses WAIT_SHARE.
Learn.ACTIVE_MIN_SESSIONS = 4
Learn.ACTIVE_TOLERANCE = 0.10

-- FarmRate and the calibration gate use the same shrunk, clamped and spacing-adjusted kill time
-- as Estimate.Work. Learn.Blend already applies KILL_K and the 0.7-1.5 bounds.
function Learn.FarmKillSeconds(k)
    return k.value
end

-- Unrested XP per minute at one player and mob level for a given active fraction.
function Learn.FarmRateAt(k, mob, level, elite, fraction, mobXp)
    return mobXp(mob, level, elite) / Learn.FarmKillSeconds(k) * fraction * 60
end

local function sameFarmTotal(a, b)
    return math.abs(a - b) <= 0.001 * math.max(1, math.abs(a), math.abs(b))
end

Learn.SEARCH_MIN = 2         -- seconds between kills at the densest camps (start)
Learn.SEARCH_MAX = 45        -- seconds between kills where spawns are far apart (start)
Learn.SEARCH_PAD = 1.3       -- path longer than the straight line between spawns
Learn.FARM_MAX_SESSIONS = 20

-- Seconds walking between kills for a farm spot. FarmRate and the calibration gate share this.
function Learn.SearchSeconds(o)
    local y = o and o.spawnSpacingYards
    if type(y) ~= "number" or y <= 0 then return Learn.SEARCH end
    local sec = y * Learn.SEARCH_PAD / 7
    if sec < Learn.SEARCH_MIN then sec = Learn.SEARCH_MIN end
    if sec > Learn.SEARCH_MAX then sec = Learn.SEARCH_MAX end
    return sec
end

-- Evaluate a set of sessions represented by stored totals. rates caches the in-chain rate per mob.
local function farmCheck(mobs, chain, span, sessions, xp, mobXp, keyed)
    if sessions < 1 or span <= 0 or xp <= 0 or chain < 0 then return nil end
    local raw = math.min(1, chain / span)
    local frac = (sessions * raw + Learn.ACTIVE_K * Learn.ACTIVE_PRIOR) / (sessions + Learn.ACTIVE_K)
    local inChain, session, secs, weighted = 0, 0, 0, 0
    for _, m in pairs(mobs) do
        if type(m) ~= "table" then return nil end
        local level, mob = farmNum(m.level), farmNum(m.mob)
        local t, w = farmNum(m.secs), farmNum(m.weighted)
        if not level or not mob or not t or not w or t < -0.001 or w < -0.001 then return nil end
        local elite = m.elite == true
        local search = m.spawnSpacingYards ~= nil and Learn.SearchSeconds(m) or nil
        local k = Learn.Kill(keyed, mob - level, elite, search)
        if not k or type(k.value) ~= "number" or k.value <= 0 then return nil end
        t, w = math.max(0, t), math.max(0, w)
        local rate = mobXp(mob, level, elite) / Learn.FarmKillSeconds(k) * 60
        inChain = inChain + rate * t
        session = session + Learn.FarmRateAt(k, mob, level, elite, frac, mobXp) * w
        secs = secs + t
        weighted = weighted + w
    end
    if secs <= 0 or weighted <= 0 then return nil end
    local logged = xp / span * 60
    local model = session / weighted
    return { logged = logged, model = model, error = model / logged - 1, fraction = frac,
             inChain = inChain, secs = secs }
end

-- Used by offline checks to evaluate a resampled set of recorded farming sessions.
function Learn.FarmSessionCheck(cells, entries, mobXp, char)
    if type(cells) ~= "table" or type(entries) ~= "table" or type(mobXp) ~= "function" then return nil end
    local keyed = cells
    if char and type(cells[Learn.FARM_PREFIX .. char]) ~= "table" then keyed = Learn.Cells(cells) end
    local mobs, chain, span, xp = {}, 0, 0, 0
    for _, e in ipairs(entries) do
        chain, span, xp = chain + e.chain, span + e.span, xp + e.xp
        for k, m in pairs(e.mobs) do
            local t = mobs[k]
            if not t then
                t = { level = m.level, mob = m.mob, elite = m.elite, secs = 0, weighted = 0,
                      spawnSpacingYards = m.spawnSpacingYards }
                mobs[k] = t
            end
            t.secs, t.weighted = t.secs + m.secs, t.weighted + m.weighted
        end
    end
    return farmCheck(mobs, chain, span, #entries, xp, mobXp, keyed)
end

local function computeFarmCalibration(cells, char, mobXp)
    local frac, sessions = Learn.ActiveFraction(cells, char)
    local result = { pass = false, sessions = sessions, fraction = frac }
    if sessions < Learn.ACTIVE_MIN_SESSIONS or type(mobXp) ~= "function" then return result end
    local c = farmCell(cells, Learn.FARM_PREFIX .. char)
    local cal = c and c.cal
    if type(cal) ~= "table" or type(cal.mobs) ~= "table" or type(cal.entries) ~= "table" then return result end
    local xp, chainXp = farmNum(cal.xp), farmNum(cal.chainXp)
    local chain, span = farmNum(c.chain), farmNum(c.span)
    if not xp or not chainXp or not chain or not span or xp <= 0 or chainXp <= 0 or chain <= 0 or span <= 0 then
        return result
    end
    -- The numerator and the denominator must cover the same sessions.
    local entries = cal.entries
    if #entries ~= sessions or sessions > Learn.FARM_MAX_SESSIONS then return result end
    local sumXp, sumChain, sumSpan = 0, 0, 0
    for _, e in ipairs(entries) do
        if type(e) ~= "table" or type(e.mobs) ~= "table" then return result end
        local ex, ech, esp = farmNum(e.xp), farmNum(e.chain), farmNum(e.span)
        if not ex or not ech or not esp or ex < 0 or ech < 0 or esp <= 0 then return result end
        sumXp, sumChain, sumSpan = sumXp + ex, sumChain + ech, sumSpan + esp
    end
    if not sameFarmTotal(sumXp, xp) or not sameFarmTotal(sumChain, chain) or not sameFarmTotal(sumSpan, span) then
        return result
    end
    local keyed = cells
    if type(cells[Learn.FARM_PREFIX .. char]) ~= "table" then keyed = Learn.Cells(cells) end
    for _, m in pairs(cal.mobs) do
        if type(m) ~= "table" then return result end
        local t, w = farmNum(m.secs), farmNum(m.weighted)
        if not t or not w or t < 0 or w < 0 then return result end
    end
    local full = farmCheck(cal.mobs, chain, span, sessions, xp, mobXp, keyed)
    if not full then return result end
    result.loggedInChain = chainXp / chain * 60
    result.modelInChain = full.inChain / full.secs
    result.logged = full.logged
    -- The gate checks the shrunk fraction that FarmRate applies. Both this rate and the logged
    -- kill-only XP cover the kills after the first kill of each chain.
    result.model = full.model
    local e1 = result.modelInChain / result.loggedInChain - 1
    local e2 = full.error
    result.inChainError, result.error = e1, e2
    local pass = math.abs(e2) <= Learn.ACTIVE_TOLERANCE + 1e-9
    result.leaveOneOut = {}
    for i, e in ipairs(entries) do
        local mobs = {}
        for k, m in pairs(cal.mobs) do
            local x = e.mobs[k]
            if x ~= nil and type(x) ~= "table" then result.pass = false; return result end
            mobs[k] = { level = m.level, mob = m.mob, elite = m.elite, spawnSpacingYards = m.spawnSpacingYards,
                        secs = farmNum(m.secs) - (x and (farmNum(x.secs) or 0) or 0),
                        weighted = farmNum(m.weighted) - (x and (farmNum(x.weighted) or 0) or 0) }
        end
        local fit = farmCheck(mobs, chain - e.chain, span - e.span, sessions - 1, xp - e.xp, mobXp, keyed)
        if fit then
            result.leaveOneOut[i] = fit.error
            if math.abs(fit.error) > Learn.ACTIVE_TOLERANCE + 1e-9 then pass = false end
        else
            pass = false
        end
    end
    result.pass = pass
    return result
end

-- Cache the calibration for one cells table. A new RatesLoaded list is a new table, so a later
-- plan does not reuse a result from cells that have since changed.
local farmCalCache = setmetatable({}, { __mode = "k" })

function Learn.FarmCalibration(cells, char, mobXp)
    if type(cells) ~= "table" or type(char) ~= "string" then
        return computeFarmCalibration(cells, char, mobXp)
    end
    local byChar = farmCalCache[cells]
    local hit = byChar and byChar[char]
    if hit and hit.mobXp == mobXp then return hit.result end
    local result = computeFarmCalibration(cells, char, mobXp)
    if not byChar then
        byChar = {}
        farmCalCache[cells] = byChar
    end
    byChar[char] = { mobXp = mobXp, result = result }
    return result
end

function Learn.Kill(cells, gap, elite, search)
    local key = Learn.KillKey(gap, elite)
    local model = Learn.ModelKillSeconds(gap, elite)
    if search then model = math.max(1, model + search - Learn.SEARCH) end
    local c = cells and cells[key]
    local _, n = measured(c)
    if n > 0 then return Learn.Blend(c, model, "T3", Learn.KILL_K) end
    return Learn.Blend(nil, model, "T5")
end

-- Seconds per objective action of one type: the most specific filled objective cell, falling back
-- objective -> objective2 -> objective3 -> objective4 -> model. model defaults by type.
function Learn.Action(cells, who, uiMapId, level, objType, model)
    model = model or Learn.MODEL_ACTION[objType or "none"] or 20
    local keys = Learn.ObjectiveKeys(who and who.char, uiMapId, level, who and who.talents, objType, who and who.class)
    return Learn.Estimate(cells, keys, model)
end

function Learn.Travel(cells, uiMapId)
    local c = cells and cells[Learn.TravelKey(uiMapId)]
    local _, n = measured(c)
    if n >= Learn.FILL then return Learn.Blend(c, 1, "T2") end
    return Learn.Blend(nil, 1, "T5")
end

Learn.H0 = 0.3   -- model deaths per hour at an even level (start)
function Learn.Deaths(cells, uiMapId, level)
    local c = cells and cells[Learn.DeathKey(uiMapId, level)]
    local _, n = measured(c)
    if n >= 1 and (c.hours or 0) >= 1 then return Learn.Blend(c, Learn.H0, "T2") end
    return Learn.Blend(nil, Learn.H0, "T5")
end
