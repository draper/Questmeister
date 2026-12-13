-- Addon Inspector copy report: plain text the user selects and copies
-- (addons cannot write to the clipboard). Sends nothing anywhere.
local lib = AddonInspectorLib
if not lib or lib.loadingMinor ~= 1 then return end

local R = {}
lib.Report = R

function R.GameText()
    local v, build = GetBuildInfo()
    return tostring(v) .. " build " .. tostring(build)
end

function R.Build()
    local P = lib.Probe
    local h, hn = lib:Host()
    hn = hn or "Addon"
    local out = {}
    local function line(s) out[#out + 1] = s or "" end
    line(hn .. " Inspector report")
    line("Made " .. date("%Y-%m-%d %H:%M"))
    line("Read-only: this tool only reads the UI and never changes it.")
    line()
    line("Versions")
    line("  " .. hn .. " " .. lib:HostVersion(hn))
    line("  Inspector " .. lib.version)
    line("  Game " .. R.GameText())
    line("  Character " .. tostring(UnitName("player")) .. ", level " .. tostring(UnitLevel("player")))
    line()
    local f = lib.ctx.sel
    if f then
        line("Picked frame")
        for _, r in ipairs(P.OverviewRows(f)) do
            if r.v ~= nil then line("  " .. ((r.k and r.k ~= "") and (r.k .. ": ") or "    ") .. tostring(r.v)) end
        end
    else
        line("Picked frame: none")
    end
    line()
    local s = lib:Settings()
    if not s.errorBuffer then
        line("Error buffer: off")
        line("  (errors were not kept; this does not mean there were none)")
    else
        line("Error buffer: on")
        line("Errors (" .. #lib.Errors.list .. ")")
        for _, e in ipairs(lib.Errors.list) do
            line("  " .. e.time .. "  " .. e.addon .. ": " .. e.msg .. (e.count > 1 and ("  x" .. e.count) or ""))
        end
    end
    line()
    line("State summary")
    if h and type(h.state) == "function" then
        local ok, rows = pcall(h.state)
        if ok and type(rows) == "table" then
            for _, r in ipairs(rows) do line("  " .. tostring(r.k) .. ": " .. tostring(r.v)) end
        end
    end
    line("  Combat: " .. tostring(InCombatLockdown and InCombatLockdown() or false))
    return table.concat(out, "\n")
end
