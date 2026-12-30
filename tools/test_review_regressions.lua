-- Review regressions for explicit player routes.
-- Usage: lua5.1 tools/test_review_regressions.lua <repo>   (repo holds Questmeister/)

dofile((arg[1] or ".") .. "/tools/qm_harness.lua")

-- Explicit player nav versus Guide me rebuilds.
local NL = string.char(10)
GetRealmName = function() return "" end
UnitLevel = function() return 33 end
REGION[1443] = { 1, -2545.83, -262.50, 452.08, 4233.33 }
pos.map = 1443; pos.mx = 0.34; pos.my = 0.20; pos.inst = 1
zoneName = "Desolace"

local function surf()
    return { SetAvailable = function() end, IsShown = function() return false end, Update = function() return true end, Set = function() return true end, Changed = function() end }
end
local function twinmapStub(withRoute)
    local feats = { panel = true, feed = true, guide = true, marks = true, actions = true, notices = true, pick = true }
    if withRoute then feats.route = true end
    return { v1 = {
        version = 2,
        Has = function(n) return feats[n] == true end,
        IsConnected = function() return true end,
        Register = function() return { Panel = function() return surf() end, Guide = function() return surf() end, Marks = function() return surf() end, Feed = function() return surf() end, Route = function() return surf() end } end,
        On = function() end,
    } }
end

