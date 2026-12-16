--[[
  lib/oiltech_quarry.lua  -  Quarry state machine + pose (testable)
  Titan-Version: 1.1.0
]]

local quarry = {}
quarry.VERSION = "1.1.0"

quarry.FUEL_NAMES = {
  ["minecraft:coal"] = true,
  ["minecraft:charcoal"] = true,
  ["minecraft:coal_block"] = true,
  ["minecraft:charcoal_block"] = true,
}
quarry.GRAVEL = { ["minecraft:gravel"] = true, ["minecraft:sand"] = true }

quarry.DIRS = {
  { x = 0, z = 1 }, { x = 1, z = 0 }, { x = 0, z = -1 }, { x = -1, z = 0 },
}

function quarry.isFuelItem(name)
  return quarry.FUEL_NAMES[tostring(name or ""):lower()] == true
end

function quarry.cellsTotal(job)
  return (job.width or 0) * (job.length or 0) * (job.depth or 0)
end

function quarry.newJob(w, l, d)
  return {
    width = w, length = l, depth = d,
    layer = 0, row = 0, col = 0, dirX = 1,
    phase = "enter_layer",
    cellsDone = 0,
    status = "running",
    skipped = {},
    pose = { x = 0, y = 0, z = 0, f = 0 },
    resume = nil,
    service = false,
    stepIndex = 0,
  }
end

function quarry.cellKey(cx, cz, layer)
  return cx .. "," .. cz .. "," .. layer
end

function quarry.worldZ(cz) return 1 + cz end
function quarry.worldY(layer) return layer + 1 end

function quarry.targetCell(job)
  local cx, cz = job.col, job.row
  if job.dirX < 0 then cx = job.width - 1 - job.col end
  return cx, job.row, job.layer, quarry.worldZ(job.row), quarry.worldY(job.layer)
end

function quarry.indexJob(job, idx)
  local per = job.width * job.length
  local layer = math.floor(idx / per)
  local rem = idx % per
  job.layer = layer
  job.row = math.floor(rem / job.width)
  job.col = rem % job.width
  job.dirX = (job.row % 2 == 0) and 1 or -1
end

--------------------------------------------------------------------------------
-- Pose (mutate only after successful turtle call)
--------------------------------------------------------------------------------
function quarry.poseTurnLeft(t, pose)
  if t.turnLeft() then pose.f = (pose.f + 3) % 4; return true end
  return false
end

function quarry.poseTurnRight(t, pose)
  if t.turnRight() then pose.f = (pose.f + 1) % 4; return true end
  return false
end

function quarry.poseForward(t, pose)
  local d = quarry.DIRS[pose.f + 1]
  if t.forward() then
    pose.x = pose.x + d.x; pose.z = pose.z + d.z
    return true
  end
  return false
end

function quarry.poseBack(t, pose)
  if t.back() then
    local d = quarry.DIRS[pose.f + 1]
    pose.x = pose.x - d.x; pose.z = pose.z - d.z
    return true
  end
  return false
end

function quarry.poseUp(t, pose)
  if t.up() then pose.y = pose.y - 1; return true end
  return false
end

function quarry.poseDown(t, pose)
  if t.down() then pose.y = pose.y + 1; return true end
  return false
end

function quarry.faceTo(pose, targetF, t)
  while pose.f ~= targetF do
    if not quarry.poseTurnRight(t, pose) then return false end
  end
  return true
end

function quarry.inspectNamed(t, fn)
  local ok, data = fn(t)
  if not ok then return nil end
  if type(data) == "table" then return data.name end
  if type(data) == "string" then return data end
  return nil
end

function quarry.clearGravel(t, detectFn, digFn, maxN)
  maxN = maxN or 12
  digFn = digFn or function() return t.dig() end
  for _ = 1, maxN do
    if not detectFn(t) then return true end
    if t.attack then t.attack() end
    if not digFn() then sleep(0.05) else end
  end
  return not detectFn(t)
end

