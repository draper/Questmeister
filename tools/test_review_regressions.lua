-- Review regressions for explicit player routes.
-- Usage: lua5.1 tools/test_review_regressions.lua <repo>   (repo holds Questmeister/)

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
-- hooksecurefunc as the client does it: the original runs, then the hook, same arguments.
function hooksecurefunc(t, name, fn)
    if type(t) == "string" then
        t, name, fn = _G, t, name
    end
    local orig = t[name]
    if type(orig) ~= "function" then
        error("hooksecurefunc: " .. tostring(name) .. " is not a function")
    end
    t[name] = function(...)
        local r = { orig(...) }
        fn(...)
        return unpack(r)
    end
end
local host = CreateFrame("ScrollFrame", "WorldMapScrollStub")
host.OnMouseDown = function() end   -- Blizzard's mixin methods on the container
host.OnMouseUp = function() end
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
local baseCreate = CreateFrame
local extra = { "SetToplevel", "SetScrollChild", "EnableMouseWheel", "SetJustifyV", "SetJustifyH", "SetWordWrap",
    "StartMoving", "StopMovingOrSizing", "Raise", "SetMaxLines", "SetVerticalScroll", "SetTextColor", "SetFont", "SetFontObject",
    "LockHighlight", "UnlockHighlight", "Enable", "Disable", "SetEnabled", "SetAlpha" }
local function patch(o)
    for _, m in ipairs(extra) do
        if o[m] == nil then o[m] = dummy end
    end
    local cfs = o.CreateFontString
    o.CreateFontString = function(...) return patch(cfs(...)) end
    return o
end
CreateFrame = function(...) return patch(baseCreate(...)) end

local G2 = login(nil)
local NAV = qm.NAV
local PK = NAV.PK
local T = NAV.TL

-- One press and release the way the client delivers them: the container's script runs the mixin method
-- (hooked by hooksecurefunc), then the HookScript hooks run. opts.path = "method" or "script" fires one only.
local function clickMap(button, opts)
    opts = opts or {}
    advance(1)
    if opts.path ~= "script" then host.OnMouseDown(host, button) end
    if opts.path ~= "method" then host._scripts.hookOnMouseDown(host, button) end
    if opts.switchTo then
        mapState.shown = opts.switchTo   -- the stock mouse up opened another map
    end
    if opts.moveBy then
        cursor.x = cursor.x + opts.moveBy
    end
    if opts.path ~= "script" then host.OnMouseUp(host, button) end
    if opts.path ~= "method" then host._scripts.hookOnMouseUp(host, button) end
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
ok(PK.clickStat.how == "scripts + methods" and PK.clickHost == host, "map click: attached by script hooks and method hooks (" .. tostring(PK.clickStat.how) .. ")")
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

-- 0.2.7.5: the same press seen by both hooks routes once; either hook alone works.
fresh()
keys.shift = true
mapState.shown, mapState.nx, mapState.ny = 1436, 0.30, 0.40
local routedBefore = PK.clickStat.routed
clickMap("LeftButton")
ok(PK.clickStat.routed == routedBefore + 1 and PK.chosen == 1, "both hooks on one click: one route")
ok(not chatHas("hold Shift before pressing"), "both hooks on one click: no stray hint line")
fresh()
keys.shift = true
clickMap("LeftButton", { path = "script" })
ok(PK.chosen == 1, "script hooks alone start a route")
fresh()
keys.shift = true
clickMap("LeftButton", { path = "method" })
ok(PK.chosen == 1, "method hooks alone start a route")

