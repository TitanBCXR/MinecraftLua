--[[
  lib/oiltech.lua  -  Oil & Tech suite shared helpers (CC:Tweaked)
  Titan-Version: 1.0.0

  DEX5 monitor palette, peripheral discovery, fluid/inventory helpers,
  pump hysteresis, rednet alerts, config I/O.
]]

local oiltech = {
  VERSION = "1.0.0",
  PROTO_ALERT = "oiltech_alert",
  PROTO_PUMP = "oiltech_pump",
  PROTO_DASH = "oiltech_dashboard",
  PROTO_ORDER = "oiltech_orders",
}

local SIDES = {
  left = true, right = true, front = true, back = true, top = true, bottom = true,
}

--------------------------------------------------------------------------------
-- Time
--------------------------------------------------------------------------------
function oiltech.nowMs()
  if type(os.epoch) == "function" then return os.epoch("utc") end
  return math.floor(os.clock() * 1000)
end

--------------------------------------------------------------------------------
-- Config
--------------------------------------------------------------------------------
function oiltech.loadCfg(path, defaults)
  local cfg = {}
  if type(defaults) == "table" then
    for k, v in pairs(defaults) do
      if type(v) == "table" then
        local copy = {}
        for kk, vv in pairs(v) do copy[kk] = vv end
        cfg[k] = copy
      else
        cfg[k] = v
      end
    end
  end
  if not path or not fs.exists(path) then return cfg end
  local f = fs.open(path, "r")
  if not f then return cfg end
  local ok, data = pcall(textutils.unserialize, f.readAll())
  f.close()
  if ok and type(data) == "table" then
    for k, v in pairs(data) do cfg[k] = v end
  end
  return cfg
end

function oiltech.saveCfg(path, cfg)
  local f = fs.open(path, "w")
  if f then f.write(textutils.serialize(cfg)); f.close(); return true end
  return false
end

--------------------------------------------------------------------------------
-- DEX5 palette (sky blue, purple, pink on near-black)
--------------------------------------------------------------------------------
local paletteBackup = nil

local DEX5 = {
  bg = { 0.02, 0.02, 0.06 },
  sky = { 0.35, 0.75, 1.0 },
  purple = { 0.55, 0.25, 0.85 },
  pink = { 1.0, 0.45, 0.75 },
  muted = { 0.55, 0.55, 0.65 },
}

function oiltech.DEX5_COLORS()
  return {
    bg = colors.black,
    sky = colors.lightBlue,
    purple = colors.purple,
    pink = colors.magenta,
    text = colors.white,
    muted = colors.lightGray,
    ok = colors.lime,
    warn = colors.yellow,
    bad = colors.red,
    accentFg = colors.white,
  }
end

function oiltech.applyDex5(out)
  out = out or term.current()
  if not (out and out.isColor and out.isColor()) then return false end
  if not (term.setPaletteColour or (out.setPaletteColour)) then return false end
  paletteBackup = paletteBackup or {}
  local function set(idx, rgb)
    local prev = { out.getPaletteColour(idx) }
    paletteBackup[idx] = prev
    if out.setPaletteColour then
      out.setPaletteColour(idx, rgb[1], rgb[2], rgb[3])
    else
      term.setPaletteColour(idx, rgb[1], rgb[2], rgb[3])
    end
  end
  set(colors.black, DEX5.bg)
  set(colors.lightBlue, DEX5.sky)
  set(colors.purple, DEX5.purple)
  set(colors.magenta, DEX5.pink)
  set(colors.gray, DEX5.muted)
  return true
end

function oiltech.restorePalette(out)
  out = out or term.current()
  if not paletteBackup then return end
  for idx, rgb in pairs(paletteBackup) do
    if out.setPaletteColour then
      out.setPaletteColour(idx, rgb[1], rgb[2], rgb[3])
    elseif term.setPaletteColour then
      term.setPaletteColour(idx, rgb[1], rgb[2], rgb[3])
    end
  end
  paletteBackup = nil
