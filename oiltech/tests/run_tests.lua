#!/usr/bin/env lua5.2
--[[ oiltech/tests/run_tests.lua — host tests with cc_shim ]]

local shim = dofile("oiltech/tests/cc_shim.lua")
local World = dofile("oiltech/tests/quarry_world.lua")
local passed, failed = 0, 0

local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    print("[ok] " .. name)
  else
    failed = failed + 1
    print("[FAIL] " .. name .. ": " .. tostring(err))
  end
end

local function deepCopy(v, seen)
  if type(v) ~= "table" then return v end
  seen = seen or {}
  if seen[v] then return seen[v] end
  local o = {}
  seen[v] = o
  for k, val in pairs(v) do o[k] = deepCopy(val, seen) end
  return o
end

local function dugKeySet(world)
  local s = {}
  for k in pairs(world.dug) do s[k] = true end
  return s
end

local function sameDug(a, b)
  for k in pairs(a) do if not b[k] then return false end end
  for k in pairs(b) do if not a[k] then return false end end
  return true
end

local function quarryWorldOpts(opts, w, l, d)
  local wo = {
    fuel = opts.fuel or 8000,
    fuelInChest = opts.fuelInChest or 200,
    fillMaterial = opts.fillMaterial or "minecraft:stone",
    bedrockLayer = opts.bedrockLayer,
    gravelCell = opts.gravelCell,
    gravelStack = opts.gravelStack,
    startCoalSlot = opts.startCoalSlot,
    startCoalCount = opts.startCoalCount,
  }
  if opts.fillQuarry == false then wo.skipFill = true end
  return wo
end

