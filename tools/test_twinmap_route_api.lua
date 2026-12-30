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


-- Ends whatever is drawn and forgets the calls, keeping the same login.
local function reset()
    qm.GuideMe.clear()
    qm.NAV.Clear(true)
    qm.NAV.PK.Clear()
    if qm.NAV.G.st then qm.NAV.G.Stop(false) end
    qm.TwinmapBridge.pushRoute()
    advance(1, 3)
    log = {}
end
local function autoRoute(pts)
    local NAV = qm.NAV
    NAV.routeFrom = "auto"
    Questmeister.RouteTo(pts)
    NAV.routeFrom = nil
    log = {}
    NAV.RouteCommit("auto", true)
end
local function deliberateSend() return log[1] == "clear" and type(log[2]) == "string" and log[2]:sub(1, 4) == "set:" end
local ROW = { questRow = { questID = 33, title = "Wolves Across the Border" } }

-- Starting points that go through a player commit.
fresh(twin(true))
do
    SlashCmdList.QUESTMEISTER("nav 21 81")
    advance(1, 3)
    ok(deliberateSend(), "start: /qm nav clears, then sets the spot (sent " .. sent() .. ")")
    reset()
    mapState.shown = 1443
    keys.shift = true
    qm.NAV.PK.onCanvasDown(WorldMapFrame, "LeftButton")
    advance(0.2, 1)
    local up = qm.NAV.PK.onCanvasUp(WorldMapFrame, "LeftButton")
    keys.shift = false
    advance(1, 3)
    ok(up and deliberateSend(), "start: a map shift-click clears, then sets the spot (sent " .. sent() .. ")")
    reset()
    SlashCmdList.QUESTMEISTER("picker on")
    qm.NAV.PK.Open(qm.readLiveQuestLog()[1])
    advance(1, 3)
    ok(deliberateSend(), "start: a quest row through the picker clears, then sets it (sent " .. sent() .. ")")
    reset()
end

-- Picker mode: a left click on the anchored quest starts that quest's route.
do
    SlashCmdList.QUESTMEISTER("picker on")
    qm.NAV.PK.Open(qm.readLiveQuestLog()[1])
    advance(1, 3)
    qm.TwinmapBridge.act("go-next")
    advance(1, 3)
    ok(qm.NAV.on("pickerMode") and qm.NAV.anchorQid == 33, "picker: Go anchors the quest in picker mode")
    log = {}
    -- The player cleared the route in Twinmap; clicking the same quest shows it again.
    qm.NAV.OnRowClick({ questRow = qm.readLiveQuestLog()[1] }, "LeftButton")
    advance(1, 3)
    ok(sent() == "clear ;; set:Wolves Across the Border (only known cluster)@1", "picker: clicking the anchored quest after a Clear shows it again (sent " .. sent() .. ")")
    reset()

    SlashCmdList.QUESTMEISTER("picker off")
    qm.NAV.OnRowClick(ROW, "LeftButton")
    advance(1, 3)
    log = {}
    qm.NAV.OnRowClick(ROW, "LeftButton")
    advance(1, 3)
    ok(qm.NAV.sel[33] == nil and not sent():find("set:"), "trip: clicking the anchor with the picker off removes it (sent " .. sent() .. ")")
    SlashCmdList.QUESTMEISTER("picker on")
    reset()
end

