--[[
  lib/oiltech_quarry.lua  -  Quarry state machine + pose (testable)
  Titan-Version: 1.2.0
]]

local quarry = {}
quarry.VERSION = "1.2.0"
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
  if ctx.onJournal then ctx.onJournal("before", job)
  elseif ctx.onSave then ctx.onSave(job) end
end

function quarry.journalAfter(ctx)
  ctx.job.intent = nil
  if ctx.onJournal then ctx.onJournal("after", ctx.job)
  elseif ctx.onSave then ctx.onSave(ctx.job) end
end

function quarry.wrapAction(ctx, pending, fn)
  quarry.journalBefore(ctx, pending)
  local ok = fn()
  if ok then quarry.journalAfter(ctx) end
  return ok
end

function quarry.resolveGpsFacing(ctx)
  if ctx.gpsFacing then return ctx.gpsFacing() end
  if gps and peripheral and peripheral.find then
    local ok, x, y, z = pcall(function() return gps.locate(2, false) end)
    if ok and x and ctx.probeFacing then return ctx.probeFacing(x, y, z) end
  end
  return nil
end

function quarry.resolveJournal(ctx)
  local job = ctx.job
  local intent = job.intent
  if not intent or not intent.pending then return true end
  local pose = job.pose
  local fuel = ctx.fuelLevel and ctx.fuelLevel() or 0

  if quarry.MOVE_PENDING[intent.pending] then
    if fuel == intent.fuelBefore - 1 then
      quarry.restorePose(pose, intent.poseBefore)
      quarry.applyMoveDelta(pose, intent.pending)
      job.intent = nil
      if ctx.onSave then ctx.onSave(job) end
      return true
    end
    if fuel == intent.fuelBefore then
      quarry.restorePose(pose, intent.poseBefore)
      job.intent = nil
      if ctx.onSave then ctx.onSave(job) end
      return true
    end
    return false, "position uncertain - re-home the turtle"
  end

  if quarry.TURN_PENDING[intent.pending] then
    local f = quarry.resolveGpsFacing(ctx)
    if f then
      pose.f = f
      job.intent = nil
      if ctx.onSave then ctx.onSave(job) end
      return true
    end
    return false, "position uncertain - re-home the turtle"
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
    local ok, data = false, nil
    if t.inspectDown then ok, data = t.inspectDown() end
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

function quarry.moveToward(ctx, t, pose, tx, ty, tz, canBreak)
  canBreak = canBreak or function() return true end
  if ctx then ctx._allowHomeZ = (tx == 0 and ty == pose.y and tz == 0) end
  if pose.y > ty then return quarry.poseUp(ctx, t, pose) end
  if pose.y < ty then
    local ok, _ = quarry.digDownChecked(t, pose, canBreak)
    if not ok then return false end
    return quarry.poseDown(ctx, t, pose)
  end
  if pose.x < tx then
    quarry.faceTo(ctx, pose, 1, t)
    local ok, _ = quarry.digFrontChecked(t, pose, canBreak)
    if not ok then return false end
    return quarry.poseForward(ctx, t, pose)
  end
  if pose.x > tx then
    quarry.faceTo(ctx, pose, 3, t)
    local ok, _ = quarry.digFrontChecked(t, pose, canBreak)
    if not ok then return false end
    return quarry.poseForward(ctx, t, pose)
  end
  if pose.z < tz then
    quarry.faceTo(ctx, pose, 0, t)
    local ok, _ = quarry.digFrontChecked(t, pose, canBreak)
    if not ok then return false end
    return quarry.poseForward(ctx, t, pose)
  end
  if pose.z > tz then
    if tz < 1 and not (ctx and ctx._allowHomeZ) then return false end
    quarry.faceTo(ctx, pose, 2, t)
    local ok, _ = quarry.digFrontChecked(t, pose, canBreak)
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

function quarry.refuelLeft(ctx, t, pose)
  quarry.poseTurnLeft(ctx, t, pose)
  for _ = 1, 16 do
    if t.suck(8) then break end
  end
  for slot = 1, 16 do
    t.select(slot)
    if t.refuel and t.refuel(1) then end
  end
  quarry.poseTurnRight(ctx, t, pose)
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

function quarry.checkProgress(ctx, pose, job)
  local key = (job.phase or "") .. ":" .. pose.x .. "," .. pose.y .. "," .. pose.z .. "," .. pose.f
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

