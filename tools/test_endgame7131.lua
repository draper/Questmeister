-- Stubbed Lua 5.1 test for 0.2.7.4: FR-1 (shift + left click on the open world map routes to that spot)
-- and FR-2 (shift + left click on a quest row shows its full text, lookup order log, Outside, ForeverDB).
-- Same stubs and real map regions as the other stubbed tests.
-- Usage: lua5.1 tools/test_mapclick_text.lua <repo>   (repo holds Questmeister/)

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
        local chunk, err = loadfile(folder .. "/" .. f:gsub("\\", "/"))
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
-- uiMap = { instance, world x min, world y min, world x max, world y max }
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


-- ---------------------------------------------------------------- stubs for this test
local keys = { shift = false, ctrl = false, alt = false }
function IsShiftKeyDown() return keys.shift end
function IsControlKeyDown() return keys.ctrl end
function IsAltKeyDown() return keys.alt end
local cursor = { x = 500, y = 400 }
function GetCursorPosition() return cursor.x, cursor.y end

-- The world map, open, with a canvas container that reports the normalized cursor spot.
local mapState = { shown = 1436, nx = 0.42, ny = 0.70 }
local host = CreateFrame("ScrollFrame", "WorldMapScrollStub")
host.GetNormalizedCursorPosition = function() return mapState.nx, mapState.ny end
WorldMapFrame.ScrollContainer = host
WorldMapFrame.GetCanvasContainer = function() return host end
WorldMapFrame.GetMapID = function() return mapState.shown end
WorldMapFrame._shown = true
REGION[1415] = { 0, -16000, -6000, 6000, 6000 }   -- stub Eastern Kingdoms continent box
local baseInfo = C_Map.GetMapInfo
C_Map.GetMapInfo = function(m)
    if m == 1415 then
        return { mapID = 1415, name = "Eastern Kingdoms", mapType = 2, parentMapID = 13 }
    end
    return baseInfo(m)
end
C_Map.GetMapInfoAtPosition = function(m, x, y)
    if m == 1415 then
        return { mapID = 1436, name = "Westfall", mapType = 3 }
    end
    return { mapID = m, mapType = 3 }
end

-- Quest log text APIs (classic shape).
local logText = { [2] = { "Kill the wolves that cross into Elwynn.", "Kill 8 Diseased Timber Wolves." } }
local selected = 0
function SelectQuestLogEntry(n) selected = n end
function GetQuestLogSelection() return selected end
function GetQuestLogQuestText()
    local t = logText[selected]
    if t then return t[1], t[2] end
    return "", ""
end

-- Frame methods the quest text panel uses that the shared stub does not have.

-- 0.2.7.10: anchor tracking. Records SetPoint/SetAllPoints relatives, honours
-- ClearAllPoints, and fails on a self-anchor or a circular anchor, like the client.
anchorErrors = {}
anchorChecks = 0
local function nameRowParts()
    local T = qm and qm.NAV and qm.NAV.TL
    for key, pool in pairs((T and T.pools) or {}) do
        for i, r in ipairs(pool) do
            r._name = key .. "[" .. i .. "]"
            if r.title then r.title._name = key .. "[" .. i .. "].title" end
            if r.info then r.info._name = key .. "[" .. i .. "].info" end
            if r.star then r.star._name = key .. "[" .. i .. "].star" end
            if r.lvl then r.lvl._name = key .. "[" .. i .. "].lvl" end
        end
    end
end
local names = {}
local function label(o)
    if type(o) ~= "table" then return tostring(o) end
    if names[o] then return names[o] end
    return o._name or o._kind or "?"
end
local function dependsOn(a, target, seen)
    -- does region a depend on target (through anchors or parent)?
    if a == target then return true end
    seen = seen or {}
    if seen[a] then return false end
    seen[a] = true
    for _, rel in ipairs(a._anchors or {}) do
        if type(rel) == "table" and dependsOn(rel, target, seen) then return true end
    end
    if a._par and type(a._par) == "table" and dependsOn(a._par, target, seen) then return true end
    return false
