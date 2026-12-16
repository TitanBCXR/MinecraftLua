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

function shim.fsSnapshot()
  local snap = { present = {}, store = {} }
  for k, v in pairs(present) do snap.present[k] = true end
  for k, v in pairs(store) do
    snap.store[k] = { content = v.content, wrap = v.wrap, ptype = v.ptype }
  end
  return snap
end

function shim.fsRestore(snap)
  store = {}
  present = {}
  if not snap then return end
  for k in pairs(snap.present or {}) do present[k] = true end
  for k, v in pairs(snap.store or {}) do
    store[k] = { content = v.content, wrap = v.wrap, ptype = v.ptype }
    present[k] = true
  end
end

function shim.readFile(path)
  return store[path] and store[path].content
end

_G.fs = {
  exists = function(p) return present[p] == true end,
  open = function(p, mode)
    if mode == "r" and store[p] and store[p].content then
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

local function serialize_val(v, seen)
  local tv = type(v)
  if tv == "string" then return string.format("%q", v) end
  if tv == "number" then return tostring(v) end
  if tv == "boolean" then return v and "true" or "false" end
  if tv ~= "table" then return "nil" end
  seen = seen or {}
  if seen[v] then error("cycle in serialize") end
  seen[v] = true
  local parts = {}
  for k, val in pairs(v) do
    local kk
    if type(k) == "number" then kk = ("[%s]"):format(k)
    else kk = ("[%q]"):format(tostring(k)) end
    parts[#parts + 1] = kk .. "=" .. serialize_val(val, seen)
  end
  seen[v] = nil
  return "{" .. table.concat(parts, ",") .. "}"
end

_G.textutils = {
  serialize = function(v) return serialize_val(v) end,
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