end

--------------------------------------------------------------------------------
-- Rednet allowlist + alerts
--------------------------------------------------------------------------------
function oiltech.allowSet(cfg)
  local set = {}
  if type(cfg) == "table" then
    if type(cfg.allowedSenders) == "table" then
      for _, id in ipairs(cfg.allowedSenders) do
        id = tonumber(id)
        if id then set[id] = true end
      end
    elseif type(cfg.alertAllowSenders) == "table" then
      for _, id in ipairs(cfg.alertAllowSenders) do
        id = tonumber(id)
        if id then set[id] = true end
      end
    end
  end
  return set
end

function oiltech.isAllowedSender(cfg, senderId)
  senderId = tonumber(senderId)
  if not senderId then return false end
  local allow = oiltech.allowSet(cfg)
  if next(allow) == nil then return false end
  return allow[senderId] == true
end

function oiltech.ensureWireless()
  local modem = peripheral.find("modem", function(_, wrap)
    return wrap and wrap.isWireless and wrap.isWireless()
  end)
  if not modem then return false end
  if not modem.isOpen(rednet.CHANNEL_DNS) then
    pcall(function() modem.open(rednet.CHANNEL_DNS) end)
  end
  if rednet and rednet.open then pcall(rednet.open) end
  return true
end

function oiltech.sendAlert(cfg, kind, message, extra)
  if not oiltech.ensureWireless() then return false end
  local payload = {
    type = "alert",
    kind = tostring(kind or "info"),
    message = tostring(message or ""),
    from = os.getComputerID(),
    label = os.getComputerLabel() or ("#" .. os.getComputerID()),
    t = oiltech.nowMs(),
    extra = extra,
  }
  local receivers = {}
  if type(cfg) == "table" and type(cfg.alertReceivers) == "table" then
    receivers = cfg.alertReceivers
  end
  if #receivers == 0 then
    rednet.broadcast(payload, oiltech.PROTO_ALERT)
    return true
  end
  for _, rid in ipairs(receivers) do
    rid = tonumber(rid)
    if rid then rednet.send(rid, payload, oiltech.PROTO_ALERT) end
  end
  return true
end

--------------------------------------------------------------------------------
-- Peripheral discovery
--------------------------------------------------------------------------------
function oiltech.isSide(name)
  return SIDES[tostring(name or ""):lower()] == true
end

function oiltech.wrap(name)
  if not name or not peripheral.isPresent(name) then return nil end
  return peripheral.wrap(name)
end

function oiltech.isInventory(name)
  if not name or not peripheral.isPresent(name) then return false end
  if peripheral.hasType and peripheral.hasType(name, "inventory") then return true end
  local w = peripheral.wrap(name)
  return w and type(w.list) == "function"
end

function oiltech.isFluidStorage(name)
  if not name or not peripheral.isPresent(name) then return false end
  if peripheral.hasType and peripheral.hasType(name, "fluid_storage") then return true end
  local w = peripheral.wrap(name)
  if not w then return false end
  return type(w.tanks) == "function"
      or (type(w.getTankLevel) == "function" and type(w.getTankCapacity) == "function")
end

--- cccbridge / AP-style integrator: setOutput on a face; guarded elsewhere.
function oiltech.isIntegrator(name)
  if not name or not peripheral.isPresent(name) then return false end
  local t = tostring(peripheral.getType(name) or ""):lower()
  if t:find("redstoneintegrator", 1, true) or t == "redstone_integrator" then return true end
  if peripheral.hasType then
    if peripheral.hasType(name, "redstoneIntegrator") or peripheral.hasType(name, "redstone_integrator") then
      return true
    end
  end
  local w = peripheral.wrap(name)
  return w and type(w.setOutput) == "function" and type(w.list) ~= "function"
end

