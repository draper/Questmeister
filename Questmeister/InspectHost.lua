-- Questmeister hosts the Addon Inspector library (Libs\AddonInspector).
-- Questmeister picks the first view and offers its live state. Inspection of
-- every addon stays mandatory; nothing here can switch it off.
local lib = AddonInspectorLib
if not lib then return end

lib:RegisterHost("Questmeister", {
    version = function() return Questmeister and Questmeister.Version and Questmeister.Version() end,
    settings = function()
        if type(QUESTMEISTER_DB) ~= "table" then return nil end
        QUESTMEISTER_DB.inspector = QUESTMEISTER_DB.inspector or {}
        return QUESTMEISTER_DB.inspector
    end,
    savedVariables = { "QUESTMEISTER_DB" },
    prefixes = { "Questmeister" },
    firstView = "overview",
    style = nil,
    state = function()
        local rows = {}
        local n = GetNumQuestLogEntries and select(2, GetNumQuestLogEntries())
        rows[#rows + 1] = { k = "Quests in log", v = tostring(n or "?") }
        rows[#rows + 1] = { k = "Current zone", v = (GetRealZoneText and GetRealZoneText()) or "?", t = "text" }
        local lanes = _G.QuestmeisterLanesFrame or _G.QuestmeisterLanes
        rows[#rows + 1] = { k = "Three Lanes shown", v = lanes and lanes:IsShown() or false, t = "bool" }
        local ls = _G.QuestmeisterLodestar
        rows[#rows + 1] = { k = "Lodestar shown", v = ls and ls:IsShown() or false, t = "bool" }
        rows[#rows + 1] = { k = "Questie loaded", v = (IsAddOnLoaded and IsAddOnLoaded("Questie")) and true or false, t = "bool" }
        return rows
    end,
})

-- Reuse a Questmeister texture for the reticle ring (no new texture file).
if lib.Style then lib.Style.ring = "Interface\\AddOns\\Questmeister\\media\\qm-ring.tga" end
