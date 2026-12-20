-- Turn-in groups: grouped by where each quest is turned in.
local ROOT = arg[1] or "."
local passed, failed = 0, 0
local function ok(c, m) if c then passed = passed + 1 print("PASS " .. m) else failed = failed + 1 print("FAIL " .. m) end end

local MAPS = { [1429] = { 0, 0, 3000, "Elwynn Forest" }, [1453] = { -500, -1500, 1500, "Stormwind City" }, [1431] = { 0, 2500, 3000, "Duskwood" } }
local function world(p) local m = MAPS[p.map] if not m then return nil end return m[1] + p.x * m[3], m[2] + p.y * m[3] end
local QM = {}
QM.pcallVal = function(fn, ...) if type(fn) ~= "function" then return nil end local okk, v = pcall(fn, ...) if okk then return v end end
QM.asNumber = function(v) return tonumber(v) end
QM.public = function(v) return v end
QM.questZoneKey = function(n) return n and string.lower(n) or nil end
local ACTORS = {
    [123] = { { { map = 1453, x = 0.72, y = 0.62 } }, "General Marcus Jonathan" },
    [3904] = { { { map = 1429, x = 0.49, y = 0.41 }, { map = 1431, x = 0.10, y = 0.10 } }, "Brother Paxton" },
    [56] = { { { map = 1431, x = 0.73, y = 0.46 } }, "Althea Ebonlocke" },
}
for i = 1, 4 do ACTORS[900 + i] = { { { map = 1431, x = 0.70 + i / 100, y = 0.45 } }, "Watcher " .. i } end
-- Turn-in spots from our own compiled tables (stubbed here by quest id).
local STOPS = {}
for id, a in pairs(ACTORS) do STOPS[id] = a[1][1] end
QM.Data = { Own = { TurnInStop = function(q) local p = STOPS[q] return p and { map = p.map, x = p.x, y = p.y } or nil end } }
QM.NAV = {
    yards = function(a, b)
        local ax, ay = world(a) local bx, by = world(b)
        if not (ax and bx) then return nil end
        return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
    end,
    PK = { actorPoints = function(id) local a = ACTORS[id] if a then return a[1], a[2] end return {} end },
    TL = { zoneOf = function(row) return row.zone end },
    Fly = {
        plan = function(here, dest)
            if dest.map ~= 1431 then return nil end
            return { a = { map = 1453, x = 0.66, y = 0.62, label = "Stormwind, Elwynn" }, b = { map = 1431, x = 0.77, y = 0.44, label = "Darkshire, Duskwood" } }
        end,
    },
}
QM.ZF = { mapName = function(m) return MAPS[m] and MAPS[m][4] end, RUN_YARDS_PER_MIN = 450 }
QM.NAV_ROADS = { nodes = { { 1429, 48, 42, "Northshire Abbey" }, { 1453, 70, 62, "Stormwind" }, { 1431, 74, 47, "Darkshire" }, { 1429, 45, 60, "Goldshire road" } } }
local c, e = loadfile(ROOT .. "/Questmeister/TurnIns.lua")
assert(c, e)
c("Questmeister", QM)
local TG = QM.TurnGroups
ok(TG ~= nil, "turn groups loaded")

local here = { map = 1429, x = 0.42, y = 0.65 }
local function entry(q, title, zone) return { row = { questID = q, title = title, zone = zone }, it = { qid = q, title = title } } end
local entries = {
    entry(56, "The Night Watch", "Duskwood"),
    entry(123, "Messenger to Stormwind", "Westfall"),
    entry(3904, "Rethban Ore", "Elwynn Forest"),
    entry(77777, "No Ender Here", "Redridge Mountains"),
}
local groups = TG.build(entries, here, { ["elwynn forest"] = true })
local names = {}
for _, g in ipairs(groups) do names[#names + 1] = g.name end
ok(table.concat(names, "|") == "Elwynn Forest|Stormwind City|Duskwood|Redridge Mountains", "order: current zone, then travel time, unknown last (" .. table.concat(names, "|") .. ")")
local G = {}
for _, g in ipairs(groups) do G[g.name] = g end
ok(G["Stormwind City"] and G["Stormwind City"].rows[1].row.questID == 123 and not G["Stormwind City"].rows[1].guessed, "Messenger to Stormwind groups under the turn-in spot zone, not the log header")
ok(TG.subLine(G["Elwynn Forest"].rows[1]):match("Northshire Abbey"), "Rethban Ore sub line names Northshire Abbey (" .. TG.subLine(G["Elwynn Forest"].rows[1]) .. ")")
ok(G["Elwynn Forest"].rows[1].place.dest.map == 1429, "nearest ender spawn picked")
ok(TG.subLine(G.Duskwood.rows[1]):match("Darkshire"), "The Night Watch sub line names Darkshire (" .. TG.subLine(G.Duskwood.rows[1]) .. ")")
ok(G["Elwynn Forest"].note == "here", "current zone note: here")
ok(G["Stormwind City"].note:match("^walk \194\183 ~%d+ min$"), "walk note: " .. G["Stormwind City"].note)
ok(G.Duskwood.note:match("^fly from Stormwind \194\183 ~%d+ min$"), "flight note: " .. G.Duskwood.note)
ok(G["Redridge Mountains"].note == "route unknown" and G["Redridge Mountains"].rows[1].guessed, "no ender: log zone, guessed, route unknown")
local lanes = io.open(ROOT .. "/Questmeister/Lanes.lua"):read("*a")
ok(G["Redridge Mountains"].rows[1].guessed and lanes:find("zone guessed", 1, true), "guessed rows get the dim 'zone guessed' tag on the second line")
local y = G["Elwynn Forest"].rows[1].yards
ok(y and math.abs(y - 750) < 1, "yards point at the real turn-in spot")
local a, b = TG.headText(G.Duskwood)
ok(a == "DUSKWOOD" and b == "1 turn-in", "header text: caps zone and count")

-- Collapse: more than 3 rows outside the current zone
local more = { entry(3904, "Rethban Ore", "Elwynn Forest") }
for i = 1, 4 do more[#more + 1] = entry(900 + i, "Watch " .. i, "Duskwood") end
local g2 = TG.build(more, here, { ["elwynn forest"] = true })
local dz
for _, g in ipairs(g2) do if g.name == "Duskwood" then dz = g end end
ok(dz and dz.closed and #dz.rows == 4, "a far group with more than 3 rows starts collapsed")
ok(dz.rows[1].yards <= dz.rows[2].yards and dz.rows[2].yards <= dz.rows[4].yards, "rows sorted by yards")
ok(not g2[1].closed, "current zone group stays open")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