function quarry.digFrontChecked(t, pose, canBreak)
  if t.detect and t.detect() then
    local name = quarry.inspectNamed(t, t.inspect) or "unknown"
    name = name:lower()
    if not canBreak(name) then
      if name:find("bedrock", 1, true) then return false, "bedrock" end
      return false, "blocked"
    end
    if quarry.GRAVEL[name] then
      if not quarry.clearGravel(t, function() return t.detect() end) then return false, "gravel" end
    else
      if t.attack then t.attack() end
      if not t.dig() then return false, "dig" end
    end
  end
  return true
end

function quarry.digDownChecked(t, pose, canBreak)
  if t.detectDown and t.detectDown() then
    local ok, data = t.inspectDown and t.inspectDown() or false, nil
    local name = nil
    if ok and type(data) == "table" then name = data.name end
    name = tostring(name or "unknown"):lower()
    if not canBreak(name) then
      if name:find("bedrock", 1, true) then return false, "bedrock" end
      return false, "blocked"
    end
    if quarry.GRAVEL[name] then
      if not quarry.clearGravel(t, function() return t.detectDown() end, function() return t.digDown and t.digDown() end) then
        return false, "gravel"
      end
    else
      if t.digDown and not t.digDown() then return false, "dig" end
    end
  end
  return true
end

function quarry.moveToward(t, pose, tx, ty, tz, canBreak)
  canBreak = canBreak or function() return true end
  if pose.y > ty then return quarry.poseUp(t, pose) end
  if pose.y < ty then
    local ok, _ = quarry.digDownChecked(t, pose, canBreak)
    if not ok then return false end
    return quarry.poseDown(t, pose)
  end
  if pose.x < tx then
    quarry.faceTo(pose, 1, t)
    local ok, _ = quarry.digFrontChecked(t, pose, canBreak)
    if not ok then return false end
    return quarry.poseForward(t, pose)
  end
  if pose.x > tx then
    quarry.faceTo(pose, 3, t)
    local ok, _ = quarry.digFrontChecked(t, pose, canBreak)
    if not ok then return false end
    return quarry.poseForward(t, pose)
  end
  if pose.z < tz then
    quarry.faceTo(pose, 0, t)
    local ok, _ = quarry.digFrontChecked(t, pose, canBreak)
    if not ok then return false end
    return quarry.poseForward(t, pose)
  end
  if pose.z > tz then
    quarry.faceTo(pose, 2, t)
    local ok, _ = quarry.digFrontChecked(t, pose, canBreak)
    if not ok then return false end
    return quarry.poseForward(t, pose)
  end
  return true
end

function quarry.atHome(pose)
  return pose.x == 0 and pose.y == 0 and pose.z == 0 and pose.f == 0
end

function quarry.goHome(t, pose, canBreak)
  local guard = 0
  while not quarry.atHome(pose) do
    guard = guard + 1
    if guard > 8192 then return false, "home_timeout" end
    if not quarry.moveToward(t, pose, 0, 0, 0, canBreak) then return false, "home_blocked" end
  end
  quarry.faceTo(pose, 0, t)
  return true
end

function quarry.dumpBehind(t, pose)
  quarry.faceTo(pose, 2, t)
  for slot = 1, 14 do
    if slot ~= 16 and t.getItemCount(slot) > 0 then
      local d = t.getItemDetail and t.getItemDetail(slot)
      if d and quarry.isFuelItem(d.name) then goto cont end
      t.select(slot)
      t.drop()
    end
    ::cont::
  end
  t.select(1)
  quarry.faceTo(pose, 0, t)
end

function quarry.refuelLeft(t, pose)
  quarry.poseTurnLeft(t, pose)
  for _ = 1, 16 do
    if t.suck(8) then break end
  end
  for slot = 1, 16 do
    t.select(slot)
    if t.refuel and t.refuel(1) then end
  end
  quarry.poseTurnRight(t, pose)
end

function quarry.advanceCursor(job)
  if job.cellsDone >= quarry.cellsTotal(job) then
    job.phase = "finish"
    return
  end
  job.col = job.col + 1
  if job.col < job.width then return end
  job.col = 0
  job.row = job.row + 1
  if job.row < job.length then
    job.dirX = -job.dirX
    job.phase = "turning1"
    return
  end
  job.row = 0
  job.layer = job.layer + 1
  job.dirX = 1
  if job.layer < job.depth then
    job.phase = "descend_layer"
  else
    job.phase = "finish"
  end
