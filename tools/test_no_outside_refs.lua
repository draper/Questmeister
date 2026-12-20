-- Fails if any file shipped in the Questmeister folder, or Questmeister.toc, refers to an
-- outside quest addon or database adapter.
-- Usage: lua5.1 tools/test_no_outside_refs.lua <repo>

local REPO = arg[1] or "."
local ROOT = REPO .. "/Questmeister"
local passed, failed = 0, 0
local function ok(c, m)
    if c then passed = passed + 1 else failed = failed + 1 io.write("FAIL ", m, "\n") end
end

local banned = { "Quest" .. "ieFeedAdapter", "Quest" .. "ie", "ForeverDB" .. "_Comp" .. "anion", "ForeverDB", "Quest" .. "ieLoader", "LibQuest" .. "ie" }

local files = {}
local cmd
if os.execute("command -v rg >/dev/null 2>&1") == 0 then
    cmd = "rg --files " .. ROOT .. " -g '*.lua' -g '*.toc' -g '*.xml' -g '*.md' | sort"
else
    cmd = "git -C " .. REPO .. " ls-files -- Questmeister | grep -E '\.(lua|toc|xml|md)$' | sort"
end
local p = io.popen(cmd)
for line in p:read("*a"):gmatch("[^\n]+") do
    if line:sub(1, #REPO + 1) ~= (REPO .. "/") then
        line = REPO .. "/" .. line
    end
    files[#files + 1] = line
end
p:close()
ok(#files > 10, "found shipped files (" .. #files .. ")")

local tocSeen = false
for _, path in ipairs(files) do
    if path:match("Questmeister%.toc$") then tocSeen = true end
    local f = io.open(path, "rb")
    local src = f:read("*a")
    f:close()
    local lower = src:lower()
    for _, word in ipairs(banned) do
        local at = lower:find(word:lower(), 1, true)
        if at then
            local lineNo = 1
            for _ in src:sub(1, at):gmatch("\n") do lineNo = lineNo + 1 end
            ok(false, path:sub(#REPO + 2) .. ":" .. lineNo .. " contains " .. word)
        end
    end
end
ok(tocSeen, "Questmeister.toc was checked")

local toc = io.open(ROOT .. "/Questmeister.toc", "rb"):read("*a")
ok(toc:find("Data/AreaMaps.lua", 1, true) ~= nil, "toc loads Data/AreaMaps.lua")
ok(toc:find("tools/", 1, true) == nil, "toc loads nothing from tools/")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
