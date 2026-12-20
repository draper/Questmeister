-- Stubbed Lua 5.1 checks for Questmeister 0.2.6.3 route pins:
-- a black circle, a white ring, a red number at the center, no tag.
-- Usage: lua5.1 tools/test_route_pins.lua <repo>
-- This test is not installed with the addon.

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

local function readAll(path)
    local fh = io.open(path, "r")
    if not fh then
        return ""
    end
    local s = fh:read("*a")
    fh:close()
    return s
end

local function dummy()
    return nil
end

local function newObj(objType, parent)
    local o = {
        _scripts = {}, _shown = false, _w = 100, _h = 100,
        _parent = parent, _points = {}, _alpha = 1, _vc = { 1, 1, 1, 1 },
        _tex = "", _text = "", _type = objType or "Frame",
        _level = 1, _clicks = nil, _tc = { 1, 1, 1, 1 }, _fontSize = nil,
    }
    local names = {
        "SetParent", "SetPoint", "ClearAllPoints", "SetFrameStrata", "SetFrameLevel",
        "SetMovable", "SetClampedToScreen", "EnableMouse", "RegisterForDrag",
        "SetScale", "SetAllPoints", "SetID", "SetJustifyH", "SetJustifyV",
        "SetFontObject", "SetTextColor", "SetVertexColor", "SetTexCoord", "SetTexture",
        "SetColorTexture", "SetShown", "Raise", "Lower",
        "SetScript", "GetScript", "RegisterEvent", "UnregisterEvent",
        "Show", "Hide", "IsShown", "IsVisible", "GetWidth", "GetHeight", "GetSize",
        "SetWidth", "SetHeight", "SetSize", "SetText", "GetText", "GetParent",
        "GetName", "GetObjectType", "CreateFontString", "CreateTexture", "CreateLine",
        "SetBlendMode", "SetAlpha", "GetAlpha", "SetShadowColor", "SetShadowOffset",
        "SetFont", "SetWordWrap", "SetRotation", "GetPoint", "RegisterForClicks",
        "GetVertexColor", "GetTexture", "GetFrameLevel", "GetTextColor", "SetOwner",
    }
    for _, m in ipairs(names) do
        if o[m] == nil then
            o[m] = dummy
        end
    end
    o.SetScript = function(self, what, fn) self._scripts[what] = fn end
    o.GetScript = function(self, what) return self._scripts[what] end
    o.RegisterEvent = function(self, e) end
    o.SetFrameLevel = function(self, n) self._level = n end
    o.GetFrameLevel = function(self) return self._level end
    o.Show = function(self) self._shown = true end
    o.Hide = function(self) self._shown = false end
    o.IsShown = function(self) return self._shown end
    o.GetWidth = function(self) return self._w end
    o.GetHeight = function(self) return self._h end
    o.GetSize = function(self) return self._w, self._h end
    o.SetWidth = function(self, v) self._w = v end
    o.SetHeight = function(self, v) self._h = v end
    o.SetSize = function(self, w, h) self._w, self._h = w, h or w end
    o.ClearAllPoints = function(self) self._points = {} end
    o.SetPoint = function(self, ...) self._points[#self._points + 1] = { ... } end
    o.GetPoint = function(self, n)
        local p = self._points[n or #self._points]
        if not p then
            return nil
        end
        return p[1], p[2], p[3], p[4], p[5]
    end
    o.SetTexture = function(self, pth)
        -- A real SetTexture can restore the file's native size (64 px here).
        -- Size must be set again after the texture, or the pin would be huge.
        self._tex = pth
        self._w, self._h = 64, 64
    end
    o.GetTexture = function(self) return self._tex end
    o.SetVertexColor = function(self, r, g, b, a) self._vc = { r, g, b, a or 1 } end
    o.GetVertexColor = function(self)
        local v = self._vc or { 1, 1, 1, 1 }
        return v[1], v[2], v[3], v[4]
    end
    o.SetText = function(self, s) self._text = s end
    o.GetText = function(self) return self._text end
    o.SetTextColor = function(self, r, g, b, a) self._tc = { r, g, b, a or 1 } end
    o.GetTextColor = function(self)
        local v = self._tc or { 1, 1, 1, 1 }
        return v[1], v[2], v[3], v[4]
    end
    o.SetFont = function(self, pth, size, flags)
        self._font = pth
        self._fontSize = size
        self._fontFlags = flags
        return true
    end
    o.SetFontObject = function(self, obj) self._font = obj end
    o.RegisterForClicks = function(self, ...) self._clicks = { ... } end
    o.SetOwner = function(self, who, anchor)
        self._owner = who
        self._anchor = anchor
        self._shown = true
    end
    o.CreateFontString = function(self)
        return newObj("FontString", self)
    end
    o.CreateTexture = function(self, name, layer, inherit, sub)
        local t = newObj("Texture", self)
        t._layer = layer
        t._sub = sub
        return t
    end
    o.CreateLine = function(self)
        self._madeLine = true
        return newObj("Line", self)
    end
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

UIParent = newObj("Frame")
GameTooltip = newObj("GameTooltip")
GameFontNormalSmall = { _font = "GameFontNormalSmall" }
_G.GameFontNormalSmall = GameFontNormalSmall

Questmeister = {}
local NAV = { Pop = nil, DEFAULTS = {} }   -- Core.lua sets NAV.DEFAULTS before Picker.lua loads
NAV.num = function() return 3 end
NAV.on = function() return false end
NAV.P = function() end
local QM = {
    NAV = NAV,
    OutsideFeedAdapter = {},
    ZF = {},
    asNumber = function(v) return tonumber(v) end,
    db = function() return { settings = {} } end,
    log = function() end,
    normalizePoint = dummy,
    pcallVal = function(fn, ...)
        local okv, a, b, c, d = pcall(fn, ...)
        if not okv then return nil end
        return a, b, c, d
    end,
    public = function(v) return v end,
    qfSeenStop = dummy,
    questMapPoiStop = dummy,
    questReadyForTurnIn = dummy,
    settingOn = function() return false end,
    spfApi = dummy,
}

local chunk, err = loadfile(REPO .. "/Questmeister/Picker.lua")
if not chunk then
    error("Picker.lua: " .. tostring(err))
end
chunk("Questmeister", QM)
local PK = NAV.PK
ok(type(PK) == "table" and type(PK.pin) == "function", "PK.pin is present after load")

PK.frame = CreateFrame("Frame", "QuestmeisterPickerLayer")
PK.frame:SetSize(800, 600)
PK.frame:SetFrameLevel(100)
PK.pins = {}
PK.chosen = nil
PK.cands = { { label = "nearest cluster" }, { label = "next nearest cluster" } }
PK.target = { title = "Lieutenant Fangor" }

-- Unpicked pin.
PK.pin(1, 0.4, 0.5, { 0.53, 0.80, 1.00 }, PK.cands[1])
local b = PK.pins[1]
ok(b ~= nil and b._shown == true, "an unpicked pin is created and shown")
ok(b.tag == nil, "the pin has no offset tag box")
ok(b.leader == nil, "the pin has no lead line")
ok(b.hole == nil, "the pin has no diamond hole")
ok(b._madeLine ~= true, "the pin did not create a line")
ok(b.fill and b.fill:GetTexture() == PK.TEX_CIRCLE, "fill uses the crisp circle")
ok(b.edge and b.edge:GetTexture() == PK.TEX_CIRCLE, "ring uses the crisp circle")
ok(b.fill:GetTexture() ~= PK.TEX_RING and b.edge:GetTexture() ~= PK.TEX_RING,
    "neither layer uses the thick path-dot ring")
ok(b.fill:GetTexture() ~= PK.TEX_DOT and b.fill:GetTexture() ~= PK.TEX_DIAMOND,
    "fill does not use the soft path-dot or the diamond")
ok(type(b.fill._sub) == "number" and type(b.edge._sub) == "number" and b.fill._sub > b.edge._sub,
    "the black fill sits above the white disc, so the ring is only the rim")
local fr, fg, fb, fa = b.fill:GetVertexColor()
ok(fr == 0 and fg == 0 and fb == 0 and fa == 1, "fill is black")
local er, eg, eb, ea = b.edge:GetVertexColor()
ok(er == 1 and eg == 1 and eb == 1 and ea == 1, "outer ring is white")
local fw, fh = b.fill:GetSize()
local rw, rh = b.edge:GetSize()
ok(fw == PK.PIN_FILL and fh == PK.PIN_FILL, "unpicked fill size is " .. tostring(PK.PIN_FILL))
ok(rw == PK.PIN_RING and rh == PK.PIN_RING, "unpicked ring size is " .. tostring(PK.PIN_RING))
local unpickedThick = rw - fw
ok(unpickedThick == 4, "the white ring is 2 px around the black fill")
ok(fw >= 16 and fw <= 20 and rw >= 20 and rw <= 24, "unpicked pin is about 16 to 20 px")
ok(rw <= 24, "the pin is not a huge disc")
ok(type(b.num._fontSize) == "number" and b.num._fontSize < fw,
    "the number fits inside the black circle")
ok(b.num and b.num:GetText() == "1", "the number is drawn on the pin")
local nr, ng, nb = b.num:GetTextColor()
ok(nr == PK.PIN_RED[1] and ng == PK.PIN_RED[2] and nb == PK.PIN_RED[3],
    "the number is red (1, 0.15, 0.15)")
local p1, p2, p3, p4, p5 = b.num:GetPoint(1)
ok(p1 == "CENTER" and p2 == b and p3 == "CENTER" and p4 == 0 and p5 == 0,
    "the number is centered on the circle")
ok(type(b.num._fontSize) == "number" and b.num._fontSize >= 9 and b.num._fontSize <= 11,
    "font size can hold a two-digit number inside the circle")
ok(b._clicks and b._clicks[1] == "LeftButtonUp", "the pin still takes a left click")
ok(type(b:GetScript("OnClick")) == "function", "OnClick is set")
ok(type(b:GetScript("OnEnter")) == "function", "OnEnter is set")
ok(type(b:GetScript("OnLeave")) == "function", "OnLeave is set")
ok(type(b.tip) == "string" and b.tip:match("Click to pick this route") ~= nil,
    "tooltip still tells the player to click to pick")

-- Click-to-pick still reaches PK.Pick with the pin's route number.
local pickedNum
local realPick = PK.Pick
PK.Pick = function(n) pickedNum = n end
b:GetScript("OnClick")(b)
ok(pickedNum == 1, "a click still picks that route")
PK.Pick = realPick

-- Hover still shows the same tooltip text.
b:GetScript("OnEnter")(b)
ok(GameTooltip._text == b.tip, "hover still shows the pin tooltip")
b:GetScript("OnLeave")(b)
ok(GameTooltip._shown == false, "leaving the pin hides the tooltip")

-- Two-digit number still sits at the center.
PK.pin(12, 0.6, 0.5, { 1, 1, 1 }, PK.cands[2])
local b12 = PK.pins[12]
ok(b12.num:GetText() == "12", "a two-digit number is shown")
local q1, q2, q3, q4, q5 = b12.num:GetPoint(1)
ok(q1 == "CENTER" and q2 == b12 and q3 == "CENTER" and q4 == 0 and q5 == 0,
    "a two-digit number stays centered")
local tr, tg, tb = b12.num:GetTextColor()
ok(tr == 1 and tg == 0.15 and tb == 0.15, "a two-digit number is the same red")

-- Picked pin: larger, thicker ring, same colors, still no tag.
PK.chosen = 1
PK.pin(1, 0.4, 0.5, { 0.53, 0.80, 1.00 }, PK.cands[1])
ok(b.tag == nil and b.leader == nil, "the picked pin still has no tag or lead line")
local pfw, pfh = b.fill:GetSize()
local prw, prh = b.edge:GetSize()
ok(pfw == PK.PIN_FILL_PICKED and pfh == PK.PIN_FILL_PICKED, "picked fill is larger")
ok(prw == PK.PIN_RING_PICKED and prh == PK.PIN_RING_PICKED, "picked ring is larger")
ok(prw - pfw == 4, "the picked pin keeps a 2 px white ring")
ok(pfw > fw and prw > rw, "the picked pin is larger than an unpicked pin")
ok(prw <= 24, "the picked pin stays small, about 20 px")
local pfr, pfg, pfb = b.fill:GetVertexColor()
local per, peg, peb = b.edge:GetVertexColor()
local pnr, png, pnb = b.num:GetTextColor()
ok(pfr == 0 and pfg == 0 and pfb == 0, "picked fill is still black")
ok(per == 1 and peg == 1 and peb == 1, "picked ring is still white")
ok(pnr == 1 and png == 0.15 and pnb == 0.15, "picked number is still red")
local s1, s2, s3, s4, s5 = b.num:GetPoint(1)
ok(s1 == "CENTER" and s2 == b and s3 == "CENTER" and s4 == 0 and s5 == 0,
    "the picked number stays centered")

-- Source checks: pin code dropped the old chrome; other diamonds were left alone.
local src = readAll(REPO .. "/Questmeister/Picker.lua")
local parts, on = {}, false
for line in src:gmatch("([^\n]*)\n") do
    if line:match("^function PK%.pin%(") then
        on = true
    end
    if on then
        parts[#parts + 1] = line
        if line == "end" then
            break
        end
    end
end
local body = table.concat(parts, "\n")
ok(type(body) == "string" and #body > 0, "PK.pin body is readable")
if type(body) == "string" then
    ok(body:match("TEX_DIAMOND") == nil, "PK.pin does not use the diamond texture")
    ok(body:match("TEX_RING") == nil and body:match("TEX_DOT") == nil,
        "PK.pin does not use the path-dot textures")
    ok(body:match("b%.tag") == nil and body:match("CreateLine") == nil,
        "PK.pin does not build a tag box or lead line")
    ok(body:match("TEX_CIRCLE") ~= nil, "PK.pin uses the crisp circle")
    ok(body:match("OnUpdate") == nil, "PK.pin does not use OnUpdate")
    ok(body:match("SetWidth") ~= nil and body:match("SetHeight") ~= nil,
        "PK.pin sets width and height after the texture")
end
ok(src:match("PK%.DOT_STEP") ~= nil and src:match("function PK%.bead") ~= nil,
    "path dot code is still present")
local mm = readAll(REPO .. "/Questmeister/Minimap.lua")
ok(mm:match("qm%-diamond") ~= nil, "the minimap diamond was left alone")
local bar = readAll(REPO .. "/Questmeister/NavBar.lua")
ok(bar:match("qm%-diamond") ~= nil, "the route-bar badge diamond was left alone")

local toc = readAll(REPO .. "/Questmeister/Questmeister.toc")
local media = io.open(REPO .. "/Questmeister/media/qm-circle.tga", "rb")
ok(media ~= nil, "media/qm-circle.tga is present")
if media then
    local hdr = media:read(18)
    media:close()
    ok(hdr and hdr:byte(3) == 2 and hdr:byte(17) == 32, "qm-circle is an uncompressed 32-bit TGA")
end
ok(src:match("function PK%.placePin") ~= nil, "a failed pin cannot stop the rest")
ok(toc:match("Version:%s*%d+%.%d+%.%d+%.%d+") ~= nil, "toc has a four-part Version")
ok(toc:match("Interface:%s*16001") ~= nil, "toc Interface is 16001")

-- 0.2.7.28: profession-gated objectives
do
    local PK = NAV.PK
    ok(PK.profFor("8 Incendicite Ore", nil) == "Mining", "0.2.7.28: Incendicite Ore needs Mining")
    ok(PK.profFor("Collect 4 ore", "Incendicite Mineral Vein") == "Mining", "0.2.7.28: a mineral vein source needs Mining")
    ok(PK.profFor("Mageroyal", nil) == "Herbalism" or PK.profFor("Mageroyal herb", nil) == "Herbalism", "0.2.7.28: herbs need Herbalism")
    ok(PK.profFor("Kill Bluegill Murloc", nil) == nil, "0.2.7.28: a kill objective needs no profession")
    local savedN, savedI = GetNumSkillLines, GetSkillLineInfo
    GetNumSkillLines = function() return 3 end
    GetSkillLineInfo = function(k)
        local names = { "Alchemy", "Herbalism", "Cooking" }
        return names[k], false, false, 50
    end
    ok(PK.hasProfession("Mining") == false, "0.2.7.28: Mining missing from the skill list reads as not learned")
    ok(PK.hasProfession("Herbalism") == true, "0.2.7.28: Herbalism in the skill list reads as learned")
    ok(PK.profMissing("Incendicite Ore", nil) == "Mining", "0.2.7.28: without Mining the ore objective is gated")
    ok(PK.profMissing("Mageroyal herb", nil) == nil, "0.2.7.28: with Herbalism the herb objective is not gated")
    GetNumSkillLines, GetSkillLineInfo = savedN, savedI
end
io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
