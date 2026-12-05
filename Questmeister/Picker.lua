-- Questmeister Picker.lua (new in the split).
local _, QM = ...
local NAV, QuestieFeedAdapter, ZF, asNumber, db, log = QM.NAV, QM.QuestieFeedAdapter, QM.ZF, QM.asNumber, QM.db, QM.log
local normalizePoint, pcallVal, public, qfSeenStop, questMapPoiStop, questReadyForTurnIn = QM.normalizePoint, QM.pcallVal, QM.public, QM.qfSeenStop, QM.questMapPoiStop, QM.questReadyForTurnIn
local settingOn, spfApi = QM.settingOn, QM.spfApi

-- Route picker (Questmeister 0.1.0). Ed's picker model, Dec 4 2026: clicking a Pick Up,
-- Questing or Turn In quest draws every candidate route on the world map at once and the
-- player chooses one. Nothing is auto-selected and nothing goes to Shortest Path Forever
-- until the player picks. Only the picked route is sent (Questmeister.RouteTo).
--
-- Where the candidates come from (honest labels, no invented spots):
--   Questing: the first unfinished objective's spawn points (Questie, read-only), grouped
--     into clusters. Candidates: nearest cluster, densest cluster, on the way to the
--     turn-in (cluster, then the finisher), then the next nearest clusters.
--   Pick Up / Turn In: every known spawn of the giver or finisher (Questie), grouped the
--     same way. One known spot means one candidate, labelled "only known ...".
--   Each destination is a real spawn point (the member closest to its cluster's middle).
-- Shortest Path Forever's public API returns one path per request and is never asked for
-- alternatives here; the map lines are straight-line previews from the player. After the
-- pick, Shortest Path Forever plans the actual walk. No SPF code is copied.
-- Direction B (Ed, Dec 5 2026): routes are spaced dots only (no line), numbered diamond
-- pins with an offset tag, our own textures in media/. Drawn on the world map canvas; no
-- libraries. The minimap is not drawn on. The active route also shows in NavBar.lua.

local PK = { dots = {}, pins = {}, rows = {}, gen = 0, retries = 0 }
NAV.PK = PK
-- 0.2.0: a route left by the old Grokbot Connect optimizer used this owner name.
PK.OLD_OWNER = "Grokbot Connect"
-- Preview retry: the map layer can have zero size on the frame the map opens.
PK.RETRY_MAX = 8
PK.RETRY_SECONDS = 0.25
-- 0.2.1: preview layer height above the map canvas, raised further over OpenMap's art.
PK.LAYER_ABOVE = 500
PK.LEVEL_CAP = 9900
-- 0.2.1: on OpenMap's stitched map, keep points up to one zone width past the shown map.
PK.STITCH_MIN, PK.STITCH_MAX = -1, 2
PK.CLUSTER_YARDS = 120
-- Map pins stay over Questie's map icons (Questie fixes those at frame level 2016 to 2024;
-- QuestieMapUtils.lua SetDrawOrder).
PK.PIN_LEVEL_MIN = 2100
-- Direction B route slots (Ed, Dec 5 2026): cyan, white, green, violet, pink. No gold or
-- orange in routes (gold is Questie's and the star's). The Same area bands keep their own.
PK.COLORS = {
    { 0.53, 0.80, 1.00 }, -- cyan
    { 1.00, 1.00, 1.00 }, -- white
    { 0.12, 1.00, 0.00 }, -- green
    { 0.80, 0.55, 1.00 }, -- violet
    { 1.00, 0.49, 0.71 }, -- pink #FF7EB6
}
-- Robin's dots-only look (Ed approved Dec 5 2026). Our own textures (media/).
PK.TEX_DOT = "Interface\\AddOns\\Questmeister\\media\\qm-dot"
PK.TEX_RING = "Interface\\AddOns\\Questmeister\\media\\qm-ring"
PK.TEX_DIAMOND = "Interface\\AddOns\\Questmeister\\media\\qm-diamond"
PK.FONT = "Fonts\\ARIALN.TTF"
PK.INK = { 0.05, 0.07, 0.10 }
PK.RING_COL = { 11 / 255, 15 / 255, 20 / 255 } -- #0B0F14
PK.RING_W = 2              -- 1 px dark ring: this many px wider than the fill
PK.DOT_STEP = 14           -- target px between picked dots (screen pixels)
PK.DOT_STEP_MIN = 10
PK.DOT_MAX = 60            -- cap; spacing grows on long routes
PK.DOT_MIN, PK.DOT_BIG = 4, 7 -- picked size at the player end and at the goal
PK.FADE_FROM = 0.35        -- picked fill alpha at the player end
PK.FADE_OVER = 0.25        -- reaches full alpha over the first quarter of the path
PK.DOT_START = 16          -- first dot this many px along the path from the player
PK.DOT_END = 10            -- last dot this many px before the diamond
PK.CORNER_TIGHT = 0.75     -- spacing just before and after a path corner
PK.DOT_MERGE = 6           -- merge dots closer than this many px
PK.PREVIEW_STEP, PK.PREVIEW_DOT, PK.PREVIEW_ALPHA = 20, 3, 0.5
PK.PREVIEW_CASE = 0.40     -- faint dark casing on preview rings
PK.PREVIEW_MAX = 80
PK.PULSE_TICK = 0.14       -- optional pulse; uses a timer, off by default (same rules as the live arrow)
PK.TAG_DX, PK.TAG_DY = 7, 9 -- number tag offset from the diamond
PK.GLYPH_SIZES = { 4, 5.5, 7 }
PK.GLYPH_ALPHA = { 0.70, 0.88, 1 }

