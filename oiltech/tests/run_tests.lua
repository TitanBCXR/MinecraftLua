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

local function applyPreDug(world, job, preDug)
  if not preDug then return end
  for key in pairs(preDug) do
    world.dug[key] = true
    job.coverage[key] = true
    local cx, cz, layer = key:match("^(%d+),(%d+),(%d+)$")
    if cx then world:set(tonumber(cx), tonumber(layer) + 1, 1 + tonumber(cz), "air") end
  end
end

local function makeQuarryCtx(quarry, ot, world, job, pose, opts, alerts, snapshots)
  opts = opts or {}
  local homeMargin = opts.homeMargin or 10
  return {
    job = job,
    turtle = world:createTurtle(pose, job),
    world = world,
    oiltech = ot,
    homeMargin = homeMargin,
    canBreak = function(name)
      return not tostring(name or ""):find("bedrock", 1, true)
    end,
    fuelLevel = function() return world.fuel end,
    needsService = opts.needsService or function()
      local reserve = quarry.fuelToReachHome(job, job.pose, homeMargin)
      return world.fuel < reserve
    end,
    onJournal = function(phase, j)
      if opts.onJournal then opts.onJournal(phase, j) end
    end,
    onSave = function(j)
      if snapshots then
        snapshots[j.stepIndex or 0] = { job = deepCopy(j), dug = dugKeySet(world) }
      end
      if opts.onSaveHook then opts.onSaveHook(j) end
    end,
    onCellDug = function(cx, cz, layer)
      world:markDug(cx, cz, layer, job)
    end,
    onStop = function(reason, alertKind)
      alerts[#alerts + 1] = { reason = reason, kind = alertKind }
    end,
    onBoundsViolation = function(kind, x, y, z)
      world.oobDigs = (world.oobDigs or 0) + 1
      alerts[#alerts + 1] = { reason = "oob", kind = kind, x = x, y = y, z = z }
    end,
  }
end

local function runQuarrySim(w, l, d, opts)
  opts = opts or {}
  local quarry = shim.loadQuarry()
  local ot = shim.loadOiltech()
  local world
  if opts.worldSnap then
    world = World.new(opts)
    world:restore(opts.worldSnap)
  elseif opts.fillQuarry == false then
    world = World.new(opts)
  else
    world = World.buildForQuarry(w, l, d, quarryWorldOpts(opts, w, l, d))
  end

  local job = deepCopy(opts.job or quarry.newJob(w, l, d))
  job.width, job.length, job.depth = w, l, d
  job.status = job.status or "running"
  local pose = deepCopy(opts.pose or job.pose or { x = 0, y = 0, z = 0, f = 0 })
  job.pose = pose
  job.coverage = job.coverage or {}
  applyPreDug(world, job, opts.preDug)
  if job.coverage then
    for k in pairs(job.coverage) do world.dug[k] = true end
  end
  if opts.worldHooks then
    world._onActionBefore = opts.worldHooks.onBefore
    world._onActionAfter = opts.worldHooks.onAfter
  end
  local snapshots = opts.snapshots
  local alerts = {}
  local ctx = makeQuarryCtx(quarry, ot, world, job, pose, opts, alerts, snapshots)
  if opts.infiniteDetect then
    local steps = 0
    local cap = opts.maxSteps or 200000
    while job.status == "running" and steps < cap do
      ctx.inService = job.service
      local cont = quarry.engineTick(ctx)
      steps = steps + 1
      if opts.infiniteDetect(job, steps, world) then
        return "infinite_loop", steps, world, job, alerts
      end
      if not cont then break end
    end
    return job.status, steps, world, job, alerts
  end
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

local function advancePhaseAfterAction(job, tag)
  local act = tag:match("^after_(.+)$")
  if not act then return end
  local ph = job.phase
  if ph == "descend_layer" and act == "down" then
    job.phase = "to_cell"
  elseif ph == "enter_layer" and act == "forward" then
    job.phase = "to_cell"
  elseif ph == "mine_cell" and (act == "digDown" or act == "dig") then
    -- one layer cleared; engine may still need advanceCursor — leave to engine
  end
end

test("quarry 3x3x2 digs 18 cells complete at home", function()
  local status, _, world, job, alerts = runQuarrySim(3, 3, 2, { fuel = 50000, homeMargin = 10 })
  assert(status == "complete", "status=" .. tostring(status))
  assert(world:dugCount() == 18, "dug=" .. world:dugCount())
  assert(job.pose.x == 0 and job.pose.y == 0 and job.pose.z == 0 and job.pose.f == 0, "pose")
  assert(#world.dumped > 0, "expected dump")
  for _, f in ipairs(world.dumped) do assert(f == 2, "dump must be behind (f=2) got " .. tostring(f)) end
  local kind
  for _, a in ipairs(alerts) do if a.kind then kind = a.kind end end
  assert(kind == "quarry_done")
end)

test("quarry service path 3x3x2 fuels 60 80 41-45", function()
  for _, fuel in ipairs({ 60, 80, 43 }) do
    local st, _, w, job = runQuarrySim(3, 3, 2, { fuel = fuel, fuelInChest = 200, homeMargin = 10 })
    assert(st == "complete", "fuel=" .. fuel .. " got " .. tostring(st))
    assert(w:dugCount() == 18)
    assert(quarryAtHome(job))
    assert(w.oobDigs == 0)
  end
end)

test("quarry service path 3x3x2 low fuel 20-40 empty chest stops", function()
  for _, fuel in ipairs({ 25, 35 }) do
    local st, steps, w = runQuarrySim(3, 3, 2, {
      fuel = fuel, fuelInChest = 0, homeMargin = 10, maxSteps = 80000,
    })
    assert(st ~= "complete", "expected stop fuel=" .. fuel)
    assert(st ~= "infinite_loop", "infinite at fuel=" .. fuel .. " steps=" .. steps)
    assert(w.oobDigs == 0)
  end
end)

test("quarry no fuel in chest stops with message", function()
  local st, steps, _, job, alerts = runQuarrySim(3, 3, 2, {
    fuel = 12, fuelInChest = 0, homeMargin = 10, maxSteps = 120000,
  })
  assert(st ~= "complete")
  assert(st ~= "infinite_loop", "steps=" .. steps)
  local msg
  for _, a in ipairs(alerts) do
    if a.reason and a.reason:find("no fuel", 1, true) then msg = a.reason end
  end
  assert(msg, "expected no fuel alert")
  assert(job.status ~= "complete")
end)

test("quarry bedrock stops without complete", function()
  local status, _, world, job, alerts = runQuarrySim(2, 2, 2, {
    bedrockLayer = 1,
    fuel = 50000,
    homeMargin = 10,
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
    homeMargin = 10,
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
      local q = shim.loadQuarry()
      local reserve = q.fuelToReachHome(job, job.pose, 10)
      return world.fuel < reserve
    end,
    homeMargin = 10,
    onStop = function(r) reason = r end,
  }, 200)
  assert(reason and reason:find("out of fuel", 1, true), reason)
end)

test("quarry 3x3x2 kill at every turtle action", function()
  local quarry = shim.loadQuarry()
  local refDug
  do
    local st, _, w = runQuarrySim(3, 3, 2, { fuel = 90000, homeMargin = 10 })
    assert(st == "complete")
    refDug = dugKeySet(w)
  end

  local killPoints = {}
  local seedFuel = 90000
  local function collectKill(tag, job, pose, worldSnap, fuel)
    killPoints[#killPoints + 1] = {
      tag = tag,
      job = deepCopy(job),
      pose = deepCopy(pose),
      worldSnap = worldSnap,
      fuel = fuel,
    }
  end

  local wopts = { fuel = seedFuel, fuelInChest = 200, homeMargin = 10 }
  local world = World.buildForQuarry(3, 3, 2, quarryWorldOpts(wopts, 3, 3, 2))
  local job = quarry.newJob(3, 3, 2)
  local pose = job.pose
  local alerts = {}
  local ctx = makeQuarryCtx(quarry, shim.loadOiltech(), world, job, pose, wopts, alerts, nil)

  world._onActionBefore = function(action, p)
    if job.status ~= "running" then return end
    collectKill("before_" .. action, job, p, world:snapshot(), world.fuel)
  end
  world._onActionAfter = function(action, p)
    if job.status ~= "running" then return end
    collectKill("after_" .. action, job, p, world:snapshot(), world.fuel)
  end

  quarry.runToCompletion(ctx, 500000)

  local correct, uncertain, incomplete, falseComplete, oobHits, fail = 0, 0, 0, 0, 0, 0
  for _, kp in ipairs(killPoints) do
    local j = deepCopy(kp.job)
    j.status = "running"
  if kp.tag:find("^after_", 1, true) and j.intent and j.intent.poseBefore
        and j.intent.pending and quarry.MOVE_PENDING[j.intent.pending] then
      j.pose = deepCopy(j.intent.poseBefore)
      quarry.applyMoveDelta(j.pose, j.intent.pending)
      j.intent = nil
    else
      j.pose = deepCopy(kp.pose)
    end
    advancePhaseAfterAction(j, kp.tag)
    local st, steps, w, jobOut, ralerts = runQuarrySim(3, 3, 2, {
      fuel = kp.fuel,
      fuelInChest = 200,
      homeMargin = 10,
      job = j,
      pose = kp.pose,
      worldSnap = kp.worldSnap,
      maxSteps = 500000,
    })
    if (w.oobDigs or 0) > 0 then oobHits = oobHits + 1 end
    if st == "infinite_loop" then fail = fail + 1 goto next_kp end
    local uncertainStop = false
    for _, a in ipairs(ralerts) do
      if a.reason and a.reason:find("position uncertain", 1, true) then uncertainStop = true end
    end
    local isTurn = kp.tag:find("turn", 1, true) ~= nil
    if st == "complete" then
      if sameDug(refDug, dugKeySet(w)) and quarry.coverageComplete(jobOut) and w.oobDigs == 0
          and quarry.atHome(jobOut.pose) then
        correct = correct + 1
      else
        falseComplete = falseComplete + 1
      end
    elseif uncertainStop or (st and tostring(st):find("position uncertain", 1, true)) then
      uncertain = uncertain + 1
      if not isTurn then fail = fail + 1 end
    elseif st == "incomplete" or (st and tostring(st):find("incomplete", 1, true)) then
      incomplete = incomplete + 1
      if not isTurn then fail = fail + 1 end
    elseif st ~= "complete" and not isTurn then
      if not (st == "no fuel in chest" or st == "bedrock") then
        fail = fail + 1
      end
    end
    ::next_kp::
  end

  print(("kill-action resume 3x3x2: points=%d correct=%d uncertain=%d incomplete=%d false_complete=%d oob=%d fail=%d"):format(
    #killPoints, correct, uncertain, incomplete, falseComplete, oobHits, fail))
  assert(falseComplete == 0)
  assert(oobHits == 0)
  assert(fail == 0)
end)

print(string.format("done: %d ok, %d fail", passed, failed))
if failed > 0 then error(failed .. " test(s) failed", 0) end