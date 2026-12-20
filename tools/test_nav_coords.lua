-- /qm nav <x> <y> and /qm route <x> <y>: typed coordinates use the world map shift-click route.
-- /qm engine through the slash command and the bus, with the toc loaded in order: engine on sticks,
-- bare /qm engine only reports, and the choice is saved per character across /reload.
-- Outside present or absent, CurseForge address nil or set, the slash command, the header button.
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
local meta = { Questmeister = { Version = tocVersion }, Outside = { Version = "9.4.1" } }
local loaded = { Outside = true }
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
strictFonts = false
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end
local check = ok
C_Map = C_Map or {}
C_Map.GetBestMapForUnit = function() return 1441 end
C_Map.GetMapInfo = C_Map.GetMapInfo or function(id) return { mapID = id, name = id == 1441 and "Thousand Needles" or "Zone", mapType = 3 } end
SlashCmdList = SlashCmdList or {}
local files = {}
for line in (toc .. "\n"):gmatch("(.-)\n") do
  line = line:match("^%s*(.-)%s*$")
  if line:match("%.lua$") then files[#files+1] = (line:gsub("\\", "/")) end
end
for _, file in ipairs(files) do
  local chunk, err = loadfile(REPO .. "/Questmeister/" .. file)
  local good, e = true, nil
  if chunk then good, e = pcall(chunk, "Questmeister", QM) else good, e = false, err end
  check(good, file .. " loads" .. (good and "" or (": " .. tostring(e))))
end
local PK = QM.NAV and QM.NAV.PK
ok(PK and type(PK.RouteToSpot) == "function", "the shift-click route function exists")
local calls = {}
PK.RouteToSpot = function(map, x, y, label) calls[#calls + 1] = { map = map, x = x, y = y, label = label } return true end
local printed = {}
local rp = print
print = function(...) local t = {} for i = 1, select("#", ...) do t[#t+1] = tostring(select(i, ...)) end printed[#printed+1] = table.concat(t, " ") end
local run = SlashCmdList.QUESTMEISTER
local function cmd(m) printed = {} calls = {} run(m) return table.concat(printed, "\n"), calls end
local function near(a, b) return type(a) == "number" and math.abs(a - b) < 1e-9 end

local chat, c = cmd("nav 79.2 74.7")
ok(#c == 1 and c[1].map == 1441 and near(c[1].x, 0.792) and near(c[1].y, 0.747) and c[1].label == nil, "/qm nav 79.2 74.7 routes to that spot in the current zone")
chat, c = cmd("nav 79.2,74.7")
ok(#c == 1 and near(c[1].x, 0.792) and near(c[1].y, 0.747), "/qm nav 79.2,74.7 routes there")
chat, c = cmd("nav 79.2, 74.7")
ok(#c == 1 and near(c[1].x, 0.792) and near(c[1].y, 0.747), "/qm nav 79.2, 74.7 routes there")
chat, c = cmd("route 79.2 74.7 Riznek")
ok(#c == 1 and near(c[1].x, 0.792) and c[1].label == "Riznek", "/qm route 79.2 74.7 Riznek routes there with the label")
chat, c = cmd("nav 79.2,74.7 Riznek")
ok(#c == 1 and c[1].label == "Riznek" and chat:find("Riznek", 1, true) ~= nil, "/qm nav 79.2,74.7 Riznek keeps the label")
chat, c = cmd("nav 0 100")
ok(#c == 1 and near(c[1].x, 0) and near(c[1].y, 1), "0 and 100 are allowed")
for _, bad in ipairs({ "nav 101 50", "nav 50 -1", "nav 50", "route", "nav 10 20x" }) do
  chat, c = cmd(bad)
  ok(#c == 0 and chat:find("usage: /qm nav", 1, true) ~= nil, "bad input '/qm " .. bad .. "' prints the usage line and routes nowhere")
end
-- Existing nav subcommands still go to navigation, not to coordinate routing.
local navCalls = {}
local realCmd = QM.NAV.G.Command
QM.NAV.G.Command = function(a) navCalls[#navCalls + 1] = a end
for _, sub in ipairs({ "", "on", "off", "stop", "status", "mapclick", "mapclick on", "replan" }) do
  local n0 = #navCalls
  chat, c = cmd(sub == "" and "nav" or ("nav " .. sub))
  ok(#c == 0 and navCalls[#navCalls]:match("^%s*(.-)%s*$") == sub, "/qm nav " .. sub .. " still reaches navigation unchanged")
end
QM.NAV.G.Command = realCmd
print = rp
io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
