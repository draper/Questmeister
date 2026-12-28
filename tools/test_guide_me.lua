-- Guide me: selection, proximity order, advance, character change, and reload.
-- Usage: lua5.1 tools/test_guide_me.lua <repo>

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

local keys = { shift = false, ctrl = false, alt = false }
function IsShiftKeyDown() return keys.shift end
function IsControlKeyDown() return keys.ctrl end
function IsAltKeyDown() return keys.alt end

local who, realm = "Aldric", "Forever"
function UnitName() return who end
function GetRealmName() return realm end

local completed = {}
C_QuestLog = {
    IsQuestFlaggedCompleted = function(qid)
        return completed[qid] and true or false
    end,
}

QUESTMEISTER_DB = { twinmapByChar = {} }

local here = { map = 1429, x = 0.50, y = 0.50 }
local logRows = {
    [7] = { questID = 7, title = "Kobold Camp Cleanup", zone = "Elwynn Forest" },
    [18] = { questID = 18, title = "Brotherhood of Thieves", zone = "Elwynn Forest", isComplete = true },
    [33] = { questID = 33, title = "Wolves Across the Border", zone = "Elwynn Forest" },
}

local stops = {
    [7] = { map = 1429, x = 0.90, y = 0.90, title = "Kobold Camp Cleanup" },
    [18] = { map = 1429, x = 0.51, y = 0.51, title = "Brotherhood of Thieves" },
    [33] = { map = 1429, x = 0.70, y = 0.70, title = "Wolves Across the Border" },
}

local recalcN, routeN = 0, 0
local NAV = {
    sel = {},
    seq = 0,
    trip = { stops = {} },
    byID = logRows,
    playerPos = function() return here end,
    objectiveStop = function(row)
        local s = stops[row.questID]
        return s and { map = s.map, x = s.x, y = s.y, title = s.title } or nil
    end,
    turnInStop = function(qid, title)
        local s = stops[qid]
        return s and { map = s.map, x = s.x, y = s.y, title = title or s.title } or nil
    end,
    pickupStop = function(qid, title)
        local s = stops[qid]
        return s and { map = s.map, x = s.x, y = s.y, title = title or s.title } or nil
    end,
    G = { Stop = function() end },
}

NAV.minutes = function(a, b)
    local dx, dy = (a.x or 0) - (b.x or 0), (a.y or 0) - (b.y or 0)
    return math.sqrt(dx * dx + dy * dy)
end

