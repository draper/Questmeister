-- Questmeister attunement / key chain quest IDs.
-- verified = true: the quest is in the compiled quest data (Data/Gen) with the same faction,
-- and its prerequisites agree with the step order. tools/test_attunement_data.lua checks this.
-- verified = false: kept for later, never shown. Molten Core 7848 and 7487 are two IDs for one
-- quest and neither has been seen offered in game. Blackwing Lair, Naxxramas and the Barrow Deeps
-- chain have not been confirmed in game. 7487, 96265, 96266 and 97252 are not in Data/Gen yet.
-- Step 0 rows show dim as optional and never count as steps.
QM_ATTUNEMENTS = {
  [4182] = {chain="Onyxia (Alliance)", step=1, faction="A", verified=true},
  [4183] = {chain="Onyxia (Alliance)", step=2, faction="A", verified=true},
  [4184] = {chain="Onyxia (Alliance)", step=3, faction="A", verified=true},
  [4185] = {chain="Onyxia (Alliance)", step=4, faction="A", verified=true},
  [4186] = {chain="Onyxia (Alliance)", step=5, faction="A", verified=true},
  [4223] = {chain="Onyxia (Alliance)", step=6, faction="A", verified=true},
  [4224] = {chain="Onyxia (Alliance)", step=7, faction="A", verified=true},
  [4241] = {chain="Onyxia (Alliance)", step=8, faction="A", verified=true},
  [4242] = {chain="Onyxia (Alliance)", step=9, faction="A", verified=true},
  [4264] = {chain="Onyxia (Alliance)", step=10, faction="A", verified=true},
  [4282] = {chain="Onyxia (Alliance)", step=11, faction="A", verified=true},
  [4322] = {chain="Onyxia (Alliance)", step=12, faction="A", verified=true},
  [6402] = {chain="Onyxia (Alliance)", step=13, faction="A", verified=true},
  [6403] = {chain="Onyxia (Alliance)", step=14, faction="A", verified=true},
  [99435] = {chain="Onyxia (Alliance)", step=14, faction="A", verified=true},
  [6501] = {chain="Onyxia (Alliance)", step=15, faction="A", verified=true},
  [6502] = {chain="Onyxia (Alliance)", step=16, faction="A", verified=true},
  [98325] = {chain="Onyxia (Horde)", step=1, faction="H", verified=true},
  [4903] = {chain="Onyxia (Horde)", step=2, faction="H", verified=true},
  [4941] = {chain="Onyxia (Horde)", step=3, faction="H", verified=true},
  [4974] = {chain="Onyxia (Horde)", step=4, faction="H", verified=true},
  [6566] = {chain="Onyxia (Horde)", step=5, faction="H", verified=true},
  [6567] = {chain="Onyxia (Horde)", step=6, faction="H", verified=true},
  [6568] = {chain="Onyxia (Horde)", step=7, faction="H", verified=true},
  [6569] = {chain="Onyxia (Horde)", step=8, faction="H", verified=true},
  [6570] = {chain="Onyxia (Horde)", step=9, faction="H", verified=true},
  [6582] = {chain="Onyxia (Horde)", step=10, faction="H", verified=true},
  [6583] = {chain="Onyxia (Horde)", step=10, faction="H", verified=true},
  [6584] = {chain="Onyxia (Horde)", step=10, faction="H", verified=true},
  [6585] = {chain="Onyxia (Horde)", step=11, faction="H", verified=true},
  [6601] = {chain="Onyxia (Horde)", step=12, faction="H", verified=true},
  [6602] = {chain="Onyxia (Horde)", step=13, faction="H", verified=true},
  [4742] = {chain="Upper Blackrock Spire (Seal of Ascension)", step=1, faction="B", verified=true},
  [4743] = {chain="Upper Blackrock Spire (Seal of Ascension)", step=2, faction="B", verified=true},
  [5097] = {chain="Scholomance Key (Alliance)", step=0, faction="A", verified=true},
  [5533] = {chain="Scholomance Key (Alliance)", step=1, faction="A", verified=true},
  [5537] = {chain="Scholomance Key (Alliance)", step=2, faction="A", verified=true},
  [5538] = {chain="Scholomance Key (Alliance)", step=3, faction="A", verified=true},
  [5801] = {chain="Scholomance Key (Alliance)", step=4, faction="A", verified=true},
  [5803] = {chain="Scholomance Key (Alliance)", step=5, faction="A", verified=true},
  [5505] = {chain="Scholomance Key (Alliance)", step=6, faction="A", verified=true},
  [5098] = {chain="Scholomance Key (Horde)", step=0, faction="H", verified=true},
  [838] = {chain="Scholomance Key (Horde)", step=1, faction="H", verified=true},
  [964] = {chain="Scholomance Key (Horde)", step=2, faction="H", verified=true},
  [5514] = {chain="Scholomance Key (Horde)", step=3, faction="H", verified=true},
  [5802] = {chain="Scholomance Key (Horde)", step=4, faction="H", verified=true},
  [5804] = {chain="Scholomance Key (Horde)", step=5, faction="H", verified=true},
  [5511] = {chain="Scholomance Key (Horde)", step=6, faction="H", verified=true},
  [3801] = {chain="Shadowforge Key (Blackrock Depths)", step=1, faction="B", verified=true},
  [3802] = {chain="Shadowforge Key (Blackrock Depths)", step=2, faction="B", verified=true},
  [7848] = {chain="Molten Core", step=1, faction="B", verified=false},
  [7487] = {chain="Molten Core", step=1, faction="B", verified=false},
  [7761] = {chain="Blackwing Lair", step=1, faction="B", verified=false},
  [9121] = {chain="Naxxramas", step=1, faction="B", verified=false},
  [9122] = {chain="Naxxramas", step=1, faction="B", verified=false},
  [9123] = {chain="Naxxramas", step=1, faction="B", verified=false},
  [96265] = {chain="Barrow Deeps (Brooch of the Wardens)", step=1, faction="B", verified=false},
  [96266] = {chain="Barrow Deeps (Brooch of the Wardens)", step=2, faction="B", verified=false},
  [97252] = {chain="Barrow Deeps (Brooch of the Wardens)", step=3, faction="B", verified=false},
  [92432] = {chain="City of Dalaran key (Dalaran Sewer Key)", step=1, faction="A", verified=true},
  [92458] = {chain="City of Dalaran key (Dalaran Sewer Key)", step=2, faction="A", verified=true},
  [92457] = {chain="City of Dalaran key (Dalaran Sewer Key)", step="side", faction="A", verified=true},
  [92459] = {chain="City of Dalaran key (Dalaran Sewer Key)", step=3, faction="A", verified=true},
  [544] = {chain="City of Dalaran key (Dalaran Sewer Key)", step=1, faction="H", verified=true},
  [545] = {chain="City of Dalaran key (Dalaran Sewer Key)", step=2, faction="H", verified=true},
  [93680] = {chain="City of Dalaran key (Dalaran Sewer Key)", step="1 (alternate)", faction="H", verified=true},
  [92434] = {chain="City of Dalaran key (Dalaran Sewer Key)", step=3, faction="H", verified=true},
  [96984] = {chain="City of Dalaran key (Dalaran Sewer Key)", step=4, faction="H", verified=true},
  [97287] = {chain="City of Dalaran key (Dalaran Sewer Key)", step=5, faction="H", verified=true},
}

