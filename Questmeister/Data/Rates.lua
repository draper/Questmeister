-- Data/Rates.lua: execution-speed cells and estimates for the optimizer. Pure Lua 5.1, no game calls.
-- A RateCell keeps running sums for one key (Welford mean and spread, or a count over hours).
-- An estimate scales the model's number by a factor held to 0.7-1.5:
--   factor = (n * measured / model + K) / (n + K), so a few samples barely move it.
-- Keys: kill time by mob level gap and elite rank, travel factor, deaths per hour by map and
-- level band, and seconds per objective action by character, map, level band, talents and
-- objective type, with coarser fallback cells (OPTIMIZER.md 3.2). Weights here are starting
-- values.
local _, QM = ...
QM.Data = QM.Data or {}

local R = {
    MIN = 0.7, MAX = 1.5,  -- the clamp on every factor
    K = 3,                 -- pseudo-samples that hold the factor near 1 (starting value)
    KILL_GAP = 120,        -- seconds; a longer gap between kills is not combat time
    KILL_MAX = 120,        -- seconds; a longer measured kill is left out (the active-gap rule, 8.2)
    KILL_CAP = 75,         -- seconds; kept kill cycles cap here so 60-120 s travel tails don't skew the mean
    ARCHIVE_CAP_N = 200,   -- max archived Welford sample weight per cell so recent play keeps moving the blend
    ARCHIVE_CAP_HOURS = 50, -- max archived death-exposure hours per cell
    ACTION_MAX = 120,      -- seconds; a longer wait for one objective action is left out (8.2)
    ACTIVE_GAP = 120,      -- seconds; a longer gap between log events is not play time
}
QM.Data.Rates = R

function R.Clamp(f)
    if type(f) ~= "number" or f ~= f then return 1 end
    if f < R.MIN then return R.MIN end
    if f > R.MAX then return R.MAX end
    return f
end

-- "21-25" style five-level band for a level.
function R.Band(level)
    level = tonumber(level) or 1
    local lo = math.floor((level - 1) / 5) * 5 + 1
    if lo < 1 then lo = 1 end
    return lo .. "-" .. (lo + 4)
end

function R.RankOf(rank)
    if rank == "elite" or rank == "rareelite" or rank == "worldboss" then return "elite" end
    return "normal"
end

function R.KillKey(mobLevel, playerLevel, rank)
    local gap = 0
    if type(mobLevel) == "number" and type(playerLevel) == "number" and mobLevel > 0 then
        gap = mobLevel - playerLevel
    end
    if gap < -5 then gap = -5 elseif gap > 5 then gap = 5 end
    return string.format("kill:%+d:%s", gap, R.RankOf(rank))
end
function R.TravelKey(uiMapId) return "travel:" .. tostring(uiMapId or 0) end
function R.DeathKey(uiMapId, level) return "deaths:" .. tostring(uiMapId or 0) .. ":" .. R.Band(level) end
-- Seconds per objective action, most specific first (OPTIMIZER.md 3.2):
--   T1 "objective:<char>:<map>:<band>:<talents>:<type>"
--   T2 "objective2:<char>:<map>:<band>"
--   T3 "objective3:<char>:<band>"
--   T4 "objective4:<class>:<band>"
-- The talent build stays in T1 so a respec starts its own cell.
function R.ObjectiveKey(char, uiMapId, level, talents, objType)
    return table.concat({ "objective", tostring(char or "?"), tostring(uiMapId or 0), R.Band(level),
                          tostring(talents or "?"), tostring(objType or "none") }, ":")
end
function R.ObjectiveKeys(char, uiMapId, level, talents, objType, class)
    return {
        R.ObjectiveKey(char, uiMapId, level, talents, objType),
        table.concat({ "objective2", tostring(char or "?"), tostring(uiMapId or 0), R.Band(level) }, ":"),
        table.concat({ "objective3", tostring(char or "?"), R.Band(level) }, ":"),
        table.concat({ "objective4", tostring(class or "?"), R.Band(level) }, ":"),
    }
end

function R.Cell(cells, key)
    local c = cells[key]
    if not c then
        c = { key = key, n = 0, mean = 0, m2 = 0 }
        cells[key] = c
    end
    return c
end

