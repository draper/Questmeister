-- Guide me: pick several quests, then send them into the trip in proximity
-- order from the player's current position. Plain Shift + left click toggles
-- a pick. With a chat box open, Shift + left click links the quest and does
-- not pick. Ctrl + Shift + left click opens the Suppress menu.
-- Placeholder look lives in GuideMe.STYLE until a design mockup lands.
local _, QM = ...

QM = QM or {}
local NAV = QM.NAV

local GM = {
    picks = {},
    order = {},
    guiding = false,
    guideTotal = 0,
    guideDone = 0,
    boundChar = nil,
    pending = nil,
}
QM.GuideMe = GM

-- One restyle place for the placeholder button, clear control, and pick mark.
GM.STYLE = {
    buttonLabel = "Guide me",
    clearLabel = "Clear picks",
    twinmapTone = "accent",
    twinmapNote = "Picked",
    -- #56B4FF. Picks are a light tint with a 1 px edge. The current stop uses the full colour.
    pick = { 86 / 255, 180 / 255, 255 / 255 },
    nativeWash = { 86 / 255, 180 / 255, 255 / 255, 0.18 },
    nativeInset = { 86 / 255, 180 / 255, 255 / 255, 1 },
    nativeText = { 86 / 255, 180 / 255, 255 / 255 },
    hint = "Shift-click a quest to pick it. Guide me routes the picks from here.",
}

local function num(v)
    v = tonumber(v)
    if type(v) ~= "number" or v ~= v then
        return nil
    end
    return v
end

local function realmPending()
    if GM.charKey() then
        return false
    end
    if type(UnitName) ~= "function" then
        return false
    end
    local ok, name = pcall(UnitName, "player")
    return ok and type(name) == "string" and name ~= ""
end

function GM.charKey()
    if QM.characterKey then
        local ok, key = pcall(QM.characterKey)
        if ok and type(key) == "string" and key ~= "" then
            return key
        end
        return nil
    end
    local name, realm
    if type(UnitName) == "function" then
        local ok, value = pcall(UnitName, "player")
        if ok and type(value) == "string" and value ~= "" then
            name = value
        end
    end
    if type(GetRealmName) == "function" then
        local ok, value = pcall(GetRealmName)
        if ok and type(value) == "string" and value ~= "" then
            realm = value
        end
    end
    if name and realm then
        return name .. "-" .. realm
    end
    return nil
end

local function store(create)
    local db = QUESTMEISTER_DB
    if type(db) ~= "table" then
        if not create then
            return nil
        end
        QUESTMEISTER_DB = {}
        db = QUESTMEISTER_DB
    end
    local key = GM.charKey()
    if not key then
        return nil
    end
    -- Same Name-Realm key the Twinmap bridge uses for per-character choices.
    if type(db.twinmapByChar) ~= "table" then
        if not create then
            return nil
        end
        db.twinmapByChar = {}
    end
    if type(db.twinmapByChar[key]) ~= "table" then
        if not create then
            return nil
        end
        db.twinmapByChar[key] = {}
    end
    return db.twinmapByChar[key]
end

