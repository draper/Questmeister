-- Questmeister ZoneClear.lua (non-visual engine).
-- Smart zone clear: sorts every quest under one zone header of the quest log into Keep, Drop or
-- Your call, with plain-English reasons, and runs a safe batch abandon (one quest per click).
-- No frames are made here. The zone header "Clear..." button and the review list call this API.
--
-- UI contract (all functions are pure unless marked live):
--   local ZC = QM.ZoneClear
--   local ctx = ZC.liveContext()                    -- live: reads the character; tests pass a plain table
--   local s   = ZC.newSession(zoneName, quests, ctx)-- quests = the quest log rows under the header
--   s.items                                          -- ordered list, Drop first, then Your call, then Keep
--     item = { questID, title, level, verdict = "Keep" | "Drop" | "Your call", checked, irreversible,
--              warning, reasons = { { tag, text }... }, reasonText, tags = { [tag] = true } }
--   s:toggle(qid) -> checked, warning                -- warning is set when the quest is irreversible
--   s:selectedCount(), s:buttonLabel(), s:canAbandon(inCombat) -> ok, reason
--   s:stepAbandon(inCombat, abandonFn) -> result     -- abandons at most ONE quest per call
--   result = { ok, qid, reason, remaining, label, finished }
--   The button stays disabled when canAbandon says no. A click calls stepAbandon once; the label
--   then counts down: "Abandon 3 quests" -> "Abandon 2 quests" -> "Abandon 1 quest".
--
-- Verdict rules (ZC.classify):
--   Keep reasons:  attunement, chain (finishing it unlocks later quests), nearly_done, reward_upgrade, gold_value.
--   Drop reasons:  grey, low_xp, poor_reward, far.
--   An attunement or chain quest is always Keep. Keep reasons with no drop reason: Keep.
--   Keep reasons together with a drop reason (mixed signals): Your call.
--   Only drop reasons: Drop when the quest is grey or has two or more; one weak reason alone: Your call.
--   No reasons at all: Your call.
--   Irreversible quests (attunement, event, started by an item or object, or flagged) always carry a
--   warning and start unchecked. One that would be a Drop is shown as Your call.
--   Each item also has shortText (one concise reason line) and line (the row text: the warning first
--   for an irreversible quest), for the review panel.
local _, QM = ...

local ZC = {}
QM.ZoneClear = ZC

local floor, min, max = math.floor, math.min, math.max
local concat = table.concat

-- Tunable limits. A caller can override any of them with ctx.limits.
ZC.LIMITS = {
    nearly = 0.75,            -- share of objectives done that counts as nearly done
    lowXpShare = 0.015,       -- quest XP below this share of the level bar is low
    lowXpPerLevel = 25,       -- with no level bar known: low XP is under this times the player level
    poorCopper = 40,          -- coin reward under this times the player level is poor (when no item)
    goldCopper = 300,         -- coin (or best sell value) at or over this times the player level is notable
    farDistance = 0.45,       -- map distance (0..1) at which a turn-in on the same map is far
}

ZC.VERDICT_KEEP, ZC.VERDICT_DROP, ZC.VERDICT_CALL = "Keep", "Drop", "Your call"
local KEEP, DROP, CALL = ZC.VERDICT_KEEP, ZC.VERDICT_DROP, ZC.VERDICT_CALL
local VERDICT_ORDER = { [DROP] = 1, [CALL] = 2, [KEEP] = 3 }

local KEEP_TAGS = { attunement = true, chain = true, nearly_done = true, reward_upgrade = true, gold_value = true }
local DROP_TAGS = { grey = true, low_xp = true, poor_reward = true, far = true }
ZC.KEEP_TAGS, ZC.DROP_TAGS = KEEP_TAGS, DROP_TAGS

local function num(v)
    return tonumber(v)
end

local function limits(ctx)
    local base = ZC.LIMITS
    local over = type(ctx) == "table" and ctx.limits
    if type(over) ~= "table" then
        return base
    end
    local out = {}
    for k, v in pairs(base) do
        out[k] = v
    end
    for k, v in pairs(over) do
        out[k] = v
    end
    return out
end

