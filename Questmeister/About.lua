-- Questmeister About.lua (0.2.6.5, Dec 7 2026): the About frame.
-- Name and version (read from the toc), credits, a one-line summary, a live Questie
-- notice and a CurseForge pointer. Same neon chrome and fonts as Three Lanes. It opens
-- by clicking the Questmeister title in the Three Lanes header (Lanes.lua) and from
-- /questmeister about (Slash.lua). Esc closes it (UISpecialFrames) and so does the X.
-- No OnUpdate. Nothing is drawn at the top of the screen: the frame sits mid-screen.
local _, QM = ...

local About = {}
QM.About = About

-- The CurseForge page address. Leave nil until the project has a page; the frame then
-- reads "CurseForge page: coming soon". Set it to the full address (a string) and the
-- frame shows a box that selects the address so it can be copied with Ctrl+C.
About.CURSEFORGE_URL = nil

About.ADDON = "Questmeister"
About.QUESTIE = "Questie"
About.W, About.H = 480, 400

About.CREDITS = "Author Ed Draper  |  Description copy by Thomas  |  Upload images by Robin  |  Engineering by Dexter and Mallory"
About.SUMMARY = "Navigation using its own path data, plus next-step rows for Pick Up, Questing and Turn In."
About.WHERE = "Get Questie from CurseForge and extract it into _forever_\\Interface\\AddOns (its QuestieDB data addon goes in the same folder), then restart the game."

local CYAN = { 0.529, 0.800, 1.0 }
local OFFWHITE = { 0.773, 0.816, 0.847 }
local MUTE = { 0.400, 0.439, 0.482 }
local GREEN = { 0.494, 0.831, 0.627 }
local WARM = { 0.949, 0.549, 0.290 }

local P = "|cff88ccffQuestmeister|r "

-- ---------------------------------------------------------------- data (no frames)

-- One toc field for one addon, or nil. Works with C_AddOns and with the older global.
local function tocField(addon, field)
    local v
    if C_AddOns and C_AddOns.GetAddOnMetadata then
        local okc, r = pcall(C_AddOns.GetAddOnMetadata, addon, field)
        if okc then
            v = r
        end
    end
    if v == nil and type(GetAddOnMetadata) == "function" then
        local okg, r = pcall(GetAddOnMetadata, addon, field)
        if okg then
            v = r
        end
    end
    if type(v) == "string" and v ~= "" then
        return v
    end
    return nil
end

-- true, false, or nil when the client cannot say.
local function addonLoaded(name)
    local fn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if type(fn) ~= "function" then
        return nil
    end
    local okc, r = pcall(fn, name)
    if not okc then
        return nil
    end
    if r == nil then
        return false
    end
    return r and true or false
end

function About.version()
    local v = tocField(About.ADDON, "Version")
    if v then
        return v
    end
    if Questmeister and type(Questmeister.Version) == "function" then
        local okv, r = pcall(Questmeister.Version)
        if okv and r then
            return tostring(r)
        end
    end
    return "unknown"
end

-- Everything the frame shows, as plain strings, so it can be checked without frames.
function About.info()
    local loaded = addonLoaded(About.QUESTIE)
    local qver = loaded and tocField(About.QUESTIE, "Version") or nil
    local status
    if loaded == nil then
        status = "Questie: status unknown"
    elseif loaded then
        status = "Questie: detected" .. (qver and (", version " .. qver) or "")
    else
        status = "Questie: not detected"
    end
    local url = About.CURSEFORGE_URL
    if type(url) ~= "string" or url == "" then
        url = nil
    end
    return {
        name = About.ADDON,
        version = About.version(),
        credits = About.CREDITS,
        summary = About.SUMMARY,
        questieLoaded = loaded,
        questieVersion = qver,
        questieStatus = status,
        where = About.WHERE,
        url = url,
        curse = url and "CurseForge page:" or "CurseForge page: coming soon",
    }
end

-- ---------------------------------------------------------------- frame

local function newText(parent, tmpl, size, col)
    local fs = parent:CreateFontString(nil, "OVERLAY", tmpl or "GameFontHighlight")
    if size then
        pcall(fs.SetFont, fs, "Fonts\\FRIZQT__.TTF", size, "")
    end
    if col then
        fs:SetTextColor(col[1], col[2], col[3])
    end
    fs:SetJustifyH("LEFT")
    if fs.SetJustifyV then
        fs:SetJustifyV("TOP")
    end
    if fs.SetWordWrap then
        fs:SetWordWrap(true)
    end
    return fs
end

local function rule(parent, y)
    local tx = parent:CreateTexture(nil, "ARTWORK")
    tx:SetHeight(1)
    tx:SetPoint("TOPLEFT", parent, "TOPLEFT", 18, y)
    tx:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -18, y)
    tx:SetColorTexture(CYAN[1], CYAN[2], CYAN[3], 0.28)
    return tx
end

local function backdrop(f)
    pcall(function()
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            tile = false, edgeSize = 2,
            insets = { left = 0, right = 0, top = 0, bottom = 0 },
        })
        f:SetBackdropColor(0.035, 0.035, 0.04, 0.96)
        f:SetBackdropBorderColor(CYAN[1], CYAN[2], CYAN[3], 1)
    end)
