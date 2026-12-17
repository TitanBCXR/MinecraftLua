local path = "oiltech/managers/request_terminal.lua"
if not fs.exists(path) then error("Missing " .. path, 0) end
shell.run(path, ...)