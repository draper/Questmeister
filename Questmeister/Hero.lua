-- Questmeister Hero.lua (0.2.7.18): the words for the "next step" hero at the top of
-- the Lodestar tracker. Pure text and state: the frame lives in Lodestar.lua.
--   line 1  the action        "Kill Dark Iron Dwarf · 0/6", "Turn in · <quest>"
--   line 2  where             "<place> · 340 yd NW · ~1 min · straight line"
--   line 3  why               "closest", "attunement step", ...
-- The route mode (H.TAGS) ends line 2 as a dim tag. It is "straight" until a road
-- graph can answer; set NAV.routeMode(entry) or entry.routeMode to "road" then.
local _, QM = ...
local H = {}
QM.Hero = H

H.DOT = " \194\183 "
H.DIM = "66707b"
H.TAGS = { straight = "straight line", road = "via road", road_est = "via road (est.)", flight = "via flight" }
H.ESCORT_YARDS = 12      -- within this many yards of the escort giver: talked to
H.FLAG_MOVE_YARDS = 15   -- recheck the terrain gate after the player moves this far
H.escort = {}            -- qid -> true once the escort has been started
H.flagCache = {}

local function has(s, pat, plain)
    if plain then
        pat = pat:gsub("%p", "%%%0")
    end
    return tostring(s):match(pat) ~= nil
end

local function nav()
    return QM.NAV
end

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- An objective's name without its numbers: "Dark Iron Dwarf slain: 0/6" -> "Dark Iron Dwarf".
local function strip(text)
    local out = tostring(text or "")
    for _ = 1, 3 do
        out = out:gsub("^%s*%d+%s*/%s*%d+%s*", "")
        out = out:gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
        out = out:gsub("%s*:%s*$", "")
        out = out:gsub("%s+slain$", "")
        out = out:gsub("%s+killed$", "")
    end
    return trim(out)
end
H.strip = strip

-- First unfinished objective of a live log row: { text, name, cls, have, need }.
function H.objective(row)
    local list = type(row) == "table" and row.objectives
    if type(list) ~= "table" then
        return nil
    end
    for _, o in ipairs(list) do
        if type(o) == "table" and not o.finished then
            local text = tostring(o.text or "")
            local have, need = tonumber(o.have or o.numFulfilled), tonumber(o.need or o.numRequired)
            if not (have and need) then
                local a, b = text:match("(%d+)%s*/%s*(%d+)")
                have, need = tonumber(a) or have, tonumber(b) or need
            end
            local cls = string.lower(tostring(o.type or ""))
            if cls == "" then
                if has(string.lower(text), "slain", true) then
                    cls = "monster"
                elseif have and need then
                    cls = "item"
                else
                    cls = "event"
                end
            end
            return { text = text, name = strip(text), cls = cls, have = have, need = need }
        end
    end
    return nil
end

local function countOf(o)
    if o and o.have and o.need and o.need > 1 then
        return o.have .. "/" .. o.need
    end
    return nil
end

local function withCount(line, o)
    local c = countOf(o)
    if c then
        -- 0.2.7.27: the mockup writes the count after a space ("Kill Kobold Laborers 3/12").
        return line .. " " .. c
    end
    return line
end

function H.isEscort(row, o)
    if not o then
        return false
    end
    if has(string.lower(o.text), "^%s*escort") then
        return true
    end
    return o.cls == "event" and has(string.lower(tostring(row and row.title or "")), "escort", true)
end

function H.escortName(row, o, fallback)
    local t = o and o.text or ""
    local n = t:match("^%s*[Ee]scort%s+(.-)%s+to%s") or t:match("^%s*[Ee]scort%s+(.+)$")
    n = n and strip(n)
    if not n or n == "" then
        n = tostring(row and row.title or ""):match("[Ee]scort%s+(.+)$")
    end
    if not n or n == "" then
        n = fallback or "the escort"
    end
    return n
end

function H.escortRunning(qid)
    return qid and H.escort[qid] and true or false
end

-- Called with the yards to the escort giver: close enough means the escort was started.
function H.noteEscort(qid, yards)
    if qid and type(yards) == "number" and yards <= H.ESCORT_YARDS then
        H.escort[qid] = true
    end
end

-- Forget escorts for quests that left the log.
function H.forget(live)
    for qid in pairs(H.escort) do
        if not live[qid] then
            H.escort[qid] = nil
        end
    end
end

