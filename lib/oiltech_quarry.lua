--[[
  lib/oiltech_quarry.lua  -  Quarry state machine + pose (testable)
  Titan-Version: 1.4.2
]]

local quarry = {}
quarry.VERSION = "1.4.0"
quarry.NO_PROGRESS_LIMIT = 12

quarry.FUEL_NAMES = {
  ["minecraft:coal"] = true,
  ["minecraft:charcoal"] = true,
  ["minecraft:coal_block"] = true,
  ["minecraft:charcoal_block"] = true,
}
quarry.GRAVEL = { ["minecraft:gravel"] = true, ["minecraft:sand"] = true }

quarry.MOVE_PENDING = { forward = true, back = true, up = true, down = true }
quarry.TURN_PENDING = { turnLeft = true, turnRight = true }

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
    coverage = {},
    pose = { x = 0, y = 0, z = 0, f = 0 },
    resume = nil,
    service = false,
    stepIndex = 0,
    intent = nil,
  }
end

function quarry.cellKey(cx, cz, layer)
  return cx .. "," .. cz .. "," .. layer
end

function quarry.worldZ(cz) return 1 + cz end
function quarry.worldY(layer) return layer + 1 end

function quarry.inQuarryBounds(job, cx, cz, layer)
  if cx < 0 or cz < 0 or layer < 0 then return false end
  if cx >= job.width or cz >= job.length or layer >= job.depth then return false end
  if quarry.worldZ(cz) < 1 then return false end
  return true
end

function quarry.targetCell(job)
  local cz = job.row
  local cx = job.col
  if job.dirX < 0 then cx = job.width - 1 - job.col end
  return cx, cz, job.layer, quarry.worldZ(cz), quarry.worldY(job.layer)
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

function quarry.poseSnapshot(pose)
  return { x = pose.x, y = pose.y, z = pose.z, f = pose.f }
end

function quarry.applyMoveDelta(pose, action)
  if action == "forward" then
    local d = quarry.DIRS[pose.f + 1]
    pose.x, pose.z = pose.x + d.x, pose.z + d.z
  elseif action == "back" then
    local d = quarry.DIRS[pose.f + 1]
    pose.x, pose.z = pose.x - d.x, pose.z - d.z
  elseif action == "up" then pose.y = pose.y - 1
  elseif action == "down" then pose.y = pose.y + 1
  elseif action == "turnLeft" then pose.f = (pose.f + 3) % 4
  elseif action == "turnRight" then pose.f = (pose.f + 1) % 4
  end
end

function quarry.coverageComplete(job)
  for layer = 0, job.depth - 1 do
    for cz = 0, job.length - 1 do
      for cx = 0, job.width - 1 do
        local key = quarry.cellKey(cx, cz, layer)
        if not job.skipped[key] and not job.coverage[key] then return false end
      end
    end
  end
  return quarry.cellsTotal(job) > 0
end

function quarry.atHomePosition(pose)
  return pose.x == 0 and pose.y == 0 and pose.z == 0
end

function quarry.atHome(pose)
  return quarry.atHomePosition(pose) and pose.f == 0
end

function quarry.isHomeCell(x, y, z)
  return x == 0 and y == 0 and z == 0
end

function quarry.footInFront(pose)
  local d = quarry.DIRS[pose.f + 1]
  return pose.x + d.x, pose.y, pose.z + d.z
end

function quarry.footBelow(pose)
  return pose.x, pose.y + 1, pose.z
end

--- Never break home, z=0 (except home), or fuel/dump chest cells.
function quarry.isProtectedFoot(x, y, z)
  if quarry.isHomeCell(x, y, z) then return true end
  if z == 0 then return true end
  if x == -1 and y == 0 and z == 0 then return true end
  if x == 0 and y == 0 and z == -1 then return true end
  return false
end

function quarry.isInteriorCell(job, x, y, z)
  if x < 0 or x >= job.width then return false end
  if z < 1 or z > job.length then return false end
  if y < 0 or y >= job.depth then return false end
  return true
end

function quarry.isAllowedFoot(job, x, y, z)
  if quarry.isHomeCell(x, y, z) then return true end
  return quarry.isInteriorCell(job, x, y, z)
end

