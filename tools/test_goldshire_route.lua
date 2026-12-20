-- Stubbed Lua 5.1 test for the Elwynn road graph south of Goldshire (farms, Ma Stonefield).
-- A route from the south edge of Goldshire to the "Princess Must Die!" pickup at Ma Stonefield must
-- go straight southwest over the open farmland, not west to the Westbrook road and then south.
-- No game client; the zone sizes in yards are stub values.
-- Usage: lua5.1 tools/test_goldshire_route.lua <repo>

local REPO = arg[1] or "."
local now = 1000
local frames = {}
local timers = {}
local tickers = {}
local chatLog = {}
local buildStr = "71309"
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
assert(qm.NAV_ROADS and qm.NAV_ROADS.clientBuild == 71309, "RoadData clientBuild should stay 71309")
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

local function pt(x, y, title) return { map = 1429, x = x / 100, y = y / 100, title = title } end
local function keyOf(p)
    for _, n in ipairs(G.graph().list) do
        if n.map == p.map and math.abs(n.x - p.x) < 1e-6 and math.abs(n.y - p.y) < 1e-6 then return n.key end
    end
end
local function ang(a, b)
    local dx, dy = b.wx - a.wx, b.wy - a.wy
    return math.deg(math.atan2(dx, -dy)) % 360
end
local function turnBetween(a, b) local d = math.abs(a - b) % 360; return d > 180 and 360 - d or d end
local function keysOf(path)
    local keys = {}
    for _, p in ipairs(path) do keys[#keys + 1] = keyOf(p) or "goal" end
    return table.concat(keys, ">")
end

-- The reported leg. Estimates from Ed's minimap screenshot (Goldshire label, Forest's Edge label):
--   walker: just south of the Goldshire label, south edge of town, about 42.5, 69
--   goal:   Ma Stonefield, "Princess Must Die!" pickup, about 34.7, 84.5 (public quest-giver spot)
-- The road graph has no road through the farmland south of Goldshire, so before this change the
-- route went west to the Westbrook road node el_w1 (38, 68.5) and then south.
local GOAL = { 34.7, 84.5 }
local starts = { { 42.5, 69 }, { 42, 66 }, { 41, 67 }, { 42, 68 }, { 43, 68 }, { 42, 70 }, { 43, 70 }, { 41, 68 }, { 42.5, 71 }, { 44, 68 } }
for _, st in ipairs(starts) do
    local from = pt(st[1], st[2])
    local goal = pt(GOAL[1], GOAL[2], "Ma Stonefield")
    local path, how, total = G.plan(from, goal)
    local tag = string.format("south of Goldshire (%.1f, %.1f) to Ma Stonefield", st[1], st[2])
    local straight = G.yards(from, goal)
    G.world(from); G.world(goal)
    local firstTurn = path[1] and turnBetween(ang(from, path[1]), ang(from, goal)) or 999
    io.write(string.format("route %s: %s ratio=%.2f first-leg turn=%.0f deg: %s\n", tag, how, total / straight, firstTurn, keysOf(path)))
    ok(how == "direct" and #path == 1, tag .. " goes straight, with no road node in between (" .. how .. ", " .. keysOf(path) .. ")")
    ok(total and total <= straight * 1.001, string.format("%s is %.0f yd, the %.0f yd straight line", tag, total or -1, straight))
    ok(firstTurn <= 1, string.format("%s starts toward the goal (first leg %.0f deg off)", tag, firstTurn))
end

-- Nearby farms south of town.
do
    local from = pt(42.5, 69)
    local to = pt(43, 86, "Maclure Vineyards")
    local path, how, total = G.plan(from, to)
    ok(how == "direct" and total <= G.yards(from, to) * 1.001, "south of Goldshire to the Maclure Vineyards goes straight (" .. how .. ", " .. keysOf(path) .. ")")
end

-- Roads that were right before stay the same: Goldshire to Westbrook Garrison, Goldshire to the city bridge,
-- and the east road from Goldshire toward Eastvale.
do
    local path = G.plan(pt(42, 65), pt(25.3, 72.4, "Westbrook"))
    ok(keysOf(path) == "el_gold>el_w1>el_w2>el_wb>el_wb", "Goldshire to Westbrook Garrison still follows the Westbrook road (" .. keysOf(path) .. ")")
    path = G.plan(pt(42, 65), pt(32.3, 49.8, "City bridge"))
    ok(keysOf(path) == "el_gold>el_r2>el_r1>el_swgate>el_swgate", "Goldshire to the city bridge still follows the city road (" .. keysOf(path) .. ")")
    path = G.plan(pt(42, 65), pt(84, 66, "Eastvale"))
    ok(keysOf(path) == "el_gold>el_inn>el_e1>el_e2>el_e3>el_thomas>el_e4>goal", "Goldshire to Eastvale still follows the east road (" .. keysOf(path) .. ")")
end

-- Outside the farmland the Elwynn rule does not apply: a walker north of Goldshire on the Northshire road.
do
    local path, how = G.plan(pt(44.6, 57.5), pt(GOAL[1], GOAL[2], "Ma Stonefield"))
    ok(how == "roads", "Northshire road to Ma Stonefield still uses the road graph (" .. how .. ", " .. keysOf(path) .. ")")
end

io.write("RESULT passed=", passed, " failed=", failed, "\n")
if failed > 0 then
    os.exit(1)
end
io.write("OK goldshire-route\n")
