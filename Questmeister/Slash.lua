-- Questmeister Slash.lua (new in the split).
local _, QM = ...
local ADDON_NAME, INTEGRATION_DEFAULTS, INTEGRATION_LABELS, NAV, QuestieFeedAdapter, ZF = QM.ADDON_NAME, QM.INTEGRATION_DEFAULTS, QM.INTEGRATION_LABELS, QM.NAV, QM.QuestieFeedAdapter, QM.ZF
local db, eliteQuestsShown, log, printQuestZoneLog, selectQuestPick = QM.db, QM.eliteQuestsShown, QM.log, QM.printQuestZoneLog, QM.selectQuestPick
local setEliteQuestsShown, settingOn, toggleQuestLogFrame, toggleQuestPickFrame = QM.setEliteQuestsShown, QM.settingOn, QM.toggleQuestLogFrame, QM.toggleQuestPickFrame

-- Questmeister options page, slash commands and start-up.
-- Slash branches are the optimizer branches of Grokbot Connect 0.6.10's /grokbotconnect,
-- renamed to /questmeister, plus verbose and picker. Macro convention: the Questmeister
-- prefix goes only in macro names (for example "QM Quests"); macro text calls the real
-- command (/questmeister quests). Questmeister never creates or edits macros itself.

local P = "|cff88ccffQuestmeister|r "

local optionsRegistered = false
local function registerOptionsPanel()
    if optionsRegistered then
        return
    end
    if not CreateFrame then
        return
    end

    local panel = CreateFrame("Frame", "QuestmeisterOptionsPanel")
    panel.name = "Questmeister"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Questmeister")

    local verLine = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    verLine:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    verLine:SetText("Version " .. tostring(Questmeister.Version()))

    local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    note:SetPoint("TOPLEFT", verLine, "BOTTOMLEFT", 0, -8)
    note:SetPoint("RIGHT", -16, 0)
    note:SetJustifyH("LEFT")
    note:SetText("Quest ranking, Three Lanes and the route picker. The ranking baseline is always on. Details: /questmeister feed why <questID>.")

    local y = -100
    local checks = {}
    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    sub:SetPoint("TOPLEFT", 16, y)
    sub:SetText("Integrations")
    y = y - 26
    for _, spec in ipairs(INTEGRATION_LABELS) do
        local check = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
        check:SetSize(26, 26)
        check:SetPoint("TOPLEFT", 16, y)
        check.settingKey = spec.key
        local label = check.Text or check:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        if not check.Text then
            label:SetPoint("LEFT", check, "RIGHT", 4, 0)
        end
        label:SetText(spec.label)
        check:SetScript("OnClick", function(self)
            db().settings[self.settingKey] = self:GetChecked() and true or false
            log(self.settingKey .. " = " .. tostring(settingOn(self.settingKey, false)))
            if self.settingKey == "includeDungeonQuests" then
                if type(Questmeister.RefreshQuestPickList) == "function" then
                    Questmeister.RefreshQuestPickList()
                end
            end
        end)
        checks[#checks + 1] = check
        y = y - 28
    end

    local navRefresh
    if type(NAV.BuildOptions) == "function" then
        local okNav, fn = pcall(NAV.BuildOptions, panel)
        if okNav and type(fn) == "function" then
            navRefresh = fn
        else
            log("navigation options not built: " .. tostring(fn))
        end
    end
    local pickRefresh
    if type(NAV.PK) == "table" and type(NAV.PK.BuildOptions) == "function" then
        local okPk, fn = pcall(NAV.PK.BuildOptions, panel, 16, y - 10)
        if okPk and type(fn) == "function" then
            pickRefresh = fn
        else
            log("picker options not built: " .. tostring(fn))
        end
    end

    panel:SetScript("OnShow", function()
        db()
        if navRefresh then
            pcall(navRefresh)
        end
        if pickRefresh then
            pcall(pickRefresh)
        end
        for _, check in ipairs(checks) do
            check:SetChecked(settingOn(check.settingKey, INTEGRATION_DEFAULTS[check.settingKey]))
        end
    end)

    local modern = Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory
    if modern then
        local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, "Questmeister")
        if ok and category then
            local added = pcall(Settings.RegisterAddOnCategory, category)
            if added then
                optionsRegistered = true
                panel.category = category
                return
            end
        end
    end
    if type(InterfaceOptions_AddCategory) == "function" then
        local ok = pcall(InterfaceOptions_AddCategory, panel)
        if ok then
            optionsRegistered = true
        end
    end
