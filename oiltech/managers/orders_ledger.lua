--[[
  oiltech/managers/orders_ledger.lua  -  Customer orders + ledger board
  Titan-Version: 1.0.0

  Tracks orders on disk (oiltech_orders.cfg). Monitor board + terminal UI.
  Hook point for future banking (see integrateBanking below).

  Config: oiltech_orders_ledger.cfg
]]

local CFG_PATH = "oiltech_orders_ledger.cfg"
local ORDERS_PATH = "oiltech_orders.cfg"
local VERSION = "1.0.0"

local ot = dofile("lib/oiltech.lua")

-- Future banking integration: replace this no-op with your mesh/bank client.
local function integrateBanking(order, event)
  -- event: "created" | "paid" | "closed"
  -- order: { id, customer, item, qty, price, paid, due, date, status }
  return false
end

local defaults = {
  title = "Orders Board",
  currency = "coins",
}
local cfg = ot.loadCfg(CFG_PATH, defaults)
local orders = {}
local paletteOn = false
local C = ot.DEX5_COLORS()

local function saveCfg() ot.saveCfg(CFG_PATH, cfg) end

local function loadOrders()
  orders = {}
  if not fs.exists(ORDERS_PATH) then return end
  local f = fs.open(ORDERS_PATH, "r")
  if not f then return end
  local ok, d = pcall(textutils.unserialize, f.readAll())
  f.close()
  if ok and type(d) == "table" then orders = d end
end

local function saveOrders()
  local f = fs.open(ORDERS_PATH, "w")
  if f then f.write(textutils.serialize(orders)); f.close() end
end

local function nextId()
  local m = 0
  for _, o in ipairs(orders) do m = math.max(m, tonumber(o.id) or 0) end
  return m + 1
end

local function addOrder(customer, item, qty, price)
  local o = {
    id = nextId(),
    customer = customer,
    item = item,
    qty = tonumber(qty) or 1,
    price = tonumber(price) or 0,
    paid = false,
    due = tonumber(price) or 0,
    date = os.date("%Y-%m-%d"),
    status = "open",
  }
  orders[#orders + 1] = o
  saveOrders()
  integrateBanking(o, "created")
  return o
end

local function drawBoard()
  local out, isMon = ot.findMonitor()
  if not out then out = term.current(); isMon = false end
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
    local o = orders[i]
    if o.status ~= "closed" then
      local line = ("%-3d%-12s%-14s%4d %s %5d"):format(
        o.id, tostring(o.customer):sub(1, 12), tostring(o.item):sub(1, 14),
        o.qty, o.paid and "Y" or "N", o.due or 0)
      ot.textAt(out, 1, row, line:sub(1, w), C.text, (shown % 2 == 0) and C.bg or colors.gray)
      row = row + 1
      shown = shown + 1
    end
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
      print(("%d %s %s x%d %s due=%d [%s]"):format(
        o.id, o.date, o.customer, o.qty, o.item, o.due or 0, o.status))
    end
  elseif cmd == "board" or cmd == "run" then
    while true do drawBoard(); sleep(3) end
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
local cli = { ... }
if cli[1] == "board" or cli[1] == "run" then
  while true do drawBoard(); sleep(3) end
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

if paletteOn then ot.restorePalette() end