-- Addon Inspector panel. Built on the first open only; never before.
-- Look follows Robin's ship-mode panel: header with the reticle beside the title,
-- Overview / Details / Developer layers, Copy report, collapse and close.
-- Values are plain text (read-only displays). The only text box is the Copy
-- report box, shown only when copying.
local lib = AddonInspectorLib
if not lib or lib.loadingMinor ~= 1 then return end

local Pn = {}
lib.Panel = Pn
local S

local function own(f) lib.own[f] = true return f end
local function rgba(c) return c[1], c[2], c[3], c[4] or 1 end

local function fill(f, c, layer)
    local t = f:CreateTexture(nil, layer or "BACKGROUND")
    t:SetAllPoints(f)
    t:SetColorTexture(rgba(c))
    return t
end

local function rim(f, c, px)
    local t = lib.Reticle.outline(f, c, px or 1)
    for _, x in ipairs(t) do x:SetDrawLayer("BORDER") end
    return t
end
local function paintRim(t, c) for _, x in ipairs(t) do x:SetColorTexture(rgba(c)) end end

local function text(parent, size, color, mono)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(mono and S.font.mono or S.font.ui, size or 12, "")
    fs:SetTextColor(rgba(color or S.color.text))
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("MIDDLE")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

function Pn.PaintButton(b)
    if b.on then
        b.bg:SetColorTexture(rgba(S.color.sel)); paintRim(b.rims, S.color.rim); b.label:SetTextColor(rgba(S.color.text))
    elseif b.hot then
        b.bg:SetColorTexture(rgba(S.color.plateHi)); paintRim(b.rims, b.strong and S.color.rim or S.color.line2)
    else
        b.bg:SetColorTexture(rgba(S.color.plate)); paintRim(b.rims, b.strong and S.color.rim or S.color.line2)
        b.label:SetTextColor(rgba(b.strong and S.color.rimHi or S.color.text))
    end
end

local function button(parent, w, label, onClick, strong)
    local b = own(CreateFrame("Button", nil, parent))
    b:SetSize(w, S.size.button)
    b.bg = fill(b, S.color.plate)
    b.rims = rim(b, S.color.line2)
    b.label = text(b, 12, S.color.text)
    b.label:SetPoint("CENTER")
    b.label:SetText(label)
    b.strong = strong
    b:SetScript("OnEnter", function(self) self.hot = true Pn.PaintButton(self) end)
    b:SetScript("OnLeave", function(self) self.hot = false Pn.PaintButton(self) end)
    b:SetScript("OnClick", onClick)
    Pn.PaintButton(b)
    return b
end

---------------------------------------------------------------------------
-- Zones and rows
---------------------------------------------------------------------------
local function makeZone(parent, spec)
    local z = own(CreateFrame("Frame", nil, parent))
    z.spec = spec
    z:SetSize(spec.w, spec.h)
    z:SetPoint("TOPLEFT", parent, "TOPLEFT", spec.x, -spec.y)
    fill(z, S.color.zone)
    rim(z, S.color.line2)
    z.title = text(z, 13, S.color.text2)
    z.title:SetPoint("TOPLEFT", 6, -6)
    z.title:SetHeight(24)
    z.count = text(z, 12, S.color.text3, true)
    z.count:SetPoint("TOPRIGHT", -6, -6)
    z.count:SetHeight(24)
    z.rows = {}
    z.offset = 0
    z:EnableMouseWheel(true)
    z:SetScript("OnMouseWheel", function(self, d)
        self.offset = math.max(0, self.offset - d * 3)
        Pn.PaintZone(self)
    end)
    if spec.chip == "errorBuffer" then
        z.chip = button(z, 150, "", function() lib:SetErrorBuffer(not lib:Settings().errorBuffer) end)
        z.chip:SetHeight(24)
        z.chip:SetPoint("TOPRIGHT", -6, -6)
        z.count:ClearAllPoints()
        z.count:SetPoint("RIGHT", z.chip, "LEFT", -6, 0)
    end
    return z
