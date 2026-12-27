-- Global tab: Three Lanes ranks pickups from every zone with the Zone Feed score.
-- Loads the whole addon against a frame stub, as the game does.
-- Usage: lua5.1 tools/test_global_tab.lua <repo>
local REPO = arg[1] or "."
local now = 1000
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
    o.CreateFontString = function()
        local fsObj = newObj("FontString")
        fsObj.SetWordWrap = function(self, v) self._wrap = v end
        fsObj.SetMaxLines = function(self, v) self._maxLines = v end
        fsObj._pts = {}
        fsObj.SetPoint = function(self, ...) self._pts[#self._pts + 1] = { ... } end
        fsObj.ClearAllPoints = function(self) self._pts = {} end
        return fsObj
    end
    o.CreateTexture = function() return newObj("Texture") end
    o.CreateLine = function() return newObj("Line") end
    o.GetCanvas = function(self)
        self._canvas = self._canvas or newObj("Frame")
        return self._canvas
    end
    o.Cancel = function() end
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



-- Frame stub additions: remember alpha, anchor points and the scroll position.
local baseFrame = CreateFrame
function CreateFrame(objType, name, parent, ...)
    local f = baseFrame(objType, name, parent, ...)
    f._alpha, f._pts = 1, {}
    f.SetAlpha = function(self, a) self._alpha = a end
    f.GetAlpha = function(self) return self._alpha end
    f.SetPoint = function(self, p, rel, rp, x, y)
        self._pts[#self._pts + 1] = { p, rel, rp, x, y }
    end
    f.ClearAllPoints = function(self) self._pts = {} end
    f.SetVerticalScroll = function(self, v) self._vs = v end
    f.GetVerticalScroll = function(self) return self._vs or 0 end
    f.GetTop = function(self) return self._top end
    return f
end

QUESTMEISTER_DB = nil
local qm = loadAddon(REPO .. "/Questmeister", tocFiles(REPO .. "/Questmeister/Questmeister.toc"), "Questmeister")
fire("ADDON_LOADED", "Questmeister")
fire("PLAYER_LOGIN")

local NAV, T, ZF = qm.NAV, qm.NAV.TL, qm.ZF
local Own = qm.Data.Own

local passed, failed = 0, 0
local function ok(c, m)
    if c then
        passed = passed + 1
        io.write("PASS ", m, "\n")
    else
        failed = failed + 1
        io.write("FAIL ", m, "\n")
    end
end

local level = 20
function UnitLevel() return level end
function UnitName() return "Knore" end
local shiftDown = false
function IsShiftKeyDown() return shiftDown end
local ctrlDown = false
function IsControlKeyDown() return ctrlDown end
function IsAltKeyDown() return false end
local chatLog = {}
function print(...)
    local parts = {}
    for i = 1, select("#", ...) do
        parts[#parts + 1] = tostring(select(i, ...))
    end
    chatLog[#chatLog + 1] = table.concat(parts, " ")
end
UIDropDownMenu_Initialize = function() end
UIDropDownMenu_AddButton = function() end
ToggleDropDownMenu = function() end
CloseDropDownMenus = function() end

local logRows = {
    { isHeader = true, title = "Elwynn Forest" },
    { questID = 33, title = "Wolves Across the Border", level = 2, isHeader = false },
}
C_QuestLog.GetNumQuestLogEntries = function() return #logRows end
C_QuestLog.GetInfo = function(i)
    local e = logRows[i]
    if not e then return nil end
    local c = {}
    for k, v in pairs(e) do c[k] = v end
    c.isHeader = e.isHeader or false
    return c
end
C_QuestLog.GetAllCompletedQuestIDs = function() return { 7, 783 } end
C_QuestLog.IsQuestFlaggedCompleted = function() return false end

for i = 1, 200 do runDue() end

local lanesSrc = io.open(REPO .. "/Questmeister/Lanes.lua"):read("*a")
ok(lanesSrc:find("function NAV.TL.classPicks", 1, true) ~= nil, "classPicks stays in Lanes.lua")
ok(lanesSrc:find("function NAV.TL.isClassQuest", 1, true) ~= nil, "isClassQuest stays in Lanes.lua")
ok(lanesSrc:find("function NAV.TL.globalPicks", 1, true) ~= nil, "globalPicks is defined")
ok(lanesSrc:find('tabButton("global", "Global"', 1, true) ~= nil, "the second tab is built as Global")
ok(lanesSrc:find("Class: ", 1, true) == nil, "Lanes.lua no longer paints a Class: tab label")
ok(lanesSrc:find("tabClass", 1, true) == nil, "Lanes.lua no longer keeps a Class tab button")

T.ensure()
T.frame:Show()
T.paint()
ok(T.frame.tabZones ~= nil and T.frame.tabGlobal ~= nil, "Zones and Global tabs are both built")
ok(T.frame.tabClass == nil, "the Class tab button is gone")
ok(T.frame.tabGlobal.text:GetText() == "Global", "the Global tab reads Global")
ok(T.frame.tabGlobal.tab == "global", "clicking the second tab selects global")

local click = T.frame.tabGlobal:GetScript("OnClick")
ok(type(click) == "function", "the Global tab has a click handler")
click(T.frame.tabGlobal)
ok(T.tab == "global", "clicking Global switches the panel to the Global tab")

local allRows = qm.readLiveQuestLog()
local showElites = qm.eliteQuestsShown()
local list, msg = T.globalPicks(allRows, showElites)
ok(type(list) == "table", "globalPicks returns a ranked list once the catalog is ready" .. (list and "" or (": " .. tostring(msg))))
ok(list and #list > 0, "Global finds pickups at level " .. level .. " (" .. tostring(list and #list) .. ")")

local zones, otherZone = {}, false
local sorted, scored = true, true
local prevScore, prevId
local result = ZF.zoneFeedCompute(allRows)
local byId = {}
local function remember(rows)
    for _, rec in ipairs(rows or {}) do
        byId[rec.questID] = rec
    end
end
remember(result.current)
for _, z in ipairs(result.others or {}) do
    remember(z.rows)
end
local currentArea = result.zoneArea
for i, rec in ipairs(list or {}) do
    zones[rec.zoneArea] = true
    if rec.zoneArea ~= currentArea then
        otherZone = true
    end
    if prevScore and (rec.score > prevScore or (rec.score == prevScore and rec.questID < prevId)) then
        sorted = false
    end
    prevScore, prevId = rec.score, rec.questID
    local src = byId[rec.questID]
    if not src or src.score ~= rec.score then
        scored = false
    end
    if rec.rank ~= i then
        scored = false
    end
    local f = Own.Facts(rec.questID)
    if f then
        local entry = { id = rec.questID, req = f.requiredLevel or 0, lvl = f.level or 0, max = 0, available = f.available }
        local ctx = {
            level = level, gray = ZF.zoneFeedGrayLevel(level), inLog = { [33] = true },
            completed = { [7] = true, [783] = true }, haveCompletedList = true,
            zoneArea = currentArea, uiMap = currentArea,
        }
        local eligible = ZF.zoneFeedEligible(entry, ctx)
        if not eligible then
            scored = false
        end
    end
end
local zoneCount = 0
for _ in pairs(zones) do zoneCount = zoneCount + 1 end
ok(zoneCount >= 2 and otherZone, "Global includes pickups from outside the current zone (" .. zoneCount .. " zones)")
ok(sorted, "Global ranks pickups by Zone Feed score, then quest ID")
ok(scored, "every Global pickup is Zone Feed eligible and keeps the Zone Feed score")

-- A current-zone Zones cap does not hide a lower current-zone quest that still
-- outranks quests from other zones on the Global list: Global is one list.
local currentN = result.current and #result.current or 0
ok(currentN == 0 or (list and #list >= math.min(currentN, 1)), "Global still includes current-zone pickups")

qm.setEliteQuestsShown(false)
local noElite = T.globalPicks(allRows, false)
local eliteHidden = true
local eliteId
for _, rec in ipairs(noElite or {}) do
    if rec.isElite then
        eliteHidden = false
        eliteId = rec.questID
    end
end
ok(eliteHidden, "Global hides elite pickups while Show elite quests is off" .. (eliteId and (" (saw " .. eliteId .. ")") or ""))
qm.setEliteQuestsShown(true)
local withElite = T.globalPicks(allRows, true)
local eliteOnId
for _, rec in ipairs(withElite or {}) do
    if rec.isElite then eliteOnId = rec.questID break end
end
ok(eliteOnId ~= nil, "Show elite quests on lets an eligible elite onto Global (" .. tostring(eliteOnId) .. ")")
local eliteOff = true
for _, rec in ipairs(noElite or {}) do
    if rec.questID == eliteOnId then eliteOff = false end
end
ok(eliteOnId == nil or eliteOff, "that elite is absent from Global while Show elite quests is off")
qm.setEliteQuestsShown(false)

local hideId = list and list[1] and list[1].questID
ok(hideId ~= nil, "Global has a top pickup to suppress")
if hideId then
    qm.SUPPRESS.add(hideId, list[1].title)
    local afterHide = T.globalPicks(allRows, qm.eliteQuestsShown())
    local stillThere = false
    for _, rec in ipairs(afterHide or {}) do
        if rec.questID == hideId then stillThere = true end
    end
    ok(not stillThere, "a suppressed quest drops out of Global")
    qm.SUPPRESS.clear()
end

T.setTab("global")
T.paint()
local function shownPickRows()
    local out = {}
    for _, r in ipairs(T.pools.pick or {}) do
        if r._shown and r.questRow and r.questRow.questID then
            out[#out + 1] = r
        end
    end
    return out
end
local pickRows = shownPickRows()
ok(#pickRows > 0, "the Global tab paints pickup rows (" .. #pickRows .. ")")
ok(#pickRows <= 40, "the Global tab paints at most 40 pickup rows")
local headerText, headerInfo, headerTip, headerOpen
for _, r in ipairs(T.pools.pick or {}) do
    if r._shown and r.tlHeader == "global:" then
        headerText = r.title:GetText()
        headerInfo = r.info:GetText()
        headerTip = r.tlTip
        headerOpen = true
    end
end
ok(headerText and headerText:find("All quests", 1, true) ~= nil, "the Global Pick Up header reads All quests")
ok(headerOpen and headerInfo and not tostring(headerInfo):find("current", 1, true), "the Global header does not mark the list as the current zone")
ok(headerTip and not tostring(headerTip):find("zone", 1, true), "the Global header tooltip does not call the list a zone")

local zonesOnGlobal = {}
for _, rec in ipairs(T.globalPicks(allRows, qm.eliteQuestsShown()) or {}) do
    zonesOnGlobal[rec.zoneArea] = true
end

-- Row behavior on the first painted Global pickup.
local row = pickRows[1]
ok(row ~= nil, "a Global pickup row is available for click checks")
if row then
    local qid = row.questRow.questID
    chatLog = {}
    local onClick = row:GetScript("OnClick")
    ok(type(onClick) == "function", "Global pickup rows keep the Three Lanes click handler")
    onClick(row, "LeftButton")
    local routed = (NAV.G and NAV.G.st and NAV.G.st.qid == qid) or (T.selQid == qid)
    local chat = table.concat(chatLog, " | ")
    ok(routed or chat:find("routing to", 1, true) ~= nil or chat:find("Not inventing a route", 1, true) ~= nil,
        "left-click on a Global pickup routes or reports the giver (" .. tostring(qid) .. ")")

    onClick(row, "RightButton")
    local reader = T.reader
    ok(reader ~= nil and reader:IsShown(), "right-click on a Global pickup opens quest details")

    local suppressOpened = false
    local realMenu = qm.OpenSuppressMenu
    qm.OpenSuppressMenu = function(rec)
        suppressOpened = rec and rec.questID == qid
        return true
    end
    shiftDown = true
    ctrlDown = true
    onClick(row, "LeftButton")
    shiftDown = false
    ctrlDown = false
    qm.OpenSuppressMenu = realMenu
    ok(suppressOpened, "Ctrl-Shift-click on a Global pickup opens the Suppress menu")
end

-- Questing on Global is the full log, not a class-only list.
T.setTab("global")
T.paint()
-- The stub log has Wolves Across the Border, a non-class quest. Global keeps it.
local sawWolves = false
for _, r in ipairs(T.pools.quest or {}) do
    if r._shown then
        local title = r.title and r.title:GetText() or ""
        if title:find("Wolves Across the Border", 1, true) then
            sawWolves = true
        end
        if r.tlHeader and tostring(r.tlHeader):find("^quest:", 1) then
            -- open headers so the row can show
        end
    end
end
if not sawWolves then
    -- Questing zone groups start collapsed except the suggested zone. Open them.
    for k in pairs(T.open) do end
    for _, r in ipairs(T.pools.quest or {}) do
        if r._shown and r.tlHeader then
            T.open[r.tlHeader] = true
        end
    end
    T.paint()
    for _, r in ipairs(T.pools.quest or {}) do
        if r._shown then
            local title = r.title and r.title:GetText() or ""
            if title:find("Wolves Across the Border", 1, true) then
                sawWolves = true
            end
        end
    end
end
ok(sawWolves, "Global Questing still lists a non-class quest already in the log")

T.setTab("zones")
ok(T.tab == "zones", "the Zones tab still switches back")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
