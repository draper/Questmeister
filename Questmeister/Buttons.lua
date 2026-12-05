-- Questmeister Buttons.lua (moved from GrokbotConnect.lua 0.6.10 lines 13001-13472; names changed and split edits listed in README).
local _, QM = ...
local NAV, asNumber, db, eliteQuestsShown, log, pcallVal = QM.NAV, QM.asNumber, QM.db, QM.eliteQuestsShown, QM.log, QM.pcallVal
local setEliteQuestsShown, toggleQuestLogFrame = QM.setEliteQuestsShown, QM.toggleQuestLogFrame

-- Options panel additions (second column). Called from registerOptionsPanel;
-- returns the refresh function for the panel's OnShow.
function NAV.BuildOptions(panel)
    local x, y = 330, -100
    local checks = {}
    local function head(text)
        local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        fs:SetPoint("TOPLEFT", x, y)
        fs:SetText(text)
        y = y - 24
    end
    local function check(key, label, onClick, read)
        local c = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
        c:SetWidth(26)
        c:SetHeight(26)
        c:SetPoint("TOPLEFT", x, y)
        local l = c.Text or c:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        if not c.Text then
            l:SetPoint("LEFT", c, "RIGHT", 4, 0)
        end
        l:SetText(label)
        c:SetScript("OnClick", function(self)
            local on = self:GetChecked() and true or false
            if onClick then
                onClick(on)
            else
                db().settings[key] = on
            end
            NAV.Queue("settings")
        end)
        c.gbcRead = read or function()
            return NAV.on(key)
        end
        checks[#checks + 1] = c
        y = y - 26
        return c
    end
    local function numBox(name, key, label, lo, hi)
        local l = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        l:SetPoint("TOPLEFT", x + 4, y - 4)
        l:SetText(label)
        local ok, box = pcall(CreateFrame, "EditBox", name, panel, "InputBoxTemplate")
        if not ok or not box then
            box = CreateFrame("EditBox", name, panel)
            box:SetFontObject(ChatFontNormal)
        end
        box:SetWidth(40)
        box:SetHeight(20)
        box:SetPoint("LEFT", l, "RIGHT", 10, 0)
        box:SetAutoFocus(false)
        if box.SetNumeric then
            box:SetNumeric(true)
        end
        box:SetMaxLetters(3)
        local function commit(self)
            local v = NAV.setNum(key, self:GetText(), lo, hi)
            self:SetText(tostring(v or NAV.num(key, lo, hi)))
            if key == "navPollSeconds" and NAV.pollRunning then
                NAV.StartPoll(true)
            end
        end
        box:SetScript("OnEnterPressed", function(self)
            commit(self)
            self:ClearFocus()
        end)
        box:SetScript("OnEditFocusLost", commit)
        box.gbcKey, box.gbcLo, box.gbcHi = key, lo, hi
        y = y - 26
        return box
    end
    head("Navigation and turn-ins")
    check("navMergedTrip", "Click quests to build one trip")
    check("navAutoAfterAccept", "Route to a new quest's objective")
    check("navNewPickupFirst", "New quest goes first (off: joins trip)")
    check("navAutoComplete", "Auto turn-in after you talk to the NPC")
    check("navReadout", "Show the trip readout")
    local poll = numBox("QuestmeisterNavPollBox", "navPollSeconds", "Re-check the log every (sec)", 10, 300)
    local radius = numBox("QuestmeisterNavRadiusBox", "navClusterYards", "Group turn-ins within (yards)", 5, 50)
    y = y - 6
    head("Turn-in strip")
    check("navAutoPick", "Auto-pick the best set", function(on)
        db().settings.navAutoPick = on
        if on then
            NAV.strip.manual = false
        end
    end)
    check("navTwoLevels", "Target two levels (next cap estimated)")
    y = y - 6
    head("Display")
    NAV.optElite = check("showEliteQuests", "Show elite quests", function(on)
        setEliteQuestsShown(on)
    end, function()
        return eliteQuestsShown()
    end)
    check("minimapHide", "Show the minimap button", function(on)
        db().settings.minimapHide = not on
        NAV.ApplyMinimapHide()
    end, function()
        return not NAV.on("minimapHide")
    end)
    check("lanesGlass", "Three Lanes glass fill (73 percent)", function(on)
        db().settings.lanesGlass = on
        if NAV.TL and NAV.TL.applyGlass then
            NAV.TL.applyGlass()
        end
    end)
    check("lodestar", "Lodestar panel under the minimap", function(on)
        db().settings.lodestar = on
        if NAV.LS and NAV.LS.sync then
            NAV.LS.sync()
        end
    end)
    local rowsBox = numBox("QuestmeisterLodestarRowsBox", "lodestarRows", "Lodestar rows (1 to 4)", 1, 4)
    return function()
        for _, c in ipairs(checks) do
            c:SetChecked(c.gbcRead() and true or false)
        end
        for _, b in ipairs({ poll, radius, rowsBox }) do
            b:SetText(tostring(NAV.num(b.gbcKey, b.gbcLo, b.gbcHi)))
        end
    end
end

function NAV.OpenOptions()
    local panel = rawget(_G, "QuestmeisterOptionsPanel")
    if not panel then
        return
    end
    if Settings and type(Settings.OpenToCategory) == "function" and panel.category then
        local id = panel.category.GetID and pcallVal(panel.category.GetID, panel.category)
        if pcall(Settings.OpenToCategory, id or panel.category) then
            return
        end
    end
    if type(InterfaceOptionsFrame_OpenToCategory) == "function" then
        pcall(InterfaceOptionsFrame_OpenToCategory, panel)
        pcall(InterfaceOptionsFrame_OpenToCategory, panel)
    end
end

-- Hide stock minimap chrome on a button that already shows Singularity Bang.
function NAV.StyleBrandButton(b)
    if not b then
        return
    end
    local ic = b.icon
    local n = b.GetNumRegions and b:GetNumRegions() or 0
    for i = 1, n do
        local r = select(i, b:GetRegions())
        if r and r.GetObjectType and r:GetObjectType() == "Texture" then
            local tex = r.GetTexture and r:GetTexture()
            local path = type(tex) == "string" and tex or ""
            if path:match("[Tt]racking[Bb]order") or path:match("[Mm]inimap%-[Bb]ackground") or path:match("UI%-Minimap%-Background") then
                r:Hide()
                r:SetTexture(nil)
            elseif r == ic or (not ic and r.GetDrawLayer and r:GetDrawLayer() == "ARTWORK") then
                ic = r
            end
        end
    end
    if ic then
        ic:ClearAllPoints()
        ic:SetAllPoints(b)
        ic:SetTexture(NAV.QM_MAP_ICON)
        if ic.SetTexCoord then
            ic:SetTexCoord(0, 1, 0, 1)
        end
        ic:Show()
    end
end

-- Minimap: LibDBIcon only if another addon already loaded it; otherwise a small
-- hand-rolled button. Nothing bundled. One icon only.
function NAV.MinimapClick(button)
    if button == "RightButton" then
        NAV.OpenOptions()
    else
        toggleQuestLogFrame()
    end
end

function NAV.MinimapTooltip(tt)
    if not tt then
        return
    end
    tt:AddLine("Questmeister")
    tt:AddLine("Left-click: Three Lanes (Pick Up, Questing, Turn In)", 1, 1, 1)
    tt:AddLine("Right-click: options", 1, 1, 1)
end

function NAV.ApplyMinimapHide()
    local hide = NAV.on("minimapHide")
    if NAV.dbicon then
        local s = db().settings
        if type(s.minimapLDB) == "table" then
            s.minimapLDB.hide = hide
        end
        pcall(hide and NAV.dbicon.Hide or NAV.dbicon.Show, NAV.dbicon, "Questmeister")
    elseif NAV.minimapBtn then
        if hide then
            NAV.minimapBtn:Hide()
        else
            NAV.minimapBtn:Show()
        end
    end
end

function NAV.placeMinimap()
    local b = NAV.minimapBtn
    if not (b and Minimap) then
        return
    end
    local a = math.rad(NAV.num("minimapAngle", 0, 360))
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * 80, math.sin(a) * 80)
end

