-- Data/Sources/Own.lua: Tier 1 quest adapter over our generated tables (QM.Data.Gen).
-- Pure Lua 5.1, no game calls. Sole quest facts source for Questmeister.
local _, QM = ...
QM.Data = QM.Data or {}

local Own = { cache = {}, diffs = {}, zoneRanges = {} }
QM.Data.Own = Own

local function gen()
    return QM.Data and QM.Data.Gen
end

function Own.HasData()
    local g = gen()
    return type(g) == "table" and type(g.ByQuest) == "table" and type(g.Zones) == "table"
end

function Own.Reset()
    Own.cache = {}
    Own.diffs = {}
    Own.zoneRanges = {}
end

-- Splits a pipe-delimited row without touching string matching edge cases on empty fields.
local function splitRow(s)
    local out, start, len = {}, 1, #s
    local i = 1
    while i <= len do
        if s:sub(i, i) == "|" then
            out[#out + 1] = s:sub(start, i - 1)
            start = i + 1
        end
        i = i + 1
    end
    out[#out + 1] = s:sub(start)
    return out
end

local function str(v)
    if v == nil or v == "" then return nil end
    return v
end

local function strList(v)
    if v == nil or v == "" then return nil end
    local out = {}
    for item in v:gmatch("[^,]+") do out[#out + 1] = item end
    return #out > 0 and out or nil
end

local function idList(v)
    if v == nil or v == "" then return nil end
    local out = {}
    for item in v:gmatch("[^,]+") do
        local n = tonumber(item)
        if n then out[#out + 1] = n end
    end
    return #out > 0 and out or nil
end

local function num(v)
    if v == nil or v == "" then return nil end
    return tonumber(v)
end

local function frac(pct)
    local n = tonumber(pct)
    if not n then return nil end
    n = n / 100
    if n < 0 then n = 0 elseif n > 1 then n = 1 end
    return n
end

local function decodeSpot(raw, npcId, fallbackMap)
    local m, x, y
    if type(raw) == "string" and raw ~= "" then
        local ms, xs, ys = raw:match("^(%d+):([%d%.]+):([%d%.]+)$")
        m, x, y = tonumber(ms), frac(xs), frac(ys)
    end
    local actor = npcId and ("npc:" .. tostring(npcId)) or nil
    if not m and not actor then return nil end
    return {
        actor = actor,
        uiMapId = m or fallbackMap,
        x = (m and x) or nil,
        y = (m and y) or nil,
    }
end

local function hasWord(s, words)
    for i = 1, #words do
        if s:find("[^%a]" .. words[i] .. "[^%a]") then return true end
    end
    return false
end

local function hasPhrase(s, phrases)
    for i = 1, #phrases do
        if s:find(phrases[i], 1, true) then return true end
    end
    return false
end

local KILL_WORDS = {
    "kill", "slay", "defeat", "eliminate", "exterminate", "cull", "assassinate",
    "vanquish", "behead", "purge", "hunt", "slaughter", "dispatch",
    "cleanse", "banish", "decimate", "decimation", "impale", "rid",
}
local KILL_PHRASES = {
    "wipe out", "put an end to", "take down", "free the spirits", "put down",
    "cut down", "bring down", "drive off", "drive out", "drive back",
    "thin the", "thin out", "clear out", "fend off",
}
local DESTROY_OBJ_WORDS = {
    "crate", "crates", "barrel", "barrels", "totem", "totems", "crystal", "crystals",
    "altar", "altars", "idol", "idols", "banner", "banners", "egg", "eggs", "supply",
    "supplies", "catapult", "catapults", "wagon", "wagons", "cannon", "cannons",
    "machine", "machines", "brazier", "braziers", "pylon", "pylons",
}
local USE_WORDS = {
    "throw", "use", "plant", "place", "light", "burn", "blow", "ring", "drink",
    "cast", "activate", "summon", "capture", "pour", "sprinkle", "signal", "apply", "imbue", "douse",
}
-- Kill phrases match only as whole words, so "thin the" does not match inside "within the".
local function hasKillPhrase(s)
    for i = 1, #KILL_PHRASES do
        local p = KILL_PHRASES[i]
        local start = 1
        while true do
            local a, b = s:find(p, start, true)
            if not a then break end
            local before = a == 1 or not s:sub(a - 1, a - 1):match("%a")
            local after = b == #s or not s:sub(b + 1, b + 1):match("%a")
            if before and after then return true end
            start = a + 1
        end
    end
    return false
end

local COLLECT_WORDS = {
    "collect", "gather", "obtain", "bring", "find", "retrieve", "recover", "loot",
    "harvest", "plunder", "fetch", "acquire", "steal", "salvage",
}
local SOFT_NEED_WORDS = { "wants", "want", "needs", "need", "requires", "require", "get" }
local MOB_DROP_WORDS = {
    "hide", "hides", "skin", "skins", "pelt", "pelts", "fur", "furs", "ear", "ears",
    "head", "heads", "skull", "skulls", "fang", "fangs", "claw", "claws", "eye", "eyes",
    "meat", "snout", "snouts", "mane", "manes", "tusk", "tusks", "tail", "tails",
    "wing", "wings", "feather", "feathers", "scale", "scales", "heart", "hearts",
    "liver", "livers", "blood", "ichor", "ichors", "venom", "gland", "glands", "tooth", "teeth",
    "horn", "horns", "hoof", "hooves", "pouch", "pouches", "collar", "collars",
    "bandana", "bandanas", "medallion", "medallions", "insignia", "insignias",
    "knife", "knives", "blade", "blades", "bounty", "trophy", "trophies",
    "emblem", "emblems", "badge", "badges", "signet", "signets", "crest", "crests",
    "brooch", "plume", "plumes", "shell", "shells", "carapace", "carapaces", "chitin",
    "paw", "paws", "beak", "beaks", "talon", "talons", "rib", "ribs", "bone", "bones",
    "marrow", "organ", "organs", "brain", "brains", "tongue", "tongues", "whisker", "whiskers",
    "quill", "quills", "bristle", "bristles", "flesh", "haunch", "haunches", "flank", "flanks",
    "shank", "shanks", "loin", "loins", "gizzard", "gizzards", "sac", "sacs",
    "essence", "essences", "pendant", "pendants", "candle", "candles", "orb", "orbs",
    "charm", "charms", "talisman", "talismans", "amulet", "amulets", "necklace", "necklaces",
    "core", "cores", "shard", "shards", "slain", "killed", "corpse",
    "overseer", "overseers", "enforcer", "enforcers", "matriarch", "matriarchs",
    "patriarch", "patriarchs", "bandit", "bandits", "gnoll", "gnolls", "murloc", "murlocs",
    "kobold", "kobolds", "wolf", "wolves", "bear", "bears", "boar", "boars",
    "spider", "spiders", "raptor", "raptors", "centaur", "centaurs", "troll", "trolls",
    "ogre", "ogres", "orc", "orcs", "worg", "worgs", "crocolisk", "crocolisks",
    "wendigo", "wendigos", "quilboar", "quilboars", "harpy", "harpies", "naga",
    "satyr", "satyrs", "whelp", "whelps", "drake", "drakes", "basilisk", "basilisks",
    "hyena", "hyenas", "lion", "lions", "tiger", "tigers", "panther", "panthers",
    "gorilla", "gorillas", "yeti", "yetis", "giant", "giants", "elemental", "elementals",
    "golem", "golems", "skeleton", "skeletons", "ghoul", "ghouls", "zombie", "zombies",
    "defias", "syndicate", "scarlet", "witherbark", "dragonmaw", "pirate", "pirates",
    "battleboar", "battleboars", "vulture", "goretusk",
}
local OBJECT_WORDS = {
    "trap", "traps", "crate", "crates", "chest", "chests", "barrel", "barrels",
    "basket", "baskets", "sack", "sacks", "herb", "herbs", "flower", "flowers",
    "mushroom", "mushrooms", "fungus", "kelp", "moss", "berry", "berries",
    "pumpkin", "pumpkins", "ore", "vein", "crystal", "crystals", "water",
    "wood", "lumber", "plank", "planks", "stone", "rock", "statue", "tablet",
    "tome", "book", "scroll", "ledger", "manifest", "letter", "note", "journal",
    "diary", "shipment", "supplies", "supply", "cargo", "goods", "tools", "parts",
    "gears", "wreckage", "debris", "relic", "artifact", "vase", "urn", "casket", "coffer",
    "okra", "root", "roots",
}
local EXPLORE_WORDS = { "explore", "discover", "scout", "investigate", "survey", "chart", "locate", "search" }
local EVENT_WORDS = { "escort", "protect", "defend", "survive", "guard", "accompany" }
local TALK_WORDS = { "speak", "talk", "deliver", "report", "meet", "inform", "ask", "visit", "consult", "greet" }

-- Extracts the item phrase from a collect sentence so giver/NPC names (e.g. "Zardeth the Black Claw")
-- and turn-in NPC names don't falsely trigger MOB_DROP_WORDS.
local function extractItemText(raw)
    if type(raw) ~= "string" or raw == "" then return "" end
    local lo = string.lower(raw)
    local bestPos
    local verbs = {
        "wants you to bring back ", "wants you to bring him ", "wants you to bring her ",
        "wants you to bring me ", "wants you to bring ", "wants you to collect ",
        "wants you to gather ", "wants you to obtain ", "wants you to find ",
        "wants you to retrieve ", "wants you to recover ", "wants you to loot ",
        "wants you to harvest ", "wants you to fetch ", "wants you to steal ",
        "bring back ", "bring him ", "bring her ", "bring me ", "bring ",
        "collect ", "gather ", "obtain ", "retrieve ", "recover ", "loot ",
        "harvest ", "plunder ", "fetch ", "acquire ", "steal ", "salvage ",
        "find ", "would like ", "requires ", "require ", "get ", "wants ", "needs ", "want ", "need ",
    }
    for _, v in ipairs(verbs) do
        local _, e = lo:find(v, 1, true)
        if e and (not bestPos or e > bestPos) then bestPos = e end
    end
    local sub = bestPos and raw:sub(bestPos + 1) or raw
    -- Trim trailing turn-in clauses ("to <NPC>", "for <NPC>", "and return ...", "then return ...")
    sub = sub:gsub("%s+and%s+[Rr]eturn.*$", "")
    sub = sub:gsub("%s+then%s+[Rr]eturn.*$", "")
    sub = sub:gsub("%s+back%s+to%s+.*$", "")
    sub = sub:gsub("%s+to%s+%u.*$", "")
    sub = sub:gsub("%s+for%s+%u.*$", "")
    return sub
end

local function classifyItemPhrase(phrase)
    local s = " " .. string.lower(phrase or "") .. " "
    if hasPhrase(s, { "from traps", "from crates", "from chests", "from boxes", "from barrels" }) then
        return "object", false
    end
    if hasWord(s, MOB_DROP_WORDS) or hasPhrase(s, { "venture co" }) then
        return "item", true
    end
    if hasWord(s, OBJECT_WORDS) then
        return "object", false
    end
    return "item", false
end

local function splitItemList(itemText)
    if type(itemText) ~= "string" or itemText == "" then return {} end
    -- Replace ", and " and " and " with a sentinel comma for splitting item lists.
    local norm = itemText:gsub("%.$", "")
    norm = norm:gsub(",%s+and%s+", ",")
    norm = norm:gsub("%s+and%s+", ",")
    local parts = {}
    for seg in norm:gmatch("[^,]+") do
        local trimmed = seg:match("^%s*(.-)%s*$")
        if trimmed ~= "" then parts[#parts + 1] = trimmed end
    end
    return parts
end

-- Classifies a quest's objective text into a canonical objective type and whether it drops from mobs.
function Own.ClassifyObjective(objText, name, tag)
    local raw = (type(objText) == "string" and objText ~= "") and objText
                or (type(name) == "string" and name ~= "" and name) or nil
    if not raw then return "other", false end
    local s = " " .. string.lower(raw) .. " "
    if hasWord(s, KILL_WORDS) or hasKillPhrase(s) then
        return "monster", true
    end
    if hasWord(s, { "destroy" }) then
        if hasWord(s, DESTROY_OBJ_WORDS) then return "object", false end
        return "monster", true
    end
    if hasWord(s, USE_WORDS) then
        return "spell", false
    end
    if hasWord(s, COLLECT_WORDS) then
        return classifyItemPhrase(extractItemText(raw))
    end
    if hasWord(s, EVENT_WORDS) then
        return "event", false
    end
    if hasWord(s, EXPLORE_WORDS) then
        return "explore", false
    end
    if hasWord(s, TALK_WORDS) or hasPhrase(s, { "return to ", "seek out ", "check in " })
       or (hasWord(s, { "take", "give", "show" }) and hasPhrase(s, { " to " })) then
        return "talk", false
    end
    if (hasWord(s, SOFT_NEED_WORDS) or hasPhrase(s, { "would like " }))
       and not hasPhrase(s, { "you to " }) and raw:find("%d+") then
        return classifyItemPhrase(extractItemText(raw))
    end
    return "other", false
end

-- Assigns each objective of a mixed kill-and-collect quest to the clause it belongs to.
-- Returns a list of { type, mobDrop, dropRate } of length count, or nil to keep the existing result.
local CLAUSE_KILL = { "kill", "slay", "defeat", "eliminate", "exterminate", "assassinate", "vanquish", "slaughter", "dispatch" }
local CLAUSE_COLLECT = { "bring", "collect", "gather", "obtain", "retrieve", "recover", "loot", "fetch", "acquire", "steal", "salvage", "plunder" }
local INCIDENTAL_WORDS = { "briefing", "briefings", "orders", "shipment", "shipments", "letter", "letters", "crate", "crates" }

local function wordAt(lo, p, w)
    if lo:sub(p, p + #w - 1) ~= w then return false end
    local b = p > 1 and lo:sub(p - 1, p - 1) or " "
    local a = lo:sub(p + #w, p + #w)
    return not b:match("%a") and not a:match("%a")
end

local function actionClauses(text)
    local lo = " " .. string.lower(text)
    local v = {}
    for p = 1, #lo do
        for _, w in ipairs(CLAUSE_KILL) do
            if wordAt(lo, p, w) then v[#v + 1] = { p = p - 1, kind = "kill" } end
        end
        for _, w in ipairs(CLAUSE_COLLECT) do
            if wordAt(lo, p, w) and not (w == "bring" and lo:sub(p, p + 10) == "bring forth") then
                v[#v + 1] = { p = p - 1, kind = "collect" }
            end
        end
    end
    table.sort(v, function(a, b) return a.p < b.p end)
    local out = {}
    for i, x in ipairs(v) do
        local e = v[i + 1] and (v[i + 1].p - 1) or #text
        out[#out + 1] = { kind = x.kind, text = text:sub(x.p, e) }
    end
    return out
end

local function trimClauseTail(s)
    s = s:gsub("[%.!?]%s.*$", "")
    s = s:gsub("%s+and%s+[Rr]eturn.*$", ""):gsub("%s+then%s+[Rr]eturn.*$", "")
    s = s:gsub("%s+and%s+[Rr]eport.*$", ""):gsub("%s+then%s+[Rr]eport.*$", "")
    s = s:gsub("%s+[Rr]eturn%s+.*$", "")
    s = s:gsub("%s+back%s+to%s+.*$", ""):gsub("%s+to%s+%u.*$", ""):gsub("%s+for%s+%u.*$", "")
    return s
end

local isTrophyPhrase
local function splitUnits(body)
    local norm = body:gsub(",%s+and%s+", ","):gsub("%s+and%s+", ","):gsub(",%s+then%s+", ",")
    local parts = {}
    for seg in norm:gmatch("[^,]+") do
        local t = seg:match("^%s*(.-)%s*$")
        if t ~= "" then parts[#parts + 1] = t end
    end
    -- A comma before a capitalised name is an apposition ("the den mother, Urs'anah"), not a list.
    local merged = {}
    for _, t in ipairs(parts) do
        if #merged > 0 and t:match("^%u") and not t:match("%d") and isTrophyPhrase(merged[#merged]) then
            merged[#merged] = merged[#merged] .. ", " .. t
        else
            merged[#merged + 1] = t
        end
    end
    return merged
end

local function hasIncidentalWord(part)
    local s = " " .. part:lower() .. " "
    for _, w in ipairs(INCIDENTAL_WORDS) do
        if s:find("[^%a]" .. w .. "[^%a]") then return true end
    end
    return false
end

function isTrophyPhrase(part)
    local lo = " " .. part:lower() .. " "
    -- A pronoun is possessive ("her head") unless it is the recipient ("bring her his tusk", "bring him the ...").
    for _, pron in ipairs({ "his", "her", "its", "their" }) do
      for nxt in lo:gmatch("[^%a]" .. pron .. "%s+(%a+)") do
        if nxt ~= "his" and nxt ~= "her" and nxt ~= "their" and nxt ~= "its" and nxt ~= "the" and nxt ~= "a" and nxt ~= "an" then
            return true
        end
      end
    end
    if lo:find("'s[^%a]") or lo:find("s'[^%a]") then return true end
    if lo:find("head of") or lo:find("proof of") then return true end
    return false
end

local function clauseUnits(text)
    local units = {}
    for _, c in ipairs(actionClauses(text)) do
        if c.kind == "kill" then
            local body = trimClauseTail(c.text):gsub("^%s*%S+%s*", "", 1)
            for _, seg in ipairs(splitUnits(body)) do
                units[#units + 1] = { kind = "kill", counted = seg:find("%d") ~= nil, text = seg }
            end
        else
            local body = c.text:gsub("^%s*%S+%s*", "", 1):gsub("^back%s+", "")
            body = trimClauseTail(body)
            for _, seg in ipairs(splitUnits(body)) do
                units[#units + 1] = { kind = "collect", counted = seg:find("%d") ~= nil, trophy = isTrophyPhrase(seg),
                                     incidental = hasIncidentalWord(seg), text = seg }
            end
        end
    end
    return units
end

local function liveCount(units)
    local n = 0
    for _, u in ipairs(units) do if not u.drop then n = n + 1 end end
    return n
end

local function reconcileUnits(units, n)
    if liveCount(units) > n then
        for _, u in ipairs(units) do if u.incidental then u.drop = true end end
    end
    if liveCount(units) > n then
        for i, u in ipairs(units) do
            if liveCount(units) <= n then break end
            if u.kind == "collect" and u.trophy and not u.drop then
                for j = i - 1, 1, -1 do
                    local k = units[j]
                    if k.kind == "kill" and not k.drop and not k.counted then k.drop = true; u.merged = true; break end
                end
                if not u.merged then
                    for j = i + 1, #units do
                        local k = units[j]
                        if k.kind == "kill" and not k.drop and not k.counted then k.drop = true; u.merged = true; break end
                    end
                end
            end
        end
    end
    if liveCount(units) > n then
        for _, u in ipairs(units) do
            if liveCount(units) <= n then break end
            if u.kind == "kill" and not u.counted and not u.drop then u.drop = true end
        end
    end
    -- Several trophies of one named mob logged as one objective (3510 Hetaera's three heads).
    if liveCount(units) > n and n == 1 then
        local allTrophy = true
        for _, u in ipairs(units) do if not u.drop and not (u.kind == "collect" and u.trophy) then allTrophy = false end end
        if allTrophy then
            local first = true
            for _, u in ipairs(units) do
                if not u.drop then if first then first = false else u.drop = true end end
            end
        end
    end
    return units
end

local PLURAL_TROPHY = {
    heads = true, skulls = true, hearts = true, ears = true, scalps = true,
    tusks = true, claws = true, fangs = true, hands = true, eyes = true,
}

local function isPluralTrophy(text)
    local lo = " " .. string.lower(text or "") .. " "
    for part in lo:gmatch("[^%a]their%s+(%a+)") do
        if PLURAL_TROPHY[part] then return true end
    end
    return false
end

local function cleanMobName(s)
    s = " " .. (s or "") .. " "
    local cut = #s + 1
    for _, w in ipairs({ "in", "at", "near", "within", "inside", "beneath", "then", "who", "along", "outside", "before", "after" }) do
        local p = s:find("[^%a]" .. w .. "%s")
        if p and p < cut then cut = p end
    end
    s = s:sub(1, cut - 1)
    s = s:gsub("^%s+", ""):gsub("[%s,%.!;]+$", "")
    s = s:gsub("^[Tt]he%s+", ""):gsub("^[Hh]is%s+", ""):gsub("^[Hh]er%s+", "")
    s = s:gsub("^minion%s+", ""):gsub("^lieutenant%s+", "")
    return s
end

-- Several named mobs, or a plural trophy such as "their heads": each head or mob is a kill at drop 1.
local function assignMultipleTrophies(objText, count, live, out)
    local plural = false
    local trophyIndexes = {}
    for i, u in ipairs(live) do
        if u.kind == "collect" and out[i] and out[i].dropRate then
            trophyIndexes[#trophyIndexes + 1] = i
            if isPluralTrophy(u.text) then plural = true end
        end
    end
    if #trophyIndexes == 0 then return out end

    local names, seen = {}, {}
    local otherKills = false
    for _, u in ipairs(clauseUnits(objText)) do
        if u.kind == "kill" then
            local mob = cleanMobName(u.text)
            local lo = string.lower(mob)
            if u.counted then
                otherKills = true
            elseif mob:match("^%u") then
                if not seen[lo] then
                    seen[lo] = true
                    names[#names + 1] = mob
                end
            elseif lo ~= "him" and lo ~= "her" and lo ~= "them" and lo ~= "it" then
                otherKills = true
            end
        end
    end

    -- Separate item objectives that name their own mob ("Targ's Head, Muckrake's Head, ...").
    local owned = 0
    local loText = string.lower(objText)
    for _, mob in ipairs(names) do
        local lo = string.lower(mob)
        local last = lo:match("([%a']+)$") or lo
        if loText:find(lo .. "'s", 1, true) or loText:find(lo .. "' ", 1, true)
           or loText:find("head of " .. lo, 1, true) then
            owned = owned + 1
        elseif last ~= lo and loText:find(last .. "'s", 1, true) then
            owned = owned + 1
        end
    end

    if not plural then
        if #names < 2 then return out end
        -- A trophy that belongs to one specific mob stays a single trophy.
        if owned == 1 then return out end
        if #trophyIndexes == 1 then
            local u = live[trophyIndexes[1]]
            local t = " " .. string.lower(u.text or "") .. " "
            -- "his corpse" and similar singular references: only expand when every named mob
            -- is otherwise lost, i.e. fewer objectives than named mobs.
            if not (t:find("[^%a]their[^%a]") or t:find("[^%a]them[^%a]")) and count >= #names then
                return out
            end
        elseif owned ~= #names then
            return out
        end
    end

    local N = #names
    if plural and N == 1 then
        -- Chogg'Zac: one named mob, two separate head objectives in the data.
        N = math.max(2, count)
    end
    if N < 2 then return out end

    local otherItems = false
    for i, u in ipairs(live) do
        if u.kind == "collect" and not (out[i] and out[i].dropRate) then otherItems = true end
    end
    if otherKills or otherItems or count > N then
        -- Keep unrelated objectives; give the trophy objective any named mobs not kept as kills.
        local kept = 0
        for _, o in ipairs(out) do if o.type == "monster" then kept = kept + 1 end end
        local i = trophyIndexes[1]
        local share = math.max(1, (#names > 1 and #names or N) - (otherKills and 0 or kept))
        if otherKills then share = math.max(2, #names) end
        if #trophyIndexes == 1 and not otherKills and #names > 1 then
            out[i].trophyKills = math.max(1, #names - kept)
        elseif #trophyIndexes > 1 and not otherKills then
            for j = 1, math.min(#trophyIndexes, #names) do
                out[trophyIndexes[j]].trophyMob = names[j]
                out[trophyIndexes[j]].trophyKills = 1
            end
        elseif otherKills and plural then
            out[i].trophyKills = share
        end
        return out
    end

    local result = {}
    local first = 1
    for i = 1, count do
        local size = math.floor(N / count) + ((i <= N % count) and 1 or 0)
        result[i] = { type = "item", mobDrop = true, dropRate = 1, trophyKills = size }
        if #names > 1 and size == 1 then
            result[i].trophyMob = names[first]
        elseif #names == 1 and count > 1 then
            -- Several trophy items from one named mob (Chogg'Zac's two heads): one kill.
            result[i].trophyShared = names[1]
        end
        first = first + size
    end
    return result
end

local function AssignMixedClauses(objText, count)
    local units = clauseUnits(objText)
    local hasK, hasC = false, false
    for _, u in ipairs(units) do
        if u.kind == "kill" then hasK = true else hasC = true end
    end
    if not (hasK and hasC) then return nil end
    reconcileUnits(units, count)
    local live = {}
    for _, u in ipairs(units) do if not u.drop then live[#live + 1] = u end end
    if #live ~= count then
        -- One objective that is the trophy of a named kill, with extra items mentioned alongside.
        if count == 1 then
            local trophy
            for _, u in ipairs(live) do if u.kind == "collect" and u.trophy then trophy = u end end
            if trophy then live = { trophy } else return nil end
        else
            return nil
        end
    end
    local out = {}
    for i, u in ipairs(live) do
        if u.kind == "kill" then
            out[i] = { type = "monster", mobDrop = true }
        elseif u.incidental then
            local t = classifyItemPhrase(u.text)
            out[i] = { type = t == "object" and "object" or "item", mobDrop = false }
        else
            local t, m = classifyItemPhrase(u.text)
            local trophy = u.trophy and not u.counted
            -- A collected item in a kill-and-collect quest drops from the killed mobs unless it is
            -- an object (gathered) ; incidental deliveries were handled above.
            if t ~= "object" then m = true end
            if trophy then t, m = "item", true end
            -- "bring it back" after a named kill refers to that mob's trophy (88 Princess's collar).
            if not trophy and not u.counted and count == 1 and (" " .. u.text:lower() .. " "):find("[^%a]it[^%a]") then
                trophy, t, m = true, "item", true
            end
            out[i] = { type = t, mobDrop = m, dropRate = trophy and 1 or nil }
        end
    end
    return assignMultipleTrophies(objText, count, live, out)
end

-- Classifies each objective of a quest separately when the quest has multiple objectives
-- (e.g. mixed kill+collect quests like 358/780, or multi-item lists like quest 38).
function Own.ClassifyObjectives(objText, name, tag, count)
    count = tonumber(count) or 1
    if count < 1 then count = 1 end
    local baseType, baseMob = Own.ClassifyObjective(objText, name, tag)
    local out = {}
    for i = 1, count do out[i] = { type = baseType, mobDrop = baseMob } end
    if type(objText) ~= "string" or objText == "" then return out end

    local s = " " .. string.lower(objText) .. " "
    local hasKill = hasWord(s, KILL_WORDS) or hasKillPhrase(s)
    local hasCollect = hasWord(s, COLLECT_WORDS)

    if hasKill and hasCollect then
        -- Only treat a quest as mixed when a real collect verb clause is actually located.
        local lo = string.lower(objText)
        local collectStart
        for _, v in ipairs({
            "bring back ", "bring ", "collect ", "gather ", "obtain ", "retrieve ",
            "recover ", "loot ", "plunder ", "fetch ", "acquire ", "steal ", "salvage ",
        }) do
            local p = lo:find(v, 1, true)
            if p and (p == 1 or lo:sub(p - 1, p - 1):match("[%s%p]"))
               and not (v == "bring " and lo:sub(p, p + 11) == "bring forth ")
               and (not collectStart or p < collectStart) then
                collectStart = p
            end
        end
        local assigned = collectStart and AssignMixedClauses(objText, count) or nil
        if assigned then
            return assigned
        end
        if collectStart then
            local collectClause = objText:sub(collectStart)
            local itemText = extractItemText(collectClause)
            local collectParts = splitItemList(itemText)
            local nCollect = #collectParts
            if nCollect > 0 then
                local killPrefix = objText:sub(1, collectStart - 1)
                -- If killPrefix has no numbers AND nCollect >= count (e.g. quest 780: "kill Battleboars and bring back 8 Snouts and 8 Flanks"),
                -- all objectives are the collected mob drops.
                if not killPrefix:find("%d+") and nCollect >= count then
                    for i = 1, count do
                        out[i] = { type = "item", mobDrop = true }
                    end
                    return out
                end
                -- Otherwise (e.g. quest 358, 202, 279, 289, 408): the first (count - nCollect) are kills,
                -- and the remaining nCollect objectives are mob-drop collect items.
                local nKill = math.max(0, count - nCollect)
                for i = 1, nKill do
                    out[i] = { type = "monster", mobDrop = true }
                end
                for i = nKill + 1, count do
                    out[i] = { type = "item", mobDrop = true }
                end
                return out
            end
        end
    elseif baseType == "item" or baseType == "object" then
        if count > 1 then
            local parts = splitItemList(extractItemText(objText))
            if #parts == count then
                for i = 1, count do
                    local t, m = classifyItemPhrase(parts[i])
                    out[i] = { type = t, mobDrop = m }
                end
                return out
            end
        end
    end
    return out
end

local function normalizeTargetName(s)
    if type(s) ~= "string" then return nil end
    local t = string.lower(s)
    t = t:gsub("%s*:%s*%d+%s*/%s*%d+.*$", "")
    t = t:gsub("%s+slain$", "")
    t = t:gsub("%s+killed$", "")
    t = t:gsub("^%s+", ""):gsub("%s+$", "")
    t = t:gsub("%s+", " ")
    if t == "" then return nil end
    -- Singularize common English plurals so "Wolves" matches "Wolf" and "Gnolls" matches "Gnoll".
    if t:sub(-3) == "ves" and #t > 4 then
        t = t:sub(1, -4) .. "f"
    elseif t:sub(-3) == "ies" and #t > 4 then
        t = t:sub(1, -4) .. "y"
    elseif t:sub(-2) == "es" and (t:sub(-4, -3) == "sh" or t:sub(-4, -3) == "ch" or t:sub(-3, -3) == "x" or t:sub(-3, -3) == "s") then
        t = t:sub(1, -3)
    elseif t:sub(-1) == "s" and t:sub(-2) ~= "ss" and #t > 3 then
        t = t:sub(1, -2)
    end
    return t
end

-- Extracts per-objective normalized target names from counted phrases in objText
-- (e.g. "Kill 12 Starving Dire Wolves and 8 Rabid Dire Wolves" -> {"starving dire wolf", "rabid dire wolf"}).
local function extractTargetNames(objText, count)
    local out = {}
    if type(objText) ~= "string" or objText == "" or (count or 0) <= 0 then return out end
    local idx = 0
    for seg in objText:gmatch("%d+%s+([%a][^%d,;%.]+)") do
        local head = seg
        for _, stop in ipairs({ "%s+and%s*$", "%s+and%s+[a-z]", "%s+in%s+", "%s+at%s+", "%s+near%s+",
                                "%s+east%s+", "%s+west%s+", "%s+north%s+", "%s+south%s+",
                                "%s+for%s+", "%s+to%s+", "%s+from%s+", "%s+on%s+", "%s+around%s+" }) do
            local m = head:match("^(.-)" .. stop)
            if m and m ~= "" then head = m end
        end
        local n = normalizeTargetName(head)
        if n then idx = idx + 1; out[idx] = n end
    end
    return out
end

local function decodeObjectives(questId, raw, objText, level, name, tag)
    local isDungeon = (tag == "dungeon" or tag == "raid") or nil
    local isElite = (tag == "elite") or nil
    local rawItems = {}
    if type(raw) == "string" and raw ~= "" then
        for item in raw:gmatch("[^;]+") do
            local ns, ms, xs, ys = item:match("^(%d+)@(%d+):([%d%.]+):([%d%.]+)$")
            local n, m, x, y = tonumber(ns), tonumber(ms), frac(xs), frac(ys)
            if n and m and x and y then
                rawItems[#rawItems + 1] = { n = n, m = m, x = x, y = y }
            end
        end
    end
    local count = #rawItems > 0 and #rawItems or (type(objText) == "string" and objText ~= "" and 1 or 0)
    local classes = count > 0 and Own.ClassifyObjectives(objText, name, tag, count) or {}
    local tNames = count > 0 and extractTargetNames(objText, count) or {}
    local list = {}
    if #rawItems > 0 then
        for i, ri in ipairs(rawItems) do
            local cl = classes[i] or { type = "other", mobDrop = false }
            local o = {
                questId = questId,
                n = ri.n,
                type = cl.type,
                locations = { { uiMapId = ri.m, x = ri.x, y = ri.y } },
                dungeon = isDungeon,
                elite = isElite,
            }
            if cl.mobDrop and level then
                o.mobLevelMin = level
                o.mobLevelMax = level
                o.mobLevelGuessed = true
                o.targetIds = { "q" .. tostring(questId) .. ":" .. tostring(ri.n) }
                o.targetName = tNames[i]
                if cl.type == "item" then o.mobDrop = true end
                if cl.dropRate then o.dropRate = cl.dropRate end
                if cl.trophyKills then
                    o.trophyKills = cl.trophyKills
                    o.count = cl.trophyKills
                    o.countGuessed = true
                end
                if cl.trophyMob then o.targetName = normalizeTargetName(cl.trophyMob) end
                if cl.trophyShared then
                    o.trophyShared = "q" .. tostring(questId) .. ":trophy:" .. string.lower(cl.trophyShared)
                    o.targetIds = { o.trophyShared }
                end
            end
            list[#list + 1] = o
        end
    end
    if type(objText) == "string" and objText ~= "" then
        if #list > 0 then
            list[1].text = objText
        else
            local cl = classes[1] or { type = "other", mobDrop = false }
            local o = {
                questId = questId,
                n = 1,
                type = cl.type,
                text = objText,
                locations = {},
                dungeon = isDungeon,
                elite = isElite,
            }
            if cl.mobDrop and level then
                o.mobLevelMin = level
                o.mobLevelMax = level
                o.mobLevelGuessed = true
                o.targetIds = { "q" .. tostring(questId) .. ":1" }
                o.targetName = tNames[1]
                if cl.type == "item" then o.mobDrop = true end
                if cl.dropRate then o.dropRate = cl.dropRate end
                if cl.trophyKills then
                    o.trophyKills = cl.trophyKills
                    o.count = cl.trophyKills
                    o.countGuessed = true
                end
                if cl.trophyMob then o.targetName = normalizeTargetName(cl.trophyMob) end
                if cl.trophyShared then
                    o.trophyShared = "q" .. tostring(questId) .. ":trophy:" .. string.lower(cl.trophyShared)
                    o.targetIds = { o.trophyShared }
                end
            end
            list[1] = o
        end
    end
    return list
end

-- O(1) raw row lookup by questId.
function Own.Row(questId)
    local g = gen()
    if type(g) ~= "table" or type(g.ByQuest) ~= "table" or type(g.Zones) ~= "table" then return nil end
    local z = g.ByQuest[questId]
    if not z then return nil end
    local shard = g.Zones[z]
    return shard and shard[questId] or nil
end

-- Decodes one packed row string into the canonical Facts table shape.
function Own.Decode(questId, raw)
    if type(raw) ~= "string" then return nil end
    local f = splitRow(raw)
    local g = gen()
    local shard = g and g.ByQuest and g.ByQuest[questId] or nil
    local level = num(f[1])
    local reqLevel = num(f[2])
    local questZone = num(f[3])
    local giverNpc = num(f[7])
    local turnInNpc = num(f[8])
    local xp = num(f[9])
    local available = (f[10] and f[10] ~= "") and f[10] or nil
    local levelBand = num(f[11])
    local name = (f[12] and f[12] ~= "") and f[12] or nil
    local objText = (f[13] and f[13] ~= "") and f[13] or nil
    local facts = {
        questId = questId,
        name = name,
        level = level,
        requiredLevel = reqLevel,
        questZone = questZone,
        xp = xp,
        giver = decodeSpot(f[4], giverNpc, (shard and shard > 0) and shard or nil),
        turnIn = decodeSpot(f[5], turnInNpc, questZone),
        objectives = decodeObjectives(questId, f[6], objText, level, name, str(f[20])),
        objectiveLines = objText,
        available = available,
        levelBand = levelBand,
        faction = str(f[14]),
        races = strList(f[15]),
        classes = strList(f[16]),
        prereqsAll = idList(f[17]),
        prereqsAny = idList(f[18]),
        exclusive = idList(f[19]),
        tag = str(f[20]),
        source = "own",
    }
    -- A one-sided race list wins over the capital the giver stands in.
    -- A row that still has no faction is open to both sides.
    local capital = {
        [1453] = "A", [1455] = "A", [1457] = "A",
        [1454] = "H", [1456] = "H", [1458] = "H",
    }
    local Races = QM.Data and QM.Data.Races
    if not facts.faction and facts.races and Races and Races.inferFaction then
        facts.faction = Races.inferFaction(facts.races)
    end
    if not facts.faction and facts.giver and capital[facts.giver.uiMapId] then
        facts.faction = capital[facts.giver.uiMapId]
    end
    if not facts.faction then
        facts.faction = "AH"
    end
    if (facts.faction == "A" or facts.faction == "H") and not facts.races and Races and Races.CLASSIC_BY_SIDE and Races.CLASSIC_BY_SIDE[facts.faction] then
        local classic = {}
        for i, race in ipairs(Races.CLASSIC_BY_SIDE[facts.faction]) do classic[i] = race end
        facts.races = classic
    end
    if facts.races and Races and Races.markFactionWide then
        Races.markFactionWide(facts.races)
    end
    -- Item-started / mob-drop quests: no stationary giver. sourceItemId 0 means the ID is unknown.
    local starts = QM.Data and QM.Data.ItemStarts
    local startItem = starts and starts[questId]
    if startItem ~= nil then
        facts.itemStarted = true
        if startItem > 0 then facts.sourceItemId = startItem end
    end
    return facts
end

-- Library books that end in both Stormwind and Undercity. The compiled row
-- keeps one side; the other side is filled in when the player's faction is known.
-- Spots are map, x percent, y percent, npc id.
local function lib(map, x, y, npc)
    return { map = map, x = x, y = y, npc = npc }
end
local OWEN = lib(1458, 73.6, 33.2, 211022)
local GARION = lib(1453, 49, 86.5, 211033)
local JENNEA = lib(1453, 49.5, 85.8, 5497)
local ORAN = lib(1458, 73.6, 32.9, 7825)
local SIDE_SPOTS = {}
for _, q in ipairs({
    78124, 78127, 78142, 78143, 78145, 78146, 78147, 78148, 78149, 78150,
    79092, 79093, 79094, 79095, 79097, 79535, 79536, 79947, 79948, 79949,
    79950, 79951, 79952, 81947, 81949, 81952, 81953, 81954, 81955, 81956,
    82084, 82208, 97286,
}) do
    SIDE_SPOTS[q] = { A = { giver = GARION, turn = GARION }, H = { giver = OWEN, turn = OWEN } }
end
for _, q in ipairs({ 84394, 84395, 84396, 84397, 84398, 84399, 84400, 84401, 84402 }) do
    SIDE_SPOTS[q] = { A = { giver = JENNEA, turn = JENNEA }, H = { giver = ORAN, turn = ORAN } }
end

local function playerSide()
    local side = Own.playerSide
    if side == "A" or side == "H" then
        return side
    end
    return nil
end

local function spotOf(raw)
    if not raw then
        return nil
    end
    return {
        actor = "npc:" .. tostring(raw.npc),
        uiMapId = raw.map,
        x = raw.x / 100,
        y = raw.y / 100,
    }
end

local function forPlayer(facts)
    local side = playerSide()
    local pair = side and SIDE_SPOTS[facts.questId] and SIDE_SPOTS[facts.questId][side]
    if SIDE_SPOTS[facts.questId] and not pair then
        -- The compiled row keeps the Undercity librarian. Until the player's
        -- faction is known, do not hand that spot to an Alliance character.
        local copy = {}
        for k, v in pairs(facts) do
            copy[k] = v
        end
        copy.giver = nil
        copy.turnIn = nil
        copy.questZone = nil
        return copy
    end
    if not pair then
        return facts
    end
    local copy = {}
    for k, v in pairs(facts) do
        copy[k] = v
    end
    copy.giver = spotOf(pair.giver)
    copy.turnIn = spotOf(pair.turn)
    -- Grouping reads questZone. The compiled book row keeps Undercity.
    copy.questZone = pair.giver.map
    return copy
end

-- Cached O(1) Facts lookup for one questId.
function Own.Facts(questId)
    if type(questId) ~= "number" then return nil end
    local side = playerSide() or ""
    local key = tostring(questId) .. ":" .. side
    local cached = Own.cache[key]
    if cached ~= nil then return cached or nil end
    local raw = Own.Row(questId)
    if not raw then
        Own.cache[key] = false
        return nil
    end
    local facts = Own.Decode(questId, raw)
    facts = facts and forPlayer(facts) or nil
    Own.cache[key] = facts or false
    return facts
end

-- Merges a spot from our own table on top of a fallback spot (own values win).
local function mergeSpot(ownS, fbS)
    if not ownS then return fbS end
    if not fbS then return ownS end
    return {
        actor = ownS.actor or fbS.actor,
        name = ownS.name or fbS.name,
        areaId = ownS.areaId or fbS.areaId,
        uiMapId = ownS.uiMapId or fbS.uiMapId,
        x = ownS.x or fbS.x,
        y = ownS.y or fbS.y,
        world = ownS.world or fbS.world,
    }
end

-- Merges own objectives over the fallback list one objective at a time, matched by n
-- (else by position). Fallback type, count, targets and drop data are kept where our own
-- objective has none; fallback objectives without an own match are kept as they are.
local function mergeObjectives(ownList, fbList)
    if type(fbList) ~= "table" or #fbList == 0 then return ownList end
    local out, used = {}, {}
    for i, fb in ipairs(fbList) do
        local pick, pickAt = nil, nil
        for j, o in ipairs(ownList) do
            if not used[j] and type(o) == "table" and type(fb) == "table" and o.n and fb.n and o.n == fb.n then
                pick, pickAt = o, j
                break
            end
        end
        if not pick and type(ownList[i]) == "table" and not used[i] and not (ownList[i].n and type(fb) == "table" and fb.n) then
            pick, pickAt = ownList[i], i
        end
        if pick then
            used[pickAt] = true
            local m = {}
            if type(fb) == "table" then for k, v in pairs(fb) do m[k] = v end end
            for k, v in pairs(pick) do
                if v ~= nil and not (k == "type" and v == "other" and m.type ~= nil) then m[k] = v end
            end
            out[i] = m
        else
            out[i] = fb
        end
    end
    for j, o in ipairs(ownList) do
        if not used[j] then out[#out + 1] = o end
    end
    return out
end

-- Utility merge: our own fields take priority over a secondary Facts table.
function Own.Merge(ownF, fbF)
    if not ownF then return fbF end
    if not fbF then return ownF end
    local merged = {}
    for k, v in pairs(fbF) do merged[k] = v end
    local diff = {}
    for _, key in ipairs({ "name", "level", "requiredLevel", "xp", "questZone", "available", "levelBand", "objectiveLines" }) do
        if ownF[key] ~= nil then
            if fbF[key] ~= nil and fbF[key] ~= ownF[key] then
                diff[key] = { own = ownF[key], fallback = fbF[key] }
            end
            merged[key] = ownF[key]
        end
    end
    merged.giver = mergeSpot(ownF.giver, fbF.giver)
    merged.turnIn = mergeSpot(ownF.turnIn, fbF.turnIn)
    if ownF.objectives and #ownF.objectives > 0 then
        merged.objectives = mergeObjectives(ownF.objectives, fbF.objectives)
    end
    merged.source = "own+fallback"
    if next(diff) ~= nil then Own.diffs[ownF.questId] = diff end
    return merged
end

-- O(1) lookup helpers over pre-built maps.
function Own.AllQuestIds()
    local g = gen()
    if type(g) ~= "table" or type(g.ByQuest) ~= "table" then return {} end
    local out = {}
    for q in pairs(g.ByQuest) do out[#out + 1] = q end
    table.sort(out)
    return out
end

function Own.QuestsInZone(uiMapId)
    local g = gen()
    if type(g) ~= "table" or type(uiMapId) ~= "number" then return {} end
    local seen, out = {}, {}
    local function add(list)
        if type(list) ~= "table" then return end
        for _, id in ipairs(list) do
            if not seen[id] then
                seen[id] = true
                out[#out + 1] = id
            end
        end
    end
    add(g.ByGiverZone and g.ByGiverZone[uiMapId])
    add(g.ByQuestZone and g.ByQuestZone[uiMapId])
    add(g.ByTurnInZone and g.ByTurnInZone[uiMapId])
    table.sort(out)
    return out
end

function Own.QuestsByGiverNpc(npcId)
    local g = gen()
    local list = g and g.ByGiverNpc and g.ByGiverNpc[npcId]
    return type(list) == "table" and list or {}
end

function Own.QuestsByLevelBand(level)
    local g = gen()
    local list = g and g.ByLevelBand and g.ByLevelBand[level]
    return type(list) == "table" and list or {}
end

-- Quest level span { min, max, n } for one uiMapId, computed once per zone.
function Own.ZoneRange(uiMapId)
    if type(uiMapId) ~= "number" then return nil end
    local cached = Own.zoneRanges[uiMapId]
    if cached ~= nil then return cached or nil end
    local ids = Own.QuestsInZone(uiMapId)
    local lo, hi, n = nil, nil, 0
    for _, q in ipairs(ids) do
        local f = Own.Facts(q)
        local lvl = f and f.level
        if lvl and lvl > 0 and lvl < 70 then
            lo = lo and math.min(lo, lvl) or lvl
            hi = hi and math.max(hi, lvl) or lvl
            n = n + 1
        end
    end
    local r = n > 0 and { min = lo, max = hi, n = n } or false
    Own.zoneRanges[uiMapId] = r
    return r or nil
end

-- Dominant objective type and count for play-log telemetry.
function Own.MainType(objectives)
    if type(objectives) ~= "table" or #objectives == 0 then return nil, 0 end
    local counts, best, bestN = {}, nil, 0
    for _, o in ipairs(objectives) do
        local t = type(o) == "table" and o.type or "other"
        counts[t] = (counts[t] or 0) + 1
        if counts[t] > bestN then best, bestN = t, counts[t] end
    end
    return best, #objectives
end

-- Routing stop helpers over our own compiled tables (nil when no verified spot exists).
function Own.GiverStop(questId, title)
    local f = Own.Facts(questId)
    local s = f and f.giver
    if not (s and s.uiMapId and s.x and s.y) then return nil end
    return {
        map = s.uiMapId, x = s.x, y = s.y,
        title = title or (f.name and (f.name .. " (giver)")) or ("Quest " .. tostring(questId) .. " (giver)"),
        source = "Questmeister data",
    }
end

function Own.TurnInStop(questId, title)
    local f = Own.Facts(questId)
    local s = f and f.turnIn
    if not (s and s.uiMapId and s.x and s.y) then return nil end
    return {
        map = s.uiMapId, x = s.x, y = s.y,
        title = title or (f.name and (f.name .. " (turn-in)")) or ("Quest " .. tostring(questId) .. " (turn-in)"),
        source = "Questmeister data",
    }
end

function Own.ObjectivePoints(questId, objNum)
    local f = Own.Facts(questId)
    if not (f and type(f.objectives) == "table") then return nil, nil end
    local pts = {}
    for _, o in ipairs(f.objectives) do
        if (not objNum or o.n == objNum) and type(o.locations) == "table" then
            for _, loc in ipairs(o.locations) do
                if loc.uiMapId and loc.x and loc.y then
                    pts[#pts + 1] = { map = loc.uiMapId, x = loc.x, y = loc.y }
                end
            end
        end
    end
    if #pts == 0 and objNum then
        for _, o in ipairs(f.objectives) do
            if type(o.locations) == "table" then
                for _, loc in ipairs(o.locations) do
                    if loc.uiMapId and loc.x and loc.y then
                        pts[#pts + 1] = { map = loc.uiMapId, x = loc.x, y = loc.y }
                    end
                end
            end
        end
    end
    if #pts == 0 then return nil, nil end
    return pts, "Questmeister data"
end
