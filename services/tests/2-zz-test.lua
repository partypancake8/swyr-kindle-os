-- Loaded by the real KOReader as a user patch, in the test only. Drives it and writes what happened.
local UIManager = require("ui/uimanager")
local out = io.open("/tmp/ko.log", "w")
out:setvbuf("line")
local function ok(what, cond, more)
    out:write(cond and "ok    " or "FAIL  ", "KOReader: ", what, cond and "" or (" (" .. tostring(more) .. ")"), "\n")
end
local function try(what, f)
    local good, r, more = pcall(f)
    ok(what, good and r, good and tostring(more or r) or r)
end
local Device = require("device")
local seen = {}
local into, outof, ready, woke = Device.intoScreenSaver, Device.outofScreenSaver, Device.readyToSuspend, Device.wakeupFromSuspend
function Device:intoScreenSaver(s) into(self, s) seen.into = s seen.widget = self.screen_saver_mode end
function Device:outofScreenSaver(s) outof(self, s) seen.outof = s end
function Device:readyToSuspend(d) ready(self, d) seen.ready = d or true end
function Device:wakeupFromSuspend(t) woke(self, t) seen.woke = t or true end
local function rd(p) local f = io.open(p) if not f then return "" end local s = f:read("*a") f:close() return s end
local function set(p, s) local f = io.open(p, "w") f:write(s) f:close() end
local FL = "/sys/devices/system/fl_tps6116x/fl_tps6116x0/fl_intensity"

-- start() runs as a coroutine: joining a network takes seconds, and the reader has to go on meanwhile.
local time = require("ui/time")
local steps, main
local function go_on()
    local good, err = coroutine.resume(main)
    if not good then ok("the test runs through", false, err) end
end
local function pause(s) UIManager:scheduleIn(s, go_on) coroutine.yield() end
-- The longest time the reader did nothing while f ran: a tick every 0.2 s from its own timer.
local function gap(f)
    local last, longest, stop = time.now(), 0, false
    local function tick()
        local now = time.now()
        longest = math.max(longest, time.to_s(now - last))
        last = now
        if not stop then UIManager:scheduleIn(0.2, tick) end
    end
    UIManager:scheduleIn(0.2, tick)
    f()
    pause(0.5)
    stop = true
    return longest
