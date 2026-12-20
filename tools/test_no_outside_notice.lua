-- The old outside-addon "off" chat notice was removed: quest data comes from our own tables.
-- Usage: lua5.1 tools/test_no_outside_notice.lua <repo>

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

local f = assert(io.open(REPO .. "/Questmeister/Slash.lua", "rb"))
local src = f:read("*a")
f:close()
ok(not src:match("TellIfQuest" .. "ieMissing"), "the outside-addon notice function is gone")
ok(not src:match("QUEST" .. "IE_OFF_MSG"), "the outside-addon notice text is gone")
ok(not src:find("IsAddOnLoaded", 1, true), "Slash.lua no longer checks whether another addon is loaded")

io.write(string.format("RESULT %d passed, %d failed\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
