-- first-run.lua SETTINGS_FILE: sets the keys listed in keys.lua, and only those.
-- Runs in KOReader's luajit or any Lua 5.1 and later. The file as it was is kept
-- beside it as SETTINGS_FILE.before-swyr. Nothing else on the drive is touched.
local path = assert(arg[1], "usage: first-run.lua SETTINGS_FILE")
local here = arg[0]:match("^(.*)/[^/]*$") or "."
local keys = dofile(here .. "/keys.lua")

local settings, old = {}, nil
local f = io.open(path, "rb")
if f then
    old = f:read("*a")
    f:close()
    local ok, t = pcall(dofile, path)
    if not ok or type(t) ~= "table" then
        print("swyr look: settings unreadable, not touched")
        os.exit(1)
    end
    settings = t
end

local function ser(v, ind)
    if type(v) == "string" then return (string.format("%q", v):gsub("\\\n", "\\n")) end
    if type(v) == "number" then
        if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%.0f", v) end
        local short = string.format("%.14g", v)
        return tonumber(short) == v and short or string.format("%.17g", v)
    end
    if type(v) ~= "table" then return tostring(v) end
    if next(v) == nil then return "{}" end
    local names = {}
    for k in pairs(v) do names[#names + 1] = k end
    table.sort(names, function(a, b)
        if type(a) == type(b) and type(a) ~= "boolean" then return a < b end
        return type(a) < type(b)
    end)
    local out = {}
    for _, k in ipairs(names) do
        out[#out + 1] = ind .. "    [" .. ser(k, "") .. "] = " .. ser(v[k], ind .. "    ") .. ",\n"
    end
    return "{\n" .. table.concat(out) .. ind .. "}"
end

local function write(name, text)
    local out = assert(io.open(name, "wb"))
    assert(out:write(text))
    assert(out:close())
end

local set = 0
for _, e in ipairs(keys) do
    local parent, name = e.key:match("^(.-)%.(.+)$")
    local t = settings
    if parent then
        t = settings[parent]
        if t == nil and not e.inside then
            t = {}
            settings[parent] = t
        end
    end
    name = name or e.key
    if type(t) == "table" and t[name] ~= e.value then
        local free = t[name] == nil
        for _, s in ipairs(e.stock or {}) do free = free or t[name] == s end
        if free then
            t[name] = e.value
            set = set + 1
        else
            print("swyr look: kept " .. e.key .. " = " .. tostring(t[name]))
        end
    end
end
if set == 0 then print("swyr look: nothing to change"); os.exit(0) end

-- The first backup is the one worth keeping, so it is never overwritten.
if old then
    local b = io.open(path .. ".before-swyr", "rb")
    if b then b:close() else write(path .. ".before-swyr", old) end
end
write(path .. ".new", "-- " .. path .. "\nreturn " .. ser(settings, "") .. "\n")
assert(type(dofile(path .. ".new")) == "table")
assert(os.rename(path .. ".new", path))
print("swyr look: " .. set .. " settings set")
