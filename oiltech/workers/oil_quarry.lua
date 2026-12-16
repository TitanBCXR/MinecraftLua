--[[
  oiltech/workers/oil_quarry.lua  -  Configurable quarry mining turtle
  Titan-Version: 1.0.0

  Quarry box dig with progress saved to oil_quarry_job.cfg (survives reboot).
  Fuel from slot 16 / fuel chest LEFT, dump BEHIND, modem slot 15.
  Bedrock + exclude.txt honored. Sends oiltech_alert when stuck.

  Config: oiltech_quarry.cfg
]]

local CFG_PATH = "oiltech_quarry.cfg"
local JOB_PATH = "oiltech_quarry_job.cfg"
local EXCLUDE = "exclude.txt"
local VERSION = "1.0.0"
local FUEL_SLOT = 16
local MODEM_SLOT = 15
local CLI = { ... }

local ot = dofile("lib/oiltech.lua")
local cfg = ot.loadCfg(CFG_PATH, {
  width = 16, length = 16, depth = 32,
  alertReceivers = {},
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
  if not fs.exists(JOB_PATH) then return nil end
  local f = fs.open(JOB_PATH, "r")
  if not f then return nil end
  local ok, d = pcall(textutils.unserialize, f.readAll())
  f.close()
  if ok and type(d) == "table" then return d end
  return nil
end

local function saveJob(j)
  local f = fs.open(JOB_PATH, "w")
  if f then f.write(textutils.serialize(j)); f.close() end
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

local DIRS = {
  { x = 0, z = 1 }, { x = 1, z = 0 }, { x = 0, z = -1 }, { x = -1, z = 0 },
}
local function leftTurn() facing = (facing + 3) % 4 end
local function rightTurn() facing = (facing + 1) % 4 end

local function forward()
  local d = DIRS[facing + 1]
  if turtle.forward() then pos.x = pos.x + d.x; pos.z = pos.z + d.z; return true end
  return false
end

local function up() if turtle.up() then pos.y = pos.y - 1; return true end return false end
local function down() if turtle.down() then pos.y = pos.y + 1; return true end return false end

local function refuelFromSlot()
  return turtle.refuel(0)
end

local function tryRefuel()
  if turtle.getFuelLevel() == "unlimited" then return true end
  if turtle.getFuelLevel() > 200 then return true end
  if refuelFromSlot() then return true end
  turtle.select(FUEL_SLOT)
  if turtle.refuel(1) then return true end
  return false
end

local function canBreak(name)
  name = tostring(name or ""):lower()
  if restricted[name] then return false end
  return true
end

local function digForward()
  local ok, data = turtle.inspect()
  if ok and type(data) == "table" and not canBreak(data.name) then return false end
  if ok and type(data) == "string" and not canBreak(data) then return false end
  return turtle.dig()
end

local function inventoryFull()
  for i = 1, 14 do
    if turtle.getItemCount(i) == 0 then return false end
  end
  return true
end

local function goHomeAndDump()
  while pos.x ~= 0 or pos.z ~= 0 or pos.y ~= 0 do
    if not tryRefuel() then
      ot.sendAlert(cfg, "turtle_stuck", "Oil quarry out of fuel at " .. pos.x .. "," .. pos.y .. "," .. pos.z)
      return false
    end
    if pos.y < 0 then up() elseif pos.y > 0 then down()
    elseif pos.x > 0 then leftTurn(); leftTurn(); digForward(); forward()
    elseif pos.x < 0 then digForward(); forward()
    elseif pos.z > 0 then leftTurn(); digForward(); forward()
    elseif pos.z < 0 then rightTurn(); digForward(); forward()
    end
  end
  while facing ~= 0 do rightTurn() end
  turtle.turnLeft()
  for i = 1, 14 do
    turtle.select(i)
    if turtle.getItemCount(i) > 0 then turtle.drop() end
  end
  turtle.select(1)
  turtle.turnRight()
  return true
end

local function resumeJob()
  job = loadJob()
  if not job then return false end
  if job.pos then pos = job.pos end
  if job.facing then facing = job.facing end
  return true
end

local function persistJob()
  if not job then return end
  job.pos = { x = pos.x, y = pos.y, z = pos.z }
  job.facing = facing
  saveJob(job)
end

local function quarryLoop()
  job = job or {
    width = cfg.width, length = cfg.length, depth = cfg.depth,
    layer = 0, row = 0, col = 0, snake = 1,
  }
  saveJob(job)
  while not STOP and job.layer < job.depth do
    if inventoryFull() or turtle.getFuelLevel() ~= "unlimited" and turtle.getFuelLevel() < 80 then
      if not goHomeAndDump() then return end
      if not tryRefuel() then return end
    end
    digForward(); forward()
    job.col = job.col + 1
    if job.col >= job.width then
      job.col = 0
      job.row = job.row + 1
      if job.row >= job.length then
        job.row = 0
        down()
        job.layer = job.layer + 1
      else
        if job.snake == 1 then rightTurn() else leftTurn() end
        digForward(); forward()
        if job.snake == 1 then rightTurn() else leftTurn() end
        job.snake = -job.snake
      end
    end
    persistJob()
  end
  clearJob()
  print("Quarry complete.")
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
  if #CLI > 0 then
    dispatch(CLI)
  else
    if resumeJob() then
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
  end
else
  print("Run on a mining turtle.")
end