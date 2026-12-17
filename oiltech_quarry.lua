local path = "oiltech/workers/oil_quarry.lua"
if not fs.exists(path) then error("Missing " .. path, 0) end
shell.run(path, ...)