function quarry.markDirty(ctx)
  if ctx then ctx._dirty = true; ctx.job._dirty = true end
end

function quarry.stepCost(ax, ay, az, bx, by, bz)
  return math.abs(ax - bx) + math.abs(ay - by) + math.abs(az - bz)
end

--- Waypoints: home via (0,*,1)->(0,0,0); quarry via (0,0,1)->(0,ty,1)->(tx,ty,tz).
function quarry.nextWaypoint(job, pose, tx, ty, tz, mode)
  tx, ty, tz = tx or 0, ty or 0, tz or 0
  if mode == "home" then
    if quarry.isHomeCell(pose.x, pose.y, pose.z) then return nil end
    if pose.x ~= 0 or pose.z ~= 1 then return 0, pose.y, 1 end
    if pose.y > 0 then return 0, pose.y - 1, 1 end
    if pose.z ~= 0 then return 0, 0, 0 end
    return nil
  end
  if quarry.isHomeCell(tx, ty, tz) then
    return quarry.nextWaypoint(job, pose, 0, 0, 0, "home")
  end
  if quarry.isHomeCell(pose.x, pose.y, pose.z) then
    return 0, 0, 1
  end
  if pose.y ~= ty then
    if pose.x ~= 0 or pose.z ~= 1 then return 0, pose.y, 1 end
    if pose.y < ty then return 0, pose.y + 1, 1 end
    return 0, pose.y - 1, 1
  end
  if pose.x ~= tx or pose.z ~= tz then return tx, ty, tz end
  return nil
end

function quarry.fuelToReach(job, pose, tx, ty, tz, margin)
  local p = { x = pose.x, y = pose.y, z = pose.z }
  local n, guard = 0, 0
  while guard < 4096 do
    guard = guard + 1
    local wx, wy, wz = quarry.nextWaypoint(job, p, tx, ty, tz, "to")
    if not wx then break end
    n = n + quarry.stepCost(p.x, p.y, p.z, wx, wy, wz)
    p.x, p.y, p.z = wx, wy, wz
  end
  return n + (tonumber(margin) or 10)
end

function quarry.fuelToReachHome(job, pose, margin)
  return quarry.fuelToReach(job, pose, 0, 0, 0, margin)
end

function quarry.boundsStop(ctx, kind, x, y, z)
  if ctx.onBoundsViolation then ctx.onBoundsViolation(kind, x, y, z) end
  return false
end

function quarry.travelStep(ctx, t, pose, tx, ty, tz, canBreak, mode)
  local job = ctx.job
  mode = mode or "to"
  local wx, wy, wz = quarry.nextWaypoint(job, pose, tx, ty, tz, mode)
  if not wx then return true end
  if not quarry.isAllowedFoot(job, wx, wy, wz) then
    return quarry.boundsStop(ctx, "move", wx, wy, wz)
  end
  ctx._allowHomeZ = quarry.isHomeCell(wx, wy, wz)
  if quarry.isHomeCell(pose.x, pose.y, pose.z) and wx == 0 and wz == 1 then
    if pose.f ~= 0 then
      if not quarry.faceStep(ctx, pose, 0, t) then return false end
      quarry.markDirty(ctx)
      return quarry.travelStep(ctx, t, pose, tx, ty, tz, canBreak, mode)
    end
    local ok, _ = quarry.digFrontChecked(ctx, t, pose, canBreak, job)
    if not ok then return false end
    if not quarry.poseForward(ctx, t, pose) then return false end
    quarry.markDirty(ctx)
    return true
  end
  if wx == pose.x and wy == pose.y and wz == pose.z then return true end
  local ok = quarry.moveToward(ctx, t, pose, wx, wy, wz, canBreak)
  if ok then quarry.markDirty(ctx) end
  return ok
end

function quarry.burnCarriedFuel(t)
  if not t or not t.select then return end
  for slot = 1, 16 do
    t.select(slot)
    if t.refuel then
      while t.refuel(1) do end
    end
  end
  t.select(1)
end

function quarry.inventoryHasFuel(t)
  if not t or not t.getItemDetail then return false end
  for slot = 1, 16 do
    local d = t.getItemDetail(slot)
    if d and quarry.isFuelItem(d.name) and (t.getItemCount(slot) or 0) > 0 then
      return true
    end
  end
  return false
