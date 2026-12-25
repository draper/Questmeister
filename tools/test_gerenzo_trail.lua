-- Stubbed Lua 5.1 test: the Gerenzo Wrenchwhistle objective stays at 63.9, 39.9 on the
-- Stonetalon map. Until the player reaches the trail start at 66.4, 37.7, the route goes
-- there first and then on to Gerenzo. After the trail start is reached or passed, the
-- route continues to Gerenzo and does not return to 66.4, 37.7.
-- Usage: lua5.1 tools/test_gerenzo_trail.lua <repo>

local REPO = arg[1] or "."
local now = 1000
local frames = {}
local timers = {}
local tickers = {}
local chatLog = {}
local buildStr = "71542"
local pos = { map = 1429, mx = 0.42, my = 0.65, uy = 1300, ux = 1260, uz = 45.2, inst = 0 }
local zoneName, subName = "Elwynn Forest", "Goldshire"
local swim, fly, mount, closed = false, nil, false, false
-- fly is nil: IsFlying is left unset to match a client that does not expose it.

local function dummy()
    return nil
end

local function newObj(objType)
    local o = {
        _scripts = {}, _events = {}, _shown = false, _w = 100, _h = 100,
        _text = "", _checked = false, _name = nil,
    }
    local names = {
        "SetParent", "SetPoint", "ClearAllPoints", "SetFrameStrata", "SetFrameLevel",
        "SetMovable", "SetClampedToScreen", "EnableMouse", "RegisterForDrag", "SetSize",
        "SetWidth", "SetHeight", "SetScale", "SetAlpha", "SetAllPoints", "SetID",
        "SetJustifyH", "SetJustifyV", "SetFontObject", "SetTextColor", "SetVertexColor",
        "SetTexCoord", "SetTexture", "SetColorTexture", "SetSnapToPixelGrid", "SetShown",
        "Raise", "Lower", "SetResizable", "SetMinResize", "SetMaxResize", "SetHitRectInsets",
        "RegisterForClicks", "SetNormalTexture", "SetPushedTexture", "SetHighlightTexture",
        "SetDisabledTexture", "SetNormalFontObject", "SetHighlightFontObject",
        "SetScript", "HookScript", "GetScript", "RegisterEvent", "UnregisterEvent",
        "Show", "Hide", "IsShown", "IsVisible", "GetWidth", "GetHeight", "GetSize",
        "GetText", "SetText", "SetChecked", "GetChecked", "GetStringHeight", "GetStringWidth",
        "GetFrameLevel", "GetEffectiveScale", "GetScale", "GetCenter", "GetName",
        "GetObjectType", "GetNumRegions", "GetRegions", "GetVerticalScroll",
        "GetVerticalScrollRange", "GetMinMaxValues", "GetValue", "GetParent", "GetTexture",
        "GetMapID", "CreateFontString", "CreateTexture", "CreateLine", "GetCanvas",
        "Cancel", "SetFrameStrata", "EnableKeyboard", "SetOwner", "AddLine",
    }
    for _, m in ipairs(names) do
        if o[m] == nil then
            o[m] = dummy
        end
    end
    o.SetScript = function(self, what, fn) self._scripts[what] = fn end
    o.HookScript = function(self, what, fn)
        local key = "hook" .. what
        local prev = self._scripts[key]
        self._scripts[key] = prev and function(...) prev(...); fn(...) end or fn
    end
    o.GetScript = function(self, what) return self._scripts[what] end
    o.RegisterEvent = function(self, e) self._events[e] = true end
    o.UnregisterEvent = function(self, e) self._events[e] = nil end
    o.Show = function(self) self._shown = true end
    o.Hide = function(self) self._shown = false end
    o.IsShown = function(self) return self._shown end
    o.IsVisible = function(self) return self._shown end
    o.SetShown = function(self, v) self._shown = not not v end
    o.GetWidth = function(self) return self._w end
    o.GetHeight = function(self) return self._h end
    o.GetSize = function(self) return self._w, self._h end
    o.SetWidth = function(self, v) self._w = v end
    o.SetHeight = function(self, v) self._h = v end
    o.SetSize = function(self, w, h) self._w, self._h = w, h end
    o.SetText = function(self, t) self._text = t end
    o.GetText = function(self) return self._text end
    o.SetChecked = function(self, v) self._checked = v and true or false end
    o.GetChecked = function(self) return self._checked end
    o.GetStringHeight = function() return 12 end
    o.GetStringWidth = function() return 50 end
    o.GetFrameLevel = function() return 5 end
    o.GetEffectiveScale = function() return 1 end
    o.GetScale = function() return 1 end
    o.GetCenter = function() return 50, 50 end
    o.GetName = function(self) return self._name end
    o.GetObjectType = function() return objType end
    o.GetNumRegions = function() return 0 end
    o.GetRegions = function() return nil end
    o.GetVerticalScroll = function() return 0 end
    o.GetVerticalScrollRange = function() return 0 end
    o.GetMinMaxValues = function() return 0, 1 end
    o.GetValue = function() return 0 end
    o.GetParent = function() return UIParent end
    o.GetTexture = function() return nil end
    o.GetMapID = function() return 1429 end
    o.CreateFontString = function() return newObj("FontString") end
    o.CreateTexture = function() return newObj("Texture") end
    o.CreateLine = function() return newObj("Line") end
    o.GetCanvas = function(self)
        self._canvas = self._canvas or newObj("Frame")
        return self._canvas
    end
    o.Cancel = function() end
    return o
