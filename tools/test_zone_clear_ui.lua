-- Smart zone clear UI wiring: Clear... buttons on Questing zone headers, the review panel,
-- the combat lock and the one-abandon-per-click countdown, under stubbed client frames.
-- Usage: lua5.1 tools/test_zone_clear_ui.lua <repo>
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

local ZC, UI = qm.ZoneClear, qm.ZoneClearUI
ok(type(ZC) == "table" and type(UI) == "table" and type(UI.attach) == "function" and type(UI.open) == "function", "ZoneClear and ZoneClearUI load with the addon")

-- Player in Duskwood; Duskwood is the current zone, Wetlands is not.
zoneName, subName = "Duskwood", "Raven Hill"
pos.map = 1431
for i = #log, 1, -1 do log[i] = nil end
local function add(e) log[#log + 1] = e end
add({ isHeader = true, title = "Duskwood" })
add({ questID = 174, title = "The Lost Ingots", level = 29 })
add({ questID = 79, title = "The Legend of Stalvan", level = 35 })
add({ isHeader = true, title = "Wetlands" })
add({ questID = 910001, title = "Claws from the Deep", level = 22 })
add({ questID = 910002, title = "Old Errand", level = 20 })
add({ questID = 910003, title = "Older Errand", level = 18 })
local abandoned, selected = {}, nil
C_QuestLog.SetSelectedQuest = function(q) selected = q end
C_QuestLog.SetAbandonQuest = function() end
C_QuestLog.AbandonQuest = function() abandoned[#abandoned + 1] = selected end
for i = 1, 200 do runDue() end
T.ensure(); T.frame:Show()
T.tab = "zones"
T.open = {}
T.paint()

local function zoneHeaders()
    local out = {}
    for _, r in ipairs(T.pools.quest or {}) do
        local key = tostring(r.tlHeader or "")
        if r._shown and r.tlHeader and key ~= "quest:attunements" and not key:match("^quest:dungeons") then
            out[#out + 1] = r
        end
    end
    return out
end
local function plain(s) return (tostring(s):gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", "")) end
local function headerFor(zone)
    for _, r in ipairs(zoneHeaders()) do
        if plain(r.title:GetText()):lower():find(zone:lower(), 1, true) == 1 then return r end
    end
end
local function alphaOf(b) return b._alpha end
local baseCreate2 = nil

-- ===== Placement and dimming =====
local heads = zoneHeaders()
ok(#heads >= 2, "Questing shows zone headers (" .. #heads .. ")")
local missing = {}
for _, r in ipairs(heads) do
    if not (r.qmClear and r.qmClear:IsShown()) then missing[#missing + 1] = plain(r.title:GetText()) end
end
ok(#missing == 0, "every Questing zone header has a Clear button" .. (#missing > 0 and (": missing on " .. table.concat(missing, ", ")) or ""))
local dusk, wet = headerFor("duskwood"), headerFor("wetlands")
ok(dusk and wet and dusk.qmClear and wet.qmClear, "Duskwood and Wetlands headers both have the button")
ok(dusk.qmClear.label:GetText() == "Clear\226\128\166", "the label is 'Clear' plus an ellipsis")
ok(dusk.qmClear.qmDim == false and wet.qmClear.qmDim == true, "the current zone (Duskwood) is not dimmed; Wetlands is dimmed")
ok(dusk.qmClear._alpha == 1 and wet.qmClear._alpha == UI.DIM, "dimmed button alpha is " .. UI.DIM .. " at rest")
wet.qmClear._scripts.OnEnter(wet.qmClear)
ok(wet.qmClear._alpha == 1, "hover brings a dimmed button to full strength")
wet.qmClear._scripts.OnLeave(wet.qmClear)
ok(wet.qmClear._alpha == UI.DIM, "leaving dims it again")
ok(wet.qmClear._parent == wet, "the button sits on the zone header row")
local pts = wet.qmClear._points or {}
ok(wet.info and wet.info._points and wet.info._points[1] and wet.info._points[1][2] == wet.qmClear, "the count text sits to the left of the button")
for _, r in ipairs(T.pools.quest or {}) do
    if r._shown and not r.tlHeader and r.qmClear then
        ok(not r.qmClear:IsShown(), "a quest row never shows Clear")
    end
end
ok(wet.qmClear.qmZone and wet.qmClear.qmZone.label:lower():find("wetlands", 1, true) == 1 and #wet.qmClear.qmZone.list == 3, "the Wetlands button carries its three quests")
ok(#dusk.qmClear.qmZone.list == 2, "the Duskwood button carries its two quests")

-- Reusing a header row as a quest row hides the button.
local probe = T.row("quest", 40)
UI.attach(probe, { label = "Probe", current = true, list = {} })
ok(probe.qmClear:IsShown(), "attach shows the button")
T.place(probe, 0, 22)
ok(not probe.qmClear:IsShown(), "T.place hides it when the row is reused")
ok(UI.attach(nil, nil) == nil and UI.attach(probe, nil) == nil, "attach with nothing is safe")

-- ===== Opening the panel =====
ok(UI.frame == nil or not UI.frame:IsShown(), "the panel is not shown before a click")
wet.qmClear._scripts.OnClick(wet.qmClear)
local f = UI.frame
ok(f and f:IsShown(), "clicking Clear opens the review panel")
ok(#abandoned == 0, "opening abandons nothing")
ok(f.title:GetText() == "Clear Wetlands" and f.count:GetText() == "\194\183 3 quests", "title 'Clear Wetlands', '3 quests' (" .. tostring(f.title:GetText()) .. " " .. tostring(f.count:GetText()) .. ")")
ok(f.sub:GetText() == "Review verdicts before abandoning. Nothing drops on open.", "subtitle matches the mockup")
local s = UI.session
ok(s and #s.items == 3 and s:selectedCount() == 3, "the session holds the three grey quests, all pre-checked")
local shown = 0
for _, r in ipairs(f.rows) do if r._shown then shown = shown + 1 end end
ok(shown == 3, "three rows are drawn")
ok(f.rows[1].name:GetText() == "Older Errand" and f.rows[1].lvl.text:GetText() == "18", "rows are listed by level: 'Older Errand', level 18")
ok(f.rows[1].pill.text:GetText() == "DROP" and f.rows[1].box.tick:IsShown(), "Drop row: DROP pill and a tick")
ok(f.rows[1].reason:GetText():find("Gray level", 1, true) == 1, "the row shows a concrete reason ('" .. tostring(f.rows[1].reason:GetText()) .. "')")
ok(f.status:GetText() == "3 selected to drop \194\183 0 kept", "summary: '3 selected to drop \194\183 0 kept' (" .. tostring(f.status:GetText()) .. ")")
ok(f.go.label:GetText() == "Abandon 3 quests" and f.go.qmEnabled, "button: 'Abandon 3 quests', enabled")
ok(f.caption:GetText():find("One abandon per click", 1, true) == 1, "caption under the button")
local inSpecial = false
for _, n in ipairs(UISpecialFrames) do if n == UI.NAME then inSpecial = true end end
ok(inSpecial, "Escape closes the panel (UISpecialFrames)")
ok(f.sections[1] and f.sections[1]:GetText() == "DROP \194\183 3 \194\183 PRE-SELECTED", "section heading 'DROP \194\183 3 \194\183 PRE-SELECTED'")

-- ===== Checkboxes =====
f.rows[1].box._scripts.OnClick(f.rows[1].box)
ok(f.go.label:GetText() == "Abandon 2 quests" and not f.rows[1].box.tick:IsShown(), "unticking a row lowers the button to 'Abandon 2 quests'")
ok(f.status:GetText() == "2 selected to drop \194\183 1 kept", "summary follows the boxes: 2 selected, 1 kept")
f.rows[1].box._scripts.OnClick(f.rows[1].box)
ok(f.go.label:GetText() == "Abandon 3 quests", "ticking it again restores 'Abandon 3 quests'")
f.rows[1].box._scripts.OnClick(f.rows[1].box)
f.rows[2].box._scripts.OnClick(f.rows[2].box)
f.rows[3].box._scripts.OnClick(f.rows[3].box)
ok(f.go.label:GetText() == "Abandon 0 quests" and not f.go.qmEnabled and alphaOf(f.go) < 1, "nothing selected: 'Abandon 0 quests', disabled")
f.go._scripts.OnClick(f.go)
ok(#abandoned == 0, "clicking the disabled button abandons nothing")
for i = 1, 3 do f.rows[i].box._scripts.OnClick(f.rows[i].box) end

-- ===== Combat lock =====
fire("PLAYER_REGEN_DISABLED")
ok(not f.go.qmEnabled and alphaOf(f.go) == UI.LOCK_ALPHA, "entering combat disables the button at opacity .42")
ok(f.status:GetText():find("Disabled in combat", 1, true) ~= nil, "status says 'Disabled in combat ...' (" .. tostring(f.status:GetText()) .. ")")
ok(f.go.label:GetText() == "Abandon 3 quests", "selection is kept in combat")
f.go._scripts.OnClick(f.go)
ok(#abandoned == 0 and s:selectedCount() == 3, "a click in combat abandons nothing")
local cancelUsable = f.cancel._scripts.OnClick ~= nil and f.close._scripts.OnClick ~= nil
ok(cancelUsable, "Cancel and the close button keep their click handlers in combat")
fire("PLAYER_REGEN_ENABLED")
ok(f.go.qmEnabled and alphaOf(f.go) == 1 and f.status:GetText() == "3 selected to drop \194\183 0 kept", "leaving combat re-enables the button")
-- Live lock: the client says combat even if no event arrived.
local realCombat = InCombatLockdown
InCombatLockdown = function() return true end
UI.refresh()
ok(not f.go.qmEnabled, "InCombatLockdown() true disables the button without an event")
f.go._scripts.OnClick(f.go)
ok(#abandoned == 0, "and a click does nothing")
InCombatLockdown = realCombat
UI.refresh()
ok(f.go.qmEnabled, "enabled again once the client says out of combat")

-- ===== Countdown: one abandon per click =====
f.go._scripts.OnClick(f.go)
ok(#abandoned == 1 and abandoned[1] == 910003, "click 1 abandons exactly one quest (910003, first in the list)")
ok(f.go.label:GetText() == "Abandon 2 quests left", "button reads 'Abandon 2 quests left'")
ok(f.status:GetText() == "1 of 3 dropped \194\183 click again for next", "status '1 of 3 dropped \194\183 click again for next'")
ok(f.rows[1].tag:GetText() == "DROPPED" and f.rows[1].strike:IsShown(), "the dropped row shows DROPPED and a strike line")
ok(f.rows[2].tag:GetText() == "NEXT CLICK", "the next row is marked NEXT CLICK")
f.rows[3].box._scripts.OnClick(f.rows[3].box)
ok(f.go.label:GetText() == "Abandon 1 quest left", "unticking a row mid-countdown: 'Abandon 1 quest left'")
f.go._scripts.OnClick(f.go)
ok(#abandoned == 2 and abandoned[2] == 910002, "click 2 abandons exactly one more (910002)")
ok(f.go.label:GetText() == "Done" and f.go.qmEnabled, "nothing left selected: the button reads Done")
ok(#abandoned == 2, "no extra abandon happened")
f.go._scripts.OnClick(f.go)
ok(#abandoned == 2 and not f:IsShown(), "clicking Done closes the panel and abandons nothing")
ok(UI.session == nil, "the session is cleared on close")

-- ===== Irreversible rows, Cancel and close =====
local rows = {
    { questID = 910011, title = "Trinket Errand", level = 12, zone = "Westfall", startedByItem = true },
    { questID = 910012, title = "Plain Errand", level = 12, zone = "Westfall" },
    { questID = 910013, title = "Ready One", level = 30, zone = "Duskwood", isComplete = true, xp = 2450 },
}
UI.open("Westfall", rows)
f = UI.frame
s = UI.session
ok(#s.items == 3 and s:selectedCount() == 1, "irreversible quest starts unchecked; only the plain one is selected")
local irr, plainRow
for _, r in ipairs(f.rows) do
    if r._shown and r.item and r.item.questID == 910011 then irr = r end
    if r._shown and r.item and r.item.questID == 910012 then plainRow = r end
end
ok(irr and irr.accent:IsShown() and irr.warn:IsShown(), "irreversible row: red left accent and the IRREVERSIBLE badge")
ok(irr.warn.text:GetText() == "IRREVERSIBLE" and irr.pill.text:GetText() == "YOUR CALL", "badge text and a Your call verdict")
ok(not irr.box.tick:IsShown(), "irreversible row is not ticked")
ok(irr.reason:GetText():find("Started by an item", 1, true) == 1, "its reason line leads with the warning ('" .. tostring(irr.reason:GetText()) .. "')")
ok(plainRow and not plainRow.accent:IsShown() and not plainRow.warn:IsShown(), "a plain row has no accent or badge")
irr.box._scripts.OnClick(irr.box)
ok(s:isChecked(910011) and f.go.label:GetText() == "Abandon 2 quests", "only an explicit tick adds the irreversible quest")
local keepRow
for _, r in ipairs(f.rows) do if r._shown and r.item and r.item.questID == 910013 then keepRow = r end end
ok(keepRow.pill.text:GetText() == "KEEP" and keepRow.reason:GetText() == "Ready to turn in \194\183 +2,450 XP", "Keep row: KEEP pill and 'Ready to turn in \194\183 +2,450 XP'")
ok(not keepRow.box.tick:IsShown(), "Keep rows are not ticked")
-- The order of sections follows the mockup: Drop, Your call, Keep.
local heads2 = {}
for _, sct in ipairs(f.sections) do if sct._shown then heads2[#heads2 + 1] = (sct:GetText():match("^(%u+ ?%u*)"):gsub("%s+$", "")) end end
ok(heads2[1] == "DROP" and heads2[2] == "YOUR CALL" and heads2[3] == "KEEP", "sections run Drop, Your call, Keep (" .. table.concat(heads2, ",") .. ")")
-- Hardware click: the irreversible quest goes last.
abandoned = {}
f.go._scripts.OnClick(f.go)
ok(#abandoned == 1 and abandoned[1] == 910012, "reversible quests go first")
f.go._scripts.OnClick(f.go)
ok(#abandoned == 2 and abandoned[2] == 910011, "the ticked irreversible quest goes last")
UI.close()
ok(not f:IsShown(), "close hides the panel")

abandoned = {}
UI.open("Wetlands", { { questID = 910001, title = "Claws from the Deep", level = 22 } })
f = UI.frame
f.cancel._scripts.OnClick(f.cancel)
ok(not f:IsShown() and #abandoned == 0, "Cancel closes and abandons nothing")
UI.open("Wetlands", { { questID = 910001, title = "Claws from the Deep", level = 22 } })
f.close._scripts.OnClick(f.close)
ok(not f:IsShown() and #abandoned == 0, "the close button closes and abandons nothing")
fire("PLAYER_REGEN_DISABLED")
ok(true, "a combat event with the panel closed is harmless")
fire("PLAYER_REGEN_ENABLED")

-- An open panel survives a second open (another zone's Clear).
UI.open("Duskwood", { { questID = 174, title = "The Lost Ingots", level = 29 } })
UI.open("Wetlands", { { questID = 910001, title = "Claws from the Deep", level = 22 } })
ok(UI.frame:IsShown() and UI.frame.title:GetText() == "Clear Wetlands" and UI.session.zone == "Wetlands", "opening another zone replaces the review")
-- A refused abandon shows its reason and keeps the quest.
C_QuestLog.AbandonQuest = function() error("refused") end
UI.click()
ok(UI.session:selectedCount() == 1 and UI.frame.status:GetText():find("Client refused", 1, true) ~= nil, "a refused abandon keeps the quest and says why")
UI.close()

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
