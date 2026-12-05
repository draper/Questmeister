-- Questmeister Guide.lua (0.2.1 work, Dec 5 2026): Questmeister's own navigation, phase 1.
local _, QM = ...
local NAV, ZF = QM.NAV, QM.ZF
local asNumber, db, pcallVal, public = QM.asNumber, QM.db, QM.pcallVal, QM.public

-- What it does: plans a walk over our own road graph (RoadData.lua) with A*, guides the
-- player stop by stop (target, distance and compass in the docked bar, the path as dots on
-- the world map), moves on at each waypoint and stop, re-plans when the player strays or
-- changes continent, and ends on arrival, on the quest event, on Clear or on a new pick.
-- Not phase 1: walls inside towns that the graph does not know, flight paths, boats,
-- zeppelins, the tram, the minimap, and zones without road data (straight guidance there).
-- Updates are event driven (start and stop moving, zone changes, quest events, the map
-- opening, a click on the bar, /questmeister nav). No OnUpdate. Timers are off by default
-- until Ed rules on them: the live arrow (0.2 s, navLiveArrow) and the route pulse
-- (0.14 s, navDotPulse, in Picker.lua).
local G = { gen = 0 }
NAV.G = G
G.ENTRY_YARDS = 400      -- a road node this close can be the way on or off the graph
G.ENTRY_K = 3
G.DIRECT_YARDS = 70      -- closer than this: walk straight
G.OFFROAD = 1.6          -- a yard off the roads costs this many road yards
G.OFFROAD_MAP = { [1453] = 3 } -- in the capital walls make straight lines worse
G.ARRIVE_NODE = 18
G.ARRIVE_STOP = 12
G.STRAY_YARDS = 60
G.TICK = 0.2
G.CHECK_EVERY = 5        -- live arrow: a full check every 5 ticks (1 s)

local function P(msg)
    NAV.P(msg)
end

-- ------------------------------------------------------------------ geometry
local function world(p)
    if p and p.wx == nil and p.map and p.x and p.y then
        local wx, wy, wi = ZF.worldPos(p.map, p.x, p.y)
        p.wx, p.wy, p.wi = wx or false, wy or false, wi
    end
    return p and p.wx
end

local function yards(a, b)
    if not (world(a) and world(b)) or a.wi ~= b.wi then
        return nil
    end
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return math.sqrt(dx * dx + dy * dy)
end
G.yards = yards

