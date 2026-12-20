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
local frames = {}
local prevCreate = CreateFrame
CreateFrame = function(...) local f = prevCreate(...) frames[#frames+1] = f return f end
local timers = {}
C_Timer = { After = function(s, fn) timers[#timers+1] = fn end, NewTicker = function() return { Cancel = function() end } end }
local function pump()
  local n = 0
  while #timers > 0 and n < 5000 do local fn = table.remove(timers, 1) pcall(fn) n = n + 1 end
end
local charName = "Smelly"
UnitName = function() return charName end
GetRealmName = function() return "Forever" end
SlashCmdList = SlashCmdList or {}
local files = {}
for line in (toc .. "\n"):gmatch("(.-)\n") do
  line = line:match("^%s*(.-)%s*$")
  if line:match("%.lua$") then files[#files+1] = (line:gsub("\\", "/")) end
end
local check = ok
for _, file in ipairs(files) do
  local chunk, err = loadfile(REPO .. "/Questmeister/" .. file)
  local ok, e = true, nil
  if chunk then ok, e = pcall(chunk, "Questmeister", QM) else ok, e = false, err end
  check(ok, file .. " loads" .. (ok and "" or (": " .. tostring(e))))
end
local function fire(ev, ...)
  for _, f in ipairs(frames) do
    if f._events and f._events[ev] and f._scripts.OnEvent then pcall(f._scripts.OnEvent, f, ev, ...) end
  end
  pump()
end
QUESTMEISTER_DB = { settings = {} }
fire("ADDON_LOADED", "Questmeister")
fire("PLAYER_LOGIN")
local run = SlashCmdList.QUESTMEISTER
local printed = {}
local rp = print
print = function(...) local t = {} for i = 1, select("#", ...) do t[#t+1] = tostring(select(i, ...)) end printed[#printed+1] = table.concat(t, " ") end
local chat = ""
local function cmd(m) printed = {} run(m) pump() chat = table.concat(printed, "\n") return chat end
local function setting() return QM.Logic.Settings.Get("optimizerEngine") end
local function savedFor(name) local by = QUESTMEISTER_DB.settings.engineByChar return type(by) == "table" and by[name .. "-Forever"] end
local function reload(name)
  charName = name
  QM.Logic.Settings.Reset()
  fire("PLAYER_LOGIN")
end

cmd("plan")
ok(chat:find("Engine on", 1, true) ~= nil, "/qm plan starts with the engine on by default")
cmd("engine on")
ok(setting() == true, "/qm engine on turns the engine on")
ok(chat:find("optimizer engine on", 1, true) ~= nil, "/qm engine on says it is on")
cmd("plan")
ok(chat:find("Engine on", 1, true) ~= nil, "/qm plan then says Engine on")
cmd("engine")
ok(setting() == true and chat:find("optimizer engine on", 1, true) ~= nil, "bare /qm engine only reports on")
ok(savedFor("Smelly") == true, "the choice is saved for this character")
reload("Smelly")
cmd("plan")
ok(setting() == true and chat:find("Engine on", 1, true) ~= nil, "after /reload the same character's engine is still on")
reload("Knore")
cmd("plan")
ok(setting() == true and chat:find("Engine on", 1, true) ~= nil, "another character with no choice of its own starts on by default")
cmd("engine on")
ok(savedFor("Knore") == true and savedFor("Smelly") == true, "each character saves its own choice")
cmd("engine off")
ok(savedFor("Knore") == false and savedFor("Smelly") == true, "turning one character off leaves the other on")
reload("Knore")
cmd("plan")
ok(setting() == false, "after /reload the character switched off stays off")
reload("Smelly")
cmd("plan")
ok(setting() == true, "after /reload the character switched on stays on")
cmd("engine")
ok(setting() == true, "bare /qm engine does not toggle it off")
cmd("engine off")
cmd("engine")
ok(setting() == false and chat:find("optimizer engine off", 1, true) ~= nil, "bare /qm engine does not toggle it on")
print = rp
ok(QM.Bus.errors == 0, "no bus handler errors (" .. tostring(QM.Bus.lastError) .. ")")
-- An older account-wide off is kept for a character with no choice of its own.
QUESTMEISTER_DB.settings.optimizerEngine = false
reload("Fresh")
cmd("plan")
ok(setting() == false, "a character with no choice of its own follows an older account-wide off")
QUESTMEISTER_DB.settings.optimizerEngine = nil
-- Saving with no character key writes nothing account-wide.
local realKey = QM.characterKey
QM.characterKey = function() return nil end
cmd("engine on")
ok(QUESTMEISTER_DB.settings.optimizerEngine == nil and savedFor("Fresh") == false, "no character key at save time writes nothing account-wide")
QM.characterKey = realKey
print = rp
io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