end

function quarry.tryFinishResume(ctx)
  local job, pose = ctx.job, ctx.job.pose
  if not quarry.coverageComplete(job) or not quarry.atHomePosition(pose) then return end
  if job.phase == "finish_done" or job.phase == "finish_dump" then return end
  if job.phase == "finish_refuel" then
    if pose.f ~= 0 then
      job.phase = "finish_home"
      quarry.markDirty(ctx)
    end
    return
  end
  if (job.phase == "finish_home" or job.phase == "finish") and pose.f == 0 then
    job.phase = "finish_dump"
    quarry.markDirty(ctx)
  end
end

--------------------------------------------------------------------------------
-- Intent journal
--------------------------------------------------------------------------------
function quarry.journalBefore(ctx, pending)
  local job = ctx.job
  job.intent = {
    pending = pending,
    fuelBefore = ctx.fuelLevel and ctx.fuelLevel() or 0,
    poseBefore = quarry.poseSnapshot(job.pose),
    phase = job.phase,
  }
  if pending == "suck" and ctx.world and ctx.world.fuelChest then
    job.intent.coalChestBefore = ctx.world.fuelChest.coal or 0
  end
  if ctx.onJournal then ctx.onJournal("before", job) end
end

function quarry.journalAfter(ctx)
  ctx.job.intent = nil
  if ctx.onJournal then ctx.onJournal("after", ctx.job) end
end

function quarry.wrapAction(ctx, pending, fn)
  quarry.journalBefore(ctx, pending)
  local ok = fn()
  if ok then quarry.journalAfter(ctx) end
  return ok
end

function quarry.resolveJournal(ctx)
  local job = ctx.job
  local intent = job.intent
  if not intent or not intent.pending then return true end
  local pose = job.pose
  local fuel = ctx.fuelLevel and ctx.fuelLevel() or 0

  if quarry.MOVE_PENDING[intent.pending] then
    local moved = quarry.poseSnapshot(intent.poseBefore)
    quarry.applyMoveDelta(moved, intent.pending)
    if moved.x == pose.x and moved.y == pose.y and moved.z == pose.z then
      job.intent = nil
      quarry.markDirty(ctx)
      return true
    end
    if fuel == intent.fuelBefore - 1 then
      quarry.restorePose(pose, intent.poseBefore)
      quarry.applyMoveDelta(pose, intent.pending)
      job.intent = nil
      quarry.markDirty(ctx)
      return true
    end
    if fuel == intent.fuelBefore then
      quarry.restorePose(pose, intent.poseBefore)
      job.intent = nil
      quarry.markDirty(ctx)
      return true
    end
    return false, "position uncertain - re-home the turtle"
  end

  if quarry.TURN_PENDING[intent.pending] then
    return false, "position uncertain - re-home the turtle"
  end

  if intent.pending == "suck" then
    local coalNow = ctx.world and ctx.world.fuelChest and ctx.world.fuelChest.coal
    local coalBefore = intent.coalChestBefore
    if quarry.inventoryHasFuel(ctx.turtle)
        or (ctx.fuelLevel and ctx.fuelLevel() > intent.fuelBefore)
        or (coalBefore ~= nil and coalNow ~= nil and coalNow < coalBefore) then
      job.intent = nil
      quarry.markDirty(ctx)
      return true
    end
    job.intent = nil
    quarry.markDirty(ctx)
    return true
  end

  job.intent = nil
  return true
end

function quarry.restorePose(pose, snap)
  pose.x, pose.y, pose.z, pose.f = snap.x, snap.y, snap.z, snap.f
end

--------------------------------------------------------------------------------
-- Pose (mutate only after successful turtle call)
--------------------------------------------------------------------------------
function quarry.poseTurnLeft(ctx, t, pose)
  local function go()
    if t.turnLeft() then pose.f = (pose.f + 3) % 4; return true end
    return false
  end
  if ctx then return quarry.wrapAction(ctx, "turnLeft", go) end
  return go()
end

function quarry.poseTurnRight(ctx, t, pose)
  local function go()
    if t.turnRight() then pose.f = (pose.f + 1) % 4; return true end
    return false
  end
  if ctx then return quarry.wrapAction(ctx, "turnRight", go) end
  return go()
