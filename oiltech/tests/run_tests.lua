--[[
  oiltech/tests/run_tests.lua  -  Host-side logic tests (run with lua5.2 in dev)
  Not installed on turtles by default.
]]

-- Minimal stub env for lib/oiltech hysteresis + parse (no CraftOS APIs)
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then print("[ok] " .. name) else print("[FAIL] " .. name .. ": " .. tostring(err)) end
end

package.path = package.path .. ";./lib/?.lua;./lib/?/init.lua"

-- Inline copies of pure functions under test (avoid fs in stub)
local function pumpHysteresis(pct, onBelow, offAbove, latchedOn)
  pct = tonumber(pct) or 0
  onBelow = tonumber(onBelow) or 20
  offAbove = tonumber(offAbove) or 60
  if onBelow > offAbove then onBelow, offAbove = offAbove, onBelow end
  if pct <= onBelow then return true, true end
  if pct >= offAbove then return false, false end
  return latchedOn == true, latchedOn == true
end

local function parseRequestLine(line)
  line = tostring(line or ""):match("^%s*(.-)%s*$") or ""
  if line == "" then return nil end
  local n, rest = line:match("^(%d+)%s+(.+)$")
  if n then return math.max(1, math.floor(tonumber(n) or 1)), rest end
  return 1, line
end

test("pump on below threshold", function()
  local on, latch = pumpHysteresis(15, 20, 60, false)
  assert(on == true and latch == true)
end)

test("pump off above threshold", function()
  local on, latch = pumpHysteresis(70, 20, 60, true)
  assert(on == false and latch == false)
end)

test("pump hysteresis hold", function()
  local on, latch = pumpHysteresis(40, 20, 60, true)
  assert(on == true and latch == true)
  on, latch = pumpHysteresis(40, 20, 60, false)
  assert(on == false and latch == false)
end)

test("parse 64 plastic", function()
  local n, item = parseRequestLine("64 plastic")
  assert(n == 64 and item == "plastic")
end)

test("parse bare item", function()
  local n, item = parseRequestLine("crude")
  assert(n == 1 and item == "crude")
end)

print("done")