local ffi = require("ffi")
ffi.cdef[[
struct pnctx* pollnet_init();
void pollnet_shutdown(struct pnctx* ctx);
unsigned int pollnet_open_ws(struct pnctx* ctx, const char* url);
void pollnet_close(struct pnctx* ctx, unsigned int handle);
void pollnet_send(struct pnctx* ctx, unsigned int handle, const char* msg);
unsigned int pollnet_update(struct pnctx* ctx, unsigned int handle);
]]

local POLLNET_RESULT_CODES = {
  [0] = "invalid_handle",
  [1] = "closed",
  [2] = "opening",
  [3] = "nodata",
  [4] = "hasdata",
  [5] = "error",
  [6] = "newclient"
}

local pollnet = ffi.load("mods\\streamer_wands\\bin\\pollnet")
local _ctx = nil

local function init_ctx()
  if _ctx then return end
  _ctx = ffi.gc(pollnet.pollnet_init(), pollnet.pollnet_shutdown)
  assert(_ctx ~= nil)
end

local socket_mt = {}
local function Socket()
  return setmetatable({}, {__index = socket_mt})
end

local function open_ws(url)
  if type(url) ~= "string" then error("URL must be a string") end
  if url ~= "wss://onlywands.com/" and url ~= "wss://dev.onlywands.com" then
    error("URL " .. url .. " not recognised")
  end
  init_ctx()
  local self = Socket()
  if not scratch_size then scratch_size = 64000 end
  self._socket = pollnet.pollnet_open_ws(_ctx, url)
  self._status = "unpolled"
  return self
end

function socket_mt:poll()
  if not self._socket then 
    self._status = "invalid"
    return false
  end
  local res = POLLNET_RESULT_CODES[pollnet.pollnet_update(_ctx, self._socket)] or "error"
  self._status = res
  if res == "hasdata" then
    self._status = "open"
    return true
  elseif res == "nodata" then
    self._status = "open"
    return true
  elseif res == "opening" then
    return true
  elseif res == "error" then
    self._socket = nil -- hmm
    return false
  elseif res == "closed" then
    return false
  elseif res == "newclient" then
    -- Not actually possible as we removed listen code.
    return true
  end
end

function socket_mt:status()
  return self._status
end
function socket_mt:send(msg)
  assert(self._socket)
  assert(type(msg) == "string")
  pollnet.pollnet_send(_ctx, self._socket, msg)
end
function socket_mt:close()
  assert(self._socket)
  pollnet.pollnet_close(_ctx, self._socket)
  self._socket = nil
end

wslib = {
  open_ws = open_ws, 
}