local function hex(c)
    return string.format("%02x%02x%02x", math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
end

function PK.maxRoutes()
    return NAV.num("pickerRoutes", 1, 5)
end

-- Every spawn of one NPC or object, as { map, x, y } fractions.
function PK.spawnPoints(spawns, out, cap)
    local A = QuestieFeedAdapter
    out = out or {}
    cap = cap or 200
    if type(spawns) ~= "table" or type(A.UiMapForArea) ~= "function" then
        return out
    end
    for areaID, list in pairs(spawns) do
        local uiMap = pcallVal(A.UiMapForArea, asNumber(areaID))
        if uiMap and type(list) == "table" then
            for _, p in ipairs(list) do
                if #out >= cap then
                    return out
                end
                local px = type(p) == "table" and asNumber(p[1])
                local py = type(p) == "table" and asNumber(p[2])
                if px and py and px >= 0 and py >= 0 then
                    local map, x, y = normalizePoint(uiMap, px / 100, py / 100)
                    if map then
                        out[#out + 1] = { map = map, x = x, y = y, area = asNumber(areaID) }
                    end
                end
            end
        end
    end
    return out
end

local function idList(v)
    if type(v) == "table" then
        return v
    end
    local id = asNumber(v)
    return id and { id } or {}
end

-- Spawns of every NPC and object in a startedBy / finishedBy field, and a name.
function PK.actorPoints(by)
    local A = QuestieFeedAdapter
    local out, name = {}, nil
    if type(by) ~= "table" then
        return out, nil
    end
    for _, id in pairs(idList(by[1])) do
        id = asNumber(id)
        if id then
            PK.spawnPoints(pcallVal(A.NpcField, id, "spawns"), out)
            name = name or public(pcallVal(A.NpcField, id, "name"))
        end
    end
    for _, id in pairs(idList(by[2])) do
        id = asNumber(id)
        if id then
            PK.spawnPoints(pcallVal(A.ObjectField, id, "spawns"), out)
            name = name or public(pcallVal(A.ObjectField, id, "name"))
        end
    end
    return out, type(name) == "string" and name or nil
end

-- What the click is about: stage, destination points, source, and (questing only)
-- the finisher spot used by the "on the way to turn-in" candidate.
function PK.targets(row, lane)
    local A = QuestieFeedAdapter
    local qid = asNumber(row.questID)
    local title = tostring(row.title or ("Quest " .. tostring(qid)))
    local logRow = (row.turnin and type(row.row) == "table") and row.row or row
    local t = { qid = qid, title = title, points = {} }
    -- A click in the Pick Up lane is always a giver run, even if the row also
    -- looks like a turn-in.
    if lane == "pick" or row.available then
        t.stage, t.noun = "pickup", "giver spot"
        local pts, name = PK.actorPoints(pcallVal(A.Field, qid, "startedBy"))
        t.points, t.source, t.who = pts, "Questie giver spawns", name
        if #pts == 0 then
            local s = NAV.pickupStop(qid, title)
            if s then
                t.points, t.source = { s }, s.source
            end
        end
    elseif row.turnin or questReadyForTurnIn(logRow) then
        t.stage, t.noun = "turnin", "turn-in spot"
        local pts, name = PK.actorPoints(pcallVal(A.Field, qid, "finishedBy"))
        t.points, t.source, t.who = pts, "Questie turn-in spawns", name
        if #pts == 0 then
            local s = NAV.turnInStop(qid, title)
            if s then
                t.points, t.source = { s }, s.source
            end
        end
        -- The finisher's name and area for the prompt, even when the spot came from ForeverDB.
        local okF, fin = pcall(NAV.finisher, qid)
        if okF and type(fin) == "table" then
            t.who = t.who or fin.name
            t.whoArea = fin.area
            for _, pt in ipairs(t.points) do
                pt.area = pt.area or fin.area
            end
        end
    else
        t.stage, t.noun = "questing", "cluster"
        local objs = type(logRow.objectives) == "table" and logRow.objectives or {}
        for n, o in ipairs(objs) do
            if not o.finished then
                local okA, pts, src, info = pcall(A.ObjectivePoints, qid, n, o.text, #objs)
                if okA and type(pts) == "table" and #pts > 0 then
                    t.points, t.source, t.objNum, t.objText = pts, src, n, o.text
                    t.objCls, t.objFrom = info and info.cls, info and info.from
                    break
                end
                local okQ, s = pcall(qfSeenStop, qid, false, n, title)
                if okQ and s then
                    t.points, t.source, t.objNum, t.objText = { { map = s.map, x = s.x, y = s.y } }, "ForeverDB qfSeen objective", n, o.text
                    t.objCls, t.objFrom = nil, nil
                    break
                end
            end
        end
        if #t.points == 0 then
            local okP, s = pcall(questMapPoiStop, qid, title)
            if okP and s then
                t.points, t.source = { { map = s.map, x = s.x, y = s.y } }, "game quest map"
            end
        end
        local fin = NAV.turnInStop(qid, title)
        if fin then
            t.finish = { map = fin.map, x = fin.x, y = fin.y, title = fin.title }
            local okF, who = pcall(NAV.finisher, qid)
            if okF and type(who) == "table" then
                t.finish.who, t.finish.area = who.name, who.area
            end
        end
    end
    return t
end

-- Group points that lie within CLUSTER_YARDS of a group's first point.
function PK.cluster(points, here)
    local groups = {}
    for _, p in ipairs(points) do
        local g
        for _, c in ipairs(groups) do
            local d = NAV.yards(c.seed, p)
            if d then
                if d <= PK.CLUSTER_YARDS then
                    g = c
                    break
                end
            elseif c.seed.map == p.map and math.abs(c.seed.x - p.x) < 0.03 and math.abs(c.seed.y - p.y) < 0.03 then
                g = c
                break
            end
        end
        if not g then
            g = { seed = p, pts = {} }
            groups[#groups + 1] = g
        end
        g.pts[#g.pts + 1] = p
    end
    for _, g in ipairs(groups) do
        local sx, sy, n = 0, 0, 0
        for _, p in ipairs(g.pts) do
            if p.map == g.seed.map then
                sx, sy, n = sx + p.x, sy + p.y, n + 1
            end
        end
        local cx, cy = sx / math.max(n, 1), sy / math.max(n, 1)
        local best, bd
        for _, p in ipairs(g.pts) do
            if p.map == g.seed.map then
                local d = (p.x - cx) ^ 2 + (p.y - cy) ^ 2
                if not bd or d < bd then
                    best, bd = p, d
                end
            end
        end
        best = best or g.seed
        g.dest = { map = best.map, x = best.x, y = best.y, area = best.area }
        g.count = #g.pts
        g.dist = here and NAV.yards(here, g.dest) or nil
    end
    return groups
end

local function byDistance(a, b)
    if a.dist and b.dist then
        return a.dist < b.dist
    end
    if a.dist then
        return true
    end
    if b.dist then
        return false
    end
    return a.count > b.count
end

-- Turn groups into at most maxN labelled candidates. Never picks one for the player.
function PK.candidates(t, here, maxN)
    local groups = PK.cluster(t.points, here)
    local out, used = {}, {}
    local function add(g, label, stops)
        if g and #out < maxN then
            out[#out + 1] = { group = g, label = label, stops = stops }
        end
    end
    if #groups == 0 then
        return out
    end
    local near = {}
    for _, g in ipairs(groups) do
        near[#near + 1] = g
    end
    table.sort(near, byDistance)
    if #groups == 1 then
        add(groups[1], "only known " .. t.noun, { groups[1].dest })
        out[#out].only = true
    else
        local first = near[1]
        local dense = first
        for _, g in ipairs(groups) do
            if g.count > dense.count then
                dense = g
            end
        end
        if t.stage == "questing" and dense == first then
            add(first, "nearest cluster, also densest (" .. tostring(first.count) .. " spawns)", { first.dest })
        else
            add(first, "nearest " .. t.noun, { first.dest })
        end
        used[first] = true
        if t.stage == "questing" and not used[dense] then
            add(dense, "densest cluster (" .. tostring(dense.count) .. " spawns)", { dense.dest })
            used[dense] = true
        end
    end
    if t.stage == "questing" and t.finish and #out < maxN then
        local best, bestCost
        for _, g in ipairs(groups) do
            local a = g.dist
            local b = NAV.yards(g.dest, t.finish)
            if a and b and (not bestCost or a + b < bestCost) then
                best, bestCost = g, a + b
            end
        end
        if best then
            add(best, "on the way to turn-in", { best.dest, t.finish })
            out[#out].viaTurnIn = true
        end
    end
    for i = 2, #near do
        if not used[near[i]] then
            used[near[i]] = true
            add(near[i], "next nearest " .. t.noun, { near[i].dest })
        end
    end
    return out
end

-- Approximate compass direction from here to p. Same map: map axes (x east, y south).
function PK.bearing(here, p)
    if here and p and here.map ~= p.map and NAV.G and NAV.G.sameZone(here, p) then
        local d = NAV.G.compass(here, p) -- a subzone map to its parent: convert through the world
        return d
    end
    if not (here and p and here.map == p.map) then
        return nil
    end
    local dx, dy = p.x - here.x, here.y - p.y
    if math.abs(dx) < 0.002 and math.abs(dy) < 0.002 then
        return "here"
    end
    local deg = math.deg(math.atan2(dx, dy)) % 360
    local names = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
    return names[(math.floor((deg + 22.5) / 45) % 8) + 1]
end

-- "other continent: The Barrens" when the stop is on another continent than the player
-- (distances and straight lines do not exist across the sea), else nil.
function PK.farText(here, stop)
    if not (here and stop) then
        return nil
    end
    NAV.fillWorld(here)
    NAV.fillWorld(stop)
    local far = here.wi ~= nil and stop.wi ~= nil and here.wi ~= stop.wi
    if not far then
        -- No world position for one of them: compare the continents the maps belong to.
        local a, b = PK.continentOf(here.map), PK.continentOf(stop.map)
        far = a ~= nil and b ~= nil and a ~= b
    end
    if far then
        local name = ZF.mapName(stop.map)
        return "other continent" .. (name and (": " .. name) or "")
    end
    return nil
end

-- The continent map a map sits under (map type 2), or nil when the game does not say.
function PK.continentOf(map)
    local m = tonumber(map)
    for _ = 1, 8 do
        local info = m and C_Map and C_Map.GetMapInfo and pcallVal(C_Map.GetMapInfo, m)
        if type(info) ~= "table" then
            return nil
        end
        if info.mapType == 2 then
            return m
        end
        local parent = tonumber(info.parentMapID)
        if not parent or parent == 0 then
            return nil
        end
        m = parent
    end
    return nil
end

-- The stops of a candidate as the guide takes them: verb, who and area for the step line.
function PK.stopsFor(t, cand)
    local stops = {}
    for k, s in ipairs(cand.stops) do
        local label = (k == #cand.stops and cand.viaTurnIn) and (t.title .. " (turn in)") or (t.title .. " (" .. cand.label .. ")")
        local lastTurn = (k == #cand.stops and cand.viaTurnIn)
        stops[#stops + 1] = {
            map = s.map, x = s.x, y = s.y, title = label,
            verb = (t.stage == "turnin" or lastTurn) and "turnin" or (t.stage == "pickup") and "pickup" or "go",
            who = lastTurn and s.who or ((t.stage ~= "questing") and t.who or t.objFrom),
            area = s.area or (t.stage == "turnin" and t.whoArea or nil),
        }
    end
    return stops
end

-- What a route row says: the next step, then how far when that is known. Never a bare
-- "unknown": another zone says "Head to <zone>", another continent says so, and with no
-- distance at all the row is just the step.
function PK.rowText(t, cand, here)
    local stops = PK.stopsFor(t, cand)
    local first = stops[1]
    local step
    if NAV.G and NAV.G.stepLine then
        step = NAV.G.stepLine({ title = t.title, qid = t.qid, objFrom = t.objFrom }, first)
    else
        step = tostring(t.title)
    end
    local label = PK.shortLabel(cand)
    local yd = here and PK.legYards(here, cand.stops)
    local dist
    if yd then
        local dir = PK.bearing(here, cand.stops[1])
        dist = string.format("~%.1f min straight-line", yd / ZF.RUN_YARDS_PER_MIN) .. (dir and (", " .. dir) or "")
    else
        dist = PK.farText(here, cand.stops[1])
        if not dist and here and first and not (NAV.G and NAV.G.sameZone(here, first)) then
            dist = "Head to " .. (NAV.G and (NAV.G.where(first)) or ZF.mapName(first.map) or "the next zone")
        end
    end
    return (label ~= "" and (label .. ": ") or "") .. step .. (dist and (" - " .. dist) or "")
end

function PK.legYards(here, stops)
    local total, prev = 0, here
    for _, s in ipairs(stops) do
        local d = prev and NAV.yards(prev, s)
        if not d then
            return nil
        end
        total = total + d
        prev = s
    end
    return total
end

-- ---------------------------------------------------------------- drawing
function PK.map()
    local W = rawget(_G, "WorldMapFrame")
    if type(W) ~= "table" then
        return nil
    end
    return W
end

-- OpenMap (the seamless world map addon) offers a read-only OpenMapAPI. Major 1, version 2
-- and up has IsStitched, CanvasFromWorldPos and ArtTopLevel. Read on every draw (stitching
-- can be turned on or off at any time). Returns the API only while the stitched map shows.
function PK.openMap()
    local api = rawget(_G, "OpenMapAPI")
    if type(api) ~= "table" or api.major ~= 1 or (tonumber(api.version) or 0) < 2 then
        return nil
    end
    if type(api.IsStitched) ~= "function" then
        return nil
    end
    local ok, on = pcall(api.IsStitched)
    if not ok or on ~= true then
        return nil
    end
    return api
end

-- Canvas fractions for a game point on OpenMap's stitched canvas, or nil.
-- WorldFromMap takes uiMap fractions (the same space our points use); MapFromWorld
-- puts them on the map the canvas is tied to. CanvasFromWorldPos wants continent
-- 0 or 1 plus world yards, so this path does not use it.
function PK.stitched(api, p)
    if not (api and PK.stitchMode and type(api.WorldFromMap) == "function" and type(api.MapFromWorld) == "function") then
        return nil
    end
    local W = PK.map()
    local shown = W and W.GetMapID and pcallVal(W.GetMapID, W)
    if not (p and p.map and p.x and p.y and shown) then
        return nil
    end
    local ok, u, v = pcall(api.WorldFromMap, p.map, p.x, p.y)
    u, v = ok and public(u), ok and public(v)
    if type(u) ~= "number" or type(v) ~= "number" or u ~= u or v ~= v then
        return nil
    end
    local okC, cx, cy = pcall(api.MapFromWorld, shown, u, v)
    cx, cy = okC and public(cx), okC and public(cy)
    if type(cx) ~= "number" or type(cy) ~= "number" or cx ~= cx or cy ~= cy then
        return nil
    end
    return cx, cy
end

-- Prove the stitched path by placing the middle of the shown map: on the stitched
-- canvas that map keeps its own 0..1 fractions, so a good result lands near
-- (0.5, 0.5). A miss turns the stitched path off for this draw.
function PK.calibrateStitch()
    PK.stitchMode = nil
    local api = PK.openMap()
    local W = PK.map()
    local shown = api and W and W.GetMapID and pcallVal(W.GetMapID, W)
    if not shown then
        return nil
    end
    PK.stitchMode = "map"
    local cx, cy = PK.stitched(api, { map = shown, x = 0.5, y = 0.5 })
    if cx and math.abs(cx - 0.5) < 0.02 and math.abs(cy - 0.5) < 0.02 then
        return api
    end
    PK.stitchMode = nil
    return nil
end

-- Map fractions of p on the map the world map is showing, or nil. On OpenMap's stitched
-- map (0.2.1) points a little past 0..1 are kept, because the stitched art carries on into
-- the neighbouring zones there. On the stock map, values outside 0..1 are dropped unless
-- keepPast is set (used to clip a path that enters from off the shown map).
function PK.toShown(p, keepPast)
    local W = PK.map()
    if not (W and p and W.GetMapID) then
        return nil
    end
    local shown = pcallVal(W.GetMapID, W)
    if not shown then
        return nil
    end
    local api = PK.stitchMode and PK.openMap()
    if api then
        local cx, cy = PK.stitched(api, p)
        if cx and cx >= PK.STITCH_MIN and cx <= PK.STITCH_MAX and cy >= PK.STITCH_MIN and cy <= PK.STITCH_MAX then
            return cx, cy
        end
    end
    if p.map == shown then
        return p.x, p.y
    end
    if not (C_Map and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then
        return nil
    end
    local cont, wpos = pcallVal(C_Map.GetWorldPosFromMapPos, p.map, CreateVector2D(p.x, p.y))
    if not (cont and wpos) then
        return nil
    end
    local _, mpos = pcallVal(C_Map.GetMapPosFromWorldPos, cont, wpos, shown)
    if type(mpos) ~= "table" or type(mpos.GetXY) ~= "function" then
        return nil
    end
    local x, y = pcallVal(mpos.GetXY, mpos)
    x, y = public(x), public(y)
    if type(x) == "number" and type(y) == "number" then
        -- keepPast: a path may start off this map (player in Elwynn, map showing
        -- Westfall) and still be clipped to the visible square and drawn.
        if keepPast or (x >= 0 and x <= 1 and y >= 0 and y <= 1) then
            return x, y
        end
    end
    return nil
end

-- Frame level for the preview layer: PK.LAYER_ABOVE over the canvas, and over the top of
-- OpenMap's stitched art when it reaches higher (its art covers ordinary pin levels).
function PK.wantLevel(canvas)
    local level = (canvas:GetFrameLevel() or 1) + PK.LAYER_ABOVE
    local api = PK.openMap()
    if api and type(api.ArtTopLevel) == "function" then
        local ok, top = pcall(api.ArtTopLevel)
        top = ok and asNumber(top) or nil
        if top and level <= top then
            level = top + 1
        end
    end
    return math.min(level, PK.LEVEL_CAP)
end

-- The preview layer on the map canvas. 0.2.1: follows the canvas if the map hands out a
-- new one, and re-checks its frame level on every call.
function PK.layer()
    local W = PK.map()
    local canvas = W and W.GetCanvas and pcallVal(W.GetCanvas, W)
    if not canvas then
        return PK.frame
    end
    local f = PK.frame
    if not f then
        f = CreateFrame("Frame", "QuestmeisterPickerLayer", canvas)
        f:SetAllPoints(canvas)
        -- Redraw as soon as the canvas gets its real size (0.2.0). Draw never resizes the layer.
        f:SetScript("OnSizeChanged", function()
            if PK.cands then
                PK.Draw()
            end
        end)
        PK.frame = f
    elseif f:GetParent() ~= canvas then
        f:SetParent(canvas)
        f:ClearAllPoints()
        f:SetAllPoints(canvas)
    end
    local level = PK.wantLevel(canvas)
    if level ~= PK.layerLevel then
        pcall(f.SetFrameLevel, f, level)
        PK.layerLevel = level
        log("picker: preview layer at frame level " .. tostring(level) .. (PK.openMap() and " (over OpenMap art)" or ""))
    end
    return f
end

-- Redraw when the map opens or changes map. Installed once, as soon as the map exists.
function PK.hookMap()
    local W = PK.map()
    if PK.hooked or not W then
        return
    end
    PK.hooked = true
    if W.HookScript then
        pcall(W.HookScript, W, "OnShow", function()
            PK.retries = 0
            PK.Draw()
            -- 0.2.1: candidates outlive the box, so opening the map brings the box back
            -- beside it (the pick stays reachable). Never opens or changes the map itself.
            if PK.cands and PK.target then
                PK.paintStrip()
            end
        end)
        pcall(W.HookScript, W, "OnHide", function()
            PK.refreshNote()
        end)
    end
    if hooksecurefunc and W.OnMapChanged then
        pcall(hooksecurefunc, W, "OnMapChanged", function()
            PK.retries = 0
            PK.Draw()
        end)
    end
end

function PK.hideDrawn()
    PK.hidePulse()
    for _, d in ipairs(PK.dots) do
        d.ring:Hide()
        d.core:Hide()
        if d.case then
            d.case:Hide()
        end
    end
    for _, b in ipairs(PK.pins) do
        b:Hide()
    end
end

-- Pooled textures for one route dot, centered on canvas fractions x, y.
local function takeDot(n)
    local f = PK.frame
    n.dot = n.dot + 1
    local d = PK.dots[n.dot]
    if not d then
        d = {
            case = f:CreateTexture(nil, "ARTWORK", nil, 0),
            ring = f:CreateTexture(nil, "ARTWORK", nil, 1),
            core = f:CreateTexture(nil, "ARTWORK", nil, 2),
        }
        PK.dots[n.dot] = d
    elseif not d.case then
        d.case = f:CreateTexture(nil, "ARTWORK", nil, 0)
    end
    return d, f
end

local function atPoint(tex, f, x, y, w, h)
    tex:ClearAllPoints()
    tex:SetPoint("CENTER", f, "TOPLEFT", x * w, -y * h)
end

-- Picked dot: slot-color fill with a 1 px dark ring (#0B0F14 at 85%).
function PK.bead(n, x, y, c, size, alpha)
    local d, f = takeDot(n)
    d.case:Hide()
    d.ring:SetTexture(PK.TEX_DOT)
    d.ring:SetVertexColor(PK.RING_COL[1], PK.RING_COL[2], PK.RING_COL[3], 0.85)
    d.ring:SetSize(size + PK.RING_W, size + PK.RING_W)
    atPoint(d.ring, f, x, y, n.w, n.h)
    d.ring:Show()
    d.core:SetTexture(PK.TEX_DOT)
    d.core:SetVertexColor(c[1], c[2], c[3], alpha)
    d.core:SetSize(size, size)
    atPoint(d.core, f, x, y, n.w, n.h)
    d.core:Show()
end

-- Preview: a 3 px hollow ring at 50% opacity, with a faint 40% dark casing.
function PK.hollow(n, x, y, c)
    local d, f = takeDot(n)
    local sz = PK.PREVIEW_DOT
    d.core:Hide()
    d.case:SetTexture(PK.TEX_RING)
    d.case:SetVertexColor(PK.RING_COL[1], PK.RING_COL[2], PK.RING_COL[3], PK.PREVIEW_CASE)
    d.case:SetSize(sz + 2, sz + 2)
    atPoint(d.case, f, x, y, n.w, n.h)
    d.case:Show()
    d.ring:SetTexture(PK.TEX_RING)
    d.ring:SetVertexColor(c[1], c[2], c[3], PK.PREVIEW_ALPHA)
    d.ring:SetSize(sz, sz)
    atPoint(d.ring, f, x, y, n.w, n.h)
    d.ring:Show()
end

-- Path length and sample helpers (screen pixels).
local function cumLen(pts, w, h)
    local cum = { 0 }
    for k = 2, #pts do
        local dx, dy = (pts[k].x - pts[k - 1].x) * w, (pts[k].y - pts[k - 1].y) * h
        cum[k] = cum[k - 1] + math.sqrt(dx * dx + dy * dy)
    end
    return cum
end

local function atDist(pts, cum, dist)
    if dist <= 0 then
        return pts[1].x, pts[1].y
    end
    for k = 2, #pts do
        if cum[k] >= dist - 1e-9 then
            local L = cum[k] - cum[k - 1]
            local u = L > 0 and ((dist - cum[k - 1]) / L) or 1
            return pts[k - 1].x + (pts[k].x - pts[k - 1].x) * u, pts[k - 1].y + (pts[k].y - pts[k - 1].y) * u
        end
    end
    return pts[#pts].x, pts[#pts].y
end

-- True when the path turns by more than about 20 degrees at b.
local function isCorner(a, b, c, w, h)
    local x1, y1 = (b.x - a.x) * w, (b.y - a.y) * h
    local x2, y2 = (c.x - b.x) * w, (c.y - b.y) * h
    local l1, l2 = math.sqrt(x1 * x1 + y1 * y1), math.sqrt(x2 * x2 + y2 * y2)
    if l1 < 1 or l2 < 1 then
        return false
    end
    return (x1 * x2 + y1 * y2) / (l1 * l2) < 0.94
end

local function nearCorner(d, corners)
    for _, c in ipairs(corners) do
        if math.abs(d - c) < 0.8 then
            return true
        end
    end
    return false
end

-- Interior placements strictly between anchors a and b, in px along the path.
local function fillSeg(a, b, aCorner, bCorner, spacing)
    local L = b - a
    if L <= 1e-6 then
        return {}
    end
    local g0 = aCorner and (spacing * PK.CORNER_TIGHT) or spacing
    local g1 = bCorner and (spacing * PK.CORNER_TIGHT) or spacing
    if L < g0 + g1 then
        if L >= PK.DOT_STEP_MIN * 2 and L >= 20 then
            return { (a + b) / 2 }
        end
        return {}
    end
    local nmid = math.max(0, math.floor((L - g0 - g1) / spacing + 0.5)) + 1
    if nmid == 1 then
        local pos = a + g0 + (L - g0 - g1) / 2
        if pos - a >= PK.DOT_STEP_MIN and b - pos >= PK.DOT_STEP_MIN then
            return { pos }
        end
        return {}
    end
    local s = (L - g0 - g1) / (nmid - 1)
    while nmid > 1 and s < PK.DOT_STEP_MIN do
        nmid = nmid - 1
        if nmid == 1 then
            local pos = a + g0 + math.max(0, L - g0 - g1) / 2
            if pos - a >= PK.DOT_STEP_MIN and b - pos >= PK.DOT_STEP_MIN then
                return { pos }
            end
            return {}
        end
        s = (L - g0 - g1) / (nmid - 1)
    end
    local out = {}
    for i = 0, nmid - 1 do
        out[#out + 1] = a + g0 + i * s
    end
    return out
end

local function mergeDots(ds, corners)
    if #ds == 0 then
        return ds
    end
    local out = { ds[1] }
    for i = 2, #ds do
        local x = ds[i]
        if x - out[#out] < PK.DOT_MERGE then
            local prev = out[#out]
            local prevC, thisC = nearCorner(prev, corners), nearCorner(x, corners)
            if thisC and not prevC then
                out[#out] = x
            elseif not thisC and not prevC then
                out[#out] = 0.5 * (prev + x)
            end
            -- else keep the existing corner
        else
            out[#out + 1] = x
        end
    end
    return out
end

-- Clip one segment to the axis-aligned square [lo, hi].
local function clipSeg(ax, ay, bx, by, lo, hi)
    local dx, dy = bx - ax, by - ay
    local u0, u1 = 0, 1
    local function tick(p, q)
        if math.abs(p) < 1e-12 then
            return q >= -1e-12
        end
        local r = q / p
        if p < 0 then
            if r > u1 then
                return false
            end
            if r > u0 then
                u0 = r
            end
        else
            if r < u0 then
                return false
            end
            if r < u1 then
                u1 = r
            end
        end
        return true
    end
    if not tick(-dx, ax - lo) or not tick(dx, hi - ax) or not tick(-dy, ay - lo) or not tick(dy, hi - ay) then
        return nil
    end
    if u0 > u1 then
        return nil
    end
    return ax + u0 * dx, ay + u0 * dy, ax + u1 * dx, ay + u1 * dy
end

-- Visible pieces of a path (canvas fractions) inside [lo, hi], default the stock map 0..1.
function PK.clipPieces(pts, lo, hi)
    lo, hi = lo or 0, hi or 1
    local pieces, cur = {}, {}
    local function flush()
        if #cur >= 2 then
            pieces[#pieces + 1] = cur
        end
        cur = {}
    end
    local function add(x, y)
        local last = cur[#cur]
        if not last or math.abs(last.x - x) > 1e-6 or math.abs(last.y - y) > 1e-6 then
            cur[#cur + 1] = { x = x, y = y }
        end
    end
    for k = 2, #pts do
        local x1, y1, x2, y2 = clipSeg(pts[k - 1].x, pts[k - 1].y, pts[k].x, pts[k].y, lo, hi)
        if x1 then
            add(x1, y1)
            add(x2, y2)
        else
            flush()
        end
    end
    flush()
    return pieces
end

-- Sample a path (canvas fractions) into dots. Re-run on every redraw so spacing
-- stays in screen pixels as the map is zoomed or resized.
-- Picked: 14 px target, min 10, cap about 60 (spacing grows), a dot on every
-- path corner with 0.75x gaps on either side, merge under 6 px, first dot 16 px
-- ahead of the player, last 10 px before the diamond. Size 4 to 7 px, fill alpha
-- 35% to 100% over the first quarter.
-- Preview: 20 px, 3 px hollow, 50% opacity, no growth or fade.
function PK.placeDots(pts, w, h, picked)
    if #pts < 2 or not (w and h and w > 0 and h > 0) then
        return {}
    end
    local cum = cumLen(pts, w, h)
    local total = cum[#cum]
    if total <= 0 then
        return {}
    end
    local d0, d1 = PK.DOT_START, total - PK.DOT_END
    if d1 <= d0 then
        -- Short and Direct legs must still draw dots: a Sentinel Hill giver can sit
        -- well under 26 px from the player on the zone map. Shrink the usual 16/10 px
        -- margins, or place one dot in the middle of a very short hop.
        if total < 2 then
            return {}
        end
        if total < PK.DOT_STEP_MIN then
            local x, y = atDist(pts, cum, total / 2)
            local size = picked and ((PK.DOT_MIN + PK.DOT_BIG) / 2) or PK.PREVIEW_DOT
            local alpha = picked and 1 or PK.PREVIEW_ALPHA
            return { { x = x, y = y, size = size, alpha = alpha, along = total / 2 } }, { step = total, d0 = 0, d1 = total, total = total }
        end
        d0 = math.min(PK.DOT_START, total * 0.25)
        d1 = math.max(total - PK.DOT_END, total * 0.75)
        if d1 - d0 < PK.DOT_STEP_MIN then
            d0, d1 = total * 0.25, total * 0.75
        end
    end
    if not picked then
        local step = PK.PREVIEW_STEP
        local nfit = math.floor((d1 - d0) / step + 1e-6) + 1
        if nfit > PK.PREVIEW_MAX then
            step = (d1 - d0) / math.max(1, PK.PREVIEW_MAX - 1)
        end
        local out = {}
        local d = d0
        while d <= d1 + 1e-6 do
            local x, y = atDist(pts, cum, d)
            out[#out + 1] = { x = x, y = y, size = PK.PREVIEW_DOT, alpha = PK.PREVIEW_ALPHA, along = d }
            d = d + step
        end
        return out, { step = step, d0 = d0, d1 = d1, total = total }
    end
    local function cornersOf()
        local corners = {}
        for k = 2, #pts - 1 do
            if isCorner(pts[k - 1], pts[k], pts[k + 1], w, h) then
                local a = cum[k]
                if d0 + 4 < a and a < d1 - 4 then
                    corners[#corners + 1] = a
                end
            end
        end
        return corners
    end
    local function place(spacing)
        local corners = cornersOf()
        local anchors, flags = { d0 }, { false }
        for _, c in ipairs(corners) do
            anchors[#anchors + 1] = c
            flags[#flags + 1] = true
        end
        anchors[#anchors + 1] = d1
        flags[#flags + 1] = false
        local ds = { d0 }
        for i = 1, #anchors - 1 do
            local mid = fillSeg(anchors[i], anchors[i + 1], flags[i], flags[i + 1], spacing)
            for _, v in ipairs(mid) do
                ds[#ds + 1] = v
            end
            ds[#ds + 1] = anchors[i + 1]
        end
        ds = mergeDots(ds, corners)
        local kept = {}
        for _, d in ipairs(ds) do
            if d >= d0 - 0.1 and d <= d1 + 0.1 then
                kept[#kept + 1] = d
            end
        end
        return kept, corners, spacing
    end
    local spacing = PK.DOT_STEP
    local ds, corners = place(spacing)
    while #ds > PK.DOT_MAX and spacing < 400 do
        spacing = spacing + 0.25
        ds, corners = place(spacing)
    end
    local usable = d1 - d0
    local out = {}
    for _, dist in ipairs(ds) do
        local t = usable > 0 and ((dist - d0) / usable) or 0
        local x, y = atDist(pts, cum, dist)
        out[#out + 1] = {
            x = x, y = y,
            size = PK.DOT_MIN + (PK.DOT_BIG - PK.DOT_MIN) * t,
            alpha = PK.FADE_FROM + (1 - PK.FADE_FROM) * math.min(1, t / PK.FADE_OVER),
            along = dist,
            corner = nearCorner(dist, corners),
        }
    end
    return out, { step = spacing, d0 = d0, d1 = d1, total = total, corners = corners }
end

-- Dots only, no stroke. pts are canvas fractions, from the player out. Returns
-- the number of path legs. On a pick, unpicked routes are hidden (no fade timer).
function PK.dotPath(n, pts, c, picked)
    local placed = PK.placeDots(pts, n.w, n.h, picked)
    for _, p in ipairs(placed) do
        if picked then
            PK.bead(n, p.x, p.y, c, p.size, p.alpha)
            p.slot = n.dot
        else
            PK.hollow(n, p.x, p.y, c)
        end
    end
    if picked then
        PK.pulseDots, PK.pulseColor, PK.pulseWH = placed, c, { n.w, n.h }
    end
    return #pts - 1
end

-- Three-dot glyph (small, medium, large, in the route color) to the left of a
-- route number, for the active bar and the chooser rows.
function PK.makeGlyph(parent)
    local g = CreateFrame("Frame", nil, parent)
    g:SetSize(22, 9)
    local x = 1
    g.bits = {}
    for i = 1, 3 do
        local sz = PK.GLYPH_SIZES[i]
        local ring = g:CreateTexture(nil, "ARTWORK", nil, 1)
        ring:SetTexture(PK.TEX_DOT)
        ring:SetSize(sz + 2, sz + 2)
        ring:SetPoint("LEFT", g, "LEFT", x - 1, 0)
        ring:SetVertexColor(PK.RING_COL[1], PK.RING_COL[2], PK.RING_COL[3], 0.85)
        local core = g:CreateTexture(nil, "ARTWORK", nil, 2)
        core:SetTexture(PK.TEX_DOT)
        core:SetSize(sz, sz)
        core:SetPoint("CENTER", ring, "CENTER")
        g.bits[i] = { ring = ring, core = core, a = PK.GLYPH_ALPHA[i] }
        x = x + sz + 2
    end
    g.SetColor = function(self, c)
        for _, b in ipairs(self.bits) do
            b.core:SetVertexColor(c[1], c[2], c[3], b.a)
        end
    end
    return g
end

-- Optional pulse: one brighter, slightly larger dot that steps along the picked
-- route every 0.14 s. Uses a repeating timer, so it is off by default, same
-- rules as the live arrow (Ed has not ruled on timers yet).
function PK.hidePulse()
    local p = PK.pulse
    if not p then
        return
    end
    p.glow:Hide()
    p.halo:Hide()
    p.ring:Hide()
    p.core:Hide()
    p.lit:Hide()
    if PK.pulseHide then
        local d = PK.dots[PK.pulseHide]
        if d then
            if d.ring then
                d.ring:Show()
            end
            if d.core then
                d.core:Show()
            end
        end
        PK.pulseHide = nil
    end
end

function PK.stopPulse()
    if PK.pulseTicker then
        PK.pulseTicker:Cancel()
        PK.pulseTicker = nil
    end
    PK.hidePulse()
end

local function ensurePulse()
    if PK.pulse then
        return PK.pulse
    end
    local f = PK.frame
    if not f then
        return nil
    end
    local p = {}
    p.glow = f:CreateTexture(nil, "ARTWORK", nil, 3)
    p.glow:SetTexture(PK.TEX_DOT)
    p.halo = f:CreateTexture(nil, "ARTWORK", nil, 4)
    p.halo:SetTexture(PK.TEX_RING)
    p.ring = f:CreateTexture(nil, "ARTWORK", nil, 5)
    p.ring:SetTexture(PK.TEX_DOT)
    p.core = f:CreateTexture(nil, "ARTWORK", nil, 6)
    p.core:SetTexture(PK.TEX_DOT)
    p.lit = f:CreateTexture(nil, "ARTWORK", nil, 7)
    p.lit:SetTexture(PK.TEX_DOT)
    PK.pulse = p
    return p
end

function PK.showPulse()
    if not (NAV.on("navDotPulse") and PK.pulseDots and #PK.pulseDots > 0 and PK.frame) then
        PK.hidePulse()
        return
    end
    local list = PK.pulseDots
    local at = PK.pulseAt or 1
    if at < 1 or at > #list then
        at = 1
        PK.pulseAt = 1
    end
    PK.hidePulse()
    local q = list[at]
    local d = q.slot and PK.dots[q.slot]
    if d then
        d.ring:Hide()
        d.core:Hide()
        if d.case then
            d.case:Hide()
        end
        PK.pulseHide = q.slot
    end
    local p = ensurePulse()
    if not p then
        return
    end
    local f, c = PK.frame, PK.pulseColor or PK.COLORS[1]
    local w, h = PK.pulseWH[1], PK.pulseWH[2]
    local diam = q.size * 1.45
    p.glow:SetVertexColor(c[1], c[2], c[3], 0.18)
    p.glow:SetSize(diam + 16, diam + 16)
    atPoint(p.glow, f, q.x, q.y, w, h)
    p.glow:Show()
    p.halo:SetVertexColor(c[1], c[2], c[3], 0.75)
    p.halo:SetSize(diam + 8, diam + 8)
    atPoint(p.halo, f, q.x, q.y, w, h)
    p.halo:Show()
    p.ring:SetVertexColor(PK.RING_COL[1], PK.RING_COL[2], PK.RING_COL[3], 0.9)
    p.ring:SetSize(diam + 2.4, diam + 2.4)
    atPoint(p.ring, f, q.x, q.y, w, h)
    p.ring:Show()
    p.core:SetVertexColor(c[1], c[2], c[3], 1)
    p.core:SetSize(diam, diam)
    atPoint(p.core, f, q.x, q.y, w, h)
    p.core:Show()
    local lit = math.max(1.2, diam * 0.38)
    p.lit:SetVertexColor(1, 1, 1, 0.8)
    p.lit:SetSize(lit, lit)
    atPoint(p.lit, f, q.x, q.y, w, h)
    p.lit:Show()
end

function PK.stepPulse()
    if not (NAV.on("navDotPulse") and PK.chosen and PK.pulseDots and #PK.pulseDots > 0) then
        PK.stopPulse()
        return
    end
    local W = PK.map and PK.map()
    if not (W and W.IsShown and W:IsShown()) then
        return
    end
    PK.pulseAt = (PK.pulseAt or 0) + 1
    if PK.pulseAt > #PK.pulseDots then
        PK.pulseAt = 1
    end
    PK.showPulse()
end

function PK.armPulse()
    if not (NAV.on("navDotPulse") and PK.chosen and C_Timer and C_Timer.NewTicker) then
        return
    end
    if not PK.pulseTicker then
        PK.pulseTicker = C_Timer.NewTicker(PK.PULSE_TICK, function()
            PK.stepPulse()
        end)
    end
    if not PK.pulseAt then
        PK.pulseAt = 1
    end
    PK.showPulse()
end

function PK.setPulse(on)
    db().settings.navDotPulse = on and true or false
    if on then
        if PK.chosen then
            PK.armPulse()
        end
        NAV.P("route pulse on (uses a 0.14 s timer while a route is picked)")
    else
        PK.stopPulse()
        NAV.P("route pulse off")
    end
end

-- Direction B pin: a tiny diamond on the exact spot and the number in a tag offset up and
-- to the right on a short leader. Opaque backing under the number; above Questie's icons.
function PK.pin(i, x, y, c, cand)
    local f = PK.frame
    local picked = PK.chosen == i
    local b = PK.pins[i]
    if not b then
        b = CreateFrame("Button", nil, f)
        b:SetSize(16, 16)
        b.edge = b:CreateTexture(nil, "ARTWORK", nil, 1)
        b.edge:SetTexture(PK.TEX_DIAMOND)
        b.edge:SetPoint("CENTER")
        b.fill = b:CreateTexture(nil, "ARTWORK", nil, 2)
        b.fill:SetTexture(PK.TEX_DIAMOND)
        b.fill:SetPoint("CENTER")
        b.hole = b:CreateTexture(nil, "ARTWORK", nil, 3)
        b.hole:SetTexture(PK.TEX_DIAMOND)
        b.hole:SetPoint("CENTER")
        b.hole:SetVertexColor(PK.INK[1], PK.INK[2], PK.INK[3], 0.9)
        b.edge:SetVertexColor(PK.INK[1], PK.INK[2], PK.INK[3], 0.8)
        local tag = CreateFrame("Frame", nil, b)
        tag:SetSize(18, 16)
        tag:SetPoint("BOTTOMLEFT", b, "CENTER", PK.TAG_DX, PK.TAG_DY)
        tag.back = tag:CreateTexture(nil, "BACKGROUND")
        tag.back:SetAllPoints(tag)
        tag.back:SetColorTexture(PK.INK[1], PK.INK[2], PK.INK[3], 0.96)
        tag.lines = {}
        for k, spec in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 1 }, { "TOPLEFT", "BOTTOMLEFT", 1, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 1, nil } }) do
            local e = tag:CreateTexture(nil, "BORDER")
            e:SetPoint(spec[1], tag, spec[1])
            e:SetPoint(spec[2], tag, spec[2])
            if spec[3] then
                e:SetWidth(spec[3])
            else
                e:SetHeight(spec[4])
            end
            tag.lines[k] = e
        end
        tag.num = tag:CreateFontString(nil, "OVERLAY")
        tag.num:SetPoint("CENTER", tag, "CENTER", 0, 0)
        if not pcall(tag.num.SetFont, tag.num, PK.FONT, 12, "OUTLINE") then
            tag.num:SetFontObject(GameFontNormalSmall)
        end
        b.tag = tag
        if b.CreateLine then
            b.leader = b:CreateLine(nil, "ARTWORK")
            b.leader:SetThickness(1.2)
            b.leader:SetStartPoint("CENTER", b, 3, 3)
            b.leader:SetEndPoint("BOTTOMLEFT", tag, 0, 0)
        end
        b:RegisterForClicks("LeftButtonUp")
        b:SetScript("OnClick", function(self)
            PK.Pick(self.candNum)
            if NAV.Pop then
                NAV.Pop.Show(self)
            end
        end)
        b:SetScript("OnEnter", function(self)
            if GameTooltip and self.tip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(self.tip, 1, 1, 1, 1, true)
                GameTooltip:Show()
            end
        end)
        b:SetScript("OnLeave", function()
            if GameTooltip then
                GameTooltip:Hide()
            end
        end)
        PK.pins[i] = b
    end
    b.candNum = i
    local label = PK.candText(cand)
    b.tip = tostring(i) .. ". " .. (label ~= "" and label or tostring(PK.target and PK.target.title or "")) .. (PK.chosen and "" or "\nClick to pick this route.")
    local big = picked and 16 or 12
    b.edge:SetSize(big + 4, big + 4)
    b.fill:SetSize(big, big)
    b.fill:SetVertexColor(c[1], c[2], c[3], 1)
    b.hole:SetSize(picked and 5 or big - 5, picked and 5 or big - 5)
    for _, e in ipairs(b.tag.lines) do
        e:SetColorTexture(c[1], c[2], c[3], 1)
    end
    b.tag.num:SetText(tostring(i))
    if picked then
        b.tag.num:SetTextColor(1, 1, 1)
    else
        b.tag.num:SetTextColor(c[1], c[2], c[3])
    end
    if b.leader then
        b.leader:SetColorTexture(c[1], c[2], c[3], 0.9)
    end
    b:ClearAllPoints()
    b:SetPoint("CENTER", f, "TOPLEFT", x * f:GetWidth(), -y * f:GetHeight())
    b:SetFrameLevel(math.min(math.max(f:GetFrameLevel() + 10, PK.PIN_LEVEL_MIN), PK.LEVEL_CAP))
    b:Show()
end

-- Ask for another Draw shortly. Bounded, only while candidates exist, and only a
-- C_Timer.After (no OnUpdate). Never opens the map.
function PK.retryDraw()
    if PK.retryPending or not PK.cands then
        return
    end
    if PK.retries >= PK.RETRY_MAX then
        if not PK.retryLogged then
            PK.retryLogged = true
            log("picker: map layer still has zero size after " .. tostring(PK.RETRY_MAX) .. " tries; preview lines not drawn")
        end
        return
    end
    if not (C_Timer and C_Timer.After) then
        return
    end
    PK.retries = PK.retries + 1
    PK.retryPending = true
    local gen = PK.gen
    C_Timer.After(PK.RETRY_SECONDS, function()
        PK.retryPending = false
        if gen == PK.gen and PK.cands then
            PK.Draw()
        end
    end)
end

-- Draw every candidate (before a pick) or only the picked one (after).
-- Records how many legs were really drawn (PK.drawn of PK.drawWant) for the strip's note.
-- The picked route follows Questmeister's own path when the guide has one (NAV.G).
function PK.Draw()
    PK.drawn, PK.drawWant, PK.sizeZero = nil, nil, nil
    if not PK.cands then
        if PK.frame then
            PK.hideDrawn()
        end
        return
    end
    local W = PK.map()
    if not (W and W.IsShown and W:IsShown()) then
        PK.refreshNote()
        return
    end
    local layer = PK.layer()
    if not layer then
        PK.sizeZero = true
        PK.retryDraw()
        PK.refreshNote()
        return
    end
    local lw, lh = layer:GetWidth(), layer:GetHeight()
    if not (lw and lh and lw > 0 and lh > 0) then
        PK.hideDrawn()
        PK.sizeZero = true
        PK.retryDraw()
        PK.refreshNote()
        return
    end
    PK.retries = 0
    PK.retryLogged = nil
    PK.hideDrawn()
    if not PK.chosen then
        PK.stopPulse()
        PK.pulseDots, PK.pulseAt = nil, nil
    end
    PK.calibrateStitch()
    local here = NAV.playerPos()
    local n = { dot = 0, w = lw, h = lh }
    local want, drawn = 0, 0
    PK.offName = nil
    PK.stat = { w = lw, h = lh, here = here and true or false, pts = 0, pieces = 0, pins = 0, off = 0 }
    for i, cand in ipairs(PK.cands) do
        if not PK.chosen or PK.chosen == i then
            local c = PK.COLORS[i] or PK.COLORS[1]
            local picked = PK.chosen == i
            local route = cand.stops
            local G = NAV.G
            if picked and G and G.PathFor then
                route = G.PathFor(i) or route
            end
            want = want + #cand.stops
            local pts = {}
            if here then
                local hx, hy = PK.toShown(here, true)
                if hx then
                    pts[1] = { x = hx, y = hy }
                end
            end
            local lastX, lastY
            for _, s in ipairs(route) do
                local sx, sy = PK.toShown(s, true)
                if sx then
                    pts[#pts + 1] = { x = sx, y = sy }
                    lastX, lastY = sx, sy
                end
            end
            local lo, hi = 0, 1
            if PK.stitchMode then
                lo, hi = PK.STITCH_MIN, PK.STITCH_MAX
            end
            local pieces = PK.clipPieces(pts, lo, hi)
            PK.stat.pts = PK.stat.pts + #pts
            PK.stat.pieces = PK.stat.pieces + #pieces
            local put = 0
            for _, piece in ipairs(pieces) do
                if #piece >= 2 then
                    put = put + PK.dotPath(n, piece, c, picked)
                end
            end
            if put > 0 then
                drawn = drawn + #cand.stops
                if picked then
                    PK.armPulse()
                end
            end
            local dx, dy = PK.toShown(cand.stops[1])
            if dx then
                PK.pin(i, dx, dy, c, cand)
                PK.stat.pins = PK.stat.pins + 1
            elseif lastX then
                PK.pin(i, lastX, lastY, c, cand)
                PK.stat.pins = PK.stat.pins + 1
            else
                PK.stat.off = PK.stat.off + 1
                PK.offName = PK.offName or ZF.mapName(cand.stops[1].map)
            end
        end
    end
    PK.drawn, PK.drawWant = drawn, want
    PK.stat.placed = n.dot
    PK.refreshNote()
end

-- ---------------------------------------------------------------- route strip
-- 0.2.1 (Ed, Dec 4 2026, about 8:58 PM): the separate yellow chooser box is removed for good.
-- The numbered route options live in a compact strip at the bottom of the main Questmeister
-- frame, under the Pick Up and Questing lanes (they shrink while it shows), so a route can
-- be picked with the map closed. Map pins stay as a second way to pick. The strip never
-- opens the main frame or the map. Every text is one line, cut short with an ellipsis
-- inside the strip; the full note is in the strip's tooltip.
PK.STRIP_ROW = 16
PK.STRIP_EDGE = { 0.45, 0.45, 0.48 }
PK.STRIP_LANES = { "pick", "quest" }

function PK.oneLine(fs)
    if fs.SetWordWrap then
        fs:SetWordWrap(false)
    end
    if fs.SetMaxLines then
        fs:SetMaxLines(1)
    end
    return fs
end

function PK.ensureStrip()
    if PK.strip then
        return PK.strip
    end
    local T = NAV.TL
    local main = T and T.frame
    if not (main and T.lanes and T.lanes.pick and T.lanes.quest) then
        return nil
    end
    local s = CreateFrame("Frame", "QuestmeisterRouteStrip", main, BackdropTemplateMixin and "BackdropTemplate" or nil)
    s:SetWidth(T.COLW * 2 + T.GAP)
    s:SetHeight(60)
    s:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 14, T.FOOT)
    T.bd(s, 0.05, 0.05, 0.06, 0.95, PK.STRIP_EDGE[1], PK.STRIP_EDGE[2], PK.STRIP_EDGE[3], 0.9)
    if s.SetClipsChildren then
        s:SetClipsChildren(true)
    end
    s:EnableMouse(true)
    s:SetFrameStrata("FULLSCREEN_DIALOG")
    s:SetToplevel(true)
    s:SetScript("OnEnter", function(self)
        if GameTooltip and self.tip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.tip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    s:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    -- Small X: drops the routes and cancels Questmeister's Shortest Path route (PK.Cancel).
    local close = CreateFrame("Button", nil, s, "UIPanelCloseButton")
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", s, "TOPRIGHT", 0, 0)
    close:SetScript("OnClick", function()
        PK.Cancel()
    end)
    close:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Clear these routes and cancel Questmeister's Shortest Path route.", 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    close:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    s.title = PK.oneLine(T.fs(s, "GameFontNormal", 11, 0.95, 0.95, 0.95))
    s.title:SetPoint("TOPLEFT", s, "TOPLEFT", 8, -5)
    s.title:SetPoint("RIGHT", close, "LEFT", -4, 0)
    s.note = PK.oneLine(T.fs(s, "GameFontDisableSmall", 10, 0.6, 0.6, 0.6))
    s.note:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", 8, 5)
    s.note:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", -8, 5)
    s.rows = {}
    s:Hide()
    PK.strip = s
    return s
end

function PK.stripRow(s, i)
    local r = s.rows[i]
    if r then
        return r
    end
    local T = NAV.TL
    r = CreateFrame("Button", nil, s)
    r:SetHeight(PK.STRIP_ROW)
    r:RegisterForClicks("LeftButtonUp")
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(r)
    hl:SetColorTexture(1, 1, 1, 0.12)
    r.glyph = PK.makeGlyph(r)
    r.glyph:SetPoint("LEFT", r, "LEFT", 0, 0)
    r.badge = r:CreateTexture(nil, "ARTWORK")
    r.badge:SetSize(14, 14)
    r.badge:SetPoint("LEFT", r.glyph, "RIGHT", 4, 0)
    r.num = T.fs(r, "GameFontNormalSmall", 10, 0, 0, 0)
    r.num:SetPoint("CENTER", r.badge, "CENTER", 0, 0)
    r.num:SetJustifyH("CENTER")
    r.text = PK.oneLine(T.fs(r, "GameFontHighlightSmall", 10, 0.9, 0.9, 0.9))
    r.text:SetPoint("LEFT", r.badge, "RIGHT", 5, 0)
    r.text:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r:SetScript("OnClick", function(self)
        PK.Pick(self.candNum)
        if NAV.Pop then
            NAV.Pop.Show(self)
        end
    end)
    s.rows[i] = r
    return r
end

-- A candidate's label for the strip and pin tooltips. A lone option says nothing the
-- number does not ("only known giver spot"), so it gets no label.
-- The label a row shows before the step: the spawn count and the cluster talk are left out
-- ("nearest cluster, also densest (18 spawns)" says nothing the step does not), and the
-- first route, the nearest one, needs no label.
function PK.shortLabel(cand)
    local full = PK.candText(cand)
    if full == "" then
        return ""
    end
    local s = full:gsub("%s*%(%d+ spawns%)", "")
    if s:match("^nearest cluster") or s:match("^nearest ") then
        return ""
    end
    s = s:gsub("^densest cluster$", "Densest"):gsub("^next nearest cluster$", "Next nearest")
    return (s:gsub("^%l", string.upper))
end

function PK.candText(cand)
    if not cand or not PK.cands or #PK.cands <= 1 or cand.only then
        return ""
    end
    return tostring(cand.label or "")
end

-- Lanes over the strip end above it while it shows, and return to the footer after.
function PK.fitLanes(lift)
    local T = NAV.TL
    local main = T and T.frame
    if not (main and T.lanes) then
        return
    end
    for n, key in ipairs(PK.STRIP_LANES) do
        local p = T.lanes[key]
        if p then
            p:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 14 + (n - 1) * (T.COLW + T.GAP), T.FOOT + lift)
            if T.syncThumb then
                pcall(T.syncThumb, p)
            end
        end
    end
end

function PK.hideStrip()
    if PK.strip and PK.strip:IsShown() then
        PK.strip:Hide()
        PK.fitLanes(0)
    end
end

-- What the strip says about the previews. Claims lines only when they were drawn.
-- Says something only when a preview is missing; a full draw needs no note.
function PK.drawNote()
    local W = PK.map()
    if not (W and W.IsShown and W:IsShown()) then
        return ""
    end
    if PK.sizeZero then
        if PK.retries >= PK.RETRY_MAX then
            return "No map lines: reopen the map."
        end
        return "Map still sizing."
    end
    if PK.drawWant and (PK.drawn or 0) < PK.drawWant then
        if PK.offName then
            return PK.offName .. " is not on this map."
        end
        return "Some stops are off this map."
    end
    return ""
end

-- The strip's one-line note (short) and its tooltip (the details, including the source).
function PK.noteText()
    local t = PK.target
    local parts = {}
    if PK.sentText then
        parts[#parts + 1] = PK.sentText
    elseif not PK.chosen then
        parts[#parts + 1] = "Click a row or a map pin to go."
    end
    local d = PK.drawNote()
    if d ~= "" then
        parts[#parts + 1] = d
    end
    local line = table.concat(parts, " ")
    local tip = line .. "\nSource: " .. tostring(t and t.source or "?")
    return line, tip
end

function PK.refreshNote()
    local s = PK.strip
    if not (s and s:IsShown() and PK.target and PK.cands) then
        return
    end
    local txt, tip = PK.noteText()
    s.note:SetText(txt)
    s.tip = tip
end

-- Fill the strip from PK.target and PK.cands. Returns true when it is on screen.
function PK.paintStrip()
    local s = PK.ensureStrip()
    local t = PK.target
    if not (s and t and PK.cands) then
        return false
    end
    local here = NAV.playerPos()
    local stageText = ({ pickup = "pick up", questing = "objective", turnin = "turn in" })[t.stage] or t.stage
    s.title:SetText((PK.chosen and "Route picked for " or "Route for ") .. tostring(t.title) .. " (" .. tostring(stageText) .. "):")
    for _, r in ipairs(s.rows) do
        r:Hide()
    end
    local y = -22
    for i, cand in ipairs(PK.cands) do
        if not PK.chosen or PK.chosen == i then
            local r = PK.stripRow(s, i)
            r.candNum = i
            local c = PK.COLORS[i] or PK.COLORS[1]
            r.badge:SetColorTexture(c[1], c[2], c[3], 1)
            if r.glyph then
                r.glyph:SetColor(c)
            end
            r.num:SetText(tostring(i))
            local mark = (PK.chosen == i) and " |cff1eff00(picked)|r" or ""
            r.text:SetText(PK.rowText(t, cand, here) .. mark)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", s, "TOPLEFT", 8, y)
            r:SetPoint("TOPRIGHT", s, "TOPRIGHT", -8, y)
            r:Show()
            y = y - PK.STRIP_ROW
        end
    end
    local h = -y + 20
    s:SetHeight(h)
    s:Show()
    s:Raise()
    PK.fitLanes(h + 4)
    PK.refreshNote()
    return s:IsVisible() and true or false
end

-- ---------------------------------------------------------------- flow
-- Wipe everything a previous click left: the picker's own previews, pins, route strip and
-- state, the merged trip, and any Shortest Path Forever route owned by Questmeister (or by
-- the old Grokbot Connect optimizer). Never touches the world map frame. PK.Open sets the
-- new target and candidates AFTER this, so nothing new is lost.
function PK.ClearAll()
    PK.Clear()
    NAV.Clear(true) -- empties NAV.sel, routedSig, routedFirst and cancels the SPF route
    NAV.CancelSPF(PK.OLD_OWNER)
end

-- The quest's NPC or object has no known spot: say so by name, in chat and on the bar.
function PK.noLocation(t)
    local who = t.who
    if not who and t.qid then
        local okF, fin = pcall(NAV.finisher, t.qid)
        who = okF and type(fin) == "table" and fin.name or nil
    end
    local verb = (t.stage == "turnin") and "turn in" or (t.stage == "pickup") and "pick up" or "go"
    local line
    local obj = t.stage == "questing" and NAV.G and NAV.G.objective(t.qid)
    if obj then
        line = NAV.G.objectiveLine(obj, t.objFrom, nil) .. " (location unknown)."
    elseif who then
        line = string.format("Location of %s unknown (%s for %s).", who, verb, tostring(t.title))
    else
        line = string.format("No known location to %s %s.", verb, tostring(t.title))
    end
    NAV.P(line .. " Not inventing a route.")
    if NAV.Bar then
        NAV.Bar.Update({
            title = obj and NAV.G.objectiveLine(obj, t.objFrom, nil) or (who and ((t.stage == "turnin" and "Turn in to " or "Talk to ") .. who) or tostring(t.title)),
            quest = tostring(t.title), dist = "location unknown", tag = "NO LOCATION", progress = 0, color = { 0.6, 0.65, 0.72 },
            tip = line .. "\nNeither Questie nor ForeverDB has a spot for it yet.",
        }, true)
    end
    return line
end

function PK.Open(row, lane)
    local qid = type(row) == "table" and asNumber(row.questID)
    if not qid then
        return false
    end
    PK.ClearAll() -- before anything else, including the no-candidates return below
    local ok, t = pcall(PK.targets, row, lane)
    if not ok then
        log("picker error: " .. tostring(t))
        return false
    end
    local here = NAV.playerPos()
    local cands = PK.candidates(t, here, PK.maxRoutes())
    if #cands == 0 then
        PK.noLocation(t)
        return true
    end
    PK.target, PK.cands, PK.chosen, PK.sentText = t, cands, nil, nil
    -- 0.2.0: Questmeister never opens or switches the world map. The previews draw when
    -- the player opens the map (OnShow / OnMapChanged / canvas size hooks).
    PK.hookMap()
    PK.Draw()
    -- 0.2.1: the options show in the main frame's route strip; no separate box any more.
    local okStrip, shown = xpcall(PK.paintStrip, tostring)
    if not okStrip then
        print("|cff88ccffQuestmeister|r " .. tostring(shown))
    elseif not shown then
        NAV.P(tostring(#cands) .. " route" .. (#cands == 1 and "" or "s") .. " for " .. tostring(t.title) .. ". Open the Questmeister panel to pick one, or click a numbered pin on the map.")
    end
    PK.autoPick()
    return true
end

-- One route means nothing to choose between: start it now (Ed, Dec 5: a click on a turn-in
-- row should route him there). Several routes still wait for a pick. Off with pickerAutoOne.
-- Ed (Dec 5 2026): a click always gives a next step. One route starts at once; with several,
-- route 1 (the best) starts and the others stay listed to switch to (pickerAutoBest).
function PK.autoPick()
    if not (PK.cands and #PK.cands >= 1 and not PK.chosen) then
        return false
    end
    if #PK.cands == 1 and NAV.on("pickerAutoOne") or #PK.cands > 1 and NAV.on("pickerAutoBest") then
        PK.Pick(1)
        return true
    end
    return false
end

-- The next step of a quest that is now in the log (it was just accepted, an objective was
-- finished, or all are): build its route and start it, same colour and number as before.
-- Returns true when a step was started or shown, false when the quest is not in the log yet.
function PK.autoStep(qid, carry)
    local row = QM.liveQuestRow and QM.liveQuestRow(qid)
    if type(row) ~= "table" then
        return false, "not in the log"
    end
    row.questID = row.questID or qid
    local ok, t = pcall(PK.targets, row, nil)
    if not ok then
        return false, tostring(t)
    end
    local here = NAV.playerPos()
    local cands = PK.candidates(t, here, PK.maxRoutes())
    PK.ClearAll()
    if #cands == 0 then
        PK.noLocation(t)
        return true
    end
    PK.target, PK.cands, PK.chosen, PK.sentText = t, cands, nil, nil
    PK.Pick(1)
    return true
end

-- One click on a numbered row or map pin. 0.2.1: every click prints exactly one chat line,
-- PK.chosen is set only after Shortest Path Forever accepts the route, and a Lua error is
-- caught and printed instead of failing silently (script errors are hidden by default).
function PK.Pick(i)
    local ok, err = xpcall(function()
        PK.pickBody(i)
    end, function(e)
        local trace = type(debugstack) == "function" and debugstack(2, 3, 0) or ""
        return tostring(e) .. (trace ~= "" and ("\n" .. trace) or "")
    end)
    if not ok then
        NAV.P("pick failed with a Lua error, nothing sent: " .. tostring(err))
    end
end

function PK.pickBody(i)
    local n = tonumber(i)
    if not PK.cands or not PK.target then
        NAV.P("pick ignored: no routes are listed right now. Click the quest again.")
        return
    end
    local cand = n and PK.cands[n]
    if not cand then
        NAV.P("pick ignored: route " .. tostring(i) .. " is not in the list (" .. tostring(#PK.cands) .. " listed).")
        return
    end
    local t = PK.target
    if PK.chosen == n then
        NAV.P("route " .. tostring(n) .. " for " .. tostring(t.title) .. " is already picked and sent.")
        return
    end
    if PK.chosen then
        -- Switching routes: drop the guide for the old one, then start the new one.
        if NAV.G and NAV.G.Active() then
            NAV.G.Stop(true)
        end
        PK.chosen = nil
    end
    local stops = PK.stopsFor(t, cand)
    local head = "route " .. tostring(n) .. " for " .. tostring(t.title) .. " (" .. tostring(cand.label) .. "): "
    if NAV.on("navOwn") and NAV.G then
        -- Dec 5 2026: Questmeister guides the route itself (Guide.lua). Shortest Path Forever
        -- is not used for picks while this is on; turn navOwn off to hand picks to it.
        if next(NAV.sel) ~= nil then
            NAV.Clear(true)
        end
        NAV.CancelSPF()
        local started, why = NAV.G.Start(stops, {
            num = n, color = PK.COLORS[n] or PK.COLORS[1], title = t.title, qid = t.qid,
            stage = cand.viaTurnIn and "questing" or t.stage, source = t.source,
            objNum = t.objNum, objCls = t.objCls, objFrom = t.objFrom,
        })
        if started then
            PK.chosen = n
            PK.sentText = "Questmeister is guiding (" .. tostring(NAV.G.st and NAV.G.st.how or "?") .. ")."
        else
            PK.sentText = "Not started: " .. tostring(why) .. ". Nothing picked yet."
        end
    elseif not settingOn("shortestPathIntegration", false) then
        PK.sentText = "Not sent: own navigation is off and Shortest Path Forever integration is off (/questmeister options). Nothing picked yet."
    elseif not spfApi() then
        PK.sentText = "Not sent: Shortest Path Forever is not loaded. Nothing picked yet."
    else
        -- Explicit replace: the merged trip and any route Questmeister sent come off first.
        if next(NAV.sel) ~= nil then
            NAV.Clear(true)
        end
        NAV.CancelSPF()
        local accepted, why = Questmeister.RouteTo(#stops == 1 and stops[1] or stops)
        if accepted then
            PK.chosen = n
            NAV.spfOwnedBy = "picker"
            PK.sentText = "Sent to Shortest Path Forever."
        else
            PK.sentText = "Not sent, Shortest Path Forever refused it: " .. tostring(why or "no reason given") .. ". Nothing picked yet."
        end
    end
    if not (PK.chosen and NAV.on("navOwn") and NAV.G) then
        NAV.P(head .. PK.sentText)   -- the guide prints its own one-line next step
    end
    PK.Draw()
    PK.paintStrip()
    if PK.chosen then
        PK.showBar(true)
    end
end

-- Short source tag for the active bar.
function PK.sourceTag(src)
    src = tostring(src or "")
    if src:match("Questie") then
        return "Questie"
    elseif src:match("ForeverDB") then
        return "ForeverDB"
    elseif src:match("game") then
        return "Game map"
    end
    return ""
end

-- The docked active bar (NavBar.lua) for the picked route. Straight-line distance and
-- compass from here; Questmeister's guide (NAV.G) supplies path distance and progress.
function PK.barInfo()
    local i, t = PK.chosen, PK.target
    local cand = i and PK.cands and PK.cands[i]
    if not (cand and t) then
        return nil
    end
    local G = NAV.G
    if G and G.BarInfo then
        local info = G.BarInfo()
        if info then
            return info
        end
    end
    local here = NAV.playerPos()
    local yd = here and PK.legYards(here, cand.stops)
    local dir = here and PK.bearing(here, cand.stops[1])
    return {
        num = i,
        color = PK.COLORS[i] or PK.COLORS[1],
        title = t.title,
        dist = (yd and string.format("%d yd", yd) or "") .. (dir and (" " .. dir) or ""),
        tag = PK.sourceTag(t.source),
        progress = 0,
        tip = tostring(t.title) .. "\nSource: " .. tostring(t.source or "?"),
    }
end

function PK.showBar(fresh)
    local B = NAV.Bar
    if not B then
        return
    end
    local info = PK.barInfo()
    if info then
        B.Update(info, fresh)
    else
        B.Hide()
    end
end

-- Explicit cancel from the box's Clear button: drop the candidates and previews and take
-- the route Questmeister sent off Shortest Path Forever.
function PK.Cancel()
    local had = PK.cands ~= nil
    if NAV.Pop then
        NAV.Pop.Hide("cleared")
    end
    PK.Clear()
    NAV.CancelSPF(PK.OLD_OWNER)
    NAV.P(had and "picker cleared, guide stopped, any Shortest Path route Questmeister sent cancelled." or "picker was already empty; any Shortest Path route Questmeister sent cancelled.")
end

function PK.Clear()
    if NAV.G then
        NAV.G.Stop(true) -- the guide follows the picked route; no route, no guide
    end
    PK.gen = PK.gen + 1 -- drops any pending preview retry
    PK.retries, PK.retryPending, PK.retryLogged = 0, false, nil
    PK.cands, PK.chosen, PK.target, PK.sentText = nil, nil, nil, nil
    PK.drawn, PK.drawWant, PK.sizeZero = nil, nil, nil
    if NAV.Bar then
        NAV.Bar.Hide()
    end
    PK.stopPulse()
    PK.pulseDots, PK.pulseAt = nil, nil
    if PK.frame then
        PK.hideDrawn()
    end
    PK.hideStrip()
end

-- Options: picker on/off and how many routes (second column, under navigation).
function PK.BuildOptions(panel, x, y)
    local head = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    head:SetPoint("TOPLEFT", x, y)
    head:SetText("Route picker")
    y = y - 24
    local c = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    c:SetWidth(26)
    c:SetHeight(26)
    c:SetPoint("TOPLEFT", x, y)
    local l = c.Text or c:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    if not c.Text then
        l:SetPoint("LEFT", c, "RIGHT", 4, 0)
    end
    l:SetText("Click a quest to choose from routes")
    c:SetScript("OnClick", function(self)
        db().settings.pickerMode = self:GetChecked() and true or false
        if not db().settings.pickerMode then
            PK.Clear()
        end
    end)
    y = y - 30
    local lab = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    lab:SetPoint("TOPLEFT", x + 4, y - 4)
    lab:SetText("Routes drawn at once (1-5)")
    local ok, box = pcall(CreateFrame, "EditBox", "QuestmeisterPickerRoutesBox", panel, "InputBoxTemplate")
    if not ok or not box then
        box = CreateFrame("EditBox", "QuestmeisterPickerRoutesBox", panel)
        box:SetFontObject(ChatFontNormal)
    end
    box:SetWidth(30)
    box:SetHeight(20)
    box:SetPoint("LEFT", lab, "RIGHT", 10, 0)
    box:SetAutoFocus(false)
    box:SetMaxLetters(1)
    local function commit(self)
        local v = NAV.setNum("pickerRoutes", self:GetText(), 1, 5)
        self:SetText(tostring(v or PK.maxRoutes()))
    end
    box:SetScript("OnEnterPressed", function(self)
        commit(self)
        self:ClearFocus()
    end)
    box:SetScript("OnEditFocusLost", commit)
    -- Dec 5 2026: own navigation and the live arrow (Guide.lua).
    local function check(key, text, yy, after)
        local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
        cb:SetWidth(26)
        cb:SetHeight(26)
        cb:SetPoint("TOPLEFT", x, yy)
        local cl = cb.Text or cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        if not cb.Text then
            cl:SetPoint("LEFT", cb, "RIGHT", 4, 0)
        end
        cl:SetText(text)
        cb:SetScript("OnClick", function(self)
            db().settings[key] = self:GetChecked() and true or false
            if after then
                after(db().settings[key])
            end
        end)
        return cb
    end
    y = y - 30
    local own = check("navOwn", "Questmeister guides picked routes (off: Shortest Path Forever)", y)
    y = y - 28
    local arrow = check("navLiveArrow", "Live arrow (a timer runs while guiding)", y, function(on)
        if NAV.G then
            NAV.G.Command(on and "arrow on" or "arrow off")
        end
    end)
    y = y - 28
    local mini = check("navMinimap", "Route on the minimap (a timer runs while guiding)", y, function(on)
        if NAV.G then
            NAV.G.Command(on and "minimap on" or "minimap off")
        end
    end)
    y = y - 28
    local flights = check("navFlights", "Route through flight masters when the stop is in another zone", y)
    y = y - 28
    local popup = check("navPopup", "Next-step popup (beside what you click)", y, function(on)
        if not on and NAV.Pop then
            NAV.Pop.Hide("setting off")
        end
    end)
    y = y - 28
    local pulse = check("navDotPulse", "Route pulse (uses a timer while a route is picked; off by default)", y, function(on)
        PK.setPulse(on)
    end)
    return function()
        c:SetChecked(NAV.on("pickerMode"))
        box:SetText(tostring(PK.maxRoutes()))
        own:SetChecked(NAV.on("navOwn"))
        arrow:SetChecked(NAV.on("navLiveArrow"))
        mini:SetChecked(NAV.on("navMinimap"))
        flights:SetChecked(NAV.on("navFlights"))
        popup:SetChecked(NAV.on("navPopup"))
        pulse:SetChecked(NAV.on("navDotPulse"))
    end
end

-- Hooks: in picker mode a left click on a quest row opens the picker instead of
-- adding to the merged trip, and accepting a quest never auto-routes.
local baseRowClick = NAV.OnRowClick
function NAV.OnRowClick(btn, mouseButton)
    if NAV.on("pickerMode") and mouseButton ~= "RightButton" then
        local row = btn and btn.questRow
        if type(row) == "table" and asNumber(row.questID) then
            local handled = PK.Open(row, btn.laneKey)
            if NAV.Pop then
                NAV.Pop.Show(btn)   -- the next step, beside the row that was clicked
            end
            return handled
        end
    end
    return baseRowClick(btn, mouseButton)
end

local baseOnAccepted = NAV.OnAccepted
function NAV.OnAccepted(qid)
    if NAV.on("pickerMode") then
        return
    end
    return baseOnAccepted(qid)
end

PK.events = CreateFrame("Frame")
-- The world map may not exist when this file loads (it can be load-on-demand), so hook it
-- as soon as it does, without ever opening it.
for _, eventName in ipairs({ "QUEST_TURNED_IN", "QUEST_REMOVED", "ADDON_LOADED", "PLAYER_ENTERING_WORLD" }) do
    pcall(PK.events.RegisterEvent, PK.events, eventName)
end
PK.events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" or event == "PLAYER_ENTERING_WORLD" then
        PK.hookMap()
        return
    end
    if PK.target and asNumber(arg1) == PK.target.qid then
        PK.Clear()
    end
end)
pcall(PK.hookMap)

-- /questmeister navdebug: one or two chat lines Ed can quote when a route does not show.
function PK.Debug()
    local G = NAV.G
    local here = NAV.playerPos()
    local W = PK.map()
    local shown = W and W.GetMapID and pcallVal(W.GetMapID, W)
    local g = "guide off"
    if G and G.st then
        local st = G.st
        local stop = st.stops[st.idx]
        g = string.format("guide on %s, %d path point(s), stop %s %s %.1f,%.1f", tostring(st.how), #st.path,
            tostring(stop.title), tostring(stop.map), (stop.x or 0) * 100, (stop.y or 0) * 100)
    end
    local pl = here and string.format("%s %.1f,%.1f (%s)", tostring(here.map), here.x * 100, here.y * 100, tostring(NAV.posSource)) or "none"
    local st = PK.stat or {}
    print(string.format("|cff88ccffQuestmeister|r navdebug: %s; player %s; map shown %s %s canvas %sx%s stitch %s; routes %d picked %s",
        g, pl, tostring(shown), tostring(shown and ZF.mapName(shown) or "?"), tostring(st.w and math.floor(st.w) or "?"),
        tostring(st.h and math.floor(st.h) or "?"), tostring(PK.stitchMode), PK.cands and #PK.cands or 0, tostring(PK.chosen)))
    local shownDots, first = 0, nil
    for _, d in ipairs(PK.dots) do
        if d.core:IsShown() or (d.ring and d.ring:IsShown()) then
            shownDots = shownDots + 1
            first = first or d
        end
    end
    local fx, fy, fa, tex = "-", "-", "-", "-"
    local probe = first or PK.dots[1]
    if probe then
        local okP, _, _, _, ox, oy = pcall(probe.core.GetPoint, probe.core)
        if okP and ox then
            fx, fy = string.format("%.0f", ox), string.format("%.0f", oy)
        end
        local okC, _, _, _, a = pcall(probe.core.GetVertexColor, probe.core)
        if okC and a then
            fa = string.format("%.2f", a)
        end
        local okT, tx = pcall((first and first.core or probe.core).GetTexture, probe.core)
        tex = okT and tostring(tx) or "error"
    end
    local pinsShown = 0
    for _, b in ipairs(PK.pins) do
        if b:IsShown() then
            pinsShown = pinsShown + 1
        end
    end
    print(string.format("|cff88ccffQuestmeister|r navdebug: path points %s, pieces %s, dots placed %s, dots shown %s, first dot at %s,%s alpha %s, pins shown %s (off map %s), dot texture %s, pulse %s, minimap dots %s",
        tostring(st.pts), tostring(st.pieces), tostring(st.placed), shownDots, fx, fy, fa, pinsShown, tostring(st.off), tex,
        NAV.on("navDotPulse") and "on" or "off", NAV.MM and NAV.MM.summary and NAV.MM.summary() or "n/a"))
end

Questmeister.Picker = {
    Open = function(row)
        return PK.Open(row)
    end,
    Clear = function()
        PK.Clear()
    end,
    -- 0.2.1: for /run tests, for example /run Questmeister.Picker.Pick(1)
    Pick = function(i)
        PK.Pick(i)
    end,
    Cancel = function()
        PK.Cancel()
    end,
    Candidates = function()
        return PK.cands
    end,
    -- /run Questmeister.Picker.Lines() says what Questmeister has drawn on the map. Questmeister
    -- draws dots and numbered diamonds only, never a solid line: a line on the map is another addon's.
    Lines = function()
        local dots, pins = 0, 0
        for _, d in ipairs(PK.dots) do
            if d.core:IsShown() then
                dots = dots + 1
            end
        end
        for _, b in ipairs(PK.pins) do
            if b:IsShown() then
                pins = pins + 1
            end
        end
        print("|cff88ccffQuestmeister|r " .. dots .. " route dots and " .. pins .. " pins shown, " .. tostring(PK.cands and #PK.cands or 0) .. " route(s) listed, picked: " .. tostring(PK.chosen))
    end,
}
