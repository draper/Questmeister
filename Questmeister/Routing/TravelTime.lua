-- Cached walking and road travel times from the private routing adapter.
-- Callers keep their existing straight-line estimate until a real walk is ready.
-- WalkPolyline.lua draws the matching walk geometry on the world map and minimap.
local _, QM = ...

local Travel = {
    QUANT = 8, -- yards; nearby refreshes share one cache slot
    rev = 0,
}
QM.TravelTime = Travel

local cache = {}
local pending = {}
local queued = {}
local queuedN = 0
local flushArmed = false
local notifyArmed = false
local listeners = {}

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

local function walkSpeed()
    local engine = QuestmeisterSPF
    if engine and engine.PlanContext and engine.PlanContext.RunSpeed then
        local ok, speed = pcall(engine.PlanContext.RunSpeed)
        if ok and number(speed) and speed > 0 then
            return speed
        end
    end
    if GetUnitSpeed then
        local ok, _, speed = pcall(GetUnitSpeed, "player")
        if ok and number(speed) and speed > 0 then
            return speed
        end
    end
    return 7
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

local function speedBucket()
    return math.floor(walkSpeed() * 2 + 0.5)
end

local function bucketKey()
    return speedBucket() * 10 + levelBucket()
end

-- Accept optimizer places, navigation stops, Zone Feed map points, or world yards.
local function worldPoint(p)
    if type(p) ~= "table" then
        return nil
    end
    local world = p.world
    if type(world) == "table" then
        local wx, wy, inst = number(world.wx), number(world.wy), number(world.instance)
        if wx and wy and inst then
            return inst, wx, wy
        end
    end
    local wx, wy, wi = number(p.wx), number(p.wy), number(p.wi)
    if wx and wy and wi then
        return wi, wx, wy
    end
    local continent = number(p.continent)
    local x, y = number(p.x), number(p.y)
    if continent and x and y and (p.world == true or x < 0 or x > 1 or y < 0 or y > 1 or not (p.map or p.uiMapId or p.uiMap)) then
        return continent, x, y
    end
    local map = number(p.map) or number(p.uiMapId) or number(p.uiMap)
    if not (map and x and y) then
        return nil
    end
    if map == 0 or map == 1 or map == 2991 then
        if x < 0 or x > 1 or y < 0 or y > 1 then
            return map, x, y
        end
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
    px, py = number(px), number(py)
    inst = number(inst)
    if not (px and py and inst) then
        return nil
    end
    return inst, px, py
end

local function quant(v)
    local q = Travel.QUANT
    if v >= 0 then
        return math.floor(v / q + 0.5)
    end
    return -math.floor(-v / q + 0.5)
end

-- Nested numeric keys: a steady-state hit walks existing tables and allocates nothing.
local function slot(create, bucket, c1, x1, y1, c2, x2, y2)
    local b = cache[bucket]
    if not b then
        if not create then
            return nil
        end
        b = {}
        cache[bucket] = b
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

local function pendingSlot(create, bucket, c1, x1, y1, c2, x2, y2)
    local b = pending[bucket]
    if not b then
        if not create then
            return nil
        end
        b = {}
        pending[bucket] = b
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
        return dx[y2]
    end
    return dx, y2
end

local function store(bucket, c1, x1, y1, c2, x2, y2, seconds)
    local dx, y2key = slot(true, bucket, c1, x1, y1, c2, x2, y2)
    dx[y2key] = seconds
    local pdx, py = pendingSlot(true, bucket, c1, x1, y1, c2, x2, y2)
    pdx[py] = nil
end

local function bindWalkHook()
    local estimate = QM.Logic and QM.Logic.Estimate
    if not estimate or estimate.WalkMinutes == Travel.WalkMinutes then
        return
    end
    estimate.WalkMinutes = Travel.WalkMinutes
end