local function isSet(t, key)
    if type(t) == "function" then
        local ok, v = pcall(t, key)
        return ok and v and true or false
    end
    return type(t) == "table" and t[key] and true or false
end

-- Money as "1g 20s 5c" (zero parts left out).
function ZC.money(copper)
    copper = floor(num(copper) or 0)
    if copper <= 0 then
        return "0c"
    end
    local g, s, c = floor(copper / 10000), floor((copper % 10000) / 100), copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 then parts[#parts + 1] = c .. "c" end
    return concat(parts, " ")
end

-- Quest facts from the compiled tables (nil when the quest is not in them).
local function factsFor(qid, ctx)
    if type(ctx) == "table" and type(ctx.facts) == "function" then
        local ok, f = pcall(ctx.facts, qid)
        return ok and f or nil
    end
    local own = QM.Data and QM.Data.Own
    if own and own.Facts and own.HasData and own.HasData() then
        local ok, f = pcall(own.Facts, qid)
        return ok and f or nil
    end
    return nil
end

-- Levels below the player at which a quest is grey. The client's own green range is passed as
-- ctx.greyGap when known (liveContext does that); otherwise 5 at level 1, one more per 20 levels, up to 8.
function ZC.greyGap(playerLevel, ctx)
    local g = type(ctx) == "table" and ctx.greyGap
    if type(g) == "function" then
        local ok, v = pcall(g, playerLevel)
        g = ok and v or nil
    end
    g = num(g)
    if g then
        return g
    end
    return min(8, 5 + floor((num(playerLevel) or 1) / 20))
end

-- Later quests this one unlocks, from the compiled prerequisite chains (QM.Data.Gen).
-- Reverse index (prerequisite -> quests that list it) is built once on first use.
local chainIndex
function ZC.resetChainIndex()
    chainIndex = nil
end

local function buildChainIndex()
    local idx = {}
    local g = QM.Data and QM.Data.Gen
    if type(g) ~= "table" or type(g.Zones) ~= "table" then
        return idx
    end
    local seen = {}
    local function link(parent, child)
        local key = parent .. ":" .. child
        if seen[key] then return end
        seen[key] = true
        local list = idx[parent]
        if not list then
            list = {}
            idx[parent] = list
        end
        list[#list + 1] = child
    end
    for _, shard in pairs(g.Zones) do
        for qid, raw in pairs(shard) do
            if type(raw) == "string" then
                -- The last four fields are prerequisites (all), prerequisites (any), exclusive, tag.
                local all, any = raw:match("|([^|]*)|([^|]*)|[^|]*|[^|]*$")
                for _, list in ipairs({ all or "", any or "" }) do
                    for p in list:gmatch("%d+") do
                        link(tonumber(p), qid)
                    end
                end
            end
        end
    end
    return idx
end

local function factionLetter(ctx)
    local f = type(ctx) == "table" and ctx.faction
    if f == "Alliance" then return "A" end
    if f == "Horde" then return "H" end
    if f == "A" or f == "H" then return f end
    return nil
end

-- Quests worth doing that this one leads to, for this character: not done, not in the log,
-- not grey, right faction. Returns a list of quest IDs.
function ZC.downstream(qid, ctx)
    if type(ctx) == "table" and type(ctx.downstream) == "function" then
        local ok, list = pcall(ctx.downstream, qid)
        return ok and type(list) == "table" and list or {}
    end
    if not chainIndex then
        chainIndex = buildChainIndex()
    end
    local out = {}
    local level = num(ctx and ctx.level)
    local gap = ZC.greyGap(level, ctx)
    local fac = factionLetter(ctx)
    for _, child in ipairs(chainIndex[qid] or {}) do
        local f = factsFor(child, ctx)
        local worth = not isSet(ctx and ctx.completed, child) and not isSet(ctx and ctx.log, child)
        if worth and f then
            if f.faction and fac and f.faction ~= fac then worth = false end
            if f.level and level and f.level <= level - gap then worth = false end
        end
        if worth then
            out[#out + 1] = child
        end
    end
    table.sort(out)
    return out
end

-- Share of objectives done: 1 when the quest is complete, nil when the log has no objectives.
local function progress(q)
    if q.isComplete then
        return 1
    end
    local objs = q.objectives
    if type(objs) ~= "table" or #objs == 0 then
        return nil
    end
    local have, need = 0, 0
    for _, o in ipairs(objs) do
        local n = num(o.need)
        if n and n > 0 then
            have = have + min(num(o.have) or 0, n)
            need = need + n
        elseif o.finished then
            have, need = have + 1, need + 1
        else
            need = need + 1
        end
    end
    if need == 0 then
        return nil
    end
    return have / need
end

local function distance(a, b)
    local dx, dy = (a.x or 0) - (b.x or 0), (a.y or 0) - (b.y or 0)
    return (dx * dx + dy * dy) ^ 0.5
end

-- Where the quest leads: the maps of the turn-in and the objective spots (from the compiled tables).
-- Returns a list of { uiMapId, x, y } and the turn-in spot.
local function targets(f)
    local list, turnIn = {}, nil
    if type(f) ~= "table" then
        return list, nil
    end
    if f.turnIn and f.turnIn.uiMapId then
        turnIn = { uiMapId = f.turnIn.uiMapId, x = f.turnIn.x, y = f.turnIn.y }
        list[#list + 1] = turnIn
    end
    for _, o in ipairs(f.objectives or {}) do
        for _, l in ipairs(o.locations or {}) do
            if l.uiMapId then
                list[#list + 1] = { uiMapId = l.uiMapId, x = l.x, y = l.y }
            end
        end
    end
    return list, turnIn
end

-- True, text when the quest is far from where the player stands; nil when unknown.
local function farCheck(q, f, ctx, lim)
    if type(ctx) ~= "table" then
        return nil
    end
    local spots, turnIn = targets(f)
    local here = num(ctx.uiMapId)
    if here and #spots > 0 then
        local sameMap = false
        for _, sp in ipairs(spots) do
            local same = sp.uiMapId == here
            if not same and type(ctx.sameZone) == "function" then
                local ok, v = pcall(ctx.sameZone, sp.uiMapId, here)
                same = ok and v and true or false
            end
            if same then
                sameMap = true
            end
        end
        if not sameMap then
            return true, "Its turn-in and objectives are in another zone"
        end
        local pos = ctx.pos
        if turnIn and turnIn.uiMapId == here and turnIn.x and turnIn.y and type(pos) == "table" and pos.x and pos.y
            and (pos.uiMapId == nil or pos.uiMapId == here) and #spots == 1 then
            if distance(turnIn, pos) >= lim.farDistance then
                return true, "Its turn-in is across the zone from you"
            end
        end
        return false
    end
    local zoneName = type(ctx.zone) == "string" and ctx.zone:lower() or nil
    local qZone = type(q.zone) == "string" and q.zone:lower() or nil
    if zoneName and qZone and zoneName ~= "" and qZone ~= "" then
        if zoneName ~= qZone then
            return true, "It belongs to " .. q.zone .. ", not where you are"
        end
        return false
    end
    return nil
end

-- Irreversible: abandoning may lose a one-time quest or an attunement step. Returns warning text or nil.
local function irreversibleWarning(q, f, ctx)
    local AT = QM.Attune
    local entry = AT and AT.entry and AT.entry(q.questID)
    if entry then
        local chain = AT.chainName and AT.chainName(entry.chain) or tostring(entry.chain)
        return "Part of the " .. chain .. " attunement. Abandoning it can set the whole chain back.",
            "Attunement quest · abandoning sets the chain back"
    end
    if q.irreversible or isSet(ctx and ctx.irreversible, q.questID) then
        return "This quest cannot be picked up again. Abandoning it may lose it for good.",
            "Cannot be re-accepted from the field"
    end
    if q.startedByItem or q.itemStarted then
        return "Started by an item. Once abandoned, you may not be able to start it again.",
            "Started by an item · cannot re-accept"
    end
    if q.oneTime or q.unique then
        return "A one-time quest. Once abandoned, you may not get it back.",
            "One-time quest · cannot re-accept"
    end
    if q.isEvent or q.event then
        return "A seasonal event quest. Abandoning it may mean waiting for the event to return.",
            "Event quest · may not return"
    end
    if f and f.giver == nil and f.questId then
        return "Started by an item or object, not a quest giver. Abandoning it may lose it.",
            "Started by an item or object · cannot re-accept"
    end
    return nil
end

local function reasonRow(tag, text, short)
    return { tag = tag, text = text, short = short or text }
end

local function thousands(n)
    local s = tostring(floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

-- Classifies one quest. quest: a quest log row ({ questID, title, level, isComplete, objectives,
-- zone, reward... }). ctx: the player ({ level, faction, uiMapId, pos, zone, xpMax, completed, log, ... }).
-- Returns an item (see the UI contract at the top of this file).
function ZC.classify(quest, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local q = type(quest) == "table" and quest or {}
    local qid = num(q.questID)
    local lim = limits(ctx)
    local f = qid and factsFor(qid, ctx) or nil
    local plevel = num(ctx.level)
    local qlevel = num(q.level) or (f and num(f.level))
    if qlevel == 0 then qlevel = nil end
    local keep, drop = {}, {}

    -- Keep: attunement, then chain.
    local AT = QM.Attune
    local entry = qid and AT and AT.entry and AT.entry(qid)
    if entry then
        local chain = AT.chainName and AT.chainName(entry.chain) or tostring(entry.chain)
        local text = "Attunement quest for " .. chain
        local stepNum = AT.stepNum and AT.stepNum(entry.step)
        if AT.isStep and AT.isStep(qid) and stepNum then
            text = "Attunement step " .. stepNum .. " for " .. chain
        end
        local short = stepNum and AT.isStep and AT.isStep(qid) and ("Attunement step " .. stepNum .. " · " .. AT.chainName(entry.chain)) or ("Attunement · " .. chain)
        keep[#keep + 1] = reasonRow("attunement", text, short)
    end
    if qid then
        local list = ZC.downstream(qid, ctx)
        if #list > 0 then
            keep[#keep + 1] = reasonRow("chain",
                "Finishing it unlocks " .. #list .. (#list == 1 and " more quest" or " more quests") .. " in its chain",
                "Chain step · unlocks " .. #list .. " later")
        end
    end

    -- Keep: nearly done.
    local prog = progress(q)
    if prog and prog >= 1 then
        local xpGain = num(q.xp) or (f and num(f.xp))
        keep[#keep + 1] = reasonRow("nearly_done", "Ready to turn in",
            "Ready to turn in" .. (xpGain and xpGain > 0 and (" · +" .. thousands(xpGain) .. " XP") or ""))
    elseif prog and prog >= lim.nearly then
        keep[#keep + 1] = reasonRow("nearly_done", "Nearly done (" .. floor(prog * 100) .. "% of the objectives)",
            "Nearly done · " .. floor(prog * 100) .. "%")
    end

    -- Rewards (from the row, or ctx.rewardFor).
    local reward = q.reward
    if reward == nil and type(ctx.rewardFor) == "function" and qid then
        local ok, r = pcall(ctx.rewardFor, qid, q)
        reward = ok and r or nil
    end
    local upgradeName
    if type(reward) == "table" then
        if reward.upgrade then
            upgradeName = type(reward.upgrade) == "string" and reward.upgrade or nil
            keep[#keep + 1] = reasonRow("reward_upgrade",
                "Reward is a gear upgrade for you" .. (upgradeName and (": " .. upgradeName) or ""), "Gear upgrade reward")
        else
            for _, list in ipairs({ reward.items or {}, reward.choices or {} }) do
                for _, it in ipairs(list) do
                    if type(it) == "table" and it.upgrade and not upgradeName then
                        upgradeName = it.name or "item"
                        keep[#keep + 1] = reasonRow("reward_upgrade", "Reward is a gear upgrade for you: " .. upgradeName, "Gear upgrade reward")
                    end
                end
            end
        end
        local value = num(reward.copper) or 0
        for _, it in ipairs(reward.choices or {}) do
            if type(it) == "table" then
                value = max(value, (num(reward.copper) or 0) + (num(it.sellValue) or 0))
            end
        end
        if plevel and value >= lim.goldCopper * plevel then
            keep[#keep + 1] = reasonRow("gold_value", "Pays or sells for about " .. ZC.money(value), "Pays " .. ZC.money(value))
        end
    end

    -- Drop: grey, low XP, poor reward, far.
    local gap = ZC.greyGap(plevel, ctx)
    if plevel and qlevel and qlevel <= plevel - gap then
        drop[#drop + 1] = reasonRow("grey",
            "Grey quest: level " .. qlevel .. " is well below your level " .. plevel, "Gray level")
    end
    local xp = num(q.xp) or (type(reward) == "table" and num(reward.xp)) or (f and num(f.xp))
    if xp and plevel then
        local xpMax = num(ctx.xpMax)
        local low
        if xpMax and xpMax > 0 then
            low = xp / xpMax < lim.lowXpShare
        else
            low = xp < lim.lowXpPerLevel * plevel
        end
        if low then
            drop[#drop + 1] = reasonRow("low_xp", "Low XP: " .. xp .. " is little at your level", "low XP")
        end
    end
    if type(reward) == "table" and plevel then
        local hasItem = (#(reward.items or {}) > 0) or (#(reward.choices or {}) > 0)
        local value = num(reward.copper) or 0
        if not hasItem and value < lim.poorCopper * plevel then
            drop[#drop + 1] = reasonRow("poor_reward", "Poor reward: no gear and only " .. ZC.money(value), "poor reward")
        end
    end
    local isFar, farText = farCheck(q, f, ctx, lim)
    if isFar then
        drop[#drop + 1] = reasonRow("far", farText or "Far from where you are", "far from you")
    end

    -- Verdict.
    local hasTag = {}
    local reasons = {}
    for _, r in ipairs(keep) do hasTag[r.tag] = true reasons[#reasons + 1] = r end
    for _, r in ipairs(drop) do hasTag[r.tag] = true reasons[#reasons + 1] = r end
    local verdict
    if hasTag.attunement or hasTag.chain then
        verdict = KEEP
    elseif #keep > 0 and #drop == 0 then
        verdict = KEEP
    elseif #keep > 0 and #drop > 0 then
        verdict = CALL
    elseif #drop > 0 then
        verdict = (hasTag.grey or #drop >= 2) and DROP or CALL
    else
        verdict = CALL
        reasons[#reasons + 1] = reasonRow("mixed", "No strong reason to keep or drop it", "No strong signal either way")
    end
    if verdict == CALL and #keep > 0 and #drop > 0 then
        reasons[#reasons + 1] = reasonRow("mixed", "Mixed signals, so it is your call", "mixed signals")
    elseif verdict == CALL and #drop == 1 and #keep == 0 then
        reasons[#reasons + 1] = reasonRow("mixed", "Only one weak reason to drop it", "one weak reason to drop")
    end

    local warning, warningShort = irreversibleWarning(q, f, ctx)
    if warning and verdict == DROP then
        -- Never offered as a drop: the review shows it as Your call, unchecked, with the warning.
        verdict = CALL
    end
    local texts, shorts = {}, {}
    for _, r in ipairs(reasons) do
        texts[#texts + 1] = r.text
        if r.tag ~= "mixed" then shorts[#shorts + 1] = r.short end
    end
    if prog and prog < 1 and not hasTag.nearly_done and q.objectives and #q.objectives > 0 then
        local have, need = 0, 0
        for _, o in ipairs(q.objectives) do
            have, need = have + (num(o.have) or 0), need + (num(o.need) or 0)
        end
        if need > 0 then
            table.insert(shorts, min(#shorts + 1, 2), have .. "/" .. need .. " progress")
        end
    end
    if #shorts == 0 then shorts[1] = reasons[1] and reasons[1].short or "" end
    local shortText = concat(shorts, " · ")
    local line = shortText
    if warningShort then
        line = hasTag.attunement and shortText or (warningShort .. " · " .. shortText)
    end
    local checked = (verdict == DROP) and not warning
    return {
        questID = qid,
        title = q.title or (f and f.name) or (qid and ("Quest " .. qid)) or "Unknown quest",
        level = qlevel,
        zone = q.zone,
        logSlot = q.logSlot,
        verdict = verdict,
        reasons = reasons,
        reasonText = concat(texts, ". "),
        shortText = shortText,
        line = line,
        tags = hasTag,
        irreversible = warning ~= nil,
        warning = warning,
        warningShort = warningShort,
        checked = checked,
    }
end

-- Classifies every quest under one zone header. Order: Drop, Your call, Keep; then by level, then title.
function ZC.classifyZone(quests, ctx)
    local items, seen = {}, {}
    for _, q in ipairs(quests or {}) do
        local qid = type(q) == "table" and num(q.questID)
        if qid and not seen[qid] then
            seen[qid] = true
            items[#items + 1] = ZC.classify(q, ctx)
        end
    end
    table.sort(items, function(a, b)
        local va, vb = VERDICT_ORDER[a.verdict], VERDICT_ORDER[b.verdict]
        if va ~= vb then return va < vb end
        local la, lb = a.level or 0, b.level or 0
        if la ~= lb then return la < lb end
        if a.title ~= b.title then return tostring(a.title) < tostring(b.title) end
        return a.questID < b.questID
    end)
    return items
end

function ZC.counts(items)
    local c = { [KEEP] = 0, [DROP] = 0, [CALL] = 0 }
    for _, it in ipairs(items or {}) do
        c[it.verdict] = (c[it.verdict] or 0) + 1
    end
    return c
end

-- Live combat check (nil/false outside the game).
local function liveCombat()
    if type(InCombatLockdown) == "function" then
        local ok, v = pcall(InCombatLockdown)
        return ok and v and true or false
    end
    return false
end

-- Review session: the checked state of every quest and the one-per-click abandon countdown.
local S = {}
S.__index = S

function ZC.newSession(zoneName, quests, ctx)
    local s = setmetatable({}, S)
    s.zone = zoneName
    s.ctx = type(ctx) == "table" and ctx or {}
    s.items = ZC.classifyZone(quests, s.ctx)
    s.byID = {}
    for _, it in ipairs(s.items) do
        s.byID[it.questID] = it
        it.abandoned = false
    end
    s.abandonedCount = 0
    return s
end

function S:get(qid)
    return self.byID[num(qid)]
end

function S:isChecked(qid)
    local it = self:get(qid)
    return it ~= nil and it.checked and not it.abandoned or false
end

function S:setChecked(qid, v)
    local it = self:get(qid)
    if not it or it.abandoned then
        return false
    end
    it.checked = v and true or false
    return it.checked
end

-- Flips one quest. Returns the new state and the warning (set for irreversible quests).
function S:toggle(qid)
    local it = self:get(qid)
    if not it or it.abandoned then
        return false, nil
    end
    it.checked = not it.checked
    return it.checked, it.warning
end

function S:selectedIds()
    local out = {}
    for _, it in ipairs(self.items) do
        if it.checked and not it.abandoned then
            out[#out + 1] = it.questID
        end
    end
    return out
end

function S:selectedCount()
    return #self:selectedIds()
end

-- Checked quests that carry a warning (the review list shows these before the click).
function S:irreversibleSelected()
    local n = 0
    for _, it in ipairs(self.items) do
        if it.checked and not it.abandoned and it.irreversible then
            n = n + 1
        end
    end
    return n
end

function S:buttonLabel()
    local n = self:selectedCount()
    return "Abandon " .. n .. (n == 1 and " quest" or " quests")
end

-- Button text for the review panel. Before the first abandon it is the plain label; while the
-- countdown runs it reads "Abandon 1 quest left"; when nothing is left after at least one abandon, "Done".
function S:countdownLabel()
    local n = self:selectedCount()
    if self.abandonedCount > 0 then
        if n == 0 then
            return "Done"
        end
        return "Abandon " .. n .. (n == 1 and " quest left" or " quests left")
    end
    return self:buttonLabel()
end

function S:isDone()
    return self.abandonedCount > 0 and self:selectedCount() == 0
end

-- The quest the next click abandons (reversible ones first, then list order), or nil.
function S:nextQuestID()
    for pass = 1, 2 do
        for _, it in ipairs(self.items) do
            if it.checked and not it.abandoned and (it.irreversible == (pass == 2)) then
                return it.questID
            end
        end
    end
    return nil
end

-- Returns ok, reason. inCombat may be nil: the live lock is read then. Combat blocks either way.
function S:canAbandon(inCombat)
    if inCombat or liveCombat() then
        return false, "In combat"
    end
    if self:selectedCount() == 0 then
        return false, "Nothing selected"
    end
    return true
end

-- Abandon through the client: pick the log entry, then set and confirm the abandon. Live only.
function ZC.abandonQuest(qid)
    qid = num(qid)
    if not qid then
        return false, "No quest"
    end
    local cq = C_QuestLog
    if type(cq) == "table" and cq.SetSelectedQuest and cq.SetAbandonQuest and cq.AbandonQuest then
        local ok = pcall(function()
            cq.SetSelectedQuest(qid)
            cq.SetAbandonQuest()
            cq.AbandonQuest()
        end)
        return ok, ok and nil or "Client refused"
    end
    if type(GetNumQuestLogEntries) == "function" and type(GetQuestLogTitle) == "function"
        and type(SelectQuestLogEntry) == "function" and type(SetAbandonQuest) == "function"
        and type(AbandonQuest) == "function" then
        local okN, n = pcall(GetNumQuestLogEntries)
        for i = 1, okN and num(n) or 0 do
            local okT, _, _, _, isHeader, _, _, _, id = pcall(GetQuestLogTitle, i)
            if okT and not isHeader and num(id) == qid then
                local ok = pcall(function()
                    SelectQuestLogEntry(i)
                    SetAbandonQuest()
                    AbandonQuest()
                end)
                return ok, ok and nil or "Client refused"
            end
        end
        return false, "Not in the quest log"
    end
    return false, "No abandon call here"
end

-- One click, one abandon. Takes the first checked quest (reversible ones before irreversible ones),
-- calls abandonFn(qid, item) once, and on success removes it from the selection.
-- abandonFn defaults to ZC.abandonQuest and returns true on success, or false and a reason.
-- Returns { ok, qid, reason, remaining, label, finished }.
function S:stepAbandon(inCombat, abandonFn)
    local function result(t)
        t.remaining = self:selectedCount()
        t.label = self:buttonLabel()
        t.finished = t.remaining == 0
        return t
    end
    local can, why = self:canAbandon(inCombat)
    if not can then
        return result({ ok = false, reason = why })
    end
    local fn = abandonFn or ZC.abandonQuest
    local inLog = self.ctx.inLog
    for pass = 1, 2 do
        for _, it in ipairs(self.items) do
            if it.checked and not it.abandoned and (it.irreversible == (pass == 2)) then
                if type(inLog) == "function" and not isSet(inLog, it.questID) then
                    -- Already gone from the log (turned in or abandoned elsewhere): drop it from the list.
                    it.abandoned, it.checked, it.gone = true, false, true
                else
                    local ok, done, err = pcall(fn, it.questID, it)
                    if ok and done then
                        it.abandoned, it.checked = true, false
                        self.abandonedCount = self.abandonedCount + 1
                        return result({ ok = true, qid = it.questID })
                    end
                    return result({ ok = false, qid = it.questID, reason = (ok and err) or "Could not abandon it" })
                end
            end
        end
    end
    return result({ ok = false, reason = "Nothing selected" })
end

-- Builds the player context from the live client. Every call is guarded, so a missing one
-- only leaves its field empty. Live only.
function ZC.liveContext()
    local ctx = {}
    local function call(fn, ...)
        if type(fn) ~= "function" then return nil end
        local ok, a, b = pcall(fn, ...)
        if ok then return a, b end
        return nil
    end
    local public = QM.public or function(v) return v end
    ctx.level = num(public(call(UnitLevel, "player")))
    ctx.faction = public(call(UnitFactionGroup, "player"))
    ctx.xpMax = num(public(call(UnitXPMax, "player")))
    ctx.zone = public(call(GetRealZoneText)) or public(call(GetZoneText))
    ctx.greyGap = num(public(call(GetQuestGreenRange)))
    local cm = C_Map
    if type(cm) == "table" and cm.GetBestMapForUnit then
        ctx.uiMapId = num(public(call(cm.GetBestMapForUnit, "player")))
        if ctx.uiMapId and cm.GetPlayerMapPosition then
            local p = call(cm.GetPlayerMapPosition, ctx.uiMapId, "player")
            if type(p) == "table" and p.GetXY then
                local x, y = call(p.GetXY, p)
                if x and y then
                    ctx.pos = { uiMapId = ctx.uiMapId, x = x, y = y }
                end
            end
        end
    end
    local cl = C_QuestLog
    if type(cl) == "table" and cl.IsQuestFlaggedCompleted then
        ctx.completed = function(qid) return call(cl.IsQuestFlaggedCompleted, qid) end
    end
    if type(cl) == "table" and cl.GetLogIndexForQuestID then
        ctx.inLog = function(qid) return call(cl.GetLogIndexForQuestID, qid) ~= nil end
    end
    ctx.log = ctx.inLog
    ctx.inCombat = liveCombat()
    return ctx
end

-- Reads a quest's rewards from the open quest log entry (coin, XP, item choices and whether an
-- item beats what the player wears). Live only; fills quest.reward when the client has it.
local SLOT = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_BODY = { 4 },
    INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16 },
    INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_SHIELD = { 17 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 },
    INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 },
}
ZC.SLOTS = SLOT

-- True when the item at link would be a higher item level than what is worn in its slot (or the slot is empty).
function ZC.isUpgrade(link, api)
    api = api or {}
    local itemInfo = api.itemInfo or GetItemInfo
    local equipped = api.equipped or GetInventoryItemLink
    if type(itemInfo) ~= "function" or type(equipped) ~= "function" or not link then
        return false
    end
    local ok, _, _, _, ilvl, minLevel, _, _, _, equipLoc = pcall(itemInfo, link)
    local slots = ok and SLOT[equipLoc]
    if not slots or not num(ilvl) then
        return false
    end
    local lowest
    for _, slot in ipairs(slots) do
        local okE, worn = pcall(equipped, "player", slot)
        local wlevel = 0
        if okE and worn then
            local okW, _, _, _, wl = pcall(itemInfo, worn)
            wlevel = okW and num(wl) or 0
        end
        lowest = lowest and min(lowest, wlevel) or wlevel
    end
    return num(ilvl) > (lowest or 0)
end

function ZC.liveReward(logIndex, api)
    api = api or {}
    local select_ = api.select or SelectQuestLogEntry
    if type(select_) ~= "function" or not logIndex then
        return nil
    end
    local current = type(GetQuestLogSelection) == "function" and select(2, pcall(GetQuestLogSelection)) or nil
    local reward = { items = {}, choices = {}, copper = 0 }
    local ok = pcall(function()
        select_(logIndex)
        reward.copper = num((api.money or GetQuestLogRewardMoney or function() return 0 end)()) or 0
        reward.xp = num((api.xp or GetQuestLogRewardXP or function() return nil end)())
        local link = api.link or GetQuestLogItemLink
        local nChoice = num((api.numChoices or GetNumQuestLogChoices or function() return 0 end)()) or 0
        for i = 1, nChoice do
            local l = link and link("choice", i)
            if l then
                local info = api.itemInfo or GetItemInfo
                local okI, name, _, _, _, _, _, _, _, _, _, sellPrice = pcall(info, l)
                reward.choices[#reward.choices + 1] = {
                    name = okI and name or nil, sellValue = okI and num(sellPrice) or 0, upgrade = ZC.isUpgrade(l, api),
                }
            end
        end
        local nItems = num((api.numRewards or GetNumQuestLogRewards or function() return 0 end)()) or 0
        for i = 1, nItems do
            local l = link and link("reward", i)
            if l then
                local info = api.itemInfo or GetItemInfo
                local okI, name = pcall(info, l)
                reward.items[#reward.items + 1] = { name = okI and name or nil, upgrade = ZC.isUpgrade(l, api) }
            end
        end
    end)
    if type(current) == "number" and current > 0 then
        pcall(select_, current)
    end
    return ok and reward or nil
end
