-- Questmeister Picker.lua (new in the split).
local _, QM = ...
local NAV, ZF, asNumber, db, log = QM.NAV, QM.ZF, QM.asNumber, QM.db, QM.log
local normalizePoint, pcallVal, public, questMapPoiStop, questReadyForTurnIn = QM.normalizePoint, QM.pcallVal, QM.public, QM.questMapPoiStop, QM.questReadyForTurnIn
local settingOn = QM.settingOn

-- Route picker (Questmeister 0.1.0). Picker model, Dec 4 2026: clicking a Pick Up,
-- Questing or Turn In quest draws every candidate route on the world map at once and the
-- player chooses one. Nothing is auto-selected until the player picks.
--
-- Where the candidates come from (honest labels, no invented spots):
--   Questing: the first unfinished objective's spawn points (our compiled tables), grouped
--     into clusters. Candidates: nearest cluster, densest cluster, on the way to the
--     turn-in (cluster, then the finisher), then the next nearest clusters.
--   Pick Up / Turn In: every known spawn of the giver or finisher (our compiled tables), grouped the
--     same way. One known spot means one candidate, labelled "only known ...".
--   Each destination is a real spawn point (the member closest to its cluster's middle).
-- The map lines are straight-line previews from the player. After the pick, Questmeister's
-- own navigation plans and guides the actual walk.
-- Direction B (Dec 5 2026): routes are spaced dots only (no line). Numbered
-- pins are a small crisp black circle with a thin white ring and a red number,
-- using media/qm-circle. Drawn on the world map canvas; no libraries. The minimap
-- is not drawn on. The active route also shows in NavBar.lua.

local PK = { dots = {}, pins = {}, rows = {}, gen = 0, retries = 0 }
NAV.PK = PK
-- Preview retry: the map layer can have zero size on the frame the map opens.
PK.RETRY_MAX = 8
PK.RETRY_SECONDS = 0.25
-- 0.2.1: preview layer height above the map canvas, raised further over any stitched map art.
PK.LAYER_ABOVE = 500
PK.LEVEL_CAP = 9900
PK.LEVEL_FALLBACK = 2007
-- 0.2.1: on a stitched map, keep points up to one zone width past the shown map.
PK.STITCH_MIN, PK.STITCH_MAX = -1, 2
PK.CLUSTER_YARDS = 120
-- Map pins stay over other map icons (frame level 2016 to 2024).
PK.PIN_LEVEL_MIN = 2100
-- Direction B route slots (Dec 5 2026): cyan, white, green, violet, pink. No gold or
-- orange in routes (gold is the star's). The Same area bands keep their own.
PK.COLORS = {
    { 0.53, 0.80, 1.00 }, -- cyan
    { 1.00, 1.00, 1.00 }, -- white
    { 0.12, 1.00, 0.00 }, -- green
    { 0.80, 0.55, 1.00 }, -- violet
    { 1.00, 0.49, 0.71 }, -- pink #FF7EB6
}
-- Dots-only look (approved Dec 5 2026). Our own textures (media/).
PK.TEX_DOT = "Interface\\AddOns\\Questmeister\\media\\qm-dot"
PK.TEX_RING = "Interface\\AddOns\\Questmeister\\media\\qm-ring"
PK.TEX_DIAMOND = "Interface\\AddOns\\Questmeister\\media\\qm-diamond"
PK.TEX_CIRCLE = "Interface\\AddOns\\Questmeister\\media\\qm-circle"
PK.FONT = "Fonts\\ARIALN.TTF"
PK.INK = { 0.05, 0.07, 0.10 }
PK.RING_COL = { 11 / 255, 15 / 255, 20 / 255 } -- #0B0F14
PK.RING_W = 2              -- 1 px dark ring: this many px wider than the fill
PK.DOT_STEP = 14           -- target px between picked dots (screen pixels)
PK.DOT_STEP_MIN = 10
PK.DOT_MAX = 60            -- cap; spacing grows on long routes
PK.DOT_MIN, PK.DOT_BIG = 4, 7 -- picked size at the player end and at the goal
PK.FADE_FROM = 0.6         -- picked fill alpha at the player end (0.2.7.0: was 0.35, which read as dark dots)
PK.FADE_OVER = 0.25        -- reaches full alpha over the first quarter of the path,
PK.FADE_PX = 40            -- or over this many px, whichever is shorter (0.2.7.0)
PK.DOT_START = 16          -- first dot this many px along the path from the player
PK.DOT_END = 10            -- last dot this many px before the diamond
PK.CORNER_TIGHT = 0.75     -- spacing just before and after a path corner
PK.DOT_MERGE = 6           -- merge dots closer than this many px
PK.PREVIEW_STEP, PK.PREVIEW_DOT, PK.PREVIEW_ALPHA = 20, 3, 0.5
PK.PREVIEW_CASE = 0.40     -- faint dark casing on preview rings
PK.PREVIEW_MAX = 80
PK.PULSE_TICK = 0.14       -- optional pulse; uses a timer, off by default (same rules as the live arrow)
-- Numbered pin sizes, in px, in the same space as the old diamonds (the map canvas).
-- Unpicked 16 with a 2 px white ring (20). Picked 20 with a 2 px ring (24).
PK.PIN_FILL, PK.PIN_FILL_PICKED = 16, 20
PK.PIN_RING, PK.PIN_RING_PICKED = 20, 24
PK.PIN_RED = { 1, 0.15, 0.15 }
PK.PIN_FONT_SIZE = 10
PK.GLYPH_SIZES = { 4, 5.5, 7 }
PK.GLYPH_ALPHA = { 0.70, 0.88, 1 }

local function hex(c)
    return string.format("%02x%02x%02x", math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
end

function PK.maxRoutes()
    return NAV.num("pickerRoutes", 1, 5)
end

-- the finisher spot used by the "on the way to turn-in" candidate.
-- 0.2.7.28: profession-gated objectives. Some objectives come from a source that needs a
-- gathering profession: Mining for ore veins and deposits, Herbalism for herbs, Skinning for
-- skins. When the character does not have that profession, the objective is left out of the
-- route and the reason is shown as a chat line and in the route bar text.
PK.PROF_WORDS = {
    { prof = "Mining", words = { " ore", " vein", " deposit", " lode" } },
    { prof = "Herbalism", words = { "herb" } },
    { prof = "Skinning", words = { "skinning", "skinned" } },
}
PK.PROF_SPELL = { Mining = "Find Minerals", Herbalism = "Find Herbs" }

-- The profession an objective needs, from its text and the name of its source, or nil.
function PK.profFor(text, from)
    local s = " " .. string.lower(tostring(text or "") .. " " .. tostring(from or "")) .. " "
    s = s:gsub("[^%a]+", " ")
    for _, e in ipairs(PK.PROF_WORDS) do
        for _, w in ipairs(e.words) do
            if s:match(w, 1, true) then
                return e.prof
            end
        end
    end
    return nil
end

-- true when the character has the profession, false when not, nil when it cannot be read.
-- Uses the skill list at runtime; never assumes the skill.
function PK.hasProfession(prof)
    if type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
        local ok, n = pcall(GetNumSkillLines)
        if ok and type(n) == "number" and n > 0 then
            for k = 1, n do
                local ok2, name, isHeader = pcall(GetSkillLineInfo, k)
                if ok2 and name == prof and not isHeader then
                    return true
                end
            end
            return false
        end
    end
    local spell = PK.PROF_SPELL[prof]
    if spell and type(IsSpellKnown) == "function" and type(GetSpellInfo) == "function" then
        local ok, nm = pcall(GetSpellInfo, spell)
        if ok and nm then
            local ok2, known = pcall(IsSpellKnown, nm)
            if ok2 then
                return known and true or false
            end
        end
    end
    return nil
end

-- The profession this objective needs and the character lacks, or nil.
function PK.profMissing(text, from)
    local prof = PK.profFor(text, from)
    if prof and PK.hasProfession(prof) == false then
        return prof
    end
    return nil
end

-- An escort step: the open objective is an escort (or an event with escort in the
-- title), or our tables list no objective spots for the quest and the log's open objective
-- is an event. Such steps have no map point of their own.
function PK.isEscortStep(qid, logRow)
    local H = QM.Hero
    if H and H.objective and H.isEscort then
        local o = H.objective(logRow)
        if o and H.isEscort(logRow, o) then
            return true
        end
    end
    local Own = QM.Data and QM.Data.Own
    local f = Own and Own.Facts and Own.Facts(qid) or nil
    if f and type(f.objectives) == "table" then
        for _, o in ipairs(f.objectives) do
            if type(o) == "table" and type(o.locations) == "table" and #o.locations > 0 then
                return false
            end
        end
    end
    for _, o in ipairs(type(logRow.objectives) == "table" and logRow.objectives or {}) do
        if not o.finished and string.lower(tostring(o.type or "")) == "event" then
            return true
        end
    end
    return false
end

function PK.targets(row, lane)
    local qid = asNumber(row.questID)
    local Own = QM.Data and QM.Data.Own
    local function ownPoint(fn)
        if not (qid and Own and Own[fn]) then
            return {}
        end
        local ok, s = pcall(Own[fn], qid)
        if ok and type(s) == "table" and s.map and s.x and s.y then
            return { { map = s.map, x = s.x, y = s.y } }
        end
        return {}
    end
    local title = tostring(row.title or ("Quest " .. tostring(qid)))
    local logRow = (row.turnin and type(row.row) == "table") and row.row or row
    local t = { qid = qid, title = title, points = {} }
    -- A click in the Pick Up lane is always a giver run, even if the row also
    -- looks like a turn-in.
    if lane == "pick" or row.available then
        t.stage, t.noun = "pickup", "giver spot"
        local pts = ownPoint("GiverStop")
        t.points, t.source, t.who = pts, "Questmeister data", nil
        if #pts == 0 then
            local s = NAV.pickupStop(qid, title)
            if s then
                t.points, t.source = { s }, s.source
            end
        end
    elseif row.turnin or questReadyForTurnIn(logRow) then
        t.stage, t.noun = "turnin", "turn-in spot"
        local pts = ownPoint("TurnInStop")
        t.points, t.source, t.who = pts, "Questmeister data", nil
        if #pts == 0 then
            local s = NAV.turnInStop(qid, title)
            if s then
                t.points, t.source = { s }, s.source
            end
        end
        -- The finisher's name and area for the prompt, 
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
            local missing = (not o.finished) and PK.profMissing(o.text, nil) or nil
            if missing and not t.profSkip then
                t.profSkip = "Needs " .. missing .. ": " .. tostring(o.text or title)
            end
            if not o.finished and not missing then
                local okA, pts, src = false, nil, nil
                if Own and Own.ObjectivePoints then
                    okA, pts, src = pcall(Own.ObjectivePoints, qid, n)
                end
                if okA and type(pts) == "table" and #pts > 0 then
                    t.points, t.source, t.objNum, t.objText = pts, src, n, o.text
                    t.objCls, t.objFrom = nil, nil
                    local missFrom = PK.profMissing(o.text, t.objFrom)
                    if missFrom then
                        if not t.profSkip then
                            t.profSkip = "Needs " .. missFrom .. ": " .. tostring(o.text or title)
                        end
                        t.points, t.source, t.objNum, t.objText = {}, nil, nil, nil
                    else
                        break
                    end
                end
            end
        end
        if #t.points == 0 then
            local okP, s = pcall(questMapPoiStop, qid, title)
            if okP and s then
                t.points, t.source = { { map = s.map, x = s.x, y = s.y } }, "game quest map"
            end
        end
        -- An escort with no map point routes to the escort NPC: the quest giver from
        -- our tables, else the turn-in NPC. Another continent stays "distance unknown".
        if #t.points == 0 and PK.isEscortStep(qid, logRow) then
            local pts = ownPoint("GiverStop")
            local src = "Questmeister escort giver"
            if #pts == 0 then
                pts = ownPoint("TurnInStop")
                src = "Questmeister escort turn-in"
            end
            if #pts > 0 then
                t.points, t.source, t.escort = pts, src, true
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
        if t.stage == "spot" then
            label = t.title
        end
        local lastTurn = (k == #cand.stops and cand.viaTurnIn)
        stops[#stops + 1] = {
            map = s.map, x = s.x, y = s.y, title = label,
            verb = (t.stage == "turnin" or lastTurn) and "turnin" or (t.stage == "pickup") and "pickup" or (t.stage == "spot") and "spot" or "go",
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

-- A stitched world map layer is not supported: the preview always draws on the standard map canvas.
function PK.stitchedMap()
    return nil
end

-- Canvas fractions for a game point on a stitched canvas, or nil.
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
    local api = PK.stitchedMap()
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

-- Map drawing probes (mapfix-A1). Safe reads, art measurement, and a world-yard
-- projection so a point on one zone can land on the map that is actually showing.
PK.BUILD = "mapfix-A1"
PK.ART_PX = 64
PK.RANK = {
    BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5,
    FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8,
}

local function get(o, m, ...)
    if o == nil or type(o[m]) ~= "function" then
        return nil
    end
    local ok, a, b, c, d = pcall(o[m], o, ...)
    if not ok then
        return nil
    end
    return a, b, c, d
end

local function order(strata, level)
    return (PK.RANK[strata] or 0) * 100000 + (level or 0)
end

function PK.canvas()
    return get(PK.map(), "GetCanvas")
end

local function positiveScale(v)
    v = asNumber(v) or tonumber(v)
    if type(v) == "number" and v > 0 then
        return v
    end
    return nil
end

-- Live world-map canvas zoom. Blizzard pins divide by this so a quest icon
-- stays the same screen size while the canvas scales. Prefer the canvas
-- frame's own scale when the map's cached GetCanvasScale() is stale.
function PK.canvasScale()
    local canvas = PK.canvas()
    local live = canvas and positiveScale(get(canvas, "GetScale"))
    local W = PK.map()
    local reported = W and positiveScale(get(W, "GetCanvasScale"))
    if not reported and W then
        local scroll = W.ScrollContainer
        if type(scroll) ~= "table" and W.GetCanvasContainer then
            scroll = pcallVal(W.GetCanvasContainer, W)
        end
        reported = type(scroll) == "table" and positiveScale(get(scroll, "GetCanvasScale")) or nil
    end
    if live and reported and math.abs(live - reported) > 1e-4 then
        -- One of the two can stay at 1 after a zoom. Use the value that moved.
        if math.abs(reported - 1) < 1e-4 then
            return live
        end
        if math.abs(live - 1) < 1e-4 then
            return reported
        end
        return live
    end
    return reported or live or 1
end

-- Pin frame scale that keeps `factor` (usually 1, or the narrow-map ZoomK)
-- at a constant screen size as the canvas zooms.
function PK.pinScale(factor)
    factor = positiveScale(factor) or 1
    return factor / PK.canvasScale()
end

local function applyPinScale(pin, scale)
    if pin and pin.SetScale then
        pcall(pin.SetScale, pin, scale)
    end
    -- Keep the numeral on the pin's scale. On this client a FontString can
    -- keep a stale scale until the pin is shown and the font is set again.
    if pin and pin.num and pin.num.SetScale then
        pcall(pin.num.SetScale, pin.num, 1)
    end
end

local function setPinFont(fs, path, size, flags, fallback)
    if not fs then
        return
    end
    local fontOk, fontSet = pcall(fs.SetFont, fs, path, size, flags)
    if (not fontOk or fontSet == false) and fallback then
        pcall(fs.SetFontObject, fs, fallback)
    end
end

function PK.view()
    local W = PK.map()
    if not W then
        return nil
    end
    if W.ScrollContainer then
        return W.ScrollContainer
    end
    return get(PK.canvas(), "GetParent")
end

function PK.rect(o, scale)
    local l, b, w, h = get(o, "GetRect")
    if type(l) ~= "number" or type(b) ~= "number" or type(w) ~= "number" or type(h) ~= "number" then
        return nil
    end
    scale = scale or get(o, "GetEffectiveScale") or 1
    if type(scale) ~= "number" or scale == 0 then
        scale = 1
    end
    return { l = l * scale, b = b * scale, r = (l + w) * scale, t = (b + h) * scale }
end

local function rectHolds(rect, p)
    return rect and p and type(p.x) == "number" and type(p.y) == "number"
        and p.x >= rect.l and p.x <= rect.r and p.y >= rect.b and p.y <= rect.t
end

function PK.paintsAt(f, pts)
    if NAV.on("navRouteV2") and NAV.RL and NAV.RL.paintsAt then
        return NAV.RL.paintsAt(f, pts)
    end
    if not f or not f.GetRegions then
        return false
    end
    if not pts or #pts == 0 then
        return false
    end
    local regions = { f:GetRegions() }
    for _, region in ipairs(regions) do
        if region and get(region, "GetObjectType") == "Texture" then
            local shown = true
            if region.IsShown then
                shown = region:IsShown() and true or false
            end
            local alpha = get(region, "GetAlpha")
            if type(alpha) ~= "number" then
                alpha = 1
            end
            local w, h = get(region, "GetWidth"), get(region, "GetHeight")
            if shown and alpha > 0.5 and type(w) == "number" and type(h) == "number" and w >= PK.ART_PX and h >= PK.ART_PX then
                local rect = PK.rect(region)
                if rect then
                    for _, p in ipairs(pts) do
                        if rectHolds(rect, p) then
                            return true
                        end
                    end
                end
            end
        end
    end
    return false
end

function PK.grid(view)
    local rect = PK.rect(view)
    if not rect then
        return {}
    end
    local pts = {}
    for row = 1, 3 do
        for col = 1, 3 do
            pts[#pts + 1] = {
                x = rect.l + (rect.r - rect.l) * col / 4,
                y = rect.b + (rect.t - rect.b) * row / 4,
            }
        end
    end
    return pts
end

function PK.topArt(root, skip, pts)
    if NAV.on("navRouteV2") and NAV.RL and NAV.RL.topArt then
        return NAV.RL.topArt(root, skip, pts)
    end
    if not root then
        return nil
    end
    pts = pts or PK.grid(root)
    if not pts or #pts == 0 then
        return nil
    end
    local best
    local seen = {}
    local queue = { root }
    local head, seenN = 1, 0
    while head <= #queue and seenN < 4000 do
        local f = queue[head]
        head = head + 1
        seenN = seenN + 1
        if f and f ~= skip and not seen[f] then
            seen[f] = true
            local banned = get(f, "IsForbidden")
            local shown = true
            if f.IsShown then
                shown = f:IsShown() and true or false
            end
            if not banned and shown then
                if PK.paintsAt(f, pts) then
                    local strata = get(f, "GetFrameStrata") or "MEDIUM"
                    local level = get(f, "GetFrameLevel") or 0
                    local rank = order(strata, level)
                    if not best or rank > best.order then
                        best = { strata = strata, level = level, order = rank, name = get(f, "GetName") }
                    end
                end
                if f.GetChildren then
                    local kids = { f:GetChildren() }
                    for _, kid in ipairs(kids) do
                        queue[#queue + 1] = kid
                    end
                end
            end
        end
    end
    return best
end

-- 2x2 map of map fractions to world yards. Nil when the samples disagree or the
-- transform is flat.
function PK.affine(map)
    if not (ZF and ZF.worldPos and map) then
        return nil
    end
    PK._affine = PK._affine or {}
    local cached = PK._affine[map]
    if cached then
        return cached
    end
    local function sample(x, y)
        return ZF.worldPos(map, x, y)
    end
    local x1, y1, i1 = sample(0.1, 0.1)
    local x2, y2, i2 = sample(0.9, 0.1)
    local x3, y3, i3 = sample(0.1, 0.9)
    if type(x1) ~= "number" or type(y1) ~= "number" or type(x2) ~= "number" or type(y2) ~= "number" or type(x3) ~= "number" or type(y3) ~= "number" then
        return nil
    end
    if i1 ~= i2 or i1 ~= i3 then
        return nil
    end
    local ax, ay = (x2 - x1) / 0.8, (y2 - y1) / 0.8
    local bx, by = (x3 - x1) / 0.8, (y3 - y1) / 0.8
    local det = ax * by - ay * bx
    if math.abs(det) < 1e-6 then
        return nil
    end
    cached = {
        ax = ax, ay = ay, bx = bx, by = by, det = det,
        ox = x1 - 0.1 * ax - 0.1 * bx,
        oy = y1 - 0.1 * ay - 0.1 * by,
        inst = i1, map = map,
    }
    PK._affine[map] = cached
    return cached
end

-- Map fractions of p on the map the world map is showing, or nil. On a stitched
-- map (0.2.1) points a little past 0..1 are kept, because the stitched art carries on into
-- the neighbouring zones there. On the stock map, values outside 0..1 are dropped unless
-- keepPast is set (used to clip a path that enters from off the shown map).
function PK.toShownOld(p, keepPast)
    local W = PK.map()
    if not (W and p and W.GetMapID) then
        return nil
    end
    local shown = pcallVal(W.GetMapID, W)
    if not shown then
        return nil
    end
    local api = PK.stitchMode and PK.stitchedMap()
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

-- Cross-map fractions from world yards. Same map keeps its own fractions. When the
-- world-yard transform is missing, the older map conversion is used.
function PK.toShown(p, keepPast)
    if not p then
        return nil
    end
    local W = PK.map()
    local shown = W and W.GetMapID and pcallVal(W.GetMapID, W)
    if shown and p.map == shown then
        return p.x, p.y
    end
    if not (ZF and ZF.worldPos) or not shown then
        return PK.toShownOld(p, keepPast)
    end
    local m = PK.affine(shown)
    if not m then
        return PK.toShownOld(p, keepPast)
    end
    local wx, wy, inst = ZF.worldPos(p.map, p.x, p.y)
    if type(wx) ~= "number" or type(wy) ~= "number" then
        return PK.toShownOld(p, keepPast)
    end
    if inst ~= m.inst then
        return nil
    end
    local dx, dy = wx - m.ox, wy - m.oy
    local x = (dx * m.by - dy * m.bx) / m.det
    local y = (dy * m.ax - dx * m.ay) / m.det
    if keepPast or (x >= 0 and x <= 1 and y >= 0 and y <= 1) then
        return x, y
    end
    return nil
end

-- Lowest route-layer level that still sits above the canvas. A canvas that is already
-- high (stitched art, another map addon) needs a larger step so the dots stay visible.
function PK.canvasFloor(canvas)
    local canvasLevel = 1
    if canvas and canvas.GetFrameLevel then
        canvasLevel = asNumber(canvas:GetFrameLevel()) or 1
    end
    local floor = canvasLevel + PK.LAYER_ABOVE
    if canvasLevel >= 1000 then
        floor = math.max(floor, canvasLevel + 3000)
    end
    return floor
end

-- Frame level for the route layer. Prefer the map's pin manager so the dots sit just
-- above the exploration overlay, then never drop below the canvas floor. Numbered pins
-- stay above this layer (PK.PIN_LEVEL_MIN). Strata moves only up to measured map art.
function PK.wantLevel(canvas)
    local floor = PK.canvasFloor(canvas)
    local level = PK.LEVEL_FALLBACK
    local W = PK.map()
    if W and type(W.GetPinFrameLevelsManager) == "function" then
        local okMgr, mgr = pcall(W.GetPinFrameLevelsManager, W)
        if okMgr and type(mgr) == "table" and type(mgr.GetValidFrameLevel) == "function" then
            local okLvl, expl = pcall(mgr.GetValidFrameLevel, mgr, "PIN_FRAME_LEVEL_MAP_EXPLORATION")
            expl = okLvl and asNumber(expl) or nil
            if expl then
                level = expl + 5
            end
        end
    end
    if level < floor then
        level = floor
    end
    local api = PK.stitchedMap()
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
    if NAV.on("navRouteV2") and NAV.RL and NAV.RL.Sync then
        return NAV.RL.Sync(canvas)
    end
    local f = PK.frame
    if not f then
        f = CreateFrame("Frame", "QuestmeisterPickerLayer", canvas)
        f:SetAllPoints(canvas)
        -- Redraw as soon as the canvas gets its real size (0.2.0). Draw never resizes the layer.
        f:SetScript("OnSizeChanged", function()
            if PK.cands or PK.guideLive() then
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
    local strata = get(canvas, "GetFrameStrata") or "MEDIUM"
    if PK.artDirty ~= false then
        PK.artDirty = false
        PK.art = PK.topArt(PK.view(), f)
    end
    if PK.art and order(PK.art.strata, 0) >= order(strata, 0) then
        strata = PK.art.strata
        level = math.max(level, (PK.art.level or 0) + 1)
    end
    level = math.min(level, PK.LEVEL_CAP)
    if get(f, "GetFrameStrata") ~= strata and f.SetFrameStrata then
        pcall(f.SetFrameStrata, f, strata)
    end
    -- Always write the level: another map addon can push this layer back under the
    -- exploration overlay without changing PK.layerLevel.
    pcall(f.SetFrameLevel, f, level)
    if level ~= PK.layerLevel then
        log("picker: preview layer at frame level " .. tostring(level) .. " " .. tostring(strata))
    end
    PK.layerLevel = level
    return f
end

-- Map open or map change. One debounced follow-up redraw catches art that appears
-- a moment later. No OnUpdate.
function PK.mapEvent()
    PK.retries = 0
    PK.layerLevel = nil
    PK.artDirty = true
    if NAV.RL then
        NAV.RL.artDirty = true
    end
    PK.Draw()
    if PK.latePending or not (C_Timer and C_Timer.After) then
        return
    end
    PK.latePending = true
    C_Timer.After(0.5, function()
        PK.latePending = false
        PK.artDirty = true
        PK.Draw()
        pcall(PK.autoReport)
    end)
end

-- Redraw when the map opens or changes map. Each hook is its own flag, so a miss
-- on one does not skip the other.
function PK.hookMap()
    local W = PK.map()
    if W and PK.hookMapClick then
        PK.hookMapClick()
    end
    if not W then
        return
    end
    if not PK.hookedShow and W.HookScript then
        local ok = pcall(W.HookScript, W, "OnShow", PK.mapEvent)
        if ok then
            PK.hookedShow = true
        end
    end
    if not PK.hookedMap and hooksecurefunc and W.OnMapChanged then
        local ok = pcall(hooksecurefunc, W, "OnMapChanged", PK.mapEvent)
        if ok then
            PK.hookedMap = true
        end
    end
    -- Zoom, maximize, and map switches change canvas scale. Redraw so pins
    -- pick up the new 1/canvasScale and stay at their intended screen size.
    if not PK.hookedScale and hooksecurefunc and type(W.OnCanvasScaleChanged) == "function" then
        local ok = pcall(hooksecurefunc, W, "OnCanvasScaleChanged", PK.mapEvent)
        if ok then
            PK.hookedScale = true
        end
    end
    if NAV.on("navRouteV2") and NAV.RL and NAV.RL.Attach then
        NAV.RL.Attach(W)
    end
end

-- ---------------------------------------------------------------- shift-click on the world map (FR-1, 0.2.7.4)
-- With the world map open (the player opens it; Questmeister never does), shift + left click on
-- a spot routes there, built and guided like a pick: road graph, map dots, the stop's diamond
-- pin, minimap dots and the route bar. Only post-hooks (HookScript) on the map's canvas
-- container, so the stock click code runs first and unchanged (its own shift-click and its
-- click to open the zone under the cursor still work). The shown map and the cursor spot are
-- read on mouse down, before the stock mouse up can switch the map. Ctrl or Alt held with
-- Shift, another mouse button, or a drag (pan) do nothing here. Setting navMapClick, default
-- on: /questmeister nav mapclick on|off.
if NAV.DEFAULTS.navMapClick == nil then
    NAV.DEFAULTS.navMapClick = true
end
PK.CLICK_PX = 8        -- the cursor moved more than this many pixels between down and up: a drag

function PK.mapClickOn()
    return NAV.on("navMapClick")
end

-- Shift held, Ctrl and Alt not held.
function PK.shiftOnly()
    local shift = IsShiftKeyDown and IsShiftKeyDown()
    local ctrl = IsControlKeyDown and IsControlKeyDown()
    local alt = IsAltKeyDown and IsAltKeyDown()
    return (shift and not ctrl and not alt) and true or false
end

-- The frame that takes the map's canvas clicks (the scroll container), or nil.
function PK.canvasHost(W)
    if not W then
        return nil
    end
    local c = W.GetCanvasContainer and pcallVal(W.GetCanvasContainer, W)
    if type(c) ~= "table" then
        c = W.ScrollContainer
    end
    return type(c) == "table" and c or nil
end

-- The cursor on the shown map in 0..1 fractions (zoom and pan included), or nil.
function PK.cursorSpot(W)
    local host = PK.canvasHost(W)
    local x, y
    if host and host.GetNormalizedCursorPosition then
        x, y = pcallVal(host.GetNormalizedCursorPosition, host)
    end
    if type(x) ~= "number" and W and W.GetNormalizedCursorPosition then
        x, y = pcallVal(W.GetNormalizedCursorPosition, W)
    end
    if type(x) ~= "number" and GetCursorPosition then
        -- No helper on this client: the cursor against the canvas rectangle.
        local canvas = W and W.GetCanvas and pcallVal(W.GetCanvas, W)
        local cx, cy = GetCursorPosition()
        if canvas and type(cx) == "number" and canvas.GetLeft then
            local s = canvas.GetEffectiveScale and canvas:GetEffectiveScale() or 1
            local l, t, w, h = canvas:GetLeft(), canvas:GetTop(), canvas:GetWidth(), canvas:GetHeight()
            if type(l) == "number" and type(t) == "number" and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 and s > 0 then
                x, y = (cx / s - l) / w, (t - cy / s) / h
            end
        end
    end
    x, y = public(x), public(y)
    if type(x) == "number" and type(y) == "number" then
        return x, y
    end
    return nil
end

-- A spot on a world or continent map becomes the same spot on the zone map under it.
-- Returns map, x, y (zone or smaller map) or nil and a short reason.
function PK.spotOnZone(map, x, y)
    local info = C_Map and C_Map.GetMapInfo and pcallVal(C_Map.GetMapInfo, map)
    local mt = type(info) == "table" and tonumber(info.mapType) or nil
    if not mt or mt >= 3 then
        return map, x, y
    end
    local under = C_Map.GetMapInfoAtPosition and pcallVal(C_Map.GetMapInfoAtPosition, map, x, y)
    local zm = type(under) == "table" and tonumber(under.mapID) or nil
    local zt = type(under) == "table" and tonumber(under.mapType) or nil
    if not (zm and zm ~= map and zt and zt >= 3) then
        return nil, "no zone under that spot. Open a zone map and shift-click there"
    end
    if not (C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then
        return nil, "this client cannot place that spot on the zone map"
    end
    local cont, wpos = pcallVal(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
    local mpos
    if cont and wpos then
        local _
        _, mpos = pcallVal(C_Map.GetMapPosFromWorldPos, cont, wpos, zm)
    end
    local zx, zy
    if type(mpos) == "table" and type(mpos.GetXY) == "function" then
        zx, zy = pcallVal(mpos.GetXY, mpos)
        zx, zy = public(zx), public(zy)
    end
    if type(zx) ~= "number" or type(zy) ~= "number" or zx < 0 or zx > 1 or zy < 0 or zy > 1 then
        return nil, "that spot could not be placed on the zone map. Open the zone map and shift-click there"
    end
    return zm, zx, zy
end

-- Route to a map spot, the same way a pick starts a route. Another zone or another continent
-- works like a cross-zone pick (head to the zone, flight legs when on, the far-continent note).
local function routeToSpotInner(map, x, y, title)
    map, x, y = asNumber(map), tonumber(x), tonumber(y)
    if not (map and x and y) or x < 0 or x > 1 or y < 0 or y > 1 then
        NAV.P("map click: no map spot under the cursor, no route built.")
        return false
    end
    local zm, zx, zy = PK.spotOnZone(map, x, y)
    if not zm then
        NAV.P("map click: " .. tostring(zx) .. ".")
        return false
    end
    local zone = ZF.mapName(zm) or ("map " .. tostring(zm))
    local title = string.format("Map spot %.1f, %.1f (%s)", zx * 100, zy * 100, zone)
    local stop = { map = zm, x = zx, y = zy, title = title }
    PK.ClearAll()
    PK.target = { title = title, stage = "spot", noun = "map spot", points = { stop }, source = "world map shift-click" }
    PK.cands = { { label = "map spot", stops = { stop }, only = true, group = { dest = stop, count = 1 } } }
    PK.chosen, PK.sentText = nil, nil
    PK.lastSpot = { map = zm, x = zx, y = zy, from = map }
    PK.Pick(1)
    return PK.chosen == 1
end

function PK.RouteToSpot(...)
    -- A map pin or /qm nav spot is a player route unless an outer entry point
    -- (Guide me, the merged trip) is starting it.
    if QM.asEntry then
        return QM.asEntry(NAV, "player", routeToSpotInner, ...)
    end
    return routeToSpotInner(...)
end

-- What the click hooks have seen, for /questmeister nav mapclick (0.2.7.5).
PK.clickStat = { down = 0, up = 0, routed = 0, tries = 0, note = "no shift + left click seen yet" }
PK.DEDUPE_SECONDS = 0.05   -- the same press seen by both the script hook and the method hook counts once

local function pressNow()
    return type(GetTime) == "function" and GetTime() or 0
end

function PK.onCanvasDown(W, button)
    if button ~= "LeftButton" then
        return
    end
    local t = pressNow()
    if PK.downSpot and PK.downSpot.t and math.abs(t - PK.downSpot.t) < PK.DEDUPE_SECONDS then
        return      -- the second hook on the same press
    end
    PK.downSpot = nil
    if not PK.mapClickOn() or not PK.shiftOnly() then
        return
    end
    local map = W and W.GetMapID and public(pcallVal(W.GetMapID, W))
    local x, y = PK.cursorSpot(W)
    local cx, cy
    if GetCursorPosition then
        cx, cy = GetCursorPosition()
    end
    PK.downSpot = { map = map, x = x, y = y, cx = cx, cy = cy, t = t }
    PK.clickStat.down = PK.clickStat.down + 1
    PK.clickStat.note = string.format("shift + left press seen on map %s at %s, %s", tostring(map), x and string.format("%.3f", x) or "?", y and string.format("%.3f", y) or "?")
end

-- Returns true when a route was started.
function PK.onCanvasUp(W, button)
    if button ~= "LeftButton" then
        return false
    end
    local stat = PK.clickStat
    local d = PK.downSpot
    PK.downSpot = nil
    local t = pressNow()
    if not PK.mapClickOn() or not PK.shiftOnly() then
        return false
    end
    if not d then
        -- Shift is held on a left release but no press was recorded: say so once per release
        -- (the second hook on the same release stays quiet).
        if not (PK.lastUpT and math.abs(t - PK.lastUpT) < PK.DEDUPE_SECONDS) then
            stat.note = "shift + left release seen without a press (shift was not held when the button went down)"
            NAV.P("map click: hold Shift before pressing the mouse button on the map; nothing routed.")
        end
        PK.lastUpT = t
        return false
    end
    PK.lastUpT = t
    stat.up = stat.up + 1
    if GetCursorPosition and type(d.cx) == "number" then
        local cx, cy = GetCursorPosition()
        if type(cx) == "number" and math.abs(cx - d.cx) + math.abs(cy - d.cy) > PK.CLICK_PX then
            stat.note = "shift + left drag ignored (the mouse moved while pressed)"
            NAV.P("map click: the mouse moved while pressed, so it counts as a drag; nothing routed.")
            return false
        end
    end
    local started = PK.RouteToSpot(d.map, d.x, d.y)
    if started then
        stat.routed = stat.routed + 1
        stat.note = string.format("route started to %s %.3f, %.3f", tostring(PK.lastSpot and PK.lastSpot.map), PK.lastSpot and PK.lastSpot.x or 0, PK.lastSpot and PK.lastSpot.y or 0)
    else
        stat.note = "shift + left click seen, no route started (see the chat line above)"
    end
    return started
end

-- Attach to the map's canvas container: HookScript on its mouse scripts and hooksecurefunc on its
-- OnMouseDown / OnMouseUp methods (the stock map calls the methods directly for some presses),
-- all post-hooks. Safe to call again: a container is hooked once, and a new container is hooked too.
-- If the map or its container does not exist yet, tries again shortly (C_Timer.After, a few times).
function PK.hookMapClick()
    local W = PK.map()
    local host = PK.canvasHost(W)
    local stat = PK.clickStat
    if not (host and host.HookScript) then
        if C_Timer and C_Timer.After and stat.tries < 6 and not PK.clickRetry then
            PK.clickRetry = true
            stat.tries = stat.tries + 1
            C_Timer.After(2, function()
                PK.clickRetry = false
                PK.hookMapClick()
            end)
        end
        return false
    end
    if PK.clickHost == host then
        return true
    end
    PK.clickHost = host
    PK.clickHooked = true
    local how = {}
    local function guard(fn, button)
        local ok, err = pcall(fn, PK.map() or W, button)
        if not ok then
            NAV.P("map click failed with a Lua error, no route built: " .. tostring(err))
        end
    end
    local function down(_, button)
        guard(PK.onCanvasDown, button)
    end
    local function up(_, button)
        guard(PK.onCanvasUp, button)
    end
    if pcall(host.HookScript, host, "OnMouseDown", down) and pcall(host.HookScript, host, "OnMouseUp", up) then
        how[#how + 1] = "scripts"
    end
    if hooksecurefunc and type(host.OnMouseDown) == "function" and type(host.OnMouseUp) == "function" then
        if pcall(hooksecurefunc, host, "OnMouseDown", down) and pcall(hooksecurefunc, host, "OnMouseUp", up) then
            how[#how + 1] = "methods"
        end
    end
    stat.how = table.concat(how, " + ")
    stat.hostName = (host.GetName and host:GetName()) or (W and W.ScrollContainer == host and "WorldMapFrame.ScrollContainer") or "unnamed"
    -- A map that opens later: look again (the container can be replaced).
    if W and W.HookScript and not PK.clickShowHooked then
        PK.clickShowHooked = true
        pcall(W.HookScript, W, "OnShow", function()
            PK.hookMapClick()
        end)
    end
    return true
end

-- One line for /questmeister nav mapclick: is it on, what is hooked, what has been seen.
function PK.ClickStatus()
    local st = PK.clickStat
    local hooked = PK.clickHost and ("attached to " .. tostring(st.hostName) .. " by " .. tostring(st.how ~= "" and st.how or "nothing"))
        or "not attached yet (the world map or its canvas container does not exist yet)"
    return string.format("world map shift-click %s. Hooks: %s. Shift + left presses seen %d, releases %d, routes started %d. Last: %s.",
        PK.mapClickOn() and "on: with the map open, shift + left click a spot to route there" or "off", hooked, st.down, st.up, st.routed, tostring(st.note))
end

-- /questmeister nav mapclick test: the routing half without a click. Routes to the middle of the map the
-- world map frame is on (never opens or changes the map).
function PK.ClickTest()
    local W = PK.map()
    local map = W and W.GetMapID and public(pcallVal(W.GetMapID, W))
    if not map then
        NAV.P("map click test: the world map has no map yet. Open the world map once, then try again.")
        return false
    end
    return PK.RouteToSpot(map, 0.5, 0.5)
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
    for _, b in ipairs(PK.objPins or {}) do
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

-- Ring alpha for a picked dot: 85% at full fill, and fainter with the fill, so a dot that is still
-- fading in is not a dark blob (0.2.7.0).
function PK.ringAlpha(fill)
    return 0.85 * math.max(0, math.min(1, fill or 1))
end

-- Picked dot: slot-color fill with a 1 px dark ring (#0B0F14 at 85%).
function PK.bead(n, x, y, c, size, alpha)
    local d, f = takeDot(n)
    local RL = NAV.RL
    local k = (RL and RL.ZoomK and RL.ZoomK(n.w)) or 1
    local radius = (RL and RL.DotRadius and RL.DotRadius(k)) or size
    local border = (RL and RL.DotBorder and RL.DotBorder(k)) or PK.RING_W
    local fill = (RL and RL.DOT_FILL) or c
    local edge = (RL and RL.DOT_EDGE) or PK.RING_COL
    d.case:Hide()
    d.ring:SetTexture(PK.TEX_DOT)
    d.ring:SetVertexColor(edge[1], edge[2], edge[3], PK.ringAlpha(alpha))
    d.ring:SetSize(radius * 2 + border * 2, radius * 2 + border * 2)
    atPoint(d.ring, f, x, y, n.w, n.h)
    d.ring:Show()
    d.core:SetTexture(PK.TEX_DOT)
    d.core:SetVertexColor(fill[1], fill[2], fill[3], alpha)
    d.core:SetSize(radius * 2, radius * 2)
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
-- 60% to 100% over the first quarter or the first 40 px, whichever is shorter.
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
            alpha = PK.FADE_FROM + (1 - PK.FADE_FROM) * math.min(1, math.min(t / PK.FADE_OVER, (dist - d0) / PK.FADE_PX)),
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
-- rules as the live arrow (no ruling on timers yet).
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

-- Draw one pin. A failure on one pin is logged and the rest still draw.
function PK.placePin(i, x, y, c, cand)
    local ok, err = pcall(PK.pin, i, x, y, c, cand)
    if not ok then
        log("picker: pin " .. tostring(i) .. " failed: " .. tostring(err))
        return false
    end
    return true
end

-- Numbered stop pin: a small crisp black circle, a thin white ring, and a red
-- number at the center. One hard-edged circle texture is used twice: a larger
-- white disc under a smaller black disc, which leaves a 2 px ring. Path-dot
-- textures are not used; qm-ring is a thick hollow disc and would hide the fill.
function PK.pin(i, x, y, c, cand)
    local f = PK.frame
    local picked = PK.chosen == i
    local b = PK.pins[i]
    if not b then
        b = CreateFrame("Button", nil, f)
        b:SetSize(PK.PIN_RING_PICKED, PK.PIN_RING_PICKED)
        -- White disc first, under the black fill, so the ring is only the rim.
        b.edge = b:CreateTexture(nil, "ARTWORK", nil, 1)
        b.edge:SetTexture(PK.TEX_CIRCLE)
        b.edge:SetPoint("CENTER")
        b.fill = b:CreateTexture(nil, "ARTWORK", nil, 2)
        b.fill:SetTexture(PK.TEX_CIRCLE)
        b.fill:SetPoint("CENTER")
        b.num = b:CreateFontString(nil, "OVERLAY")
        b.num:SetPoint("CENTER", b, "CENTER", 0, 0)
        setPinFont(b.num, PK.FONT, PK.PIN_FONT_SIZE, "OUTLINE", GameFontNormalSmall)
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
    local fill = picked and PK.PIN_FILL_PICKED or PK.PIN_FILL
    local ring = picked and PK.PIN_RING_PICKED or PK.PIN_RING
    -- SetWidth/SetHeight as well as SetSize, and set them after the texture, so
    -- a client that resets size on SetTexture still ends up at 16-20 px.
    b.edge:SetTexture(PK.TEX_CIRCLE)
    b.edge:SetWidth(ring)
    b.edge:SetHeight(ring)
    b.edge:SetSize(ring, ring)
    b.edge:SetVertexColor(1, 1, 1, 1)
    b.fill:SetTexture(PK.TEX_CIRCLE)
    b.fill:SetWidth(fill)
    b.fill:SetHeight(fill)
    b.fill:SetSize(fill, fill)
    b.fill:SetVertexColor(0, 0, 0, 1)
    b.num:SetText(tostring(i))
    b.num:SetTextColor(PK.PIN_RED[1], PK.PIN_RED[2], PK.PIN_RED[3])
    -- Counter the canvas zoom the same way stock map pins do, then place the
    -- pin in its own scaled units so the CENTER stays on the same map point.
    local pinScale = PK.pinScale(1)
    applyPinScale(b, pinScale)
    b:ClearAllPoints()
    b:SetPoint("CENTER", f, "TOPLEFT", (x * f:GetWidth()) / pinScale, (-y * f:GetHeight()) / pinScale)
    local strata = get(f, "GetFrameStrata")
    if strata and b.SetFrameStrata then
        pcall(b.SetFrameStrata, b, strata)
    end
    b:SetFrameLevel(math.min(math.max((get(f, "GetFrameLevel") or 0) + 10, PK.PIN_LEVEL_MIN), PK.LEVEL_CAP))
    b:Show()
    setPinFont(b.num, PK.FONT, PK.PIN_FONT_SIZE, "OUTLINE", GameFontNormalSmall)
    applyPinScale(b, pinScale)
end

-- Objective pins for the guided stops. Stop 1 is the teardrop. Later stops are circles.
-- The route-choice pins above stay as they are.
PK.objPins = PK.objPins or {}

local function pinStrata(parent)
    local strata = get(parent, "GetFrameStrata") or "MEDIUM"
    if (PK.RANK[strata] or 0) < (PK.RANK.HIGH or 4) then
        return "HIGH"
    end
    return strata
end

function PK.objectivePin(n, fracX, fracY, stage, lw, lh)
    local parent = PK.frame
    if not parent then
        return nil
    end
    local RL = NAV.RL
    local active = n == 1
    local k = 1
    if RL and RL.ZoomK then
        k = RL.ZoomK(lw)
        if not active and RL.StepK then
            k = RL.StepK(k)
        end
    end
    -- ZoomK keeps the intended size on a narrow map. Divide by canvas scale
    -- so the teardrop and step circles stay that size when the map zooms.
    k = PK.pinScale(k)
    local px, py = fracX * lw, fracY * lh
    local ax, ay
    if active and RL and RL.ActiveAnchor then
        ax, ay = RL.ActiveAnchor(px, py, k)
    elseif RL and RL.StepAnchor then
        ax, ay = RL.StepAnchor(px, py, k)
    else
        ax, ay = px / k, -py / k
    end
    local size = active and ((RL and RL.ACTIVE_PX) or 38) or ((RL and RL.STEP_PX) or 23)
    local baseTex = active and (RL and RL.TEX_ACTIVE_BASE) or (RL and RL.TEX_STEP_BASE)
    local rimTex = active and (RL and RL.TEX_ACTIVE) or (RL and RL.TEX_STEP)
    local tint = (RL and RL.StateColor and RL.StateColor(stage)) or { 0.529, 0.800, 1, 1 }
    PK.objPins = PK.objPins or {}
    local pin = PK.objPins[n]
    if not pin then
        pin = CreateFrame("Button", nil, parent)
        pin.base = pin:CreateTexture(nil, "ARTWORK", nil, 0)
        pin.base:SetPoint("CENTER")
        pin.rim = pin:CreateTexture(nil, "OVERLAY", nil, 1)
        pin.rim:SetPoint("CENTER")
        pin.num = pin:CreateFontString(nil, "OVERLAY")
        pin:EnableMouse(false)
        PK.objPins[n] = pin
    end
    applyPinScale(pin, k)
    pin:SetSize(size, size)
    local canvas = (PK.canvas and PK.canvas()) or parent
    pin:ClearAllPoints()
    if active then
        pin:SetPoint("BOTTOM", canvas, "TOPLEFT", ax, ay)
    else
        pin:SetPoint("CENTER", canvas, "TOPLEFT", ax, ay)
    end
    pin.base:SetTexture(baseTex)
    pin.base:SetWidth(size)
    pin.base:SetHeight(size)
    pin.base:SetSize(size, size)
    pin.base:SetVertexColor(1, 1, 1, 1)
    pin.rim:SetTexture(rimTex)
    pin.rim:SetWidth(size)
    pin.rim:SetHeight(size)
    pin.rim:SetSize(size, size)
    pin.rim:SetVertexColor(tint[1], tint[2], tint[3], 1)
    local fontSize = active and 16 or 11
    local nr, ng, nb = 1, 1, 1
    if not active then
        nr, ng, nb = 0.839, 0.906, 0.969
    end
    setPinFont(pin.num, "Fonts\\FRIZQT__.TTF", fontSize, "OUTLINE")
    pin.num:SetText(tostring(n))
    pin.num:SetTextColor(nr, ng, nb)
    if active and pin.num.SetShadowOffset then
        pin.num:SetShadowOffset(0, 0)
    end
    pin.num:ClearAllPoints()
    if active then
        pin.num:SetPoint("CENTER", pin, "BOTTOM", 0, (RL and RL.ACTIVE_NUM_Y) or 21.4)
    else
        pin.num:SetPoint("CENTER", pin, "CENTER", 0, 0)
    end
    local strata = pinStrata(parent)
    if pin.SetFrameStrata then
        pin:SetFrameStrata(strata)
    end
    local baseLevel = (get(parent, "GetFrameLevel") or 0) + 12
    if active then
        baseLevel = baseLevel + 2
    end
    pin:SetFrameLevel(math.min(baseLevel, PK.LEVEL_CAP))
    pin._active = active
    pin:Show()
    -- Re-apply after Show so the numeral picks up the pin scale on this client.
    setPinFont(pin.num, "Fonts\\FRIZQT__.TTF", fontSize, "OUTLINE")
    applyPinScale(pin, k)
    return pin
end

function PK.placeObjectives(stops, idx, stage, lw, lh)
    if type(stops) ~= "table" then
        return 0
    end
    idx = idx or 1
    local shown = 0
    for i = idx, #stops do
        local s = stops[i]
        if type(s) == "table" then
            local sx, sy = PK.toShown(s, true)
            if sx then
                shown = shown + 1
                PK.objectivePin(shown, sx, sy, s.stage or s.verb or stage, lw, lh)
            end
        end
    end
    for i = shown + 1, #(PK.objPins or {}) do
        if PK.objPins[i] then
            PK.objPins[i]:Hide()
        end
    end
    return shown
end

-- Ask for another Draw shortly. Bounded, only while candidates exist, and only a
-- C_Timer.After (no OnUpdate). Never opens the map.
function PK.guideLive()
    local G = NAV.G
    return G and G.st ~= nil
end

function PK.retryDraw()
    if PK.retryPending or not (PK.cands or PK.guideLive()) then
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
        if gen == PK.gen and (PK.cands or PK.guideLive()) then
            PK.Draw()
        end
    end)
end

-- What the world map should paint. A live guide wins over a stale picker list so
-- the world map matches the minimap. A mismatched pick with no guide stays hidden.
function PK.drawMode()
    local live = PK.guideLive()
    if not PK.cands then
        return live and "live" or "idle"
    end
    if PK.chosen and not PK.lineFollowsSelection() then
        return live and "live" or "unselected"
    end
    return "cands"
end

-- Draw the live guide path. Same dots as a picked route. Numbered pins stay with PK.cands.
function PK.drawLiveRoute(layer, lw, lh)
    local G = NAV.G
    local st = G and G.st
    if not st then
        return
    end
    PK.calibrateStitch()
    local here = NAV.playerPos()
    local n = { dot = 0, w = lw, h = lh }
    PK.offName = nil
    PK.stat = { w = lw, h = lh, here = here and true or false, pts = 0, pieces = 0, pins = 0, off = 0 }
    local route = (G.PathFor and G.PathFor(st.num or 1)) or st.path or {}
    local c = st.color or PK.COLORS[1]
    local pts = {}
    if here then
        local hx, hy = PK.toShown(here, true)
        if hx then
            pts[1] = { x = hx, y = hy }
        end
    end
    for _, s in ipairs(route) do
        local sx, sy = PK.toShown(s, true)
        if sx then
            pts[#pts + 1] = { x = sx, y = sy }
        end
    end
    local lo, hi = PK.STITCH_MIN, PK.STITCH_MAX
    local pieces = PK.clipPieces(pts, lo, hi)
    PK.stat.pts = #pts
    PK.stat.pieces = #pieces
    local put = 0
    for _, piece in ipairs(pieces) do
        if #piece >= 2 then
            put = put + PK.dotPath(n, piece, c, true)
        end
    end
    if put > 0 then
        PK.armPulse()
    end
    PK.drawn, PK.drawWant = (put > 0) and 1 or 0, 1
    PK.stat.placed = n.dot
    PK.placeObjectives(st.stops, st.idx, st.stage, lw, lh)
    PK.stat.pins = 0
    for _, pin in ipairs(PK.objPins or {}) do
        if pin:IsShown() then
            PK.stat.pins = PK.stat.pins + 1
        end
    end
end

-- Draw every candidate (before a pick) or only the picked one (after).
-- Records how many legs were really drawn (PK.drawn of PK.drawWant).
-- The picked route follows Questmeister's own path when the guide has one (NAV.G).
function PK.drawCands(layer, lw, lh)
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
            local lo, hi = PK.STITCH_MIN, PK.STITCH_MAX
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
                if PK.placePin(i, dx, dy, c, cand) then
                    PK.stat.pins = PK.stat.pins + 1
                end
            elseif lastX then
                if PK.placePin(i, lastX, lastY, c, cand) then
                    PK.stat.pins = PK.stat.pins + 1
                end
            else
                PK.stat.off = PK.stat.off + 1
                PK.offName = PK.offName or ZF.mapName(cand.stops[1].map)
            end
            if picked then
                PK.placeObjectives(cand.stops, 1, cand.stage or (PK.target and PK.target.stage), lw, lh)
            end
        end
    end
    PK.drawn, PK.drawWant = drawn, want
    PK.stat.placed = n.dot
end

function PK.drawNow()
    PK.drawn, PK.drawWant, PK.sizeZero = nil, nil, nil
    local n = (PK.last and PK.last.n or 0) + 1
    local mode = PK.drawMode()
    PK.last = { n = n, why = mode, err = nil }
    if mode == "idle" or mode == "unselected" then
        if PK.frame then
            PK.hideDrawn()
        end
        return
    end
    local W = PK.map()
    if not (W and W.IsShown and W:IsShown()) then
        PK.last.why = "map closed"
        return
    end
    local layer = PK.layer()
    if not layer then
        PK.sizeZero = true
        PK.last.why = "zero size"
        PK.retryDraw()
        return
    end
    local lw, lh = layer:GetWidth(), layer:GetHeight()
    if not (lw and lh and lw > 0 and lh > 0) then
        PK.hideDrawn()
        PK.sizeZero = true
        PK.last.why = "zero size"
        PK.retryDraw()
        return
    end
    PK.retries = 0
    PK.retryLogged = nil
    PK.hideDrawn()
    if mode == "live" then
        PK.drawLiveRoute(layer, lw, lh)
        PK.last.why = "live"
    else
        PK.drawCands(layer, lw, lh)
        PK.last.why = "cands"
    end
end

function PK.Draw()
    if PK.drawing then
        return
    end
    PK.drawing = true
    local ok, err = xpcall(PK.drawNow, function(e)
        return tostring(e)
    end)
    PK.drawing = false
    if not ok then
        PK.last = {
            n = (PK.last and PK.last.n or 0) + 1,
            why = "ERROR",
            err = tostring(err),
        }
    end
end

-- ---------------------------------------------------------------- route labels
-- Dec 5 2026: the route pane at the bottom of the main panel is gone. Route 1
-- is picked at once; map pins switch to another route. Row text (PK.rowText) is still built
-- here for the next-step popup and the tests.

function PK.oneLine(fs)
    if fs.SetWordWrap then
        fs:SetWordWrap(false)
    end
    if fs.SetMaxLines then
        fs:SetMaxLines(1)
    end
    return fs
end

-- A candidate's label for the pin tooltips. A lone option says nothing the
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

-- ---------------------------------------------------------------- selection
-- The selection is the planned next step: the one quest the route line follows.
-- It changes only when a route for a quest starts (a pick) and clears when that
-- route ends. A click on a quest with no location leaves it as it is. The top row of
-- the tracker may show another quest; the line never follows that row.
PK.sel = nil

function PK.selectedQid()
    return PK.sel and PK.sel.qid or nil
end

function PK.selection()
    return PK.sel
end

-- True when the picked route belongs to the selection. The map line, the guide
-- and the minimap dots are drawn only then.
function PK.lineFollowsSelection()
    local t, s = PK.target, PK.sel
    if not (t and s) then
        return false
    end
    if s.qid or t.qid then
        return s.qid == asNumber(t.qid)
    end
    return s.title == t.title
end

-- Set (or clear, with nil) the selection from a route target. Everything that
-- marks the selection follows from here: the guide, the Three Lanes highlight
-- and the tracker's chosen quest. Returns true when the selected quest changed.
function PK.setSelection(t)
    local before = PK.selectedQid()
    if type(t) == "table" then
        PK.sel = { qid = asNumber(t.qid), title = t.title, stage = t.stage }
    else
        PK.sel = nil
    end
    local qid = PK.selectedQid()
    local G = NAV.G
    if G and G.st and asNumber(G.st.qid) ~= qid then
        -- A guide for anything but the selection would draw a line nobody asked for.
        G.Stop(true)
    end
    local LS = NAV.LS
    if qid and LS then
        LS.chosen = qid
    end
    local T = NAV.TL
    if T and T.markSelected and NAV.on("pickerMode") then
        T.markSelected(qid or T.selQid)
    end
    if LS and LS.applySelMarks then
        pcall(LS.applySelMarks)
    end
    return qid ~= before
end

-- ---------------------------------------------------------------- flow
-- Wipe everything a previous click left: the picker's own previews, pins and
-- state and the merged trip.
-- an earlier optimizer). Never touches the world map frame. PK.Open sets the
-- new target and candidates AFTER this, so nothing new is lost.
function PK.ClearAll()
    PK.Clear()
    NAV.Clear(true) -- empties NAV.sel, routedSig, routedFirst and cancels the guided route
end

-- The quest's NPC or object has no known spot: say so by name, in chat and on the bar.
function PK.noLocation(t)
    -- 0.2.7.28: the only open objectives need a profession the character does not have.
    if t and t.profSkip and #(t.points or {}) == 0 then
        local line = t.profSkip .. ". Not routed."
        NAV.P(line)
        if NAV.Bar then
            NAV.Bar.Update({
                title = tostring(t.title), quest = tostring(t.title), dist = t.profSkip, tag = "NEEDS PROFESSION",
                progress = 0, color = { 0.6, 0.65, 0.72 }, tip = line,
            }, true)
        end
        return line
    end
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
            tip = line .. "\nQuestmeister has no spot for it yet.",
        }, true)
    end
    return line
end

function PK.Open(row, lane)
    local qid = type(row) == "table" and asNumber(row.questID)
    if not qid then
        return false
    end
    -- Work out the targets first. With no location the current route and
    -- active guide stays as it is; only the notice is shown.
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
    local outerFrom = NAV.routeFrom
    if outerFrom == nil then
        NAV.routeFrom = "player" -- a quest row the player clicked
    end
    local ran, runErr = pcall(function()
    PK.ClearAll() -- only once there is a route to start
    PK.target, PK.cands, PK.chosen, PK.sentText = t, cands, nil, nil
    -- 0.2.0: Questmeister never opens or switches the world map. The previews draw when
    -- the player opens the map (OnShow / OnMapChanged / canvas size hooks).
    PK.hookMap()
    PK.Draw()
    -- Dec 5 2026: the route pane is gone. Route 1 is picked at once (PK.autoPick); with several
    -- routes the numbered map pins switch to another.
    PK.autoPick()
    if #cands > 1 then
        NAV.P(tostring(#cands) .. " routes for " .. tostring(t.title) .. (PK.chosen and ": route 1 started. " or ". ") .. "Click a numbered pin on the map to pick another.")
    end
    end)
    if outerFrom == nil then
        NAV.routeFrom = nil
        if NAV.RouteCommit then
            NAV.RouteCommit("player", ran and PK.chosen ~= nil and NAV.G ~= nil and NAV.G.st ~= nil)
        end
    end
    if not ran then
        error(runErr, 0)
    end
    return true
end

-- One route means nothing to choose between: start it now (Dec 5: a click on a turn-in
-- row should route there). Several routes still wait for a pick. Off with pickerAutoOne.
-- Dec 5 2026: a click always gives a next step. One route starts at once; with several,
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
    if #cands == 0 then
        -- No location for the next step: the running route and the selection stay
        -- as they are (as PK.Open does); only the notice is shown.
        PK.noLocation(t)
        return true
    end
    local outerFrom = NAV.routeFrom
    if outerFrom == nil then
        NAV.routeFrom = "step" -- an automatic quest step keeps the current owner
    end
    local ran, runErr = pcall(function()
        PK.ClearAll() -- only once there is a route to start
        PK.target, PK.cands, PK.chosen, PK.sentText = t, cands, nil, nil
        PK.Pick(1)
    end)
    if outerFrom == nil then
        NAV.routeFrom = nil
        if NAV.RouteCommit then
            NAV.RouteCommit("step", ran and PK.chosen ~= nil and NAV.G ~= nil and NAV.G.st ~= nil)
        end
    end
    if not ran then
        error(runErr, 0)
    end
    return true
end

-- One click on a numbered row or map pin. 0.2.1: every click prints exactly one chat line,
-- PK.chosen is set only after the native guide starts the route, and a Lua error is
-- caught and printed instead of failing silently (script errors are hidden by default).
function PK.Pick(i)
    -- A direct pick (numbered pin, row, /run) is a player route. Picks made by
    -- a map spot, PK.Open, or an automatic quest step carry that entry's owner.
    local before = PK.chosen
    local outer = NAV.routeFrom
    local mine = outer == nil
    if mine then
        NAV.routeFrom = "player"
    end
    local ok, err = xpcall(function()
        PK.pickBody(i)
    end, function(e)
        local trace = type(debugstack) == "function" and debugstack(2, 3, 0) or ""
        return tostring(e) .. (trace ~= "" and ("\n" .. trace) or "")
    end)
    if mine then
        NAV.routeFrom = outer
        local started = ok and PK.chosen ~= nil and PK.chosen ~= before and NAV.G ~= nil and NAV.G.st ~= nil
        if NAV.RouteCommit then
            NAV.RouteCommit("player", started and true or false)
        end
    end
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
        if next(NAV.sel) ~= nil then
            NAV.Clear(true)
        end
        local started, why = NAV.G.Start(stops, {
            num = n, color = PK.COLORS[n] or PK.COLORS[1], title = t.title, qid = t.qid,
            stage = cand.viaTurnIn and "questing" or t.stage, source = t.source,
            objNum = t.objNum, objCls = t.objCls, objFrom = t.objFrom,
        })
        if started then
            PK.chosen = n
            PK.setSelection(t)
            PK.sentText = "Questmeister is guiding (" .. tostring(NAV.G.st and NAV.G.st.how or "?") .. ")."
        else
            PK.sentText = "Not started: " .. tostring(why) .. ". Nothing picked yet."
        end
    else
        PK.sentText = "Not started: own navigation is off (/questmeister options). Nothing picked yet."
    end
    if not (PK.chosen and NAV.on("navOwn") and NAV.G) then
        NAV.P(head .. PK.sentText)   -- the guide prints its own one-line next step
    end
    PK.Draw()
    if PK.chosen then
        PK.showBar(true)
    end
end

-- Short source tag for the active bar.
function PK.sourceTag(src)
    src = tostring(src or "")
    if src:match("Questmeister") then
        return "Questmeister"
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
-- stops the active native guide.
function PK.Cancel()
    local had = PK.cands ~= nil
    if NAV.Pop then
        NAV.Pop.Hide("cleared")
    end
    PK.Clear()
    NAV.P(had and "picker cleared, guide stopped." or "picker was already empty.")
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
    PK.setSelection(nil) -- no route, no selection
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
    local own = check("navOwn", "Questmeister guides picked routes", y)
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

local QUIET_VERDICT = { VISIBLE = true, MAP_CLOSED = true, NO_ROUTE = true, FLIGHT = true }

function PK.samples()
    local src = {}
    local G = NAV.G
    local st = G and G.st
    if st and type(st.path) == "table" then
        for i = 1, math.min(5, #st.path) do
            src[#src + 1] = st.path[i]
        end
    elseif PK.cands and PK.chosen and PK.cands[PK.chosen] and type(PK.cands[PK.chosen].stops) == "table" then
        local stops = PK.cands[PK.chosen].stops
        for i = 1, math.min(5, #stops) do
            src[#src + 1] = stops[i]
        end
    end
    local out = {}
    for _, p in ipairs(src) do
        if type(p) == "table" then
            local sx, sy = PK.toShown(p, true)
            local ox, oy = PK.toShownOld(p, true)
            out[#out + 1] = { map = p.map, x = p.x, y = p.y, sx = sx, sy = sy, ox = ox, oy = oy }
        end
    end
    return out
end

function PK.framesAbove()
    local layer = PK.frame
    if not layer or type(EnumerateFrames) ~= "function" then
        return {}
    end
    local mine = order(get(layer, "GetFrameStrata") or "MEDIUM", get(layer, "GetFrameLevel") or 0)
    local pts = PK.grid(PK.view() or PK.canvas())
    local hits = {}
    local f = EnumerateFrames()
    local guard = 0
    while f and guard < 4000 and #hits < 8 do
        guard = guard + 1
        if f ~= layer then
            local strata = get(f, "GetFrameStrata") or "MEDIUM"
            local level = get(f, "GetFrameLevel") or 0
            if order(strata, level) > mine and PK.paintsAt(f, pts) then
                hits[#hits + 1] = { name = get(f, "GetName"), strata = strata, level = level }
            end
        end
        f = EnumerateFrames(f)
    end
    return hits
end

function PK.verdict()
    local last = PK.last or {}
    if last.why == "ERROR" or (type(last.err) == "string" and last.err ~= "") then
        return "ERROR"
    end
    local W = PK.map()
    if not (W and W.IsShown and W:IsShown()) then
        return "MAP_CLOSED"
    end
    local mode = PK.drawMode()
    if mode == "idle" then
        return "NO_ROUTE"
    end
    if mode == "unselected" then
        return "GATED"
    end
    if last.why == "map closed" then
        return "MAP_CLOSED"
    end
    if last.why == "zero size" or PK.sizeZero then
        return "ZERO_SIZE"
    end
    local canvas = PK.canvas()
    if PK.frame and canvas and PK.frame.GetParent and PK.frame:GetParent() ~= canvas then
        return "WRONG_CANVAS"
    end
    local G = NAV.G
    if mode == "live" and G and G.hideRouteDots and G.hideRouteDots() then
        return "FLIGHT"
    end
    local samples = PK.samples()
    local anyShown = false
    for _, s in ipairs(samples) do
        if s.sx then
            anyShown = true
        end
    end
    if #samples > 0 and not anyShown then
        return "NO_PROJECTION"
    end
    local stat = PK.stat or {}
    if (stat.pts or 0) > 0 and (stat.pieces or 0) == 0 then
        return "CLIPPED"
    end
    local shownDots, offView, tooSmall = 0, 0, 0
    local view = PK.rect(PK.view() or canvas)
    for _, d in ipairs(PK.dots or {}) do
        local core = d.core
        if core and core.IsShown and core:IsShown() then
            shownDots = shownDots + 1
            local w = get(core, "GetWidth") or 0
            if w < 2 then
                tooSmall = tooSmall + 1
            end
            if view then
                local l, b, rw, rh = get(core, "GetRect")
                if type(l) == "number" and type(b) == "number" and type(rw) == "number" and type(rh) == "number" then
                    local scale = get(core, "GetEffectiveScale") or 1
                    local cx, cy = (l + rw / 2) * scale, (b + rh / 2) * scale
                    if not rectHolds(view, { x = cx, y = cy }) then
                        offView = offView + 1
                    end
                end
            end
        end
    end
    if (stat.placed or 0) > 0 and shownDots == 0 then
        return "HIDDEN"
    end
    if shownDots > 0 and offView == shownDots then
        return "OFF_VIEW"
    end
    if PK.art and PK.frame then
        local ls = get(PK.frame, "GetFrameStrata") or "MEDIUM"
        local ll = get(PK.frame, "GetFrameLevel") or 0
        if order(PK.art.strata, PK.art.level) > order(ls, ll) then
            return "COVERED"
        end
    end
    if shownDots > 0 and tooSmall == shownDots then
        return "TOO_SMALL"
    end
    if shownDots > 0 or (stat.placed or 0) > 0 then
        return "VISIBLE"
    end
    if #samples > 0 and not anyShown then
        return "NO_PROJECTION"
    end
    if (stat.pts or 0) > 0 and (stat.pieces or 0) == 0 then
        return "CLIPPED"
    end
    return "NO_ROUTE"
end

local function frameLine(label, f)
    if not f then
        return label .. " none"
    end
    return string.format("%s %s strata %s level %s shown %s", label, tostring(get(f, "GetName") or "?"),
        tostring(get(f, "GetFrameStrata") or "?"), tostring(get(f, "GetFrameLevel") or "?"),
        (f.IsShown and f:IsShown()) and "yes" or "no")
end

function PK.reportText()
    local lines = {}
    local function add(s)
        lines[#lines + 1] = s
    end
    local W = PK.map()
    local shown = W and W.GetMapID and pcallVal(W.GetMapID, W)
    local G = NAV.G
    local st = G and G.st
    add("verdict " .. PK.verdict())
    add("build " .. tostring(PK.BUILD))
    add("shown map " .. tostring(shown) .. " " .. tostring(shown and ZF and ZF.mapName and ZF.mapName(shown) or ""))
    add("mode " .. PK.drawMode())
    local last = PK.last or {}
    add("last draw " .. tostring(last.why) .. " n " .. tostring(last.n) .. (last.err and (" err " .. last.err) or ""))
    add(frameLine("map", W))
    add(frameLine("view", PK.view()))
    add(frameLine("canvas", PK.canvas()))
    add(frameLine("layer", PK.frame))
    if PK.art then
        add(string.format("art %s strata %s level %s order %s", tostring(PK.art.name), tostring(PK.art.strata), tostring(PK.art.level), tostring(PK.art.order)))
    else
        add("art none")
    end
    local canvas = PK.canvas()
    if canvas and canvas.GetChildren then
        local kids = { canvas:GetChildren() }
        local listed = 0
        for _, kid in ipairs(kids) do
            if listed >= 8 then
                break
            end
            listed = listed + 1
            add("canvas child " .. frameLine(tostring(listed), kid))
        end
        if listed == 0 then
            add("canvas children none")
        end
    end
    local mgr = W and get(W, "GetPinFrameLevelsManager")
    local expl = mgr and get(mgr, "GetValidFrameLevel", "PIN_FRAME_LEVEL_MAP_EXPLORATION")
    add(string.format("pin levels exploration %s route %s pin min %s", tostring(expl), tostring(PK.layerLevel), tostring(PK.PIN_LEVEL_MIN)))
    local providers = 0
    if W and type(W.dataProviders) == "table" then
        for _ in pairs(W.dataProviders) do
            providers = providers + 1
        end
    elseif W and W.GetNumActivePins then
        providers = get(W, "GetNumActivePins") or 0
    end
    add("data providers " .. tostring(providers))
    add(string.format("methods canvas %s scroll %s map changed %s pin manager %s",
        (W and W.GetCanvas) and "yes" or "no",
        (W and W.ScrollContainer) and "yes" or "no",
        (W and W.OnMapChanged) and "yes" or "no",
        (W and W.GetPinFrameLevelsManager) and "yes" or "no"))
    add(string.format("picker cands %s chosen %s sel %s", tostring(PK.cands and #PK.cands or 0), tostring(PK.chosen), tostring(PK.sel and PK.sel.qid)))
    if st then
        add(string.format("guide how %s points %s taxi %s", tostring(st.how), tostring(st.path and #st.path or 0), (G.hideRouteDots and G.hideRouteDots()) and "hide" or "show"))
    else
        add("guide off")
    end
    local stat = PK.stat or {}
    add(string.format("stat pts %s pieces %s placed %s pins %s", tostring(stat.pts), tostring(stat.pieces), tostring(stat.placed), tostring(stat.pins)))
    local samples = PK.samples()
    if #samples == 0 then
        add("path none")
    end
    for i, s in ipairs(samples) do
        add(string.format("path %d map %s %.3f,%.3f shown %s,%s old %s,%s", i, tostring(s.map), s.x or -1, s.y or -1, tostring(s.sx), tostring(s.sy), tostring(s.ox), tostring(s.oy)))
    end
    local above = PK.framesAbove()
    if #above == 0 then
        add("above none")
    end
    for i, hit in ipairs(above) do
        add(string.format("above %d %s strata %s level %s", i, tostring(hit.name), tostring(hit.strata), tostring(hit.level)))
    end
    local text = table.concat(lines, "\n")
    local store = db()
    if type(store) == "table" then
        store.mapReport = text
    end
    return text
end

function PK.mapReport()
    local text = PK.reportText()
    print("|cff88ccffQuestmeister|r map report\n" .. text)
    return text
end

function PK.autoReport()
    local v = PK.verdict()
    local text = PK.reportText()
    if QUIET_VERDICT[v] then
        return v
    end
    if PK.saidVerdict == v then
        return v
    end
    PK.saidVerdict = v
    NAV.P("map " .. v .. " (" .. PK.BUILD .. "). /questmeister mapdebug for the full report.")
    return text
end

function PK.mapDebug()
    PK.artDirty = true
    PK.Draw()
    local text = PK.reportText()
    local v = PK.verdict()
    local panel = PK.debugPanel
    if not panel and CreateFrame and UIParent then
        panel = CreateFrame("Frame", "QuestmeisterMapDebug", UIParent)
        panel:SetSize(520, 320)
        panel:SetPoint("CENTER")
        if panel.SetFrameStrata then
            panel:SetFrameStrata("DIALOG")
        end
        panel:EnableMouse(true)
        if panel.EnableKeyboard then
            panel:EnableKeyboard(true)
        end
        local edit = CreateFrame("EditBox", nil, panel)
        edit:SetAllPoints(panel)
        if edit.SetMultiLine then
            edit:SetMultiLine(true)
        end
        if edit.SetAutoFocus then
            edit:SetAutoFocus(true)
        end
        if edit.SetFont then
            pcall(edit.SetFont, edit, PK.FONT, 12, "")
        end
        edit:SetScript("OnEscapePressed", function()
            panel:Hide()
        end)
        panel:SetScript("OnKeyDown", function(self, key)
            if key == "ESCAPE" then
                self:Hide()
            end
        end)
        panel.edit = edit
        if type(UISpecialFrames) == "table" then
            UISpecialFrames[#UISpecialFrames + 1] = "QuestmeisterMapDebug"
        end
        PK.debugPanel = panel
    end
    if panel and panel.edit then
        if panel.edit.SetText then
            panel.edit:SetText(text)
        end
        if panel.edit.HighlightText then
            panel.edit:HighlightText()
        end
        panel:Show()
    end
    NAV.P("mapdebug " .. v .. " (" .. PK.BUILD .. ")")
    return v
end

-- /questmeister navdebug: one or two chat lines to quote when a route does not show.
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
    if G and G.st then
        print(string.format("|cff88ccffQuestmeister|r navdebug: route %s, %s yd by %s, roads %s: %s", G.routeTag(), tostring(G.st.legYards and math.floor(G.st.legYards) or "?"),
            (G.st.how == "roads") and "road" or "straight line", NAV.on("navRoads") and "on" or "off", G.chain()))
    end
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
    -- draws dots and numbered pins only, never a solid line: a line on the map is another addon's.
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
