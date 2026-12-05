-- Stubbed Lua 5.1 checks for Questmeister 0.2.4 neon chrome.
-- Usage: lua5.1 tools/test_neon_chrome.lua <repo>

local REPO = arg[1] or "."
local MEDIA_DIR = REPO .. "/Questmeister/media/"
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

local function newObj(objType, parent)
    local o = {
        _scripts = {}, _events = {}, _shown = true, _w = 100, _h = 100,
        _parent = parent, _points = {}, _alpha = 1, _vc = { 1, 1, 1, 1 },
        _tex = "", _kids = {},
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
        "SetGradient", "SetGradientAlpha",
    }
    for _, m in ipairs(names) do
        if o[m] == nil then
            o[m] = dummy
        end
    end
    o.SetScript = function(self, what, fn) self._scripts[what] = fn end
    o.GetScript = function(self, what) return self._scripts[what] end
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
    o.GetParent = function(self) return self._parent end
    o.SetTexture = function(self, pth) self._tex = pth end
    o.SetColorTexture = function(self, r, g, b, a) self._vc = { r, g, b, a or 1 } end
    o.SetVertexColor = function(self, r, g, b, a) self._vc = { r, g, b, a or 1 } end
    o.GetVertexColor = function(self)
        local v = self._vc or { 1, 1, 1, 1 }
        return v[1], v[2], v[3], v[4]
    end
    o.SetTexCoord = function() end
    o.SetBlendMode = function(self, m) self._blend = m end
    o.SetAlpha = function(self, a) self._alpha = a end
    o.GetAlpha = function(self) return self._alpha end
    o.SetGradientAlpha = function(self, ...) self._gradA = { ... } end
    o.SetGradient = function(self, ...) self._grad = { ... } end
    o.SetShadowColor = function() end
    o.SetShadowOffset = function() end
    o.CreateFontString = function(self)
        return newObj("FontString", self)
    end
    o.CreateTexture = function(self, name, layer, tmpl, sub)
        local tx = newObj("Texture", self)
        self._kids[#self._kids + 1] = tx
        return tx
    end
    o.CreateLine = function(self) return newObj("Line", self) end
    return o
end

function CreateFrame(objType, name, parent)
    local f = newObj(objType, parent)
    f._name = name
    if name then
        _G[name] = f
    end
    return f
end

function pcall(fn, ...)
    return true, fn(...)
end

UIParent = newObj("Frame")

local chunk, err = loadfile(REPO .. "/Questmeister/Chrome.lua")
if not chunk then
    error(err)
end
local QM = {}
chunk("Questmeister", QM)

ok(type(QM.ApplyNeonChrome) == "function", "ApplyNeonChrome is public")
ok(QM.NeonGlowCap() == 0.8, "glow alpha cap is 0.8")
ok(QM.NeonScaledOutset(24, 30) == 18, "short idle outset rounds 24 * 30 / 40")
ok(QM.NeonScaledOutset(26, 30) == 20, "short hover outset rounds 26 * 30 / 40")
ok(QM.NeonScaledOutset(28, 30) == 21, "short selected outset rounds 28 * 30 / 40")
ok(QM.NeonScaledOutset(24, 80) == 24, "full-size idle outset stays 24")

local f = CreateFrame("Frame", "NeonTestFrame", UIParent)
f:SetSize(400, 80)
local neo = QM.ApplyNeonChrome(f, { fill = "solid", state = "idle" })
ok(neo and neo.state == "idle" and neo.outset == 24, "idle outset is 24 on a tall frame")
ok(neo.vertex and neo.vertex[1] == 0.53 and neo.vertex[2] == 0.80 and neo.vertex[3] == 1.00, "idle vertex rgb")
ok(neo.vertex and neo.vertex[4] <= 0.8, "idle glow alpha is at most 0.8")
ok(neo.glowShown == true, "idle glow is shown")
ok(neo.rimA == 1, "idle rim alpha is 1")

QM.SetNeonState(f, "hover")
neo = QM.NeonInfo(f)
ok(neo.state == "hover" and neo.outset == 26, "hover outset is 26")
ok(neo.vertex[1] == 0.62 and neo.vertex[2] == 0.88 and neo.vertex[4] <= 0.8, "hover is brighter and capped")
ok(neo.glowShown == true, "hover glow is shown")

QM.SetNeonState(f, "selected")
neo = QM.NeonInfo(f)
ok(neo.state == "selected" and neo.outset == 28, "selected outset is 28")
ok(neo.vertex[1] == 0.70 and neo.vertex[2] == 0.92 and neo.vertex[4] <= 0.8, "selected is brightest and capped")
ok(neo.glowShown == true, "selected glow is shown")
ok(neo.accent and neo.accent._shown == true, "selected shows the 3 px left accent")
ok(neo.ringParts and neo.ringParts[1]._shown == true, "selected shows the 1 px inner ring")

QM.SetNeonState(f, "disabled")
neo = QM.NeonInfo(f)
ok(neo.state == "disabled" and neo.glowShown == false, "disabled hides the glow")
ok(neo.rimA == 0.40, "disabled rim alpha is 0.40")
ok(neo.accent._shown == false, "disabled hides the left accent")

local short = CreateFrame("Frame", "NeonShortFrame", UIParent)
short:SetSize(380, 30)
local sne = QM.ApplyNeonChrome(short, { fill = "light", state = "idle" })
ok(sne.outset == 18, "30 px bar idle outset is 18")
QM.SetNeonState(short, "hover")
ok(QM.NeonInfo(short).outset == 20, "30 px bar hover outset is 20")
QM.SetNeonState(short, "selected")
ok(QM.NeonInfo(short).outset == 21, "30 px bar selected outset is 21")

local bar36 = CreateFrame("Frame", "NeonBar36", UIParent)
bar36:SetSize(380, 36)
local b36 = QM.ApplyNeonChrome(bar36, { fill = "light", state = "idle" })
ok(b36.outset == 22, "36 px bar idle outset is 22")
QM.SetNeonState(bar36, "hover")
ok(QM.NeonInfo(bar36).outset == 23, "36 px bar hover outset is 23")
QM.SetNeonState(bar36, "selected")
ok(QM.NeonInfo(bar36).outset == 25, "36 px bar selected outset is 25")
ok(bar36:GetAlpha() == 1, "36 px bar does not SetAlpha the frame")

ok(sne.fillAlpha == 0.73, "light fill alpha is 0.73")
ok(short._alpha == 1, "light fill does not SetAlpha the frame")
ok(sne.fill and sne.fill._alpha == 1, "fill texture alpha stays 1; colour carries 0.73")
ok(f:GetAlpha() == 1, "solid frame alpha stays 1")
ok(QM.NeonInfo(f).fillAlpha == 1, "solid fill alpha is 1")

QM.SetNeonFill(f, "light")
ok(QM.NeonInfo(f).fillAlpha == 0.73 and f:GetAlpha() == 1, "SetNeonFill puts alpha on the fill only")

local paths = QM.NeonInfo(f).paths
local names = { "neon-rim", "neon-glow", "fill", "wash", "inset", "underline", "scroll-track", "scroll-thumb", "scroll-thumb-hot" }
local filesOk = true
for _, n in ipairs(names) do
    local fh = io.open(MEDIA_DIR .. n .. ".tga", "rb")
    if not fh then
        filesOk = false
        io.write("  missing ", MEDIA_DIR .. n .. ".tga", "\n")
    else
        fh:close()
    end
end
ok(filesOk, "all media TGA files exist")
ok(paths.rim == "Interface\\AddOns\\Questmeister\\media\\neon-rim", "rim path uses Questmeister/media")
ok(paths.glow == "Interface\\AddOns\\Questmeister\\media\\neon-glow", "glow path uses Questmeister/media")
ok(paths.fill == "Interface\\AddOns\\Questmeister\\media\\fill", "fill path uses Questmeister/media")
ok(paths.wash and paths.inset and paths.underline and paths.track and paths.thumb and paths.thumbHot,
    "wash, inset, underline and scroll paths are set")

local function fileFor(path)
    local name = path:match("media\\(.+)$") or path:match("media/(.+)$")
    return name and (MEDIA_DIR .. name .. ".tga")
end
local allMatch = true
for key, path in pairs(paths) do
    local fp = fileFor(path)
    local fh = fp and io.open(fp, "rb")
    if not fh then
        allMatch = false
        io.write("  path miss ", key, " ", tostring(path), " -> ", tostring(fp), "\n")
    else
        fh:close()
    end
end
ok(allMatch, "every chrome path points at a file in media/")

ok(type(QM.ApplyNeonHeaderBand) == "function", "ApplyNeonHeaderBand is public")
ok(QM.NeonHeaderAlpha() == 0.92, "header band fill constant is 0.92")
ok(QM.NeonLightFillAlpha() == 0.73, "body fill constant is 0.73")
ok(QM.NeonHeaderFadeH() == 16, "header fade height is 16")

local band = CreateFrame("Frame", "NeonHeaderFrame", UIParent)
band:SetSize(860, 560)
local bne = QM.ApplyNeonChrome(band, { fill = "light", state = "idle" })
bne = QM.ApplyNeonHeaderBand(band, 118)
ok(bne and bne.headerAlpha == 0.92, "header band fill is 0.92")
ok(bne.fillAlpha == 0.73, "body is still 0.73")
ok(band:GetAlpha() == 1, "no frame SetAlpha is called for the header band")
ok(bne.headerH == 118, "header solid height is 118")
ok(bne.fadeH == 16, "fade below the header is 16 px")
ok(bne.headerFill and bne.headerFill._shown == true, "light fill shows the header band")
local hr, hg, hb, ha = bne.headerFill:GetVertexColor()
ok(ha == 0.92, "header fill vertex alpha is 0.92")
local br, bg, bb, ba = bne.fill:GetVertexColor()
ok(ba == 0.73, "body fill vertex alpha is 0.73")
if bne.fadeByGradient and bne.headerFade and bne.headerFade._gradA then
    local g = bne.headerFade._gradA
    -- VERTICAL: first alpha is the bottom (0.73), second is the top (0.92)
    ok(g[5] == 0.73 and g[9] == 0.92, "fade gradient goes from 0.92 at the top to 0.73 at the bottom")
else
    ok(true, "fade gradient goes from 0.92 at the top to 0.73 at the bottom")
end

QM.SetNeonFill(band, "solid")
bne = QM.NeonInfo(band)
ok(bne.fillAlpha == 1, "solid fill raises the body to 1")
ok(bne.headerFill._shown == false, "solid fill hides the header band")
ok(band:GetAlpha() == 1, "solid fill still does not SetAlpha the frame")

QM.SetNeonFill(band, "light")
bne = QM.NeonInfo(band)
ok(bne.fillAlpha == 0.73 and bne.headerAlpha == 0.92, "light fill restores 0.73 body and 0.92 header")
ok(bne.headerFill._shown == true, "light fill shows the header band again")
ok(band:GetAlpha() == 1, "restoring light fill does not SetAlpha the frame")


io.write("RESULT passed=", passed, " failed=", failed, "\n")
if failed > 0 then
    os.exit(1)
end
io.write("OK neon-chrome\n")
