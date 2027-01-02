-- Crystal in the Mountains (635) starts from the Pendant of Myzrael (4614).
-- Usage: lua5.1 tools/test_crystal_item_start.lua <repo>
dofile((arg[1] or ".") .. "/tools/qm_harness.lua")
local out = io.stdout
local passed, failed = 0, 0
local function check(cond, name, detail)
    if cond then
        passed = passed + 1
        out:write("PASS ", name, "\n")
    else
        failed = failed + 1
        out:write("FAIL ", name, detail and ("\n  " .. tostring(detail)) or "", "\n")
    end
end

local basePatch = patch
function patch(o)
    basePatch(o)
    for _, m in ipairs({ "SetStatusBarTexture", "SetStatusBarColor", "SetOrientation", "StartMoving", "StopMovingOrSizing",
        "Enable", "Disable", "SetEnabled", "SetClipsChildren", "LockHighlight", "UnlockHighlight", "SetSpacing",
        "SetVerticalScroll", "SetFont", "SetMaxLines", "SetMinMaxValues", "SetValue" }) do
        if o[m] == nil then o[m] = dummy end
    end
    return o
end

GetRealmName = function() return "" end
UnitLevel = function() return 35 end
REGION[1443] = { 1, -2545.83, -262.50, 452.08, 4233.33 }
pos.map = 1443; pos.mx = 0.64; pos.my = 0.36; pos.inst = 1
zoneName = "Desolace"

local held = false
GetItemCount = function(id) return (held and id == 4614) and 1 or 0 end
local mode = "pick"
C_QuestLog.GetNumQuestLogEntries = function() return mode == "pick" and 0 or 2 end
C_QuestLog.GetInfo = function(i)
    if mode == "pick" then return nil end
    if i == 1 then return { isHeader = true, title = "Arathi Highlands" } end
    if i == 2 then
        return { questID = 635, title = "Crystal in the Mountains", level = 35, isHeader = false, isComplete = mode == "turn" }
    end
end
C_QuestLog.GetQuestObjectives = function()
    return { { text = "Find the crystal from your vision.", type = "event",
        finished = mode == "turn", numFulfilled = mode == "turn" and 1 or 0, numRequired = 1 } }
end
C_QuestLog.IsComplete = function() return mode == "turn" end

local routes, cleared = {}, 0
local function surf()
    return { SetAvailable = function() end, IsShown = function() return true end, Update = function() return true end,
        Set = function() return true end, Changed = function() end }
