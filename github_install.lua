--[[
  github_install.lua  -  Install the Titan system straight from a GitHub repo
  Titan-Version: 1.2.25

  Point RAW_BASE at your repo's raw content root, then on each Minecraft device:

      wget run https://raw.githubusercontent.com/YOU/REPO/main/github_install.lua

  (or `wget ... github_install.lua` then run it). It asks what the device is,
  pulls that role's files from GitHub (creating lib/ as needed), offers a
  startup.lua, and can launch it.

  Advanced (color) pocket computers get a tap-friendly tile GUI. Advanced
  computers with a color monitor redirect the picker to the monitor (touch
  tiles + UP/DOWN scroll buttons). Other devices keep the classic text menu.

  GitHub is a public HTTPS host, so it's on CC: Tweaked's allow-list by default -
  no config changes needed. Use the RAW url (raw.githubusercontent.com), NOT the
  github.com "blob" page.
]]

--==============================================================================
-- 1) SET THIS to your repo's raw root (keep the trailing slash).
--    Format: https://raw.githubusercontent.com/<user>/<repo>/<branch>/
--==============================================================================
local RAW_BASE = "https://raw.githubusercontent.com/TitanBCXR/MinecraftLua/main/"

--==============================================================================
-- 2) Roles -> which files they need + what to auto-run (matches the README)
--==============================================================================
local KEEP_ALL = {
  "lib/titan.lua", "lib/titan_ui.lua", "datacenter.lua", "console.lua", "admin.lua",
  "router.lua", "router_main.lua", "router_modem.lua",
  "lib/router_hub_net.lua", "lib/router_hub_ui.lua", "lib/router_hub_cmd.lua",
  "quarry/workers/offline_miner.lua", "quarry/workers/strip_miner.lua",
  "quarry/workers/cell_scanner.lua",
  "quarry/managers/offline_site.lua",
  "storage/managers/storage_manager.lua", "storage/workers/storage_builder.lua",
  "storage/managers/storage_atm.lua", "storage/managers/storage_clutch.lua",
  "storage/managers/factory_admin.lua", "storage/workers/factory_clutch.lua",
  "storage_manager.lua", "storage_builder.lua", "storage_atm.lua", "storage_clutch.lua",
  "factory_clutch.lua", "factory_admin.lua",
  "offline_miner.lua", "offline_site.lua", "exclude.txt",
  "perimeter_sensor.lua", "perimeter_manager.lua", "tetris.lua", "minesweeper.lua",
  "sandstorm.lua", "luigi_poker.lua", "higher_lower.lua", "slots.lua",
  "lib/casino.lua", "lib/games_economy.lua",
  "games/managers/currency_manager.lua", "currency_manager.lua",
  "games/managers/casino_atm.lua", "casino_atm.lua",
  "games.lua", "games_catalog.lua", "games_install.lua", "host.lua", "versions.lua",
  "image_loader.lua", "lib/png.lua", "image_remote.lua", "web_browser.lua",
  "lib/oiltech.lua", "lib/oiltech_quarry.lua", "oiltech/README.md",
  "oiltech/managers/tank_dashboard.lua", "oiltech/managers/auto_pump.lua",
  "oiltech/managers/request_terminal.lua", "oiltech/managers/orders_ledger.lua",
  "oiltech/managers/alert_receiver.lua", "oiltech/workers/oil_quarry.lua",
  "oiltech_tank_dashboard.lua", "oiltech_auto_pump.lua", "oiltech_request_terminal.lua",
  "oiltech_orders_ledger.lua", "oiltech_alert_receiver.lua", "oiltech_quarry.lua",
}

-- Full suite installed by the Games launcher role (keeps itself + catalog updated).
local GAMES_SUITE = {
  "games.lua", "games_catalog.lua", "versions.lua", "lib/titan.lua",
  "lib/casino.lua", "lib/games_economy.lua",
  "tetris.lua", "minesweeper.lua", "luigi_poker.lua", "higher_lower.lua", "slots.lua",
}

