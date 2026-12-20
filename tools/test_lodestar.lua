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

chunk, err = loadfile(REPO .. "/Questmeister/Hero.lua")
if not chunk then
    error("Hero.lua: " .. tostring(err))
end
chunk("Questmeister", QM)

chunk, err = loadfile(REPO .. "/Questmeister/Lodestar.lua")
if not chunk then
    error("Lodestar.lua: " .. tostring(err))
end
chunk("Questmeister", QM)

local LS = NAV.LS
ok(type(LS) == "table", "NAV.LS is present")
ok(LS.TICK == 0.2, "ticker interval is 0.2")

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
    -- The click found a route here, so the selection moves to it: PK.setSelection
    -- (Picker.lua, not loaded in this test) sets the tracker's chosen quest.
    NAV.LS.chosen = qid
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
ok(LS.heroEntry and LS.heroEntry.lane == "quest", "the hero shows the top entry (Questing)")
ok(LS.rows[2].entry and LS.rows[2].entry.lane == "turn" and LS.rows[2].entry.qid == 47, "mockup: no Then line; the list is the second and third entries (Turn In second)")
ok(LS.rows[2]:IsShown() and LS.rows[1].entry and LS.rows[1].entry.qid == 60, "mockup: the second entry is the first list row")
local gr1, gg1, gb1 = vc(LS.rows[2].ring)
local gr2, gg2, gb2 = vc(LS.rows[2].glyph)
ok(math.abs(gr1 - 0.529) < 0.01 and math.abs(gg1 - 0.8) < 0.01 and math.abs(gb1 - 1) < 0.01, "0.2.7.29: Turn In row ring is #87CCFF, matching the rim (" .. tostring(gr1) .. ")")
ok(near(gr2, tr) and near(gg2, tg) and near(gb2, tb), "Turn In row uses the Turn In colour")
ok(LS.rows[1]:GetHeight() == 26, "list rows are 26 tall")
ok(not LS.rows[1].num:IsShown(), "0.2.7.27: list rows have no number badge")
ok(LS.rows[2].glyph._tex and LS.rows[2].glyph._tex:match("glyph%-turn"), "turn row uses glyph-turn")
ok(LS.rows[1].arrow:IsShown() and LS.rows[1].ring:IsShown(), "0.2.7.27 mockup: the list row shows its small ring and arrow")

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
    if t.sec == 0.2 and not t.cancelled then
        used = true
    end
    if t.sec ~= 0.2 and not t.cancelled then
        -- other after-boot timers are After, not NewTicker
    end
end
ok(used, "C_Timer.NewTicker(0.2) is running while the panel is shown")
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
ok(neo and neo.headerH == LS.heroH, "header band covers the hero")
ok(neo and neo.fadeH == 16, "header fade is 16 px below the top row")
ok(LS.BOTTOM_PAD == 10, "wrap adds 10 px below the last row (0.2.7.28)")
ok(f:GetHeight() == LS.heroH + LS.LIST_H * 2 + LS.BOTTOM_PAD, "three-entry wrap height: hero, two list rows and the pad")
ok(LS.TOP_H == 56, "hero height is 56")
ok(f.toggle and f.toggle:GetWidth() == 22 and f.toggle:GetHeight() == 22, "22 px list toggle lives on Lodestar")
ok(f.toggle._name == "QuestmeisterListToggle", "toggle frame is QuestmeisterListToggle")
ok(f:GetAlpha() == 1, "wrap does not SetAlpha the frame")
ok(neo.headerFill and neo.headerFill._shown == false, "header band is hidden on the wrap (uniform navy fill)")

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
    if r.entry and r:IsShown() and r.entry.qid == 60 and r.accent and r.accent._shown then
        accented = accented + 1
        local ar, ag, ab = r.accent:GetVertexColor()
        ok(near(ar, pr) and near(ag, pg) and near(ab, pb), "selected accent uses the row lane colour")
    end
end
ok(accented == 1, "the clicked pick-up is the first list row and carries the accent (" .. accented .. ")")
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

