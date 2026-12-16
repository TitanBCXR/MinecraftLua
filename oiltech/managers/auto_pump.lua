--[[
  oiltech/managers/auto_pump.lua  -  Tank threshold pump / refinery control
  Titan-Version: 1.0.2
]]

local CFG_PATH = "oiltech_auto_pump.cfg"
local VERSION = "1.0.2"
local CLI = { ... }

local ot = dofile("lib/oiltech.lua")
local defaults = {
  pollSecs = 1,
  rules = {},
  alertReceivers = {},
  autoRun = true,
}
local cfg = ot.loadCfg(CFG_PATH, defaults)
local STOP = false
local lastMissingAlert = 0
local thresholdErrors = {}

local function saveCfg() ot.saveCfg(CFG_PATH, cfg) end

local function cleanup()
  ot.failSafePumpsOff(cfg.rules)
end

local function defaultRulesIfEmpty()
  if type(cfg.rules) ~= "table" then cfg.rules = {} end
  if #cfg.rules > 0 then return end
  local fluids = ot.collectNames(ot.isFluidStorage)
  if fluids[1] then
    cfg.rules[1] = {
      label = "Pump 1", tank = fluids[1], tankKey = nil, capacity = nil,
      onBelow = 20, offAbove = 60, latchedOn = false, invert = false,
      rsSide = nil, integrator = nil, integratorSide = "front",
    }
    saveCfg()
  end
end

local function readTank(rule)
  return ot.readFluidTank(rule.tank, rule.tankKey, ot.readFluidTankOpts(rule))
end

local function readPct(rule)
  local st, err = readTank(rule)
  if err == "missing" then return nil, "missing" end
  if not st then return nil, err or "error" end
  return st.pct, nil
end

local function applyRule(rule, forceOff)
  if forceOff then
    ot.setPumpOutput(rule, false, rule.invert)
    return
  end
  local pct, err = readPct(rule)
  if pct == nil then
    ot.setPumpOutput(rule, false, rule.invert)
    return
  end
  local valid, msg = ot.validatePumpThresholds(rule.onBelow, rule.offAbove)
  if not valid then
    if not thresholdErrors[rule] then
      print(msg)
      thresholdErrors[rule] = true
    end
    ot.setPumpOutput(rule, false, rule.invert)
    return
  end
  thresholdErrors[rule] = nil
  local on, latched = ot.pumpHysteresis(pct, rule.onBelow, rule.offAbove, rule.latchedOn)
  rule.latchedOn = latched
  ot.setPumpOutput(rule, on, rule.invert)
end

local function tick()
  local anyMissing = false
  for _, rule in ipairs(cfg.rules) do
    local _, err = readPct(rule)
    if err == "missing" then
      anyMissing = true
      applyRule(rule, true)
    elseif err == "capacity_required" then
      if not thresholdErrors[rule] then
        print("Set capacity for " .. tostring(rule.label or rule.tank) .. ": capacity <n> <mB>")
        thresholdErrors[rule] = true
      end
      applyRule(rule, true)
    else
      applyRule(rule, false)
    end
  end
  saveCfg()
  if anyMissing then
    local now = ot.nowMs()
    if now - lastMissingAlert > 30000 then
      lastMissingAlert = now
      ot.sendAlert(cfg, "pump_failsafe", "Pump failsafe: tank missing — outputs OFF")
    end
  end
end

local function statusLine()
  local parts = {}
  for i, r in ipairs(cfg.rules) do
    local pct, err = readPct(r)
    parts[#parts + 1] = ("%s:%s"):format(
      r.label or i, err == "missing" and "LOST" or (pct and string.format("%.0f%%", pct) or "ERR"))
  end
  return table.concat(parts, "  ")
end

local function runLoop()
  print("Auto-pump run (Ctrl+T stop).")
  STOP = false
  local ticks = 0
  while not STOP do
    local timer = os.startTimer(math.max(0.25, tonumber(cfg.pollSecs) or 1))
    repeat
      local e = { os.pullEvent() }
      if e[1] == "terminate" then STOP = true; break end
    until e[1] == "timer"
    if STOP then break end
    tick()
    ticks = ticks + 1
    if ticks % 10 == 0 then print(statusLine()) end
  end
  cleanup()
end

