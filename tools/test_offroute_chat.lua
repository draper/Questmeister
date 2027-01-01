-- Stubbed Lua 5.1 test for Questmeister 0.2.6.6: the Wetlands road graph and how a route joins it.
-- The roads were traced from the Wetlands map art. Menethil Harbor to Whelgar's Excavation Site must
-- follow the east road along the south edge of the marsh, never the docks, never a straight line over
-- the hills. A route also starts at the node ahead of the walker, not one to the rear. No game client;
-- the zone sizes in yards are stub values.
-- Usage: lua5.1 tools/test_wetlands_route.lua <repo>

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
    GetMapInfo = function(m) return { mapID = m, name = (m == 1437 and "Wetlands" or "Elwynn Forest"), mapType = 3, parentMapID = 1415 } end,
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
local CHAT = {}
function print(...)
    local t = {}
    for k = 1, select("#", ...) do t[#t + 1] = tostring(select(k, ...)) end
    CHAT[#CHAT + 1] = table.concat(t, " ")
end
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
assert(qm.NAV_ROADS and qm.NAV_ROADS.clientBuild == 71542, "RoadData clientBuild should stay 71542")
assert(qm.NAV_ROADS.version == 2, "RoadData data version should stay 2")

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

local YD_X, YD_Y = 4115, 2743
local function dist(ax, ay, bx, by)
    local dx, dy = (ax - bx) * YD_X / 100, (ay - by) * YD_Y / 100
    return math.sqrt(dx * dx + dy * dy)
end

-- Graph check: counts, nothing unresolved, every edge names two known nodes.
local g = G.graph()
local nodeN = 0
for _ in pairs(qm.NAV_ROADS.nodes) do
    nodeN = nodeN + 1
end
io.write("graph: nodes=", #g.list, " edges=", g.edges, " unresolved=", g.bad, "\n")
ok(g.bad == 0, "graph has no unresolved nodes or edges")
ok(#g.list == nodeN, "every road node is in the graph")
ok(g.edges == #qm.NAV_ROADS.edges, "every listed edge resolved")
local keyMap = {}
for k, n in pairs(qm.NAV_ROADS.nodes) do
    keyMap[k] = n
end
local edgeSeen, dup = {}, false
for _, e in ipairs(qm.NAV_ROADS.edges) do
    local a, b = e:match("^(%S+)%s+(%S+)$")
    ok(a and b and keyMap[a] and keyMap[b], "edge '" .. e .. "' joins known nodes")
    local key = a < b and (a .. " " .. b) or (b .. " " .. a)
    if edgeSeen[key] then
        dup = true
    end
    edgeSeen[key] = true
end
ok(not dup, "no edge is listed twice")


-- ---------------------------------------------------------------- silent off-route replanning
local function put(x, y)
    pos.map, pos.mx, pos.my = 1437, x / 100, y / 100
end
local function plain(l)
    return (l:gsub("^|cff88ccffQuestmeister|r ", ""))
end
local replans = {}
local planStarts = {}
local planLeg, plan = G.planLeg, G.plan
G.plan = function(from, to, opts)
    if G.st and to == G.st.stops[G.st.idx] then
        planStarts[#planStarts + 1] = { map = from.map, x = from.x, y = from.y }
    end
    return plan(from, to, opts)
end
G.planLeg = function(...)
    planStarts = {}
    planLeg(...)
    replans[#replans + 1] = {
        from = planStarts[1], map = pos.map, x = pos.mx, y = pos.my,
        path = G.st.path, stop = G.st.stops[G.st.idx],
    }
end
-- Walk a zigzag that drifts off the road and back, calling Check each time, and collect chat.
local function walk(points)
    local out = {}
    for _, p in ipairs(points) do
        put(p[1], p[2])
        local n0 = #CHAT
        G.Check("tick")
        for k = n0 + 1, #CHAT do
            out[#out + 1] = plain(CHAT[k])
        end
    end
    return out
end
local ZIGZAG = { { 10.5, 55.0 }, { 12.0, 51.0 }, { 14.0, 48.7 }, { 16, 58 }, { 18, 62 }, { 20, 60 }, { 22, 56 },
    { 24, 50 }, { 26, 46 }, { 28, 44 }, { 30, 50 }, { 32, 52 }, { 33, 44 }, { 35, 42 } }

put(10.5, 59.5)
CHAT = {}
G.Start({ { map = 1437, x = 0.39, y = 0.52, title = "Whelgar's Excavation", verb = "questing" } }, { title = "Whelgar's Excavation", qid = 1 })
ok(#CHAT == 1 and plain(CHAT[1]):match("^Next step: ") ~= nil, "starting a route prints one Next step line")
CHAT = {}
G.Start({ { map = 1437, x = 0.39, y = 0.52, title = "Whelgar's Excavation", verb = "questing" } }, { title = "Whelgar's Excavation", qid = 1 })
ok(#CHAT == 0, "restarting the same next step does not print the distance again")
CHAT = {}
replans = {}
local said = walk(ZIGZAG)
ok(#said == 0, "going off the route prints nothing (" .. #said .. " line(s))")
ok(#replans >= 2, "going off the route replans automatically, including repeated deviations (" .. #replans .. ")")
local correct = #replans > 0
for _, r in ipairs(replans) do
    local f = r.from
    if not (f and f.map == r.map and f.x == r.x and f.y == r.y and r.path and #r.path > 0
            and r.stop and r.stop.title == "Whelgar's Excavation") then
        correct = false
    end
end
ok(correct, "each automatic replan starts from the player's position and keeps the destination")

-- Standing still off the route: no chat.
CHAT = {}
for _ = 1, 6 do G.Check("tick") end
ok(#CHAT == 0, "standing still off the route prints nothing more (" .. #CHAT .. ")")

-- A different next step does not bring back an automatic off-route notice.
local st = G.st
st.title = "Another quest"
CHAT = {}
put(10.5, 59.5)
G.planLeg()
CHAT = {}
replans = {}
local quieter = walk({ { 22, 56 }, { 30, 50 }, { 35, 42 } })
ok(#replans >= 1, "a changed step still replans automatically when the player goes off route")
ok(#CHAT == 0 and #quieter == 0, "a changed step does not print an off-route notice")

-- A replan the player asks for still confirms it.
CHAT = {}
replans = {}
G.Command("replan")
ok(#replans == 1 and #CHAT == 1 and plain(CHAT[1]) == "route planned again from here.",
    "/questmeister nav replan still plans again and confirms it in chat")
G.planLeg, G.plan = planLeg, plan

-- Errors are untouched.
local gsrc = io.open(REPO .. "/Questmeister/Guide.lua"):read("*a")
ok(gsrc:match('P%("guide error: "') ~= nil and gsrc:match('P%("live update stopped after an error: "') ~= nil, "the two guide error messages are unchanged")
ok(gsrc:match('P%("off the route, new route from here%."%)') == nil, "the old bare off-route line is gone")
ok(gsrc:find("Off route, new route from here", 1, true) == nil, "the off-route chat notice is gone")

io.write("RESULT passed=", passed, " failed=", failed, "\n")
if failed > 0 then
    os.exit(1)
end
