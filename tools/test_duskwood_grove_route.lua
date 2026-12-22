-- Stubbed Lua 5.1 test: Duskwood routes out of Twilight Grove to Darkshire follow the path out of the
-- south exit to the Night Watch post south of the grove (dw_grove_s) and the west road, instead of
-- cutting across the hills. The terrain gate is on, with the real Duskwood map bounds.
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
P = print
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
qm = loadAddon(REPO .. "/Questmeister", tocFiles(REPO .. "/Questmeister/Questmeister.toc"), "Questmeister")
fire("ADDON_LOADED", "Questmeister")
fire("PLAYER_LOGIN")
-- Do not flush the login C_Timer.After yet; tests drive CheckClient directly first
-- so the once-per-session flag stays clear. The delayed check is flushed later.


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
local G = qm.NAV.G
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 P("PASS " .. name)
    else failed = failed + 1 P("FAIL " .. name) end
end
ok(G.terrainStatus():match("^terrain gate on") ~= nil, "terrain gate is on (" .. G.terrainStatus() .. ")")

local function nearPt(p, x, y) return math.abs(p.x * 100 - x) < 0.06 and math.abs(p.y * 100 - y) < 0.06 end
local spur = { { 46.75, 50.0 }, { 45.25, 51.0 }, { 45.0, 52.5 }, { 46.25, 54.0 }, { 46.25, 55.25 }, { 47.5, 56.5 }, { 48.75, 58.5 } }

local function labels(path)
    local s = {}
    for _, p in ipairs(path) do s[#s + 1] = string.format("%.1f,%.1f", p.x * 100, p.y * 100) end
    return table.concat(s, " > ")
end

for _, st in ipairs({ { 47.0, 36.0, "Twilight Grove center" }, { 46.5, 40.0, "Twilight Grove portal" },
                      { 47.0, 48.0, "Twilight Grove south" }, { 45.3, 51.0, "Twilight Grove south exit" } }) do
    local from = { map = 1431, x = st[1] / 100, y = st[2] / 100 }
    local goal = { map = 1431, x = 73.6 / 100, y = 46.8 / 100, title = "Darkshire" }
    local path, how = G.plan(from, goal)
    local tag = string.format("%s (%.1f, %.1f) to Darkshire", st[3], st[1], st[2])
    ok(how == "roads", tag .. " follows the roads (" .. tostring(how) .. ")")
    local groveAt, exitAt, spurSeen = nil, nil, 0
    for i, p in ipairs(path) do
        if nearPt(p, 47.8, 59.4) then groveAt = groveAt or i end
        for _, s in ipairs(spur) do if nearPt(p, s[1], s[2]) then spurSeen = spurSeen + 1 break end end
        if nearPt(p, 45.25, 51.0) then exitAt = exitAt or i end
    end
    ok(groveAt ~= nil, tag .. " goes through the Night Watch post south of Twilight Grove (" .. labels(path) .. ")")
    ok(spurSeen >= 3, tag .. " follows the path out of the south exit (" .. spurSeen .. " path nodes)")
    ok(exitAt ~= nil and groveAt ~= nil and exitAt < groveAt, tag .. " passes the south exit before the Night Watch post")
    -- The first leg off the road never crosses a cliff face.
    local first = path[1]
    ok(first ~= nil and not G.blocked(from, first), tag .. " first leg does not cross a cliff face")
    -- No leg jumps from inside the grove straight to the outer ring roads north or east.
    local cut = false
    for i = 2, #path do
        local a, b = path[i - 1], path[i]
        if a.y * 100 < 50 and (nearPt(b, 60.0, 28.5) or nearPt(b, 59.0, 54.5) or nearPt(b, 66.0, 50.0) or nearPt(b, 53.0, 58.0)) then cut = true end
    end
    ok(not cut, tag .. " does not cut from inside the grove straight to the ring roads")
end

-- The two long straight edges from Raven Hill to the road west of Darkshire are gone.
local g = G.graph()
local longEdge = false
for _, n in ipairs(g.list) do
    if n.map == 1431 and (nearPt(n, 22.2, 58.0) or nearPt(n, 23.4, 59.4)) then
        for _, e in ipairs(g.adj[n]) do
            if nearPt(e.to, 62.7, 61.0) or nearPt(e.to, 70.8, 59.6) then longEdge = true end
        end
    end
end
ok(not longEdge, "no straight road edge runs from Raven Hill to the road west of Darkshire")

-- RoadGraphData: no edge runs straight through Twilight Grove from the crossroads inside it.
local N, E = _G.QM_ROAD_NODES, _G.QM_ROAD_EDGES
local through, south = false, false
for _, e in ipairs(E) do
    if (e.a == "DUS_C_JCT" and (e.b == "DUS_E_ROAD_1" or e.b == "DUS_C_ROAD_1")) or (e.b == "DUS_C_JCT" and (e.a == "DUS_E_ROAD_1" or e.a == "DUS_C_ROAD_1"))
        or (e.a == "DUS_E_ROAD_1" and e.b == "DUS_E_ROAD_2") or (e.b == "DUS_E_ROAD_1" and e.a == "DUS_E_ROAD_2") then
        through = true
    end
    if (e.a == "DUS_GROVE_S" or e.b == "DUS_GROVE_S") then south = true end
end
ok(not through, "RoadGraphData has no edge from the Twilight Grove crossroads straight east or west through the grove")
ok(south and N.DUS_GROVE_S ~= nil, "RoadGraphData routes around Twilight Grove by the Night Watch post south of it")
local function linked(a, b)
    for _, e in ipairs(E) do if (e.a == a and e.b == b) or (e.a == b and e.b == a) then return true end end
end
local chain = { "DUS_C_JCT", "DUS_TG_C", "DUS_TG_S1", "DUS_TG_EXIT", "DUS_TG_S2", "DUS_TG_S3", "DUS_TG_S4", "DUS_TG_S5", "DUS_TG_S6", "DUS_GROVE_S", "DUS_W3", "DUS_W2", "DUS_W1", "DUS_E_ROAD_2", "DUS_DARKSHIRE" }
local whole = true
for i = 2, #chain do if not linked(chain[i - 1], chain[i]) then whole = false P("missing edge " .. chain[i - 1] .. " " .. chain[i]) end end
ok(whole, "RoadGraphData joins the Twilight Grove crossroads to Darkshire through the south exit and the west road")

P(string.format("RESULT passed=%d failed=%d", passed, failed))
if failed > 0 then os.exit(1) end