end

function About.ensure()
    if About.frame then
        return About.frame
    end
    local f = CreateFrame("Frame", "QuestmeisterAboutFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if QM.scaleFrame then
        QM.scaleFrame(f)
    end
    f:SetWidth(About.W)
    f:SetHeight(About.H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:Hide()
    if QM.ApplyNeonChrome then
        QM.ApplyNeonChrome(f, { fill = "solid", state = "idle" })
    else
        backdrop(f)
    end
    if type(UISpecialFrames) == "table" then
        tinsert(UISpecialFrames, "QuestmeisterAboutFrame")
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -12)
    pcall(title.SetFont, title, "Fonts\\MORPHEUS.TTF", 26, "")
    title:SetTextColor(0.84, 0.90, 0.96)
    title:SetText("Questmeister")
    f.title = title

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function()
        f:Hide()
    end)
    f.close = close

    f.version = newText(f, "GameFontNormal", 14, CYAN)
    f.version:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -48)
    f.version:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -48)
    f.version:SetHeight(18)
    f.version:SetWordWrap(false)

    f.summary = newText(f, "GameFontHighlight", 12, OFFWHITE)
    f.summary:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -76)
    f.summary:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -76)
    f.summary:SetHeight(34)

    rule(f, -116)

    f.creditsHead = newText(f, "GameFontNormal", 12, CYAN)
    f.creditsHead:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -128)
    f.creditsHead:SetText("Credits")
    f.credits = newText(f, "GameFontHighlight", 12, OFFWHITE)
    f.credits:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -148)
    f.credits:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -148)
    f.credits:SetHeight(34)

    rule(f, -192)

    f.questieHead = newText(f, "GameFontNormal", 12, CYAN)
    f.questieHead:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -204)
    f.questieHead:SetText("Questie")
    f.questie = newText(f, "GameFontNormal", 13, OFFWHITE)
    f.questie:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -224)
    f.questie:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -224)
    f.questie:SetHeight(18)
    f.questie:SetWordWrap(false)
    f.where = newText(f, "GameFontHighlightSmall", 11, MUTE)
    f.where:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -246)
    f.where:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -246)
    f.where:SetHeight(48)

    rule(f, -304)

    f.curseHead = newText(f, "GameFontNormal", 12, CYAN)
    f.curseHead:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -316)
    f.curseHead:SetText("CurseForge")
    f.curse = newText(f, "GameFontHighlight", 12, OFFWHITE)
    f.curse:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -338)
    f.curse:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -338)
    f.curse:SetHeight(18)
    f.curse:SetWordWrap(false)

    -- Read-only address box: typing is undone, focus selects everything for Ctrl+C.
    local okb, box = pcall(CreateFrame, "EditBox", "QuestmeisterAboutUrl", f, "InputBoxTemplate")
    if not (okb and box) then
        box = CreateFrame("EditBox", "QuestmeisterAboutUrl", f)
    end
    box:SetHeight(22)
    box:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -358)
    box:SetPoint("TOPRIGHT", f, "TOPRIGHT", -24, -358)
    box:SetAutoFocus(false)
    if box.SetFontObject then
        box:SetFontObject("GameFontHighlight")
    end
    box:SetScript("OnTextChanged", function(self, user)
        local want = About.shownUrl or ""
        if user and self:GetText() ~= want then
            self:SetText(want)
        end
    end)
    box:SetScript("OnEditFocusGained", function(self)
        self:HighlightText()
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    box:Hide()
    f.urlBox = box

    f:SetScript("OnShow", function()
        About.paint()
    end)
    f:SetScript("OnHide", function()
        if f.urlBox and f.urlBox.ClearFocus then
            f.urlBox:ClearFocus()
        end
    end)
    About.frame = f
    return f
end

-- Fill the frame from About.info(). Safe to call at any time.
function About.paint()
    local f = About.frame
    if not f then
        return nil
    end
    local d = About.info()
    f.title:SetText(d.name)
    f.version:SetText("Version " .. d.version)
    f.summary:SetText(d.summary)
    f.credits:SetText(d.credits)
    f.questie:SetText(d.questieStatus)
    local col = (d.questieLoaded == true) and GREEN or ((d.questieLoaded == false) and WARM or OFFWHITE)
    f.questie:SetTextColor(col[1], col[2], col[3])
    f.where:SetText(d.where)
    f.curse:SetText(d.curse)
    About.shownUrl = d.url
    if d.url then
        f.urlBox:SetText(d.url)
        f.urlBox:Show()
    else
        f.urlBox:SetText("")
        f.urlBox:Hide()
    end
    return d
end

local function inCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

-- Opening is blocked in combat: the Three Lanes header holds secure-adjacent buttons,
-- so this frame stays out of the way until combat ends.
function About.open()
    if inCombat() then
        print(P .. "About is not available in combat. Try again when combat ends.")
        return false
    end
    local f = About.ensure()
    f:Show()
    if f.Raise then
        f:Raise()
    end
    return true
end

function About.close()
    if About.frame then
        About.frame:Hide()
    end
end

function About.toggle()
    if About.frame and About.frame:IsShown() then
        About.close()
        return false
    end
    return About.open()
end

function Questmeister.OpenAbout()
    return About.open()
end
