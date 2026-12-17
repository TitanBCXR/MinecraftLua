local path = "oiltech/managers/auto_pump.lua"
if not fs.exists(path) then error("Missing " .. path, 0) end
shell.run(path, ...)