-- 0.2.7.17: pinned ATTUNEMENTS group. Reads QM_ATTUNEMENTS (above).
-- Only verified rows for the player's faction show. Step 0 quests are optional:
-- they show with a dim "optional" but never count as steps.
local _, QM = ...
local AT = {}
QM.Attune = AT

AT.KEY = "quest:attunements"
AT.KEY_ICON = "|TInterface\\Icons\\INV_Misc_Key_03:12:12|t"
AT.DOT = " \194\183 "

local function num(v)
    return tonumber(v)
end

function AT.faction()
    local f
    if UnitFactionGroup then
        local ok, v = pcall(UnitFactionGroup, "player")
        if ok and type(v) == "string" then
            f = v
        end
    end
    if f == "Alliance" then
        return "A"
    elseif f == "Horde" then
        return "H"
    end
    return nil
end

function AT.chainName(chain)
    chain = tostring(chain or "")
    return (chain:gsub("%s*%b()%s*$", ""))
end

function AT.leadTo(chain)
    local n = AT.chainName(chain)
    return (n:gsub("%s*Key$", ""))
end

function AT.stepNum(step)
    if type(step) == "number" then
        return step
    end
    return tonumber(tostring(step or ""):match("^(%d+)"))
end

function AT.entry(qid, fac)
    local t = QM_ATTUNEMENTS
    qid = num(qid)
    if type(t) ~= "table" or not qid then
        return nil
    end
    local e = t[qid]
    if type(e) ~= "table" or e.verified ~= true then
        return nil
    end
    fac = fac or AT.faction()
    if e.faction ~= "B" and fac and e.faction ~= fac then
        return nil
    end
    return e
