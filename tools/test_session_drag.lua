-- Stubbed Lua 5.1 checks for Questmeister 0.2.6.0 session-only drag.
-- Usage: lua5.1 tools/test_session_drag.lua <repo>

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

local chunk, err = loadfile(REPO .. "/Questmeister/Chrome.lua")
if not chunk then
    error("Chrome.lua: " .. tostring(err))
end
chunk("Questmeister", QM)

ok(type(QM.allowSessionDrag) == "function", "shared session drag helper is present")

-- Helper: drag registers, combat blocks, nothing is persisted.
local host = CreateFrame("Frame", "SessionDragHost")
QM.allowSessionDrag(host)
ok(host._movable == true, "helper marks the host movable")
ok(host._mouse == true, "helper enables mouse on the grip")
ok(host._dragBtn == "LeftButton", "helper registers left-button drag")
ok(host._dontSave == true, "helper turns off the client layout cache")
ok(host._userPlaced == false, "helper clears the user-placed flag")
ok(type(host:GetScript("OnDragStart")) == "function", "OnDragStart is set")
ok(type(host:GetScript("OnDragStop")) == "function", "OnDragStop is set")
ok(host:GetScript("OnUpdate") == nil, "helper does not use OnUpdate")

combatOn = true
host._startN = 0
host:GetScript("OnDragStart")(host)
ok(host._startN == 0, "combat blocks StartMoving")

combatOn = false
host:GetScript("OnDragStart")(host)
ok(host._startN == 1, "StartMoving runs when not in combat")
host._userPlaced = true
host._dontSave = false
host:GetScript("OnDragStop")(host)
ok(host._stopN == 1, "StopMovingOrSizing runs on drop")
ok(host._userPlaced == false, "user-placed is cleared on drop")
ok(host._dontSave == true, "layout cache stays off on drop")
ok(host._stayPut == true, "session stay-put flag is set on drop")
ok(QUESTMEISTER_DB.settings.posX == nil and QUESTMEISTER_DB.settings.posY == nil
    and QUESTMEISTER_DB.framePos == nil and QUESTMEISTER_DB.lodestarPos == nil,
    "no position is written to saved vars")

-- A grip can move a different host.
local wrap = CreateFrame("Frame", "SessionDragWrap")
local grip = CreateFrame("Frame", "SessionDragGrip", wrap)
QM.allowSessionDrag(grip, wrap)
combatOn = false
grip:GetScript("OnDragStart")(grip)
ok(wrap._startN == 1 and grip._startN == 0, "grip drag moves the host, not the grip")
grip:GetScript("OnDragStop")(grip)
ok(wrap._stayPut == true and wrap._stopN == 1, "grip drop marks the host stay-put")
ok(wrap._userPlaced == false and wrap._dontSave == true, "grip drop does not persist the host")

-- Lodestar uses the helper; rows relay to the wrap; toggle stays a child.
chunk, err = loadfile(REPO .. "/Questmeister/Lodestar.lua")
if not chunk then
    error("Lodestar.lua: " .. tostring(err))
end
chunk("Questmeister", QM)
local LS = NAV.LS
ok(type(LS) == "table", "NAV.LS is present after load")

NAV.TL.ensure = function()
    if not NAV.TL.frame then
        local f = CreateFrame("Frame", "QuestmeisterLanesFrame", UIParent)
        f:SetWidth(860)
        f:SetHeight(560)
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
        f:Hide()
        NAV.TL.frame = f
    end
    return NAV.TL.frame
end
NAV.TL.shown = function()
    return NAV.TL.frame and NAV.TL.frame:IsShown() and true or false
end

local f = LS.ensure()
ok(f and f._name == "QuestmeisterLodestar", "Lodestar wrap was created")
ok(f._movable == true, "Lodestar wrap is movable")
ok(f._dragBtn == "LeftButton", "Lodestar wrap registers left-button drag")
ok(f._dontSave == true, "Lodestar wrap does not use the layout cache")
ok(f._userPlaced == false, "Lodestar wrap is not marked user-placed")
ok(type(f:GetScript("OnDragStart")) == "function", "Lodestar wrap has OnDragStart")
ok(f:GetScript("OnUpdate") == nil, "Lodestar wrap has no OnUpdate")
ok(f.toggle and f.toggle:GetParent() == f, "neon Q toggle is a child of Lodestar")

