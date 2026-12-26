local lfs = require("libs/libkoreader-lfs")
if not lfs.attributes("/run/kosd.sock") then return { disabled = true } end

local ffi = require("ffi")
require("ffi/posix_h")
pcall(ffi.cdef, "void tzset(void);")
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local ZONES = "/usr/share/zoneinfo"

local function output(cmd)
    local f = io.popen(cmd, "r")
    if not f then return "" end
    local s = f:read("*a")
    f:close()
    return (s:gsub("%s+$", ""))
end

local function say(text) UIManager:show(InfoMessage:new{ text = text }) end

local Kos = WidgetContainer:extend{ name = "kos" }

function Kos:init() self.ui.menu:registerToMainMenu(self) end

local function setZone(zone)
    if os.execute("kos-time zone '" .. zone .. "'") ~= 0 then return end
    ffi.C.setenv("TZ", zone, 1)
    ffi.C.tzset()
    say(zone .. "\n" .. os.date("%Y-%m-%d %H:%M"))
end

local function zoneItems(dir)
    local items = {}
    for name in lfs.dir(ZONES .. dir) do
        if name:sub(1, 1) ~= "." then
            local path = dir .. "/" .. name
            local item = { text = (name:gsub("_", " ")) }
            if lfs.attributes(ZONES .. path, "mode") == "directory" then
                item.sub_item_table_func = function() return zoneItems(path) end
            else
                local zone = path:sub(2)
                item.checked_func = function() return os.getenv("TZ") == zone end
                item.callback = function() setZone(zone) end
            end
            items[#items + 1] = item
        end
    end
    table.sort(items, function(a, b) return a.text < b.text end)
    return items
end

-- The drive and KOReader share a partition, so KOReader closes while the computer has it and
-- comes back by itself, on the same book, with the new files in the list.
local function driveMode()
    UIManager:show(ConfirmBox:new{
        text = _("Show the books as a drive on the computer?\n\nKOReader closes until you eject the drive or unplug the cable, then opens again by itself."),
        ok_text = _("Connect"),
        ok_callback = function()
            -- The cable carries no login while it is a drive, so Wi-Fi has to be on meanwhile.
            if output("kos-wifi saved") ~= "" then require("liblipclua").ask("set com.lab126.wifid enable 1") end
            if os.execute("kos-usb mode drive") ~= 0 then return say(_("The drive is not available.")) end
            if output("lipc-get-prop -q kos connected") ~= "1" then
                say(_("Plug the cable into the computer within 5 minutes."))
            end
        end,
    })
end

function Kos:addToMainMenu(menu_items)
    menu_items.kos = {
        text = "swyr",
        sorting_hint = "tools",
        sub_item_table = {
            {
                text = _("Send books over Wi-Fi"),
                keep_menu_open = true,
                callback = function()
                    NetworkMgr:runWhenConnected(function()
                        local ip = output("ifconfig wlan0"):match("inet addr:([%d%.]+)")
                        if not ip then return say(_("Wi-Fi has no address yet.")) end
                        say(_("On a phone or computer on the same Wi-Fi, open:") ..
                            "\n\nhttp://swyr-reader.local\nhttp://" .. ip)
                    end)
                end,
            },
            {
                text = _("Use as a USB drive"),
                callback = driveMode,
            },
            {
                text = _("Time zone"),
                sub_item_table_func = function() return zoneItems("") end,
            },
        },
    }
end

return Kos
