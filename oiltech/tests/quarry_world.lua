--[[  Turtle + block-grid simulator for oil_quarry tests ]]

local World = {}
World.__index = World

local function key(x, y, z) return x .. "," .. y .. "," .. z end

function World.new(opts)
  opts = opts or {}
  local self = setmetatable({
    blocks = {},
    dug = {},
    dumped = {},
    fuel = opts.fuel or 2000,
    fuelInChest = opts.fuelInChest or 64,
    inventory = {},
    maxFuel = opts.maxFuel or 10000,
    bedrockY = opts.bedrockY,
    mobs = opts.mobs or {},
  }, World)
  if opts.fillQuarry then
    self:fillQuarry(opts.fillQuarry.w, opts.fillQuarry.l, opts.fillQuarry.d, opts.fillMaterial or "minecraft:stone")
  end
  if opts.bedrockLayer then self:setBedrockLayer(opts.bedrockLayer) end
  return self
end

function World:set(x, y, z, name)
  if name == "air" then self.blocks[key(x, y, z)] = nil else self.blocks[key(x, y, z)] = name end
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
        local y = layer + 1
        local z = 1 + cz
        self:set(cx, y, z, mat)
      end
    end
  end
end

function World:setBedrockLayer(layer, w, l)
  w, l = w or 8, l or 8
  for cx = 0, w - 1 do
    for cz = 0, l - 1 do
      self:set(cx, layer + 1, 1 + cz, "minecraft:bedrock")
    end
  end
end

function World:markDug(cx, cz, layer)
  self.dug[cx .. "," .. cz .. "," .. layer] = true
end

function World:dugCount()
  local n = 0
  for _ in pairs(self.dug) do n = n + 1 end
  return n
end

local DIRS = { {0,1}, {1,0}, {0,-1}, {-1,0} }

function World:createTurtle(pose)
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

  local turtle = {}
  function turtle.getFuelLevel() return world.fuel end
  function turtle.refuel(n)
    n = n or 1
    if world.fuel >= world.maxFuel then return false end
    world.fuel = math.min(world.maxFuel, world.fuel + 80 * n)
    return true
  end
  function turtle.select() end
  function turtle.getItemCount() return 1 end
  function turtle.getItemDetail() return { name = "minecraft:cobblestone" } end

  function turtle.turnLeft() return true end
  function turtle.turnRight() return true end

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

  local function gravitateColumn(x, z, fromY)
    local writeY = fromY
    for scanY = fromY, fromY + 32 do
      local b = world:get(x, scanY, z)
      if b and not tostring(b):find("bedrock", 1, true) then
        world:set(x, scanY, z, nil)
        world:set(x, writeY, z, b)
        writeY = writeY + 1
      end
    end
  end
  function turtle.dig()
    local x, y, z = front()
    local b = world:get(x, y, z)
    if b then world:set(x, y, z, nil); gravitateColumn(x, z, y); world.fuel = world.fuel - 1; return true end
    return false
  end
  function turtle.digDown()
    local x, y, z = below()
    local b = world:get(x, y, z)
    if b then world:set(x, y, z, nil); gravitateColumn(x, z, y); world.fuel = world.fuel - 1; return true end
    return false
  end
  function turtle.attack() return true end

  function turtle.forward()
    if turtle.detect() then return false end
    world.fuel = world.fuel - 1
    return true
  end
  function turtle.back()
    local d = DIRS[pose.f + 1]
    local nx, nz = pose.x - d[1], pose.z - d[2]
    if world:get(nx, pose.y, nz) then return false end
    world.fuel = world.fuel - 1
    return true
  end
  function turtle.up()
    if world:get(pose.x, pose.y - 1, pose.z) then return false end
    world.fuel = world.fuel - 1
    return true
  end
  function turtle.down()
    if turtle.detectDown() then return false end
    world.fuel = world.fuel - 1
    return true
  end

  function turtle.drop()
    world.dumped[#world.dumped + 1] = pose.f
    return true
  end
  function turtle.suck()
    if world.fuelInChest > 0 then
      world.fuelInChest = world.fuelInChest - 1
      return true
    end
    return false
  end

  return turtle, pose
end

return World