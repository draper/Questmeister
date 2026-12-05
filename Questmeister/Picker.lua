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
-- Direction B look. Our own textures (media/), a dark ink for rings and backings.
PK.TEX_DOT = "Interface\\AddOns\\Questmeister\\media\\qm-dot"
PK.TEX_DIAMOND = "Interface\\AddOns\\Questmeister\\media\\qm-diamond"
PK.FONT = "Fonts\\ARIALN.TTF"
PK.INK = { 0.05, 0.07, 0.10 }
PK.RING = 3                -- dark ring: this many px wider than the dot
PK.DOT_STEP = 13           -- picked route: px between dots
PK.DOT_MIN, PK.DOT_BIG = 4, 9 -- picked dot size at the player and at the goal
PK.FADE_FROM = 0.25        -- picked route alpha at the player end
PK.PREVIEW_STEP, PK.PREVIEW_DOT, PK.PREVIEW_ALPHA = 10, 3, 0.7
PK.DOT_MAX = 400
PK.TAG_DX, PK.TAG_DY = 7, 9 -- number tag offset from the diamond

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
                        out[#out + 1] = { map = map, x = x, y = y }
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
    else
        t.stage, t.noun = "questing", "cluster"
        local objs = type(logRow.objectives) == "table" and logRow.objectives or {}
        for n, o in ipairs(objs) do
            if not o.finished then
                local okA, pts, src = pcall(A.ObjectivePoints, qid, n, o.text, #objs)
                if okA and type(pts) == "table" and #pts > 0 then
                    t.points, t.source, t.objNum, t.objText = pts, src, n, o.text
                    break
                end
                local okQ, s = pcall(qfSeenStop, qid, false, n, title)
                if okQ and s then
                    t.points, t.source, t.objNum, t.objText = { { map = s.map, x = s.x, y = s.y } }, "ForeverDB qfSeen objective", n, o.text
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
        g.dest = { map = best.map, x = best.x, y = best.y }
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
-- the neighbouring zones there. On the stock map anything outside 0..1 is off the map.
function PK.toShown(p)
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
    if type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        return x, y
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
    for _, d in ipairs(PK.dots) do
        d.ring:Hide()
        d.core:Hide()
    end
    for _, b in ipairs(PK.pins) do
        b:Hide()
    end
end

-- One bead: a thin dark ring under a colored core, centered on canvas fractions x, y.
function PK.bead(n, x, y, c, size, alpha)
    local f = PK.frame
    n.dot = n.dot + 1
    local d = PK.dots[n.dot]
    if not d then
        d = {
            ring = f:CreateTexture(nil, "ARTWORK", nil, 1),
            core = f:CreateTexture(nil, "ARTWORK", nil, 2),
        }
        d.ring:SetTexture(PK.TEX_DOT)
        d.core:SetTexture(PK.TEX_DOT)
        PK.dots[n.dot] = d
    end
    local px, py = x * n.w, -y * n.h
    d.ring:SetVertexColor(PK.INK[1], PK.INK[2], PK.INK[3], 0.85 * alpha)
    d.ring:SetSize(size + PK.RING, size + PK.RING)
    d.ring:ClearAllPoints()
    d.ring:SetPoint("CENTER", f, "TOPLEFT", px, py)
    d.ring:Show()
    d.core:SetVertexColor(c[1], c[2], c[3], alpha)
    d.core:SetSize(size, size)
    d.core:ClearAllPoints()
    d.core:SetPoint("CENTER", f, "TOPLEFT", px, py)
    d.core:Show()
end

-- Direction B (Ed, Dec 5 2026, "no line, just dots"): a route is spaced dots only, no
-- stroke between them. pts are canvas fractions, from the player out. A picked route
-- fades in from the player and its dots grow toward the goal; a preview is small faint
-- dots. Returns the number of legs drawn.
function PK.dotPath(n, pts, c, picked)
    local w, h = n.w, n.h
    if #pts < 2 or not (w and h and w > 0 and h > 0) then
        return 0
    end
    local total = 0
    local lens = {}
    for k = 2, #pts do
        local dx, dy = (pts[k].x - pts[k - 1].x) * w, (pts[k].y - pts[k - 1].y) * h
        lens[k] = math.sqrt(dx * dx + dy * dy)
        total = total + lens[k]
    end
    if total <= 0 then
        return 0
    end
    local step = picked and PK.DOT_STEP or PK.PREVIEW_STEP
    local count = math.min(PK.DOT_MAX, math.max(1, math.floor(total / step)))
    step = total / count
    local k, done = 2, 0
    for i = 1, count do
        local at = i * step
        while k < #pts and done + lens[k] < at do
            done = done + lens[k]
            k = k + 1
        end
        local u = lens[k] > 0 and (at - done) / lens[k] or 1
        local x = pts[k - 1].x + (pts[k].x - pts[k - 1].x) * u
        local y = pts[k - 1].y + (pts[k].y - pts[k - 1].y) * u
        local t = at / total
        if picked then
            PK.bead(n, x, y, c, PK.DOT_MIN + (PK.DOT_BIG - PK.DOT_MIN) * t, PK.FADE_FROM + (1 - PK.FADE_FROM) * t)
        else
            PK.bead(n, x, y, c, PK.PREVIEW_DOT, PK.PREVIEW_ALPHA)
        end
    end
    return #pts - 1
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
    PK.calibrateStitch()
    local here = NAV.playerPos()
    local n = { dot = 0, w = lw, h = lh }
    local want, drawn = 0, 0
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
                local hx, hy = PK.toShown(here)
                if hx then
                    pts[1] = { x = hx, y = hy }
                end
            end
            local lastX, lastY
            for _, s in ipairs(route) do
                local sx, sy = PK.toShown(s)
                if sx then
                    pts[#pts + 1] = { x = sx, y = sy }
                    lastX, lastY = sx, sy
                end
            end
            if #pts >= 2 then
                PK.dotPath(n, pts, c, picked)
                drawn = drawn + #cand.stops
            end
            local dx, dy = PK.toShown(cand.stops[1])
            if dx then
                PK.pin(i, dx, dy, c, cand)
            elseif lastX then
                PK.pin(i, lastX, lastY, c, cand)
            end
        end
    end
    PK.drawn, PK.drawWant = drawn, want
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
    r.badge = r:CreateTexture(nil, "ARTWORK")
    r.badge:SetSize(14, 14)
    r.badge:SetPoint("LEFT", r, "LEFT", 0, 0)
    r.num = T.fs(r, "GameFontNormalSmall", 10, 0, 0, 0)
    r.num:SetPoint("CENTER", r.badge, "CENTER", 0, 0)
    r.num:SetJustifyH("CENTER")
    r.text = PK.oneLine(T.fs(r, "GameFontHighlightSmall", 10, 0.9, 0.9, 0.9))
    r.text:SetPoint("LEFT", r.badge, "RIGHT", 5, 0)
    r.text:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r:SetScript("OnClick", function(self)
        PK.Pick(self.candNum)
    end)
    s.rows[i] = r
    return r
end

-- A candidate's label for the strip and pin tooltips. A lone option says nothing the
-- number does not ("only known giver spot"), so it gets no label.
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
            r.num:SetText(tostring(i))
            local yd = PK.legYards(here, cand.stops)
            local mins = yd and string.format("~%.1f min straight-line", yd / ZF.RUN_YARDS_PER_MIN) or "distance unknown"
            local dir = PK.bearing(here, cand.stops[1])
            local mark = (PK.chosen == i) and " |cff1eff00(picked)|r" or ""
            local label = PK.candText(cand)
            r.text:SetText((label ~= "" and (label .. " - ") or "") .. mins .. (dir and (", " .. dir) or "") .. mark)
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
        NAV.P("no known location for " .. t.title .. " (" .. t.stage .. "). Not inventing a route.")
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
        NAV.P("pick ignored: route " .. tostring(PK.chosen) .. " is already picked for " .. tostring(t.title) .. ". Click the quest again to choose another.")
        return
    end
    local stops = {}
    for k, s in ipairs(cand.stops) do
        local label = (k == #cand.stops and cand.viaTurnIn) and (t.title .. " (turn in)") or (t.title .. " (" .. cand.label .. ")")
        stops[#stops + 1] = { map = s.map, x = s.x, y = s.y, title = label }
    end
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
    NAV.P(head .. PK.sentText)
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
    local arrow = check("navLiveArrow", "Live arrow (uses a timer while guiding; off by default)", y, function(on)
        if NAV.G then
            NAV.G.Command(on and "arrow on" or "arrow off")
        end
    end)
    return function()
        c:SetChecked(NAV.on("pickerMode"))
        box:SetText(tostring(PK.maxRoutes()))
        own:SetChecked(NAV.on("navOwn"))
        arrow:SetChecked(NAV.on("navLiveArrow"))
    end
end

-- Hooks: in picker mode a left click on a quest row opens the picker instead of
-- adding to the merged trip, and accepting a quest never auto-routes.
local baseRowClick = NAV.OnRowClick
function NAV.OnRowClick(btn, mouseButton)
    if NAV.on("pickerMode") and mouseButton ~= "RightButton" then
        local row = btn and btn.questRow
        if type(row) == "table" and asNumber(row.questID) then
            return PK.Open(row, btn.laneKey)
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
