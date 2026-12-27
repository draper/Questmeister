-- Private namespace and client shims for the embedded walking grid and planner.
-- Loaded before every other Routing/SPF file. Does not publish an addon-wide API.
local _, QM = ...

QuestmeisterSPF = QuestmeisterSPF or {}
local ns = QuestmeisterSPF
QM.SPF = ns

ns.broken = nil
ns.db = ns.db or {
    avoidHighZones = true,
    followRoads = true,
    roadDetour = 50,
    flightAllowance = 0,
    otherFaction = false,
    metres = false,
    useWaterWalking = true,
    hearthMinimumSavings = 0,
    teleportMinimumSavings = 0,
    anchors = {},
    flownTimes = {},
}
ns.charDB = ns.charDB or { taxi = {}, taxiNames = {}, avoided = {}, floor = nil }

-- Locale stand-in: hazard notes look up English keys.
ns.L = ns.L or setmetatable({}, {
    __index = function(_, key)
        return key
    end,
})

ns.core = ns.core or {
    RecordError = function() end,
    SafeCall = function(_, fn, ...)
        if type(fn) == "function" then
            return fn(...)
        end
    end,
}

local pending = {}
function ns.Init(fn)
    if type(fn) ~= "function" then
        return
    end
    if ns._ready then
        pcall(fn)
    else
        pending[#pending + 1] = fn
    end
end

function ns.FinishInit()
    ns._ready = true
    for i = 1, #pending do
        pcall(pending[i])
    end
    pending = {}
end

function ns.NowMs()
    local t = (GetTime and GetTime()) or 0
    local server = (GetServerTime and GetServerTime()) or t
    return ((type(server) == "number" and server or t) * 1000)
end

function ns.HasJourney()
    return false
end

function ns.TravelPolicyChanged()
end

function ns.KnownTaxiNodes()
    local known = ns.charDB and ns.charDB.taxi
    if type(known) == "table" and next(known) then
        return known
    end
    -- Until a flight map has been opened, treat every node of this faction as usable
    -- so estimates can still consider a known-style flight graph.
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local out = {}
    for id, node in pairs(ns.TaxiNodes or {}) do
        if not node.faction or node.faction == faction then
            out[id] = true
        end
    end
    return out
end

function ns.UsableTeleports()
    return {}, {}, {}
end

function ns.CurrentRide()
    return nil
end

function ns.JourneyWaterCost()
    if ns.PlanContext and ns.PlanContext.SwimCost then
        return ns.PlanContext.SwimCost()
    end
    return 3
end

function ns.TaxiName(id)
    local names = ns.charDB and ns.charDB.taxiNames
    local node = ns.TaxiNodes and ns.TaxiNodes[id]
    return (names and names[id]) or (node and node.name) or tostring(id)
end

-- Zone uiMapID under a world point. Uses the client when it can, otherwise the
-- shipped zone boxes.
function ns.ZoneMap(map, x, y)
    if C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D then
        local ok, uiMap, position = pcall(C_Map.GetMapPosFromWorldPos, map, CreateVector2D(x, y))
        if ok and uiMap then
            local info = C_Map.GetMapInfo and C_Map.GetMapInfo(uiMap)
            if info and Enum and Enum.UIMapType and info.mapType ~= Enum.UIMapType.Zone and C_Map.GetMapInfoAtPosition and position and position.GetXY then
                local zone = C_Map.GetMapInfoAtPosition(uiMap, position:GetXY())
                if zone and zone.mapID then
                    return zone.mapID, position, zone
                end
            end
            return uiMap, position, info
        end
    end
    local best, bestArea
    for id, zone in pairs(ns.Zones or {}) do
        if zone.map == map and x >= zone.minX and x <= zone.maxX and y >= zone.minY and y <= zone.maxY then
            local area = (zone.maxX - zone.minX) * (zone.maxY - zone.minY)
            if not bestArea or area < bestArea then
                best, bestArea = id, area
            end
        end
    end
    return best
end

-- Headless Lua tests have no CreateFrame. The real client already owns these
-- names; writing them from addon context taints Blizzard frames.
if type(CreateFrame) ~= "function" then
    if type(UNKNOWN) ~= "string" then
        UNKNOWN = "Unknown"
    end

    if type(canaccessvalue) ~= "function" then
        function canaccessvalue()
            return true
        end
    end

    if type(GetUnitSpeed) ~= "function" then
        function GetUnitSpeed()
            return 0, 7
        end
    end

    if type(GetServerTime) ~= "function" then
        function GetServerTime()
            return math.floor((GetTime and GetTime()) or 0)
        end
    end

    if type(GetFramerate) ~= "function" then
        function GetFramerate()
            return 60
        end
    end

    if type(geterrorhandler) ~= "function" then
        function geterrorhandler()
            return function(err)
                error(err, 0)
            end
        end
    end

    if type(UnitFactionGroup) ~= "function" then
        function UnitFactionGroup()
            return "Alliance"
        end
    end

    if type(UnitClass) ~= "function" then
        function UnitClass()
            return "Warrior", "WARRIOR", 1
        end
    end

    if type(UnitRace) ~= "function" then
        function UnitRace()
            return "Human", "Human", 1
        end
    end

    if type(UnitLevel) ~= "function" then
        function UnitLevel()
            return 60
        end
    end

    if type(C_SpellBook) ~= "table" then
        C_SpellBook = {}
    end
    if type(C_SpellBook.IsSpellKnown) ~= "function" then
        C_SpellBook.IsSpellKnown = function()
            return false
        end
    end

    if type(C_Spell) ~= "table" then
        C_Spell = {}
    end
    if type(C_Spell.IsSpellUsable) ~= "function" then
        C_Spell.IsSpellUsable = function()
            return false
        end
    end

    if type(C_MountJournal) ~= "table" then
        C_MountJournal = {}
    end
    if type(C_MountJournal.GetMountIDs) ~= "function" then
        C_MountJournal.GetMountIDs = function()
            return {}
        end
    end
    if type(C_MountJournal.GetMountInfoByID) ~= "function" then
        C_MountJournal.GetMountInfoByID = function()
            return nil
        end
    end

    if type(Enum) ~= "table" then
        Enum = {}
    end
    if type(Enum.CompressionMethod) ~= "table" then
        Enum.CompressionMethod = { Zlib = 1 }
    end
    if type(Enum.UIMapType) ~= "table" then
        Enum.UIMapType = { Zone = 3 }
    end

    if type(CreateVector2D) ~= "function" then
        function CreateVector2D(x, y)
            return {
                x = x,
                y = y,
                GetXY = function(self)
                    return self.x, self.y
                end,
            }
        end
    end
end

-- The adapter calls FinishInit after the remaining engine files have loaded.
