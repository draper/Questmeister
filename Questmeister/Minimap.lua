-- Questmeister Minimap.lua (Dec 5 2026): the guided route on the minimap.
-- Draws the rest of the current leg as spaced dots (the same dots-only look as the world map),
-- a diamond on the stop, and an edge marker when the stop is past the minimap's edge.
-- Positions come from world yards: the player and every path point are projected through
-- the zoom radius, the minimap size and (when the rotate option is on) the player's facing.
-- A fixed pool of textures is reused, nothing is created per update. No OnUpdate: the guide's
-- C_Timer ticker (Guide.lua, only while a route is guided) and its events call MM.update.
local _, QM = ...
local NAV = QM.NAV
local pcallVal, public = QM.pcallVal, QM.public

local MM = { axes = {}, last = {} }
NAV.MM = MM

MM.POOL = 18                  -- most route dots at once
MM.SPACING_PX = 12            -- screen pixels between dots
MM.START_PX = 9               -- first dot this far from the player arrow
MM.DOT_MIN, MM.DOT_MAX = 3, 5.5
MM.EDGE_PAD = 3               -- dots stop this far inside the rim
MM.DEST_PX = 12               -- diamond size
MM.TEX_DOT = "Interface\\AddOns\\Questmeister\\media\\qm-dot"
MM.TEX_RING = "Interface\\AddOns\\Questmeister\\media\\qm-ring"
MM.TEX_DIAMOND = "Interface\\AddOns\\Questmeister\\media\\qm-diamond"
MM.INK = { 0.043, 0.059, 0.078 }
MM.COLOR = { 0.35, 0.85, 0.95 }
-- Diameter in yards of the minimap disc for zoom levels 0 (widest) to 5, outdoors and inside
-- (the client's own figures; the radius is half).
MM.OUTSIDE = { [0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3 }
MM.INSIDE = { [0] = 300, 240, 180, 120, 80, 50 }

local function cvarNumber(name)
    if not GetCVar then
        return nil
    end
    return tonumber(public(pcallVal(GetCVar, name)))
end

-- True when the client is using its "inside" zoom setting. The client keeps one zoom for
-- outside (minimapZoom) and one for inside (minimapInsideZoom) and shows whichever applies; when
-- the two are equal this cannot tell them apart, so the setting navMinimapInside (nil = auto)
-- can force it. (The client's own inside-the-building check is not used.)
function MM.inside(zoom)
    local forced = QM.db().settings.navMinimapInside
    if forced ~= nil then
        return forced and true or false
    end
    local out, inn = cvarNumber("minimapZoom"), cvarNumber("minimapInsideZoom")
    if inn and out and inn ~= out and zoom == inn then
        return true
    end
    return false
end

-- Yards across the disc at the current zoom.
function MM.diameter()
    local zoom = 0
    if Minimap and Minimap.GetZoom then
        zoom = tonumber(public(pcallVal(Minimap.GetZoom, Minimap))) or 0
    end
    zoom = math.max(0, math.min(5, math.floor(zoom + 0.5)))
    local inside = MM.inside(zoom)
    return (inside and MM.INSIDE or MM.OUTSIDE)[zoom], zoom, inside
end

function MM.rotating()
    return GetCVar and public(pcallVal(GetCVar, "rotateMinimap")) == "1"
end

-- Unit vectors, in world yards, for "east" and "south" on a map. Found by sampling the map's
-- own transform, so it holds whatever the world axes mean.
local function axes(map, x, y)
    local cached = MM.axes[map]
    if cached ~= nil then
        return cached or nil
    end
    local d = (x > 0.5) and -0.01 or 0.01
    local x0, y0, i0 = QM.ZF.worldPos(map, x, y)
    local x1, y1, i1 = QM.ZF.worldPos(map, x + d, y)
    local x2, y2, i2 = QM.ZF.worldPos(map, x, y + ((y > 0.5) and -0.01 or 0.01))
    local ok = type(x0) == "number" and type(x1) == "number" and type(x2) == "number" and i0 == i1 and i0 == i2
    if ok then
        local dy = (y > 0.5) and -0.01 or 0.01
        local ex, ey = (x1 - x0) / d, (y1 - y0) / d
        local sx, sy = (x2 - x0) / dy, (y2 - y0) / dy
        local le, ls = math.sqrt(ex * ex + ey * ey), math.sqrt(sx * sx + sy * sy)
        if le > 1 and ls > 1 then
            MM.axes[map] = { ex / le, ey / le, sx / ls, sy / ls }
            return MM.axes[map]
        end
    end
    MM.axes[map] = false
    return nil
end

-- ------------------------------------------------------------------ texture pool
local function tex(f, layer, sub, path)
    local t = f:CreateTexture(nil, layer, nil, sub)
    t:SetTexture(path)
    t:Hide()
    return t
end

local function ensure()
    if MM.frame then
        return MM.frame
    end
    if not (Minimap and CreateFrame) then
        return nil
    end
    local f = CreateFrame("Frame", "QuestmeisterMinimapRoute", Minimap)
    f:SetAllPoints(Minimap)
    f:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 6)
    f:EnableMouse(false)
    f.dots = {}
    for k = 1, MM.POOL do
        f.dots[k] = { ring = tex(f, "OVERLAY", 1, MM.TEX_DOT), core = tex(f, "OVERLAY", 2, MM.TEX_DOT) }
    end
    f.destRing = tex(f, "OVERLAY", 3, MM.TEX_DIAMOND)
    f.destCore = tex(f, "OVERLAY", 4, MM.TEX_DIAMOND)
    f.edgeRing = tex(f, "OVERLAY", 3, MM.TEX_RING)
    f.edgeCore = tex(f, "OVERLAY", 4, MM.TEX_DIAMOND)
    f:Hide()
    MM.frame = f
    return f
end

local function put(t, x, y, size, c, a)
    t:ClearAllPoints()
    t:SetPoint("CENTER", Minimap, "CENTER", x, y)
    t:SetSize(size, size)
    t:SetVertexColor(c[1], c[2], c[3], a)
    t:Show()
end

function MM.hide(why)
    MM.last = { why = why or "off", dots = {}, shown = 0 }
    local f = MM.frame
    if not f then
        return
    end
    for _, d in ipairs(f.dots) do
        d.ring:Hide()
        d.core:Hide()
    end
    f.destRing:Hide()
    f.destCore:Hide()
    f.edgeRing:Hide()
    f.edgeCore:Hide()
    f:Hide()
end

function MM.summary()
    local l = MM.last or {}
    local d = l.dest
    return string.format("%s, %d shown, zoom %s %s%s, ticker %s", tostring(l.why), l.shown or 0, tostring(l.zoom),
        l.inside and "inside" or "outside", l.rotate and ", rotating" or "",
        (NAV.G and NAV.G.ticker) and "running" or "stopped") .. (d and string.format(", stop at %.0f,%.0f%s", d.x, d.y, d.edge and " (edge)" or "") or "")
end

function MM.shownCount()
    return MM.last and MM.last.shown or 0
end

-- ------------------------------------------------------------------ projection
-- Screen offset (pixels from the minimap centre, y up) of world point p seen from here.
local function project(ax, here, p, cosF, sinF, scale)
    local dx, dy = p.wx - here.wx, p.wy - here.wy
    local e = dx * ax[1] + dy * ax[2]        -- yards east
    local s = dx * ax[3] + dy * ax[4]        -- yards south
    local n = -s
    if cosF then
        e, n = e * cosF + n * sinF, -e * sinF + n * cosF
    end
    return e * scale, n * scale
end

function MM.update()
    local G = NAV.G
    local st = G and G.st
    if not (st and NAV.on("navMinimap")) then
        return MM.hide(st and "setting off" or "no route")
    end
    if G.hideRouteDots and G.hideRouteDots() then
        MM.sample = {}
        return MM.hide(G.onTaxi and G.onTaxi() and "taxi" or "flight")
    end
    local f = ensure()
    if not f then
        return MM.hide("no minimap")
    end
    local here = NAV.playerPos()
    if not (here and G.world(here) and here.wx) then
        return MM.hide("position unknown")
    end
    local ax = axes(here.map, here.x, here.y)
    if not ax then
        return MM.hide("no map axes")
    end
    local diameter, zoom, inside = MM.diameter()
    local width = tonumber(Minimap:GetWidth()) or 140
    if not (diameter and width > 10) then
        return MM.hide("no minimap size")
    end
    local scale = width / diameter           -- pixels per yard
    local R = width / 2
    local cosF, sinF
    local rotate = MM.rotating()
    if rotate then
        local facing = GetPlayerFacing and public(pcallVal(GetPlayerFacing))
        if type(facing) ~= "number" then
            return MM.hide("facing unknown")
        end
        cosF, sinF = math.cos(facing), math.sin(facing)
    end
    local color = st.color or MM.COLOR
    local stop = st.stops[st.idx]
    local path = st.path or {}
    local list
    if st.route and NAV.on("navRouteV2") and NAV.Route and NAV.Route.RemainingPoints then
        list = NAV.Route.RemainingPoints(st.route, G.onTaxi and G.onTaxi())
    end
    -- The rest of this leg, from the player to the stop, on the player's continent.
    local pts = { here }
    local source = list or {}
    if list then
        for i = 1, #source do
            local p = source[i]
            if G.world(p) and p.wi == here.wi then
                pts[#pts + 1] = p
            else
                break
            end
        end
    else
        for k = st.pi or 1, #path do
            local p = path[k]
            if G.world(p) and p.wi == here.wi then
                pts[#pts + 1] = p
            else
                break
            end
        end
        source = {}
        for k = st.pi or 1, #path do
            source[#source + 1] = path[k]
        end
    end
    MM.sample = source
    local dotsAt = {}
    local spacing = MM.SPACING_PX / scale
    local carry = MM.START_PX / scale
    local walked, maxWalk = 0, diameter * 1.5
    local ended = false
    for k = 2, #pts do
        local a, b = pts[k - 1], pts[k]
        local len = math.sqrt((b.wx - a.wx) ^ 2 + (b.wy - a.wy) ^ 2)
        local at = carry
        while at <= len and #dotsAt < MM.POOL and walked + at <= maxWalk do
            local t = at / len
            local pos = { wx = a.wx + (b.wx - a.wx) * t, wy = a.wy + (b.wy - a.wy) * t }
            local px, py = project(ax, here, pos, cosF, sinF, scale)
            if math.sqrt(px * px + py * py) > R - MM.EDGE_PAD then
                ended = true
                break
            end
            dotsAt[#dotsAt + 1] = { x = px, y = py }
            at = at + spacing
        end
        if ended or #dotsAt >= MM.POOL then
            break
        end
        carry = at - len
        walked = walked + len
    end
    -- The stop: a diamond inside the disc, an edge marker on the rim when it is past it.
    local dest
    if stop and G.world(stop) and stop.wi == here.wi then
        local px, py = project(ax, here, stop, cosF, sinF, scale)
        local r = math.sqrt(px * px + py * py)
        if r <= R - 6 then
            dest = { x = px, y = py, edge = false }
        else
            local u = (r > 0) and (R - 3) / r or 0
            dest = { x = px * u, y = py * u, edge = true }
        end
    end
    -- A dot never sits on the diamond.
    if dest and not dest.edge then
        for k = #dotsAt, 1, -1 do
            local dx, dy = dotsAt[k].x - dest.x, dotsAt[k].y - dest.y
            if math.sqrt(dx * dx + dy * dy) < MM.DEST_PX * 0.75 then
                table.remove(dotsAt, k)
            end
        end
    end
    if #dotsAt == 0 and not dest then
        return MM.hide("nothing in range")
    end
    -- Paint from the pool.
    local shown = 0
    for k, d in ipairs(f.dots) do
        local q = dotsAt[k]
        if q then
            local frac = math.min(1, math.sqrt(q.x * q.x + q.y * q.y) / R)
            local size = MM.DOT_MIN + (MM.DOT_MAX - MM.DOT_MIN) * frac
            local alpha = 0.5 + 0.5 * math.min(1, k / 3)
            put(d.ring, q.x, q.y, size + 2, MM.INK, 0.85 * alpha)
            put(d.core, q.x, q.y, size, color, alpha)
            shown = shown + 1
        else
            d.ring:Hide()
            d.core:Hide()
        end
    end
    f.destRing:Hide(); f.destCore:Hide(); f.edgeRing:Hide(); f.edgeCore:Hide()
    if dest and not dest.edge then
        put(f.destRing, dest.x, dest.y, MM.DEST_PX + 3, MM.INK, 0.9)
        put(f.destCore, dest.x, dest.y, MM.DEST_PX, color, 1)
        shown = shown + 1
    elseif dest then
        put(f.edgeRing, dest.x, dest.y, MM.DEST_PX - 1, color, 0.9)
        put(f.edgeCore, dest.x, dest.y, MM.DEST_PX - 5, color, 1)
        shown = shown + 1
    end
    f:Show()
    MM.last = {
        why = "ok", dots = dotsAt, dest = dest, shown = shown, radius = R, scale = scale,
        zoom = zoom, inside = inside, rotate = rotate and true or false, diameter = diameter,
    }
end
