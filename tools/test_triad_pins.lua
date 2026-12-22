-- Triad teardrop objective pins: sizes, layers, tints, tip anchor, and zoom floors.
-- Usage: lua5.1 tools/test_triad_pins.lua <repo>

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
        _tc = { 1, 1, 1, 1 }, _fontSize = nil, _font = nil,
    }
    local names = {
        "SetParent", "EnableMouse", "SetFontObject", "SetShadowColor",
        "RegisterForClicks", "SetOwner", "HookScript", "GetScript",
    }
    for _, m in ipairs(names) do
        o[m] = dummy
    end
    o.SetScript = function(self, what, fn) self._scripts[what] = fn end
    o.RegisterEvent = function() end
    o.SetSize = function(self, w, h) self._w, self._h = w, h or w end
    o.SetWidth = function(self, w) self._w = w end
    o.SetHeight = function(self, h) self._h = h end
    o.GetWidth = function(self) return self._w end
    o.GetHeight = function(self) return self._h end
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
    o.GetVertexColor = function(self) return self._vc[1], self._vc[2], self._vc[3], self._vc[4] end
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

local NAV = { DEFAULTS = {} }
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

ok(RL.ZoomK(1002) == 1, "full map width keeps scale 1")
ok(math.abs(RL.ZoomK(501) - 0.68) < 1e-9, "a narrow map floors the active scale at 0.68")
ok(RL.ZoomK(2000) == 1, "a wide map does not scale pins above 1")
ok(RL.StepK(0.68) == 0.74, "follow-up pins floor at 0.74")
ok(RL.StepK(1) == 1, "follow-up pins use the full scale when it is above 0.74")
ok(math.abs(RL.DotRadius(1) - 3.6) < 1e-9, "route dots are 3.6 px at scale 1")
ok(RL.DotRadius(0.5) == 2.4, "route dots floor at 2.4 px")
ok(math.abs(RL.DotBorder(1) - 1.5) < 1e-9, "the dot border is 1.5 px at scale 1")
ok(RL.DotBorder(0.5) == 1.2, "the dot border floors at 1.2 px")

local pr, pg, pb = unpack(RL.StateColor("pickup"))
ok(pr == 0.337 and pg == 0.706 and pb == 1, "Pick Up rim is #56B4FF")
pr, pg, pb = unpack(RL.StateColor("questing"))
ok(math.abs(pr - 0.647) < 1e-9 and math.abs(pg - 0.545) < 1e-9 and pb == 1, "Questing rim is #A58BFF")
pr, pg, pb = unpack(RL.StateColor("turnin"))
ok(math.abs(pr - 0.278) < 1e-9 and math.abs(pg - 0.820) < 1e-9 and math.abs(pb - 0.549) < 1e-9, "Turn In rim is #47D18C")
pr, pg, pb = unpack(RL.StateColor("spot"))
ok(math.abs(pr - 0.529) < 1e-9 and math.abs(pg - 0.800) < 1e-9 and pb == 1, "an unknown stage uses #87CCFF")

local ax, ay = RL.ActiveAnchor(501, 250, 1)
ok(math.abs(ax - 501) < 1e-9 and math.abs(ay - (-250 - 1.19)) < 1e-9, "the teardrop tip offset is x/k, -y/k - 1.19")
local sx, sy = RL.StepAnchor(400, 200, 0.8)
ok(math.abs(sx - 500) < 1e-9 and math.abs(sy - (-250)) < 1e-9, "a step pin is centered at x/k, -y/k")

PK.frame = CreateFrame("Frame", "QuestmeisterPickerLayer")
PK.frame:SetSize(1002, 668)
PK.frame:SetFrameLevel(30)
PK.frame:SetFrameStrata("MEDIUM")
PK.canvas = function() return PK.frame end

