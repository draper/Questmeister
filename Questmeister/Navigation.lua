-- Questmeister Navigation.lua.
local _, QM = ...
local NAV, ZF, asNumber, db = QM.NAV, QM.ZF, QM.asNumber, QM.db
local log, pcallVal, public, questGiverStop = QM.log, QM.pcallVal, QM.public, QM.questGiverStop
local questLogButtons, questMapPoiStop, questReadyForTurnIn, readLiveQuestLog, setQuestLogSelectedID, settingOn = QM.questLogButtons, QM.questMapPoiStop, QM.questReadyForTurnIn, QM.readLiveQuestLog, QM.setQuestLogSelectedID, QM.settingOn
local turnInStopFor = QM.turnInStopFor

-- Navigation, turn-ins, level strip, minimap (0.5.0). Go-ahead Dec 3 2026.
-- One merged dynamic trip: every selected quest is one stop. A quest in the log
-- goes to its next unfinished objective, a ready quest goes to its finisher, a
-- Zone Feed pickup goes to its giver. The last-selected quest is the anchor
-- (first stop); the rest chain after it, shortest travel first. Ready turn-ins
-- whose finishers stand within the cluster radius become one stop. Selection,
-- strip checks and caches are session-only; only settings go to QUESTMEISTER_DB.
-- Quest facts come from our own compiled tables. Native routing via Guide.lua.
-- No OnUpdate: C_Timer only.
-- An addon cannot start an NPC conversation (protected). Auto turn-in only runs
-- after the player opens the NPC dialog; a reward choice pauses for the player.
NAV.sel = {}            -- questID -> { seq, title, pickup, wasInLog } (session only)
NAV.seq = 0
NAV.trip = { stops = {} }
NAV.posOf = {}          -- questID -> stop number on the current trip
NAV.noLoc = {}          -- questID -> why it has no location (selected quests only)
NAV.objCache = {}       -- "questID:n" -> { points, source } (successes only)
NAV.objPick = {}        -- "questID:n" -> point currently routed to (hysteresis)
NAV.finCache = {}       -- questID -> turn-in stop
NAV.whoCache = {}       -- questID -> finisher info or false
NAV.xpCache = {}        -- questID -> { xp, source } or false
NAV.strip = { checks = {}, how = {}, manual = false }
NAV.pollGen = 0
NAV.arrGen = 0
-- 0.6.10: Singularity Bang on every Questmeister button, the minimap included.
-- Art: 64x64 32-bit TGA with alpha, its own gold ring. Path has no extension.
-- Swap the art by changing this one path to another .tga or .blp in this folder.
NAV.QM_MAP_ICON = "Interface\\AddOns\\Questmeister\\qm-icon-64"
-- Alias kept so any leftover use gets the same art.
NAV.ICON = NAV.QM_MAP_ICON
-- Minimap button: the standard Questmeister crest, the same art as the AddOn List
-- (toc IconTexture). 64x64 32-bit TGA with alpha, path has no extension.
NAV.QM_MINIMAP_ICON = "Interface\\AddOns\\Questmeister\\qm-crest-64"
NAV.STAR = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:14:14|t"
-- Classic XP to next level, used only for the ratio when "target two levels"
-- estimates the next cap (Forever's own table is not exposed; marked estimated).
NAV.CLASSIC_XP = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400,
    16000, 17700, 19400, 21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400,
    50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700, 95800, 101000, 106300, 111800, 117500,
    123200, 129100, 135100, 141200, 147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800 }

function NAV.P(msg)
    print("|cff88ccffQuestmeister|r " .. tostring(msg))
end

function NAV.on(key)
    return settingOn(key, NAV.DEFAULTS[key])
end

function NAV.num(key, lo, hi)
    local v = tonumber(db().settings[key]) or NAV.DEFAULTS[key]
    v = math.floor(v + 0.5)
    if v < lo then
        v = lo
    elseif v > hi then
        v = hi
    end
    return v
end

function NAV.setNum(key, v, lo, hi)
    v = tonumber(v)
    if not v then
        return nil
    end
    v = math.floor(v + 0.5)
    if v < lo then
        v = lo
    elseif v > hi then
        v = hi
    end
    db().settings[key] = v
    return v
end

function NAV.pollSeconds()
    return NAV.num("navPollSeconds", 10, 300)
end

function NAV.clusterYards()
    return NAV.num("navClusterYards", 5, 50)
end

function NAV.comma(n)
    local s = tostring(math.floor((tonumber(n) or 0) + 0.5))
    local sign, digits = s:match("^(-?)(%d+)$")
    if not digits then
        return s
    end
    digits = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    if digits:sub(1, 1) == "," then
        digits = digits:sub(2)
    end
    return sign .. digits
end

function NAV.inCombat()
    return InCombatLockdown and InCombatLockdown() and true or false
end