end

function quarry.poseForward(ctx, t, pose)
  local function go()
    local d = quarry.DIRS[pose.f + 1]
    if pose.z + d.z < 1 and not (ctx and ctx._allowHomeZ) then return false end
    if t.forward() then
      pose.x, pose.z = pose.x + d.x, pose.z + d.z
      return true
    end
    return false
  end
  if ctx then return quarry.wrapAction(ctx, "forward", go) end
  return go()
end

function quarry.poseBack(ctx, t, pose)
  local function go()
    if t.back() then
      local d = quarry.DIRS[pose.f + 1]
      pose.x, pose.z = pose.x - d.x, pose.z - d.z
      return true
    end
    return false
  end
  if ctx then return quarry.wrapAction(ctx, "back", go) end
  return go()
end

function quarry.poseUp(ctx, t, pose)
  local function go()
    if t.up() then pose.y = pose.y - 1; return true end
    return false
  end
  if ctx then return quarry.wrapAction(ctx, "up", go) end
  return go()
end

function quarry.poseDown(ctx, t, pose)
  local function go()
    if t.down() then pose.y = pose.y + 1; return true end
    return false
  end
  if ctx then return quarry.wrapAction(ctx, "down", go) end
  return go()
end

function quarry.faceStep(ctx, pose, targetF, t)
  if pose.f == targetF then return true end
  return quarry.poseTurnRight(ctx, t, pose)
end

function quarry.faceTo(ctx, pose, targetF, t)
  while pose.f ~= targetF do
    if not quarry.faceStep(ctx, pose, targetF, t) then return false end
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
    if not detectFn() then return true end
    if t.attack then t.attack() end
    if not digFn() then sleep(0.05) else end
  end
  return not detectFn()
end

function quarry.digFrontChecked(ctx, t, pose, canBreak, job)
  local fx, fy, fz = quarry.footInFront(pose)
  if quarry.isProtectedFoot(fx, fy, fz) then
    if t.detect and t.detect() then return false, "protected" end
    return true
  end
  local function runDig()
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
  if ctx then
    local dout, dreason = true, nil
    local wok = quarry.wrapAction(ctx, "dig", function()
      dout, dreason = runDig()
      return dout
    end)
    if not wok then return false, dreason or "dig" end
    return dout, dreason
  end
  return runDig()
end

function quarry.digDownChecked(ctx, t, pose, canBreak, job)
  if job and quarry.atHomePosition(pose) then return false, "home" end
  local bx, by, bz = quarry.footBelow(pose)
  if quarry.isProtectedFoot(bx, by, bz) then
    if t.detectDown and t.detectDown() then return false, "protected" end
    return true
  end
  local function runDig()
    if t.detectDown and t.detectDown() then
      local ok, data = false, nil
      if t.inspectDown then ok, data = t.inspectDown() end
      local name = nil
      if ok and type(data) == "table" then name = data.name end
      name = tostring(name or "unknown"):lower()
      if job then
        job._inspectDown = job._inspectDown or {}
        job._inspectDown[bx .. "," .. by .. "," .. bz] = name
      end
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
  if ctx then
    local dout, dreason = true, nil
    local wok = quarry.wrapAction(ctx, "digDown", function()
      dout, dreason = runDig()
      return dout
    end)
    if not wok then return false, dreason or "dig" end
    return dout, dreason
  end
  return runDig()
end

function quarry.markBedrockSkip(job, layer)
  job._bedrockLayerSkips = job._bedrockLayerSkips or {}
  job._bedrockLayerSkips[layer] = (job._bedrockLayerSkips[layer] or 0) + 1
  return job._bedrockLayerSkips[layer] >= (job.width * job.length)
end

function quarry.layerAllBedrockFromInspects(job, layer)
  if not job or not job._inspectDown then return false end
  for cx = 0, job.width - 1 do
    for cz = 0, job.length - 1 do
      local by = quarry.worldY(layer)
      local bz = 1 + cz
      local key = cx .. "," .. by .. "," .. bz
      local name = job._inspectDown[key]
      if not name or not name:find("bedrock", 1, true) then
        local sk = quarry.cellKey(cx, cz, layer)
        if not job.skipped[sk] then return false end
      end
    end
  end
  return true
