-- Runs every tools/test_*.lua in its own process and times it.
-- Usage: lua5.1 tools/run_tests.lua [repo] [--save-baseline] [--only=name] [--lua=command]
--   repo             repository root (default ".")
--   --lua=command    interpreter for the tests (default "lua5.1")
--   --save-baseline  write tools/perf_baseline.tsv from this run
--   --only=name      run only tests whose file name contains name
-- Exit code 1 when any test fails, crashes or is flagged against the baseline.
-- Timing: wall clock around each process, in milliseconds. On Linux and macOS
-- through "date +%s%N"; on the Microsoft platform through a PowerShell stopwatch.

local REPO, SAVE, ONLY, LUA = ".", false, nil, "lua5.1"
for _, a in ipairs(arg) do
    if a == "--save-baseline" then SAVE = true
    elseif a:sub(1, 7) == "--only=" then ONLY = a:sub(8)
    elseif a:sub(1, 6) == "--lua=" then LUA = a:sub(7)
    else REPO = a end
end

local WIN = package.config:sub(1, 1) == "\\"
local BASELINE = REPO .. "/tools/perf_baseline.tsv"
local SLOWER_PCT, SLOWER_MS = 0.20, 50

local function readAll(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

-- Shell output as one string (some popen stand-ins only offer read).
local function capture(cmd)
    local p = io.popen(cmd)
    local s = p:read("*a") or ""
    p:close()
    return s
end

local function listTests()
    local text = capture(WIN and ('dir /b "' .. REPO .. '\\tools"') or ('ls "' .. REPO .. '/tools"'))
    local names = {}
    for line in text:gmatch("[^\r\n]+") do
        local name = line:match("^(test_[%w_]+)%.lua%s*$")
        if name and (not ONLY or name:match(ONLY)) then names[#names + 1] = name end
    end
    table.sort(names)
    return names
end

-- Runs one test; returns ms, exit code and the captured output.
local function runOne(name)
    local out = os.tmpname()
    local test = REPO .. "/tools/" .. name .. ".lua"
    local cmd
    if WIN then
        cmd = 'powershell -NoProfile -Command "$s=[Diagnostics.Stopwatch]::StartNew(); & '
            .. LUA .. " '" .. test .. "' '" .. REPO .. "' *> '" .. out .. "'; $c=$LASTEXITCODE; "
            .. 'Write-Output (\"QMTIME \" + $s.ElapsedMilliseconds + \" \" + $c)"'
    else
        cmd = "s=$(date +%s%N); " .. LUA .. ' "' .. test .. '" "' .. REPO .. '" >"' .. out
            .. '" 2>&1; c=$?; e=$(date +%s%N); echo "QMTIME $(( (e - s) / 1000000 )) $c"'
    end
    local line = capture(cmd)
    local ms, code = line:match("QMTIME (%d+) (%-?%d+)")
    local text = readAll(out) or ""
    os.remove(out)
    return tonumber(ms) or -1, tonumber(code) or -1, text
end

-- pass: exit 0 and no FAIL lines; fail: FAIL lines; crash: non-zero exit and no FAIL lines.
local function status(code, text)
    local fails = 0
    for _ in text:gmatch("%f[%w]FAIL ") do fails = fails + 1 end
    if fails > 0 then return "fail", fails end
    if code ~= 0 then return "crash", 0 end
    return "pass", 0
end

local function loadBaseline()
    local base, s = {}, readAll(BASELINE)
    for line in (s or ""):gmatch("[^\r\n]+") do
        local t, ms, st = line:match("^([%w_]+)\t(%d+)\t(%a+)")
        if t and t ~= "test" then base[t] = { ms = tonumber(ms), status = st } end
    end
    return base, s ~= nil
end

local base, haveBase = loadBaseline()
local rows, total, bad = {}, 0, 0
for _, name in ipairs(listTests()) do
    local ms, code, text = runOne(name)
    local st, fails = status(code, text)
    local b, flag = base[name], ""
    if b then
        if b.status ~= st then flag = "was " .. b.status end
        if ms > b.ms * (1 + SLOWER_PCT) and ms - b.ms > SLOWER_MS then
            flag = (flag ~= "" and flag .. ", " or "") .. "slower"
        end
    elseif haveBase then
        flag = "new"
    end
    if st ~= "pass" or (flag ~= "" and flag ~= "new") then bad = bad + 1 end
    rows[#rows + 1] = { name = name, ms = ms, status = st, fails = fails, flag = flag,
                        base = b and b.ms }
    total = total + ms
end

io.write(string.format("%-26s %8s %8s %-6s %5s  %s\n", "test", "ms", "base ms", "status", "fails", "flag"))
for _, r in ipairs(rows) do
    io.write(string.format("%-26s %8d %8s %-6s %5d  %s\n", r.name, r.ms,
        r.base and tostring(r.base) or "-", r.status, r.fails, r.flag))
end
local baseTotal = base.__total and base.__total.ms
io.write(string.format("%-26s %8d %8s\n", "TOTAL", total, baseTotal and tostring(baseTotal) or "-"))

if SAVE then
    local f = assert(io.open(BASELINE, "wb"))
    f:write("test\tms\tstatus\n")
    for _, r in ipairs(rows) do f:write(r.name, "\t", r.ms, "\t", r.status, "\n") end
    f:write("__total\t", total, "\tsuite\n")
    f:close()
    io.write("baseline saved to ", BASELINE, "\n")
end
os.exit(bad > 0 and 1 or 0)