-- Shift pressed after the button went down: a visible hint, no route.
fresh()
advance(1)
host.OnMouseDown(host, "LeftButton")
host._scripts.hookOnMouseDown(host, "LeftButton")
keys.shift = true
host.OnMouseUp(host, "LeftButton")
host._scripts.hookOnMouseUp(host, "LeftButton")
ok(PK.chosen == nil and chatHas("hold Shift before pressing"), "shift pressed late: a chat hint, no route")
local hints = 0
for _, m in ipairs(chatLog) do if has(m, "hold Shift before pressing") then hints = hints + 1 end end
ok(hints == 1, "shift pressed late: the hint prints once per release, not once per hook")
-- A drag says so.
fresh()
keys.shift = true
clickMap("LeftButton", { moveBy = 40 })
ok(PK.chosen == nil and chatHas("counts as a drag"), "a shift drag prints a short line")
-- Status line and test command.
fresh()
SlashCmdList.QUESTMEISTER("nav mapclick")
ok(chatHas("attached to") and chatHas("scripts + methods") and chatHas("routes started"), "nav mapclick prints what is hooked and what was seen: " .. tostring(chatLog[#chatLog]))
fresh()
mapState.shown = 1436
SlashCmdList.QUESTMEISTER("nav mapclick test")
st = G2.st
ok(PK.chosen == 1 and st and st.stops[#st.stops].map == 1436 and math.abs(st.stops[#st.stops].x - 0.5) < 1e-9, "nav mapclick test routes to the middle of the shown map without a click")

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

-- ---------------------------------------------------------------- quest text lookup order
-- Shift + left click on a row opens the Suppress menu now and right click opens the details card, so
-- only the text lookup order is checked here: the live log first, then our own tables, then a plain note.
local body, src = T.questTextBody({ questID = 33, title = "Wolves Across the Border" })
ok(src == "log" and has(body, "Kill the wolves that cross") and has(body, "Diseased Timber Wolf slain"),
    "quest in the live log: text and objectives from the log (" .. tostring(src) .. ")")
body, src = T.questTextBody({ questID = 9999999, title = "Nowhere Quest" })
ok(src == "none" and has(body, "No quest text is available"), "no text anywhere: says so (" .. tostring(src) .. ")")
ok(selected == 0, "the quest log selection is put back after reading")

-- ---------------------------------------------------------------- the container shows up late
local keepHost = WorldMapFrame.ScrollContainer
WorldMapFrame.ScrollContainer, WorldMapFrame.GetCanvasContainer = nil, nil
local G3 = login(nil)
local PK3 = qm.NAV.PK
ok(PK3.clickHost == nil and has(PK3.ClickStatus(), "not attached yet"), "no container at load: status says not attached yet")
WorldMapFrame.ScrollContainer = keepHost
WorldMapFrame.GetCanvasContainer = function() return keepHost end
advance(2.1)
ok(PK3.clickHost == keepHost, "the container appears later: the retry timer attaches the hooks")

-- Slash dispatch regression (0.2.7.5): strtrim(msg:gsub(...)) passed gsub's count as strtrim's
-- chars argument, so the leading space was never trimmed and "nav mapclick test" reached
-- G.Command as " mapclick test" and fell through to the usage list. The stub now trims like WoW.
ok(strtrim("  a b  ") == "a b", "strtrim stub: no chars trims whitespace")
ok(strtrim(" x ", 2) == " x ", "strtrim stub: a number is the chars to trim, as in WoW, so whitespace stays")
ok(strtrim("xxhixx", "x") == "hi", "strtrim stub: chars given are trimmed")
do
    local Gx = qm.NAV.G
    local seen = {}
    local keep = { Gx.Command, Gx.NpcCommand, Gx.RecordCommand, qm.ZF.zoneFeedExplain }
    Gx.Command = function(a) seen.nav = a end
    Gx.NpcCommand = function(a) seen.npcs = a end
    Gx.RecordCommand = function(a) seen.navrec = a end
    qm.ZF.zoneFeedExplain = function(q) seen.why = q end
    SlashCmdList.QUESTMEISTER("nav mapclick test")
    ok(seen.nav == "mapclick test", "slash: 'nav mapclick test' reaches G.Command as 'mapclick test' (got " .. tostring(seen.nav) .. ")")
    SlashCmdList.QUESTMEISTER("nav status")
    ok(seen.nav == "status", "slash: 'nav status' reaches G.Command as 'status' (got " .. tostring(seen.nav) .. ")")
    SlashCmdList.QUESTMEISTER("feed why 12")
    ok(seen.why == 12, "slash: 'feed why 12' reaches zoneFeedExplain as 12 (got " .. tostring(seen.why) .. ")")
    SlashCmdList.QUESTMEISTER("npcs clear")
    ok(seen.npcs == "clear", "slash: 'npcs clear' reaches G.NpcCommand as 'clear' (got " .. tostring(seen.npcs) .. ")")
    SlashCmdList.QUESTMEISTER("navrec on")
    ok(seen.navrec == "on", "slash: 'navrec on' reaches G.RecordCommand as 'on' (got " .. tostring(seen.navrec) .. ")")
    Gx.Command, Gx.NpcCommand, Gx.RecordCommand, qm.ZF.zoneFeedExplain = keep[1], keep[2], keep[3], keep[4]
end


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
        ok(isSpot(), label .. ": /qm nav 21 81 routes to the map spot (dest " .. tostring(dest()) .. ")")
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


-- Regression checks for the review of the explicit-route change.
local function depth() return qm.NAV.explicitNavDepth or 0 end

-- 1. A route call that errors inside a caller's pcall must not leave the
-- explicit-route depth raised.
fresh(nil)
guideOn()
do
    local G = qm.NAV.G
    local orig = G.Start
    G.Start = function() error("forced route error", 0) end
    local okc = pcall(Questmeister.RouteTo, 1443, 0.5, 0.5, "Broken")
    G.Start = orig
    ok(not okc, "error: the forced route error is raised to the caller")
end
ok(depth() == 0, "error: explicit route depth is back to 0 after a swallowed error (depth " .. tostring(depth()) .. ")")
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
ok(isSpot() and qm.NAV.explicitNav, "error: a later /qm nav is still marked explicit (dest " .. tostring(dest()) .. ", explicit " .. tostring(qm.NAV.explicitNav) .. ")")
fire("PLAYER_ENTERING_WORLD", false, false)
advance(1, 5)
ok(isSpot(), "error: that explicit route survives PLAYER_ENTERING_WORLD (dest " .. tostring(dest()) .. ")")
qm.NAV.PK.Clear()
advance(1, 5)
ok(dest() ~= nil and not isSpot() and qm.GuideMe.guiding, "error: Guide me resumes after the explicit route is cleared (dest " .. tostring(dest()) .. ")")

-- Same for a pin click that errors.
fresh(nil)
guideOn()
do
    local PK = qm.NAV.PK
    local orig = PK.Pick
    PK.Pick = function() error("forced pin error", 0) end
    pcall(PK.RouteToSpot, 1443, 0.5, 0.5)
    PK.Pick = orig
end
ok(depth() == 0, "error: explicit route depth is back to 0 after a pin click error (depth " .. tostring(depth()) .. ")")

-- 2. Twinmap shows the explicit route, including after PLAYER_ENTERING_WORLD.
local sent = {}
local function rsurf()
    return { SetAvailable = function() end, IsShown = function() return false end, Update = function() return true end, Set = function() return true end, Changed = function() end }
end
local twinRoute = { v1 = {
    version = 2,
    Has = function() return true end,
    IsConnected = function() return true end,
    Register = function() return {
        Panel = function() return rsurf() end, Guide = function() return rsurf() end, Marks = function() return rsurf() end, Feed = function() return rsurf() end,
        Route = function(_, spec)
            if spec == nil then
                sent[#sent + 1] = "clear"
            else
                local t = {}
                for _, s in ipairs(spec.stops or {}) do t[#t + 1] = tostring(s.title) end
                sent[#sent + 1] = "set:" .. table.concat(t, "|")
            end
            return true
        end,
        ClearRoute = function() sent[#sent + 1] = "clear" return true end,
    } end,
    On = function() end,
} }
local function lastSent() return sent[#sent] or "nothing" end
local function sentSpot()
    local l = lastSent()
    return l:find("Map spot 21.0, 81.0", 1, true) ~= nil and l:find("MacKreel", 1, true) == nil
end
fresh(twinRoute)
guideOn()
sent = {}
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
ok(sentSpot(), "Twinmap route: starting the explicit route sends the map spot to Twinmap (sent " .. lastSent() .. ")")
sent = {}
fire("PLAYER_ENTERING_WORLD", false, false)
advance(1, 5)
ok(isSpot(), "Twinmap route: the game still guides to the map spot after PLAYER_ENTERING_WORLD (dest " .. tostring(dest()) .. ")")
ok(lastSent() == "nothing" or sentSpot(), "Twinmap route: PLAYER_ENTERING_WORLD does not send the Guide me trip to Twinmap (sent " .. lastSent() .. ")")
ok(sentSpot() or (function() for _, s in ipairs(sent) do if s:find("MacKreel", 1, true) then return false end end return true end)(), "Twinmap route: no Guide me trip is sent while the explicit route is active")
sent = {}
qm.NAV.PK.Clear()
advance(1, 5)
ok(lastSent():find("MacKreel", 1, true) ~= nil, "Twinmap route: Guide me trip returns to Twinmap after the explicit route is cleared (sent " .. lastSent() .. ")")

-- 3. A failed second explicit route must not leave the explicit hold on with nothing drawn.
fresh(nil)
guideOn()
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
do
    local G = qm.NAV.G
    local orig = G.Start
    G.Start = function(stops, meta)
        orig(stops, meta)
        G.Stop(true)
        return false, "forced failure"
    end
    qm.NAV.PK.RouteToSpot(1443, 0.3, 0.3)
    G.Start = orig
end
advance(1, 3)
ok(not qm.NAV.explicitNav, "failed second route: explicit hold is released when no route is drawn (explicit " .. tostring(qm.NAV.explicitNav) .. ", dest " .. tostring(dest()) .. ")")
fire("QUEST_LOG_UPDATE")
advance(3, 5)
ok(dest() ~= nil and not isSpot(), "failed second route: Guide me route comes back (dest " .. tostring(dest()) .. ")")

-- 4. A trip the player selects replaces the explicit route and ends the hold.
fresh(nil)
SlashCmdList.QUESTMEISTER("picker off")
SlashCmdList.QUESTMEISTER("nav 21 81")
advance(1, 3)
ok(isSpot() and qm.NAV.explicitNav, "select: explicit route is active before the selection")
qm.NAV.OnRowClick({ questRow = { questID = 33, title = "Wolves Across the Border" } }, "LeftButton")
advance(2, 5)
ok(dest() ~= nil and not isSpot(), "select: the selected quest route replaces the explicit route (dest " .. tostring(dest()) .. ")")
ok(not qm.NAV.explicitNav, "select: explicit hold ends when the selected trip replaces the route (explicit " .. tostring(qm.NAV.explicitNav) .. ")")

-- 5. A route picked in the picker is explicit.
fresh(nil)
guideOn()
qm.NAV.OnRowClick({ questRow = { questID = 33, title = "Wolves Across the Border" } }, "LeftButton")
advance(1, 3)
local picked = dest()
ok(picked ~= nil and qm.NAV.PK.chosen == 1, "picker: the quest click starts a picked route (dest " .. tostring(picked) .. ")")
ok(qm.NAV.explicitNav == true, "picker: the picked route is marked explicit (explicit " .. tostring(qm.NAV.explicitNav) .. ")")
fire("QUEST_TURNED_IN", 642)
advance(1, 5)
fire("PLAYER_ENTERING_WORLD", false, false)
advance(1, 5)
ok(dest() == picked, "picker: the picked route survives a turn-in and PLAYER_ENTERING_WORLD while Guide me guides (dest " .. tostring(dest()) .. ")")

-- 6. Public aliases exist after loading in TOC order.
fresh(nil)
ok(type(Questmeister.RouteTo) == "function", "alias: Questmeister.RouteTo is a function")
ok(type(Questmeister.RouteToQuestGiver) == "function", "alias: Questmeister.RouteToQuestGiver is a function (got " .. type(Questmeister.RouteToQuestGiver) .. ")")
ok(Questmeister.RouteToQuestGiver == Questmeister.RouteTo, "alias: RouteToQuestGiver is the RouteTo function")

-- 7. Guide me off: the merged trip route comes back after the explicit route ends.
fresh(nil)
SlashCmdList.QUESTMEISTER("picker off")
qm.NAV.OnRowClick({ questRow = { questID = 33, title = "Wolves Across the Border" } }, "LeftButton")
advance(2, 5)
local tripDest = dest()
ok(tripDest ~= nil, "trip return: the merged trip routes to the selected quest (dest " .. tostring(tripDest) .. ")")
Questmeister.RouteTo(1443, 0.21, 0.81, "Map spot")
advance(1, 3)
ok(qm.NAV.explicitNav and dest() ~= tripDest, "trip return: RouteTo replaces the trip route (dest " .. tostring(dest()) .. ")")
qm.NAV.G.Finish()
advance(2, 5)
ok(dest() == tripDest, "trip return: the merged trip route comes back after arrival (dest " .. tostring(dest()) .. ", want " .. tostring(tripDest) .. ")")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
io.write("OK review-regressions\n")