end

function quarry.moveToward(ctx, t, pose, tx, ty, tz, canBreak)
  canBreak = canBreak or function() return true end
  local job = ctx and ctx.job
  if job and not quarry.isAllowedFoot(job, tx, ty, tz) then
    return quarry.boundsStop(ctx, "move_target", tx, ty, tz)
  end
  if ctx then ctx._allowHomeZ = quarry.isHomeCell(tx, ty, tz) end
  if pose.y > ty then return quarry.poseUp(ctx, t, pose) end
  if pose.y < ty then
    local ok, _ = quarry.digDownChecked(ctx, t, pose, canBreak, job)
    if not ok then return false end
    return quarry.poseDown(ctx, t, pose)
  end
  if pose.x < tx then
    quarry.faceTo(ctx, pose, 1, t)
    local ok, _ = quarry.digFrontChecked(ctx, t, pose, canBreak, job)
    if not ok then return false end
    return quarry.poseForward(ctx, t, pose)
  end
  if pose.x > tx then
    quarry.faceTo(ctx, pose, 3, t)
    local ok, _ = quarry.digFrontChecked(ctx, t, pose, canBreak, job)
    if not ok then return false end
    return quarry.poseForward(ctx, t, pose)
  end
  if pose.z < tz then
    quarry.faceTo(ctx, pose, 0, t)
    local ok, _ = quarry.digFrontChecked(ctx, t, pose, canBreak, job)
    if not ok then return false end
    return quarry.poseForward(ctx, t, pose)
  end
  if pose.z > tz then
    if tz < 1 and not (ctx and ctx._allowHomeZ) then return false end
    quarry.faceTo(ctx, pose, 2, t)
    local ok, _ = quarry.digFrontChecked(ctx, t, pose, canBreak, job)
    if not ok then return false end
    return quarry.poseForward(ctx, t, pose)
  end
  return true
end

function quarry.dumpBehind(ctx, t, pose)
  quarry.faceTo(ctx, pose, 2, t)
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
  quarry.faceTo(ctx, pose, 0, t)
end

function quarry.refuelLeft(ctx, t, pose, required)
  if required and ctx and ctx.needsService and not ctx.needsService() then
    return true
  end
  local before = ctx and ctx.fuelLevel and ctx.fuelLevel() or 0
  quarry.poseTurnLeft(ctx, t, pose)
  local sucked = false
  for _ = 1, 16 do
    local function trySuck()
      if not (t.suck and t.suck(8)) then return false end
      return true
    end
    local ok
    if ctx then ok = quarry.wrapAction(ctx, "suck", trySuck)
    else ok = trySuck() end
    if ok then sucked = true end
  end
  local fueled = false
  for slot = 1, 16 do
    t.select(slot)
    if t.refuel and t.refuel(1) then fueled = true end
  end
  quarry.poseTurnRight(ctx, t, pose)
  quarry.burnCarriedFuel(t)
  local after = ctx and ctx.fuelLevel and ctx.fuelLevel() or 0
  if required and after <= before and not sucked and not fueled and not quarry.inventoryHasFuel(t) then
    return false, "no fuel in chest"
  end
  return true
end

function quarry.rowEndX(job)
  return (job.dirX < 0) and 0 or (job.width - 1)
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
    job.phase = "turning_row"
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

function quarry.wholeLayerBedrock(ctx, job, layer)
  if ctx.world then return quarry.layerAllBedrock(ctx.world, job, layer) end
  if job.bedrockLayers and job.bedrockLayers[layer] then return true end
  return false
end

function quarry.checkProgress(ctx, pose, job)
  local ph = job.phase or ""
  if ph:find("^finish_", 1) or ph:find("^service_", 1) then return true end
  local key = (pose.x or 0) .. "," .. (pose.y or 0) .. "," .. (pose.z or 0) .. ":" .. (job.cellsDone or 0)
  if ctx._progressKey == key then
    ctx._progressStall = (ctx._progressStall or 0) + 1
  else
    ctx._progressStall = 0
    ctx._progressKey = key
  end
  if ctx._progressStall >= quarry.NO_PROGRESS_LIMIT then
    return false, "no progress (stalled in " .. tostring(job.phase) .. ")"
  end
  return true
