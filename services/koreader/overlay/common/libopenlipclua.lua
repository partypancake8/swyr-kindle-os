-- libopenlipclua for this system: the Wi-Fi tables KOReader reads and writes, from kos-wifi.
-- Like the original, calls raise an error when they fail.
local lipc = require("liblipclua")

local HashArray = {}
HashArray.__index = HashArray
local function hasharray(rows) return setmetatable({ rows = rows or {} }, HashArray) end
function HashArray:add_hash() self.rows[#self.rows + 1] = {} return #self.rows - 1 end
function HashArray:put_string(i, k, v) self.rows[i + 1][k] = v end
HashArray.put_int = HashArray.put_string
function HashArray:count() return #self.rows end
function HashArray:keys(i)
    local keys = {}
    for k in pairs(self.rows[i + 1]) do keys[#keys + 1] = k end
    return keys
end
function HashArray:to_table() return self.rows end
function HashArray:destroy() end

local function hex(s) return (s:gsub(".", function(c) return ("%02x"):format(c:byte()) end)) end
local function unhex(s) return (s:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end)) end
-- wpa_cli prints names with \xHH, \\, \", \e, \n, \r, \t
local short = { n = "\n", r = "\r", t = "\t", e = "\27" }
local function unescape(s)
    return (s:gsub("\\(.)(%x?%x?)", function(c, h)
        if c == "x" and #h == 2 then return string.char(tonumber(h, 16)) end
        return (short[c] or c) .. h
    end))
end

local function saved()
    local list, by_name = {}, {}
    for ssid, key in lipc.read("saved"):gmatch("(%x+) (%S+)") do
        local p = { essid = unhex(ssid), netid = #list, known = "yes" }
        p.secured = key == "-" and "no" or "yes"
        p.psk = key ~= "-" and unhex(key) or nil
        list[#list + 1] = p
        by_name[p.essid] = p
    end
    return list, by_name
end

local function bars(dbm)
    return dbm >= -55 and 5 or dbm >= -65 and 4 or dbm >= -75 and 3 or dbm >= -85 and 2 or 1
end

local function scan_list()
    local _, known = saved()
    local rows, seen = {}, {}
    -- bssid / frequency / signal level / flags / ssid
    for level, flags, raw in lipc.read("results"):gmatch("%x+:[%x:]+\t%d+\t(%-?%d+)\t([^\t\n]*)\t([^\n]*)") do
        local name, dbm = unescape(raw), tonumber(level)
        if dbm > 0 then dbm = dbm - 256 end
        if name ~= "" and not name:find("^%z+$") then
            local row = seen[name]
            if not row then
                row = { essid = name, signal_max = 5, dbm = -999, known = known[name] and "yes" or "no",
                        netid = known[name] and known[name].netid or -1 }
                seen[name], rows[#rows + 1] = row, row
            end
            if dbm > row.dbm then
                row.dbm, row.signal, row.key_mgmt = dbm, bars(dbm), flags
                row.secured = flags:find("WPA") and "yes" or "no"
            end
        end
    end
    return rows
end

local function current()
    local status = lipc.read("status")
    local name = status:match("wpa_state=COMPLETED") and status:match("\nssid=([^\n]*)")
    if not name then return { { essid = "", netid = -1 } } end
    name = unescape(name)
    local _, known = saved()
    local flags = "[ESS]"
    if not status:match("\nkey_mgmt=NONE") then flags = "[WPA2-PSK-CCMP][ESS]" end
    for _, row in ipairs(scan_list()) do
        if row.essid == name then return { row } end
    end
    return { { essid = name, netid = known[name] and known[name].netid or -1, known = known[name] and "yes" or "no",
               signal = 3, signal_max = 5, key_mgmt = flags } }
end

local Handle = setmetatable({}, { __index = lipc.Handle })
Handle.__index = Handle
for _, name in ipairs{ "get_string_property", "get_int_property", "set_string_property", "set_int_property" } do
    Handle[name] = function(self, service, property, value)
        local result = lipc.Handle[name](self, service, property, value)
        if result == nil then error(("lipc %s %s failed"):format(service, property)) end
        return result
    end
end
function Handle:new_hasharray() return hasharray() end
function Handle:access_hash_property(service, property, input)
    if service == "com.lab126.wifid" then
        if property == "scanList" then return hasharray(scan_list()) end
        if property == "profileData" then return hasharray((saved())) end
        if property == "currentEssid" then return hasharray(current()) end
        if property == "createProfile" then
            local p = input.rows[1]
            if p and p.essid and p.essid ~= "" then
                local key = p.secured == "yes" and p.psk and p.psk ~= "" and hex(p.psk) or "-"
                if os.execute(("%s save %s %s"):format(lipc.wifi, hex(p.essid), key)) == 0 then return hasharray() end
            end
        elseif property == "deleteProfile" then
            os.execute(("%s forget %s"):format(lipc.wifi, hex(input)))
            return hasharray()
        end
    end
    error(("lipc %s %s failed"):format(service, property))
end

local M = {}
function M.open_no_name() return setmetatable({}, Handle) end
function M.open() return M.open_no_name() end
return M