local function dispatch(args)
  local cmd = (args[1] or ""):lower()
  if cmd == "discover" then
    for _, n in ipairs(ot.collectNames(ot.isFluidStorage)) do print("fluid " .. n) end
    for _, n in ipairs(ot.collectNames(ot.isIntegrator)) do print("integrator " .. n) end
  elseif cmd == "rules" then
    for i, r in ipairs(cfg.rules) do
      print(i .. ") " .. tostring(r.label) .. " tank=" .. tostring(r.tank)
        .. " cap=" .. tostring(r.capacity) .. " on<=" .. tostring(r.onBelow) .. " off>=" .. tostring(r.offAbove))
    end
  elseif cmd == "add" and args[2] then
    local onBelow = tonumber(args[4]) or 20
    local offAbove = tonumber(args[5]) or 60
    local valid, msg = ot.validatePumpThresholds(onBelow, offAbove)
    if not valid then print(msg); return true end
    cfg.rules[#cfg.rules + 1] = {
      label = args[3] or args[2], tank = args[2], capacity = tonumber(args[6]),
      onBelow = onBelow, offAbove = offAbove,
      latchedOn = false, invert = false,
      rsSide = nil, integrator = nil, integratorSide = "front",
    }
    saveCfg()
  elseif cmd == "capacity" and args[2] and args[3] then
    local r = cfg.rules[tonumber(args[2])]
    if r then
      local cap, err = ot.parseTankCapacity(args[3])
      if cap then r.capacity = cap; saveCfg() else print(err) end
    end
  elseif cmd == "remove" and args[2] then
    table.remove(cfg.rules, tonumber(args[2]) or 0)
    saveCfg()
  elseif cmd == "on" and args[2] and args[3] then
    local r = cfg.rules[tonumber(args[2])]
    if r then
      local ok, err = ot.applyPumpThreshold(r, "onBelow", args[3], "offAbove")
      if ok then saveCfg() else print(err) end
    end
  elseif cmd == "off" and args[2] and args[3] then
    local r = cfg.rules[tonumber(args[2])]
    if r then
      local ok, err = ot.applyPumpThreshold(r, "offAbove", args[3], "onBelow")
      if ok then saveCfg() else print(err) end
    end
  elseif cmd == "rs" and args[2] and args[3] then
    local r = cfg.rules[tonumber(args[2])]; if r then r.rsSide = args[3]:lower(); saveCfg() end
  elseif cmd == "integrator" and args[2] and args[3] then
    local r = cfg.rules[tonumber(args[2])]
    if r then r.integrator = args[3]; r.integratorSide = (args[4] or "front"):lower(); saveCfg() end
  elseif cmd == "invert" and args[2] then
    local r = cfg.rules[tonumber(args[2])]
    if r then r.invert = (args[3] or "on") ~= "off"; saveCfg() end
  elseif cmd == "test" and args[2] then
    local r = cfg.rules[tonumber(args[2])]
    if r then ot.setPumpOutput(r, (args[3] or "on") ~= "off", r.invert) end
  elseif cmd == "autorun" and args[2] then
    cfg.autoRun = args[2] ~= "off"; saveCfg()
  elseif cmd == "run" then runLoop()
  elseif cmd == "receivers" and args[2] == "add" and args[3] then
    cfg.alertReceivers[#cfg.alertReceivers + 1] = tonumber(args[3]); saveCfg()
  elseif cmd == "help" or cmd == "" then
    print("discover | rules | add <tank> [label] [on] [off] | capacity <n> <mB>")
    print("on/off/rs/integrator/invert | remove | test | run | autorun on|off")
  elseif cmd == "exit" or cmd == "quit" then
    STOP = true; return false
  else
    print("Unknown (help)")
  end
  return true
end

defaultRulesIfEmpty()

local okRun, runErr = pcall(function()
  if CLI[1] == "run" or (CLI[1] == nil and cfg.autoRun and #cfg.rules > 0) then
    runLoop()
  else
    print("Oil & Tech Auto-Pump v" .. VERSION)
    while not STOP do
      write("pump> ")
      local line = read()
      if not line then break end
      local args = {}
      for w in line:gmatch("%S+") do args[#args + 1] = w end
      if #args > 0 and not dispatch(args) then break end
    end
    cleanup()
  end
end)
cleanup()
if not okRun then error(runErr, 0) end