--[[
  oiltech/managers/alert_receiver.lua  -  Rednet alert receiver (pocket / computer)
  Titan-Version: 1.0.1
]]

local CFG_PATH = "oiltech_alert_receiver.cfg"
local VERSION = "1.0.1"

local ot = dofile("lib/oiltech.lua")
local cfg = ot.loadCfg(CFG_PATH, {
  allowedSenders = {},
  speakerVolume = 1.0,
  history = {},
})

local function saveCfg() ot.saveCfg(CFG_PATH, cfg) end

local function playAlert(kind)
  local sp = peripheral.find("speaker")
  if not sp or not sp.playNote then return end
  local inst, pitch = "bit", 18
  if kind == "tank_high" then inst, pitch = "bell", 20
  elseif kind == "turtle_stuck" then inst, pitch = "bass", 12
  end
  local vol = cfg.speakerVolume or 1
  pcall(function() sp.playNote(inst, vol, pitch) end)
end

local function pushHistory(entry)
  cfg.history = cfg.history or {}
  table.insert(cfg.history, 1, entry)
  while #cfg.history > 20 do table.remove(cfg.history) end
  saveCfg()
end

local function drawUI(last)
  term.clear()
  term.setCursorPos(1, 1)
  print("Oil Alerts v" .. VERSION)
  local allow = #cfg.allowedSenders > 0 and table.concat(cfg.allowedSenders, ",") or "(empty — ignoring all)"
  print("Allow: " .. allow)
  if last then
    print("LAST " .. last.kind .. ": " .. last.message)
    print("  #" .. tostring(last.from) .. " " .. tostring(last.label))
  end
  for i, e in ipairs(cfg.history or {}) do
    if i > 6 then break end
    print(("- %s %s"):format(e.kind, e.message:sub(1, 28)))
  end
end

if not ot.ensureWireless() then
  print("Wireless modem required.")
  return
end

local cli = { ... }
for i = 1, #cli do
  if cli[i] == "allow" and cli[i + 1] == "add" and cli[i + 2] then
    cfg.allowedSenders[#cfg.allowedSenders + 1] = tonumber(cli[i + 2])
    saveCfg()
  end
end

drawUI(nil)
local last = nil
print("Listening (Ctrl+T quit).")

local okListen, listenErr = pcall(function()
  while true do
    local id, msg, proto = rednet.receive(ot.PROTO_ALERT, 1)
    if id and proto == ot.PROTO_ALERT and ot.isAllowedSender(cfg, id) then
      local parsed = ot.parseAlertMessage(msg)
      if parsed then
        last = {
          kind = parsed.kind,
          message = parsed.message,
          from = id,
          label = parsed.label or ("#" .. id),
        }
        pushHistory(last)
        playAlert(last.kind)
        drawUI(last)
      end
    end
  end
end)
if not okListen and tostring(listenErr):find("Terminated") then
  -- Ctrl+T
elseif not okListen then
  error(listenErr, 0)
end