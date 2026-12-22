-- Stubbed Lua 5.1 checks for world-map drawing: live guide over a stale pick,
-- art above the route layer, cross-map projection, and every map verdict.
-- Usage: lua5.1 tools/test_mapdraw.lua <repo>

local REPO = arg[1] or "."
local now = 1000
local frames = {}
local timers = {}
local tickers = {}
local chatLog = {}
local buildStr = "71309"
local pos = { map = 1429, mx = 0.42, my = 0.65, uy = 1300, ux = 1260, uz = 45.2, inst = 0 }
local zoneName, subName = "Elwynn Forest", "Goldshire"
local swim, fly, mount, closed = false, nil, false, false
-- fly is nil: IsFlying is left unset to match a client that does not expose it.

local function dummy()
    return nil
end

local function newObj(objType)
    local o = {
        _scripts = {}, _events = {}, _shown = false, _w = 100, _h = 100,
        _text = "", _checked = false, _name = nil, _level = 5, _parent = nil,
    }
    local names = {
        "SetParent", "SetPoint", "ClearAllPoints", "SetFrameStrata", "SetFrameLevel",
        "SetMovable", "SetClampedToScreen", "EnableMouse", "RegisterForDrag", "SetSize",
        "SetWidth", "SetHeight", "SetScale", "SetAlpha", "SetAllPoints", "SetID",
        "SetJustifyH", "SetJustifyV", "SetFontObject", "SetTextColor", "SetVertexColor",
        "SetTexCoord", "SetTexture", "SetColorTexture", "SetSnapToPixelGrid", "SetShown",
        "Raise", "Lower", "SetResizable", "SetMinResize", "SetMaxResize", "SetHitRectInsets",
        "RegisterForClicks", "SetNormalTexture", "SetPushedTexture", "SetHighlightTexture",
        "SetDisabledTexture", "SetNormalFontObject", "SetHighlightFontObject",
        "SetScript", "HookScript", "GetScript", "RegisterEvent", "UnregisterEvent",
        "Show", "Hide", "IsShown", "IsVisible", "GetWidth", "GetHeight", "GetSize",
        "GetText", "SetText", "SetChecked", "GetChecked", "GetStringHeight", "GetStringWidth",
        "GetFrameLevel", "GetEffectiveScale", "GetScale", "GetCenter", "GetName",
        "GetObjectType", "GetNumRegions", "GetRegions", "GetVerticalScroll",
        "GetVerticalScrollRange", "GetMinMaxValues", "GetValue", "GetParent", "GetTexture",
        "GetMapID", "CreateFontString", "CreateTexture", "CreateLine", "GetCanvas",
        "Cancel", "SetFrameStrata", "EnableKeyboard", "SetOwner", "AddLine",
    }
    for _, m in ipairs(names) do
        if o[m] == nil then
            o[m] = dummy
        end
    end
    o.SetScript = function(self, what, fn) self._scripts[what] = fn end
    o.HookScript = function(self, what, fn)
        local key = "hook" .. what
        local prev = self._scripts[key]
        self._scripts[key] = prev and function(...) prev(...); fn(...) end or fn
    end
    o.GetScript = function(self, what) return self._scripts[what] end
    o.RegisterEvent = function(self, e) self._events[e] = true end
    o.UnregisterEvent = function(self, e) self._events[e] = nil end
    o.Show = function(self) self._shown = true end
    o.Hide = function(self) self._shown = false end
    o.IsShown = function(self) return self._shown end
    o.IsVisible = function(self) return self._shown end
    o.SetShown = function(self, v) self._shown = not not v end
    o.GetWidth = function(self) return self._w end
    o.GetHeight = function(self) return self._h end
    o.GetSize = function(self) return self._w, self._h end
    o.SetWidth = function(self, v) self._w = v end
    o.SetHeight = function(self, v) self._h = v end
    o.SetSize = function(self, w, h) self._w, self._h = w, h end
    o.SetText = function(self, t) self._text = t end
    o.GetText = function(self) return self._text end
    o.SetChecked = function(self, v) self._checked = v and true or false end
    o.GetChecked = function(self) return self._checked end
    o.GetStringHeight = function() return 12 end
    o.GetStringWidth = function() return 50 end
    o.SetFrameLevel = function(self, n) self._level = n end
    o.GetFrameLevel = function(self) return self._level or 5 end
    o.GetEffectiveScale = function() return 1 end
    o.GetScale = function() return 1 end
    o.GetCenter = function() return 50, 50 end
    o.GetName = function(self) return self._name end
    o.GetObjectType = function() return objType end
    o.GetNumRegions = function() return 0 end
    o.GetRegions = function() return nil end
    o.GetVerticalScroll = function() return 0 end
    o.GetVerticalScrollRange = function() return 0 end
    o.GetMinMaxValues = function() return 0, 1 end
    o.GetValue = function() return 0 end
    o.SetParent = function(self, p) self._parent = p end
    o.GetParent = function(self) return self._parent or UIParent end
    o.GetTexture = function() return nil end
    o.GetMapID = function() return pos.map end
    o.CreateFontString = function() return newObj("FontString") end
    o.CreateTexture = function() return newObj("Texture") end
    o.CreateLine = function() return newObj("Line") end
    o._kids = {}
    o._regions = {}
    o._strata = "MEDIUM"
    o._alpha = 1
    o.SetFrameStrata = function(self, s) self._strata = s end
    o.GetFrameStrata = function(self) return self._strata or "MEDIUM" end
    o.GetAlpha = function(self) return self._alpha or 1 end
    o.SetAlpha = function(self, a) self._alpha = a end
    o.IsForbidden = function() return false end
    o.GetRect = function(self)
        return 0, 0, self._w or 0, self._h or 0
    end
    o.GetObjectType = function(self) return self._type or "Frame" end
    o.GetChildren = function(self) return unpack(self._kids) end
    o.GetRegions = function(self) return unpack(self._regions) end
    o.SetParent = function(self, p)
        if self._parent and self._parent._kids then
            for i, k in ipairs(self._parent._kids) do
                if k == self then
                    table.remove(self._parent._kids, i)
                    break
                end
            end
        end
        self._parent = p
        if p and p._kids then
            p._kids[#p._kids + 1] = self
        end
    end
    o.CreateTexture = function(self)
        local t = newObj("Texture")
        t._parent = self
        t._shown = true
        t._type = "Texture"
        self._regions[#self._regions + 1] = t
        return t
    end
    o.GetCanvas = function(self)
        if not self._canvas then
            self._canvas = newObj("Frame")
            self._canvas:SetParent(self)
            self._canvas:SetSize(800, 600)
            self._canvas:Show()
        end
        return self._canvas
    end
    o.SetMultiLine = function(self, v) self._multi = v end
    o.SetAutoFocus = function(self, v) self._focus = v end
    o.HighlightText = function(self) self._hi = true end
    o.EnableKeyboard = function(self) self._key = true end
    o.Cancel = function() end
    return o
end

function CreateFrame(objType, name, parent)
    local f = newObj(objType)
    f._name = name
    f:SetParent(parent)
    frames[#frames + 1] = f
    if name then
        _G[name] = f
    end
    return f
end

local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f._events[event] and f._scripts.OnEvent then
            f._scripts.OnEvent(f, event, ...)
        end
    end
end

local function runDue()
    local due = timers
    timers = {}
    for _, item in ipairs(due) do
        if not item.cancelled then
            item.fn()
        end
    end
    local keep = {}
    for _, tk in ipairs(tickers) do
        if not tk.cancelled then
            tk.fn()
            keep[#keep + 1] = tk
        end
    end
    tickers = keep
end

function advance(sec, steps)
    steps = steps or 1
    for _ = 1, steps do
        now = now + sec
        runDue()
    end
end

UIParent = newObj("Frame")
Minimap = newObj("Frame")
WorldMapFrame = newObj("Frame")
GameTooltip = newObj("GameTooltip")
ChatFontNormal = {}
UISpecialFrames = {}
SlashCmdList = {}
DEFAULT_CHAT_FRAME = {
    AddMessage = function(_, msg)
        chatLog[#chatLog + 1] = msg
    end,
}

C_Timer = {
    After = function(_, fn)
        timers[#timers + 1] = { fn = fn, cancelled = false }
    end,
    NewTicker = function(_, fn)
        local tk = { fn = fn, cancelled = false }
        tickers[#tickers + 1] = tk
        return {
            Cancel = function()
                tk.cancelled = true
            end,
        }
    end,
}

C_AddOns = {
    GetAddOnMetadata = function(name, field)
        if field == "Version" then
            return (name == "Questmeister") and "0.2.3" or "0.7.0-dev"
        end
    end,
}

C_QuestLog = {
    GetNumQuestLogEntries = function() return 2 end,
    GetInfo = function(i)
        if i == 1 then return { isHeader = true, title = "Elwynn Forest" } end
        return { questID = 33, title = "Wolves Across the Border", level = 2, isHeader = false }
    end,
    GetQuestObjectives = function() return { { text = "Diseased Timber Wolf slain: 3/8", type = "monster", finished = false, numFulfilled = 3, numRequired = 8 } } end,
    IsComplete = function() return false end,
    GetAllCompletedQuestIDs = function() return { 7, 783 } end,
}

C_Map = {
    GetBestMapForUnit = function() return pos.map end,
    GetPlayerMapPosition = function()
        return { x = pos.mx, y = pos.my, GetXY = function(s) return s.x, s.y end }
    end,
    GetMapInfo = function(m) return { mapID = m, name = "Elwynn Forest", mapType = 3, parentMapID = 1415 } end,
    GetWorldPosFromMapPos = function(m, v)
        if m == 9999 then
            return nil
        end
        local W, H = 3000, 2000
        if m == 1437 then
            W, H = 4115, 2743 -- stub size of the Wetlands map in yards
        end
        -- one world position per map (offset), so zones do not overlap in the stub
        return 0, { x = v.x * W + m * 100000, y = v.y * H, GetXY = function(s) return s.x, s.y end }
    end,
    GetMapPosFromWorldPos = function(c, w, m)
        return m, { GetXY = function() return w.x / 3000, w.y / 2000 end }
    end,
}

function CreateVector2D(x, y) return { x = x, y = y, GetXY = function(s) return s.x, s.y end } end
function hooksecurefunc() end
function strtrim(s, chars)   -- WoW: strtrim(str, chars) trims the characters in chars (default whitespace)
    s = tostring(s or "")
    local set = "%s"
    if chars ~= nil then
        set = "[" .. (tostring(chars):gsub("[%^%]%-%%]", "%%%0")) .. "]"
    end
    return (s:match("^" .. set .. "*(.-)" .. set .. "*$"))
end
function GetBuildInfo() return "1.60.1", buildStr, "Dec 5 2026", 16001 end
function UnitName() return "Knore" end
function GetRealmName() return "Forever" end
function UnitClass() return "Shaman", "SHAMAN", 7 end
function UnitRace() return "Dwarf", "Dwarf" end
function UnitLevel() return 25 end
function UnitSex() return 2 end
function UnitFactionGroup() return "Alliance", "Alliance" end
function UnitXP() return 1000 end
function UnitXPMax() return 31700 end
function GetXPExhaustion() return nil end
function UnitIsConnected() return true end
function UnitIsDeadOrGhost() return false end
function UnitHealth() return 100 end
function UnitHealthMax() return 100 end
function UnitPower() return 50 end
function UnitPowerMax() return 50 end
function GetMoney() return 123456 end
function GetZoneText() return zoneName end
function GetRealZoneText() return zoneName end
function GetSubZoneText() return subName end
function GetMinimapZoneText() return subName end
function IsResting() return false end
function InCombatLockdown() return false end
function IsShiftKeyDown() return false end
function GetTime() return now end
function GetNumSkillLines() return 0 end
function GetNumFactions() return 0 end
function GetInventoryItemLink() return nil end
function GetInventoryItemID() return nil end
function GetAverageItemLevel() return 20, 20 end
function GetCursorPosition() return 0, 0 end
function ShowUIPanel(f) f:Show() end
function UnitGUID() return "Player-1-0001" end
function UnitPosition(unit)
    return pos.uy, pos.ux, pos.uz, pos.inst
end
function IsSwimming() return swim end
function IsMounted() return mount end
-- IsFlying is left unset on purpose (classic clients may not expose it).
_G["Is" .. "In" .. "doors"] = function() return closed end

tinsert = table.insert
tremove = table.remove
INVSLOT_FIRST_EQUIPPED, INVSLOT_LAST_EQUIPPED = 1, 19
function GetMaxPlayerLevel() return 60 end
function GetQuestDifficultyColor() return { r = 1, g = 1, b = 0 } end
function GetFactionInfoByID() return nil end
function GetFactionInfo() return nil end
function GetItemInfo() return nil end
function GetQuestLogSelection() return 0 end
function GetNumTalentTabs() return 0 end
function CanDualWield() return false end
GameFontNormal, GameFontNormalLarge, GameFontHighlightSmall = {}, {}, {}
C_SkillInfo, C_Reputation, C_Item = {}, {}, {}
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    chatLog[#chatLog + 1] = table.concat(parts, " ")
end
time = function() return now end
date = os.date

local function tocFiles(toc)
    local list = {}
    for line in io.lines(toc) do
        line = line:gsub("\r", "")
        if line ~= "" and not line:match("^#") then
            list[#list + 1] = line
        end
    end
    return list
end

local function loadAddon(folder, files, addonName)
    local ns = {}
    for _, f in ipairs(files) do
        local chunk, err = loadfile(folder .. "/" .. f)
        if not chunk then
            error(err)
        end
        chunk(addonName, ns)
    end
    return ns
end


local onTaxi = false
function UnitOnTaxi() return onTaxi end
function GetCVar() return nil end

Minimap.GetZoom = function() return 0 end
Minimap:SetSize(140, 140)
WorldMapFrame.GetPinFrameLevelsManager = function()
    return {
        GetValidFrameLevel = function(_, key)
            if key == "PIN_FRAME_LEVEL_MAP_EXPLORATION" then
                return 2002
            end
            return 0
        end,
    }
end
WorldMapFrame.OnMapChanged = function() end

QUESTMEISTER_DB = nil
local qm = loadAddon(REPO .. "/Questmeister", tocFiles(REPO .. "/Questmeister/Questmeister.toc"), "Questmeister")
fire("ADDON_LOADED", "Questmeister")
fire("PLAYER_LOGIN")

local G = qm.NAV.G
local PK = qm.NAV.PK
assert(type(PK.drawMode) == "function" and type(PK.topArt) == "function", "map drawing helpers loaded")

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

local function rank(strata, level)
    return (PK.RANK[strata] or 0) * 100000 + (level or 0)
end

local function shownDots()
    local n = 0
    for _, d in ipairs(PK.dots or {}) do
        if d.core and d.core:IsShown() then
            n = n + 1
        end
    end
    return n
end

WorldMapFrame:Show()
WorldMapFrame:SetSize(800, 600)
local view = CreateFrame("Frame", "MapScroll", WorldMapFrame)
view:SetSize(800, 600)
view:Show()
view:SetFrameStrata("MEDIUM")
view:SetFrameLevel(1)
WorldMapFrame.ScrollContainer = view
local canvas = WorldMapFrame:GetCanvas()
canvas:SetSize(800, 600)
canvas:Show()
canvas:SetFrameStrata("MEDIUM")
canvas:SetFrameLevel(5)

-- ---------------------------------------------------------------- 1. stale pick still draws a live guide
pos.map, pos.mx, pos.my = 1429, 0.42, 0.65
G.Start({ { map = 1429, x = 0.55, y = 0.62, title = "Goldshire" } }, { num = 1, title = "live", qid = 33 })
PK.cands = { { label = "old", stops = { { map = 1429, x = 0.20, y = 0.20, title = "old" } } } }
PK.chosen = 1
PK.target = { qid = 1, title = "old", stage = "quest" }
PK.sel = { qid = 99, title = "other" }
ok(not PK.lineFollowsSelection(), "stale pick does not follow the selection")
ok(PK.drawMode() == "live", "stale pick with a live guide draws live")
PK.artDirty = true
PK.Draw()
ok(PK.last and PK.last.why == "live", "draw records live")
ok((PK.stat and PK.stat.placed or 0) > 0, "live guide places world-map dots (" .. tostring(PK.stat and PK.stat.placed) .. ")")

-- ---------------------------------------------------------------- 2. mismatched pick with no guide draws nothing
G.Stop(true)
ok(PK.drawMode() == "unselected", "mismatched pick with no guide is unselected")
PK.Draw()
ok(PK.last and PK.last.why == "unselected", "draw records unselected")
ok(shownDots() == 0, "unselected draw leaves no dots")

-- ---------------------------------------------------------------- 3. art sits strictly below the route layer
G.Start({ { map = 1429, x = 0.55, y = 0.62, title = "Goldshire" } }, { num = 1, title = "live", qid = 33 })
local art = CreateFrame("Frame", "MapArt", view)
art:SetSize(800, 600)
art:Show()
art:SetFrameStrata("MEDIUM")
art:SetFrameLevel(5000)
local artTex = art:CreateTexture()
artTex:SetSize(800, 600)
artTex:Show()
PK.artDirty = true
PK.layer()
ok(PK.art and PK.art.level == 5000 and PK.art.strata == "MEDIUM", "measured art is the level 5000 frame (" .. tostring(PK.art and PK.art.level) .. ")")
ok(PK.frame:GetFrameLevel() > 5000, "route layer is above art level 5000 (" .. tostring(PK.frame:GetFrameLevel()) .. ")")
ok(rank(PK.frame:GetFrameStrata(), PK.frame:GetFrameLevel()) > rank("MEDIUM", 5000), "level 5000 art is strictly below the route layer")

art:SetFrameStrata("HIGH")
art:SetFrameLevel(80)
PK.artDirty = true
PK.layer()
ok(PK.art and PK.art.strata == "HIGH", "measured art moved to HIGH")
ok(PK.frame:GetFrameStrata() == "HIGH", "route layer matches the higher art strata")
ok(PK.frame:GetFrameLevel() >= 81, "route layer is above the HIGH art (" .. tostring(PK.frame:GetFrameLevel()) .. ")")
ok(rank(PK.frame:GetFrameStrata(), PK.frame:GetFrameLevel()) > rank("HIGH", 80), "HIGH art is strictly below the route layer")
PK.cands = { { label = "pin", stops = { { map = 1429, x = 0.5, y = 0.5 } } } }
PK.chosen = nil
PK.pin(1, 0.5, 0.5, PK.COLORS[1], PK.cands[1])
local pin = PK.pins[1]
ok(pin:GetFrameStrata() == PK.frame:GetFrameStrata(), "numbered pin matches the layer strata")
ok(pin:GetFrameLevel() > PK.frame:GetFrameLevel(), "numbered pin stays above the layer")
ok(pin:GetFrameLevel() <= PK.LEVEL_CAP, "numbered pin stays under the level cap")

-- ---------------------------------------------------------------- 4. every region is scanned, not only the first
local holder = CreateFrame("Frame", "ArtHolder", UIParent)
holder:SetSize(800, 600)
holder:Show()
local multi = CreateFrame("Frame", "MultiArt", holder)
multi:SetSize(800, 600)
multi:Show()
multi:SetFrameLevel(3)
local small = multi:CreateTexture()
small:SetSize(8, 8)
small:Show()
local big = multi:CreateTexture()
big:SetSize(800, 600)
big:Show()
local pts = PK.grid(holder)
ok(#pts == 9, "the sample grid is 3 by 3")
local only = CreateFrame("Frame", "OnlySmall", holder)
only:SetSize(8, 8)
only:Show()
local tiny = only:CreateTexture()
tiny:SetSize(8, 8)
tiny:Show()
ok(PK.paintsAt(only, pts) == false, "a frame whose only texture is under 64 px is not art")
ok(PK.paintsAt(multi, pts) == true, "a later texture at least 64 px counts as art")
local top = PK.topArt(holder, nil, pts)
ok(top and top.name == "MultiArt", "topArt finds the multi-tile frame (" .. tostring(top and top.name) .. ")")

-- ---------------------------------------------------------------- 5. a new canvas reparents the route layer
local canvas2 = CreateFrame("Frame", "CanvasTwo", WorldMapFrame)
canvas2:SetSize(900, 700)
canvas2:Show()
canvas2:SetFrameStrata("MEDIUM")
WorldMapFrame.GetCanvas = function() return canvas2 end
PK.artDirty = true
PK.layer()
ok(PK.frame:GetParent() == canvas2, "swapped canvas reparents QuestmeisterPickerLayer")
ok(PK.frame:GetName() == "QuestmeisterPickerLayer", "the route layer keeps its name")

-- ---------------------------------------------------------------- 6. Stormwind projects onto Elwynn
local prevWorld = C_Map.GetWorldPosFromMapPos
C_Map.GetWorldPosFromMapPos = function(m, v)
    local x, y
    if m == 1429 then
        x, y = 1000 + v.x * 2000, 500 + v.y * 1000
    elseif m == 1453 then
        x, y = 3000 + v.x * 1000, 500 + v.y * 1000
    else
        return prevWorld(m, v)
    end
    return 0, { x = x, y = y, GetXY = function(s) return s.x, s.y end }
end
PK._affine = nil
pos.map = 1429
local sx, sy = PK.toShown({ map = 1453, x = 0.5, y = 0.5 }, true)
ok(type(sx) == "number" and math.abs(sx - 1.25) < 0.001 and math.abs(sy - 0.5) < 0.001,
    "Stormwind 0.5,0.5 lands at 1.25,0.5 on Elwynn (" .. tostring(sx) .. "," .. tostring(sy) .. ")")
C_Map.GetWorldPosFromMapPos = prevWorld
PK._affine = nil

-- ---------------------------------------------------------------- 7. a throwing dot sampler stays inside Draw
WorldMapFrame.GetCanvas = function() return canvas end
canvas:SetSize(800, 600)
canvas:Show()
PK.frame:SetParent(canvas)
PK.frame:SetSize(800, 600)
G.Start({ { map = 1429, x = 0.55, y = 0.62, title = "Goldshire" } }, { num = 1, title = "live", qid = 33 })
PK.cands = nil
local realDots = PK.dotPath
PK.dotPath = function() error("dot boom") end
local drewOk, drewErr = pcall(PK.Draw)
PK.dotPath = realDots
ok(drewOk, "Draw does not escape a dot error (" .. tostring(drewErr) .. ")")
ok(PK.verdict() == "ERROR", "a dot error verdict is ERROR (" .. tostring(PK.verdict()) .. ")")
ok(type(PK.last.err) == "string" and PK.last.err:find("dot boom", 1, true) ~= nil, "the error text is kept")

-- ---------------------------------------------------------------- 8. every verdict is reachable
local function resetDraw()
    onTaxi = false
    PK.last = { n = 1, why = "live", err = nil }
    PK.sizeZero = nil
    PK.art = nil
    PK.cands = nil
    PK.chosen = nil
    PK.sel = nil
    PK.target = nil
    if G.st then
        G.st.how = "roads"
        G.st.path = { { map = 1429, x = 0.55, y = 0.62 } }
        G.st.stops = { { map = 1429, x = 0.55, y = 0.62, title = "Goldshire", verb = "quest" } }
        G.st.idx = 1
    end
    PK.stat = { pts = 2, pieces = 1, placed = 1 }
    PK.frame:SetParent(PK.canvas())
    PK.frame:SetSize(800, 600)
    WorldMapFrame:Show()
    for _, d in ipairs(PK.dots or {}) do
        if d.core then
            d.core:SetSize(6, 6)
            d.core:Hide()
        end
    end
end

resetDraw()
PK.last = { n = 1, why = "ERROR", err = "kept" }
ok(PK.verdict() == "ERROR", "ERROR")

resetDraw()
WorldMapFrame:Hide()
ok(PK.verdict() == "MAP_CLOSED", "MAP_CLOSED")
WorldMapFrame:Show()

resetDraw()
G.Stop(true)
PK.cands = nil
PK.last = nil
ok(PK.verdict() == "NO_ROUTE", "NO_ROUTE")

G.Start({ { map = 1429, x = 0.55, y = 0.62, title = "Goldshire" } }, { num = 1, title = "live", qid = 33 })
resetDraw()
PK.cands = { { label = "old", stops = { { map = 1429, x = 0.2, y = 0.2 } } } }
PK.chosen = 1
PK.target = { qid = 1, title = "old" }
PK.sel = { qid = 99, title = "other" }
local held = G.st
G.st = nil
ok(PK.verdict() == "GATED", "GATED")
G.st = held

resetDraw()
PK.frame:SetSize(0, 0)
PK.sizeZero = true
PK.last.why = "zero size"
ok(PK.verdict() == "ZERO_SIZE", "ZERO_SIZE")
PK.frame:SetSize(800, 600)
PK.sizeZero = nil

resetDraw()
PK.frame:SetParent(UIParent)
ok(PK.verdict() == "WRONG_CANVAS", "WRONG_CANVAS")
PK.frame:SetParent(PK.canvas())

resetDraw()
onTaxi = true
ok(PK.verdict() == "FLIGHT", "FLIGHT")
onTaxi = false

resetDraw()
G.st.path = { { map = 9999, x = 0.5, y = 0.5 } }
G.st.how = "roads"
G.st.stops[1].verb = "quest"
PK.stat = { pts = 0, pieces = 0, placed = 0 }
ok(PK.verdict() == "NO_PROJECTION", "NO_PROJECTION")

resetDraw()
G.st.path = { { map = 1429, x = 5, y = 5 } }
PK.stat = { pts = 2, pieces = 0, placed = 0 }
ok(PK.verdict() == "CLIPPED", "CLIPPED")

resetDraw()
PK.stat = { pts = 2, pieces = 1, placed = 2 }
ok(PK.verdict() == "HIDDEN", "HIDDEN")

resetDraw()
local dot = PK.dots[1]
ok(dot ~= nil, "a dot exists to move off the view")
if dot then
    dot.core:Show()
    dot.core:SetSize(6, 6)
    dot.core.GetRect = function() return 5000, 5000, 10, 10 end
end
PK.stat = { pts = 2, pieces = 1, placed = 1 }
ok(PK.verdict() == "OFF_VIEW", "OFF_VIEW")
if dot then
    dot.core.GetRect = nil
    dot.core:Hide()
end

resetDraw()
PK.art = { strata = "TOOLTIP", level = 20, order = rank("TOOLTIP", 20) }
if dot then
    dot.core:Show()
    dot.core:SetSize(6, 6)
    dot.core.GetRect = function() return 10, 10, 6, 6 end
end
PK.stat = { pts = 2, pieces = 1, placed = 1 }
ok(PK.verdict() == "COVERED", "COVERED")

resetDraw()
if dot then
    dot.core:Show()
    dot.core:SetSize(1, 1)
    dot.core.GetRect = function() return 10, 10, 1, 1 end
end
PK.art = nil
PK.stat = { pts = 2, pieces = 1, placed = 1 }
ok(PK.verdict() == "TOO_SMALL", "TOO_SMALL")

resetDraw()
if dot then
    dot.core:Show()
    dot.core:SetSize(6, 6)
    dot.core.GetRect = function() return 10, 10, 6, 6 end
end
PK.art = nil
PK.stat = { pts = 2, pieces = 1, placed = 1 }
ok(PK.verdict() == "VISIBLE", "VISIBLE")

PK.mapDebug()
ok(type(QUESTMEISTER_DB.mapReport) == "string" and QUESTMEISTER_DB.mapReport:find("verdict VISIBLE", 1, true) ~= nil, "mapdebug saves the report")
local saw = false
for _, m in ipairs(chatLog) do
    if tostring(m):find("mapdebug VISIBLE", 1, true) then
        saw = true
    end
end
ok(saw, "mapdebug prints the verdict")
local slash = io.open(REPO .. "/Questmeister/Slash.lua", "rb"):read("*a")
ok(slash:find('msg == "mapdebug"', 1, true) ~= nil and slash:find("NAV.PK.mapDebug", 1, true) ~= nil, "slash wires /questmeister mapdebug")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
