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

-- ---------------------------------------------------------------- the Wetlands data
local N = qm.NAV_ROADS.nodes
local men, whel = N.wl_men, N.wl_whel
ok(men and men[1] == 1437 and men[2] == 10.5 and men[3] == 59.5, "wl_men stays at Menethil Harbor 10.5, 59.5")
ok(whel and whel[1] == 1437 and whel[2] == 39.0 and whel[3] == 52.0, "wl_whel stays at Whelgar's 39.0, 52.0")
ok(N.wl_algaz and N.wl_algaz[2] == 53.0 and N.wl_algaz[3] == 80.5, "wl_algaz keeps its Questie position")
ok(N.wl_modr and N.wl_modr[2] == 49.0 and N.wl_modr[3] == 19.0, "wl_modr keeps its position")
ok(edgeSeen["wl_w1 wl_whel"] ~= true and edgeSeen["wl_whel wl_w1"] ~= true, "the straight wl_w1 to wl_whel edge is gone")
ok(N.wl_w1 == nil and N.wl_w2 == nil and N.wl_w3 == nil and N.wl_mid == nil, "the off-road nodes wl_w1, wl_w2, wl_w3 and wl_mid are gone")

local eastN, eastMaxY = 0, 0
for k, n in pairs(N) do
    if k:match("^wl_e%d+$") then
        eastN = eastN + 1
        eastMaxY = math.max(eastMaxY, n[3])
        ok(n[4] == "East road", k .. " is on the East road")
    end
end
ok(eastN >= 12, "the east road has at least 12 nodes (" .. eastN .. ")")
ok(eastMaxY <= 55, "no east road node is south of the Whelgar hills line (lowest y " .. eastMaxY .. ")")

-- Every Wetlands edge is a short hop. The one long edge is the spur from the road to Whelgar's.
local worst, worstE, spurs = 0, nil, 0
for _, e in ipairs(qm.NAV_ROADS.edges) do
    local a, b = e:match("^(%S+)%s+(%S+)$")
    if a:match("^wl_") and b:match("^wl_") then
        local d = dist(N[a][2], N[a][3], N[b][2], N[b][3])
        if d > worst then
            worst, worstE = d, e
        end
        if d > 260 then
            spurs = spurs + 1
        end
    end
end
io.write(string.format("wetlands longest edge: %s, %.0f yd; edges over 260 yd: %d\n", tostring(worstE), worst, spurs))
ok(worst <= 400, "no Wetlands edge is longer than 400 yd (longest " .. tostring(worstE) .. ", " .. string.format("%.0f", worst) .. " yd)")
ok(spurs <= 3, "only a few Wetlands edges are longer than 260 yd (" .. spurs .. ")")
ok(edgeSeen["wl_e13 wl_whel"] == true, "Whelgar's hangs off the east road by one short spur, wl_e13 to wl_whel")

