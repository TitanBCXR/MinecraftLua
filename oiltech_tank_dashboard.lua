local path = "oiltech/managers/tank_dashboard.lua"
if not fs.exists(path) then error("Missing " .. path, 0) end
shell.run(path, ...)