local function finite(v)
    local x = tonumber(v)
    if x and x == x and x ~= math.huge and x ~= -math.huge then return x end
    return nil
end

-- One measured value (Welford update).
function R.Add(cells, key, value)
    if type(value) ~= "number" or value ~= value then return nil end
    local c = R.Cell(cells, key)
    local n = finite(c.n)
    local mean = finite(c.mean)
    c.n = (n and n >= 0 and mean) and n or 0
    c.mean = mean or 0
    local m2 = finite(c.m2)
    c.m2 = (c.n > 0 or n == 0) and m2 and m2 >= 0 and m2 or 0
    c.n = c.n + 1
    local d = value - c.mean
    c.mean = c.mean + d / c.n
    c.m2 = c.m2 + d * (value - c.mean)
    return c
end

-- A count over time (deaths per hour): add events, or add hours of exposure.
function R.AddCount(cells, key, count, hours)
    local c = R.Cell(cells, key)
    c.count = (c.count or 0) + (count or 0)
    c.hours = (c.hours or 0) + (hours or 0)
    return c
end

function R.Spread(c)
    if not c or c.n < 2 then return nil end
    return math.sqrt(c.m2 / (c.n - 1))
end

-- The measured value of a cell and its sample weight.
function R.Measured(c)
    if not c then return nil, 0 end
    if c.hours ~= nil then
        if c.hours <= 0 then return nil, 0 end
        return c.count / c.hours, math.floor(c.hours)
    end
    if c.n <= 0 then return nil, 0 end
    return c.mean, c.n
end

-- A RateEstimate for key against the model's number.
function R.Estimate(cells, key, model, k)
    k = k or R.K
    local measured, n = R.Measured(cells and cells[key])
    local factor = 1
    if measured and type(model) == "number" and model > 0 and n > 0 then
        factor = R.Clamp((n * (measured / model) + k) / (n + k))
    end
    model = type(model) == "number" and model or 0
    return { key = key, model = model, measured = measured, n = n, factor = factor, value = model * factor }
end

-- Travel: actual over modelled minutes for one leg, kept as a ratio (model is then 1).
function R.AddTravel(cells, uiMapId, actualMinutes, modelMinutes)
    if type(actualMinutes) ~= "number" or type(modelMinutes) ~= "number" or modelMinutes <= 0 then return nil end
    return R.Add(cells, R.TravelKey(uiMapId), actualMinutes / modelMinutes)
end

-- Caps an archived cell's effective sample weight while preserving its mean and variance (or rate).
function R.CapCell(c, maxN, maxHours)
    if type(c) ~= "table" then return c end
    maxN = maxN or R.ARCHIVE_CAP_N
    maxHours = maxHours or R.ARCHIVE_CAP_HOURS
    if c.hours ~= nil then
        if type(c.hours) == "number" and c.hours > maxHours and maxHours > 0 then
            local scale = maxHours / c.hours
            c.count = (c.count or 0) * scale
            c.hours = maxHours
        end
    elseif type(c.n) == "number" and c.n > maxN and maxN > 0 then
        local scale = maxN / c.n
        c.m2 = (c.m2 or 0) * scale
        c.n = maxN
    end
    return c
end

-- A saved cell is usable only when its counters are numbers. Missing or non-numeric n is
-- repaired to 0 when the mean is still a number (the cell then counts as empty); otherwise
-- the cell is dropped. Negative or non-finite n is repaired the same way. A missing m2 is
-- repaired to 0. Death cells need numeric hours.
local function repairCell(c)
    if type(c) ~= "table" then return nil end
    local copy = {}
    for fk, fv in pairs(c) do copy[fk] = fv end
    if copy.hours ~= nil or copy.count ~= nil then
        local hours = tonumber(copy.hours)
        if not hours then return nil end
        copy.hours = hours
        copy.count = tonumber(copy.count) or 0
        if copy.n ~= nil then
            copy.n = finite(copy.n)
            if copy.n and copy.n < 0 then copy.n = 0 end
        end
        if copy.m2 ~= nil then copy.m2 = tonumber(copy.m2) end
        if copy.mean ~= nil then copy.mean = tonumber(copy.mean) end
        return copy
    end
    local n = finite(copy.n)
    local mean = finite(copy.mean)
    if not mean then return nil end
    copy.mean = mean
    copy.n = (n and n >= 0) and n or 0
    local m2 = finite(copy.m2)
    copy.m2 = (copy.n > 0 and m2 and m2 >= 0) and m2 or 0
    return copy
