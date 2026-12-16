local path = "oiltech/managers/alert_receiver.lua"
if not fs.exists(path) then error("Missing " .. path, 0) end
shell.run(path, ...)