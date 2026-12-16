local path = "oiltech/managers/orders_ledger.lua"
if not fs.exists(path) then error("Missing " .. path, 0) end
shell.run(path, ...)