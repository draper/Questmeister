-- Questmeister Flight.lua (Dec 5 2026): flight masters in the route.
-- Request: "You should route me to flight master if in other zone." When the next stop is in another
-- zone on the player's continent, the guide goes to the nearest flight master the player can use,
-- says "Fly to <flight point>", then continues from the flight point to the stop.
-- Data: FlightData.lua (our own table, built from QuestieDB_Forever by tools/flightgen.py) for
-- where the masters are and which faction uses them; the game's taxi map (TAXIMAP_OPENED:
-- NumTaxiNodes, TaxiNodeGetType, TaxiNodeName) for which flight points the player knows, saved
-- in QUESTMEISTER_DB.taxi. Never Shortest Path Forever's or OpenMap's data.
local _, QM = ...
local NAV, ZF = QM.NAV, QM.ZF
local asNumber, db, pcallVal, public = QM.asNumber, QM.db, QM.pcallVal, QM.public

local F = { maps = {}, skipped = 0 }
NAV.Fly = F

F.MIN_WALK = 900         -- a stop closer than this (straight) is walked, not flown to
F.GAIN = 400             -- the landing point must be this much closer to the stop than the player is
F.MAX_START = 2500       -- a flight master farther than this from the player is not worth the walk
F.ARRIVE_START = 30      -- close enough to talk to the flight master
F.ARRIVE_LAND = 60       -- landed
F.NEAR_NODE = 250        -- a visited node this close to a master is that master
F.KNOWN = { CURRENT = true, REACHABLE = true, DISTANT = true }

-- "A" or "H" for the player's faction, nil when the game does not say.
function F.faction()
    local f = UnitFactionGroup and public(pcallVal(UnitFactionGroup, "player"))
    if f == "Alliance" then
        return "A"
    elseif f == "Horde" then
        return "H"
    end
    return nil
end

-- Game map for a Questie area id (tests replace this).
function F.mapForArea(area)
    local A = QM.QuestieFeedAdapter
    if not (A and A.UiMapForArea) then
        return nil
    end
    local zone = A.ZoneArea and A.ZoneArea(area) or area
    return A.UiMapForArea(area) or (zone ~= area and A.UiMapForArea(zone)) or nil
end

local function placeName(map, area)
    local zone = ZF.mapName(map)
    local sub = area and ZF.zoneFeedAreaName(area) or nil
    if sub and zone and sub ~= zone then
        return sub .. ", " .. zone, sub, zone
    end
    return zone or sub or ("map " .. tostring(map)), sub, zone
end

