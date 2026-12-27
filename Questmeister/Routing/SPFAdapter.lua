-- Questmeister-owned adapter over the embedded walking grid and planner.
-- TravelTime.lua reads walk costs from this API. WalkPolyline.lua reads walk
-- geometry from this API for the world map and the minimap.
local _, QM = ...

local Adapter = {}
QM.SPFAdapter = Adapter

local WALK_SPEED = 7

local function optionsNow(engine)
    if engine and engine.NowMs then
        local ok, now = pcall(engine.NowMs)
        if ok and type(now) == "number" then
            return now
        end
    end
    return ((GetTime and GetTime()) or 0) * 1000
end

local function ns()
    return QuestmeisterSPF
end

local function inCombat()
    return InCombatLockdown and InCombatLockdown() and true or false
end

local function after(fn)
    if C_Timer and C_Timer.After then
        C_Timer.After(0, fn)
    else
        fn()
    end
end

local function number(v)
    return type(v) == "number" and v == v and math.abs(v) ~= math.huge and v or nil
end

-- Accept uiMap fractions, or world yards on continent 0/1 (and 2991).
local function worldPoint(p)
    if type(p) ~= "table" then
        return nil
    end
    local x, y, z = number(p.x), number(p.y), number(p.z)
    if not x or not y then
        return nil
    end
    local continent = number(p.continent)
    local map = number(p.map)
    if p.world or continent or (map and (map == 0 or map == 1 or map == 2991) and (x < 0 or x > 1 or y < 0 or y > 1)) then
        local c = continent or map
        if not c then
            return nil
        end
        return { map = c, x = x, y = y, z = z }
    end
    if not map then
        return nil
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
    local wx, wy
    if type(pos.GetXY) == "function" then
        wx, wy = pos:GetXY()
    else
        wx, wy = pos.x, pos.y
    end
    wx, wy = number(wx), number(wy)
    if not wx or not wy then
        return nil
    end
    return { map = inst, x = wx, y = wy, z = z, uiMap = map, uiX = x, uiY = y }
end

local function toUi(point)
    if not point then
        return nil
    end
    if C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D then
        local ok, uiMap, position = pcall(C_Map.GetMapPosFromWorldPos, point.map, CreateVector2D(point.x, point.y))
        if ok and uiMap and position then
            local x, y
            if type(position.GetXY) == "function" then
                x, y = position:GetXY()
            else
                x, y = position.x, position.y
            end
            if number(x) and number(y) then
                return { map = uiMap, x = x, y = y, z = point.z, continent = point.map, wx = point.x, wy = point.y }
            end
        end
    end
    return { map = point.map, x = point.x, y = point.y, z = point.z, continent = point.map, wx = point.x, wy = point.y }
end

local function hazardsFor(from, to, opts)
    local engine = ns()
    if not engine or not engine.Hazards or (opts and opts.hazards == false) then
        return nil
    end
    local ok, profile = pcall(engine.Hazards.Profile, from, to)
    if ok then
        return profile
    end
    return nil
end

local function walkSpeed()
    local engine = ns()
    if engine and engine.PlanContext and engine.PlanContext.RunSpeed then
        local ok, speed = pcall(engine.PlanContext.RunSpeed)
        if ok and number(speed) and speed > 0 then
            return speed
        end
    end
    return WALK_SPEED
end

local function ready()
    local engine = ns()
    if not (engine and engine.Path and engine.Path.Find and QuestmeisterWalkGrid) then
        return false
    end
    -- Packed walk grids decode through the client encoding API. Without it a
    -- search cannot start, and callers keep the straight-line fallback.
    return C_EncodingUtil and C_EncodingUtil.DecodeBase64 and C_EncodingUtil.DecompressString
end

function Adapter.Ready()
    return ready() and true or false
end

function Adapter.WorldPoint(p)
    return worldPoint(p)
end