local active = PK.objectivePin(1, 0.5, 250 / 668, "pickup", 1002, 668)
ok(active._w == 38 and active._h == 38, "the active pin frame is 38 px")
ok(active._scale == 1, "the active pin scale is 1 on a full-width map")
ok(active.base._layer == "ARTWORK" and active.base._sub == 0, "the teardrop base is ARTWORK sublevel 0")
ok(active.rim._layer == "OVERLAY" and active.rim._sub == 1, "the teardrop rim is OVERLAY sublevel 1")
ok(active.base._tex == RL.TEX_ACTIVE_BASE, "the active base texture is the teardrop base")
ok(active.rim._tex == RL.TEX_ACTIVE, "the active rim texture is the teardrop")
local br, bg, bb, ba = active.base:GetVertexColor()
ok(br == 1 and bg == 1 and bb == 1 and ba == 1, "the teardrop base stays untinted")
local rr, rg, rb, ra = active.rim:GetVertexColor()
ok(rr == 0.337 and rg == 0.706 and rb == 1 and ra == 1, "the teardrop rim uses the Pick Up tint")
ok(active.base._w == 38 and active.rim._w == 38, "both teardrop textures are 38 px after SetTexture")
local p1, p2, p3, p4, p5 = active:GetPoint(1)
ok(p1 == "BOTTOM" and p2 == PK.frame and p3 == "TOPLEFT", "the teardrop is anchored by its tip")
ok(math.abs(p4 - 501) < 1e-6 and math.abs(p5 - (-250 - 1.19)) < 1e-6, "the tip lands on the map point")
ok(active.num._font == "Fonts\\FRIZQT__.TTF" and active.num._fontSize == 16, "the active numeral is Friz Quadrata 16")
local nr, ng, nb = active.num:GetTextColor()
ok(nr == 1 and ng == 1 and nb == 1 and active.num:GetText() == "1", "the active numeral is white 1")
local n1, n2, n3, n4, n5 = active.num:GetPoint(1)
ok(n1 == "CENTER" and n3 == "BOTTOM" and n4 == 0 and math.abs(n5 - 21.4) < 1e-9, "the active numeral sits 21.4 px above the tip anchor")
ok(active.num._shadow and active.num._shadow[1] == 0 and active.num._shadow[2] == 0, "the active numeral shadow offset is 0, 0")
ok(active._strata == "HIGH", "objective pins use HIGH when the map layer is lower")

local step = PK.objectivePin(2, 0.25, 0.5, "turnin", 1002, 668)
ok(step._w == 23 and step._h == 23, "a follow-up pin frame is 23 px")
ok(step.base._tex == RL.TEX_STEP_BASE and step.rim._tex == RL.TEX_STEP, "follow-up pins use the step circle pair")
local sr, sg, sb, sa = step.base:GetVertexColor()
ok(sr == 1 and sg == 1 and sb == 1 and sa == 1, "the step base stays untinted")
local tr, tg, tb = step.rim:GetVertexColor()
ok(math.abs(tr - 0.278) < 1e-9 and math.abs(tg - 0.820) < 1e-9 and math.abs(tb - 0.549) < 1e-9, "the step rim uses the Turn In tint")
ok(step.num._fontSize == 11, "the step numeral is 11 px")
local cr, cg, cb = step.num:GetTextColor()
ok(math.abs(cr - 0.839) < 1e-9 and math.abs(cg - 0.906) < 1e-9 and math.abs(cb - 0.969) < 1e-9, "the step numeral is #D6E7F7")
local q1, _, q3, q4, q5 = step:GetPoint(1)
ok(q1 == "CENTER" and q3 == "TOPLEFT", "a step pin is centered on the map point")
local m1, _, m3, m4, m5 = step.num:GetPoint(1)
ok(m1 == "CENTER" and m3 == "CENTER" and m4 == 0 and m5 == 0, "the step numeral is centered")
ok(active:GetFrameLevel() > step:GetFrameLevel(), "the active pin is strictly above follow-up pins")

PK.frame:SetSize(501, 400)
local narrow = PK.objectivePin(1, 0.5, 0.5, "questing", 501, 400)
local follow = PK.objectivePin(3, 0.2, 0.2, "questing", 501, 400)
ok(math.abs(narrow._scale - 0.68) < 1e-9, "the active pin uses the 0.68 floor when zoomed out")
ok(math.abs(follow._scale - 0.74) < 1e-9, "a follow-up pin uses the 0.74 floor when zoomed out")
local qr, qg, qb = narrow.rim:GetVertexColor()
ok(math.abs(qr - 0.647) < 1e-9 and math.abs(qg - 0.545) < 1e-9 and qb == 1, "Questing tints only the rim")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
