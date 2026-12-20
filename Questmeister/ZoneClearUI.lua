-- Questmeister ZoneClearUI.lua: the zone-header "Clear..." button and the Smart zone clear review panel.
-- Look follows the approved Item 15 mockup. Engine: ZoneClear.lua (verdicts, one abandon per click).
--   UI.attach(row, zone)  puts the "Clear..." button flush right on a Questing zone header row.
--                         zone = { label = "Duskwood", current = true, list = { quest log rows } }
--   UI.open(label, quests) builds a review session and shows the panel. Nothing is abandoned on open.
-- The panel never abandons more than one quest per click, and the abandon button is disabled in combat
-- (PLAYER_REGEN_DISABLED / PLAYER_REGEN_ENABLED keep it current, selection and progress are kept).
local _, QM = ...
local NAV = QM.NAV
local ZC = QM.ZoneClear

local UI = {}
QM.ZoneClearUI = UI

UI.NAME = "QuestmeisterZoneClearPanel"
UI.STRATA = "FULLSCREEN_DIALOG"
UI.FONT = "Fonts\\ARIALN.TTF"
UI.W = 560
UI.ROW_H = 40
UI.ROW_GAP = 3
UI.SECTION_H = 20
UI.VIEW_MAX = 300           -- tallest the list gets before it scrolls
UI.HEAD_H = 92              -- title, subtitle, column labels
UI.FOOT_H = 84              -- summary, buttons, caption
UI.DIM = 0.5                -- Clear... on a zone the player is not in
UI.LOCK_ALPHA = 0.42        -- abandon button in combat

-- Mockup tokens (#RRGGBB as 0..1).
local function hex(h)
    return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 }
end
UI.C = {
    rim = hex("87CCFF"), navy = hex("080E1A"), raised = hex("0B1730"), well = hex("040812"),
    text = hex("EAF6FF"), text2 = hex("A9C0D6"), muted = hex("7590AC"), lockRim = hex("3A4C66"),
    keep = hex("47D18C"), call = hex("A58BFF"), drop = hex("FF4A4A"),
    crimsonTop = hex("4A0D18"), crimsonBottom = hex("32080F"),
}
local C = UI.C
UI.VERDICT_COLOR = { Keep = C.keep, ["Your call"] = C.call, Drop = C.drop }
UI.VERDICT_TEXT = { Keep = "KEEP", ["Your call"] = "YOUR CALL", Drop = "DROP" }
UI.SECTION_TEXT = { Drop = "DROP", ["Your call"] = "YOUR CALL", Keep = "KEEP" }
UI.SECTION_STATE = { Drop = "PRE-SELECTED", ["Your call"] = "NOT SELECTED", Keep = "NOT SELECTED" }
UI.ORDER = { "Drop", "Your call", "Keep" }
UI.WARN_ICON = "Interface\\DialogFrame\\DialogAlertIcon"
UI.CHECK_TEX = "Interface\\Buttons\\UI-CheckBox-Check"

local DOT = "\194\183"
local ARROW = "\226\134\146"
local DASH = "\226\128\148"
UI.CAPTION = "One abandon per click " .. DASH .. " button counts down (2 " .. ARROW .. " 1 " .. ARROW .. " Done)"
UI.COMBAT_TEXT = "Disabled in combat " .. DASH .. " wait until combat ends"
UI.SUBTITLE = "Review verdicts before abandoning. Nothing drops on open."

local function backdrop(f, bg, a, edge, ea, size)
    local T = NAV and NAV.TL
    if T and T.bd then
        T.bd(f, bg[1], bg[2], bg[3], a or 1, edge and edge[1] or 0, edge and edge[2] or 0, edge and edge[3] or 0, edge and (ea or 1) or 0, size)
    end
end

