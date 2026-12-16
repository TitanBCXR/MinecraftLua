--[[ oiltech/workers/oil_quarry.lua  -  Quarry turtle driver  Titan-Version: 1.5.2 ]]

local CFG_PATH = "oiltech_quarry.cfg"
local JOB_PATH = "oiltech_quarry_job.cfg"
local SUMMARY_PATH = "oiltech_quarry_summary.cfg"
local EXCLUDE = "exclude.txt"
local VERSION = "1.5.2"
local FUEL_SLOT = 16
local CLI = { ... }

local ot = dofile("lib/oiltech.lua")
local quarry = dofile("lib/oiltech_quarry.lua")

local cfg = ot.loadCfg(CFG_PATH, {
  width = 16, length = 16, depth = 32,
  alertReceivers = {}, homeMargin = 10,
})
local STOP = false
local restricted = {
  ["minecraft:bedrock"] = true, ["minecraft:barrier"] = true,
  ["chest:fuel"] = true, ["chest:dump"] = true,
}

local function saveCfg() ot.saveCfg(CFG_PATH, cfg) end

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
  return restricted[tostring(name or ""):lower()] ~= true
end

local function fuelLevel()
  local f = turtle.getFuelLevel()
  if f == "unlimited" then return 999999 end
  return tonumber(f) or 0
end

local function sendAlert(kind, msg)
  print(msg)
  ot.sendAlert(cfg, kind, msg)
end

local function saveJob(job)
  local ok = ot.atomicSerializeWrite(JOB_PATH, job)
  if _G.OILTECH_QUARRY_ON_SAVE then _G.OILTECH_QUARRY_ON_SAVE(job, ok) end
  return ok
end

local function loadJob()
  local data = ot.atomicLoadSerialized(JOB_PATH)
  if type(data) == "table" then return data end
  return nil
end

local function clearJob()
  if fs.exists(JOB_PATH) then fs.delete(JOB_PATH) end
end

local function writeSummary(job, reason)
  ot.atomicSerializeWrite(SUMMARY_PATH, {
    reason = reason, cellsDone = job.cellsDone, skipped = job.skipped,
    width = job.width, length = job.length, depth = job.depth, t = ot.nowMs(),
  })
end

local function inventoryFull()
  for i = 1, 14 do
    if i ~= FUEL_SLOT and turtle.getItemCount(i) == 0 then return false end
  end
  return true
end

local function buildCtx(job)
  return {
    job = job,
    turtle = turtle,
    canBreak = canBreak,
    world = _G.OILTECH_QUARRY_WORLD,
    oiltech = ot,
    homeMargin = cfg.homeMargin,
    fuelLevel = fuelLevel,
    needsService = function()
      if inventoryFull() then return true end
      if fuelLevel() == 999999 then return false end
      quarry.burnCarriedFuel(turtle)
      local reserve = quarry.fuelToReachHome(job, job.pose, cfg.homeMargin)
      return fuelLevel() < reserve
    end,
    onSave = function(j) return saveJob(j) ~= false end,
    onJournal = function(when, j)
      if when == "before" then
        saveJob(j)
      elseif when == "after" then
        saveJob(j)
      end
    end,
    onBoundsViolation = function(kind, x, y, z)
      sendAlert("turtle_stuck", ("Oil quarry: out of bounds %s at %d,%d,%d"):format(kind, x, y, z))
    end,
    onCellDug = function(cx, cz, layer, skipped)
      if skipped or not _G.OILTECH_QUARRY_WORLD then return end
      _G.OILTECH_QUARRY_WORLD:markDug(cx, cz, layer, job)
    end,
    onStop = function(reason, alertKind)
      if alertKind then sendAlert(alertKind, "Oil quarry: " .. reason) end
      if reason == "complete" then
        if not quarry.coverageComplete(job) or not quarry.atHome(job.pose) then
          print("Quarry stopped: incomplete coverage")
          saveJob(job)
          return
        end
        print("Quarry complete.")
        clearJob()
      elseif reason == "bedrock" then
        print("Stopped at bedrock.")
        writeSummary(job, "bedrock")
        saveJob(job)
      else
        print("Quarry stopped: " .. reason)
        saveJob(job)
      end
    end,
  }
end

function runQuarryEngine(job, maxSteps)
  local ctx = buildCtx(job)
  maxSteps = _G.OILTECH_QUARRY_MAX_STEPS or maxSteps or 500000
  return quarry.runToCompletion(ctx, maxSteps)
end

local function quarryLoop(newJob)
  local job = newJob or loadJob()
  if not job then
    print("No saved job")
    return nil, 0
  end
  job.width = cfg.width
  job.length = cfg.length
  job.depth = cfg.depth
  job.status = "running"
  if not job.pose then job.pose = { x = 0, y = 0, z = 0, f = 0 } end
  if (job.cellsDone or 0) == 0 and quarry.atHomePosition(job.pose) and job.phase ~= "enter_layer" then
    job.phase = "enter_layer"
  end
  if job.phase == "descend_layer" and job.pose and job.pose.y >= job.layer then
    job.phase = "to_cell"
  end
  if _G.OILTECH_QUARRY_WORLD and turtle then
    _G.turtle = _G.OILTECH_QUARRY_WORLD:createTurtle(job.pose, job)
  end
  saveJob(job)
  local status, steps = runQuarryEngine(job, 500000)
  _G.OILTECH_QUARRY_LAST_STATUS = status
  print(("Quarry ended: %s (%d steps)"):format(tostring(status), steps))
  return status, steps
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
    quarryLoop(quarry.newJob(cfg.width, cfg.length, cfg.depth))
  elseif cmd == "continue" or cmd == "resume" then
    if loadJob() then quarryLoop() else print("No saved job") end
  elseif cmd == "clearjob" then clearJob(); print("cleared")
  elseif cmd == "stop" then STOP = true
  elseif cmd == "status" then
    local j = loadJob()
    print(("cfg %dx%dx%d job=%s"):format(cfg.width, cfg.length, cfg.depth, j and j.status or "none"))
  elseif cmd == "help" then
    print("quarry [W L D] | continue | clearjob | stop | status")
  end
end

loadExclude()

local _export = {
  VERSION = VERSION,
  runQuarryEngine = runQuarryEngine,
  quarryLoop = quarryLoop,
  dispatch = dispatch,
  loadJob = loadJob,
  saveJob = saveJob,
  CFG_PATH = CFG_PATH,
  JOB_PATH = JOB_PATH,
}

if _G.OILTECH_QUARRY_CLI and #_G.OILTECH_QUARRY_CLI > 0 then
  CLI = _G.OILTECH_QUARRY_CLI
end

if _G.OILTECH_QUARRY_EXPORT then
  if turtle and #CLI > 0 then dispatch(CLI) end
  return _export
end

if turtle then
  print("Oil Quarry v" .. VERSION)
  if #CLI > 0 then dispatch(CLI)
  elseif loadJob() then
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