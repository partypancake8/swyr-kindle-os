-- 2-kos.lua: fits KOReader to this system. Copied to koreader/patches by kos-ko-prepare.
-- Does nothing when KOReader runs on Amazon's system: kosd's socket is only here.
local lfs = require("libs/libkoreader-lfs")
if not lfs.attributes("/run/kosd.sock") then return end

-- For kos-reader: a KOReader update on which this file stops half way is dropped. "fitting" is made
-- here, "fitted" by the last line.
local function touch(path, text)
    local f = io.open(path, "w")
    if f then f:write(text or "") f:close() end
end
touch("/run/kos/fitting")

local ConfirmBox = require("ui/widget/confirmbox")
local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local Device = require("device")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local lipc = require("liblipclua")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")

local REOPEN = "/run/kos/reopen"
local NOTICE = "/run/kos/notice"
local APP = lfs.currentdir()

-- What the system has to tell the owner (kos-notice): a full or damaged books drive, settings not kept.
local function showNotice()
    local f = io.open(NOTICE)
    if not f then return end
    local text = f:read("*a"):gsub("%s+$", "")
    f:close()
    os.remove(NOTICE)
    if text ~= "" then UIManager:show(InfoMessage:new{ text = text }) end
end
UIManager:scheduleIn(3, showNotice)

-- Restart and power off: hidden on Kindles because Amazon's system did it.
local function yes() return true end
Device.canReboot, Device.canPowerOff = yes, yes
function Device:reboot()
    touch("/run/kos/usb-host") -- keeps the reader service from starting KOReader again meanwhile
    os.execute("kos-shutdown reboot")
end
function Device:powerOff()
    touch("/run/kos/usb-host")
    os.execute("kos-shutdown poweroff")
end
Device:_setEventHandlers(UIManager)
Device.isStartupScriptUpToDate = yes -- there is no koreader.sh here

-- kosd wants something: it sends the one event KOReader ignores, and we ask what it is.
local quitting
local actions = {
    usb = function() -- a computer opened the USB drive
        if quitting then return end
        quitting = true
        local ReaderUI = require("apps/reader/readerui")
        if ReaderUI.instance then touch(REOPEN) end
        UIManager:show(InfoMessage:new{ text = _("Connecting to the computer…") })
        UIManager:forceRePaint()
        UIManager:broadcastEvent(Event:new("Close"))
        UIManager:nextTick(function()
            Device:saveSettings()
            UIManager:quit(0)
        end)
    end,
    powermenu = function() -- power button held
        local dialog
        local function item(text, callback)
            return {{ text = text, callback = function()
                UIManager:close(dialog)
                if callback then UIManager:nextTick(callback) end
            end }}
        end
        dialog = ButtonDialog:new{ buttons = {
            item(_("Power off"), UIManager.poweroff_action),
            item(_("Restart"), UIManager.reboot_action),
            item(_("Sleep"), function() UIManager:suspend() end),
            item(_("Cancel")),
        } }
        UIManager:show(dialog)
    end,
    poweroff = function() UIManager.poweroff_action() end, -- battery empty
    notice = showNotice,
    refresh = function() -- a book came in over Wi-Fi
        local FileManager = require("apps/filemanager/filemanager")
        if FileManager.instance then FileManager.instance:onRefresh() end
    end,
}
function Device:exitingScreenSaver()
    local action = actions[lipc.ask("get kos request")]
    if action then action() end
end

-- After the USB drive comes back: open the same book on the same page, whatever "start with" says.
if os.remove(REOPEN) then
    G_reader_settings.readSetting = function(settings, key, ...)
        if key ~= "start_with" then return getmetatable(settings).__index.readSetting(settings, key, ...) end
        settings.readSetting = nil
        return "last"
    end
end

-- This Kindle's light file reads "FrontLight(Intensity) = 12".
local powerd = Device.powerd
function powerd:_readFLIntensity()
    local f = io.open(self.fl_intensity_files[1])
    if not f then return 0 end
    local n = f:read("*a"):match("(%d+)%s*$")
    f:close()
    return tonumber(n) or 0