local function newFrame(kind, parent)
    return CreateFrame(kind, nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
end

local function text(parent, size, col, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if not pcall(fs.SetFont, fs, UI.FONT, size or 11, "") and GameFontHighlightSmall then
        pcall(fs.SetFontObject, fs, GameFontHighlightSmall)
    end
    if col then
        fs:SetTextColor(col[1], col[2], col[3])
    end
    fs:SetJustifyH(justify or "LEFT")
    if fs.SetWordWrap then
        fs:SetWordWrap(false)
    end
    return fs
end

-- ===== Clear... button on a zone header =====

local function paintClear(btn, hover)
    local dim = btn.qmDim
    if hover then
        backdrop(btn, C.raised, 1, C.rim, 1)
        btn.label:SetTextColor(C.text[1], C.text[2], C.text[3])
        btn:SetAlpha(1)
    else
        backdrop(btn, C.well, 0.6, C.muted, 0.7)
        btn.label:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
        btn:SetAlpha(dim and UI.DIM or 1)
    end
end

function UI.clearButton(row)
    local btn = row.qmClear
    if btn then
        return btn
    end
    btn = newFrame("Button", row)
    btn:SetWidth(46)
    btn:SetHeight(16)
    btn:RegisterForClicks("LeftButtonUp")
    btn.label = text(btn, 10, C.muted, "CENTER")
    btn.label:SetPoint("CENTER", btn, "CENTER", 0, 0)
    btn.label:SetText("Clear" .. "\226\128\166")
    btn:SetScript("OnEnter", function(self)
        paintClear(self, true)
        if GameTooltip and GameTooltip.SetOwner then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Review this zone's quests and pick which to abandon. Nothing is abandoned until you confirm, one quest per click.", 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        paintClear(self, false)
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    btn:SetScript("OnClick", function(self)
        local z = self.qmZone
        if z then
            UI.open(z.label, z.list)
        end
    end)
    row.qmClear = btn
    return btn
end

-- Puts the button flush right on a zone header row and moves the count text to its left.
function UI.attach(row, zone)
    if not (row and zone) then
        return nil
    end
    local btn = UI.clearButton(row)
    btn.qmZone = { label = zone.label, list = zone.list }
    btn.qmDim = not zone.current
    btn:ClearAllPoints()
    btn:SetPoint("RIGHT", row, "RIGHT", -3, 0)
    paintClear(btn, false)
    btn:Show()
    if row.info then
        row.info:ClearAllPoints()
        row.info:SetPoint("RIGHT", btn, "LEFT", -5, 0)
    end
    return btn
end

function UI.detach(row)
    if row and row.qmClear then
        row.qmClear:Hide()
        row.qmClear.qmZone = nil
    end
end

-- ===== Review panel =====

local function makeButton(parent, w, h, label)
    local b = newFrame("Button", parent)
    b:SetWidth(w)
    b:SetHeight(h)
    b:RegisterForClicks("LeftButtonUp")
    b.label = text(b, 12, C.text, "CENTER")
    b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.label:SetText(label or "")
    b.qmEnabled = true
    return b
end

local function setEnabled(b, on)
    b.qmEnabled = on and true or false
    if b.SetEnabled then pcall(b.SetEnabled, b, on and true or false) end
end

local function makeRow(content)
    local r = newFrame("Frame", content)
    r:SetHeight(UI.ROW_H)
    backdrop(r, C.well, 1, C.raised, 1)
    r.accent = r:CreateTexture(nil, "OVERLAY")
    r.accent:SetWidth(3)
    r.accent:SetColorTexture(C.drop[1], C.drop[2], C.drop[3], 1)
    r.accent:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
    r.accent:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
    r.accent:Hide()
    r.box = newFrame("Button", r)
    r.box:SetWidth(16)
    r.box:SetHeight(16)
    r.box:SetPoint("LEFT", r, "LEFT", 8, 0)
    r.box:RegisterForClicks("LeftButtonUp")
    if r.box.SetHitRectInsets then r.box:SetHitRectInsets(-6, -6, -8, -8) end
    r.box.tick = r.box:CreateTexture(nil, "OVERLAY")
    r.box.tick:SetTexture(UI.CHECK_TEX)
    r.box.tick:SetPoint("CENTER", r.box, "CENTER", 0, 0)
    r.box.tick:SetWidth(18)
    r.box.tick:SetHeight(18)
    r.box.tick:Hide()
    r.lvl = newFrame("Frame", r)
    r.lvl:SetWidth(26)
    r.lvl:SetHeight(18)
    r.lvl:SetPoint("LEFT", r.box, "RIGHT", 10, 0)
    backdrop(r.lvl, C.navy, 1, C.muted, 0.8)
    r.lvl.text = text(r.lvl, 11, C.text, "CENTER")
    r.lvl.text:SetPoint("CENTER", r.lvl, "CENTER", 0, 0)
    r.pill = newFrame("Frame", r)
    r.pill:SetWidth(78)
    r.pill:SetHeight(18)
    r.pill:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r.pill.text = text(r.pill, 10, C.text, "CENTER")
    r.pill.text:SetPoint("CENTER", r.pill, "CENTER", 0, 0)
    r.tag = text(r, 10, C.drop, "RIGHT")
    r.tag:SetPoint("RIGHT", r, "RIGHT", -10, 0)
    r.tag:Hide()
    r.name = text(r, 12, C.text, "LEFT")
    r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 70, -7)
    r.name:SetPoint("RIGHT", r.pill, "LEFT", -8, 0)
    r.reason = text(r, 10, C.text2, "LEFT")
    r.reason:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
    r.reason:SetPoint("RIGHT", r.pill, "LEFT", -8, 0)
    r.warn = newFrame("Frame", r)
    r.warn:SetHeight(14)
    r.warn:SetWidth(88)
    r.warn.icon = r.warn:CreateTexture(nil, "OVERLAY")
    r.warn.icon:SetTexture(UI.WARN_ICON)
    r.warn.icon:SetWidth(11)
    r.warn.icon:SetHeight(11)
    r.warn.icon:SetPoint("LEFT", r.warn, "LEFT", 3, 0)
    r.warn.text = text(r.warn, 9, C.drop, "LEFT")
    r.warn.text:SetPoint("LEFT", r.warn.icon, "RIGHT", 3, 0)
    r.warn.text:SetText("IRREVERSIBLE")
    backdrop(r.warn, C.crimsonBottom, 1, C.drop, 1)
    r.warn:Hide()
    r.strike = r:CreateTexture(nil, "OVERLAY")
    r.strike:SetHeight(1)
    r.strike:SetColorTexture(C.muted[1], C.muted[2], C.muted[3], 1)
    r.strike:Hide()
    return r
end

local function makeSection(content)
    local fs = text(content, 10, C.muted, "LEFT")
    return fs
end

function UI.build()
    if UI.frame then
        return UI.frame
    end
    local f = newFrame("Frame", UIParent)
    if f.SetFrameStrata then f:SetFrameStrata(UI.STRATA) end
    f:SetWidth(UI.W)
    f:SetHeight(UI.HEAD_H + 140 + UI.FOOT_H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    f:EnableMouse(true)
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    UI.frameName = UI.NAME
    if QM.ApplyNeonChrome then
        QM.ApplyNeonChrome(f, { fill = "solid", state = "idle" })
    else
        backdrop(f, C.navy, 0.98, C.rim, 1)
    end
    f.title = text(f, 17, C.text, "LEFT")
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -14)
    f.count = text(f, 15, C.muted, "LEFT")
    f.count:SetPoint("LEFT", f.title, "RIGHT", 6, 0)
    f.sub = text(f, 11, C.text2, "LEFT")
    f.sub:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -38)
    f.sub:SetText(UI.SUBTITLE)
    f.close = makeButton(f, 22, 22, "\195\151")
    f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -12)
    backdrop(f.close, C.navy, 1, C.muted, 0.8)
    f.close:SetScript("OnClick", function() UI.close() end)
    f.colLvl = text(f, 9, C.muted, "LEFT")
    f.colLvl:SetPoint("TOPLEFT", f, "TOPLEFT", 40, -68)
    f.colLvl:SetText("LVL")
    f.colQuest = text(f, 9, C.muted, "LEFT")
    f.colQuest:SetPoint("TOPLEFT", f, "TOPLEFT", 80, -68)
    f.colQuest:SetText("QUEST " .. DOT .. " REASON")
    f.colVerdict = text(f, 9, C.muted, "RIGHT")
    f.colVerdict:SetPoint("TOPRIGHT", f, "TOPRIGHT", -26, -68)
    f.colVerdict:SetText("VERDICT")
    -- Scrolling list.
    f.scroll = CreateFrame("ScrollFrame", nil, f)
    f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -(UI.HEAD_H - 4))
    f.scroll:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -(UI.HEAD_H - 4))
    f.scroll:SetHeight(140)
    f.content = CreateFrame("Frame", nil, f.scroll)
    f.content:SetWidth(UI.W - 24)
    f.content:SetHeight(140)
    f.scroll:SetScrollChild(f.content)
    if f.scroll.EnableMouseWheel then f.scroll:EnableMouseWheel(true) end
    f.scroll:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetVerticalScroll() or 0
        local range = self:GetVerticalScrollRange() or 0
        local nxt = cur - delta * (UI.ROW_H + UI.ROW_GAP)
        if nxt < 0 then nxt = 0 end
        if nxt > range then nxt = range end
        self:SetVerticalScroll(nxt)
    end)
    f.rows, f.sections = {}, {}
    -- Footer.
    f.status = text(f, 11, C.text2, "LEFT")
    f.status:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 46)
    f.status:SetWidth(250)
    f.cancel = makeButton(f, 80, 28, "Cancel")
    f.cancel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -178, 34)
    backdrop(f.cancel, C.raised, 1, C.rim, 0.7)
    f.cancel:SetScript("OnClick", function() UI.close() end)
    f.go = makeButton(f, 154, 28, "Abandon 0 quests")
    f.go:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 34)
    f.go:SetScript("OnClick", function() UI.click() end)
    f.go:SetScript("OnEnter", function(self)
        if self.qmEnabled and self.qmGoRim then
            backdrop(self, C.crimsonTop, 1, C.drop, 1)
        end
    end)
    f.go:SetScript("OnLeave", function() UI.paintButtons() end)
    f.caption = text(f, 9, C.muted, "RIGHT")
    f.caption:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 14)
    f.caption:SetText(UI.CAPTION)
    -- Combat events keep the button current while the panel is open.
    f:RegisterEvent("PLAYER_REGEN_DISABLED")
    f:RegisterEvent("PLAYER_REGEN_ENABLED")
    f:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            UI.combat = true
        elseif event == "PLAYER_REGEN_ENABLED" then
            UI.combat = false
        end
        if UI.session then UI.refresh() end
    end)
    f:SetScript("OnShow", function()
        UI.combat = UI.liveCombat()
    end)
    f:SetScript("OnHide", function()
        UI.session = nil
    end)
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, UI.NAME)
    end
    f:Hide()
    UI.frame = f
    return f
