-- Cached walking polylines for the world map and the minimap.
-- Each same-continent walk leg asks the private adapter for road and terrain
-- geometry. Completed legs stay in a quantized cache so a redraw does not
-- search again. While a search is pending, during combat, or when no walk
-- path exists, callers keep Questmeister's previous route geometry.
local _, QM = ...

local Walk = {
    QUANT = 8, -- yards; nearby redraws share one cache slot
    rev = 0,
}
QM.WalkPolyline = Walk

local cache = {}
local pending = {}
local listeners = {}
local notifyArmed = false
local retry = {}

local function number(v)
    return type(v) == "number" and v == v and math.abs(v) ~= math.huge and v or nil
end

local function inCombat()
    return InCombatLockdown and InCombatLockdown() and true or false
end

local function after(secs, fn)
    if C_Timer and C_Timer.After then
        C_Timer.After(secs or 0, fn)
    else
        fn()
    end
end

local function adapter()
    return QM.SPFAdapter
end

local function levelBucket()
    local level = 1
    if UnitLevel then
        local ok, value = pcall(UnitLevel, "player")
        if ok and number(value) then
            level = value
        end
    end
    if level < 20 then
        return 1
    end
    if level < 40 then
        return 2
    end
    return 3
end

local function quant(v)
    local q = Walk.QUANT
    if v >= 0 then
        return math.floor(v / q + 0.5)
    end
    return -math.floor(-v / q + 0.5)
end

local function worldOf(p)
    if type(p) ~= "table" then
        return nil
    end
    local wx, wy = number(p.wx), number(p.wy)
    local wi = number(p.wi or p.continent)
    if wx and wy and wi then
        return wi, wx, wy
    end
    local A = adapter()
    if A and A.WorldPoint then
        local w = A.WorldPoint(p)
        if w and number(w.map) and number(w.x) and number(w.y) then
            return w.map, w.x, w.y
        end
    end
    local continent = number(p.continent)
    local x, y = number(p.x), number(p.y)
    if continent and x and y and (p.world == true or x < 0 or x > 1 or y < 0 or y > 1) then
        return continent, x, y
    end
    local map = number(p.map) or number(p.uiMapId) or number(p.uiMap)
    if not (map and x and y) then
        return nil
    end
    if (map == 0 or map == 1 or map == 2991) and (x < 0 or x > 1 or y < 0 or y > 1) then
        return map, x, y
    end
    if x > 1 or y > 1 then
        x, y = x / 100, y / 100
    end
    if x < 0 or x > 1 or y < 0 or y > 1 then
        return nil
    end
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then
        return nil
    end
    local ok, inst, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
    if not ok or not inst or not pos then
        return nil
    end
    local px, py
    if type(pos.GetXY) == "function" then
        px, py = pos:GetXY()
    else
        px, py = pos.x, pos.y
    end
    px, py, inst = number(px), number(py), number(inst)
    if not (px and py and inst) then
        return nil
    end
    return inst, px, py
end

local function slot(store, create, bucket, c1, x1, y1, c2, x2, y2)
    local b = store[bucket]
    if not b then
        if not create then
            return nil
        end
        b = {}
        store[bucket] = b
    end
    local a = b[c1]
    if not a then
        if not create then
            return nil
        end
        a = {}
        b[c1] = a
    end
    local ax = a[x1]
    if not ax then
        if not create then
            return nil
        end
        ax = {}
        a[x1] = ax
    end
    local ay = ax[y1]
    if not ay then
        if not create then
            return nil
        end
        ay = {}
        ax[y1] = ay
    end
    local d = ay[c2]
    if not d then
        if not create then
            return nil
        end
        d = {}
        ay[c2] = d
    end
    local dx = d[x2]
    if not dx then
        if not create then
            return nil
        end
        dx = {}
        d[x2] = dx
    end
    if not create then
        return dx[y2], dx
    end
    return dx, y2
end

local function copyPoint(p, extra)
    local q = {
        map = p.map, x = p.x, y = p.y, wx = p.wx, wy = p.wy, wi = p.wi,
        z = p.z, title = p.title, label = p.label, stop = p.stop, verb = p.verb,
        arrive = p.arrive,
    }
    if extra then
        for k, v in pairs(extra) do
            q[k] = v
        end
    end
    return q
end

