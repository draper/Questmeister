-- Stubbed Lua 5.1 test for Questmeister: cross-zone road links, with the real zone bounds (build 71542).
-- A walk from the Barrens road near Ratchet to a quest in Stonetalon Mountains must follow the road through
-- Crossroads and the Stonetalon pass, never a straight line over the Wailing Caverns hills; the Barrens,
-- Ashenvale, Felwood, Arathi, Wetlands, Duskwood, Stranglethorn and Moonglade road links must exist.
-- Usage: lua5.1 tools/test_cross_zone_roads.lua <repo>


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
assert(type(G) == "table" and type(G.plan) == "function" and type(G.graph) == "function", "Guide planner is missing")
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
local N = qm.NAV_ROADS.nodes
local g = G.graph()
ok(g.bad == 0, "graph has no unresolved nodes or edges")

-- Cross-zone links: the number of edges joining two maps, by pair.
local link = {}
for _, e in ipairs(qm.NAV_ROADS.edges) do
    local a, b = e:match("^(%S+)%s+(%S+)$")
    local ma, mb = N[a][1], N[b][1]
    if ma ~= mb then
        local k = math.min(ma, mb) .. "-" .. math.max(ma, mb)
        link[k] = (link[k] or 0) + 1
    end
end
local function linked(a, b) return (link[math.min(a, b) .. "-" .. math.max(a, b)] or 0) >= 1 end
ok(linked(1413, 1442), "The Barrens and Stonetalon Mountains are linked")
ok(linked(1413, 1440), "The Barrens and Ashenvale are linked")
ok(linked(1440, 1448), "Ashenvale and Felwood are linked")
ok(linked(1417, 1437), "Arathi Highlands and the Wetlands are linked")
ok(linked(1431, 1434), "Duskwood and Stranglethorn Vale are linked")
ok(linked(1448, 1450), "Felwood and Moonglade are linked")

-- Everything on the Barrens road network is one piece: Ratchet, Crossroads, the west road and the north road.
local comp, seen = {}, {}
local function flood(start)
    local stack, n = { start }, 0
    seen[start] = true
    while #stack > 0 do
        local p = table.remove(stack)
        n = n + 1
        for _, ed in ipairs(g.adj[p]) do
            if not seen[ed.to] then seen[ed.to] = true; stack[#stack + 1] = ed.to end
        end
    end
    return n
end
local function nearestNode(map, x, y, maxYd)
    local best, bd
    for _, n in ipairs(g.list) do
        if n.map == map then
            local d = G.yards(n, { map = map, x = x / 100, y = y / 100 })
            if d and (not bd or d < bd) then best, bd = n, d end
        end
    end
    return best, bd
end
local crossroads = nearestNode(1413, 52.0, 30.5)
local ratchet = nearestNode(1413, 63.0, 37.0)
seen = {}
flood(crossroads)
ok(seen[ratchet], "the Ratchet road joins the Crossroads road")
local westEnd = g.byKey["pass_st0"]
ok(westEnd and seen[westEnd], "the Stonetalon pass is joined to the Barrens road at Crossroads")
ok(seen[g.byKey["av_astranaar"]], "Astranaar is joined to the Barrens road at Crossroads")

-- Route: west of Ratchet on the Barrens road, to a quest in Stonetalon Mountains. It must go through
-- Crossroads and the pass, never straight over the Wailing Caverns hills.
local function check(tag, from)
    local path, how, total = G.plan(from, { map = 1442, x = 0.48, y = 0.52, title = "Stonetalon quest" })
    ok(how == "roads", tag .. " follows the roads (" .. tostring(how) .. ")")
    local viaCross, passN, last, longest = false, 0, from, 0
    for _, p in ipairs(path) do
        if p.label == "The Crossroads road" then viaCross = true end
        if p.label == "Barrens pass road" then passN = passN + 1 end
        local d = G.yards(last, p)
        if d and d > longest then longest = d end
        last = p
    end
    ok(viaCross, tag .. " goes through Crossroads")
    ok(passN >= 15, tag .. " follows the Stonetalon pass road (" .. passN .. " pass nodes)")
    ok(longest <= 800, string.format("%s has no leg over 800 yd (longest %.0f)", tag, longest))
    local straight = G.yards(from, { map = 1442, x = 0.48, y = 0.52 })
    ok(total and straight and total >= straight, string.format("%s is %.0f yd, longer than the %.0f yd line over the hills", tag, total or -1, straight or -1))
end
check("west of Ratchet (57, 36)", { map = 1413, x = 0.57, y = 0.36 })
check("Ratchet (63, 37)", { map = 1413, x = 0.63, y = 0.37 })

-- And back the same way.
do
    local path, how = G.plan({ map = 1442, x = 0.48, y = 0.52 }, { map = 1413, x = 0.57, y = 0.36, title = "Barrens" })
    local viaPass = false
    for _, p in ipairs(path) do if p.label == "Barrens pass road" then viaPass = true end end
    ok(how == "roads" and viaPass, "Stonetalon back to the Barrens follows the pass road")
end

-- From the Barrens to Astranaar in Ashenvale: north through the Ashenvale road, not over the mountains.
do
    local path, how = G.plan({ map = 1413, x = 0.57, y = 0.36 }, { map = 1440, x = 0.35, y = 0.495, title = "Astranaar" })
    local viaRoad = 0
    for _, p in ipairs(path) do if p.label == "Ashenvale road, Barrens to Astranaar" then viaRoad = viaRoad + 1 end end
    ok(how == "roads" and viaRoad >= 20, "the Barrens to Astranaar follows the Ashenvale road (" .. viaRoad .. " nodes)")
end

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
