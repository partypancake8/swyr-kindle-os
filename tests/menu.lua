-- Used by check-boot.sh inside the emulated system, started in KOReader's program folder:
--   luajit menu.lua drive          the real swyr plugin: choose "Use as a USB drive" and confirm
--   luajit menu.lua look FILE      run brand's 2-swyr.lua, print the title KOReader would show
-- KOReader's screen parts are stand-ins that press the button or print the text.
require("setupkoenv")
local function result(text) print("> " .. text) end	-- KOReader's loader prints lines of its own
local function stand_in(name, value) package.preload[name] = function() return value end end
if arg[1] == "drive" then
    local widget = { new = function(_, o) return o end, extend = function(_, o) return o end }
    stand_in("ui/widget/confirmbox", widget)
    stand_in("ui/widget/infomessage", widget)
    stand_in("ui/widget/container/widgetcontainer", widget)
    stand_in("ui/network/manager", {})
    stand_in("gettext", function(text) return text end)
    stand_in("ui/uimanager", { show = function(_, w)
        if w.ok_callback then w.ok_callback() else result(w.text) end
    end })
    local menu = {}
    dofile("plugins/kos.koplugin/main.lua"):addToMainMenu(menu)
    for _, item in ipairs(menu.kos.sub_item_table) do
        if item.text == "Use as a USB drive" then item.callback() result("chosen") end
    end
else
    local manager, chooser = { title = "KOReader" }, { exclude_dirs = {}, exclude_files = {} }
    stand_in("apps/filemanager/filemanager", manager)
    stand_in("ui/widget/filechooser", chooser)
    dofile(arg[2])
    result(manager.title .. " " .. #chooser.exclude_dirs + #chooser.exclude_files)
end