function quarry.checkFuelHome(ctx, pose, margin)
  if not ctx.fuelLevel or not ctx._headingHome then return true end
  local fuel = ctx.fuelLevel()
  if fuel == 999999 then return true end
  local ot = ctx.oiltech
  local need = ot and ot.fuelReserveNeeded(pose, margin or 40, 1) or 0
  if fuel <= 0 then
    return false, ("out of fuel at %d,%d,%d"):format(pose.x, pose.y, pose.z)
  end
  if ctx._headingHome and need > 0 and fuel < need then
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

  local rok, rerr = quarry.resolveJournal(ctx)
  if not rok then
    if rerr:find("position uncertain", 1, true) then
      return stop(rerr, "turtle_stuck")
    end
    return stop(rerr or "stuck", "turtle_stuck")
  end

  local pok, perr = quarry.checkProgress(ctx, pose, job)
  if not pok then
    print(perr)
    return stop("stuck", "turtle_stuck")
  end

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
    return true
  end

  if job.service then
    ctx._headingHome = true
    if job.phase == "service_home" then
      if not quarry.atHomePosition(pose) then
        local fok, ferr = quarry.checkFuelHome(ctx, pose, ctx.homeMargin)
        if not fok then return stop(ferr, "turtle_stuck") end
        if not quarry.moveToward(ctx, t, pose, 0, 0, 0, canBreak) then
          return stop("stuck", "turtle_stuck")
        end
        save(); return true
      end
      if pose.f ~= 0 then
        if not quarry.faceStep(ctx, pose, 0, t) then return stop("stuck", "turtle_stuck") end
        save(); return true
      end
      ctx._headingHome = false
      save(); job.phase = "service_dump"; return true
    elseif job.phase == "service_dump" then
      quarry.dumpBehind(ctx, t, pose); save(); job.phase = "service_refuel"; return true
    elseif job.phase == "service_refuel" then
      quarry.refuelLeft(ctx, t, pose); save(); job.phase = "service_return"; return true
    elseif job.phase == "service_return" then
      local r = job.resume
      if not r or not r.pose then
        job.service = false
        job.resume = nil
        save()
        return true
      end
      if pose.x ~= r.pose.x or pose.z ~= r.pose.z or pose.y ~= r.pose.y then
        if not quarry.moveToward(ctx, t, pose, r.pose.x, r.pose.y, r.pose.z, canBreak) then
          return stop("stuck", "turtle_stuck")
        end
        save(); return true
      end
      if pose.f ~= r.pose.f then
        if not quarry.faceStep(ctx, pose, r.pose.f, t) then return stop("stuck", "turtle_stuck") end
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
    ctx._headingHome = true
    if not quarry.atHomePosition(pose) then
      local fok, ferr = quarry.checkFuelHome(ctx, pose, ctx.homeMargin)
      if not fok then return stop(ferr, "turtle_stuck") end
      if not quarry.moveToward(ctx, t, pose, 0, 0, 0, canBreak) then return stop("stuck", "turtle_stuck") end
      save(); return true
    end
    if pose.f ~= 0 then
      if not quarry.faceStep(ctx, pose, 0, t) then return stop("stuck", "turtle_stuck") end
      save(); return true
    end
    ctx._headingHome = false
    save(); job.phase = "finish_dump"; return true
  end
  if job.phase == "finish_dump" then
    quarry.dumpBehind(ctx, t, pose); save(); job.phase = "finish_refuel"; return true
  end
  if job.phase == "finish_refuel" then
    quarry.refuelLeft(ctx, t, pose); save(); job.phase = "finish_done"; return true
  end
  if job.phase == "finish_done" then
    if not quarry.coverageComplete(job) then
      return stop("incomplete", "turtle_stuck")
    end
    job.status = "complete"
    if ctx.onStop then ctx.onStop("complete", "quarry_done") end
    return false, "complete"
  end

  if job.phase == "bedrock_home" then
    ctx._headingHome = true
    if not quarry.atHomePosition(pose) then
      local fok, ferr = quarry.checkFuelHome(ctx, pose, ctx.homeMargin)
      if not fok then return stop(ferr, "turtle_stuck") end
      if not quarry.moveToward(ctx, t, pose, 0, 0, 0, canBreak) then return stop("stuck", "turtle_stuck") end
      save(); return true
    end
    if pose.f ~= 0 then
      if not quarry.faceStep(ctx, pose, 0, t) then return stop("stuck", "turtle_stuck") end
      save(); return true
    end
    ctx._headingHome = false
    quarry.dumpBehind(ctx, t, pose)
    save()
    return stop("bedrock", "bedrock")
  end

  if job.phase == "enter_layer" then
    if job.layer == 0 and job.cellsDone == 0 then
      if pose.f ~= 0 then
        if not quarry.faceStep(ctx, pose, 0, t) then return stop("stuck", "turtle_stuck") end
        save(); return true
      end
      if pose.z < 1 then
        if not quarry.digFrontChecked(t, pose, canBreak) then save(); return true end
        if quarry.poseForward(ctx, t, pose) then save() end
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
    if quarry.poseDown(ctx, t, pose) then
      save()
      job.phase = "to_cell"
    end
    return true
  end

  if job.phase == "turning_row" then
    local targetZ = quarry.worldZ(job.row)
    if targetZ < 1 then return stop("stuck", "turtle_stuck") end
    local endX = quarry.rowEndX(job)
    if pose.x ~= endX or pose.y ~= job.layer then
      if not quarry.moveToward(ctx, t, pose, endX, job.layer, pose.z, canBreak) then
        return stop("stuck", "turtle_stuck")
      end
      save(); return true
    end
    if pose.z < targetZ then
      if pose.f ~= 0 then
        if not quarry.faceStep(ctx, pose, 0, t) then return stop("stuck", "turtle_stuck") end
        save(); return true
      end
      quarry.digFrontChecked(t, pose, canBreak)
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
    save(); job.phase = "to_cell"; return true
  end

  if job.phase == "to_cell" then
    local cx, cz, layer, wz, wy = quarry.targetCell(job)
    if pose.x ~= cx or pose.z ~= wz or pose.y ~= layer then
      if wz < 1 then return stop("stuck", "turtle_stuck") end
      if not quarry.moveToward(ctx, t, pose, cx, layer, wz, canBreak) then
        return stop("stuck", "turtle_stuck")
      end
      save()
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
        if job.phase ~= "finish" and job.phase ~= "descend_layer" and job.phase ~= "turning_row" then
          job.phase = "to_cell"
        end
        save()
        return true
      end
      return stop("stuck", "turtle_stuck")
    end
    if world and world.markDug then world:markDug(cx, cz, layer) end
    job.coverage[quarry.cellKey(cx, cz, layer)] = true
    if ctx.onCellDug then ctx.onCellDug(cx, cz, layer, false) end
    job.cellsDone = job.cellsDone + 1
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