-- Convert a walk point into uiMapID fractions in 0..1, keeping world yards.
function Adapter.ToMap(point, uiMapID)
    if type(point) ~= "table" then
        return nil
    end
    uiMapID = number(uiMapID)
    local wx, wy, wi = number(point.wx), number(point.wy), number(point.wi or point.continent)
    local world
    if wx and wy and wi then
        world = { map = wi, x = wx, y = wy, z = point.z }
    else
        world = worldPoint(point)
    end
    if not world then
        return nil
    end
    local x, y, map = number(point.x), number(point.y), number(point.map)
    if uiMapID and map == uiMapID and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        return {
            map = uiMapID, x = x, y = y, z = world.z or point.z,
            wx = world.x, wy = world.y, wi = world.map, continent = world.map,
        }
    end
    if uiMapID and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D then
        local ok, _, position = pcall(C_Map.GetMapPosFromWorldPos, world.map, CreateVector2D(world.x, world.y), uiMapID)
        if ok and position then
            local mx, my
            if type(position.GetXY) == "function" then
                mx, my = position:GetXY()
            else
                mx, my = position.x, position.y
            end
            mx, my = number(mx), number(my)
            if mx and my then
                return {
                    map = uiMapID, x = mx, y = my, z = world.z or point.z,
                    wx = world.x, wy = world.y, wi = world.map, continent = world.map,
                }
            end
        end
    end
    local ui = toUi(world)
    if not ui then
        return nil
    end
    return {
        map = ui.map, x = ui.x, y = ui.y, z = ui.z,
        wx = world.x, wy = world.y, wi = world.map, continent = world.map,
    }
end

function Adapter.ToMapPoints(points, uiMapID)
    if type(points) ~= "table" then
        return nil
    end
    local out = {}
    for i = 1, #points do
        local converted = Adapter.ToMap(points[i], uiMapID)
        if not converted then
            return nil
        end
        out[i] = converted
    end
    return out
end

-- callback(result, reason)
-- result.points is the walk geometry; result.yards is the running-yard cost.
function Adapter.RequestPath(from, to, opts, callback)
    opts = opts or {}
    if type(callback) ~= "function" then
        return nil, "invalid"
    end
    if not ready() then
        after(function()
            callback(nil, "nodata")
        end)
        return nil, "nodata"
    end
    if inCombat() then
        after(function()
            callback(nil, "combat")
        end)
        return nil, "combat"
    end
    local a, b = worldPoint(from), worldPoint(to)
    if not a or not b or a.map ~= b.map then
        after(function()
            callback(nil, "invalid")
        end)
        return nil, "invalid"
    end
    local engine = ns()
    local hazards = hazardsFor(a, b, opts)
    local job
    local ok, err = pcall(function()
        job = engine.Path.Find(a.map, a, b, function(points, cost)
            if not points then
                callback(nil, type(cost) == "string" and cost or "unreachable")
                return
            end
            local geom = {}
            for i = 1, #points do
                geom[i] = toUi(points[i])
            end
            callback({
                points = geom,
                yards = type(cost) == "number" and cost or nil,
                from = toUi(a),
                to = toUi(b),
            })
        end, opts.waterCost, hazards, true)
    end)
    if not ok then
        after(function()
            callback(nil, "error")
        end)
        return nil, "error"
    end
    return job
end

-- callback(seconds, reason, detail)
function Adapter.EstimateTravelSeconds(from, to, opts, callback)
    opts = opts or {}
    if type(callback) ~= "function" then
        return nil, "invalid"
    end
    Adapter.RequestPath(from, to, opts, function(result, reason)
        if not result or not result.yards then
            -- Planner fallback when a measured walk is missing but a plan still exists.
            local a, b = worldPoint(from), worldPoint(to)
            local engine = ns()
            if a and b and engine and engine.Planner and engine.PlanContext then
                local ok, plan = pcall(function()
                    local options = engine.PlanContext.Options(a, b, opts.policy)
                    options.hazards = hazardsFor(a, b, opts)
                    return engine.Planner.Plan(options)
                end)
                if ok and plan and plan.arrive and plan.now then
                    callback(math.max(0, (plan.arrive - plan.now) / 1000), nil, { plan = plan, fallback = true })
                    return
                end
                if ok and plan and plan.arrive and optionsNow(engine) then
                    callback(math.max(0, (plan.arrive - optionsNow(engine)) / 1000), nil, { plan = plan, fallback = true })
                    return
                end
            end
            callback(nil, reason or "unreachable")
            return
        end
        local seconds = result.yards / walkSpeed()
        local engine = ns()
        if engine and engine.Planner and engine.PlanContext then
            local a, b = worldPoint(from), worldPoint(to)
            local ok, plan = pcall(function()
                local options = engine.PlanContext.Options(a, b, opts.policy)
                options.walks = { { from = a, to = b, cost = result.yards } }
                options.hazards = hazardsFor(a, b, opts)
                return engine.Planner.Plan(options)
            end)
            if ok and plan and type(plan.arrive) == "number" then
                local now = optionsNow(engine)
                if now then
                    seconds = math.max(0, (plan.arrive - now) / 1000)
                end
                callback(seconds, nil, { yards = result.yards, points = result.points, plan = plan })
                return
            end
        end
        callback(seconds, nil, { yards = result.yards, points = result.points })
    end)
