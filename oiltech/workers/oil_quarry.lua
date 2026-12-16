--[[
  oiltech/workers/oil_quarry.lua  -  Configurable quarry mining turtle
  Titan-Version: 1.0.1
]]

local CFG_PATH = "oiltech_quarry.cfg"
local JOB_PATH = "oiltech_quarry_job.cfg"
local EXCLUDE = "exclude.txt"
local VERSION = "1.0.1"
local FUEL_SLOT = 16
local MODEM_SLOT = 15
local HOME_MARGIN = 40
local MOVE_COST = 1
local CLI = { ... }

local ot = dofile("lib/oiltech.lua")
local q = dofile("lib/oiltech_quarry.lua")

local cfg = ot.loadCfg(CFG_PATH, {
  width = 16, length = 16, depth = 32,
  alertReceivers = {},
  homeMargin = HOME_MARGIN,
})
local STOP = false
local pos = { x = 0, y = 0, z = 0 }
local facing = 0
local job = nil

local restricted = {
  ["minecraft:bedrock"] = true,
  ["minecraft:barrier"] = true,
}

local function saveCfg() ot.saveCfg(CFG_PATH, cfg) end

local function loadJob()
  local data = ot.atomicLoadSerialized(JOB_PATH)
  if type(data) == "table" then return data end
  return nil
end

local function persistJob()
  if not job then return end
  job.pos = { x = pos.x, y = pos.y, z = pos.z }
  job.facing = facing
  ot.atomicSerializeWrite(JOB_PATH, job)
end

local function clearJob()
  if fs.exists(JOB_PATH) then fs.delete(JOB_PATH) end
  job = nil
end

local function loadExclude()
  if not fs.exists(EXCLUDE) then return end
  local f = fs.open(EXCLUDE, "r")
  if not f then return end
  for line in f.readAll():gmatch("[^\r\n]+") do
    line = line:match("^%s*(.-)%s*$") or ""
    if line ~= "" and not line:find("^#") then restricted[line] = true end
  end
  f.close()
end

local function canBreak(name)
  name = tostring(name or ""):lower()
  if restricted[name] then return false end
  return true
end

local function fuelLevel()
  local f = turtle.getFuelLevel()
  if f == "unlimited" then return 999999 end
  return tonumber(f) or 0
end

local function tryRefuelFromInventory()
  if fuelLevel() > 500 then return true end
  for slot = 1, 16 do
    if slot ~= MODEM_SLOT then
      turtle.select(slot)
      local n = turtle.getItemCount(slot)
      if n > 0 and turtle.refuel(1) then
        return true
      end
    end
  end
  return fuelLevel() > 0
end

local function refuelFromChest()
  turtle.turnLeft()
  for _ = 1, 8 do
    if turtle.suck(16) then tryRefuelFromInventory(); turtle.turnRight(); return true end
    sleep(0.2)
  end
  turtle.turnRight()
  return tryRefuelFromInventory()
end

local function inventoryFull()
  for i = 1, 14 do
    if i ~= FUEL_SLOT and turtle.getItemCount(i) == 0 then return false end
  end
  return true
end

local function dumpCargo()
  turtle.turnLeft()
  for i = 1, 14 do
    if i == FUEL_SLOT then goto skip end
    local n = turtle.getItemCount(i)
    if n > 0 then
      local detail = turtle.getItemDetail(i)
      if detail and q.isFuelItem(detail.name) then goto skip end
      turtle.select(i)
      turtle.drop()
    end
    ::skip::
  end
  turtle.select(1)
  turtle.turnRight()
end

local function stepHome()
  if pos.y > 0 then
    local np, nf, ok = q.up(turtle, pos, facing)
    if ok then pos = np; persistJob(); return true end
    return false
  end
  if pos.y < 0 then
    local np, nf, ok = q.down(turtle, pos, facing)
    if ok then pos = np; persistJob(); return true end
    return false
  end
  if pos.x > 0 then
    facing, _ = q.turnLeft(turtle, facing)
    facing, _ = q.turnLeft(turtle, facing)
    if q.digFront(turtle, canBreak) then end
    local np, nf, ok = q.forward(turtle, pos, facing)
    if ok then pos = np; facing = nf; persistJob(); return true end
    return false
  end
  if pos.x < 0 then
    if q.digFront(turtle, canBreak) then end
    local np, nf, ok = q.forward(turtle, pos, facing)
    if ok then pos = np; facing = nf; persistJob(); return true end
    return false
  end
  if pos.z > 0 then
    facing, _ = q.turnLeft(turtle, facing)
    if q.digFront(turtle, canBreak) then end
    local np, nf, ok = q.forward(turtle, pos, facing)
    if ok then pos = np; facing = nf; persistJob(); return true end
    return false
  end
  if pos.z < 0 then
    facing, _ = q.turnRight(turtle, facing)
    if q.digFront(turtle, canBreak) then end
    local np, nf, ok = q.forward(turtle, pos, facing)
    if ok then pos = np; facing = nf; persistJob(); return true end
    return false
  end
  return true
end

