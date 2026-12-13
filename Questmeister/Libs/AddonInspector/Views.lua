-- Addon Inspector views, as data. The panel draws whatever this table says.
-- Positions are relative to the panel body (1108 x 664). Hosts may add views.
local lib = AddonInspectorLib
if not lib or lib.loadingMinor ~= 1 then return end

local function hostStateRows(ctx)
    local h = lib:Host()
    local rows = {}
    if h and type(h.state) == "function" then
        local ok, r = pcall(h.state)
        if ok and type(r) == "table" then rows = r end
    end
    if #rows == 0 then rows[1] = { v = "This addon describes no live state. Raw state is in Developer.", t = "note" } end
    rows[#rows + 1] = { k = "Combat", v = InCombatLockdown and InCombatLockdown() or false, t = "bool" }
    return rows
end

local function versionRows(ctx)
    local _, hn = lib:Host()
    local v, build, _, iface = GetBuildInfo()
    return {
        { k = hn or "Host", v = lib:HostVersion(hn) },
        { k = "Inspector", v = lib.version },
        { k = "Game client", v = tostring(v) .. " build " .. tostring(build) },
        { k = "Interface", v = tostring(iface) },
        { k = "Character", v = tostring(UnitName("player")) .. ", level " .. tostring(UnitLevel("player")), t = "text" },
        { k = "Addons loaded", v = tostring(lib.Probe.AddonCount()) },
    }
end

local function treeRows(ctx)
    local P = lib.Probe
    local rows = {}
    local f = ctx.sel
    if ctx.stack and #ctx.stack > 0 then
        rows[#rows + 1] = { k = "Under the cursor (top first)", t = "group" }
        for i, s in ipairs(ctx.stack) do rows[#rows + 1] = { k = tostring(i), v = P.Name(s), t = "link", link = s } end
    end
    if f then
        rows[#rows + 1] = { k = "Parent chain", t = "group" }
        for _, p in ipairs(P.ParentChain(f, 12)) do rows[#rows + 1] = { v = P.Name(p), t = "link", link = p } end
        local kids, n = P.Children(f, 40)
        rows[#rows + 1] = { k = "Children (" .. n .. ")", t = "group" }
        for _, c in ipairs(kids) do rows[#rows + 1] = { v = P.Name(c), t = "link", link = c } end
    end
    if #rows == 0 then rows[1] = { v = "Drag the reticle onto anything to fill the tree.", t = "note" } end
    return rows
end

local function partsRows(ctx)
    local P = lib.Probe
    local rows = {}
    for _, f in ipairs(P.HostParts(lib:Host())) do
        rows[#rows + 1] = { v = P.Name(f), t = "link", link = f, sel = (f == ctx.sel) }
    end
    if #rows == 0 then rows[1] = { v = "no named parts found", t = "note" } end
    return rows
end

local function profilerRows(ctx)
    local rows = { { v = "Not in this build. Registered profilers, none running:", t = "note" } }
    for _, p in ipairs(lib.profilers) do
        local ok, av = pcall(p.available)
        rows[#rows + 1] = { k = p.label, v = p.source .. ", " .. p.cadence .. ", " .. ((ok and av) and "API present" or "API missing") .. ", not running", t = "raw" }
    end
    return rows
end

lib.views = {
    {
        id = "overview", label = "Overview", status = true,
        zones = {
            { id = "picked", title = "Picked frame", x = 0, y = 54, w = 440, h = 610, keyW = 120, rows = function(ctx) return lib.Probe.OverviewRows(ctx.sel) end },
            { id = "now", title = "What it is doing now", x = 446, y = 54, w = 330, h = 610, rows = hostStateRows },
            { id = "errors", title = "Errors", x = 782, y = 54, w = 326, h = 302, keyW = 72, rows = function() return lib.Errors.Rows(false) end },
            { id = "versions", title = "Versions", x = 782, y = 362, w = 326, h = 302, rows = versionRows },
        },
    },
    {
        id = "details", label = "Details",
        zones = {
            { id = "parts", titleFn = function() local _, hn = lib:Host() return (hn or "Addon") .. " parts" end, x = 0, y = 0, w = 328, h = 664, rows = partsRows },
            { id = "selected", title = "Selected part", x = 334, y = 0, w = 384, h = 664, rows = function(ctx) return lib.Probe.DetailsRows(ctx.sel) end },
            { id = "state", title = "State", x = 724, y = 0, w = 384, h = 664, rows = function() return lib.Probe.StateRows(lib:Host()) end },
        },
    },
    {
        id = "developer", label = "Developer",
        zones = {
            { id = "tree", title = "Tree", x = 0, y = 0, w = 328, h = 478, keyW = 40, rows = treeRows },
            { id = "detail", title = "Detail", x = 334, y = 0, w = 384, h = 478, keyW = 128, rows = function(ctx) return lib.Probe.RawRows(ctx.sel) end },
            { id = "rawstate", title = "State, raw", x = 724, y = 0, w = 384, h = 478, rows = function() return lib.Probe.StateRows(lib:Host()) end },
            { id = "errlog", title = "Errors", x = 0, y = 484, w = 660, h = 180, keyW = 72, rows = function() return lib.Errors.Rows(true) end, chip = "errorBuffer" },
            { id = "profiler", title = "Profiler", x = 666, y = 484, w = 442, h = 180, keyW = 120, rows = profilerRows },
        },
    },
}
