-- tap.lua X Y [SECONDS]   on the Kindle, for the before and after pictures: one touch on the screen, as from a finger.
-- Sent over the login: luajit - X Y. Writes to the touch panel's event device, to no file.
local ffi = require("ffi")
ffi.cdef [[
struct ev { long sec; long usec; uint16_t type; uint16_t code; int32_t value; };
int open(const char *, int); int close(int); long write(int, const void *, size_t); int usleep(unsigned);
]]
local x, y, seconds = tonumber(arg[1]), tonumber(arg[2]), tonumber(arg[3] or "0.08")
assert(x and y and x >= 0 and x < 758 and y >= 0 and y < 1024)
local fd = ffi.C.open("/dev/input/event0", 1)
assert(fd >= 0, "no touch panel")
local function send(...)
    for _, e in ipairs({ ... }) do
        local ev = ffi.new("struct ev", { type = e[1], code = e[2], value = e[3] })
        assert(ffi.C.write(fd, ev, ffi.sizeof(ev)) == ffi.sizeof(ev), "not sent")
    end
end
send({ 3, 0x2f, 0 }, { 3, 0x39, 77 }, { 3, 0x35, x }, { 3, 0x36, y }, { 1, 0x14a, 1 }, { 0, 0, 0 })
ffi.C.usleep(seconds * 1e6)
send({ 3, 0x2f, 0 }, { 3, 0x39, -1 }, { 1, 0x14a, 0 }, { 0, 0, 0 })
ffi.C.close(fd)
