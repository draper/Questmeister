-- Stubbed Lua 5.1 checks for Questmeister 0.2.7.15 Lodestar stale rows.
-- Usage: lua5.1 tools/test_lodestar_stale.lua <repo>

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

-- ---------------------------------------------------------------------------
-- 0.2.7.15 stale-row checks: turn-in, new pickup, stale QuestTimes record,
-- and a rebuild failure that is printed once and leaves no stale row.
-- ---------------------------------------------------------------------------
local printed = {}
print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end printed[#printed + 1] = table.concat(t, " ") end
GetTime = function() return 100 end

local logRows = {
    { questID = 6, title = "Kobold Laborers", map = 1429, x = 0.49, y = 0.27 },
    { questID = 47, title = "Gold Dust Exchange", turnin = true, map = 1429, x = 0.42, y = 0.66 },
}
QM.readLiveQuestLog = function() return logRows end
local groups = {}
QM.prepareQuestLogGroups = function() return groups end

local function drain()
    local n = 0
    while #afterQ > 0 and n < 50 do
        local q = table.remove(afterQ, 1)
        q.fn()
        n = n + 1
    end
end
local function shownIds()
    local ids = {}
    for _, e in ipairs(LS.entries or {}) do ids[e.qid] = e.lane end
    return ids
end

drain()
LS.queueRebuild("PLAYER_ENTERING_WORLD")
drain()
local ids = shownIds()
ok(ids[6] == "quest" and ids[47] == "turn", "first build shows the quest and the turn-in")
ok(LS.lastRebuild == 100, "rebuild stamps lastRebuild")

-- Turn-in: the event can arrive before the log drops the quest.
LS.queueRebuild("QUEST_TURNED_IN")
local lateSeen = false
for _, q in ipairs(afterQ) do if q.sec == LS.LATE_REBUILD then lateSeen = true end end
ok(lateSeen, "a quest event queues a late rebuild as well")
-- the quick rebuild runs while the log still has quest 47
table.remove(afterQ, 1).fn()
ok(shownIds()[47] == "turn", "quick rebuild still sees the quest (log lag)")
table.remove(logRows, 2)          -- now the log catches up
drain()
ok(shownIds()[47] == nil, "late rebuild drops the turned-in quest")

-- New pickup: an available quest in the zone feed shows as a pick row; after
-- accepting it, it moves to the quest lane.
groups = { { current = true, recs = { { questID = 60, title = "Kobold Candles", available = true, map = 1429, x = 0.4, y = 0.8 } } } }
LS.queueRebuild("QUEST_LOG_UPDATE")
drain()
ok(shownIds()[60] == "pick", "new pickup shows in the pick lane")
groups = {}
logRows[#logRows + 1] = { questID = 60, title = "Kobold Candles", map = 1429, x = 0.4, y = 0.8 }
LS.queueRebuild("QUEST_ACCEPTED")
drain()
ok(shownIds()[60] == "quest", "accepted quest moves to the quest lane")

-- Stale QuestTimes record: broken samples are skipped, not fatal.
NAV.QT = nil
local qtDB = { questTimes = { samples = {
    { questID = 6, shareSeconds = 600, formulaMin = 8 },
    { questID = nil, shareSeconds = 300 },
    { questID = 47, shareSeconds = "300" },
    "junk",
} } }
QM.db = function() return qtDB end
local qchunk, qerr = loadfile(REPO .. "/Questmeister/QuestTimes.lua")
ok(qchunk ~= nil, "QuestTimes.lua loads: " .. tostring(qerr))
if qchunk then
    local okLoad, le = pcall(qchunk, "Questmeister", QM)
    ok(okLoad, "QuestTimes.lua runs with stubs " .. tostring(le))
    local okS, st = pcall(NAV.QT.stats)
    ok(okS and type(st) == "table", "stats survives a stale record " .. (okS and "" or tostring(st)))
    ok(okS and st.stale == 3 and st.usable == 1, "three stale records skipped, one kept")
    local okM, m, src = pcall(NAV.QT.minutesFor, 6, 8)
    ok(okM and type(m) == "number" and src == "learned", "minutesFor still learns from good records")
    local okL = pcall(NAV.QT.label, "learned", nil)
    ok(okL, "label copes with a missing run count")
end

-- A rebuild that fails is printed once, counted, and leaves no stale row.
local realMake = LS.makeEntry
LS.makeEntry = function() error("boom from a stub") end
table.remove(logRows, 1)          -- quest 6 left the log too
LS.queueRebuild("QUEST_REMOVED")
drain()
LS.queueRebuild("QUEST_LOG_UPDATE")
drain()
local hits = 0
for _, line in ipairs(printed) do if string.match(line, "Lodestar could not refresh") then hits = hits + 1 end end
ok(hits == 1, "first failure printed once (" .. hits .. ")")
ok((LS.rebuildFailures or 0) >= 2, "later failures are counted")
ok(shownIds()[6] == nil, "a failed rebuild still drops the removed quest's row")
LS.makeEntry = realMake
LS.queueRebuild("QUEST_LOG_UPDATE")
drain()
ok(shownIds()[60] == "quest", "rebuild recovers once the fault is gone")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
