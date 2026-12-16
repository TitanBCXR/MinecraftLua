--[[
  oiltech/managers/tank_dashboard.lua  -  Tank + storage monitor board
  Titan-Version: 1.0.1

  Monitor UI: fluid fill %, flow rate (mB/min), item stock counts, low/high warnings.
  Sends rednet alerts on threshold crossings (oiltech_alert).

  Setup: wired modem network + fluid_storage tanks + optional inventories + color monitor.
  Config: oiltech_tank_dashboard.cfg (created on first run).

  Commands: discover | tanks | items | title | receivers | allow (display) |
            poll | run | draw | status | help | exit
]]

local CFG_PATH = "oiltech_tank_dashboard.cfg"
local VERSION = "1.0.1"
local CLI = { ... }

local ot = nil
if fs.exists("lib/oiltech.lua") then
  local ok, m = pcall(dofile, "lib/oiltech.lua")
  if ok then ot = m end
end
if not ot then error("Missing lib/oiltech.lua", 0) end

local C = ot.DEX5_COLORS()
local defaults = {
  title = "Oil & Tech Tanks",
  pollSecs = 2,
  tanks = {},          -- { name, label, tankKey, lowPct=10, highPct=90 }
  items = {},          -- { inventory, label, match, low=64, high=999999 }
  alertReceivers = {},
  alertOnLow = true,
  alertOnHigh = true,
}
local cfg = ot.loadCfg(CFG_PATH, defaults)
local samples = {}     -- [tankName] = { {t,a}, ... }
local warnSent = {}    -- [key] = last state
local running = false
local paletteOn = false
local monitorOut = nil

local function cleanupDex5()
  if paletteOn and monitorOut then
    ot.restorePalette(monitorOut)
    paletteOn = false
    monitorOut = nil
  end
end

local function saveCfg() ot.saveCfg(CFG_PATH, cfg) end

local function ensureDefaults()
  if type(cfg.tanks) ~= "table" then cfg.tanks = {} end
  if type(cfg.items) ~= "table" then cfg.items = {} end
  if type(cfg.alertReceivers) ~= "table" then cfg.alertReceivers = {} end
  if #cfg.tanks == 0 and #cfg.items == 0 then
    local fluids = ot.collectNames(ot.isFluidStorage)
    for i, name in ipairs(fluids) do
      if i > 8 then break end
      cfg.tanks[#cfg.tanks + 1] = {
        name = name, label = name, tankKey = nil, lowPct = 10, highPct = 90,
      }
    end
    saveCfg()
  end
end

local function getMonitor()
  local mon, _ = ot.findMonitor()
  if not mon then return term.current(), false end
  monitorOut = mon
  return mon, true
end

local function tankStatus(tank)
  return ot.readFluidTank(tank.name, tank.tankKey, ot.readFluidTankOpts(tank))
end

local function pctBar(w, pct)
  pct = math.max(0, math.min(100, pct or 0))
  local fill = math.floor((w - 2) * pct / 100)
  return ("[%s%s]"):format(("#"):rep(fill), ("-"):rep(math.max(0, w - 2 - fill)))
end