end

local farmTotals, farmNumber, copyFarmCal, trimFarmWindow

function R.CopyCells(src)
    local out = {}
    for k, c in pairs(type(src) == "table" and src or {}) do
        local copy
        local farmCell = type(k) == "string" and k:sub(1, #R.FARM_PREFIX) == R.FARM_PREFIX
        local deathKey = type(k) == "string" and k:sub(1, 7) == "deaths:"
        if farmCell then
            if farmTotals(c) then
                copy = { key = type(c.key) == "string" and c.key or tostring(k),
                         sessions = farmNumber(c.sessions), chain = farmNumber(c.chain), span = farmNumber(c.span),
                         cal = copyFarmCal(c.cal) }
                trimFarmWindow(copy, true)
            end
        elseif type(c) == "table" and type(k) == "string" and not deathKey and k:find(":", 1, true)
           and (c.hours ~= nil or c.count ~= nil) then
            -- Only death cells record hours; a stray hours or count field does not change a kill cell.
            local clean = {}
            for fk, fv in pairs(c) do clean[fk] = fv end
            clean.hours, clean.count = nil, nil
            copy = repairCell(clean)
        else
            copy = repairCell(c)
        end
        if copy then
            if type(copy.key) ~= "string" then copy.key = tostring(k) end
            out[k] = copy
        end
    end
    return out
end

-- Folding the play log into cells. state = R.NewState(archivedCells); R.Feed(state, ev) per SessionEvent.
-- Farming active fraction. A kill chain is consecutive kills of one character on one map,
-- no more than 120 s apart, not split by a vendor visit, death, zone change, login or logout.
-- A farming session merges chains across interruptions of up to 10 minutes and ends at a quest
-- accept or turn-in, at login or logout, or when the next kill is more than 10 minutes after the
-- previous chain. It counts only if it lasts at least 15 minutes and has at least 20 kills.
-- Active fraction = chain time / merged session time.
R.ACTIVE_PRIOR = 0.7518   -- pooled chain time / merged session time, 9 sessions, logs through Dec 31 2026
R.ACTIVE_K = 12           -- sessions of the prior in the per-character blend
R.FARM_MERGE = 600        -- seconds; a longer interruption starts a new farming session
R.FARM_MIN_SPAN = 15 * 60 -- seconds; shorter farming sessions are not counted
R.FARM_MIN_KILLS = 20     -- kills; farming sessions with fewer kills are not counted
R.FARM_PREFIX = "farmactive:"
-- Five times the four sessions needed to calibrate. Every leave-one-out fit of a full window
-- retains 19 sessions, and at least five hours of recent farming are represented.
R.FARM_MAX_SESSIONS = 20

local function farmKey(char) return R.FARM_PREFIX .. tostring(char) end

farmNumber = function(v)
    if type(v) == "number" then
        if v == v and v ~= math.huge and v ~= -math.huge then return v end
        return nil
    end
    local x = tonumber(v)
    if x and x == x and x ~= math.huge and x ~= -math.huge then return x end
    return nil
end

-- A stored farming total is usable only with a positive session count and positive times.
farmTotals = function(c)
    if type(c) ~= "table" then return nil end
    local sessions = farmNumber(c.sessions)
    local chain = farmNumber(c.chain)
    local span = farmNumber(c.span)
    if not sessions or not chain or not span then return nil end
    if sessions < 1 or chain < 0 or span <= 0 or chain > span * 1.001 then return nil end
    return sessions, chain, span
end

-- Kill XP without the rested bonus. The rested field is twice the bonus XP.
local function killBaseXp(ev)
    local xp = farmNumber(ev.xp) or 0
    if xp < 0 then xp = 0 end
    local rested = farmNumber(ev.rested) or 0
    rested = math.max(0, math.min(xp, rested))
    return xp - rested / 2
end

-- Per-mob chain time and kill-only XP used to check a character's calibration.
local function copyFarmMobs(src)
    if type(src) ~= "table" then return nil end
    local mobs = {}
    local n = 0
    for k, m in pairs(src) do
        n = n + 1
        if n > 2000 or type(k) ~= "string" or type(m) ~= "table" then return nil end
        local level, mob = farmNumber(m.level), farmNumber(m.mob)
        local secs, weighted = farmNumber(m.secs), farmNumber(m.weighted)
        if not level or not mob or not secs or not weighted or level < 1 or mob < 1 or secs < 0 or weighted < 0 then
            return nil
        end
        local spacing = farmNumber(m.spawnSpacingYards)
        if spacing and spacing <= 0 then spacing = nil end
        mobs[k] = { level = level, mob = mob, elite = m.elite == true, secs = secs, weighted = weighted,
                    spawnSpacingYards = spacing }
    end
    return mobs
end

local function farmPair(src)
    local xp, chainXp = farmNumber(src.xp), farmNumber(src.chainXp)
    if not xp or not chainXp or xp < 0 or chainXp < 0 or chainXp > xp + 0.001 then return nil end
    return xp, chainXp
end

copyFarmCal = function(src)
    if type(src) ~= "table" or type(src.mobs) ~= "table" then return nil end
    local xp, chainXp = farmPair(src)
    if not xp then return nil end
    local mobs = copyFarmMobs(src.mobs)
    if not mobs then return nil end
    local out = { xp = xp, chainXp = chainXp, mobs = mobs }
    -- Individual sessions are needed for the leave-one-out checks. A bad list disables those
    -- checks without discarding the farming cell.
    if type(src.entries) == "table" then
        local entries = {}
        local valid = true
        for i, e in ipairs(src.entries) do
            if type(e) ~= "table" then valid = false break end
            local ex, ec = farmPair(e)
            local ch, sp = farmNumber(e.chain), farmNumber(e.span)
            local em = copyFarmMobs(e.mobs)
            if not ex or not ch or not sp or not em or ch < 0 or sp <= 0 or ch > sp * 1.001 then
                valid = false
                break
            end
            entries[i] = { xp = ex, chainXp = ec, chain = ch, span = sp, mobs = em }
        end
        if valid then out.entries = entries end
    end
    return out
end

local function farmClose(a, b)
    return type(a) == "number" and type(b) == "number"
        and math.abs(a - b) <= 0.001 * math.max(1, math.abs(a), math.abs(b))
end

-- Remove the oldest sessions from both saved records and totals. Keep every retained session
-- unchanged. Inconsistent older totals are left unchanged so they cannot enable calibration.
trimFarmWindow = function(c, loading)
    local cal = c and c.cal
    if type(cal) ~= "table" or type(cal.entries) ~= "table" then return end
    local entries = cal.entries
    if #entries <= R.FARM_MAX_SESSIONS or tonumber(c.sessions) ~= #entries then return end
    if loading then
        local xp, chain, span, chainXp = 0, 0, 0, 0
        for _, e in ipairs(entries) do
            xp, chain, span, chainXp = xp + e.xp, chain + e.chain, span + e.span, chainXp + e.chainXp
        end
        if not farmClose(xp, cal.xp) or not farmClose(chain, tonumber(c.chain))
           or not farmClose(span, tonumber(c.span)) or not farmClose(chainXp, cal.chainXp) then return end
    end
    local drop = #entries - R.FARM_MAX_SESSIONS
    local kept = {}
    local xp, chainXp, chain, span, mobs = 0, 0, 0, 0, {}
    for i = drop + 1, #entries do
        local e = entries[i]
        kept[#kept + 1] = e
        xp, chainXp = xp + e.xp, chainXp + e.chainXp
        chain, span = chain + e.chain, span + e.span
        for k, m in pairs(e.mobs) do
            local t = mobs[k]
            if not t then
                t = { level = m.level, mob = m.mob, elite = m.elite == true, secs = 0, weighted = 0,
                      spawnSpacingYards = m.spawnSpacingYards }
                mobs[k] = t
            end
            t.secs = t.secs + m.secs
            t.weighted = t.weighted + m.weighted
        end
    end
    cal.entries, cal.mobs = kept, mobs
    cal.xp, cal.chainXp = xp, chainXp
    c.sessions, c.chain, c.span = #kept, chain, span
end

function R.TrimFarmWindow(c) trimFarmWindow(c, true) end

-- XP can arrive shortly after the kill is logged, and other events can be recorded in between.
-- Keep the pending kill until the next kill of that character, and re-read its XP until then.
-- The first kill of a chain is not added to session XP: its cycle is before the session span.
local function flushFarm(state, who)
    local pending = state.farmPending
    local p = pending and pending[who]
    if not p then return end
    local ev = p.ev
    if ev.xp == p.seenXp and ev.rested == p.seenRested then return end
    p.seenXp, p.seenRested = ev.xp, ev.rested
    local delta = killBaseXp(ev) - p.counted
    if delta ~= 0 then
        if p.linked then
            p.cal.xp = p.cal.xp + delta
            p.cal.chainXp = p.cal.chainXp + delta
            if p.entry then
                p.entry.xp = p.entry.xp + delta
                p.entry.chainXp = p.entry.chainXp + delta
            end
        end
        p.counted = p.counted + delta
    end
end

function R.FlushFarm(state)
    if type(state) ~= "table" or type(state.farmPending) ~= "table" then return end
    local keys = {}
    for who in pairs(state.farmPending) do keys[#keys + 1] = who end
    for _, who in ipairs(keys) do flushFarm(state, who) end
end

-- Calibration tables created by this state can be extended without copying every earlier session.
local ownedFarmCal = setmetatable({}, { __mode = "kv" })

local function closeFarm(state, who)
    local open = state.farmOpen and state.farmOpen[who]
    if state.farmOpen then state.farmOpen[who] = nil end
    if type(open) ~= "table" or type(open.chains) ~= "table" or #open.chains == 0 then return end
    local firstCh, lastCh = open.chains[1], open.chains[#open.chains]
    if type(firstCh) ~= "table" or type(lastCh) ~= "table" then return end
    local first, last = farmNumber(firstCh.first), farmNumber(lastCh.last)
    if not first or not last then return end
    local span = last - first
    local chain, kills = 0, 0
    for _, ch in ipairs(open.chains) do
        if type(ch) == "table" then
            chain = chain + (farmNumber(ch.secs) or 0)
            kills = kills + (farmNumber(ch.kills) or 0)
        end
    end
    if span >= R.FARM_MIN_SPAN and kills >= R.FARM_MIN_KILLS and span > 0 then
        local key = farmKey(who)
        local pending = state.farmPending and state.farmPending[who]
        local openCal = copyFarmCal(open.cal)
        -- Only sessions with calibration data contribute XP or time to the stored totals.
        if not openCal then
            if pending and open.cal ~= nil and pending.cal == open.cal then state.farmPending[who] = nil end
            return
        end
        local c = state.cells[key]
        if not farmTotals(c) then
            c = { key = key, sessions = 0, chain = 0, span = 0 }
            state.cells[key] = c
        end
        local priorCal
        if type(c.cal) == "table" and ownedFarmCal[c.cal] == state then
            priorCal = c.cal
        else
            priorCal = copyFarmCal(c.cal)
        end
        -- Earlier totals without per-session calibration cannot be compared with new XP.
        -- Start the farming totals again from the new sessions that have calibration data.
        c.cal = priorCal
        trimFarmWindow(c, true)
        if not priorCal or type(priorCal.entries) ~= "table" or #priorCal.entries ~= c.sessions then
            c.sessions, c.chain, c.span = 0, 0, 0
            priorCal = { xp = 0, chainXp = 0, mobs = {}, entries = {} }
        end
        local entry = { xp = openCal.xp, chainXp = openCal.chainXp, chain = chain, span = span, mobs = {} }
        priorCal.xp = priorCal.xp + openCal.xp
        priorCal.chainXp = priorCal.chainXp + openCal.chainXp
        -- A session with no chained kills contributes its span and has no per-mob chain time.
        if chain > 0 then
            for k, m in pairs(openCal.mobs) do
                local w = m.secs * span / chain
                entry.mobs[k] = { level = m.level, mob = m.mob, elite = m.elite, secs = m.secs, weighted = w,
                                  spawnSpacingYards = m.spawnSpacingYards }
                local t = priorCal.mobs[k] or { level = m.level, mob = m.mob, elite = m.elite, secs = 0, weighted = 0,
                                                spawnSpacingYards = m.spawnSpacingYards }
                t.secs = t.secs + m.secs
                t.weighted = t.weighted + w
                priorCal.mobs[k] = t
            end
        end
        priorCal.entries[#priorCal.entries + 1] = entry
        c.cal = priorCal
        ownedFarmCal[priorCal] = state
        if pending and pending.cal == open.cal then
            pending.cal = c.cal
            pending.entry = entry
        end
        c.sessions = c.sessions + 1
        c.chain = c.chain + chain
        c.span = c.span + span
        trimFarmWindow(c, false)
    end
end

local function farmKill(state, ev, who)
    if type(ev.t) ~= "number" then return end
    state.farmOpen = state.farmOpen or {}
    local s = state.farmOpen[who]
    if s and type(s.chains) == "table" and #s.chains > 0 then
        local ch = s.chains[#s.chains]
        if type(ch) == "table" and type(ch.last) == "number" and ev.t - ch.last > R.FARM_MERGE then
            closeFarm(state, who)
            s = nil
        end
    end
    if type(s) ~= "table" or type(s.chains) ~= "table" then
        s = { chains = {}, kills = 0, broken = false, cal = { xp = 0, chainXp = 0, mobs = {} } }
        state.farmOpen[who] = s
    end
    local linked = false
    if s.prevT and not s.broken and s.prevMap == ev.uiMapId then
        local dt = ev.t - s.prevT
        if dt > 0 and dt <= R.KILL_GAP then linked = true end
    end
    linked = linked and type(s.chains[#s.chains]) == "table"
    if type(s.cal) == "table" and type(s.cal.mobs) == "table" and type(s.cal.xp) == "number" and type(s.cal.chainXp) == "number" then
        local cal = s.cal
        local x = killBaseXp(ev)
        if linked then
            cal.xp = cal.xp + x
            cal.chainXp = cal.chainXp + x
            local level = farmNumber(ev.level)
            if level and level >= 1 then
                local mob = farmNumber(ev.mobLevel) or (level - 1)
                if mob >= 1 then
                    local elite = ev.rank == "elite"
                    local spacing = ev.spawnSpacingYards
                    if type(spacing) ~= "number" or spacing ~= spacing or spacing <= 0 or spacing == math.huge then
                        spacing = nil
                    end
                    local k = s.mobKey
                    if not k or s.mobLevelKey ~= level or s.mobMobKey ~= mob or s.mobEliteKey ~= elite
                       or s.mobSpacingKey ~= spacing then
                        k = tostring(level) .. ":" .. tostring(mob) .. (elite and ":elite" or ":normal")
                        if spacing then k = k .. ":" .. string.format("%.17g", spacing) end
                        s.mobKey, s.mobLevelKey, s.mobMobKey, s.mobEliteKey = k, level, mob, elite
                        s.mobSpacingKey = spacing
                    end
                    local m = cal.mobs[k]
                    if type(m) ~= "table" or type(m.secs) ~= "number" then
                        m = { level = level, mob = mob, elite = elite, secs = 0, weighted = 0,
                              spawnSpacingYards = spacing }
                        cal.mobs[k] = m
                    end
                    m.secs = m.secs + (ev.t - s.prevT)
                end
            end
        end
        state.farmPending = state.farmPending or {}
        local pending = state.farmPending[who]
        if not pending then
            pending = {}
            state.farmPending[who] = pending
        end
        pending.ev, pending.cal, pending.counted, pending.linked = ev, cal, x, linked
        pending.entry = nil
        pending.seenXp, pending.seenRested = nil, nil
    end
    if linked then
        local ch = s.chains[#s.chains]
        ch.last = ev.t
        ch.kills = (ch.kills or 1) + 1
        ch.secs = (ch.secs or 0) + (ev.t - s.prevT)
    else
        s.chains[#s.chains + 1] = { first = ev.t, last = ev.t, kills = 1, secs = 0 }
    end
    s.kills = (s.kills or 0) + 1
    s.prevT = ev.t
    s.prevMap = ev.uiMapId
    s.broken = false
end

local function farmBreak(state, who)
    local s = state.farmOpen and state.farmOpen[who]
    if type(s) == "table" then s.broken = true end
end

-- Active fraction for one character: its own qualifying sessions shrunk toward the pooled prior
-- by n / (n + 12). With no qualifying sessions the prior is used unchanged.
function R.ActiveFraction(cells, char)
    local prior = R.ACTIVE_PRIOR
    if type(char) ~= "string" or char == "" or type(cells) ~= "table" then return prior, 0, nil end
    local sessions, chain, span = farmTotals(cells[farmKey(char)])
    if not sessions then return prior, 0, nil end
    local raw = chain / span
    if raw > 1 then raw = 1 end
    local shrunk = (sessions * raw + R.ACTIVE_K * prior) / (sessions + R.ACTIVE_K)
    return shrunk, sessions, raw
end


-- Open farming sessions carried across compaction. A corrupt open session is dropped on its own.
-- Stored farming totals for that character are kept.
function R.CleanFarmOpen(src)
    local out = {}
    if type(src) ~= "table" then return out end
    for k, v in pairs(src) do
        if type(k) == "string" and type(v) == "table" and type(v.chains) == "table" then
            local chains, ok = {}, true
            local chainSecs, kills = 0, 0
            local first, last
            for _, ch in ipairs(v.chains) do
                local a = type(ch) == "table" and farmNumber(ch.first) or nil
                local b = type(ch) == "table" and farmNumber(ch.last) or nil
                local secs = type(ch) == "table" and (farmNumber(ch.secs) or farmNumber(ch.time) or 0) or nil
                local n = type(ch) == "table" and (farmNumber(ch.kills) or 1) or nil
                if not a or not b or not secs or not n or a > b or secs < 0 or n < 0 or secs > (b - a) + 0.001 then
                    ok = false
                    break
                end
                if not first or a < first then first = a end
                if not last or b > last then last = b end
                chainSecs = chainSecs + secs
                kills = kills + n
                chains[#chains + 1] = { first = a, last = b, kills = n, secs = secs }
            end
            local span = (first and last) and (last - first) or 0
            if ok and chainSecs > span + 0.001 then ok = false end
            local totalKills = farmNumber(v.kills)
            if totalKills and (totalKills < 0 or totalKills + 0.001 < kills) then ok = false end
            if ok then
                out[k] = {
                    chains = chains, kills = totalKills or kills,
                    cal = copyFarmCal(v.cal),
                    prevT = farmNumber(v.prevT), prevMap = v.prevMap,
                    broken = v.broken == true,
                }
            end
        end
    end
    return out
end

function R.NewState(archivedCells)
    return {
        cells = R.CopyCells(archivedCells),
        farmOpen = {},
        lastT = {},
        lastKill = {},
        lastKillMap = {},
        where = {},
        dead = {},
    }
end

function R.Feed(state, ev)
    -- Count every stored position, including an invalid event, as compaction does.
    local skipFarm = false
    if state.farmSkip and state.farmSkip > 0 then
        state.farmSkip = state.farmSkip - 1
        skipFarm = true
    end
    if type(ev) ~= "table" or type(ev.t) ~= "number" then return end
    local cells, who = state.cells, ev.char or "?"
    state.lastKillMap = state.lastKillMap or {}
    state.dead = state.dead or {}
    local last = state.lastT[who]
    local here = state.where[who]
    if last and here then
        local gap = ev.t - last
        if gap > 0 and gap <= R.ACTIVE_GAP then
            R.AddCount(cells, R.DeathKey(here.uiMapId, here.level), 0, gap / 3600)
        end
    end
    state.lastT[who] = ev.t
    if ev.uiMapId or ev.level then
        here = here or {}
        here.uiMapId = ev.uiMapId or here.uiMapId
        here.level = ev.level or here.level
        state.where[who] = here
    end
    local typ = ev.type
    if ev.char and not skipFarm then
        flushFarm(state, who)
        if typ == "kill" then
            farmKill(state, ev, who)
        elseif typ == "accept" or typ == "turnin" or typ == "login" or typ == "logout" then
            closeFarm(state, who)
        elseif typ == "vendor" or typ == "death" or typ == "revive" or typ == "zone" then
            farmBreak(state, who)
        end
    end
    if typ == "kill" then
        -- Full kill cycle (combat, recovery, looting, pull-to-pull rest, walking and search), matching
        -- the full-cycle kill prior in ModelKillSeconds.
        -- Prefers explicit cycleSeconds recorded by the game edge; for older logs with killSeconds,
        -- reconstructs the full cycle from consecutive same-map kills within KILL_GAP so bare
        -- combat slices are never mixed into the full-cycle cell.
        local curMap = ev.uiMapId or (here and here.uiMapId)
        local secs = ev.cycleSeconds
        if not secs and type(ev.killSeconds) == "number" and ev.killSeconds > 0 then
            local prev = state.lastKill[who]
            if prev and state.lastKillMap[who] == curMap then
                local dt = ev.t - prev
                if dt > 0 and dt <= R.KILL_GAP then secs = dt end
            end
        end
        if type(secs) == "number" and secs > 0 and secs <= R.KILL_MAX then
            if secs > R.KILL_CAP then secs = R.KILL_CAP end
            R.Add(cells, R.KillKey(ev.mobLevel, ev.level, ev.rank), secs)
        end
        state.lastKill[who] = ev.t
        state.lastKillMap[who] = curMap
    elseif typ == "death" then
        -- Deduplicate consecutive death events for the same character until revive/login/logout.
        if not state.dead[who] then
            state.dead[who] = true
            R.AddCount(cells, R.DeathKey(ev.uiMapId or (here and here.uiMapId), ev.level or (here and here.level)), 1, 0)
        end
        state.lastKill[who] = nil
        state.lastKillMap[who] = nil
    elseif typ == "revive" then
        state.dead[who] = nil
    elseif typ == "zone" or typ == "turnin" or typ == "accept" or typ == "vendor" then
        state.lastKill[who] = nil
        state.lastKillMap[who] = nil
    elseif typ == "login" or typ == "logout" then
        state.lastKill[who] = nil
        state.lastKillMap[who] = nil
        state.lastT[who] = nil
        state.dead[who] = nil
    elseif typ == "progress" and type(ev.seconds) == "number" and (tonumber(ev.count) or 0) > 0 then
        local per = ev.seconds / tonumber(ev.count)
        if per > 0 and ev.seconds <= R.ACTION_MAX then
            for _, key in ipairs(R.ObjectiveKeys(who, ev.uiMapId or (here and here.uiMapId),
                                                 ev.level or (here and here.level), ev.talents, ev.objType, ev.class)) do
                R.Add(cells, key, per)
            end
        end
    elseif typ == "leg" then
        R.AddTravel(cells, ev.uiMapId, ev.legActual, ev.legMin)
    end
end

function R.FromEvents(events, archivedCells, compactCarry)
    local state = R.NewState(archivedCells)
    if type(compactCarry) == "table" then
        if type(compactCarry.lastT) == "table" then
            for k, v in pairs(compactCarry.lastT) do
                if type(v) == "number" then state.lastT[k] = v end
            end
        end
        if type(compactCarry.lastKill) == "table" then
            for k, v in pairs(compactCarry.lastKill) do
                if type(v) == "number" then state.lastKill[k] = v end
            end
        end
        if type(compactCarry.lastKillMap) == "table" then
            for k, v in pairs(compactCarry.lastKillMap) do state.lastKillMap[k] = v end
        end
        if type(compactCarry.where) == "table" then
            for k, v in pairs(compactCarry.where) do
                if type(v) == "table" then
                    state.where[k] = { uiMapId = tonumber(v.uiMapId), level = tonumber(v.level) }
                end
            end
        end
        if type(compactCarry.dead) == "table" then
            for k, v in pairs(compactCarry.dead) do state.dead[k] = v end
        end
        if type(compactCarry.farmOpen) == "table" then
            state.farmOpen = R.CleanFarmOpen(compactCarry.farmOpen)
        end
        local skip = tonumber(compactCarry.farmSkip)
        if skip and skip > 0 then state.farmSkip = skip end
    end
    for _, ev in ipairs(events or {}) do R.Feed(state, ev) end
    return state
end

-- The cells as a sorted list (RateTable.cells).
function R.List(cells)
    local list = {}
    for k, c in pairs(cells or {}) do
        if type(c) == "table" then
            if type(c.key) ~= "string" then c.key = tostring(k) end
            list[#list + 1] = c
        end
    end
    table.sort(list, function(a, b) return a.key < b.key end)
    return list
end
