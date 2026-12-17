--[[  Turtle + block-grid simulator for oil_quarry tests ]]

local World = {}
World.__index = World

local function key(x, y, z) return x .. "," .. y .. "," .. z end

local DIRS = { {0,1}, {1,0}, {0,-1}, {-1,0} }

function World.new(opts)
  opts = opts or {}
  local self = setmetatable({
    blocks = {},
    dug = {},
    dumped = {},
    fuel = opts.fuel or 2000,
    maxFuel = opts.maxFuel or 10000,
    oobDigs = 0,
    homeChestDigs = 0,
    slots = {},
    selected = 1,
    fuelChest = { coal = opts.fuelInChest or 64 },
    dumpChest = {},
  }, World)
  for i = 1, 16 do self.slots[i] = nil end
  if opts.startCoalSlot then
    self.slots[opts.startCoalSlot] = { name = "minecraft:coal", count = opts.startCoalCount or 1 }
  end
  return self
end

--- Same construction path for integration / bedrock tests.
function World.buildForQuarry(w, l, d, opts)
  opts = opts or {}
  local world = World.new(opts)
  world:fillQuarry(w, l, d, opts.fillMaterial or "minecraft:stone")
  if opts.bedrockLayer ~= nil then
    world:applyBedrockLayer(w, l, opts.bedrockLayer)
  end
  world:placeHomeChests()
  if opts.gravelCell then
    local cx, cz, layer = opts.gravelCell.cx, opts.gravelCell.cz, opts.gravelCell.layer or 0
    world:set(cx, layer + 1, 1 + cz, "minecraft:gravel")
    for extra = 1, (opts.gravelStack or 3) do
      world:set(cx, layer + 1 + extra, 1 + cz, "minecraft:gravel")
    end
  end
  return world
end

function World:set(x, y, z, name)
  if name == "air" or name == nil then self.blocks[key(x, y, z)] = nil else self.blocks[key(x, y, z)] = name end
end

function World:get(x, y, z)
  return self.blocks[key(x, y, z)]
end

function World:isBedrock(x, y, z)
  local n = self:get(x, y, z)
  return n and tostring(n):find("bedrock", 1, true) ~= nil
end

function World:fillQuarry(w, l, d, mat)
  for layer = 0, d - 1 do
    for cz = 0, l - 1 do
      for cx = 0, w - 1 do
        self:set(cx, layer + 1, 1 + cz, mat)
      end
    end
  end
end

function World:applyBedrockLayer(w, l, layer)
  for cx = 0, w - 1 do
    for cz = 0, l - 1 do
      self:set(cx, layer + 1, 1 + cz, "minecraft:bedrock")
    end
  end
end

function World:placeHomeChests()
  self:set(-1, 0, 0, "chest:fuel")
  self:set(0, 0, -1, "chest:dump")
end

function World:markDug(cx, cz, layer, job)
  if job and job.width and not (
      cx >= 0 and cx < job.width and cz >= 0 and cz < job.length and layer >= 0 and layer < job.depth) then
    self.oobDigs = self.oobDigs + 1
  end
  if cz and (1 + cz) < 1 then self.oobDigs = self.oobDigs + 1 end
  self.dug[cx .. "," .. cz .. "," .. layer] = true
  local slot = 1
  self.slots[slot] = self.slots[slot] or { name = "minecraft:cobblestone", count = 0 }
  self.slots[slot].count = self.slots[slot].count + 1
end

function World:dugCount()
  local n = 0
  for _ in pairs(self.dug) do n = n + 1 end
  return n
end

function World:snapshot()
  local function cp(t)
    if type(t) ~= "table" then return t end
    local o = {}
    for k, v in pairs(t) do o[k] = cp(v) end
    return o
  end
  return {
    blocks = cp(self.blocks),
    dug = cp(self.dug),
    dumped = cp(self.dumped),
    fuel = self.fuel,
    maxFuel = self.maxFuel,
    oobDigs = self.oobDigs,
    homeChestDigs = self.homeChestDigs,
    slots = cp(self.slots),
    selected = self.selected,
    fuelChest = cp(self.fuelChest),
    dumpChest = cp(self.dumpChest),
    homeChestDigs = self.homeChestDigs,
    turtlePose = self._turtlePose and cp(self._turtlePose),
  }
end

function World:restore(snap)
  if not snap then return end
  self.blocks = snap.blocks
  self.dug = snap.dug
  self.dumped = snap.dumped
  self.fuel = snap.fuel
  self.maxFuel = snap.maxFuel or self.maxFuel
  self.oobDigs = snap.oobDigs or 0
  self.slots = snap.slots
  self.selected = snap.selected or 1
  self.fuelChest = snap.fuelChest
  self.dumpChest = snap.dumpChest or {}
  self.homeChestDigs = snap.homeChestDigs or 0
  self._turtlePose = snap.turtlePose
end