local GAMES = {
  { key = "0", name = "Games launcher (all + auto-update)", run = "games.lua",
    files = GAMES_SUITE },
  { key = "1", name = "Tetris (pocket / monitor + music)", run = "tetris.lua",
    files = { "lib/titan.lua", "tetris.lua", "versions.lua" } },
  { key = "2", name = "Minesweeper (pocket / monitor)", run = "minesweeper.lua",
    files = { "minesweeper.lua" } },
  { key = "3", name = "Luigi Picture Poker (pocket)", run = "luigi_poker.lua",
    files = { "luigi_poker.lua", "lib/casino.lua" } },
  { key = "4", name = "Higher / Lower Poker", run = "higher_lower.lua",
    files = { "higher_lower.lua", "lib/casino.lua" } },
  { key = "5", name = "Slots (3-reel)", run = "slots.lua",
    files = { "slots.lua", "lib/casino.lua" } },
  { key = "c", name = "Currency Manager (casino ledger)", run = "games/managers/currency_manager.lua",
    files = { "lib/titan.lua", "games/managers/currency_manager.lua", "currency_manager.lua" } },
  { key = "a", name = "Casino ATM (deposit / Create ticker withdraw)", run = "games/managers/casino_atm.lua",
    files = { "lib/titan.lua", "games/managers/casino_atm.lua", "casino_atm.lua" } },
}

local QUARRY_WORKERS = {
  { key = "1", name = "Cell quarry miner", run = "quarry/workers/offline_miner.lua",
    files = { "lib/titan.lua", "quarry/workers/offline_miner.lua", "offline_miner.lua", "exclude.txt" } },
  { key = "2", name = "Strip miner (branch tunnels)", run = "quarry/workers/strip_miner.lua",
    files = { "lib/titan.lua", "quarry/workers/strip_miner.lua", "exclude.txt" } },
  { key = "3", name = "Cell scanner (place geo / map cells)", run = "quarry/workers/cell_scanner.lua",
    files = { "lib/titan.lua", "quarry/workers/cell_scanner.lua" } },
}

local QUARRY_MANAGERS = {
  { key = "1", name = "Site board (cell fleet + geo)", run = "quarry/managers/offline_site.lua",
    files = { "lib/titan.lua", "quarry/managers/offline_site.lua", "offline_site.lua" } },
}

local QUARRY = {
  { key = "w", name = "Workers...", submenu = "quarry_workers" },
  { key = "m", name = "Managers...", submenu = "quarry_managers" },
}

local STORAGE_WORKERS = {
  { key = "1", name = "Storage builder turtle", run = "storage/workers/storage_builder.lua",
    files = { "lib/titan.lua", "storage/workers/storage_builder.lua", "storage_builder.lua" } },
  { key = "2", name = "Factory Clutch (wireless factory control)", run = "storage/workers/factory_clutch.lua",
    files = { "lib/titan.lua", "lib/titan_ui.lua", "storage/workers/factory_clutch.lua", "factory_clutch.lua" } },
}

local STORAGE_MANAGERS = {
  { key = "1", name = "Storage Manager (vault + factory control)", run = "storage/managers/storage_manager.lua",
    files = { "lib/titan.lua", "lib/titan_ui.lua", "storage/managers/storage_manager.lua", "storage_manager.lua" } },
  { key = "2", name = "Storage ATM (modem ↔ vault)", run = "storage/managers/storage_atm.lua",
    files = { "storage/managers/storage_atm.lua", "storage_atm.lua" } },
  { key = "3", name = "Storage Clutch (fill → redstone)", run = "storage/managers/storage_clutch.lua",
    files = { "lib/titan.lua", "lib/titan_ui.lua", "storage/managers/storage_clutch.lua", "storage_clutch.lua" } },
  { key = "4", name = "Factory Admin (pocket tablet)", run = "storage/managers/factory_admin.lua",
    files = { "lib/titan.lua", "lib/titan_ui.lua", "storage/managers/factory_admin.lua", "factory_admin.lua" } },
}

local STORAGE = {
  { key = "w", name = "Workers...", submenu = "storage_workers" },
  { key = "m", name = "Managers...", submenu = "storage_managers" },
}

local OIL_SHARED = {
  "lib/oiltech.lua", "lib/oiltech_quarry.lua", "lib/titan.lua", "versions.lua",
  "oiltech/README.md",
}

