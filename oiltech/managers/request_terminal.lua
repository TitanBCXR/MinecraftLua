--[[
  oiltech/managers/request_terminal.lua  -  Networked inventory request terminal
  Titan-Version: 1.0.0

  Type e.g. `64 plastic` to pull items from wired inventories into an output chest.
  Uses inventory.list / pushItems only. Fuzzy match on display names and ids.

  Config: oiltech_request_terminal.cfg
]]

local CFG_PATH = "oiltech_request_terminal.cfg"
local VERSION = "1.0.0"

local ot = dofile("lib/oiltech.lua")
local defaults = {
  output = nil,
  sources = {},
  maxSlots = 999,
}
local cfg = ot.loadCfg(CFG_PATH, defaults)

local function saveCfg() ot.saveCfg(CFG_PATH, cfg) end

local function ensureSources()
  if type(cfg.sources) ~= "table" then cfg.sources = {} end
  if #cfg.sources == 0 then
    for _, n in ipairs(ot.collectNames(ot.isInventory)) do
      if n ~= cfg.output then cfg.sources[#cfg.sources + 1] = n end
    end
    if cfg.output == nil and cfg.sources[1] then
      -- guess: smallest list? skip
    end
    saveCfg()
  end
end

local function collectMatches(query)
  local hits = {}
  for _, srcName in ipairs(cfg.sources) do
    local w = ot.wrap(srcName)
    if w and w.list then
      local ok, list = pcall(w.list)
      if ok and type(list) == "table" then
        for slot, item in pairs(list) do
          if ot.fuzzyItemMatch(query, item) then
            hits[#hits + 1] = {
              src = srcName, slot = slot, name = item.name,
              display = item.displayName or item.name, count = item.count or 0,
            }
          end
        end
      end
    end
  end
  return hits
end

local function fulfill(query, want)
  want = math.max(1, math.floor(tonumber(want) or 1))
  if not cfg.output or not ot.isInventory(cfg.output) then
    print("Bind output: output <name|side>")
    return 0
  end
  local out = ot.wrap(cfg.output)
  local moved = 0
  local hits = collectMatches(query)
  if #hits == 0 then
    print("No match for: " .. query)
    return 0
  end
  table.sort(hits, function(a, b) return (a.count or 0) > (b.count or 0) end)
  for _, h in ipairs(hits) do
    if moved >= want then break end
    local src = ot.wrap(h.src)
    if src and src.pushItems then
      local need = want - moved
      local n = need
      local ok, result = pcall(function()
        return src.pushItems(h.slot, cfg.output, n)
      end)
      if ok and type(result) == "number" then
        moved = moved + result
      end
    end
  end
  if moved < want then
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
  else
  if tonumber(cmd) and args[2] then
      fulfill(args[2], cmd)
    else
      fulfill(cmd, 1)
    end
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