end

function CreateFrame(objType, name, parent)
    local f = newObj(objType)
    f._name = name
    frames[#frames + 1] = f
    if name then
        _G[name] = f
    end
    return f
end

local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f._events[event] and f._scripts.OnEvent then
            f._scripts.OnEvent(f, event, ...)
        end
    end
end

local function runDue()
    local due = timers
    timers = {}
    for _, item in ipairs(due) do
        if not item.cancelled then
            item.fn()
        end
    end
    local keep = {}
    for _, tk in ipairs(tickers) do
        if not tk.cancelled then
            tk.fn()
            keep[#keep + 1] = tk
        end
    end
    tickers = keep
end

function advance(sec, steps)
    steps = steps or 1
    for _ = 1, steps do
        now = now + sec
        runDue()
    end
end

UIParent = newObj("Frame")
Minimap = newObj("Frame")
WorldMapFrame = newObj("Frame")
GameTooltip = newObj("GameTooltip")
ChatFontNormal = {}
UISpecialFrames = {}
SlashCmdList = {}
DEFAULT_CHAT_FRAME = {
    AddMessage = function(_, msg)
        chatLog[#chatLog + 1] = msg
    end,
}

C_Timer = {
    After = function(_, fn)
        timers[#timers + 1] = { fn = fn, cancelled = false }
    end,
    NewTicker = function(_, fn)
        local tk = { fn = fn, cancelled = false }
        tickers[#tickers + 1] = tk
        return {
            Cancel = function()
                tk.cancelled = true
            end,
        }
    end,
}

C_AddOns = {
    GetAddOnMetadata = function(name, field)
        if field == "Version" then
            return (name == "Questmeister") and "0.2.3" or "0.7.0-dev"
        end
    end,
}

C_QuestLog = {
    GetNumQuestLogEntries = function() return 2 end,
    GetInfo = function(i)
        if i == 1 then return { isHeader = true, title = "Elwynn Forest" } end
        return { questID = 33, title = "Wolves Across the Border", level = 2, isHeader = false }
    end,
    GetQuestObjectives = function() return { { text = "Diseased Timber Wolf slain: 3/8", type = "monster", finished = false, numFulfilled = 3, numRequired = 8 } } end,
    IsComplete = function() return false end,
    GetAllCompletedQuestIDs = function() return { 7, 783 } end,
}

ZONE_BOX = {
    [1411] = { -1717, 1808, -7250, -1962, 1 },
    [1412] = { -3835, 267, -3675, 2479, 1 },
    [1413] = { -5144, 1612, -7510, 2623, 1 },
    [1416] = { -367, 1500, -2017, 783, 0 },
    [1417] = { -2533, -133, -4467, -867, 0 },
    [1419] = { -12800, -10567, -4592, -1242, 0 },
    [1420] = { 825, 3837, -1485, 3033, 0 },
    [1421] = { -1133, 1667, -750, 3450, 0 },
    [1422] = { 500, 3367, -3883, 417, 0 },
    [1423] = { 825, 3692, -6558, -2256, 0 },
    [1424] = { -1733, 400, -2133, 1067, 0 },
    [1425] = { -1100, 1467, -5425, -1575, 0 },
    [1426] = { -7160, -3877, -3123, 1802, 0 },
    [1429] = { -10254, -7940, -1935, 1535, 0 },
    [1431] = { -11517, -9717, -1867, 833, 0 },
    [1432] = { -6327, -4488, -4752, -1994, 0 },
    [1433] = { -10023, -8575, -3852, -1681, 0 },
    [1434] = { -15423, -11169, -4160, 2221, 0 },
    [1435] = { -11150, -9621, -4517, -2223, 0 },
    [1436] = { -11733, -9400, -483, 3017, 0 },
    [1437] = { -4904, -2148, -4525, -390, 0 },
    [1438] = { 8438, 11831, -1277, 3815, 1 },
    [1439] = { 3967, 8333, -3608, 2942, 1 },
    [1440] = { 829, 4673, -4067, 1700, 1 },
    [1442] = { -340, 2917, -1637, 3246, 1 },
    [1444] = { -7000, -2367, -1508, 5442, 1 },
    [1445] = { -5533, -2033, -6225, -975, 1 },
    [1448] = { 3300, 7133, -4108, 1642, 1 },
    [1450] = { 6952, 8492, -3690, -1381, 1 },
    [1453] = { -9154, -7996, -15, 1723, 0 },
}

C_Map = {
    GetBestMapForUnit = function() return pos.map end,
    GetPlayerMapPosition = function()
        return { x = pos.mx, y = pos.my, GetXY = function(s) return s.x, s.y end }
    end,
    GetMapInfo = function(m) return { mapID = m, name = "Elwynn Forest", mapType = 3, parentMapID = 1415 } end,
    GetWorldPosFromMapPos = function(m, v)
        local b = ZONE_BOX[m]
        if not b then
            return nil
        end
        -- real world bounds of the zone maps (UiMapAssignment, build 71542), in yards
        return b[5], { x = b[2] - v.y * (b[2] - b[1]), y = b[4] - v.x * (b[4] - b[3]), GetXY = function(s) return s.x, s.y end }
    end,
    GetMapPosFromWorldPos = function(c, w, m)
        return m, { GetXY = function() return w.x / 3000, w.y / 2000 end }
    end,
}

function CreateVector2D(x, y) return { x = x, y = y, GetXY = function(s) return s.x, s.y end } end
function hooksecurefunc() end
function strtrim(s, chars)   -- WoW: strtrim(str, chars) trims the characters in chars (default whitespace)
    s = tostring(s or "")
    local set = "%s"
    if chars ~= nil then
        set = "[" .. (tostring(chars):gsub("[%^%]%-%%]", "%%%0")) .. "]"
    end
    return (s:match("^" .. set .. "*(.-)" .. set .. "*$"))
end
function GetBuildInfo() return "1.60.1", buildStr, "Dec 5 2026", 16001 end
function UnitName() return "Knore" end
function GetRealmName() return "Forever" end
function UnitClass() return "Shaman", "SHAMAN", 7 end
function UnitRace() return "Dwarf", "Dwarf" end
function UnitLevel() return 25 end
function UnitSex() return 2 end
function UnitFactionGroup() return "Alliance", "Alliance" end
function UnitXP() return 1000 end
function UnitXPMax() return 31700 end
function GetXPExhaustion() return nil end
function UnitIsConnected() return true end
function UnitIsDeadOrGhost() return false end
function UnitHealth() return 100 end
function UnitHealthMax() return 100 end
function UnitPower() return 50 end
function UnitPowerMax() return 50 end
function GetMoney() return 123456 end
function GetZoneText() return zoneName end
function GetRealZoneText() return zoneName end
function GetSubZoneText() return subName end
function GetMinimapZoneText() return subName end
function IsResting() return false end
function InCombatLockdown() return false end
function IsShiftKeyDown() return false end
function GetTime() return now end
function GetNumSkillLines() return 0 end
function GetNumFactions() return 0 end
function GetInventoryItemLink() return nil end
function GetInventoryItemID() return nil end
function GetAverageItemLevel() return 20, 20 end
function GetCursorPosition() return 0, 0 end
function ShowUIPanel(f) f:Show() end
function UnitGUID() return "Player-1-0001" end
function UnitPosition(unit)
    return pos.uy, pos.ux, pos.uz, pos.inst
end
function IsSwimming() return swim end
function IsMounted() return mount end
-- IsFlying is left unset on purpose (classic clients may not expose it).
_G["Is" .. "In" .. "doors"] = function() return closed end

tinsert = table.insert
tremove = table.remove
INVSLOT_FIRST_EQUIPPED, INVSLOT_LAST_EQUIPPED = 1, 19
function GetMaxPlayerLevel() return 60 end
function GetQuestDifficultyColor() return { r = 1, g = 1, b = 0 } end
function GetFactionInfoByID() return nil end
function GetFactionInfo() return nil end
function GetItemInfo() return nil end
function GetQuestLogSelection() return 0 end
function GetNumTalentTabs() return 0 end
function CanDualWield() return false end
GameFontNormal, GameFontNormalLarge, GameFontHighlightSmall = {}, {}, {}
C_SkillInfo, C_Reputation, C_Item = {}, {}, {}
function print(...) end
time = function() return now end
date = os.date

local function tocFiles(toc)
    local list = {}
    for line in io.lines(toc) do
        line = line:gsub("\r", "")
        if line ~= "" and not line:match("^#") then
            list[#list + 1] = line
        end
    end
    return list
end

local function loadAddon(folder, files, addonName)
    local ns = {}
    for _, f in ipairs(files) do
        local chunk, err = loadfile(folder .. "/" .. f)
        if not chunk then
            error(err)
        end
        chunk(addonName, ns)
    end
    return ns
end

QUESTMEISTER_DB = nil
local qm = loadAddon(REPO .. "/Questmeister", tocFiles(REPO .. "/Questmeister/Questmeister.toc"), "Questmeister")
fire("ADDON_LOADED", "Questmeister")
fire("PLAYER_LOGIN")
-- Do not flush the login C_Timer.After yet; tests drive CheckClient directly first
-- so the once-per-session flag stays clear. The delayed check is flushed later.



local G = qm.NAV.G

local failed, passed = 0, 0
local function ok(cond, name)
    if cond then
        passed = passed + 1
        io.write("PASS ", name, "\n")
    else
        failed = failed + 1
        io.write("FAIL ", name, "\n")
    end
end

local function nearPt(p, x, y)
    return p and p.x and p.y and math.abs(p.x * 100 - x) < 0.15 and math.abs(p.y * 100 - y) < 0.15
end

local function labels(path)
    local s = {}
    for _, p in ipairs(path or {}) do
        s[#s + 1] = string.format("%.1f,%.1f", (p.x or 0) * 100, (p.y or 0) * 100)
    end
    return table.concat(s, " > ")
end

local function hasTrail(path)
    for _, p in ipairs(path or {}) do
        if nearPt(p, 66.4, 37.7) then
            return true
        end
    end
    return false
end

local function endsAtGerenzo(path)
    local last = path and path[#path]
    return last and nearPt(last, 63.9, 39.9)
end

local function trailBeforeGerenzo(path)
    local trailAt, goalAt
    for i, p in ipairs(path or {}) do
        if nearPt(p, 66.4, 37.7) then
            trailAt = trailAt or i
        end
        if nearPt(p, 63.9, 39.9) then
            goalAt = i
        end
    end
    return trailAt and goalAt and trailAt < goalAt
end

local Own = qm.Data and qm.Data.Own
local pts = Own and Own.ObjectivePoints and Own.ObjectivePoints(1096, 1)
ok(pts and pts[1] and pts[1].map == 1442 and math.abs(pts[1].x - 0.639) < 0.0001 and math.abs(pts[1].y - 0.399) < 0.0001,
    "quest 1096 objective stays at 63.9, 39.9")

local goal = { map = 1442, x = 0.639, y = 0.399, title = "Gerenzo Wrenchwhistle (objective 1)" }
local Solver = qm.Solver
ok(Solver and Solver.isGerenzoGoal(goal), "the planner recognizes the Gerenzo platform")

local cases = {
    { 64.0, 50.0, "south of Cragpool Lake" },
    { 63.9, 42.0, "below the platform" },
    { 63.9, 41.0, "close below the platform" },
    { 72.5, 46.3, "Crag road" },
    { 59.0, 62.5, "Ziz Fizziks" },
}
for _, st in ipairs(cases) do
    local from = { map = 1442, x = st[1] / 100, y = st[2] / 100 }
    local path, how = G.plan(from, goal)
    local tag = string.format("%s (%.1f, %.1f)", st[3], st[1], st[2])
    ok(endsAtGerenzo(path), tag .. " still ends at Gerenzo (" .. labels(path) .. ")")
    ok(trailBeforeGerenzo(path), tag .. " goes to the trail start at 66.4, 37.7 first (" .. labels(path) .. ")")
    ok(how ~= nil, tag .. " returns a route (" .. tostring(how) .. ")")
end

do
    local from = { map = 1442, x = 0.664, y = 0.377 }
    local path = G.plan(from, goal)
    ok(endsAtGerenzo(path), "from the trail start the route ends at Gerenzo (" .. labels(path) .. ")")
    local back = false
    for i = 1, #path - 1 do
        if nearPt(path[i], 66.4, 37.7) then
            back = true
        end
    end
    -- The start itself may sit on the first point only if the planner copies `from`; the
    -- remaining path must not send the walker back to 66.4, 37.7 after leaving it.
    local laterTrail = false
    for i = 2, #path do
        if nearPt(path[i], 66.4, 37.7) then
            laterTrail = true
        end
    end
    ok(not laterTrail, "from the trail start the route does not return to 66.4, 37.7 (" .. labels(path) .. ")")
end

do
    local from = { map = 1442, x = 0.650, y = 0.388 }
    local path = G.plan(from, goal)
    ok(endsAtGerenzo(path), "just past the trail start the route ends at Gerenzo (" .. labels(path) .. ")")
    ok(not hasTrail(path), "just past the trail start the route does not return to 66.4, 37.7 (" .. labels(path) .. ")")
end

do
    local from = { map = 1442, x = 0.645, y = 0.395 }
    local path = G.plan(from, goal)
    ok(endsAtGerenzo(path), "farther along the climb the route ends at Gerenzo (" .. labels(path) .. ")")
    ok(not hasTrail(path), "farther along the climb the route does not return to 66.4, 37.7 (" .. labels(path) .. ")")
end

do
    local from = { map = 1442, x = 0.650, y = 0.388 }
    local path = G.plan(from, goal, { trailReached = true })
    ok(endsAtGerenzo(path), "after the trail is reached, the climb continues to Gerenzo (" .. labels(path) .. ")")
    ok(not hasTrail(path), "after the trail is reached, the route does not return to 66.4, 37.7 (" .. labels(path) .. ")")
end

do
    local turnin = { map = 1442, x = 0.59, y = 0.625, title = "Gerenzo Wrenchwhistle (turn-in)" }
    local from = { map = 1442, x = 0.64, y = 0.50 }
    local path = G.plan(from, turnin)
    ok(path and path[#path] and nearPt(path[#path], 59.0, 62.5), "the turn-in still ends at Ziz Fizziks")
    ok(not hasTrail(path), "the turn-in does not insert the Gerenzo trail start")
end

do
    local from = { map = 1442, x = 0.614, y = 0.421 }
    local path = G.plan(from, goal)
    ok(endsAtGerenzo(path), "past the platform the route still ends at Gerenzo (" .. labels(path) .. ")")
    ok(trailBeforeGerenzo(path), "past the platform the route goes to the trail start first (" .. labels(path) .. ")")
end

do
    local other = { map = 1442, x = 0.48, y = 0.52, title = "Stonetalon quest" }
    local from = { map = 1442, x = 0.64, y = 0.50 }
    local path = G.plan(from, other)
    ok(not hasTrail(path), "another Stonetalon destination does not use the Gerenzo trail start")
end

-- Live route object: Solver is tried first when the shared route is on.
do
    local from = { map = 1442, x = 0.64, y = 0.50 }
    qm.NAV.fillWorld(from)
    local stop = { map = 1442, x = 0.639, y = 0.399, title = "Gerenzo Wrenchwhistle (objective 1)", stop = true }
    qm.NAV.fillWorld(stop)
    local route = qm.NAV.Route.Build(from, { stop }, {
        idx = 1,
        plan = G.plan,
        completeLegs = true,
    })
    local leg = route and route.legs and route.legs[1]
    local path = leg and leg.pts
    ok(path and endsAtGerenzo(path), "the shared route still ends at Gerenzo (" .. labels(path) .. ")")
    ok(path and trailBeforeGerenzo(path), "the shared route goes to the trail start first (" .. labels(path) .. ")")
    ok(route.stops and route.stops[1] and nearPt(route.stops[1], 63.9, 39.9), "the shared route keeps Gerenzo as the stop")
end

do
    local from = { map = 1442, x = 0.64, y = 0.50 }
    qm.NAV.fillWorld(from)
    local stop = { map = 1442, x = 0.639, y = 0.399, title = "Gerenzo", stop = true }
    qm.NAV.fillWorld(stop)
    local res = Solver.solve(from, stop)
    ok(res and res.pts and endsAtGerenzo(res.pts), "Solver ends at Gerenzo (" .. labels(res and res.pts) .. ")")
    ok(res and res.pts and trailBeforeGerenzo(res.pts), "Solver goes to the trail start first (" .. labels(res and res.pts) .. ")")
end

-- Guided route: Gerenzo stays the stop and the path visits the trail start.
pos.map, pos.mx, pos.my = 1442, 0.64, 0.50
zoneName, subName = "Stonetalon Mountains", "Cragpool Lake"
G.Start({ { map = 1442, x = 0.639, y = 0.399, title = "Gerenzo Wrenchwhistle (objective 1)", verb = "go" } }, {
    num = 1, title = "Gerenzo Wrenchwhistle", qid = 1096, stage = "questing", source = "Questmeister data",
})
ok(G.st and G.st.stops and G.st.stops[1] and nearPt(G.st.stops[1], 63.9, 39.9), "the guided stop stays on Gerenzo")
ok(G.st and trailBeforeGerenzo(G.st.path), "the guided path goes to the trail start first (" .. labels(G.st and G.st.path) .. ")")
ok(G.st and endsAtGerenzo(G.st.path), "the guided path ends at Gerenzo")

-- Reach the trail start, then walk west along the climb: do not send the player back.
pos.mx, pos.my = 0.664, 0.377
G.Check("trail")
ok(G.st and G.st.trailReached, "reaching the trail start is remembered")
pos.mx, pos.my = 0.650, 0.388
G.planLeg()
ok(G.st and endsAtGerenzo(G.st.path), "after the trail start the guided path still ends at Gerenzo")
ok(G.st and not hasTrail(G.st.path), "after the trail start the guided path does not return to 66.4, 37.7 (" .. labels(G.st and G.st.path) .. ")")
ok(G.st and G.st.stops[1] and nearPt(G.st.stops[1], 63.9, 39.9), "after the trail start the stop is still Gerenzo")

-- Back on the Crag road after leaving the climb: the trail start is used again.
pos.mx, pos.my = 0.725, 0.463
G.Check("road")
ok(G.st and not G.st.trailReached, "leaving the climb clears the trail-start flag")
ok(G.st and G.st.pi == 1, "leaving the climb starts the rebuilt path at its first point")
ok(G.st and trailBeforeGerenzo(G.st.path), "back on the Crag road the route goes to the trail start again (" .. labels(G.st and G.st.path) .. ")")

-- Step just past Gerenzo while still inside the arrival radius: mark the stop reached.
pos.mx, pos.my = 0.664, 0.377
G.Check("trail")
pos.mx, pos.my = 0.639, 0.402
G.Check("overshoot")
ok(G.st and G.st.reached, "stepping just past Gerenzo still marks the stop reached")
ok(G.st and G.st.trailReached, "stepping just past Gerenzo does not send the player back to the trail start")

-- Arrive at Gerenzo, then walk away: guidance resumes and uses the trail start again.
pos.mx, pos.my = 0.664, 0.377
G.Check("trail")
pos.mx, pos.my = 0.639, 0.399
G.Check("arrive")
ok(G.st and G.st.reached, "arriving at Gerenzo marks the stop reached")
pos.mx, pos.my = 0.725, 0.463
G.Check("leave")
ok(G.st and not G.st.reached, "walking away from Gerenzo resumes guidance")
ok(G.st and trailBeforeGerenzo(G.st.path), "after leaving Gerenzo the route goes to the trail start again (" .. labels(G.st and G.st.path) .. ")")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