-- Fallback when the map API gives no position for the player (no GetPlayerMapPosition
-- result, or a secret value): UnitPosition gives world coordinates, and the axis order
-- the map API wants differs between clients, so try both and keep the order that lands
-- inside the player's own map. Returns x, y fractions or nil.
function NAV.worldFallback(uiMap)
    if not (uiMap and UnitPosition and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then
        return nil
    end
    local a, b, _, inst = pcallVal(UnitPosition, "player")
    a, b, inst = public(a), public(b), public(inst)
    if type(a) ~= "number" or type(b) ~= "number" or inst == nil then
        return nil
    end
    for _, v in ipairs({ { a, b }, { b, a } }) do
        local _, pos = pcallVal(C_Map.GetMapPosFromWorldPos, inst, CreateVector2D(v[1], v[2]), uiMap)
        if type(pos) == "table" and type(pos.GetXY) == "function" then
            local x, y = pcallVal(pos.GetXY, pos)
            x, y = public(x), public(y)
            if type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
                return x, y
            end
        end
    end
    return nil
end

function NAV.playerPos()
    local uiMap, px, py = ZF.zoneFeedPlayerSpot()
    if uiMap and not (px and py) then
        px, py = NAV.worldFallback(uiMap)
        NAV.posSource = (px and py) and "world position" or nil
    elseif uiMap then
        NAV.posSource = "map position"
    end
    if not (uiMap and px and py) then
        return nil
    end
    return { map = uiMap, x = px, y = py }
end

-- World yards for a point, cached on the table.
function NAV.fillWorld(s)
    if s and s.wx == nil and s.map and s.x and s.y then
        local wx, wy, wi = ZF.worldPos(s.map, s.x, s.y)
        s.wx, s.wy, s.wi = wx or false, wy or false, wi
    end
    return s and s.wx
end

function NAV.yards(a, b)
    if not (a and b) then
        return nil
    end
    NAV.fillWorld(a)
    NAV.fillWorld(b)
    if a.wx and b.wx and a.wi == b.wi then
        local dx, dy = a.wx - b.wx, a.wy - b.wy
        return math.sqrt(dx * dx + dy * dy)
    end
    return nil
end

-- Yards of the cheapest sea crossing from a to b on the other continent: run to a dock on a's
-- continent, the ride counted as its minutes at run speed, run from the far dock to b. nil when
-- the two are on one continent or no crossing joins them.
function NAV.seaYards(a, b)
    if not (a and b and QM.NAV_SEA and type(QM.NAV_SEA.links) == "table") then
        return nil
    end
    NAV.fillWorld(a)
    NAV.fillWorld(b)
    if not (a.wx and b.wx) or a.wi == nil or b.wi == nil or a.wi == b.wi then
        return nil
    end
    local F = NAV.Fly
    local fac = UnitFactionGroup and public(pcallVal(UnitFactionGroup, "player"))
    local f = fac == "Horde" and "H" or (fac == "Alliance" and "A" or nil)
    local function dock(d)
        if not (f == nil or (d.f or "AH"):find(f, 1, true)) then return nil end
        local map = F and F.mapForArea and F.mapForArea(d.area)
        if not map then return nil end
        local p = { map = map, x = d.x / 100, y = d.y / 100 }
        NAV.fillWorld(p)
        return p.wx and p or nil
    end
    local function dist(p, q)
        local dx, dy = p.wx - q.wx, p.wy - q.wy
        return math.sqrt(dx * dx + dy * dy)
    end
    local perMin = (ZF.RUN_YARDS_PER_MIN or 420)
    local best
    for _, l in ipairs(QM.NAV_SEA.links) do
        local d1, d2 = dock(l[1]), dock(l[2])
        if d1 and d2 then
            for _, pair in ipairs({ { d1, d2 }, { d2, d1 } }) do
                local from, to = pair[1], pair[2]
                if from.wi == a.wi and to.wi == b.wi then
                    local yd = dist(a, from) + ((l.ride or 4) + 2) * perMin + dist(to, b)
                    if not best or yd < best then best = yd end
                end
            end
        end
    end
    return best
end

-- Minutes between two points: cached walk time when ready, else world yards on
-- one continent, else a flat charge.
function NAV.minutes(a, b, ctx)
    local TT = QM.TravelTime
    if TT and TT.Minutes then
        local walked = TT.Minutes(a, b)
        if type(walked) == "number" then
            return walked
        end
    end
    local yd = NAV.yards(a, b)
    if yd then
        return yd / ZF.RUN_YARDS_PER_MIN
    end
    return ZF.OTHER_CONTINENT_MIN
end

function NAV.copy(s)
    local t = {}
    for k, v in pairs(s) do
        t[k] = v
    end
    return t
end

-- Turn-in stop for a ready quest (reuses turnInStopFor from Questmeister data). nil + reason when unknown (T-4).
function NAV.turnInStop(qid, title)
    local hit = NAV.finCache[qid]
    if not hit then
        local ok, stop = pcall(turnInStopFor, qid, title)
        if not (ok and stop) then
            return nil, "no turn-in location"
        end
        hit = stop
        NAV.finCache[qid] = hit
    end
    local s = NAV.copy(hit)
    s.wx, s.wy, s.wi = nil, nil, nil
    return s
end

function NAV.finisher(qid)
    local w = NAV.whoCache[qid]
    if w == nil then
        -- Our tables hold turn-in spots but no turn-in NPC names.
        w = false
        NAV.whoCache[qid] = w
    end
    return w or nil
end

-- Giver stop for a Zone Feed pickup (same lookups as 0.4.1 pickup routing).
function NAV.pickupStop(qid, title)
    local giverTitle = tostring(title or ("Quest " .. tostring(qid))) .. " (giver)"
    local Own = QM.Data and QM.Data.Own
    local stop = Own and Own.GiverStop and Own.GiverStop(qid, giverTitle) or nil
    local source = "Questmeister data"
    if not stop and questGiverStop then
        stop = questGiverStop(qid)
        source = "quest giver"
    end
    if not stop then
        return nil, "no giver location"
    end
    stop.title = giverTitle
    stop.source = source
    return stop
end

-- NAV-Q: nearest point of the first unfinished objective that has a location.
-- Order of trust: Questmeister data objective spots, then the game's quest map point
-- on the current map. Never guesses (Q-4).
function NAV.objectiveStop(row, here)
    local qid = row.questID
    local title = tostring(row.title or ("Quest " .. tostring(qid)))
    local objs = type(row.objectives) == "table" and row.objectives or {}
    local unfinished = 0
    for n, o in ipairs(objs) do
        if not o.finished then
            unfinished = unfinished + 1
            local key = tostring(qid) .. ":" .. tostring(n)
            local hit = NAV.objCache[key]
            if not hit then
                local Own = QM.Data and QM.Data.Own
                local pts, src
                if Own and Own.ObjectivePoints then
                    local okO, p1, s1 = pcall(Own.ObjectivePoints, qid, n)
                    if okO and type(p1) == "table" and #p1 > 0 then pts, src = p1, s1 end
                end
                if pts then
                    hit = { points = pts, source = src }
                    NAV.objCache[key] = hit
                end
            end
            if hit then
                local best, bestD
                for _, p in ipairs(hit.points) do
                    local d = here and NAV.yards(here, p)
                    if d and (not bestD or d < bestD) then
                        best, bestD = p, d
                    end
                end
                if not best and here then
                    for _, p in ipairs(hit.points) do
                        if p.map == here.map then
                            best = p
                            break
                        end
                    end
                end
                best = best or hit.points[1]
                -- Keep the current target unless another spawn is clearly closer,
                -- so a kill or a step does not re-route every time.
                local prev = NAV.objPick[key]
                if prev and prev ~= best and bestD then
                    local dPrev = NAV.yards(here, prev)
                    if dPrev and dPrev - bestD < 60 then
                        best = prev
                    end
                end
                NAV.objPick[key] = best
                return {
                    map = best.map, x = best.x, y = best.y, kind = "quest",
                    title = title .. " (objective " .. tostring(n) .. ")",
                    source = hit.source, objNum = n, objText = o.text,
                }
            end
        end
    end
    local okP, s = pcall(questMapPoiStop, qid, title)
    if okP and s then
        s.source = "game quest map"
        return s
    end
    if unfinished == 0 then
        return nil, "no unfinished objective"
    end
    return nil, "no location for its objectives"
end

-- XP for one ready quest at the current level, or nil (shown as ?).
-- Compiled XP is the base value; it goes through the Forever level-gap
-- curve. No level estimates here.
function NAV.questXP(qid, row, level)
    local c = NAV.xpCache[qid]
    if c ~= nil then
        if c then
            return c.xp, c.source
        end
        return nil
    end
    local Own = QM.Data and QM.Data.Own
    local of = Own and Own.Facts and Own.Facts(qid) or nil
    local xp = of and asNumber(of.xp) or nil
    local src = "Questmeister data"
    if xp and xp > 0 then
        -- Compiled XP is the base value: scale it by the level-gap curve.
        local ql = asNumber(row and row.level)
        if not ql or ql <= 0 then
            ql = of and asNumber(of.level) or nil
        end
        if ql and level then
            local m = 2 * (ql - level) + 20
            if m < 5 then
                m = 5
            elseif m > 10 then
                m = 10
            end
            local v = xp * m / 10
            if v <= 100 then
                v = 5 * math.floor((v + 2) / 5)
            elseif v <= 500 then
                v = 10 * math.floor((v + 5) / 10)
            elseif v <= 1000 then
                v = 25 * math.floor((v + 12) / 25)
            else
                v = 50 * math.floor((v + 25) / 50)
            end
            xp, src = math.floor(v), "Questmeister data, Forever curve"
        else
            xp = nil
        end
    end
    if xp and xp > 0 then
        NAV.xpCache[qid] = { xp = xp, source = src }
        return xp, src
    end
    NAV.xpCache[qid] = false
    return nil
end

function NAV.xpNow()
    local lvl = asNumber(public(UnitLevel("player"))) or 0
    local maxL = (type(GetMaxPlayerLevel) == "function" and asNumber(public(pcallVal(GetMaxPlayerLevel)))) or 60
    if lvl >= maxL then
        return nil, "max"
    end
    local xp, xpMax = asNumber(public(UnitXP("player"))), asNumber(public(UnitXPMax("player")))
    if not (xp and xpMax and xpMax > 0) then
        return nil, "unknown"
    end
    return xp, xpMax, lvl
end

-- 0/1 DP on XP bucketed to 10s: fewest quests, then least overshoot, then
-- least travel. Returns chosen items, their XP, and a note.
function NAV.bestSet(items, need)
    local total = 0
    for _, it in ipairs(items) do
        total = total + it.xp
    end
    if need <= 0 or #items == 0 then
        return {}, 0, nil
    end
    if total < need then
        local all = {}
        for _, it in ipairs(items) do
            all[#all + 1] = it
        end
        return all, total, nil
    end
    local pool, note = items, nil
    if #items > 24 then
        pool = {}
        for _, it in ipairs(items) do
            pool[#pool + 1] = it
        end
        table.sort(pool, function(a, b)
            return (a.travel or 0) < (b.travel or 0)
        end)
        for i = #pool, 25, -1 do
            table.remove(pool, i)
        end
        note = "best of the 24 nearest"
    end
    local bucket = 10
    if need > 30000 then
        bucket = math.ceil(need / 3000)
    end
    local w, maxW = {}, 0
    for i, it in ipairs(pool) do
        w[i] = math.floor(it.xp / bucket)
        if w[i] > maxW then
            maxW = w[i]
        end
    end
    local needB = math.ceil(need / bucket)
    local cap = needB + maxW
    local cnt, trv, take = { [0] = 0 }, { [0] = 0 }, {}
    for i = 1, #pool do
        local wi = w[i]
        local t = {}
        take[i] = t
        if wi > 0 then
            local ti = pool[i].travel or 0
            for s = cap, wi, -1 do
                local pc = cnt[s - wi]
                if pc then
                    local nc, nt = pc + 1, trv[s - wi] + ti
                    local cc = cnt[s]
                    if not cc or nc < cc or (nc == cc and nt < trv[s]) then
                        cnt[s], trv[s] = nc, nt
                        t[s] = true
                    end
                end
            end
        end
    end
    -- Ascending sums: the first sum with the fewest quests has the least overshoot.
    local bestS
    for s = needB, cap do
        if cnt[s] and (not bestS or cnt[s] < cnt[bestS]) then
            bestS = s
        end
    end
    if not bestS then
        local all, sum = {}, 0
        for _, it in ipairs(pool) do
            all[#all + 1] = it
            sum = sum + it.xp
        end
        return all, sum, note
    end
    local chosen, sum, s = {}, 0, bestS
    for i = #pool, 1, -1 do
        if take[i][s] then
            chosen[#chosen + 1] = pool[i]
            sum = sum + pool[i].xp
            s = s - w[i]
        end
    end
    return chosen, sum, note
end

-- Turn-in strip state from the live log and live XP (never SavedVariables).
function NAV.StripCompute(rows, here)
    rows = rows or readLiveQuestLog()
    local st = { items = {}, unknown = {}, best = {}, bestXP = 0, inBest = {} }
    local xp, xpMax, lvl = NAV.xpNow()
    local ready = {}
    for _, r in ipairs(rows) do
        if questReadyForTurnIn(r) then
            ready[r.questID] = r
        end
    end
    for qid in pairs(NAV.strip.checks) do
        if not ready[qid] then
            NAV.strip.checks[qid] = nil
            NAV.strip.how[qid] = nil
        end
    end
    if not xp then
        st.status = xpMax
        NAV.stripState = st
        return st
    end
    st.xp, st.xpMax, st.level = xp, xpMax, lvl
    st.need = xpMax - xp
    st.target = st.need
    if NAV.on("navTwoLevels") then
        local a, b = NAV.CLASSIC_XP[lvl], NAV.CLASSIC_XP[lvl + 1]
        if a and b then
            st.nextCap = math.floor(xpMax * b / a + 0.5)
            st.target = st.need + st.nextCap
        end
    end
    local ctx = { budget = 0 }
    for _, r in ipairs(rows) do
        if ready[r.questID] then
            local qxp, src = NAV.questXP(r.questID, r, lvl)
            local item = { qid = r.questID, title = r.title, xp = qxp, source = src, travel = 0 }
            if here then
                local stop = NAV.turnInStop(r.questID, r.title)
                item.travel = stop and NAV.minutes(here, stop, ctx) or 0
            end
            if qxp then
                st.items[#st.items + 1] = item
            else
                st.unknown[#st.unknown + 1] = item
            end
        end
    end
    -- A ready quest with no turn-in location stays listed, and is not starred.
    local located = {}
    for _, it in ipairs(st.items) do
        local stop = NAV.turnInStop(it.qid, it.title)
        if stop and stop.map and stop.x and stop.y then
            located[#located + 1] = it
        end
    end
    st.best, st.bestXP, st.note = NAV.bestSet(located, st.target)
    for _, it in ipairs(st.best) do
        st.inBest[it.qid] = true
    end
    local auto = NAV.on("navAutoPick")
    for _, it in ipairs(st.items) do
        if not NAV.strip.manual or NAV.strip.checks[it.qid] == nil then
            if auto then
                NAV.strip.checks[it.qid] = st.inBest[it.qid] or false
            else
                NAV.strip.checks[it.qid] = true
            end
            NAV.strip.how[it.qid] = "auto"
        end
    end
    NAV.stripState = st
    NAV.StripResum()
    return st
end

-- A check click only re-sums (no solver run).
function NAV.StripResum()
    local st = NAV.stripState
    if not st or not st.items then
        return
    end
    local sum, n = 0, 0
    for _, it in ipairs(st.items) do
        if NAV.strip.checks[it.qid] then
            sum = sum + it.xp
            n = n + 1
        end
    end
    st.checkedXP, st.checkedN = sum, n
end

function NAV.levelText(st)
    st = st or NAV.stripState
    if not st then
        return nil
    end
    if st.status == "max" then
        return "Max level: no XP to go"
    elseif st.status then
        return nil
    end
    local target = st.target or st.need
    local sum = st.checkedXP or 0
    local what = st.nextCap and "two levels" or "level"
    if sum >= target then
        return string.format("|cff1eff00LEVEL-READY|r (%s): %s to spare", what, NAV.comma(sum - target))
    end
    return string.format("|cffff6060%s short|r of the next %s", NAV.comma(target - sum), what)
end

-- Ready turn-ins within the cluster radius become one stop (T-6).
function NAV.cluster(items)
    local out, turns = {}, {}
    for _, s in ipairs(items) do
        if s.kind2 == "turn" then
            turns[#turns + 1] = s
        else
            s.quests = { s.questID }
            out[#out + 1] = s
        end
    end
    local radius = NAV.clusterYards()
    local used = {}
    for i, a in ipairs(turns) do
        if not used[i] then
            used[i] = true
            local group = { a }
            local grew = true
            while grew do
                grew = false
                for j, b in ipairs(turns) do
                    if not used[j] then
                        for _, g in ipairs(group) do
                            local d = NAV.yards(g, b)
                            local same = g.map == b.map and math.abs(g.x - b.x) < 0.0005 and math.abs(g.y - b.y) < 0.0005
                            if same or (d and d <= radius) then
                                used[j] = true
                                group[#group + 1] = b
                                grew = true
                                break
                            end
                        end
                    end
                end
            end
            table.sort(group, function(p, q)
                return p.seq > q.seq
            end)
            local c = NAV.copy(group[1])
            c.quests = {}
            local names = {}
            for _, g in ipairs(group) do
                c.quests[#c.quests + 1] = g.questID
                names[#names + 1] = tostring(g.qtitle)
            end
            if #group > 1 then
                c.cluster = true
                c.title = "Turn in here: " .. table.concat(names, " + ")
            end
            out[#out + 1] = c
        end
    end
    return out
end

-- Anchor first (highest selection sequence), then nearest-neighbour from the
-- anchor, improved with 2-opt on an open path.
function NAV.order(stops)
    if #stops <= 1 then
        return stops
    end
    table.sort(stops, function(a, b)
        return a.seq > b.seq
    end)
    local ctx = { budget = 8 }
    local n = #stops
    local TT = QM.TravelTime
    if TT and TT.Prefetch then
        for i = 1, n do
            TT.Prefetch(stops[i], stops)
        end
    end
    local d = {}
    for i = 1, n do
        d[i] = {}
        for j = 1, n do
            d[i][j] = (i == j) and 0 or NAV.minutes(stops[i], stops[j], ctx)
        end
    end
    local path, left = { 1 }, {}
    for i = 2, n do
        left[i] = true
    end
    for _ = 2, n do
        local last, pick, pickD = path[#path], nil, nil
        for j in pairs(left) do
            if not pickD or d[last][j] < pickD or (d[last][j] == pickD and j < pick) then
                pick, pickD = j, d[last][j]
            end
        end
        path[#path + 1] = pick
        left[pick] = nil
    end
    local improved, passes = true, 0
    while improved and passes < 20 do
        improved, passes = false, passes + 1
        for i = 2, n - 1 do
            for k = i + 1, n do
                local a, b, c = path[i - 1], path[i], path[k]
                local e = path[k + 1]
                local before = d[a][b] + (e and d[c][e] or 0)
                local after = d[a][c] + (e and d[b][e] or 0)
                if after + 0.0001 < before then
                    local lo, hi = i, k
                    while lo < hi do
                        path[lo], path[hi] = path[hi], path[lo]
                        lo, hi = lo + 1, hi - 1
                    end
                    improved = true
                end
            end
        end
    end
    local out = {}
    for _, p in ipairs(path) do
        out[#out + 1] = stops[p]
    end
    return out
end

-- Rebuild the merged trip (D-1). Routes only when the stop list changed.
function NAV.Recalc(reason)
    NAV.queued = false
    local rows = readLiveQuestLog()
    local byID = {}
    for _, r in ipairs(rows) do
        byID[r.questID] = r
    end
    NAV.byID = byID
    local here = NAV.playerPos()
    NAV.noLoc = {}
    local items = {}
    for qid, e in pairs(NAV.sel) do
        local row = byID[qid]
        local stop, why, kind
        if row then
            e.wasInLog = true
            e.title = row.title or e.title
            if questReadyForTurnIn(row) then
                kind = "turn"
                stop, why = NAV.turnInStop(qid, row.title)
            else
                kind = "obj"
                stop, why = NAV.objectiveStop(row, here)
            end
        elseif e.wasInLog then
            NAV.sel[qid] = nil -- turned in or abandoned
        else
            kind = "pick"
            stop, why = NAV.pickupStop(qid, e.title)
        end
        if NAV.sel[qid] then
            if stop then
                stop.questID, stop.kind2, stop.seq = qid, kind, e.seq
                stop.qtitle = e.title or ("Quest " .. tostring(qid))
                items[#items + 1] = stop
            else
                NAV.noLoc[qid] = why or "no location"
            end
        end
    end
    local stops = NAV.order(NAV.cluster(items))
    NAV.posOf = {}
    NAV.anchorQid = nil
    for i, s in ipairs(stops) do
        for _, q in ipairs(s.quests or {}) do
            NAV.posOf[q] = i
        end
    end
    if stops[1] then
        NAV.anchorQid = stops[1].questID
    end
    local st = NAV.StripCompute(rows, here)
    local need = st and st.target
    local cum, levelAt = 0, nil
    if need then
        for i, s in ipairs(stops) do
            if s.kind2 == "turn" then
                for _, q in ipairs(s.quests or {}) do
                    cum = cum + (NAV.questXP(q, byID[q], st.level) or 0)
                end
                if not levelAt and cum >= need then
                    levelAt = i
                end
            end
        end
    end
    NAV.trip = { stops = stops, levelAt = levelAt, tripXP = cum }
    local parts = {}
    for _, s in ipairs(stops) do
        parts[#parts + 1] = string.format("%s@%s:%.3f,%.3f", table.concat(s.quests or {}, "+"), tostring(s.map), s.x or 0, s.y or 0)
    end
    local sig = table.concat(parts, ">")
    if NAV.guideMeHoldRoute then
        -- Guide me rebuilds the trip here and starts the route itself, so the
        -- guide is replaced once and Next step is printed once.
    elseif NAV.owner == "player" and not (reason == "select" or reason == "reroute" or reason == "accept") then
        -- An explicit player route stays until the player clears it or arrives.
    elseif #stops > 0 and (sig ~= NAV.routedSig or reason == "reroute") then
        NAV.sendRoute(stops, sig, reason)
    elseif #stops == 0 then
        if NAV.routedSig and NAV.G and NAV.G.Stop then
            NAV.G.Stop()
        end
        NAV.routedSig = nil
    end
    if stops[1] and stops[1].kind2 == "turn" then
        NAV.ArrivalWatch()
    else
        NAV.arrGen = NAV.arrGen + 1
        NAV.arrived = nil
    end
    NAV.UpdateReadout()
    if Questmeister.RefreshQuestLog then
        Questmeister.RefreshQuestLog()
    end
end

function NAV.sendRoute(stops, sig, reason)
    local userAsked = (reason == "select" or reason == "reroute" or reason == "accept")
    local pts = {}
    for _, s in ipairs(stops) do
        local verb = s.verb
        if not verb and s.kind2 == "pick" then
            verb = "pickup"
        elseif not verb and s.kind2 == "turn" then
            verb = "turnin"
        end
        pts[#pts + 1] = {
            map = s.map, x = s.x, y = s.y, title = s.title,
            kind = s.kind2 or s.kind or "quest",
            quest = s.questID, verb = verb,
        }
    end
    local prevFrom = NAV.routeFrom
    NAV.routeFrom = "auto"
    local tok, accepted, why = pcall(Questmeister.RouteTo, pts)
    NAV.routeFrom = prevFrom
    if not tok then
        accepted, why = false, tostring(accepted)
    end
    if NAV.RouteCommit then
        NAV.RouteCommit("auto", accepted == true)
    end
    if accepted and (reason == "select" or reason == "reroute" or reason == "accept") and NAV.TripTookRoute then
        NAV.TripTookRoute()
    elseif accepted then
        NAV.PushTwinmapRoute()
    end
    if accepted then
        local firstChanged = NAV.routedFirst ~= stops[1].title
        NAV.routedSig = sig
        NAV.routedFirst = stops[1].title
        if firstChanged or userAsked then
            NAV.P(string.format("trip: %d stop%s, first %s (%s)", #stops, #stops == 1 and "" or "s",
                tostring(stops[1].title), tostring(stops[1].source or "verified")))
        end
    elseif userAsked or NAV.lastFailSig ~= sig then
        NAV.lastFailSig = sig
        NAV.P(tostring(why or "native guide could not route the trip."))
    end
end

-- R-1: debounced 0.3 s, same pattern as the quest log.
function NAV.Queue(reason)
    NAV.queuedReason = NAV.queuedReason or reason
    if NAV.queued then
        return
    end
    NAV.queued = true
    if C_Timer and C_Timer.After then
        C_Timer.After(0.3, function()
            local r = NAV.queuedReason
            NAV.queuedReason = nil
            local ok, err = pcall(NAV.Recalc, r)
            if not ok then
                NAV.queued = false
                log("trip recalc error: " .. tostring(err))
            end
        end)
    else
        NAV.Recalc(reason)
    end
end

-- T-10: poll the log; starts or resets on QUEST_ACCEPTED, not on turn-in.
function NAV.logSig()
    local parts = {}
    for _, r in ipairs(readLiveQuestLog()) do
        local f = 0
        for _, o in ipairs(r.objectives or {}) do
            if o.finished then
                f = f + 1
            end
        end
        parts[#parts + 1] = tostring(r.questID) .. (r.isComplete and "c" or "") .. ":" .. tostring(f)
    end
    table.sort(parts)
    return table.concat(parts, ",")
end

function NAV.StartPoll(reset)
    if not (C_Timer and C_Timer.After) then
        return
    end
    if NAV.pollRunning and not reset then
        return
    end
    NAV.pollGen = NAV.pollGen + 1
    local gen = NAV.pollGen
    NAV.pollRunning = true
    NAV.lastPollSig = NAV.logSig()
    local function tick()
        if gen ~= NAV.pollGen then
            return
        end
        if next(NAV.sel) == nil then
            NAV.pollRunning = false
            return
        end
        local s = NAV.logSig()
        if s ~= NAV.lastPollSig then
            NAV.lastPollSig = s
            NAV.Queue("poll")
        end
        C_Timer.After(NAV.pollSeconds(), tick)
    end
    C_Timer.After(NAV.pollSeconds(), tick)
end

-- Arrival at a turn-in stop: a light 2-second check, only while the first stop
-- is a turn-in (no OnUpdate).
function NAV.ArrivalWatch()
    if not (C_Timer and C_Timer.After) then
        return
    end
    NAV.arrGen = NAV.arrGen + 1
    local gen = NAV.arrGen
    local function tick()
        if gen ~= NAV.arrGen then
            return
        end
        local s = NAV.trip.stops[1]
        if not (s and s.kind2 == "turn") then
            NAV.setArrived(nil)
            return
        end
        local here = NAV.playerPos()
        local d = here and NAV.yards(here, s)
        NAV.setArrived((d and d <= NAV.clusterYards() + 20) and s or nil)
        C_Timer.After(2, tick)
    end
    tick()
end

function NAV.setArrived(s)
    local was = NAV.arrived
    NAV.arrived = s
    if (was and was.title) ~= (s and s.title) then
        NAV.UpdateReadout()
    end
end

-- Q-1: a new quest routes to its first objective, or joins an active trip.
-- Open question default: APPEND (joins the chain; the anchor stays first).
-- Options "New quest goes first" (navNewPickupFirst) makes it the anchor instead.
function NAV.OnAccepted(qid)
    if not qid or not NAV.on("navAutoAfterAccept") then
        return
    end
    if NAV.sel[qid] then
        return -- a selected pickup; it becomes its objective stop in place
    end
    local hasTrip = next(NAV.sel) ~= nil
    NAV.seq = NAV.seq + 1
    if hasTrip and not NAV.on("navNewPickupFirst") then
        local low = NAV.seq
        for _, e in pairs(NAV.sel) do
            if e.seq < low then
                low = e.seq
            end
        end
        NAV.sel[qid] = { seq = low - 1, auto = true }
    else
        NAV.sel[qid] = { seq = NAV.seq, auto = true }
    end
    NAV.readoutHidden = false
end

-- Row click on the quest log panel (SEL-1..5). Left: add (becomes the anchor);
-- left on a chained quest: make it the anchor; left on the anchor: remove.
-- Right-click removes. Returns true when handled.
function NAV.OnRowClick(btn, mouseButton)
    if not NAV.on("navMergedTrip") then
        return false
    end
    local row = btn and btn.questRow
    local qid = type(row) == "table" and asNumber(row.questID)
    if not qid then
        return true
    end
    local e = NAV.sel[qid]
    if mouseButton == "RightButton" then
        NAV.sel[qid] = nil
    elseif not e then
        NAV.seq = NAV.seq + 1
        NAV.sel[qid] = { seq = NAV.seq, title = row.title, pickup = row.available and true or nil }
    elseif NAV.anchorQid == qid then
        NAV.sel[qid] = nil
    else
        NAV.seq = NAV.seq + 1
        e.seq = NAV.seq
    end
    setQuestLogSelectedID(NAV.sel[qid] and qid or nil)
    NAV.readoutHidden = false
    if next(NAV.sel) ~= nil then
        NAV.StartPoll(false)
    end
    NAV.Recalc("select")
    return true
end



function NAV.Clear(quiet)
    NAV.sel = {}
    NAV.routedSig, NAV.routedFirst = nil, nil
    NAV.Recalc("clear")
    if not quiet then
        NAV.P("trip cleared.")
    end
end

-- T-5: chain the strip's best set. The current anchor stays first if there is
-- one; otherwise the nearest best-set turn-in goes first.
function NAV.RouteBestSet()
    local st = NAV.StripCompute(nil, NAV.playerPos())
    if not st or not st.best or #st.best == 0 then
        NAV.P("no best set to route (nothing ready to turn in with known XP).")
        return
    end
    local list = {}
    for _, it in ipairs(st.best) do
        list[#list + 1] = it
    end
    table.sort(list, function(a, b)
        return (a.travel or 0) > (b.travel or 0)
    end)
    local low
    if NAV.anchorQid and NAV.sel[NAV.anchorQid] then
        low = NAV.sel[NAV.anchorQid].seq - #list - 1
    end
    for k, it in ipairs(list) do
        if not NAV.sel[it.qid] then
            local seq
            if low then
                seq = low + k
            else
                NAV.seq = NAV.seq + 1
                seq = NAV.seq
            end
            NAV.sel[it.qid] = { seq = seq, title = it.title }
        end
    end
    NAV.readoutHidden = false
    NAV.StartPoll(false)
    NAV.Recalc("select")
end

-- SEL-6: star + [1] for the anchor, [n] for the chain (glyph, not color alone).
function NAV.Mark(qid)
    if not qid or not NAV.posOf then
        return ""
    end
    local pos = NAV.posOf[qid]
    if pos == 1 then
        return NAV.STAR .. "|cffffd100[1]|r "
    elseif pos then
        return "|cffffd100[" .. tostring(pos) .. "]|r "
    elseif NAV.sel[qid] and NAV.noLoc[qid] then
        return "|cffff6060[no location]|r "
    end
    return ""
end

function NAV.questTitle(qid)
    local r = NAV.byID and NAV.byID[qid]
    local e = NAV.sel[qid]
    return tostring((r and r.title) or (e and e.title) or ("Quest " .. tostring(qid)))
end

-- Route readout (T-11): visible while navigating with the main screen closed.
function NAV.ensureReadout()
    if NAV.readout then
        return NAV.readout
    end
    local f = CreateFrame("Frame", "QuestmeisterTripFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if QM.scaleFrame then
        QM.scaleFrame(f)
    end
    f:SetWidth(330)
    f:SetHeight(60)
    f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -230, -210)
    f:SetFrameStrata("MEDIUM")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not NAV.inCombat() then
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
    end)
    pcall(function()
        f:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 14,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0, 0, 0, 0.8)
        f:SetBackdropBorderColor(0.90, 0.76, 0.36, 1)
    end)
    f.head = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.head:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -9)
    f.head:SetPoint("RIGHT", f, "RIGHT", -84, 0)
    f.head:SetJustifyH("LEFT")
    f.lines = {}
    for i = 1, 10 do
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        fs:SetWidth(310)
        if fs.SetWordWrap then
            fs:SetWordWrap(false)
        end
        f.lines[i] = fs
    end
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetWidth(24)
    close:SetHeight(24)
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    close:SetScript("OnClick", function()
        NAV.readoutHidden = true
        f:Hide()
        NAV.showTarget(nil)
    end)
    local clear = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    clear:SetWidth(54)
    clear:SetHeight(18)
    clear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -24, -4)
    clear:SetText("Clear")
    clear:SetScript("OnClick", function()
        NAV.Clear()
    end)
    f:Hide()
    NAV.readout = f
    return f
end

-- T-7/T-9: one-press help for the next finisher. A secure button the player
-- clicks targets the NPC by name (macro). Set up and shown only out of combat.
function NAV.showTarget(name)
    if NAV.inCombat() then
        return
    end
    if not name then
        if NAV.targetBtn then
            NAV.targetBtn:Hide()
        end
        return
    end
    local b = NAV.targetBtn
    if not b then
        local ok, made = pcall(CreateFrame, "Button", "QuestmeisterTargetFinisher", UIParent, "SecureActionButtonTemplate,UIPanelButtonTemplate")
        if not ok or not made then
            return
        end
        b = made
        b:SetWidth(240)
        b:SetHeight(22)
        b:RegisterForClicks("AnyUp", "AnyDown")
        b:SetAttribute("type", "macro")
        NAV.targetBtn = b
    end
    b:ClearAllPoints()
    b:SetPoint("TOP", NAV.readout, "BOTTOM", 0, -2)
    b:SetAttribute("macrotext", "/targetexact " .. name)
    b:SetText("Target " .. name)
    b:Show()
end

function NAV.interactHint()
    local key = type(GetBindingKey) == "function" and pcallVal(GetBindingKey, "INTERACTTARGET")
    if type(key) == "string" and key ~= "" then
        return "then press " .. key .. " (Interact with Target)"
    end
    return "then right-click them"
end

function NAV.UpdateReadout()
    local stops = NAV.trip.stops or {}
    local hasNoLoc = next(NAV.noLoc) ~= nil
    local barUp = NAV.Bar and NAV.Bar.frame and NAV.Bar.frame.IsShown and NAV.Bar.frame:IsShown()
    local starOn = NAV.on and NAV.on("lodestar")
    local guiding = NAV.G and NAV.G.st
    -- Lodestar (or the optional route bar) already shows the next step. Keep
    -- this older trip board hidden unless /questmeister trip show was used.
    if (not NAV.on("navReadout") or NAV.readoutHidden or (#stops == 0 and not hasNoLoc)
            or ((barUp or starOn or guiding) and not NAV.readoutForced)) then
        if NAV.readout then
            NAV.readout:Hide()
        end
        NAV.showTarget(nil)
        return
    end
    local f = NAV.ensureReadout()
    local lines = {}
    local arrived = NAV.arrived and stops[1] and NAV.arrived.title == stops[1].title
    local targetName
    if arrived then
        local s = stops[1]
        f.head:SetText(string.format("Turn in here: %d ready", #(s.quests or {})))
        for _, q in ipairs(s.quests or {}) do
            local who = NAV.finisher(q)
            local nm = who and who.name
            if nm and not targetName then
                targetName = nm
            end
            local xp = NAV.questXP(q, NAV.byID and NAV.byID[q], NAV.stripState and NAV.stripState.level)
            lines[#lines + 1] = string.format("|cffffd100[Turn in]|r %s%s%s", ZF.truncate(NAV.questTitle(q), 34),
                nm and (" - " .. nm) or "", xp and ("  +" .. NAV.comma(xp) .. " XP") or "  ? XP")
        end
        if targetName then
            lines[#lines + 1] = "Next: " .. targetName .. ", " .. NAV.interactHint() .. "."
        end
        if NAV.on("navAutoComplete") then
            lines[#lines + 1] = "|cff88ccffAuto turn-in on: talk to them and Questmeister finishes (hold Shift to skip).|r"
        end
    else
        f.head:SetText(string.format("Trip: %d stop%s", #stops, #stops == 1 and "" or "s"))
        for i, s in ipairs(stops) do
            if i > 6 then
                lines[#lines + 1] = string.format("... %d more", #stops - 6)
                break
            end
            local tag
            if s.kind2 == "turn" then
                tag = "|cffffd100[Turn in]|r "
            elseif s.kind2 == "pick" then
                tag = "|cff1eff00[Pick up]|r "
            else
                tag = "|cff88ccff[Objective]|r "
            end
            local label
            if s.cluster then
                label = string.format("%d turn-ins together", #s.quests)
            else
                label = NAV.questTitle(s.questID)
                if s.objText and s.objText ~= "" then
                    label = label .. ": " .. tostring(s.objText)
                end
            end
            local mark = (i == 1) and (NAV.STAR .. "1 ") or (tostring(i) .. " ")
            local lvl = (NAV.trip.levelAt == i) and "  |cff1eff00<- level up|r" or ""
            lines[#lines + 1] = mark .. tag .. ZF.truncate(label, 42) .. lvl
        end
    end
    local lt = NAV.levelText()
    if lt then
        local at = NAV.trip.levelAt and ("  Level up at stop " .. tostring(NAV.trip.levelAt) .. ".") or ""
        lines[#lines + 1] = lt .. at
    end
    if hasNoLoc then
        local names = {}
        for q in pairs(NAV.noLoc) do
            names[#names + 1] = ZF.truncate(NAV.questTitle(q), 24)
        end
        table.sort(names)
        lines[#lines + 1] = "|cffff6060No location (skipped):|r " .. table.concat(names, ", ")
    end
    local y = -28
    for i, fs in ipairs(f.lines) do
        fs:ClearAllPoints()
        if lines[i] then
            fs:SetPoint("TOPLEFT", f, "TOPLEFT", 10, y)
            fs:SetText(lines[i])
            fs:Show()
            y = y - 14
        else
            fs:Hide()
        end
    end
    f:SetHeight(-y + 10)
    f:Show()
    NAV.showTarget(arrived and targetName or nil)
end

function NAV.PrintTrip()
    local stops = NAV.trip.stops or {}
    if #stops == 0 and next(NAV.noLoc) == nil then
        NAV.P("no trip. Click quests on /questmeister quests to build one (right-click removes).")
        return
    end
    NAV.P(string.format("trip, %d stop%s:", #stops, #stops == 1 and "" or "s"))
    for i, s in ipairs(stops) do
        print(string.format("  %s%d %s [%s] map %s %.1f, %.1f (%s)%s", i == 1 and "* " or "", i, tostring(s.title), tostring(s.kind2),
            tostring(s.map), (s.x or 0) * 100, (s.y or 0) * 100, tostring(s.source or "verified"),
            NAV.trip.levelAt == i and "  <- level up" or ""))
    end
    for q, why in pairs(NAV.noLoc) do
        print(string.format("  no location: %s (%s): %s", NAV.questTitle(q), tostring(q), tostring(why)))
    end
    local lt = NAV.levelText()
    if lt then
        print("  " .. lt)
    end
end

function NAV.PrintStrip()
    local st = NAV.StripCompute(nil, NAV.playerPos())
    if st.status == "max" then
        NAV.P("max level: no XP strip.")
        return
    elseif st.status then
        NAV.P("XP is not readable right now.")
        return
    end
    NAV.P(string.format("XP %s / %s, need %s%s. Checked +%s. %s", NAV.comma(st.xp), NAV.comma(st.xpMax), NAV.comma(st.need),
        st.nextCap and (" (+" .. NAV.comma(st.nextCap) .. " next level, estimated)") or "", NAV.comma(st.checkedXP or 0), tostring(NAV.levelText(st) or "")))
    for _, it in ipairs(st.items) do
        print(string.format("  %s %s (%d) +%s XP%s", NAV.strip.checks[it.qid] and "[x]" or "[ ]", tostring(it.title), it.qid,
            NAV.comma(it.xp), st.inBest[it.qid] and "  best set" or ""))
    end
    for _, it in ipairs(st.unknown) do
        print(string.format("  [?] %s (%d) XP unknown, not counted", tostring(it.title), it.qid))
    end
end

-- T-8: auto turn-in, only after the player opened the NPC dialog. Hold Shift
-- to skip. A reward choice pauses.
function NAV.autoOk()
    return NAV.on("navAutoComplete") and not (IsShiftKeyDown and IsShiftKeyDown())
end

function NAV.readyTitle(title)
    if type(title) ~= "string" then
        return false
    end
    for _, r in ipairs(readLiveQuestLog()) do
        if r.title == title and questReadyForTurnIn(r) then
            return true
        end
    end
    return false
end

function NAV.onGossip()
    if not NAV.autoOk() then
        return
    end
    if C_GossipInfo and type(C_GossipInfo.GetActiveQuests) == "function" then
        local list = pcallVal(C_GossipInfo.GetActiveQuests)
        if type(list) == "table" then
            for _, q in ipairs(list) do
                if type(q) == "table" and public(q.isComplete) and public(q.questID) and type(C_GossipInfo.SelectActiveQuest) == "function" then
                    pcall(C_GossipInfo.SelectActiveQuest, q.questID)
                    return
                end
            end
            return
        end
    end
    if type(GetGossipActiveQuests) == "function" and type(SelectGossipActiveQuest) == "function" then
        local t = { pcallVal(GetGossipActiveQuests) }
        if #t > 0 and #t % 6 == 0 then
            for n = 1, #t / 6 do
                if t[(n - 1) * 6 + 4] then
                    pcall(SelectGossipActiveQuest, n)
                    return
                end
            end
        end
    end
end

function NAV.onGreeting()
    if not NAV.autoOk() then
        return
    end
    if type(GetNumActiveQuests) ~= "function" or type(SelectActiveQuest) ~= "function" then
        return
    end
    local n = pcallVal(GetNumActiveQuests) or 0
    for i = 1, n do
        local title, isComplete = pcallVal(GetActiveTitle, i)
        if isComplete or (isComplete == nil and NAV.readyTitle(title)) then
            pcall(SelectActiveQuest, i)
            return
        end
    end
end

function NAV.onProgress()
    if not NAV.autoOk() then
        return
    end
    if type(IsQuestCompletable) == "function" and pcallVal(IsQuestCompletable) and type(CompleteQuest) == "function" then
        pcall(CompleteQuest)
    end
end

function NAV.onComplete()
    if not NAV.autoOk() then
        return
    end
    local n = (type(GetNumQuestChoices) == "function" and pcallVal(GetNumQuestChoices)) or 0
    if n > 1 then
        NAV.P("pick your reward: auto turn-in paused for the reward choice.")
        return
    end
    if type(GetQuestReward) == "function" then
        pcall(GetQuestReward, n)
    end
end

-- Strip and check controls on the quest log panel (assessment items 4/6).
-- One check control: auto-picked = red check + thin red outline; your own
-- choice = gold check + thick gold outline (glyph + outline, not color alone).
function NAV.ensureStripUI(f)
    if f.qmStrip then
        return f.qmStrip
    end
    local s = { lines = {} }
    for i = 1, 3 do
        local fs = f:CreateFontString(nil, "OVERLAY", i == 1 and "GameFontNormal" or "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        fs:SetWidth(596)
        if fs.SetWordWrap then
            fs:SetWordWrap(false)
        end
        s.lines[i] = fs
    end
    local function mk(label, w, fn)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetWidth(w)
        b:SetHeight(20)
        b:SetText(label)
        b:SetScript("OnClick", fn)
        return b
    end
    s.best = mk("Best set", 90, function()
        NAV.strip.manual = false
        NAV.strip.checks, NAV.strip.how = {}, {}
        if not NAV.on("navAutoPick") then
            -- With Auto-pick off, Best set fills the checks once.
            local st = NAV.StripCompute(nil, NAV.playerPos())
            for _, it in ipairs(st.items or {}) do
                NAV.strip.checks[it.qid] = st.inBest[it.qid] or false
                NAV.strip.how[it.qid] = "auto"
            end
            NAV.strip.manual = true
            NAV.StripResum()
        end
        Questmeister.RefreshQuestLog()
        NAV.UpdateReadout()
    end)
    s.route = mk("Route best set", 120, function()
        NAV.RouteBestSet()
    end)
    s.clear = mk("Clear trip", 90, function()
        NAV.Clear()
    end)
    f.qmStrip = s
    return s
end

function NAV.paintCheck(c, qid)
    local on = NAV.strip.checks[qid] and true or false
    local manual = NAV.strip.how[qid] == "manual"
    c:SetChecked(on)
    local tex = c.GetCheckedTexture and c:GetCheckedTexture()
    if tex then
        if manual then
            tex:SetVertexColor(1, 0.82, 0)
        else
            -- Best-set checks stay green so they are not read as a Guide me pick.
            tex:SetVertexColor(0.35, 0.85, 0.45)
        end
    end
    local o = c.qmOutline
    if o then
        local pad = manual and 3 or 1
        o:ClearAllPoints()
        o:SetPoint("TOPLEFT", c, "TOPLEFT", 3 - pad, -3 + pad)
        o:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -3 + pad, 3 - pad)
        if manual then
            pcall(o.SetColorTexture, o, 1, 0.82, 0, 0.9)
        else
            pcall(o.SetColorTexture, o, 0.35, 0.85, 0.45, on and 0.6 or 0.25)
        end
    end
end

function NAV.checkFor(btn, f)
    local c = btn.qmCheck
    if c then
        return c
    end
    c = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    c:SetWidth(22)
    c:SetHeight(22)
    c.qmOutline = c:CreateTexture(nil, "BACKGROUND")
    c:SetScript("OnClick", function(self)
        local qid = self.qmQid
        if not qid then
            return
        end
        NAV.strip.checks[qid] = self:GetChecked() and true or false
        NAV.strip.how[qid] = "manual"
        NAV.strip.manual = true
        NAV.StripResum()
        NAV.paintCheck(self, qid)
        NAV.paintStripText(f)
        if f.tlFigures then
            pcall(f.tlFigures)
        end
        NAV.UpdateReadout()
    end)
    c:SetScript("OnEnter", function(self)
        if GameTooltip and self.qmQid then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            local how = NAV.strip.how[self.qmQid] == "manual" and "You chose this." or "Auto-picked (best set)."
            local item
            for _, it in ipairs(NAV.stripState and NAV.stripState.items or {}) do
                if it.qid == self.qmQid then
                    item = it
                end
            end
            GameTooltip:SetText("Counts toward the level strip. " .. how ..
                (item and ("\n+" .. NAV.comma(item.xp) .. " XP (" .. tostring(item.source) .. ")") or "\nXP unknown: not counted.") ..
                "\nChecks do not change the route. Chain follow-ups not in your log are not counted.", 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    c:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    btn.qmCheck = c
    return c
end

function NAV.paintStripText(f)
    local s = f.qmStrip
    if not s then
        return
    end
    local st = NAV.stripState or {}
    local l1, l2
    if st.status == "max" then
        l1, l2 = "|cffffd100Turn-in XP|r  max level", ""
    elseif st.status or not st.xp then
        l1, l2 = "|cffffd100Turn-in XP|r  XP not readable right now", ""
    else
        l1 = string.format("|cffffd100Turn-in XP|r  %s / %s  need %s%s  checked +%s  %s", NAV.comma(st.xp), NAV.comma(st.xpMax), NAV.comma(st.need),
            st.nextCap and (" (+" .. NAV.comma(st.nextCap) .. " est.)") or "", NAV.comma(st.checkedXP or 0), tostring(NAV.levelText(st) or ""))
        if #st.items == 0 then
            l2 = "Nothing ready to turn in with known XP."
        else
            local total = 0
            for _, it in ipairs(st.items) do
                total = total + it.xp
            end
            if total < (st.target or 0) then
                l2 = string.format("Best set: all %d ready quests +%s, still %s short", #st.items, NAV.comma(total), NAV.comma((st.target or 0) - total))
            else
                l2 = string.format("Best set (%d quest%s) +%s  Fewest quests to level: %s", #st.best, #st.best == 1 and "" or "s", NAV.comma(st.bestXP),
                    (#st.best == #st.items) and ("all " .. #st.items .. " needed here") or (#st.best .. " of " .. #st.items))
            end
            if st.note then
                l2 = l2 .. " (" .. st.note .. ")"
            end
        end
        if #st.unknown > 0 then
            local names = {}
            for _, it in ipairs(st.unknown) do
                names[#names + 1] = ZF.truncate(tostring(it.title), 22)
            end
            l2 = l2 .. "; XP not counted: " .. table.concat(names, ", ")
        end
    end
    local l3
    local stops = NAV.trip.stops or {}
    if #stops > 0 then
        l3 = string.format("Trip: %d stop%s, first %s.%s", #stops, #stops == 1 and "" or "s", ZF.truncate(tostring(stops[1].title), 48),
            NAV.trip.levelAt and (" Level up at stop " .. NAV.trip.levelAt .. ".") or "")
    else
        l3 = "Trip: none. Click quests to add (last click goes first); click the first stop again or right-click to remove."
        if NAV.suggest then
            l3 = l3 .. " Nearest: " .. ZF.truncate(NAV.suggest, 30) .. "."
        end
    end
    s.lines[1]:SetText(l1)
    s.lines[2]:SetText(l2)
    s.lines[3]:SetText(l3)
end

-- SEL-2: with nothing selected, suggest the nearest quest target (cached 10 s).
function NAV.Suggest(here)
    local now = (GetTime and GetTime()) or 0
    if NAV.suggestAt and now - NAV.suggestAt < 10 then
        return NAV.suggest
    end
    NAV.suggestAt = now
    NAV.suggest = nil
    if not here then
        return nil
    end
    local best, bestM, bestAtt
    local ctx = { budget = 0 }
    for _, r in ipairs(readLiveQuestLog()) do
        local stop
        if questReadyForTurnIn(r) then
            stop = NAV.turnInStop(r.questID, r.title)
        else
            stop = NAV.objectiveStop(r, here)
        end
        if stop then
            local m = NAV.minutes(here, stop, ctx)
            local att = QM.Attune and QM.Attune.isStep(r.questID) or false
            if not bestM or m < bestM or (m == bestM and att and not bestAtt) then
                best, bestM, bestAtt = r.title, m, att
            end
        end
    end
    NAV.suggest = best
    return best
end

-- Called at the end of paintQuestLogFrame: checks on ready rows and the strip.
function NAV.AfterPaint(f, usedButtons)
    local here = NAV.playerPos()
    NAV.StripCompute(nil, here)
    if next(NAV.sel) == nil then
        NAV.Suggest(here)
    end
    local known = {}
    for _, it in ipairs(NAV.stripState and NAV.stripState.items or {}) do
        known[it.qid] = true
    end
    for i, btn in ipairs(questLogButtons) do
        local row = btn.questRow
        local qid
        local ready = false
        if i <= usedButtons and btn:IsShown() and type(row) == "table" then
            qid = asNumber(row.questID)
            if row.turnin then
                ready = true
            elseif not row.available and qid and questReadyForTurnIn(row) then
                ready = true
            end
        end
        if ready and known[qid] then
            local c = NAV.checkFor(btn, f)
            c.qmQid = qid
            c:ClearAllPoints()
            c:SetPoint("RIGHT", btn, "LEFT", 0, 0)
            NAV.paintCheck(c, qid)
            c:Show()
        elseif btn.qmCheck then
            btn.qmCheck:Hide()
            btn.qmCheck.qmQid = nil
        end
    end
    local s = NAV.ensureStripUI(f)
    local h = f:GetHeight()
    local y = -(h - 36) - 4
    for _, fs in ipairs(s.lines) do
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", f, "TOPLEFT", 22, y)
        fs:Show()
        y = y - 17
    end
    s.best:ClearAllPoints()
    s.best:SetPoint("TOPLEFT", f, "TOPLEFT", 22, y - 2)
    s.route:ClearAllPoints()
    s.route:SetPoint("LEFT", s.best, "RIGHT", 8, 0)
    s.clear:ClearAllPoints()
    s.clear:SetPoint("LEFT", s.route, "RIGHT", 8, 0)
    s.best:Show()
    s.route:Show()
    s.clear:Show()
    NAV.paintStripText(f)
    f:SetHeight(h + 84)
end

function NAV.SyncElite(on)
    if NAV.optElite then
        NAV.optElite:SetChecked(on and true or false)
    end
end

