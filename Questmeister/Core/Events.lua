-- Core/Events.lua: the event catalog. Every event the layers exchange is listed here with its
-- type, publisher layer, subscriber layer, payload entity and, for a result, the requests it
-- answers. The bus refuses any name or layer that is not in this table. Source: docs/REFACTOR.md.
local _, QM = ...

local Events = { list = {}, byName = {}, layers = { Boot = true, Presentation = true, Logic = true, Data = true } }
QM.Events = Events

-- { name, type, publisher, subscriber, payload entity, answers (results only) }
local rows = {
    -- Presentation and Logic
    { "AddonInit",              "request",      "Boot",         "Logic",        nil },
    { "AddonReady",             "result",       "Logic",        "Presentation", "View",          "AddonInit" },
    { "AddonShow",              "request",      "Presentation", "Logic",        "View" },
    { "AddonShown",             "result",       "Logic",        "Presentation", "View",          "AddonShow" },
    { "AddonHide",              "request",      "Presentation", "Logic",        "View" },
    { "AddonHidden",            "result",       "Logic",        "Presentation", "View",          "AddonHide" },
    { "CommandRun",             "request",      "Boot",         "Logic",        "Command" },
    { "QuestListInit",          "request",      "Presentation", "Logic",        "View" },
    { "QuestListPlan",          "request",      "Presentation", "Logic",        "View" },
    { "QuestListPlanned",       "result",       "Logic",        "Presentation", "QuestList",     "QuestListPlan QuestListInit" },
    { "QuestSelect",            "request",      "Presentation", "Logic",        "QuestRef" },
    { "QuestSelected",          "result",       "Logic",        "Presentation", "CandidateList|Route", "QuestSelect" },
    { "RouteCandidatesPlan",    "request",      "Presentation", "Logic",        "QuestRef" },
    { "RouteCandidatesPlanned", "result",       "Logic",        "Presentation", "CandidateList", "RouteCandidatesPlan" },
    { "RoutePlan",              "request",      "Presentation", "Logic",        "RouteRequest" },
    { "RoutePlanned",           "result",       "Logic",        "Presentation", "Route",         "RoutePlan" },
    { "RouteUpdated",           "notification", "Logic",        "Presentation", "Route" },
    { "RouteAdvanced",          "notification", "Logic",        "Presentation", "Route" },
    { "RouteStop",              "request",      "Presentation", "Logic",        nil },
    { "RouteStopped",           "result",       "Logic",        "Presentation", "Result",        "RouteStop" },
    { "QuestDetailShow",        "request",      "Presentation", "Logic",        "QuestRef" },
    { "QuestDetailShown",       "result",       "Logic",        "Presentation", "QuestDetail",   "QuestDetailShow" },
    { "QuestDetailHide",        "request",      "Presentation", "Logic",        nil },
    { "QuestDetailHidden",      "result",       "Logic",        "Presentation", "Result",        "QuestDetailHide" },
    { "TurnInAdd",              "request",      "Presentation", "Logic",        "QuestRef" },
    { "TurnInAdded",            "result",       "Logic",        "Presentation", "TurnInList",    "TurnInAdd" },
    { "TurnInRemove",           "request",      "Presentation", "Logic",        "QuestRef" },
    { "TurnInRemoved",          "result",       "Logic",        "Presentation", "TurnInList",    "TurnInRemove" },
    { "TurnInChanged",          "notification", "Logic",        "Presentation", "TurnInList" },
    { "QuestHide",              "request",      "Presentation", "Logic",        "QuestRef" },
    { "QuestUnhideAll",         "request",      "Presentation", "Logic",        nil },
    { "QuestHidden",            "result",       "Logic",        "Presentation", "HiddenList",    "QuestHide QuestUnhideAll" },
    { "SettingChange",          "request",      "Presentation", "Logic",        "Setting" },
    { "SettingChanged",         "result",       "Logic",        "Presentation", "Setting",       "SettingChange CommandRun" },
    { "NoticeRaised",           "notification", "Logic",        "Presentation", "Notice" },
    -- Logic and Data
    { "DataInit",               "request",      "Logic",        "Data",         nil },
    { "DataReady",              "result",       "Data",         "Logic",        "Result",        "DataInit" },
    { "QuestRead",              "request",      "Logic",        "Data",         "QuestRef" },
    { "QuestLoaded",            "result",       "Data",         "Logic",        "QuestData",     "QuestRead" },
    { "QuestDetailRead",        "request",      "Logic",        "Data",         "QuestRef" },
    { "QuestDetailLoaded",      "result",       "Data",         "Logic",        "QuestDetail",   "QuestDetailRead" },
    { "QuestLogRead",           "request",      "Logic",        "Data",         nil },
    { "QuestLogLoaded",         "result",       "Data",         "Logic",        "QuestLog",      "QuestLogRead" },
    { "QuestLogChanged",        "notification", "Data",         "Logic",        "QuestLog" },
    { "QuestAccepted",          "notification", "Data",         "Logic",        "QuestState" },
    { "QuestTurnedIn",          "notification", "Data",         "Logic",        "QuestState" },
    { "QuestRemoved",           "notification", "Data",         "Logic",        "QuestRef" },
    { "QuestTurnIn",            "request",      "Logic",        "Data",         "QuestRef" },
    { "QuestTurnedInByAddon",   "result",       "Data",         "Logic",        "QuestRef",      "QuestTurnIn" },
    { "PlayerRead",             "request",      "Logic",        "Data",         nil },
    { "PlayerLoaded",           "result",       "Data",         "Logic",        "Player",        "PlayerRead" },
    { "PlayerMoved",            "notification", "Data",         "Logic",        "Player" },
    { "PlayerMoveStarted",      "notification", "Data",         "Logic",        "Player" },
    { "PlayerMoveStopped",      "notification", "Data",         "Logic",        "Player" },
    { "PlayerChanged",          "notification", "Data",         "Logic",        "Player" },
    { "FlightChanged",          "notification", "Data",         "Logic",        "Player" },
    { "TaxiLearned",            "notification", "Data",         "Logic",        "Player" },
    { "DialogOpened",           "notification", "Data",         "Logic",        "Dialog" },
    { "RoadRead",               "request",      "Logic",        "Data",         "RoadQuery" },
    { "RoadLoaded",             "result",       "Data",         "Logic",        "Roads",         "RoadRead" },
    { "SettingsLoad",           "request",      "Logic",        "Data",         nil },
    { "SettingsLoaded",         "result",       "Data",         "Logic",        "SettingList",   "SettingsLoad" },
    { "SettingsSave",           "request",      "Logic",        "Data",         "SavedState" },
    { "SettingsSaved",          "result",       "Data",         "Logic",        "Result",        "SettingsSave" },
    { "HistorySave",            "request",      "Logic",        "Data",         "HistorySample" },
    { "SourceChanged",          "notification", "Data",         "Logic",        "SourceStatus" },
    -- Optimizer Data tier: quest facts, player state, rates, guide favor and the play log.
    { "QuestFactsRead",         "request",      "Logic",        "Data",         "QuestFactsQuery" },
    { "QuestFactsLoaded",       "result",       "Data",         "Logic",        "QuestFactsList", "QuestFactsRead" },
    { "PlayerStateRead",        "request",      "Logic",        "Data",         nil },
    { "PlayerStateLoaded",      "result",       "Data",         "Logic",        "PlayerState",   "PlayerStateRead" },
    { "RatesRead",              "request",      "Logic",        "Data",         "RateQuery" },
    { "RatesLoaded",            "result",       "Data",         "Logic",        "RateTable",     "RatesRead" },
    { "GuidePicksRead",         "request",      "Logic",        "Data",         "GuideFavorQuery" },
    { "GuidePicksLoaded",       "result",       "Data",         "Logic",        "GuideFavorList", "GuidePicksRead" },
    { "TelemetryRecorded",      "notification", "Data",         "Logic",        "SessionEvent" },
    { "PlayerDied",             "notification", "Data",         "Logic",        "SessionEvent" },
    { "PlayerRevived",          "notification", "Data",         "Logic",        "SessionEvent" },
    { "MobKilled",              "notification", "Data",         "Logic",        "SessionEvent" },
    { "ZoneEntered",            "notification", "Data",         "Logic",        "SessionEvent" },
    { "XpGained",               "notification", "Data",         "Logic",        "XpGain" },
    { "TravelLegSave",          "request",      "Logic",        "Data",         "TravelLeg" },
    { "PlanTelemetrySave",      "request",      "Logic",        "Data",         "PlanTelemetry" },
    -- Audit log: prediction against outcome, stored per character (measurement only).
    { "AuditSave",              "request",      "Logic",        "Data",         "AuditStore" },
    { "AuditRead",              "request",      "Logic",        "Data",         nil },
    { "AuditLoaded",            "result",       "Data",         "Logic",        "AuditStore",    "AuditRead" },
    -- Optimizer engine: the quests in reach the tracker offers today, nearest first.
    { "QuestCandidatesRead",    "request",      "Logic",        "Data",         "QuestCandidateQuery" },
    { "QuestCandidatesLoaded",  "result",       "Data",         "Logic",        "QuestCandidateList", "QuestCandidatesRead" },
}

for _, r in ipairs(rows) do
    local e = { name = r[1], type = r[2], from = r[3], to = r[4], payload = r[5], answers = {} }
    for request in (r[6] or ""):gmatch("%S+") do e.answers[#e.answers + 1] = request end
    Events.list[#Events.list + 1] = e
    Events.byName[e.name] = e
end

-- The request names a result answers, as a set.
function Events.Answers(result)
    local set = {}
    for _, name in ipairs((Events.byName[result] or {}).answers or {}) do set[name] = true end
    return set
end
