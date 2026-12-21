-- Turn In footer: Current XP / Next level labels, the purple and green XP bar, the banner, Best set, and the
-- spacing between the list and the footer, under stubbed client frames.
-- Usage: lua5.1 tools/test_turnin_footer.lua <repo>
local REPO = arg[1] or "."
local frames = {}
local timers = {}
local tickers = {}
local chatLog = {}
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
        "Cancel", "SetFrameStrata", "EnableKeyboard", "SetOwner", "AddLine", "SetToplevel",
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
    o._alpha, o._points = 1, {}
    o.SetAlpha = function(self, a) self._alpha = a end
    o.GetAlpha = function(self) return self._alpha end
    o.SetPoint = function(self, ...) self._points[#self._points + 1] = { ... } end
    o.ClearAllPoints = function(self) self._points = {} end
    for _, m in ipairs({ "SetToplevel", "SetScrollChild", "EnableMouseWheel", "SetJustifyV", "SetWordWrap",
        "StartMoving", "StopMovingOrSizing", "SetMaxLines", "SetVerticalScroll", "SetFont",
        "LockHighlight", "UnlockHighlight", "Enable", "Disable", "SetEnabled", "SetStatusBarTexture",
        "SetStatusBarColor", "SetOrientation", "SetSpacing", "SetClipsChildren", "SetMinMaxValues", "SetValue" }) do
        if o[m] == nil then
            o[m] = dummy
        end
    end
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

-- Track parents and fire OnShow / OnHide scripts, as the client does.
local baseCreate = CreateFrame
function CreateFrame(objType, name, parent, ...)
    local f = baseCreate(objType, name, parent, ...)
    f._parent = parent or UIParent
    f.SetParent = function(self, p) self._parent = p end
    f.GetParent = function(self) return self._parent end
    f._strata = nil
    f.SetFrameStrata = function(self, s) self._strata = s end
    f.GetFrameStrata = function(self) return self._strata end
    local show, hide = f.Show, f.Hide
    local function run(self, what)
        local fn = self._scripts[what]
        if fn then fn(self) end
        local hk = self._scripts["hook" .. what]
        if hk then hk(self) end
    end
    f.Show = function(self)
        local was = self._shown
        show(self)
        if not was then run(self, "OnShow") end
    end
    f.Hide = function(self)
        local was = self._shown
        hide(self)
        if was then run(self, "OnHide") end
    end
    f.IsVisible = function(self)
        local p = self
        while p and p ~= UIParent do
            if not p._shown then return false end
            p = p._parent
        end
        return self._shown and true or false
    end
    return f
end


-- Outside, read-only mock shaped like the real modules.
local dungeons = {
    [1581] = { "The Deadmines", { 10029 }, 40, { { 40, 42.5, 71.7 } } },
    [718] = { "Wailing Caverns", nil, 17, { { 17, 46, 36.5 } } },
    [1337] = { "Uldaman", { 1517 }, 3, { { 3, 44.6, 12.1 }, { 3, 65.2, 43.5 } } },
}
local ZoneDB = {
    GetDungeons = function(self) return dungeons end,
    GetUiMapIdByAreaId = function(self, a)
        return ({ [40] = 1436, [17] = 1413, [3] = 1417, [12] = 1429 })[a]
    end,
}
local quests = {
    [2040] = { objectives = { nil, nil, { { 7365, "Gnoam Sprecklesprocket" } } }, zoneOrSort = 1519 },
    [33] = { objectives = { { { 299, "Diseased Young Wolf" } } }, zoneOrSort = 12 },
}
local npcs = {
    [642] = { name = "Sneed's Shredder", spawns = { [1581] = { { -1, -1 } } } },
    [299] = { name = "Diseased Young Wolf", spawns = { [12] = { { 40, 50 } } } },
}
local items = { [7365] = { name = "Gnoam Sprecklesprocket", npcDrops = { 642 } } }
local OutsideDB = {
    QueryQuestSingle = function(id, key) local q = quests[id] return q and q[key] end,
    QueryNPCSingle = function(id, key) local q = npcs[id] return q and q[key] end,
    QueryObjectSingle = function() return nil end,
    QueryItemSingle = function(id, key) local q = items[id] return q and q[key] end,
}
OutsideLoader = {
    ImportModule = function(self, name)
        if name == "ZoneDB" then return ZoneDB end
        if name == "OutsideDB" then return OutsideDB end
        return nil
    end,
}

QUESTMEISTER_DB = nil
local qm = loadAddon(REPO .. "/Questmeister", tocFiles(REPO .. "/Questmeister/Questmeister.toc"), "Questmeister")
fire("ADDON_LOADED", "Questmeister")
fire("PLAYER_LOGIN")
local NAV = qm.NAV
local T = NAV.TL
zoneName, subName = "Ironforge", "Ironforge"
pos.map = 1455
C_Map.GetMapInfo = function(m) return { mapID = m, name = ({[1455]="Ironforge",[1431]="Duskwood",[1437]="Wetlands",[1417]="Arathi Highlands",[1432]="Loch Modan"})[m] or "Elwynn Forest", mapType = 3, parentMapID = 1415 } end
function UnitLevel() return 30 end
local log = {
  { isHeader = true, title = "Duskwood" },
  { questID = 174, title = "The Lost Ingots", level = 29 },
  { questID = 79, title = "The Legend of Stalvan", level = 35 },
  { isHeader = true, title = "Wetlands" },
  { questID = 910001, title = "Claws from the Deep", level = 22 },
}
C_QuestLog.GetNumQuestLogEntries = function() return #log end
C_QuestLog.GetInfo = function(i) local e = log[i]; if not e then return nil end; local c = {}; for k,v in pairs(e) do c[k]=v end; c.isHeader = e.isHeader or false; return c end

-- ===== Test body =====
local passed, failed = 0, 0
local function ok(c, m) if c then passed = passed + 1 io.write("PASS ", m, "\n") else failed = failed + 1 io.write("FAIL ", m, "\n") end end

-- Record what the footer code asks of the frames: backdrop colors, texture colors, bar values.
local baseCreate2 = CreateFrame
function CreateFrame(objType, name, parent, ...)
    local f = baseCreate2(objType, name, parent, ...)
    f.SetBackdropColor = function(self, r, g, b, a) self._bd = { r, g, b, a } end
    f.SetBackdropBorderColor = function(self, r, g, b, a) self._bdEdge = { r, g, b, a } end
    f.SetBackdrop = function(self, t) self._bdSet = t end
    f.SetFrameLevel = function(self, l) self._level = l end
    f.GetFrameLevel = function(self) return self._level or 5 end
    if objType == "StatusBar" then
        f._min, f._max, f._value = 0, 1, 0
        f.SetMinMaxValues = function(self, lo, hi) self._min, self._max = lo, hi end
        f.SetValue = function(self, v) self._value = v end
        f.GetValue = function(self) return self._value end
        f.SetStatusBarColor = function(self, r, g, b, a) self._color = { r, g, b, a } end
    end
    local mkTex = f.CreateTexture
    f.CreateTexture = function(self, ...)
        local t = mkTex(self, ...)
        t.SetColorTexture = function(s, r, g, b, a) s._color = { r, g, b, a } end
        return t
    end
    return f
end

local qm_NAV = qm.NAV
local T = qm_NAV.TL
local NAV = qm_NAV
T.ensure(); T.frame:Show()
local lane = T.lanes.turn
local g = lane.figs
ok(g ~= nil and g.curL and g.nextL and g.bar and g.turnBar and g.ban and g.bestL and g.note, "the Turn In footer builds its figures")

-- 1. Compact footer, clear gap between the list and the footer.
ok(g:GetHeight() == T.FIG_H and T.FIG_H >= 164 and T.FIG_H <= 168, "footer is compact: " .. tostring(g:GetHeight()) .. " px")
local sf = _G["QuestmeisterLanesTurnScroll"]
local scrollBottom
for _, pt in ipairs(sf._points) do if pt[1] == "BOTTOMRIGHT" then scrollBottom = pt[5] end end
local footTop = T.FIG_PAD + T.FIG_H
ok(scrollBottom == footTop + T.FIG_GAP and scrollBottom - footTop >= 10, "the Turn In list ends " .. tostring(scrollBottom and scrollBottom - footTop) .. " px above the footer")
ok(scrollBottom < 206, "the list gained room over the old 206 px reserve (" .. tostring(scrollBottom) .. ")")

-- 2. Opaque backdrop and green top separator.
ok(g._bd and g._bd[4] == 1 and g._bd[2] > g._bd[1] and g._bd[2] > g._bd[3], "footer fill is fully opaque and green-tinted")
ok(g.sep and g.sep._color and g.sep._color[2] > g.sep._color[1] and g.sep._color[2] > g.sep._color[3] and g.sep._color[4] >= 0.9, "top separator is a crisp green line")
local sepTop = g.sep._points[1]
ok(sepTop and sepTop[1] == "TOPLEFT" and sepTop[5] == 0, "separator sits on the footer's top edge")

-- 3. Label order matches the bar direction: Current XP left, Next level right.
ok(g.curL._points[1][1] == "TOPLEFT" and g.nextL._points[1][1] == "TOPRIGHT", "Current XP anchors left, Next level anchors right")

-- 4. Vertical rhythm: nothing overlaps, everything fits in the footer.
local function top(o) return -o._points[1][5] end
local order = { top(g.curL), top(g.barBox), top(g.needL), top(g.ban), top(g.bestL), top(g.note) }
local inc = true
for i = 2, #order do if order[i] <= order[i - 1] then inc = false end end
ok(inc, "rows run top to bottom without overlapping (" .. table.concat(order, ",") .. ")")
ok(top(g.barBox) + g.barBox:GetHeight() <= top(g.needL), "bar clears the Still needed row")
ok(top(g.ban) + g.ban:GetHeight() <= top(g.bestL), "banner clears the Best set row")
ok(top(g.note) + g.note:GetHeight() <= T.FIG_H - 4 - g.best:GetHeight(), "note ends above the buttons")
ok(g.barBox._bdEdge and g.barBox._bdEdge[4] == 1, "the bar has a 1 px border")

-- 5. Bar math, driven from a fixed strip state.
NAV.StripResum = function() end
local function state(over)
    local st = { xp = 10109, xpMax = 25200, target = 15091, checkedXP = 0, items = { { qid = 1, xp = 10115 } },
        best = { { qid = 1 } }, bestXP = 10115 }
    for k, v in pairs(over or {}) do st[k] = v end
    NAV.stripState = st
    T.paintFigures()
    return st
end
state()
ok(g.bar._value == 10109 and g.bar._max == 25200, "purple bar is Current XP over Next level")
ok(g.turnBar._shown and g.turnBar._value == 10109 + 10115, "green preview runs to current XP plus the listed turn-ins (" .. tostring(g.turnBar._value) .. ")")
state({ checkedXP = 5000 })
ok(g.turnBar._shown and g.turnBar._value == 15109, "checked turn-ins drive the green preview when any are checked")
state({ xp = 24000, checkedXP = 30000 })
ok(g.turnBar._shown and g.turnBar._value == 25200, "the green preview stops at the end of the bar")
state({ items = {} })
ok(not g.turnBar._shown and g.turnBar._value == 0, "no turn-ins hides the green preview")
state({ xp = 25200 })
ok(not g.turnBar._shown, "a full bar hides the green preview")
ok(g.turnBar._color and g.turnBar._color[2] > g.turnBar._color[1] and g.turnBar._color[2] > g.turnBar._color[3], "preview is green")
ok(g.bar._color and g.bar._color[3] > g.bar._color[2], "current XP stays purple")
ok(g.bar:GetFrameLevel() > g.turnBar:GetFrameLevel(), "purple bar draws over the green one")

-- 6. Text, banner and Best set.
state()
ok(g.curL:GetText() == "Current XP |cffffffff10,109|r" and g.nextL:GetText() == "Next level |cffffffff25,200|r", "labels read Current XP 10,109 and Next level 25,200")
ok(g.needL:GetText():find("15,091", 1, true) and g.listL:GetText():find("+10,115", 1, true), "Still needed and Turn-ins listed keep their figures")
local bt = g.ban.text:GetText()
ok(bt:find("15,091 XP short of the next level", 1, true) ~= nil, "banner shows the shortfall")
ok(bt:find("Arrow-Down-Up:12:12:0:-2", 1, true) ~= nil and not bt:find(":0:2|t", 1, true), "banner arrow sits on the text baseline, not floating high")
local capturedColor
local origSet = g.ban.text.SetTextColor
g.ban.text.SetTextColor = function(self, r, gg, b) capturedColor = { r, gg, b } end
state()
ok(capturedColor and capturedColor[1] == 0.75 and capturedColor[2] == 0.81 and capturedColor[3] == 0.87, "banner text uses the brighter steel color")
local best = g.bestL:GetText()
ok(not best:find("255:40:40", 1, true) and best:find("80:230:110", 1, true) ~= nil, "Best set check is green, not red")
ok(best:find("Best set", 1, true) ~= nil, "Best set text is kept")
state({ checkedXP = 20000 })
ok(g.ban.text:GetText():find("READY TO LEVEL", 1, true) ~= nil and g.ban.text:GetText():find("Arrow-Up-Up", 1, true) ~= nil, "banner reads READY TO LEVEL when checked XP covers the target")

-- 7. Max level or unreadable XP: message on the left, nothing on the right, no green.
NAV.stripState = { status = "max" }
T.paintFigures()
ok(g.curL:GetText() == "Max level: no XP to go." and g.nextL:GetText() == "" and not g.turnBar._shown and g.bar._value == 0, "max level shows its message and clears the bar")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end

