-- Stubbed Lua 5.1 test for the terrain gate (Terrain.lua, TerrainGate.lua): elevation only allows or
-- blocks a crossing. Real UiMapAssignment regions (the game data export, build 1.60.1.71139) stand in for the
-- game's map to world conversion, so the generated cliff mask is checked at real world spots.
-- Usage: lua5.1 tools/test_terrain_gate.lua <repo>   (repo holds Questmeister/)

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

C_Map = {
    GetBestMapForUnit = function() return pos.map end,
    GetPlayerMapPosition = function()
        return { x = pos.mx, y = pos.my, GetXY = function(s) return s.x, s.y end }
    end,
    GetMapInfo = function(m) return { mapID = m, name = "Elwynn Forest", mapType = 3, parentMapID = 1415 } end,
    GetWorldPosFromMapPos = function(m, v)
        if m == 9999 then
            return nil
        end
        local W, H = 3000, 2000
        if m == 1437 then
            W, H = 4115, 2743 -- stub size of the Wetlands map in yards
        end
        -- one world position per map (offset), so zones do not overlap in the stub
        return 0, { x = v.x * W + m * 100000, y = v.y * H, GetXY = function(s) return s.x, s.y end }
    end,
    GetMapPosFromWorldPos = function(c, w, m)
        return m, { GetXY = function() return w.x / 3000, w.y / 2000 end }
    end,
}

function CreateVector2D(x, y) return { x = x, y = y, GetXY = function(s) return s.x, s.y end } end
function hooksecurefunc() end
function strtrim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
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
local function copy(t)
    if type(t) ~= "table" then return t end
    local o = {}
    for k, v in pairs(t) do o[k] = copy(v) end
    return o