local function runQuarrySim(w, l, d, opts)
  opts = opts or {}
  local quarry = shim.loadQuarry()
  local ot = shim.loadOiltech()
  local world
  if opts.fillQuarry == false then
    world = World.new(opts)
  else
    world = World.buildForQuarry(w, l, d, quarryWorldOpts(opts, w, l, d))
  end

  local job = deepCopy(opts.job or quarry.newJob(w, l, d))
  job.width, job.length, job.depth = w, l, d
  job.status = job.status or "running"
  job.pose = job.pose or { x = 0, y = 0, z = 0, f = 0 }
  job.coverage = job.coverage or {}
  if opts.preDug then
    for key in pairs(opts.preDug) do
      world.dug[key] = true
      job.coverage[key] = true
      local cx, cz, layer = key:match("^(%d+),(%d+),(%d+)$")
      if cx then world:set(tonumber(cx), tonumber(layer) + 1, 1 + tonumber(cz), "air") end
    end
  end
  if job.coverage then
    for k in pairs(job.coverage) do world.dug[k] = true end
  end
  local turtle = world:createTurtle(job.pose, job)
  local snapshots = opts.snapshots
  local alerts = {}

  local ctx = {
    job = job,
    turtle = turtle,
    world = world,
    oiltech = ot,
    homeMargin = opts.homeMargin or 40,
    canBreak = function(name)
      return not tostring(name or ""):find("bedrock", 1, true)
    end,
    fuelLevel = function() return world.fuel end,
    needsService = opts.needsService or function()
      if opts.noService then return false end
      local reserve = ot.fuelReserveNeeded(job.pose, opts.homeMargin or 40, 1)
      return world.fuel <= reserve
    end,
    onJournal = function(phase, j)
      if opts.killCollect then
        opts.killCollect[#opts.killCollect + 1] = {
          tag = "journal_" .. phase, job = deepCopy(j), dug = dugKeySet(world), fuel = world.fuel,
        }
      end
      if opts.onJournal then opts.onJournal(phase, j) end
    end,
    onSave = function(j)
      if snapshots then
        snapshots[j.stepIndex or 0] = { job = deepCopy(j), dug = dugKeySet(world) }
      end
      if opts.killCollect then
        opts.killCollect[#opts.killCollect + 1] = {
          tag = "save", job = deepCopy(j), dug = dugKeySet(world), fuel = world.fuel,
        }
      end
      if opts.onSaveHook then opts.onSaveHook(j) end
    end,
    onCellDug = function(cx, cz, layer)
      world:markDug(cx, cz, layer, job)
    end,
    onStop = function(reason, alertKind)
      alerts[#alerts + 1] = { reason = reason, kind = alertKind }
    end,
    gpsFacing = opts.gpsFacing,
  }

  local status, steps = quarry.runToCompletion(ctx, opts.maxSteps or 500000)
  return status, steps, world, job, alerts
end

--------------------------------------------------------------------------------
-- Fluid / pump / I/O
--------------------------------------------------------------------------------

test("readFluidTank: capacity from getTankCapacity", function()
  shim.reset()
  local ot = shim.loadOiltech()
  shim.setPeripheral("tank_a", {
    tanks = function() return { { name = "oil", amount = 250 } } end,
    getTankCapacity = function(i) return 1000 end,
  })
  local st, err = ot.readFluidTank("tank_a")
  assert(err == nil and st and st.pct == 25, "pct=" .. tostring(st and st.pct))
end)

test("readFluidTank: sparse empty+full tanks", function()
  local ot = shim.loadOiltech()
  shim.setPeripheral("tank_sparse", {
    tanks = function() return { [1] = { name = "oil", amount = 4000 } } end,
  })
  local st, err = ot.readFluidTank("tank_sparse", nil, { capacity = 8000, tankCount = 2 })
  assert(err == nil and st, err)
  assert(st.amount == 4000 and st.capacity == 16000, ("amt=%s cap=%s"):format(st.amount, st.capacity))
  assert(math.abs(st.pct - 25) < 0.01, "pct=" .. st.pct)
end)

test("readFluidTank: 8000/empty/8000 per tank and total", function()
  local ot = shim.loadOiltech()
  shim.setPeripheral("tank_tri", {
    tanks = function()
      return {
        [1] = { name = "a", amount = 8000 },
        [3] = { name = "b", amount = 8000 },
      }
    end,
  })
  local st, err = ot.readFluidTank("tank_tri", nil, {
    tankCount = 3,
    capacities = { 8000, 8000, 8000 },
  })
  assert(err == nil and st, err)
  assert(st.amount == 16000 and st.capacity == 24000, tostring(st.amount) .. "/" .. tostring(st.capacity))
  assert(math.abs(st.pct - (16000 / 24000 * 100)) < 0.1)
  local t1, e1 = ot.readFluidTank("tank_tri", 1, { capacities = { 8000, 8000, 8000 } })
  assert(e1 == nil and t1 and t1.pct == 100)
  local t2, e2 = ot.readFluidTank("tank_tri", 2, { capacities = { 8000, 8000, 8000 } })
  assert(e2 == nil and t2 and t2.amount == 0 and t2.pct == 0)
end)

test("readFluidTank: empty tanks() => 0%", function()
  local ot = shim.loadOiltech()
  shim.setPeripheral("tank_b", {
    tanks = function() return {} end,
    getTankCapacity = function() return 5000 end,
  })
  local st, err = ot.readFluidTank("tank_b", nil, { capacity = 5000, tankCount = 1 })
  assert(err == nil and st and st.pct == 0 and st.amount == 0)
end)

test("pump hysteresis ON at 0% empty tank", function()
  local ot = shim.loadOiltech()
  local on = ot.pumpHysteresis(0, 20, 60, false)
  assert(on == true, "expected pump on")
end)

test("inventoryPushFromSlot argument order", function()
  local ot = shim.loadOiltech()
  local log = {}
  local src = {
    pushItems = function(toName, fromSlot, limit)
      log[#log+1] = { toName, fromSlot, limit }
      return math.min(limit, 10)
    end,
  }
  local n = ot.inventoryPushFromSlot(src, "chest_out", 3, 64)
  assert(n == 10)
  assert(log[1][1] == "chest_out" and log[1][2] == 3 and log[1][3] == 64)
end)

test("fulfillRequest partial fill count", function()
  local ot = shim.loadOiltech()
  shim.setPeripheral("out", { list = function() return {} end }, "inventory")
  shim.setPeripheral("src", {
    list = function() return { [1] = { name = "minecraft:plastic", count = 5 } } end,
    pushItems = function(to, slot, lim) return math.min(5, lim) end,
  }, "inventory")
  peripheral.hasType = function(n, t) return t == "inventory" end
  local moved, status = ot.fulfillRequest({ output = "out", sources = { "src" } }, "plastic", 64)
  assert(moved == 5 and status == "partial")
end)

test("validatePumpThresholds rejects on>=off", function()
  local ot = shim.loadOiltech()
  local ok, msg = ot.validatePumpThresholds(60, 20)
  assert(not ok and msg:find("onBelow"))
end)

test("applyPumpThreshold rejects invalid percent", function()
  local ot = shim.loadOiltech()
  local r = { onBelow = 20, offAbove = 60 }
  local ok, err = ot.applyPumpThreshold(r, "onBelow", "150", "offAbove")
  assert(not ok and err:find("0-100"))
end)

test("atomic write completes", function()
  shim.reset()
  local ot = shim.loadOiltech()
  local path = "test_atomic.cfg"
  fs.delete(path); fs.delete(path .. ".tmp"); fs.delete(path .. ".bak")
  assert(ot.atomicSerializeWrite(path, { a = 1 }))
  assert(fs.exists(path))
  local data = ot.atomicLoadSerialized(path)
  assert(type(data) == "table" and data.a == 1)
  fs.delete(path)
end)

test("atomic crash after each phase recovers", function()
  shim.reset()
  local ot = shim.loadOiltech()
  local path = "test_crash.cfg"
  local payload = { order = 42 }

  fs.delete(path); fs.delete(path .. ".tmp"); fs.delete(path .. ".bak")
  ot.atomicSerializeWrite(path, { old = true })
  for phase = 1, 4 do
    _G.OILTECH_ATOMIC_AFTER_PHASE = function(p) return p ~= phase end
    assert(ot.atomicSerializeWrite(path, payload) == false)
    local data = ot.atomicLoadSerialized(path)
    assert(type(data) == "table", "phase " .. phase)
    assert(data.order == 42 or data.old == true, "phase " .. phase)
  end
  _G.OILTECH_ATOMIC_AFTER_PHASE = nil
  assert(ot.atomicSerializeWrite(path, payload))
  local final = ot.atomicLoadSerialized(path)
  assert(final.order == 42)
  fs.delete(path); fs.delete(path .. ".tmp"); fs.delete(path .. ".bak")
end)

test("corrupt file is backed up not loaded", function()
  shim.reset()
  local ot = shim.loadOiltech()
  local path = "test_corrupt.cfg"
  local f = fs.open(path, "w")
  f.write("not valid {{{")
  f.close()
  local data = ot.atomicLoadSerialized(path)
  assert(data == nil)
end)

--------------------------------------------------------------------------------
-- Quarry pose helpers
--------------------------------------------------------------------------------

test("quarry poseForward updates position", function()
  local q = shim.loadQuarry()
  local pose = { x = 0, y = 0, z = 0, f = 0 }
  local t = { forward = function() return true end }
  assert(q.poseForward(nil, t, pose) and pose.z == 1)
end)

test("quarry poseTurnLeft updates facing nil ctx", function()
  local q = shim.loadQuarry()
  local pose = { x = 0, y = 0, z = 0, f = 0 }
  local t = { turnLeft = function() return true end }
  assert(q.poseTurnLeft(nil, t, pose) and pose.f == 3)
end)

test("readFluidTank: full plus trailing empty tank 50%", function()
  local ot = shim.loadOiltech()
  shim.setPeripheral("tank_trail", {
    tanks = function() return { [1] = { name = "oil", amount = 8000 } } end,
  })
  local st, err = ot.readFluidTank("tank_trail", nil, { capacity = 8000, tankCount = 2 })
  assert(err == nil and st and st.pct == 50, "pct=" .. tostring(st and st.pct))
end)

test("parseTankCapacity rejects invalid", function()
  local ot = shim.loadOiltech()
  assert(not ot.parseTankCapacity("abc"))
  assert(not ot.parseTankCapacity(-5))
  assert(not ot.parseTankCapacity(0))
  local n = ot.parseTankCapacity(5000)
  assert(n == 5000)
end)

test("digDownChecked reads inspectDown bedrock", function()
  local q = shim.loadQuarry()
  local t = {
    detectDown = function() return true end,
    inspectDown = function() return true, { name = "minecraft:bedrock" } end,
    digDown = function() error("should not dig bedrock") end,
  }
  local ok, reason = q.digDownChecked(t, {}, function() return false end)
  assert(not ok and reason == "bedrock")
end)

--------------------------------------------------------------------------------
-- Quarry world simulator integration
--------------------------------------------------------------------------------

local function quarryAtHome(job)
  local p = job.pose
  return p.x == 0 and p.y == 0 and p.z == 0 and p.f == 0
end

test("quarry 3x3x2 digs 18 cells complete at home", function()
  local status, _, world, job, alerts = runQuarrySim(3, 3, 2, { fuel = 50000, noService = true })
  assert(status == "complete", "status=" .. tostring(status))
  assert(world:dugCount() == 18, "dug=" .. world:dugCount())
  assert(job.pose.x == 0 and job.pose.y == 0 and job.pose.z == 0 and job.pose.f == 0, "pose")
  assert(#world.dumped > 0, "expected dump")
  for _, f in ipairs(world.dumped) do assert(f == 2, "dump must be behind (f=2) got " .. tostring(f)) end
  local kind
  for _, a in ipairs(alerts) do if a.kind then kind = a.kind end end
  assert(kind == "quarry_done")
end)

test("quarry low fuel services and resumes same dug set", function()
  local _, _, worldFull = runQuarrySim(3, 3, 2, { fuel = 50000, noService = true })
  local baseline = dugKeySet(worldFull)

  local status, _, worldLow, _, alerts = runQuarrySim(3, 3, 2, {
    fuel = 30,
    homeMargin = 5000,
    maxSteps = 500000,
  })
  assert(status == "complete", status)
  assert(worldLow:dugCount() == 18)
  assert(sameDug(baseline, dugKeySet(worldLow)))
  local sawService
  for _, a in ipairs(alerts) do if a.reason and a.reason ~= "complete" then sawService = true end end
  assert(worldLow.fuelChest.coal < 200, "expected refuel from chest")
end)

test("quarry bedrock stops without complete", function()
  local status, _, world, job, alerts = runQuarrySim(2, 2, 2, {
    bedrockLayer = 1,
    fuel = 50000,
    noService = true,
  })
  assert(status == "bedrock", "status=" .. tostring(status))
  assert(world:dugCount() < 8, "should not finish full volume")
  local complete = false
  for _, a in ipairs(alerts) do if a.kind == "quarry_done" then complete = true end end
  assert(not complete)
  assert(job.status == "bedrock")
end)

test("quarry gravel column cleared", function()
  local status, _, world = runQuarrySim(2, 2, 1, {
    fuel = 20000,
    noService = true,
    gravelCell = { cx = 0, cz = 0, layer = 0 },
    gravelStack = 4,
  })
  assert(status == "complete", status)
  local function columnClear(x, z)
    for y = 1, 6 do if world:get(x, y, z) then return false end end
    return true
  end
  assert(columnClear(0, 1), "gravel column not cleared")
end)

test("quarry fuel start 40 and 60 complete 2x2x1", function()
  for _, fuel in ipairs({ 40, 60 }) do
    local st, _, _, job = runQuarrySim(2, 2, 1, { fuel = fuel, homeMargin = 12, fuelInChest = 128 })
    assert(st == "complete", "fuel=" .. fuel .. " got " .. tostring(st))
    assert(quarryAtHome(job))
  end
end)

test("quarry 64 coal slot refuel completes", function()
  local st, _, world, job = runQuarrySim(2, 2, 1, {
    fuel = 5, homeMargin = 20, fuelInChest = 0,
    startCoalSlot = 16, startCoalCount = 64,
  })
  assert(st == "complete", st)
  assert(quarryAtHome(job))
end)

test("quarry out of fuel reports position", function()
  local quarry = shim.loadQuarry()
  local world = World.buildForQuarry(2, 2, 1, { fuel = 3, fuelInChest = 0 })
  local job = quarry.newJob(2, 2, 1)
  job.pose = { x = 4, y = 0, z = 2, f = 0 }
  local turtle = world:createTurtle(job.pose, job)
  local ot = shim.loadOiltech()
  local reason
  quarry.runToCompletion({
    job = job, turtle = turtle, world = world, oiltech = ot, homeMargin = 40,
    fuelLevel = function() return world.fuel end,
    canBreak = function() return true end,
    needsService = function()
      local reserve = ot.fuelReserveNeeded(job.pose, 40, 1)
      return world.fuel <= reserve
    end,
    onStop = function(r) reason = r end,
  }, 200)
  assert(reason and reason:find("out of fuel", 1, true), reason)
end)

test("quarry 3x3x2 kill-point resume", function()
  local quarry = shim.loadQuarry()
  local refDug
  do
    local st, _, w = runQuarrySim(3, 3, 2, { fuel = 90000, noService = true })
    assert(st == "complete")
    refDug = dugKeySet(w)
  end

  local killCollect = {}
  runQuarrySim(3, 3, 2, { fuel = 90000, noService = true, killCollect = killCollect })
  local correct, uncertain, resumeFail, falseComplete = 0, 0, 0, 0

  for i, kp in ipairs(killCollect) do
    local j = deepCopy(kp.job)
    if j.status ~= "running" then goto next_kp end
    j.status = "running"
    local truthF = j.pose and j.pose.f
    if j.intent and j.intent.poseBefore and kp.tag == "journal_before" then
      truthF = j.intent.poseBefore.f
    end
    local st, _, w, job, alerts = runQuarrySim(3, 3, 2, {
      fuel = kp.fuel or 90000,
      noService = true,
      job = j,
      preDug = kp.dug,
      gpsFacing = function() return truthF end,
    })
    local uncertainStop = false
    for _, a in ipairs(alerts) do
      if a.reason and a.reason:find("position uncertain", 1, true) then uncertainStop = true end
    end
  if st == "complete" then
      if sameDug(refDug, dugKeySet(w)) and quarry.coverageComplete(job) and w.oobDigs == 0
          and quarry.atHomePosition(job.pose) then
        correct = correct + 1
      else
        falseComplete = falseComplete + 1
      end
    elseif uncertainStop or (st and tostring(st):find("position uncertain", 1, true)) then
      uncertain = uncertain + 1
    else
      resumeFail = resumeFail + 1
    end
    ::next_kp::
  end

  print(("kill-point resume 3x3x2: points=%d correct=%d uncertain=%d fail=%d false_complete=%d"):format(
    #killCollect, correct, uncertain, resumeFail, falseComplete))
  assert(falseComplete == 0, "false complete count")
  assert(resumeFail == 0, "resume failures")
end)

print(string.format("done: %d ok, %d fail", passed, failed))
if failed > 0 then error(failed .. " test(s) failed", 0) end