-- Display-only pickup notes for Bodyguard for Hire (5821).
-- Usage: lua5.1 tools/test_quest_notes.lua <repo>
dofile((arg[1] or ".") .. "/tools/qm_harness.lua")
local out = io.stdout
local passed, failed = 0, 0
local function check(cond, name, detail)
    if cond then
        passed = passed + 1
        out:write("PASS ", name, "\n")
    else
        failed = failed + 1
        out:write("FAIL ", name, detail and ("\n  " .. tostring(detail)) or "", "\n")
    end
end

local SHORT = "Cork Gizelton travels with his caravan. He offers this quest only while stopped here, so wait for him if the road is empty."
local DETAIL = "Before coming here, the caravan rests about 10 minutes near Kormek's Hut (60.4, 38.2), but the quest isn't offered there."

local basePatch = patch
function patch(o)
    basePatch(o)
    for _, m in ipairs({ "SetStatusBarTexture", "SetStatusBarColor", "SetOrientation", "StartMoving", "StopMovingOrSizing",
        "Enable", "Disable", "SetEnabled", "SetClipsChildren", "LockHighlight", "UnlockHighlight", "SetSpacing",
        "SetVerticalScroll", "SetFont", "SetMaxLines", "SetMinMaxValues", "SetValue" }) do
        if o[m] == nil then o[m] = dummy end
    end
    return o
end

GetRealmName = function() return "" end
UnitLevel = function() return 35 end
REGION[1443] = { 1, -2545.83, -262.50, 452.08, 4233.33 }
pos.map = 1443; pos.mx = 0.64; pos.my = 0.36; pos.inst = 1
zoneName = "Desolace"

local mode = "pick"
C_QuestLog.GetNumQuestLogEntries = function() return mode == "pick" and 0 or 2 end
C_QuestLog.GetInfo = function(i)
    if mode == "pick" then return nil end
    if i == 1 then return { isHeader = true, title = "Desolace" } end
    if i == 2 then
        return { questID = 5821, title = "Bodyguard for Hire", level = 35, isHeader = false, isComplete = mode == "turn" }
    end
end
C_QuestLog.GetQuestObjectives = function()
    return { { text = "Escort the Gizelton Caravan past the Kolkar Centaur village.", type = "event",
        finished = mode == "turn", numFulfilled = mode == "turn" and 1 or 0, numRequired = 1 } }
end
C_QuestLog.IsComplete = function() return mode == "turn" end

local routes = {}
local function surf()
    return { SetAvailable = function() end, IsShown = function() return true end, Update = function() return true end,
        Set = function() return true end, Changed = function() end }