local function oilRoleFiles(extra)
  local seen, out = {}, {}
  local function add(path)
    if path and not seen[path] then seen[path] = true; out[#out + 1] = path end
  end
  for _, p in ipairs(OIL_SHARED) do add(p) end
  if type(extra) == "table" then
    for _, p in ipairs(extra) do add(p) end
  end
  return out
end

local OIL_MANAGERS = {
  { key = "1", name = "Tank & storage dashboard (monitor)", run = "oiltech/managers/tank_dashboard.lua",
    files = oilRoleFiles({ "oiltech/managers/tank_dashboard.lua", "oiltech_tank_dashboard.lua" }) },
  { key = "2", name = "Auto-pump control (tank hysteresis)", run = "oiltech/managers/auto_pump.lua",
    files = oilRoleFiles({ "oiltech/managers/auto_pump.lua", "oiltech_auto_pump.lua" }) },
  { key = "3", name = "Inventory request terminal", run = "oiltech/managers/request_terminal.lua",
    files = oilRoleFiles({ "oiltech/managers/request_terminal.lua", "oiltech_request_terminal.lua" }) },
  { key = "4", name = "Orders & ledger board", run = "oiltech/managers/orders_ledger.lua",
    files = oilRoleFiles({ "oiltech/managers/orders_ledger.lua", "oiltech_orders_ledger.lua" }) },
  { key = "5", name = "Alert receiver (pocket / modem)", run = "oiltech/managers/alert_receiver.lua",
    files = oilRoleFiles({ "oiltech/managers/alert_receiver.lua", "oiltech_alert_receiver.lua" }) },
}

local OIL_WORKERS = {
  { key = "1", name = "Oil quarry turtle", run = "oiltech/workers/oil_quarry.lua",
    files = oilRoleFiles({ "oiltech/workers/oil_quarry.lua", "oiltech_quarry.lua", "exclude.txt" }) },
}

local OIL_SUITE_FILES = oilRoleFiles({
  "oiltech/managers/tank_dashboard.lua", "oiltech_tank_dashboard.lua",
  "oiltech/managers/auto_pump.lua", "oiltech_auto_pump.lua",
  "oiltech/managers/request_terminal.lua", "oiltech_request_terminal.lua",
  "oiltech/managers/orders_ledger.lua", "oiltech_orders_ledger.lua",
  "oiltech/managers/alert_receiver.lua", "oiltech_alert_receiver.lua",
  "oiltech/workers/oil_quarry.lua", "oiltech_quarry.lua", "exclude.txt",
})

local OIL = {
  { key = "w", name = "Workers...", submenu = "oil_workers" },
  { key = "m", name = "Managers...", submenu = "oil_managers" },
  { key = "0", name = "Entire Oil & Tech suite", run = nil,
    files = OIL_SUITE_FILES },
}

local TOOLS = {
  { key = "1", name = "Image Loader (PNG → monitor)", run = "image_loader.lua",
    files = { "image_loader.lua", "lib/png.lua" } },
  { key = "2", name = "Image Remote (pocket → loader)", run = "image_remote.lua",
    files = { "image_remote.lua" } },
  { key = "3", name = "Web Browser (text HTTP)", run = "web_browser.lua",
    files = { "web_browser.lua" } },
}

local SUBMENUS = {
  games = GAMES,
  quarry = QUARRY,
  quarry_workers = QUARRY_WORKERS,
  quarry_managers = QUARRY_MANAGERS,
  storage = STORAGE,
  storage_workers = STORAGE_WORKERS,
  storage_managers = STORAGE_MANAGERS,
  oil = OIL,
  oil_workers = OIL_WORKERS,
  oil_managers = OIL_MANAGERS,
  tools = TOOLS,
}

local ROLES = {
  { key = "1", name = "Parent Center (data center)",       run = "datacenter.lua",
    files = { "lib/titan.lua", "datacenter.lua" } },
  { key = "2", name = "Terminal console (basic commands)",  run = "console.lua",
    files = { "lib/titan.lua", "console.lua" } },
  { key = "3", name = "Admin tablet (pocket console)",      run = "admin.lua",
    files = { "lib/titan.lua", "admin.lua" } },
  { key = "4", name = "Network router (repeater + GPS)",   run = "router.lua",
    files = { "lib/titan.lua", "router.lua", "router_main.lua", "router_modem.lua",
              "lib/router_hub_net.lua", "lib/router_hub_ui.lua", "lib/router_hub_cmd.lua",
              "versions.lua" } },
  { key = "q", name = "Quarry (workers & managers)...", submenu = "quarry" },
  { key = "s", name = "Storage (workers & managers)...", submenu = "storage" },
  { key = "o", name = "Oil & Tech (tanks, pumps, quarry)...", submenu = "oil" },
  { key = "7", name = "Perimeter sensor (Player Detector gate)", run = "perimeter_sensor.lua",
    files = { "lib/titan.lua", "perimeter_sensor.lua" } },
  { key = "8", name = "Perimeter manager (territory board)", run = "perimeter_manager.lua",
    files = { "lib/titan.lua", "perimeter_manager.lua" } },
  { key = "g", name = "Games launcher (all + auto-update)", run = "games.lua",
    files = GAMES_SUITE },
  { key = "i", name = "Install one game...", submenu = "games" },
  { key = "t", name = "Tools...", submenu = "tools" },
  { key = "h", name = "Install / update host (serves files over rednet)", run = "host.lua",
    files = { "lib/titan.lua", "host.lua", "install.lua", "versions.lua" } },
  { key = "9", name = "Everything (kept files, no auto-run)", run = nil,
    files = KEEP_ALL },
}

--==============================================================================
-- Download helpers
--==============================================================================
local function fetch(path)
  local url = RAW_BASE .. path .. "?cb=" .. os.epoch("utc")   -- cache-buster
  local h = http.get(url)
  if not h then return nil, "http request failed" end
  local code = h.getResponseCode and h.getResponseCode() or 200
  local data = h.readAll()
  h.close()
  if code ~= 200 then return nil, "HTTP " .. tostring(code) end
  if not data or data == "" then return nil, "empty response" end
  return data
end

local function writeFile(path, data)
  local dir = fs.getDir(path)
  if dir and dir ~= "" and not fs.exists(dir) then fs.makeDir(dir) end
  local f = fs.open(path, "w")
  f.write(data)
  f.close()
end

--==============================================================================
-- Main
--==============================================================================
if not http then
  printError("HTTP is disabled. Enable the http API in the CC: Tweaked config.")
  return
end
if RAW_BASE:find("YOURNAME/REPO") then
  printError("Edit RAW_BASE at the top of this file to point at your repo first.")
  return
end

local NATIVE = term.current()
local USING_MONITOR = false

local function attachMonitor()
  local m = peripheral.find("monitor")
  if not m then return false end
  local okColor, isCol = pcall(function() return m.isColor and m.isColor() end)
  if not (okColor and isCol) then return false end -- touch GUI needs advanced monitor
  pcall(function()
    if m.setTextScale then
      m.setTextScale(1)
      local w, h = m.getSize()
      if w < 24 or h < 14 then m.setTextScale(0.5) end
    end
    if m.setBackgroundColor then m.setBackgroundColor(colors.black) end
    m.clear()
  end)
  term.redirect(m)
  USING_MONITOR = true
  pcall(function()
    NATIVE.setBackgroundColor(colors.black)
    NATIVE.clear()
    NATIVE.setCursorPos(1, 1)
    if NATIVE.setTextColor then NATIVE.setTextColor(colors.lightGray) end
    NATIVE.write("Installer on monitor")
    NATIVE.setCursorPos(1, 2)
    NATIVE.write("Close this UI — tap")
    NATIVE.setCursorPos(1, 3)
    NATIVE.write("tiles / UP DOWN scroll")
  end)
  return true
end

local function detachMonitor()
  if USING_MONITOR then
    pcall(term.redirect, NATIVE)
    USING_MONITOR = false
  end
end

-- Advanced pocket OR advanced computer + color monitor.
local function useModernGui()
  local ok, color = pcall(function() return term.isColor and term.isColor() end)
  if not (ok and color == true) then return false end
  if USING_MONITOR then return true end
  return pocket ~= nil
end

local function pullGuiEvent()
  local ev, p1, p2, p3 = os.pullEvent()
  if ev == "monitor_touch" then
    return "mouse_click", 1, p2, p3
  end
  if ev == "monitor_resize" then
    return "term_resize"
  end
  return ev, p1, p2, p3
end

local TILE_BG = {
  ["1"] = colors.blue, ["2"] = colors.gray, ["3"] = colors.purple,
  ["4"] = colors.cyan, ["5"] = colors.brown, ["6"] = colors.orange,
  ["7"] = colors.red, ["8"] = colors.red, ["g"] = colors.magenta,
  ["i"] = colors.magenta, ["h"] = colors.green, ["9"] = colors.lightGray,
  ["0"] = colors.magenta, -- games launcher in submenu
  ["q"] = colors.brown, ["w"] = colors.brown, ["m"] = colors.orange,
  ["s"] = colors.orange, ["o"] = colors.cyan, ["c"] = colors.yellow,
}

local function fill(x, y, w, h, bg, fg)
  if term.setBackgroundColor then term.setBackgroundColor(bg or colors.black) end
  if term.setTextColor then term.setTextColor(fg or colors.white) end
  for row = y, y + h - 1 do
    term.setCursorPos(x, row)
    term.write((" "):rep(math.max(0, w)))
  end
end

local function textAt(x, y, s, fg, bg)
  if term.setBackgroundColor then term.setBackgroundColor(bg or colors.black) end
  if term.setTextColor then term.setTextColor(fg or colors.white) end
  term.setCursorPos(x, y)
  term.write(tostring(s or ""))
end

local function shortName(name)
  name = tostring(name or "")
  -- Drop parenthetical clutter on small tiles.
  name = name:gsub("%s*%b()", "")
  return name
end

-- Modern tile picker (pocket / monitor). Returns item, false (back), or nil (cancel).
local function pickFromListGui(list, opts)
  opts = opts or {}
  local title = opts.title or "TITAN INSTALL"
  local subtitle = opts.subtitle or ""
  local allowBack = opts.backKey ~= nil
  local sel, scroll = 1, 0
  local cols = 1

  local function layout()
    local tw, th = term.getSize()
    cols = (tw >= 28) and 2 or 1
    local headerH = 3
    -- Extra footer rows for UP/DOWN scroll buttons (monitor-friendly).
    local footerH = USING_MONITOR and 3 or 2
    local tileH = USING_MONITOR and 3 or 3
    local gap = 1
    local usable = th - headerH - footerH
    local rows = math.max(1, math.floor((usable + gap) / (tileH + gap)))
    local page = rows * cols
    local tileW = math.floor((tw - (cols + 1)) / cols)
    local footY = th - footerH + 1
    local half = math.floor(tw / 2)
    local upBtn = { x = 1, y = footY, w = half, h = footerH }
    local dnBtn = { x = half + 1, y = footY, w = tw - half, h = footerH }
    return tw, th, headerH, footerH, tileH, gap, rows, page, tileW, upBtn, dnBtn
  end

  local function tileRect(i, tw, headerH, tileH, gap, rows, tileW)
    local localIdx = i - scroll
    if localIdx < 1 then return nil end
    local row = math.floor((localIdx - 1) / cols)
    local col = (localIdx - 1) % cols
    if row >= rows then return nil end
    local x = 2 + col * (tileW + 1)
    local y = headerH + 1 + row * (tileH + gap)
    return x, y, tileW, tileH
  end

  local function inRect(mx, my, r)
    return mx >= r.x and mx <= r.x + r.w - 1
      and my >= r.y and my <= r.y + r.h - 1
  end

  while true do
    local tw, th, headerH, footerH, tileH, gap, rows, page, tileW, upBtn, dnBtn = layout()
    if sel < 1 then sel = 1 end
    if sel > #list then sel = #list end
    if sel <= scroll then scroll = math.max(0, sel - 1) end
    if sel > scroll + page then scroll = sel - page end
    if scroll < 0 then scroll = 0 end
    local maxScroll = math.max(0, #list - page)
    if scroll > maxScroll then scroll = maxScroll end

    fill(1, 1, tw, th, colors.black, colors.white)
    fill(1, 1, tw, 1, colors.blue, colors.white)
    textAt(2, 1, title:sub(1, tw - 2), colors.white, colors.blue)
    if allowBack then
      textAt(math.max(2, tw - 5), 1, "BACK", colors.yellow, colors.blue)
    else
      textAt(math.max(2, tw - 2), 1, "X", colors.red, colors.blue)
    end
    local sub = subtitle ~= "" and subtitle
      or (USING_MONITOR and "Tap a role · use UP/DOWN to scroll" or "Tap a role to install")
    textAt(2, 2, sub:sub(1, tw - 2), colors.lightGray, colors.black)

    for i = 1, #list do
      local x, y, w, h = tileRect(i, tw, headerH, tileH, gap, rows, tileW)
      if x then
        local item = list[i]
        local bg = TILE_BG[tostring(item.key)] or colors.gray
        if opts.games then
          bg = (i == 1) and colors.magenta or colors.orange
        end
        local fg = colors.white
        if i == sel then
          fill(x - 1, y, w + 2, h, colors.white, colors.black)
          fill(x, y, w, h, bg, fg)
        else
          fill(x, y, w, h, bg, fg)
        end
        local label = shortName(item.name)
        textAt(x + 1, y + 1, label:sub(1, math.max(1, w - 2)), fg, bg)
        textAt(x + 1, y, tostring(item.key):upper():sub(1, 1), colors.yellow, bg)
      end
    end

    local canUp = scroll > 0
    local canDn = scroll + page < #list
    local pageN = page > 0 and (math.floor(scroll / page) + 1) or 1
    local pageMax = page > 0 and (math.floor((#list - 1) / page) + 1) or 1
    fill(upBtn.x, upBtn.y, upBtn.w, upBtn.h, canUp and colors.cyan or colors.gray, colors.white)
    fill(dnBtn.x, dnBtn.y, dnBtn.w, dnBtn.h, canDn and colors.cyan or colors.gray, colors.white)
    local upLabel = (" UP  %d/%d"):format(pageN, pageMax)
    local dnLabel = " DOWN "
    textAt(upBtn.x + 1, upBtn.y + math.floor((upBtn.h - 1) / 2),
      upLabel:sub(1, upBtn.w - 2), colors.white, canUp and colors.cyan or colors.gray)
    textAt(dnBtn.x + 1, dnBtn.y + math.floor((dnBtn.h - 1) / 2),
      dnLabel:sub(1, dnBtn.w - 2), colors.white, canDn and colors.cyan or colors.gray)

    local ev, p1, p2, p3 = pullGuiEvent()
    if ev == "term_resize" then
      -- redraw
    elseif ev == "key" then
      local K = keys
      if p1 == K.up or p1 == K.left then
        sel = sel > 1 and sel - 1 or #list
      elseif p1 == K.down or p1 == K.right or p1 == K.tab then
        sel = sel < #list and sel + 1 or 1
      elseif p1 == K.enter or p1 == K.space then
        return list[sel]
      elseif p1 == K.x then
        return nil
      elseif allowBack and (p1 == K.b or p1 == K.backspace) then
        return false
      elseif p1 == K.pageUp then
        sel = math.max(1, sel - page)
        scroll = math.max(0, scroll - page)
      elseif p1 == K.pageDown then
        sel = math.min(#list, sel + page)
        scroll = math.min(maxScroll, scroll + page)
      end
    elseif ev == "char" then
      local ch = tostring(p1 or ""):lower()
      if ch == "x" then return nil end
      if allowBack and ch == "b" then return false end
      for i, item in ipairs(list) do
        if tostring(item.key):lower() == ch then return item end
      end
    elseif ev == "mouse_click" then
      local btn, mx, my = p1, p2, p3
      if my == 1 then
        if allowBack and mx >= tw - 5 then return false end
        if not allowBack and mx >= tw - 2 then return nil end
      end
      if inRect(mx, my, upBtn) then
        if canUp then
          scroll = math.max(0, scroll - page)
          sel = math.max(1, math.min(sel, scroll + page))
          if sel <= scroll then sel = scroll + 1 end
        end
      elseif inRect(mx, my, dnBtn) then
        if canDn then
          scroll = math.min(maxScroll, scroll + page)
          sel = math.min(#list, math.max(sel, scroll + 1))
        end
      else
        for i = 1, #list do
          local x, y, w, h = tileRect(i, tw, headerH, tileH, gap, rows, tileW)
          if x and mx >= x and mx < x + w and my >= y and my < y + h then
            if btn == 1 then return list[i] end
          end
        end
      end
    elseif ev == "mouse_scroll" then
      if p1 < 0 then
        scroll = math.max(0, scroll - 1)
        sel = math.max(1, sel - 1)
      elseif p1 > 0 then
        scroll = math.min(maxScroll, scroll + 1)
        sel = math.min(#list, sel + 1)
      end
    elseif ev == "terminate" then
      return nil
    end
  end
end

-- Classic text picker. cancelKey returns nil; backKey returns false.
local function pickFromListText(list, opts)
  opts = opts or {}
  local title = opts.title or "== Install =="
  local sourceLine = opts.sourceLine
  local promptHint = opts.promptHint or "What is this device?"
  local cancelKey = (opts.cancelKey or "exit"):lower()
  local backKey = opts.backKey and tostring(opts.backKey):lower() or nil
  while true do
    local idx = 1
    while idx <= #list do
      local _, h = term.getSize()
      term.clear(); term.setCursorPos(1, 1)
      print(title)
      if sourceLine then print(sourceLine) end
      print(promptHint)
      print("")
      local budget = math.max(4, (h or 13) - 7)
      local shown = 0
      while idx <= #list and shown < budget do
        local r = list[idx]
        print("  " .. r.key .. ") " .. r.name)
        idx = idx + 1
        shown = shown + 1
      end
      print("")
      local qHint = backKey and ("B back, exit quit") or "exit quit"
      if idx <= #list then
        write("Enter #, or Enter=more (" .. qHint .. "): ")
      else
        write("Choose (" .. qHint .. "): ")
      end
      local choice = tostring(read() or ""):lower()
      if choice == cancelKey or choice == "quit" then return nil end
      if backKey and choice == backKey then return false end
      if choice ~= "" then
        for _, r in ipairs(list) do
          if tostring(r.key):lower() == choice then return r end
        end
        print("Invalid choice."); sleep(1.2)
        idx = 1
      elseif idx > #list then
        idx = 1
      end
    end
  end
end

local function pickFromList(list, opts)
  if useModernGui() then
    return pickFromListGui(list, opts)
  end
  return pickFromListText(list, opts)
end

local function askYesNo(question, defaultYes)
  if not useModernGui() then
    write(question .. (defaultYes and " [Y/n] " or " [y/N] "))
    local yn = read():lower()
    if yn == "" then return defaultYes ~= false end
    return yn == "y" or yn == "yes"
  end
  local tw, th = term.getSize()
  while true do
    fill(1, 1, tw, th, colors.black, colors.white)
    fill(1, 1, tw, 1, colors.blue, colors.white)
    textAt(2, 1, "CONFIRM", colors.white, colors.blue)
    textAt(2, 3, question:sub(1, tw - 2), colors.white, colors.black)
    local yW, nW = 8, 8
    local yX = math.floor(tw / 2) - yW - 1
    local nX = math.floor(tw / 2) + 2
    local yY = math.min(th - 3, 6)
    fill(yX, yY, yW, 3, colors.lime, colors.black)
    textAt(yX + 2, yY + 1, "YES", colors.black, colors.lime)
    fill(nX, yY, nW, 3, colors.red, colors.white)
    textAt(nX + 2, yY + 1, "NO", colors.white, colors.red)
    textAt(2, th, "Y / N   tap a button", colors.lightGray, colors.black)
    local ev, p1, p2, p3 = pullGuiEvent()
    if ev == "char" then
      local ch = tostring(p1 or ""):lower()
      if ch == "y" then return true end
      if ch == "n" then return false end
    elseif ev == "key" then
      if p1 == keys.enter then return defaultYes ~= false end
      if p1 == keys.y then return true end
      if p1 == keys.n then return false end
    elseif ev == "mouse_click" then
      local mx, my = p2, p3
      if my >= yY and my < yY + 3 then
        if mx >= yX and mx < yX + yW then return true end
        if mx >= nX and mx < nX + nW then return false end
      end
    elseif ev == "terminate" then
      return false
    end
  end
end

local function pickRole(title, sourceLine)
  local stack = { ROLES }
  local titles = { useModernGui() and "TITAN INSTALL" or title }
  while true do
    local depth = #stack
    local list = stack[depth]
    local role = pickFromList(list, {
      title = titles[depth],
      sourceLine = sourceLine,
      subtitle = sourceLine,
      promptHint = depth == 1 and "What is this device?  (q = Quarry, s = Storage, o = Oil, g = Games)"
        or "Pick an option:",
      backKey = depth > 1 and "b" or nil,
      games = list == GAMES,
    })
    if role == nil then return nil end
    if role == false then
      if depth > 1 then
        table.remove(stack)
        table.remove(titles)
      else
        return nil
      end
    elseif role.submenu and SUBMENUS[role.submenu] then
      stack[#stack + 1] = SUBMENUS[role.submenu]
      local t = tostring(role.name or role.submenu):gsub("%.%.%.$", "")
      titles[#titles + 1] = useModernGui() and t:upper() or ("== " .. t .. " ==")
    else
      return role
    end
  end
end

local function runInstaller()
  local role = pickRole("== Titan GitHub Installer ==", "Source: " .. RAW_BASE)
  if not role then
    if useModernGui() then
      fill(1, 1, select(1, term.getSize()), select(2, term.getSize()), colors.black, colors.white)
      term.setCursorPos(1, 1)
    end
    print("Cancelled.")
    return
  end

  -- Show download logs on the computer (easier to read / copy), keep confirms on monitor.
  if USING_MONITOR then
    detachMonitor()
  elseif useModernGui() then
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.white)
    term.clear()
    term.setCursorPos(1, 1)
  end

  local files, hasVersions = {}, false
  for _, path in ipairs(role.files) do
    files[#files + 1] = path
    if path == "versions.lua" then hasVersions = true end
  end
  if not hasVersions then files[#files + 1] = "versions.lua" end

  print("")
  print("Installing: " .. role.name)
  local failed = {}
  for _, path in ipairs(files) do
    write("  " .. path .. " ... ")
    local data, err = fetch(path)
    if data then
      writeFile(path, data)
      print("ok (" .. #data .. "b)")
    else
      print("FAILED (" .. tostring(err) .. ")")
      failed[#failed + 1] = path
    end
  end

  if #failed > 0 then
    print("")
    print("Failed: " .. table.concat(failed, ", "))
    print("Check RAW_BASE, the branch name, and that the repo is public.")
    return
  end

  print("")
  print("Install complete.")

  local sysVer = "1.1.0"
  if fs.exists("versions.lua") then
    local ok, cat = pcall(dofile, "versions.lua")
    if ok and type(cat) == "table" and cat.system then sysVer = cat.system end
  end

  -- Desired packages list (`packages` file) — edit anytime, then run `update`.
  if fs.exists("lib/titan.lua") then
    local ok, titan = pcall(dofile, "lib/titan.lua")
    if ok and titan and titan.writePackageList then files = titan.writePackageList(files) end
  else
    local pf = fs.open("packages", "w")
    pf.write("# Titan packages — desired packages for this computer\n")
    pf.write("# One path per line. Edit this list, then run: update\n#\n")
    for _, path in ipairs(files) do pf.write(path .. "\n") end
    pf.close()
  end

  -- Record how this device was installed so it can self-update later when the
  -- network router pushes an OTA update (see lib/titan.lua : titan.updateSelf).
  writeFile(".titan-install", textutils.serialize({
    source = "github", role = role.name, run = role.run, files = files, base = RAW_BASE, version = sysVer,
  }))

  -- Give this device a role-based label if it doesn't have one yet.
  local LABELS = {
    ["datacenter.lua"] = "ParentCenter",
    ["console.lua"] = "Console",
    ["admin.lua"] = "Admin",
    ["router.lua"] = "Router",
    ["offline_miner.lua"] = "OfflineMiner",
    ["offline_site.lua"]  = "QuarrySite",
    ["quarry/workers/offline_miner.lua"] = "OfflineMiner",
    ["quarry/workers/strip_miner.lua"] = "StripMiner",
    ["quarry/workers/cell_scanner.lua"] = "CellScanner",
    ["quarry/managers/offline_site.lua"] = "QuarrySite",
    ["storage/managers/storage_manager.lua"] = "StorageManager",
    ["storage/managers/storage_atm.lua"] = "StorageATM",
    ["storage_atm.lua"] = "StorageATM",
    ["storage/managers/storage_clutch.lua"] = "StorageClutch",
    ["storage_clutch.lua"] = "StorageClutch",
    ["storage/workers/storage_builder.lua"] = "StorageBuilder",
    ["storage/workers/factory_clutch.lua"] = "FactoryClutch",
    ["storage/managers/factory_admin.lua"] = "FactoryAdmin",
    ["perimeter_sensor.lua"] = "PerimSensor",
    ["perimeter_manager.lua"] = "PerimMgr",
    ["tetris.lua"] = "Tetris",
  ["minesweeper.lua"] = "Minesweeper",
  ["sandstorm.lua"] = "Sandstorm",
  ["luigi_poker.lua"] = "LuigiPoker",
  ["higher_lower.lua"] = "HigherLower",
  ["slots.lua"] = "Slots",
  ["games/managers/currency_manager.lua"] = "Casino",
  ["currency_manager.lua"] = "Casino",
  ["games/managers/casino_atm.lua"] = "ATM",
  ["casino_atm.lua"] = "ATM",
    ["games.lua"] = "Games",
    ["host.lua"] = "TitanHost",
    ["oiltech/managers/tank_dashboard.lua"] = "OilDashboard",
    ["oiltech/managers/auto_pump.lua"] = "OilPump",
    ["oiltech/managers/request_terminal.lua"] = "OilRequest",
    ["oiltech/managers/orders_ledger.lua"] = "OilOrders",
    ["oiltech/managers/alert_receiver.lua"] = "OilAlerts",
    ["oiltech/workers/oil_quarry.lua"] = "OilQuarry",
}
  local lbl = role.run and LABELS[role.run]
  if lbl and not os.getComputerLabel() then
    os.setComputerLabel(lbl .. "-" .. os.getComputerID())
    print("Label set: " .. os.getComputerLabel())
  end

  -- Re-attach monitor for yes/no taps if we had one.
  attachMonitor()

  if role.run then
    if askYesNo("Auto-run " .. role.run .. " on boot?", true) then
      writeFile("startup.lua", ('shell.run("%s")\n'):format(role.run))
      print("Wrote startup.lua.")
    end
    if askYesNo("Run " .. role.run .. " now?", true) then
      detachMonitor()
      return shell.run(role.run)
    end
  end
  print("Done.")
end

attachMonitor()
local ok, err = pcall(runInstaller)
detachMonitor()
if not ok then error(err, 0) end