NAV.order = function(list)
    if #list <= 1 then
        return list
    end
    table.sort(list, function(a, b) return (a.seq or 0) > (b.seq or 0) end)
    local path, left = { list[1] }, {}
    for i = 2, #list do left[i] = list[i] end
    while true do
        local last, pick, pickI, pickD = path[#path], nil, nil, nil
        for i, stop in pairs(left) do
            local d = NAV.minutes(last, stop)
            if not pickD or d < pickD or (d == pickD and i < pickI) then
                pick, pickI, pickD = stop, i, d
            end
        end
        if not pick then break end
        path[#path + 1] = pick
        left[pickI] = nil
    end
    return path
end

NAV.Recalc = function()
    recalcN = recalcN + 1
    local items = {}
    for qid, entry in pairs(NAV.sel) do
        local stop = stops[qid]
        if stop then
            items[#items + 1] = {
                map = stop.map, x = stop.x, y = stop.y, title = stop.title,
                questID = qid, seq = entry.seq, qtitle = entry.title, quests = { qid },
            }
        end
    end
    if #items == 0 then
        NAV.trip.stops = {}
        return
    end
    NAV.trip.stops = NAV.order(items)
end

Questmeister = {
    RouteTo = function(pts)
        routeN = routeN + 1
        Questmeister.lastRoute = pts
        return true
    end,
}

local QM = {
    NAV = NAV,
    characterKey = function()
        if who and realm and realm ~= "" then
            return who .. "-" .. realm
        end
        return nil
    end,
    questReadyForTurnIn = function(row)
        return row and row.isComplete
    end,
    readLiveQuestLog = function()
        local rows = {}
        for _, row in pairs(logRows) do
            rows[#rows + 1] = row
        end
        return rows
    end,
}

local function loadGuide()
    local chunk = assert(loadfile(REPO .. "/Questmeister/GuideMe.lua"))
    local ran, err = pcall(chunk, "Questmeister", QM)
    ok(ran, "GuideMe.lua loads (" .. tostring(err) .. ")")
    return QM.GuideMe
end

local GM = loadGuide()
ok(GM ~= nil, "GuideMe table is published")
ok(GM.STYLE and GM.STYLE.buttonLabel == "Guide me", "placeholder labels live on GuideMe.STYLE")

-- Selection gesture: plain Shift picks. Ctrl+Shift does not. Chat open does not pick.
keys.shift, keys.ctrl, keys.alt = true, false, false
ok(GM.pickGesture("LeftButton") == true, "plain Shift + left click is the Guide me pick")
ok(GM.onRowClick("LeftButton", { questID = 7, title = "Kobold Camp Cleanup" }) == true, "plain Shift picks Kobold Camp Cleanup")
ok(GM.onRowClick("LeftButton", { questID = 33, title = "Wolves Across the Border" }) == true, "plain Shift picks a second quest")
ok(GM.onRowClick("LeftButton", { questID = 18, title = "Brotherhood of Thieves" }) == true, "plain Shift picks a third quest")
ok(GM.count() == 3 and GM.isPicked(7) and GM.isPicked(18) and GM.isPicked(33), "three quests stay picked")
ok(GM.onRowClick("LeftButton", { questID = 33, title = "Wolves Across the Border" }) == true, "plain Shift again unpicks a quest")
ok(GM.count() == 2 and not GM.isPicked(33), "the unpicked quest leaves the list")
GM.toggle(33, "Wolves Across the Border")
ok(GM.count() == 3, "toggle puts the third quest back")

keys.ctrl = true
ok(GM.pickGesture("LeftButton") == false, "Ctrl + Shift + left click is not the Guide me pick")
ok(GM.onRowClick("LeftButton", { questID = 7, title = "Kobold Camp Cleanup" }) == false,
    "Ctrl + Shift + left click does not unpick a quest")
ok(GM.isPicked(7), "Ctrl + Shift leaves the pick in place")
keys.ctrl = false

keys.shift, keys.alt = true, true
ok(GM.pickGesture("LeftButton") == false, "Alt blocks the pick gesture")
keys.alt = false

NAV.TL = {
    chatBoxOpen = function() return true end,
}
ok(GM.onRowClick("LeftButton", { questID = 7, title = "Kobold Camp Cleanup" }) == false,
    "Shift + left click with a chat box open does not pick")
ok(GM.isPicked(7), "a chat-open Shift click leaves the existing pick")
NAV.TL = nil

-- Proximity order from the player: Brotherhood is nearest, then Wolves, then Kobolds.
local ordered = GM.orderedStops()
ok(#ordered == 3, "ordered stops cover every pick")
ok(ordered[1] and ordered[1].questID == 18, "the nearest pick from the player is first")
ok(ordered[2] and ordered[2].questID == 33, "the next nearest pick follows")
ok(ordered[3] and ordered[3].questID == 7, "the farthest pick is last")

recalcN, routeN = 0, 0
local started, why = GM.start()
ok(started == true, "Guide me starts with picks selected (" .. tostring(why) .. ")")
ok(GM.guiding == true, "Guide me marks the trip as guiding")
ok(NAV.sel[18] and NAV.sel[18].seq > NAV.sel[7].seq, "the nearest pick is the trip anchor")
ok(NAV.trip.stops[1] and NAV.trip.stops[1].questID == 18, "the live trip starts with the nearest pick")
ok(routeN >= 1, "Guide me starts the in-game route")
ok(Questmeister.lastRoute and Questmeister.lastRoute[1] and Questmeister.lastRoute[1].title ~= nil,
    "the route carries the ordered stops")

-- Advance: turning in the first pick moves the next one up.
completed[18] = true
logRows[18] = nil
NAV.byID[18] = nil
GM.advance(18)
ok(not GM.isPicked(18), "a turned-in pick leaves the list")
ok(GM.isPicked(33) and GM.isPicked(7), "the remaining picks stay")
ok(NAV.trip.stops[1] and NAV.trip.stops[1].questID == 33, "the next pick moves up to the first stop")
ok(GM.guiding == true, "Guide me stays on while picks remain")

-- Persist across reload for the same character.
local saved = QUESTMEISTER_DB.twinmapByChar["Aldric-Forever"]
ok(saved and saved.guidePicks and saved.guidePicks[33], "picks persist under the Name-Realm key")
ok(saved.guideMe == true, "the guiding flag persists with the picks")

-- Reload: wipe live state and load the same SavedVariables again.
QM.GuideMe = nil
NAV.sel = {}
NAV.trip = { stops = {} }
GM = loadGuide()
ok(GM.isPicked(33) and GM.isPicked(7) and not GM.isPicked(18), "a /reload restores this character's picks")
ok(GM.guiding == true, "a /reload restores Guide me for this character")
ok(NAV.trip.stops[1] and NAV.trip.stops[1].questID == 33, "a /reload rebuilds the trip from the restored picks")

-- Character change: live picks clear. The other character starts empty.
-- Aldric's saved picks stay under Aldric's key.
who = "Brenna"
NAV.sel = { [33] = { seq = 1 } }
NAV.trip.stops = { { questID = 33 } }
GM.bind()
ok(GM.count() == 0, "a real character change clears the live picks")
ok(GM.guiding == false, "a real character change stops Guide me")
ok(QUESTMEISTER_DB.twinmapByChar["Aldric-Forever"].guidePicks[33] ~= nil,
    "the previous character's saved picks stay under that character")
ok(QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"] == nil
    or QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"].guidePicks == nil
    or next(QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"].guidePicks) == nil,
    "the new character does not inherit the previous picks")

GM.toggle(7, "Kobold Camp Cleanup")
ok(GM.isPicked(7), "the new character can pick its own quests")
who = "Aldric"
GM.bind()
ok(GM.isPicked(33) and GM.isPicked(7) and not GM.isPicked(18),
    "returning to the first character restores that character's picks")

-- Clear from the panel.
GM.clear()
ok(GM.count() == 0 and GM.guiding == false, "Clear picks empties the list and stops Guide me")
ok(next(NAV.sel) == nil, "Clear picks clears the live trip selection")

-- Twinmap panel: Guide me buttons, pick mark, Next step limit stays as documented.
local function newMock()
    local mock = { panels = {}, guides = {}, marks = {}, changed = {} }
    local function handle(kind, key, def)
        local h = {
            kind = kind, key = key, def = def,
            Changed = function() end,
            IsShown = function() return true end,
        }
        mock[kind][key] = h
        return h
    end
    mock.api = {
        v1 = {
            Has = function(name)
                if name == "pick" then
                    return false
                end
                return true
            end,
            Register = function()
                return {
                    Panel = function(_, key, def) return handle("panels", key, def) end,
                    Guide = function(_, key, def) return handle("guides", key, def) end,
                    Marks = function(_, key, def) return handle("marks", key, def) end,
                }
            end,
        },
    }
    return mock
end

C_Map = { ClearUserWaypoint = function() end }
C_SuperTrack = { SetSuperTrackedUserWaypoint = function() end }
C_Timer = { After = function(_, fn) fn() end }

completed[18] = nil
logRows[18] = { questID = 18, title = "Brotherhood of Thieves", zone = "Elwynn Forest", isComplete = true }
NAV.byID = logRows
NAV.trip = {
    stops = {
        { map = 1429, x = 0.51, y = 0.51, title = "Brotherhood of Thieves", qtitle = "Brotherhood of Thieves", questID = 18, kind2 = "turn" },
    },
}
NAV.G.st = nil
NAV.stripState = { items = {}, best = {}, inBest = {}, unknown = {} }
NAV.comma = function(n) return tostring(n) end
NAV.levelText = function() return "level" end
NAV.posOf = {}
NAV.TL = {
    giverPoint = function() return nil end,
    pickInfo = function() return "" end,
    progress = function() return 1, "ready" end,
    zoneOf = function(row) return row.zone or "Elwynn Forest" end,
}
NAV.StripCompute = function() return NAV.stripState end

QM.prepareQuestLogGroups = function()
    return {
        {
            current = true,
            zone = "Elwynn Forest",
            rows = {
                logRows[7],
                logRows[33],
            },
            recs = {},
        },
    }
end
QM.TwinmapBridge = nil

GM.toggle(7, "Kobold Camp Cleanup")
GM.toggle(33, "Wolves Across the Border")

local mock = newMock()
TwinmapAPI = mock.api
local bridgeChunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
local bran, berr = pcall(bridgeChunk, "Questmeister", QM)
ok(bran, "Twinmap bridge loads with Guide me (" .. tostring(berr) .. ")")
local B = QM.TwinmapBridge
local pdef = mock.panels["three-lanes"] and mock.panels["three-lanes"].def
ok(pdef and type(pdef.build) == "function", "the Questmeister panel is registered")
local blocks = pdef.build()
local goItems = blocks[3] and blocks[3].items or {}
ok(goItems[1] and goItems[1].key == "go-next" and goItems[2] == nil, "Go stays alone on the Next step button row")
local countBlock, guideBlock
for i, block in ipairs(blocks) do
    if block.type == "text" and type(block.text) == "string" and block.text:find("picked", 1, true) then
        countBlock = block
    end
    if block.type == "actions" and block.items and block.items[1] and block.items[1].key == "guide-me" then
        guideBlock = block
    end
end
ok(countBlock and countBlock.tone == "accent" and countBlock.text == "2 picked",
    "the selection count is its own accent text block")
ok(guideBlock and guideBlock.items[1].label == "Guide me (2)" and guideBlock.items[2] and guideBlock.items[2].label == "Clear picks (2)",
    "Guide me and Clear picks share their own actions block")
local turnLabel
for _, block in ipairs(blocks) do
    for _, item in ipairs(block.items or {}) do
        if item.key == "lane-turn" then
            turnLabel = item.label
        end
    end
end
ok(turnLabel == "[ Turn In ]", "the active lane label stays [ Turn In ]")
local hexInPanel = false
for _, block in ipairs(blocks) do
    local blob = tostring(block.tone or "") .. tostring(block.text or "")
    if blob:find("56B4FF", 1, true) or blob:find("#", 1, true) then
        hexInPanel = true
    end
    for _, row in ipairs(block.rows or {}) do
        if tostring(row.tone or ""):find("#", 1, true) then
            hexInPanel = true
        end
    end
end
ok(not hexInPanel, "the Twinmap panel uses accent tones and no raw hex")

local function findRow(list, qid)
    for _, block in ipairs(list) do
        for _, row in ipairs(block.rows or {}) do
            if row.key == qid or (row.what and row.what.quest == qid) then
                return row
            end
        end
    end
    return nil
end

pdef.act("lane-quest")
local questBlocks = pdef.build()
local picked = findRow(questBlocks, 7)
ok(picked and picked.what and picked.what.text:sub(1, 4) == "[x] ", "a picked Twinmap row starts with [x]")

local none, noneWhy = pdef.act("guide-clear")
ok(none ~= false, "Clear picks from the Twinmap panel succeeds")
ok(GM.count() == 0, "Clear picks from the panel empties the list")

GM.toggle(7, "Kobold Camp Cleanup")
GM.toggle(33, "Wolves Across the Border")
local guided, guideWhy = pdef.act("guide-me")
ok(guided == true, "Guide me on the Twinmap panel starts the trip (" .. tostring(guideWhy) .. ")")
ok(NAV.trip.stops[1] ~= nil, "Guide me fills the trip that the Trip Guide publishes")
local guidedBlocks = pdef.build()
local nextNote, tripValue
for _, block in ipairs(guidedBlocks) do
    if block.type == "list" and block.key == "next-step" and block.rows and block.rows[1] then
        nextNote = block.rows[1].note
    end
    if block.type == "stats" then
        for _, item in ipairs(block.items or {}) do
            if item.label == "Trip" then
                tripValue = item.value
            end
        end
    end
end
ok(type(nextNote) == "string" and nextNote:find("Picked 1 of 2", 1, true), "Next step says Picked 1 of 2 while guiding")
ok(tripValue == "Stop 1 of 2", "Trip says Stop 1 of 2 while guiding")
local nextTitle
for _, block in ipairs(guidedBlocks) do
    if block.type == "list" and block.key == "next-step" and block.rows and block.rows[1] and block.rows[1].what then
        nextTitle = block.rows[1].what.text
    end
end
local firstPick = NAV.trip.stops[1] and (NAV.trip.stops[1].qtitle or NAV.trip.stops[1].title)
ok(type(nextTitle) == "string" and firstPick and nextTitle:find(firstPick, 1, true),
    "Next step names the first Guide me pick")

local manyQuestGroups = {}
for i = 1, 21 do
    manyQuestGroups[i] = {
        zone = "Quest Zone " .. i,
        key = "qz" .. i,
        current = i == 1,
        recs = {},
        rows = {
            {
                questID = 8000 + i,
                title = "Active " .. i,
                zone = "Quest Zone " .. i,
                objectives = { { text = "Done: 0/1", have = 0, need = 1, finished = false, type = "monster" } },
            },
        },
    }
end
QM.prepareQuestLogGroups = function()
    return manyQuestGroups
end
pdef.act("scope-global", true)
pdef.act("lane-quest")
local manyBlocks = pdef.build()
ok(#manyBlocks <= 30, "Guide me keeps the Twinmap panel within 30 blocks")
local manyZones = 0
for _, block in ipairs(manyBlocks) do
    if block.type == "list" and block.key and block.key:find("z-quest-", 1, true) == 1 then
        manyZones = manyZones + 1
    end
end
ok(manyZones < 21, "Guide me folds later zones into More zones once spacers fill the panel")
local guideMore = false
for _, block in ipairs(manyBlocks) do
    if block.key == "z-quest-more" then guideMore = true end
end
ok(guideMore, "Guide me adds More zones when 21 zones do not fit with spacers")

local src = io.open(REPO .. "/Questmeister/TwinmapBridge.lua", "rb")
local bridgeSrc = src:read("*a")
src:close()
ok(bridgeSrc:find("Next stop", 1, true) ~= nil, "the bridge still names Twinmap Next stop")
ok(bridgeSrc:find("addons can't fill", 1, true) == nil, "the bridge does not claim to fill Twinmap Next stop")

local toc = io.open(REPO .. "/Questmeister/Questmeister.toc", "rb")
local tocText = toc:read("*a")
toc:close()
-- Pick Up only: the quests are not in the log, and the player is in another zone.
GM.clear()
NAV.sel = {}
NAV.trip = { stops = {} }
logRows[7] = nil
logRows[18] = nil
logRows[33] = nil
NAV.byID = {}
here.map, here.x, here.y = 1453, 0.40, 0.60
stops[901] = { map = 1417, x = 0.20, y = 0.30, title = "Northfold Manor" }
stops[902] = { map = 1417, x = 0.80, y = 0.70, title = "MacKreel's Moonshine" }
local said = {}
NAV.P = function(msg) said[#said + 1] = tostring(msg) end
GM.toggle(901, "Northfold Manor")
GM.toggle(902, "MacKreel's Moonshine")
ok(GM.count() == 2, "two Pick Up quests stay picked")
ok(NAV.byID[901] == nil and NAV.byID[902] == nil, "the Pick Up picks are not in the quest log")
recalcN, routeN = 0, 0
local pickStarted, pickWhy = GM.start()
ok(pickStarted == true, "Guide me starts from Pick Up picks in another zone (" .. tostring(pickWhy) .. ")")
ok(NAV.trip.stops[1] ~= nil, "Pick Up picks fill the trip")
ok(NAV.trip.stops[1].questID == 901 or NAV.trip.stops[1].questID == 902, "the trip starts with a picked giver")
ok(routeN >= 1, "Guide me draws the route for Pick Up picks")
ok(Questmeister.lastRoute and Questmeister.lastRoute[1] and Questmeister.lastRoute[1].map == 1417,
    "the route goes to the giver zone, not the player's zone")
ok(NAV.sel[901] and NAV.sel[902], "both Pick Up picks are on the trip selection")

GM.clear()
local noPick, noPickWhy = GM.start()
ok(noPick == false and noPickWhy == "Pick quests first.", "Guide me with nothing picked says to pick quests first")

-- A guide already running must be replaced by the new picked order.
GM.clear()
NAV.sel = {}
NAV.trip = { stops = {} }
logRows[33] = { questID = 33, title = "Wolves Across the Border", zone = "Elwynn Forest" }
NAV.byID = { [33] = logRows[33] }
stops[33] = { map = 1429, x = 0.42, y = 0.58, title = "Wolves Across the Border" }
stops[901] = { map = 1417, x = 0.90, y = 0.90, title = "Northfold Manor" }
here.map, here.x, here.y = 1429, 0.40, 0.60
NAV.routedSig = "earlier-route"
NAV.G.Active = function() return true end
GM.toggle(901, "Northfold Manor")
GM.toggle(33, "Wolves Across the Border")
recalcN, routeN = 0, 0
local liveStarted, liveWhy = GM.start()
ok(liveStarted == true, "Guide me retargets while a guide is already live (" .. tostring(liveWhy) .. ")")
ok(routeN >= 1, "Guide me replaces the live route")
ok(NAV.trip.stops[1] and NAV.trip.stops[1].questID == 33, "Next step is the nearest pick")
ok(Questmeister.lastRoute and Questmeister.lastRoute[1] and Questmeister.lastRoute[1].quest == 33,
    "the replaced route starts at the nearest pick")

local realRoute = Questmeister.RouteTo
Questmeister.RouteTo = function()
    return false, "the guide refused that route"
end
GM.guiding = false
local refused, refusedWhy = GM.start()
ok(refused == false and refusedWhy == "the guide refused that route",
    "a refused route returns the specific reason")
ok(refusedWhy ~= "Guide me could not draw the route.", "a refused route does not use the generic line")
Questmeister.RouteTo = realRoute
NAV.G.Active = nil
NAV.routedSig = nil

-- A completed step must not stay on Next step after Guide me starts.
GM.clear()
NAV.sel = {}
NAV.trip = {
    stops = {
        { map = 1429, x = 0.10, y = 0.10, title = "Completed Bike", qtitle = "Completed Bike", questID = 18, kind2 = "turn" },
    },
}
NAV.G.st = {
    idx = 1,
    qid = 18,
    stage = "turnin",
    stops = {
        { map = 1429, x = 0.10, y = 0.10, title = "Completed Bike", qtitle = "Completed Bike", questID = 18, verb = "turnin" },
    },
}
completed[18] = true
logRows[18] = nil
logRows[33] = { questID = 33, title = "Wolves Across the Border", zone = "Elwynn Forest" }
NAV.byID = { [33] = logRows[33] }
stops[33] = { map = 1429, x = 0.42, y = 0.58, title = "Wolves Across the Border" }
stops[901] = { map = 1417, x = 0.90, y = 0.90, title = "Northfold Manor" }
here.map, here.x, here.y = 1429, 0.40, 0.60
GM.toggle(901, "Northfold Manor")
GM.toggle(33, "Wolves Across the Border")
local staleStarted, staleWhy = GM.start()
ok(staleStarted == true, "Guide me starts over a completed step (" .. tostring(staleWhy) .. ")")
local staleStep = B.nextStep()
ok(staleStep and staleStep.qid == 33, "Next step drops the completed step and uses the first Guide me pick")
ok(staleStep and staleStep.title ~= "Completed Bike", "Next step no longer names the completed step")
local staleBlocks = pdef.build()
local staleTitle
for _, block in ipairs(staleBlocks) do
    if block.type == "list" and block.key == "next-step" and block.rows and block.rows[1] and block.rows[1].what then
        staleTitle = block.rows[1].what.text
    end
end
ok(type(staleTitle) == "string" and staleTitle:find("Wolves Across the Border", 1, true),
    "the Twinmap panel Next step shows the first Guide me pick")
ok(type(staleTitle) == "string" and not staleTitle:find("Completed Bike", 1, true),
    "the Twinmap panel Next step does not keep the completed step")
local staleGuide = mock.guides.trip and mock.guides.trip.def and mock.guides.trip.def.guide and mock.guides.trip.def.guide()
ok(staleGuide and staleGuide.steps and staleGuide.steps[1] and tostring(staleGuide.steps[1].title):find("Wolves", 1, true),
    "the Twinmap Guide starts at the first Guide me pick")
NAV.G.st = nil
completed[18] = nil

local lanes = io.open(REPO .. "/Questmeister/Lanes.lua", "rb")
local lanesSrc = lanes:read("*a")
lanes:close()
ok(lanesSrc:find("f.guideMe, f.guideClear", 1, true) ~= nil,
    "Guide me and Clear picks sit above the header drag band")
ok(lanesSrc:find("HINT_Y = 28", 1, true) ~= nil, "the help line sits above the minimap button")
local styleFile = io.open(REPO .. "/Questmeister/GuideMe.lua", "rb")
local styleSrc = styleFile:read("*a")
styleFile:close()
ok(styleSrc:find("86 / 255, 180 / 255, 255 / 255", 1, true) ~= nil, "picks use #56B4FF")
ok(styleSrc:find("guideBar", 1, true) ~= nil, "the current stop gets a full-strength guide bar")

local guideSrcFile = io.open(REPO .. "/Questmeister/Guide.lua", "rb")
local guideSrc = guideSrcFile:read("*a")
guideSrcFile:close()
ok(guideSrc:find("G.lastAnnouncedStep ~= line", 1, true) ~= nil,
    "Next step chat prints only when the step changes")

ok(tocText:find("## Version: 0.3.5.1", 1, true) ~= nil, "toc version stays 0.3.5.1")
ok(tocText:find("\nGuideMe.lua\nTwinmapBridge.lua", 1, true) ~= nil, "toc loads GuideMe.lua before TwinmapBridge.lua")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