local function drawBoard()
  local out, isMon = getMonitor()
  local w, h = out.getSize()
  if isMon and not paletteOn then
    paletteOn = ot.applyDex5(out) or paletteOn
  end
  local tier = (h < 12) and "small" or ((h < 20) and "medium" or "large")
  local headerH = (tier == "small") and 1 or 2
  ot.fill(out, 1, 1, w, headerH, C.accentFg, C.sky)
  ot.textAt(out, 2, 1, cfg.title:sub(1, w - 2), C.accentFg, C.sky)
  local row = headerH + 1
  local maxRows = h - headerH - 1

  local function warnFlag(_, level)
    if level == "low" then return "!", C.bad end
    if level == "high" then return "^", C.warn end
    return " ", C.bg
  end

  local lines = {}
  for _, tank in ipairs(cfg.tanks) do
    if tank.name then
    local st, err = tankStatus(tank)
    local label = tank.label or tank.name
    if st then
      samples[tank.name] = samples[tank.name] or {}
      ot.pushSample(samples[tank.name], st.amount, 120, ot.nowMs())
      local flow = ot.flowPerMinute(samples[tank.name])
      local level = nil
      if st.pct <= (tonumber(tank.lowPct) or 10) then level = "low" end
      if st.pct >= (tonumber(tank.highPct) or 90) then level = "high" end
      lines[#lines + 1] = {
        kind = "tank",
        key = tank.name,
        level = level,
        text = ("%s %3.0f%% %5.0f/m %s"):format(
          label:sub(1, 12), st.pct, flow, pctBar(tier == "small" and 10 or 16, st.pct)),
      }
    elseif err == "capacity_required" then
      lines[#lines + 1] = {
        kind = "tank", key = tank.name, level = "low",
        text = ("%s  SET capacity"):format(label:sub(1, 14)),
      }
    else
      lines[#lines + 1] = {
        kind = "tank", key = tank.name, level = "low",
        text = ("%s  -- offline --"):format(label:sub(1, 14)),
      }
    end
    end
  end

  for _, item in ipairs(cfg.items) do
    if item.inventory then
    local match = item.match or item.item or item.label or ""
    local cnt = ot.inventoryCount(item.inventory, function(slot)
      return ot.fuzzyItemMatch(match, slot)
    end)
    local label = item.label or match
    local level = nil
    if cnt <= (tonumber(item.low) or 0) then level = "low" end
    if cnt >= (tonumber(item.high) or 999999) then level = "high" end
    lines[#lines + 1] = {
      kind = "item", key = item.inventory .. ":" .. match,
      level = level,
      text = ("# %-12s %8d"):format(label:sub(1, 12), cnt),
    }
    end
  end

  local shown = 0
  for _, line in ipairs(lines) do
    if shown >= maxRows then break end
    local ch, fg = warnFlag(line.key, line.level)
    ot.fill(out, 1, row, w, 1, C.text, C.bg)
    ot.textAt(out, 1, row, ch, fg, C.bg)
    ot.textAt(out, 3, row, line.text:sub(1, w - 4), C.text, C.bg)
    row = row + 1
    shown = shown + 1
  end
  if row <= h then
    ot.fill(out, 1, row, w, 1, C.muted, C.bg)
    ot.textAt(out, 2, row, ("poll %ss"):format(cfg.pollSecs), C.pink, C.bg)
  end
  while row + 1 <= h do
    row = row + 1
    ot.fill(out, 1, row, w, 1, C.muted, C.bg)
  end
end

local function checkAlerts()
  for _, tank in ipairs(cfg.tanks) do
    local st, err = tankStatus(tank)
    local key = "t:" .. tostring(tank.name)
    local state = "ok"
    if err == "missing" then state = "missing"
    elseif not st then state = "config"
    elseif st.pct <= (tonumber(tank.lowPct) or 10) then state = "low"
    elseif st.pct >= (tonumber(tank.highPct) or 90) then state = "high"
    end
    if warnSent[key] ~= state then
      warnSent[key] = state
      if state == "low" and cfg.alertOnLow then
        ot.sendAlert(cfg, "tank_low", (tank.label or tank.name) .. " low (" .. string.format("%.0f", st and st.pct or 0) .. "%)")
      elseif state == "high" and cfg.alertOnHigh then
        ot.sendAlert(cfg, "tank_high", (tank.label or tank.name) .. " high (" .. string.format("%.0f", st and st.pct or 0) .. "%)")
      elseif state == "missing" then
        ot.sendAlert(cfg, "tank_missing", (tank.label or tank.name) .. " peripheral lost")
      end
    end
  end
  for _, item in ipairs(cfg.items) do
    local match = item.match or item.item or item.label or ""
    local cnt = ot.inventoryCount(item.inventory, function(slot) return ot.fuzzyItemMatch(match, slot) end)
    local key = "i:" .. item.inventory .. ":" .. match
    local state = "ok"
    if cnt <= (tonumber(item.low) or 0) then state = "low"
    elseif cnt >= (tonumber(item.high) or 999999) then state = "high" end
    if warnSent[key] ~= state then
      warnSent[key] = state
      if state == "low" then
        ot.sendAlert(cfg, "stock_low", (item.label or match) .. " low (" .. cnt .. ")")
      elseif state == "high" then
        ot.sendAlert(cfg, "stock_high", (item.label or match) .. " high (" .. cnt .. ")")
      end
    end
  end
end

local function runLoop()
  running = true
  print("Dashboard running (Ctrl+T stop). Attach color monitor for board.")
  while running do
    drawBoard()
    checkAlerts()
    local timer = os.startTimer(math.max(0.5, tonumber(cfg.pollSecs) or 2))
    repeat
      local e = { os.pullEvent() }
      if e[1] == "terminate" then running = false; break end
    until e[1] == "timer"
  end
  cleanupDex5()
end

