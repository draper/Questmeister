-- Questmeister QuestTimes.lua.
local _, QM = ...
local NAV, ZF, asNumber, characterKey, db = QM.NAV, QM.ZF, QM.asNumber, QM.characterKey, QM.db
local log, pcallVal, playerLevelNow, public, readLiveQuestLog = QM.log, QM.pcallVal, QM.playerLevelNow, QM.public, QM.readLiveQuestLog

-- Quest timing (0.6.3). Logs how long quests really take, as logged-in play time,
-- and feeds the Zone Feed so XP per minute is realistic. Local only: it lives in
-- QUESTMEISTER_DB.questTimes, account-wide, so every character adds to one history.
--   active[character][questID] = running totals for quests in the log
--   samples = one row per turn-in (oldest dropped past 2000)
-- Time is the sum of GetTime() deltas while logged in (capped per tick), saved at
-- logout and reload, so days offline never count. Quests overlap, so two numbers are
-- kept: playSeconds (every second the quest was in the log) and shareSeconds (each
-- tick split by Data/History.lua: quests whose objective counts rose share 75%, the
-- rest share 25%; with no progress all share evenly). Samples with split = 2 use this
-- rule. Rankings use shareSeconds.
NAV.QT = {
    rev = 0,
    TICK = 5,            -- seconds between time ticks
    MAXDT = 120,         -- longest single gap counted (sleep, freezes)
    CAP = 2000,          -- samples kept
    K = 2,               -- weight of the formula in the blend
    MINSAMPLES = 5,      -- samples before the speed factor applies
    FMIN = 0.5, FMAX = 3,
    OUTLIER = 3,         -- drop samples over this many times the median
    MINMIN = 1,          -- shortest "doing" time the ranking will use, minutes
}

function NAV.QT.store()
    local d = db()
    local s = d.questTimes
    if type(s) ~= "table" then
        s = {}
        d.questTimes = s
    end
    if type(s.samples) ~= "table" then
        s.samples = {}
    end
    if type(s.active) ~= "table" then
        s.active = {}
    end
    if type(s.seeded) ~= "table" then
        s.seeded = {}
    end
    s.version = 1
    return s
end

function NAV.QT.mine()
    local key = characterKey()
    if not key then
        return nil
    end
    local s = NAV.QT.store()
    if type(s.active[key]) ~= "table" then
        s.active[key] = {}
    end
    return s.active[key], key, s
end

function NAV.QT.clock()
    local t = type(GetTime) == "function" and asNumber(pcallVal(GetTime))
    return t or 0
end

-- The formula the Zone Feed has always used for the "doing" part of a quest.
function NAV.QT.formulaMinutes(objectives)
    if (objectives or 0) <= 0 then
        return 2
    end
    return 3 + objectives * 3
end

-- A cheap progress number for one quest in the log, plus its objective count.
function NAV.QT.sigFor(qid)
    local total, n = 0, 0
    local objs = C_QuestLog and C_QuestLog.GetQuestObjectives and pcallVal(C_QuestLog.GetQuestObjectives, qid)
    if type(objs) == "table" then
        for _, o in ipairs(objs) do
            n = n + 1
            local have = asNumber(public(o.numFulfilled))
            if not have then
                have = tonumber(string.match(tostring(public(o.text) or ""), "(%d+)%s*/%s*%d+")) or 0
            end
            total = total + have
            if public(o.finished) then
                total = total + 1000
            end
        end
    end
    local complete = (C_QuestLog and C_QuestLog.IsComplete and public(pcallVal(C_QuestLog.IsComplete, qid))) and true or false
    if complete then
        total = total + 100000
    end
    return total, n, complete
end