end

function UI.liveCombat()
    if type(InCombatLockdown) == "function" then
        local ok, v = pcall(InCombatLockdown)
        return ok and v and true or false
    end
    return false
end

-- The effective combat state: the last event, or the live check, whichever says combat.
function UI.inCombat()
    return UI.combat == true or UI.liveCombat()
end

local function rowFor(f, i)
    local r = f.rows[i]
    if not r then
        r = makeRow(f.content)
        f.rows[i] = r
    end
    return r
end

local function sectionFor(f, i)
    local s = f.sections[i]
    if not s then
        s = makeSection(f.content)
        f.sections[i] = s
    end
    return s
end

local function paintVerdict(r, it)
    local col = UI.VERDICT_COLOR[it.verdict] or C.muted
    r.pill.text:SetText(UI.VERDICT_TEXT[it.verdict] or "")
    r.pill.text:SetTextColor(col[1], col[2], col[3])
    backdrop(r.pill, C.navy, 1, col, 1)
end

-- Paints one row from its item and the session state.
function UI.paintRow(r, it, nextID)
    r.item = it
    r.lvl.text:SetText(it.level and tostring(it.level) or "?")
    r.name:SetText(it.title)
    r.reason:SetText(it.line or it.shortText or "")
    paintVerdict(r, it)
    local checked = it.checked and not it.abandoned
    if checked then r.box.tick:Show() else r.box.tick:Hide() end
    local boxCol = it.irreversible and C.drop or (checked and C.drop or C.muted)
    backdrop(r.box, C.navy, 1, boxCol, 1)
    if it.irreversible then
        r.accent:Show()
        r.warn:ClearAllPoints()
        r.warn:SetPoint("LEFT", r.name, "LEFT", math.min(r.name:GetStringWidth() or 100, 250) + 8, 0)
        r.warn:Show()
    else
        r.accent:Hide()
        r.warn:Hide()
    end
    if it.abandoned then
        r.name:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
        r.pill:Hide()
        r.tag:SetText("DROPPED")
        r.tag:SetTextColor(C.keep[1], C.keep[2], C.keep[3])
        r.tag:Show()
        r.strike:ClearAllPoints()
        r.strike:SetPoint("LEFT", r.name, "LEFT", 0, 0)
        r.strike:SetWidth(math.min(r.name:GetStringWidth() or 80, 250))
        r.strike:Show()
        r.warn:Hide()
        r.accent:Hide()
    elseif nextID and it.questID == nextID and UI.session and UI.session.abandonedCount > 0 then
        r.name:SetTextColor(C.text[1], C.text[2], C.text[3])
        r.pill:Hide()
        r.tag:SetText("NEXT CLICK")
        r.tag:SetTextColor(C.drop[1], C.drop[2], C.drop[3])
        r.tag:Show()
        r.strike:Hide()
        backdrop(r, C.well, 1, C.drop, 0.8)
    else
        r.name:SetTextColor(C.text[1], C.text[2], C.text[3])
        r.pill:Show()
        r.tag:Hide()
        r.strike:Hide()
        backdrop(r, C.well, 1, C.raised, 1)
    end
