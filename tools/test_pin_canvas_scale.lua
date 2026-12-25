-- World-map pins stay at their intended screen size while the canvas zooms.
-- Usage: lua5.1 tools/test_pin_canvas_scale.lua <repo>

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

local function dummy()
    return nil
end

local function newObj(objType)
    local o = {
        _scripts = {}, _shown = false, _w = 100, _h = 100, _level = 20,
        _strata = "MEDIUM", _points = {}, _text = "", _scale = 1,
        _layer = nil, _sub = nil, _tex = "", _vc = { 1, 1, 1, 1 },
        _tc = { 1, 1, 1, 1 }, _fontSize = nil, _font = nil, _type = objType,
    }
    local names = {
        "SetParent", "EnableMouse", "SetFontObject", "SetShadowColor",
        "RegisterForClicks", "SetOwner", "HookScript", "GetScript",
        "SetAllPoints", "SetFrameStrata",
    }
    for _, m in ipairs(names) do
        o[m] = dummy
    end
    o.SetScript = function(self, what, fn) self._scripts[what] = fn end
    o.GetScript = function(self, what) return self._scripts[what] end
    o.RegisterEvent = function() end
    o.SetSize = function(self, w, h) self._w, self._h = w, h or w end
    o.SetWidth = function(self, w) self._w = w end
    o.SetHeight = function(self, h) self._h = h end
    o.GetWidth = function(self) return self._w end
    o.GetHeight = function(self) return self._h end
    o.GetSize = function(self) return self._w, self._h end
    o.SetScale = function(self, k) self._scale = k end
    o.GetScale = function(self) return self._scale end
    o.SetFrameStrata = function(self, s) self._strata = s end
    o.GetFrameStrata = function(self) return self._strata end
    o.SetFrameLevel = function(self, n) self._level = n end
    o.GetFrameLevel = function(self) return self._level end
    o.Show = function(self) self._shown = true end
    o.Hide = function(self) self._shown = false end
    o.IsShown = function(self) return self._shown end
    o.ClearAllPoints = function(self) self._points = {} end
    o.SetPoint = function(self, ...) self._points[#self._points + 1] = { ... } end
    o.GetPoint = function(self, i)
        local p = self._points[i or #self._points]
        if not p then
            return nil
        end
        return p[1], p[2], p[3], p[4], p[5]
    end
    o.SetTexture = function(self, path) self._tex = path end
    o.GetTexture = function(self) return self._tex end
    o.SetVertexColor = function(self, r, g, b, a) self._vc = { r, g, b, a or 1 } end
    o.SetText = function(self, t) self._text = t end
    o.GetText = function(self) return self._text end
    o.SetTextColor = function(self, r, g, b) self._tc = { r, g, b, 1 } end
    o.GetTextColor = function(self) return self._tc[1], self._tc[2], self._tc[3] end
    o.SetFont = function(self, path, size, flags)
        self._font, self._fontSize, self._fontFlags = path, size, flags
        return true
    end
    o.SetShadowOffset = function(self, x, y) self._shadow = { x, y } end
    o.CreateTexture = function(self, _, layer, _, sub)
        local t = newObj("Texture")
        t._layer, t._sub = layer, sub
        return t
    end
    o.CreateFontString = function(self, _, layer)
        local t = newObj("FontString")
        t._layer = layer
        return t
    end
    return o
end

function CreateFrame(_, name, parent)
    local f = newObj("Frame")
    f._name = name
    f._parent = parent
    return f
end

local canvasScale = 1
local canvas = newObj("Frame")
canvas:SetSize(1002, 668)
canvas.GetScale = function() return canvasScale end
canvas.GetEffectiveScale = function() return canvasScale end

WorldMapFrame = newObj("Frame")
WorldMapFrame.GetCanvas = function() return canvas end
WorldMapFrame.GetCanvasScale = function() return canvasScale end
WorldMapFrame.IsShown = function() return true end
WorldMapFrame.OnCanvasScaleChanged = function() end
WorldMapFrame.OnMapChanged = function() end
WorldMapFrame.HookScript = function() end
_G.WorldMapFrame = WorldMapFrame

function hooksecurefunc(obj, method, fn)
    if type(obj) ~= "table" then
        return
    end
    local prev = obj[method]
    obj[method] = function(...)
        if type(prev) == "function" then
            prev(...)
        end
        fn(...)
    end
end

GameFontNormalSmall = { _font = "GameFontNormalSmall" }

local NAV = { DEFAULTS = {}, Pop = nil }
NAV.on = function() return true end
NAV.P = function() end
NAV.num = function() return 3 end
local QM = {
    NAV = NAV,
    ZF = {},
    asNumber = function(v) return tonumber(v) end,
    db = function() return { settings = {} } end,
    log = function() end,
    normalizePoint = dummy,
    pcallVal = function(fn, ...)
        local okv, a = pcall(fn, ...)
        if not okv then
            return nil
        end
        return a
    end,
    public = function(v) return v end,
    questMapPoiStop = dummy,
    questReadyForTurnIn = dummy,
    settingOn = function() return false end,
}
Questmeister = {}
loadfile(REPO .. "/Questmeister/RouteLayer.lua")("Questmeister", QM)
loadfile(REPO .. "/Questmeister/Picker.lua")("Questmeister", QM)
local RL, PK = NAV.RL, NAV.PK

PK.frame = CreateFrame("Frame", "QuestmeisterPickerLayer")
PK.frame:SetSize(1002, 668)
PK.frame:SetFrameLevel(30)
PK.frame:SetFrameStrata("MEDIUM")
PK.pins = {}
PK.chosen = nil
PK.cands = { { label = "nearest cluster" } }
PK.target = { title = "Hogger" }

local function screenSize(frame)
    return (frame._w or 0) * (frame._scale or 1) * canvasScale
end

local function canvasOffset(frame)
    local _, _, _, x, y = frame:GetPoint(1)
    return (x or 0) * (frame._scale or 1), (y or 0) * (frame._scale or 1)
end

-- Tip nudge is in pin units, so it stays 1.19 screen pixels after canvas zoom.
local function screenOffset(frame)
    local x, y = canvasOffset(frame)
    return x * canvasScale, y * canvasScale
end

ok(type(PK.canvasScale) == "function", "PK.canvasScale is present")
ok(type(PK.pinScale) == "function", "PK.pinScale is present")
ok(PK.canvasScale() == 1, "canvas scale reads 1.0 at rest")
ok(PK.pinScale(1) == 1, "pin scale is 1 when the canvas is 1.0")

-- Route-choice pin at canvas scale 1.0 keeps the authored 20 px ring.
PK.pin(1, 0.4, 0.5, { 0.53, 0.80, 1.00 }, PK.cands[1])
local route = PK.pins[1]
ok(math.abs((route._scale or 0) - 1) < 1e-9, "route pin scale is 1 at canvas scale 1.0")
ok(math.abs(screenSize(route) - PK.PIN_RING_PICKED) < 1e-6 or route._w == PK.PIN_RING_PICKED,
    "route pin frame stays at the picked-or-unpicked authored size")
ok(route._w == PK.PIN_RING_PICKED, "unpicked route pin frame is the 24 px hit size")
ok(route.edge._w == PK.PIN_RING and route.fill._w == PK.PIN_FILL, "route pin textures keep 20 and 16 px")
ok(route.num._fontSize == PK.PIN_FONT_SIZE, "route pin numeral stays 10 px")
ok(math.abs((route.num._scale or 1) - 1) < 1e-9, "route pin numeral scale stays 1 relative to the pin")
local rx, ry = canvasOffset(route)
ok(math.abs(rx - 0.4 * 1002) < 1e-6 and math.abs(ry - (-0.5 * 668)) < 1e-6,
    "route pin stays on its map point at canvas scale 1.0")

local active = PK.objectivePin(1, 0.5, 250 / 668, "turnin", 1002, 668)
ok(math.abs((active._scale or 0) - 1) < 1e-9, "active teardrop scale is 1 at canvas scale 1.0")
ok(active._w == 38 and active.base._w == 38, "active teardrop stays 38 px")
ok(active.num._fontSize == 16, "active numeral stays 16 px")
local ax, ay = canvasOffset(active)
ok(math.abs(ax - 501) < 1e-6 and math.abs(ay - (-250 - 1.19)) < 1e-6,
    "teardrop tip stays on the map point at canvas scale 1.0")

local step = PK.objectivePin(2, 0.25, 0.5, "questing", 1002, 668)
ok(math.abs((step._scale or 0) - 1) < 1e-9, "step pin scale is 1 at canvas scale 1.0")
ok(step._w == 23, "step pin stays 23 px")
ok(step.num._fontSize == 11, "step numeral stays 11 px")

-- High canvas scale, as on a zoomed or maximized zone map.
canvasScale = 9
ok(PK.canvasScale() == 9, "canvas scale reads a zoomed-in value of 9")
ok(math.abs(PK.pinScale(1) - (1 / 9)) < 1e-9, "pin scale is 1/9 when the canvas is 9")

PK.pin(1, 0.4, 0.5, { 0.53, 0.80, 1.00 }, PK.cands[1])
route = PK.pins[1]
ok(math.abs((route._scale or 0) - (1 / 9)) < 1e-9, "route pin counter-scales to 1/9")
ok(math.abs(screenSize(route) - PK.PIN_RING_PICKED) < 1e-6,
    "route pin screen size stays 24 px at canvas scale 9")
ok(route.edge._w == PK.PIN_RING and route.fill._w == PK.PIN_FILL,
    "route pin textures stay 20 and 16 px in pin units")
ok(math.abs(route.edge._w * route._scale * canvasScale - PK.PIN_RING) < 1e-6,
    "white ring screen size stays 20 px at canvas scale 9")
ok(route.num._fontSize == PK.PIN_FONT_SIZE, "red numeral font size stays 10")
ok(math.abs((route.num._scale or 1) - 1) < 1e-9, "red numeral stays locked to the pin at canvas scale 9")
ok(math.abs(route.num._fontSize * (route.num._scale or 1) * route._scale * canvasScale - PK.PIN_FONT_SIZE) < 1e-6,
    "red numeral screen size stays 10 px at canvas scale 9")
rx, ry = canvasOffset(route)
ok(math.abs(rx - 0.4 * 1002) < 1e-6 and math.abs(ry - (-0.5 * 668)) < 1e-6,
    "route pin stays on its map point at canvas scale 9")

active = PK.objectivePin(1, 0.5, 250 / 668, "turnin", 1002, 668)
ok(math.abs((active._scale or 0) - (1 / 9)) < 1e-9, "teardrop counter-scales to 1/9")
ok(math.abs(screenSize(active) - 38) < 1e-6, "teardrop screen size stays 38 px at canvas scale 9")
ok(active.num._fontSize == 16, "white teardrop numeral font size stays 16")
ok(math.abs((active.num._scale or 1) - 1) < 1e-9, "white numeral stays locked to the teardrop")
ok(math.abs(active.num._fontSize * (active.num._scale or 1) * active._scale * canvasScale - 16) < 1e-6,
    "white numeral screen size stays 16 px at canvas scale 9")
ax, ay = screenOffset(active)
ok(math.abs(ax - 501 * 9) < 1e-6 and math.abs(ay - ((-250 * 9) - 1.19)) < 1e-6,
    "teardrop tip stays on the map point at canvas scale 9")

step = PK.objectivePin(2, 0.25, 0.5, "questing", 1002, 668)
ok(math.abs((step._scale or 0) - (1 / 9)) < 1e-9, "step pin counter-scales to 1/9")
ok(math.abs(screenSize(step) - 23) < 1e-6, "step pin screen size stays 23 px at canvas scale 9")
local sx, sy = canvasOffset(step)
ok(math.abs(sx - 0.25 * 1002) < 1e-6 and math.abs(sy - (-0.5 * 668)) < 1e-6,
    "step pin stays on its map point at canvas scale 9")

-- Narrow map still uses ZoomK, then counter-scales.
PK.frame:SetSize(501, 400)
canvas:SetSize(501, 400)
local narrow = PK.objectivePin(1, 0.5, 0.5, "pickup", 501, 400)
ok(math.abs((narrow._scale or 0) - (0.68 / 9)) < 1e-9,
    "narrow-map teardrop keeps the 0.68 floor and still counter-scales")
ok(math.abs(screenSize(narrow) - 38 * 0.68) < 1e-6,
    "narrow-map teardrop screen size is 38 * 0.68 at canvas scale 9")
PK.frame:SetSize(1002, 668)
canvas:SetSize(1002, 668)

-- Dynamic zoom: scale 1 -> 9 -> 2.5, each redraw restores screen size and anchors.
local function redrawAt(scale)
    canvasScale = scale
    PK.pin(1, 0.4, 0.5, { 0.53, 0.80, 1.00 }, PK.cands[1])
    PK.objectivePin(1, 0.5, 250 / 668, "turnin", 1002, 668)
    PK.objectivePin(2, 0.25, 0.5, "questing", 1002, 668)
end

redrawAt(1)
ok(math.abs(screenSize(PK.pins[1]) - PK.PIN_RING_PICKED) < 1e-6, "dynamic zoom starts at authored route-pin size")
redrawAt(9)
ok(math.abs((PK.pins[1]._scale or 0) - (1 / 9)) < 1e-9, "zoom-in updates the route pin scale")
ok(math.abs(screenSize(PK.objPins[1]) - 38) < 1e-6, "zoom-in keeps the teardrop at 38 px")
rx, ry = canvasOffset(PK.pins[1])
ok(math.abs(rx - 0.4 * 1002) < 1e-6 and math.abs(ry - (-0.5 * 668)) < 1e-6,
    "zoom-in does not shift the route pin")
ax, ay = screenOffset(PK.objPins[1])
ok(math.abs(ax - 501 * 9) < 1e-6 and math.abs(ay - ((-250 * 9) - 1.19)) < 1e-6,
    "zoom-in does not shift the teardrop tip")
redrawAt(2.5)
ok(math.abs((PK.pins[1]._scale or 0) - (1 / 2.5)) < 1e-9, "a later canvas scale of 2.5 updates the route pin")
ok(math.abs(screenSize(PK.pins[1]) - PK.PIN_RING_PICKED) < 1e-6, "route pin screen size stays put at canvas scale 2.5")
ok(math.abs(screenSize(PK.objPins[2]) - 23) < 1e-6, "step pin screen size stays put at canvas scale 2.5")
ok(PK.objPins[1].num._fontSize == 16 and PK.pins[1].num._fontSize == 10,
    "numerals keep their authored font sizes after the scale change")

-- Stale GetCanvasScale: live canvas:GetScale() wins.
canvasScale = 3
WorldMapFrame.GetCanvasScale = function() return 1 end
ok(PK.canvasScale() == 3, "a stale GetCanvasScale of 1 yields to the live canvas scale of 3")
PK.pin(1, 0.4, 0.5, { 0.53, 0.80, 1.00 }, PK.cands[1])
ok(math.abs((PK.pins[1]._scale or 0) - (1 / 3)) < 1e-9, "stale reported zoom still counter-scales from the live canvas")
-- The opposite stale case: canvas GetScale stuck at 1, map zoom is 9.
canvas.GetScale = function() return 1 end
WorldMapFrame.GetCanvasScale = function() return 9 end
canvasScale = 9
ok(PK.canvasScale() == 9, "a stale canvas GetScale of 1 yields to the map canvas scale of 9")
PK.pin(1, 0.4, 0.5, { 0.53, 0.80, 1.00 }, PK.cands[1])
ok(math.abs((PK.pins[1]._scale or 0) - (1 / 9)) < 1e-9, "stale live canvas scale still counter-scales from the map zoom")
canvas.GetScale = function() return canvasScale end
WorldMapFrame.GetCanvasScale = function() return canvasScale end

-- Missing canvas scale falls back to 1 so tests and older maps stay unchanged.
canvas.GetScale = function() return nil end
WorldMapFrame.GetCanvasScale = function() return nil end
canvasScale = 1
ok(PK.canvasScale() == 1, "missing canvas scale falls back to 1")
PK.pin(1, 0.4, 0.5, { 0.53, 0.80, 1.00 }, PK.cands[1])
ok(math.abs((PK.pins[1]._scale or 0) - 1) < 1e-9, "fallback canvas scale leaves the route pin at 1")

-- Scale-change hook redraws pins. Restore live scale readers first.
canvas.GetScale = function() return canvasScale end
WorldMapFrame.GetCanvasScale = function() return canvasScale end
canvasScale = 1
PK.hookedShow, PK.hookedMap, PK.hookedScale = nil, nil, nil
PK.hookMap()
ok(PK.hookedScale == true, "OnCanvasScaleChanged is hooked")
canvasScale = 4
PK.pin(1, 0.4, 0.5, { 0.53, 0.80, 1.00 }, PK.cands[1])
ok(math.abs((PK.pins[1]._scale or 0) - 0.25) < 1e-9, "a draw after the scale change uses 1/4")

-- Route dots stay canvas textures; this fix is the pin frames and their numerals.
ok(type(PK.bead) == "function" and type(PK.hollow) == "function", "route dots are still drawn as canvas textures")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