-- Per-objective counts for every quest in the log, read once per tick through the quest log
-- reader (objective API, then the leaderboard, then the "3/10" text). A count the client did not
-- give stays nil, and "done" is the quest's complete flag as 0 or 1.
function NAV.QT.snapshot()
    local out = {}
    local okRead, rows = pcall(readLiveQuestLog)
    if not okRead or type(rows) ~= "table" then
        return out
    end
    for _, row in ipairs(rows) do
        local objs = type(row.objectives) == "table" and row.objectives or {}
        local counts = { n = #objs }
        for i, o in ipairs(objs) do
            local have = asNumber(o.have)
            if have == nil and type(o.finished) == "boolean" then
                have = o.finished and 1 or 0
            end
            counts[i] = have
        end
        if type(row.isComplete) == "boolean" then
            counts.done = row.isComplete and 1 or 0
        end
        out[row.questID] = counts
    end
    return out
end

-- The split rule lives in Data/History.lua (loaded later in the toc); an even split until then.
local function history()
    return QM.Data and QM.Data.History
end

-- Add the time since the last tick to every quest in the log (raw) and split it (share):
-- quests whose objective counts rose get most of the tick, the rest still get a part, and with
-- no progress every quest in the log shares it evenly. Old versions gave time only to the
-- quests that "moved", so a flapping read starved the others (share 0 at turn-in).
function NAV.QT.tick()
    local Q = NAV.QT
    local nowT = Q.clock()
    local last = Q.last
    Q.last = nowT
    if not last then
        return
    end
    local dt = nowT - last
    if dt <= 0 then
        return
    end
    if dt > Q.MAXDT then
        dt = Q.MAXDT
    end
    local act, key, s = Q.mine()
    if not act then
        return
    end
    s.clock = type(s.clock) == "table" and s.clock or {}
    s.clock[key] = (s.clock[key] or 0) + dt
    local H = history()
    local snap = Q.snapshot()
    local list = {}
    for qid, a in pairs(act) do
        if not a.gone then
            a.raw = (a.raw or 0) + dt
            a.sig = nil
            local counts = snap[qid]
            local rose = false
            if counts then
                if counts.n > (a.objN or 0) then
                    a.objN = counts.n
                end
                a.best = type(a.best) == "table" and a.best or {}
                rose = H and H.Progress(a.best, counts) or false
            end
            list[#list + 1] = { id = qid, rose = rose }
        end
    end
    if #list == 0 then
        return
    end
    local shares
    if H then
        shares = H.Split(dt, list)
    else
        shares = {}
        for _, q in ipairs(list) do
            shares[q.id] = dt / #list
        end
    end
    for qid, secs in pairs(shares) do
        act[qid].share = (act[qid].share or 0) + secs
    end
end

-- Seconds this character has played with the addon timing (the tick clock).
function NAV.QT.playClock(key)
    local s = NAV.QT.store()
    local c = type(s.clock) == "table" and s.clock[key]
    return type(c) == "number" and math.floor(c + 0.5) or 0
end

function NAV.QT.spot()
    local uiMap = ZF.zoneFeedPlayerSpot()
    return uiMap, uiMap and ZF.mapName(uiMap) or nil
end

function NAV.QT.onAccepted(qid)
    local Q = NAV.QT
    qid = asNumber(qid)
    if not qid then
        return
    end
    Q.tick()
    local act, key = Q.mine()
    if not act then
        return
    end
    local uiMap, zoneName = Q.spot()
    local _, n = Q.sigFor(qid)
    local _, x, y = ZF.zoneFeedPlayerSpot()
    act[qid] = {
        questID = qid, char = key, acceptedAt = time(), acceptMap = uiMap, acceptZone = zoneName,
        acceptX = asNumber(x), acceptY = asNumber(y), acceptPlay = Q.playClock(key),
        levelAt = playerLevelNow(), raw = 0, share = 0, objN = n,
    }
end

function NAV.QT.onTurnedIn(qid, xp)
    local Q = NAV.QT
    qid = asNumber(qid)
    if not qid then
        return
    end
    Q.tick()
    local act, key, s = Q.mine()
    local a = act and act[qid]
    if not a then
        return -- no start mark for this quest (never seen in the log), so no sample
    end
    act[qid] = nil
    local uiMap, zoneName = Q.spot()
    local _, tx, ty = ZF.zoneFeedPlayerSpot()
    local obj = a.objN or 0
    local sample = {
        questID = qid, char = key, at = time(), acceptedAt = a.acceptedAt,
        acceptMap = a.acceptMap, acceptZone = a.acceptZone, acceptX = a.acceptX, acceptY = a.acceptY,
        turnMap = uiMap, turnZone = zoneName, turnX = asNumber(tx), turnY = asNumber(ty),
        acceptPlay = a.acceptPlay, turnPlay = Q.playClock(key), split = 2,
        playSeconds = math.floor((a.raw or 0) + 0.5),
        shareSeconds = math.floor((a.share or 0) + 0.5),
        levelAccept = a.levelAt, levelTurnIn = playerLevelNow(),
        objectives = obj, xp = asNumber(xp) or 0,
        formulaMin = Q.formulaMinutes(obj),
        partial = a.partial and true or nil,
    }
    local list = s.samples
    list[#list + 1] = sample
    while #list > Q.CAP do
        table.remove(list, 1)
    end
    Q.rev = Q.rev + 1
end

-- Abandoned (or turned in a moment later): wait briefly, then drop.
function NAV.QT.onRemoved(qid)
    local Q = NAV.QT
    qid = asNumber(qid)
    local act = qid and Q.mine()
    local a = act and act[qid]
    if not a then
        return
    end
    Q.tick()
    a.gone = true
    local function finish()
        local cur = Q.mine()
        if cur and cur[qid] == a and a.gone then
            cur[qid] = nil
            local s = Q.store()
            s.abandoned = (s.abandoned or 0) + 1
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(2, finish)
    else
        finish()
    end
end

-- Quests already in the log when timing starts have no start mark: partial, kept
-- out of every average. Quests that left the log while the addon was off are dropped.
function NAV.QT.reconcile(force)
    local Q = NAV.QT
    local act, key, s = Q.mine()
    if not act then
        return false
    end
    local rows = readLiveQuestLog()
    if #rows == 0 and not force then
        return false
    end
    Q.tick()
    local live = {}
    for _, row in ipairs(rows) do
        local qid = row.questID
        live[qid] = true
        if not act[qid] then
            local _, n = Q.sigFor(qid)
            act[qid] = {
                questID = qid, char = key, partial = true, acceptZone = row.zone,
                levelAt = playerLevelNow(), raw = 0, share = 0, objN = n,
            }
        end
    end
    for qid in pairs(act) do
        if not live[qid] then
            act[qid] = nil
        end
    end
    s.seeded[key] = true
    return true
end

function NAV.QT.startTicker()
    local Q = NAV.QT
    if Q.ticker or not (C_Timer and C_Timer.NewTicker) then
        return
    end
    Q.ticker = C_Timer.NewTicker(Q.TICK, function()
        pcall(Q.tick)
    end)
end

-- Median and the average of what is left after dropping outliers over 3x the median.
function NAV.QT.median(list)
    local n = #list
    if n == 0 then
        return nil
    end
    local t = {}
    for i, v in ipairs(list) do
        t[i] = v
    end
    table.sort(t)
    if n % 2 == 1 then
        return t[(n + 1) / 2]
    end
    return (t[n / 2] + t[n / 2 + 1]) / 2
end

function NAV.QT.robust(list)
    local Q = NAV.QT
    local med = Q.median(list)
    if not med then
        return nil, 0
    end
    local sum, n = 0, 0
    for _, v in ipairs(list) do
        if med <= 0 or v <= Q.OUTLIER * med then
            sum = sum + v
            n = n + 1
        end
    end
    if n == 0 then
        return med, 1
    end
    return sum / n, n
end

-- Per-quest learned minutes and the account-wide speed factor. Cached by revision.
function NAV.QT.stats()
    local Q = NAV.QT
    if Q.statsCache and Q.statsRev == Q.rev then
        return Q.statsCache
    end
    local s = Q.store()
    local byQ, ratios = {}, {}
    local out = { byQuest = {}, total = #s.samples, usable = 0, partial = 0 }
    for _, m in ipairs(s.samples) do
        -- 0.2.7.15: skip stale or broken records (no quest id, non-number times).
        local bad = type(m) ~= "table" or tonumber(m.questID) == nil
            or (m.shareSeconds ~= nil and type(m.shareSeconds) ~= "number")
            or (m.playSeconds ~= nil and type(m.playSeconds) ~= "number")
            or (m.formulaMin ~= nil and type(m.formulaMin) ~= "number")
        if bad then
            out.stale = (out.stale or 0) + 1
        elseif m.partial then
            out.partial = out.partial + 1
        else
            out.usable = out.usable + 1
            local mins = (m.shareSeconds or m.playSeconds or 0) / 60
            local list = byQ[m.questID]
            if not list then
                list = {}
                byQ[m.questID] = list
            end
            list[#list + 1] = mins
            if (m.formulaMin or 0) > 0 then
                ratios[#ratios + 1] = mins / m.formulaMin
            end
        end
    end
    for qid, list in pairs(byQ) do
        local avg, n = Q.robust(list)
        if avg then
            out.byQuest[qid] = { minutes = avg, n = n }
        end
    end
    local med = Q.median(ratios)
    out.medianRatio = med
    if med and out.usable >= Q.MINSAMPLES then
        out.factor = math.min(Q.FMAX, math.max(Q.FMIN, med))
    end
    Q.statsCache, Q.statsRev = out, Q.rev
    return out
end

-- "Doing" minutes for a quest (everything except the walk to its giver).
-- Returns minutes, source ("learned", "speed" or "estimate"), runs, factor.
function NAV.QT.minutesFor(qid, formula)
    local Q = NAV.QT
    local ok, st = pcall(Q.stats)
    if not ok or type(st) ~= "table" then
        return formula, "estimate", 0
    end
    local e = st.byQuest[qid]
    if e and type(e.n) == "number" and e.n > 0 and type(e.minutes) == "number" and type(formula) == "number" then
        local m = (e.n * e.minutes + Q.K * formula) / (e.n + Q.K)
        return math.max(Q.MINMIN, m), "learned", e.n
    end
    if st.factor then
        return math.max(Q.MINMIN, formula * st.factor), "speed", st.usable, st.factor
    end
    return formula, "estimate", 0
end

function NAV.QT.label(src, runs, factor)
    if src == "learned" then
        runs = tonumber(runs) or 0
        return string.format("learned, %d run%s", runs, runs == 1 and "" or "s")
    elseif src == "speed" then
        return string.format("speed x%.1f from %d runs", tonumber(factor) or 1, tonumber(runs) or 0)
    end
    return "estimate"
end

function NAV.QT.Print()
    local Q = NAV.QT
    local s = Q.store()
    local st = Q.stats()
    NAV.P(string.format("quest times: %d samples (%d usable, %d partial, %d abandoned dropped), cap %d.", st.total, st.usable, st.partial, s.abandoned or 0, Q.CAP))
    if st.factor then
        NAV.P(string.format("speed factor x%.2f (median actual over formula %.2f, clamped %.1f to %.1f, used for quests with no samples).", st.factor, st.medianRatio or 0, Q.FMIN, Q.FMAX))
    else
        NAV.P(string.format("speed factor: not used yet (needs %d usable samples, have %d).", Q.MINSAMPLES, st.usable))
    end
    local act = Q.mine()
    local n = 0
    for _ in pairs(act or {}) do
        n = n + 1
    end
    NAV.P(string.format("timing %d quest%s in this character's log. Time counts as logged-in play time and is split across quests worked at once.", n, n == 1 and "" or "s"))
    local list = s.samples
    if #list == 0 then
        NAV.P("no completed quests logged yet. Accept and turn in quests to build the history.")
        return
    end
    for i = math.max(1, #list - 4), #list do
        local m = list[i]
        local Own = QM.Data and QM.Data.Own
        local f = Own and Own.Facts and m.questID and Own.Facts(m.questID) or nil
        local name = (f and f.name) or ("Quest " .. tostring(m.questID))
        NAV.P(string.format("%s (%s): %.1f min played, %.1f min share, %s to %s, L%s to L%s, +%s XP, %s%s",
            tostring(name), tostring(m.questID), (m.playSeconds or 0) / 60, (m.shareSeconds or 0) / 60,
            tostring(m.acceptZone or "?"), tostring(m.turnZone or "?"), tostring(m.levelAccept or "?"), tostring(m.levelTurnIn or "?"),
            tostring(m.xp or 0), tostring(m.char or "?"), m.partial and " [partial, not averaged]" or ""))
    end
end

NAV.QT.events = CreateFrame("Frame")
for _, eventName in ipairs({
    "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT",
    "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "QUEST_LOG_UPDATE",
}) do
    pcall(NAV.QT.events.RegisterEvent, NAV.QT.events, eventName)
end
NAV.QT.events:SetScript("OnEvent", function(_, event, a, b, c)
    local Q = NAV.QT
    local ok, err = pcall(function()
        if event == "PLAYER_LOGIN" then
            Q.last = Q.clock() -- offline time never counts
            Q.needReconcile = true
            Q.startTicker()
            if C_Timer and C_Timer.After then
                C_Timer.After(20, function()
                    if Q.needReconcile then
                        Q.needReconcile = false
                        pcall(Q.reconcile, true)
                    end
                end)
            end
        elseif event == "PLAYER_ENTERING_WORLD" then
            if Q.last then
                Q.tick()
            else
                Q.last = Q.clock()
            end
        elseif event == "PLAYER_LOGOUT" then
            Q.tick()
            Q.last = nil
        elseif event == "QUEST_ACCEPTED" then
            Q.onAccepted(asNumber(b) or asNumber(a))
        elseif event == "QUEST_TURNED_IN" then
            Q.onTurnedIn(a, b)
        elseif event == "QUEST_REMOVED" then
            Q.onRemoved(a)
        elseif event == "QUEST_LOG_UPDATE" then
            if Q.needReconcile and Q.reconcile(false) then
                Q.needReconcile = false
            elseif Q.last and Q.clock() - Q.last >= 1 then
                Q.tick()
            end
        end
    end)
    if not ok then
        log("quest timing error (" .. tostring(event) .. "): " .. tostring(err))
    end
end)

