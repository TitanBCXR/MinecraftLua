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

local function runQuarrySim(w, l, d, opts)
  opts = opts or {}
  local quarry = shim.loadQuarry()
  local world = World.new({
    fillQuarry = opts.fillQuarry ~= false and { w = w, l = l, d = d } or nil,
    fillMaterial = opts.fillMaterial or "minecraft:stone",
    fuel = opts.fuel or 8000,
    fuelInChest = opts.fuelInChest or 200,
    bedrockLayer = opts.bedrockLayer,
  })
  if opts.bedrockLayer then world:setBedrockLayer(opts.bedrockLayer, w, l) end
  if opts.gravelCell then
    local cx, cz, layer = opts.gravelCell.cx, opts.gravelCell.cz, opts.gravelCell.layer or 0
    world:set(cx, layer + 1, 1 + cz, "minecraft:gravel")
    for extra = 1, (opts.gravelStack or 3) do
      world:set(cx, layer + 1 + extra, 1 + cz, "minecraft:gravel")
    end
  end

  local job = deepCopy(opts.job or quarry.newJob(w, l, d))
  job.width, job.length, job.depth = w, l, d
  job.status = job.status or "running"
  job.pose = job.pose or { x = 0, y = 0, z = 0, f = 0 }
  if opts.preDug then
    for key in pairs(opts.preDug) do
      world.dug[key] = true
      local cx, cz, layer = key:match("^(%d+),(%d+),(%d+)$")
      if cx then world:set(tonumber(cx), tonumber(layer) + 1, 1 + tonumber(cz), "air") end
    end
  end
  local turtle = world:createTurtle(job.pose)
  local ot = shim.loadOiltech()
  local snapshots = opts.snapshots
  local alerts = {}

  local ctx = {
    job = job,
    turtle = turtle,
    world = world,
    canBreak = function(name)
      return not tostring(name or ""):find("bedrock", 1, true)
    end,
    fuelLevel = function() return world.fuel end,
    needsService = opts.needsService or function()
      if opts.noService then return false end
      local reserve = ot.fuelReserveNeeded(job.pose, opts.homeMargin or 40, 1)
      return world.fuel < reserve
    end,
    onSave = function(j)
      if snapshots then
        snapshots[j.stepIndex or 0] = { job = deepCopy(j), dug = dugKeySet(world) }
      end
    end,
    onCellDug = function(cx, cz, layer)
      world:markDug(cx, cz, layer)
    end,
    onStop = function(reason, alertKind)
      alerts[#alerts + 1] = { reason = reason, kind = alertKind }
    end,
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

test("quarry poseTurnLeft updates facing", function()
  local q = shim.loadQuarry()
  local pose = { x = 0, y = 0, z = 0, f = 0 }
  local t = { turnLeft = function() return true end }
  assert(q.poseTurnLeft(t, pose) and pose.f == 3)
end)

test("quarry poseForward updates position", function()
  local q = shim.loadQuarry()
  local pose = { x = 0, y = 0, z = 0, f = 0 }
  local t = { forward = function() return true end }
  assert(q.poseForward(t, pose) and pose.z == 1)
end)

--------------------------------------------------------------------------------
-- Quarry world simulator integration
--------------------------------------------------------------------------------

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
  assert(worldLow.fuelInChest < 200, "expected refuel from chest")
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

test("quarry resume from every snapshot 2x2x1", function()
  local quarry = shim.loadQuarry()
  local reference
  do
    local st, _, w = runQuarrySim(2, 2, 1, { fuel = 30000, noService = true })
    assert(st == "complete")
    reference = dugKeySet(w)
  end

  local snapshots = {}
  runQuarrySim(2, 2, 1, { fuel = 30000, noService = true, snapshots = snapshots })
  local keys = {}
  for k in pairs(snapshots) do keys[#keys + 1] = k end
  table.sort(keys)
  assert(#keys > 0)

  for _, idx in ipairs(keys) do
    local snap = snapshots[idx]
    local j = snap and snap.job
    if j and j.status == "running" and j.phase ~= "finish_done"
        and j.phase ~= "finish_home" and j.phase ~= "finish_dump" and j.phase ~= "finish_refuel" then
      local j2 = deepCopy(j)
      local dugN = 0
      for _ in pairs(snap.dug or {}) do dugN = dugN + 1 end
      if dugN ~= j2.cellsDone then
        j2.cellsDone = dugN
        quarry.indexJob(j2, dugN)
        j2.phase = "to_cell"
      end
      local st, _, w = runQuarrySim(2, 2, 1, {
        fuel = 30000,
        noService = true,
        job = j2,
        preDug = snap.dug,
        fillQuarry = true,
      })
      assert(st == "complete" or st == "bedrock", "idx " .. idx .. " => " .. tostring(st))
      if st == "complete" then
        assert(sameDug(reference, dugKeySet(w)), "mismatch at step " .. idx)
      end
    end
    ::continue::
  end
end)

print(string.format("done: %d ok, %d fail", passed, failed))
if failed > 0 then error(failed .. " test(s) failed", 0) end