end

function AT.isStep(qid)
    local e = AT.entry(qid)
    if not e then
        return false
    end
    local s = AT.stepNum(e.step)
    return s ~= nil and s >= 1
end

AT.totals = nil
function AT.total(chain)
    if not AT.totals then
        AT.totals = {}
        for _, e in pairs(QM_ATTUNEMENTS or {}) do
            if type(e) == "table" and e.verified == true then
                local s = AT.stepNum(e.step)
                if s and (not AT.totals[e.chain] or s > AT.totals[e.chain]) then
                    AT.totals[e.chain] = s
                end
            end
        end
    end
    return AT.totals[chain]
end

function AT.collect(rows, fac)
    fac = fac or AT.faction()
    local out, steps, seen = {}, 0, {}
    for _, row in ipairs(rows or {}) do
        local qid = type(row) == "table" and num(row.questID)
        local e = qid and not seen[qid] and AT.entry(qid, fac)
        if e then
            seen[qid] = true
            local s = AT.stepNum(e.step)
            local opt = (e.step == 0)
            out[#out + 1] = { row = row, e = e, qid = qid, step = s, optional = opt }
            if not opt then
                steps = steps + 1
            end
        end
    end
    if #out == 0 then
        return nil
    end
    table.sort(out, function(a, b)
        if a.optional ~= b.optional then
            return b.optional
        end
        local ca, cb = AT.chainName(a.e.chain), AT.chainName(b.e.chain)
        if ca ~= cb then
            return ca < cb
        end
        local sa, sb = a.step or 0, b.step or 0
        if sa ~= sb then
            return sa < sb
        end
        return a.qid < b.qid
    end)
    local lead
    for _, x in ipairs(out) do
        if not x.optional and x.step and (not lead or x.step < lead.step) then
            lead = x
        end
    end
    lead = lead or out[1]
    return { rows = out, steps = steps, next = AT.leadTo(lead.e.chain) }
end

function AT.subLine(x, muteHex)
    local name = AT.chainName(x.e.chain)
    if x.optional then
        return name .. AT.DOT .. "|cff" .. (muteHex or "66707b") .. "optional|r"
    end
    local y = AT.total(x.e.chain)
    local s
    if type(x.e.step) == "string" and x.e.step == "side" then
        s = "side quest"
    elseif x.step and y then
        s = "step " .. x.step .. " of " .. y
    elseif x.step then
        s = "step " .. x.step
    else
        s = tostring(x.e.step or "")
    end
    return name .. AT.DOT .. s
end

function AT.headCount(g)
    local n = g.steps or 0
    return n .. (n == 1 and " step" or " steps")
end

function AT.closed()
    local db = QUESTMEISTER_DB
    return type(db) == "table" and type(db.settings) == "table" and db.settings.attunementsClosed == true
end

function AT.setClosed(v)
    if type(QUESTMEISTER_DB) ~= "table" then
        QUESTMEISTER_DB = {}
    end
    if type(QUESTMEISTER_DB.settings) ~= "table" then
        QUESTMEISTER_DB.settings = {}
    end
    QUESTMEISTER_DB.settings.attunementsClosed = v and true or false
end