end

-- callback(costs, reason) where costs[i] is yards or false.
function Adapter.BatchWalkCosts(origin, targets, opts, callback)
    opts = opts or {}
    if type(callback) ~= "function" then
        return nil, "invalid"
    end
    if not ready() then
        after(function()
            callback(nil, "nodata")
        end)
        return nil, "nodata"
    end
    if inCombat() then
        after(function()
            callback(nil, "combat")
        end)
        return nil, "combat"
    end
    local start = worldPoint(origin)
    if not start or type(targets) ~= "table" or #targets < 1 then
        after(function()
            callback(nil, "invalid")
        end)
        return nil, "invalid"
    end
    local places = {}
    for i = 1, #targets do
        local p = worldPoint(targets[i])
        if not p or p.map ~= start.map then
            after(function()
                callback(nil, "invalid")
            end)
            return nil, "invalid"
        end
        places[i] = p
    end
    local engine = ns()
    local hazards = hazardsFor(start, places[1], opts)
    local ok = pcall(function()
        engine.Path.FindMany(start.map, start, places, function(costs, reason)
            local answer = {}
            for i = 1, #places do
                local cost = costs and costs[i]
                answer[i] = type(cost) == "number" and cost >= 0 and cost or false
            end
            callback(answer, reason)
        end, opts.waterCost, false, nil, hazards)
    end)
    if not ok then
        after(function()
            callback(nil, "error")
        end)
        return nil, "error"
    end
end

local function drainPath(limit)
    local engine = ns()
    if not engine or not engine.Path then
        return
    end
    -- Headless callers replace Path.after; in game the queue runs on later frames.
    if engine.Path._testDrain then
        engine.Path._testDrain(limit)
    end
end

function Adapter.SelfTest()
    local engine = ns()
    local lines = {}
    local function say(line)
        lines[#lines + 1] = line
        if print then
            print("|cff88ccffQuestmeister|r " .. line)
        end
    end
    if not ready() then
        say("walk check: FAIL engine not loaded")
        return false, lines
    end
    if inCombat() then
        say("walk check: pending (combat)")
        return false, lines
    end
    local routes = {
        { name = "EK Goldshire to Stormwind", from = { continent = 0, x = -9459, y = 43 }, to = { continent = 0, x = -8840.56, y = 489.7 } },
        { name = "Kalimdor Auberdine to Astranaar", from = { continent = 1, x = 6341.38, y = 557.68 }, to = { continent = 1, x = 2827.34, y = -289.24 } },
    }
    local all = true
    for _, route in ipairs(routes) do
        local t0 = (debugprofilestop and debugprofilestop()) or ((os.clock and os.clock() or 0) * 1000)
        local a, b = worldPoint(route.from), worldPoint(route.to)
        local pts, yards = engine.Path.FindSync(a.map, a, b)
        local t1 = (debugprofilestop and debugprofilestop()) or ((os.clock and os.clock() or 0) * 1000)
        local ms = math.floor((t1 - t0) + 0.5)
        if pts and yards and #pts > 1 and yards > 0 then
            local seconds = yards / walkSpeed()
            say(string.format("walk check: PASS %s, %.0f yd, %.1f s, %d ms", route.name, yards, seconds, ms))
        else
            all = false
            say(string.format("walk check: FAIL %s (%s ms)", route.name, tostring(ms)))
        end
    end
    drainPath()
    return all, lines
end

if ns() then
    ns().FinishInit()
end

return Adapter