end
local function anchorTo(self, rel, how)
    anchorChecks = anchorChecks + 1
    if rel == nil or type(rel) ~= "table" then rel = self._par end
    self._anchors = self._anchors or {}
    if rel == self then
        anchorErrors[#anchorErrors + 1] = how .. ": " .. label(self) .. " anchored to itself"
    elseif type(rel) == "table" and dependsOn(rel, self) then
        anchorErrors[#anchorErrors + 1] = how .. ": " .. label(self) .. " anchored to " .. label(rel) .. " which depends on it"
    end
    self._anchors[#self._anchors + 1] = rel
end
local baseCreate = CreateFrame
local extra = { "SetToplevel", "SetScrollChild", "EnableMouseWheel", "SetJustifyV", "SetJustifyH", "SetWordWrap",
    "StartMoving", "StopMovingOrSizing", "Raise", "SetMaxLines", "SetVerticalScroll", "SetTextColor", "SetFont", "SetFontObject",
    "LockHighlight", "UnlockHighlight", "Enable", "Disable", "SetEnabled", "SetAlpha", "SetStatusBarTexture", "SetStatusBarColor", "SetMinMaxValues", "SetValue", "SetOrientation" }
local function patch(o)
    local em = o.EnableMouse
    if em and not o._qmMousePatched then
        o._qmMousePatched = true
        o.EnableMouse = function(self, v) self._mouse = v ~= false; return em(self, v) end
    end
    for _, m in ipairs(extra) do
        if o[m] == nil then o[m] = dummy end
    end
    if not o._anchorPatched then
        o._anchorPatched = true
        o.SetPoint = function(self, point, a2, a3)
            local rel = a2
            if type(a2) == "number" or (a2 == nil) then rel = nil end
            if type(a2) == "string" and type(a3) ~= "string" and a3 ~= nil then rel = nil end
            anchorTo(self, rel, "SetPoint")
        end
        o.SetAllPoints = function(self, rel)
            self._anchors = {}
            anchorTo(self, rel, "SetAllPoints")
        end
        o.ClearAllPoints = function(self) self._anchors = {} end
        o.GetParent = function(self) return self._par or UIParent end
        o.SetParent = function(self, p) self._par = p end
    end
    local cfs = o.CreateFontString
    o.CreateFontString = function(self, nm, ...)
        local c = patch(cfs(self, nm, ...))
        c._par = self
        c._kind = "FontString"
        return c
    end
    local ctx = o.CreateTexture
    o.CreateTexture = function(self, nm, ...)
        local c = patch(ctx(self, nm, ...))
        c._par = self
        c._kind = "Texture"
        return c
    end
    return o
end
CreateFrame = function(objType, nm, parent, ...)
    local f = patch(baseCreate(objType, nm, parent, ...))
    f._par = parent or UIParent
    f._kind = objType
    return f
end

local G2 = login(nil)
local NAV = qm.NAV
local PK = NAV.PK
local T = NAV.TL

local function clickMap(button, opts)
    opts = opts or {}
    host._scripts.hookOnMouseDown(host, button)
    if opts.switchTo then
        mapState.shown = opts.switchTo   -- the stock mouse up opened another map
    end
    if opts.moveBy then
        cursor.x = cursor.x + opts.moveBy
    end
    host._scripts.hookOnMouseUp(host, button)
end
local function fresh()
    PK.ClearAll()
    chatLog = {}
    cursor.x, cursor.y = 500, 400
    keys.shift, keys.ctrl, keys.alt = false, false, false
end
local function lastChat()
    return chatLog[#chatLog] or ""
end
local function esc(p) return (p:gsub("%p", "%%%0")) end
local function has(s, sub) return tostring(s or ""):match(esc(sub)) ~= nil end
local function chatHas(s)
    for _, m in ipairs(chatLog) do
        if has(m, s) then return true end
    end
    return false
end

-- ---------------------------------------------------------------- FR-1: map click
ok(type(host._scripts.hookOnMouseDown) == "function" and type(host._scripts.hookOnMouseUp) == "function",
    "map click: post-hooks on the canvas container (HookScript), nothing replaced")
ok(host._scripts.OnMouseUp == nil and host._scripts.OnMouseDown == nil, "map click: the container's own scripts are not set by Questmeister")
ok(NAV.on("navMapClick") == true, "map click: on by default")

fresh()
keys.shift = true
mapState.shown, mapState.nx, mapState.ny = 1436, 0.42, 0.70
clickMap("LeftButton")
local st = G2.st
ok(PK.chosen == 1 and st ~= nil, "shift + left click starts a guided route (" .. tostring(lastChat()) .. ")")
ok(st and st.stops[#st.stops].map == 1436 and math.abs(st.stops[#st.stops].x - 0.42) < 1e-9 and math.abs(st.stops[#st.stops].y - 0.70) < 1e-9,
    "the route ends at the shown map id and the normalized cursor spot (1436, 0.42, 0.70)")
ok(st and st.stops[#st.stops].verb == "spot", "the stop is a map spot")
ok(chatHas("Go to 42.0, 70.0 in"), "one chat line names the spot: " .. tostring(chatLog[1]))
ok(PK.target and PK.target.stage == "spot" and PK.cands and #PK.cands == 1, "built like a pick: one candidate, drawn by PK.Draw")
ok(PK.barInfo() ~= nil, "the route bar has info for it")
ok(PK.lastSpot and PK.lastSpot.from == 1436, "cross-zone: player in Elwynn, spot in Westfall, routed the same way")

fresh()
clickMap("LeftButton")
ok(PK.chosen == nil and G2.st == nil, "a plain left click does nothing here (stock click only)")
fresh()
keys.shift = true
clickMap("RightButton")
ok(PK.chosen == nil and G2.st == nil, "shift + right click does nothing here")
fresh()
keys.shift, keys.ctrl = true, true
clickMap("LeftButton")
ok(PK.chosen == nil, "shift + ctrl + left click does nothing here")
fresh()
keys.shift, keys.alt = true, true
clickMap("LeftButton")
ok(PK.chosen == nil, "shift + alt + left click does nothing here")
fresh()
keys.shift = true
clickMap("LeftButton", { moveBy = 40 })
ok(PK.chosen == nil, "a shift drag (pan) does nothing here")

-- The map switches between down and up (the stock click opened another map): the down spot counts.
fresh()
keys.shift = true
mapState.shown, mapState.nx, mapState.ny = 1429, 0.40, 0.60
clickMap("LeftButton", { switchTo = 1453 })
st = G2.st
ok(st and st.stops[#st.stops].map == 1429 and math.abs(st.stops[#st.stops].x - 0.40) < 1e-9, "the map and spot are read on mouse down, before the stock click can switch the map")
mapState.shown = 1436

-- Toggle.
fresh()
SlashCmdList.QUESTMEISTER("nav mapclick off")
ok(NAV.on("navMapClick") == false and chatHas("shift-click off"), "/questmeister nav mapclick off")
keys.shift = true
clickMap("LeftButton")
ok(PK.chosen == nil and G2.st == nil, "toggle off: shift + left click does nothing")
SlashCmdList.QUESTMEISTER("nav mapclick on")
keys.shift = true
clickMap("LeftButton")
ok(NAV.on("navMapClick") == true and PK.chosen == 1, "toggle on again: shift + left click routes")
chatLog = {}
SlashCmdList.QUESTMEISTER("nav bogus")
ok(chatHas("mapclick on|off"), "usage text lists mapclick on|off")
chatLog = {}
SlashCmdList.QUESTMEISTER("nav status")
ok(chatHas("map shift-click on"), "nav status shows the map shift-click setting")

-- A continent map: the spot is moved onto the zone map under it.
fresh()
keys.shift = true
local _, wpos = C_Map.GetWorldPosFromMapPos(1436, CreateVector2D(0.5, 0.5))
local _, cpos = C_Map.GetMapPosFromWorldPos(0, wpos, 1415)
mapState.shown, mapState.nx, mapState.ny = 1415, cpos:GetXY()
clickMap("LeftButton")
st = G2.st
ok(st and st.stops[#st.stops].map == 1436 and math.abs(st.stops[#st.stops].x - 0.5) < 1e-6 and math.abs(st.stops[#st.stops].y - 0.5) < 1e-6,
    "continent map: the spot lands on the zone under it (Westfall 50, 50)")
-- No zone under the spot: a short chat line, no route.
fresh()
keys.shift = true
local baseAt = C_Map.GetMapInfoAtPosition
C_Map.GetMapInfoAtPosition = function(m) return { mapID = m, mapType = 2 } end
clickMap("LeftButton")
ok(PK.chosen == nil and chatHas("no zone under that spot"), "continent spot with no zone under it: a short chat line, no route")
C_Map.GetMapInfoAtPosition = baseAt
mapState.shown, mapState.nx, mapState.ny = 1436, 0.42, 0.70

-- Arrival ends the route.
fresh()
keys.shift = true
mapState.shown, mapState.nx, mapState.ny = 1429, 0.43, 0.66
pos.map, pos.mx, pos.my = 1429, 0.42, 0.65
clickMap("LeftButton")
ok(G2.st ~= nil, "same-zone spot started")
pos.mx, pos.my = 0.43, 0.66
G2.Check("test")
ok(G2.st == nil and PK.chosen == nil and chatHas("arrived at Map spot 43.0, 66.0"), "arriving at the spot ends the route and clears it")

-- ---------------------------------------------------------------- FR-2: quest text lookup order

local body, src = T.questTextBody({ questID = 33, title = "Wolves Across the Border" })
ok(src == "log" and has(body, "Kill the wolves that cross") and has(body, "Diseased Timber Wolf slain"),
    "1. quest in the live log: text and objectives from the log (" .. tostring(src) .. ")")
ok(not has(body, "Tough Wolf Meat"), "the log wins over our compiled text for a quest in the log")
logText[2] = nil
local baseObjs = C_QuestLog.GetQuestObjectives
C_QuestLog.GetQuestObjectives = function() return {} end
body, src = T.questTextBody({ questID = 33, title = "Wolves Across the Border" })
ok(src == "Questmeister" and has(body, "Tough Wolf Meat"), "in the log but the log has no text: our compiled objective text next (" .. tostring(src) .. ")")
C_QuestLog.GetQuestObjectives = baseObjs
logText[2] = { "Kill the wolves that cross into Elwynn.", "Kill 8 Diseased Timber Wolves." }
body, src = T.questTextBody({ questID = 997 })
ok(src == "Questmeister" and has(body, "Rare Earth") and has(body, "Denalan"), "2. not in the log: our compiled objective text and name (" .. tostring(src) .. ")")
body, src = T.questTextBody({ questID = 998, title = "Box Quest" })
ok(src == "none" and not has(body, "ForeverDB"), "3. no compiled objective text and no outside lookup: says so (" .. tostring(src) .. ")")
body, src = T.questTextBody({ questID = 999999, title = "Nowhere Quest" })
ok(src == "none" and has(body, "No quest text is available"), "4. no text anywhere: says so (" .. tostring(src) .. ")")
ok(selected == 0, "the quest log selection is put back after reading")

-- ---------------------------------------------------------------- FR-2: shift-click on quest rows
local reader
local function readerShown()
    reader = rawget(_G, "QuestmeisterQuestTextFrame")
    return reader and reader:IsShown()
end
keys.shift = false
ok(T.shiftText("LeftButton", { questID = 33 }) == false, "plain click: no quest text")
keys.shift = true
ok(T.shiftText("RightButton", { questID = 33 }) == false, "shift + right click: no quest text")
keys.ctrl = true
ok(T.shiftText("LeftButton", { questID = 33 }) == false, "shift + ctrl: no quest text")
keys.ctrl = false
ok(T.shiftText("LeftButton", { questID = 999, title = "Outside Only Quest" }) == true and readerShown() and T.lastText.qid == 999,
    "Three Lanes row (any lane): shift + left click shows the text panel")
reader:Hide()
-- A ready turn-in row reads its quest log row.
T.shiftText("LeftButton", { turnin = true, questID = 33, row = { questID = 33, title = "Wolves Across the Border" } })
ok(T.lastText.qid == 33 and T.lastText.src == "log", "a ready turn-in row reads its quest log row")

-- Panel.lua quest log rows.
local rowClicks = 0
local baseRowClick = NAV.OnRowClick
NAV.OnRowClick = function() rowClicks = rowClicks + 1; return true end
reader:Hide()
local menuOpened
local realMenu = qm.OpenSuppressMenu
qm.OpenSuppressMenu = function(rec) menuOpened = rec; return true end
keys.shift, keys.ctrl = true, true
qm.panelRowClick({ questRow = { questID = 998, title = "Box Quest" } }, "LeftButton")
ok(not readerShown() and rowClicks == 0 and menuOpened ~= nil, "quest log row: Ctrl + Shift + left click opens the Suppress menu, no route click")
keys.shift, keys.ctrl = false, false
qm.panelRowClick({ questRow = { questID = 998, title = "Box Quest" } }, "LeftButton")
ok(rowClicks == 1, "quest log row: a plain click is the old row click")
menuOpened = nil
reader:Hide()
qm.panelRowClick({ questRow = { questID = 998, title = "Box Quest" } }, "RightButton")
ok(readerShown() and T.lastText.qid == 998 and menuOpened == nil, "0.2.7.32: quest log row: right-click opens the detail card, no menu")
qm.OpenSuppressMenu = realMenu
NAV.OnRowClick = baseRowClick

-- Lodestar rows.
local LS = NAV.LS
local lsClicks = 0
local baseLsClick = LS.click
LS.click = function() lsClicks = lsClicks + 1 end
local lsRow = rawget(_G, "QuestmeisterLodestarRow1")
if not lsRow and LS.rebuild then
    pcall(LS.rebuild, true)
    lsRow = rawget(_G, "QuestmeisterLodestarRow1")
end
ok(lsRow ~= nil and type(lsRow._scripts.OnClick) == "function", "Lodestar row button exists")
lsRow.entry = { qid = 999, lane = "pick", row = { questID = 999, title = "Outside Only Quest" } }
local lsMenu
local realMenu2 = qm.OpenSuppressMenu
qm.OpenSuppressMenu = function(rec) lsMenu = rec; return true end
reader:Hide()
keys.shift, keys.ctrl = true, true
lsRow._scripts.OnClick(lsRow, "LeftButton")
ok(not readerShown() and lsMenu ~= nil and lsClicks == 0, "Lodestar row: Ctrl + Shift + left click opens the Suppress menu, Three Lanes and the route are not touched")
keys.shift, keys.ctrl = false, false
lsRow._scripts.OnClick(lsRow, "LeftButton")
ok(lsClicks == 1, "Lodestar row: a plain click is the old click")
lsMenu = nil
reader:Hide()
lsRow._scripts.OnClick(lsRow, "RightButton")
ok(readerShown() and T.lastText and T.lastText.qid == 999 and lsMenu == nil and lsClicks == 1, "0.2.7.32: Lodestar row: right-click opens the detail card, no menu")
qm.OpenSuppressMenu = realMenu2
LS.click = baseLsClick
lsRow.entry = nil

-- PickList.lua rows (wrapped from Lanes.lua, PickList.lua itself unchanged).
-- PickList.lua's sort calls its dungeon tag helper before that local is defined (so it looks up a
-- global, older than 0.2.7.4); the stub gives that global so the list can be built here.
local dungeonTag = "questPickDungeonKi" .. "nd"
_G[dungeonTag] = _G[dungeonTag] or function() return nil end
Questmeister.ShowQuestPickList(true)
T.wrapPickButtons()
local pb = rawget(_G, "QuestmeisterQuestPick1")
ok(pb ~= nil and pb.qmTextWrapped and pb.pickRec ~= nil, "pick list row 1 is wrapped")
if pb and pb.pickRec then
    reader:Hide()
    T.lastText = nil
    pickMenu = nil
    local realMenu3 = qm.OpenSuppressMenu
    qm.OpenSuppressMenu = function(rec) pickMenu = rec; return true end
    keys.shift, keys.ctrl = true, true
    pb._scripts.OnClick(pb, "LeftButton")
    ok(not readerShown() and pickMenu ~= nil, "pick list row: Ctrl + Shift + left click opens the Suppress menu for quest " .. tostring(pb.pickRec.questID))
    pickMenu = nil
    reader:Hide()
    pb._scripts.OnClick(pb, "RightButton")
    ok(readerShown() and T.lastText and T.lastText.qid == pb.pickRec.questID and pickMenu == nil, "0.2.7.32: pick list row: right-click opens the detail card")
    keys.shift, keys.ctrl = false, false
    T.lastText = nil
    local okC, errC = pcall(pb._scripts.OnClick, pb, "LeftButton")
    ok(okC and T.lastText == nil, "pick list row: a plain click runs its own click, no text (" .. tostring(errC) .. ")")
end
T.wrapPickButtons()
ok(pb and pb.qmTextWrapped == true, "wrapping twice does not wrap twice")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
io.write("OK mapclick-text\n")

-- 0.2.7.10: repaints with growing and shrinking row counts, collapse and expand.
-- Quest log and pick data are stubbed through readLiveQuestLog and prepareQuestLogGroups.
local logN, pickN = 3, 4
local zones = { "Elwynn Forest", "Westfall", "Duskwood" }
local function mkRow(i, zone, ready)
    return { questID = 1000 + i, title = "Quest " .. i, level = 5 + (i % 10), zone = zone, ready = ready, complete = ready }
end
stubLogN = 3
local zones = { "Elwynn Forest", "Westfall", "Duskwood" }
C_QuestLog.GetNumQuestLogEntries = function() return stubLogN + 1 end
C_QuestLog.GetInfo = function(i)
    if i == 1 then return { isHeader = true, title = "Elwynn Forest" } end
    local k = i - 1
    return { questID = 30 + k, title = "Log Quest " .. k, level = 3 + (k % 8), isHeader = false, isComplete = (k % 3 == 0) or nil }
end

local function poolSummary()
    local out = {}
    for _, key in ipairs({ "pick", "quest", "turn" }) do
        local pool = T.pools and T.pools[key] or {}
        local shown, two = 0, 0
        for _, r in ipairs(pool) do
            if r:IsShown() then shown = shown + 1 end
            if r.qmTwoLine then two = two + 1 end
        end
        out[#out + 1] = key .. "=" .. shown .. "/" .. two
    end
    return table.concat(out, " ")
end

local function headerRows()
    local hs = {}
    for _, key in ipairs({ "pick", "quest", "turn" }) do
        for _, r in ipairs(T.pools and T.pools[key] or {}) do
            if r:IsShown() and r.tlHeader then hs[#hs + 1] = r end
        end
    end
    return hs
end

T.toggle(true)
local steps = {
    { 3, 4, "start" }, { 8, 12, "grow" }, { 2, 1, "shrink" }, { 6, 9, "grow" },
    { 1, 0, "shrink" }, { 5, 7, "grow" }, { 0, 0, "empty log" }, { 4, 2, "mixed" },
}
local function step(logn, pickn, tag)
    stubLogN = logn
    nameRowParts()
    local before = #anchorErrors
    local okp, err = pcall(T.paint)
    local newErr = #anchorErrors - before
    ok(okp and T.lastError == nil, tag .. " log=" .. logn .. " picks=" .. pickn .. ": paint ok (" .. tostring(err) .. " / " .. tostring(T.lastError) .. ") " .. poolSummary())
    ok(newErr == 0, tag .. " log=" .. logn .. " picks=" .. pickn .. ": no anchor cycle (" .. newErr .. ") " .. tostring(anchorErrors[before + 1]))
end
for _, s in ipairs(steps) do step(s[1], s[2], s[3]) end

-- collapse every header, repaint, expand, repaint, across sizes
stubLogN = 7
T.paint()
for round = 1, 3 do
    local hs = headerRows()
    for _, h in ipairs(hs) do
        if h._scripts.OnClick then h._scripts.OnClick(h, "LeftButton") end
    end
    nameRowParts()
    local before = #anchorErrors
    local okp, err = pcall(T.paint)
    ok(okp and T.lastError == nil and #anchorErrors == before, "collapse round " .. round .. ": " .. #hs .. " headers clicked, paint ok, no anchor cycle (" .. tostring(err) .. " / " .. tostring(T.lastError) .. " / " .. tostring(anchorErrors[before + 1]) .. ") " .. poolSummary())
    hs = headerRows()
    for _, h in ipairs(hs) do
        if h._scripts.OnClick then h._scripts.OnClick(h, "LeftButton") end
    end
    before = #anchorErrors
    okp, err = pcall(T.paint)
    ok(okp and T.lastError == nil and #anchorErrors == before, "expand round " .. round .. ": " .. #hs .. " headers clicked, paint ok, no anchor cycle (" .. tostring(err) .. " / " .. tostring(T.lastError) .. " / " .. tostring(anchorErrors[before + 1]) .. ") " .. poolSummary())
    stubLogN = (round % 2 == 0) and 9 or 2
    step(logN, pickN, "after expand")
end

-- direct reuse: a two-line quest row (starred) placed again as a plain row
local r = T.row("quest", 1)
T.twoLineRow(r)
r.star.shownStar = true
r.info:ClearAllPoints()
r.info:SetPoint("LEFT", r.star, "RIGHT", 1, -1)
r.star:ClearAllPoints()
r.star:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -1)
local before = #anchorErrors
local okp, errp = pcall(T.place, r, -10, 22)
ok(okp and #anchorErrors == before, "place reuses a starred two-line row without an anchor cycle (" .. tostring(errp) .. " / " .. tostring(anchorErrors[before + 1]) .. ")")


-- 0.2.7.11: reader layout, meta line, at-a-glance line, progress pill, story.
T.toggle(true)
T.paint()
local panel = T.frame
local l1, l3 = T.lanes.pick, T.lanes.turn
-- record anchors
local anchors = {}
local function track(o)
    if o._tracked then return end
    o._tracked = true
    local sp = o.SetPoint
    o.SetPoint = function(self, pt, rel, relpt, x, y)
        if type(rel) == "number" then x, y, rel, relpt = rel, relpt, nil, nil end
        anchors[self] = anchors[self] or {}
        anchors[self][#anchors[self] + 1] = { pt = pt, rel = rel, relpt = relpt, x = x or 0, y = y or 0 }
        return sp(self, pt, rel, relpt, x, y)
    end
    local cp = o.ClearAllPoints
    o.ClearAllPoints = function(self) anchors[self] = {}; return cp(self) end
end

local PK = NAV.PK
if PK then
    PK.actorPoints = function(by) return {}, names[by] end
end

stubLogN = 4
C_QuestLog.GetNumQuestLogEntries = function() return 5 end
C_QuestLog.GetInfo = function(i)
    if i == 1 then return { isHeader = true, title = "Redridge Mountains" } end
    local ids = { 501, 502, 503, 33 }
    local q = ids[i - 1]
    return { questID = q, title = "Log " .. q, level = 18, isHeader = false, isComplete = (q == 503) or nil }
end
C_QuestLog.GetQuestObjectives = function(qid)
    if qid == 501 then return { { text = "Bellygrub's Tusk: 0/1", type = "item", finished = false, numFulfilled = 0, numRequired = 1 } } end
    if qid == 502 then return { { text = "Wolves slain: 3/8", finished = false, numFulfilled = 3, numRequired = 8 }, { text = "Pelts: 1/2", finished = true, numFulfilled = 1, numRequired = 2 } } end
    if qid == 503 then return { { text = "Bellygrub's Tusk: 1/1", finished = true, numFulfilled = 1, numRequired = 1 } } end
    return {}
end

local function open(row)
    local f = T.reader
    if f then track(f) end
    if f then f:Hide() end
    T.showQuestText(row)
    f = T.reader
    track(f)
    return f
end

-- meta line
local f = open({ questID = 501, title = "Wanted: Bellygrub", level = 18, zone = "Redridge Mountains" })
local meta = f.meta:GetText()
ok(not meta:find("\226\134\146", 1, true), "meta: no arrow glyph (" .. meta .. ")")
ok(meta:find("Redridge Mountains", 1, true) == 1 and meta:find("1,950 XP", 1, true) ~= nil, "meta: zone and XP; NPC names are not in our tables (" .. meta .. ")")
local _, count = meta:gsub("Martie Jainrose", "")
ok(not meta:find("npc:", 1, true), "meta: no raw NPC ids (" .. meta .. ")")

f = open({ questID = 502, title = "Wolves", level = 18, zone = "Elwynn Forest" })
meta = f.meta:GetText()
ok(meta:find("Elwynn Forest", 1, true) ~= nil and not meta:find("npc:", 1, true), "meta: zone shown, no NPC names (" .. meta .. ")")

-- glance
f = open({ questID = 501, title = "Wanted: Bellygrub", level = 18, zone = "Redridge Mountains" })
local g = f.glance:GetText()
-- 0.2.7.32: the summary repeats the objective text, so it is dropped.
ok((g == nil or g == "") and not f.glance:IsShown(), "0.2.7.32: summary that repeats the objective is dropped (" .. tostring(g) .. ")")
-- quest not in log and no finisher: 999
f = open({ questID = 999, title = "Outside Only Quest" })
g = f.glance:GetText()
ok(g ~= nil and not tostring(g):find("turn in to", 1, true), "glance without NPC leaves the turn-in part out (" .. tostring(g) .. ")")
ok(not f.pill:IsShown(), "pill hidden when the quest is not in the log")
local storyHead = f.heads.story
ok(not storyHead or not storyHead.text:IsShown(), "story section hidden: quest descriptions are not compiled")

-- pill
f = open({ questID = 501, title = "Wanted: Bellygrub", level = 18 })
ok(f.pill:IsShown() and f.pill.text:GetText() == "0/1", "pill in log, not complete: " .. tostring(f.pill.text:GetText()))
f = open({ questID = 502, title = "Wolves", level = 18 })
ok(f.pill:IsShown() and f.pill.text:GetText() == "1/2", "pill in log, partly done: " .. tostring(f.pill.text:GetText()))
f = open({ questID = 503, title = "Wanted: Bellygrub", level = 18 })
local cr, cg, cb = nil
ok(f.pill:IsShown() and f.pill.text:GetText() == "1/1", "pill complete: " .. tostring(f.pill.text:GetText()))

-- story hidden
f = open({ questID = 504, title = "No Story" })
storyHead = f.heads.story
ok(not storyHead or not storyHead.text:IsShown(), "story section hidden when there is no story text")

-- layout: stays inside the lanes rectangle
local function lanesRect()
    local lw = 3 * T.COLW + 2 * T.GAP
    local lh = (panel:GetHeight() or T.H) + T.TOP - T.FOOT
    return lw, lh
end
local function checkInside(tag)
    local lw, lh = lanesRect()
    local a = anchors[f] and anchors[f][#anchors[f]]
    local w, h = f:GetWidth(), f:GetHeight()
    local cx = a and a.x
    local cy = a and (-a.y)
    local inside = a and a.rel == l1 and cx - w / 2 >= -0.01 and cx + w / 2 <= lw + 0.01 and cy - h / 2 >= -0.01 and cy + h / 2 <= lh + 0.01
    local centred = a and math.abs(cx - lw / 2) < 0.01 and math.abs(cy - lh / 2) < 0.01
    ok(inside and centred, tag .. ": reader inside lanes and centred (w=" .. w .. " h=" .. h .. " lanes " .. lw .. "x" .. lh .. ", parent panel=" .. tostring(f:GetParent() == panel) .. ")")
    return w, h, lw, lh
end
l1.GetHeight = function() return (panel:GetHeight() or T.H) + T.TOP - T.FOOT end
f = open({ questID = 501, title = "Wanted: Bellygrub", level = 18 })
local w = checkInside("default frame")
ok(w == 480, "width clamp max 480 (" .. tostring(w) .. ")")
ok(f:GetParent() == panel, "reader parented to the Questmeister frame")
ok(T.rdOverlay and T.rdOverlay:IsShown(), "lanes dimmed while the reader is open")

-- pretend narrower lanes by changing the column width used for the lanes size
local oldCOLW = T.COLW
T.COLW = 200   -- lanes 622, x0.62 = 386 -> clamp 400
T.layoutReader(T.lastText.data)
w = f:GetWidth()
ok(w == 400, "width clamp min 400 (" .. tostring(w) .. ")")
T.COLW = 230   -- lanes 712, x0.62 = 441.4 -> 441
T.layoutReader(T.lastText.data)
w = f:GetWidth()
ok(w == 441, "width scales with lanes (" .. tostring(w) .. ")")
T.COLW = oldCOLW

-- frame sizes
for _, hgt in ipairs({ 570, 528, 700 }) do
    panel:SetHeight(hgt)
    f = open({ questID = 501, title = "Wanted: Bellygrub", level = 18 })
    checkInside("panel height " .. hgt)
end
panel:SetHeight(T.H)

-- height cap and scrolling: long story
local long = {}
for i = 1, 60 do long[i] = "Paragraph " .. i .. " of a very long story." end
logText[2] = { table.concat(long, "\n"), "Bellygrub Tusk" }
local realSH = nil
f = open({ questID = 501, title = "Wanted: Bellygrub" })
local _, lanesH = lanesRect()
ok(f:GetHeight() <= lanesH - 24 + 0.01, "height capped at lanes height minus 24 (h=" .. f:GetHeight() .. ", lanes " .. lanesH .. ")")
ok(f.rdWantH and f.rdWantH > f.rdMaxH, "content taller than the cap (want " .. tostring(f.rdWantH) .. ")")
local range = T.rdScrollRange()
ok(range > 0, "body can scroll when capped (range " .. tostring(range) .. ")")
f.scroll.SetVerticalScroll = function(self, v) self._vs = v end
f.scroll.GetVerticalScroll = function(self) return self._vs or 0 end
local wheel = f.scroll._scripts.OnMouseWheel
if wheel then wheel(f.scroll, -1) end
ok((f.scroll:GetVerticalScroll() or 0) > 0 or range == 0, "mouse wheel scrolls the body (" .. tostring(f.scroll:GetVerticalScroll()) .. ")")


-- 0.2.7.13.1: endgame pathing. The final approach (last road node to the goal), the walk onto the
-- roads and any straight walk must not cross a cliff face of the terrain mask, and the guide must not
-- jump ahead to the goal over a ridge. Redridge (1433) and the other graph zones, real terrain data.
local G = NAV.G
local gated = G.blocked ~= nil
assert(G.crossing, "the terrain gate is part of Guide.lua")
-- One judge for both builds: the 0.2.7.13.1 rule (a cliff face that runs on 8 yd or more along the walk).
local function judge(a, b)
    if not (G.world(a) and G.world(b)) or a.wi ~= b.wi then return "unknown" end
    if G.cliffAt(a.wi, a.wx, a.wy) or G.cliffAt(b.wi, b.wx, b.wy) then return "unknown" end
    local dx, dy = b.wx - a.wx, b.wy - a.wy
    local d = math.sqrt(dx * dx + dy * dy)
    if d <= 12 then return "ok" end
    local n = math.max(1, math.ceil((d - 12) / 2))
    local stepLen, run = (d - 12) / n, 0
    for i = 0, n do
        local t = (6 + (d - 12) * i / n) / d
        if G.cliffAt(a.wi, a.wx + dx * t, a.wy + dy * t) then
            run = run + stepLen
            if run >= 8 then return "cliff" end
        else
            run = 0
        end
    end
    return "ok"
end
if G.terrain then G.terrain() end
ok(G.terrain and G.terrain() ~= nil, "terrain mask loads and passes the map to world check")
local blockedHook = G.blocked
if not gated then G.blocked = nil end   -- the old planner never saw it

local function pt(m, x, y) return { map = m, x = x, y = y } end
local function badLegs(from, path)
    local bad, prev = {}, from
    for i, p in ipairs(path) do
        local offRoad = (i == 1) or p.stop
        if offRoad and judge(prev, p) == "cliff" then
            bad[#bad + 1] = i
        end
        prev = p
    end
    return bad
end

local zones = { 1433, 1431, 1429, 1436, 1432, 1437, 1426 }
local total, crossings, perZone, walledCount = 0, 0, {}, 0
local example
for _, m in ipairs(zones) do
    local nodes = {}
    for _, n in ipairs(G.graph().list) do
        if n.map == m then nodes[#nodes + 1] = n end
    end
    perZone[m] = 0
    for si = 1, #nodes, math.max(1, math.floor(#nodes / 6)) do
        local s = nodes[si]
        local from = pt(m, s.x + 0.004, s.y + 0.004)
        for gx = 0.1, 0.9, 0.1 do
            for gy = 0.1, 0.9, 0.1 do
                local goal = pt(m, gx, gy)
                G.world(goal)
                if goal.wx then
                    local path, how = G.plan(from, goal)
                    total = total + 1
                    local bad = badLegs(from, path)
                    -- A goal (or start) that no road node of its zone reaches by a clear straight walk is
                    -- walled in on the mask (a peak, a ledge): no route can avoid a cliff there. Counted apart.
                    local walled = false
                    if gated then
                        local _, fe = G.near(goal, from, true)
                        local _, fs = G.near(from, goal, true)
                        walled = fe == true or fs == true
                    else
                        G.blocked = blockedHook
                        local _, fe = G.near and pcall(function() end)
                        walled = (function()
                            for _, p0 in ipairs({ goal, from }) do
                                local any = false
                                for _, n in ipairs(G.graph().list) do
                                    if n.map == m then
                                        local dd = G.yards(p0, n)
                                        if dd and dd <= G.ENTRY_MAX and judge(p0, n) ~= "cliff" then any = true break end
                                    end
                                end
                                if not any then return true end
                            end
                            return false
                        end)()
                        G.blocked = nil
                    end
                    if walled then
                        walledCount = walledCount + 1
                    elseif #bad > 0 then
                        crossings = crossings + 1
                        perZone[m] = perZone[m] + 1
                        if not example and m == 1433 then
                            example = string.format("from %.3f,%.3f to %.2f,%.2f via %s, %d points, leg %d", from.x, from.y, gx, gy, how, #path, bad[1])
                        end
                    end
                end
            end
        end
    end
end
local zs = {}
for _, m in ipairs(zones) do zs[#zs + 1] = m .. "=" .. perZone[m] end
io.write("ENDGAME plans=", total, " walled in on the mask=", walledCount, " cliff crossings=", crossings, " (", table.concat(zs, " "), ")\n")
if example then io.write("ENDGAME first Redridge crossing: ", example, "\n") end
ok(total > 500, "plans were made over the grid (" .. total .. ")")
ok(perZone[1433] == 0, "Redridge: no off-road leg crosses a cliff face (" .. perZone[1433] .. ")")
ok(crossings == 0, "all graph zones: no off-road leg crosses a cliff face (" .. crossings .. ")")

-- The guide does not jump ahead to the goal over a ridge: a road path whose goal is nearer in a
-- straight line than the next road node.
G.blocked = blockedHook
local jumpCase
for _, m in ipairs({ 1433, 1431, 1437, 1426 }) do
    for _, n in ipairs(G.graph().list) do
        if jumpCase then break end
        if n.map == m then
            for gx = 0.05, 0.95, 0.05 do
                if jumpCase then break end
                for gy = 0.05, 0.95, 0.05 do
                    local here = pt(m, n.x, n.y); G.world(here)
                    local goal = { map = m, x = gx, y = gy, stop = true, title = "Goal" }; G.world(goal)
                    local dg = G.yards(here, goal)
                    if dg and dg > 80 and dg < 300 and judge(here, goal) == "cliff" then
                        for _, e in ipairs(G.graph().adj[n]) do
                            local dn = G.yards(here, e.to)
                            if dn and dn > dg + 40 and judge(e.to, goal) ~= "cliff" and judge(here, e.to) ~= "cliff" then
                                jumpCase = { here = here, node = e.to, goal = goal }
                                break
                            end
                        end
                    end
                    if jumpCase then break end
                end
            end
        end
    end
end
ok(jumpCase ~= nil, "a skip-ahead case over a ridge was built from the road data")
if jumpCase then
    local c = jumpCase
    pos.map, pos.mx, pos.my = c.here.map, c.here.x, c.here.y
    G.st = { qid = 1, num = 1, idx = 1, inst = c.here.wi,
        stops = { { map = c.goal.map, x = c.goal.x, y = c.goal.y, title = "Goal", verb = "turnin" } },
        path = { { map = c.node.map, x = c.node.x, y = c.node.y, wx = c.node.wx, wy = c.node.wy, wi = c.node.wi }, c.goal },
        pi = 1, how = "roads" }
    local hp = NAV.playerPos(); if hp then G.world(hp) end
    io.write("ENDGAME skip setup here=", tostring(hp and hp.map), " ", tostring(hp and hp.x), " dNode=", tostring(hp and G.yards(hp, G.st.path[1])), " dGoal=", tostring(hp and G.yards(hp, c.goal)), "\n")
    local stray = G.STRAY_YARDS
    G.STRAY_YARDS = 1e9   -- no replan: look at the skip-ahead alone
    local okc, err = pcall(G.Check, "test")
    G.STRAY_YARDS = stray
    io.write("ENDGAME skip case map ", c.here.map, " here ", string.format("%.3f,%.3f", c.here.x, c.here.y), " pi after Check=", tostring(G.st and G.st.pi), " ", okc and "" or tostring(err), "\n")
    local tgt = G.st and G.st.path and G.st.path[G.st.pi]
    local v = tgt and judge(hp, tgt)
    io.write("ENDGAME skip target ", tostring(tgt and tgt.stop and "goal" or "road node"), " walk ", tostring(v), " how ", tostring(G.st and G.st.how), "\n")
    ok(okc and tgt ~= nil and v ~= "cliff", "after a check the guide's next point is not over a ridge (" .. tostring(v) .. ")")
    G.st = nil
end
if not gated then G.blocked = nil end


-- ===== 0.2.7.32: click swap additions and detail pane rules =====
do
    local hint = "Right-click: details · Shift-click: pick · Ctrl-Shift-click: hide"
    local chatOpen = false
    local inserted = {}
    ChatEdit_GetActiveWindow = function() if chatOpen then return { IsShown = function() return true end } end return nil end
    ChatEdit_InsertLink = function(link) inserted[#inserted + 1] = link; return true end
    local menus = {}
    local realMenu4 = qm.OpenSuppressMenu
    qm.OpenSuppressMenu = function(rec) menus[#menus + 1] = rec; return true end

    -- helper: shift + left on a click function
    local function shiftLeft(fn) keys.shift = true; keys.ctrl = false; fn(); keys.shift = false end
    local function ctrlShiftLeft(fn) keys.shift = true; keys.ctrl = true; fn(); keys.shift = false; keys.ctrl = false end

    -- Three Lanes rows
    for _, lane in ipairs({ "pick", "quest" }) do
        local r = T.row(lane, 1)
        local function arm()
            r.tlHeader = nil
            r.questRow = { questID = 501, title = "Wanted: Bellygrub", level = 18 }
        end
        menus = {}; inserted = {}; chatOpen = false; reader:Hide()
        arm()
        ctrlShiftLeft(function() r:GetScript("OnClick")(r, "LeftButton") end)
        ok(#menus == 1 and not readerShown(), "Three Lanes " .. lane .. " row: Ctrl-Shift-click hides (Suppress menu), chat closed")
        menus = {}; inserted = {}; chatOpen = false; reader:Hide()
        arm()
        shiftLeft(function() r:GetScript("OnClick")(r, "LeftButton") end)
        ok(#menus == 0 and not readerShown(), "Three Lanes " .. lane .. " row: Shift-click picks and does not hide, chat closed")
        menus = {}; inserted = {}; chatOpen = true; reader:Hide()
        arm()
        shiftLeft(function() r:GetScript("OnClick")(r, "LeftButton") end)
        ok(#menus == 0 and #inserted == 1 and tostring(inserted[1]):find("501", 1, true) ~= nil and not readerShown(),
            "Three Lanes " .. lane .. " row: Shift-click with chat open links the quest, does not hide")
        chatOpen = false
    end

    -- Lodestar row
    if lsRow then
        lsRow.entry = { qid = 501, lane = "quest", row = { questID = 501, title = "Wanted: Bellygrub", level = 18 } }
        menus = {}; inserted = {}; chatOpen = false; reader:Hide()
        ctrlShiftLeft(function() lsRow._scripts.OnClick(lsRow, "LeftButton") end)
        ok(#menus == 1 and not readerShown(), "Lodestar row: Ctrl-Shift-click hides, chat closed")
        menus = {}; inserted = {}; chatOpen = true; reader:Hide()
        shiftLeft(function() lsRow._scripts.OnClick(lsRow, "LeftButton") end)
        ok(#menus == 0 and #inserted == 1 and not readerShown(), "Lodestar row: Shift-click with chat open links the quest, does not hide")
        chatOpen = false
        lsRow.entry = nil
    end

    -- Lodestar hero
    local hero = rawget(_G, "QuestmeisterLodestarHero")
    if not hero and LS.hero then hero = LS.hero end
    local heroClick = hero and (hero._scripts.OnClick or (hero.GetScript and hero:GetScript("OnClick")))
    ok(type(heroClick) == "function", "0.2.7.32: Lodestar hero has a click handler")
    if type(heroClick) == "function" then
        local savedEntry = hero.entry
        hero.entry = { qid = 501, lane = "quest", row = { questID = 501, title = "Wanted: Bellygrub", level = 18 } }
        menus = {}; reader:Hide(); heroClick(hero, "RightButton")
        ok(readerShown() and T.lastText and T.lastText.qid == 501 and #menus == 0, "0.2.7.32: Lodestar hero: right-click opens the detail card, no menu")
        menus = {}; inserted = {}; chatOpen = false; reader:Hide()
        ctrlShiftLeft(function() heroClick(hero, "LeftButton") end)
        ok(#menus == 1 and not readerShown(), "Lodestar hero: Ctrl-Shift-click hides, chat closed")
        menus = {}; inserted = {}; chatOpen = true; reader:Hide()
        shiftLeft(function() heroClick(hero, "LeftButton") end)
        ok(#menus == 0 and #inserted == 1 and not readerShown(), "Lodestar hero: Shift-click with chat open links the quest, does not hide")
        chatOpen = false
        hero.entry = savedEntry
    end

    -- panel quest log row
    NAV.OnRowClick = function() return true end
    menus = {}; inserted = {}; chatOpen = true; reader:Hide()
    shiftLeft(function() qm.panelRowClick({ questRow = { questID = 501, title = "Wanted: Bellygrub" } }, "LeftButton") end)
    ok(#menus == 0 and #inserted == 1, "0.2.7.32: quest log row: shift-click with chat open links the quest, does not hide")
    chatOpen = false

    -- pick list row
    if pb and pb.pickRec then
        menus = {}; inserted = {}; chatOpen = true; reader:Hide()
        shiftLeft(function() pb._scripts.OnClick(pb, "LeftButton") end)
        ok(#menus == 0 and #inserted == 1, "0.2.7.32: pick list row: shift-click with chat open links the quest, does not hide")
        chatOpen = false
    end
    qm.OpenSuppressMenu = realMenu4
    ChatEdit_GetActiveWindow = nil
    ChatEdit_InsertLink = nil

    -- hint text exactly
    local lanesSrc = io.open(REPO .. "/Questmeister/Lanes.lua"):read("*a")
    local lsSrc = io.open(REPO .. "/Questmeister/Lodestar.lua"):read("*a")
    local function countPlain(s, sub) local n, i = 0, 1; while true do local a = s:find(sub, i, true); if not a then return n end; n = n + 1; i = a + 1 end end
    local n1, n2 = countPlain(lanesSrc, hint), countPlain(lsSrc, hint)
    ok(n1 >= 1 and n2 >= 1, "tooltip hint reads exactly 'Right-click: details \194\183 Shift-click: pick \194\183 Ctrl-Shift-click: hide' (Lanes " .. n1 .. ", Lodestar " .. n2 .. ")")
    ok(not lanesSrc:find("Shift%-click: read the full quest text") and not lsSrc:find("Shift%-click: read the full quest text")
        and not lsSrc:find("Right%-click: suppress"), "0.2.7.32: old click hints are gone")
    local f = open({ questID = 501, title = "Wanted: Bellygrub", level = 18, zone = "Redridge Mountains" })
    ok(tostring(f.foot:GetText()):find("Right-click another quest to switch", 1, true) ~= nil, "0.2.7.32: footer says Right-click another quest to switch")

    local pts = {}
    local function record(o)
        if pts[o] then return end
        pts[o] = {}
        local sp, cp = o.SetPoint, o.ClearAllPoints
        o.SetPoint = function(self, pt, rel, relpt, x, y)
            if type(rel) == "number" then x, y, rel, relpt = rel, relpt, nil, nil end
            pts[o][#pts[o] + 1] = { pt = pt, rel = rel, relpt = relpt, x = x or 0, y = y or 0 }
            return sp(self, pt, rel, relpt, x, y)
        end
        o.ClearAllPoints = function(self) pts[o] = {}; return cp(self) end
    end
    record(f.src); record(f.meta); record(f.scroll); record(f.glance)
    T.rdLayoutHeader()
    -- detail pane: Quest log tag left of the progress box, centred with it
    local a = pts[f.src] or {}
    local last = a[#a]
    ok(f.pill:IsShown() and last and last.pt == "RIGHT" and last.rel == f.pill and last.relpt == "LEFT", "0.2.7.32: Quest log tag sits left of the progress box, centred (" .. tostring(last and last.relpt) .. ")")
    local ma = pts[f.meta] or {}
    local rightToFrame = false
    for _, p in ipairs(ma) do if p.pt == "RIGHT" and p.rel == f then rightToFrame = true end end
    ok(rightToFrame, "0.2.7.32: meta line runs to the panel's inner right edge")

    -- meta truncation only at the inner edge, UTF-8 safe
    local oldW, oldSW = f.GetWidth, f.meta.GetStringWidth
    f.metaFull = "Dún Morogh · Magistrate Solomon · General Marcus Jonathan of Stormwind"
    f.GetWidth = function() return 160 end
    f.meta.GetStringWidth = function(self) return #tostring(self:GetText() or "") * 6 end
    T.rdFitMeta()
    local cut = tostring(f.meta:GetText())
    local validUtf8 = true
    local i = 1
    while i <= #cut do
        local b = cut:byte(i)
        local n = (b < 128 and 1) or (b >= 192 and b < 224 and 2) or (b >= 224 and b < 240 and 3) or (b >= 240 and 4) or 0
        if n == 0 then validUtf8 = false; break end
        for k = 1, n - 1 do local c = cut:byte(i + k); if not c or c < 128 or c >= 192 then validUtf8 = false end end
        i = i + n
    end
    ok(cut:sub(-3) == "..." and #cut * 6 <= 160 and validUtf8, "0.2.7.32: meta line cut with ... only past the inner edge, UTF-8 whole (" .. cut .. ")")
    f.GetWidth = function() return 2000 end
    T.rdFitMeta()
    ok(f.meta:GetText() == f.metaFull, "0.2.7.32: meta line not cut when it fits")
    f.GetWidth, f.meta.GetStringWidth = oldW, oldSW

    -- summary rule
    ok(T.rdSummaryRepeats({ objectives = { { text = "Report delivered: 0/1" } } }, "  report   DELIVERED · turn in to X") == true, "0.2.7.32: summary containing the objective (case, spaces) is a repeat")
    ok(T.rdSummaryRepeats({ objectives = { { text = "Bellygrub's Tusk: 0/1" } } }, "Find the missing ledger") == false, "0.2.7.32: a different summary is kept")

    -- multi-line summary: stacked by measured height
    f = open({ questID = 504, title = "Outside Only Quest" })
    f.glance:SetText("Speak with the king about the report from Lakeshire and bring back his answer, then ride north to the keep.")
    f.glance:Show()
    record(f.glance); record(f.scroll)
    local gShown = f.glance:IsShown()
    local gh1 = f.glance.GetStringHeight
    f.glance.GetStringHeight = function() return 14 end
    T.rdLayoutHeader()
    local function topOf(o) for _, q in ipairs(pts[o] or {}) do if q.pt == "TOPLEFT" then return q end end end
    local top1 = topOf(f.scroll)
    f.glance.GetStringHeight = function() return 56 end
    T.rdLayoutHeader()
    local top2 = topOf(f.scroll)
    f.glance.GetStringHeight = gh1
    ok(gShown and top1 and top2 and math.abs((top1.y - top2.y) - 42) < 0.01,
        "0.2.7.32: a multi-line summary moves the body down by its measured height (" .. tostring(top1 and top1.y) .. " -> " .. tostring(top2 and top2.y) .. ")")
    local ga = (pts[f.glance] or {})
    local gTop
    for _, p in ipairs(ga) do if p.pt == "TOPLEFT" then gTop = p end end
    local metaBottom = nil
    ok(gTop ~= nil, "0.2.7.32: summary anchored from the top")

    -- Turn-in label
    local function turnText(qid) local ff = open({ questID = qid, title = "Q" .. qid, level = 18 }); return ff.turn and tostring(ff.turn:GetText() or "") or "" end
    local t501 = turnText(501)
    ok(t501:sub(1, 10) == "Return to ", "0.2.7.32: same giver and turn-in NPC: Return to (" .. t501 .. ")")
    local oldAP = PK.actorPoints
    PK.actorPoints = function(by) if by == 502 then return {}, "Magistrate Solomon" end return oldAP(by) end
    local t502 = turnText(502)
    PK.actorPoints = oldAP
    ok(t502 ~= "" and not t502:find("npc:", 1, true), "0.2.7.32: turn-in label without NPC names (" .. t502 .. ")")
end

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
