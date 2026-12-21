-- Selection arrow: the selected quest (the planned next step) carries a red arrow in
-- place of its row icon on the tracker and in Three Lanes; it moves with the selection.
-- Usage: lua5.1 tools/test_selection_arrow.lua <repo>

local REPO = arg[1] or "."
local now = 1000
local frames = {}
local timers = {}
local tickers = {}
local chatLog = {}
local frames = {}
local timers = {}
local tickers = {}
local chatLog = {}
local buildStr = "71542"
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
        _text = "", _checked = false, _name = nil,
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
        "Cancel", "SetFrameStrata", "EnableKeyboard", "SetOwner", "AddLine", "SetToplevel",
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
    o.GetFrameLevel = function() return 5 end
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
    o.GetParent = function() return UIParent end
    o.GetTexture = function() return nil end
    o.GetMapID = function() return 1429 end
    -- Recorded here so the test can read back the mark's texture, tint and the icons' alpha.
    o.SetTexture = function(self, t) self._tex = t end
    o.SetVertexColor = function(self, r, g, b, a) self._rgba = { r, g, b, a } end
    o.GetVertexColor = function(self) local c = self._rgba or { 1, 1, 1, 1 } return c[1], c[2], c[3], c[4] end
    o.SetAlpha = function(self, a) self._alpha = a end
    o.GetAlpha = function(self) return self._alpha or 1 end
    o.CreateFontString = function() return newObj("FontString") end
    o.CreateTexture = function() return newObj("Texture") end
    o.CreateLine = function() return newObj("Line") end
    o.GetCanvas = function(self)
        self._canvas = self._canvas or newObj("Frame")
        return self._canvas
    end
    o.Cancel = function() end
    for _, m in ipairs({ "SetToplevel", "SetScrollChild", "EnableMouseWheel", "SetJustifyV", "SetWordWrap",
        "StartMoving", "StopMovingOrSizing", "SetMaxLines", "SetVerticalScroll", "SetFont",
        "LockHighlight", "UnlockHighlight", "Enable", "Disable", "SetEnabled", "SetStatusBarTexture",
        "SetStatusBarColor", "SetOrientation", "SetSpacing", "SetClipsChildren", "SetMinMaxValues", "SetValue" }) do
        if o[m] == nil then
            o[m] = dummy
        end
    end
    return o
end

function CreateFrame(objType, name, parent)
    local f = newObj(objType)
    f._name = name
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
function print(...) end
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

-- Track parents and fire OnShow / OnHide scripts, as the client does.
local baseCreate = CreateFrame
function CreateFrame(objType, name, parent, ...)
    local f = baseCreate(objType, name, parent, ...)
    f._parent = parent or UIParent
    f.SetParent = function(self, p) self._parent = p end
    f.GetParent = function(self) return self._parent end
    f._strata = nil
    f.SetFrameStrata = function(self, s) self._strata = s end
    f.GetFrameStrata = function(self) return self._strata end
    local show, hide = f.Show, f.Hide
    local function run(self, what)
        local fn = self._scripts[what]
        if fn then fn(self) end
        local hk = self._scripts["hook" .. what]
        if hk then hk(self) end
    end
    f.Show = function(self)
        local was = self._shown
        show(self)
        if not was then run(self, "OnShow") end
    end
    f.Hide = function(self)
        local was = self._shown
        hide(self)
        if was then run(self, "OnHide") end
    end
    f.IsVisible = function(self)
        local p = self
        while p and p ~= UIParent do
            if not p._shown then return false end
            p = p._parent
        end
        return self._shown and true or false
    end
    return f
end

QUESTMEISTER_DB = nil
local qm = loadAddon(REPO .. "/Questmeister", tocFiles(REPO .. "/Questmeister/Questmeister.toc"), "Questmeister")
fire("ADDON_LOADED", "Questmeister")
fire("PLAYER_LOGIN")

local failed, passed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end

