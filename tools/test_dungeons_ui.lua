-- Dungeons UI: the DUNGEONS group in Three Lanes, the level-up notice above the tracker, and the event wiring.
-- Loads the whole addon against a frame stub, as the game does, then drives the panel and the events.
-- Usage: lua5.1 tools/test_dungeons_ui.lua <repo>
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
local NAV, DG, T = qm.NAV, qm.Dungeons, qm.NAV.TL
local UI = DG.UI

local passed, failed = 0, 0
local function ok(c, m) if c then passed = passed + 1 else failed = failed + 1 io.write("FAIL ", m, "\n") end end

local level = 30
function UnitLevel() return level end
function UnitName() return "Knore" end
local combat = false
function InCombatLockdown() return combat end
UIParent._w, UIParent._h = 1920, 1080
local logRows = {
    { isHeader = true, title = "Duskwood" },
    { questID = 174, title = "The Lost Ingots", level = 29 },
}
local logged = {}
local completedMap = {}
local completeInLog = {}
C_QuestLog.GetNumQuestLogEntries = function() return #logRows end
C_QuestLog.GetInfo = function(i) local e = logRows[i]; if not e then return nil end; local c = {}; for k, v in pairs(e) do c[k] = v end; c.isHeader = e.isHeader or false; return c end
C_QuestLog.GetLogIndexForQuestID = function(q) return logged[q] end
C_QuestLog.IsQuestFlaggedCompleted = function(q) return completedMap[q] == true end
C_QuestLog.IsComplete = function(q) return completeInLog[q] == true end
for i = 1, 200 do runDue() end

