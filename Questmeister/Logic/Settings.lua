-- Logic/Settings.lua: settings state, owned and changed only here.
-- This slice keeps values in memory; loading and saving through Data comes with Phase 7.
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

-- Route picker on by default, as in Core.lua; the optimizer engine on by default.
local Settings = { defaults = { pickerMode = true, optimizerEngine = true } }
Logic.Settings = Settings

function Settings.Reset()
    Settings.values = {}
    for k, v in pairs(Settings.defaults) do Settings.values[k] = v end
end
Settings.Reset()

function Settings.Get(key)
    return Settings.values[key]
end

-- Changes one setting and announces it (SettingChanged on port). Returns true, or false for an
-- unknown key or a value of the wrong type.
function Settings.Set(key, value, port, requestId)
    if Settings.defaults[key] == nil or type(value) ~= type(Settings.defaults[key]) then
        if port then port.Publish("SettingChanged", QM.Entities.Fail("bad-request", { requestId = requestId })) end
        return false
    end
    Settings.values[key] = value
    if port then port.Publish("SettingChanged", { key = key, value = value, requestId = requestId }) end
    return true
end

function Settings.Start(port)
    port.Subscribe("SettingChange", function(s)
        if type(s) ~= "table" then
            port.Publish("SettingChanged", QM.Entities.Fail("bad-request"))
            return
        end
        Settings.Set(s.key, s.value, port, s.requestId)
    end)
end