end
local function start()
    local FileManager = require("apps/filemanager/filemanager")
    try("model is the Paperwhite 1", function() return Device.model == "KindlePaperWhite", Device.model end)
    try("not taken for a Kindle with ads, draws its own sleep screen", function() return Device:supportsScreensaver() end)
    try("battery level", function() return Device.powerd:getCapacityHW() == 87, Device.powerd:getCapacityHW() end)
    try("not charging", function() return Device.powerd:isChargingHW() == false end)
    try("front light to the top", function() Device.powerd:setIntensity(25) return tonumber(rd(FL):match("%d+")) == 255 and Device.powerd:frontlightIntensityHW() == 25, rd(FL) end)
    try("front light at 1 is the dimmest step", function() Device.powerd:setIntensity(1) return tonumber(rd(FL):match("%d+")) == 1, rd(FL) end)
    try("front light off", function() set(FL, "") Device.powerd:setIntensity(0) return tonumber(rd(FL):match("%d+")) == 0 and not Device.powerd:isFrontlightOnHW(), rd(FL) end)
    Device.powerd:setIntensity(12)
    try("restart and power off are in the menu", function() return Device:canReboot() and Device:canPowerOff() end)
    local NM = require("ui/network/manager")
    try("finds networks", function()
        local list, err = NM:getNetworkList()
        if not list then return false, err end
        local n = {}
        for _, w in ipairs(list) do n[w.ssid] = w end
        return #list == 2 and n['Home "5" net'] and n["caf\195\169"] and n["caf\195\169"].flags == "[ESS]", #list
    end)
    -- A new place: what a person does, on the widgets on the screen. The list, a network in it, the keyboard, Connect.
    local said
    local show = UIManager.show
    UIManager.show = function(self, w, ...) if w and w.text then said = w.text end return show(self, w, ...) end
    local function find(test)
        for w in UIManager:topdown_widgets_iter() do if test(w) then return w end end
    end
    local function item(name)
        local list = find(function(w) return w.network_list end)
        if not list then return nil, "no list on the screen, but: " .. tostring(said) end
        local found
        local function look(w, depth)
            if type(w) ~= "table" or depth > 12 or found then return end
            if type(w.info) == "table" and w.info.ssid == name and w.onTapSelect then found = w return end
            for _, c in ipairs(w) do look(c, depth + 1) end
        end
        look(list, 0)
        return found, "not in the list"
    end
    local function typed(name, key)
        local it, why = item(name)
        if not it then return nil, why end
        if it.btn_edit_nw then it:onEditNetwork() else it:onTapSelect() end
        local ask = find(function(w) return w.getInputText and w.buttons end)
        if not ask then return nil, "no question for the key" end
        ask:setInputText(key)
        for _, row in ipairs(ask.buttons) do for _, b in ipairs(row) do if b.text == "Connect" then b.callback() return true end end end
        return nil, "no button"
    end
    local function answer() -- waits until the screen says how it went
        for _ = 1, 100 do
            if said:find("password") or said:find("^Connected") then return end
            pause(0.5)
        end
    end
    local function text(s) return find(function(w) return w.text == s end) end
    try("a new place: the list of networks comes on the screen", function()
        NM:reconnectOrShowNetworkMenu(nil, true)
        return item('Home "5" net')
    end)
    said = ""
    local good, why, longest
    local held, asleep = "no answer", "not tried"
    longest = gap(function()
        good, why = typed('Home "5" net', "wrongwrong")
        if not good then return end
        pause(1)
        local waiting = said:find("^Connecting") and said -- else it has been said already and nothing is left to look at
        os.execute("lipc-set-prop kos request powermenu") -- as kosd does it when the button is held
        for _ = 1, 10 do
            pause(0.5)
            local top = UIManager._window_stack[#UIManager._window_stack].widget
            if top.buttons and top.buttons[1][1].text == "Power off" then
                held = said == waiting and "at once" or "only after the join"
                UIManager:close(top)
                break
            end
        end
        if said == waiting then
            Device:intoScreenSaver(2)
            pause(1)
            asleep = text(waiting) and "still there" or "gone"
            Device:outofScreenSaver(1)
        end
        answer()
    end)
    seen = {}
    try("a new place: a wrong key is typed: the screen says so, and not that it is connected", function()
        if not good then return false, why end
        return (NM:getCurrentNetwork() or {}).ssid ~= 'Home "5" net' and said:find("password") and not said:find("^Connected"), said
    end)
    ok("P11 S3 the reader goes on while it joins, it never stood still for 6 s", longest < 6, longest .. " s")
    ok("P11 S3 the button held meanwhile is answered, the menu lies on top", held == "at once", held)
    ok("P11 S3 the sleep picture meanwhile: nothing of the join is left on it", asleep == "gone", asleep)
    -- That network is saved now, with the wrong key: the switch in the menu tries it by itself.
    said = ""
    longest = gap(function()
        NM:enableWifi(nil, true)
        answer()
    end)
    ok("P11 S3 the same when wifi is switched on and a saved network refuses", longest < 6 and said:find("password"), longest .. " s, " .. said)
    try("P11 S3 and the list comes back for another try", function() pause(1) return item('Home "5" net') end)
    said = ""
    good, why = typed('Home "5" net', "pass word'9")
    if good then answer() end
    try("a new place: the right key is typed: connected, with an address", function()
        if not good then return false, why end
        local c = NM:getCurrentNetwork()
        return c and c.ssid == 'Home "5" net' and said == "Connected." and NM:isConnected(), said
    end)
    -- A connection that has gone stale: KOReader writes the old network's name down. The shell side reads the log.
    NM.lease_ssid = "caf\195\169"
    NM:doNothingAndWaitForConnection()
    require("logger").warn("the test names", 'Home "5" net', "and its key pass word'9, then goes on")
    pause(1)
    UIManager.show = show
    while true do
        local w = find(function(x) return x.network_list or x.getInputText or x.timeout end)
        if not w then break end
        UIManager:close(w)
    end
    NM:disconnectNetwork()
    NM:deleteNetwork{ ssid = 'Home "5" net' }
    try("saves a network and connects", function()
        NM:saveNetwork{ ssid = 'Home "5" net', password = "pass word'9", flags = "[WPA2-PSK-CCMP][ESS]" }
        NM:authenticateNetwork{ ssid = 'Home "5" net' }
        for _ = 1, 40 do
            local c = NM:getCurrentNetwork()
            if c and c.ssid == 'Home "5" net' and NM:isConnected() then return true end
            os.execute("usleep 300000")
        end
        return false, "current: " .. tostring((NM:getCurrentNetwork() or {}).ssid) .. " address: " .. tostring(NM:isConnected())
    end)
    try("lists it as saved, with its password", function()
        for _, w in ipairs(NM:getNetworkList()) do if w.password == "pass word'9" then return true end end
        return false, "no"
    end)
    try("swyr plugin is loaded and in the menu", function()
        local m = {}
        FileManager.instance.kos:addToMainMenu(m)
        return #m.kos.sub_item_table == 3 and #m.kos.sub_item_table[3].sub_item_table_func() > 5
    end)
    try("folders of the books partition are listed", function()
        local n = 0
        for _, i in ipairs(FileManager.instance.file_chooser.item_table) do
            if i.text:find("Fiction") then n = n + 1 end
        end
        return n == 1, n
    end)
    set("/tmp/ko-ready", "")
    UIManager:scheduleIn(1, steps)
end
local waited = 0
steps = function() -- the shell side presses the button; wait for the whole cycle
    waited = waited + 1
    if not seen.outof and waited < 60 then return UIManager:scheduleIn(1, steps) end
    ok("power button shows the sleep screen", seen.into == 2 and seen.widget, seen.into)
    ok("is told before the Kindle sleeps", seen.ready ~= nil, seen.ready)
    ok("is told after it woke", seen.woke ~= nil, seen.woke)
    ok("button again closes the sleep screen", seen.outof == 1 and not Device.screen_saver_mode, seen.outof)
    set("/tmp/ko-cycle", "")
end
main = coroutine.create(start)
UIManager:scheduleIn(4, go_on)
