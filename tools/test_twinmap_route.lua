-- Guide me publishes its stops through Twinmap's route API when that API is there.
-- Usage: lua5.1 tools/test_twinmap_route.lua <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then
        passed = passed + 1
        io.write("PASS ", name, "\n")
    else
        failed = failed + 1
        io.write("FAIL ", name, "\n")
    end
end

local who, realm = "Aldric", "Forever"
function UnitName() return who end
function GetRealmName() return realm end
local completed = {}
C_QuestLog = {
    IsQuestFlaggedCompleted = function(qid) return completed[qid] and true or false end,
}
QUESTMEISTER_DB = { twinmapByChar = {} }

local logRows = {
    [7] = { questID = 7, title = "Kobold Camp Cleanup", zone = "Elwynn Forest" },
    [33] = { questID = 33, title = "Wolves Across the Border", zone = "Elwynn Forest" },
}
local spots = {
    [7] = { map = 1429, x = 0.42, y = 0.66, title = "Kobold Camp Cleanup" },
    [33] = { map = 1429, x = 0.48, y = 0.42, title = "Wolves Across the Border" },
}
local NAV
NAV = {
    sel = {}, seq = 0, trip = { stops = {} }, byID = logRows,
    playerPos = function() return { map = 1429, x = 0.50, y = 0.50 } end,
    objectiveStop = function(row)
        local s = spots[row.questID]
        return s and { map = s.map, x = s.x, y = s.y, title = s.title } or nil
    end,
    turnInStop = function(qid, title)
        local s = spots[qid]
        return s and { map = s.map, x = s.x, y = s.y, title = title or s.title } or nil
    end,
    pickupStop = function(qid, title)
        local s = spots[qid]
        return s and { map = s.map, x = s.x, y = s.y, title = title or s.title } or nil
    end,
    G = { Stop = function() end },
    Recalc = function()
        local trip = {}
        for qid in pairs(NAV.sel) do
            local s = spots[qid]
            if s then
                trip[#trip + 1] = { map = s.map, x = s.x, y = s.y, title = s.title, questID = qid }
            end
        end
        NAV.trip.stops = trip
    end,
}
Questmeister = {
    RouteTo = function() return true end,
    RefreshQuestLog = function() end,
}

local QM = {
    NAV = NAV,
    public = function(v) return v end,
    pcallVal = function(fn, ...)
        if type(fn) ~= "function" then return nil end
        local o, a, b = pcall(fn, ...)
        if o then return a, b end
    end,
    asNumber = function(v) return tonumber(v) end,
    playerLevelNow = function() return 20 end,
    db = function() return QUESTMEISTER_DB end,
}
assert(loadfile(REPO .. "/Questmeister/GuideMe.lua"))("Questmeister", QM)
local GM = QM.GuideMe

local combat = false
function InCombatLockdown() return combat end
local regen
function CreateFrame()
    local f = { events = {} }
    f.RegisterEvent = function(self, event) self.events[event] = true end
    f.SetScript = function(self, _, fn)
        if self.events.PLAYER_REGEN_ENABLED then regen = fn end
    end
    return f
end

local printed = {}
local realPrint = print
print = function(...)
    printed[#printed + 1] = table.concat({ ... }, " ")
    realPrint(...)
end

local function mockApi(withRoute)
    local mock = { calls = {}, owner = nil, playerRoute = false, routeApi = withRoute }
    mock.api = {
        v1 = {
            version = withRoute and 3 or 2,
            Has = function(name)
                if name == "route" then return mock.routeApi and true or false end
                return name ~= "pick"
            end,
            Register = function()
                local me = {
                    Panel = function() return { Changed = function() end, IsShown = function() return false end } end,
                    Guide = function() return { Changed = function() end, IsShown = function() return false end } end,
                    Marks = function() return { Changed = function() end, IsShown = function() return false end } end,
                }
                if withRoute then
                    me.Route = function(_, def)
                        mock.calls[#mock.calls + 1] = { op = "Route", def = def }
                        if mock.playerRoute then
                            return true
                        end
                        mock.owner = "Questmeister"
                        mock.route = def
                        return true
                    end
                    me.ClearRoute = function()
                        mock.calls[#mock.calls + 1] = { op = "ClearRoute" }
                        if mock.owner == "Questmeister" then
                            mock.owner = nil
                            mock.route = nil
                        end
                        return true
                    end
                end
                return me
            end,
        },
    }
    return mock
end

local function loadBridge(mock)
    TwinmapAPI = mock.api
    QM.TwinmapBridge = nil
    assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))("Questmeister", QM)
    return QM.TwinmapBridge
end

-- Official Twinmap without the route API: Guide me still starts, and nothing calls Route.
local plain = mockApi(false)
local bridge = loadBridge(plain)
ok(bridge and bridge.active, "the bridge loads when Twinmap has no route API")
GM.picks, GM.order, GM.guiding = {}, {}, false
GM.toggle(7, "Kobold Camp Cleanup")
GM.toggle(33, "Wolves Across the Border")
local started = GM.start()
ok(started == true, "Guide me still starts without the route API")
ok(#plain.calls == 0, "no route call goes out when Twinmap has no route API")
GM.clear()

-- Route API: Guide me publishes the ordered stops with next = 1.
local mock = mockApi(true)
bridge = loadBridge(mock)
GM.picks, GM.order, GM.guiding = {}, {}, false
GM.toggle(7, "Kobold Camp Cleanup")
GM.toggle(33, "Wolves Across the Border")
ok(GM.start() == true, "Guide me starts when the route API is present")
local published = mock.calls[#mock.calls]
ok(published and published.op == "Route" and published.def and published.def.next == 1, "Guide me publishes the route with next 1")
ok(published and published.def.stops and #published.def.stops == 2, "both remaining stops are published")
ok(published and published.def.stops[1].x > 0 and published.def.stops[1].x < 1, "route coordinates stay in the 0 to 1 range")

-- A finished stop republishes the remaining stops.
completed[7] = true
GM.advance(7)
local again = mock.calls[#mock.calls]
ok(again and again.op == "Route" and again.def and #again.def.stops == 1, "a finished stop republishes the remaining route")
ok(again and again.def.stops[1].title == "Wolves Across the Border", "the remaining stop is the unfinished pick")

-- Clear picks clears a route Questmeister set.
GM.clear()
ok(mock.calls[#mock.calls].op == "ClearRoute", "Clear picks clears the Twinmap route")

-- A player-built route is left alone, and the player is told once.
mock.playerRoute = true
mock.calls = {}
printed = {}
completed[7] = nil
GM.picks, GM.order, GM.guiding = {}, {}, false
GM.toggle(7, "Kobold Camp Cleanup")
ok(GM.start() == true, "Guide me still starts when a player route is already up")
local told = 0
for _, line in ipairs(printed) do
    if line:find("Clear your Twinmap route first", 1, true) then told = told + 1 end
end
-- Twinmap gives no way to see whose route it is, so no warning is printed.
ok(told == 0, "a route the player made in Twinmap prints no warning")
GM.clear()

-- Combat queues the route and sends it after combat.
mock.playerRoute = false
mock.calls = {}
combat = true
GM.picks, GM.order, GM.guiding = {}, {}, false
GM.toggle(33, "Wolves Across the Border")
ok(GM.start() == true, "Guide me starts during combat")
ok(#mock.calls == 0, "no route call goes out during combat")
combat = false
ok(type(regen) == "function", "the bridge listens for the end of combat")
regen()
ok(mock.calls[1] and mock.calls[1].op == "ClearRoute" and mock.calls[2] and mock.calls[2].op == "Route", "the queued route goes out after combat, cleared first because Guide me was started on purpose")

-- Login republishes a kept Guide me route.
mock.calls = {}
GM.guiding = true
bridge.publishGuideRoute()
-- The same Guide me route was sent before; sending it again would bring back a
-- route the player cleared in Twinmap, so login leaves it alone.
ok(#mock.calls == 0, "login does not send the same Guide me route again")

print = realPrint
io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
