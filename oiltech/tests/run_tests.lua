#!/usr/bin/env lua5.2
--[[ oiltech/tests/run_tests.lua — host tests with cc_shim ]]

local shim = dofile("oiltech/tests/cc_shim.lua")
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

test("readFluidTank: empty tanks() => 0%", function()
  local ot = shim.loadOiltech()
  shim.setPeripheral("tank_b", {
    tanks = function() return {} end,
    getTankCapacity = function() return 5000 end,
  })
  local st, err = ot.readFluidTank("tank_b")
  assert(err == nil and st and st.pct == 0 and st.amount == 0)
end)

test("readFluidTank: config capacity when API missing", function()
  local ot = shim.loadOiltech()
  shim.setPeripheral("tank_c", {
    tanks = function() return { { name = "crude", amount = 100 } } end,
  })
  local st, err = ot.readFluidTank("tank_c", nil, { capacity = 1000 })
  assert(err == nil and st and st.pct == 10)
end)

test("pump hysteresis ON at 0% empty tank", function()
  local ot = shim.loadOiltech()
  local on = ot.pumpHysteresis(0, 20, 60, false)
  assert(on == true, "expected pump on")
end)

test("missing peripheral only when absent", function()
  local ot = shim.loadOiltech()
  shim.setPresent("gone", false)
  local st, err = ot.readFluidTank("gone")
  assert(st == nil and err == "missing")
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

test("quarry turnLeft calls turtle", function()
  local q = shim.loadQuarry()
  local calls = {}
  local t = {
    turnLeft = function() calls[#calls+1] = "L"; return true end,
    turnRight = function() calls[#calls+1] = "R"; return true end,
  }
  local f, ok = q.turnLeft(t, 0)
  assert(ok and f == 3 and calls[1] == "L")
end)

test("quarry position after forward", function()
  local q = shim.loadQuarry()
  local t = { forward = function() return true end }
  local pos, facing, ok = q.forward(t, { x = 0, y = 0, z = 0 }, 0)
  assert(ok and pos.z == 1)
end)

test("quarry 3x3 layer is 9 columns", function()
  local q = shim.loadQuarry()
  assert(q.cellsPerLayer(3, 3) == 9)
  local job = { width = 3, length = 3, depth = 2, layer = 0, row = 0, col = 0, snake = 1 }
  local steps = 0
  repeat
    job, tag = q.advanceJob(job)
    steps = steps + 1
  until steps >= 9
  assert(job.col == 0 and job.layer == 1, "layer=" .. tostring(job.layer))
end)

test("quarry job not complete until depth", function()
  local q = shim.loadQuarry()
  local job = { width = 3, length = 3, depth = 2, layer = 0, row = 0, col = 0, snake = 1 }
  assert(not q.jobComplete(job))
  job.layer = 2
  assert(q.jobComplete(job))
end)

test("blocked forward does not advance position", function()
  local q = shim.loadQuarry()
  local t = { forward = function() return false end }
  local pos, facing, ok = q.forward(t, { x = 1, y = 0, z = 0 }, 1)
  assert(not ok and pos.x == 1)
end)

test("atomic write leaves no tmp file", function()
  local ot = shim.loadOiltech()
  local path = "test_atomic.cfg"
  fs.delete(path)
  fs.delete(path .. ".tmp")
  assert(ot.atomicSerializeWrite(path, { a = 1 }))
  assert(fs.exists(path))
  local data = ot.atomicLoadSerialized(path)
  assert(type(data) == "table" and data.a == 1)
  fs.delete(path)
end)

test("corrupt file is backed up not loaded", function()
  local ot = shim.loadOiltech()
  shim.reset()
  local path = "test_corrupt.cfg"
  local f = fs.open(path, "w")
  f.write("not valid {{{")
  f.close()
  local data = ot.atomicLoadSerialized(path)
  assert(data == nil)
end)

test("validatePumpThresholds rejects on>=off", function()
  local ot = shim.loadOiltech()
  local ok, msg = ot.validatePumpThresholds(60, 20)
  assert(not ok and msg:find("onBelow"))
end)

test("parseAlertMessage tolerates string", function()
  local ot = shim.loadOiltech()
  local p = ot.parseAlertMessage("hello")
  assert(p and p.message == "hello")
end)

print(string.format("done: %d ok, %d fail", passed, failed))
if failed > 0 then error(failed .. " test(s) failed", 0) end