end

local function rowFrame(z, i)
    local r = z.rows[i]
    if r then return r end
    r = own(CreateFrame("Button", nil, z))
    r:SetHeight(S.size.row)
    r:SetPoint("TOPLEFT", z, "TOPLEFT", 6, -(36 + (i - 1) * S.size.row))
    r:SetPoint("RIGHT", z, "RIGHT", -6, 0)
    r.hl = fill(r, S.color.hov)
    r.hl:Hide()
    r.k = text(r, 12, S.color.text3)
    r.v = text(r, 12, S.color.text, true)
    r:SetScript("OnEnter", function(self) if self.link then self.hl:Show() end end)
    r:SetScript("OnLeave", function(self) if not self.selected then self.hl:Hide() end end)
    r:SetScript("OnClick", function(self) if self.link then lib:Select(self.link) end end)
    z.rows[i] = r
    return r
end

local function paintRow(r, d, z)
    local render = lib.renderers[d.t or "text"] or lib.renderers.raw
    local val, colorKey, mono = render(d)
    local keyW = z.spec.keyW or S.size.keyW
    r.link = d.link
    r.selected = d.sel
    if d.sel then r.hl:SetColorTexture(rgba(S.color.sel)) r.hl:Show() else r.hl:SetColorTexture(rgba(S.color.hov)) r.hl:Hide() end
    r.k:ClearAllPoints(); r.v:ClearAllPoints()
    if d.t == "group" then
        r.k:SetFont(S.font.ui, 11, "")
        r.k:SetTextColor(rgba(S.color.text2))
        r.k:SetPoint("LEFT", 0, 0); r.k:SetPoint("RIGHT", 0, 0)
        r.k:SetText(string.upper(tostring(d.k or "")))
        r.v:SetText("")
        return
    end
    r.k:SetFont(S.font.ui, 12, "")
    r.k:SetTextColor(rgba(S.color.text3))
    r.v:SetFont(mono and S.font.mono or S.font.ui, 12, "")
    r.v:SetTextColor(rgba(S.color[colorKey] or S.color.text))
    if d.k ~= nil then
        r.k:SetPoint("LEFT", 6, 0); r.k:SetWidth(keyW)
        r.k:SetText(tostring(d.k))
        r.v:SetPoint("LEFT", 12 + keyW, 0)
    else
        r.k:SetText("")
        r.v:SetPoint("LEFT", 6, 0)
    end
    r.v:SetPoint("RIGHT", -6, 0)
    r.v:SetText(val)
end

