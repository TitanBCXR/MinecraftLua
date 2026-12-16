--[[  Minimal CraftOS-ish globals for host-side tests ]]

local shim = {}

local store = {}
local present = {}

function shim.reset()
  store = {}
  present = {}
end

function shim.setPeripheral(name, wrap, ptype)
  present[name] = true
  store[name] = { wrap = wrap, ptype = ptype or "fluid_storage" }
end

function shim.setPresent(name, flag)
  if flag == false then present[name] = nil; store[name] = nil
  else present[name] = true end
end

_G.fs = {
  exists = function(p) return present[p] == true end,
  open = function(p, mode)
    if mode == "r" and store[p] and store[p].content then
      local pos = 1
      return {
        readAll = function() return store[p].content end,
        close = function() end,
      }
    end
    if mode == "w" then
      store[p] = store[p] or {}
      store[p].content = ""
      present[p] = true
      return {
        write = function(s) store[p].content = (store[p].content or "") .. s end,
        close = function() end,
      }
    end
    return nil
  end,
  delete = function(p) store[p] = nil; present[p] = nil end,
  move = function(a, b)
    store[b] = store[a] or store[b]
    store[a] = nil
    present[b] = true
    present[a] = nil
    return true
  end,
}

_G.peripheral = {
  isPresent = function(n) return present[n] == true end,
  wrap = function(n) return store[n] and store[n].wrap end,
  getType = function(n) return store[n] and store[n].ptype end,
  hasType = function(n, t) return store[n] and store[n].ptype == t end,
  getNames = function() local o = {}; for k in pairs(present) do o[#o+1]=k end; return o end,
  find = function() end,
}

_G.textutils = {
  serialize = function(v)
    if type(v) == "table" then
      local parts = {}
      for k, val in pairs(v) do
        local ks = type(k) == "number" and ("[%d]"):format(k) or ("[%q]"):format(k)
        local vs = type(val) == "string" and ("%q"):format(val) or tostring(val)
        parts[#parts + 1] = ks .. "=" .. vs
      end
      return "{" .. table.concat(parts, ",") .. "}"
    end
    return tostring(v)
  end,
  unserialize = function(s)
    local f, err = load("return " .. tostring(s), "unserialize", "t", {})
    if not f then error(err or "bad chunk", 0) end
    return f()
  end,
}

_G.os = {
  clock = function() return 0 end,
  epoch = function() return 0 end,
  exit = function(code) os._testExitCode = code or 0 end,
}

_G.colors = { black = 1, lightBlue = 2, purple = 4, magenta = 8, gray = 128 }
_G.term = { current = function() return {} end }
_G.redstone = { setOutput = function() end }
_G.rednet = { CHANNEL_DNS = 65535, open = function() end, receive = function() end, send = function() end, broadcast = function() end }

function shim.loadOiltech()
  shim.reset()
  package.loaded["lib/oiltech"] = nil
  return dofile("lib/oiltech.lua")
end

function shim.loadQuarry()
  return dofile("lib/oiltech_quarry.lua")
end

function shim.loadRequestModule()
  dofile("oiltech/managers/request_terminal.lua")
end

return shim