local function dest()
    local st = qm.NAV.G.st
    return st and st.stops and st.stops[#st.stops] and st.stops[#st.stops].title or nil
end
local function isSpot()
    local d = dest()
    return d ~= nil and d:find("Map spot 21.0, 81.0", 1, true) ~= nil
end

-- Saved Guide me picks for this character, as on Ed's machine: Guide me is
-- saved off, and the player turns it on in the session.
local function savedPicks()
    return { twinmapByChar = { ["Knore-"] = {
        guidePicks = { [642] = { title = "The Princess Trapped", qid = 642 } },
        guideOrder = { [1] = 642 },
        lane = "turn", scope = "global", nearby = false, guideMe = false,
    } } }
end

local function fresh(twin)
    TwinmapAPI = twin
    login(savedPicks())
    advance(1, 5)
end

local function guideOn()
    qm.GuideMe.toggle(647, "MacKreel Moonshine")
    local okg, why = qm.GuideMe.start()
    advance(1, 3)
    return okg, why
end

local modes = {
    { "Twinmap absent", nil },
    { "Twinmap without route API", twinmapStub(false) },
    { "Twinmap with route API", twinmapStub(true) },
}

for _, m in ipairs(modes) do
    for _, guide in ipairs({ false, true }) do
        local label = m[1] .. ", Guide me " .. (guide and "on" or "off")
        fresh(m[2])
        if guide then
            local okg, why = guideOn()
            ok(okg and qm.GuideMe.guiding, label .. ": Guide me starts (" .. tostring(why) .. ")")
        end
        SlashCmdList.QUESTMEISTER("nav 21 81")
        advance(1, 3)
        ok(isSpot(), label .. ": /qm nav 21 81 routes to the map spot (dest " .. tostring(dest()) .. ")")
        advance(1, 40)
        ok(isSpot(), label .. ": the spot route survives 40 s (dest " .. tostring(dest()) .. ")")
        fire("QUEST_LOG_UPDATE")
        fire("ZONE_CHANGED_NEW_AREA")
        ok(isSpot(), label .. ": the spot route survives quest log and zone changes (dest " .. tostring(dest()) .. ")")
        fire("PLAYER_ENTERING_WORLD", false, false)
        advance(1, 5)
        ok(isSpot(), label .. ": the spot route survives PLAYER_ENTERING_WORLD (dest " .. tostring(dest()) .. ")")
        fire("PLAYER_ENTERING_WORLD", true, false)
        advance(1, 5)
        ok(isSpot(), label .. ": the spot route survives a reload-style PLAYER_ENTERING_WORLD (dest " .. tostring(dest()) .. ")")
        if guide then
            ok(qm.GuideMe.guiding, label .. ": Guide me stays on while the explicit route runs")
            qm.NAV.G.Finish()
            advance(1, 5)
            ok(dest() ~= nil and not isSpot() and qm.GuideMe.guiding, label .. ": Guide me resumes after arrival (dest " .. tostring(dest()) .. ")")
            SlashCmdList.QUESTMEISTER("nav 21 81")
            advance(1, 3)
            fire("PLAYER_ENTERING_WORLD", false, false)
            advance(1, 5)
            ok(isSpot(), label .. ": a second explicit route also survives PLAYER_ENTERING_WORLD (dest " .. tostring(dest()) .. ")")
            qm.NAV.PK.Clear()
            advance(1, 5)
            ok(dest() ~= nil and not isSpot() and qm.GuideMe.guiding, label .. ": Guide me resumes after the player clears the route (dest " .. tostring(dest()) .. ")")
        end
    end
end


-- Regression checks for the review of the explicit-route change.
local function depth() return qm.NAV.explicitNavDepth or 0 end

-- 1. A route call that errors inside a caller's pcall must not leave the
-- explicit-route depth raised.
fresh(nil)
guideOn()
do
    local G = qm.NAV.G
    local orig = G.Start
    G.Start = function() error("forced route error", 0) end
    local okc = pcall(Questmeister.RouteTo, 1443, 0.5, 0.5, "Broken")
    G.Start = orig
    ok(not okc, "error: the forced route error is raised to the caller")
end
ok(depth() == 0, "error: explicit route depth is back to 0 after a swallowed error (depth " .. tostring(depth()) .. ")")
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
ok(isSpot() and qm.NAV.explicitNav, "error: a later /qm nav is still marked explicit (dest " .. tostring(dest()) .. ", explicit " .. tostring(qm.NAV.explicitNav) .. ")")
fire("PLAYER_ENTERING_WORLD", false, false)
advance(1, 5)
ok(isSpot(), "error: that explicit route survives PLAYER_ENTERING_WORLD (dest " .. tostring(dest()) .. ")")
qm.NAV.PK.Clear()
advance(1, 5)
ok(dest() ~= nil and not isSpot() and qm.GuideMe.guiding, "error: Guide me resumes after the explicit route is cleared (dest " .. tostring(dest()) .. ")")

-- Same for a pin click that errors.
fresh(nil)
guideOn()
do
    local PK = qm.NAV.PK
    local orig = PK.Pick
    PK.Pick = function() error("forced pin error", 0) end
    pcall(PK.RouteToSpot, 1443, 0.5, 0.5)
    PK.Pick = orig
end
ok(depth() == 0, "error: explicit route depth is back to 0 after a pin click error (depth " .. tostring(depth()) .. ")")

-- 2. Twinmap shows the explicit route, including after PLAYER_ENTERING_WORLD.
local sent = {}
local function rsurf()
    return { SetAvailable = function() end, IsShown = function() return false end, Update = function() return true end, Set = function() return true end, Changed = function() end }
end
local twinRoute = { v1 = {
    version = 2,
    Has = function() return true end,
    IsConnected = function() return true end,
    Register = function() return {
        Panel = function() return rsurf() end, Guide = function() return rsurf() end, Marks = function() return rsurf() end, Feed = function() return rsurf() end,
        Route = function(_, spec)
            if spec == nil then
                sent[#sent + 1] = "clear"
            else
                local t = {}
                for _, s in ipairs(spec.stops or {}) do t[#t + 1] = tostring(s.title) end
                sent[#sent + 1] = "set:" .. table.concat(t, "|")
            end
            return true
        end,
        ClearRoute = function() sent[#sent + 1] = "clear" return true end,
    } end,
    On = function() end,
} }
local function lastSent() return sent[#sent] or "nothing" end
local function sentSpot()
    local l = lastSent()
    return l:find("Map spot 21.0, 81.0", 1, true) ~= nil and l:find("MacKreel", 1, true) == nil
end
fresh(twinRoute)
guideOn()
sent = {}
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
ok(sentSpot(), "Twinmap route: starting the explicit route sends the map spot to Twinmap (sent " .. lastSent() .. ")")
sent = {}
fire("PLAYER_ENTERING_WORLD", false, false)
advance(1, 5)
ok(isSpot(), "Twinmap route: the game still guides to the map spot after PLAYER_ENTERING_WORLD (dest " .. tostring(dest()) .. ")")
ok(table.concat(sent, " ;; ") == "", "Twinmap route: PLAYER_ENTERING_WORLD does not send the same map spot again (sent " .. table.concat(sent, " ;; ") .. ")")
sent = {}
qm.NAV.PK.Clear()
advance(1, 5)
ok(lastSent():find("MacKreel", 1, true) ~= nil, "Twinmap route: Guide me trip returns to Twinmap after the explicit route is cleared (sent " .. lastSent() .. ")")

-- 3. A failed second explicit route must not leave the explicit hold on with nothing drawn.
fresh(nil)
guideOn()
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
do
    local G = qm.NAV.G
    local orig = G.Start
    G.Start = function(stops, meta)
        orig(stops, meta)
        G.Stop(true)
        return false, "forced failure"
    end
    qm.NAV.PK.RouteToSpot(1443, 0.3, 0.3)
    G.Start = orig
end
advance(1, 3)
ok(not qm.NAV.explicitNav, "failed second route: explicit hold is released when no route is drawn (explicit " .. tostring(qm.NAV.explicitNav) .. ", dest " .. tostring(dest()) .. ")")
fire("QUEST_LOG_UPDATE")
advance(3, 5)
ok(dest() ~= nil and not isSpot(), "failed second route: Guide me route comes back (dest " .. tostring(dest()) .. ")")

-- 4. A trip the player selects replaces the explicit route and ends the hold.
fresh(nil)
SlashCmdList.QUESTMEISTER("picker off")
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
ok(isSpot() and qm.NAV.explicitNav, "select: explicit route is active before the selection")
qm.NAV.OnRowClick({ questRow = { questID = 33, title = "Wolves Across the Border" } }, "LeftButton")
advance(2, 5)
ok(dest() ~= nil and not isSpot(), "select: the selected quest route replaces the explicit route (dest " .. tostring(dest()) .. ")")
ok(not qm.NAV.explicitNav, "select: explicit hold ends when the selected trip replaces the route (explicit " .. tostring(qm.NAV.explicitNav) .. ")")

-- 5. A route picked in the picker is explicit.
fresh(nil)
guideOn()
qm.NAV.OnRowClick({ questRow = { questID = 33, title = "Wolves Across the Border" } }, "LeftButton")
advance(1, 3)
local picked = dest()
ok(picked ~= nil and qm.NAV.PK.chosen == 1, "picker: the quest click starts a picked route (dest " .. tostring(picked) .. ")")
ok(qm.NAV.explicitNav == true, "picker: the picked route is marked explicit (explicit " .. tostring(qm.NAV.explicitNav) .. ")")
fire("QUEST_TURNED_IN", 642)
advance(1, 5)
fire("PLAYER_ENTERING_WORLD", false, false)
advance(1, 5)
ok(dest() == picked, "picker: the picked route survives a turn-in and PLAYER_ENTERING_WORLD while Guide me guides (dest " .. tostring(dest()) .. ")")

-- 6. Public aliases exist after loading in TOC order.
fresh(nil)
ok(type(Questmeister.RouteTo) == "function", "alias: Questmeister.RouteTo is a function")
ok(type(Questmeister.RouteToQuestGiver) == "function", "alias: Questmeister.RouteToQuestGiver is a function (got " .. type(Questmeister.RouteToQuestGiver) .. ")")
ok(Questmeister.RouteToQuestGiver == Questmeister.RouteTo, "alias: RouteToQuestGiver is the RouteTo function")

-- 7. Guide me off: the merged trip route comes back after the explicit route ends.
fresh(nil)
SlashCmdList.QUESTMEISTER("picker off")
qm.NAV.OnRowClick({ questRow = { questID = 33, title = "Wolves Across the Border" } }, "LeftButton")
advance(2, 5)
local tripDest = dest()
ok(tripDest ~= nil, "trip return: the merged trip routes to the selected quest (dest " .. tostring(tripDest) .. ")")
Questmeister.RouteTo(1443, 0.21, 0.81, "Map spot")
advance(1, 3)
ok(qm.NAV.explicitNav and dest() ~= tripDest, "trip return: RouteTo replaces the trip route (dest " .. tostring(dest()) .. ")")
qm.NAV.G.Finish()
advance(2, 5)
ok(dest() == tripDest, "trip return: the merged trip route comes back after arrival (dest " .. tostring(dest()) .. ", want " .. tostring(tripDest) .. ")")


-- Recording Twinmap route API. Every send is kept as "set:titles@next" or "clear".
local log = {}
local routeOwner = nil
local function surf2()
    return { SetAvailable = function() end, IsShown = function() return false end, Update = function() return true end, Set = function() return true end, Changed = function() end }
end
local twinLog = { v1 = {
    version = 2, Has = function() return true end, IsConnected = function() return true end,
    Register = function() return {
        Panel = function() return surf2() end, Guide = function() return surf2() end, Marks = function() return surf2() end, Feed = function() return surf2() end,
        Route = function(_, spec)
            if spec == nil then
                log[#log + 1] = "clear"
            else
                local t = {}
                for _, st in ipairs(spec.stops or {}) do t[#t + 1] = tostring(st.title) end
                log[#log + 1] = "set:" .. table.concat(t, "|") .. "@" .. tostring(spec.next)
            end
            return true
        end,
        ClearRoute = function() log[#log + 1] = "clear" return true end,
    } end,
    On = function() end,
} }
local function sentAll() return table.concat(log, " ;; ") end
local SPOT = "set:Map spot 21.0, 81.0 (Elwynn Forest)@1"

local printed = {}
print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[i] = tostring(select(i, ...)) end
    printed[#printed + 1] = table.concat(t, " ")
end
local function countLines(sub)
    local n = 0
    for _, l in ipairs(printed) do
        if l:find(sub, 1, true) then n = n + 1 end
    end
    return n
end

-- New 1. An automatic quest step keeps the owner the route already had.
fresh(twinLog)
guideOn()
ok(qm.NAV.owner == "guide", "auto step: Guide me owns its route (owner " .. tostring(qm.NAV.owner) .. ")")
qm.NAV.PK.autoStep(33)
advance(1, 3)
ok(qm.NAV.owner == "guide", "auto step: an automatic quest step does not take player ownership (owner " .. tostring(qm.NAV.owner) .. ")")
fire("QUEST_LOG_UPDATE")
advance(2, 5)
fire("PLAYER_ENTERING_WORLD", false, false)
advance(1, 5)
ok(qm.NAV.owner == "guide" and qm.GuideMe.guiding, "auto step: Guide me still owns the route after quest log and PLAYER_ENTERING_WORLD (owner " .. tostring(qm.NAV.owner) .. ")")

fresh(twinLog)
guideOn()
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
qm.NAV.PK.autoStep(33)
advance(1, 3)
ok(qm.NAV.owner == "player", "auto step: the next step of a player route stays a player route (owner " .. tostring(qm.NAV.owner) .. ")")

-- New 2. Select over a player route updates Twinmap.
fresh(twinLog)
SlashCmdList.QUESTMEISTER("picker off")
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
log = {}
qm.NAV.OnRowClick({ questRow = { questID = 33, title = "Wolves Across the Border" } }, "LeftButton")
advance(2, 5)
ok(qm.NAV.owner == "auto", "select update: the selected trip owns the route (owner " .. tostring(qm.NAV.owner) .. ")")
ok(sentAll() == "clear ;; set:Wolves Across the Border (objective 1)@1", "select update: Guide me off, Twinmap is sent exactly the selected trip route, cleared first (sent " .. sentAll() .. ")")

-- New 3. Guide me emptying its picks does not clear Twinmap while the player route is live.
fresh(twinLog)
guideOn()
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
log = {}
qm.GuideMe.advance(642)
qm.GuideMe.advance(647)
advance(1, 3)
ok(isSpot(), "last pick: the game still guides to the map spot (dest " .. tostring(dest()) .. ")")
ok(sentAll() == "", "last pick: the player route was already sent, so Twinmap is sent nothing new (sent " .. sentAll() .. ")")

fresh(twinLog)
guideOn()
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
log = {}
fire("QUEST_TURNED_IN", 642)
fire("QUEST_TURNED_IN", 647)
advance(1, 5)
ok(isSpot(), "turn-in roll-off: the game still guides to the map spot (dest " .. tostring(dest()) .. ")")
ok(sentAll() == "", "turn-in roll-off: the player route was already sent, so Twinmap is sent nothing new (sent " .. sentAll() .. ")")

-- New 4. A row click that replaces a player route prints one next-step line.
fresh(twinLog)
guideOn()
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
printed = {}
log = {}
qm.NAV.OnRowClick({ questRow = { questID = 33, title = "Wolves Across the Border" } }, "LeftButton")
advance(1, 3)
ok(countLines("Next step") == 1, "row click: exactly one Next step line (got " .. countLines("Next step") .. ")")
ok(sentAll() == "clear ;; set:Wolves Across the Border (only known turn-in spot)@1", "row click: Twinmap is sent exactly the picked route once, cleared first (sent " .. sentAll() .. ")")

-- New 5. A route the player built in Twinmap is respected for player routes too.
fresh(twinLog)
guideOn()
routeOwner = "Twinmap"
log = {}
printed = {}
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
ok(countLines("Clear your Twinmap route first") == 0, "Twinmap owner: no warning is printed, since Twinmap does not say whose route it is (got " .. countLines("Clear your Twinmap route first") .. ")")
routeOwner = nil
log = {}
fire("PLAYER_ENTERING_WORLD", false, false)
advance(1, 5)
ok(sentAll() == "", "Twinmap owner: PLAYER_ENTERING_WORLD does not send the same player route again (sent " .. sentAll() .. ")")

-- New 6. Twinmap gets the current stop index.
fresh(twinLog)
guideOn()
Questmeister.RouteTo({ { map = 1443, x = 0.21, y = 0.81, title = "A" }, { map = 1443, x = 0.3, y = 0.3, title = "B" } })
advance(1, 3)
local st = qm.NAV.G.st
ok(st ~= nil and #st.stops == 2, "stop index: the player route has two stops")
st.idx = 2
log = {}
qm.NAV.G.refresh()
ok(sentAll() == "set:A|B@2", "stop index: advancing sends the route with next = 2 (sent " .. sentAll() .. ")")
log = {}
fire("PLAYER_ENTERING_WORLD", false, false)
advance(1, 5)
ok(sentAll() == "", "stop index: PLAYER_ENTERING_WORLD does not send the same route again (sent " .. sentAll() .. ")")

-- New 7. A failed Guide me resume clears the dead player route from Twinmap.
fresh(twinLog)
guideOn()
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
local origApply = qm.GuideMe.applyTrip
qm.GuideMe.applyTrip = function() qm.NAV.G.Stop(true); return false, "forced resume failure" end
log = {}
qm.NAV.PK.Clear()
advance(1, 3)
qm.GuideMe.applyTrip = origApply
ok(qm.NAV.owner ~= "player", "failed resume: the player no longer owns the route (owner " .. tostring(qm.NAV.owner) .. ")")
ok(sentAll() == "clear", "failed resume: Twinmap is sent exactly a clear (sent " .. sentAll() .. ")")


-- Review 3 findings.
local log3 = {}
local function surf3()
    return { SetAvailable = function() end, IsShown = function() return false end, Update = function() return true end, Set = function() return true end, Changed = function() end }
end
local twin3 = { v1 = {
    version = 2, Has = function() return true end, IsConnected = function() return true end,
    Register = function() return {
        Panel = function() return surf3() end, Guide = function() return surf3() end, Marks = function() return surf3() end, Feed = function() return surf3() end,
        Route = function(_, spec)
            if spec == nil then log3[#log3 + 1] = "clear" else
                local t = {}
                for _, st in ipairs(spec.stops or {}) do t[#t + 1] = tostring(st.title) end
                log3[#log3 + 1] = "set:" .. table.concat(t, "|") .. "@" .. tostring(spec.next)
            end
            return true
        end,
        ClearRoute = function() log3[#log3 + 1] = "clear" return true end,
    } end,
    On = function() end,
} }
local function sent3() return table.concat(log3, " ;; ") end
local GUIDE3 = "set:The Princess Trapped|MacKreel Moonshine@1"
local SPOT3 = "set:Map spot 21.0, 81.0 (Elwynn Forest)@1"

-- R3-1. A trip recalc while Guide me guides keeps Guide me's route on Twinmap.
fresh(twin3)
guideOn()
log3 = {}
fire("QUEST_LOG_UPDATE")
advance(2, 5)
ok(qm.NAV.owner == "guide", "recalc: Guide me still owns the route after QUEST_LOG_UPDATE (owner " .. tostring(qm.NAV.owner) .. ")")
ok(sent3() == "", "recalc: QUEST_LOG_UPDATE does not send the same Guide me trip again (sent " .. sent3() .. ")")
log3 = {}
qm.NAV.Recalc("select")
advance(1, 3)
ok(qm.NAV.owner == "guide", "recalc: Guide me still owns the route after Recalc select (owner " .. tostring(qm.NAV.owner) .. ")")
ok(sent3() == "", "recalc: Recalc select does not clear or replace the Guide me trip (sent " .. sent3() .. ")")

-- R3-2. Reload with Guide me on sends the Guide me route to Twinmap.
do
    local saved = savedPicks()
    saved.twinmapByChar["Knore-"].guideMe = true
    TwinmapAPI = twin3
    log3 = {}
    login(saved)
    fire("PLAYER_ENTERING_WORLD", true, true)
    advance(2, 5)
    ok(qm.GuideMe.guiding, "reload: Guide me is guiding after reload")
    ok(qm.NAV.owner == "guide", "reload: Guide me owns the route after reload (owner " .. tostring(qm.NAV.owner) .. ")")
    ok(sent3() == "set:The Princess Trapped@1", "reload: the Guide me route sent before the reload is not sent again (sent " .. sent3() .. ")")
end

-- R3-3. Stop list changes and skipped stops keep Twinmap's next on the right stop.
fresh(twin3)
guideOn()
Questmeister.RouteTo({ { map = 1443, x = 0.21, y = 0.81, title = "A" }, { map = 1443, x = 0.3, y = 0.3, title = "B" }, { map = 1443, x = 0.4, y = 0.4, title = "C" } })
advance(1, 3)
local st = qm.NAV.G.st
ok(st ~= nil and qm.NAV.owner == "player", "stop list: player owns the multi-stop route")
st.stops[1].x, st.stops[1].y = nil, nil
st.idx = 2
log3 = {}
qm.NAV.PushTwinmapRoute()
ok(sent3() == "set:B|C@1", "stop list: a skipped earlier stop moves next to the current stop in the sent list (sent " .. sent3() .. ")")
st.stops[1].x, st.stops[1].y = 0.21, 0.81
st.idx = 1
log3 = {}
table.remove(st.stops, 2)
qm.NAV.G.refresh()
ok(sent3() == "set:A|C@1", "stop list: removing a stop without changing the index re-sends the route (sent " .. sent3() .. ")")

-- R3-4. When Guide me stops guiding, its owner does not stay "guide".
fresh(twin3)
guideOn()
qm.GuideMe.advance(642)
qm.GuideMe.advance(647)
advance(1, 3)
ok(not qm.GuideMe.guiding, "guide end: Guide me stopped guiding")
ok(qm.NAV.owner ~= "guide", "guide end: owner is no longer guide (owner " .. tostring(qm.NAV.owner) .. ")")

-- R3-5. Guide me clear leaves a player route drawn.
fresh(twin3)
guideOn()
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
log3 = {}
qm.GuideMe.clear()
advance(1, 3)
ok(isSpot() and qm.NAV.owner == "player", "guide clear: the player route stays drawn (dest " .. tostring(dest()) .. ", owner " .. tostring(qm.NAV.owner) .. ")")
ok(sent3() == "", "guide clear: the player route was already sent, so Twinmap is sent nothing new (sent " .. sent3() .. ")")

-- R3-6. Loading the shared harness does not run its self-test assertions.
ok(type(harnessSelfTest) == "function", "harness: the self-test is a function that is not run on load")

-- Review 4 findings.
local log4 = {}
local next4 = nil
local function surf4()
    return { SetAvailable = function() end, IsShown = function() return false end, Update = function() return true end, Set = function() return true end, Changed = function() end }
end
local twin4 = { v1 = {
    version = 2, Has = function() return true end, IsConnected = function() return true end,
    Register = function() return {
        Panel = function() return surf4() end, Guide = function() return surf4() end, Marks = function() return surf4() end, Feed = function() return surf4() end,
        Route = function(_, spec)
            if spec == nil then log4[#log4 + 1] = "clear" else
                local t = {}
                for _, st in ipairs(spec.stops or {}) do t[#t + 1] = tostring(st.title) end
                next4 = spec.next
                log4[#log4 + 1] = "set:" .. table.concat(t, "|") .. "@" .. tostring(spec.next)
            end
            return true
        end,
        ClearRoute = function() log4[#log4 + 1] = "clear" return true end,
    } end,
    On = function() end,
} }
local function sent4() return table.concat(log4, " ;; ") end
local function selCount()
    local n = 0
    for _ in pairs(qm.NAV.sel or {}) do n = n + 1 end
    return n
end

-- R4-1. More than 30 stops: Twinmap gets a window starting at the current stop.
fresh(twin4)
guideOn()
do
    local pts = {}
    for i = 1, 34 do
        pts[i] = { map = 1443, x = 0.20 + i * 0.01, y = 0.30, title = "S" .. i }
    end
    Questmeister.RouteTo(pts)
end
advance(1, 3)
local st4 = qm.NAV.G.st
ok(st4 ~= nil and #st4.stops >= 34 and qm.NAV.owner == "player", "window: the player route has at least 34 stops (stops " .. tostring(st4 and #st4.stops) .. ")")
st4.idx = 32
log4 = {}
qm.NAV.PushTwinmapRoute()
local firstTitle = sent4():match("^set:([^|@]+)")
ok(firstTitle == "S32" and next4 == 1, "window: past stop 30, Twinmap starts at the current stop with next = 1 (sent " .. sent4() .. ")")
ok(sent4():find("|S34@", 1, true) ~= nil, "window: the window includes the upcoming stops (sent " .. sent4() .. ")")

-- R4-2. Guide me's last pick turns in: game route gone, Twinmap cleared, owner nil.
fresh(twin4)
guideOn()
qm.GuideMe.advance(642)
qm.GuideMe.advance(647)
advance(1, 3)
log4 = {}
fire("QUEST_TURNED_IN", 642)
fire("QUEST_TURNED_IN", 647)
advance(2, 5)
ok(qm.NAV.G.st == nil, "last pick: the game has no route after the last picks turn in")
ok(qm.NAV.owner == nil, "last pick: owner is nil (owner " .. tostring(qm.NAV.owner) .. ")")
ok(log4[#log4] == "clear", "last pick: the last thing sent to Twinmap is a clear (sent " .. sent4() .. ")")

fresh(twin4)
SlashCmdList.QUESTMEISTER("picker off")
qm.NAV.OnRowClick({ questRow = { questID = 33, title = "Wolves Across the Border" } }, "LeftButton")
advance(2, 5)
ok(qm.NAV.owner == "auto" and qm.NAV.G.st ~= nil, "auto finish: the merged trip owns its route (owner " .. tostring(qm.NAV.owner) .. ")")
log4 = {}
qm.NAV.G.Finish()
advance(1, 3)
ok(qm.NAV.G.st == nil and qm.NAV.owner == nil, "auto finish: owner is nil after the trip route finishes (owner " .. tostring(qm.NAV.owner) .. ")")
ok(sent4() == "clear", "auto finish: Twinmap is sent exactly a clear (sent " .. sent4() .. ")")

-- R4-3. Guide me clear during a player route forgets the cleared picks.
fresh(twin4)
guideOn()
Questmeister.RouteTo(1443, 0.21, 0.81, "Map spot")
advance(1, 3)
ok(selCount() == 2, "guide clear: Guide me picks are in the trip before the clear (sel " .. selCount() .. ")")
qm.GuideMe.clear()
advance(1, 3)
ok(selCount() == 0, "guide clear: the cleared picks are removed from the trip (sel " .. selCount() .. ")")
ok(dest() == "Map spot" and qm.NAV.owner == "player", "guide clear: the player route stays drawn (dest " .. tostring(dest()) .. ")")
qm.NAV.G.Finish()
advance(2, 5)
ok(dest() == nil and qm.NAV.owner == nil, "guide clear: ending the player route does not bring the cleared trip back (dest " .. tostring(dest()) .. ", owner " .. tostring(qm.NAV.owner) .. ")")

-- R4-4. Accepting a quest does not replace a player route.
fresh(twin4)
guideOn()
Questmeister.RouteTo(1443, 0.21, 0.81, "Map spot")
advance(1, 3)
qm.NAV.routedSig = nil
log4 = {}
qm.NAV.Recalc("accept")
advance(2, 5)
ok(dest() == "Map spot" and qm.NAV.owner == "player", "accept: the player route stays after an accept recalc (dest " .. tostring(dest()) .. ", owner " .. tostring(qm.NAV.owner) .. ")")
ok(sent4() == "", "accept: Twinmap is sent nothing new (sent " .. sent4() .. ")")

-- Review 5 findings.
-- R5-1. A failed Guide me start gives a still-drawn player route back to the player.
fresh(twinRoute)
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
qm.GuideMe.toggle(647, "MacKreel Moonshine")
do
    local orig = qm.GuideMe.applyTrip
    qm.GuideMe.applyTrip = function() return false, "forced start failure" end
    local started = qm.GuideMe.start()
    qm.GuideMe.applyTrip = orig
    _G.ok(started == false, "failed start: Guide me reports the failure")
end
ok(qm.NAV.owner == "player" and qm.NAV.explicitNav == true, "failed start: the drawn player route is owned by the player again (owner " .. tostring(qm.NAV.owner) .. ")")
ok(isSpot(), "failed start: the player route is still drawn (dest " .. tostring(dest()) .. ")")
qm.NAV.Recalc("log")
advance(1, 3)
sent = {}
qm.NAV.PushTwinmapRoute()
ok(sentSpot() or lastSent() == "nothing", "failed start: Twinmap still shows the player route (sent " .. lastSent() .. ")")
ok(isSpot() and qm.NAV.owner == "player", "failed start: a later trip recalc leaves the player route (dest " .. tostring(dest()) .. ", owner " .. tostring(qm.NAV.owner) .. ")")

fresh(nil)
qm.GuideMe.toggle(647, "MacKreel Moonshine")
do
    local orig = qm.GuideMe.applyTrip
    qm.GuideMe.applyTrip = function() return false, "forced start failure" end
    qm.GuideMe.start()
    qm.GuideMe.applyTrip = orig
end
ok(qm.NAV.owner == nil and qm.NAV.G.st == nil, "failed start: with no route drawn the owner is nil (owner " .. tostring(qm.NAV.owner) .. ")")

-- R5-2. Guide me clear while a player route is up clears the trip display.
fresh(nil)
guideOn()
Questmeister.RouteTo(1443, 0.21, 0.81, "Map spot")
advance(1, 3)
ok(qm.NAV.trip and #qm.NAV.trip.stops == 2, "clear display: the Guide me trip is shown before the clear (stops " .. tostring(qm.NAV.trip and #qm.NAV.trip.stops) .. ")")
qm.GuideMe.clear()
advance(1, 3)
ok(qm.NAV.trip and #qm.NAV.trip.stops == 0, "clear display: the cleared trip is gone from the trip display (stops " .. tostring(qm.NAV.trip and #qm.NAV.trip.stops) .. ")")
ok(dest() == "Map spot" and qm.NAV.owner == "player", "clear display: the player route stays drawn (dest " .. tostring(dest()) .. ")")

-- R5-3. An error inside G.Start keeps its stack trace.
fresh(nil)
do
    local G = qm.NAV.G
    local orig = G.Start
    -- Call the wrapped start with a body that errors, by making the route fail inside.
    local seen
    local handler = function(e) seen = tostring(e) return e end
    local inner = function() error("forced start error", 2) end
    -- Replace nothing: trigger through the wrapper by making a called function error.
    local PK = qm.NAV.PK
    local oh = PK.hookMap
    PK.hookMap = function() error("forced start error", 0) end
    local okc, err = xpcall(function() G.Start({ { map = 1443, x = 0.2, y = 0.8, title = "X" } }, {}) end, handler)
    PK.hookMap = oh
    ok(not okc and seen ~= nil and seen:find("forced start error", 1, true) ~= nil, "start error: the error reaches the caller (" .. tostring(seen) .. ")")
    -- Review 6: the wrapper re-raises the error unchanged; the caller's handler adds the one trace.
end

-- Review 6 findings.
local function selKeys()
    local t = {}
    for k in pairs(qm.NAV.sel or {}) do t[#t + 1] = tostring(k) end
    table.sort(t)
    return table.concat(t, ",")
end

-- R6-1a. Guide me draws its own route, then fails: that route is "auto", not the player's.
fresh(twinRoute)
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
qm.GuideMe.toggle(647, "MacKreel Moonshine")
do
    local PK = qm.NAV.PK
    local oh = PK.hookMap
    PK.hookMap = function() error("forced after draw", 0) end
    local started = qm.GuideMe.start()
    PK.hookMap = oh
    ok(started == false, "replaced route: the real Guide me start fails after drawing")
end
-- Review 7: the failed Guide me route is not left drawn; the restored (empty) trip stops it.
ok(dest() == nil and qm.NAV.G.st == nil, "replaced route: the failed Guide me route is stopped (dest " .. tostring(dest()) .. ")")
ok(qm.NAV.owner == nil, "replaced route: with nothing drawn the owner is nil, not the player (owner " .. tostring(qm.NAV.owner) .. ")")

-- R6-1b. No earlier route, Guide me draws then fails: owner is auto, not nil.
fresh(nil)
qm.GuideMe.toggle(647, "MacKreel Moonshine")
do
    local PK = qm.NAV.PK
    local oh = PK.hookMap
    PK.hookMap = function() error("forced after draw", 0) end
    local started = qm.GuideMe.start()
    PK.hookMap = oh
    ok(started == false, "no earlier route: the real Guide me start fails after drawing")
end
-- Review 7: with no earlier trip, the failed Guide me route is stopped.
ok(qm.NAV.G.st == nil and qm.NAV.owner == nil, "no earlier route: the failed Guide me route is stopped and the owner is nil (owner " .. tostring(qm.NAV.owner) .. ")")

-- R6-2. The route is refused: the earlier player route keeps its owner, and the
-- Guide me picks do not stay in the trip selection.
fresh(twinRoute)
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
qm.GuideMe.toggle(647, "MacKreel Moonshine")
do
    local G = qm.NAV.G
    local orig = G.Start
    G.Start = function() return false, "refused by test" end
    local started, why = qm.GuideMe.start()
    G.Start = orig
    ok(started == false, "refused start: the real Guide me start is refused (" .. tostring(why) .. ")")
end
ok(isSpot() and qm.NAV.owner == "player", "refused start: the player route stays drawn and owned by the player (dest " .. tostring(dest()) .. ", owner " .. tostring(qm.NAV.owner) .. ")")
ok(selKeys() == "", "refused start: the failed Guide me picks are not left in the trip selection (sel " .. selKeys() .. ")")
ok(qm.NAV.guideMe == nil, "refused start: Guide me is not left marked on the trip (guideMe " .. tostring(qm.NAV.guideMe) .. ")")
ok(qm.NAV.trip and #qm.NAV.trip.stops == 0, "refused start: the trip display does not show the failed picks (stops " .. tostring(qm.NAV.trip and #qm.NAV.trip.stops) .. ")")

-- R6-3. An error from G.Start reaches the caller as the same value, with no added trace.
fresh(nil)
do
    local G = qm.NAV.G
    local marker = { msg = "table error" }
    local PK = qm.NAV.PK
    local oh = PK.hookMap
    PK.hookMap = function() error(marker, 0) end
    local seen
    local okc = xpcall(function() G.Start({ { map = 1443, x = 0.2, y = 0.8, title = "X" } }, {}) end, function(e) seen = e return e end)
    PK.hookMap = oh
    ok(not okc and seen == marker, "start error: a non-string error reaches the caller unchanged (type " .. type(seen) .. ")")
    ok(qm.NAV.routeReplacing == nil or qm.NAV.routeReplacing == false, "start error: the replacement flag is restored after the error (flag " .. tostring(qm.NAV.routeReplacing) .. ")")
    PK.hookMap = function() error("forced start error", 0) end
    local text
    xpcall(function() G.Start({ { map = 1443, x = 0.2, y = 0.8, title = "X" } }, {}) end, function(e) text = tostring(e) return e end)
    PK.hookMap = oh
    local _, count = tostring(text):gsub("stack traceback", "")
    ok(text ~= nil and text:find("forced start error", 1, true) ~= nil and count == 0, "start error: the wrapper adds no stack trace of its own (traces " .. tostring(count) .. ")")
end

-- R6-2b. Player row selections survive a refused Guide me start, and ending the
-- player route afterwards does not route the failed Guide me picks.
fresh(nil)
guideOn()
advance(1, 3)
do
    SlashCmdList.QUESTMEISTER("nav 21 81")
    advance(1, 3)
    qm.NAV.sel = { [1443] = { seq = 1, title = "Player row" } }
    local before = selKeys()
    local G = qm.NAV.G
    local orig = G.Start
    G.Start = function() return false, "refused by test" end
    local started = qm.GuideMe.start()
    G.Start = orig
    ok(started == false and isSpot() and qm.NAV.owner == "player", "row picks: the refused start leaves the player route (dest " .. tostring(dest()) .. ", owner " .. tostring(qm.NAV.owner) .. ")")
    ok(before ~= "" and selKeys() == before, "row picks: the player's row selections are kept (before " .. before .. ", after " .. selKeys() .. ")")
end

-- Review 7 findings.
local function selSeqs()
    local t = {}
    for k, e in pairs(qm.NAV.sel or {}) do t[#t + 1] = tostring(k) .. ":" .. tostring(e.seq) end
    table.sort(t)
    return table.concat(t, ",")
end

-- R7-1. A refused start puts the pick counter back with the player's rows.
fresh(nil)
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
qm.NAV.sel = { [1443] = { seq = 5, title = "Player row" } }
qm.NAV.seq = 5
qm.GuideMe.toggle(647, "MacKreel Moonshine")
do
    local G = qm.NAV.G
    local orig = G.Start
    G.Start = function() return false, "refused by test" end
    local started = qm.GuideMe.start()
    G.Start = orig
    ok(started == false, "seq: the real Guide me start is refused")
end
ok(selSeqs() == "1443:5" and qm.NAV.seq == 5, "seq: the pick counter is restored with the player's rows (sel " .. selSeqs() .. ", seq " .. tostring(qm.NAV.seq) .. ")")

-- R7-2. Restarting Guide me while it guides, then a refusal, never leaves owner "guide" with Guide me off.
fresh(nil)
guideOn()
advance(1, 3)
ok(qm.GuideMe.guiding and qm.NAV.owner == "guide", "restart: Guide me is guiding its route (owner " .. tostring(qm.NAV.owner) .. ")")
do
    local G = qm.NAV.G
    local orig = G.Start
    G.Start = function() return false, "refused by test" end
    local started = qm.GuideMe.start()
    G.Start = orig
    ok(started == false, "restart: the real restart is refused")
end
-- Review 8: an intact restart failure rolls back, so Guide me stays on with its route.
ok(qm.GuideMe.guiding == true and qm.NAV.owner == "guide", "restart: Guide me stays on with its intact route (owner " .. tostring(qm.NAV.owner) .. ", guiding " .. tostring(qm.GuideMe.guiding) .. ")")

-- R7-3. The player's trip route is drawn again after Guide me draws its own route and fails.
fresh(nil)
qm.NAV.sel = { [647] = { seq = 1, title = "MacKreel Moonshine" } }
qm.NAV.seq = 1
qm.NAV.Recalc("select")
advance(1, 3)
ok(qm.NAV.owner == "auto" and dest() == "MacKreel Moonshine (giver)", "trip route: the player's trip route is drawn (dest " .. tostring(dest()) .. ", owner " .. tostring(qm.NAV.owner) .. ")")
qm.GuideMe.toggle(33, "Wolves Across the Border")
do
    local PK = qm.NAV.PK
    local oh = PK.hookMap
    PK.hookMap = function()
        if qm.NAV.G.st and dest() ~= "MacKreel Moonshine (giver)" then
            error("forced after draw", 0)
        end
    end
    local started = qm.GuideMe.start()
    PK.hookMap = oh
    ok(started == false, "trip route: the real Guide me start fails after drawing its route")
end
advance(1, 3)
ok(dest() == "MacKreel Moonshine (giver)" and qm.NAV.owner == "auto", "trip route: the player's trip route is drawn again (dest " .. tostring(dest()) .. ", owner " .. tostring(qm.NAV.owner) .. ")")
ok(selSeqs() == "647:1", "trip route: the player's rows are restored (sel " .. selSeqs() .. ")")

-- Review 8 findings.
local function guideSel()
    local n = 0
    for _, e in pairs(qm.NAV.sel or {}) do
        if e.guideMe then n = n + 1 end
    end
    return n
end

-- R8-1a. A refused restart while Guide me guides and its route is intact leaves Guide me on.
fresh(nil)
guideOn()
advance(1, 3)
do
    local G = qm.NAV.G
    local orig = G.Start
    G.Start = function() return false, "refused by test" end
    local started = qm.GuideMe.start()
    G.Start = orig
    ok(started == false, "restart intact: the real restart is refused")
end
ok(qm.GuideMe.guiding == true and qm.NAV.owner == "guide" and qm.NAV.guideMe == true, "restart intact: Guide me stays on with its route (guiding " .. tostring(qm.GuideMe.guiding) .. ", owner " .. tostring(qm.NAV.owner) .. ", guideMe " .. tostring(qm.NAV.guideMe) .. ")")
ok(guideSel() > 0 and dest() == "MacKreel Moonshine", "restart intact: Guide me's picks and route stay (guide picks " .. guideSel() .. ", dest " .. tostring(dest()) .. ")")

-- R8-1b. A restart that fails after changing the route stops Guide me cleanly.
fresh(nil)
guideOn()
advance(1, 3)
do
    -- A pick added while Guide me guides is applied by the toggle itself; set up
    -- a different pick list without applying it, so the restart draws a new route.
    qm.GuideMe.picks[33] = { qid = 33, title = "Wolves Across the Border" }
    qm.GuideMe.order[#qm.GuideMe.order + 1] = 33
    local PK = qm.NAV.PK
    local oh = PK.hookMap
    local before = qm.NAV.RouteShape()
    PK.hookMap = function()
        if qm.NAV.G.st and qm.NAV.RouteShape() ~= before then
            error("forced after draw", 0)
        end
    end
    local started = qm.GuideMe.start()
    PK.hookMap = oh
    ok(started == false, "restart changed: the real restart fails after drawing a different route")
end
ok(qm.GuideMe.guiding == false and guideSel() == 0 and qm.NAV.guideMe == nil, "restart changed: Guide me is off and its picks are gone (guiding " .. tostring(qm.GuideMe.guiding) .. ", guide picks " .. guideSel() .. ", guideMe " .. tostring(qm.NAV.guideMe) .. ")")
ok(qm.NAV.owner ~= "guide", "restart changed: the owner is not guide (owner " .. tostring(qm.NAV.owner) .. ")")
qm.NAV.Recalc("log")
advance(1, 3)
ok(guideSel() == 0 and qm.NAV.owner ~= "guide", "restart changed: a later recalc does not route Guide me picks (guide picks " .. guideSel() .. ", owner " .. tostring(qm.NAV.owner) .. ", dest " .. tostring(dest()) .. ")")

-- R8-2. Guide me draws its route and fails, then the restored trip is refused: nothing stays drawn.
fresh(nil)
qm.NAV.sel = { [647] = { seq = 1, title = "MacKreel Moonshine" } }
qm.NAV.seq = 1
qm.NAV.Recalc("select")
advance(1, 3)
qm.GuideMe.toggle(33, "Wolves Across the Border")
do
    local G = qm.NAV.G
    local oS = G.Start
    local n = 0
    G.Start = function(...)
        n = n + 1
        if n == 1 then
            return oS(...)
        end
        return false, "refused by test"
    end
    local PK = qm.NAV.PK
    local oh = PK.hookMap
    PK.hookMap = function()
        if n == 1 and qm.NAV.G.st and dest() ~= "MacKreel Moonshine (giver)" then
            error("forced after draw", 0)
        end
    end
    local started = qm.GuideMe.start()
    PK.hookMap = oh
    G.Start = oS
    ok(started == false and n == 2, "refused trip: Guide me fails after drawing, then the trip re-route is refused (starts " .. n .. ")")
end
ok(qm.NAV.G.st == nil and qm.NAV.owner == nil, "refused trip: the failed Guide me route is not left drawn (drawn " .. tostring(qm.NAV.G.st ~= nil) .. ", dest " .. tostring(dest()) .. ", owner " .. tostring(qm.NAV.owner) .. ")")
ok(selSeqs() == "647:1", "refused trip: the trip display shows the player's rows (sel " .. selSeqs() .. ")")

-- Review 9 findings.
local function pickKeys()
    local t = {}
    for k in pairs(qm.GuideMe.picks or {}) do t[#t + 1] = tostring(k) end
    table.sort(t)
    return table.concat(t, ",")
end
local function selKeys9()
    local t = {}
    for k in pairs(qm.NAV.sel or {}) do t[#t + 1] = tostring(k) end
    table.sort(t)
    return table.concat(t, ",")
end

-- R9-1a. One of two picks finished, then a refused restart with the route unchanged.
fresh(nil)
guideOn()
advance(1, 3)
C_QuestLog = C_QuestLog or {}
local savedCompleted = C_QuestLog.IsQuestFlaggedCompleted
C_QuestLog.IsQuestFlaggedCompleted = function(q) return q == 647 end
do
    local G = qm.NAV.G
    local orig = G.Start
    G.Start = function() return false, "refused by test" end
    local started = qm.GuideMe.start()
    G.Start = orig
    ok(started == false, "partial finish: the real restart is refused")
end
ok(pickKeys() == "642" and selKeys9() == "642", "partial finish: the finished pick stays dropped (picks " .. pickKeys() .. ", sel " .. selKeys9() .. ")")
ok(qm.GuideMe.guideDone == 1 and qm.GuideMe.guiding == true and qm.NAV.owner == "guide", "partial finish: guideDone stays counted and Guide me stays on (done " .. tostring(qm.GuideMe.guideDone) .. ", guiding " .. tostring(qm.GuideMe.guiding) .. ", owner " .. tostring(qm.NAV.owner) .. ")")
C_QuestLog.IsQuestFlaggedCompleted = savedCompleted

-- R9-1b. Every pick finished, then the restart fails with "Pick quests first."
fresh(nil)
guideOn()
advance(1, 3)
C_QuestLog.IsQuestFlaggedCompleted = function(q) return q == 642 or q == 647 end
local startedAll, whyAll = qm.GuideMe.start()
ok(startedAll == false and whyAll == "Pick quests first.", "all finished: the restart fails with no picks left (" .. tostring(whyAll) .. ")")
ok(qm.GuideMe.guiding == false and qm.NAV.guideMe == nil and selKeys9() == "" and pickKeys() == "", "all finished: Guide me stops and clears its picks (guiding " .. tostring(qm.GuideMe.guiding) .. ", guideMe " .. tostring(qm.NAV.guideMe) .. ", sel " .. selKeys9() .. ", picks " .. pickKeys() .. ")")
ok(qm.NAV.G.st == nil and qm.NAV.owner == nil, "all finished: the old route is stopped and the owner is nil (drawn " .. tostring(qm.NAV.G.st ~= nil) .. ", owner " .. tostring(qm.NAV.owner) .. ")")
C_QuestLog.IsQuestFlaggedCompleted = savedCompleted

-- Review 10 findings.
local function selKeys10()
    local t = {}
    for k in pairs(qm.NAV.sel or {}) do t[#t + 1] = tostring(k) end
    table.sort(t)
    return table.concat(t, ",")
end

-- R10-1. Guide me on, player route up, every pick finished, restart refused.
fresh(twinRoute)
guideOn()
advance(1, 3)
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
ok(isSpot() and qm.NAV.owner == "player" and qm.GuideMe.guiding, "finished behind player: the player route is up while Guide me waits (dest " .. tostring(dest()) .. ", owner " .. tostring(qm.NAV.owner) .. ")")
C_QuestLog = C_QuestLog or {}
local savedCompleted10 = C_QuestLog.IsQuestFlaggedCompleted
C_QuestLog.IsQuestFlaggedCompleted = function(q) return q == 642 or q == 647 end
sent = {}
local started10, why10 = qm.GuideMe.start()
ok(started10 == false and why10 == "Pick quests first.", "finished behind player: the restart fails with no picks left (" .. tostring(why10) .. ")")
ok(qm.GuideMe.guiding == false and qm.NAV.guideMe == nil and selKeys10() == "", "finished behind player: Guide me stops and clears its picks (guiding " .. tostring(qm.GuideMe.guiding) .. ", guideMe " .. tostring(qm.NAV.guideMe) .. ", sel " .. selKeys10() .. ")")
ok(isSpot() and qm.NAV.owner == "player", "finished behind player: the player's route stays drawn and owned by the player (dest " .. tostring(dest()) .. ", owner " .. tostring(qm.NAV.owner) .. ")")
local cleared = false
for _, s in ipairs(sent) do if s == "clear" then cleared = true end end
ok(not cleared and (lastSent() == "nothing" or sentSpot()), "finished behind player: Twinmap is not cleared (sent " .. table.concat(sent, " ;; ") .. ")")
C_QuestLog.IsQuestFlaggedCompleted = savedCompleted10

-- R10-2. Guide me off, finished picks dropped to zero: the display is refreshed.
fresh(nil)
qm.GuideMe.toggle(647, "MacKreel Moonshine")
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
local painted = 0
local origPaint = qm.GuideMe.paint
qm.GuideMe.paint = function(...) painted = painted + 1 return origPaint(...) end
C_QuestLog.IsQuestFlaggedCompleted = function(q) return q == 642 or q == 647 end
local started11, why11 = qm.GuideMe.start()
qm.GuideMe.paint = origPaint
ok(started11 == false and why11 == "Pick quests first." and qm.GuideMe.count() == 0, "off finished: the start fails with no picks left (" .. tostring(why11) .. ", picks " .. qm.GuideMe.count() .. ")")
ok(painted > 0, "off finished: the picks display is refreshed (paints " .. painted .. ")")
ok(isSpot() and qm.NAV.owner == "player", "off finished: the player's route is untouched (dest " .. tostring(dest()) .. ", owner " .. tostring(qm.NAV.owner) .. ")")
C_QuestLog.IsQuestFlaggedCompleted = savedCompleted10
io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
io.write("OK review-regressions\n")