local row = LS.rows and LS.rows[1]
ok(row ~= nil, "Lodestar row 1 exists")
ok(row._dragBtn == "LeftButton", "Lodestar row registers left-button drag")
ok(type(row:GetScript("OnClick")) == "function", "Lodestar row click is still set")
ok(type(row:GetScript("OnDragStart")) == "function", "Lodestar row has OnDragStart")

combatOn = true
f._startN = 0
row:GetScript("OnDragStart")(row)
ok(f._startN == 0, "combat blocks a row drag of Lodestar")

combatOn = false
row:GetScript("OnDragStart")(row)
ok(f._startN == 1, "a row drag moves the Lodestar wrap")
row:GetScript("OnDragStop")(row)
ok(f._stayPut == true, "a row drop sets Lodestar stay-put")
ok(f._userPlaced == false and f._dontSave == true, "a row drop does not persist Lodestar")

-- Default anchor is skipped after a session move.
f:ClearAllPoints()
f:SetPoint("CENTER", UIParent, "CENTER", 40, -80)
LS.anchor(f)
local a1, a2, a3, a4, a5 = f:GetPoint(1)
ok(a1 == "CENTER" and a2 == UIParent and a4 == 40 and a5 == -80,
    "LS.anchor leaves a session-moved Lodestar where it was")

local lanes = NAV.TL.ensure()
lanes._stayPut = true
lanes:ClearAllPoints()
lanes:SetPoint("CENTER", UIParent, "CENTER", -20, 15)
LS.placeLanes()
local p1, p2, p3, p4, p5 = lanes:GetPoint(1)
ok(p1 == "CENTER" and p2 == UIParent and p4 == -20 and p5 == 15,
    "placeLanes leaves a session-moved Three Lanes where it was")

-- Source checks: Three Lanes uses a header drag band and the shared helper.
local function readAll(path)
    local fh = io.open(path, "r")
    if not fh then
        return ""
    end
    local s = fh:read("*a")
    fh:close()
    return s
end
local lanesSrc = readAll(REPO .. "/Questmeister/Lanes.lua")
ok(type(lanesSrc) == "string" and #lanesSrc > 0, "Lanes.lua source is readable")
ok(lanesSrc:match("allowSessionDrag") ~= nil, "Lanes.lua calls the shared session drag helper")
ok(lanesSrc:match("dragBand") ~= nil, "Lanes.lua creates a header drag band")
ok(lanesSrc:match("SetHeight%(%-T%.TOP%)") ~= nil, "Lanes drag band covers the header band")
ok(lanesSrc:match("_stayPut") ~= nil, "Lanes.lua honors stay-put on placeNextTo")
ok(lanesSrc:match("InCombatLockdown") ~= nil or (QM.allowSessionDrag ~= nil),
    "combat guard is in the shared helper used by Lanes")

local toc = readAll(REPO .. "/Questmeister/Questmeister.toc")
ok(toc:match("Version:%s*%d+%.%d+%.%d+%.%d+") ~= nil, "toc has a four-part Version")

-- Reload path: a fresh wrap has no stay-put, so the default anchor applies.
local saved = LS.frame
LS.frame = nil
LS.rows = nil
local fresh = LS.ensure()
ok(fresh._stayPut ~= true, "a new session wrap is not stay-put")
LS.anchor(fresh)
local b1, b2, b3, b4, b5 = fresh:GetPoint(1)
ok(b1 == "TOPRIGHT" and b2 == MinimapCluster and b3 == "BOTTOMRIGHT" and b5 == -18,
    "a new session wrap uses the default anchor under the cluster")
LS.frame = saved

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