function Pn.PaintZone(z)
    local data = z.data or {}
    local cap = math.max(1, math.floor((z.spec.h - 42) / S.size.row))
    local maxOff = math.max(0, #data - cap)
    if z.offset > maxOff then z.offset = maxOff end
    for i = 1, cap do
        local d = data[i + z.offset]
        local r = rowFrame(z, i)
        if d then paintRow(r, d, z) r:Show() else r:Hide() end
    end
    for i = cap + 1, #z.rows do z.rows[i]:Hide() end
    if maxOff > 0 then
        z.count:SetText((z.offset + 1) .. "-" .. math.min(#data, z.offset + cap) .. " of " .. #data .. ", wheel scrolls")
    else
        z.count:SetText("")
    end
    if z.chip then
        local on = lib:Settings().errorBuffer
        z.chip.label:SetText(on and "Error buffer: on" or "Error buffer: off")
        z.chip.on = on
        Pn.PaintButton(z.chip)
    end
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
local function allViews()
    local out = {}
    for _, v in ipairs(lib.views) do out[#out + 1] = v end
    local h = lib:Host()
    for _, v in ipairs(h and h.views or {}) do
        if type(v) == "table" and v.id and v.label then
            if not v.zones and type(v.rows) == "function" then
                v.zones = { { id = "main", title = v.label, x = 0, y = 0, w = 1108, h = 664, rows = v.rows } }
            end
            out[#out + 1] = v
        end
    end
    return out
end

function Pn.Place()
    local f = Pn.frame
    local s = lib:Settings()
    f:ClearAllPoints()
    local p = s.point
    if type(p) == "table" and p[1] then
        f:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
    else
        f:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -24, 96)   -- default: bottom right, away from the top
    end
    local fit = math.min(1, (UIParent:GetHeight() * 0.9) / S.size.panelH, (UIParent:GetWidth() * 0.9) / S.size.panelW)
    f:SetScale(s.scale or fit)
end

function Pn.Build()
    if Pn.frame then return Pn.frame end
    S = lib.Style
    local W, H = S.size.panelW, S.size.panelH
    local f = own(CreateFrame("Frame", "AddonInspectorPanel", UIParent))
    Pn.frame = f
    f:SetSize(W, H)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    fill(f, S.color.body)
    rim(f, S.color.rim)
    f:Hide()

    -- Header
    local hd = own(CreateFrame("Frame", nil, f))
    Pn.header = hd
    hd:SetSize(W - 12, S.size.header)
    hd:SetPoint("TOPLEFT", 6, -6)
    fill(hd, S.color.plate)
    rim(hd, S.color.line2)
    hd:EnableMouse(true)
    hd:RegisterForDrag("LeftButton")
    hd:SetScript("OnDragStart", function() f:StartMoving() end)
    hd:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local p, _, rp, x, y = f:GetPoint(1)
        lib:Settings().point = { p, rp, x, y }
    end)

    -- Reticle beside the title: the only way to pick
    local ret = own(CreateFrame("Button", nil, hd))
    ret:SetSize(36, 36)
    ret:SetPoint("LEFT", 6, 0)
    ret.bg = fill(ret, S.color.plate)
    rim(ret, S.color.rim)
    lib.Reticle.DrawGlyph(ret, 36)
    ret:RegisterForClicks("LeftButtonUp")
    ret:SetScript("OnMouseDown", lib.Reticle.OnDown)
    ret:SetScript("OnMouseUp", lib.Reticle.OnUp)
    ret:SetScript("OnEnter", function(self) self.bg:SetColorTexture(rgba(S.color.plateHi)) end)
    ret:SetScript("OnLeave", function(self) self.bg:SetColorTexture(rgba(S.color.plate)) end)
    Pn.reticle = ret

    Pn.title = text(hd, 16, S.color.text)
    Pn.title:SetPoint("TOPLEFT", ret, "TOPRIGHT", 6, -1)
    Pn.title:SetWidth(204)
    Pn.sub = text(hd, 12, S.color.text3, true)
    Pn.sub:SetPoint("BOTTOMLEFT", ret, "BOTTOMRIGHT", 6, 2)
    Pn.sub:SetWidth(204)

    Pn.layerButtons = {}
    local x = 6 + 36 + 6 + 204 + 6
    for _, v in ipairs(allViews()) do
        if v.id ~= "developer" then
            local id = v.id
            local b = button(hd, 96, v.label, function() lib:SetLayer(id) end)
            b:SetPoint("LEFT", hd, "LEFT", x, 0)
            x = x + 96 + 6
            Pn.layerButtons[id] = b
        end
    end
    local close = button(hd, 36, "x", function() lib:Close() end)
    close:SetPoint("RIGHT", -6, 0)
    local col = button(hd, 36, "_", function() Pn.Collapse(not Pn.collapsed) end)
    col:SetPoint("RIGHT", close, "LEFT", -6, 0)
    local copy = button(hd, 132, "Copy report", function() Pn.ShowReport() end, true)
    copy:SetPoint("RIGHT", col, "LEFT", -6, 0)
    local dev = button(hd, 132, "Developer", function() lib:SetLayer(lib.ctx.layer == "developer" and "overview" or "developer") end)
    dev:SetPoint("RIGHT", copy, "LEFT", -6, 0)
    Pn.layerButtons.developer = dev

    -- Body
    local body = own(CreateFrame("Frame", nil, f))
    Pn.body = body
    body:SetSize(W - 12, H - 12 - S.size.header - 6 - S.size.footer - 6)
    body:SetPoint("TOPLEFT", 6, -(6 + S.size.header + 6))

    -- Status line (Overview)
    local st = own(CreateFrame("Frame", nil, body))
    Pn.status = st
    st:SetSize(W - 12, 48)
    st:SetPoint("TOPLEFT", 0, 0)
    fill(st, S.color.plate)
    rim(st, S.color.line2)
    Pn.statusText = text(st, 16, S.color.text)
    Pn.statusText:SetPoint("TOPLEFT", 12, -6)
    Pn.statusText:SetHeight(20)
    Pn.statusSub = text(st, 12, S.color.text3)
    Pn.statusSub:SetPoint("BOTTOMLEFT", 12, 6)
    Pn.statusSub:SetHeight(16)
    Pn.readOnly = text(st, 12, S.color.text2)
    Pn.readOnly:SetPoint("RIGHT", -12, 0)
    Pn.readOnly:SetJustifyH("RIGHT")
    Pn.readOnly:SetText("Read-only: this tool only reads the UI and never changes it.")

    Pn.zones = {}

    -- Footer
    Pn.footL = text(f, 12, S.color.text3, true)
    Pn.footL:SetPoint("BOTTOMLEFT", 12, 6)
    Pn.footL:SetHeight(S.size.footer)
    Pn.footR = text(f, 12, S.color.text3, true)
    Pn.footR:SetPoint("BOTTOMRIGHT", -12, 6)
    Pn.footR:SetHeight(S.size.footer)
    Pn.footR:SetJustifyH("RIGHT")
    Pn.footR:SetText("style: lodestar")

    Pn.Place()
    return f
end

function Pn.Collapse(on)
    Pn.collapsed = on
    local f = Pn.frame
    if on then
        Pn.body:Hide(); Pn.footL:Hide(); Pn.footR:Hide()
        f:SetHeight(S.size.header + 12)
    else
        f:SetHeight(S.size.panelH)
        Pn.body:Show(); Pn.footL:Show(); Pn.footR:Show()
        Pn.Refresh()
    end
end

local function viewById(id)
    for _, v in ipairs(allViews()) do if v.id == id then return v end end
    return lib.views[1]
end

function Pn.Refresh()
    local f = Pn.frame
    if not f or not f:IsShown() or Pn.collapsed then return end
    local ctx = lib.ctx
    local _, hn = lib:Host()
    hn = hn or "Addon"
    Pn.title:SetText(hn .. " Inspector")
    local gv = GetBuildInfo()
    Pn.sub:SetText(hn .. " " .. lib:HostVersion(hn) .. " - game " .. tostring(gv))
    local view = viewById(ctx.layer)
    ctx.layer = view.id
    for id, b in pairs(Pn.layerButtons) do b.on = (id == view.id) Pn.PaintButton(b) end

    -- Hide every zone, then show this view's zones
    for _, set in pairs(Pn.zones) do for _, z in pairs(set) do z:Hide() end end
    Pn.zones[view.id] = Pn.zones[view.id] or {}
    local set = Pn.zones[view.id]
    for _, spec in ipairs(view.zones or {}) do
        local z = set[spec.id]
        if not z then z = makeZone(Pn.body, spec) set[spec.id] = z end
        z.title:SetText(string.upper(spec.titleFn and spec.titleFn() or spec.title or spec.id))
        local ok, rows = pcall(spec.rows, ctx)
        if not ok then rows = { { k = "view error", v = tostring(rows), t = "error" } } end
        z.data = rows
        z:Show()
        Pn.PaintZone(z)
    end

    if view.status then
        Pn.status:Show()
        local s = lib:Settings()
        if ctx.sel then
            local owner, _, known = lib.Probe.Owner(ctx.sel)
            Pn.statusText:SetText("Picked " .. lib.Probe.Name(ctx.sel) .. (known and (", owned by " .. owner) or ", owner not traced"))
        else
            Pn.statusText:SetText(hn .. " is loaded. Nothing picked yet.")
        end
        if not s.helpSeen then
            Pn.statusSub:SetText("Drag the reticle onto anything on screen: it picks whatever is under the cursor. Escape cancels.")
        else
            Pn.statusSub:SetText("Error buffer: " .. (s.errorBuffer and "on" or "off") .. "   -   /ainspect help lists commands")
        end
    else
        Pn.status:Hide()
    end
    if view.id == "developer" then
        Pn.footL:SetText("developer view - error buffer " .. (lib:Settings().errorBuffer and ("on, " .. #lib.Errors.list .. " / " .. lib.Errors.cap) or "off"))
    else
        Pn.footL:SetText("tester view - read-only - nothing leaves this computer")
    end
end

---------------------------------------------------------------------------
-- Copy report: a separate, visually distinct box, shown only when copying.
---------------------------------------------------------------------------
function Pn.ShowReport()
    local f = Pn.Build()
    if not f:IsShown() then lib:Open() end
    if not Pn.report then
        local p = own(CreateFrame("Frame", nil, f))
        Pn.report = p
        p:SetSize(S.size.reportW, S.size.reportH)
        p:SetPoint("CENTER", f, "CENTER", 0, 20)
        p:SetFrameLevel(f:GetFrameLevel() + 40)
        p:EnableMouse(true)
        fill(p, S.color.well)
        rim(p, S.color.rim, 1)
        local ttl = text(p, 16, S.color.text)
        ttl:SetPoint("TOPLEFT", 12, -14)
        ttl:SetText("Report")
        local note = text(p, 12, S.color.text2)
        note:SetPoint("LEFT", ttl, "RIGHT", 12, 0)
        note:SetText("read-only - sends nothing")
        local x = button(p, 36, "x", function() p:Hide() end)
        x:SetPoint("TOPRIGHT", -6, -6)

        local sf = own(CreateFrame("ScrollFrame", nil, p))
        sf:SetPoint("TOPLEFT", 12, -48)
        sf:SetPoint("BOTTOMRIGHT", -12, 36)
        local well = sf:CreateTexture(nil, "BACKGROUND")
        well:SetPoint("TOPLEFT", -6, 6); well:SetPoint("BOTTOMRIGHT", 6, -6)
        well:SetColorTexture(0.02, 0.05, 0.11, 1)
        local eb = own(CreateFrame("EditBox", nil, sf))
        Pn.reportBox = eb
        eb:SetMultiLine(true)
        eb:SetAutoFocus(false)
        eb:SetFont(S.font.mono, 12, "")
        eb:SetTextColor(rgba(S.color.text))
        eb:SetWidth(S.size.reportW - 30)
        eb:SetScript("OnEscapePressed", function() p:Hide() end)
        eb:SetScript("OnTextChanged", function(self, user)
            if user then self:SetText(Pn.reportText or "") self:HighlightText() end
        end)
        sf:SetScrollChild(eb)
        sf:EnableMouseWheel(true)
        sf:SetScript("OnMouseWheel", function(self, d)
            local cur = self:GetVerticalScroll()
            local max = math.max(0, eb:GetHeight() - self:GetHeight())
            self:SetVerticalScroll(math.min(max, math.max(0, cur - d * 36)))
        end)
        local hint = text(p, 12, S.color.text3, true)
        hint:SetPoint("BOTTOMLEFT", 12, 12)
        hint:SetText("all text selected - press Ctrl+C to copy")
        local esc = text(p, 12, S.color.text3, true)
        esc:SetPoint("BOTTOMRIGHT", -12, 12)
        esc:SetText("Esc closes")
    end
    Pn.reportText = lib.Report.Build()
    local eb = Pn.reportBox
    eb:SetText(Pn.reportText)
    local n = 1
    for _ in string.gmatch(Pn.reportText, "\n") do n = n + 1 end
    eb:SetHeight(n * 14 + 8)
    Pn.report:Show()
    eb:SetFocus()
    eb:HighlightText()
end

lib.loadingMinor = nil   -- last library file: loading is done