end

function quarry.checkFuelHome(ctx, pose, margin, t)
  if not ctx.fuelLevel or not ctx._headingHome then return true end
  if t then quarry.burnCarriedFuel(t) end
  local fuel = ctx.fuelLevel()
  if fuel == 999999 then return true end
  local need = quarry.fuelToReachHome(ctx.job, pose, 0)
  if fuel <= 0 then
    return false, ("out of fuel at %d,%d,%d"):format(pose.x, pose.y, pose.z)
  end
  if fuel < need then
    return false, ("out of fuel at %d,%d,%d"):format(pose.x, pose.y, pose.z)
  end
  return true
end

--------------------------------------------------------------------------------
-- Engine tick
--------------------------------------------------------------------------------
function quarry.engineTick(ctx)
  local job, t = ctx.job, ctx.turtle
  local pose = job.pose
  local canBreak, world = ctx.canBreak, ctx.world

  local function save()
    if not ctx._dirty and not job._dirty then return end
    job.stepIndex = (job.stepIndex or 0) + 1
    if ctx.onSave and ctx.onSave(job) == false then return end
    ctx._dirty = false
    job._dirty = false
  end

  local function stop(reason, alertKind)
    job.status = reason
    job.stopReason = reason
    if ctx.onStop then ctx.onStop(reason, alertKind) end
    return false, reason
  end

  if job.status ~= "running" then return false, job.status end

  local rok, rerr = quarry.resolveJournal(ctx)
  if not rok then
    if rerr:find("position uncertain", 1, true) then
      return stop(rerr, "turtle_stuck")
    end
    return stop(rerr or "stuck", "turtle_stuck")
  end

  if ctx._lastPhase ~= job.phase then
    ctx._lastPhase = job.phase
    ctx._progressKey = nil
    ctx._progressStall = 0
  end

  local pok, perr = quarry.checkProgress(ctx, pose, job)
  if not pok then
    print(perr)
    return stop("stuck", "turtle_stuck")
  end

  quarry.tryFinishResume(ctx)

  if ctx.fuelLevel and ctx.fuelLevel() <= 0 and not ctx.inService then
    return stop(("out of fuel at %d,%d,%d"):format(pose.x, pose.y, pose.z), "turtle_stuck")
  end

  if not ctx.inService and ctx.needsService and ctx.needsService() then
    job.resume = {
      layer = job.layer, row = job.row, col = job.col, dirX = job.dirX,
      phase = job.phase, pose = quarry.poseSnapshot(pose),
    }
    job.service = true
    job.phase = "service_home"
    quarry.markDirty(ctx)
    return true
  end

  if job.service then
    ctx._headingHome = true
    if job.phase == "service_home" then
      if not quarry.atHomePosition(pose) then
        local fok, ferr = quarry.checkFuelHome(ctx, pose, ctx.homeMargin, t)
        if not fok then return stop(ferr, "turtle_stuck") end
        if not quarry.travelStep(ctx, t, pose, 0, 0, 0, canBreak, "home") then
          return stop("stuck", "turtle_stuck")
        end
        quarry.markDirty(ctx); save(); return true
      end
      if pose.f ~= 0 then
        if not quarry.faceStep(ctx, pose, 0, t) then return stop("stuck", "turtle_stuck") end
        save(); return true
      end
      ctx._headingHome = false
      quarry.markDirty(ctx); save(); job.phase = "service_dump"; return true
    elseif job.phase == "service_dump" then
      quarry.dumpBehind(ctx, t, pose); quarry.markDirty(ctx); save(); job.phase = "service_refuel"; return true
    elseif job.phase == "service_refuel" then
      local rok, rerr = quarry.refuelLeft(ctx, t, pose, true)
      if not rok then return stop(rerr, "turtle_stuck") end
      quarry.markDirty(ctx); save(); job.phase = "service_return"; return true
    elseif job.phase == "service_return" then
      local r = job.resume
      if not r or not r.pose then
        job.service = false
        job.resume = nil
        quarry.markDirty(ctx); save()
        return true
      end
      if pose.x ~= r.pose.x or pose.z ~= r.pose.z or pose.y ~= r.pose.y then
        if not quarry.travelStep(ctx, t, pose, r.pose.x, r.pose.y, r.pose.z, canBreak, "to") then
          return stop("stuck", "turtle_stuck")
        end
        quarry.markDirty(ctx); save(); return true
      end
      if pose.f ~= r.pose.f then
        if not quarry.faceStep(ctx, pose, r.pose.f, t) then return stop("stuck", "turtle_stuck") end
        save(); return true
      end
      job.layer, job.row, job.col, job.dirX, job.phase =
        r.layer, r.row, r.col, r.dirX, r.phase
      job.service = false
      job.resume = nil
      quarry.markDirty(ctx); save()
      return true
    end
  end

  if job.phase == "finish" then job.phase = "finish_home" end
  if job.phase == "finish_home" then
    ctx._headingHome = true
    if not quarry.atHomePosition(pose) then
      local fok, ferr = quarry.checkFuelHome(ctx, pose, ctx.homeMargin, t)
      if not fok then return stop(ferr, "turtle_stuck") end
      if not quarry.travelStep(ctx, t, pose, 0, 0, 0, canBreak, "home") then
        return stop("stuck", "turtle_stuck")
      end
      quarry.markDirty(ctx); save(); return true
    end
    if pose.f ~= 0 then
      if not quarry.faceStep(ctx, pose, 0, t) then return stop("stuck", "turtle_stuck") end
      save(); return true
    end
    ctx._headingHome = false
    quarry.markDirty(ctx); save(); job.phase = "finish_dump"; return true
  end
  if job.phase == "finish_dump" then
    quarry.dumpBehind(ctx, t, pose); quarry.markDirty(ctx); save(); job.phase = "finish_refuel"; return true
  end
  if job.phase == "finish_refuel" then
    local rok, rerr = quarry.refuelLeft(ctx, t, pose, false)
    if not rok then return stop(rerr, "turtle_stuck") end
    quarry.markDirty(ctx); save(); job.phase = "finish_done"; return true
  end
  if job.phase == "finish_done" then
    if not quarry.coverageComplete(job) then
      return stop("incomplete", "turtle_stuck")
    end
    if not quarry.atHomePosition(pose) then
      return stop("incomplete", "turtle_stuck")
    end
    if pose.f ~= 0 then
      if not quarry.faceStep(ctx, pose, 0, t) then return stop("stuck", "turtle_stuck") end
      quarry.markDirty(ctx); save(); return true
    end
    job.status = "complete"
    if ctx.onStop then ctx.onStop("complete", "quarry_done") end
    return false, "complete"
  end

  if job.phase == "bedrock_home" then
    ctx._headingHome = true
    if not quarry.atHomePosition(pose) then
      local fok, ferr = quarry.checkFuelHome(ctx, pose, ctx.homeMargin, t)
      if not fok then return stop(ferr, "turtle_stuck") end
      if not quarry.travelStep(ctx, t, pose, 0, 0, 0, canBreak, "home") then
        return stop("stuck", "turtle_stuck")
      end
      quarry.markDirty(ctx); save(); return true
    end
    if pose.f ~= 0 then
      if not quarry.faceStep(ctx, pose, 0, t) then return stop("stuck", "turtle_stuck") end
      save(); return true
    end
    ctx._headingHome = false
    quarry.dumpBehind(ctx, t, pose)
    quarry.markDirty(ctx); save()
    return stop("bedrock", "bedrock")
  end

  if job.phase == "enter_layer" then
    if job.layer == 0 and job.cellsDone == 0 then
      if pose.f ~= 0 then
        if not quarry.faceStep(ctx, pose, 0, t) then return stop("stuck", "turtle_stuck") end
        save(); return true
      end
      if pose.z < 1 then
        if quarry.travelStep(ctx, t, pose, 0, 0, 1, canBreak, "to") then
          quarry.markDirty(ctx); save()
        end
        return true
      end
    end
    job.phase = "to_cell"
  end

  if job.phase == "descend_layer" then
    if pose.y >= job.layer then
      quarry.markDirty(ctx); save(); job.phase = "to_cell"; return true
    end
    local dok, dreason = quarry.digDownChecked(ctx, t, pose, canBreak, job)
    if not dok then
      if dreason == "bedrock" then
        quarry.markDirty(ctx); job.phase = "bedrock_home"; save(); return true
      end
      return stop("stuck", "turtle_stuck")
    end
    if quarry.poseDown(ctx, t, pose) then
      quarry.markDirty(ctx); save(); job.phase = "to_cell"
    end
    return true
  end

  if job.phase == "turning_row" then
    local targetZ = quarry.worldZ(job.row)
    if targetZ < 1 then return stop("stuck", "turtle_stuck") end
    local endX = quarry.rowEndX(job)
    if pose.x ~= endX or pose.y ~= job.layer then
      if not quarry.travelStep(ctx, t, pose, endX, job.layer, pose.z, canBreak, "to") then
        return stop("stuck", "turtle_stuck")
      end
      quarry.markDirty(ctx); save(); return true
    end
    if pose.z < targetZ then
      if pose.f ~= 0 then
        if not quarry.faceStep(ctx, pose, 0, t) then return stop("stuck", "turtle_stuck") end
        save(); return true
      end
      quarry.digFrontChecked(ctx, t, pose, canBreak, job)
      if not quarry.poseForward(ctx, t, pose) then save(); return true end
      if pose.z < 1 then return stop("stuck", "turtle_stuck") end
      save(); return true
    end
    if pose.z > targetZ then
      return stop("stuck", "turtle_stuck")
    end
    local rowFace = (job.dirX > 0) and 1 or 3
    if pose.f ~= rowFace then
      if not quarry.faceStep(ctx, pose, rowFace, t) then return stop("stuck", "turtle_stuck") end
      save(); return true
    end
    quarry.markDirty(ctx); save(); job.phase = "to_cell"; return true
  end

  if job.phase == "to_cell" then
    local cx, cz, layer, wz, wy = quarry.targetCell(job)
    if pose.x ~= cx or pose.z ~= wz or pose.y ~= layer then
      if wz < 1 then return stop("stuck", "turtle_stuck") end
      if not quarry.travelStep(ctx, t, pose, cx, layer, wz, canBreak, "to") then
        return stop("stuck", "turtle_stuck")
      end
      quarry.markDirty(ctx); save()
      return true
    end
    job.phase = "mine_cell"
  end

  if job.phase == "mine_cell" then
    local cx, cz, layer, wz, wy = quarry.targetCell(job)
    if not quarry.inQuarryBounds(job, cx, cz, layer) then
      return stop("stuck", "turtle_stuck")
    end
    for _ = 1, 24 do
      if not (t.detectDown and t.detectDown()) then break end
      local ok, reason = quarry.digDownChecked(ctx, t, pose, canBreak, job)
      if not ok then break end
    end
    local ok, reason = quarry.digDownChecked(ctx, t, pose, canBreak, job)
    if not ok then
      if reason == "bedrock" then
        job.skipped[quarry.cellKey(cx, cz, layer)] = true
        job.cellsDone = job.cellsDone + 1
        quarry.markDirty(ctx)
        if ctx.onCellDug then ctx.onCellDug(cx, cz, layer, true) end
        if quarry.markBedrockSkip(job, layer) then
          job.phase = "bedrock_home"
          quarry.markDirty(ctx); save()
          return true
        end
        quarry.advanceCursor(job)
        if job.phase ~= "finish" and job.phase ~= "descend_layer" and job.phase ~= "turning_row" then
          job.phase = "to_cell"
        end
        quarry.markDirty(ctx); save()
        return true
      end
      if reason == "home" then return stop("stuck", "turtle_stuck") end
      return stop("stuck", "turtle_stuck")
    end
    if world and world.markDug then world:markDug(cx, cz, layer) end
    job.coverage[quarry.cellKey(cx, cz, layer)] = true
    if ctx.onCellDug then ctx.onCellDug(cx, cz, layer, false) end
    job.cellsDone = job.cellsDone + 1
    quarry.markDirty(ctx)
    quarry.advanceCursor(job)
    if job.phase ~= "finish" and job.phase ~= "descend_layer" and job.phase ~= "turning_row" then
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