end

-- Footer text, button label and enabled state follow the session and the combat flag.
function UI.paintButtons()
    local f, s = UI.frame, UI.session
    if not (f and s) then
        return
    end
    local combat = UI.inCombat()
    local can, why = s:canAbandon(combat)
    local done = s:isDone()
    f.go.label:SetText(s:countdownLabel())
    local usable = done or can
    setEnabled(f.go, usable)
    f.go.qmGoRim = usable and not combat
    if combat then
        f.go:SetAlpha(UI.LOCK_ALPHA)
        backdrop(f.go, C.navy, 1, C.lockRim, 1)
        f.go.label:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
    elseif not usable then
        f.go:SetAlpha(0.55)
        backdrop(f.go, C.crimsonBottom, 0.6, C.lockRim, 1)
        f.go.label:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
    else
        f.go:SetAlpha(1)
        backdrop(f.go, C.crimsonBottom, 1, C.drop, 1)
        f.go.label:SetTextColor(C.text[1], C.text[2], C.text[3])
    end
    local n = s:selectedCount()
    local total = #s.items - s.abandonedCount
    if combat then
        f.status:SetText("|cff7590ac" .. UI.COMBAT_TEXT .. "|r")
    elseif UI.notice then
        f.status:SetText("|cffff4a4a" .. UI.notice .. "|r")
    elseif s.abandonedCount > 0 then
        local all = s.abandonedCount + n
        f.status:SetText(s.abandonedCount .. " of " .. all .. " dropped " .. DOT .. " " .. (done and "all done" or "click again for next"))
    else
        f.status:SetText(n .. " selected to drop " .. DOT .. " " .. math.max(0, total - n) .. " kept")
    end
