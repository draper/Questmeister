-- First-run Twinmap setup nudge.
-- Usage: lua5.1 tools/test_twinmap_setup.lua <repo>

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

local CHAT = "Add Questmeister in Twinmap: Edit layout > Add panel > From your addons > Questmeister. Add Guide and Next stop too."
local NOTICE = "Edit layout > Add panel > From your addons > Questmeister. Add Guide and Next stop too."

local function newMock(shown, linked)
    local mock = {
        panels = {},
        guides = {},
        marks = {},
        notices = {},
        shown = shown and true or false,
        linked = linked and true or false,
    }
    local function handle(kind, key, def)
        local h = {
            kind = kind,
            key = key,
            def = def,
            Changed = function() end,
            IsShown = function()
                if kind == "panels" then
                    return mock.shown
                end
                return true
            end,
            SetAvailable = function() end,
        }
        mock[kind][key] = h
        return h
    end
    mock.api = {
        v1 = {
            Has = function() return true end,
            IsConnected = function() return mock.linked end,
            On = function() return function() end end,
            Register = function(id)
                mock.registered = id
                return {
                    Panel = function(_, key, def) return handle("panels", key, def) end,
                    Guide = function(_, key, def) return handle("guides", key, def) end,
                    Marks = function(_, key, def) return handle("marks", key, def) end,
                    Notice = function(_, key, def)
                        if def == nil then
                            mock.notices[key] = nil
                        else
                            mock.notices[key] = def
                            mock.noticeCount = (mock.noticeCount or 0) + 1
                        end
                    end,
                }
            end,
        },
    }
    return mock
end

local printed = {}
local realPrint = print
print = function(...)
    local bits = {}
    for i = 1, select("#", ...) do
        bits[#bits + 1] = tostring(select(i, ...))
    end
    printed[#printed + 1] = table.concat(bits, " ")
end

UnitName = function() return "Aldric" end
GetRealmName = function() return "Forever" end
UnitIsConnected = function() return true end

local function loadBridge(mock)
    TwinmapAPI = mock.api
    local QM = {
        NAV = {
            trip = { stops = {} },
            G = { refresh = function() end },
            stripState = { best = {}, items = {} },
            byID = {},
            Recalc = function() end,
        },
        characterKey = function() return "Aldric-Forever" end,
        prepareQuestLogGroups = function() return {} end,
        readLiveQuestLog = function() return {} end,
    }
    local chunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
    local ran, err = pcall(chunk, "Questmeister", QM)
    return ran, err, QM.TwinmapBridge
end

QUESTMEISTER_DB = {}
printed = {}
local mock = newMock(false, true)
local ran, err, B = loadBridge(mock)
ok(ran, "bridge loads when the Questmeister panel is missing (" .. tostring(err) .. ")")
ok(mock.noticeCount == 1, "a missing panel posts one Twinmap notice")
ok(mock.notices.setup and mock.notices.setup.text == NOTICE, "the notice names the Twinmap clicks")
ok(#NOTICE <= 100, "the notice stays within Twinmap's 100 character limit")
local chatHits = 0
for _, line in ipairs(printed) do
    if line:find(CHAT, 1, true) then
        chatHits = chatHits + 1
    end
end
ok(chatHits == 1, "a missing panel prints the setup line once in chat")
ok(mock.panels["three-lanes"].def.about:find("Guide", 1, true) and mock.panels["three-lanes"].def.about:find("Next stop", 1, true),
    "the panel about sentence says it pairs with Guide and Next stop")

printed = {}
B.checkSetup()
ok(mock.noticeCount == 1, "the same session does not post the notice again")
chatHits = 0
for _, line in ipairs(printed) do
    if line:find(CHAT, 1, true) then
        chatHits = chatHits + 1
    end
end
ok(chatHits == 0, "the same session does not print the setup line again")

mock.shown = true
B.checkSetup()
ok(QUESTMEISTER_DB.twinmapPanelShown == true, "a shown panel is saved")
ok(mock.notices.setup == nil, "a shown panel takes the setup notice away")

printed = {}
mock = newMock(false, true)
ran, err, B = loadBridge(mock)
ok(ran, "bridge reloads after the panel has been shown (" .. tostring(err) .. ")")
ok(mock.noticeCount == nil, "a reload does not nudge again after the panel has been shown")
chatHits = 0
for _, line in ipairs(printed) do
    if line:find(CHAT, 1, true) then
        chatHits = chatHits + 1
    end
end
ok(chatHits == 0, "a reload does not print the setup line again after the panel has been shown")

QUESTMEISTER_DB = {}
printed = {}
mock = newMock(false, false)
ran, err, B = loadBridge(mock)
ok(ran, "bridge loads while the Twinmap app is not listening (" .. tostring(err) .. ")")
ok(mock.noticeCount == nil, "no notice is posted while the Twinmap app is not listening")
mock.linked = true
B.checkSetup()
ok(mock.noticeCount == 1, "the notice waits until the Twinmap app is listening")

-- Twinmap absent: the bridge file returns at once. No error, no nudge, no chat.
QUESTMEISTER_DB = {}
printed = {}
TwinmapAPI = nil
local QMAbsent = {
    NAV = {
        trip = { stops = {} },
        G = { refresh = function() end },
        stripState = { best = {}, items = {} },
        byID = {},
        Recalc = function() end,
    },
    characterKey = function() return "Aldric-Forever" end,
    prepareQuestLogGroups = function() return {} end,
    readLiveQuestLog = function() return {} end,
}
local absentChunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
local absentRan, absentErr = pcall(absentChunk, "Questmeister", QMAbsent)
ok(absentRan, "bridge loads when Twinmap is absent (" .. tostring(absentErr) .. ")")
ok(QMAbsent.TwinmapBridge == nil, "an absent Twinmap leaves no bridge table")
ok(QUESTMEISTER_DB.twinmapPanelShown == nil, "an absent Twinmap does not save the setup flag")
ok(#printed == 0, "an absent Twinmap prints nothing")
local setupHits = 0
for _, line in ipairs(printed) do
    if line:find("Add Questmeister in Twinmap", 1, true) or line:find("Edit layout", 1, true) then
        setupHits = setupHits + 1
    end
end
ok(setupHits == 0, "an absent Twinmap does not print the setup line")

print = realPrint
io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