local function plain(s) return (tostring(s):gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function shownRows(lane) local out = {} for _, r in ipairs(T.pools[lane] or {}) do if r._shown then out[#out + 1] = r end end return out end
local function indexOfHeader(key, lane)
    for i, r in ipairs(shownRows(lane or "quest")) do if r.tlHeader == key then return i, r end end
end
local function subRowsOf(lane, hk)
    local list = shownRows(lane)
    local startIdx = 0
    for i, r in ipairs(list) do if r.tlHeader == hk then startIdx = i break end end
    local out = {}
    if startIdx > 0 then
        for i = startIdx + 1, #list do
            if list[i].tlHeader then break end
            out[#out + 1] = list[i]
        end
    end
    return out
end
local function paint() T.ensure(); T.frame:Show(); T.paint() end

-- 1. Zero picked up (level 30): DUNGEONS appears ONLY in PICK UP (at bottom, #56B4FF), NEVER in QUESTING or TURN IN
paint()
local cPick = DG.collectForLane("pick", {})
ok(cPick ~= nil and cPick.inRange >= 2, "level 30 has dungeons in Pick Up (" .. tostring(cPick and cPick.inRange) .. ")")
local gi, gRow = indexOfHeader(DG.laneKey("pick"), "pick")
ok(gi ~= nil, "the DUNGEONS group header is drawn in the Pick Up lane")
ok(gRow and plain(gRow.title:GetText()):find("DUNGEONS", 1, true) ~= nil, "the Pick Up bar reads DUNGEONS")
ok(gRow and plain(gRow.info:GetText()) == cPick.inRange .. " in range", "the Pick Up badge counts the dungeons in range: " .. tostring(gRow and gRow.info:GetText()))
ok(gRow and gRow.dgTick and gRow.dgTick._shown, "the Pick Up group bar has its blue edge tick")
-- Pick Up DUNGEONS sits at the bottom, below outdoor zone headers
local lastOutdoorPick = 0
for i, r in ipairs(shownRows("pick")) do
    if r.tlHeader and r.tlHeader:find("^zone:") then lastOutdoorPick = i end
end
ok(lastOutdoorPick < gi, "Pick Up DUNGEONS sits below outdoor zone headers (" .. lastOutdoorPick .. " < " .. tostring(gi) .. ")")
-- Empty QUESTING and TURN IN hide DUNGEONS header completely
ok(indexOfHeader(DG.laneKey("quest"), "quest") == nil, "Questing hides DUNGEONS header when activeIncomplete == 0")
ok(indexOfHeader(DG.laneKey("turn"), "turn") == nil, "Turn In hides DUNGEONS header when readyToTurnIn == 0")

-- Pick Up sub-headers at 0/N: exact text, progress, collapsed summary
local heads = {}
for _, r in ipairs(shownRows("pick")) do
    if r.tlHeader and r.tlHeader:find("^pick:dungeons:") then heads[#heads + 1] = r end
end
ok(#heads == cPick.inRange, "one sub-header per dungeon in range in Pick Up (" .. #heads .. ")")
for i, g in ipairs(cPick.groups) do
    local h = heads[i]
    ok(h and plain(h.title:GetText()):find(plain(DG.headerTitle(g)), 1, true) ~= nil and h.dgCount and h.dgCount:GetText() == DG.countText(g), g.key .. " sub-header reads Name " .. DG.DOT .. " range on line 1 and X of Y picked up on line 2")
    ok(h and h.title:GetText():find("|cff56B4FF", 1, true) ~= nil, g.key .. " Pick Up sub-header tints range #56B4FF")
    ok(h and h.title._wrap == false and h.title._maxLines == 1, g.key .. " sub-header title is one line (no wrap)")
    ok(h and h.dgCount._shown and h.dgCount._wrap == false and h.dgCount._pts[#h.dgCount._pts][1] == "TOPRIGHT", g.key .. " count line stops short of the progress pill")
    ok(h and h.info:GetText() == "0 / " .. g.total, g.key .. " at 0 picked up shows 0 / " .. g.total)
end

-- dungeons start collapsed in Pick Up: sub-headers with their one-line summary, no pickup rows
do
    local pickups = 0
    for _, r in ipairs(shownRows("pick")) do
        if r.questRow and r.questRow.dungeon then pickups = pickups + 1 end
    end
    ok(pickups == 0 and heads[1].title:GetText():find("PlusButton", 1, true) ~= nil, "dungeons start collapsed in Pick Up")
    ok(heads[1]:GetHeight() == UI.SUB_H_SUMMARY and heads[1].dgNote:GetText() == DG.collapsedSummary(cPick.groups[1]), "a collapsed Pick Up sub-header shows its giver summary")
end

-- Expand dungeons in Pick Up and verify pickup rows + click-to-route
for _, g in ipairs(cPick.groups) do DG.setCollapsed(g.key, false) end
paint()
local g1 = cPick.groups[1]
local rows = subRowsOf("pick", DG.headerKey(g1.key, "pick"))
ok(#rows == #g1.pickRows, "expanded Pick Up dungeon lists every unpicked quest (" .. #rows .. " of " .. #g1.pickRows .. ")")
local first = rows[1]
ok(first and first.lvl.text:GetText() == g1.pickRows[1].chip, "row carries the level chip " .. g1.pickRows[1].chip)
ok(first and plain(first.title:GetText()):find(g1.pickRows[1].name, 1, true) ~= nil, "row carries the quest title")
ok(first and plain(first.info:GetText()):find(g1.pickRows[1].giver, 1, true) ~= nil and plain(first.info:GetText()):find(g1.pickRows[1].town, 1, true) ~= nil, "row carries the giver and town")
ok(first and plain(first.dgNote:GetText()) == g1.pickRows[1].travel and first.dgNote._shown, "row carries the travel note")
ok(first and first.questRow and first.questRow.available == true and first.questRow.questID == g1.pickRows[1].qid, "an unpicked row routes to its giver like a Pick Up row")
ok(first and first:GetHeight() == UI.ROW_H and first._alpha == 1, "an unpicked row is bright and " .. UI.ROW_H .. " px tall")
local okClick = pcall(first._scripts.OnClick, first, "LeftButton")
ok(okClick and (NAV.sel[g1.pickRows[1].qid] ~= nil or T.selQid == g1.pickRows[1].qid), "clicking a pickup row adds it to the trip")
NAV.Clear(true)

-- 2. Partial dungeon split across all 3 columns:
-- Level 20 Alliance: Wailing Caverns (0/3, unpicked only) + The Deadmines (5 of 6 picked up:
-- 1 unpicked [92753], 3 active incomplete [166,167,168], 2 ready to turn in [214,2040]).
level = 20
completedMap = { [155] = true, [2041] = true, [92752] = true }
local savedLogRows = logRows
logRows = {
    { isHeader = true, title = "Westfall" },
    { questID = 166, title = "The Defias Brotherhood", level = 22 },
    { questID = 167, title = "Oh Brother...", level = 20 },
    { questID = 168, title = "Collecting Memories", level = 18 },
    { questID = 214, title = "Red Silk Bandanas", level = 17, isComplete = true },
    { questID = 2040, title = "Underground Assault", level = 20, isComplete = true },
    { isHeader = true, title = "Duskwood" },
    { questID = 174, title = "The Lost Ingots", level = 29 },
}
logged = { [166] = 2, [167] = 3, [168] = 4, [214] = 5, [2040] = 6, [174] = 8 }
completeInLog = { [214] = true, [2040] = true }
DG.setCollapsed("wc", true)
DG.setCollapsed("dm", false)
paint()

-- 2a. Wailing Caverns (0/3) lives ONLY in Pick Up with "0 / 3" and giver subline
local _, wcSubP = indexOfHeader(DG.headerKey("wc", "pick"), "pick")
ok(wcSubP ~= nil, "0/3 Wailing Caverns appears in Pick Up")
ok(wcSubP and wcSubP.info:GetText() == "0 / 3", "0/3 WC shows '0 / 3' pill")
ok(wcSubP and wcSubP.dgNote._shown and wcSubP.dgNote:GetText() == "Inside Wailing Caverns" .. DG.DOT .. "2 quests ready", "0/3 WC shows giver subline: " .. tostring(wcSubP and wcSubP.dgNote:GetText()))
ok(indexOfHeader(DG.headerKey("wc", "quest"), "quest") == nil, "0/3 WC never appears in Questing")
ok(indexOfHeader(DG.headerKey("wc", "turn"), "turn") == nil, "0/3 WC never appears in Turn In")

-- 2b. Partial Deadmines in PICK UP: only 1 unpicked quest (92753) with "1 left"
local _, dmSubP = indexOfHeader(DG.headerKey("dm", "pick"), "pick")
ok(dmSubP ~= nil and dmSubP.info:GetText() == "1 left", "partial DM in Pick Up shows compact count '1 left': " .. tostring(dmSubP and dmSubP.info:GetText()))
local dmPickRows = subRowsOf("pick", DG.headerKey("dm", "pick"))
ok(#dmPickRows == 1 and dmPickRows[1].questRow and dmPickRows[1].questRow.questID == 92753, "partial DM in Pick Up shows only the 1 unpicked quest (92753)")

-- 2c. Partial Deadmines in QUESTING: #A58BFF group, 5 / 6 progress bar, only 3 active incomplete quests
local qi, qGroup = indexOfHeader(DG.laneKey("quest"), "quest")
local _, dmSubQ = indexOfHeader(DG.headerKey("dm", "quest"), "quest")
ok(qi ~= nil and qGroup and qGroup.dgTick and qGroup.dgTick._shown, "Questing shows #A58BFF DUNGEONS group when activeIncomplete > 0")
ok(dmSubQ ~= nil and dmSubQ.info:GetText() == "5 / 6", "partial DM in Questing keeps 5 / 6 progress bar: " .. tostring(dmSubQ and dmSubQ.info:GetText()))
ok(dmSubQ and dmSubQ.title:GetText():find("|cffA58BFF", 1, true) ~= nil, "Questing sub-header tints range #A58BFF")
local dmQuestRows = subRowsOf("quest", DG.headerKey("dm", "quest"))
ok(#dmQuestRows == 3, "partial DM in Questing shows only the 3 active incomplete quests (" .. #dmQuestRows .. ")")

-- 2d. Partial Deadmines in TURN IN: #47D18C group, standard Turn In checkboxes, level badges, NPC/zone lines, XP folded into Turn In total without double-counting
local ti, tGroup = indexOfHeader(DG.laneKey("turn"), "turn")
local _, dmSubT = indexOfHeader(DG.headerKey("dm", "turn"), "turn")
ok(ti ~= nil and tGroup and tGroup.dgTick and tGroup.dgTick._shown, "Turn In shows #47D18C DUNGEONS group when readyToTurnIn > 0")
ok(dmSubT ~= nil and dmSubT.info:GetText() == "2 ready", "partial DM in Turn In shows '2 ready': " .. tostring(dmSubT and dmSubT.info:GetText()))
ok(dmSubT and dmSubT.title:GetText():find("|cff47D18C", 1, true) ~= nil, "Turn In sub-header tints range #47D18C")
local dmTurnRows = subRowsOf("turn", DG.headerKey("dm", "turn"))
ok(#dmTurnRows == 2, "partial DM in Turn In shows only the 2 ready-to-turn-in quests (" .. #dmTurnRows .. ")")
local st = NAV.stripState or {}
local expectedTurnXP = 0
for _, it in ipairs(st.items or {}) do expectedTurnXP = expectedTurnXP + (it.xp or 0) end
ok(expectedTurnXP > 0 and T.lastCounts.best == expectedTurnXP, "Turn In total XP includes dungeon turn-ins without double-counting (" .. tostring(T.lastCounts.best) .. " vs " .. tostring(expectedTurnXP) .. ")")
ok(T.lastCounts.ready == 2, "Turn In ready count is 2 (" .. tostring(T.lastCounts.ready) .. ")")
local figs = T.lanes.turn.figs
ok(figs and plain(figs.listL:GetText()):find(NAV.comma(expectedTurnXP), 1, true) ~= nil, "Turn In footer lists exact total XP: " .. tostring(figs and plain(figs.listL:GetText())))
ok(figs and plain(figs.nextL:GetText()):find("Next level", 1, true) ~= nil, "Turn In Next level footer renders cleanly")
for _, tr in ipairs(dmTurnRows) do
    ok(tr.qmCheck and tr.qmCheck._shown, "Turn In dungeon row has standard checkbox")
    ok(tr.lvl and tr.lvl:IsShown(), "Turn In dungeon row has level badge")
    ok(tr.info and tr.info:GetText() ~= "", "Turn In dungeon row has NPC/zone subline")
end

-- 2d-align. DUNGEONS root header and sub-headers align flush left (x=0, full width) with root zone headers across all 3 lanes
do
    local function xOffsets(r)
        local leftX, rightX
        for _, pt in ipairs((r and r._pts) or {}) do
            if pt[1] == "TOPLEFT" then leftX = pt[4] end
            if pt[1] == "TOPRIGHT" then rightX = pt[4] end
        end
        return leftX, rightX
    end
    for _, lane in ipairs({ "pick", "quest", "turn" }) do
        local _, dgHead = indexOfHeader(DG.laneKey(lane), lane)
        local dlx, drx = xOffsets(dgHead)
        ok(dlx == 0 and drx == 0, lane .. " DUNGEONS root header sits flush left/right (x=" .. tostring(dlx) .. "," .. tostring(drx) .. ")")
        local _, dgSub = indexOfHeader(DG.headerKey("dm", lane), lane)
        local slx, srx = xOffsets(dgSub)
        ok(slx == 0 and srx == 0, lane .. " DUNGEONS sub-header sits flush left/right (x=" .. tostring(slx) .. "," .. tostring(srx) .. ")")
        -- Compare against a root zone header in the same lane when present
        for _, r in ipairs(shownRows(lane)) do
            if r.tlHeader and not tostring(r.tlHeader):find("dungeons", 1, true) and r.tlHeader ~= qm.Attune.KEY then
                local zlx, zrx = xOffsets(r)
                ok(dlx == zlx and drx == zrx, lane .. " DUNGEONS root header x-offsets match root zone header (" .. tostring(dlx) .. "==" .. tostring(zlx) .. ", " .. tostring(drx) .. "==" .. tostring(zrx) .. ")")
                break
            end
        end
    end
end

-- 2e. ZERO duplicate quest rows across ALL 3 columns (including outdoor zones)
do
    local seenAll, dupes = {}, 0
    for _, lane in ipairs({ "pick", "quest", "turn" }) do
        for _, r in ipairs(shownRows(lane)) do
            local qid = r.questRow and r.questRow.questID
            if qid and (qid == 166 or qid == 167 or qid == 168 or qid == 214 or qid == 2040 or qid == 92753) then
                if seenAll[qid] then dupes = dupes + 1 end
                seenAll[qid] = lane
            end
        end
    end
    ok(dupes == 0, "zero duplicate Deadmines quest rows across all 3 columns (" .. dupes .. " dupes)")
    ok(seenAll[92753] == "pick" and seenAll[166] == "quest" and seenAll[167] == "quest" and seenAll[168] == "quest" and seenAll[214] == "turn" and seenAll[2040] == "turn", "every Deadmines quest appears in its exact single column")
end

-- 3. Order in Questing: ATTUNEMENTS, then DUNGEONS, then outdoor zone groups
logRows[#logRows + 1] = { questID = 4743, title = "Seal of Ascension", level = 58 }
paint()
local ai = indexOfHeader(qm.Attune.KEY, "quest")
local di = indexOfHeader(DG.laneKey("quest"), "quest")
local zi
for i, r in ipairs(shownRows("quest")) do
    if r.tlHeader and r.tlHeader:find("^quest:") and not r.tlHeader:find("^quest:dungeons") and r.tlHeader ~= qm.Attune.KEY and not zi then zi = i end
end
ok(ai and di and ai < di, "Questing DUNGEONS sits right under ATTUNEMENTS")
ok(not zi or di < zi, "outdoor zone groups follow DUNGEONS in Questing")
logRows[#logRows] = nil

-- 4. All picked-up quests complete (unpicked == 0, activeIncomplete == 0, readyToTurnIn == 6):
-- Deadmines leaves Questing and Pick Up, appears ONLY in Turn In; Questing hides DUNGEONS header!
logRows = {
    { isHeader = true, title = "Westfall" },
    { questID = 166, title = "The Defias Brotherhood", level = 22, isComplete = true },
    { questID = 167, title = "Oh Brother...", level = 20, isComplete = true },
    { questID = 168, title = "Collecting Memories", level = 18, isComplete = true },
    { questID = 214, title = "Red Silk Bandanas", level = 17, isComplete = true },
    { questID = 2040, title = "Underground Assault", level = 20, isComplete = true },
    { questID = 92753, title = "Destruction in Deadmines", level = 18, isComplete = true },
}
logged = { [166] = 2, [167] = 3, [168] = 4, [214] = 5, [2040] = 6, [92753] = 7 }
completeInLog = { [166] = true, [167] = true, [168] = true, [214] = true, [2040] = true, [92753] = true }
paint()
ok(indexOfHeader(DG.headerKey("dm", "pick"), "pick") == nil, "all-ready DM leaves Pick Up")
ok(indexOfHeader(DG.laneKey("quest"), "quest") == nil, "all-ready DM leaves Questing and hides Questing DUNGEONS header")
local dmAllTurnRows = subRowsOf("turn", DG.headerKey("dm", "turn"))
ok(#dmAllTurnRows == 6, "all-ready DM appears ONLY in Turn In with all 6 quests (" .. #dmAllTurnRows .. ")")

-- Restore level 30 baseline for collapse & notice tests
level = 30
logRows = savedLogRows
logged = {}
completedMap = {}
completeInLog = {}
DG.setClosed(false)
for _, d in ipairs(DG.list()) do DG.setCollapsed(d.key, true) end
paint()

-- 5. Collapse toggles are saved in QUESTMEISTER_DB (Pick Up lane)
local c30 = DG.collectForLane("pick", {})
local g30 = c30.groups[1]
local _, sub = indexOfHeader(DG.headerKey(g30.key, "pick"), "pick")
sub._scripts.OnClick(sub, "LeftButton")
ok(DG.isCollapsed(g30.key, "pick") == false, "expanding a Pick Up dungeon saves state")
_, sub = indexOfHeader(DG.headerKey(g30.key, "pick"), "pick")
sub._scripts.OnClick(sub, "LeftButton")
ok(DG.isCollapsed(g30.key, "pick") == true, "collapsing a Pick Up dungeon saves state")
_, gRow = indexOfHeader(DG.laneKey("pick"), "pick")
gRow._scripts.OnClick(gRow, "LeftButton")
ok(DG.closed("pick") == true, "closing Pick Up DUNGEONS is saved")
local anySub = false
for _, r in ipairs(shownRows("pick")) do if r.tlHeader and r.tlHeader:find("^pick:dungeons:") then anySub = true end end
ok(not anySub, "a closed DUNGEONS group hides its dungeons")
_, gRow = indexOfHeader(DG.laneKey("pick"), "pick")
gRow._scripts.OnClick(gRow, "LeftButton")
ok(DG.closed("pick") == false and indexOfHeader(DG.headerKey(g30.key, "pick"), "pick") ~= nil, "reopening Pick Up DUNGEONS brings the dungeons back")

-- 6. Independent of the pick-list toggle
for _, v in ipairs({ true, false }) do
    QUESTMEISTER_DB.settings.includeDungeonQuests = v
    paint()
    local _, row = indexOfHeader(DG.laneKey("pick"), "pick")
    ok(row ~= nil and row.info:GetText() == c30.inRange .. " in range", "the group does not depend on Include dungeon and raid quests (" .. tostring(v) .. ")")
end

-- 6. Events are registered and reach the engine
local ev = _G.QuestmeisterDungeonEvents
ok(ev ~= nil, "the dungeon event frame exists")
for _, e in ipairs({ "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "PLAYER_ENTERING_WORLD", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED" }) do
    ok(ev and ev._events[e], "registers " .. e)
end
local function fireDG(e, a) ev._scripts.OnEvent(ev, e, a) end
local function notices() local out = {} for key, f in pairs(UI.notices) do if f._shown then out[#out + 1] = f end end return out end

local function fresh()
    DG.reset()
    DG.onNotice = UI.refresh
    QUESTMEISTER_DB.dungeons = nil
    UI.shownOrder = {}
    for _, f in pairs(UI.notices) do f:Hide() end
    combat = false
end

-- tracker low on the screen: the notice sits directly above it
fresh()
qm.LS.ensure()
local tracker = qm.LS.frame
tracker._w, tracker._top = 256, 500
tracker:Show()
level = 29
fireDG("PLAYER_ENTERING_WORLD")
ok(DG.lastLevel == 29, "PLAYER_ENTERING_WORLD records the level")
level = 30
fireDG("PLAYER_LEVEL_UP", 30)
local shown = notices()
ok(#shown >= 1 and #DG.active == #shown, "a level-up that opens a dungeon shows its notice (" .. #shown .. ")")
local n1 = shown[1]
ok(n1 and plain(n1.eyebrow:GetText()) == "LEVEL 30" .. DG.DOT .. "DUNGEON UNLOCKED", "eyebrow reads LEVEL 30 " .. DG.DOT .. " DUNGEON UNLOCKED: " .. tostring(n1 and n1.eyebrow:GetText()))
local act = DG.active[1]
ok(n1 and plain(n1.message:GetText()) == act.text, "message reads <Dungeon> is in range " .. DG.DOT .. " N quests to pick up: " .. tostring(n1 and plain(n1.message:GetText())))
ok(n1 and n1.message:GetText():find("|cffa58bff" .. act.name, 1, true) ~= nil, "the dungeon name is violet")
ok(n1 and n1.show.label:GetText() == "Show" and n1.later.label:GetText() == "Later", "the notice has Show and Later buttons")
local pt = n1 and n1._pts[1]
ok(UI.mode == "above" and pt and pt[1] == "BOTTOMRIGHT" and pt[2] == tracker and pt[3] == "TOPRIGHT" and pt[5] == 8, "the notice sits 8 px above the tracker, right edges together")
ok(n1 and n1:GetWidth() == tracker:GetWidth(), "the notice is as wide as the tracker")
ok(n1 and n1._strata == "HIGH" and not (n1._events and next(n1._events)), "the notice takes no events and no keyboard")
if #shown >= 2 then
    local p2 = shown[2]._pts[1]
    ok(p2 and p2[1] == "BOTTOMRIGHT" and p2[3] == "TOPRIGHT" and p2[5] == 8, "further notices stack upward with the same gap")
end
local topY = nil
for _, f in ipairs(shown) do for _, p in ipairs(f._pts) do ok(p[2] ~= UIParent or p[1] ~= "TOP", "no notice is anchored to the top of the screen") end end

-- Later: gone, and never back for this character
local key1 = act.key
n1.later._scripts.OnClick(n1.later)
ok(not n1._shown and DG.noticed(key1), "Later closes the notice")
DG.lastLevel = 29
combat = false
fireDG("PLAYER_LEVEL_UP", 30)
local back = false
for _, n in ipairs(DG.active) do if n.key == key1 then back = true end end
ok(not back, "Later is once per dungeon per character: no second notice")
local stored = QUESTMEISTER_DB.dungeons.noticed["Knore-Forever"]
ok(stored and stored[key1] ~= nil, "the notice is remembered per character in QUESTMEISTER_DB")

-- Show: opens Questmeister at the dungeon, expanded, and closes the notice
fresh()
DG.setClosed(true)
DG.setCollapsed("sm", true)
T.frame:Hide()
level = 30
DG.lastLevel = 29
fireDG("PLAYER_LEVEL_UP", 30)
local smN
for _, f in pairs(UI.notices) do if f.key == "sm" and f._shown then smN = f end end
ok(smN ~= nil, "Scarlet Monastery gets a notice at level 30")
if smN then
    local lane = T.lanes.pick
    lane.scroll._h = 100
    smN.show._scripts.OnClick(smN.show)
    ok(T.frame._shown, "Show opens Questmeister")
    ok(DG.closed("pick") == false and DG.isCollapsed("sm", "pick") == false, "Show expands DUNGEONS and that dungeon")
    ok(not smN._shown and #DG.active == 0, "Show closes the notice")
    ok(indexOfHeader(DG.headerKey("sm", "pick"), "pick") ~= nil, "the dungeon sub-header is drawn in Pick Up")
    ok(lane.scroll._vs ~= nil and lane.scroll._vs >= 0 and UI.scrollKey == nil, "Show scrolls the Pick Up lane to the dungeon")
end

-- tracker near the top of the screen: the stack hangs below it, never in the top fifth
fresh()
tracker._top = 1000
level = 29
fireDG("PLAYER_ENTERING_WORLD")
level = 30
fireDG("PLAYER_LEVEL_UP", 30)
shown = notices()
ok(#shown >= 1 and UI.mode == "below", "near the top of the screen the notice goes under the tracker (" .. tostring(UI.mode) .. ")")
local pb = shown[1] and shown[1]._pts[1]
ok(pb and pb[1] == "TOPRIGHT" and pb[2] == tracker and pb[3] == "BOTTOMRIGHT" and pb[5] == -8, "and keeps the 8 px gap and the right edge")
ok(DG.placement(500, 1080, 1) == "above" and DG.placement(1000, 1080, 1) == "below" and DG.placement(nil, 1080, 1) == "free", "placement rule: above unless it would reach the top fifth")

-- no tracker on screen: a free spot on the right edge, not the top
fresh()
tracker:Hide()
level = 29
fireDG("PLAYER_ENTERING_WORLD")
level = 30
fireDG("PLAYER_LEVEL_UP", 30)
shown = notices()
local pf = shown[1] and shown[1]._pts[1]
ok(UI.mode == "free" and pf and pf[2] == UIParent and pf[3] == "RIGHT", "with no tracker the notice sits at the right edge, mid-screen")
tracker:Show()

-- combat: never displayed; released when combat ends; hidden when combat starts
fresh()
tracker._top = 500
level = 29
fireDG("PLAYER_ENTERING_WORLD")
combat = true
level = 30
fireDG("PLAYER_LEVEL_UP", 30)
ok(#notices() == 0 and #DG.pending >= 1, "no notice appears in combat")
combat = false
fireDG("PLAYER_REGEN_ENABLED")
ok(#notices() >= 1 and #DG.pending == 0, "leaving combat releases the waiting notices")
combat = true
fireDG("PLAYER_REGEN_DISABLED")
ok(#notices() == 0 and #DG.active >= 1, "starting combat hides a notice without losing it")
combat = false
fireDG("PLAYER_REGEN_ENABLED")
ok(#notices() >= 1, "and it comes back after combat")

-- quest changes refresh: a notice closes once its dungeon has nothing left to pick up
fresh()
level = 29
fireDG("PLAYER_ENTERING_WORLD")
level = 30
fireDG("PLAYER_LEVEL_UP", 30)
ok(#DG.active >= 1, "notices are up before the quests change")
local ready = {}
for _, n in ipairs(DG.active) do ready[#ready + 1] = n.key end
local doneAll = {}
for _, k in ipairs(ready) do for _, q in ipairs(DG.find(k).quests) do logged[q.id] = 1 end end
fireDG("QUEST_ACCEPTED")
for i = 1, 5 do runDue() end
ok(#DG.active == 0 and #notices() == 0, "a notice closes when its quests have all been picked up")
logged = {}

-- source checks
local function readAll(p) local f = io.open(p, "rb") local s = f:read("*a") f:close() return s end
local panel = readAll(REPO .. "/Questmeister/DungeonPanel.lua")
ok(not panel:find("SetFrameStrata%(\"BACKGROUND\"%)"), "the notice is above the world")
local toc = readAll(REPO .. "/Questmeister/Questmeister.toc")
local pPanel, pLodestar, pLanes = toc:find("DungeonPanel.lua", 1, true), toc:find("Lodestar.lua", 1, true), toc:find("Lanes.lua", 1, true)
ok(pPanel and pLodestar and pLanes and pPanel > pLodestar and pPanel > pLanes, "toc loads DungeonPanel.lua after Lanes.lua and Lodestar.lua")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
