-- Stubbed Lua 5.1 checks for Questmeister 0.2.6.1 quest suppression and the Rescan button.
-- Usage: lua5.1 tools/test_suppress.lua <repo>

local REPO = arg[1] or "."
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

local combatOn = false
function InCombatLockdown()
    return combatOn
end

local function dummy()
    return nil
end

local function newObj(objType, parent)
    local o = {
        _scripts = {}, _hooks = {}, _events = {}, _shown = false, _w = 100, _h = 100,
        _parent = parent, _points = {}, _alpha = 1, _vc = { 1, 1, 1, 1 },
        _tex = "", _kids = {}, _text = "", _type = objType or "Frame",
        _level = 1, _movable = false, _clamped = false, _userPlaced = nil,
        _dontSave = nil, _dragBtn = nil, _mouse = false,
        _startN = 0, _stopN = 0,
    }
    local names = {
        "SetParent", "SetPoint", "ClearAllPoints", "SetFrameStrata", "SetFrameLevel",
        "SetMovable", "SetClampedToScreen", "EnableMouse", "RegisterForDrag",
        "SetScale", "SetAllPoints", "SetID", "SetJustifyH", "SetJustifyV",
        "SetFontObject", "SetTextColor", "SetVertexColor", "SetTexCoord", "SetTexture",
        "SetColorTexture", "SetSnapToPixelGrid", "SetShown", "Raise", "Lower",
        "SetScript", "HookScript", "GetScript", "RegisterEvent", "UnregisterEvent",
        "Show", "Hide", "IsShown", "IsVisible", "GetWidth", "GetHeight", "GetSize",
        "SetWidth", "SetHeight", "SetSize", "SetText", "GetText", "GetParent",
        "GetName", "GetObjectType", "CreateFontString", "CreateTexture", "CreateLine",
        "SetBlendMode", "SetAlpha", "GetAlpha", "SetShadowColor", "SetShadowOffset",
        "SetFont", "SetWordWrap", "SetRotation", "GetPoint", "RegisterForClicks",
        "GetVertexColor", "GetTexture", "SetGradient", "SetGradientAlpha",
        "SetUserPlaced", "SetDontSavePosition", "StartMoving", "StopMovingOrSizing",
        "GetFrameLevel", "GetEffectiveScale", "GetTop",
    }
    for _, m in ipairs(names) do
        if o[m] == nil then
            o[m] = dummy
        end
    end
    o.SetScript = function(self, what, fn) self._scripts[what] = fn end
    o.GetScript = function(self, what) return self._scripts[what] end
    o.HookScript = function(self, what, fn)
        self._hooks[what] = self._hooks[what] or {}
        self._hooks[what][#self._hooks[what] + 1] = fn
    end
    o.SetMovable = function(self, v) self._movable = v and true or false end
    o.SetClampedToScreen = function(self, v) self._clamped = v and true or false end
    o.EnableMouse = function(self, v) self._mouse = v and true or false end
    o.RegisterForDrag = function(self, btn) self._dragBtn = btn end
    o.SetUserPlaced = function(self, v) self._userPlaced = v and true or false end
    o.SetDontSavePosition = function(self, v) self._dontSave = v and true or false end
    o.StartMoving = function(self) self._startN = (self._startN or 0) + 1 end
    o.StopMovingOrSizing = function(self) self._stopN = (self._stopN or 0) + 1 end
    o.SetFrameLevel = function(self, n) self._level = n end
    o.GetFrameLevel = function(self) return self._level end
    o.Show = function(self) self._shown = true end
    o.Hide = function(self) self._shown = false end
    o.IsShown = function(self) return self._shown end
    o.IsVisible = function(self) return self._shown end
    o.GetWidth = function(self) return self._w end
    o.GetHeight = function(self) return self._h end
    o.GetSize = function(self) return self._w, self._h end
    o.SetWidth = function(self, v) self._w = v end
    o.SetHeight = function(self, v) self._h = v end
    o.SetSize = function(self, w, h) self._w, self._h = w, h end
    o.SetAllPoints = function(self, rel) self._all = rel or true end
    o.ClearAllPoints = function(self) self._points = {} end
    o.SetPoint = function(self, ...) self._points[#self._points + 1] = { ... } end
    o.GetPoint = function(self, n)
        local p = self._points[n or #self._points]
        if not p then
            return nil
        end
        return p[1], p[2], p[3], p[4], p[5]
    end
    o.GetParent = function(self) return self._parent end
    o.GetName = function(self) return self._name end
    o.SetTexture = function(self, pth) self._tex = pth end
    o.GetTexture = function(self) return self._tex end
    o.SetColorTexture = function(self, r, g, b, a) self._vc = { r, g, b, a or 1 } end
    o.SetVertexColor = function(self, r, g, b, a) self._vc = { r, g, b, a or 1 } end
    o.GetVertexColor = function(self)
        local v = self._vc or { 1, 1, 1, 1 }
        return v[1], v[2], v[3], v[4]
    end
    o.SetRotation = function(self, ang) self._rot = ang end
    o.SetFont = function(self, pth, size) self._font = pth; return true end
    o.SetFontObject = function(self, obj) self._font = obj end
    o.GetFont = function(self) return self._font end
    o.SetText = function(self, s)
        if self._type == "FontString" and not self._font then
            error("FontString:SetText(): Font not set")
        end
        self._text = s
    end
    o.GetText = function(self) return self._text end
    o.SetTextColor = function(self, r, g, b, a) self._tc = { r, g, b, a or 1 } end
    o.SetAlpha = function(self, a) self._alpha = a end
    o.CreateFontString = function(self)
        local fs = newObj("FontString", self)
        self._kids[#self._kids + 1] = fs
        return fs
    end
    o.CreateTexture = function(self)
        local tx = newObj("Texture", self)
        self._kids[#self._kids + 1] = tx
        return tx
    end
    o.CreateLine = function(self) return newObj("Line", self) end
    o.RegisterEvent = function(self, e) self._events[e] = true end
    return o
end

function CreateFrame(objType, name, parent)
    local f = newObj(objType, parent)
    f._name = name
    if name then
        _G[name] = f
    end
    if parent and parent._kids then
        parent._kids[#parent._kids + 1] = f
    end
    return f
end

UIParent = newObj("Frame")
UIParent._shown = true
MinimapCluster = newObj("Frame")
MinimapCluster._shown = true
MinimapCluster._name = "MinimapCluster"
_G.MinimapCluster = MinimapCluster
UISpecialFrames = {}
GameTooltip = newObj("GameTooltip")

local afterQ, tickers = {}, {}
C_Timer = {
    After = function(sec, fn)
        afterQ[#afterQ + 1] = { sec = sec, fn = fn }
    end,
    NewTicker = function(sec, fn)
        local t = { sec = sec, fn = fn, cancelled = false }
        t.Cancel = function(self)
            self.cancelled = true
        end
        tickers[#tickers + 1] = t
        return t
    end,
}

function GetPlayerFacing()
    return 0.25
end

QUESTMEISTER_DB = { settings = { lodestar = true, lodestarRows = 3, pickerMode = true, lanesGlass = false } }

local NAV = {}
NAV.on = function(key)
    return QUESTMEISTER_DB.settings[key] and true or false
end
NAV.num = function(key, lo, hi)
    local v = tonumber(QUESTMEISTER_DB.settings[key]) or lo
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end
NAV.playerPos = function()
    return { map = 1429, x = 0.42, y = 0.50 }
end
NAV.yards = function(a, b)
    if type(b) == "table" and type(b._yards) == "number" then
        return b._yards
    end
    return 140
end
NAV.STAR = "*"
NAV.G = {
    compass = function(here, dest)
        return "N", 0.4
    end,
}
NAV.G.aimTexture = function(tex, here, dest, facing, rgb)
    if rgb then
        tex:SetVertexColor(rgb[1], rgb[2], rgb[3], 1)
    end
    local _, ang = NAV.G.compass(here, dest)
    tex:SetRotation(ang - facing)
    return true
end
NAV.PK = {}
NAV.PK.Open = function()
    return true
end
NAV.TL = {
    markSelected = function(qid)
        NAV.TL.selQid = qid
    end,
}

local QM = { NAV = NAV }
QM.public = function(v) return v end
QM.pcallVal = function(fn, ...)
    if type(fn) ~= "function" then return nil end
    local okv, a, b, c, d = pcall(fn, ...)
    if not okv then return nil end
    return a, b, c, d
end
QM.asNumber = function(v) return tonumber(v) end

-- ---------------------------------------------------------------- extra stubs
local function readAll(path)
    local fh = io.open(path, "r")
    if not fh then
        return ""
    end
    local s = fh:read("*a")
    fh:close()
    return s
end

-- Record clicks registered on frames.
local baseCreate = CreateFrame
function CreateFrame(objType, name, parent, tmpl)
    local f = baseCreate(objType, name, parent, tmpl)
    f.RegisterForClicks = function(self, ...)
        self._clicks = { ... }
    end
    f._tmpl = tmpl
    -- Widget methods the shared stub lacks are harmless no-ops here.
    for _, m in ipairs({ "SetToplevel", "SetMinMaxValues", "SetValue", "SetStatusBarTexture", "SetStatusBarColor",
        "SetVerticalScroll", "SetScrollChild", "GetVerticalScroll", "GetVerticalScrollRange", "EnableMouseWheel",
        "SetHighlightTexture", "SetNormalTexture", "SetPushedTexture", "SetBackdrop", "SetBackdropColor",
        "SetBackdropBorderColor", "SetMaxLines", "SetNonSpaceWrap", "SetHitRectInsets", "SetClipsChildren",
        "SetOrientation", "SetThumbTexture", "SetEnabled", "Enable", "Disable", "LockHighlight", "UnlockHighlight",
        "SetChecked", "GetChecked", "SetDisabledFontObject", "SetHighlightFontObject", "GetFontString", "Click" }) do
        if f[m] == nil then
            f[m] = function() return nil end
        end
    end
    return f
end

function UnitName() return "Cuddly" end
function GetRealmName() return "Forever" end
function GetAddOnMetadata() return "0.2.6.1" end
function tinsert(t, v) t[#t + 1] = v end
function strtrim(s, chars)   -- WoW: strtrim(str, chars) trims the characters in chars (default whitespace)
    s = tostring(s or "")
    local set = "%s"
    if chars ~= nil then
        set = "[" .. (tostring(chars):gsub("[%^%]%-%%]", "%%%0")) .. "]"
    end
    return (s:match("^" .. set .. "*(.-)" .. set .. "*$"))
end
BackdropTemplateMixin = nil

-- Stock dropdown stubs: record what the menu would show.
local menuShown, menuItems, toggled = 0, {}, 0
function UIDropDownMenu_CreateInfo() return {} end
function UIDropDownMenu_Initialize(frame, fn, mode)
    frame._init, frame._mode = fn, mode
end
function UIDropDownMenu_AddButton(info, level)
    menuItems[#menuItems + 1] = info
end
function ToggleDropDownMenu(level, value, frame, anchor)
    toggled = toggled + 1
    menuItems = {}
    frame._init(frame, 1)
end
local closed = 0
function CloseDropDownMenus() closed = closed + 1 end

local QM = { NAV = {} }
local NAV = QM.NAV
NAV.on = function(key) return QUESTMEISTER_DB.settings and QUESTMEISTER_DB.settings[key] and true or false end
NAV.sel = {}
QM.public = function(v) return v end
QM.pcallVal = function(fn, ...)
    local okv, a, b, c, d = pcall(fn, ...)
    if not okv then return nil end
    return a, b, c, d
end
QM.asNumber = function(v) return tonumber(v) end
QM.characterKey = function() return "Cuddly-Forever" end

local function load(file)
    local chunk, err = loadfile(REPO .. "/Questmeister/" .. file)
    if not chunk then
        error(file .. ": " .. tostring(err))
    end
    chunk("Questmeister", QM)
end

QUESTMEISTER_DB = { settings = { lodestar = true, lodestarRows = 3, pickerMode = true, lanesGlass = false } }
Questmeister = {}
local refreshed, pickRefreshed = 0, 0
function Questmeister.RefreshQuestLog() refreshed = refreshed + 1 end
function Questmeister.RefreshQuestPickList() pickRefreshed = pickRefreshed + 1 end

-- ---------------------------------------------------------------- store (Core.lua)
do
    -- Core.lua needs the real db(); load it with the stubs above.
    local saveQM = QM
    local coreQM = { NAV = {} }
    local chunk, err = loadfile(REPO .. "/Questmeister/Core.lua")
    if not chunk then
        error("Core.lua: " .. tostring(err))
    end
    local realDB = QUESTMEISTER_DB
    local okLoad, loadErr = pcall(chunk, "Questmeister", coreQM)
    ok(okLoad, "Core.lua loads with stubs" .. (okLoad and "" or (": " .. tostring(loadErr))))
    local S = coreQM.SUPPRESS
    ok(type(S) == "table", "Core exports QM.SUPPRESS")
    if type(S) == "table" then
        QUESTMEISTER_DB = { settings = {} }
        ok(S.count() == 0 and S.is(1234) == false, "store starts empty")
        ok(S.add(1234, "Lieutenant Fangor") == true, "add by questID succeeds")
        ok(S.is(1234) and S.is("1234"), "questID is found as number or string")
        ok(S.count() == 1, "count is 1")
        ok(type(QUESTMEISTER_DB.suppressed) == "table", "store lives in QUESTMEISTER_DB.suppressed")
        local set = QUESTMEISTER_DB.suppressed["Cuddly-Forever"]
        ok(type(set) == "table" and set[1234] == "Lieutenant Fangor", "store is per character and keyed by questID")
        ok(S.add(5678) == true and S.count() == 2, "second quest added without a title")
        ok(S.add(nil) == false and S.add("x") == false, "a bad questID is refused")
        local kept = S.filter({ { questID = 1234 }, { questID = 9 }, { id = 5678 }, { id = 10 } })
        ok(#kept == 2 and kept[1].questID == 9 and kept[2].id == 10, "filter drops suppressed recs (questID or id)")
        local src = { { questID = 1 } }
        S.clear()
        ok(S.filter(src) == src, "filter returns the same table when nothing is suppressed")
        QUESTMEISTER_DB.suppressed = { ["Cuddly-Forever"] = { [7] = true }, ["Other-Forever"] = { [8] = true } }
        ok(S.is(7) and not S.is(8), "another character's suppressions do not apply")
        ok(S.clear() == 1, "clear returns how many came back")
        ok(S.count() == 0 and S.is(7) == false, "clear empties this character")
        ok(QUESTMEISTER_DB.suppressed["Other-Forever"][8] == true, "clear leaves other characters alone")
    end
    QUESTMEISTER_DB = realDB
    QM.SUPPRESS = S
end

-- ---------------------------------------------------------------- menu (Chrome.lua)
load("Chrome.lua")
local S = QM.SUPPRESS
QUESTMEISTER_DB = { settings = { lodestar = true, lodestarRows = 3, pickerMode = true, lanesGlass = false } }
ok(type(QM.OpenSuppressMenu) == "function", "Chrome defines the menu opener")

combatOn = true
ok(QM.OpenSuppressMenu({ questID = 100, title = "Wrathbend Ore" }) == false and toggled == 0, "combat blocks the menu")
combatOn = false
ok(QM.OpenSuppressMenu({ title = "No id" }) == false, "a row with no questID opens nothing")
ok(QM.OpenSuppressMenu({ questID = 100, title = "Wrathbend Ore" }) == true and toggled == 1, "the menu opens out of combat")
ok(_G.QuestmeisterSuppressMenu and _G.QuestmeisterSuppressMenu._tmpl == "UIDropDownMenuTemplate", "menu uses the stock dropdown template")
ok(_G.QuestmeisterSuppressMenu._mode == "MENU", "dropdown runs in MENU mode")
local texts = {}
for _, it in ipairs(menuItems) do texts[#texts + 1] = it.text end
ok(texts[1] == "Wrathbend Ore" and menuItems[1].isTitle, "menu title is the quest name")
ok(texts[2] == "Suppress", "menu offers Suppress")
ok(texts[#texts] == "Cancel", "menu ends with Cancel")
ok(#menuItems == 3, "no Remove from trip item when the quest is not on the trip")
NAV.sel[100] = { seq = 1 }
local removed
NAV.OnRowClick = function(btn, button) removed = { btn = btn, button = button } end
QM.OpenSuppressMenu({ questID = 100, title = "Wrathbend Ore" })
ok(#menuItems == 4 and menuItems[3].text == "Remove from trip", "Remove from trip shows when the quest is on the trip")
menuItems[3].func()
ok(removed and removed.button == "RightButton" and removed.btn.questRow.questID == 100, "Remove from trip keeps the old right-click")
NAV.sel[100] = nil

local refreshedBefore, pickBefore = refreshed, pickRefreshed
local printed = {}
local realPrint = print
print = function(msg) printed[#printed + 1] = msg end
QM.OpenSuppressMenu({ questID = 100, title = "Wrathbend Ore" })
menuItems[2].func()
ok(S.is(100), "Suppress stores the quest")
ok(QUESTMEISTER_DB.suppressed["Cuddly-Forever"][100] == "Wrathbend Ore", "the saved variable holds the title under its questID")
ok(refreshed == refreshedBefore + 1 and pickRefreshed == pickBefore + 1, "Suppress refreshes the lists at once")
ok(#printed == 1 and not printed[1]:match("^%s*$"), "Suppress says so once in chat")
print = realPrint

-- ---------------------------------------------------------------- Lodestar rows
load("Lodestar.lua")
local LS = QM.LS
NAV.TL = NAV.TL or {}
NAV.TL.ensure = function()
    if not NAV.TL.frame then
        local f = CreateFrame("Frame", "QuestmeisterLanesFrame", UIParent)
        f:Hide()
        NAV.TL.frame = f
    end
    return NAV.TL.frame
end
NAV.TL.shown = function() return false end
NAV.TL.markSelected = function() end
local lf = LS.ensure()
local row = LS.rows and LS.rows[1]
ok(row ~= nil, "Lodestar row exists")
local hasRight = false
for _, b in ipairs(row._clicks or {}) do
    if b == "RightButtonUp" then hasRight = true end
end
ok(hasRight, "Lodestar rows register right-click")
-- 0.2.7.32: the click swap lives in Lanes.lua; load it before the Lodestar click checks (the toc loads Lanes before Lodestar).
do
    NAV.STAR = NAV.STAR or "*"
    NAV.Mark = NAV.Mark or function() return "" end
    QM.readLiveQuestLog = QM.readLiveQuestLog or function() return {} end
    QM.setEliteQuestsShown = QM.setEliteQuestsShown or function() end
    QM.eliteQuestsShown = QM.eliteQuestsShown or function() return false end
    QM.questReadyForTurnIn = QM.questReadyForTurnIn or function() return false end
    QM.clickQuestLogButton = QM.clickQuestLogButton or function() end
    local okPre, errPre = pcall(load, "Lanes.lua")
    ok(okPre and NAV.TL and NAV.TL.shiftHide ~= nil, "0.2.7.32: Lanes.lua loads before the Lodestar click checks" .. (okPre and "" or (": " .. tostring(errPre))))
end
local opened
local realOpen = QM.OpenSuppressMenu
QM.OpenSuppressMenu = function(rec) opened = rec; return true end
local rec = { questID = 200, title = "Lieutenant Fangor" }
row.entry = { qid = 200, lane = "pick", row = rec }
row:GetScript("OnClick")(row, "RightButton")
ok(opened == nil, "0.2.7.32: right-click on a Lodestar pick row does not open the menu")
opened = nil
row.entry = { qid = 201, lane = "quest", row = { questID = 201 } }
row:GetScript("OnClick")(row, "RightButton")
ok(opened == nil, "0.2.7.32: right-click on a Lodestar questing row does not open the menu")
opened = nil
row.entry = { qid = 202, lane = "turn", row = { questID = 202 } }
row:GetScript("OnClick")(row, "RightButton")
ok(opened == nil, "a ready turn-in has no Suppress")
local clicked
LS.click = function(entry) clicked = entry end
row.entry = { qid = 203, lane = "pick", row = { questID = 203 } }
row:GetScript("OnClick")(row, "LeftButton")
ok(clicked and clicked.qid == 203 and opened == nil, "left-click still opens Three Lanes on the quest")
local shiftWas, ctrlWas = IsShiftKeyDown, IsControlKeyDown
IsShiftKeyDown = function() return true end
IsControlKeyDown = function() return true end
opened = nil
row.entry = { qid = 204, lane = "pick", row = { questID = 204 } }
row:GetScript("OnClick")(row, "LeftButton")
ok(opened and opened.questID == 204, "Ctrl + Shift + left click on a Lodestar pick row opens the Suppress menu")
IsShiftKeyDown = shiftWas
IsControlKeyDown = ctrlWas
QM.OpenSuppressMenu = realOpen

-- Lodestar collect drops a suppressed questing row.
local logRows = {
    { questID = 301, title = "Keep me", zone = "Redridge Mountains", objectives = {} },
    { questID = 302, title = "Wrathbend Ore", zone = "Redridge Mountains", objectives = {} },
}
QM.readLiveQuestLog = function() return logRows end
QM.prepareQuestLogGroups = function() return {} end
S.add(302, "Wrathbend Ore")
local entries = LS.collect({ map = 1429, x = 0.4, y = 0.5 })
local seen = {}
for _, e in ipairs(entries) do seen[e.qid] = true end
ok(seen[301] and not seen[302], "Lodestar collect hides the suppressed quest and keeps the rest")
S.clear()
entries = LS.collect({ map = 1429, x = 0.4, y = 0.5 })
seen = {}
for _, e in ipairs(entries) do seen[e.qid] = true end
ok(seen[301] and seen[302], "Lodestar collect shows it again after a clear")

-- ---------------------------------------------------------------- Zone Feed (data layer)
do
    QM.questZoneKey = function(z) return z and string.lower(tostring(z)):gsub("%s+", "") or nil end
    QM.ZF = nil
    local okZ, errZ = pcall(load, "ZoneFeed.lua")
    ok(okZ, "ZoneFeed.lua loads with stubs" .. (okZ and "" or (": " .. tostring(errZ))))
    local ZF = QM.ZF
    if okZ and ZF and ZF.zoneFeedMergeGroups then
        local cur = { { questID = 11, title = "A", rank = 1 }, { questID = 12, title = "Fangor", rank = 2 } }
        local oth = { { questID = 21, title = "B", rank = 1 } }
        local result = { status = "ok", turnins = {}, current = cur, others = { { zone = "Duskwood", rows = oth } } }
        ZF.zoneFeedOn = function() return true end
        ZF.zoneFeedCompute = function() return result end
        local function run()
            local groups = { { key = "redridge", zone = "Redridge Mountains", current = true, rows = {} } }
            ZF.zoneFeedMergeGroups(groups, {}, true, {})
            return groups
        end
        local groups = run()
        ok(groups[1].recs and #groups[1].recs == 2, "feed lists both picks before any suppression")
        S.add(12, "Fangor")
        groups = run()
        ok(groups[1].recs and #groups[1].recs == 1 and groups[1].recs[1].questID == 11, "feed drops the suppressed pick")
        ok(#cur == 2, "the cached ranking is not edited")
        S.add(11)
        S.add(21)
        groups = run()
        ok(groups[1].recs == nil, "a zone with every pick suppressed shows no picks")
        local others = 0
        for _, g in ipairs(groups) do
            if g.feedOnly then others = others + 1 end
        end
        ok(others == 0, "an other-zone group with every pick suppressed is not added")
        S.clear()
        groups = run()
        ok(groups[1].recs and #groups[1].recs == 2, "feed lists the picks again after a clear")
    end
end

-- ---------------------------------------------------------------- Rescan button and Three Lanes rows
do
    NAV.TL = nil
    NAV.STAR = "*"
    NAV.Mark = function() return "" end
    QM.readLiveQuestLog = function() return {} end
    QM.setEliteQuestsShown = function() end
    QM.eliteQuestsShown = function() return false end
    QM.questReadyForTurnIn = function() return false end
    QM.clickQuestLogButton = function() end
    local okL, errL = pcall(load, "Lanes.lua")
    ok(okL, "Lanes.lua loads with stubs" .. (okL and "" or (": " .. tostring(errL))))
    local T = NAV.TL
    if okL and T and T.ensure then
        local okE, f = pcall(T.ensure)
        ok(okE and type(f) == "table", "Three Lanes frame builds" .. (okE and "" or (": " .. tostring(f))))
        local b = okE and f and f.rescan or nil
        ok(b ~= nil and b._name == "QuestmeisterRescanButton", "the Rescan button exists on Three Lanes")
        if b then
            ok(b._text == "Rescan" and b._parent == f, "the button reads Rescan and is a child of Three Lanes")
            ok(b._w <= 100 and b._h <= 24, "the button is small")
            ok(b._clicks and b._clicks[1] == "LeftButtonUp", "the button takes a left click")
            ok(b._tmpl == "UIPanelButtonTemplate", "the button uses the stock button template")
            ok(b:GetScript("OnUpdate") == nil, "the button has no OnUpdate")
            -- suppress two, label shows the count, click brings both back
            S.add(401, "Lieutenant Fangor")
            S.add(402, "Wrathbend Ore")
            T.paintRescan()
            ok(b._text == "Rescan (2)", "the label shows how many are suppressed")
            local before = refreshed
            local savedPrint = print
            local lines = {}
            print = function(m) lines[#lines + 1] = m end
            b:GetScript("OnClick")(b)
            print = savedPrint
            ok(S.count() == 0 and not S.is(401) and not S.is(402), "clicking Rescan clears every suppressed quest")
            ok(refreshed == before + 1, "clicking Rescan repaints the lists")
            ok(b._text == "Rescan", "the label drops its count after Rescan")
            ok(#lines == 1 and lines[1]:match("2 suppressed quests are back"), "Rescan reports how many came back in chat")
            ok(QUESTMEISTER_DB.suppressed["Cuddly-Forever"] == nil, "the saved variable is cleared for this character")
        end
        -- Three Lanes quest rows: right-click opens the menu on pick and questing rows only.
        local opened2
        QM.OpenSuppressMenu = function(rec) opened2 = rec; return true end
        for _, lane in ipairs({ "pick", "quest", "turn" }) do
            local r = T.row(lane, 1)
            local rec = { questID = 500, title = "Row " .. lane }
            r.questRow = rec
            opened2 = nil
            r:GetScript("OnClick")(r, "RightButton")
            if lane == "turn" then
                ok(opened2 == nil, "a Turn In row keeps its old right-click")
            else
                ok(opened2 == nil, "0.2.7.32: right-click on a " .. lane .. " row opens the detail card, not the menu")
            end
        end
        local r = T.row("pick", 2)
        r.tlHeader = "zone:x"
        r.questRow = { questID = 501 }
        opened2 = nil
        r:GetScript("OnClick")(r, "RightButton")
        ok(opened2 == nil, "a zone header row never opens the menu")
        local pooled = T.row("pick", 1)
        ok(pooled == T.row("pick", 1), "rows are pooled and reused, not recreated")
    end
end

-- ---------------------------------------------------------------- source checks
local lanesSrc = readAll(REPO .. "/Questmeister/Lanes.lua")
ok(lanesSrc:match('"QuestmeisterRescanButton"') ~= nil, "Lanes.lua builds the Rescan button")
ok(lanesSrc:match('rescan:SetText%("Rescan"%)') ~= nil, "the button is labelled Rescan")
ok(lanesSrc:match('RegisterForClicks%("LeftButtonUp", "RightButtonUp"%)') ~= nil, "Three Lanes rows register right-click")
ok(lanesSrc:match("OpenSuppressMenu") ~= nil, "Three Lanes rows open the menu")
local panelSrc = readAll(REPO .. "/Questmeister/Panel.lua")
ok(panelSrc:match("SUP%.is%(row%.questID%)") ~= nil, "prepareQuestLogGroups filters suppressed quests in the data layer")
local pickSrc = readAll(REPO .. "/Questmeister/PickList.lua")
ok(pickSrc:match("SUP%.is%(entry%.questID%)") ~= nil, "the pick list ranking filters suppressed quests")
ok(pickSrc:match("OpenSuppressMenu") ~= nil, "pick list buttons open the menu on right-click")

-- The only way back is the button: no slash path may clear suppression.
local slashSrc = string.lower(readAll(REPO .. "/Questmeister/Slash.lua"))
ok(slashSrc ~= "" and slashSrc:match("suppress") == nil and slashSrc:match("rescan") == nil,
    "Slash.lua has no suppress or rescan subcommand")
local allSrc = ""
for _, f in ipairs({ "Core", "Chrome", "Slash", "Buttons", "Panel", "Lanes", "Lodestar", "PickList", "ZoneFeed" }) do
    allSrc = allSrc .. string.lower(readAll(REPO .. "/Questmeister/" .. f .. ".lua"))
end
local clearCalls = 0
for _ in allSrc:gsub("function suppress%.clear", ""):gmatch("suppress%.clear%(%)") do clearCalls = clearCalls + 1 end
ok(clearCalls == 1, "SUPPRESS.clear is called from exactly one place (RescanSuppressed)")
ok(readAll(REPO .. "/Questmeister/Chrome.lua"):match('SetScript%("OnUpdate"') == nil, "no OnUpdate script in Chrome.lua")

local toc = readAll(REPO .. "/Questmeister/Questmeister.toc")
ok(toc:match("Version:%s*%d+%.%d+%.%d+%.%d+") ~= nil, "toc has a four-part Version")
ok(toc:match("Interface:%s*16001") ~= nil, "toc Interface is 16001")
local files = 0
for _ in toc:gmatch("\n[%w]+%.lua") do files = files + 1 end
ok(files == 37, "toc lists 37 root Lua files")

-- ---------------------------------------------------------------- shift-click and the chat box
-- The chat box the player last used stays shown after it closes, so a shown
-- last-used box must not make shift-click link to chat instead of suppressing.
do
    local activeKey = "ChatEdit_GetActive" .. "Win" .. "dow"
    local lastKey = "ChatEdit_GetLastActive" .. "Win" .. "dow"
    local savedActive, savedLast, savedInsert = _G[activeKey], _G[lastKey], ChatEdit_InsertLink
    local savedShift, savedCtrl = IsShiftKeyDown, IsControlKeyDown
    local typing, inserted = nil, {}
    local lastBox = { IsShown = function() return true end }
    _G[activeKey] = function() return typing end
    _G[lastKey] = function() return lastBox end
    ChatEdit_InsertLink = function(link) inserted[#inserted + 1] = link; return true end
    IsShiftKeyDown = function() return true end
    IsControlKeyDown = function() return true end
    S.clear()

    -- The menu opener is stubbed above; record which row it gets.
    local realOpen = QM.OpenSuppressMenu
    local got
    QM.OpenSuppressMenu = function(rec) got = rec; return true end
    local tlRow = NAV.TL.row("pick", 1)
    tlRow.tlHeader = nil
    tlRow.questRow = { questID = 701, title = "Shift Pick" }
    tlRow:GetScript("OnClick")(tlRow, "LeftButton")
    ok(got ~= nil and got.questID == 701, "Ctrl-Shift-click on a Pick Up row opens the Suppress menu while the closed chat box is still shown")
    -- Press Suppress on the menu.
    QM.SuppressQuest(701, "Shift Pick")
    ok(S.is(701), "pressing Suppress stores the shift-clicked quest")
    local kept = S.filter({ { questID = 701 }, { questID = 702 } })
    ok(#kept == 1 and kept[1].questID == 702, "the suppressed quest leaves the list")
    ok(S.clear() == 1 and not S.is(701), "Rescan brings the shift-clicked quest back")

    -- Questing row through shiftHide directly.
    opened = nil
    QM.OpenSuppressMenu = function(rec) opened = rec; return true end
    local qRow = NAV.TL.row("quest", 1)
    qRow.tlHeader = nil
    qRow.questRow = { questID = 703, title = "Shift Quest" }
    qRow:GetScript("OnClick")(qRow, "LeftButton")
    ok(opened ~= nil and opened.questID == 703 and #inserted == 0, "Ctrl-Shift-click on a Questing row opens the Suppress menu, no chat link")

    -- Chat box open for typing: plain Shift-click links the quest and does not pick or hide.
    IsControlKeyDown = function() return false end
    typing = { IsShown = function() return true end }
    opened = nil
    inserted = {}
    qRow:GetScript("OnClick")(qRow, "LeftButton")
    ok(opened == nil and #inserted == 1 and tostring(inserted[1]):match("703") ~= nil,
        "Shift-click with the chat box open links the quest and opens no menu")
    typing = nil

    -- Plain click is untouched.
    opened = nil
    inserted = {}
    IsShiftKeyDown = function() return false end
    ok(NAV.TL.shiftHide("LeftButton", { questID = 704 }, true) == false and opened == nil, "a plain click is not a Suppress click")

    QM.OpenSuppressMenu = realOpen
    IsShiftKeyDown = savedShift
    IsControlKeyDown = savedCtrl
    _G[activeKey], _G[lastKey], ChatEdit_InsertLink = savedActive, savedLast, savedInsert
end

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
