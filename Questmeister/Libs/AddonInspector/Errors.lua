-- Addon Inspector error buffer. OFF by default in shipped builds
-- (lib.ERROR_BUFFER_SHIPPED_DEFAULT). When on, our handler sits in front of the
-- previous error handler and always calls it, so other addons keep working.
local lib = AddonInspectorLib
if not lib or lib.loadingMinor ~= 1 then return end

local E = { list = {}, byKey = {}, total = 0, blocked = 0, cap = 50, running = false }
lib.Errors = E

local function addonOf(text)
    return string.match(text or "", "[Aa]dd[Oo]ns[/\\]([^/\\:]+)") or "Unattributed"
end

function E.Record(msg, sort)
    msg = tostring(msg or "?")
    if #msg > 400 then msg = string.sub(msg, 1, 400) .. "..." end
    local stack = debugstack and debugstack(4) or ""
    if #stack > 1200 then stack = string.sub(stack, 1, 1200) end
    local key = msg
    local e = E.byKey[key]
    E.total = E.total + 1
    if sort ~= "error" then E.blocked = E.blocked + 1 end
    if e then
        e.count = e.count + 1
        e.time = date("%H:%M:%S")
        return
    end
    e = { msg = msg, stack = stack, sort = sort or "error", count = 1, time = date("%H:%M:%S"), addon = addonOf(msg .. "\n" .. stack) }
    E.byKey[key] = e
    table.insert(E.list, 1, e)
    if #E.list > E.cap then
        local old = table.remove(E.list)
        E.byKey[old.msg] = nil
    end
end

local function handler(msg, ...)
    if E.running then pcall(E.Record, msg, "error") end
    if E.prev then return E.prev(msg, ...) end
end
E.handler = handler

function E.Start()
    if E.running then return end
    E.running = true
    if geterrorhandler and seterrorhandler and geterrorhandler() ~= handler then
        E.prev = geterrorhandler()
        seterrorhandler(handler)
    end
    if not E.frame then
        E.frame = CreateFrame("Frame")
        lib.own[E.frame] = true
        E.frame:SetScript("OnEvent", function(_, event, a1, a2)
            if not E.running then return end
            if event == "LUA_WARNING" then
                pcall(E.Record, tostring(a2 or a1), "warning")
            else
                pcall(E.Record, event .. ": " .. tostring(a1) .. " " .. tostring(a2), "blocked")
            end
        end)
    end
    for _, ev in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "MACRO_ACTION_BLOCKED", "MACRO_ACTION_FORBIDDEN", "LUA_WARNING" }) do
        pcall(E.frame.RegisterEvent, E.frame, ev)
    end
end

function E.Stop()
    E.running = false
    if E.frame then E.frame:UnregisterAllEvents() end
    -- Hand the handler back only if nobody chained after us.
    if geterrorhandler and seterrorhandler and geterrorhandler() == handler and E.prev then
        seterrorhandler(E.prev)
    end
end

function E.ChainText()
    if not E.running then return "not installed (error buffer off)" end
    if geterrorhandler and geterrorhandler() == handler then return "intact, ours is in front" end
    return "another handler is in front of ours"
end

function E.Rows(full)
    local s = lib:Settings()
    if not s.errorBuffer then
        return {
            { k = "Error buffer", v = "off", t = "mono" },
            { v = "Errors are not being kept, so an empty list here does not mean no errors.", t = "note" },
            { v = "Turn on with /ainspect errors on (shipped default is off).", t = "note" },
        }
    end
    local rows = { { k = "Error buffer", v = "on, " .. #E.list .. " kept, " .. E.total .. " seen", t = "mono" } }
    if full then rows[#rows + 1] = { k = "Handler chain", v = E.ChainText(), t = "note" } end
    if #E.list == 0 then rows[#rows + 1] = { v = "no errors since the buffer started", t = "note" } end
    for _, e in ipairs(E.list) do
        rows[#rows + 1] = { k = e.time, v = e.addon .. ": " .. e.msg .. (e.count > 1 and ("  x" .. e.count) or ""), t = (e.sort == "error") and "error" or "mono" }
        if full then
            for ln in string.gmatch(e.stack, "[^\n]+") do rows[#rows + 1] = { k = "", v = ln, t = "raw" } end
        end
    end
    return rows
end
