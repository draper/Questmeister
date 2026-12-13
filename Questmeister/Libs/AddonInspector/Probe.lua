-- Addon Inspector probe: read-only facts about any frame.
-- Every call is wrapped in pcall. Nothing here writes to or hooks a frame.
local lib = AddonInspectorLib
if not lib or lib.loadingMinor ~= 1 then return end

local P = {}
lib.Probe = P

local function pass(ok, ...)
    if not ok then return nil end
    return ...
end

-- Safe method call: P.call(obj, "GetName")
function P.call(obj, method, ...)
    if obj == nil then return nil end
    local okIdx, fn = pcall(function() return obj[method] end)
    if not okIdx or type(fn) ~= "function" then return nil end
    return pass(pcall(fn, obj, ...))
end
local call = P.call

local function round(n, places)
    if type(n) ~= "number" then return "?" end
    local m = 10 ^ (places or 0)
    return tostring(math.floor(n * m + 0.5) / m)
end
P.round = round

function P.Name(f)
    if f == nil then return "none" end
    local n = call(f, "GetName")
    if n and n ~= "" then return n end
    n = call(f, "GetDebugName")
    if n and n ~= "" then return n end
    return "(unnamed " .. tostring(call(f, "GetObjectType") or "object") .. ")"
end

---------------------------------------------------------------------------
-- Owner tracing
---------------------------------------------------------------------------
local addonList
local function loadedAddons()
    if addonList then return addonList end
    addonList = {}
    local numFn = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns
    local infoFn = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
    local loadedFn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    local n = numFn and pass(pcall(numFn)) or 0
    for i = 1, n do
        local name = pass(pcall(infoFn, i))
        if name and pass(pcall(loadedFn, i)) then
            local key = string.lower((string.gsub(name, "[^%w]", "")))
            if #key >= 3 then addonList[#addonList + 1] = { name = name, key = key } end
        end
    end
    for _, hn in ipairs(lib.hostOrder) do
        local h = lib.hosts[hn]
        for _, pre in ipairs(h.prefixes or {}) do
            local key = string.lower((string.gsub(pre, "[^%w]", "")))
            if #key >= 2 then addonList[#addonList + 1] = { name = hn, key = key } end
        end
    end
    table.sort(addonList, function(a, b) return #a.key > #b.key end)
    return addonList
end
function P.AddonCount()
    return #loadedAddons()
end

local function ownerByName(name)
    if type(name) ~= "string" or name == "" then return nil end
    local key = string.lower((string.gsub(name, "[^%w]", "")))
    for _, a in ipairs(loadedAddons()) do
        if string.sub(key, 1, #a.key) == a.key then return a.name end
    end
    return nil
end

P.NOT_TRACED = "not traced: the name shows no owner. Tracing the addon that created a frame needs a /reload with creation tracing on, which this build does not have yet."

-- Returns owner text, how it was traced, and whether it is known.
function P.Owner(f)
    if f == nil then return "none", "", false end
    if lib.own[f] then return "Addon Inspector (this tool)", "own frame", true end
    local loc = call(f, "GetSourceLocation")
    if type(loc) == "string" and loc ~= "" then
        local a = string.match(loc, "[Aa]dd[Oo]ns[/\\]([^/\\]+)")
        if a then return a, "source location", true end
        if string.match(loc, "FrameXML") or string.match(loc, "Blizzard") then return "Blizzard UI", "source location", true end
    end
    local own = ownerByName(call(f, "GetName"))
    if own then return own, "by name", true end
    local p = call(f, "GetParent")
    local hops = 0
    while p and hops < 12 do
        local pn = call(p, "GetName")
        own = ownerByName(pn)
        if own then return own, "via parent " .. tostring(pn), true end
        p = call(p, "GetParent")
        hops = hops + 1
    end
    return P.NOT_TRACED, "needs /reload", false
end

function P.ParentChain(f, limit)
    local out = {}
    local p = call(f, "GetParent")
    while p and #out < (limit or 10) do
        out[#out + 1] = p
        p = call(p, "GetParent")
    end
    return out
end

P.SCRIPTS = { "OnLoad", "OnShow", "OnHide", "OnEvent", "OnUpdate", "OnClick", "OnEnter", "OnLeave",
    "OnMouseDown", "OnMouseUp", "OnMouseWheel", "OnDragStart", "OnDragStop", "OnReceiveDrag",
    "OnSizeChanged", "OnKeyDown", "OnKeyUp", "OnChar", "OnTextChanged", "OnValueChanged", "PreClick", "PostClick" }

function P.Scripts(f)
    local out = {}
    for _, s in ipairs(P.SCRIPTS) do
        if call(f, "HasScript", s) then
            local h = call(f, "GetScript", s)
            if h then out[#out + 1] = { s, h } end
        end
    end
    return out
end

function P.Anchors(f)
    local out = {}
    local n = call(f, "GetNumPoints") or 0
    for i = 1, n do
        local pt, rel, relPt, x, y = call(f, "GetPoint", i)
        if pt then
            out[#out + 1] = string.format("%s to %s %s (%s, %s)", tostring(pt), rel and P.Name(rel) or "screen", tostring(relPt or pt), round(x, 1), round(y, 1))
        end
    end
    return out
end

function P.Children(f, limit)
    local out = {}
    local list = { pass(pcall(function() return f:GetChildren() end)) }
    for i = 1, math.min(#list, limit or 40) do out[#out + 1] = list[i] end
    return out, #list
end

---------------------------------------------------------------------------
-- Hit testing for the reticle: rectangles, not mouse focus, so frames that
-- do not take the mouse can be picked too.
---------------------------------------------------------------------------
local STRATA = { WORLD = 0, BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }

-- One pass over every frame, made when a pick starts. Screen pixel rects.
function P.Snapshot()
    local list = {}
    local screen = (GetScreenWidth() * GetScreenHeight()) * (UIParent:GetEffectiveScale() ^ 2)
    local f = EnumerateFrames()
    local guard = 0
    while f and guard < 40000 do
        guard = guard + 1
        if not lib.own[f] and not call(f, "IsForbidden") and call(f, "IsVisible") then
            local l, b, w, h = call(f, "GetRect")
            local s = call(f, "GetEffectiveScale")
            if l and w and h and s and w > 0 and h > 0 then
                local area = w * h * s * s
                list[#list + 1] = {
                    f = f, l = l * s, b = b * s, r = (l + w) * s, t = (b + h) * s,
                    rank = (STRATA[call(f, "GetFrameStrata") or "MEDIUM"] or 3) * 100000 + (call(f, "GetFrameLevel") or 0),
                    area = area, full = area >= screen * 0.9,
                }
            end
        end
        f = EnumerateFrames(f)
    end
    return list
end

-- Frames under a screen point, topmost first. Full-screen covers sort last.
function P.HitsAt(list, x, y)
    local hits = {}
    for _, e in ipairs(list) do
        if x >= e.l and x <= e.r and y >= e.b and y <= e.t then hits[#hits + 1] = e end
    end
    table.sort(hits, function(a, b)
        if a.full ~= b.full then return not a.full end
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.area < b.area
    end)
    return hits
end

---------------------------------------------------------------------------
-- Rows. Overview order is Sir Thomas's: name, owner, parent chain, shown and
-- effective alpha, size and anchors, strata and level, scripts.
---------------------------------------------------------------------------
function P.OverviewRows(f)
    if not f then
        return {
            { k = "Frame", v = "nothing picked yet", t = "note" },
            { v = "Drag the reticle onto anything on screen: it picks whatever is under the cursor. Escape cancels.", t = "note" },
        }
    end
    local rows = {}
    local function add(k, v, t, link) rows[#rows + 1] = { k = k, v = v, t = t or "mono", link = link } end
    add("Frame", P.Name(f))
    local owner, how, known = P.Owner(f)
    if known then add("Owner", owner .. "  (" .. how .. ")") else add("Owner", owner, "note") end
    local chain = P.ParentChain(f, 8)
    if #chain == 0 then add("Parent chain", "none (top level)", "note") end
    for i, p in ipairs(chain) do add(i == 1 and "Parent chain" or "", (i > 1 and "> " or "") .. P.Name(p), "link", p) end
    local shown, vis = call(f, "IsShown"), call(f, "IsVisible")
    add("Shown", shown and (vis and "shown, visible" or "shown, but a parent is hidden") or "hidden", shown and "mono" or "note")
    add("Effective alpha", round(call(f, "GetEffectiveAlpha"), 2))
    add("Size", round(call(f, "GetWidth"), 1) .. " x " .. round(call(f, "GetHeight"), 1))
    local an = P.Anchors(f)
    if #an == 0 then add("Anchors", "none", "note") end
    for i, a in ipairs(an) do add(i == 1 and "Anchors" or "", a) end
    add("Strata", tostring(call(f, "GetFrameStrata") or "n/a (region)"))
    add("Level", tostring(call(f, "GetFrameLevel") or "n/a"))
    local sc = P.Scripts(f)
    local names = {}
    for _, s in ipairs(sc) do names[#names + 1] = s[1] end
    add("Scripts set", #names > 0 and table.concat(names, ", ") or "none")
    if #names > 0 then add("", "set or hooked: the client does not say which", "note") end
    return rows
end

function P.DetailsRows(f)
    if not f then return { { v = "Pick a part on the left, or drag the reticle.", t = "note" } } end
    local rows = {}
    local function add(k, v, t) rows[#rows + 1] = { k = k, v = v, t = t or "mono" } end
    add(P.Name(f), nil, "group")
    add("Identity", nil, "group")
    add("type", tostring(call(f, "GetObjectType")))
    add("shown", call(f, "IsShown") and true or false, "bool")
    add("Layering", nil, "group")
    add("strata", tostring(call(f, "GetFrameStrata") or "n/a"))
    add("level", tostring(call(f, "GetFrameLevel") or "n/a"))
    add("size", round(call(f, "GetWidth"), 1) .. " x " .. round(call(f, "GetHeight"), 1))
    add("Mouse", nil, "group")
    add("enabled", call(f, "IsMouseEnabled") and true or false, "bool")
    if call(f, "IsMouseClickEnabled") ~= nil then add("click", call(f, "IsMouseClickEnabled") and true or false, "bool") end
    if call(f, "IsMouseMotionEnabled") ~= nil then add("motion", call(f, "IsMouseMotionEnabled") and true or false, "bool") end
    return rows
end

-- Developer layer: raw Lua values.
function P.RawRows(f)
    if not f then return { { v = "nothing picked", t = "note" } } end
    local rows = {}
    local function add(k, v, t) rows[#rows + 1] = { k = k, v = v, t = t or "raw" } end
    add("tostring", tostring(f))
    add("GetName", call(f, "GetName"))
    add("GetDebugName", call(f, "GetDebugName"))
    add("GetObjectType", call(f, "GetObjectType"))
    add("IsProtected", call(f, "IsProtected"))
    add("IsForbidden", call(f, "IsForbidden"))
    local l, b, w, h = call(f, "GetRect")
    add("GetRect", string.format("%s, %s, %s, %s", round(l, 2), round(b, 2), round(w, 2), round(h, 2)))
    add("GetScale", call(f, "GetScale"))
    add("GetEffectiveScale", call(f, "GetEffectiveScale"))
    add("GetAlpha", call(f, "GetAlpha"))
    add("GetEffectiveAlpha", call(f, "GetEffectiveAlpha"))
    add("GetNumChildren", call(f, "GetNumChildren"))
    add("GetNumRegions", call(f, "GetNumRegions"))
    add("GetSourceLocation", call(f, "GetSourceLocation"))
    for _, s in ipairs(P.Scripts(f)) do add(s[1], tostring(s[2])) end
    return rows
end

-- Saved variables of the host, A to Z, raw values.
function P.StateRows(h)
    local rows = {}
    if not h then return rows end
    for _, svName in ipairs(h.savedVariables or {}) do
        local t = _G[svName]
        rows[#rows + 1] = { k = svName, t = "group" }
        if type(t) ~= "table" then
            rows[#rows + 1] = { k = "", v = tostring(t), t = "raw" }
        else
            local keys = {}
            for k in pairs(t) do keys[#keys + 1] = k end
            table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
            for _, k in ipairs(keys) do
                local v = t[k]
                local shown
                if type(v) == "table" then
                    local n = 0
                    for _ in pairs(v) do n = n + 1 end
                    shown = "{" .. n .. "}"
                elseif type(v) == "string" then
                    shown = '"' .. (#v > 48 and (string.sub(v, 1, 45) .. "...") or v) .. '"'
                else
                    shown = tostring(v)
                end
                rows[#rows + 1] = { k = tostring(k), v = shown, t = "raw" }
            end
        end
    end
    return rows
end

-- Parts of the host: named frames that start with a host prefix.
function P.HostParts(h)
    local out = {}
    if not h then return out end
    local f = EnumerateFrames()
    local guard = 0
    while f and guard < 40000 do
        guard = guard + 1
        local n = call(f, "GetName")
        if n and not lib.own[f] then
            for _, pre in ipairs(h.prefixes or {}) do
                if string.sub(n, 1, #pre) == pre then out[#out + 1] = f break end
            end
        end
        f = EnumerateFrames(f)
    end
    table.sort(out, function(a, b) return P.Name(a) < P.Name(b) end)
    return out
end