print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end chatLog[#chatLog + 1] = table.concat(t, " ") end

local NAV = qm.NAV
local PK = NAV.PK

_G.OutsideRouterAPI = _G.OutsideRouterAPI or {}
C_QuestLog.GetNumQuestLogEntries = function() return 4 end
C_QuestLog.GetInfo = function(i)
    if i == 1 then return { isHeader = true, title = "Elwynn Forest" } end
    if i == 2 then return { questID = 33, title = "Wolves Across the Border", level = 2, isHeader = false } end
    if i == 3 then return { questID = 35, title = "Other Quest", level = 3, isHeader = false } end
    return { questID = 2040, title = "Underground Assault", level = 20, isHeader = false }
end
C_QuestLog.GetQuestObjectives = function(qid)
    if qid == 2040 then
        return { { text = "Gnoam Sprecklesprocket: 0/1", type = "item", finished = false, numFulfilled = 0, numRequired = 1 } }
    end
    return { { text = "Diseased Timber Wolf slain: 3/8", type = "monster", finished = false, numFulfilled = 3, numRequired = 8 } }
end
C_QuestLog.IsComplete = function() return false end
PK.targets = function(row)
    local q = row.questID
    if q == 33 then
        return { qid = 33, title = row.title, stage = "questing", noun = "cluster", points = { { map = 1429, x = 0.43, y = 0.66 } } }
    elseif q == 35 then
        return { qid = 35, title = row.title, stage = "questing", noun = "cluster", points = { { map = 1429, x = 0.45, y = 0.67 } } }
    end
    return { qid = q, title = row.title, stage = "questing", noun = "cluster", points = { { map = 1429, x = 0.47, y = 0.69 } } }
end

local LS, T = NAV.LS, NAV.TL
local function row(q) return qm.liveQuestRow(q) end

-- Tracker rows and hero for the three quests; Three Lanes rows for them too.
LS.rebuild(false)
T.ensure()
local lanes = {}
for i, q in ipairs({ 33, 35, 2040 }) do
    local r = T.row("quest", i)
    r.questRow = row(q)
    r.lvl:Show()
    lanes[q] = r
end

local function shownMark(r) return r and r.selMark and r.selMark:IsShown() and true or false end
local function trackerMarks()
    local on, which = 0, {}
    local all = { LS.hero }
    for _, r in ipairs(LS.rows or {}) do all[#all + 1] = r end
    for _, r in ipairs(all) do
        if r and r.entry and shownMark(r) then
            on = on + 1
            which[#which + 1] = tostring(r.entry.qid)
        end
    end
    return on, table.concat(which, ",")
end
local function lanesMarks()
    local on, which = 0, {}
    for q, r in pairs(lanes) do
        if shownMark(r) then on = on + 1 which[#which + 1] = tostring(q) end
    end
    return on, table.concat(which, ",")
end
local function heroOrRowFor(q)
    if LS.hero and LS.hero.entry and LS.hero.entry.qid == q then return LS.hero, true end
    for _, r in ipairs(LS.rows or {}) do if r.entry and r.entry.qid == q then return r, false end end
end

-- Nothing selected: no arrow anywhere.
T.markSelected(nil)
LS.applySelMarks()
local n1 = trackerMarks()
local n2 = lanesMarks()
ok(PK.selectedQid() == nil and n1 == 0 and n2 == 0, "no selection: no arrow on the tracker or in Three Lanes")

-- Select quest 33 (a route starts).
NAV.TL.Select(33, row(33), "quest")
local c1, w1 = trackerMarks()
local c2, w2 = lanesMarks()
ok(PK.selectedQid() == 33, "quest 33 is the selection")
ok(c1 == 1 and w1 == "33", "the tracker shows the arrow on quest 33 only (" .. w1 .. ")")
ok(c2 == 1 and w2 == "33", "Three Lanes shows the arrow on quest 33 only (" .. w2 .. ")")
local tr, isHero = heroOrRowFor(33)
ok(tr and tr.selMark._tex == LS.SEL_ARROW, "the tracker arrow uses the Lodestar Dart texture")
ok(LS.SEL_ARROW == "Interface\\AddOns\\Questmeister\\media\\SelectArrow" and NAV.TL.SEL_ARROW == LS.SEL_ARROW, "all three uses share the media\\\\SelectArrow path")
local mr, mg, mb = tr.selMark:GetVertexColor()
ok(mr == 1 and mg == 1 and mb == 1, "the tracker arrow is drawn untinted")
local icon = isHero and tr.disc or tr.ring
ok(icon._alpha ~= 0 and tr.arrow._alpha == 0, "the dart sits on the ring or disc, which stays; the arrow under it is hidden")
local lw, lh = tr.selMark:GetSize()
ok(lw == (isHero and 26 or 14) and lw == lh, "the dart is 26 px on the hero disc and 14 px on a step row (" .. tostring(lw) .. ", hero=" .. tostring(isHero) .. ")")
local hh = LS.hero
local pr, pg, pb = hh.pill:GetVertexColor()
local dr, dg, db = hh.disc:GetVertexColor()
local heroSel = hh.entry and hh.entry.qid == 33
if heroSel then
    ok(hh.pill._alpha ~= 0 and hh.disc._alpha ~= 0, "hero: the disc stays visible under the dart")
    ok(math.abs(pr - 0.529) < 0.001 and math.abs(pg - 0.8) < 0.001 and pb == 1, "hero: the rim is #87CCFF like the row rings")
    ok(math.abs(dr - 0x0B / 255) < 1e-6 and math.abs(dg - 0x17 / 255) < 1e-6 and math.abs(db - 0x30 / 255) < 1e-6, "hero: the well is dark navy #0B1730")
else
    ok(true, "hero is not quest 33 in this run")
end
local rowSel
for _, r in ipairs(LS.rows or {}) do if r.entry and r.entry.qid == 33 and shownMark(r) then rowSel = r end end
if rowSel then
    local rw, rh = rowSel.selMark:GetSize()
    ok(rw == 14 and rh == 14 and rowSel.ring._alpha ~= 0, "step row: 14 px dart, ring stays")
end
local L33 = lanes[33]
ok(L33.lvl._alpha == 0 and L33.lvl:IsShown(), "Three Lanes: the arrow takes the level box's place; the box keeps its layout")
local sw, sh = L33.selMark:GetSize()
ok(sh == L33.lvl:GetHeight() and sw == sh, "Three Lanes arrow is the level box's height")

-- A click on a quest with no route leaves the arrow where it is (2040 has a spot here, so
-- use the no-location stub for this one click).
local realTargets = PK.targets
PK.targets = function(r) if r.questID == 2040 then return { qid = 2040, title = r.title, stage = "questing", noun = "cluster", points = {} } end return realTargets(r) end
NAV.TL.Select(2040, row(2040), "quest")
local _, w3 = trackerMarks()
local _, w4 = lanesMarks()
ok(w3 == "33" and w4 == "33", "a click with no location leaves the arrow on the selection (" .. w3 .. " / " .. w4 .. ")")
PK.targets = realTargets

-- The selection moves to quest 35: the arrow moves with it.
NAV.TL.Select(35, row(35), "quest")
LS.rebuild(true)
local c5, w5 = trackerMarks()
local c6, w6 = lanesMarks()
ok(PK.selectedQid() == 35 and c5 == 1 and w5 == "35", "the tracker arrow follows the selection to quest 35 (" .. w5 .. ")")
ok(c6 == 1 and w6 == "35", "the Three Lanes arrow follows the selection to quest 35 (" .. w6 .. ")")
local t35, hero35 = heroOrRowFor(35)
if t35 then
    local w35, h35 = t35.selMark:GetSize()
    ok(w35 == (hero35 and 26 or 14) and w35 == h35, "quest 35's dart has the size for its place (" .. tostring(w35) .. ", hero=" .. tostring(hero35) .. ")")
    if not hero35 then
        ok(t35.ring._alpha ~= 0 and t35.disc._alpha ~= 0, "step row: the ring stays around the 14 px dart")
    end
end
do
    local h = LS.hero
    if h and h.entry and h.entry.qid ~= PK.selectedQid() and h.pill then
        local qr, qg, qb = h.pill:GetVertexColor()
        ok(not (math.abs(qr - 0.529) < 0.001 and math.abs(qg - 0.8) < 0.001), "hero without the dart: the steel medallion is back")
    end
end
ok(lanes[33].lvl._alpha == 1 and not shownMark(lanes[33]), "quest 33's level box is back")
local old = heroOrRowFor(33)
ok(old and not shownMark(old) and (old.ring or old.disc)._alpha ~= 0, "quest 33's tracker icon is back")

-- Route ends: no selection, no arrow.
PK.Clear()
local c7 = trackerMarks()
local c8 = lanesMarks()
ok(PK.selectedQid() == nil and c7 == 0 and c8 == 0, "no selection: the arrow is gone everywhere")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
