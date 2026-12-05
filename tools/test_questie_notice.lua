-- Stubbed Lua 5.1 checks for the Questie-off chat notice (Questmeister 0.2.5.9).
-- Usage: lua5.1 tools/test_questie_notice.lua <repo>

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

local afterQ = {}
local chat = {}
local loadedAddons = {}
local statusReturn = "missing"

function print(...)
    local n = select("#", ...)
    local parts = {}
    for i = 1, n do
        parts[i] = tostring(select(i, ...))
    end
    chat[#chat + 1] = table.concat(parts, "\t")
end

local function dummy()
    return nil
end

local function newObj(objType, parent)
    local o = {
        _scripts = {}, _events = {}, _shown = false, _w = 100, _h = 100,
        _parent = parent, _points = {}, _text = "", _type = objType or "Frame",
        _kids = {},
    }
    local names = {
        "SetParent", "SetPoint", "ClearAllPoints", "SetFrameStrata", "SetFrameLevel",
        "SetSize", "SetWidth", "SetHeight", "SetText", "GetText", "SetJustifyH",
        "SetJustifyV", "SetFontObject", "SetTextColor", "SetScript", "GetScript",
        "RegisterEvent", "UnregisterEvent", "Show", "Hide", "IsShown", "GetChecked",
        "SetChecked", "CreateFontString", "CreateTexture", "GetParent", "GetName",
    }
    for _, m in ipairs(names) do
        o[m] = dummy
    end
    o.SetScript = function(self, what, fn) self._scripts[what] = fn end
    o.GetScript = function(self, what) return self._scripts[what] end
    o.RegisterEvent = function(self, e) self._events[e] = true end
    o.CreateFontString = function(self)
        local fs = newObj("FontString", self)
        self._kids[#self._kids + 1] = fs
        return fs
    end
    o.CreateTexture = function(self)
        return newObj("Texture", self)
    end
    o.SetText = function(self, s) self._text = s end
    o.GetText = function(self) return self._text end
    o.SetChecked = function(self, v) self._checked = v and true or false end
    o.GetChecked = function(self) return self._checked end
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

C_Timer = {
    After = function(sec, fn)
        afterQ[#afterQ + 1] = { sec = sec, fn = fn }
    end,
}

C_AddOns = {
    GetAddOnMetadata = function(_, field)
        if field == "Version" then
            return "0.2.5.9"
        end
    end,
    IsAddOnLoaded = function(name)
        return loadedAddons[name] == true
    end,
}

SlashCmdList = {}
UIParent = newObj("Frame")
QUESTMEISTER_DB = { settings = {} }

Questmeister = {
    Version = function()
        return "0.2.5.9"
    end,
}

local NAV = { PK = {} }
local QuestieFeedAdapter = {
    Status = function()
        return statusReturn
    end,
}

local QM = {
    ADDON_NAME = "Questmeister",
    INTEGRATION_DEFAULTS = { shortestPathIntegration = false, includeDungeonQuests = false },
    INTEGRATION_LABELS = {
        { key = "shortestPathIntegration", label = "Shortest Path Forever integration" },
        { key = "includeDungeonQuests", label = "Include dungeon and raid quests" },
    },
    NAV = NAV,
    QuestieFeedAdapter = QuestieFeedAdapter,
    ZF = {},
    db = function()
        return QUESTMEISTER_DB
    end,
    eliteQuestsShown = function()
        return false
    end,
    log = function() end,
    migrateFromGrokbotConnect = function()
        return false
    end,
    printQuestZoneLog = function() end,
    selectQuestPick = function() end,
    setEliteQuestsShown = function() end,
    settingOn = function(_, default)
        return default and true or false
    end,
    toggleQuestLogFrame = function() end,
    toggleQuestPickFrame = function() end,
}

local chunk, err = loadfile(REPO .. "/Questmeister/Slash.lua")
if not chunk then
    error("Slash.lua: " .. tostring(err))
end
chunk("Questmeister", QM)

local MSG = Questmeister.QUESTIE_OFF_MSG
local PREFIX = "|cff88ccffQuestmeister|r "
ok(type(MSG) == "string" and #MSG > 40, "notice text is set on Questmeister")
ok(type(Questmeister.TellIfQuestieMissing) == "function", "TellIfQuestieMissing is present")

-- Case 1: Questie is loaded. No chat.
statusReturn = "ok"
loadedAddons.Questie = true
loadedAddons.QuestieDB = true
chat = {}
Questmeister.ResetQuestieNotice()
local printed = Questmeister.TellIfQuestieMissing()
ok(printed == false, "prints nothing when Questie Status is ok")
ok(#chat == 0, "chat stays empty when Questie is loaded")

statusReturn = "loading"
chat = {}
Questmeister.ResetQuestieNotice()
printed = Questmeister.TellIfQuestieMissing()
ok(printed == false and #chat == 0, "prints nothing while Questie is still loading")

-- Case 2: Questie is absent. One notice.
statusReturn = "missing"
loadedAddons.Questie = false
loadedAddons.QuestieDB = false
chat = {}
Questmeister.ResetQuestieNotice()
printed = Questmeister.TellIfQuestieMissing()
ok(printed == true, "notice prints once when Questie is absent")
ok(#chat == 1, "exactly one chat line when Questie is absent")
ok(chat[1] == PREFIX .. MSG, "chat line uses the P prefix and the set notice text")

-- Case 3: a second trigger must not repeat the notice.
printed = Questmeister.TellIfQuestieMissing()
ok(printed == false, "second trigger returns false")
ok(#chat == 1, "second trigger does not add another chat line")

-- IsAddOnLoaded false with a missing Status also prints (after reset).
statusReturn = "missing"
loadedAddons.Questie = false
loadedAddons.QuestieDB = true
chat = {}
Questmeister.ResetQuestieNotice()
printed = Questmeister.TellIfQuestieMissing()
ok(printed == true and #chat == 1, "notice prints when Questie is not loaded even if QuestieDB is")

io.write(string.format("RESULT %d passed, %d failed\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