function World:createTurtle(pose, job)
  pose = pose or { x = 0, y = 0, z = 0, f = 0 }
  if pose.f == nil then pose.f = 0 end
  local world = self

  local function front()
    local d = DIRS[pose.f + 1]
    return pose.x + d[1], pose.y, pose.z + d[2]
  end
  local function below()
    return pose.x, pose.y + 1, pose.z
  end

  local function syncPose()
    world._turtlePose = { x = pose.x, y = pose.y, z = pose.z, f = pose.f }
  end
  syncPose()

  local function wrap(action, fn)
    return function(...)
      if world._onActionBefore then world._onActionBefore(action, pose, ...) end
      local r = fn(...)
      syncPose()
      if world._onActionAfter then world._onActionAfter(action, pose, r, ...) end
      return r
    end
  end

  local turtle = {}
  function turtle.getFuelLevel() return world.fuel end
  function turtle.select(slot) world.selected = slot end
  function turtle.getItemCount(slot)
    if slot == nil then
      local n = 0
      for i = 1, 16 do n = n + turtle.getItemCount(i) end
      return n
    end
    slot = slot or world.selected
    local s = world.slots[slot]
    return s and s.count or 0
  end
  function turtle.getItemDetail(slot)
    slot = slot or world.selected
    local s = world.slots[slot]
    if s then return { name = s.name, count = s.count } end
    return nil
  end

  function turtle.refuel(n)
    n = n or 1
    local slot = world.selected
    local s = world.slots[slot]
    if not s or s.count < 1 then return false end
    local name = tostring(s.name or ""):lower()
    if not name:find("coal", 1, true) and not name:find("charcoal", 1, true) then return false end
    if world.fuel >= world.maxFuel then return false end
    s.count = s.count - 1
    if s.count <= 0 then world.slots[slot] = nil end
    world.fuel = math.min(world.maxFuel, world.fuel + 80 * n)
    return true
  end

  turtle.turnLeft = wrap("turnLeft", function() return true end)
  turtle.turnRight = wrap("turnRight", function() return true end)

  function turtle.detect()
    local x, y, z = front()
    local b = world:get(x, y, z)
    return b ~= nil and b ~= "air"
  end
  function turtle.detectDown()
    local x, y, z = below()
    return world:get(x, y, z) ~= nil
  end

  function turtle.inspect()
    local x, y, z = front()
    local b = world:get(x, y, z)
    if b then return true, { name = b } end
    return false
  end
  function turtle.inspectDown()
    local x, y, z = below()
    local b = world:get(x, y, z)
    if b then return true, { name = b } end
    return false
  end

  local function isFalling(name)
    if not name then return false end
    name = tostring(name):lower()
    return name:find("gravel", 1, true) or name:find("sand", 1, true)
  end

  local function gravitateColumn(x, z, holeY)
    local b = world:get(x, holeY + 1, z)
    if b and isFalling(b) and not tostring(b):find("bedrock", 1, true) then
      world:set(x, holeY + 1, z, nil)
      world:set(x, holeY, z, b)
      gravitateColumn(x, z, holeY + 1)
    end
  end

  turtle.dig = wrap("dig", function()
    local x, y, z = front()
    local b = world:get(x, y, z)
    if b then
      if tostring(b):find("chest", 1, true) then world.homeChestDigs = world.homeChestDigs + 1 end
      world:set(x, y, z, nil); gravitateColumn(x, z, y); world.fuel = world.fuel - 1; return true
    end
    return false
  end)
  turtle.digDown = wrap("digDown", function()
    local x, y, z = below()
    local b = world:get(x, y, z)
    if b then
      if tostring(b):find("chest", 1, true) then world.homeChestDigs = world.homeChestDigs + 1 end
      world:set(x, y, z, nil); gravitateColumn(x, z, y); world.fuel = world.fuel - 1; return true
    end
    return false
  end)
  turtle.attack = wrap("attack", function() return true end)

  turtle.forward = wrap("forward", function()
    if turtle.detect() then return false end
    world.fuel = world.fuel - 1
    return true
  end)
  turtle.back = wrap("back", function()
    local d = DIRS[pose.f + 1]
    local nx, nz = pose.x - d[1], pose.z - d[2]
    if world:get(nx, pose.y, nz) then return false end
    world.fuel = world.fuel - 1
    return true
  end)
  turtle.up = wrap("up", function()
    if world:get(pose.x, pose.y - 1, pose.z) then return false end
    world.fuel = world.fuel - 1
    return true
  end)
  turtle.down = wrap("down", function()
    if turtle.detectDown() then return false end
    world.fuel = world.fuel - 1
    return true
  end)

  turtle.drop = wrap("drop", function()
    local x, y, z = front()
    if world:get(x, y, z) == "chest:dump" then
      world.dumped[#world.dumped + 1] = pose.f
      world.dumpChest.items = (world.dumpChest.items or 0) + 1
      local slot = world.selected
      if world.slots[slot] then
        world.slots[slot].count = world.slots[slot].count - 1
        if world.slots[slot].count <= 0 then world.slots[slot] = nil end
      end
      return true
    end
    return false
  end)

  turtle.suck = wrap("suck", function(limit)
    local x, y, z = front()
    if world:get(x, y, z) == "chest:fuel" and world.fuelChest.coal > 0 then
      world.fuelChest.coal = world.fuelChest.coal - 1
      local slot = 16
      world.slots[slot] = world.slots[slot] or { name = "minecraft:coal", count = 0 }
      if world.slots[slot].name ~= "minecraft:coal" then return false end
      world.slots[slot].count = world.slots[slot].count + 1
      return true
    end
    return false
  end)

  return turtle, pose
end

return World