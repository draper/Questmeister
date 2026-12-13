-- Addon Inspector, library core (0.1).
-- Bundled inside a host addon, on the MacApp / Lightspeed Pascal model: the
-- debugger ships with the program. Read-only: it reads the UI and never changes it.
-- Costs nothing until opened. Loading this file only builds plain tables and a
-- slash command entry. No frames, events or timers exist until the first open.
-- Exception: if the error buffer flag is on, the host's ADDON_LOADED call starts it.
-- No AI or language model is involved anywhere: commands are a fixed word list.

local MINOR = 1
local lib = AddonInspectorLib
if lib and (lib.minor or 0) >= MINOR then
    return -- an equal or newer copy is loaded; the other library files see this and skip
end
lib = lib or {}
AddonInspectorLib = lib
lib.minor = MINOR
lib.loadingMinor = MINOR
lib.version = "0.1"

-- The one error-buffer switch. Shipped builds keep it OFF.
-- Saved per host as settings.errorBuffer; /ainspect errors on|off flips it.
lib.ERROR_BUFFER_SHIPPED_DEFAULT = false

lib.defaults = {
    errorBuffer = lib.ERROR_BUFFER_SHIPPED_DEFAULT,
    scale = nil,        -- nil = fit to screen
    layer = nil,        -- last layer shown; nil = host's first view
    helpSeen = false,   -- first-run help line
    point = nil,        -- saved panel position
}

lib.own = setmetatable({}, { __mode = "k" })   -- frames this library made (never inspected as targets)
lib.hosts = {}
lib.hostOrder = {}
lib.ctx = { host = nil, sel = nil, stack = nil, layer = nil }

local CHAT = "|cff87ccffAddon Inspector|r "
function lib.Say(text)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage(CHAT .. tostring(text))
    end
end

