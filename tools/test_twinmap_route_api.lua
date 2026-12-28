-- Questmeister and Twinmap's route API as changed in Twinmap PR 724.
-- Usage: lua5.1 tools/test_twinmap_route_api.lua <repo>

dofile((arg[1] or ".") .. "/tools/qm_harness.lua")

GetRealmName = function() return "" end
UnitLevel = function() return 33 end
REGION[1443] = { 1, -2545.83, -262.50, 452.08, 4233.33 }
pos.map = 1443; pos.mx = 0.34; pos.my = 0.20; pos.inst = 1
zoneName = "Desolace"

local log = {}
local refuse = false
local function surf()
    return { SetAvailable = function() end, IsShown = function() return false end, Update = function() return true end, Set = function() return true end, Changed = function() end }
end
local function twin(routeApi)
    return { v1 = {
        version = routeApi and 3 or 2,
        Has = function(n) return n ~= "route" or routeApi end,
        IsConnected = function() return true end,
        On = function() end,
        Register = function()
            local me = { Panel = surf, Guide = surf, Marks = surf, Feed = surf }
            if routeApi then
                me.Route = function(_, spec)
                    if spec == nil then
                        log[#log + 1] = "clear"
                        return true
                    end
                    local t = {}
                    for _, st in ipairs(spec.stops or {}) do t[#t + 1] = tostring(st.title) end
                    log[#log + 1] = "set:" .. table.concat(t, "|") .. "@" .. tostring(spec.next)
                    if refuse then return nil, "stop 1 is not a place with a title" end
                    return true
                end
                me.ClearRoute = function() log[#log + 1] = "clear" return true end
                me.AdvanceRoute = function() log[#log + 1] = "advance" return true end
            end
            return me
        end,
    } }
end
local function sent() return table.concat(log, " ;; ") end

local function saved(on)
    return { twinmapByChar = { ["Knore-"] = {
        guidePicks = { [642] = { title = "The Princess Trapped", qid = 642 } },
        guideOrder = { [1] = 642 },
        lane = "turn", scope = "global", nearby = false, guideMe = on or false,
    } } }
end
local function fresh(api, on)
    TwinmapAPI = api
    login(saved(on))
    advance(1, 5)
    log = {}
end
local function guideOn()
    qm.GuideMe.toggle(647, "MacKreel Moonshine")
    local okg = qm.GuideMe.start()
    advance(1, 3)
    return okg
end
local PTS = { { map = 1443, x = 0.21, y = 0.81, title = "A" }, { map = 1443, x = 0.3, y = 0.3, title = "B" }, { map = 1443, x = 0.4, y = 0.4, title = "C" } }
local GUIDE = "clear ;; set:The Princess Trapped|MacKreel Moonshine@1"
local ABC = "clear ;; set:A|B|C@1"

fresh(twin(true))
ok(guideOn() == true, "guide: Guide me starts")
ok(sent():sub(-#GUIDE) == GUIDE, "guide: Guide me clears, then sets its route (sent " .. sent() .. ")")
log = {}
fire("QUEST_LOG_UPDATE")
advance(2, 5)
ok(sent() == "", "guide: a quest log update does not send the same route again (sent " .. sent() .. ")")
log = {}
qm.GuideMe.start()
advance(1, 3)
ok(sent() == GUIDE, "guide: starting Guide me again clears, then sets the same route (sent " .. sent() .. ")")

fresh(twin(true))
Questmeister.RouteTo(PTS)
advance(1, 3)
ok(sent() == ABC, "explicit: a player route clears, then sets it (sent " .. sent() .. ")")
log = {}
Questmeister.RouteTo(PTS)
advance(1, 3)
ok(sent() == ABC, "explicit: asking for the same route again clears, then sets it (sent " .. sent() .. ")")
log = {}
qm.NAV.G.arrive()
advance(1, 3)
ok(sent() == "advance", "step: reaching a stop steps Twinmap on with AdvanceRoute (sent " .. sent() .. ")")
log = {}
fire("PLAYER_ENTERING_WORLD", false, false)
advance(3, 6)
ok(sent() == "", "loading screen: the same route is not sent again (sent " .. sent() .. ")")
log = {}
qm.NAV.G.Stop(false)
advance(1, 3)
ok(sent() == "clear", "end: stopping the route clears it in Twinmap (sent " .. sent() .. ")")

fresh(twin(true))
refuse = true
Questmeister.RouteTo(PTS)
advance(1, 3)
refuse = false
ok(qm.TwinmapBridge.routeOwned ~= true, "refused: a refused route is not marked as sent")
log = {}
qm.NAV.G.Stop(false)
advance(1, 3)
ok(sent() == "", "refused: ending it does not clear a route that was never set (sent " .. sent() .. ")")

do
    fresh(twin(true))
    guideOn()
    local db = QUESTMEISTER_DB
    TwinmapAPI = twin(true)
    log = {}
    login(db)
    fire("PLAYER_ENTERING_WORLD", true, true)
    advance(3, 8)
    ok(qm.GuideMe.guiding, "reload: Guide me is guiding after reload")
    ok(sent() == "", "reload: the Guide me route is not sent again (sent " .. sent() .. ")")
end

do
    fresh(twin(true))
    Questmeister.RouteTo(PTS)
    advance(1, 3)
    local db = QUESTMEISTER_DB
    TwinmapAPI = twin(true)
    log = {}
    login(db)
    advance(3, 8)
    ok(sent() == "clear", "reload: a leftover player route is cleared once Questmeister has none (sent " .. sent() .. ")")
end

do
    fresh(twin(true))
    Questmeister.RouteTo(PTS)
    advance(1, 3)
    local db = QUESTMEISTER_DB
    local mine = db.twinmapByChar["Knore-"] and db.twinmapByChar["Knore-"].twinmapRoute
    ok(type(mine) == "table", "character: the sent route is kept for this character")
    local other = db.twinmapByChar["Other-"]
    ok(other == nil or other.twinmapRoute == nil, "character: another character has no sent route")
end

fresh(twin(false))
guideOn()
Questmeister.RouteTo(PTS)
advance(3, 6)
ok(sent() == "", "no route API: nothing is sent (sent " .. sent() .. ")")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
