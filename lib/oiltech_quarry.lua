--[[
  lib/oiltech_quarry.lua  -  Quarry navigation + dig helpers (testable)
  Titan-Version: 1.0.0
]]

local quarry = {}

quarry.DIRS = {
  { x = 0, z = 1 }, { x = 1, z = 0 }, { x = 0, z = -1 }, { x = -1, z = 0 },
}

quarry.FUEL_NAMES = {
  ["minecraft:coal"] = true,
  ["minecraft:charcoal"] = true,
  ["minecraft:coal_block"] = true,
  ["minecraft:charcoal_block"] = true,
}

function quarry.isFuelItem(name)
  return quarry.FUEL_NAMES[tostring(name or ""):lower()] == true
end

function quarry.turnLeft(t, facing)
  if t.turnLeft() then return (facing + 3) % 4, true end
  return facing, false
end

function quarry.turnRight(t, facing)
  if t.turnRight() then return (facing + 1) % 4, true end
  return facing, false
end

function quarry.forward(t, pos, facing)
  local d = quarry.DIRS[facing + 1]
  if t.forward() then
    return { x = pos.x + d.x, y = pos.y, z = pos.z + d.z }, facing, true
  end
  return pos, facing, false
end

function quarry.up(t, pos, facing)
  if t.up() then return { x = pos.x, y = pos.y - 1, z = pos.z }, facing, true end
  return pos, facing, false
end

function quarry.down(t, pos, facing)
  if t.down() then return { x = pos.x, y = pos.y + 1, z = pos.z }, facing, true end
  return pos, facing, false
end

function quarry.inspectFront(t)
  local ok, data = t.inspect()
  if not ok then return nil end
  if type(data) == "table" then return data.name end
  if type(data) == "string" then return data end
  return nil
end

local GRAVEL = { ["minecraft:gravel"] = true, ["minecraft:sand"] = true }

function quarry.digFront(t, canBreak, maxRetry)
  maxRetry = maxRetry or 8
  for _ = 1, maxRetry do
    local name = quarry.inspectFront(t)
    if not name then return true end
    name = tostring(name):lower()
    if not canBreak(name) then
      if name:find("bedrock", 1, true) or name:find("barrier", 1, true) then
        return false, "bedrock"
      end
      return false, "blocked"
    end
    if t.attack then t.attack() end
    if GRAVEL[name] then
      if t.dig() then return true end
      sleep(0.1)
    elseif t.dig() then
      return true
    end
    sleep(0.05)
  end
  return false, "retry"
end

function quarry.cellsPerLayer(width, length)
  return math.max(0, math.floor(tonumber(width) or 0)) * math.max(0, math.floor(tonumber(length) or 0))
end

--- Advance one cell in a snake row; returns new job fields or nil + reason.
function quarry.advanceJob(job)
  job.col = (job.col or 0) + 1
  if job.col < job.width then return job, "continue" end
  job.col = 0
  job.row = (job.row or 0) + 1
  if job.row >= job.length then
    job.row = 0
    job.layer = (job.layer or 0) + 1
    return job, "next_layer"
  end
  if job.snake == 1 then job.snake = -1 else job.snake = 1 end
  return job, "turn_row"
end

function quarry.jobComplete(job)
  return (job.layer or 0) >= (job.depth or 0)
end

return quarry