---------------------------------------------------------------------------
-- Hosts. Inspection is mandatory: a host cannot turn any of it off.
-- Authors may only pick the first view and add decorated views.
---------------------------------------------------------------------------
function lib:RegisterHost(name, spec)
    spec = spec or {}
    local h = lib.hosts[name]
    if not h then
        h = { name = name }
        lib.hosts[name] = h
        lib.hostOrder[#lib.hostOrder + 1] = name
    end
    -- Info the host offers (all optional, all read lazily)
    h.version = spec.version
    h.settings = spec.settings
    h.state = spec.state
    h.prefixes = spec.prefixes or { name }
    h.savedVariables = spec.savedVariables or {}
    h.style = spec.style
    -- The only two author choices
    h.firstView = spec.firstView
    h.views = spec.views or {}
    return h
end

function lib:Host(name)
    name = name or lib.ctx.host or lib.hostOrder[1]
    return name and lib.hosts[name] or nil, name
end

function lib:Settings(name)
    local h = lib:Host(name)
    local t
    if h and type(h.settings) == "function" then
        local ok, r = pcall(h.settings)
        if ok and type(r) == "table" then t = r end
    end
    if not t then
        lib.sessionSettings = lib.sessionSettings or {}
        t = lib.sessionSettings
    end
    for k, v in pairs(lib.defaults) do
        if t[k] == nil and v ~= nil then t[k] = v end
    end
    return t
end

function lib:HostVersion(name)
    local h = lib:Host(name)
    if not h then return "?" end
    local v = h.version
    if type(v) == "function" then
        local ok, r = pcall(v)
        v = ok and r or nil
    end
    return v and tostring(v) or "?"
end

-- Called from the host's own ADDON_LOADED handler. Only does work when the
-- error buffer flag is on.
function lib:HostReady(name)
    local s = lib:Settings(name)
    if s.errorBuffer and lib.Errors then
        lib.Errors.Start()
    end
end

---------------------------------------------------------------------------
-- Profiler registry. Stub only in 0.1: nothing here runs.
-- Planned: CPU from C_AddOnProfiler, memory on a slow C_Timer while open only.
---------------------------------------------------------------------------
lib.profilers = {}
function lib:RegisterProfiler(id, spec)
    spec.id = id
    for i = 1, #lib.profilers do
        if lib.profilers[i].id == id then lib.profilers[i] = spec return end
    end
    lib.profilers[#lib.profilers + 1] = spec
end
lib:RegisterProfiler("cpu", { label = "CPU per addon", source = "C_AddOnProfiler", cadence = "on demand", running = false,
    available = function() return C_AddOnProfiler ~= nil end })
lib:RegisterProfiler("memory", { label = "Memory per addon", source = "UpdateAddOnMemoryUsage", cadence = "slow C_Timer, only while open", running = false,
    available = function() return UpdateAddOnMemoryUsage ~= nil end })

---------------------------------------------------------------------------
-- State decoration (opt-in). Stub: stores schemas, holds tables weakly.
---------------------------------------------------------------------------
lib.described = {}
function lib:Describe(addonName, tableRef, schema)
    if type(addonName) ~= "string" or type(tableRef) ~= "table" then return end
    lib.described[addonName] = { schema = schema or {}, refs = setmetatable({ tableRef }, { __mode = "v" }) }
end

---------------------------------------------------------------------------
-- Renderer registry: value type -> display. Read-only displays only.
---------------------------------------------------------------------------
lib.renderers = {
    text  = function(d) return tostring(d.v or ""), "text", false end,
    mono  = function(d) return tostring(d.v or ""), "text", true end,
    note  = function(d) return tostring(d.v or ""), "text3", false end,
    link  = function(d) return tostring(d.v or ""), "rim", true end,
    bool  = function(d) if d.v then return "yes", "probe", true end return "no", "text3", true end,
    error = function(d) return tostring(d.v or ""), "err", true end,
    group = function(d) return "", "text2", false end,
    raw   = function(d) return tostring(d.v), "text2", true end,
}

---------------------------------------------------------------------------
-- Open, close, select
---------------------------------------------------------------------------
function lib:Open(hostName, layer)
    local h, name = lib:Host(hostName)
    lib.ctx.host = name
    local s = lib:Settings(name)
    local p = lib.Panel.Build()
    lib.ctx.layer = layer or lib.ctx.layer or s.layer or (h and h.firstView) or "overview"
    p:Show()
    lib.Panel.Refresh()
end

function lib:Close()
    if lib.Panel.frame then lib.Panel.frame:Hide() end
    if lib.Reticle and lib.Reticle.Cancel then lib.Reticle.Cancel() end
end

function lib:IsOpen()
    return lib.Panel.frame and lib.Panel.frame:IsShown() or false
end

function lib:Toggle(hostName)
    if lib:IsOpen() then lib:Close() else lib:Open(hostName) end
end

function lib:SetLayer(layer)
    lib.ctx.layer = layer
    lib:Settings().layer = layer
    if lib:IsOpen() then lib.Panel.Refresh() end
end

function lib:Select(frame, stack)
    lib.ctx.sel = frame
    if stack then lib.ctx.stack = stack end
    lib:Settings().helpSeen = true
    if not lib:IsOpen() then lib:Open() else lib.Panel.Refresh() end
end

function lib:SetErrorBuffer(on)
    local s = lib:Settings()
    s.errorBuffer = on and true or false
    if on then lib.Errors.Start() else lib.Errors.Stop() end
    lib.Say("error buffer " .. (on and "on" or "off") .. " (saved; shipped default is off)")
    if lib:IsOpen() then lib.Panel.Refresh() end
end

---------------------------------------------------------------------------
-- Commands: a fixed word list, plain Lua matching.
---------------------------------------------------------------------------
local HELP = "/ainspect toggle | show | hide | pick | overview | details | developer | report | errors [on|off] | status | reset | help"

function lib:Command(msg, hostName)
    local words = {}
    for w in string.gmatch(string.lower(msg or ""), "%S+") do words[#words + 1] = w end
    local c, a = words[1] or "toggle", words[2]
    if hostName then lib.ctx.host = hostName end
    if c == "toggle" then lib:Toggle(hostName)
    elseif c == "show" or c == "open" then lib:Open(hostName)
    elseif c == "hide" or c == "close" then lib:Close()
    elseif c == "pick" then
        lib.Reticle.Begin("click")
    elseif c == "overview" or c == "details" or c == "developer" then
        lib:Open(hostName, c); lib:SetLayer(c)
    elseif c == "view" and a then
        lib:Open(hostName, a); lib:SetLayer(a)
    elseif c == "report" then
        lib:Open(hostName); lib.Panel.ShowReport()
    elseif c == "errors" then
        if a == "on" then lib:SetErrorBuffer(true)
        elseif a == "off" then lib:SetErrorBuffer(false)
        else lib.Say("error buffer is " .. (lib:Settings().errorBuffer and "on" or "off") .. ". Use /ainspect errors on or /ainspect errors off.") end
    elseif c == "status" then
        local s = lib:Settings()
        lib.Say("version " .. lib.version .. ", host " .. tostring(lib.ctx.host or lib.hostOrder[1]) .. ", panel " .. (lib:IsOpen() and "open" or (lib.Panel.frame and "closed" or "never opened, zero cost"))
            .. ", error buffer " .. (s.errorBuffer and "on" or "off") .. ", profiler not in this build")
    elseif c == "reset" then
        local s = lib:Settings()
        s.point, s.scale, s.layer, s.helpSeen = nil, nil, nil, false
        if lib.Panel.frame then lib.Panel.Place() end
        lib.Say("panel position, scale and first-run help reset")
    else
        lib.Say(HELP)
    end
end

SLASH_ADDONINSPECTOR1 = "/ainspect"
SLASH_ADDONINSPECTOR2 = "/addoninspector"
SlashCmdList.ADDONINSPECTOR = function(msg) AddonInspectorLib:Command(msg) end
