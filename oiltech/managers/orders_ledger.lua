--[[
  oiltech/managers/orders_ledger.lua  -  Customer orders + ledger board
  Titan-Version: 1.0.1
]]

local CFG_PATH = "oiltech_orders_ledger.cfg"
local ORDERS_PATH = "oiltech_orders.cfg"
local VERSION = "1.0.1"
local CLI = { ... }

local ot = dofile("lib/oiltech.lua")

local function integrateBanking(order, event)
  return false
end

local defaults = { title = "Orders Board", currency = "coins" }
local cfg = ot.loadCfg(CFG_PATH, defaults)
local orders = {}
local paletteOn = false
local monitorOut = nil
local C = ot.DEX5_COLORS()

local function saveCfg() ot.saveCfg(CFG_PATH, cfg) end

local function loadOrders()
  orders = {}
  local data = ot.atomicLoadSerialized(ORDERS_PATH)
  if type(data) == "table" then
    for _, row in ipairs(data) do
      local n = ot.normalizeOrderRow(row)
      if n then orders[#orders + 1] = n end
    end
  end
end

local function saveOrders()
  ot.atomicSerializeWrite(ORDERS_PATH, orders)
end

local function nextId()
  local m = 0
  for _, o in ipairs(orders) do m = math.max(m, tonumber(o.id) or 0) end
  return m + 1
end

local function addOrder(customer, item, qty, price)
  local o = ot.normalizeOrderRow({
    id = nextId(),
    customer = customer,
    item = item,
    qty = qty,
    price = price,
    paid = false,
    due = price,
    date = os.date("%Y-%m-%d"),
    status = "open",
  })
  orders[#orders + 1] = o
  saveOrders()
  integrateBanking(o, "created")
  return o
end

local function cleanupDex5()
  if paletteOn and monitorOut then
    ot.restorePalette(monitorOut)
    paletteOn = false
    monitorOut = nil
  end
end

local function drawBoard()
  local out, isMon = ot.findMonitor()
  if not out then out = term.current(); isMon = false
  else monitorOut = out end
  if isMon and not paletteOn then paletteOn = ot.applyDex5(out) or paletteOn end
  local w, h = out.getSize()
  ot.fill(out, 1, 1, w, 1, C.accentFg, C.purple)
  ot.textAt(out, 2, 1, cfg.title:sub(1, w - 2), C.accentFg, C.purple)
  local row = 2
  ot.textAt(out, 1, row, ("#  Customer     Item           Qty  Paid  Due"):sub(1, w), C.sky, C.bg)
  row = row + 1
  local shown = 0
  for i = #orders, 1, -1 do
    if row > h then break end
    local o = ot.normalizeOrderRow(orders[i])
    if o and o.status ~= "closed" then
      local line = ("%-3d%-12s%-14s%4d %s %5d"):format(
        o.id, o.customer:sub(1, 12), o.item:sub(1, 14),
        o.qty, o.paid and "Y" or "N", o.due or 0)
      ot.textAt(out, 1, row, line:sub(1, w), C.text, (shown % 2 == 0) and C.bg or colors.gray)
      row = row + 1
      shown = shown + 1
    end
  end
end

local function boardLoop()
  while true do
    drawBoard()
    local timer = os.startTimer(3)
    repeat
      local e = { os.pullEvent() }
      if e[1] == "terminate" then cleanupDex5(); return end
    until e[1] == "timer"
  end
end

local function dispatch(args)
  local cmd = (args[1] or ""):lower()
  if cmd == "add" and args[2] and args[3] then
    addOrder(args[2], args[3], args[4], args[5])
    print("Order added.")
  elseif cmd == "paid" and args[2] then
    local id = tonumber(args[2])
    for _, o in ipairs(orders) do
      if o.id == id then o.paid = true; o.due = 0; integrateBanking(o, "paid"); saveOrders(); print("Marked paid") end
    end
  elseif cmd == "close" and args[2] then
    local id = tonumber(args[2])
    for _, o in ipairs(orders) do
      if o.id == id then o.status = "closed"; integrateBanking(o, "closed"); saveOrders(); print("Closed") end
    end
  elseif cmd == "list" then
    for _, o in ipairs(orders) do
      local r = ot.normalizeOrderRow(o)
      if r then
        print(("%d %s %s x%d %s due=%d [%s]"):format(
          r.id, r.date, r.customer, r.qty, r.item, r.due or 0, r.status))
      end
    end
  elseif cmd == "board" or cmd == "run" then boardLoop()
  elseif cmd == "title" and args[2] then
    cfg.title = table.concat(args, " ", 2); saveCfg()
  elseif cmd == "help" or cmd == "" then
    print("add <customer> <item> [qty] [price] | paid <id> | close <id> | list | board")
  elseif cmd == "exit" then return false
  else
    print("help")
  end
  return true
end

loadOrders()
local okMain, errMain = pcall(function()
  if CLI[1] == "board" or CLI[1] == "run" then boardLoop()
  else
    print("Orders & Ledger v" .. VERSION)
    while true do
      write("orders> ")
      local line = read()
      if not line then break end
      local a = {}
      for w in line:gmatch("%S+") do a[#a + 1] = w end
      if #a > 0 and not dispatch(a) then break end
    end
  end
end)
cleanupDex5()
if not okMain then error(errMain, 0) end