-- Fractions of p on uiMap (may run past 0..1), or nil.
function G.onMap(p, map)
    if p.map == map then
        return p.x, p.y
    end
    if not (world(p) and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then
        return nil
    end
    local _, pos = pcallVal(C_Map.GetMapPosFromWorldPos, p.wi, CreateVector2D(p.wx, p.wy), map)
    if type(pos) ~= "table" or type(pos.GetXY) ~= "function" then
        return nil
    end
    local x, y = pcallVal(pos.GetXY, pos)
    x, y = public(x), public(y)
    if type(x) == "number" and type(y) == "number" then
        return x, y
    end
    return nil
end

-- Compass from here to p ("N", "NE" ...), measured on the player's map.
function G.compass(here, p)
    local x, y = G.onMap(p, here.map)
    if not x then
        return nil
    end
    local dx, dy = x - here.x, here.y - y
    if math.abs(dx) < 0.0005 and math.abs(dy) < 0.0005 then
        return "here"
    end
    local deg = math.deg(math.atan2(dx, dy)) % 360
    local names = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
    return names[(math.floor((deg + 22.5) / 45) % 8) + 1], math.atan2(-dx, dy)
end

-- Distance from p to the segment a-b, in yards (same continent only).
local function segYards(p, a, b)
    if not (world(p) and world(a) and world(b)) or p.wi ~= a.wi or a.wi ~= b.wi then
        return nil
    end
    local vx, vy = b.wx - a.wx, b.wy - a.wy
    local len2 = vx * vx + vy * vy
    local t = 0
    if len2 > 0 then
        t = math.max(0, math.min(1, ((p.wx - a.wx) * vx + (p.wy - a.wy) * vy) / len2))
    end
    local cx, cy = a.wx + vx * t - p.wx, a.wy + vy * t - p.wy
    return math.sqrt(cx * cx + cy * cy)
end

-- ------------------------------------------------------------------ road graph
-- Built once from QM.NAV_ROADS (and rebuilt by /questmeister nav reload).
function G.graph()
    if G.g then
        return G.g
    end
    local data = QM.NAV_ROADS or { nodes = {}, edges = {} }
    local g = { list = {}, byKey = {}, adj = {}, bad = 0 }
    for key, n in pairs(data.nodes or {}) do
        local p = { key = key, map = n[1], x = n[2] / 100, y = n[3] / 100, label = n[4] }
        if world(p) then
            g.list[#g.list + 1] = p
            g.byKey[key] = p
            g.adj[p] = {}
        else
            g.bad = g.bad + 1
        end
    end
    g.edges = 0
    for _, e in ipairs(data.edges or {}) do
        local a, b = tostring(e):match("^(%S+)%s+(%S+)$")
        a, b = a and g.byKey[a], b and g.byKey[b]
        local d = a and b and yards(a, b)
        if d then
            g.adj[a][#g.adj[a] + 1] = { to = b, cost = d }
            g.adj[b][#g.adj[b] + 1] = { to = a, cost = d }
            g.edges = g.edges + 1
        else
            g.bad = g.bad + 1
        end
    end
    G.g = g
    return g
end

local function offroadCost(p, d)
    return d * (G.OFFROAD_MAP[p.map] or G.OFFROAD)
end

-- Up to ENTRY_K nodes within ENTRY_YARDS of p, nearest first.
function G.near(p)
    local out = {}
    for _, n in ipairs(G.graph().list) do
        local d = yards(p, n)
        if d and d <= G.ENTRY_YARDS then
            out[#out + 1] = { node = n, d = d }
        end
    end
    table.sort(out, function(a, b)
        return a.d < b.d
    end)
    while #out > G.ENTRY_K do
        out[#out] = nil
    end
    return out
end

-- A* from `from` to `to`. Returns path points (road nodes, then `to`), how it was found
-- ("roads", "direct", "direct: no road data here", "other continent"), and total yards.
function G.plan(from, to)
    local goal = { map = to.map, x = to.x, y = to.y, title = to.title, stop = true }
    local d = yards(from, goal)
    if not d then
        return { goal }, "other continent", nil
    end
    if d <= G.DIRECT_YARDS then
        return { goal }, "direct", d
    end
    local starts, ends = G.near(from), G.near(goal)
    if #starts == 0 or #ends == 0 then
        return { goal }, "direct: no road data here", d
    end
    local exitCost = {}
    for _, e in ipairs(ends) do
        exitCost[e.node] = offroadCost(goal, e.d)
    end
    local g, f, prev, open, closed = {}, {}, {}, {}, {}
    local function h(n)
        return yards(n, goal) or 0
    end
    for _, s in ipairs(starts) do
        g[s.node] = offroadCost(from, s.d)
        f[s.node] = g[s.node] + h(s.node)
        open[s.node] = true
    end
    local best, bestCost = nil, offroadCost(from, d) -- a straight walk is the bar to beat
    local adj = G.graph().adj
    while true do
        local cur, cf
        for n in pairs(open) do
            if not cf or f[n] < cf then
                cur, cf = n, f[n]
            end
        end
        if not cur or cf >= bestCost then
            break
        end
        open[cur] = nil
        closed[cur] = true
        if exitCost[cur] and g[cur] + exitCost[cur] < bestCost then
            best, bestCost = cur, g[cur] + exitCost[cur]
        end
        for _, e in ipairs(adj[cur]) do
            local n = e.to
            if not closed[n] then
                local ng = g[cur] + e.cost
                if not g[n] or ng < g[n] then
                    g[n], prev[n], f[n] = ng, cur, ng + h(n)
                    open[n] = true
                end
            end
        end
    end
    if not best then
        return { goal }, "direct", d
    end
    local rev = {}
    local n = best
    while n do
        rev[#rev + 1] = n
        n = prev[n]
    end
    local path, total, last = {}, 0, from
    for i = #rev, 1, -1 do
        local p = rev[i]
        path[#path + 1] = { map = p.map, x = p.x, y = p.y, wx = p.wx, wy = p.wy, wi = p.wi, label = p.label }
    end
    path[#path + 1] = goal
    for _, p in ipairs(path) do
        total = total + (yards(last, p) or 0)
        last = p
    end
    return path, "roads", total
end

-- ------------------------------------------------------------------ prompt
-- "Turn in to <NPC> at <subzone>, <zone>" for a stop. Subzone comes from the area id of the
-- NPC's spawn (Questie) when it names something other than the zone.
function G.where(stop)
    local zone = ZF.mapName(stop.map) or ("map " .. tostring(stop.map))
    local sub = stop.area and ZF.zoneFeedAreaName(stop.area) or nil
    if sub == zone then
        sub = nil
    end
    return zone, sub, sub and (sub .. ", " .. zone) or zone
end

function G.prompt(stop)
    local zone, sub, at = G.where(stop)
    if stop.verb == "turnin" then
        return stop.who and string.format("Turn in to %s at %s", stop.who, at) or ("Turn in at " .. at)
    elseif stop.verb == "pickup" then
        return stop.who and string.format("Pick up from %s at %s", stop.who, at) or ("Pick up at " .. at)
    end
    return "Go to " .. at
end

-- True when the stop is in another zone (another map) than the player.
function G.otherZone(here, stop)
    return here and stop and here.map ~= stop.map
end

-- ------------------------------------------------------------------ guiding
-- stops: { { map, x, y, title, verb, who, area } ... }; meta: { num, color, title, qid, stage, source }.
function G.Start(stops, meta)
    G.Stop(true)
    if type(stops) ~= "table" or #stops == 0 then
        return false, "no stops"
    end
    G.gen = G.gen + 1
    meta = meta or {}
    G.st = {
        stops = stops, idx = 1, num = meta.num or 1, color = meta.color, title = meta.title,
        qid = meta.qid, stage = meta.stage, source = meta.source, gen = G.gen,
    }
    G.planLeg()
    G.listen()
    local st = G.st
    local here0 = NAV.playerPos()
    -- One chat line when the guide starts (never repeated by updates). Another zone or
    -- continent gets the where-to-go prompt, with a plain note on how far the plan reaches.
    if G.otherZone(here0, stops[1]) or st.how == "other continent" then
        local note
        if st.how == "other continent" then
            note = "other continent: take a boat, zeppelin or portal; the bar plans a walk once you arrive there"
        elseif st.how == "roads" then
            note = string.format("%d road points, %d yd", #st.path - 1, st.legYards or 0)
        else
            local dir = here0 and G.compass(here0, stops[1])
            note = "head " .. (dir and dir ~= "here" and (dir .. " ") or "") .. "to " .. (G.where(stops[1]))
        end
        P(G.prompt(stops[1]) .. " (" .. note .. ").")
    else
        P(string.format("guiding to %s: %s%s.", tostring(stops[1].title or st.title),
            st.how == "roads" and (tostring(#st.path - 1) .. " road points, ") or (tostring(st.how) .. ", "),
            st.legYards and (string.format("%d yd", st.legYards)) or (here0 and "distance unknown" or "your position is unknown")))
    end
    G.startTicker()
    G.refresh()
    return true
end

function G.planLeg()
    local st = G.st
    local here = NAV.playerPos()
    local stop = st.stops[st.idx]
    if not here then
        st.path, st.pi, st.how, st.legYards = { { map = stop.map, x = stop.x, y = stop.y, title = stop.title, stop = true } }, 1, "position unknown", nil
        return
    end
    world(here)
    st.path, st.how, st.legYards = G.plan(here, stop)
    st.pi = 1
    st.inst = here.wi
end

-- The rest of the walk from the current point: yards from p.
local function remaining(st, here)
    local d = yards(here, st.path[st.pi])
    if not d then
        return nil
    end
    for k = st.pi + 1, #st.path do
        d = d + (yards(st.path[k - 1], st.path[k]) or 0)
    end
    return d
end

-- One look at where the player is. Called from events only (and the live arrow when on).
function G.Check(reason)
    local st = G.st
    if not st then
        return
    end
    local here = NAV.playerPos()
    if not here then
        G.refresh()
        return
    end
    world(here)
    if st.inst ~= nil and here.wi ~= nil and here.wi ~= st.inst then
        G.planLeg() -- another continent (boat, tram, portal): plan again from here
    end
    -- Skip ahead to the nearest point still ahead (the player may have walked past some).
    local bestJ, bestD
    for j = st.pi, #st.path do
        local d = yards(here, st.path[j])
        if d and (not bestD or d < bestD) then
            bestJ, bestD = j, d
        end
    end
    if bestJ and bestJ > st.pi then
        st.pi = bestJ
    end
    local target = st.path[st.pi]
    local d = yards(here, target)
    if d then
        if target.stop and d <= G.ARRIVE_STOP then
            return G.arrive()
        elseif not target.stop and d <= G.ARRIVE_NODE and st.pi < #st.path then
            st.pi = st.pi + 1
        elseif st.pi > 1 and d > G.STRAY_YARDS then
            local off = segYards(here, st.path[st.pi - 1], target)
            if off and off > G.STRAY_YARDS then
                G.planLeg()
                P("off the route, new route from here.")
            end
        end
    end
    G.refresh()
end

function G.arrive()
    local st = G.st
    local s = st.stops[st.idx]
    if st.idx >= #st.stops then
        P("arrived: " .. tostring(s.title or st.title) .. ".")
        return G.Finish()
    end
    P("arrived: " .. tostring(s.title or "stop " .. st.idx) .. ". On to the next stop.")
    st.idx = st.idx + 1
    G.planLeg()
    G.refresh()
end

-- The route is done: drop the picker's routes too (they were for this route).
function G.Finish()
    G.Stop(true)
    local PK = NAV.PK
    if PK and PK.chosen then
        PK.Clear()
    end
end

function G.Stop(quiet)
    if G.ticker then
        G.ticker:Cancel()
        G.ticker = nil
    end
    if G.arrow then
        G.arrow:Hide()
    end
    local had = G.st ~= nil
    G.st = nil
    if had and not quiet then
        P("guide stopped.")
    end
    return had
end

function G.Active()
    return G.st ~= nil
end

-- For PK.Draw: the points the picked route's dots follow (rest of this leg, later stops).
function G.PathFor(num)
    local st = G.st
    if not (st and st.num == num) then
        return nil
    end
    local out = {}
    for k = st.pi, #st.path do
        out[#out + 1] = st.path[k]
    end
    for k = st.idx + 1, #st.stops do
        out[#out + 1] = st.stops[k]
    end
    return out
end

local HOW = { roads = "Roads", direct = "Direct", ["direct: no road data here"] = "Direct", ["other continent"] = "Far", ["position unknown"] = "" }

function G.BarInfo()
    local st = G.st
    if not st then
        return nil
    end
    local here = NAV.playerPos()
    local stop = st.stops[st.idx]
    local target = st.path[st.pi]
    local rem = here and remaining(st, here)
    local dir = here and target and G.compass(here, target)
    local prog = 0
    if rem and st.legYards and st.legYards > 0 then
        prog = 1 - rem / st.legYards
    end
    local title = tostring(stop.title or st.title or "")
    local cross = G.otherZone(here, stop)
    if cross or st.how == "other continent" then
        title = G.prompt(stop)
    end
    if #st.stops > 1 then
        title = string.format("%s (%d/%d)", title, st.idx, #st.stops)
    end
    local nextLabel = (target and not target.stop and target.label) and ("Next: " .. target.label .. "\n") or ""
    local distText = (rem and string.format("%d yd", rem) or "") .. (dir and dir ~= "here" and (" " .. dir) or "")
    local tip = nextLabel .. "Route: " .. tostring(st.how) .. ". Source: " .. tostring(st.source or "?")
        .. "\nUpdates when you start or stop moving, change zone, open the map, or click this bar."
    if st.how == "other continent" then
        -- The finisher is across the sea: no straight line or path exists. Say where it is.
        local where = ZF.mapName(stop.map)
        distText = where or "other continent"
        tip = string.format("%s is on another continent (%s, %.1f, %.1f). Take a boat, zeppelin or portal; routes across the sea are not built yet. This bar plans a walk when you arrive on that continent.\nSource: %s",
            tostring(stop.title or st.title), tostring(where or ("map " .. tostring(stop.map))), (stop.x or 0) * 100, (stop.y or 0) * 100, tostring(st.source or "?"))
    elseif st.how == "position unknown" then
        distText = "position unknown"
    elseif cross and st.how ~= "roads" then
        -- No road link toward it: a plain "head that way" with the rough direction.
        local d2 = here and G.compass(here, stop)
        distText = "Head " .. ((d2 and d2 ~= "here") and (d2 .. " ") or "") .. "to " .. (G.where(stop))
            .. (rem and (", " .. string.format("%d yd", rem)) or "")
    elseif cross then
        distText = distText .. " to " .. (G.where(stop))
    end
    return {
        num = st.num, color = st.color, title = title,
        dist = distText,
        tag = (st.how == "other continent") and "OTHER CONTINENT" or (HOW[st.how] or ""),
        progress = prog,
        tip = tip,
    }
end

function G.refresh()
    local PK = NAV.PK
    if PK then
        if PK.showBar then
            PK.showBar(false)
        end
        local W = PK.map and PK.map()
        if W and W.IsShown and W:IsShown() then
            PK.Draw()
        end
        if PK.refreshNote then
            PK.refreshNote()
        end
    end
    G.arrowUpdate()
end

-- Quest events: a pickup ends when the quest is accepted; a questing stop moves to the
-- turn-in once the objectives are done.
function G.onQuest(event, a, b)
    local st = G.st
    if not st or not st.qid then
        return
    end
    if event == "QUEST_ACCEPTED" then
        if st.stage == "pickup" and (asNumber(a) == st.qid or asNumber(b) == st.qid) then
            P("picked up " .. tostring(st.title) .. ".")
            G.Finish()
        end
    elseif event == "QUEST_LOG_UPDATE" and st.stage == "questing" then
        local done = C_QuestLog and C_QuestLog.IsComplete and public(pcallVal(C_QuestLog.IsComplete, st.qid))
        if done then
            if st.idx < #st.stops then
                st.idx = #st.stops
                st.stage = "turnin"
                P("objectives done for " .. tostring(st.title) .. ", on to the turn-in.")
                G.planLeg()
                G.refresh()
            else
                st.stage = "done"
                P("objectives done for " .. tostring(st.title) .. ".")
                G.Finish()
            end
        end
    end
end

-- ------------------------------------------------------------------ live arrow (off by default)
-- Needs a timer to follow the player's facing. Off until Ed rules on timers (SPEC).
function G.startTicker()
    if not (NAV.on("navLiveArrow") and C_Timer and C_Timer.NewTicker) then
        return
    end
    local n = 0
    G.ticker = C_Timer.NewTicker(G.TICK, function()
        if not G.st then
            return
        end
        n = n + 1
        if n % G.CHECK_EVERY == 0 then
            G.Check("tick")
        else
            G.arrowUpdate()
        end
    end)
end

function G.arrowUpdate()
    if not (G.st and NAV.on("navLiveArrow")) then
        if G.arrow then
            G.arrow:Hide()
        end
        return
    end
    local f = G.arrow
    if not f then
        f = CreateFrame("Frame", "QuestmeisterNavArrow", UIParent)
        f:SetSize(44, 44)
        local bar = NAV.Bar and NAV.Bar.ensure and NAV.Bar.ensure()
        if bar then
            f:SetPoint("TOP", bar, "BOTTOM", 0, -4)
        else
            f:SetPoint("TOP", UIParent, "TOP", 0, -64)
        end
        f.tex = f:CreateTexture(nil, "ARTWORK")
        f.tex:SetAllPoints(f)
        f.tex:SetTexture("Interface\\Minimap\\MinimapArrow")
        G.arrow = f
    end
    local here = NAV.playerPos()
    local target = G.st.path[G.st.pi]
    local _, ang = here and target and G.compass(here, target)
    local facing = GetPlayerFacing and public(pcallVal(GetPlayerFacing))
    if type(ang) ~= "number" or type(facing) ~= "number" then
        f:Hide()
        return
    end
    local c = G.st.color or { 1, 1, 1 }
    f.tex:SetVertexColor(c[1], c[2], c[3], 1)
    pcall(f.tex.SetRotation, f.tex, ang - facing)
    f:Show()
end

-- ------------------------------------------------------------------ recorder
-- /questmeister navrec on: saves where you start and stop moving and change zone, and
-- /questmeister navmark saves a marked spot, into QUESTMEISTER_DB.navRecord. Our own road
-- data comes from these (tools/navgraph.py). Capped at G.REC_MAX points.
G.REC_MAX = 5000
function G.rec()
    local d = db()
    if type(d.navRecord) ~= "table" then
        d.navRecord = { on = false, session = 0, pts = {} }
    end
    return d.navRecord
end

function G.record(what, label)
    local r = G.rec()
    if not r.on and what ~= "mark" then
        return false
    end
    local here = NAV.playerPos()
    if not here or #r.pts >= G.REC_MAX then
        return false
    end
    r.pts[#r.pts + 1] = {
        m = here.map, x = math.floor(here.x * 1000 + 0.5) / 10, y = math.floor(here.y * 1000 + 0.5) / 10,
        k = what, s = r.session, l = label,
    }
    return true
end

function G.RecordCommand(arg)
    local r = G.rec()
    arg = tostring(arg or "")
    if arg == "on" then
        r.on = true
        r.session = (r.session or 0) + 1
        G.listen()
        P("recording road points (session " .. r.session .. "): start and stop moving along roads, /questmeister navmark at bends and crossings.")
    elseif arg == "off" then
        r.on = false
        P("road recording off, " .. #r.pts .. " points saved (written at logout or /reload).")
    elseif arg == "clear" then
        r.pts = {}
        P("recorded road points cleared.")
    else
        P("road recording " .. (r.on and "on" or "off") .. ", " .. #r.pts .. " points. /questmeister navrec on | off | clear, /questmeister navmark [label]")
    end
end

-- ------------------------------------------------------------------ events
G.ev = CreateFrame("Frame")
G.EVENTS = {
    "PLAYER_STARTED_MOVING", "PLAYER_STOPPED_MOVING", "ZONE_CHANGED",
    "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "QUEST_ACCEPTED", "QUEST_LOG_UPDATE",
}
function G.listen()
    if G.listening then
        return
    end
    G.listening = true
    for _, e in ipairs(G.EVENTS) do
        pcall(G.ev.RegisterEvent, G.ev, e)
    end
    local W = rawget(_G, "WorldMapFrame")
    if W and W.HookScript and not G.mapHooked then
        G.mapHooked = true
        pcall(W.HookScript, W, "OnShow", function()
            if G.st then
                G.Check("map")
            end
        end)
    end
    local bar = NAV.Bar and NAV.Bar.ensure and NAV.Bar.ensure()
    if bar and not G.barHooked then
        G.barHooked = true
        bar:SetScript("OnMouseUp", function()
            G.Check("click")
        end)
    end
end

local REC_WHAT = { PLAYER_STARTED_MOVING = "start", PLAYER_STOPPED_MOVING = "stop", ZONE_CHANGED = "zone", ZONE_CHANGED_NEW_AREA = "zone" }
G.ev:SetScript("OnEvent", function(_, event, a, b)
    if REC_WHAT[event] then
        pcall(G.record, REC_WHAT[event])
    end
    if not G.st then
        return
    end
    local ok, err
    if event == "QUEST_ACCEPTED" or event == "QUEST_LOG_UPDATE" then
        ok, err = pcall(G.onQuest, event, a, b)
    else
        ok, err = pcall(G.Check, event)
    end
    if not ok then
        P("guide error: " .. tostring(err))
    end
end)

-- /questmeister nav ...
function G.Command(arg)
    arg = tostring(arg or "")
    if arg == "" or arg == "status" then
        local g = G.graph()
        local st = G.st
        P(string.format("own navigation %s, live arrow %s, route pulse %s, road graph: %d points, %d roads%s.",
            NAV.on("navOwn") and "on" or "off (picks go to Shortest Path Forever)", NAV.on("navLiveArrow") and "on" or "off",
            NAV.on("navDotPulse") and "on" or "off",
            #g.list, g.edges, g.bad > 0 and (", " .. g.bad .. " entries skipped") or ""))
        if st then
            local info = G.BarInfo()
            P("guiding route " .. tostring(st.num) .. ": " .. tostring(info and info.title) .. ", " .. tostring(info and info.dist) .. ", " .. tostring(st.how) .. ", point " .. st.pi .. " of " .. #st.path .. ".")
        end
    elseif arg == "refresh" then
        if G.st then
            G.Check("manual")
        else
            P("no route is being guided.")
        end
    elseif arg == "replan" then
        if G.st then
            G.planLeg()
            G.refresh()
            P("route planned again from here.")
        end
    elseif arg == "stop" then
        if not G.Stop(false) then
            P("no route is being guided.")
        end
    elseif arg == "reload" then
        G.g = nil
        local g = G.graph()
        P("road graph rebuilt: " .. #g.list .. " points, " .. g.edges .. " roads.")
    elseif arg == "on" or arg == "off" then
        db().settings.navOwn = (arg == "on")
        P("own navigation " .. arg .. (arg == "off" and ": picks go to Shortest Path Forever when its integration is on." or "."))
    elseif arg == "arrow on" or arg == "arrow off" then
        db().settings.navLiveArrow = (arg == "arrow on")
        if arg == "arrow off" then
            if G.ticker then
                G.ticker:Cancel()
                G.ticker = nil
            end
        elseif G.st and not G.ticker then
            G.startTicker()
        end
        G.arrowUpdate()
        P("live arrow " .. (arg == "arrow on" and "on (uses a 0.2 s timer while a route is guided)" or "off"))
    elseif arg == "pulse on" or arg == "pulse off" then
        NAV.PK.setPulse(arg == "pulse on")
    else
        P("/questmeister nav [status | refresh | replan | stop | on | off | arrow on | arrow off | pulse on | pulse off | reload]")
    end
end