local function cmdDiscover()
  print("Fluid storage:")
  for _, n in ipairs(ot.collectNames(ot.isFluidStorage)) do print("  " .. n) end
  print("Inventories:")
  for _, n in ipairs(ot.collectNames(ot.isInventory)) do print("  " .. n) end
end

local function dispatch(args)
  local cmd = (args[1] or ""):lower()
  if cmd == "discover" then cmdDiscover()
  elseif cmd == "tanks" then
    local sub = (args[2] or "list"):lower()
    if sub == "list" then
      for i, t in ipairs(cfg.tanks) do
        print(i .. ") " .. tostring(t.label or t.name) .. " @ " .. tostring(t.name))
      end
    elseif sub == "add" and args[3] then
      local name = args[3]
      if not ot.isFluidStorage(name) then print("Not fluid_storage: " .. name); return end
      cfg.tanks[#cfg.tanks + 1] = { name = name, label = args[4] or name, lowPct = 10, highPct = 90 }
      saveCfg(); print("Added.")
    elseif sub == "remove" and args[3] then
      local i = tonumber(args[3])
      if i and cfg.tanks[i] then table.remove(cfg.tanks, i); saveCfg(); print("Removed.") end
    elseif sub == "low" and args[3] and args[4] then
      local t = cfg.tanks[tonumber(args[3])]
      if t then t.lowPct = tonumber(args[4]) or 10; saveCfg() end
    elseif sub == "high" and args[3] and args[4] then
      local t = cfg.tanks[tonumber(args[3])]
      if t then t.highPct = tonumber(args[4]) or 90; saveCfg() end
    elseif sub == "capacity" and args[3] and args[4] then
      local t = cfg.tanks[tonumber(args[3])]
      if t then
        local cap, err = ot.parseTankCapacity(args[4])
        if cap then t.capacity = cap; saveCfg() else print(err) end
      end
    else print("tanks list | add | remove | low | high | capacity <n> <mB>") end
  elseif cmd == "items" then
    local sub = (args[2] or "list"):lower()
    if sub == "list" then
      for i, it in ipairs(cfg.items) do
        print(i .. ") " .. tostring(it.label or it.match) .. " @ " .. tostring(it.inventory))
      end
    elseif sub == "add" and args[3] and args[4] then
      cfg.items[#cfg.items + 1] = {
        inventory = args[3], match = args[4], label = args[5] or args[4],
        low = tonumber(args[6]) or 64, high = tonumber(args[7]) or 999999,
      }
      saveCfg(); print("Added item watch.")
    elseif sub == "remove" and args[3] then
      local i = tonumber(args[3])
      if i and cfg.items[i] then table.remove(cfg.items, i); saveCfg() end
    else print("items list | add <inv> <match> [label] [low] [high] | remove <n>") end
  elseif cmd == "title" then
    if args[2] then cfg.title = table.concat(args, " ", 2); saveCfg(); print(cfg.title) end
  elseif cmd == "receivers" then
    if args[2] == "clear" then cfg.alertReceivers = {}; saveCfg()
    elseif args[2] == "add" and args[3] then
      cfg.alertReceivers[#cfg.alertReceivers + 1] = tonumber(args[3]); saveCfg()
    else
      print("Receivers: " .. textutils.serialize(cfg.alertReceivers))
      print("receivers add <computerId> | clear")
    end
  elseif cmd == "poll" and args[2] then
    cfg.pollSecs = tonumber(args[2]) or cfg.pollSecs; saveCfg()
  elseif cmd == "run" then runLoop()
  elseif cmd == "draw" then drawBoard()
  elseif cmd == "status" then
    print("Titan Oil dashboard v" .. VERSION)
    print("Tanks: " .. #cfg.tanks .. "  Items: " .. #cfg.items)
  elseif cmd == "help" or cmd == "" then
    print("oiltech tank dashboard — discover, tanks, items, title, receivers, poll, run, draw")
  elseif cmd == "exit" or cmd == "quit" then
    running = false; return false
  else
    print("Unknown. help")
  end
  return true
end

ensureDefaults()

local okMain, errMain = pcall(function()
  if #CLI > 0 then
    if CLI[1] == "run" then runLoop() else dispatch(CLI) end
  else
    print("Oil & Tech Tank Dashboard v" .. VERSION)
    print("Type help or run")
    while true do
      write("dashboard> ")
      local line = read()
      if not line then break end
      local args = {}
      for w in line:gmatch("%S+") do args[#args + 1] = w end
      if #args > 0 and not dispatch(args) then break end
    end
  end
end)
cleanupDex5()
if not okMain then error(errMain, 0) end