-- Every master (and dock) with a game map, a place name and world yards. Built once.
function F.points(force)
    if F.list and not force then
        return F.list
    end
    local list = {}
    F.skipped = 0
    for _, e in ipairs(F.source or QM.NAV_FLIGHTS or {}) do
        local map = e.map or F.mapForArea(e.area)
        if map then
            local p = { id = e.id, npc = e.name, area = e.area, map = map, x = e.x / (e.map and 1 or 100), y = e.y / (e.map and 1 or 100), f = e.f or "AH", k = e.k or "flight" }
            p.label, p.sub, p.zone = placeName(map, e.area)
            NAV.fillWorld(p)
            if p.wx then
                list[#list + 1] = p
            else
                F.skipped = F.skipped + 1
            end
        else
            F.skipped = F.skipped + 1
        end
    end
    F.list = list
    return list
end

local function usable(p, f)
    return f == nil or p.f:match(f) ~= nil
end

-- ------------------------------------------------------------------ taxi map cache
-- Whenever the taxi map opens: which flight points the player knows, and where the one they
-- are standing at is, so a master can be matched to the node it belongs to.
function F.Record()
    local n = NumTaxiNodes and tonumber(public(pcallVal(NumTaxiNodes))) or 0
    if n <= 0 then
        return false
    end
    local nodes, at = {}, {}
    local keep = db().taxi
    if type(keep) == "table" and type(keep.at) == "table" then
        for name, p in pairs(keep.at) do
            at[name] = p
        end
    end
    for i = 1, n do
        local ntype = TaxiNodeGetType and public(pcallVal(TaxiNodeGetType, i))
        local name = TaxiNodeName and public(pcallVal(TaxiNodeName, i))
        if type(name) == "string" and name ~= "" and F.KNOWN[ntype] then
            nodes[name] = ntype
            if ntype == "CURRENT" then
                local here = NAV.playerPos()
                if here then
                    at[name] = { map = here.map, x = here.x, y = here.y }
                end
            end
        end
    end
    db().taxi = { nodes = nodes, at = at, v = 1 }
    return true
end

-- The taxi node name a master belongs to when the player knows it, else nil.
function F.knownName(p)
    local t = db().taxi
    if type(t) ~= "table" then
        return nil
    end
    for name, spot in pairs(t.at or {}) do
        if spot.map == p.map then
            local d = NAV.yards(p, { map = spot.map, x = spot.x, y = spot.y })
            if d and d <= F.NEAR_NODE then
                return name
            end
        end
    end
    local sub = p.sub and p.sub:lower() or nil
    if sub then
        for name in pairs(t.nodes or {}) do
            local head = (name:match("^[^,]+") or name):lower()
            if head ~= "" and (sub:sub(1, #head) == head or head:sub(1, #sub) == sub) then
                return name
            end
        end
    end
    return nil
end

-- ------------------------------------------------------------------ plan
local function nearest(list, from, skip)
    local best, bestD
    for _, p in ipairs(list) do
        if p ~= skip then
            local d = NAV.yards(from, p)
            if d and (not bestD or d < bestD) then
                best, bestD = p, d
            end
        end
    end
    return best, bestD
end

-- A flight plan from `here` to `stop` (another zone, same continent), or nil and why.
-- Returns { a = start master, b = landing master, aName, bName, note, why }.
function F.plan(here, stop)
    if not (here and stop and NAV.on("navFlights")) then
        return nil, "off"
    end
    NAV.fillWorld(here)
    NAV.fillWorld(stop)
    if not (here.wx and stop.wx) or here.wi ~= stop.wi then
        return nil, "other continent"
    end
    if here.map == stop.map or (NAV.G and NAV.G.sameZone(here, stop)) then
        return nil, "same zone"
    end
    local straight = NAV.yards(here, stop)
    if not straight or straight < F.MIN_WALK then
        return nil, "close enough to walk"
    end
    local f = F.faction()
    local pool = {}
    for _, p in ipairs(F.points()) do
        if p.k == "flight" and usable(p, f) and p.wi == here.wi then
            pool[#pool + 1] = p
        end
    end
    local a, ad = nearest(pool, here)
    if not a or ad > F.MAX_START then
        return nil, "no flight master near you"
    end
    local b, note
    local nearestAll = nearest(pool, stop, a)
    local nearestName = nearestAll and F.knownName(nearestAll)
    if nearestAll and nearestName then
        b = nearestAll
    else
        local known = {}
        for _, p in ipairs(pool) do
            if p ~= a and F.knownName(p) then
                known[#known + 1] = p
            end
        end
        b = nearest(known, stop, a)
        if b and nearestAll then
            note = "Not discovered yet: " .. nearestAll.label
        end
    end
    if not b then
        return nil, "no known flight point to fly to"
    end
    local bd = NAV.yards(b, stop)
    if not bd or bd + F.GAIN >= straight then
        return nil, "the landing is not closer"
    end
    local bName = F.knownName(b)
    return {
        a = a, b = b, note = note,
        aStop = {
            map = a.map, x = a.x, y = a.y, title = "Flight master " .. a.npc, verb = "flightstart", who = a.npc,
            area = a.area, fly = true, arrive = F.ARRIVE_START, toLabel = bName or b.label,
        },
        bStop = {
            map = b.map, x = b.x, y = b.y, title = "Fly to " .. (bName or b.label), verb = "fly", who = b.npc,
            area = b.area, fly = true, arrive = F.ARRIVE_LAND, fpLabel = bName or b.label, note = note,
        },
    }
end

-- The nearest boat or zeppelin dock on the player's continent (for a stop across the sea).
function F.dock(here)
    if not here then
        return nil
    end
    NAV.fillWorld(here)
    local f = F.faction()
    local pool = {}
    for _, p in ipairs(F.points()) do
        if (p.k == "zeppelin" or p.k == "boat") and usable(p, f) and p.wi == here.wi then
            pool[#pool + 1] = p
        end
    end
    return (nearest(pool, here))
end

-- ------------------------------------------------------------------ events
F.ev = CreateFrame("Frame")
F.ev:RegisterEvent("TAXIMAP_OPENED")
F.ev:SetScript("OnEvent", function()
    pcall(F.Record)
end)