end
TwinmapAPI = { v1 = { version = 3, Has = function() return true end, IsConnected = function() return true end, On = function() end,
    Register = function() return {
        Panel = surf, Guide = surf, Marks = surf, Feed = surf,
        Route = function(_, def)
            if def then routes[#routes + 1] = def else cleared = cleared + 1 end
            return true
        end,
        ClearRoute = function() cleared = cleared + 1 end,
        RouteNext = function() return true end, AdvanceRoute = function() return true end,
    } end } }

local function near(a, b)
    a = tonumber(a)
    return a ~= nil and math.abs(a - b) < 0.0001
end
local function oldSpot(v, seen)
    if type(v) == "string" then
        return v:find("1443:70.2:47", 1, true) ~= nil
    end
    if type(v) ~= "table" then return false end
    seen = seen or {}
    if seen[v] then return false end
    seen[v] = true
    local map = v.map or v.uiMapId
    if map == 1443 and ((near(v.x, 0.702) and near(v.y, 0.47)) or (near(v.x, 70.2) and near(v.y, 47))) then
        return true
    end
    for _, x in pairs(v) do
        if oldSpot(x, seen) then return true end
    end
    return false
end
local function atTurnIn(p)
    return type(p) == "table" and (p.map or p.uiMapId) == 1417 and near(p.x, 0.625) and near(p.y, 0.338)
end

local function start(newMode, hasPendant, withOther)
    mode, held = newMode, hasPendant
    routes, cleared = {}, 0
    local picks = { [635] = { title = "Crystal in the Mountains", qid = 635 } }
    local order = { 635 }
    if withOther then
        picks[5821] = { title = "Bodyguard for Hire", qid = 5821 }
        order[2] = 5821
    end
    login({ twinmapByChar = { ["Knore-"] = {
        guidePicks = picks, guideOrder = order, lane = "pick", scope = "global", nearby = false, guideMe = true,
        twinmapRoute = { sig = "1443:0.7020:0.4700:Crystal in the Mountains", next = 1 },
    } } })
    advance(3, 8)
    local ZF = qm.ZF
    Questmeister.ZoneFeed()
    for _ = 1, 200 do
        if ZF.zoneFeedCache.catalog then break end
        ZF.zoneFeedBuildStep()
        advance(0.1, 1)
    end
end

local function listed()
    local ZF = qm.ZF
    ZF.zoneFeedCache.signature = nil
    local res = Questmeister.ZoneFeed()
    for _, rec in ipairs(res.current or {}) do
        if rec.questID == 635 then return rec, "current" end
    end
    for _, z in ipairs(res.others or {}) do
        for _, rec in ipairs(z.rows or {}) do
            if rec.questID == 635 then return rec, "other" end
        end
    end
    return nil
end

local function targets()
    local t = {}
    for _, e in ipairs(qm.LS.collect()) do
        t[#t + 1] = { qid = e.qid, dest = e.dest }
    end
    return t
end

start("pick", false)
local f = qm.Data.Own.Facts(635)
check(qm.Data.ItemStarts[635] == 4614 and f and f.itemStarted and f.sourceItemId == 4614,
    "Crystal in the Mountains starts from the Pendant of Myzrael")
check(f and f.giver == nil, "Crystal in the Mountains has no single drop spot")
check(f and atTurnIn(f.turnIn), "turn-in remains at 62.5, 33.8 in Arathi Highlands")
local QMRules = qm.Logic.Rules
check(QMRules.Check(f, { level = 35, completed = {}, inLog = {}, hidden = {}, bags = {} }, QMRules.defaults) == false,
    "route candidates exclude the quest without the pendant")
check(QMRules.Check(f, { level = 35, completed = {}, inLog = {}, hidden = {}, bags = { [4614] = 1 } }, QMRules.defaults),
    "route candidates allow the quest with the pendant")

for _, hasPendant in ipairs({ false, true }) do
    if hasPendant then start("pick", true) end
    local label = hasPendant and "with pendant" or "without pendant"
    local GM, B = qm.GuideMe, qm.TwinmapBridge
    local rec, where = listed()
    if hasPendant then
        check(rec ~= nil and where == "current" and rec.giver == nil, "Pick Up lists the quest in the current zone with the pendant, without a location")
    else
        check(rec == nil, "Pick Up hides the quest without the pendant")
    end
    check(GM.stopFor(635) == nil and #GM.orderedStops() == 0, "saved pick creates no pickup stop " .. label)
    check(#routes == 0 and (qm.NAV.G.st == nil), "saved pick sends no route " .. label)
    local saved = QUESTMEISTER_DB.twinmapByChar["Knore-"]
    check(saved.twinmapRoute == nil, "previously sent Twinmap route is cleared " .. label)

    local ok, err = xpcall(function()
        GM.applyTrip(true)
        B.flushRoute()
        B.lane = "pick"
        local panel = B.buildPanel()
        local nextStep = B.nextStep()
        check(not nextStep or nextStep.qid ~= 635, "saved pick does not become Twinmap Next step " .. label)
        check(not oldSpot(panel) and not oldSpot(B.buildGuide()) and not oldSpot(routes), "Twinmap has no old pickup location " .. label)
        check(not oldSpot(targets()), "compass has no old pickup location " .. label)
        local T = qm.NAV.TL
        T.ensure()
        T.tab = "zones"
        T.paintPick({ { key = "1443", zone = "Desolace", current = true, recs = rec and { rec } or {}, rows = {}, logCount = 0 } }, nil, {}, true)
        T.tab = "global"
        T.paintPick({}, nil, {}, true)
        if rec then
            check(qm.ZF.routeZoneFeedRow(rec) == nil, "clicking the held pendant quest creates no route")
        end
    end, debug.traceback)
    check(ok, "saved pick and pickup lists render without errors " .. label, err)
end

held = false
check(listed() == nil, "removing the pendant hides the quest again")
held = true

start("pick", false, true)
do
    local GM, B = qm.GuideMe, qm.TwinmapBridge
    local stops = GM.orderedStops()
    check(#stops == 1 and stops[1].questID == 5821 and near(stops[1].x, 0.665) and near(stops[1].y, 0.375),
        "another saved pick still routes to its own location")
    local n = B.nextStep()
    check(n and n.qid == 5821, "another saved pick becomes Next step ahead of the stale pendant pickup")
    local stale = QUESTMEISTER_DB.twinmapByChar["Knore-"].twinmapRoute
    check(not stale or not stale.sig:find("1443:0.7020", 1, true), "another pick replaces the previously sent route")

    GM.order = { 635, 5821 }
    local oldStrip = qm.NAV.stripState
    qm.NAV.stripState = oldStrip or {}
    local function tripNote()
        for _, b in ipairs(B.panelLevelBlocks()) do
            for _, item in ipairs(b.items or {}) do
                if item.label == "Trip" then return item.note, true end
            end
        end
    end
    local tn, found = tripNote()
    qm.NAV.stripState = oldStrip
    check(found and tn == "Bodyguard for Hire", "Twinmap trip status skips the stale pendant pickup", tn)
end

for _, state in ipairs({ "active", "turn" }) do
    start(state, false)
    local stop = qm.GuideMe.stopFor(635)
    check(atTurnIn(stop), state .. " quest routes to 62.5, 33.8 in Arathi Highlands")
    local n = qm.TwinmapBridge.nextStep()
    check(n and n.qid == 635 and atTurnIn(n.place), state .. " quest remains Twinmap Next step at Arathi Highlands")
    check(not oldSpot(routes) and not oldSpot(targets()), state .. " quest has no old pickup location")
    check(listed() == nil, state .. " quest is not listed in Pick Up")
end

out:write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