function NAV.SetupMinimap()
    if NAV.minimapDone then
        return
    end
    NAV.minimapDone = true
    local LS = rawget(_G, "LibStub")
    local canLib = type(LS) == "table" and type(LS.GetLibrary) == "function"
    local ldb = canLib and pcallVal(LS.GetLibrary, LS, "LibDataBroker-1.1", true)
    local icon = canLib and pcallVal(LS.GetLibrary, LS, "LibDBIcon-1.0", true)
    if type(ldb) == "table" and type(icon) == "table" and type(ldb.NewDataObject) == "function" and type(icon.Register) == "function" then
        local s = db().settings
        if type(s.minimapLDB) ~= "table" then
            s.minimapLDB = { hide = NAV.on("minimapHide") }
        end
        local obj = pcallVal(ldb.NewDataObject, ldb, "Questmeister", {
            type = "launcher",
            text = "Questmeister",
            icon = NAV.QM_MAP_ICON,
            OnClick = function(_, button)
                NAV.MinimapClick(button)
            end,
            OnTooltipShow = function(tt)
                NAV.MinimapTooltip(tt)
            end,
        })
        if type(obj) == "table" and pcall(icon.Register, icon, "Questmeister", obj, s.minimapLDB) then
            NAV.dbicon = icon
            local btn
            if type(icon.GetMinimapButton) == "function" then
                btn = icon:GetMinimapButton("Questmeister")
            end
            if not btn then
                btn = rawget(_G, "LibDBIcon10_Questmeister")
            end
            if btn then
                NAV.StyleBrandButton(btn)
                if btn.HookScript then
                    pcall(btn.HookScript, btn, "OnShow", function(self)
                        NAV.StyleBrandButton(self)
                    end)
                end
            end
            NAV.ApplyMinimapHide()
            return
        end
    end
    if not Minimap then
        return
    end
    local b = CreateFrame("Button", "QuestmeisterMinimapButton", Minimap)
    b:SetWidth(31)
    b:SetHeight(31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    pcall(b.SetHighlightTexture, b, "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    -- The art has its own gold ring, so no stock disc or tracking ring: those would
    -- double up. The icon fills the 31 px button, same treatment as the world map.
    local ic = b:CreateTexture(nil, "ARTWORK")
    ic:SetAllPoints(b)
    ic:SetTexture(NAV.QM_MAP_ICON)
    b:SetScript("OnClick", function(_, button)
        NAV.MinimapClick(button)
    end)
    b:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            NAV.MinimapTooltip(GameTooltip)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    -- Drag: snaps to the cursor's angle on release (no OnUpdate).
    b:SetScript("OnDragStop", function()
        local mx, my = Minimap:GetCenter()
        local cx, cy = GetCursorPosition()
        local scale = Minimap:GetEffectiveScale()
        if mx and cx and scale and scale > 0 then
            local deg = math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
            db().settings.minimapAngle = math.floor(deg + 0.5)
            NAV.placeMinimap()
        end
    end)
    NAV.minimapBtn = b
    NAV.placeMinimap()
    NAV.ApplyMinimapHide()
end

-- World map button (0.6.4). Round, 32 px, a child of WorldMapFrame, placed in the
-- top-left button column just under Questie's world map button. A left click runs the
-- same quests function as /questmeister quests. Nothing is added to the minimap.
-- Questie is only read here: its button is looked up, never changed.
function NAV.QuestieMapButton()
    local q = type(Questie) == "table" and type(Questie.WorldMap) == "table" and Questie.WorldMap.Button
    if q and q.GetName then
        return q
    end
    -- Questie's map button is created by the Krowi button library and is named
    -- Krowi_WorldMapButtons<N>, where N depends on load order. Match it by Questie's own
    -- click handler instead of guessing N.
    if type(QuestieWorldMapButtonMixin) == "table" then
        for i = 1, 30 do
            local f = _G["Krowi_WorldMapButtons" .. i]
            if f and f.OnMouseDown == QuestieWorldMapButtonMixin.OnMouseDown then
                return f
            end
        end
    end
    return nil
end

function NAV.PlaceMapButton()
    local b = NAV.mapBtn
    if not b or not WorldMapFrame then
        return
    end
    b:ClearAllPoints()
    local q = NAV.QuestieMapButton()
    if q then
        b:SetPoint("TOP", q, "BOTTOM", 0, 0)
        NAV.mapBtnAnchor = q:GetName() or "Questie map button"
    else
        -- Same spot without Questie: the slot below the first two buttons in the column.
        local rel = WorldMapFrame.GetCanvasContainer and WorldMapFrame:GetCanvasContainer() or WorldMapFrame
        b:SetPoint("TOPLEFT", rel, "TOPLEFT", 3, -64)
        NAV.mapBtnAnchor = "fallback"
    end
end

function NAV.SetupMapButton(tries)
    if NAV.mapBtn then
        return
    end
    if not WorldMapFrame then
        tries = (tonumber(tries) or 0) + 1
        if tries <= 20 and C_Timer and C_Timer.After then
            C_Timer.After(2, function()
                pcall(NAV.SetupMapButton, tries)
            end)
        end
        return
    end
    local b = CreateFrame("Button", "QuestmeisterMapButton", WorldMapFrame)
    b:SetWidth(32)
    b:SetHeight(32)
    b:SetFrameStrata("HIGH")
    b:SetFrameLevel(WorldMapFrame:GetFrameLevel() + 50)
    b:RegisterForClicks("LeftButtonUp")
    pcall(b.SetHighlightTexture, b, "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    -- The art carries its own gold ring and transparent corners, so no extra disc or
    -- tracking ring here: the icon fills the whole 32 px button.
    local ic = b:CreateTexture(nil, "ARTWORK")
    ic:SetAllPoints(b)
    ic:SetTexture(NAV.QM_MAP_ICON)
    b:SetScript("OnClick", function()
        local ok, err = pcall(toggleQuestLogFrame)
        if not ok then
            log("map button error: " .. tostring(err))
        end
    end)
    b:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine("Questmeister")
            GameTooltip:AddLine("Click: open quests", 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    NAV.mapBtn = b
    NAV.PlaceMapButton()
    -- Questie may create its button after this runs, and the button column re-stacks when the
    -- map changes, so place again on every map show and map change.
    if WorldMapFrame.HookScript then
        pcall(WorldMapFrame.HookScript, WorldMapFrame, "OnShow", function()
            NAV.PlaceMapButton()
        end)
    end
    if hooksecurefunc and WorldMapFrame.OnMapChanged then
        pcall(hooksecurefunc, WorldMapFrame, "OnMapChanged", function()
            NAV.PlaceMapButton()
        end)
    end
end

NAV.events = CreateFrame("Frame")
for _, eventName in ipairs({
    "PLAYER_LOGIN", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "QUEST_LOG_UPDATE",
    "ZONE_CHANGED_NEW_AREA", "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
    "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_PROGRESS", "QUEST_COMPLETE",
}) do
    pcall(NAV.events.RegisterEvent, NAV.events, eventName)
end
NAV.events:SetScript("OnEvent", function(_, event, a, b)
    if event == "PLAYER_LOGIN" then
        pcall(NAV.SetupMinimap)
        pcall(NAV.SetupMapButton)
    elseif event == "QUEST_ACCEPTED" then
        -- Classic passes (log row, questID); newer clients pass (questID).
        local qid = asNumber(b) or asNumber(a)
        if qid then
            NAV.xpCache[qid] = nil
            NAV.OnAccepted(qid)
        end
        NAV.StartPoll(true)
        NAV.Queue("accept")
        if C_Timer and C_Timer.After then
            -- Questie fills a new quest's objective spawns a moment later.
            C_Timer.After(2, function()
                NAV.Queue("accept")
            end)
        end
    elseif event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED" then
        local qid = asNumber(a)
        if qid then
            NAV.sel[qid] = nil
            NAV.strip.checks[qid] = nil
            NAV.strip.how[qid] = nil
            NAV.xpCache[qid] = nil
        end
        NAV.Queue("turnin")
    elseif event == "QUEST_LOG_UPDATE" then
        if next(NAV.sel) ~= nil then
            NAV.Queue("log")
        end
    elseif event == "PLAYER_LEVEL_UP" then
        NAV.xpCache = {}
        NAV.Queue("level")
    elseif event == "PLAYER_XP_UPDATE" or event == "ZONE_CHANGED_NEW_AREA" then
        NAV.Queue("xp")
    elseif event == "PLAYER_REGEN_ENABLED" then
        if NAV.routePending then
            NAV.routedSig = nil
        end
        NAV.Queue("combat")
    elseif event == "PLAYER_REGEN_DISABLED" then
        if NAV.targetBtn then
            NAV.targetBtn:Hide()
        end
    elseif event == "GOSSIP_SHOW" then
        NAV.onGossip()
    elseif event == "QUEST_GREETING" then
        NAV.onGreeting()
    elseif event == "QUEST_PROGRESS" then
        NAV.onProgress()
    elseif event == "QUEST_COMPLETE" then
        NAV.onComplete()
    end
end)

Questmeister.Trip = function()
    return NAV.trip
end
Questmeister.ClearTrip = function()
    NAV.Clear()
end
Questmeister.OpenOptions = function()
    NAV.OpenOptions()
end