local function goHomeAndDump()
  local guard = 0
  while pos.x ~= 0 or pos.z ~= 0 or pos.y ~= 0 do
    guard = guard + 1
    if guard > 4096 then return false end
    local need = ot.fuelReserveNeeded(pos, cfg.homeMargin or HOME_MARGIN, MOVE_COST)
    if fuelLevel() < need then
      if pos.x == 0 and pos.z == 0 and pos.y == 0 then
        refuelFromChest()
      end
      if fuelLevel() < need then
        ot.sendAlert(cfg, "turtle_stuck", "Oil quarry low fuel homing " .. pos.x .. "," .. pos.y .. "," .. pos.z)
        persistJob()
        return false
      end
    end
    if not stepHome() then
      ot.sendAlert(cfg, "turtle_stuck", "Oil quarry blocked homing " .. pos.x .. "," .. pos.y .. "," .. pos.z)
      persistJob()
      return false
    end
  end
  while facing ~= 0 do
    facing, _ = q.turnRight(turtle, facing)
    persistJob()
  end
  dumpCargo()
  refuelFromChest()
  return true
end

local function faceForSnake(turnTag)
  if turnTag == "turn_row" then
    if job.snake == -1 then facing, _ = q.turnLeft(turtle, facing)
    else facing, _ = q.turnRight(turtle, facing) end
    if q.digFront(turtle, canBreak) then end
    local np, nf, ok = q.forward(turtle, pos, facing)
    if not ok then return false end
    pos, facing = np, nf
    persistJob()
    if job.snake == -1 then facing, _ = q.turnLeft(turtle, facing)
    else facing, _ = q.turnRight(turtle, facing) end
    persistJob()
  end
  return true
end

local function digStep()
  local ok, reason = q.digFront(turtle, canBreak)
  if not ok then
    if reason == "bedrock" or reason == "blocked" then
      return true
    end
    ot.sendAlert(cfg, "turtle_stuck", "Oil quarry dig fail at " .. pos.x .. "," .. pos.y .. "," .. pos.z)
    persistJob()
    return false
  end
  local np, nf, ok2 = q.forward(turtle, pos, facing)
  if not ok2 then
    ot.sendAlert(cfg, "turtle_stuck", "Oil quarry move fail at " .. pos.x .. "," .. pos.y .. "," .. pos.z)
    persistJob()
    return false
  end
  pos, facing = np, nf
  persistJob()
  return true
end

local function quarryLoop()
  job = job or {
    width = cfg.width, length = cfg.length, depth = cfg.depth,
    layer = 0, row = 0, col = 0, snake = 1,
  }
  persistJob()
  while not STOP and not q.jobComplete(job) do
    local reserve = ot.fuelReserveNeeded(pos, cfg.homeMargin or HOME_MARGIN, MOVE_COST)
    if inventoryFull() or (fuelLevel() ~= 999999 and fuelLevel() < reserve) then
      if not goHomeAndDump() then return end
    end
    if not digStep() then return end
    local tag
    job, tag = q.advanceJob(job)
    if tag == "next_layer" then
      local np, nf, ok = q.down(turtle, pos, facing)
      if ok then pos, facing = np, nf; persistJob() else return end
    elseif tag == "turn_row" then
      if not faceForSnake(tag) then return end
    end
    persistJob()
  end
  if q.jobComplete(job) then
    clearJob()
    print("Quarry complete.")
  end
end

local function resumeJob()
  job = loadJob()
  if not job then return false end
  if job.pos then pos = job.pos end
  if job.facing then facing = job.facing end
  return true
end

local function dispatch(args)
  local cmd = (args[1] or ""):lower()
  if cmd == "quarry" or cmd == "mine" then
    if args[2] and args[3] then
      cfg.width = tonumber(args[2]) or cfg.width
      cfg.length = tonumber(args[3]) or cfg.length
      cfg.depth = tonumber(args[4]) or cfg.depth
      saveCfg()
    end
    job = nil
    quarryLoop()
  elseif cmd == "continue" or cmd == "resume" then
    if resumeJob() then quarryLoop() else print("No saved job") end
  elseif cmd == "clearjob" then clearJob(); print("cleared")
  elseif cmd == "stop" then STOP = true
  elseif cmd == "status" then
    print(("cfg %dx%dx%d job=%s"):format(cfg.width, cfg.length, cfg.depth, job and "active" or "none"))
  elseif cmd == "help" then
    print("quarry [W L D] | continue | clearjob | stop | status")
  end
end

loadExclude()
if turtle then
  print("Oil Quarry v" .. VERSION)
  if #CLI > 0 then dispatch(CLI)
  elseif resumeJob() then
    print("Resuming saved quarry job...")
    quarryLoop()
  else
    print("quarry <width> <length> <depth>  or  continue")
    while true do
      write("quarry> ")
      local line = read()
      if not line then break end
      local a = {}
      for w in line:gmatch("%S+") do a[#a + 1] = w end
      if #a > 0 then dispatch(a) end
    end
  end
else
  print("Run on a mining turtle.")
end