end
TwinmapAPI = { v1 = { version = 3, Has = function() return true end, IsConnected = function() return true end, On = function() end,
    Register = function() return {
        Panel = surf, Guide = surf, Marks = surf, Feed = surf,
        Route = function(_, def) if def then routes[#routes + 1] = def end return true end,
        ClearRoute = function() end, RouteNext = function() return true end, AdvanceRoute = function() return true end,
    } end } }

local function start(newMode, qid)
    mode = newMode
    qid = qid or 5821
    routes = {}
    local title = qid == 5821 and "Bodyguard for Hire" or "Gizelton Caravan"
    login({ twinmapByChar = { ["Knore-"] = {
        guidePicks = { [qid] = { title = title, qid = qid } },
        guideOrder = { qid }, lane = "pick", scope = "zone", nearby = false, guideMe = true,
    } } })
    advance(3, 8)
end

local function has(s, sub)
    return tostring(s or ""):find(sub, 1, true) ~= nil
end
local function flatten(v, seen)
    if type(v) ~= "table" then return type(v) == "string" and v or "" end
    seen = seen or {}
    if seen[v] then return "" end
    seen[v] = true
    local t = {}
    for _, x in pairs(v) do
        if type(x) == "table" or type(x) == "string" then t[#t + 1] = flatten(x, seen) end
    end
    return table.concat(t, "\n")
end
local function plain(s)
    return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
local function pickup()
    return { questID = 5821, title = "Bodyguard for Hire", level = 35, available = true, xp = 2750, minutes = 20,
        rank = 1, reason = "", zone = "Desolace", giver = { map = 1443, x = 66.5, y = 37.5 } }
end
local function logRow(done)
    return { questID = 5821, title = "Bodyguard for Hire", level = 35, isComplete = done,
        objectives = { { text = "Escort the Gizelton Caravan past the Kolkar Centaur village.", type = "event", finished = done } } }
end
local function groups(rec, rows)
    return { { key = "1443", zone = "Desolace", current = true, recs = rec and { rec } or {}, rows = rows or {}, logCount = rows and #rows or 0 } }
end
local function laneRow(lane)
    for _, r in ipairs(qm.NAV.TL.pools[lane] or {}) do
        local row = r.questRow
        if r:IsShown() and type(row) == "table" and (row.questID == 5821 or (type(row.row) == "table" and row.row.questID == 5821)) then
            return r
        end
    end
end
local function rowByQuest(panel, qid, key)
    for _, b in ipairs(panel or {}) do
        if b.type == "list" and (key == nil or b.key == key) then
            for _, r in ipairs(b.rows or {}) do
                if type(r.what) == "table" and r.what.quest == qid then return r end
            end
        end
    end
end
local function hover(frame)
    local lines = {}
    GameTooltip:SetText("")
    local add = GameTooltip.AddLine
    GameTooltip.AddLine = function(_, text, _, _, _, wrap) lines[#lines + 1] = { text = text, wrap = wrap } end
    frame:GetScript("OnEnter")(frame)
    GameTooltip.AddLine = add
    return table.concat({ tostring(GameTooltip:GetText()), flatten(lines) }, "\n"), lines
end
local function noteCount(panel)
    local n = 0
    for _, b in ipairs(panel or {}) do
        if b.type == "text" and has(b.text, SHORT) then n = n + 1 end
    end
    return n
end

start("pick")
local N = qm.QuestNotes
local B, LS, T = qm.TwinmapBridge, qm.LS, qm.NAV.TL
local f = qm.Data.Own.Facts(5821)
check(math.abs(f.giver.x - 0.665) < 1e-9 and math.abs(f.giver.y - 0.375) < 1e-9 and f.giver.uiMapId == 1443,
    "stored pickup stays at 66.5, 37.5 in Desolace")
check(N.list[5821].text == SHORT and N.list[5821].detail == DETAIL, "the notes table holds both texts")
check(#SHORT <= 200 and #DETAIL <= 200 and not (SHORT .. DETAIL):find("[^%w%s%p]"), "Twinmap texts fit its limits and use plain characters")

local e = LS.makeEntry(pickup(), "pick", true, qm.NAV.playerPos())
LS.paint({ e })
check(has(LS.hero.line1:GetText(), "Pick up"), "compass keeps the pickup title", LS.hero.line1:GetText())
check(plain(LS.hero.line2:GetText()) == "121 yd  Wait for the caravan", "compass shows a short note beside the distance", plain(LS.hero.line2:GetText()))
local tip, lines = hover(LS.hero)
check(has(tip, SHORT) and has(tip, DETAIL) and lines[1] and lines[1].wrap == true, "compass tooltip wraps the full note")

-- Narrow measurement: use whole shorter variants, never a cut-off sentence.
local fs = LS.hero.line2
local oldWidth = fs.GetStringWidth
for _, limit in ipairs({ { 6, "121 yd  Wait for the caravan" }, { 7, "121 yd  Wait for caravan" },
    { 9, "121 yd  Caravan stop" }, { 12, "121 yd" } }) do
    fs.GetStringWidth = function(self) return #plain(self:GetText()) * limit[1] end
    LS.paintHeroLine2(qm.NAV.playerPos())
    local got = plain(fs:GetText())
    check(got == limit[2] and not has(got, "..."), "compass chooses a whole variant at width factor " .. limit[1], got)
end
fs.GetStringWidth = function() return 0 end
LS.paintHeroLine2(qm.NAV.playerPos())
fs.GetStringWidth = oldWidth

local second = { questID = 5943, title = "Gizelton Caravan", level = 38, available = true, xp = 2750 }
LS.paint({ LS.makeEntry(second, "pick", true, qm.NAV.playerPos()), e })
tip = hover(LS.hero)
check(not has(tip, "Cork Gizelton") and not has(LS.hero.line2:GetText(), "caravan"), "another quest's compass has no note")
tip = hover(LS.rows[1])
check(has(tip, SHORT), "a compact compass row has the full note in its tooltip")

T.ensure()
T.tab = "zones"
local rec = pickup()
T.paintPick(groups(rec), nil, {}, true)
local r = laneRow("pick")
check(r and plain(r.info:GetText()) == "2750 XP · 138/min · Wait for caravan", "Pick Up row keeps XP and rate beside the short note", r and r.info:GetText())
check(r and has(r.tlTip, SHORT) and has(r.tlTip, DETAIL), "Pick Up row tooltip has the full note", r and r.tlTip)
T.paintPick(groups(second), nil, {}, true)
local leaked = false
for _, row in ipairs(T.pools.pick or {}) do
    if row:IsShown() and (has(row.tlTip, "Cork Gizelton") or has(row.info:GetText(), "caravan")) then leaked = true end
end
check(not leaked, "reused Pick Up rows do not keep the note")

qm.prepareQuestLogGroups = function() return groups(rec) end
B.global = false
B.lane = "pick"
local panel = B.buildPanel()
local fullPanel = flatten(panel)
check(has(fullPanel, "Bodyguard for Hire: " .. SHORT .. " " .. DETAIL), "Twinmap panel shows the full note in a wrapping text block")
check(noteCount(panel) == 1, "Twinmap panel shows the full note once")
local nextRow = rowByQuest(panel, 5821, "next-step")
check(nextRow and has(nextRow.note, "Pick up"), "Twinmap Next step keeps its existing note", nextRow and nextRow.note)
local pickRow
for _, b in ipairs(panel) do
    if b.type == "list" and b.key ~= "next-step" then
        for _, x in ipairs(b.rows or {}) do
            if type(x.what) == "table" and x.what.quest == 5821 then pickRow = x end
        end
    end
end
check(pickRow and pickRow.note == "Active stop · #1 · ~20 min · 107 XP/min", "Twinmap Pick Up row keeps its stop, rank, time and rate", pickRow and pickRow.note)
check(#panel <= 30, "Twinmap panel stays within its block limit")

local g = B.buildGuide()
local step = g and g.steps[1]
check(step and step.title == "Bodyguard for Hire", "Twinmap guide keeps the step title")
check(step and step.lines[2] and step.lines[2].kind == "note" and step.lines[2].text == SHORT, "Twinmap guide adds the pickup note")
check(step and step.lines[3] and step.lines[3].text == DETAIL, "Twinmap guide adds the earlier caravan stop")
check(math.abs(step.place.x - 0.665) < 1e-9 and math.abs(step.place.y - 0.375) < 1e-9, "Twinmap guide keeps the pickup location")

local route = routes[#routes]
check(route and route.stops[1].title == "Bodyguard for Hire", "route stop name is unchanged", route and route.stops[1].title)
check(not has(flatten(routes), "Cork Gizelton"), "notes are not added to route data")

-- The pickup is listed while another quest is next.
qm.GuideMe.clear()
qm.GuideMe.toggle(5943, "Gizelton Caravan")
qm.GuideMe.start()
advance(3, 8)
qm.prepareQuestLogGroups = function() return groups(rec) end
B.global = false
B.lane = "pick"
panel = B.buildPanel()
check(noteCount(panel) == 1, "Twinmap shows the full note when the pickup is only in its list")
g = B.buildGuide()
check(not has(flatten(g), "Cork Gizelton"), "another quest's guide has no note")

start("escort")
B, LS, T = qm.TwinmapBridge, qm.LS, qm.NAV.TL
local active = logRow(false)
e = LS.makeEntry(active, "quest", false, qm.NAV.playerPos())
LS.paint({ e })
check(e.dest and math.abs(e.dest.x - 0.665) < 1e-9, "escort start points at the pickup spot")
check(has(LS.hero.line2:GetText(), "Wait for the caravan"), "compass shows the note at the escort start", LS.hero.line2:GetText())
T.ensure()
T.paintQuest(groups(nil, { active }))
r = laneRow("quest")
check(r and has(r.tlTip, SHORT), "Questing row tooltip shows the escort-start note", r and r.tlTip)
qm.prepareQuestLogGroups = function() return groups(nil, { active }) end
B.lane = "quest"
do
    local questPanel = B.panelQuestList(groups(nil, { active }))
    local found
    for _, sec in ipairs(questPanel) do
        for _, x in ipairs(sec.rows or {}) do
            if type(x.what) == "table" and x.what.quest == 5821 then found = x end
        end
    end
    check(found and found.note == "Escort the Gizelt... · no location", "Twinmap Questing row keeps the escort objective", found and found.note)
end

local function questingNote(row)
    for _, sec in ipairs(B.panelQuestList(groups(nil, { row }))) do
        for _, x in ipairs(sec.rows or {}) do
            if type(x.what) == "table" and x.what.quest == 5821 then return x end
        end
    end
end

do
    local withXP = logRow(false)
    withXP.xp = 2750
    for _, row in ipairs({ active, withXP }) do
        local noted = questingNote(row)
        local saved = qm.QuestNotes.list[5821]
        qm.QuestNotes.list[5821] = nil
        local ok, before = pcall(questingNote, row)
        qm.QuestNotes.list[5821] = saved
        assert(ok, before)
        check(noted and before and noted.note == before.note and noted.value == before.value,
            "Twinmap Questing row matches the row without a quest note", noted and noted.note)
    end
    local rated = questingNote(withXP)
    check(rated and has(rated.note, "XP/min"), "Twinmap Questing row keeps the XP rate", rated and rated.note)

    B.act("lane-quest", true)
    local questPanel = B.buildPanel()
    check(B.lane == "quest", "Twinmap panel is showing the Questing lane")
    local full = "Bodyguard for Hire: " .. SHORT .. " " .. DETAIL
    local shown = false
    for _, b in ipairs(questPanel) do
        if b.type == "text" and b.text == full then shown = true end
    end
    check(shown and noteCount(questPanel) == 1, "Twinmap Questing panel shows the full note once for the accepted quest")
    local guide = B.buildGuide()
    local gs = guide and guide.steps[1]
    check(gs and gs.lines[2] and gs.lines[2].text == SHORT and gs.lines[3] and gs.lines[3].text == DETAIL,
        "Twinmap guide shows the full note for the accepted quest")
end

-- Accepted quest is listed while another quest is the next step.
do
    local original = B.nextStep
    B.nextStep = function() return { qid = 5943, action = "Pick up", title = "Gizelton Caravan" } end
    local ok, questPanel = pcall(B.buildPanel)
    B.nextStep = original
    check(ok and noteCount(questPanel) == 1, "Twinmap Questing panel shows the full note when the accepted quest is only in its list",
        not ok and questPanel or nil)
    B.act("lane-pick", true)
end

B.lane = "pick"
panel = B.buildPanel()
check(noteCount(panel) == 1, "Twinmap panel shows the escort-start note")
check(has(flatten(B.buildGuide()), SHORT), "Twinmap guide shows the escort-start note")

check(qm.QuestNotes.Get(5821, "quest", { map = 1443, x = 0.677, y = 0.463 }, active) == nil, "an escort elsewhere has no note")
check(qm.QuestNotes.Get(5821, "turn", { map = 1443, x = 0.665, y = 0.375 }) == nil, "a turn-in never has a pickup note")
check(qm.QuestNotes.Get(5821, "fly", { map = 1443, x = 0.665, y = 0.375 }) == nil, "a flight stop has no note")
check(B.stopQuestNote({ quest = 5821, verb = "pickup", map = 1443, x = 0.665, y = 0.375 }, "pickup") ~= nil, "a native pickup stop has the note")
check(B.stopQuestNote({ map = 1443, x = 0.608, y = 0.619, verb = "turnin" }, "turnin", { qid = 5821 }) == nil, "a native turn-in stop has no note")

start("turn")
B, LS, T = qm.TwinmapBridge, qm.LS, qm.NAV.TL
local done = qm.NAV.byID and qm.NAV.byID[5821] or logRow(true)
e = LS.makeEntry(done, "turn", false, qm.NAV.playerPos())
LS.paint({ e })
check(e.dest and math.abs(e.dest.x - 0.608) < 1e-9 and math.abs(e.dest.y - 0.619) < 1e-9, "turn-in stays at Smeed, 60.8, 61.9")
tip = hover(LS.hero)
check(not has(LS.hero.line2:GetText(), "caravan") and not has(tip, "Cork Gizelton"), "compass turn-in has no pickup note")
T.ensure()
T.paintQuest(groups(nil, { done }))
r = laneRow("quest")
check(not r or not has(r.tlTip, "Cork Gizelton"), "Questing list has no pickup note for the finished escort")
T.paintTurn({ done })
for _, row in ipairs(T.pools.turn or {}) do
    if row:IsShown() then
        check(not has(row.tlTip, "Cork Gizelton") and not has(row.info:GetText(), "caravan"), "turn-in list row has no pickup note")
    end
end
qm.prepareQuestLogGroups = function() return groups(nil, { done }) end
for _, lane in ipairs({ "pick", "quest", "turn" }) do
    B.lane = lane
    check(not has(flatten(B.buildPanel()), "Cork Gizelton") and not has(flatten(B.buildPanel()), "Wait for the caravan"),
        "Twinmap " .. lane .. " panel has no pickup note at turn-in")
end
g = B.buildGuide()
check(g and g.steps[1].lines[1].kind == "turnin" and not has(flatten(g), "Cork Gizelton"), "Twinmap guide turn-in has no pickup note")
route = routes[#routes]
check(route and route.stops[1].title == "Bodyguard for Hire" and math.abs(route.stops[1].x - 0.608) < 1e-9, "turn-in route is unchanged")

out:write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
