-- liblipclua for this system: same calls as Amazon's Lua LIPC binding, answered by kosd.
-- Found before a .so of the same name, so KOReader needs no change. libopenlipclua.lua builds on it.
local ffi = require("ffi")
local bit = require("bit")

ffi.cdef[[
int kos_socket(int, int, int) __asm__("socket");
int kos_connect(int, const void *, unsigned int) __asm__("connect");
long kos_send(int, const void *, size_t, int) __asm__("send");
long kos_recv(int, void *, size_t, int) __asm__("recv");
int kos_poll(void *, unsigned long, int) __asm__("poll");
int kos_close(int) __asm__("close");
struct kos_sockaddr_un { unsigned short family; char path[108]; };
struct kos_pollfd { int fd; short events, revents; };
]]
local C = ffi.C

local M = {
    sock = (os.getenv("KOS_ROOT") or "") .. "/run/kosd.sock",
    wifi = (os.getenv("KOS_ROOT") or "") .. "/usr/sbin/kos-wifi",
}

-- One request, one answer line. Returns the value, or nil and a reason.
function M.ask(line)
    local fd = C.kos_socket(1, bit.bor(1, 0x80000), 0) -- unix, stream, close on exec
    if fd < 0 then return nil, "no socket" end
    local addr = ffi.new("struct kos_sockaddr_un")
    addr.family = 1
    ffi.copy(addr.path, M.sock)
    if C.kos_connect(fd, addr, ffi.sizeof(addr)) ~= 0 then
        C.kos_close(fd)
        return nil, "kosd is not running"
    end
    line = line:gsub("[\r\n]", " ") .. "\n"
    C.kos_send(fd, line, #line, 0x4000)
    local answer, buf, pfd = "", ffi.new("char[256]"), ffi.new("struct kos_pollfd[1]")
    pfd[0].fd, pfd[0].events = fd, 1
    while not answer:find("\n", 1, true) and C.kos_poll(pfd, 1, 3000) > 0 do
        local n = tonumber(C.kos_recv(fd, buf, 256, 0))
        if n <= 0 then break end
        answer = answer .. ffi.string(buf, n)
    end
    C.kos_close(fd)
    local ok, value = answer:match("^(%a+) ?([^\n]*)\n")
    if ok == "ok" then return value end
    return nil, value or "no answer"
end

local Handle = {}
Handle.__index = Handle
M.Handle = Handle

function M.read(cmd)
    local f = io.popen(M.wifi .. " " .. cmd .. " 2>/dev/null", "r")
    if not f then return "" end
    local s = f:read("*a")
    f:close()
    return s or ""
end

function Handle:get_string_property(service, property)
    if service == "com.lab126.wifid" and property == "cmState" then
        local state = M.read("status"):match("wpa_state=([%u%d_]+)")
        return state == "COMPLETED" and "CONNECTED" or state and "READY" or "NA"
    end
    return M.ask("get " .. service .. " " .. property)
end
function Handle:get_int_property(service, property)
    return tonumber((self:get_string_property(service, property)))
end
function Handle:set_string_property(service, property, value)
    return M.ask(("set %s %s %s"):format(service, property, tostring(value))) and true or nil
end
Handle.set_int_property = Handle.set_string_property
function Handle:register_int_property() return { value = 0 } end
function Handle:register_string_property() return { value = "" } end
function Handle:close() end

function M.init() return setmetatable({}, Handle) end

return M
