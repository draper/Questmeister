-- Nav smoke: /qm nav 21 81 in Desolace 1443, Guide me on and off,
-- Twinmap absent, present without the route API, and present with the route API.
-- Also checks that an explicit route survives Guide me rebuilds.
-- Usage: lua5.1 tools/test_nav_smoke.lua <repo>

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
local function hasPath()
    local st = qm.NAV.G.st
    return st ~= nil and ((st.path and #st.path >= 1) or (st.stops and #st.stops >= 1))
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
        ok(isSpot() and hasPath(), label .. ": /qm nav 21 81 routes to the map spot with a path (dest " .. tostring(dest()) .. ")")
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

-- RouteTo and a pin click are explicit too.
fresh(twinmapStub(false))
guideOn()
Questmeister.RouteTo(1443, 0.21, 0.81, "Map spot 21.0, 81.0 (Desolace)")
advance(1, 3)
local d1 = dest()
fire("PLAYER_ENTERING_WORLD", false, false)
advance(1, 5)
ok(d1 ~= nil and dest() == d1 and qm.NAV.explicitNav, "RouteTo: the route survives PLAYER_ENTERING_WORLD while Guide me guides (dest " .. tostring(dest()) .. ")")

fresh(twinmapStub(false))
guideOn()
qm.NAV.PK.RouteToSpot(1443, 0.21, 0.81)
advance(1, 3)
ok(isSpot(), "pin click: routes to the spot (dest " .. tostring(dest()) .. ")")
fire("PLAYER_ENTERING_WORLD", false, false)
advance(1, 5)
fire("QUEST_TURNED_IN", 1)
advance(1, 5)
ok(isSpot(), "pin click: the spot route survives PLAYER_ENTERING_WORLD and a quest turn-in (dest " .. tostring(dest()) .. ")")

-- Starting Guide me again is a player request and takes over.
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 2)
qm.GuideMe.start()
advance(1, 3)
ok(dest() ~= nil and not isSpot(), "Guide me start by the player replaces the explicit route (dest " .. tostring(dest()) .. ")")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
io.write("OK explicit-nav\n")
