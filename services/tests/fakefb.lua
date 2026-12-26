-- A pretend screen for the real KOReader: the Kindle frame buffer driver replaced by plain memory.
package.preload["ffi/framebuffer_mxcfb"] = function()
    local BB = require("ffi/blitbuffer")
    local base = require("ffi/framebuffer")
    local fb = base:extend{}
    function fb:init()
        self.bb = BB.new(758, 1024, BB.TYPE_BB8)
        self.bb:fill(BB.COLOR_WHITE)
        base.init(self)
    end
    function fb:close() end
    return fb
end

-- The emulator cannot start a program the fast way KOReader's input library does; use its plain fork.
local ffi = require("ffi")
ffi.cdef("void popen_noshell_set_fork_mode(int);")
KEEP_INPUT_LIB = ffi.load("libs/libkoreader-input.so") -- global: must not be unloaded again
KEEP_INPUT_LIB.popen_noshell_set_fork_mode(1)
