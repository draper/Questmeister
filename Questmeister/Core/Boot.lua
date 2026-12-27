-- Core/Boot.lua: starts the layer files the toc loads. It is the only layer file that names
-- C_Timer: it hands the bus a scheduler built on C_Timer, then starts the Data tier's game edge
-- and the optimizer engine (Logic settings and Logic/Optimizer.lua). It loads last, after the
-- legacy files. The engine plans only on /qm plan or once switched on (/qm engine on), so the
-- tracker keeps today's order until then.
local _, QM = ...

if QM.Bus and type(C_Timer) == "table" and C_Timer.After and C_Timer.NewTicker then
    QM.Bus.SetScheduler({
        after = function(secs, fn) C_Timer.After(secs, fn) end,
        ticker = function(secs, fn) return C_Timer.NewTicker(secs, fn) end,
        -- Runs step() again and again, about 1.5 ms of it per frame, until it returns false.
        work = function(step)
            local clock = type(debugprofilestop) == "function" and debugprofilestop or nil
            local function frame()
                local t0 = clock and clock() or 0
                repeat
                    if not step() then return end
                until not clock or clock() - t0 >= 1.5
                C_Timer.After(0, frame)
            end
            C_Timer.After(0, frame)
        end,
    })
end

-- A start-up failure is printed once per part, so a silent engine is explained in chat.
local reported = {}
local function start(what, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and not reported[what] then
        reported[what] = true
        local msg = "|cff88ccffQuestmeister|r " .. what .. " failed to start: " .. tostring(err)
        if DEFAULT_CHAT_FRAME and type(DEFAULT_CHAT_FRAME.AddMessage) == "function" then
            pcall(DEFAULT_CHAT_FRAME.AddMessage, DEFAULT_CHAT_FRAME, msg)
        elseif type(print) == "function" then
            pcall(print, msg)
        end
    end
    return ok
end

if QM.Data and QM.Data.Game then
    start("The quest data", QM.Data.Game.Start)
end

if QM.Bus and QM.Logic and QM.Logic.Optimizer and QM.Logic.Settings then
    local port = QM.Bus.Port("Logic")
    start("The optimizer settings", QM.Logic.Settings.Start, port)
    start("The optimizer", QM.Logic.Optimizer.Start, port)
end

if QM.TravelTime and QM.TravelTime.Bind then
    start("Walk travel times", QM.TravelTime.Bind)
end