-- A verb the objective text itself names, or nil to fall back to the objective type.
function H.textVerb(lt)
    lt = tostring(lt or "")
    if has(lt, "delivered", true) or has(lt, "^%s*deliver") then return "Deliver" end
    if has(lt, "filled", true) or has(lt, "stocked", true) then return "Fill" end
    if has(lt, "^%s*speak") or has(lt, "^%s*talk") then return "Talk to" end
    if has(lt, "slain", true) or has(lt, "^%s*kill") or has(lt, "^%s*slay") or has(lt, "^%s*defeat") then return "Kill" end
    if has(lt, "collected", true) then return "Collect" end
    return nil
end

local startsWithVerb = {
    talk = true, speak = true, deliver = true, protect = true, defend = true, survive = true,
    obtain = true, bring = true, place = true, plant = true, gather = true, slay = true, destroy = true,
    free = true, rescue = true, ["return"] = true, retrieve = true, investigate = true, kill = true,
    collect = true, use = true, defeat = true, burn = true, light = true, look = true,
}

-- Line 1. place is used by "Use <item> at <place>". Returns the text and the role
-- ("turn", "pick" or "quest").
function H.action(e, place)
    local row = type(e.row) == "table" and e.row or {}
    local title = tostring(e.title or row.title or ("Quest " .. tostring(e.qid or "")))
    if e.lane == "turn" then
        return "Turn in " .. title, "turn"
    elseif e.lane == "pick" then
        return "Pick up " .. title, "pick"
    end
    local o = H.objective(row)
    if not o then
        return "Finish " .. title, "quest"
    end
    local lt = string.lower(o.text)
    if H.isEscort(row, o) then
        local who = H.escortName(row, o, e.who)
        if H.escortRunning(e.qid) then
            return "Stay with " .. who, "quest"
        end
        return "Talk to " .. who .. " to start the escort", "quest"
    end
    if has(lt, "^%s*use%s") then
        local what = trim(o.name:gsub("^[Uu]se%s+", ""))
        if place and place ~= "" and not has(lt, " at ", true) then
            return "Use " .. what .. " at " .. place, "quest"
        end
        return "Use " .. what, "quest"
    end
    local verb = lt:match("^%s*(explore)%s") or lt:match("^%s*(discover)%s") or lt:match("^%s*(scout)%s")
        or lt:match("^%s*(visit)%s") or lt:match("^%s*(reach)%s")
    if verb then
        local rest = trim(o.name:gsub("^%a+%s+", ""))
        return "Explore " .. rest, "quest"
    end
    -- The verb follows what the objective text says, not only the game's objective type: a
    -- monster-type objective can be a crate to fill or an NPC to speak to.
    local first = lt:match("^%s*(%a+)")
    local said = not (first and startsWithVerb[first]) and H.textVerb(lt) or nil
    if said then
        return withCount(said .. " " .. o.name, o), "quest"
    end
    if o.cls == "monster" or o.cls == "player" then
        return withCount("Kill " .. o.name, o), "quest"
    elseif o.cls == "item" then
        return withCount("Collect " .. o.name, o), "quest"
    elseif o.cls == "object" then
        return withCount("Interact with " .. o.name, o), "quest"
    elseif o.cls == "reputation" then
        return "Earn standing with " .. o.name, "quest"
    end
    local first = lt:match("^%s*(%a+)")
    if first and startsWithVerb[first] then
        return withCount(o.name, o), "quest"
    end
    return withCount("Complete " .. o.name, o), "quest"
end

-- Where the quest's target lies, without the distance.
function H.placeName(e)
    local N = nav()
    local G = N and N.G
    if e.dest and G and G.where then
        local ok, zone, sub = pcall(G.where, e.dest)
        if ok and (sub or zone) then
            return sub or e.place or zone
        end
    end
    return e.place
end

