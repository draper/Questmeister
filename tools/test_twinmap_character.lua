-- Character switch and reload checks for the Twinmap bridge.
-- Usage: lua5.1 tools/test_twinmap_character.lua <repo>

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

local function newMock()
    local mock = { panels = {}, guides = {}, marks = {}, changed = {}, available = {} }
    local function handle(kind, key, def)
        local h = {
            kind = kind,
            key = key,
            def = def,
            Changed = function(self, what)
                mock.changed[#mock.changed + 1] = { kind = kind, key = key, what = what }
            end,
            IsShown = function() return true end,
            SetAvailable = function(self, on, why)
                mock.available[kind .. ":" .. key] = { on = on and true or false, why = why }
            end,
        }
        mock[kind][key] = h
        return h
    end
    mock.api = {
        v1 = {
            Has = function() return true end,
            Register = function(id)
                mock.registered = id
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

local pinClears = 0
C_Map = {
    ClearUserWaypoint = function() pinClears = pinClears + 1 end,
    GetUserWaypoint = function()
        return { uiMapID = 1429, position = { x = 0.11, y = 0.22 } }
    end,
}
C_SuperTrack = { SetSuperTrackedUserWaypoint = function() end }
C_Timer = { After = function(_, fn) fn() end }

local removed = {}
local arrowClears = 0
_G["Tom" .. "Tom"] = {
    waypoints = {
        { uid = "old-qm", source = "Questmeister", from = "Questmeister", title = "Old character stop" },
        { uid = "player", source = "player", title = "Player pin" },
    },
    RemoveWaypoint = function(_, uid) removed[#removed + 1] = uid end,
    ClearCrazyArrow = function() arrowClears = arrowClears + 1 end,
}

local printed = {}
local realPrint = print
print = function(...)
    local bits = {}
    for i = 1, select("#", ...) do
        bits[#bits + 1] = tostring(select(i, ...))
    end
    printed[#printed + 1] = table.concat(bits, " ")
    realPrint(...)
end

local who = "Aldric"
local realm = "Forever"
UnitName = function() return who end
GetRealmName = function() return realm end
UnitIsConnected = function() return true end

-- Forever asks for the addon name first. A swapped call must not count as disabled.
local enableCalls = {}
C_AddOns = {
    GetAddOnEnableState = function(name, character)
        enableCalls[#enableCalls + 1] = { name = name, character = character }
        if name ~= "Questmeister" then
            return 0
        end
        if character == "Disabled" then
            return 0
        end
        return 2
    end,
}

local groups = {
    {
        zone = "Elwynn Forest",
        current = true,
        rows = {
            { questID = 7, title = "Kobold Camp Cleanup", zone = "Elwynn Forest" },
        },
        recs = {},
    },
}

local NAV = {
    trip = {
        character = "Aldric-Forever",
        stops = {
            { map = 1429, x = 0.48, y = 0.42, title = "A Threat Within", qtitle = "A Threat Within", questID = 783, kind2 = "pick", character = "Aldric-Forever" },
        },
    },
    G = {
        st = {
            character = "Aldric-Forever",
            stops = {
                { map = 1429, x = 0.48, y = 0.42, title = "A Threat Within", questID = 783, verb = "pickup", character = "Aldric-Forever" },
            },
            idx = 1,
            stage = "pickup",
            qid = 783,
            title = "A Threat Within",
        },
        refresh = function() end,
    },
    sel = { [783] = { title = "A Threat Within" } },
    anchorQid = 783,
    stripState = { best = {}, items = {}, inBest = {} },
    byID = {
        [7] = { questID = 7, title = "Kobold Camp Cleanup", zone = "Elwynn Forest" },
        [783] = { questID = 783, title = "A Threat Within", zone = "Elwynn Forest" },
    },
    Recalc = function() end,
}

QUESTMEISTER_DB = {
    twinmapLane = "pick",
    twinmapScope = "global",
    twinmapNearby = true,
    twinmapPinChar = "Aldric-Forever",
    twinmapTrip = { title = "Old account trip" },
}

local QM = {
    NAV = NAV,
    characterKey = function()
        return who .. "-" .. realm
    end,
    prepareQuestLogGroups = function() return groups end,
    readLiveQuestLog = function() return groups[1].rows end,
    questReadyForTurnIn = function() return false end,
}

local mock = newMock()
TwinmapAPI = mock.api
local chunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
local ran, err = pcall(chunk, "Questmeister", QM)
ok(ran, "bridge loads for the first character (" .. tostring(err) .. ")")
local B = QM.TwinmapBridge
ok(enableCalls[1] and enableCalls[1].name == "Questmeister", "enable check asks with the addon name first")
ok(B.sessionReady() == true, "the first character is ready when Questmeister is enabled")

local panel = mock.panels["three-lanes"].def.build()
local nextTitle
for _, block in ipairs(panel) do
    if block.key == "next-step" and block.rows and block.rows[1] then
        nextTitle = block.rows[1].what and block.rows[1].what.text
    end
end
ok(nextTitle and nextTitle:find("A Threat Within", 1, true), "Next step starts from this character's trip")
local guide = mock.guides.trip.def.guide()
ok(guide and guide.id == "questmeister-trip:Aldric-Forever", "the Trip Guide is stamped with this character")
ok(guide and guide.steps and guide.steps[1] and guide.steps[1].title:find("A Threat Within", 1, true),
    "the Trip Guide starts from this character's step")

-- Switch to another character that still has the previous trip and guide in memory.
who = "Brenna"
groups[1].rows = {
    { questID = 33, title = "Wolves Across the Border", zone = "Elwynn Forest" },
}
NAV.byID[33] = { questID = 33, title = "Wolves Across the Border", zone = "Elwynn Forest" }
pinClears = 0
removed = {}
B.nearbySession = true
B.nearbySaved = { sel = { [783] = { title = "A Threat Within" } }, anchorQid = 783 }
B.bindCharacter()
ok(NAV.trip.stops[1] == nil and NAV.G.st == nil, "a character change clears the previous trip and guide step")
ok(NAV.sel[783] == nil and NAV.anchorQid == nil, "a character change clears the previous selection")
ok(B.nearbySession == nil and B.nearbySaved == nil, "a character change clears the previous Nearby turn-ins session")
local sawOldPin = false
for _, uid in ipairs(removed) do
    if uid == "old-qm" then sawOldPin = true end
    ok(uid ~= "player", "a player waypoint-addon pin is left alone")
end
ok(sawOldPin, "a Questmeister waypoint left by the earlier character is removed")
ok(pinClears >= 1, "a game map pin owned by the earlier character is cleared")

local step = B.nextStep()
ok(step and step.qid == 33 and step.title == "Wolves Across the Border",
    "Next step rebuilds from the current character's quest log")
ok(step and step.title ~= "A Threat Within", "Next step does not reuse the previous character's step")
ok(step and not (step.place and step.place.x == 0.11), "Next step does not use a leftover map pin")

panel = mock.panels["three-lanes"].def.build()
nextTitle = nil
for _, block in ipairs(panel) do
    if block.key == "next-step" and block.rows and block.rows[1] then
        nextTitle = block.rows[1].what and block.rows[1].what.text
    end
end
ok(nextTitle and nextTitle:find("Wolves Across the Border", 1, true),
    "the Next step block shows the current character")
ok(nextTitle and not nextTitle:find("A Threat Within", 1, true),
    "the Next step block does not keep the previous character")

guide = mock.guides.trip.def.guide()
ok(guide == nil or (guide.id and guide.id:find("Brenna-Forever", 1, true) and not tostring(guide.steps[1] and guide.steps[1].title):find("A Threat Within", 1, true)),
    "the Trip Guide does not keep the previous character's step")

ok(B.lane == "turn" and B.nearbyTurnIns == false,
    "a second character does not inherit the first character's Twinmap choices")

-- Reload as a character with Questmeister disabled.
who = "Disabled"
QUESTMEISTER_DB.twinmapByChar = QUESTMEISTER_DB.twinmapByChar or {}
local QM2 = {
    NAV = {
        trip = { stops = {} },
        G = {},
        stripState = { best = {}, items = {} },
        byID = {},
        Recalc = function() end,
    },
    characterKey = function() return who .. "-" .. realm end,
    prepareQuestLogGroups = function() return {} end,
    readLiveQuestLog = function() return {} end,
}
mock = newMock()
TwinmapAPI = mock.api
chunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
ran, err = pcall(chunk, "Questmeister", QM2)
ok(ran, "bridge loads for a disabled character (" .. tostring(err) .. ")")
B = QM2.TwinmapBridge
ok(B.sessionReady() == false, "a disabled character is not ready")
panel = mock.panels["three-lanes"].def.build()
ok(panel[1] and panel[1].text == "Questmeister isn't running on Disabled" and panel[1].tone == "dim",
    "a disabled character sees the not-running note")
ok(panel[2] and panel[2].text == "Enable it and type /reload",
    "the not-running note says to enable Questmeister and reload")
ok(mock.guides.trip.def.guide() == nil, "a disabled character registers no Trip Guide step")
ok(B.nextStep() == nil, "a disabled character has no Next step")

printed = {}
B.printState()
local blob = table.concat(printed, "\n")
ok(blob:find("character Disabled-Forever", 1, true), "/qm twinmap names the character")
ok(blob:find("registered true", 1, true), "/qm twinmap says the bridge is registered")
ok(blob:find("sessionReady false", 1, true), "/qm twinmap says the session is not ready")
ok(blob:find("last push", 1, true), "/qm twinmap prints the last push")

local slash = io.open(REPO .. "/Questmeister/Slash.lua", "rb"):read("*a")
ok(slash:find('msg == "twinmap"', 1, true) ~= nil, "Slash.lua handles /qm twinmap")

-- Logout clears the guide the same way a disabled character does.
who = "Brenna"
local QM3 = {
    NAV = {
        trip = {
            stops = {
                { map = 1429, x = 0.4, y = 0.4, title = "Wolves Across the Border", qtitle = "Wolves Across the Border", questID = 33, kind2 = "obj" },
            },
        },
        G = {
            st = {
                stops = {
                    { map = 1429, x = 0.4, y = 0.4, title = "Wolves Across the Border", questID = 33, verb = "go" },
                },
                idx = 1,
                stage = "questing",
                qid = 33,
            },
            refresh = function() end,
        },
        stripState = { best = {}, items = {} },
        byID = { [33] = { questID = 33, title = "Wolves Across the Border", zone = "Elwynn Forest" } },
        Recalc = function() end,
    },
    characterKey = function() return who .. "-" .. realm end,
    prepareQuestLogGroups = function()
        return { { zone = "Elwynn Forest", current = true, rows = { { questID = 33, title = "Wolves Across the Border", zone = "Elwynn Forest" } }, recs = {} } }
    end,
    readLiveQuestLog = function()
        return { { questID = 33, title = "Wolves Across the Border", zone = "Elwynn Forest" } }
    end,
}
mock = newMock()
TwinmapAPI = mock.api
chunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
ran, err = pcall(chunk, "Questmeister", QM3)
ok(ran, "bridge loads again for the second character (" .. tostring(err) .. ")")
B = QM3.TwinmapBridge
ok(mock.guides.trip.def.guide() ~= nil, "the second character has a Trip Guide before logout")
B.standDown()
ok(mock.guides.trip.def.guide() == nil, "logout clears the Trip Guide")
panel = mock.panels["three-lanes"].def.build()
ok(panel[1] and panel[1].text == "Questmeister isn't running on Brenna",
    "logout replaces Next step with the not-running note")

-- A blank realm at load must not become a different character once the realm appears.
who = "Brenna"
realm = ""
local QM4 = {
    NAV = {
        trip = {
            stops = {
                { map = 1429, x = 0.4, y = 0.4, title = "Wolves Across the Border", qtitle = "Wolves Across the Border", questID = 33, kind2 = "obj" },
            },
        },
        G = { refresh = function() end },
        stripState = { best = {}, items = {} },
        byID = { [33] = { questID = 33, title = "Wolves Across the Border", zone = "Elwynn Forest" } },
        Recalc = function() end,
        sel = { [33] = { title = "Wolves Across the Border" } },
        anchorQid = 33,
    },
    characterKey = function()
        if realm == "" then
            return nil
        end
        return who .. "-" .. realm
    end,
    prepareQuestLogGroups = function()
        return { { zone = "Elwynn Forest", current = true, rows = { { questID = 33, title = "Wolves Across the Border", zone = "Elwynn Forest" } }, recs = {} } }
    end,
    readLiveQuestLog = function()
        return { { questID = 33, title = "Wolves Across the Border", zone = "Elwynn Forest" } }
    end,
}
mock = newMock()
TwinmapAPI = mock.api
chunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
ran, err = pcall(chunk, "Questmeister", QM4)
ok(ran, "bridge loads while the realm name is still blank (" .. tostring(err) .. ")")
B = QM4.TwinmapBridge
ok(B.charKey() == nil, "a blank realm does not become a bare character key")
ok(B.sessionReady() == true, "the panel stays ready while the realm name is blank")
QUESTMEISTER_DB.twinmapLane = "pick"
QUESTMEISTER_DB.twinmapScope = "global"
QUESTMEISTER_DB.twinmapNearby = true
QUESTMEISTER_DB.twinmapByChar = QUESTMEISTER_DB.twinmapByChar or {}
QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"] = { lane = "turn", scope = "zone", nearby = false }
B.loadChoices()
B.resumeNearby()
ok(B.lane ~= "pick" and B.nearbyTurnIns ~= true, "a blank realm does not load the account-wide Twinmap choices")
ok(B.nearbySession == nil, "a blank realm does not finish the Nearby turn-ins session")
realm = "Forever"
B.bindCharacter()
ok(B.lane == "turn" and B.nearbyTurnIns == false, "the character choices load once the realm name is known")
ok(B.charKey() == "Brenna-Forever", "the character key includes the realm once it is known")
ok(B.sessionReady() == true, "the same character stays ready after the realm name appears")
ok(QM4.NAV.trip.stops[1] and QM4.NAV.trip.stops[1].questID == 33, "a late realm name does not wipe the current trip")
ok(QM4.NAV.anchorQid == 33, "a late realm name does not clear the current selection")

-- Zoning fires PLAYER_LEAVING_WORLD. That must not stand the bridge down.
local eventFrames = {}
function CreateFrame()
    local f = { events = {}, scripts = {} }
    function f:RegisterEvent(event) self.events[event] = true end
    function f:SetScript(which, fn) self.scripts[which] = fn end
    eventFrames[#eventFrames + 1] = f
    return f
end
who = "Brenna"
realm = "Forever"
mock = newMock()
TwinmapAPI = mock.api
chunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
ran, err = pcall(chunk, "Questmeister", QM4)
ok(ran, "bridge loads with world events (" .. tostring(err) .. ")")
B = QM4.TwinmapBridge
for _, f in ipairs(eventFrames) do
    if f.events.PLAYER_LEAVING_WORLD and f.scripts.OnEvent then
        f.scripts.OnEvent(f, "PLAYER_LEAVING_WORLD")
    end
end
ok(B.sessionReady() == true, "leaving the world for a loading screen keeps the session ready")
panel = mock.panels["three-lanes"].def.build()
ok(panel[1] and panel[1].text ~= "Questmeister isn't running on Brenna",
    "a loading screen does not replace Next step with the not-running note")
ok(mock.guides.trip.def.guide() ~= nil, "a loading screen keeps the Trip Guide")
for _, f in ipairs(eventFrames) do
    if f.events.PLAYER_LOGOUT and f.scripts.OnEvent then
        f.scripts.OnEvent(f, "PLAYER_LOGOUT")
    end
end
ok(B.sessionReady() == false, "logout stands the bridge down")

-- A click made before the realm name arrives must survive the later bind.
who = "Brenna"
realm = ""
mock = newMock()
TwinmapAPI = mock.api
chunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
ran, err = pcall(chunk, "Questmeister", QM4)
ok(ran, "bridge loads again while the realm name is blank (" .. tostring(err) .. ")")
B = QM4.TwinmapBridge
QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"] = { lane = "turn", scope = "global", nearby = true }
mock.panels["three-lanes"].def.act("lane-pick")
ok(B.lane == "pick", "a lane click while the realm is blank stays on the panel")
B.nearbySession = true
B.nearbySaved = { anchorQid = 33 }
realm = "Forever"
mock.panels["three-lanes"].def.build()
ok(B.lane == "pick", "a panel build after the realm name arrives keeps the earlier lane click")
B.bindCharacter()
ok(B.lane == "pick", "a lane click made before the realm name arrives is kept")
ok(B.global == true and B.nearbyTurnIns == true,
    "a late lane click leaves the saved scope and Nearby turn-ins choice in place")
ok(QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"].lane == "pick"
    and QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"].scope == "global"
    and QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"].nearby == true,
    "that click is saved for this character once the realm name is known")
ok(B.nearbySaved and B.nearbySaved.anchorQid == 33,
    "a late realm bind keeps the Nearby turn-ins trip snapshot")

-- A scope click before the realm name arrives is kept. Lane and Nearby stay as saved.
who = "Brenna"
realm = ""
mock = newMock()
TwinmapAPI = mock.api
chunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
ran, err = pcall(chunk, "Questmeister", QM4)
ok(ran, "bridge loads for a scope click while the realm name is blank (" .. tostring(err) .. ")")
B = QM4.TwinmapBridge
QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"] = { lane = "pick", scope = "zone", nearby = true }
mock.panels["three-lanes"].def.act("scope-global", true)
ok(B.global == true, "a scope click while the realm is blank stays on the panel")
realm = "Forever"
B.bindCharacter()
ok(B.global == true and B.scope == "global", "a scope click made before the realm name arrives is kept")
ok(B.lane == "pick" and B.nearbyTurnIns == true,
    "a late scope click leaves the saved lane and Nearby turn-ins choice in place")
ok(QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"].lane == "pick"
    and QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"].scope == "global"
    and QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"].nearby == true,
    "that scope click is saved for this character once the realm name is known")

-- A Nearby click before the realm name arrives is kept. Lane and scope stay as saved.
who = "Brenna"
realm = ""
mock = newMock()
TwinmapAPI = mock.api
chunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
ran, err = pcall(chunk, "Questmeister", QM4)
ok(ran, "bridge loads for a Nearby click while the realm name is blank (" .. tostring(err) .. ")")
B = QM4.TwinmapBridge
QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"] = { lane = "pick", scope = "global", nearby = false }
mock.panels["three-lanes"].def.act("nearby-turnins", true)
ok(B.nearbyTurnIns == true, "a Nearby click while the realm is blank stays on the panel")
realm = "Forever"
B.bindCharacter()
ok(B.nearbyTurnIns == true, "a Nearby click made before the realm name arrives is kept")
ok(B.lane == "pick" and B.global == true and B.scope == "global",
    "a late Nearby click leaves the saved lane and scope in place")
ok(QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"].lane == "pick"
    and QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"].scope == "global"
    and QUESTMEISTER_DB.twinmapByChar["Brenna-Forever"].nearby == true,
    "that Nearby click is saved for this character once the realm name is known")

print = realPrint
io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
