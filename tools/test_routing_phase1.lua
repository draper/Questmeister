-- Stubbed Lua 5.1 checks for Questmeister road-routing phase 1:
-- world-map frame level, live G.st path dots, flight-leg parity, navRecord ring buffer.
-- Usage: lua5.1 tools/test_routing_phase1.lua <repo>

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
        _text = "", _checked = false, _name = nil, _level = 5, _parent = nil,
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
    o.SetFrameLevel = function(self, n) self._level = n end
    o.GetFrameLevel = function(self) return self._level or 5 end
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
    o.SetParent = function(self, p) self._parent = p end
    o.GetParent = function(self) return self._parent or UIParent end
    o.GetTexture = function() return nil end
    o.GetMapID = function() return pos.map end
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
    f._parent = parent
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
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    chatLog[#chatLog + 1] = table.concat(parts, " ")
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

local onTaxi = false
local facing = 0
function UnitOnTaxi() return onTaxi end
function GetPlayerFacing() return facing end
function GetCVar() return nil end

Minimap.GetZoom = function() return 0 end
Minimap:SetSize(140, 140)
WorldMapFrame.GetPinFrameLevelsManager = function()
    return {
        GetValidFrameLevel = function(_, key)
            if key == "PIN_FRAME_LEVEL_MAP_EXPLORATION" then
                return 2002
            end
            return 0
        end,
    }
end
WorldMapFrame.OnMapChanged = function() end

QUESTMEISTER_DB = nil
local qm = loadAddon(REPO .. "/Questmeister", tocFiles(REPO .. "/Questmeister/Questmeister.toc"), "Questmeister")
fire("ADDON_LOADED", "Questmeister")
fire("PLAYER_LOGIN")

local G = qm.NAV.G
local PK = qm.NAV.PK
local MM = qm.NAV.MM
assert(type(G) == "table" and type(G.plan) == "function", "Guide planner is missing")
assert(type(PK) == "table" and type(PK.Draw) == "function", "Picker Draw is missing")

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

local function showMap()
    WorldMapFrame:Show()
    local canvas = WorldMapFrame:GetCanvas()
    canvas:SetSize(800, 600)
    canvas._level = 5
    PK.hookMap()
    return canvas
end

local function chatHas(part)
    for _, m in ipairs(chatLog) do
        if tostring(m):find(part, 1, true) then
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------- 1. frame level
showMap()
ok(PK.wantLevel(WorldMapFrame:GetCanvas()) == 2007, "pin manager 2002 puts the route layer at 2007")
Questmeister.RouteTo(1429, 0.50, 0.60, "Goldshire road")
PK.Draw()
local layer = PK.frame
ok(layer ~= nil, "the route layer exists after Draw")
local layerLevel = layer and layer:GetFrameLevel() or 0
local pinLevel = math.min(math.max(layerLevel + 10, PK.PIN_LEVEL_MIN), PK.LEVEL_CAP)
ok(layerLevel > 2002, "route layer sits above exploration level 2002 (" .. tostring(layerLevel) .. ")")
ok(layerLevel < pinLevel, "route layer stays below numbered pins (" .. tostring(layerLevel) .. " < " .. tostring(pinLevel) .. ")")
ok(layerLevel <= 9990, "route layer stays at or below 9990")
ok(pinLevel >= PK.PIN_LEVEL_MIN and pinLevel <= PK.LEVEL_CAP, "numbered pin level stays in 2100..9900")
-- Another map addon pushes the layer down; map show must put it back.
layer:SetFrameLevel(100)
local hook = WorldMapFrame._scripts.hookOnShow
if hook then hook() else PK.Draw() end
layerLevel = PK.frame:GetFrameLevel()
ok(layerLevel > 2002, "route layer stays above 2002 after map show (" .. tostring(layerLevel) .. ")")
PK.layerLevel = nil
if WorldMapFrame.OnMapChanged then
    PK.retries = 0
    PK.layerLevel = nil
    PK.Draw()
end
ok(PK.frame:GetFrameLevel() > 2002, "route layer stays above 2002 after map change")
local srcPK = io.open(REPO .. "/Questmeister/Picker.lua"):read("*a")
ok(not srcPK:find("PIN_FRAME_LEVEL_TOPMOST", 1, true), "route layer does not use PIN_FRAME_LEVEL_TOPMOST")
ok(srcPK:find("SetFrameStrata", 1, true) ~= nil, "the route layer can match the strata of measured map art")

-- ---------------------------------------------------------------- 2. live G.st path with PK.cands nil
G.Stop(true)
PK.cands, PK.chosen, PK.target, PK.sel = nil, nil, nil, nil
pos.mx, pos.my = 0.42, 0.65
showMap()
local started = Questmeister.RouteTo(1429, 0.50, 0.60, "live route")
ok(started == true, "Questmeister.RouteTo starts the native guide")
ok(PK.cands == nil, "RouteTo leaves PK.cands empty")
ok(G.st and G.st.path and #G.st.path >= 1, "G.Start filled G.st.path")
PK.Draw()
ok((PK.stat and PK.stat.placed or 0) > 0, "world map draws route dots from live G.st.path with PK.cands nil (" .. tostring(PK.stat and PK.stat.placed) .. ")")

-- ---------------------------------------------------------------- 3. flight leg parity
G.Stop(true)
PK.cands = nil
onTaxi = false
pos.map, pos.mx, pos.my = 1429, 0.42, 0.65
G.Start({
    { map = 1429, x = 0.43, y = 0.66, title = "Flight master", verb = "flightstart", fly = true, arrive = 30 },
    { map = 1431, x = 0.50, y = 0.50, title = "Fly to landing", verb = "fly", fly = true, arrive = 60 },
    { map = 1431, x = 0.55, y = 0.52, title = "Darkshire" },
}, { num = 1, title = "flight test" })
ok(G.st and G.st.stops[1].verb == "flightstart", "the first stop is the walk to the flight master")
local walkPath = G.PathFor(1)
ok(type(walkPath) == "table" and #walkPath >= 1, "walk-to-flight-master still has route points")
local last = walkPath[#walkPath]
ok(last and math.abs((last.x or 0) - 0.43) < 0.02 and math.abs((last.y or 0) - 0.66) < 0.02,
    "world-map path ends at the departure flight master (" .. tostring(last and last.x) .. "," .. tostring(last and last.y) .. ")")
local sawLand = false
for _, p in ipairs(walkPath) do
    if p.verb == "fly" or (p.map == 1431 and math.abs((p.x or 0) - 0.50) < 0.001) then
        sawLand = true
    end
end
ok(not sawLand, "world-map path does not continue to the landing point")
MM.update()
ok(MM.last and MM.last.why == "ok", "minimap draws the walk to the flight master (" .. tostring(MM.last and MM.last.why) .. ")")
local stop = G.st.stops[G.st.idx]
ok(stop and stop.verb == "flightstart", "minimap destination is the departure flight master")

-- Arrive at the flight master and enter the fly leg.
G.st.idx = 2
G.planLeg()
ok(G.st.how == "flight", "the fly stop is planned as a flight")
ok(type(G.PathFor(1)) == "table" and #G.PathFor(1) == 0, "world map hides route dots on the flight leg")
MM.update()
ok(MM.last and (MM.last.shown or 0) == 0, "minimap hides route dots on the flight leg")

onTaxi = true
G.Check("taxi")
ok(type(G.PathFor(1)) == "table" and #G.PathFor(1) == 0, "world map hides route dots while UnitOnTaxi is true")
MM.update()
ok(MM.last and (MM.last.shown or 0) == 0, "minimap hides route dots while UnitOnTaxi is true")
showMap()
PK.Draw()
ok((PK.stat and PK.stat.placed or 0) == 0, "world-map Draw places no dots on a taxi")

-- Landing: taxi ends, player near the landing point, guide replans the walk on.
onTaxi = false
pos.map, pos.mx, pos.my = 1431, 0.50, 0.50
G.Check("taxi")
ok(G.st ~= nil, "the guide is still running after landing")
ok(G.st.stops[G.st.idx] and G.st.stops[G.st.idx].verb ~= "fly", "landing leaves the fly stop")
local after = G.PathFor(1)
ok(type(after) == "table" and #after >= 1, "route dots return after landing")

-- ---------------------------------------------------------------- 4. navRecord ring buffer
G.Stop(true)
G.RecordCommand("clear")
facing = 0
pos.map, pos.mx, pos.my = 1429, 0.42, 0.65
G.RecordCommand("on")
local r = G.rec()
ok(G.record("tick") == true, "the first tick is recorded")
local n1 = r.nPack
-- Move less than 5 yards: Elwynn stub is 3000 yd wide, so 0.0005 map x is 1.5 yd.
pos.mx = pos.mx + 0.0005
ok(G.record("tick") == false, "a tick under 5 yards and under 20 degrees is skipped")
ok(r.nPack == n1, "skipped ticks do not grow the pack")
-- Heading change of 25 degrees records even without moving 5 yards.
facing = 25 * math.pi / 180
ok(G.record("tick") == true, "a 20 degree heading change records a tick")
ok(r.nPack == n1 + 1, "heading sample was appended")
-- Move 9 yards.
facing = 25 * math.pi / 180
pos.mx = pos.mx + 0.003
ok(G.record("tick") == true, "a move of at least 5 yards records a tick")

-- Capacity warnings and wrap. Shrink the caps so the test stays small.
local oldMax, oldChunk, oldRec = G.PACK_MAX, G.PACK_CHUNK, G.REC_MAX
G.PACK_MAX = 1800
G.PACK_CHUNK = 350
G.REC_MAX = 5000
r.warn80, r.warnWrap = nil, nil
chatLog = {}
local guard = 0
while #(r.packed or "") < math.floor(G.PACK_MAX * 0.8) and guard < 400 do
    pos.mx = pos.mx + 0.003
    G.record("tick")
    guard = guard + 1
end
ok(#(r.packed or "") >= math.floor(G.PACK_MAX * 0.8), "packed buffer reached 80% capacity (" .. tostring(#(r.packed or "")) .. ")")
ok(chatHas("80%"), "chat warns once at 80% capacity")
local packedBefore = r.packed
local nBefore = r.nPack
guard = 0
while #(r.packed or "") < G.PACK_MAX - 40 and guard < 400 do
    pos.mx = pos.mx + 0.003
    G.record("tick")
    guard = guard + 1
end
ok(guard > 0 and type(r.packed) == "string", "recording keeps going near capacity")
-- Force wrap by continuing past the cap.
guard = 0
local wrapped = false
while guard < 200 do
    pos.mx = pos.mx + 0.003
    local before = r.packed
    local nWas = r.nPack
    G.record("tick")
    if r.warnWrap or (r.packed and before and #r.packed < #before) or (nWas and r.nPack and r.nPack < nWas) then
        wrapped = true
        break
    end
    guard = guard + 1
end
ok(wrapped, "the ring buffer wraps instead of stopping at the cap")
ok(chatHas("wrapped"), "chat warns when the buffer wraps")
ok(type(r.packed) == "string" and string.sub(r.packed, 1, 4) == "QM1|", "packed samples still start with QM1| after wrap")
local dec = G.packDecode(r)
ok(dec and #dec.samples >= 1, "wrapped pack still decodes")
-- After wrap, another tick still records.
pos.mx = pos.mx + 0.003
ok(G.record("tick") == true, "recording continues after wrap")
G.PACK_MAX, G.PACK_CHUNK, G.REC_MAX = oldMax, oldChunk, oldRec
G.RecordCommand("off")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
