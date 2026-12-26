-- Loaded by the real KOReader as a user patch, after 2-kos.lua, in check-robust.sh only.
-- Looks at what KOReader shows and writes it to /tmp/ko.log.
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local out = io.open("/tmp/ko.log", "w")
out:setvbuf("line")
local function ok(what, cond, more)
    out:write(cond and "ok    " or "FAIL  ", what, cond and "" or (" (" .. tostring(more) .. ")"), "\n")
end
local function touch(p) io.open(p, "w"):close() end
local function top() -- the text of the topmost window, and the window
    local w = UIManager._window_stack[#UIManager._window_stack]
    w = w and w.widget or {}
    return tostring(w.text), w
end
local function closeTop() local _, w = top() UIManager:close(w) end

UIManager:scheduleIn(6, function()
    local good, err = pcall(function()
        ok("item 13: swyr's patch says when it began and when it is through",
            lfs.attributes("/run/kos/fitting") and lfs.attributes("/run/kos/fitted"), "no mark")
        local text = top()
        ok("items 1, 2, 3 and 5: a notice left by the system is shown: " .. text, text:find("almost full"), "top window")
        if text:find("almost full") then closeTop() end
        ok("and is not shown again", not lfs.attributes("/run/kos/notice"), "still there")

        local NM = require("ui/network/manager")
        touch("/run/kos/wifi-failed")
        local before = #UIManager._window_stack
        local entry = NM:getWifiToggleMenuTable()
        for _, on in ipairs({ false, true }) do -- the driver of a failed chip may be gone or still there
            NM.isWifiOn = function() return on end
            NM.isConnected = function() return false end
            entry.callback({ updateItems = function() end })
            local t, w = top()
            ok("item 10: the wifi switch says what is wrong (interface " .. (on and "there" or "gone") .. "): " .. t,
                t:lower():find("wifi needs a restart") and #UIManager._window_stack == before + 1, t)
            ok("item 10: with a button for it", w.ok_callback and w.ok_text and w.ok_text:find("Restart"), w.ok_text)
            if on and w.ok_callback and t:lower():find("needs a restart") then w.ok_callback() end
            while #UIManager._window_stack > before do closeTop() end
        end
    end)
    if not good then ok("test ran through", false, err) end
    good, err = pcall(function() -- the light's file as this Kindle answers it
        local powerd = require("device").powerd
        for _, n in ipairs({ 0, 1, 126 }) do
            local f = io.open("/sys/devices/system/fl_tps6116x/fl_tps6116x0/fl_intensity", "w")
            f:write("FrontLight(Intensity) = ", n, "\n")
            f:close()
            ok("P12 light: the reader takes " .. n .. " out of its answer", powerd:_readFLIntensity() == n, powerd:_readFLIntensity())
            ok("P12 light: and knows that it is " .. (n > 0 and "on" or "off"), powerd:isFrontlightOnHW() == (n > 0), powerd:frontlightIntensityHW())
        end
    end)
    if not good then ok("P12 light: the test ran through", false, err) end
    touch("/tmp/ko-done")
end)