end

function UI.refresh()
    local f, s = UI.frame, UI.session
    if not (f and s) then
        return
    end
    local nextID = s:nextQuestID()
    for _, r in ipairs(f.rows) do
        if r:IsShown() and r.item then
            UI.paintRow(r, r.item, nextID)
        end
    end
    UI.paintButtons()
end

-- Lays out sections and rows for the current session.
function UI.layout()
    local f, s = UI.frame, UI.session
    local y, ri, si = 0, 0, 0
    local counts = ZC.counts(s.items)
    for _, v in ipairs(UI.ORDER) do
        if counts[v] and counts[v] > 0 then
            si = si + 1
            local sec = sectionFor(f, si)
            local col = UI.VERDICT_COLOR[v]
            sec:ClearAllPoints()
            sec:SetPoint("TOPLEFT", f.content, "TOPLEFT", 4, -y - 4)
            sec:SetText(UI.SECTION_TEXT[v] .. " " .. DOT .. " " .. counts[v] .. " " .. DOT .. " " .. UI.SECTION_STATE[v])
            sec:SetTextColor(col[1], col[2], col[3])
            sec:Show()
            y = y + UI.SECTION_H
            for _, it in ipairs(s.items) do
                if it.verdict == v then
                    ri = ri + 1
                    local r = rowFor(f, ri)
                    r:ClearAllPoints()
                    r:SetPoint("TOPLEFT", f.content, "TOPLEFT", 0, -y)
                    r:SetPoint("TOPRIGHT", f.content, "TOPRIGHT", 0, -y)
                    r.item = it
                    r.box:SetScript("OnClick", function() UI.toggle(it.questID) end)
                    r:Show()
                    y = y + UI.ROW_H + UI.ROW_GAP
                end
            end
        end
    end
    for i = ri + 1, #f.rows do
        f.rows[i]:Hide()
        f.rows[i].item = nil
    end
    for i = si + 1, #f.sections do
        f.sections[i]:Hide()
    end
    local view = math.min(math.max(y, UI.ROW_H), UI.VIEW_MAX)
    f.content:SetHeight(math.max(y, 1))
    f.scroll:SetHeight(view)
    f.scroll:SetVerticalScroll(0)
    f:SetHeight(UI.HEAD_H + view + UI.FOOT_H)
    UI.rowCount, UI.viewHeight = ri, view