-- ---------------------------------------------------------------- Menethil to Whelgar's
local function tagOf(path)
    local keys = {}
    for _, p in ipairs(path) do
        keys[#keys + 1] = string.format("%.1f,%.1f", p.x * 100, p.y * 100)
    end
    return table.concat(keys, " ")
end

-- The start is on the road just north-east of Menethil Harbor.
local starts = { { 11.0, 53.6 }, { 12.4, 50.9 }, { 10.4, 55.3 } }
-- Pins just south and east of the Whelgar's Excavation Site label.
local goals = { { 39.5, 53.5 }, { 38.5, 54.0 }, { 40.5, 52.5 }, { 41.0, 50.0 } }
for _, st in ipairs(starts) do
    for _, t in ipairs(goals) do
        local from = { map = 1437, x = st[1] / 100, y = st[2] / 100 }
        local path, how, total = G.plan(from, { map = 1437, x = t[1] / 100, y = t[2] / 100, title = "Whelgar's" })
        local tag = string.format("(%.1f, %.1f) to (%.1f, %.1f)", st[1], st[2], t[1], t[2])
        ok(how == "roads", tag .. " follows the roads")
        local east, docks, southmost, whelAt = 0, false, 0, nil
        for i, p in ipairs(path) do
            if p.label == "East road" then
                east = east + 1
                southmost = math.max(southmost, p.y * 100)
            end
            if p.label == "Menethil Harbor" then docks = true end
            if p.label == "Whelgar's Excavation" then whelAt = i end
        end
        ok(east >= 8, tag .. " goes through the east road nodes (" .. east .. ")")
        ok(not docks, tag .. " does not go through the docks (Menethil Harbor node)")
        ok(southmost <= st[2] + 0.5, tag .. " never takes an east road node south of where the walker stands")
        if t[2] >= 52 then
            ok(whelAt ~= nil and whelAt == #path - 1, tag .. " ends through Whelgar's node")
        else
            ok(whelAt == nil or whelAt == #path - 1, tag .. " reaches the pin from the road or from Whelgar's, never past it")
        end
        -- Every leg, including player to first node and last node to the pin, is short.
        local last, longest = from, 0
        for _, p in ipairs(path) do
            local d = dist(last.x * 100, last.y * 100, p.x * 100, p.y * 100)
            longest = math.max(longest, d)
            last = p
        end
        ok(longest <= 400, string.format("%s has no leg over 400 yd (longest %.0f)", tag, longest))
        ok(dist(st[1], st[2], path[1].x * 100, path[1].y * 100) <= 250, tag .. " joins the road within 250 yd of the walker")
        local straight = dist(st[1], st[2], t[1], t[2])
        ok(total and total <= straight * 1.8, string.format("%s is %.0f yd, at most 1.8 x the %.0f yd straight line", tag, total or -1, straight))
        -- East all the way until the spur: no step goes back west.
        local back = false
        for i = 2, #path do
            if path[i].x < path[i - 1].x - 0.01 then back = true end -- the spur to Whelgar's is half a point west
        end
        ok(not back, tag .. " never turns west (but for the spur)")
    end
end

-- No leg of any of those routes is the old straight edge (w1 to Whelgar's was 15, 62 to 39, 52).
do
    local path = G.plan({ map = 1437, x = 0.11, y = 0.536 }, { map = 1437, x = 0.395, y = 0.535, title = "Whelgar's" })
    local oldLine = false
    for i = 2, #path do
        local a, b = path[i - 1], path[i]
        if math.abs(a.x - 0.15) < 0.002 and math.abs(b.x - 0.39) < 0.002 then oldLine = true end
    end
    ok(not oldLine, "the route does not contain the old wl_w1 to wl_whel line")
    io.write("route: ", tagOf(path), "\n")
end

-- The reverse trip uses the same road.
local rpath, rhow, rtotal = G.plan({ map = 1437, x = 0.395, y = 0.535 }, { map = 1437, x = 0.105, y = 0.595, title = "Menethil" })
ok(rhow == "roads" and rtotal and rtotal <= dist(10.5, 59.5, 39.5, 53.5) * 1.8, "Whelgar's back to Menethil follows the road and is not far over straight")
local rEast = 0
for _, p in ipairs(rpath) do
    if p.label == "East road" then rEast = rEast + 1 end
end
ok(rEast >= 8, "Whelgar's back to Menethil uses the east road")

-- ---------------------------------------------------------------- the other roads from Menethil
local from = { map = 1437, x = 0.11, y = 0.536 }
local apath, ahow = G.plan(from, { map = 1437, x = 0.53, y = 0.80, title = "Dun Algaz" })
local viaSouth, aEast, aWhel = 0, 0, false
for _, p in ipairs(apath) do
    if p.label == "Road to Dun Algaz" then viaSouth = viaSouth + 1 end
    if p.label == "East road" then aEast = aEast + 1 end
    if p.label == "Whelgar's Excavation" then aWhel = true end
end
ok(ahow == "roads" and viaSouth >= 8 and aEast >= 10 and not aWhel, "Menethil to Dun Algaz follows the east road, then the Dun Algaz road, and skips Whelgar's")
local npath, nhow = G.plan(from, { map = 1437, x = 0.49, y = 0.19, title = "Dun Modr" })
local viaNorth, nEast, nWhel = 0, 0, false
for _, p in ipairs(npath) do
    if p.label == "North road" then viaNorth = viaNorth + 1 end
    if p.label == "East road" then nEast = nEast + 1 end
    if p.label == "Whelgar's Excavation" then nWhel = true end
end
ok(nhow == "roads" and viaNorth >= 6 and nEast >= 10 and not nWhel, "Menethil to Dun Modr follows the east road, then the north road, and skips Whelgar's")
-- Dun Algaz to Loch Modan's tunnel is still joined.
local lpath, lhow = G.plan({ map = 1437, x = 0.53, y = 0.805 }, { map = 1432, x = 0.25, y = 0.18, title = "Loch Modan" })
ok(lhow == "roads" or lhow == "other continent" or lhow == "direct", "the Dun Algaz tunnel still has a link to Loch Modan (" .. tostring(lhow) .. ")")
ok(edgeSeen["lm_ntun wl_algaz_s"] == true and edgeSeen["wl_algaz wl_algaz_s"] == true, "Dun Algaz, its tunnel and Loch Modan are still linked")

-- ---------------------------------------------------------------- joining the graph (general, any zone)
-- near() ranks by the whole detour when it knows where the walk is going.
do
    local from2 = { map = 1437, x = 0.122, y = 0.568 }
    local far = { map = 1437, x = 0.30, y = 0.42 }
    local plain = G.near(from2)
    local ahead = G.near(from2, far)
    ok(plain[1] and plain[1].node.key == "wl_men", "near() with no goal lists the nearest node first (the town node)")
    ok(ahead[1] and ahead[1].node.key ~= "wl_men" and ahead[1].node.label == "East road",
        "near() with a goal ranks a node on the way first, not the town node to the rear (" .. tostring(ahead[1] and ahead[1].node.key) .. ")")
end

-- Standing on the road between two nodes: the route starts at the next node, not the one to the rear.
do
    local a, b = N.wl_e3, N.wl_e4
    local from3 = { map = 1437, x = (a[2] + (b[2] - a[2]) * 0.4) / 100, y = (a[3] + (b[3] - a[3]) * 0.4) / 100 }
    local path = G.plan(from3, { map = 1437, x = 0.395, y = 0.535, title = "Whelgar's" })
    ok(path[1] and math.abs(path[1].x * 100 - b[2]) < 0.01 and math.abs(path[1].y * 100 - b[3]) < 0.01, "on the road between e3 and e4 the route starts at e4, the node ahead")
end

-- General check on every road edge (any zone) that is at least 150 yd long: stand 20 percent along it, on the
-- road, and walk to a neighbour of its far end. The route must never start at the near end, which is to the rear of the
-- walker (it may start at the far end, cut to the neighbour, or go round a loop). (Joining at the near end is cheaper under the off-road multiplier, so before
-- 0.2.6.6 the walker was sent back to it first.)
do
    local nbr = {}
    for _, e in ipairs(qm.NAV_ROADS.edges) do
        local ka, kb = e:match("^(%S+)%s+(%S+)$")
        nbr[ka] = nbr[ka] or {}
        nbr[kb] = nbr[kb] or {}
        nbr[ka][#nbr[ka] + 1] = kb
        nbr[kb][#nbr[kb] + 1] = ka
    end
    local checked, bad = 0, {}
    for _, e in ipairs(qm.NAV_ROADS.edges) do
        local ka, kb = e:match("^(%S+)%s+(%S+)$")
        local a, b = N[ka], N[kb]
        if a and b and a[1] == b[1] then
            local W, H = 3000, 2000
            if a[1] == 1437 then W, H = 4115, 2743 end
            local d = math.sqrt(((a[2] - b[2]) * W / 100) ^ 2 + ((a[3] - b[3]) * H / 100) ^ 2)
            if d >= 150 then
                local fx, fy = a[2] + (b[2] - a[2]) * 0.2, a[3] + (b[3] - a[3]) * 0.2
                for _, kc in ipairs(nbr[kb]) do
                    local c = N[kc]
                    if kc ~= ka and c and c[1] == a[1] then
                        checked = checked + 1
                        local path = G.plan({ map = a[1], x = fx / 100, y = fy / 100 }, { map = c[1], x = c[2] / 100, y = c[3] / 100, title = "next" })
                        local first = path[1]
                        local atA = first and math.abs(first.x * 100 - a[2]) < 0.01 and math.abs(first.y * 100 - a[3]) < 0.01
                        if atA or not first then
                            bad[#bad + 1] = ka .. " > " .. kb .. " > " .. kc
                        end
                        break
                    end
                end
            end
        end
    end
    io.write("edges checked for the entry: ", checked, ", started to the rear of the walker: ", #bad, "\n")
    ok(checked >= 40, "the entry check covers many road edges (" .. checked .. ")")
    ok(#bad == 0, "no route starts at the node to the rear of the walker" .. (#bad > 0 and (": " .. table.concat(bad, "; ", 1, math.min(#bad, 6))) or ""))
end

io.write("RESULT passed=", passed, " failed=", failed, "\n")
if failed > 0 then
    os.exit(1)
end
io.write("OK wetlands-route\n")