-- An action that starts nothing leaves no deliberate mark behind.
do
    Questmeister.RouteTo(PTS)
    advance(1, 3)
    log = {}
    qm.NAV.RouteBestSet()
    advance(1, 3)
    qm.TwinmapBridge.pushRoute()
    ok(sent() == "", "leak: Route best set with nothing to route sends nothing later (sent " .. sent() .. ")")
    reset()

    QUESTMEISTER_DB.settings.pickerAutoOne = false
    qm.NAV.PK.Open(qm.readLiveQuestLog()[1])
    advance(1, 3)
    QUESTMEISTER_DB.settings.pickerAutoOne = nil
    ok(qm.NAV.G.st == nil and sent() == "", "leak: a picker that starts nothing sends nothing (sent " .. sent() .. ")")
    autoRoute(PTS)
    ok(sent() == "set:A|B|C@1", "leak: an automatic route after that is not deliberate (sent " .. sent() .. ")")
    reset()

    SlashCmdList.QUESTMEISTER("picker off")
    qm.NAV.OnRowClick(ROW, "LeftButton")
    advance(1, 3)
    ok(deliberateSend(), "trip: a quest row click clears, then sets the trip (sent " .. sent() .. ")")
    local once = sent()
    local drawn, owner = qm.NAV.G.st, qm.NAV.owner
    log = {}
    qm.NAV.Recalc("select")
    advance(1, 3)
    ok(sent() == once, "again: picking the same trip again clears, then sets it (sent " .. sent() .. ")")
    ok(qm.NAV.G.st == drawn and qm.NAV.owner == owner, "again: that does not rebuild the trip or change its owner")
    log = {}
    qm.TwinmapBridge.pushRoute()
    fire("QUEST_LOG_UPDATE")
    advance(2, 5)
    ok(sent() == "", "leak: an automatic update after that sends nothing (sent " .. sent() .. ")")
    SlashCmdList.QUESTMEISTER("picker on")
    reset()

    local has = TwinmapAPI.v1.Has
    TwinmapAPI.v1.Has = function(n) return n ~= "route" end
    qm.GuideMe.toggle(642, "The Princess Trapped")
    Questmeister.RouteTo(PTS)
    guideOn()
    advance(1, 3)
    ok(sent() == "", "leak: nothing is sent while the route API is not ready (sent " .. sent() .. ")")
    TwinmapAPI.v1.Has = has
    qm.TwinmapBridge.pushRoute()
    ok(log[1] and log[1]:sub(1, 4) == "set:" and #log == 1, "leak: the next automatic send is not a deliberate restart (sent " .. sent() .. ")")
    reset()

    local fighting = true
    InCombatLockdown = function() return fighting end
    Questmeister.RouteTo(PTS)
    advance(1, 3)
    ok(sent() == "", "combat: a route started in combat waits (sent " .. sent() .. ")")
    fighting = false
    fire("PLAYER_REGEN_ENABLED")
    advance(1, 3)
    ok(sent() == ABC, "combat: after combat that route is sent deliberately (sent " .. sent() .. ")")
    log = {}
    fighting = true
    qm.TwinmapBridge.pushRoute()
    fighting = false
    fire("PLAYER_REGEN_ENABLED")
    advance(1, 3)
    ok(sent() == "", "combat: a later automatic send after combat is not deliberate (sent " .. sent() .. ")")
end

-- The session's live state is never saved.
do
    local db = QUESTMEISTER_DB
    local rec = db.twinmapByChar["Knore-"].twinmapRoute
    ok(type(rec) == "table" and rec.fresh == nil and rec.next == 1 and type(rec.sig) == "string", "fresh: only the stop list and step are saved")
    local sig = rec.sig
    login(db)
    local B = qm.TwinmapBridge
    local realKey = B.charKey
    B.charKey = function() return nil end
    B.pushRoute()
    B.charKey = realKey
    -- A record from before the reload, with a flag an earlier build could leave.
    QUESTMEISTER_DB.twinmapByChar["Knore-"].twinmapRoute = { sig = sig, next = 1, fresh = true }
    autoRoute(PTS)
    local NAV = qm.NAV
    NAV.G.arrive()
    advance(1, 1)
    ok(NAV.owner == "auto" and NAV.G.st and NAV.G.st.idx == 2 and sent() == "", "fresh: no step is sent for a route from before the reload (sent " .. sent() .. ")")
    advance(3, 8)
    reset()

    B.charKey = function() return nil end
    Questmeister.RouteTo(PTS)
    advance(1, 3)
    log = {}
    B.pushRoute()
    ok(sent() == "", "fresh: without a character key the same route is not sent twice (sent " .. sent() .. ")")
    qm.NAV.G.Stop(false)
    B.charKey = realKey
    reset()
end

-- The per-character slot still takes over account-wide choices.
do
    local all = QUESTMEISTER_DB.twinmapByChar
    QUESTMEISTER_DB.twinmapByChar = nil
    QUESTMEISTER_DB.twinmapLane, QUESTMEISTER_DB.twinmapScope, QUESTMEISTER_DB.twinmapNearby = "quest", "global", true
    Questmeister.RouteTo(PTS)
    advance(1, 3)
    local slot = QUESTMEISTER_DB.twinmapByChar and QUESTMEISTER_DB.twinmapByChar["Knore-"]
    ok(slot and type(slot.twinmapRoute) == "table", "slot: the sent route is saved in the character's slot")
    ok(slot and slot.lane == "quest" and slot.scope == "global" and slot.nearby == true, "slot: account-wide Twinmap choices move into that slot")
    QUESTMEISTER_DB.twinmapByChar = all
    QUESTMEISTER_DB.twinmapLane, QUESTMEISTER_DB.twinmapScope, QUESTMEISTER_DB.twinmapNearby = nil, nil, nil
    reset()
end

-- Nearby turn-ins and Route best set.
do
    local objectives, complete = C_QuestLog.GetQuestObjectives, C_QuestLog.IsComplete
    C_QuestLog.GetQuestObjectives = function() return { { text = "Diseased Timber Wolf slain: 8/8", type = "monster", finished = true, numFulfilled = 8, numRequired = 8 } } end
    C_QuestLog.IsComplete = function() return true end
    local TURN = "clear ;; set:Wolves Across the Border (turn-in)@1"
    fresh(twin(true))
    qm.NAV.RouteBestSet()
    advance(1, 3)
    ok(sent() == TURN, "best set: Route best set clears, then sets the trip (sent " .. sent() .. ")")
    local drawn = qm.NAV.G.st
    log = {}
    qm.NAV.RouteBestSet()
    advance(1, 3)
    ok(sent() == TURN and qm.NAV.G.st == drawn and qm.NAV.owner == "auto", "best set: the same best set again is sent deliberately (sent " .. sent() .. ")")
    reset()

    qm.TwinmapBridge.act("nearby-turnins", true)
    advance(1, 3)
    ok(sent() == TURN, "nearby: turning Nearby turn-ins on is a deliberate start (sent " .. sent() .. ")")
    log = {}
    qm.TwinmapBridge.routeNearestTurnIn()
    advance(1, 3)
    ok(sent() == TURN, "nearby: picking that turn-in again is a deliberate start (sent " .. sent() .. ")")
    local db = QUESTMEISTER_DB
    log = {}
    login(db)
    advance(3, 8)
    ok(qm.NAV.owner == "auto" and qm.NAV.G.st ~= nil, "nearby: Nearby turn-ins routes again after reload without Twinmap asking for the panel")
    ok(sent() == "", "nearby: coming back after reload does not send the same route again (sent " .. sent() .. ")")

    db = QUESTMEISTER_DB
    log = {}
    login(db)
    local read = qm.readLiveQuestLog
    local logReady = false
    qm.readLiveQuestLog = function(...)
        if not logReady then return {}, false end
        return read(...)
    end
    advance(3, 2)
    ok(not qm.TwinmapBridge.nearbySession and not sent():find("clear"), "nearby: waits while the quest log is not ready (sent " .. sent() .. ")")
    logReady = true
    qm.readLiveQuestLog = read
    log = {}
    advance(3, 3)
    ok(qm.TwinmapBridge.nearbySession and qm.NAV.owner == "auto" and sent() == "", "nearby: a later retry brings Nearby turn-ins back without sending again (sent " .. sent() .. ")")

    db = QUESTMEISTER_DB
    log = {}
    login(db)
    read = qm.readLiveQuestLog
    qm.readLiveQuestLog = function()
        return {}, false
    end
    advance(3, 3)
    ok(not sent():find("clear"), "nearby: keeps the route during the first retries (sent " .. sent() .. ")")
    advance(3, 15)
    ok(sent() == "clear", "nearby: clears the leftover when Nearby turn-ins never comes back (sent " .. sent() .. ")")
    ok(not QUESTMEISTER_DB.twinmapByChar["Knore-"].twinmapRoute, "nearby: the leftover is forgotten")
    qm.readLiveQuestLog = read

    -- Twinmap without the route API: Nearby turn-ins still waits for the panel.
    TwinmapAPI = twin(false)
    log = {}
    login(db)
    advance(3, 8)
    ok(not qm.TwinmapBridge.nearbySession and qm.NAV.G.st == nil and sent() == "", "no route API: Nearby turn-ins is not resumed by the startup check")
    qm.TwinmapBridge.buildPanel()
    advance(3, 3)
    ok(qm.TwinmapBridge.nearbySession and qm.NAV.owner == "auto" and sent() == "", "no route API: Nearby turn-ins resumes when the panel is built")

    TwinmapAPI = twin(true)
    login(db)
    advance(3, 3)
    db = QUESTMEISTER_DB
    C_QuestLog.GetQuestObjectives, C_QuestLog.IsComplete = objectives, complete
    log = {}
    login(db)
    advance(3, 8)
    ok(qm.NAV.G.st == nil and sent() == "clear", "nearby: with no turn-in left after reload the leftover is cleared (sent " .. sent() .. ")")
end


-- /qm trip reroute is a deliberate start; the automatic reroute after a player route is not.
do
    fresh(twin(true))
    SlashCmdList.QUESTMEISTER("picker off")
    qm.NAV.OnRowClick(ROW, "LeftButton")
    advance(1, 3)
    log = {}
    SlashCmdList.QUESTMEISTER("trip reroute")
    advance(1, 3)
    ok(sent() == "clear ;; set:Wolves Across the Border (objective 1)@1", "reroute: /qm trip reroute clears, then sets the same trip (sent " .. sent() .. ")")
    log = {}
    qm.TwinmapBridge.pushRoute()
    fire("QUEST_LOG_UPDATE")
    advance(2, 5)
    ok(sent() == "", "reroute: an automatic update after it sends nothing (sent " .. sent() .. ")")

    Questmeister.RouteTo(PTS)
    advance(1, 3)
    log = {}
    qm.NAV.G.Stop(false)
    advance(1, 3)
    ok(qm.NAV.owner == "auto" and sent() == "set:Wolves Across the Border (objective 1)@1", "reroute: the trip coming back after a player route ends is not deliberate (sent " .. sent() .. ")")
    reset()


    SlashCmdList.QUESTMEISTER("picker off")
    qm.NAV.OnRowClick(ROW, "LeftButton")
    advance(1, 3)
    local fighting = true
    InCombatLockdown = function() return fighting end
    log = {}
    SlashCmdList.QUESTMEISTER("trip reroute")
    advance(1, 3)
    ok(sent() == "", "reroute: in combat the reroute waits (sent " .. sent() .. ")")
    fighting = false
    fire("PLAYER_REGEN_ENABLED")
    advance(1, 3)
    ok(sent() == "clear ;; set:Wolves Across the Border (objective 1)@1", "reroute: after combat it is sent deliberately (sent " .. sent() .. ")")
    InCombatLockdown = function() return false end
    SlashCmdList.QUESTMEISTER("picker on")
    reset()

    fresh(twin(true))
    Questmeister.RouteTo(PTS)
    advance(1, 3)
    log = {}
    SlashCmdList.QUESTMEISTER("trip reroute")
    advance(1, 3)
    ok(qm.NAV.owner == "player" and sent() == "", "reroute: with no trip, the player route is not resent deliberately (sent " .. sent() .. ")")
end

-- A crash can lose the saved record while Twinmap still holds the route.
do
    fresh(twin(true))
    Questmeister.RouteTo(PTS)
    advance(1, 3)
    local db = QUESTMEISTER_DB
    db.twinmapByChar["Knore-"].twinmapRoute = nil
    log = {}
    login(db)
    advance(3, 8)
    ok(sent() == "clear", "lost record: login clears a leftover Questmeister route with no saved record (sent " .. sent() .. ")")
    log = {}
    fire("PLAYER_ENTERING_WORLD", false, false)
    advance(3, 8)
    ok(sent() == "", "lost record: a later loading screen does not clear again (sent " .. sent() .. ")")

    fresh(twin(true), true)
    guideOn()
    db = QUESTMEISTER_DB
    if db.twinmapByChar["Knore-"] then db.twinmapByChar["Knore-"].twinmapRoute = nil end
    log = {}
    login(db)
    advance(3, 8)
    ok(qm.GuideMe.guiding and qm.NAV.owner == "guide" and not sent():find("clear"), "lost record: Guide me's restored route is not cleared at login (sent " .. sent() .. ")")
end

fresh(twin(false))
guideOn()
Questmeister.RouteTo(PTS)
advance(3, 6)
ok(sent() == "", "no route API: nothing is sent (sent " .. sent() .. ")")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