end

function UI.toggle(qid)
    local s = UI.session
    if not s then return end
    UI.notice = nil
    s:toggle(qid)
    UI.refresh()
end

-- The one place an abandon happens: a click on the abandon button.
function UI.click()
    local s = UI.session
    if not s then return end
    if s:isDone() then
        UI.close()
        return
    end
    UI.notice = nil
    local res = s:stepAbandon(UI.inCombat(), UI.abandonFn)
    if res.ok == false and res.reason and res.reason ~= "In combat" and res.reason ~= "Nothing selected" then
        UI.notice = res.reason
    end
    UI.lastResult = res
    UI.refresh()
end

function UI.close()
    if UI.frame then
        UI.frame:Hide()
    end
    UI.session = nil
    UI.notice = nil
end

-- Opens the review for one zone. quests: the quest log rows under that zone header.
function UI.open(label, quests)
    local f = UI.build()
    local ctx = ZC.liveContext()
    local s = ZC.newSession(label, quests, ctx)
    UI.session = s
    UI.notice = nil
    UI.combat = UI.liveCombat()
    f.title:SetText("Clear " .. tostring(label))
    f.count:SetText(DOT .. " " .. #s.items .. (#s.items == 1 and " quest" or " quests"))
    UI.layout()
    f:Show()
    UI.session = s
    UI.refresh()
    return s
end
