-- first-run.lua SETTINGS_FILE
local path = arg[1]
local s = {}
local f = io.open(path)
if f then
    f:close()
    -- An unreadable settings file is left alone, KOReader has its own backup of it.
    local ok, t = pcall(dofile, path)
    if not ok or type(t) ~= "table" then print("first run: settings unreadable, not touched"); os.exit(0) end
    s = t
end

local function ser(v, ind)
    if type(v) == "string" then return string.format("%q", v) end
    if type(v) ~= "table" then return tostring(v) end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
        if type(a) == type(b) then return a < b end
        return type(a) == "number"
    end)
    local out = {}
    for _, k in ipairs(keys) do
        out[#out + 1] = ind .. "    [" .. ser(k, "") .. "] = " .. ser(v[k], ind .. "    ") .. ",\n"
    end
    return "{\n" .. table.concat(out) .. ind .. "}"
end

-- Where the system opens. Only filled in where nothing was chosen before.
if s.home_dir == nil then s.home_dir = "/mnt/us/documents" end
if s.lastdir == nil then s.lastdir = s.home_dir end
if s.start_with == nil then s.start_with = "filemanager" end
-- Every sleep shows the one swyr picture. Off, as on the stock system where Amazon drew it, or the cover of the last
-- book, which is another picture each time, is not kept. This runs once: what is chosen in the menu later stays.
if s.screensaver_type == nil or s.screensaver_type == "disable" or s.screensaver_type == "cover" then s.screensaver_type = "random_image" end

f = assert(io.open(path .. ".new", "w"))
f:write("-- " .. path .. "\nreturn " .. ser(s, "") .. "\n")
f:close()
assert(type(dofile(path .. ".new")) == "table")
assert(os.rename(path .. ".new", path))
print("first run: opens " .. s.home_dir .. " with " .. s.start_with)