end

function quarry.layerAllBedrock(world, job, layer)
  if not world or not world.isBedrock then return false end
  for cx = 0, job.width - 1 do
    for cz = 0, job.length - 1 do
      local by = quarry.worldY(layer)
      local bz = quarry.worldZ(cz)
      if not world:isBedrock(cx, by, bz) then return false end
    end
  end
  return true
end

--------------------------------------------------------------------------------
-- One state-machine tick (single successful action or terminal status)
--------------------------------------------------------------------------------
function quarry.engineTick(ctx)
  local job, t = ctx.job, ctx.turtle
  local pose = job.pose
  local canBreak, world = ctx.canBreak, ctx.world
  local function save()
    job.stepIndex = (job.stepIndex or 0) + 1
    if ctx.onSave then ctx.onSave(job) end
  end
  local function stop(reason, alertKind)
    job.status = reason
    job.stopReason = reason
    if ctx.onStop then ctx.onStop(reason, alertKind) end
    return false, reason
  end

  if job.status ~= "running" then return false, job.status end

  if ctx.fuelLevel and ctx.fuelLevel() <= 0 and not ctx.inService then
    return stop("stuck", "turtle_stuck")
  end

  if not ctx.inService and ctx.needsService and ctx.needsService() then
    job.resume = {
      layer = job.layer, row = job.row, col = job.col, dirX = job.dirX,
      phase = job.phase, pose = { x = pose.x, y = pose.y, z = pose.z, f = pose.f },
    }
    job.service = true
    job.phase = "service_home"
    return true
  end

  if job.service then
    if job.phase == "service_home" then
      if not quarry.atHome(pose) then
        if not quarry.moveToward(t, pose, 0, 0, 0, canBreak) then
          return stop("stuck", "turtle_stuck")
        end
        save(); return true
      end
      quarry.faceTo(pose, 0, t)
      save(); job.phase = "service_dump"; return true
    elseif job.phase == "service_dump" then
      quarry.dumpBehind(t, pose); save(); job.phase = "service_refuel"; return true
    elseif job.phase == "service_refuel" then
      quarry.refuelLeft(t, pose); save(); job.phase = "service_return"; return true
    elseif job.phase == "service_return" then
      local r = job.resume
      if not r or not r.pose then
        job.service = false
        job.resume = nil
        save()
        return true
      end
      if pose.x ~= r.pose.x or pose.z ~= r.pose.z or pose.y ~= r.pose.y then
        if not quarry.moveToward(t, pose, r.pose.x, r.pose.y, r.pose.z, canBreak) then
          return stop("stuck", "turtle_stuck")
        end
        save(); return true
      end
      if pose.f ~= r.pose.f then
        quarry.faceTo(pose, r.pose.f, t)
        save(); return true
      end
      job.layer, job.row, job.col, job.dirX, job.phase =
        r.layer, r.row, r.col, r.dirX, r.phase
      job.service = false
      job.resume = nil
      save()
      return true
    end
  end

  if job.phase == "finish" then job.phase = "finish_home" end
  if job.phase == "finish_home" then
    if pose.x ~= 0 or pose.y ~= 0 or pose.z ~= 0 then
      if not quarry.moveToward(t, pose, 0, 0, 0, canBreak) then return stop("stuck", "turtle_stuck") end
      save(); return true
    end
    if pose.f ~= 0 then
      quarry.faceTo(pose, 0, t)
      save(); return true
    end
    save(); job.phase = "finish_dump"; return true
  end
  if job.phase == "finish_dump" then
    quarry.dumpBehind(t, pose); save(); job.phase = "finish_refuel"; return true
  end
  if job.phase == "finish_refuel" then
    quarry.refuelLeft(t, pose); save(); job.phase = "finish_done"; return true
  end
  if job.phase == "finish_done" then
    job.status = "complete"
    if ctx.onStop then ctx.onStop("complete", "quarry_done") end
    return false, "complete"
  end

  if job.phase == "bedrock_home" then
    if pose.x ~= 0 or pose.y ~= 0 or pose.z ~= 0 then
      if not quarry.moveToward(t, pose, 0, 0, 0, canBreak) then return stop("stuck", "turtle_stuck") end
      save(); return true
    end
    if pose.f ~= 0 then
      quarry.faceTo(pose, 0, t)
      save(); return true
    end
    quarry.dumpBehind(t, pose)
    save()
    return stop("bedrock", "bedrock")
  end

  if job.phase == "enter_layer" then
    if job.layer == 0 and job.cellsDone == 0 then
      quarry.faceTo(pose, 0, t)
      if pose.z < 1 then
        if not quarry.digFrontChecked(t, pose, canBreak) then save(); return true end
        if quarry.poseForward(t, pose) then save() end
        return true
      end
    end
    job.phase = "to_cell"
  end

  if job.phase == "descend_layer" then
    if world and quarry.layerAllBedrock(world, job, job.layer) then
      job.phase = "bedrock_home"
      save()
      return true
    end
    if not quarry.digDownChecked(t, pose, canBreak) then
      return stop("stuck", "turtle_stuck")
    end
    if quarry.poseDown(t, pose) then
      save()
      job.phase = "to_cell"
    end
    return true
  end

  if job.phase == "turning1" then
    if job.dirX < 0 then quarry.poseTurnRight(t, pose) else quarry.poseTurnLeft(t, pose) end
    save(); job.phase = "turning2"; return true
  end
  if job.phase == "turning2" then
    quarry.digFrontChecked(t, pose, canBreak)
    if quarry.poseForward(t, pose) then save() end
    if job.dirX < 0 then quarry.poseTurnLeft(t, pose) else quarry.poseTurnRight(t, pose) end
    save(); job.phase = "to_cell"; return true
  end

  if job.phase == "to_cell" then
    local cx, cz, layer, wz, wy = quarry.targetCell(job)
    if pose.x ~= cx or pose.z ~= wz or pose.y ~= layer then
      if not quarry.moveToward(t, pose, cx, layer, wz, canBreak) then
        return stop("stuck", "turtle_stuck")
      end
      save()
      return true
    end
    job.phase = "mine_cell"
  end

  if job.phase == "mine_cell" then
    local cx, cz, layer, wz, wy = quarry.targetCell(job)
    for _ = 1, 24 do
      if not (t.detectDown and t.detectDown()) then break end
      local ok, reason = quarry.digDownChecked(t, pose, canBreak)
      if not ok then break end
    end
    local ok, reason = quarry.digDownChecked(t, pose, canBreak)
    if not ok then
      if reason == "bedrock" then
        job.skipped[quarry.cellKey(cx, cz, layer)] = true
        job.cellsDone = job.cellsDone + 1
        if ctx.onCellDug then ctx.onCellDug(cx, cz, layer, true) end
        quarry.advanceCursor(job)
        if job.phase ~= "finish" and job.phase ~= "descend_layer" and job.phase ~= "turning1" then
          job.phase = "to_cell"
        end
        save()
        return true
      end
      return stop("stuck", "turtle_stuck")
    end
    if world and world.markDug then world:markDug(cx, cz, layer) end
    if ctx.onCellDug then ctx.onCellDug(cx, cz, layer, false) end
    job.cellsDone = job.cellsDone + 1
    quarry.advanceCursor(job)
    if job.phase ~= "finish" and job.phase ~= "descend_layer" and job.phase ~= "turning1" then
      job.phase = "to_cell"
    end
    save()
    return true
  end

  return true
end

function quarry.runToCompletion(ctx, maxSteps)
  maxSteps = maxSteps or 500000
  local steps = 0
  while ctx.job.status == "running" and steps < maxSteps do
    ctx.inService = ctx.job.service
    local cont, st = quarry.engineTick(ctx)
    steps = steps + 1
    if not cont then return st, steps end
  end
  return ctx.job.status, steps
end

return quarry