end

function Questmeister.ToggleMain(show)
    if NAV.TL and NAV.TL.toggle then
        NAV.TL.toggle(show)
        -- Keep the Q glyph in step when a key or slash uses this function.
        if NAV.LS and NAV.LS.syncToggle then
            NAV.LS.syncToggle()
        end
        return NAV.TL.shown and NAV.TL.shown() or false
    end
    return false
end

function Questmeister_ToggleMain(show)
    return Questmeister.ToggleMain(show)
end

SLASH_QUESTMEISTER1 = "/questmeister"
SLASH_QUESTMEISTER2 = "/qm"
SlashCmdList.QUESTMEISTER = function(msg)
    msg = string.lower(strtrim(msg or ""))
    local store = db()
    if msg == "verbose" or msg == "verbose on" then
        store.settings.verbose = true
        print(P .. "verbose logging on")
    elseif msg == "verbose off" then
        store.settings.verbose = false
        print(P .. "verbose logging off")
    elseif msg == "picks" or msg == "list" then
        toggleQuestPickFrame()
        if NAV.TL and NAV.TL.wrapPickButtons then
            NAV.TL.wrapPickButtons()   -- 0.2.7.4: shift + left click on a row shows the quest text
        end
    elseif msg == "quests elites on" or msg == "quest elites on" or msg == "elites on" then
        setEliteQuestsShown(true)
        print(P .. "elite quests shown on the zone-grouped log (listed last in each zone)")
    elseif msg == "quests elites off" or msg == "quest elites off" or msg == "elites off" then
        setEliteQuestsShown(false)
        print(P .. "elite quests hidden on the zone-grouped log (default)")
    elseif msg == "quests elites" or msg == "quest elites" or msg == "elites" then
        local on = not eliteQuestsShown()
        setEliteQuestsShown(on)
        if on then
            print(P .. "elite quests shown on the zone-grouped log (listed last in each zone)")
        else
            print(P .. "elite quests hidden on the zone-grouped log (default)")
        end
    elseif msg == "toggle" or msg == "quests toggle" then
        Questmeister.ToggleMain()
    elseif msg == "quests" or msg == "quest" or msg == "log" or msg == "questlog" or msg == "lanes" then
        toggleQuestLogFrame()
    elseif msg == "quests old" or msg == "oldlist" then
        Questmeister.ShowOldQuestList()
    elseif msg == "quests print" or msg == "quest print" or msg == "log print" or msg == "questlog print" then
        printQuestZoneLog()
    elseif msg == "feed" or msg == "zonefeed" or msg == "feed print" then
        ZF.printZoneFeed()
    elseif msg == "feed on" or msg == "feed off" then
        -- Kept from Grokbot Connect 0.6.10 unchanged. Open decision: the mandatory
        -- baseline says the feed has no off switch; this command predates that rule.
        store.settings.zoneFeed = (msg == "feed on")
        ZF.zoneFeedCache.signature = nil
        print(P .. "Zone Feed " .. ((msg == "feed on") and "on" or "off") .. " on the zone-grouped quest log")
        Questmeister.RefreshQuestLog()
    elseif msg:match("^feed %d+$") then
        Questmeister.RouteZoneFeedPick(tonumber(msg:match("%d+")))
    elseif msg:match("^feed why") then
        ZF.zoneFeedExplain(tonumber(strtrim((msg:gsub("^feed why", "", 1)))))
    elseif msg == "feed status" then
        local st, why = QuestieFeedAdapter.Status()
        local c = ZF.zoneFeedCache
        print(string.format(P .. "Zone Feed %s, Questie %s%s, catalog %s",
            ZF.zoneFeedOn() and "on" or "off", st, why and (" (" .. why .. ")") or "",
            c.catalog and (tostring(#c.catalog) .. " quests from " .. tostring(c.catalogSource)) or (c.building and "building" or "not built")))
    elseif msg == "goal" or msg == "goal xp" then
        if msg == "goal xp" then
            store.settings.zoneFeedGoal = "xp"
            store.settings.zoneFeedGoalFaction = nil
            ZF.zoneFeedCache.signature = nil
            Questmeister.RefreshQuestLog()
        end
        local g, fid = ZF.zoneFeedGoal()
        print(P .. "Zone Feed hunting goal: " .. (g == "rep" and ("reputation with " .. tostring(ZF.zoneFeedFactionName(fid))) or "XP") .. ". Set with /questmeister goal xp or goal rep <faction name or ID>.")
    elseif msg:match("^goal rep") then
        local want = strtrim((msg:gsub("^goal rep", "", 1)))
        local fid, fname = ZF.zoneFeedFactionByName(want)
        if fid then
            store.settings.zoneFeedGoal = "rep"
            store.settings.zoneFeedGoalFaction = fid
            ZF.zoneFeedCache.signature = nil
            print(P .. "Zone Feed now hunts reputation with " .. tostring(fname or ZF.zoneFeedFactionName(fid)) .. ".")
            Questmeister.RefreshQuestLog()
        else
            print(P .. "no faction matches '" .. tostring(want) .. "'. Use a name from your reputation panel or a faction ID.")
        end
    elseif msg == "picker" or msg == "picker status" then
        print(P .. "route picker " .. (NAV.on("pickerMode") and "on" or "off") .. ", up to " .. tostring(NAV.num("pickerRoutes", 1, 5)) .. " routes. /questmeister picker on | off | routes <1-5> | clear")
    elseif msg == "picker on" or msg == "picker off" then
        store.settings.pickerMode = (msg == "picker on")
        if msg == "picker off" then
            NAV.PK.Clear()
        end
        print(P .. "route picker " .. ((msg == "picker on") and "on: a quest click draws routes to choose from" or "off: a quest click joins the merged trip (0.6.10 behavior)"))
    elseif msg:match("^picker routes") then
        local v = NAV.setNum("pickerRoutes", strtrim((msg:gsub("^picker routes", "", 1))), 1, 5)
        print(P .. "route picker draws up to " .. tostring(v or NAV.num("pickerRoutes", 1, 5)) .. " routes")
    elseif msg == "picker clear" then
        NAV.PK.Clear()
        print(P .. "route picker cleared")
    elseif msg == "navdebug" then
        NAV.PK.Debug()
    elseif msg == "nav" or msg:match("^nav ") then
        NAV.G.Command(strtrim((msg:gsub("^nav", "", 1))))
    elseif msg == "navrec" or msg:match("^navrec ") then
        NAV.G.RecordCommand(strtrim((msg:gsub("^navrec", "", 1))))
    elseif msg == "npcs" or msg:match("^npcs ") then
        NAV.G.NpcCommand(strtrim((msg:gsub("^npcs", "", 1))))
    elseif msg == "navmark" or msg:match("^navmark ") then
        local label = strtrim((msg:gsub("^navmark", "", 1)))
        local ok = NAV.G.record("mark", label ~= "" and label or nil)
        print(P .. (ok and ("marked this spot" .. (label ~= "" and (": " .. label) or "") .. " (" .. #NAV.G.rec().pts .. " road points)") or "could not mark: position unknown"))
    elseif msg:match("^quest") then
        local rest = strtrim((msg:gsub("^quest", "", 1)))
        local n = tonumber(rest)
        if n then
            toggleQuestPickFrame(true)
            if NAV.TL and NAV.TL.wrapPickButtons then
                NAV.TL.wrapPickButtons()
            end
            selectQuestPick(n)
        else
            print(P .. "/questmeister quests shows Three Lanes (quest is an alias). /questmeister quests elites shows or hides elite quests. /questmeister quest N selects a Lakeshire pick-list row and routes to its giver. /questmeister picks or list opens the pick list.")
        end
    elseif msg == "trip" or msg == "trip print" then
        NAV.Recalc("print")
        NAV.PrintTrip()
    elseif msg == "trip clear" then
        NAV.readoutForced = nil
        NAV.Clear()
        NAV.PK.Clear()
    elseif msg == "trip reroute" then
        NAV.routedSig = nil
        NAV.Recalc("reroute")
    elseif msg == "trip show" then
        NAV.readoutHidden = false
        NAV.readoutForced = true
        NAV.UpdateReadout()
    elseif msg == "strip" then
        NAV.PrintStrip()
    elseif msg == "times" or msg == "time" then
        NAV.QT.Print()
    elseif msg == "options" or msg == "settings" then
        NAV.OpenOptions()
    elseif msg == "minimap" or msg == "minimap on" or msg == "minimap off" then
        local hide
        if msg == "minimap" then
            hide = not NAV.on("minimapHide")
        else
            hide = (msg == "minimap off")
        end
        store.settings.minimapHide = hide
        pcall(NAV.SetupMinimap)
        NAV.ApplyMinimapHide()
        print(P .. "minimap button " .. (hide and "hidden" or "shown"))
    elseif msg == "routebar" or msg == "routebar on" or msg == "routebar off" then
        local on
        if msg == "routebar" then
            on = not NAV.on("routeBar")
        else
            on = (msg == "routebar on")
        end
        store.settings.routeBar = on
        if NAV.Bar then
            if on and NAV.Bar.idle then
                NAV.Bar.idle()
            elseif NAV.Bar.dismiss then
                NAV.Bar.dismiss()
            end
        end
        print(P .. "route bar " .. (on and "on (hidden while Lodestar is on)" or "off"))
    elseif msg == "lodestar" or msg == "lodestar on" or msg == "lodestar off" then
        local on
        if msg == "lodestar" then
            on = not NAV.on("lodestar")
        else
            on = (msg == "lodestar on")
        end
        store.settings.lodestar = on
        if NAV.LS and NAV.LS.sync then
            NAV.LS.sync()
        end
        if NAV.Bar then
            if NAV.Bar.last and NAV.Bar.Update then
                NAV.Bar.Update(NAV.Bar.last)
            elseif on and NAV.Bar.frame then
                NAV.Bar.frame:Hide()
            elseif (not on) and NAV.Bar.idle then
                NAV.Bar.idle()
            end
        end
        print(P .. "Lodestar panel " .. (on and "on (under the minimap)" or "off"))
    elseif msg == "scale" or msg:match("^scale ") then
        local arg = strtrim((msg:gsub("^scale", "", 1)))
        if arg == "" then
            print(P .. "panel scale is " .. tostring(QM.getScale()) .. " (saved on this computer). /questmeister scale <0.5 to 1.5, or 50 to 150 percent> | scale reset. Example: /questmeister scale 0.75")
        elseif arg == "reset" or arg == "default" then
            QM.resetScale()
            print(P .. "panel scale back to 1.0")
        else
            local n, clamped = QM.setScale(arg)
            if n then
                print(P .. "panel scale set to " .. tostring(n) .. (clamped and " (held to the 0.5 to 1.5 range)" or "") .. ", saved on this computer")
            else
                print(P .. "scale needs a number from 0.5 to 1.5 (or 50 to 150 percent), or reset. Example: /questmeister scale 0.75")
            end
        end
    elseif msg == "about" then
        if Questmeister.OpenAbout then
            Questmeister.OpenAbout()
        end
    elseif msg == "version" or msg == "status" then
        local m = store.migratedFromGrokbotConnect
        print(P .. "version " .. tostring(Questmeister.Version()) .. ", picker " .. (NAV.on("pickerMode") and "on" or "off")
            .. ", settings copied from Grokbot Connect: " .. (type(m) == "table" and (tostring(m.copied) .. " values") or "not yet"))
    else
        print(P .. "/questmeister quests (Three Lanes) | toggle | about | routebar [on|off] | quests old | quests print | quests elites | quest N | picks | list | feed | feed N | feed why <questID> | feed status | goal xp | goal rep <faction> | picker [on|off|routes N|clear] | navdebug | nav [status|refresh|replan|stop|on|off|arrow on|arrow off|roads on|roads off|flights on|flights off|bar panel|minimap|top|popup on|popup off|minimap on|minimap off|minimap inside on|off|auto | pulse on|pulse off] | navrec [on|off|clear] | navmark [label] | npcs [N|clear] | trip | trip clear | trip reroute | trip show | strip | times | options | minimap [on|off] | lodestar [on|off] | scale [0.5-1.5|reset] | status | verbose | verbose off")
    end
end

SLASH_QUESTMEISTERTGL1 = "/qmt"
SlashCmdList.QUESTMEISTERTGL = function()
    Questmeister.ToggleMain()
end

-- One chat notice per session if Questie or QuestieDB is off. Not written to
-- saved vars. Chat only: never put text at the top of the screen.
local questieNoticeShown = false
local QUESTIE_OFF_MSG = "Questie is off on this character, so quest suggestions are unavailable. Turn on Questie and QuestieDB at the character select AddOns list. Holiday and event quests such as the Darkmoon Faire are left out of the pick-up list by design."

local function addonIsLoaded(name)
    local meta = C_AddOns
    if type(meta) == "table" and type(meta.IsAddOnLoaded) == "function" then
        local ok, loaded = pcall(meta.IsAddOnLoaded, name)
        if ok then
            return loaded and true or false
        end
    end
    if type(IsAddOnLoaded) == "function" then
        local ok, loaded = pcall(IsAddOnLoaded, name)
        if ok then
            return loaded and true or false
        end
    end
    return nil
end

function Questmeister.TellIfQuestieMissing()
    if questieNoticeShown then
        return false
    end
    local st
    if QuestieFeedAdapter and type(QuestieFeedAdapter.Status) == "function" then
        st = QuestieFeedAdapter.Status()
    end
    if st == "ok" or st == "loading" or st == "outdated" then
        return false
    end
    local q = addonIsLoaded("Questie")
    local qdb = addonIsLoaded("QuestieDB")
    if q == true and qdb == true then
        return false
    end
    local absent = (st == "missing") or (q == false) or (qdb == false)
    if not absent then
        return false
    end
    questieNoticeShown = true
    print(P .. QUESTIE_OFF_MSG)
    return true
end

function Questmeister.ResetQuestieNotice()
    questieNoticeShown = false
end

Questmeister.QUESTIE_OFF_MSG = QUESTIE_OFF_MSG

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
local addonReady = false
local loginReady = false
local noticeQueued = false

local function queueQuestieNotice()
    if noticeQueued or not addonReady or not loginReady then
        return
    end
    noticeQueued = true
    local function go()
        Questmeister.TellIfQuestieMissing()
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.8, go)
    else
        go()
    end
end

boot:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" and name == ADDON_NAME then
        db()
        registerOptionsPanel()
        -- Always start with the main list hidden. mainShown is stored on toggle
        -- but is not restored at login. Lodestar is the always-on control; the
        -- thin route bar stays hidden unless routeBar is on and Lodestar is off.
        local function bootUI()
            if QM.applyScale then
                QM.applyScale()
            end
            if NAV.TL and NAV.TL.toggle then
                NAV.TL.toggle(false)
            end
            if NAV.Bar and NAV.Bar.dismiss then
                NAV.Bar.dismiss()
            end
            if NAV.LS and NAV.LS.sync then
                NAV.LS.sync()
            end
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(0.2, bootUI)
        else
            bootUI()
        end
        addonReady = true
        queueQuestieNotice()
    elseif event == "PLAYER_LOGIN" then
        loginReady = true
        queueQuestieNotice()
    end
end)

registerOptionsPanel()