end
-- Tickers keep their interval here so the 1 s recording ticker can be told from the others.
C_Timer.NewTicker = function(sec, fn)
    local tk = { fn = fn, cancelled = false, sec = sec }
    tickers[#tickers + 1] = tk
    return { Cancel = function() tk.cancelled = true end }
end
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    chatLog[#chatLog + 1] = table.concat(parts, " ")
end
local function activeTickers()
    local n = 0
    for _, tk in ipairs(tickers) do if not tk.cancelled and tk.sec == 1 then n = n + 1 end end
    return n
end
local function registered(event)
    for _, f in ipairs(frames) do
        if f._events[event] then return true end
    end
    return false
end
-- A login: fresh frames, timers and addon chunk, the saved table carried over (as the client does).
local qm
local function login(saved)
    frames, timers, tickers = {}, {}, {}
    QUESTMEISTER_DB = copy(saved)
    qm = loadAddon(REPO .. "/Questmeister", tocFiles(REPO .. "/Questmeister/Questmeister.toc"), "Questmeister")
    fire("ADDON_LOADED", "Questmeister")
    fire("PLAYER_LOGIN")
    fire("PLAYER_ENTERING_WORLD")
    return qm.NAV.G
end
local function walk(dx, dy)
    pos.mx, pos.my = pos.mx + dx, pos.my + dy
end

-- ---------------------------------------------------------------- world: real map regions
-- uiMap = { instance, world x min, world y min, world x max, world y max } (build 1.60.1.71542 for the zones the road textures added)
local REGION = {
    [1426] = { 0, -7160.42, -3122.92, -3877.08, 1802.08 },
    [1429] = { 0, -10254.17, -1935.42, -7939.58, 1535.42 },
    [1431] = { 0, -11516.67, -1866.67, -9716.67, 833.33 },
    [1432] = { 0, -6327.08, -4752.08, -4487.50, -1993.75 },
    [1433] = { 0, -10022.92, -3852.08, -8575.00, -1681.25 },
    [1436] = { 0, -11733.33, -483.33, -9400.00, 3016.67 },
    [1437] = { 0, -4904.17, -4525.00, -2147.92, -389.58 },
    [1439] = { 1, 3966.67, -3608.33, 8333.33, 2941.67 },
    [1440] = { 1, 829.17, -4066.67, 4672.92, 1700.00 },
    [1442] = { 1, -339.58, -1637.50, 2916.67, 3245.83 },
    [1453] = { 0, -9154.17, -14.58, -7995.83, 1722.92 },
    [1411] = { 1, -1716.67, -7250.00, 1808.33, -1962.50 },
    [1412] = { 1, -3835.42, -3675.00, 266.67, 2479.17 },
    [1413] = { 1, -5143.75, -7510.42, 1612.50, 2622.92 },
    [1416] = { 0, -366.67, -2016.67, 1500.00, 783.33 },
    [1417] = { 0, -2533.33, -4466.67, -133.33, -866.67 },
    [1419] = { 0, -12800.00, -4591.67, -10566.67, -1241.67 },
    [1420] = { 0, 825.00, -1485.42, 3837.50, 3033.33 },
    [1421] = { 0, -1133.33, -750.00, 1666.67, 3450.00 },
    [1422] = { 0, 500.00, -3883.33, 3366.67, 416.67 },
    [1423] = { 0, 825.00, -6558.33, 3691.67, -2256.25 },
    [1424] = { 0, -1733.33, -2133.33, 400.00, 1066.67 },
    [1425] = { 0, -1100.00, -5425.00, 1466.67, -1575.00 },
    [1434] = { 0, -15422.92, -4160.42, -11168.75, 2220.83 },
    [1435] = { 0, -11150.00, -4516.67, -9620.83, -2222.92 },
    [1438] = { 1, 8437.50, -1277.08, 11831.25, 3814.58 },
    [1444] = { 1, -7000.00, -1508.33, -2366.67, 5441.67 },
    [1445] = { 1, -5533.33, -6225.00, -2033.33, -975.00 },
    [1448] = { 1, 3300.00, -4108.33, 7133.33, 1641.67 },
    [1450] = { 1, 6952.08, -3689.58, 8491.67, -1381.25 },
}
local shift = 0
C_Map.GetWorldPosFromMapPos = function(m, v)
    local r = REGION[m]
    if not r then
        return nil
    end
    -- x of the vector is world x (north), y is world y (west), as the client returns them
    return r[1], { x = r[4] - v.y * (r[4] - r[2]) + shift, y = r[5] - v.x * (r[5] - r[3]),
        GetXY = function(p) return p.x, p.y end }
end
C_Map.GetMapPosFromWorldPos = function(inst, w, m)
    local r = REGION[m]
    return m, { GetXY = function() return (r[5] - w.y) / (r[5] - r[3]), (r[4] - w.x) / (r[4] - r[2]) end }
end

local G = login(nil)
local qm0 = qm
local T = G.T
local function reset()
    T.ready = nil
    G.g = nil
end
local function pt(m, x, y)
    return { map = m, x = x / 100, y = y / 100 }
end
local function plan(fm, fx, fy, tm, tx, ty)
    reset()
    return G.plan(pt(fm, fx, fy), { map = tm, x = tx / 100, y = ty / 100, title = "t" })
end
local function keys(path)
    local out = {}
    for _, p in ipairs(path) do
        out[#out + 1] = p.label or "goal"
    end
    return table.concat(out, " > ")
end
local function withoutGate(fn)
    local saved = qm0.TERRAIN_GATE
    qm0.TERRAIN_GATE = nil
    reset()
    local a, b, c = fn()
    qm0.TERRAIN_GATE = saved
    reset()
    return a, b, c
end

-- ---------------------------------------------------------------- 1. gate on, the known spots agree
reset()
ok(G.terrain() ~= nil, "the terrain gate turns on when the game's map to world conversion matches the known spots")
local shipped = 0
for _, list in pairs(qm0.TERRAIN_GATE.tiles) do shipped = shipped + #list end
ok(T.count == shipped and shipped > 9, "every shipped terrain tile is read (" .. tostring(T.count) .. " of " .. shipped .. ")")

-- ---------------------------------------------------------------- 2. cliff lookups
local gate, voh = G.graph().byKey.sw_gate, G.graph().byKey.sw_voh
local dx, dy = voh.wx - gate.wx, voh.wy - gate.wy
local len = math.sqrt(dx * dx + dy * dy)
ok(G.cliffAt(0, gate.wx + dx * 28 / len, gate.wy + dy * 28 / len) == true, "the moat bank under the city gate bridge is a cliff face")
local gold = G.graph().byKey.el_gold
ok(G.cliffAt(0, gold.wx, gold.wy) == false, "Goldshire is read terrain with no cliff")
local ds = G.graph().byKey.ds_border or G.graph().list[1]
for _, p in ipairs(G.graph().list) do
    if p.map == 1439 then ds = p break end
end
ok(G.cliffAt(ds.wi, ds.wx, ds.wy) == nil, "Darkshore has no terrain read: unknown")
local ir = { map = 1453, x = 0.5, y = 0.5 }
G.world(ir)
ok(G.cliffAt(0, -4900, -980) ~= nil, "the Ironforge area is read terrain now (shipped tiles cover it)")

-- ---------------------------------------------------------------- 3. road edges
reset()
local g = G.graph()
local nEdges = #qm0.NAV_ROADS.edges
ok(g.edges == nEdges, "all " .. nEdges .. " road edges stay (" .. tostring(g.edges) .. ")")
ok(g.cliffClosed == nil and g.edges == nEdges, "the gate never closes a road edge, the bridge over the moat stays")
ok(G.crossing(gate, voh) == "cliff", "the terrain under that bridge reads as a cliff, so the keep list matters")

-- an approximate edge the terrain shows a cliff on, with no structure known: closed
local R = qm0.NAV_ROADS
R.nodes.t_a = { 1453, 74.2, 92.8, "test a" }
R.nodes.t_b = { 1453, 69.5, 82.2, "test b" }
R.edges[#R.edges + 1] = "t_a t_b"
reset()
g = G.graph()
ok(#g.adj[g.byKey.t_a] == 1, "an approximate edge over a cliff stays on the graph, the gate only blocks straight walks")
ok(g.bad == 0, "a cliff edge is not counted as a bad entry")
R.zones[1453] = "recorded"
reset()
g = G.graph()
ok(#g.adj[g.byKey.t_a] == 1, "the same edge in a walked (recorded) zone is kept too")
R.zones[1453] = "approximate (guard posts)"
R.nodes.t_a, R.nodes.t_b = nil, nil
R.edges[#R.edges] = nil
reset()

-- ---------------------------------------------------------------- 4. the way onto the roads
-- Above Northshire's valley, 48.5, 47.0 in Elwynn: the cheapest road node to join is the Northshire road
-- (113 yd), but the straight walk there crosses the valley's cliff. The gate joins at the abbey instead.
local p1 = plan(1429, 48.5, 47.0, 1429, 64.0, 70.5)
local p0 = withoutGate(function() return plan(1429, 48.5, 47.0, 1429, 64.0, 70.5) end)
io.write("  gated:   ", keys(p1), "\n  ungated: ", keys(p0), "\n")
ok(p0[1].label == "Northshire road", "without the gate the route joins at the Northshire road over the cliff")
ok(p1[1].label ~= "Northshire road", "with the gate the route does not start over the cliff (" .. tostring(p1[1].label) .. ")")
reset()
ok(G.crossing(pt(1429, 48.5, 47.0), p1[1]) ~= "cliff", "the gated way onto the roads crosses no cliff face")
ok(p1[#p1].stop and p1[#p1 - 1].label ~= nil, "the gated route still ends on the roads at the goal")

-- ---------------------------------------------------------------- 5. a short straight walk over a cliff
local d1, how1 = plan(1429, 28.2, 44.8, 1429, 29.4, 44.8)
local d0, how0 = withoutGate(function() return plan(1429, 28.2, 44.8, 1429, 29.4, 44.8) end)
ok(how0 == "direct", "ungated, a 42 yd walk across the bank is direct")
ok(how1 ~= "direct" or #d1 > 1, "gated, the 42 yd walk across the cliff is not offered straight (" .. tostring(how1) .. ")")

-- ---------------------------------------------------------------- 6. unknown terrain: as before
local same = true
for _, r in ipairs({
    { 1439, 37.3, 43.4, 1440, 35.0, 49.5 }, { 1440, 35.0, 49.5, 1442, 37.0, 8.0 },
    { 1431, 75.0, 46.0, 1431, 18.5, 56.0 }, { 1437, 10.0, 60.0, 1437, 50.0, 40.0 },
    { 1429, 42.0, 65.0, 1431, 75.0, 46.0 }, { 1453, 64.0, 71.0, 1429, 42.0, 65.0 },
}) do
    local a, ha = plan(r[1], r[2], r[3], r[4], r[5], r[6])
    local b, hb = withoutGate(function() return plan(r[1], r[2], r[3], r[4], r[5], r[6]) end)
    if keys(a) ~= keys(b) or ha ~= hb then
        same = false
        io.write("  differs: ", keys(a), " | ", keys(b), "\n")
    end
end
ok(same, "routes along the roads and in zones with no terrain read are the same with and without the gate")

-- ---------------------------------------------------------------- 7. status and a conversion mismatch
reset()
ok(G.terrainStatus():match("^terrain gate on: %d+ terrain tiles") ~= nil, "status: " .. G.terrainStatus())
shift = 200
reset()
ok(G.terrain() == nil and tostring(T.why):match("in the game but") ~= nil, "a map to world mismatch leaves the gate off")
ok(G.crossing(gate, voh) == "unknown" and G.terrainStatus():match("^terrain gate off") ~= nil, "with the gate off every crossing is unknown")
shift = 0
reset()
ok(G.terrain() ~= nil, "the gate comes back once the conversion matches")
ok(qm0.NAV_ROADS.clientBuild == 71542 and qm0.NAV_ROADS.version == 2, "road data stamps unchanged (71542, version 2)")

-- ---------------------------------------------------------------- 0.2.7.28: Thelgen Rock entrance and road detours
do
    local g = G.graph and G.graph()
    if not g then
        -- graph accessor
    end
    local function pl(fx, fy, tx, ty)
        if G.g ~= nil then G.g = nil end
        return G.plan({ map = 1437, x = fx / 100, y = fy / 100 }, { map = 1437, x = tx / 100, y = ty / 100, title = "t" })
    end
    local function ks(path)
        local o = {}
        for _, q in ipairs(path) do o[#o + 1] = q.label or "goal" end
        return table.concat(o, " > ")
    end
    local function has(path, label)
        for _, q in ipairs(path) do if q.label == label then return true end end
        return false
    end
    local rd = qm.NAV_ROADS
    ok(rd and rd.nodes.wl_thel and rd.nodes.wl_thel[2] == 53.2 and rd.nodes.wl_thel[3] == 62.9, "0.2.7.28: Thelgen Rock entrance node is at Wetlands 53.2, 62.9")
    local path, how, total = pl(53.2, 62.9, 56, 66)
    ok(how == "direct" and #path == 1, "0.2.7.28: from the entrance to 56,66 the clear short walk is straight, no road detour (" .. ks(path) .. ", " .. tostring(how) .. ")")
    path, how, total = pl(53.2, 62.9, 54, 68)
    ok(has(path, "Thelgen Rock") and not has(path, "Road to Dun Algaz"), "0.2.7.28: to 54,68, past a cliff face, the route goes through the Thelgen Rock spot, not the Dun Algaz road (" .. ks(path) .. ")")
    path, how, total = pl(61.5, 64.8, 56, 66)
    ok(how == "direct", "0.2.7.28: from the Dun Algaz road to 56,66 a clear straight walk is not sent round by the entrance (" .. ks(path) .. ")")
    path, how, total = pl(40.4, 65.0, 42.9, 69.0)
    ok(has(path, "Whelgar's Excavation"), "0.2.7.28: inside the Whelgar hills, where the straight walk is blocked, the route still joins the roads (" .. ks(path) .. ")")
    local a = { map = 1437, x = 0.532, y = 0.629 }
    local b = { map = 1437, x = 0.54, y = 0.68 }
    ok(G.crossing(a, b) == "cliff", "0.2.7.28: the walk from the entrance to 54,68 crosses a cliff face (" .. tostring(G.crossing(a, b)) .. ")")
end
io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
io.write("OK terrain-gate\n")