local function copyPicks(src)
    local picks, order = {}, {}
    if type(src) ~= "table" then
        return picks, order
    end
    local list = src.order or src.picks or src
    if type(src.picks) == "table" and src.order == nil then
        list = src.picks
    end
    if type(src.order) == "table" then
        for _, qid in ipairs(src.order) do
            qid = num(qid)
            local rec = type(src.picks) == "table" and src.picks[qid] or src.picks and src.picks[tostring(qid)]
            if qid and not picks[qid] then
                picks[qid] = {
                    qid = qid,
                    title = type(rec) == "table" and rec.title or (type(rec) == "string" and rec) or nil,
                }
                order[#order + 1] = qid
            end
        end
    end
    if type(src.picks) == "table" then
        for qid, rec in pairs(src.picks) do
            qid = num(qid)
            if qid and not picks[qid] then
                picks[qid] = {
                    qid = qid,
                    title = type(rec) == "table" and rec.title or (type(rec) == "string" and rec) or nil,
                }
                order[#order + 1] = qid
            end
        end
    elseif type(list) == "table" and src.order == nil and src.picks == nil then
        for _, rec in ipairs(list) do
            local qid = num(type(rec) == "table" and (rec.qid or rec.questID) or rec)
            if qid and not picks[qid] then
                picks[qid] = {
                    qid = qid,
                    title = type(rec) == "table" and rec.title or nil,
                }
                order[#order + 1] = qid
            end
        end
    end
    return picks, order
end

function GM.persist()
    if realmPending() then
        GM.pending = {
            picks = GM.picks,
            order = GM.order,
            guiding = GM.guiding,
        }
        return
    end
    local slot = store(true)
    if type(slot) ~= "table" then
        return
    end
    local picks = {}
    for qid, rec in pairs(GM.picks) do
        picks[qid] = { qid = qid, title = rec.title }
    end
    local order = {}
    for i, qid in ipairs(GM.order) do
        order[i] = qid
    end
    slot.guidePicks = picks
    slot.guideOrder = order
    slot.guideMe = GM.guiding and true or false
    GM.pending = nil
end

function GM.load()
    if realmPending() then
        return
    end
    local pending = GM.pending
    local slot = store(false)
    local picks, order = {}, {}
    local guiding = false
    if type(slot) == "table" then
        picks, order = copyPicks({ picks = slot.guidePicks, order = slot.guideOrder })
        guiding = slot.guideMe == true
    end
    if pending then
        picks, order = copyPicks(pending)
        guiding = pending.guiding and true or false
        GM.pending = nil
    end
    GM.picks = picks
    GM.order = order
    GM.guiding = guiding
    if pending then
        GM.persist()
    end
end

-- Guide me stopped guiding. A route it owned is no longer Guide me's: it is
-- "auto" while still drawn, or nil when nothing is drawn. A player route stays.
function NAV.GuideStopped()
    if NAV and NAV.owner == "guide" then
        NAV.SetOwner((NAV.G and NAV.G.st) and "auto" or nil)
    end
end

function GM.clearLive()
    GM.picks = {}
    GM.order = {}
    GM.guiding = false
    if NAV and NAV.GuideStopped then
        NAV.GuideStopped()
    end
    GM.guideTotal = 0
    GM.guideDone = 0
end

-- Route ownership is the single source of truth for the drawn route.
-- NAV.owner is nil, "player", "guide" or "auto".
-- "player": a route the player asked for (a quest row, a numbered pin, the
--   picker's automatic first pick, a map pin, /qm nav, or RouteTo). It wins over
--   Guide me until the player clears it or arrives.
-- "guide": a route Guide me started.
-- "auto": a merged-trip route, or an automatic quest step with no owner before it.
-- An automatic quest step (PK.autoStep) keeps the owner the route already had,
-- so it never turns a Guide me route into a player route.
-- NAV.routeFrom names the entry point that is starting a route right now. Each
-- entry point saves the previous value and restores it, even when the call errors.
NAV.owner = NAV.owner or nil

local function syncExplicit()
    -- Mirror for older readers; NAV.owner is the source of truth.
    NAV.explicitNav = (NAV.owner == "player") or nil
end

-- Shape of the drawn route: stop index, stop count, and each stop's place.
-- dropFlights removes stops without changing idx, so the count and places matter.
function NAV.RouteShape()
    local st = NAV.G and NAV.G.st
    if not st then
        return nil
    end
    local parts = { tostring(st.idx), tostring(#(st.stops or {})) }
    for _, stop in ipairs(st.stops or {}) do
        parts[#parts + 1] = tostring(stop.map) .. ":" .. tostring(stop.x) .. ":" .. tostring(stop.y) .. ":" .. tostring(stop.verb)
    end
    return table.concat(parts, "|")
end

function NAV.SetOwner(owner)
    NAV.owner = owner
    NAV.routeIndex = NAV.RouteShape()
    syncExplicit()
end

function NAV.PlayerOwnsRoute()
    return NAV ~= nil and NAV.owner == "player"
end

-- The one function that sends the current owner's route to Twinmap.
function NAV.PushTwinmapRoute()
    local bridge = QM.TwinmapBridge
    if bridge and type(bridge.pushRoute) == "function" then
        pcall(bridge.pushRoute)
    end
end

local function routeDrawn()
    return NAV.G ~= nil and NAV.G.st ~= nil
end

local function ownerFor(from)
    if from == "step" then
        if NAV.owner == "player" then
            return "player"
        elseif GM.guiding then
            return "guide"
        end
        return NAV.owner or "auto"
    elseif from == "guide" then
        return "guide"
    elseif from == "auto" then
        -- While Guide me guides, a trip route the merged trip sends is Guide me's route.
        if GM.guiding then
            return "guide"
        end
        return "auto"
    end
    return "player"
end

-- Called by the outermost entry point after it starts (or fails to start) a route.
function NAV.RouteCommit(from, started)
    if started then
        NAV.SetOwner(ownerFor(from))
        NAV.PushTwinmapRoute()
    elseif not routeDrawn() then
        if NAV.owner == "player" then
            NAV.ReleasePlayerRoute("failed")
        else
            NAV.SetOwner(nil)
            NAV.PushTwinmapRoute()
        end
    end
end

-- The player's route is gone (cleared, arrived, stopped, or replaced by nothing).
function NAV.ReleasePlayerRoute(why)
    if NAV.owner ~= "player" then
        return
    end
    if NAV.routeReplacing or NAV.routeResuming then
        return
    end
    NAV.SetOwner(nil)
    if GM.guiding and GM.count() > 0 then
        NAV.routeResuming = true
        NAV.guideUserRoute = true
        local ok, resumed = pcall(GM.applyTrip, true)
        NAV.guideUserRoute = nil
        NAV.routeResuming = nil
        if not (ok and resumed == true) and NAV.owner ~= "guide" then
            -- The resume failed: show whatever is drawn now, or clear the dead route.
            NAV.PushTwinmapRoute()
        end
    else
        -- Guide me is off: let the merged trip send its route again.
        NAV.routedSig = nil
        if type(NAV.Recalc) == "function" then
            pcall(NAV.Recalc, "reroute")
        end
        NAV.PushTwinmapRoute()
    end
end

function GM.bind()
    local key = GM.charKey()
    if GM.boundChar and key and GM.boundChar ~= key then
        -- A real character change drops the previous character's live picks.
        -- That character's saved picks stay under its own key.
        GM.clearLive()
        if NAV then
            if GM.wasGuiding then
                NAV.sel = {}
                if type(NAV.trip) == "table" then
                    NAV.trip.stops = {}
                end
            end
        end
        GM.wasGuiding = false
        local bridge = QM.TwinmapBridge
        if bridge and type(bridge.clearGuideRoute) == "function" then
            pcall(bridge.clearGuideRoute)
        end
    end
    if key then
        GM.boundChar = key
    end
    GM.load()
    if GM.guiding then
        GM.applyTrip(false)
        -- After a reload or login the owner is not saved. Guide me owns its trip
        -- again unless a player route owns the drawn route.
        if NAV and NAV.owner ~= "player" then
            NAV.SetOwner("guide")
        end
    elseif NAV and GM.boundChar then
        -- Leave a trip the player built by clicking rows. Only a Guide me
        -- trip is restored from the saved picks.
    end
    GM.paint()
end

function GM.isPicked(qid)
    qid = num(qid)
    return qid ~= nil and GM.picks[qid] ~= nil
end

function GM.count()
    local n = 0
    for _ in pairs(GM.picks) do
        n = n + 1
    end
    return n
end

function GM.list()
    local out = {}
    for _, qid in ipairs(GM.order) do
        local rec = GM.picks[qid]
        if rec then
            out[#out + 1] = rec
        end
    end
    for qid, rec in pairs(GM.picks) do
        local seen = false
        for _, id in ipairs(out) do
            if id.qid == qid then
                seen = true
                break
            end
        end
        if not seen then
            out[#out + 1] = rec
        end
    end
    return out
end

local function rememberOrder(qid)
    for _, id in ipairs(GM.order) do
        if id == qid then
            return
        end
    end
    GM.order[#GM.order + 1] = qid
end

local function forgetOrder(qid)
    local kept = {}
    for _, id in ipairs(GM.order) do
        if id ~= qid then
            kept[#kept + 1] = id
        end
    end
    GM.order = kept
end

function GM.allowed(qid)
    qid = num(qid)
    local Own = QM.Data and QM.Data.Own
    local facts = qid and Own and Own.Facts and Own.Facts(qid) or nil
    if not facts then
        return true
    end
    local ZF = QM.ZF
    local faction, race, class
    if ZF and type(ZF.zoneFeedPlayerIdentity) == "function" then
        faction, race, class = ZF.zoneFeedPlayerIdentity()
    end
    local Eligible = QM.Logic and QM.Logic.Eligible
    if Eligible and Eligible.Check then
        local ok = Eligible.Check(
            { id = qid, minLevel = facts.requiredLevel, faction = facts.faction, races = facts.races, classes = facts.classes, available = facts.available },
            { level = 60, faction = faction, race = race, class = class },
            { inLog = false }
        )
        return ok and true or false
    end
    if facts.faction and faction and facts.faction ~= faction then
        return false
    end
    return true
end

function GM.toggle(qid, title)
    qid = num(qid)
    if not qid then
        return false
    end
    if GM.picks[qid] then
        GM.picks[qid] = nil
        forgetOrder(qid)
    else
        if not GM.allowed(qid) then
            return false
        end
        GM.picks[qid] = { qid = qid, title = title }
        rememberOrder(qid)
    end
    GM.persist()
    if GM.guiding then
        -- A pick change by the player is a Guide me request.
        if NAV then
            NAV.SetOwner(nil)
        end
        GM.applyTrip(true)
    end
    GM.paint()
    return GM.picks[qid] ~= nil
end

function GM.clear()
    local wasGuiding = GM.guiding
    local playerRoute = NAV and NAV.owner == "player" and NAV.G and NAV.G.st ~= nil
    GM.clearLive()
    GM.persist()
    if wasGuiding and NAV then
        -- Forget the cleared Guide me trip even while a player route stays drawn,
        -- so ending that route later does not bring the cleared picks back.
        NAV.sel = {}
        NAV.routedSig, NAV.routedFirst = nil, nil
        if type(NAV.Recalc) == "function" then
            -- Rebuilds the trip display from the emptied selection. While the
            -- player owns the route, Recalc does not route or stop it.
            pcall(NAV.Recalc, "clear")
        end
        if not playerRoute and NAV.G and type(NAV.G.Stop) == "function" then
            pcall(NAV.G.Stop, true)
        end
    end
    GM.paint()
    -- A player route stays drawn; Twinmap keeps showing it.
    if NAV then
        NAV.PushTwinmapRoute()
    end
    return true
end

-- Plain Shift + left click, with Ctrl and Alt up. A chat box open is handled
-- by the row click before this runs, so a link does not also pick.
function GM.pickGesture(mouseButton)
    if mouseButton ~= "LeftButton" then
        return false
    end
    if not (IsShiftKeyDown and IsShiftKeyDown()) then
        return false
    end
    if (IsControlKeyDown and IsControlKeyDown()) or (IsAltKeyDown and IsAltKeyDown()) then
        return false
    end
    return true
end

function GM.onRowClick(mouseButton, row)
    if not GM.pickGesture(mouseButton) or type(row) ~= "table" then
        return false
    end
    local TL = NAV and NAV.TL
    if TL and type(TL.chatBoxOpen) == "function" and TL.chatBoxOpen() then
        return false
    end
    local src = row
    if row.turnin and type(row.row) == "table" then
        src = row.row
    end
    local qid = num(src.questID)
    if not qid then
        return false
    end
    GM.toggle(qid, src.title or src.name)
    return true
end

local function playerHere()
    if NAV and type(NAV.playerPos) == "function" then
        local ok, here = pcall(NAV.playerPos)
        if ok and type(here) == "table" then
            return here
        end
    end
    return nil
end

local function say(msg)
    if NAV and type(NAV.P) == "function" then
        NAV.P(msg)
    elseif type(print) == "function" then
        print("|cff88ccffQuestmeister|r " .. tostring(msg))
    end
end

local function liveRow(qid)
    if NAV and NAV.byID and NAV.byID[qid] then
        return NAV.byID[qid]
    end
    if QM.readLiveQuestLog then
        local ok, rows = pcall(QM.readLiveQuestLog)
        if ok and type(rows) == "table" then
            for _, row in ipairs(rows) do
                if num(row.questID) == qid then
                    return row
                end
            end
        end
    end
    return nil
end

local function questDone(qid)
    qid = num(qid)
    if not qid then
        return true
    end
    if type(QM.isQuestFlaggedCompleted) == "function" then
        local ok, done = pcall(QM.isQuestFlaggedCompleted, qid)
        if ok and done then
            return true
        end
    end
    if C_QuestLog and type(C_QuestLog.IsQuestFlaggedCompleted) == "function" then
        local ok, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, qid)
        if ok and done then
            return true
        end
    end
    return false
end

function GM.stopFor(qid, title)
    qid = num(qid)
    if not qid or not NAV then
        return nil
    end
    local row = liveRow(qid)
    local here = playerHere()
    local stop, kind
    if row then
        local ready = QM.questReadyForTurnIn and QM.questReadyForTurnIn(row)
        if ready and type(NAV.turnInStop) == "function" then
            local ok, found = pcall(NAV.turnInStop, qid, title or row.title)
            stop = ok and found or nil
            kind = "turn"
        elseif type(NAV.objectiveStop) == "function" then
            local ok, found = pcall(NAV.objectiveStop, row, here)
            stop = ok and found or nil
            kind = "obj"
        end
    end
    -- Crystal in the Mountains has no separate objective or giver spot.
    -- Once accepted, use the same Arathi Highlands location as the compass.
    if type(stop) ~= "table" and row and qid == 635 and type(NAV.turnInStop) == "function" then
        local ok, found = pcall(NAV.turnInStop, qid, title or row.title)
        if ok and type(found) == "table" then
            stop = found
            kind = "obj"
        end
    end
    -- A Pick Up quest is not in the log. If the log lookup found nothing usable,
    -- route to the giver, including when the player is in another zone.
    if type(stop) ~= "table" and type(NAV.pickupStop) == "function" then
        local ok, found = pcall(NAV.pickupStop, qid, title or (row and row.title))
        if ok and type(found) == "table" then
            stop = found
            kind = "pick"
        end
    end
    if type(stop) ~= "table" then
        return nil
    end
    stop.questID = qid
    stop.kind2 = kind
    stop.qtitle = title or (row and row.title) or stop.title
    stop.quests = { qid }
    return stop
end

local function minutesBetween(a, b)
    if NAV and type(NAV.minutes) == "function" then
        local ok, m = pcall(NAV.minutes, a, b, { budget = 8 })
        if ok and type(m) == "number" then
            return m
        end
    end
    if a and b and a.x and b.x and a.y and b.y then
        local dx, dy = (a.x - b.x), (a.y - b.y)
        return math.sqrt(dx * dx + dy * dy)
    end
    return 9999
end

-- Existing NAV.order starts from the highest seq stop, then nearest neighbour
-- and 2-opt. A stand-in stop at the player makes that first hop the nearest
-- pick from the current position.
function GM.orderFromHere(stops, here)
    stops = stops or {}
    if #stops <= 1 then
        return stops
    end
    here = here or playerHere()
    if NAV and type(NAV.order) == "function" and here and (here.map or here.uiMapId) and here.x and here.y then
        local start = {
            map = here.map or here.uiMapId,
            x = here.x,
            y = here.y,
            seq = 1000000,
            title = "here",
            quests = {},
            guideHere = true,
        }
        local bag = { start }
        for i, stop in ipairs(stops) do
            stop.seq = stop.seq or (#stops - i + 1)
            bag[#bag + 1] = stop
        end
        local ok, ordered = pcall(NAV.order, bag)
        if ok and type(ordered) == "table" then
            local out = {}
            for _, stop in ipairs(ordered) do
                if not stop.guideHere then
                    out[#out + 1] = stop
                end
            end
            if #out == #stops then
                return out
            end
        end
    end
    local left, path = {}, {}
    for i, stop in ipairs(stops) do
        left[i] = stop
    end
    local from = here
    while true do
        local pick, pickI, pickD
        for i, stop in pairs(left) do
            local d = from and minutesBetween(from, stop) or i
            if not pickD or d < pickD or (d == pickD and i < pickI) then
                pick, pickI, pickD = stop, i, d
            end
        end
        if not pick then
            break
        end
        path[#path + 1] = pick
        left[pickI] = nil
        from = pick
    end
    return path
end

function GM.orderedStops()
    local stops = {}
    for _, rec in ipairs(GM.list()) do
        if not questDone(rec.qid) and GM.allowed(rec.qid) then
            local stop = GM.stopFor(rec.qid, rec.title)
            if stop then
                stops[#stops + 1] = stop
            end
        end
    end
    return GM.orderFromHere(stops, playerHere())
end

local function fillSel(stops)
    if not NAV then
        return
    end
    NAV.sel = {}
    NAV.seq = 0
    local n = #stops
    for i, stop in ipairs(stops) do
        local qid = num(stop.questID)
        if qid then
            NAV.seq = NAV.seq + 1
            -- Highest seq is the first stop, matching NAV.order's anchor rule.
            NAV.sel[qid] = {
                seq = n - i + 1,
                title = stop.qtitle or stop.title,
                pickup = stop.kind2 == "pick" or nil,
                guideMe = true,
            }
        end
    end
    NAV.seq = n
    if stops[1] then
        NAV.anchorQid = stops[1].questID
    end
end

function GM.applyTrip(route)
    if not NAV then
        return false, "Questmeister navigation is not ready"
    end
    GM.dropFinished()
    local stops = GM.orderedStops()
    if #stops == 0 then
        if GM.count() == 0 then
            return false, "Pick quests first."
        end
        return false, "Guide me has no location for the picked quests."
    end
    local order = {}
    for _, stop in ipairs(stops) do
        order[#order + 1] = stop.questID
        if GM.picks[stop.questID] and stop.qtitle then
            GM.picks[stop.questID].title = stop.qtitle
        end
    end
    -- Keep any pick that has no stop yet, after the ordered ones.
    for _, rec in ipairs(GM.list()) do
        local seen = false
        for _, qid in ipairs(order) do
            if qid == rec.qid then
                seen = true
                break
            end
        end
        if not seen then
            order[#order + 1] = rec.qid
        end
    end
    GM.order = order
    fillSel(stops)
    NAV.guideMe = true
    if type(NAV.StartPoll) == "function" then
        pcall(NAV.StartPoll, false)
    end
    local routed = false
    if type(NAV.Recalc) == "function" then
        -- Rebuild the trip without starting the guide. Guide me starts it once
        -- below, even when an earlier route is still live.
        NAV.guideMeHoldRoute = true
        local rok, rerr = pcall(NAV.Recalc, "log")
        NAV.guideMeHoldRoute = nil
        if not rok then
            say("Guide me could not rebuild the trip: " .. tostring(rerr))
        end
    end
    if route and not stops[1] then
        return false, "Guide me has no first stop to route."
    end
    if route and (not Questmeister or type(Questmeister.RouteTo) ~= "function") then
        return false, "the route function is not ready"
    end
    if route and NAV.owner == "player" and not NAV.guideUserRoute then
        -- An explicit player route is active; Guide me waits until it ends.
        route = false
    end
    if route and stops[1] and Questmeister and type(Questmeister.RouteTo) == "function" then
        local pts = {}
        for _, stop in ipairs(stops) do
            local verb = stop.verb
            if not verb and stop.kind2 == "pick" then
                verb = "pickup"
            elseif not verb and stop.kind2 == "turn" then
                verb = "turnin"
            end
            pts[#pts + 1] = {
                map = stop.map, x = stop.x, y = stop.y,
                title = stop.qtitle or stop.title,
                kind = stop.kind2 or "quest",
                quest = stop.questID, verb = verb,
            }
        end
        local prevFrom = NAV.routeFrom
        NAV.routeFrom = "guide"
        local tok, accepted, why = pcall(Questmeister.RouteTo, pts)
        NAV.routeFrom = prevFrom
        if NAV.RouteCommit then
            NAV.RouteCommit("guide", tok and accepted == true)
        end
        if not tok then
            say("Guide me route failed: " .. tostring(accepted))
            return false, "Guide me route failed: " .. tostring(accepted)
        end
        if not accepted then
            local reason = why
            if reason == nil or reason == "" then
                reason = "the guide refused the route and gave no reason"
            end
            say(tostring(reason))
            return false, tostring(reason)
        end
        routed = true
        if NAV.LS then
            NAV.LS.chosen = stops[1].questID
        end
        local PK = NAV.PK
        if PK and type(PK.setSelection) == "function" then
            local stage = pts[1].verb == "pickup" and "pickup" or (pts[1].verb == "turnin" and "turnin" or "questing")
            pcall(PK.setSelection, { qid = stops[1].questID, title = stops[1].qtitle or stops[1].title, stage = stage })
        end
    end
    if route and not routed then
        return false, "Guide me did not start the route."
    end
    if not (NAV.trip and NAV.trip.stops and NAV.trip.stops[1]) then
        return false, "Guide me found no stop for the picked quests."
    end
    GM.persist()
    GM.paint()
    return true
end

function GM.routeProgress()
    local total = GM.guideTotal or 0
    if total < 1 then
        total = GM.count()
    end
    local index = (GM.guideDone or 0) + 1
    if total > 0 and index > total then
        index = total
    end
    return index, total
end

function GM.start()
    if GM.count() == 0 then
        return false, "Pick quests first."
    end
    -- The player asked for Guide me, so it replaces an explicit route.
    local prevGuiding = GM.guiding
    -- Drop finished picks first, so the snapshot below never holds a pick that
    -- is already done.
    local picksBefore = GM.count()
    GM.dropFinished()
    if GM.count() == 0 then
        if prevGuiding then
            -- Every pick is finished: stop Guide me the way a normal stop does.
            -- A player route stays drawn, as it does in GM.clear.
            local playerRoute = NAV and NAV.owner == "player" and NAV.G and NAV.G.st ~= nil
            GM.clearLive()
            if NAV then
                NAV.sel = {}
                NAV.guideMe = nil
                NAV.seq = 0
                NAV.routedSig, NAV.routedFirst = nil, nil
                if not playerRoute then
                    if NAV.G and NAV.G.st and type(NAV.G.Stop) == "function" then
                        pcall(NAV.G.Stop, true)
                    end
                    NAV.SetOwner(nil)
                end
                if type(NAV.Recalc) == "function" then
                    local held = NAV.guideMeHoldRoute
                    NAV.guideMeHoldRoute = true
                    pcall(NAV.Recalc, "clear")
                    NAV.guideMeHoldRoute = held
                end
                NAV.PushTwinmapRoute()
            end
            GM.persist()
            GM.paint()
        elseif NAV and GM.count() < picksBefore then
            -- Guide me is off, and finished picks were dropped: refresh the
            -- trip and picks display. Routing is held, so no route changes.
            if type(NAV.Recalc) == "function" then
                local held = NAV.guideMeHoldRoute
                NAV.guideMeHoldRoute = true
                pcall(NAV.Recalc, "clear")
                NAV.guideMeHoldRoute = held
            end
            GM.persist()
            GM.paint()
        end
        return false, "Pick quests first."
    end
    local prevOwner = NAV and NAV.owner or nil
    local prevShape = NAV and NAV.RouteShape() or nil
    local prevSel, prevGuideMe, prevSeq
    local prevWasGuiding, prevGuideTotal, prevGuideDone = GM.wasGuiding, GM.guideTotal, GM.guideDone
    local prevOrder = {}
    for i, qid in ipairs(GM.order or {}) do
        prevOrder[i] = qid
    end
    if NAV then
        prevSel = {}
        for qid, e in pairs(NAV.sel or {}) do
            prevSel[qid] = e
        end
        prevGuideMe = NAV.guideMe
        prevSeq = NAV.seq
        NAV.SetOwner(nil)
    end
    GM.guiding = true
    GM.wasGuiding = true
    GM.guideTotal = GM.count()
    GM.guideDone = 0
    local ok, why = GM.applyTrip(true)
    if not ok then
        local shape = NAV and NAV.RouteShape() or nil
        local intact = prevShape ~= nil and shape == prevShape
        if prevGuiding and intact and NAV then
            -- Guide me was already guiding and its route is untouched: put
            -- everything back exactly as it was, with Guide me still on.
            GM.guiding = true
            NAV.sel = prevSel
            NAV.guideMe = prevGuideMe
            NAV.seq = prevSeq
            GM.wasGuiding = prevWasGuiding
            GM.guideTotal, GM.guideDone = prevGuideTotal, prevGuideDone
            GM.order = prevOrder
            NAV.SetOwner(prevOwner)
            if type(NAV.Recalc) == "function" then
                local held = NAV.guideMeHoldRoute
                NAV.guideMeHoldRoute = true
                pcall(NAV.Recalc, "log")
                NAV.guideMeHoldRoute = held
            end
            NAV.PushTwinmapRoute()
            GM.persist()
            return false, why
        end
        GM.guiding = false
        if NAV then
            local replaced = false
            if prevGuiding then
                -- Guide me was guiding, and the failed restart changed or
                -- removed its route, or nothing was drawn before the restart:
                -- stop Guide me the way a normal stop does.
                NAV.sel = {}
                NAV.guideMe = nil
                NAV.seq = 0
                GM.order = {}
                GM.wasGuiding = false
                GM.guideTotal, GM.guideDone = 0, 0
                -- A player route that is still the one drawn stays drawn.
                local playerRoute = prevOwner == "player" and prevShape ~= nil and shape == prevShape
                if not playerRoute then
                    if NAV.G and NAV.G.st and type(NAV.G.Stop) == "function" then
                        pcall(NAV.G.Stop, true)
                    end
                    NAV.SetOwner(nil)
                else
                    NAV.SetOwner("player")
                end
                NAV.routedSig = nil
            else
                -- Guide me replaced the trip selection with its picks; undo that so
                -- the player's own row selections come back and the failed picks
                -- are not routed later with Guide me off.
                NAV.sel = prevSel
                NAV.guideMe = prevGuideMe
                NAV.seq = prevSeq
                GM.wasGuiding = prevWasGuiding
                GM.guideTotal, GM.guideDone = prevGuideTotal, prevGuideDone
                GM.order = prevOrder
                if intact then
                    -- The earlier route is still the one drawn: give it back to
                    -- whoever owned it.
                    NAV.SetOwner(prevOwner)
                    -- Guide me is off now, so a route it owned becomes "auto".
                    NAV.GuideStopped()
                elseif shape ~= nil then
                    -- Guide me drew its own route before failing. Stop it first,
                    -- so it cannot stay drawn if the restored trip is refused.
                    replaced = true
                    if type(NAV.G.Stop) == "function" then
                        pcall(NAV.G.Stop, true)
                    end
                    NAV.SetOwner(nil)
                    NAV.routedSig = nil
                else
                    NAV.SetOwner(nil)
                end
            end
            if type(NAV.Recalc) == "function" then
                if replaced then
                    -- Let the restored trip route in place of the stopped route.
                    pcall(NAV.Recalc, "log")
                elseif prevGuiding then
                    local held = NAV.guideMeHoldRoute
                    NAV.guideMeHoldRoute = true
                    pcall(NAV.Recalc, "clear")
                    NAV.guideMeHoldRoute = held
                else
                    -- Rebuild the trip display from the restored selection
                    -- without routing or stopping the live route.
                    local held = NAV.guideMeHoldRoute
                    NAV.guideMeHoldRoute = true
                    pcall(NAV.Recalc, "log")
                    NAV.guideMeHoldRoute = held
                end
            end
            NAV.PushTwinmapRoute()
        end
        GM.persist()
        return false, why
    end
    return true
end

function GM.dropFinished()
    local changed = false
    for qid in pairs(GM.picks) do
        local drop = questDone(qid)
        if not drop and NAV and type(NAV.sel) == "table" and GM.guiding then
            local row = liveRow(qid)
            local entry = NAV.sel[qid]
            if entry and entry.wasInLog and not row then
                drop = true
            end
        end
        if drop then
            GM.picks[qid] = nil
            forgetOrder(qid)
            if GM.guiding then
                GM.guideDone = (GM.guideDone or 0) + 1
            end
            if NAV and NAV.sel then
                NAV.sel[qid] = nil
            end
            changed = true
        end
    end
    if changed then
        GM.persist()
    end
    return changed
end

-- A picked quest that finished or left the log rolls off. The next remaining
-- pick becomes the first trip stop, so Next step and the route move with it.
function GM.advance(qid)
    qid = num(qid)
    local rolled = false
    if qid and GM.picks[qid] then
        GM.picks[qid] = nil
        forgetOrder(qid)
        if GM.guiding then
            GM.guideDone = (GM.guideDone or 0) + 1
        end
        if NAV and NAV.sel then
            NAV.sel[qid] = nil
        end
        rolled = true
    end
    if GM.dropFinished() then
        rolled = true
    end
    if not rolled and not GM.guiding then
        return false
    end
    GM.persist()
    if GM.guiding then
        if GM.count() == 0 then
            GM.guiding = false
            NAV.GuideStopped()
            GM.guideTotal = 0
            GM.guideDone = 0
            GM.persist()
            local bridge = QM.TwinmapBridge
            if bridge and type(bridge.clearGuideRoute) == "function" then
                pcall(bridge.clearGuideRoute)
            end
            if NAV then
                NAV.sel = {}
                NAV.guideMe = nil
                if type(NAV.Recalc) == "function" then
                    pcall(NAV.Recalc, "clear")
                end
            end
        else
            GM.applyTrip(true)
        end
    end
    GM.paint()
    return rolled
end

function GM.syncTrip()
    if not GM.guiding then
        GM.dropFinished()
        GM.paint()
        return
    end
    if NAV and type(NAV.sel) == "table" then
        for qid in pairs(GM.picks) do
            local entry = NAV.sel[qid]
            if entry and entry.wasInLog and not liveRow(qid) then
                GM.picks[qid] = nil
                forgetOrder(qid)
            end
        end
    end
    GM.dropFinished()
    if GM.count() == 0 then
        GM.guiding = false
        NAV.GuideStopped()
        GM.persist()
        local bridge = QM.TwinmapBridge
        if bridge and type(bridge.clearGuideRoute) == "function" then
            pcall(bridge.clearGuideRoute)
        end
        GM.paint()
        return
    end
    -- Recalc already rebuilt the live trip. Keep the saved order in step with
    -- the remaining picks and refresh the panel marks.
    local stops = NAV and NAV.trip and NAV.trip.stops or {}
    if #stops > 0 then
        local order, seen = {}, {}
        for _, stop in ipairs(stops) do
            local qid = num(stop.questID)
            if qid and GM.picks[qid] and not seen[qid] then
                order[#order + 1] = qid
                seen[qid] = true
            end
            for _, extra in ipairs(stop.quests or {}) do
                extra = num(extra)
                if extra and GM.picks[extra] and not seen[extra] then
                    order[#order + 1] = extra
                    seen[extra] = true
                end
            end
        end
        for _, rec in ipairs(GM.list()) do
            if not seen[rec.qid] then
                order[#order + 1] = rec.qid
            end
        end
        GM.order = order
    end
    GM.persist()
    GM.paint()
end

function GM.paint()
    local bridge = QM.TwinmapBridge
    if bridge and type(bridge.queuePanel) == "function" then
        pcall(bridge.queuePanel)
    end
    if NAV and NAV.TL and type(NAV.TL.paint) == "function" and NAV.TL.frame and NAV.TL.frame.IsShown and NAV.TL.frame:IsShown() then
        pcall(NAV.TL.paint)
    end
    if NAV and NAV.TL and NAV.TL.frame then
        GM.paintButtons(NAV.TL.frame)
    end
end

function GM.paintButtons(frame)
    if type(frame) ~= "table" then
        return
    end
    local n = GM.count()
    local guideText = n > 0 and (GM.STYLE.buttonLabel .. " (" .. n .. ")") or GM.STYLE.buttonLabel
    local clearText = n > 0 and (GM.STYLE.clearLabel .. " (" .. n .. ")") or GM.STYLE.clearLabel
    if frame.guideMe and frame.guideMe.SetText then
        frame.guideMe:SetText(guideText)
        if frame.guideMe.SetAlpha then
            frame.guideMe:SetAlpha(n > 0 and 1 or 0.45)
        end
        if n > 0 and frame.guideMe.Enable then
            frame.guideMe:Enable()
        elseif n == 0 and frame.guideMe.Disable then
            frame.guideMe:Disable()
        end
    end
    if frame.guideClear and frame.guideClear.SetText then
        frame.guideClear:SetText(clearText)
        if frame.guideClear.SetAlpha then
            frame.guideClear:SetAlpha(n > 0 and 1 or 0.45)
        end
        if n > 0 and frame.guideClear.Enable then
            frame.guideClear:Enable()
        elseif n == 0 and frame.guideClear.Disable then
            frame.guideClear:Disable()
        end
    end
end

function GM.ensureButtons(frame, anchor)
    if type(frame) ~= "table" or frame.guideMe then
        return
    end
    if type(CreateFrame) ~= "function" then
        return
    end
    local style = GM.STYLE
    local guide = CreateFrame("Button", "QuestmeisterGuideMeButton", frame, "UIPanelButtonTemplate")
    guide:SetWidth(108)
    guide:SetHeight(20)
    if anchor then
        guide:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
    else
        guide:SetPoint("TOPLEFT", frame, "TOPLEFT", 120, -8)
    end
    guide:SetText(style.buttonLabel)
    guide:RegisterForClicks("LeftButtonUp")
    if frame.GetFrameLevel and guide.SetFrameLevel then
        guide:SetFrameLevel((frame:GetFrameLevel() or 1) + 3)
    end
    guide:SetScript("OnClick", function()
        local ran, ok, why = pcall(GM.start)
        if not ran then
            say("Guide me failed: " .. tostring(ok))
        elseif not ok then
            say(why or "Guide me could not start.")
        end
        local bridge = QM.TwinmapBridge
        if bridge and type(bridge.flushNow) == "function" then
            local fok, ferr = pcall(bridge.flushNow)
            if not fok then
                say("Guide me could not refresh Twinmap: " .. tostring(ferr))
            end
        end
    end)
    guide:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(style.hint, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    guide:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    frame.guideMe = guide

    local clear = CreateFrame("Button", "QuestmeisterGuideClearButton", frame, "UIPanelButtonTemplate")
    clear:SetWidth(108)
    clear:SetHeight(20)
    clear:SetPoint("LEFT", guide, "RIGHT", 4, 0)
    clear:SetText(style.clearLabel)
    clear:RegisterForClicks("LeftButtonUp")
    if frame.GetFrameLevel and clear.SetFrameLevel then
        clear:SetFrameLevel((frame:GetFrameLevel() or 1) + 3)
    end
    clear:SetScript("OnClick", function()
        local ran, err = pcall(GM.clear)
        if not ran then
            say("Clear picks failed: " .. tostring(err))
        end
        local bridge = QM.TwinmapBridge
        if bridge and type(bridge.flushNow) == "function" then
            local fok, ferr = pcall(bridge.flushNow)
            if not fok then
                say("Clear picks could not refresh Twinmap: " .. tostring(ferr))
            end
        end
    end)
    frame.guideClear = clear
    GM.paintButtons(frame)
end

function GM.markRow(row)
    if not (row and row.questRow and row.wash) then
        return false
    end
    local qid = num(row.questRow.questID)
    if not GM.isPicked(qid) then
        return false
    end
    local wash = GM.STYLE.nativeWash
    if row.wash.SetVertexColor then
        row.wash:SetVertexColor(wash[1], wash[2], wash[3], wash[4])
    end
    row.wash:Show()
    if row.inset then
        local inset = GM.STYLE.nativeInset
        if row.inset.SetVertexColor then
            row.inset:SetVertexColor(inset[1], inset[2], inset[3], 1)
        end
        row.inset:Show()
    end
    return true
end

-- Full-strength #56B4FF bar on the current guided stop, beside the red arrow.
-- A row can be both a pick and the current stop.
function GM.markCurrent(row, current)
    if not row then
        return
    end
    if current and not row.guideBar and row.CreateTexture then
        row.guideBar = row:CreateTexture(nil, "OVERLAY")
        row.guideBar:SetWidth(2)
        row.guideBar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
        row.guideBar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    end
    if not row.guideBar then
        return
    end
    if current then
        local c = GM.STYLE.pick
        if row.guideBar.SetColorTexture then
            row.guideBar:SetColorTexture(c[1], c[2], c[3], 1)
        end
        row.guideBar:Show()
    else
        row.guideBar:Hide()
    end
end

if NAV and type(NAV.Recalc) == "function" then
    local orig = NAV.Recalc
    NAV.Recalc = function(...)
        local a, b, c = orig(...)
        pcall(GM.syncTrip)
        return a, b, c
    end
end

if type(CreateFrame) == "function" then
    local watch = CreateFrame("Frame")
    for _, eventName in ipairs({
        "PLAYER_ENTERING_WORLD",
        "PLAYER_LOGIN",
        "QUEST_TURNED_IN",
        "QUEST_REMOVED",
        "QUEST_LOG_UPDATE",
    }) do
        pcall(watch.RegisterEvent, watch, eventName)
    end
    watch:SetScript("OnEvent", function(_, event, a)
        if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
            GM.bind()
            return
        end
        if event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED" then
            GM.advance(a)
            return
        end
        if event == "QUEST_LOG_UPDATE" then
            GM.syncTrip()
        end
    end)
end

GM.bind()

-- When the player's route ends, Guide me resumes if it is guiding.
-- Release happens only on a real end: arrival, a loud stop, or a player clear.
-- PK.ClearAll marks the clear as a replacement, so the route it is about to
-- start decides the owner instead.
if NAV and NAV.G and type(NAV.G.Start) == "function" then
    local G = NAV.G
    local origStart = G.Start
    G.Start = function(...)
        local prev = NAV.routeReplacing
        NAV.routeReplacing = true
        local args = { ... }
        local n = select("#", ...)
        local ok, a, b = pcall(function() return origStart(unpack(args, 1, n)) end)
        NAV.routeReplacing = prev
        if not ok then
            -- Re-raise the original error value unchanged; the caller's own
            -- error handler adds the stack trace.
            error(a, 0)
        end
        return a, b
    end
    local origStop = G.Stop
    G.Stop = function(quiet, ...)
        local had = G.st ~= nil
        local r = origStop(quiet, ...)
        local settled = had and G.st == nil and not NAV.routeReplacing and NAV.routeFrom == nil
        if settled and quiet == false and NAV.owner == "player" then
            NAV.ReleasePlayerRoute("stop")
        elseif settled and (NAV.owner == "auto" or NAV.owner == "guide") then
            -- The drawn route is gone: drop its owner and clear it from Twinmap.
            NAV.SetOwner(nil)
            NAV.PushTwinmapRoute()
        end
        return r
    end
    if type(G.Finish) == "function" then
        local origFinish = G.Finish
        G.Finish = function(...)
            local was = NAV.owner
            local a, b, c = origFinish(...)
            if NAV.G.st == nil then
                if was == "player" then
                    NAV.ReleasePlayerRoute("arrived")
                elseif (was == "auto" or was == "guide") and (NAV.owner == "auto" or NAV.owner == "guide") then
                    NAV.SetOwner(nil)
                    NAV.PushTwinmapRoute()
                end
            end
            return a, b, c
        end
    end
    if type(G.refresh) == "function" then
        local origRefresh = G.refresh
        G.refresh = function(...)
            local r = origRefresh(...)
            local sig = NAV.RouteShape and NAV.RouteShape() or nil
            if sig ~= NAV.routeIndex then
                NAV.routeIndex = sig
                -- While an entry point is starting a route, its commit sends once.
                if (NAV.owner == "player" or NAV.owner == "auto") and NAV.routeFrom == nil then
                    NAV.PushTwinmapRoute()
                end
            end
            return r
        end
    end
end

if NAV and NAV.PK and type(NAV.PK.Clear) == "function" then
    local PK = NAV.PK
    local origClear = PK.Clear
    PK.Clear = function(...)
        local was = NAV.owner == "player"
        local a, b, c = origClear(...)
        if was and not NAV.routeReplacing then
            NAV.ReleasePlayerRoute("clear")
        end
        return a, b, c
    end
    if type(PK.ClearAll) == "function" then
        local origClearAll = PK.ClearAll
        PK.ClearAll = function(...)
            local prev = NAV.routeReplacing
            NAV.routeReplacing = true
            local ok, a, b = pcall(origClearAll, ...)
            NAV.routeReplacing = prev
            if not ok then
                error(a, 0)
            end
            return a, b
        end
    end
end