end
powerd.fl_intensity = powerd:frontlightIntensityHW()
powerd:_decideFrontlightState()

-- The drive still holds the plugins of the old KOReader installation. Ones we ship win;
-- ones the owner added still load.
local PluginLoader = require("pluginloader")
local discover = PluginLoader._discover
function PluginLoader:_discover(...)
    local seen, kept = {}, {}
    for _, plugin in ipairs(discover(self, ...)) do
        if not seen[plugin.name] then
            seen[plugin.name] = true
            kept[#kept + 1] = plugin
        end
    end
    return kept
end

-- KOReader's program folder is read only here: the updater works in the ota folder instead.
local OTAManager = require("ui/otamanager")
function OTAManager:zsync(full_dl)
    if not full_dl and self:_buildLocalPackage() ~= 0 then return 1 end
    local ota_dir = DataStorage:getDataDir() .. "/ota"
    for name in lfs.dir(ota_dir) do
        if name:find("^rcksum%-") then os.remove(ota_dir .. "/" .. name) end
    end
    local args = { "env" }
    local proxy = G_reader_settings:readSetting("http_proxy")
    if proxy then args[#args + 1] = "http_proxy=" .. proxy end
    args[#args + 1] = APP .. "/zsync2"
    if not full_dl then util.arrayAppend(args, { "-i", self.installed_package }) end
    util.arrayAppend(args, { "-o", self.updated_package, "-u", self:getOTAServer(), ota_dir .. "/" .. self:getZsyncFilename() })
    return os.execute(("set -o pipefail; cd %s && %s 2>&1 | %s/fbink -q -z -pm -F scientifica"):format(
        util.shell_escape({ ota_dir }), util.shell_escape(args), APP))
end

-- KOReader's SSH server looks for its keys in "settings/SSH" of the folder it starts in.
local execute = os.execute
os.execute = function(cmd, ...) -- luacheck: ignore
    if type(cmd) == "string" and cmd:sub(1, 11) == "./dropbear " then
        cmd = ("cd %s && %s%s"):format(util.shell_escape({ DataStorage:getDataDir() }), APP, cmd:sub(2))
    end
    return execute(cmd, ...)
end

-- Wi-Fi: two buttons that do nothing on a stock Kindle.
local NetworkMgr = require("ui/network/manager")
function NetworkMgr:disconnectNetwork() lipc.ask("set com.lab126.wifid disconnect 1") end
local deleteNetwork = NetworkMgr.deleteNetwork
function NetworkMgr:deleteNetwork(setting, ...)
    if setting and setting.ssid then
        require("libopenlipclua").open_no_name():access_hash_property("com.lab126.wifid", "deleteProfile", setting.ssid)
    end
    return deleteNetwork(self, setting, ...)
end

-- Joining takes some seconds and may fail, a wrong password most of all. KOReader's Kindle code only gives the
-- order and says "Connected." at once. Here it is said when it is true, and otherwise what to do about it.
-- The reader must not stand still meanwhile: the button would get no answer, and kosd ends a reader that gives none.
-- So the ways that lead to a join run as coroutines, and a wait in them is given back to the reader's own timer.
local waits = setmetatable({}, { __mode = "k" }) -- the coroutines that may wait
local function patient(method)
    return function(...)
        if waits[coroutine.running() or 0] then return method(...) end
        local co = coroutine.create(method)
        waits[co] = true
        local function go(...)
            local result = { coroutine.resume(co, ...) }
            if not result[1] then error(debug.traceback(co, tostring(result[2])), 0) end
            if coroutine.status(co) == "dead" then return unpack(result, 2, table.maxn(result)) end
            -- KOReader's Trapper may pause the same coroutine for its own reasons, and goes on by itself
            if result[2] == waits then UIManager:scheduleIn(0.5, go) end -- and the caller hears nil: not known yet
        end
        return go(...)
    end
end
NetworkMgr.enableWifi = patient(NetworkMgr.enableWifi)
NetworkMgr.turnOnWifiAndWaitForConnection = patient(NetworkMgr.turnOnWifiAndWaitForConnection)
-- A tap on a network in the list. Its class is local to that file.
local NetworkSetting = require("ui/widget/networksetting")
for i = 1, 60 do
    local name, value = debug.getupvalue(NetworkSetting.init, i)
    if not name then break end
    if name == "NetworkItem" and value.connect then value.connect = patient(value.connect) end
end

local joining -- the message while it lasts. Nothing under it can be tapped
local function aside() -- for what must lie on top: the message goes, the join goes on
    if joining then UIManager:close(joining) end
end
local powermenu = actions.powermenu
actions.powermenu = function() aside() powermenu() end
local intoScreenSaver = Device.intoScreenSaver
function Device:intoScreenSaver(...) aside() return intoScreenSaver(self, ...) end

local authenticateNetwork = NetworkMgr.authenticateNetwork
function NetworkMgr:authenticateNetwork(network, ...)
    -- Somebody who cannot wait gets what KOReader does by itself: the order is given.
    if not waits[coroutine.running() or 0] then return authenticateNetwork(self, network, ...) end
    if joining then return false, _("Still connecting. Try again in a moment.") end
    authenticateNetwork(self, network, ...)
    joining = InfoMessage:new{ text = _("Connecting…"), dismissable = false }
    UIManager:show(joining)
    local joined, address
    for _i = 1, 50 do -- 25 s
        repeat coroutine.yield(waits) until not Device.screen_saver_mode -- nothing is said over the sleep picture
        local now = self:getCurrentNetwork()
        joined = now ~= nil and now.ssid == network.ssid
        address = joined and self:isConnected()
        if address then break end
    end
    aside()
    joining = nil
    if address then return true end
    if joined then return false, _("The password is right, but the network gives this Kindle no address.") end
    return false, _("Not connected. If the password is wrong, tap edit beside the network and type it again.")
end

-- The names of networks and their keys stay out of KOReader's log, which is copied to the books drive and to the Mac.
-- It writes them at some places by itself. Every name and key that passes through here is remembered and left out.
local private = {}
local function remember(network)
    for _, key in ipairs({ "ssid", "password", "psk" }) do
        local value = type(network) == "table" and network[key]
        if type(value) == "string" and value ~= "" then
            private[value] = true
            private[util.fixUtf8(value, "\239\191\189")] = true
        end
    end
    return network
end
local function leaveOut(text)
    for value in pairs(private) do
        local from = 1
        while true do
            local a, b = text:find(value, from, true)
            if not a then break end
            if text:sub(a - 1, a - 1):find("^%w") or text:sub(b + 1, b + 1):find("^%w") then
                from = a + 1 -- a part of another word
            else
                text = text:sub(1, a - 1) .. "(left out)" .. text:sub(b + 1)
                from = a + 10
            end
        end
    end
    return text
end
for _, name in ipairs({ "getCurrentNetwork", "saveNetwork", "authenticateNetwork", "getNetworkList" }) do
    local method = NetworkMgr[name]
    NetworkMgr[name] = function(self, network, ...)
        remember(network)
        local result, more = method(self, network, ...)
        remember(result)
        if name == "getNetworkList" and result then for _, one in ipairs(result) do remember(one) end end
        return result, more
    end
end
local write = io.write
io.write = function(...) -- luacheck: ignore
    if type((...)) == "string" and next(private) then return write(leaveOut((...)), select(2, ...)) end
    return write(...)
end

-- A wifi chip that has failed comes back only with a restart (kos-wifi says why). Without this the
-- switch would just do nothing.
local function wifiFailed()
    if not lfs.attributes("/run/kos/wifi-failed") then return false end
    UIManager:show(ConfirmBox:new{
        text = _("wifi needs a restart\n\nThe wifi chip has stopped working and only starts again with the Kindle."),
        ok_text = _("Restart"),
        ok_callback = function() UIManager:nextTick(UIManager.reboot_action) end,
    })
    return true
end
for _, name in ipairs({ "toggleWifiOn", "promptWifi" }) do
    local method = NetworkMgr[name]
    NetworkMgr[name] = function(self, ...)
        if not wifiFailed() then return method(self, ...) end
    end
end

touch("/run/kos/fitted")
logger.info("2-kos.lua: KOReader fitted to this system")
