--[[
  lib/oiltech.lua  -  Oil & Tech suite shared helpers (CC:Tweaked)
  Titan-Version: 1.0.2

  DEX5 monitor palette, peripheral discovery, fluid/inventory helpers,
  pump hysteresis, rednet alerts, config I/O.
]]

local oiltech = {
  VERSION = "1.0.2",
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
  return oiltech.atomicSerializeWrite(path, cfg)
end

--------------------------------------------------------------------------------
-- Atomic disk I/O
--------------------------------------------------------------------------------
function oiltech.atomicSerializeWrite(path, data)
  local ok, payload = pcall(textutils.serialize, data)
  if not ok then return false end
  return oiltech.atomicWrite(path, payload)
end

local function atomicWritePhase(n, path)
  local h = _G.OILTECH_ATOMIC_AFTER_PHASE
  if type(h) == "function" and h(n, path) == false then return false end
  return true
end

function oiltech.atomicWrite(path, content)
  local tmp = path .. ".tmp"
  local bak = path .. ".bak"
  local f = fs.open(tmp, "w")
  if not f then return false end
  f.write(content)
  f.close()
  if not atomicWritePhase(1, path) then return false end
  if fs.exists(path) then
    if fs.exists(bak) then fs.delete(bak) end
    pcall(fs.move, path, bak)
  end
  if not atomicWritePhase(2, path) then return false end
  if not fs.exists(tmp) then return false end
  fs.move(tmp, path)
  if not atomicWritePhase(3, path) then return false end
  if fs.exists(bak) then fs.delete(bak) end
  if not atomicWritePhase(4, path) then return false end
  return fs.exists(path)
end

local function tryLoadFile(p)
  if not fs.exists(p) then return nil end
  local f = fs.open(p, "r")
  if not f then return nil end
  local raw = f.readAll()
  f.close()
  local ok, data = pcall(textutils.unserialize, raw)
  if ok and type(data) == "table" then return data end
  return nil
end

function oiltech.atomicLoadSerialized(path)
  local data = tryLoadFile(path)
  if data then return data end
  local tmp, bak = path .. ".tmp", path .. ".bak"
  data = tryLoadFile(tmp)
  if data then
    if fs.exists(path) then fs.delete(path) end
    fs.move(tmp, path)
    return data
  end
  data = tryLoadFile(bak)
  if data then
    if fs.exists(path) then fs.delete(path) end
    fs.move(bak, path)
    return data
  end
  if fs.exists(path) then
    local corrupt = path .. ".corrupt." .. tostring(oiltech.nowMs())
    pcall(fs.move, path, corrupt)
  end
  return nil, "corrupt"
end

function oiltech.normalizeOrderRow(o)
  if type(o) ~= "table" then return nil end
  return {
    id = tonumber(o.id) or 0,
    customer = tostring(o.customer or "?"),
    item = tostring(o.item or "?"),
    qty = math.max(0, math.floor(tonumber(o.qty) or 0)),
    price = tonumber(o.price) or 0,
    paid = not not o.paid,
    due = tonumber(o.due) or 0,
    date = tostring(o.date or ""),
    status = tostring(o.status or "open"),
  }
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
---@param opts table|nil capacity / tankCount / capacities[] (mB, primary for CC fluid_storage)
function oiltech.readFluidTank(peripheralName, tankKey, opts)
  opts = opts or {}
  if not peripheralName or not peripheral.isPresent(peripheralName) then
    return nil, "missing"
  end
  local w = peripheral.wrap(peripheralName)
  if not w then return nil, "missing" end

  local function capForIdx(idx)
    idx = tonumber(idx) or 1
    if type(opts.capacities) == "table" and tonumber(opts.capacities[idx]) then
      return tonumber(opts.capacities[idx])
    end
    if tonumber(opts.capacity) and tonumber(opts.capacity) > 0 then
      return tonumber(opts.capacity)
    end
    if w.getTankCapacity then
      local ok, c = pcall(function() return w.getTankCapacity(idx) end)
      c = tonumber(c)
      if ok and c and c > 0 then return c end
    end
    return nil
  end

  local function amountFromEntry(entry)
    if type(entry) == "table" then return tonumber(entry.amount) or 0 end
    return 0
  end

  local amount, capacity, fluidName = 0, 0, nil
  local okT, tanks = pcall(function() return w.tanks() end)
  if not okT or type(tanks) ~= "table" then
    if w.getTankLevel then
      local idx = tonumber(tankKey) or 1
      amount = tonumber(w.getTankLevel(idx)) or 0
      local cap = capForIdx(idx)
      if not cap then return nil, "capacity_required" end
      capacity = cap
    else
      return nil, "no fluid API"
    end
  else
    local tankCount = tonumber(opts.tankCount) or 0
    if tankCount <= 0 and type(opts.capacities) == "table" then
      tankCount = #opts.capacities
    end
    local maxIdx = tankCount
    for k, entry in pairs(tanks) do
      if type(k) == "number" and k > maxIdx then maxIdx = k end
      if entry == nil and type(k) == "number" and k > maxIdx then maxIdx = k end
    end
    if maxIdx == 0 then
      for k in pairs(tanks) do
        if type(k) == "number" then maxIdx = math.max(maxIdx, k) end
      end
    end
    if maxIdx == 0 then maxIdx = 1 end

    local function sumTank(idx)
      local entry = tanks[idx]
      local amt = entry and amountFromEntry(entry) or 0
      local cap = capForIdx(idx)
      if not cap then return nil end
      return amt, cap, entry and (entry.name or entry.label)
    end

    if tankKey ~= nil and tankKey ~= "" then
      local idx = tonumber(tankKey)
      if not idx then
        for k, entry in pairs(tanks) do
          if type(entry) == "table" then
            local nm = tostring(entry.name or entry.label or "")
            if nm == tostring(tankKey) or tostring(k) == tostring(tankKey) then
              idx = k; break
            end
          end
        end
      end
      idx = idx or 1
      local amt, cap, nm = sumTank(idx)
      if not cap then return nil, "capacity_required" end
      amount, capacity = amt or 0, cap
      fluidName = nm
    else
      for idx = 1, maxIdx do
        local entry = tanks[idx]
        local amt = entry and amountFromEntry(entry) or 0
        local cap = capForIdx(idx)
        if not cap then return nil, "capacity_required" end
        amount = amount + amt
        capacity = capacity + cap
        if entry and type(entry) == "table" then
          fluidName = fluidName or entry.name or entry.label
        end
      end
      for k, entry in pairs(tanks) do
        if type(k) == "number" and k > maxIdx and entry then
          local cap = capForIdx(k)
          if not cap then return nil, "capacity_required" end
          amount = amount + amountFromEntry(entry)
          capacity = capacity + cap
        end
      end
    end
  end

  if capacity <= 0 then return nil, "capacity_required" end
  local pct = math.max(0, math.min(100, (amount / capacity) * 100))
  return { amount = amount, capacity = capacity, pct = pct, fluid = fluidName }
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
function oiltech.parseTankCapacity(raw)
  local n = tonumber(raw)
  if n == nil or n ~= n or n <= 0 then
    return nil, "capacity must be a positive number"
  end
  return n
end

function oiltech.readFluidTankOpts(ruleOrTank)
  local o = {}
  if type(ruleOrTank) == "table" then
    o.capacity = ruleOrTank.capacity
    o.tankCount = ruleOrTank.tankCount
    o.capacities = ruleOrTank.capacities
  end
  return o
end

function oiltech.parsePercentInput(raw)
  local n = tonumber(raw)
  if n == nil or n ~= n or n < 0 or n > 100 then
    return nil, "threshold must be a number 0-100"
  end
  return n
end

function oiltech.validatePumpThresholds(onBelow, offAbove)
  local ob, err1 = oiltech.parsePercentInput(onBelow)
  if not ob then return false, err1 or "invalid onBelow" end
  local oa, err2 = oiltech.parsePercentInput(offAbove)
  if not oa then return false, err2 or "invalid offAbove" end
  if ob >= oa then
    return false, ("pump thresholds invalid: onBelow (%s) must be < offAbove (%s)"):format(
      tostring(ob), tostring(oa))
  end
  return true, ob, oa
end

function oiltech.applyPumpThreshold(rule, field, raw, otherField)
  local n, err = oiltech.parsePercentInput(raw)
  if not n then return false, err end
  local a, b = n, tonumber(rule[otherField])
  if field == "offAbove" then a, b = tonumber(rule.onBelow), n end
  if field == "onBelow" then a, b = n, tonumber(rule.offAbove) end
  if b and a >= b then
    return false, ("rejected: onBelow (%s) must stay < offAbove (%s)"):format(tostring(a), tostring(b))
  end
  rule[field] = n
  return true
end

function oiltech.pumpHysteresis(pct, onBelow, offAbove, latchedOn)
  pct = tonumber(pct) or 0
  onBelow = tonumber(onBelow) or 20
  offAbove = tonumber(offAbove) or 60
  if pct <= onBelow then return true, true end
  if pct >= offAbove then return false, false end
  return latchedOn == true, latchedOn == true
end

function oiltech.collectItemMatches(sources, output, query, wrapFn, fuzzyFn)
  local hits = {}
  wrapFn = wrapFn or oiltech.wrap
  fuzzyFn = fuzzyFn or oiltech.fuzzyItemMatch
  for _, srcName in ipairs(sources or {}) do
    if srcName ~= output then
      local w = wrapFn(srcName)
      if w and w.list then
        local ok, list = pcall(w.list)
        if ok and type(list) == "table" then
          for slot, item in pairs(list) do
            if fuzzyFn(query, item) then
              hits[#hits + 1] = { src = srcName, slot = slot, count = item.count or 0 }
            end
          end
        end
      end
    end
  end
  return hits
end

function oiltech.fulfillRequest(cfg, query, want)
  want = math.max(1, math.floor(tonumber(want) or 1))
  if not cfg.output or not oiltech.isInventory(cfg.output) then
    return 0, "no output"
  end
  local hits = oiltech.collectItemMatches(cfg.sources, cfg.output, query)
  if #hits == 0 then return 0, "no match" end
  table.sort(hits, function(a, b) return (a.count or 0) > (b.count or 0) end)
  local moved = 0
  for _, h in ipairs(hits) do
    if moved >= want then break end
    local src = oiltech.wrap(h.src)
    moved = moved + oiltech.inventoryPushFromSlot(src, cfg.output, h.slot, want - moved)
  end
  return moved, moved < want and "partial" or "ok"
end

function oiltech.inventoryPushFromSlot(src, toName, fromSlot, limit)
  if not src or type(src.pushItems) ~= "function" then return 0 end
  local ok, n = pcall(function() return src.pushItems(toName, fromSlot, limit) end)
  if ok and type(n) == "number" then return n end
  return 0
end

function oiltech.manhattan(pos)
  pos = pos or {}
  return math.abs(tonumber(pos.x) or 0) + math.abs(tonumber(pos.y) or 0) + math.abs(tonumber(pos.z) or 0)
end

function oiltech.fuelReserveNeeded(pos, margin, moveCost)
  margin = tonumber(margin) or 32
  moveCost = tonumber(moveCost) or 1
  return oiltech.manhattan(pos) * moveCost + margin
end

function oiltech.parseAlertMessage(msg)
  if type(msg) == "table" then
    return {
      kind = tostring(msg.kind or "alert"),
      message = tostring(msg.message or "?"),
      label = msg.label and tostring(msg.label) or nil,
    }
  end
  if type(msg) == "string" then
    return { kind = "alert", message = msg, label = nil }
  end
  return nil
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