-- "<NPC> · <town>" for a turn-in or a pick-up.
function H.whoWhere(e, here)
    local TG = QM.TurnGroups
    local who, town
    if e.lane == "turn" and TG and TG.place then
        local ok, p = pcall(TG.place, type(e.row) == "table" and e.row or {}, here)
        if ok and type(p) == "table" then
            who, town = p.who, p.town
        end
    end
    who = who or e.who
    if not town and TG and TG.townAt and e.dest then
        local ok, t = pcall(TG.townAt, e.dest)
        town = ok and t or nil
    end
    town = town or H.placeName(e)
    local parts = {}
    if who and who ~= "" then
        parts[#parts + 1] = who
    end
    if town and town ~= "" then
        parts[#parts + 1] = town
    end
    return table.concat(parts, H.DOT)
end

-- 8-point compass word from the player to a point, or nil.
function H.compass(here, dest)
    local N = nav()
    local G = N and N.G
    if not (here and dest and G and G.compass) then
        return nil
    end
    local ok, name = pcall(G.compass, here, dest)
    if ok and type(name) == "string" then
        return name
    end
    return nil
end

function H.minutesText(here, dest)
    local N = nav()
    if not (here and dest and N and N.minutes) then
        return nil
    end
    local ok, m = pcall(N.minutes, here, dest)
    if ok and type(m) == "number" then
        return "~" .. math.max(1, math.floor(m + 0.5)) .. " min"
    end
    return nil
end

-- "340 yd NW", "right here", or "~4 min" only when yards are unknown.
function H.distanceParts(here, dest)
    local N = nav()
    local parts = {}
    if not (here and dest and N) then
        return parts
    end
    local yd = N.yards and N.yards(here, dest)
    local c = H.compass(here, dest)
    if type(yd) == "number" then
        if c == "here" or yd < 8 then
            parts[#parts + 1] = "right here"
        else
            parts[#parts + 1] = string.format("%d yd%s", math.floor(yd + 0.5), c and (" " .. c) or "")
        end
    end
    -- 0.2.7.27: no "~N min" on line 2 (place, distance, direction, tag only).
    return parts
end

-- Yards with thousands grouped by commas: 2100 -> "2,100".
function H.groupYards(n)
    local s = tostring(math.floor(n + 0.5))
    while true do
        local k
        s, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
        if k == 0 then
            break
        end
    end
    return s
end

-- Distance to a turn-in or pick-up NPC: "2,100 yd", "right here", or "distance unknown".
function H.whoDistance(here, dest, route)
    if route and type(route.yards) == "number" then
        if route.yards < 8 then
            return "right here"
        end
        return H.groupYards(route.yards) .. " yd"
    end
    local N = nav()
    local yd = here and dest and N and N.yards and N.yards(here, dest)
    if type(yd) ~= "number" and here and dest and N and N.seaYards then
        -- The other continent: the way there by boat or zeppelin.
        local okS, sea = pcall(N.seaYards, here, dest)
        yd = okS and sea or nil
    end
    if type(yd) ~= "number" then
        return "distance unknown"
    end
    if yd < 8 then
        return "right here"
    end
    return H.groupYards(yd) .. " yd"
end

-- True when a turn-in or pick-up has no known NPC spot, or no yards can be worked out.
function H.whoUnknown(info, here)
    if not info or info.role == "quest" then
        return false
    end
    return H.whoDistance(here, info.dest, info.route) == "distance unknown"
end

-- The route mode: "straight" until a road graph answers.
function H.routeMode(e)
    local N = nav()
    if N and type(N.routeMode) == "function" then
        local ok, m = pcall(N.routeMode, e)
        if ok and H.TAGS[m] then
            return m
        end
    end
    if type(e) == "table" and H.TAGS[e.routeMode] then
        return e.routeMode
    end
    return "straight"
end

function H.tagText(mode)
    return "|cff" .. H.DIM .. (H.TAGS[mode] or H.TAGS.straight) .. "|r"
end

-- Line 2. override replaces the place and distance (a flight leg).
-- 0.2.7.20: "N yd <compass>" and "~N min" from a road route (RoadRoute.describe).
function H.routeParts(R)
    local parts = {}
    if type(R.yards) == "number" then
        if R.yards < 8 then
            parts[#parts + 1] = "right here"
        else
            -- 0.2.7.26: "here" never follows a nonzero distance.
            local c = R.compass
            if c == "here" then
                c = nil
            end
            parts[#parts + 1] = H.groupYards(R.yards) .. " yd" .. (c and (" " .. c) or "")
        end
    end
    -- 0.2.7.27: no "~N min" on line 2 (place, distance, direction, tag only).
    return parts
end

-- 0.2.7.27: true when a quest step has no known spot, or no yards can be worked out.
function H.questUnknown(info, here)
    if not info or info.role ~= "quest" then
        return false
    end
    local R = info.route
    if R and type(R.yards) == "number" then
        return false
    end
    local N = nav()
    local yd = here and info.dest and N and N.yards and N.yards(here, info.dest)
    return type(yd) ~= "number"
end
H.UNKNOWN = "distance unknown"
local function grey(s)
    return "|cff9aa4af" .. s .. "|r"
end
local function white(s)
    return "|cffe8edf2" .. s .. "|r"
end
-- 0.2.7.27: the approved mockup line 2 is the distance in white, two spaces, then
-- the place in grey: "220 yd  Hogger Hill". No compass word, route tag or minutes.
-- A flight leg keeps its flight wording and tag.
local function yardsOnly(s)
    if s == "right here" or s == H.UNKNOWN then
        return s
    end
    return (s:match("^(.-yd)")) or s
end

function H.line2(info, here, override)
    local parts = {}
    local mode = info.mode
    local R = info.route
    if not override and R and R.flightText then
        -- 0.2.7.21: the flight wording; the tag keeps its own route mode.
        parts[1] = R.flightText
        parts[#parts + 1] = H.tagText(mode)
        return table.concat(parts, H.DOT)
    elseif override then
        parts[1] = override
        parts[#parts + 1] = H.tagText("flight")
        return table.concat(parts, H.DOT)
    end
    local dist
    if info.role == "quest" then
        local onRoad = R and (mode == "road" or mode == "road_est")
        local dp = onRoad and H.routeParts(R) or H.distanceParts(here, info.dest)
        if H.questUnknown(info, here) or #dp == 0 then
            -- 0.2.7.27: no known spot (for example a dungeon drop with no map point).
            dist = H.UNKNOWN
        else
            dist = yardsOnly(dp[1])
        end
    else
        dist = H.whoDistance(here, info.dest, R)
    end
    parts[#parts + 1] = white(dist)
    if info.where and info.where ~= "" then
        parts[#parts + 1] = grey(info.where)
    end
    return table.concat(parts, "  ")
end

-- True when the straight line from here to dest crosses a cliff face (the terrain gate).
-- Water has no data in this build, so only cliffs flag a route.
function H.flagged(here, dest, qid)
    local N = nav()
    local G = N and N.G
    if not (here and dest and G and G.crossing) then
        return false
    end
    local c = H.flagCache[qid or 0]
    if c and c.dest == dest and c.map == here.map then
        local yd = N.yards and N.yards(here, { map = here.map, x = c.x, y = c.y })
        if yd and yd < H.FLAG_MOVE_YARDS then
            return c.flag
        end
    end
    local ok, r = pcall(G.crossing, here, dest)
    local flag = ok and r == "cliff" or false
    H.flagCache[qid or 0] = { dest = dest, map = here.map, x = here.x, y = here.y, flag = flag }
    return flag
end

-- Line 3: one short reason from the existing ranking.
function H.why(e, ctx)
    ctx = ctx or {}
    if ctx.chosen and e.qid == ctx.chosen then
        return "you picked it"
    end
    local RR = QM.RoadRoute
    local safer = RR and RR.saferSecs and RR.saferSecs(e)
    if safer then
        return "safer road, +" .. safer .. " sec"
    end
    if QM.Attune and QM.Attune.isStep and e.qid and QM.Attune.isStep(e.qid) then
        return "attunement step"
    end
    if e.lane == "turn" then
        local n = ctx.turnGroupSize and ctx.turnGroupSize(e) or 1
        if n and n >= 2 then
            return "finishes a turn-in group"
        end
        if ctx.nearest and ctx.nearest == e.qid then
            return "closest"
        end
        return "ready to turn in"
    elseif e.lane == "pick" then
        return "best XP per minute"
    end
    if e.starred or (ctx.nearest and ctx.nearest == e.qid) then
        return "closest"
    end
    return "next on your route"
end

function H.build(e, nextE, here, ctx)
    local place = H.placeName(e)
    local action, role = H.action(e, place)
    local where
    if role == "quest" then
        where = place or ""
    else
        where = H.whoWhere(e, here)
    end
    local info = {
        action = action, role = role, where = where, dest = e.dest, qid = e.qid,
        mode = H.routeMode(e), why = H.why(e, ctx),
    }
    if nextE then
        local np = H.placeName(nextE)
        local na, nrole = H.action(nextE, np)
        local nw = (nrole == "quest") and np or H.whoWhere(nextE, here)
        local t = "Then: " .. na
        if nw and nw ~= "" then
            t = t .. H.DOT .. nw
        end
        info.next = t
    end
    return info
end