local function yardsOf(pts)
    local total = 0
    for i = 2, #pts do
        local a, b = pts[i - 1], pts[i]
        if type(a.wx) == "number" and type(b.wx) == "number" and a.wi == b.wi then
            local dx, dy = a.wx - b.wx, a.wy - b.wy
            total = total + math.sqrt(dx * dx + dy * dy)
        end
    end
    return total
end

local function fillWorld(p)
    local wi, wx, wy = worldOf(p)
    if wi and wx and wy then
        p.wx, p.wy, p.wi = wx, wy, wi
        p.continent = wi
    end
    return p
end

-- Normalize adapter geometry into Questmeister route points: uiMap fractions
-- plus world yards. Prefer the destination map when the walk stays on it.
local function normalize(points, dest)
    if type(points) ~= "table" or #points < 1 then
        return nil
    end
    local destMap = dest and number(dest.map)
    local A = adapter()
    local out = {}
    for i = 1, #points do
        local src = points[i]
        local p
        if A and A.ToMap then
            p = A.ToMap(src, destMap)
        end
        if not p then
            local wi, wx, wy = worldOf(src)
            p = {
                map = src.map, x = src.x, y = src.y,
                wx = wx or src.wx, wy = wy or src.wy, wi = wi or src.wi or src.continent,
                z = src.z,
            }
        end
        fillWorld(p)
        out[i] = p
    end
    if dest then
        local last = out[#out]
        last.map = dest.map or last.map
        last.x = dest.x or last.x
        last.y = dest.y or last.y
        last.title = dest.title or last.title
        last.label = dest.label or last.label
        last.verb = dest.verb or last.verb
        last.arrive = dest.arrive or last.arrive
        last.stop = dest.stop ~= false
        fillWorld(last)
        if dest.wx and dest.wy and dest.wi then
            last.wx, last.wy, last.wi = dest.wx, dest.wy, dest.wi
        end
    end
    return out
end

function Walk.ToMap(points, uiMapID)
    local A = adapter()
    if A and A.ToMapPoints then
        return A.ToMapPoints(points, uiMapID)
    end
    return nil
end

function Walk.ToWorld(points)
    if type(points) ~= "table" then
        return nil
    end
    local out = {}
    for i = 1, #points do
        local p = copyPoint(points[i])
        fillWorld(p)
        if not (p.wx and p.wy and p.wi) then
            return nil
        end
        out[i] = p
    end
    return out
end

local function refreshOverlays()
    notifyArmed = false
    if inCombat() then
        return
    end
    Walk.rev = Walk.rev + 1
    local nav = QM.NAV
    local G = nav and nav.G
    if G and G.st and G.syncRoute then
        pcall(G.syncRoute)
        if G.refresh then
            pcall(G.refresh)
        end
    elseif nav then
        if nav.PK and nav.PK.Draw then
            pcall(nav.PK.Draw)
        end
        if nav.MM and nav.MM.update then
            pcall(nav.MM.update)
        end
    end
    for i = 1, #listeners do
        pcall(listeners[i], Walk.rev)
    end
end

local function armNotify()
    if notifyArmed then
        return
    end
    notifyArmed = true
    after(0, refreshOverlays)
end

function Walk.OnReady(fn)
    if type(fn) == "function" then
        listeners[#listeners + 1] = fn
    end
end

local function storeHit(bucket, c1, x1, y1, c2, x2, y2, value)
    local dx, y2key = slot(cache, true, bucket, c1, x1, y1, c2, x2, y2)
    dx[y2key] = value
    local pdx, py = slot(pending, true, bucket, c1, x1, y1, c2, x2, y2)
    pdx[py] = nil
end

local function request(from, to, dest)
    local c1, x, y = worldOf(from)
    local c2, x2, y2 = worldOf(to)
    if not (c1 and c2) or c1 ~= c2 then
        return false, "invalid"
    end
    local qx1, qy1, qx2, qy2 = quant(x), quant(y), quant(x2), quant(y2)
    if qx1 == qx2 and qy1 == qy2 then
        return true, "same"
    end
    local bucket = levelBucket()
    if slot(cache, false, bucket, c1, qx1, qy1, c2, qx2, qy2) ~= nil then
        return true, "cached"
    end
    if slot(pending, false, bucket, c1, qx1, qy1, c2, qx2, qy2) then
        return true, "pending"
    end
    if inCombat() then
        local already = false
        for i = 1, #retry do
            local item = retry[i]
            local a1, ax, ay = worldOf(item.from)
            local a2, bx, by = worldOf(item.to)
            if a1 == c1 and a2 == c2 and quant(ax) == qx1 and quant(ay) == qy1
                and quant(bx) == qx2 and quant(by) == qy2 then
                already = true
                break
            end
        end
        if not already then
            retry[#retry + 1] = { from = from, to = to, dest = dest }
        end
        return false, "combat"
    end
    local A = adapter()
    if not (A and A.RequestPath) then
        return false, "nodata"
    end
    if A.Ready and not A.Ready() then
        return false, "nodata"
    end
    local pdx, py = slot(pending, true, bucket, c1, qx1, qy1, c2, qx2, qy2)
    pdx[py] = true
    local origin = { continent = c1, x = x, y = y }
    local goal = { continent = c2, x = x2, y = y2 }
    local okCall = pcall(A.RequestPath, origin, goal, {}, function(result, reason)
        if not result or type(result.points) ~= "table" or #result.points < 2 then
            -- Unreachable stays cached as false. Combat, missing data, or a
            -- failed search clear the pending slot so a later redraw can retry.
            if reason == "unreachable" or reason == "offmesh" or reason == "outside" then
                storeHit(bucket, c1, qx1, qy1, c2, qx2, qy2, false)
            else
                local clear, key = slot(pending, true, bucket, c1, qx1, qy1, c2, qx2, qy2)
                clear[key] = nil
            end
            return
        end
        local pts = normalize(result.points, dest or to)
        if not pts or #pts < 2 then
            storeHit(bucket, c1, qx1, qy1, c2, qx2, qy2, false)
            return
        end
        storeHit(bucket, c1, qx1, qy1, c2, qx2, qy2, {
            pts = pts,
            yards = type(result.yards) == "number" and result.yards or yardsOf(pts),
        })
        armNotify()
    end)
    if not okCall then
        local clear, key = slot(pending, true, bucket, c1, qx1, qy1, c2, qx2, qy2)
        clear[key] = nil
        return false, "error"
    end
    return true, "pending"
end

-- Cached walk points, or nil plus a reason while the previous geometry stays.
function Walk.Points(from, to)
    local c1, x, y = worldOf(from)
    local c2, x2, y2 = worldOf(to)
    if not (c1 and c2) or c1 ~= c2 then
        return nil, "invalid"
    end
    local qx1, qy1, qx2, qy2 = quant(x), quant(y), quant(x2), quant(y2)
    if qx1 == qx2 and qy1 == qy2 then
        local a, b = copyPoint(from), copyPoint(to)
        fillWorld(a)
        fillWorld(b)
        return { a, b }, "same"
    end
    local bucket = levelBucket()
    local hit = slot(cache, false, bucket, c1, qx1, qy1, c2, qx2, qy2)
    if hit ~= nil then
        if hit == false then
            return nil, "unreachable"
        end
        return hit.pts, "walk", hit.yards
    end
    if inCombat() then
        request(from, to, to)
        return nil, "combat"
    end
    local _, why = request(from, to, to)
    hit = slot(cache, false, bucket, c1, qx1, qy1, c2, qx2, qy2)
    if hit ~= nil then
        if hit == false then
            return nil, "unreachable"
        end
        return hit.pts, "walk", hit.yards
    end
    return nil, why or "pending"
end

local function stitch(first, second, via)
    if not (first and second and #first > 0 and #second > 0) then
        return nil
    end
    local pts = {}
    for i = 1, #first do
        local p = copyPoint(first[i])
        if i == #first then
            p.stop = nil
            if via then
                p.title = via.title or p.title
                p.label = via.label or via.title or p.label
                p.map = via.map or p.map
                p.x = via.x or p.x
                p.y = via.y or p.y
            end
        end
        pts[#pts + 1] = p
    end
    local last = pts[#pts]
    for i = 1, #second do
        local p = second[i]
        local dup = last and type(last.wx) == "number" and type(p.wx) == "number"
            and last.wi == p.wi
            and ((last.wx - p.wx) ^ 2 + (last.wy - p.wy) ^ 2) <= 4
        if not (dup and i == 1) then
            pts[#pts + 1] = copyPoint(p)
            last = pts[#pts]
        end
    end
    return pts
end

local function gerenzoVia(from, to, opts)
    local S = QM.Solver
    if S and S.gerenzoVia then
        local ok, via = pcall(S.gerenzoVia, from, to, opts)
        if ok then
            return via
        end
    end
    return nil
end

-- Walk geometry for one leg, inserting the Gerenzo trail start when that stop
-- still needs it. Returns nil while the previous geometry should stay.
function Walk.Leg(from, to, opts)
    opts = opts or {}
    if not (from and to) then
        return nil, "invalid"
    end
    if to.verb == "fly" then
        return nil, "flight"
    end
    local via = gerenzoVia(from, to, opts)
    if via then
        fillWorld(via)
        local a, whyA = Walk.Points(from, via)
        local b, whyB = Walk.Points(via, to)
        if a and b then
            local pts = stitch(a, b, via)
            if pts then
                pts[#pts].stop = true
                pts[#pts].title = to.title or pts[#pts].title
                pts[#pts].verb = to.verb or pts[#pts].verb
                pts[#pts].arrive = to.arrive or pts[#pts].arrive
                return pts, "walk", yardsOf(pts)
            end
        end
        return nil, whyA or whyB or "pending"
    end
    return Walk.Points(from, to)
end

function Walk.Chain(from, stops, opts)
    opts = opts or {}
    if type(stops) ~= "table" or #stops < 1 then
        return nil, "invalid"
    end
    local cursor = from
    local out = {}
    local total = 0
    for i = 1, #stops do
        local stop = stops[i]
        local pts, why, yards = Walk.Leg(cursor, stop, opts)
        if not pts then
            return nil, why or "pending"
        end
        local start = 1
        if #out > 0 then
            start = 2
        elseif pts[1] then
            out[1] = copyPoint(pts[1])
            start = 2
        end
        for k = start, #pts do
            out[#out + 1] = copyPoint(pts[k])
        end
        total = total + (yards or yardsOf(pts))
        cursor = stop
    end
    return out, "walk", total
end

local function walkLeg(leg)
    if not leg or leg.mode == "flight" then
        return false
    end
    local to = leg.to
    if to and to.verb == "fly" then
        return false
    end
    return true
end

-- Replace walk-leg geometry when a cached polyline is ready. A miss leaves the
-- previous points in place and starts a search.
function Walk.Apply(route, opts)
    opts = opts or {}
    if not (route and type(route.legs) == "table") then
        return false
    end
    local changed = false
    local cursor = route.from
    for i = 1, #route.legs do
        local leg = route.legs[i]
        if walkLeg(leg) and cursor and leg.to then
            fillWorld(cursor)
            fillWorld(leg.to)
            local pts, why, yards = Walk.Leg(cursor, leg.to, opts)
            if pts and #pts >= 2 then
                -- Keep the live start on the player or previous stop.
                pts[1].map = cursor.map or pts[1].map
                pts[1].x = cursor.x or pts[1].x
                pts[1].y = cursor.y or pts[1].y
                fillWorld(pts[1])
                local last = pts[#pts]
                last.map = leg.to.map or last.map
                last.x = leg.to.x or last.x
                last.y = leg.to.y or last.y
                last.title = leg.to.title or last.title
                last.verb = leg.to.verb or last.verb
                last.arrive = leg.to.arrive or last.arrive
                last.stop = true
                fillWorld(last)
                leg.pts = pts
                if type(yards) == "number" and yards > 0 then
                    leg.yards = yards
                    leg.secs = yards / 7
                end
                changed = true
            end
        end
        cursor = (leg and leg.to) or cursor
    end
    if changed then
        local totalY, totalS = 0, 0
        for i = 1, #route.legs do
            local leg = route.legs[i]
            totalY = totalY + (leg.yards or 0)
            totalS = totalS + (leg.secs or 0)
            leg.cum = totalY
        end
        route.yards = totalY
        route.secs = totalS
        route.walkRev = Walk.rev
    end
    return changed
end

function Walk.Reset()
    cache = {}
    pending = {}
    retry = {}
    notifyArmed = false
end

function Walk.Retry()
    if inCombat() then
        return
    end
    local batch = retry
    retry = {}
    for i = 1, #batch do
        request(batch[i].from, batch[i].to, batch[i].dest)
    end
    local nav = QM.NAV
    local G = nav and nav.G
    if G and G.st and G.syncRoute then
        pcall(G.syncRoute)
        if G.refresh then
            pcall(G.refresh)
        end
    end
end

if type(CreateFrame) == "function" then
    local frame = CreateFrame("Frame")
    if frame and frame.RegisterEvent then
        frame:RegisterEvent("PLAYER_REGEN_ENABLED")
        frame:SetScript("OnEvent", function(_, event)
            if event == "PLAYER_REGEN_ENABLED" then
                Walk.Retry()
            end
        end)
    end
end

return Walk