function oiltech.collectNames(pred)
  local out, seen = {}, {}
  local function add(n)
    if n and not seen[n] and pred(n) then
      seen[n] = true
      out[#out + 1] = n
    end
  end
  for side in pairs(SIDES) do
    if peripheral.isPresent(side) then add(side) end
  end
  for _, name in ipairs(peripheral.getNames()) do add(name) end
  for _, sideName in ipairs(peripheral.getNames()) do
    if peripheral.getType(sideName) == "modem" then
      local m = peripheral.wrap(sideName)
      if m and type(m.getNamesRemote) == "function" then
        for _, n in ipairs(m.getNamesRemote() or {}) do add(n) end
      end
    end
  end
  table.sort(out)
  return out
end

function oiltech.findMonitor()
  for _, name in ipairs(peripheral.getNames()) do
    if peripheral.getType(name) == "monitor" then
      return peripheral.wrap(name), name
    end
  end
  for _, sideName in ipairs(peripheral.getNames()) do
    if peripheral.getType(sideName) == "modem" then
      local m = peripheral.wrap(sideName)
      if m and m.isWireless and not m.isWireless() and type(m.getNamesRemote) == "function" then
        if not m.isOpen(65535) then pcall(m.open, 65535) end
        for _, remoteName in ipairs(m.getNamesRemote() or {}) do
          if peripheral.getType(remoteName) == "monitor" then
            return peripheral.wrap(remoteName), remoteName
          end
        end
      end
    end
  end
  return nil, nil
end

--------------------------------------------------------------------------------
-- Fluid levels (Create / cccbridge fluid_storage)
--------------------------------------------------------------------------------
function oiltech.readFluidTank(peripheralName, tankKey)
  local w = oiltech.wrap(peripheralName)
  if not w then return nil, "missing" end
  local amount, capacity = 0, 0
  local fluidName = nil

  local okT, tanks = pcall(function() return w.tanks() end)
  if okT and type(tanks) == "table" and #tanks > 0 then
    for i, entry in ipairs(tanks) do
      local use = true
      if tankKey ~= nil and tankKey ~= "" then
        local key = tostring(tankKey)
        if type(entry) == "table" then
          local nm = entry.name or entry.label or tostring(i)
          use = (tostring(nm) == key) or (tostring(i) == key)
        else
          use = (tostring(i) == key)
        end
      end
      if use then
        if type(entry) == "table" then
          amount = amount + (tonumber(entry.amount) or 0)
          capacity = capacity + (tonumber(entry.capacity) or 0)
          fluidName = fluidName or entry.name or entry.label
        else
          local lvl = 0
          local cap = 0
          if w.getTankLevel then lvl = tonumber(w.getTankLevel(i)) or 0 end
          if w.getTankCapacity then cap = tonumber(w.getTankCapacity(i)) or 0 end
          amount = amount + lvl
          capacity = capacity + cap
        end
        if tankKey ~= nil and tankKey ~= "" then break end
      end
    end
  elseif w.getTankLevel and w.getTankCapacity then
    local idx = tonumber(tankKey) or 1
    amount = tonumber(w.getTankLevel(idx)) or 0
    capacity = tonumber(w.getTankCapacity(idx)) or 0
  else
    return nil, "no fluid API"
  end

  if capacity <= 0 then capacity = 1 end
  local pct = math.max(0, math.min(100, (amount / capacity) * 100))
  return {
    amount = amount, capacity = capacity, pct = pct, fluid = fluidName,
  }
end

function oiltech.pushSample(samples, amount, maxN, now)
  now = now or oiltech.nowMs()
  samples[#samples + 1] = { t = now, amount = amount }
  while #samples > (maxN or 120) do table.remove(samples, 1) end
  local cutoff = now - (samples.windowMs or 60000)
  while #samples > 2 and samples[1].t < cutoff do table.remove(samples, 1) end
end

function oiltech.flowPerMinute(samples, now)
  now = now or oiltech.nowMs()
  if type(samples) ~= "table" or #samples < 2 then return 0 end
  local first, last = samples[1], samples[#samples]
  local dt = (last.t - first.t) / 1000
  if dt < 0.5 then return 0 end
  return ((last.amount - first.amount) / dt) * 60
end

--------------------------------------------------------------------------------
-- Inventory helpers
--------------------------------------------------------------------------------
function oiltech.inventoryCount(peripheralName, matchFn)
  local w = oiltech.wrap(peripheralName)
  if not w or not w.list then return 0 end
  local total = 0
  local ok, list = pcall(w.list)
  if not ok or type(list) ~= "table" then return 0 end
  for _, slot in pairs(list) do
    if type(slot) == "table" then
      if not matchFn or matchFn(slot) then
        total = total + (tonumber(slot.count) or 0)
      end
    end
  end
  return total
end

function oiltech.normalizeId(name)
  name = tostring(name or ""):lower()
  if name:find(":", 1, true) then return name end
  return "minecraft:" .. name
end

function oiltech.fuzzyItemMatch(query, slot)
  if not slot or not slot.name then return false end
  local q = tostring(query or ""):lower()
  if q == "" then return false end
  local id = tostring(slot.name):lower()
  local disp = slot.displayName and tostring(slot.displayName):lower() or id
  if id:find(q, 1, true) or disp:find(q, 1, true) then return true end
  local short = id:match(":(.+)$") or id
  if short:find(q, 1, true) then return true end
  return false
end

function oiltech.parseRequestLine(line)
  line = tostring(line or ""):match("^%s*(.-)%s*$") or ""
  if line == "" then return nil end
  local n, rest = line:match("^(%d+)%s+(.+)$")
  if n then
    return math.max(1, math.floor(tonumber(n) or 1)), rest
  end
  return 1, line
end

--------------------------------------------------------------------------------
-- Pump hysteresis (true = pump ON / energize)
--------------------------------------------------------------------------------
function oiltech.pumpHysteresis(pct, onBelow, offAbove, latchedOn)
  pct = tonumber(pct) or 0
  onBelow = tonumber(onBelow) or 20
  offAbove = tonumber(offAbove) or 60
  if onBelow > offAbove then onBelow, offAbove = offAbove, onBelow end
  if pct <= onBelow then return true, true end
  if pct >= offAbove then return false, false end
  return latchedOn == true, latchedOn == true
end

--------------------------------------------------------------------------------
-- Redstone output (local face + integrator via pcall)
--------------------------------------------------------------------------------
function oiltech.setPumpOutput(rule, on, invert)
  on = not not on
  if invert then on = not on end
  local any = false
  if rule.rsSide and SIDES[rule.rsSide] then
    redstone.setOutput(rule.rsSide, on)
    any = true
  end
  if rule.integrator and rule.integrator ~= "" then
    local w = oiltech.wrap(rule.integrator)
    if w then
      local side = rule.integratorSide or "front"
      -- cccbridge / AP: setOutput(face, bool). Assumption documented in README.
      local ok = pcall(function()
        if w.setOutput then w.setOutput(side, on) end
      end)
      if ok then any = true end
    end
  end
  return any
end

function oiltech.failSafePumpsOff(rules)
  if type(rules) ~= "table" then return end
  for _, rule in ipairs(rules) do
    oiltech.setPumpOutput(rule, false, rule.invert)
  end
end

--------------------------------------------------------------------------------
-- Simple UI helpers
--------------------------------------------------------------------------------
function oiltech.fill(out, x, y, w, h, fg, bg)
  if not out then return end
  if out.setTextColor and fg then out.setTextColor(fg) end
  if out.setBackgroundColor and bg then out.setBackgroundColor(bg) end
  for row = y, y + h - 1 do
    out.setCursorPos(x, row)
    out.write((" "):rep(math.max(0, w)))
  end
end

function oiltech.textAt(out, x, y, text, fg, bg)
  if not out then return end
  if out.setTextColor and fg then out.setTextColor(fg) end
  if out.setBackgroundColor and bg then out.setBackgroundColor(bg) end
  out.setCursorPos(x, y)
  out.write(tostring(text or ""))
end

return oiltech