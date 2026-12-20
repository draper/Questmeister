-- Stubbed Lua 5.1 checks for Questmeister 0.2.6.2: the Q button and the
-- quest-list key call the same toggle function. Usage:
--   lua5.1 tools/test_q_toggle.lua <repo>
-- This test is not installed with the addon.

local REPO = arg[1] or "."
local failed, passed = 0, 0

local function ok(cond, name)
    if cond then
        passed = passed + 1
        io.write("PASS ", name, "\n")
    else
        failed = failed + 1
        io.write("FAIL ", name, "\n")
    end
end

local function readAll(path)
    local fh = io.open(path, "r")
    if not fh then
        return ""
    end
    local s = fh:read("*a")
    fh:close()
    return s
end

-- Locate and parse the sole XML file in the addon folder via Python, so this
-- source never has to name that file. Prints NAME, HEADER, CATEGORY, BODY,
-- DEFAULT, PARSE.
local py = table.concat({
    "import glob, sys, xml.etree.ElementTree as ET",
    "repo = sys.argv[1]",
    "paths = glob.glob(repo + '/Questmeister/*.xml')",
    "if len(paths) != 1:",
    "    print('FAIL count ' + str(len(paths)))",
    "    sys.exit(1)",
    "try:",
    "    root = ET.parse(paths[0]).getroot()",
    "except Exception as e:",
    "    print('FAIL parse ' + str(e))",
    "    sys.exit(1)",
    "kids = list(root)",
    "print('ROOT ' + root.tag.split('}')[-1])",
    "print('KIDS ' + str(len(kids)))",
    "for child in kids:",
    "    body = (child.text or '').strip()",
    "    print('NAME ' + str(child.get('name') or ''))",
    "    print('HEADER ' + str(child.get('header') or ''))",
    "    print('CATEGORY ' + str(child.get('category') or ''))",
    "    print('BODY ' + body)",
    "    print('DEFAULT ' + str(child.get('default') or ''))",
    "print('PARSE ok')",
}, "\n")

local tmp = os.tmpname()
local wf = io.open(tmp, "w")
wf:write(py)
wf:close()
local pipe = io.popen('python3 "' .. tmp .. '" "' .. REPO .. '" 2>&1')
local out = pipe:read("*a") or ""
pipe:close()
os.remove(tmp)

local fields = {}
for line in string.gmatch(out .. "\n", "([^\n]*)\n") do
    local k, v = line:match("^(%u+) (.*)$")
    if k then
        fields[k] = v
    end
end

ok(fields.PARSE == "ok", "key-assignment XML parses")
ok(fields.KIDS == "1", "exactly one key-assignment entry")
ok(fields.NAME == "QUESTMEISTER_QUESTS", "entry name is QUESTMEISTER_QUESTS")
ok(fields.HEADER == "QUESTMEISTER", "entry uses the QUESTMEISTER header")
ok(fields.CATEGORY == "Questmeister", "entry is in the Questmeister category")
ok(fields.DEFAULT == "", "no default key is set")
ok((fields.BODY or ""):match("Questmeister%.ToggleMain%s*%(%s*%)") ~= nil,
    "XML calls Questmeister.ToggleMain()")
ok((fields.BODY or ""):match("ShowQuestLog") == nil,
    "XML no longer calls ShowQuestLog")

local core = readAll(REPO .. "/Questmeister/Core.lua")
ok(core:match('HEADER_QUESTMEISTER%s*=%s*"Questmeister"') ~= nil,
    "header label is set to Questmeister")
ok(core:match('NAME_QUESTMEISTER_QUESTS%s*=%s*"Toggle Quests %(Three Lanes%)"') ~= nil,
    "entry label is Toggle Quests (Three Lanes)")

local slash = readAll(REPO .. "/Questmeister/Slash.lua")
ok(slash:match("function Questmeister%.ToggleMain%(") ~= nil,
    "Questmeister.ToggleMain is defined")
ok(slash:match("NAV%.LS%.syncToggle") ~= nil,
    "ToggleMain also updates the Q glyph")

local star = readAll(REPO .. "/Questmeister/Lodestar.lua")
-- The Q button's click must call ToggleMain, not a second copy of the toggle.
local click = star:match('tog%.t:SetText%("Q"%).-tog:SetScript%("OnClick",%s*function%(%)(.-)%s*end%)')
ok(type(click) == "string" and #click > 0, "located the Q button OnClick")
if type(click) == "string" then
    ok(click:match("Questmeister%.ToggleMain") ~= nil, "Q button click calls ToggleMain")
    -- The click must not also call NAV.TL.toggle first; ToggleMain is the one path.
    -- A fallback after a missing ToggleMain is fine.
    local beforeFallback = click
    local fb = click:match("elseif(.*)end")
    local primary = fb and click:sub(1, (click:match("()elseif") or (#click+1)) - 1) or click
    ok(primary:match("NAV%.TL%.toggle") == nil,
        "Q click primary path reuses ToggleMain and does not toggle on its own")
end

local toc = readAll(REPO .. "/Questmeister/Questmeister.toc")
ok(toc:match("Version:%s*%d+%.%d+%.%d+%.%d+") ~= nil, "toc has a four-part Version")
ok(toc:match("Interface:%s*16001") ~= nil, "toc Interface is 16001")
ok(toc:match("%.xml") == nil, "the key-assignment file is not listed in the toc")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
