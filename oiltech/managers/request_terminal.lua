--[[
  oiltech/managers/request_terminal.lua  -  Networked inventory request terminal
  Titan-Version: 1.0.1
]]

local CFG_PATH = "oiltech_request_terminal.cfg"
local VERSION = "1.0.1"

local ot = dofile("lib/oiltech.lua")
local defaults = { output = nil, sources = {}, maxSlots = 999 }
local cfg = ot.loadCfg(CFG_PATH, defaults)

local function saveCfg() ot.saveCfg(CFG_PATH, cfg) end

local function ensureSources()
  if type(cfg.sources) ~= "table" then cfg.sources = {} end
  if #cfg.sources == 0 then
    for _, n in ipairs(ot.collectNames(ot.isInventory)) do
      if n ~= cfg.output then cfg.sources[#cfg.sources + 1] = n end
    end
    saveCfg()
  end
end

local function fulfill(query, want)
  local moved, status = ot.fulfillRequest(cfg, query, want)
  if status == "no output" then
    print("Bind output: output <name|side>")
  elseif status == "no match" then
    print("No match for: " .. query)
  elseif status == "partial" then
    print(("Partial fill: %d / %d of %s"):format(moved, want, query))
  else
    print(("Delivered %d x %s"):format(moved, query))
  end
  return moved
end

local function dispatch(args)
  local cmd = (args[1] or ""):lower()
  if cmd == "discover" then
    for _, n in ipairs(ot.collectNames(ot.isInventory)) do print(n) end
  elseif cmd == "output" and args[2] then
    cfg.output = args[2]; saveCfg(); print("output=" .. cfg.output)
  elseif cmd == "sources" then
    if args[2] == "add" and args[3] then
      cfg.sources[#cfg.sources + 1] = args[3]; saveCfg()
    elseif args[2] == "clear" then
      cfg.sources = {}; saveCfg()
    elseif args[2] == "scan" then
      cfg.sources = {}
      for _, n in ipairs(ot.collectNames(ot.isInventory)) do
        if n ~= cfg.output then cfg.sources[#cfg.sources + 1] = n end
      end
      saveCfg()
    else
      print(textutils.serialize(cfg.sources))
    end
  elseif cmd == "request" and args[2] then
    fulfill(args[3] or args[2], args[2])
  elseif cmd == "help" or cmd == "" then
    print("<count> <item>  or  request <count> <item>")
    print("output <name> | sources scan | discover")
  elseif cmd == "exit" then return false
  elseif tonumber(cmd) and args[2] then
    fulfill(args[2], cmd)
  else
    fulfill(cmd, 1)
  end
  return true
end

ensureSources()
print("Oil & Tech Request Terminal v" .. VERSION)
print("Example: 64 plastic")
while true do
  write("request> ")
  local line = read()
  if not line or line == "exit" then break end
  local args = {}
  for w in line:gmatch("%S+") do args[#args + 1] = w end
  if #args >= 2 and tonumber(args[1]) then
    fulfill(args[2], args[1])
  elseif #args >= 1 then
    dispatch(args)
  end
end