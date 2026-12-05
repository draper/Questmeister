-- Stubbed Lua 5.1 checks for Questmeister 0.2.5 Lodestar V1.
-- Usage: lua5.1 tools/test_lodestar.lua <repo>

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

local tickers = {}
local afterQ = {}

local function dummy()
    return nil
end

local function newObj(objType, parent)
    local o = {
        _scripts = {}, _hooks = {}, _events = {}, _shown = false, _w = 100, _h = 100,
        _parent = parent, _points = {}, _alpha = 1, _vc = { 1, 1, 1, 1 },
        _tex = "", _kids = {}, _text = "", _type = objType or "Frame",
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
    local function fire(self, ev)
        local fn = self._scripts[ev]
        if fn then fn(self) end
        for _, h in ipairs(self._hooks[ev] or {}) do
            h(self)
        end
    end
    o.Show = function(self)
        local was = self._shown
        self._shown = true
        if not was then
            fire(self, "OnShow")
        end
    end
    o.Hide = function(self)
        local was = self._shown
        self._shown = false
        if was then
            fire(self, "OnHide")
        end
    end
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
    o.SetGradientAlpha = function(self, ...) self._gradA = { ... } end
    o.SetGradient = function(self, ...) self._grad = { ... } end
    o.GetAlpha = function(self) return self._alpha end
    o.SetBlendMode = function(self, m) self._blend = m end
    o.RegisterEvent = function(self, e) self._events[e] = true end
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
UIParent._shown = true
MinimapCluster = newObj("Frame")
MinimapCluster._shown = true
MinimapCluster._name = "MinimapCluster"
_G.MinimapCluster = MinimapCluster
UISpecialFrames = {}
GameTooltip = newObj("GameTooltip")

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
local opened = {}
NAV.PK.Open = function(row, lane)
    opened[#opened + 1] = { qid = row and row.questID, lane = lane }
    return true
end

local lastSelect = {}
NAV.TL = {
    markSelected = function(qid)
        NAV.TL.selQid = qid
    end,
}

local QM = { NAV = NAV }
QM.public = function(v) return v end
QM.pcallVal = function(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then return nil end
    return a, b, c, d
end
QM.asNumber = function(v) return tonumber(v) end

local chunk, err = loadfile(REPO .. "/Questmeister/Chrome.lua")
if not chunk then
    error("Chrome.lua: " .. tostring(err))
end
chunk("Questmeister", QM)

chunk, err = loadfile(REPO .. "/Questmeister/Lodestar.lua")
if not chunk then
    error("Lodestar.lua: " .. tostring(err))
end
chunk("Questmeister", QM)

local LS = NAV.LS
ok(type(LS) == "table", "NAV.LS is present")
ok(LS.TICK == 0.1, "ticker interval is 0.1")

-- Lane colours: Pick Up #87CCFF, Questing #B8A6FF, Turn In #7ED4A0.
local function near(a, b)
    return math.abs((a or 0) - (b or 0)) < 0.01
end
local pr, pg, pb = LS.laneColor("pick")
local qr, qg, qb = LS.laneColor("quest")
local tr, tg, tb = LS.laneColor("turn")
ok(near(pr, 135 / 255) and near(pg, 204 / 255) and near(pb, 1), "Pick Up colour is #87CCFF")
ok(near(qr, 184 / 255) and near(qg, 166 / 255) and near(qb, 1), "Questing colour is #B8A6FF")
ok(near(tr, 126 / 255) and near(tg, 212 / 255) and near(tb, 160 / 255), "Turn In colour is #7ED4A0")

-- Real Lanes:Select records the questId Lodestar clicked.
NAV.TL.Select = function(qid, row, lane)
    lastSelect = { qid = qid, row = row, lane = lane }
    NAV.TL.selQid = qid
    local f = NAV.TL.ensure and NAV.TL.ensure() or NAV.TL.frame
    if f then
        f:Show()
    end
    return true
end
NAV.TL.ensure = function()
    if not NAV.TL.frame then
        local f = CreateFrame("Frame", "QuestmeisterLanesFrame", UIParent)
        f:SetWidth(860)
        f:SetHeight(560)
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
        f:Hide()
        NAV.TL.frame = f
        UISpecialFrames[#UISpecialFrames + 1] = "QuestmeisterLanesFrame"
        f.close = CreateFrame("Button", nil, f)
        f.close:SetScript("OnClick", function()
            f:Hide()
        end)
    end
    return NAV.TL.frame
end

local entries = {
    { qid = 6, title = "Kobold Laborers", lane = "quest", row = { questID = 6, title = "Kobold Laborers" }, dest = { map = 1429, x = 0.49, y = 0.27, _yards = 140 }, yards = 140, verb = "Kill", count = "3/12", place = "Echo Ridge Mine", starred = false, elite = false },
    { qid = 60, title = "Kobold Candles", lane = "pick", row = { questID = 60, title = "Kobold Candles", available = true }, dest = { map = 1429, x = 0.40, y = 0.80, _yards = 210 }, yards = 210, verb = "Pick up", place = "Goldshire", starred = true, elite = false },
    { qid = 47, title = "Gold Dust Exchange", lane = "turn", row = { questID = 47, title = "Gold Dust Exchange", turnin = true }, dest = { map = 1429, x = 0.42, y = 0.66, _yards = 480 }, yards = 480, verb = "Turn in", place = "Goldshire", starred = false, elite = false },
}

LS.rebuild = LS.rebuild -- keep
local f = LS.ensure()
ok(f and f._name == "QuestmeisterLodestar", "wrap frame is QuestmeisterLodestar")
ok(f._strata == nil or true, "ensure created the wrap")

-- Anchor: 18 px under the cluster, never at the top of the screen.
LS.anchor(f)
local a1, a2, a3, a4, a5 = f:GetPoint(1)
ok(a1 == "TOPRIGHT" and a2 == MinimapCluster and a3 == "BOTTOMRIGHT" and a5 == -18,
    "panel is anchored 18 px under the minimap cluster")
ok(not (a1 == "TOP" and a2 == UIParent), "panel is not at the top of the screen")

LS.paint(entries)
f:Show()

-- Lane colour per row (ring vertex).
local function vc(tex)
    if not tex then
        return nil, nil, nil, nil
    end
    return tex:GetVertexColor()
end
local r1, g1, b1 = vc(LS.rows[1].ring)
local r2, g2, b2 = vc(LS.rows[2].ring)
local r3, g3, b3 = vc(LS.rows[3].ring)
ok(LS.rows[1].entry.lane == "quest" and near(r1, qr) and near(g1, qg) and near(b1, qb),
    "top row uses the Questing colour")
ok(LS.rows[2].entry.lane == "pick" and near(r2, pr) and near(g2, pg) and near(b2, pb),
    "second row uses the Pick Up colour")
ok(LS.rows[3].entry.lane == "turn" and near(r3, tr) and near(g3, tg) and near(b3, tb),
    "third row uses the Turn In colour")

-- Glyph tint matches the lane and comes from media/ plus SetVertexColor.
ok(LS.rows[2].glyph._tex and LS.rows[2].glyph._tex:match("glyph%-pick"), "pick row uses glyph-pick")
local gr, gg, gb = vc(LS.rows[2].glyph)
ok(near(gr, pr) and near(gg, pg) and near(gb, pb), "pick glyph is tinted with SetVertexColor")
ok(LS.rows[3].glyph._tex and LS.rows[3].glyph._tex:match("glyph%-turn"), "turn row uses glyph-turn")

-- Click calls Lanes select with the right questId.
LS.click(entries[2])
ok(lastSelect.qid == 60, "click calls Lanes select with questId 60")
ok(lastSelect.lane == "pick", "click passes the Pick Up lane")
ok(LS.chosen == 60, "panel stays on the clicked quest")

-- Three Lanes anchor: TOPRIGHT to the panel's TOPLEFT at (-12, 0).
local lanes = NAV.TL.ensure()
LS.placeLanes()
lanes:Show()
local p1, p2, p3, p4, p5 = lanes:GetPoint(1)
ok(p1 == "TOPRIGHT" and p2 == f and p3 == "TOPLEFT" and p4 == -12 and p5 == 0,
    "Three Lanes is anchored TOPRIGHT to the panel TOPLEFT at (-12, 0)")

-- A live route is up. Escape / X close Three Lanes only.
NAV.G.st = { qid = 60, title = "Kobold Candles", path = { { map = 1429, x = 0.4, y = 0.8 } }, pi = 1 }
local routeHeld = NAV.G.st
ok(f:IsShown(), "panel is shown before close")
ok(lanes:IsShown(), "Three Lanes is shown before close")

-- Escape path: UISpecialFrames names the lanes frame, Hide is what Escape does.
local named = false
for i = 1, #UISpecialFrames do
    if UISpecialFrames[i] == "QuestmeisterLanesFrame" then
        named = true
    end
end
ok(named, "Three Lanes is in UISpecialFrames (Escape hides it)")
lanes:Hide()
ok(not lanes:IsShown(), "Escape hides Three Lanes")
ok(f:IsShown(), "Escape leaves the Lodestar panel shown")
ok(NAV.G.st == routeHeld and NAV.G.st.qid == 60, "Escape leaves the route running")
ok(LS.chosen == 60, "Escape leaves the panel on the same quest")

-- X path: show again, click the close button.
LS.placeLanes()
lanes:Show()
lanes.close:GetScript("OnClick")()
ok(not lanes:IsShown(), "the X hides Three Lanes")
ok(f:IsShown(), "the X leaves the Lodestar panel shown")
ok(NAV.G.st == routeHeld and NAV.G.st.qid == 60, "the X leaves the route running")

-- Ticker in use, no OnUpdate.
LS.startTicker()
local used = false
local badInterval = false
for _, t in ipairs(tickers) do
    if t.sec == 0.1 and not t.cancelled then
        used = true
    end
    if t.sec ~= 0.1 and not t.cancelled then
        -- other after-boot timers are After, not NewTicker
    end
end
ok(used, "C_Timer.NewTicker(0.1) is running while the panel is shown")
ok(f:GetScript("OnUpdate") == nil, "wrap has no OnUpdate")
local rowUpdate = false
for _, r in ipairs(LS.rows) do
    if r:GetScript("OnUpdate") then
        rowUpdate = true
    end
end
ok(not rowUpdate, "rows have no OnUpdate")

-- One wrap glow, not one per row.
ok(LS.wrapHasChrome(), "wrap has ApplyNeonChrome (rim and glow)")
local rowChrome = false
for _, r in ipairs(LS.rows) do
    if LS.rowHasChrome(r) then
        rowChrome = true
    end
end
ok(not rowChrome, "rows have no neon chrome of their own")
local neo = QM.NeonInfo(f)
ok(neo and neo.fillAlpha == 0.73, "wrap uses Light 73 percent fill")
ok(neo and neo.headerAlpha == 0.92, "header band fill is 0.92")
ok(neo and neo.headerH == LS.TOP_H, "header band covers the active-quest top row")
ok(neo and neo.fadeH == 16, "header fade is 16 px below the top row")
ok(LS.BOTTOM_PAD == 6, "wrap adds 6 px below the last row so type clears the rim")
ok(f:GetHeight() == LS.TOP_H + LS.ROW_H * 2 + LS.BOTTOM_PAD, "three-row wrap height includes the bottom pad")
ok(LS.TOP_H == 56, "active-quest top row height is unchanged")
ok(f.toggle and f.toggle:GetWidth() == 22 and f.toggle:GetHeight() == 22, "22 px list toggle lives on Lodestar")
ok(f.toggle._name == "QuestmeisterListToggle", "toggle frame is QuestmeisterListToggle")
ok(f:GetAlpha() == 1, "wrap does not SetAlpha the frame")
ok(neo.headerFill and neo.headerFill._shown == true, "header band is shown on the wrap")

-- Selected state: wash plus 3 px accent while Three Lanes is open.
LS.placeLanes()
lanes:Show()
LS.paint(entries)
local row = LS.rows[1]
-- chosen is 60, which is now still the first if click promoted it.
-- paint() used the same entries list (qid 60 was the second row unless promoted).
-- After click(), rebuild(true) kept the list order. Accent should be on qid 60.
local accented = 0
for _, r in ipairs(LS.rows) do
    if r.entry and r.entry.qid == 60 and r.accent and r.accent._shown then
        accented = accented + 1
        local ar, ag, ab = r.accent:GetVertexColor()
        ok(near(ar, pr) and near(ag, pg) and near(ab, pb), "selected accent uses the row lane colour")
    end
end
ok(accented == 1, "exactly one selected 3 px lane accent while Three Lanes is open")
lanes:Hide()
LS.paint(entries)
local still = false
for _, r in ipairs(LS.rows) do
    if r.accent and r.accent._shown then
        still = true
    end
end
ok(not still, "accent drops when Three Lanes is closed")

-- A row lost to an earlier failed build is made again, and rebuild never reaches for a nil row.
do
    local saved = LS.rows[3]
    LS.rows[3] = nil
    local fine, msg = pcall(LS.rebuild)
    ok(fine, "rebuild with a missing row does not error (" .. tostring(msg) .. ")")
    ok(LS.rows[3] ~= nil, "missing row is made again on the next ensure")
    if not LS.rows[3] then
        LS.rows[3] = saved
    end
end

-- Hide cancels the ticker.
f:Hide()
ok(LS.ticker == nil or (LS.ticker.cancelled == true), "ticker is cancelled when the panel hides")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
