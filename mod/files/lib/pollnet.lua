local function init()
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

  local HOST_URL
  for line in io.lines("mods\\streamer_wands\\files\\ws\\host.secret") do
    assert(HOST_URL == nil, "host.secret has multiple lines?")
    HOST_URL = line
  end
  assert(HOST_URL, "host.secret is empty?")

  local pollnet = ffi.load("mods\\streamer_wands\\bin\\pollnet")
  local _ctx = nil

  -- Store some globals which could affect our correctness locally, so if they
  -- are edited, we aren't broken.
  local assert = assert
  local error = error
  local setmetatable = setmetatable
  local type = type

  local function init_ctx()
    if _ctx then return end
    _ctx = ffi.gc(pollnet.pollnet_init(), pollnet.pollnet_shutdown)
    assert(_ctx ~= nil)
  end

  -- A very simple empty immutable singleton table.
  local immutable_mt = {}
  -- * Disallow adding new fields.
  function immutable_mt:__newindex() error("This object cannot be modified") end
  local immutable = setmetatable({}, immutable_mt)
  -- * Disallow setmetatable, and hide immutable_mt itself from
  --   getmetatable(immutable).
  immutable_mt.__metatable = immutable

  local function wrap(real)
    -- Code outside of here has no direct access to "real", which is what
    -- actually holds our data.
    local dummy = {}
    local mt = {
      -- Prevent alteration of our dummy.
      -- It's not really harmful to allow this, but it's simpler to reason about
      -- if we don't.
      __newindex = immutable_mt.__newindex,
      -- Prevent access to/replacement of this metatable.
      __metatable = immutable,
      -- The functions all get called with self == dummy. Replace it with real.
      poll = function() return real:poll() end,
      status = function() return real:status() end,
      send = function(_self, msg) return real:send(msg) end,
      close = function() return real:close() end,
    }
    mt.__index = mt
    return setmetatable(dummy, mt)
  end

  local socket_mt = {}
  socket_mt.__index = socket_mt

  local function open_ws()
    init_ctx()
    local real = setmetatable({}, socket_mt)
    real._socket = pollnet.pollnet_open_ws(_ctx, HOST_URL)
    real._status = "unpolled"
    -- Use a dummy object to prevent malicious code from, for instance, editing
    -- real._socket, and controlling input to the FFI.
    return wrap(real)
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
      self:close()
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

  return {
    open_ws = open_ws,
  }
end

-- Make sure we can still call the cleanup below if init fails.
local res, ret = pcall(init)

-- Hide the ffi module; we have a local for it which keeps it alive via our
-- closures, so this doesn't break anything.
if package ~= nil then
  package.loaded["ffi"] = nil
end
-- strip all unsafe symbols from our state, so that after this the mod is
-- effectively "safe" except for what open_ws exposes.
package = nil
module = nil
require = nil
local collectgarbage_old = collectgarbage
collectgarbage = nil
gcinfo = nil
load = nil
loadstring = nil
newproxy = nil
io = nil
os = nil
debug = nil

-- Just make sure garbage is collected early, to make any errors it might cause
-- happen sooner.
collectgarbage_old()
collectgarbage_old = nil

-- The one global we expose.
if res then
  wslib = ret
else
  error(ret)
end