local function notify()
    notifyArmed = false
    Travel.rev = Travel.rev + 1
    bindWalkHook()
    local zf = QM.ZF
    if zf and zf.zoneFeedCache then
        zf.zoneFeedCache.signature = nil
        if zf.zoneFeedRefreshQuestLog then
            pcall(zf.zoneFeedRefreshQuestLog)
        end
    end
    local nav = QM.NAV
    if nav and nav.Queue and nav.trip and nav.trip.stops and #nav.trip.stops > 0 then
        pcall(nav.Queue, "travel")
    end
    local opt = QM.Logic and QM.Logic.Optimizer
    if opt and opt.Trigger then
        pcall(opt.Trigger, "travel")
    end
    for i = 1, #listeners do
        pcall(listeners[i], Travel.rev)
    end
end

local function armNotify()
    if notifyArmed then
        return
    end
    notifyArmed = true
    after(0, notify)
end

function Travel.OnReady(fn)
    if type(fn) == "function" then
        listeners[#listeners + 1] = fn
    end
end

function Travel.WalkMinutes(a, b)
    local seconds = Travel.Seconds(a, b)
    if type(seconds) == "number" then
        return seconds / 60, "walk"
    end
    return nil
end

-- Cached walk seconds, or nil while the straight-line fallback should be used.
-- A cache hit allocates nothing. Misses queue a batched walk-cost search.
function Travel.Seconds(from, to)
    bindWalkHook()
    local c1, x, y = worldPoint(from)
    local c2, x2, y2 = worldPoint(to)
    if not (c1 and c2) or c1 ~= c2 then
        return nil, "invalid"
    end
    local qx1, qy1, qx2, qy2 = quant(x), quant(y), quant(x2), quant(y2)
    if qx1 == qx2 and qy1 == qy2 then
        return 0, "walk"
    end
    local bucket = bucketKey()
    local hit = slot(false, bucket, c1, qx1, qy1, c2, qx2, qy2)
    if hit ~= nil then
        if hit == false then
            return nil, "unreachable"
        end
        return hit, "walk"
    end
    if inCombat() then
        return nil, "combat"
    end
    if not (C_EncodingUtil and C_EncodingUtil.DecodeBase64 and C_EncodingUtil.DecompressString) then
        return nil, "nodata"
    end
    if pendingSlot(false, bucket, c1, qx1, qy1, c2, qx2, qy2) then
        return nil, "pending"
    end
    Travel.Request(from, to)
    return nil, "pending"
end

function Travel.Minutes(from, to)
    local seconds, how = Travel.Seconds(from, to)
    if type(seconds) == "number" then
        return seconds / 60, how
    end
    return nil, how
end

local function adapterPoint(c, x, y)
    return { continent = c, x = x, y = y }
end

local function flush()
    flushArmed = false
    local batch = queued
    local n = queuedN
    queued, queuedN = {}, 0
    if n < 1 then
        return
    end
    if inCombat() then
        for i = 1, n do
            local item = batch[i]
            local pdx, py = pendingSlot(true, item.bucket, item.c1, item.x1, item.y1, item.c2, item.x2, item.y2)
            pdx[py] = nil
        end
        return
    end
    local adapter = QM.SPFAdapter
    if not (adapter and adapter.BatchWalkCosts) then
        for i = 1, n do
            local item = batch[i]
            local pdx, py = pendingSlot(true, item.bucket, item.c1, item.x1, item.y1, item.c2, item.x2, item.y2)
            pdx[py] = nil
        end
        return
    end
    local groups, order = {}, {}
    for i = 1, n do
        local item = batch[i]
        local key = item.bucket .. ":" .. item.c1 .. ":" .. item.x1 .. ":" .. item.y1
        local g = groups[key]
        if not g then
            g = { origin = adapterPoint(item.c1, item.ox, item.oy), items = {}, bucket = item.bucket }
            groups[key] = g
            order[#order + 1] = g
        end
        g.items[#g.items + 1] = item
    end
    local left = #order
    local speed = walkSpeed()
    local function doneOne()
        left = left - 1
        if left <= 0 then
            armNotify()
        end
    end
    for _, g in ipairs(order) do
        local targets = {}
        for i, item in ipairs(g.items) do
            targets[i] = adapterPoint(item.c2, item.tx, item.ty)
        end
        local okBatch = pcall(adapter.BatchWalkCosts, g.origin, targets, {}, function(costs, reason)
            if not costs then
                -- Combat, missing data, or a failed search: keep the straight-line
                -- fallback and allow a later refresh to try again.
                for _, item in ipairs(g.items) do
                    local pdx, py = pendingSlot(true, item.bucket, item.c1, item.x1, item.y1, item.c2, item.x2, item.y2)
                    pdx[py] = nil
                end
                doneOne()
                return
            end
            for i, item in ipairs(g.items) do
                local yards = costs[i]
                if type(yards) == "number" and yards >= 0 then
                    store(item.bucket, item.c1, item.x1, item.y1, item.c2, item.x2, item.y2, yards / speed)
                else
                    store(item.bucket, item.c1, item.x1, item.y1, item.c2, item.x2, item.y2, false)
                end
            end
            doneOne()
        end)
        if not okBatch then
            for _, item in ipairs(g.items) do
                local pdx, py = pendingSlot(true, item.bucket, item.c1, item.x1, item.y1, item.c2, item.x2, item.y2)
                pdx[py] = nil
            end
            doneOne()
        end
    end
end

local function armFlush()
    if flushArmed then
        return
    end
    flushArmed = true
    after(0, flush)
end

function Travel.Request(from, to)
    local c1, x, y = worldPoint(from)
    local c2, x2, y2 = worldPoint(to)
    if not (c1 and c2) or c1 ~= c2 then
        return false
    end
    if inCombat() then
        return false
    end
    if not (C_EncodingUtil and C_EncodingUtil.DecodeBase64 and C_EncodingUtil.DecompressString) then
        return false
    end
    local qx1, qy1, qx2, qy2 = quant(x), quant(y), quant(x2), quant(y2)
    if qx1 == qx2 and qy1 == qy2 then
        return true
    end
    local bucket = bucketKey()
    if slot(false, bucket, c1, qx1, qy1, c2, qx2, qy2) ~= nil then
        return true
    end
    if pendingSlot(false, bucket, c1, qx1, qy1, c2, qx2, qy2) then
        return true
    end
    local pdx, py = pendingSlot(true, bucket, c1, qx1, qy1, c2, qx2, qy2)
    pdx[py] = true
    queuedN = queuedN + 1
    queued[queuedN] = {
        bucket = bucket,
        c1 = c1, x1 = qx1, y1 = qy1, ox = x, oy = y,
        c2 = c2, x2 = qx2, y2 = qy2, tx = x2, ty = y2,
    }
    armFlush()
    return true
end

function Travel.Prefetch(origin, targets)
    if type(targets) ~= "table" then
        return
    end
    for i = 1, #targets do
        Travel.Request(origin, targets[i])
    end
end

function Travel.Bind()
    bindWalkHook()
end

function Travel.Reset()
    cache = {}
    pending = {}
    queued, queuedN = {}, 0
    flushArmed = false
end

if type(CreateFrame) == "function" then
    local frame = CreateFrame("Frame")
    if frame and frame.RegisterEvent then
        frame:RegisterEvent("ADDON_LOADED")
        frame:RegisterEvent("PLAYER_LOGIN")
        frame:RegisterEvent("PLAYER_REGEN_ENABLED")
        frame:SetScript("OnEvent", function(_, event, name)
            if event == "ADDON_LOADED" and name ~= "Questmeister" then
                return
            end
            bindWalkHook()
            if event == "PLAYER_REGEN_ENABLED" then
                armNotify()
            end
        end)
    end
end

return Travel
