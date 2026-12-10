-- Stubbed Lua 5.1 checks for the Questmeister About frame (0.2.6.5): version read from the toc,
-- Questie present or absent, CurseForge address nil or set, the slash command, the header button.
-- Usage: lua5.1 tools/test_about.lua <repo>

local REPO = arg[1] or "."
local failed, passed = 0, 0
local strictFonts = true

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
        if strictFonts and self._type == "FontString" and not self._font then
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

-- ---------------------------------------------------------------- extra stubs
local printed = {}
local realPrint = print
print = function(msg) printed[#printed + 1] = tostring(msg) end

local focusCleared, highlighted = 0, 0
local baseCreate = CreateFrame
function CreateFrame(objType, name, parent, tmpl)
    local f = baseCreate(objType, name, parent, tmpl)
    f.RegisterForClicks = function(self, ...) self._clicks = { ... } end
    f._tmpl = tmpl
    for _, m in ipairs({ "SetToplevel", "SetMinMaxValues", "SetValue", "SetStatusBarTexture", "SetStatusBarColor",
        "SetVerticalScroll", "SetScrollChild", "GetVerticalScroll", "GetVerticalScrollRange", "EnableMouseWheel",
        "SetHighlightTexture", "SetNormalTexture", "SetPushedTexture", "SetBackdrop", "SetBackdropColor",
        "SetBackdropBorderColor", "SetMaxLines", "SetNonSpaceWrap", "SetHitRectInsets", "SetClipsChildren",
        "SetOrientation", "SetThumbTexture", "SetEnabled", "Enable", "Disable", "LockHighlight", "UnlockHighlight",
        "SetChecked", "GetChecked", "SetDisabledFontObject", "SetHighlightFontObject", "GetFontString", "Click",
        "SetAutoFocus", "SetTextInsets", "SetMaxLetters", "Raise" }) do
        if f[m] == nil then
            f[m] = function() return nil end
        end
    end
    f.Show = function(self)
        self._shown = true
        if self._scripts.OnShow then self._scripts.OnShow(self) end
    end
    f.Hide = function(self)
        local was = self._shown
        self._shown = false
        if was and self._scripts.OnHide then self._scripts.OnHide(self) end
    end
    f.ClearFocus = function() focusCleared = focusCleared + 1 end
    f.HighlightText = function() highlighted = highlighted + 1 end
    return f
end

function UnitName() return "Cuddly" end
function GetRealmName() return "Forever" end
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

local function readAll(path)
    local fh = io.open(path, "r")
    if not fh then return "" end
    local s = fh:read("*a")
    fh:close()
    return s
end

local function has(s, sub)
    return type(s) == "string" and s:match((sub:gsub("%p", "%%%0"))) ~= nil
end
local BANNED = "i" .. "n" .. "d"
local toc = readAll(REPO .. "/Questmeister/Questmeister.toc")
local tocVersion = toc:match("## Version:%s*([%d%.]+)")
local aboutSrc = readAll(REPO .. "/Questmeister/About.lua")

-- Metadata stub: a table of addon -> field -> value.
local meta = { Questmeister = { Version = tocVersion }, Questie = { Version = "9.4.1" } }
local loaded = { Questie = true }
local hasLoadedApi = true
C_AddOns = {
    GetAddOnMetadata = function(addon, field)
        return meta[addon] and meta[addon][field] or nil
    end,
    IsAddOnLoaded = function(name)
        if not hasLoadedApi then error("no api") end
        return loaded[name] == true
    end,
}
GetAddOnMetadata = nil
SlashCmdList = {}
local combat = false
function InCombatLockdown() return combat end

Questmeister = { Version = function() return "fallback-1.0" end }
local opened = 0
local QM = { NAV = { PK = {} } }
QM.NAV.on = function(key) return QUESTMEISTER_DB.settings[key] and true or false end

local function load(file, q)
    local chunk, err = loadfile(REPO .. "/Questmeister/" .. file)
    if not chunk then error(file .. ": " .. tostring(err)) end
    chunk("Questmeister", q or QM)
end

-- ---------------------------------------------------------------- loading
ok(tocVersion ~= nil and tocVersion:match("^0%.2%.[67]%.%d+$") ~= nil, "toc Version is 0.2.6.x (" .. tostring(tocVersion) .. ")")
local okLoad, errLoad = pcall(load, "Chrome.lua")
ok(okLoad, "Chrome.lua loads with stubs" .. (okLoad and "" or (": " .. tostring(errLoad))))
okLoad, errLoad = pcall(load, "About.lua")
ok(okLoad, "About.lua loads with stubs" .. (okLoad and "" or (": " .. tostring(errLoad))))
local A = QM.About
ok(type(A) == "table" and type(A.info) == "function" and type(A.open) == "function", "About exports info and open")
ok(type(Questmeister.OpenAbout) == "function", "Questmeister.OpenAbout exists")
ok(A.CURSEFORGE_URL == nil, "CURSEFORGE_URL ships as nil")

-- ---------------------------------------------------------------- version from the toc
do
    local d = A.info()
    ok(d.version == tocVersion, "version is read from the toc through GetAddOnMetadata (" .. tostring(d.version) .. ")")
    meta.Questmeister.Version = "9.9.9"
    ok(A.info().version == "9.9.9", "version follows the toc value, nothing is hard-coded")
    meta.Questmeister.Version = nil
    ok(A.info().version == "fallback-1.0", "missing metadata falls back to Questmeister.Version()")
    meta.Questmeister.Version = tocVersion
    local savedApi = C_AddOns
    C_AddOns = nil
    GetAddOnMetadata = function(addon, field) return meta[addon] and meta[addon][field] or nil end
    ok(A.info().version == tocVersion, "the older global GetAddOnMetadata works when C_AddOns is missing")
    C_AddOns, GetAddOnMetadata = savedApi, nil
    ok(aboutSrc:match('"0%.2%.6') == nil, "About.lua has no hard-coded version string")
end

-- ---------------------------------------------------------------- credits and summary
do
    local d = A.info()
    for _, w in ipairs({ "Ed Draper", "Thomas", "Robin", "Dexter", "Mallory", "Author", "Description copy", "Upload images", "Engineering" }) do
        ok(has(d.credits, w), "credits line mentions " .. w)
    end
    ok(has(d.summary, "own path data") and has(d.summary, "Pick Up")
        and has(d.summary, "Questing") and has(d.summary, "Turn In"), "summary names its own path data and the three lanes")
end

-- ---------------------------------------------------------------- Questie present or absent
do
    loaded.Questie, meta.Questie = true, { Version = "9.4.1" }
    local d = A.info()
    ok(d.questieLoaded == true and d.questieVersion == "9.4.1" and d.questieStatus == "Questie: detected, version 9.4.1", "Questie present: detected with its version")
    meta.Questie = {}
    d = A.info()
    ok(d.questieLoaded == true and d.questieVersion == nil and d.questieStatus == "Questie: detected", "Questie present with no version: detected, no version shown")
    loaded.Questie = false
    d = A.info()
    ok(d.questieLoaded == false and d.questieStatus == "Questie: not detected", "Questie absent: not detected")
    hasLoadedApi = false
    d = A.info()
    ok(d.questieLoaded == nil and d.questieStatus == "Questie: status unknown", "a failing load check reads as unknown, not an error")
    hasLoadedApi = true
    ok(has(d.where, "CurseForge") and has(d.where, "_forever_\\Interface\\AddOns"), "where-to-get names CurseForge and _forever_\\Interface\\AddOns")
end

-- ---------------------------------------------------------------- the frame
loaded.Questie, meta.Questie = true, { Version = "9.4.1" }
local f
do
    local okE, fr = pcall(A.ensure)
    ok(okE and type(fr) == "table", "About frame builds" .. (okE and "" or (": " .. tostring(fr))))
    f = fr
end
ok(f and f._name == "QuestmeisterAboutFrame" and f._parent == UIParent, "frame is named and parented to UIParent")
ok(f and f._shown == false, "frame starts hidden")
local inSpecial = false
for _, n in ipairs(UISpecialFrames) do if n == "QuestmeisterAboutFrame" then inSpecial = true end end
ok(inSpecial, "Esc closes it: the frame is in UISpecialFrames")
ok(f.close and f.close._tmpl == "UIPanelCloseButton", "has a stock close button")
do
    f:Show()
    f.close:GetScript("OnClick")()
    ok(f._shown == false, "the close button hides the frame")
end
do
    local allCenter = true
    for _, p in ipairs(f._points) do
        if p[1] ~= "CENTER" then allCenter = false end
    end
    ok(#f._points >= 1 and allCenter, "frame is anchored mid-screen (CENTER), nothing at the top of the screen")
    ok(f._points[1][2] == UIParent and f._points[1][5] <= 100, "centre offset is small")
end
do
    local noUpdate = true
    local function walk(o)
        if o._scripts and o._scripts.OnUpdate then noUpdate = false end
        for _, k in ipairs(o._kids or {}) do walk(k) end
    end
    walk(f)
    ok(noUpdate, "no frame in the About tree has an OnUpdate")
    ok(not has(aboutSrc, '"OnUpdate"'), "About.lua never names OnUpdate in a script call")
end
ok(f:GetScript("OnShow") ~= nil, "OnShow repaints the frame")

-- Showing paints the text.
do
    A.open()
    ok(f._shown == true, "open shows the frame")
    ok(f.version._text == "Version " .. tocVersion, "version line reads Version " .. tocVersion)
    ok(f.title._text == "Questmeister", "title reads Questmeister")
    ok(f.questie._text == "Questie: detected, version 9.4.1", "Questie line shows live status and version")
    loaded.Questie = false
    f:GetScript("OnShow")()
    ok(f.questie._text == "Questie: not detected", "reopening repaints Questie as not detected")
    ok(has(f.where._text, "CurseForge"), "where-to-get text is on the frame")
    loaded.Questie = true
end

-- ---------------------------------------------------------------- CurseForge address
do
    A.CURSEFORGE_URL = nil
    A.paint()
    ok(f.curse._text == "CurseForge page: coming soon", "nil URL: reads CurseForge page: coming soon")
    ok(f.urlBox._shown == false, "nil URL: no address box")
    A.CURSEFORGE_URL = "https://www.curseforge.com/wow/addons/questmeister"
    A.paint()
    ok(f.curse._text == "CurseForge page:", "set URL: label has no 'coming soon'")
    ok(f.urlBox._shown == true and f.urlBox:GetText() == A.CURSEFORGE_URL, "set URL: the box shows the address")
    f.urlBox:SetText("typed over it")
    f.urlBox:GetScript("OnTextChanged")(f.urlBox, true)
    ok(f.urlBox:GetText() == A.CURSEFORGE_URL, "typing into the box is undone (read only)")
    local before = highlighted
    f.urlBox:GetScript("OnEditFocusGained")(f.urlBox)
    ok(highlighted == before + 1, "focusing the box selects the address for Ctrl+C")
    f.urlBox:GetScript("OnEscapePressed")(f.urlBox)
    ok(focusCleared >= 1, "Esc in the box drops focus")
    A.CURSEFORGE_URL = ""
    ok(A.info().url == nil, "an empty string counts as not set")
    A.CURSEFORGE_URL = nil
    A.paint()
    ok(f.urlBox._shown == false, "back to nil: the box is hidden again")
end

-- ---------------------------------------------------------------- combat
do
    f:Hide()
    printed = {}
    combat = true
    ok(A.open() == false and f._shown == false, "open is blocked in combat")
    ok(#printed == 1 and has(printed[1], "combat"), "combat block says so once in chat")
    combat = false
    ok(A.open() == true and f._shown == true, "open works again after combat")
    ok(A.toggle() == false and f._shown == false, "toggle closes an open frame")
    ok(A.toggle() == true and f._shown == true, "toggle opens a closed frame")
    A.close()
    ok(f._shown == false, "close hides it")
end

-- ---------------------------------------------------------------- slash command
do
    QUESTMEISTER_DB = { settings = {} }
    QM.ADDON_NAME = "Questmeister"
    QM.INTEGRATION_DEFAULTS = { shortestPathIntegration = false, includeDungeonQuests = false }
    QM.INTEGRATION_LABELS = {}
    QM.ZF = {}
    QM.QuestieFeedAdapter = { Status = function() return "ready" end }
    QM.db = function() return QUESTMEISTER_DB end
    QM.eliteQuestsShown = function() return false end
    QM.log = function() end
    QM.migrateFromGrokbotConnect = function() return false end
    QM.printQuestZoneLog = function() end
    QM.selectQuestPick = function() end
    QM.setEliteQuestsShown = function() end
    QM.settingOn = function(_, default) return default and true or false end
    QM.toggleQuestLogFrame = function() end
    QM.toggleQuestPickFrame = function() end
    local toggles = 0
    function Questmeister.ToggleMain() toggles = toggles + 1 end
    strictFonts = false -- the options page in Slash.lua is not under test
    local okS, errS = pcall(load, "Slash.lua")
    strictFonts = true
    ok(okS, "Slash.lua loads with stubs" .. (okS and "" or (": " .. tostring(errS))))
    local run = SlashCmdList and SlashCmdList.QUESTMEISTER
    ok(type(run) == "function", "the /questmeister handler is registered")
    if type(run) == "function" then
        f:Hide()
        printed = {}
        run("about")
        ok(f._shown == true, "/questmeister about opens the About frame")
        run("  ABOUT ")
        ok(f._shown == true, "the command ignores case and spaces")
        f:Hide()
        combat = true
        run("about")
        ok(f._shown == false, "/questmeister about is blocked in combat")
        combat = false
        f:Hide()
        printed = {}
        run("")
        ok(f._shown == false and toggles == 0, "bare /questmeister does not open About or toggle anything")
        ok(#printed == 1 and has(printed[1], "about"), "bare /questmeister still prints the usage line (now listing about)")
    end
    local slashSrc = readAll(REPO .. "/Questmeister/Slash.lua")
    ok(has(slashSrc, 'msg == "about"'), "Slash.lua has the about branch")
end

-- ---------------------------------------------------------------- title click on Three Lanes
do
    local NAV = QM.NAV
    NAV.TL = nil
    NAV.STAR = "*"
    NAV.Mark = function() return "" end
    NAV.num = function(key, lo) return lo end
    QM.readLiveQuestLog = function() return {} end
    QM.pcallVal = function(fn, ...)
        local okv, a, b, c, d = pcall(fn, ...)
        if not okv then return nil end
        return a, b, c, d
    end
    QM.asNumber = function(v) return tonumber(v) end
    QM.characterKey = function() return "Cuddly-Forever" end
    QM.questReadyForTurnIn = function() return false end
    QM.clickQuestLogButton = function() end
    function UIDropDownMenu_CreateInfo() return {} end
    local okL, errL = pcall(load, "Lanes.lua")
    ok(okL, "Lanes.lua loads with stubs" .. (okL and "" or (": " .. tostring(errL))))
    local T = NAV.TL
    if okL and T and T.ensure then
        local okE, lf = pcall(T.ensure)
        ok(okE and type(lf) == "table", "Three Lanes frame builds" .. (okE and "" or (": " .. tostring(lf))))
        local tb = okE and lf and lf.titleButton or nil
        ok(tb ~= nil and tb._name == "QuestmeisterTitleButton", "the title is a button")
        ok(lf and lf.about == nil and _G.QuestmeisterAboutButton == nil, "there is no separate About or ? button in the header")
        if tb then
            local anchoredToTitle = tb._points[1] and tb._points[1][2] == lf.title and tb._points[2] and tb._points[2][2] == lf.title
            ok(anchoredToTitle, "the button covers exactly the title text")
            ok(tb._parent == lf and tb._clicks and tb._clicks[1] == "LeftButtonUp", "a left click is taken, child of Three Lanes")
            ok(tb:GetScript("OnUpdate") == nil, "no OnUpdate on the title button")
            -- click opens About
            A.close()
            tb:GetScript("OnClick")()
            ok(f._shown == true, "clicking the title opens About")
            tb:GetScript("OnClick")()
            ok(f._shown == false, "clicking the title again closes About")
            combat = true
            tb:GetScript("OnClick")()
            ok(f._shown == false, "title click is blocked in combat")
            combat = false
            -- hover
            local tipText, tipShown, tipHidden
            GameTooltip.SetOwner = function(self, owner) self._owner = owner end
            GameTooltip.SetText = function(self, t) tipText = t end
            GameTooltip.Show = function() tipShown = true end
            GameTooltip.Hide = function() tipHidden = true end
            tb:GetScript("OnEnter")(tb)
            ok(tipText == "About Questmeister" and tipShown and GameTooltip._owner == tb, "hover tooltip reads About Questmeister")
            local r, g, b = lf.title._tc[1], lf.title._tc[2], lf.title._tc[3]
            ok(math.abs(r - T.CYAN[1]) < 1e-6 and math.abs(b - T.CYAN[3]) < 1e-6, "hover brightens the title to the Questmeister cyan")
            tb:GetScript("OnLeave")(tb)
            ok(tipHidden and math.abs(lf.title._tc[1] - 0.84) < 1e-6, "leaving hides the tooltip and restores the title colour")
            -- drag still moves the panel from the title
            ok(tb:GetScript("OnDragStart") ~= nil and tb._dragBtn == "LeftButton", "the title still starts a drag with the left button")
            local starts = lf._startN
            tb:GetScript("OnDragStart")()
            ok(lf._startN == starts + 1, "dragging the title moves the whole Three Lanes frame")
            tb:GetScript("OnDragStop")()
            ok(lf._stopN >= 1, "releasing the drag stops the move")
            ok(lf.dragBand and lf.dragBand:GetScript("OnDragStart") ~= nil, "the header band still drags as before")
            -- Rescan untouched and not covered
            local rs = lf.rescan
            ok(rs and rs._name == "QuestmeisterRescanButton" and rs._text == "Rescan", "the Rescan button is still there")
            ok(rs._points[1][1] == "LEFT" and rs._points[1][2] == lf.title and rs._points[1][3] == "RIGHT",
                "Rescan is still anchored to the right edge of the title, outside the title button")
            ok(rs._level > tb._level - 1 or rs._level == tb._level, "Rescan and the title button share a frame level, so neither hides the other")
            ok(lf.title._text == "Questmeister", "title text is unchanged")
        end
    end
end

-- ---------------------------------------------------------------- source and toc rules
do
    local order = {}
    for name in toc:gmatch("\n([%w]+)%.lua") do order[#order + 1] = name end
    local pos = {}
    for i, n in ipairs(order) do pos[n] = i end
    ok(pos.About ~= nil and pos.Chrome and pos.About > pos.Chrome and pos.Slash and pos.About < pos.Slash, "toc lists About.lua after Chrome.lua and before Slash.lua")
    ok(toc:match("## Interface:%s*16001") ~= nil, "toc Interface is 16001")
    ok(not has(aboutSrc:lower(), BANNED), "About.lua has no banned letter sequence")
    ok(not has(readAll(REPO .. "/tools/test_about.lua"):lower(), BANNED), "this test file has none either")
end

print = realPrint
io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
io.write("OK about\n")