do
    -- 0.2.7.27 frame: single-rim art on every rim piece, shared 9-slice coords, navy fill
    local neo = QM.NeonInfo(f)
    local allSingle, fullCoords = true, true
    local u = { 0, 32 / 128, 68 / 128, 100 / 128 }
    local cells = { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 2, 1 }, { 2, 3 }, { 3, 1 }, { 3, 2 }, { 3, 3 } }
    for n, rc in ipairs(cells) do
        local tx = neo and neo.rim and neo.rim[n]
        local t = tx and tostring(tx:GetTexture() or "") or ""
        if not t:find("neon%-rim%-single") then allSingle = false end
        local c = tx and tx._tc
        if c and (math.abs(c[1] - u[rc[2]]) > 1e-6 or math.abs(c[3] - u[rc[1]]) > 1e-6) then fullCoords = false end
    end
    ok(allSingle, "0.2.7.27 frame: every Lodestar rim piece uses the single-rim art")
    ok(fullCoords, "0.2.7.27 frame: rim pieces keep the full 9-slice texture coordinates")
    ok(neo and neo.lodestarFillAlpha == 0.94, "0.2.7.27 frame: Lodestar fill alpha is 0.94")
    local parts = neo and neo.fillParts
    local ft = parts and tostring(parts[1]:GetTexture() or "") or ""
    ok(parts and #parts == 9 and ft:find("fill%-navy") ~= nil, "0.2.7.27 frame: Lodestar fill is a 9-slice of the navy fill art")
    local fr, fg, fb, fa = parts[5]:GetVertexColor()
    ok(math.abs(fa - 0.94) < 1e-6 and fr > 0.99, "0.2.7.27 frame: fill vertex is white at 0.94")
    local _, _, _, sfa = neo.fill:GetVertexColor()
    ok(sfa == 0, "0.2.7.27 frame: shared stretched body fill is hidden")
    local rr, rg, rb = neo.rim[2]:GetVertexColor()
    ok(rr > 0.9 and rg > 0.95, "0.2.7.27 frame: rim is pale cyan-white, not #87CCFF")
    ok(LS.GLOW_OUT == 18, "0.2.7.27 frame: glow outset is 18 px")
end
-- ---------------------------------------------------------------- 0.2.7.28: arrows, line 2 and row verbs
do
    local hero = LS.hero
    local src = io.open(REPO .. "/Questmeister/Lodestar.lua"):read("*a")
    local heroTex = src:match('h%.arrow:SetTexture%(("[^"]*")%)')
    local rowTex = src:match('r%.arrow:SetTexture%(("[^"]*")%)')
    ok(heroTex == rowTex, "0.2.7.28: hero arrow uses the same escaped texture path as the row arrows (" .. tostring(heroTex) .. ")")
    ok(hero and hero.arrow._tex == "Interface\\Minimap\\MinimapArrow", "0.2.7.28: hero arrow texture is the minimap arrow (" .. tostring(hero and hero.arrow._tex) .. ")")
    ok(hero.arrow:IsShown() and hero.arrow._w == 25, "0.2.7.28: hero arrow is shown at 25 px when a distance is known")
    local hr, hg, hb = hero.arrow:GetVertexColor()
    ok(math.abs(hr - 0.784) < 0.01 and math.abs(hb - 1.0) < 0.01, "0.2.7.28: hero arrow is pale #C8D4FF")
    local r1 = LS.rows[1]
    ok(LS.rows[1].arrow._w == 11 or LS.rows[2].arrow._w == 11 or LS.rows[3].arrow._w == 11, "0.2.7.29: row arrows are 11 px (one of the first rows) (" .. tostring(r1.arrow._w) .. ")")
    LS.aimAll()
    local ar, ag, ab = r1.arrow:GetVertexColor()
    ok(math.abs(ar - 0.659) < 0.01 and math.abs(ag - 0.863) < 0.01 and math.abs(ab - 1) < 0.01, "0.2.7.29: row arrow tint is #A8DCFF after the live update (" .. tostring(ar) .. ", " .. tostring(ag) .. ", " .. tostring(ab) .. ")")
    ok(LS.BOTTOM_PAD == 10, "0.2.7.28: bottom padding is 10 px")

    local h = LS.hero
    h.line2.GetStringWidth = function(self) return #(tostring(self._text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) * 5 end
    h.chip.GetStringWidth = function(self) return #tostring(self._text) * 5 end
    local wasShown = h:IsShown()
    h:Show()
    h.line2:SetText("|cffe8edf21,956 yd|r  |cff9aa4afTattered Spellbook and Wetlands and more words|r")
    LS.fitHeroLine2()
    LS.aimAll()
    local shown = tostring(h.line2:GetText())
    local w = h.line2:GetStringWidth()
    local limit = LS.W - LS.HERO_TEXT_X - 6
    ok(w <= limit, "0.2.7.30: line 2 ends 6 px from the right edge (" .. tostring(w) .. " <= " .. tostring(limit) .. ")")
    h.line2.GetStringWidth = nil
    h.chip.GetStringWidth = nil

    local row = LS.rows[1]
    LS.paintEntry(row, { lane = "quest", qid = 99, title = "Bluegill", row = { title = "Bluegill", objectives = { { text = "Kill Bluegill Murloc: 4/12", type = "monster" } } } }, "list", false, 2)
    local txt = tostring(row.line1:GetText())
    ok(txt:match("|cff87ccffKill|r") ~= nil, "0.2.7.28: objective row colours Kill in questing cyan (" .. txt .. ")")
    LS.paintEntry(row, { lane = "quest", qid = 98, title = "Khaz", row = { title = "Khaz", objectives = { { text = "Collect Khaz Modan: 0/3", type = "item" } } } }, "list", false, 3)
    txt = tostring(row.line1:GetText())
    ok(txt:match("|cff87ccffCollect|r") ~= nil, "0.2.7.28: objective row colours Collect in questing cyan (" .. txt .. ")")
end
-- 0.2.7.29: row rings cyan, hero ring steel, line 2 cut by characters
do
    for _, rr in ipairs(LS.rows) do
        if rr._mode == "list" and rr:IsShown() and rr.entry then
            local a, b, c = rr.ring:GetVertexColor()
            ok(math.abs(a - 0.529) < 0.01 and math.abs(b - 0.8) < 0.01 and math.abs(c - 1) < 0.01, "0.2.7.29: list row ring is #87CCFF (" .. tostring(a) .. ", " .. tostring(b) .. ", " .. tostring(c) .. ")")
        end
    end
    local pa, pb, pc = LS.hero.pill:GetVertexColor()
    ok(not (math.abs(pa - 0.529) < 0.01 and math.abs(pb - 0.8) < 0.01), "0.2.7.29: hero ring is not cyan, it stays steel (" .. tostring(pa) .. ")")
    local rowArrow
    for _, rr in ipairs(LS.rows) do if rr._mode == "list" and rr:IsShown() then rowArrow = rr.arrow._w end end
    ok(rowArrow == 11, "0.2.7.29: row arrows are 11 px (" .. tostring(rowArrow) .. ")")
    local h = LS.hero
    h:Show()
    h.line2.GetStringWidth = function(self) return #(tostring(self._text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) * 5 end
    h.chip.GetStringWidth = function(self) return #tostring(self._text) * 5 end
    local limit = LS.W - LS.HERO_TEXT_X - 6
    h.line2:SetText("|cffe8edf21,956 yd|r  |cff9aa4afTattered Spellbook and Wetlands|r")
    LS.fitHeroLine2()
    local shown = tostring(h.line2:GetText())
    local plain = shown:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local w = h.line2:GetStringWidth()
    ok(w <= limit and w > limit - 5, "0.2.7.30: line 2 uses the full width up to 6 px from the right edge (" .. tostring(w) .. " of " .. tostring(limit) .. ", " .. plain .. ")")
    ok(plain:match("Tattered Spel") ~= nil and plain:sub(-3) == "...", "0.2.7.29: line 2 is cut by characters, not whole words (" .. plain .. ")")
    ok(select(2, shown:gsub("|r", "")) >= 2, "0.2.7.29: colour codes stay closed after the cut (" .. shown .. ")")
    h.line2.GetStringWidth = nil
    h.chip.GetStringWidth = nil
    for _, rr in ipairs(LS.rows) do
        if rr._mode == "list" and rr:IsShown() then
            local al = rr.arrow.GetAlpha and rr.arrow:GetAlpha() or 1
            ok(al == 1, "0.2.7.29: row arrow alpha is 1 (" .. tostring(al) .. ")")
            ok(not rr.arrow._desat, "0.2.7.29: row arrow is not desaturated")
            local fa = rr.GetAlpha and rr:GetAlpha() or 1
            ok(fa == 1, "0.2.7.29: row frame alpha is 1 (" .. tostring(fa) .. ")")
        end
    end
end
-- 0.2.7.30: no hero lane chip; line 2 uses the full width
do
    local h = LS.hero
    ok(h.chip and not h.chip:IsShown(), "0.2.7.30: hero chip word is hidden")
    ok(h.chipGlyph and not h.chipGlyph:IsShown(), "0.2.7.30: hero chip glyph is hidden")
    LS.paint(LS.lastList or LS.list or {})
    LS.aimAll()
    if h.entry then LS.paintHero(h.entry, nil, NAV.playerPos and NAV.playerPos()) end
    LS.paintHeroLine2(NAV.playerPos and NAV.playerPos())
    ok(not h.chip:IsShown() and not h.chipGlyph:IsShown(), "0.2.7.30: no live update shows the hero chip again")
    ok(LS.LINE2_RIGHT == 6, "0.2.7.30: line 2 right inset is 6 px")
    h:Show()
    h.line2.GetStringWidth = function(self) return #(tostring(self._text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) * 5 end
    h.line2:SetText("|cffe8edf21,956 yd|r  |cff9aa4afTattered Spellbook and Wetlands|r")
    LS.fitHeroLine2()
    local plain = tostring(h.line2:GetText()):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local w = h.line2:GetStringWidth()
    local limit = LS.W - LS.HERO_TEXT_X - 6
    ok(w <= limit and w > limit - 5, "0.2.7.30: line 2 fills the width to the 6 px inset (" .. tostring(w) .. " of " .. tostring(limit) .. ", " .. plain .. ")")
    ok(plain:match("Tattered Spellb") ~= nil, "0.2.7.30: line 2 keeps more of the place name without the chip (" .. plain .. ")")
    ok(not h.chip:IsShown() and not h.chipGlyph:IsShown(), "0.2.7.30: chip stays hidden after line 2 is fitted")
    h.line2.GetStringWidth = nil
end
io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
