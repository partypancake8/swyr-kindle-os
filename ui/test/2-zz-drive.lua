-- Test only: works through ui/CHECKLIST.txt with taps, writes what the screen says, takes pictures.
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local time = require("ui/time")
local Screen = Device.screen
local OUT = os.getenv("DRIVE_OUT")
local STAGE = OUT .. "/stage"
local log = io.open(OUT .. "/log.txt", "a")
local W, H = Screen:getWidth(), Screen:getHeight()

-- without the invisible direction marks around names
local function plain(v) return type(v) == "string" and (v:gsub("\u{2066}", ""):gsub("\u{2067}", ""):gsub("\u{2068}", ""):gsub("\u{2069}", "")) or nil end
-- every drawn widget, outermost first, only the top window unless all = true
local function walk(widget, fn, path, seen)
    if type(widget) ~= "table" or seen[widget] then return end
    seen[widget] = true
    path[#path + 1] = widget
    if fn(widget, path) then return true end
    for i = 1, #widget do
        if walk(widget[i], fn, path, seen) then return true end
    end
    path[#path] = nil
end
local function top()
    for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if not w.invisible and not w.toast then return w end
    end
end
local function words()
    local t = {}
    walk(top(), function(w)
        local s = plain(w.text)
        if s and w.face and s ~= "" then t[#t + 1] = (s:gsub("\n", " / ")) end
        if w.icon and w.file and w.icon:sub(1, 5) ~= "swyr." and not w.hide then t[#t + 1] = "<" .. w.icon .. ">" end
    end, {}, {})
    return t
end
local function state()
    local FM = require("apps/filemanager/filemanager").instance
    local RD = require("apps/reader/readerui").instance
    if RD then
        local d, c = RD.document, RD.document.configurable
        local ann = RD.annotation and RD.annotation.annotations or {}
        return ("book=%s page=%s of %s size=%s margins=%s,%s font=%s marks=%d"):format(d.file:match("[^/]+$"), RD:getCurrentPage(), d:getPageCount(),
            c.font_size, c.h_page_margins and c.h_page_margins[1], c.t_page_margin, RD.font.font_face, #ann)
    elseif FM then
        local fc = FM.file_chooser
        return ("folder=%s page=%d of %d rows=%d view=%s"):format(fc.path, fc.page, fc.page_num, #fc.item_table, tostring(fc.display_mode_type))
    end
    return "nothing open"
end
local gesture = function(ges, x, y, more)
    local ev = { ges = ges, pos = Geom:new{ x = math.floor(x), y = math.floor(y), w = 0, h = 0 }, time = time.now() }
    for k, v in pairs(more or {}) do ev[k] = v end
    UIManager:sendEvent(Event:new("Gesture", ev))
end
local function middle(d) return d.x + d.w / 2, d.y + d.h / 2 end
-- place of the thing that can be tapped and says TEXT, or shows ICON
local function find(text, icon, exact)
    local found
    walk(top(), function(w, path)
        local s = plain(w.text)
        local hit = (text and s and w.face and (s == text or (not exact and s:sub(1, #text) == text)))
            or (icon and w.icon == icon and w.file and not w.hide)
        if hit then
            for i = #path, 1, -1 do
                local p = path[i]
                if p.ges_events and next(p.ges_events) and p.dimen and p.dimen.x and p.dimen.w and p.dimen.w > 0 and p.dimen.h < H then
                    found = p.dimen
                    return true
                end
            end
        end
    end, {}, {})
    return found
end

local function place(text, icon) -- the exact words first, then a beginning
    return text and (find(text, nil, true) or find(text .. "/", nil, true)) or find(text, icon)
end

local step_no, failed = 0, 0
local wait = coroutine.yield
local function note(kind, text) log:write(kind, " ", text, "\n") log:flush() end
local function see(name)
    wait(0.7)
    UIManager:forceRePaint()
    step_no = step_no + 1
    note("STATE", state())
    note("WORDS", table.concat(words(), " | "))
    Screen:shot(("%s/%03d-%s.png"):format(OUT, step_no, name))
end
local function check(n, what, ok)
    if not ok then failed = failed + 1 end
    note(ok and "PASS" or "FAIL", ("%d %s"):format(n, what))
end
local function tap(text, icon)
    local d = place(text, icon)
    if not d then note("MISSING", tostring(text or icon)) return false end
    local x, y = middle(d)
    if icon and d.w > 100 and (icon == "home") then x = d.x + 30; y = d.y + 30 end
    if icon and d.w > 100 and (icon == "plus" or icon == "check" or icon == "close") then x = d.x + d.w - 30; y = d.y + 30 end
    gesture("tap", x, y)
    wait(0.5)
    return true
end
local function hold(text)
    local d = place(text)
    if not d then note("MISSING", text) return false end
    gesture("hold", middle(d)) gesture("hold_release", middle(d))
    wait(0.5)
    return true
end
local function has(text)
    for _, w in ipairs(words()) do if w:find(text, 1, true) then return true end end
    return false
end
local function depth() return #UIManager._window_stack end
local function base() -- close all that is on top of the library or the book
    for _ = 1, 12 do
        local w = top()
        local FM = require("apps/filemanager/filemanager").instance
        local RD = require("apps/reader/readerui").instance
        if w == FM or w == RD then return true end
        if w.name == "ReaderUI" or w.name == "filemanager" then return true end
        if w.onClose then w:onClose() else UIManager:close(w) end
        wait(0.3)
    end
    return false
end
local function type_in(text) -- into the input dialog on top
    local d
    for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if w._input_widget then d = w break end
    end
    d._input_widget:setText(text)
    if d.onCloseKeyboard then d:onCloseKeyboard() end
    wait(0.3)
end
local function fm() return require("apps/filemanager/filemanager").instance end
local function rd() return require("apps/reader/readerui").instance end
local function menu() gesture("tap", W / 2, 20) wait(0.6) return top() end
local function touchmenu()
    local m
    walk(top(), function(w) if w.tab_item_table and w.bar then m = w return true end end, {}, {})
    return m
end
local function tab(i)
    local ib = touchmenu().bar.icon_widgets[i]
    gesture("tap", middle(ib.dimen)) wait(0.5)
end

local only = os.getenv("DRIVE_ONLY") -- "start": show the first screen and end. "short": two screens
local ROOT = "/mnt/us/documents"
local function part1()
    if only == "short" then
        menu() tab(1) tap("Display mode") tap("Mosaic with cover images") wait(0.5) base() see("grid") tap("Art") wait(5) see("grid-books") tap(nil, "home")
        menu() tab(1) tap("Display mode") tap("Detailed list with cover images") wait(0.5) base() see("list") menu() tab(#touchmenu().tab_item_table) tap("Favorites") see("favorites") base() tap("Art") wait(5) hold("Forge") see("book-dialog") base() return end
    see("library")
    check(1, "seven categories", fm() and #fm().file_chooser.item_table == 7 and fm().file_chooser.path == ROOT)
    tap("Art") see("art")
    check(2, "Art", fm().file_chooser.path == ROOT .. "/Art" and #fm().file_chooser.item_table == 7)
    wait(8) see("art-covers")
    local up = fm().file_chooser.item_group[1]
    if up and up[1] and not up.dimen then up = up[1] end
    gesture("tap", W / 2, fm().title_bar.dimen.h + 40) wait(0.5) see("up-row")
    check(3, "up row", fm().file_chooser.path == ROOT)
    for i, name in ipairs({ "Cooking", "Fiction", "Music", "Reference", "Science", "Travel" }) do
        tap(name) wait(name == "Reference" and 14 or 5) see(name:gsub(" ", "-"))
        local ok = fm().file_chooser.path == ROOT .. "/" .. name
        if name == "Reference" then
            tap(nil, "chevron.right") see("reference-2")
            ok = ok and fm().file_chooser.page == fm().file_chooser.page_num
        end
        if name ~= "Fiction" then tap(nil, "home") else tap(nil, "home") end
        wait(0.4)
        check(3 + i, name, ok and fm().file_chooser.path == ROOT)
    end
    hold("Fiction") see("hold-category")
    local ok = has("Set as HOME folder")
    gesture("tap", 5, H - 5) wait(0.5)
    check(10, "category menu", ok and top() == fm())
    tap("Art") hold("Forge") see("hold-book")
    check(11, "book menu", has("Open with") and has("Rename"))
    tap("Book information") see("book-information")
    check(12, "book information", has("Mara Ellison")) base()
    tap(nil, "plus") see("plus-menu")
    check(13, "plus menu", has("New folder"))
    tap("Select files") tap("Forge") see("select-mode")
    local n = 0 for _ in pairs(fm().selected_files or {}) do n = n + 1 end
    tap(nil, "check") see("select-menu") tap("Exit select mode")
    check(14, "select mode", n == 1 and fm().selected_files == nil) base()
    tap(nil, "home")
    menu() ok = touchmenu() ~= nil
    for i = 1, #touchmenu().tab_item_table do
        tab(i) see("library-menu-" .. i)
        ok = ok and touchmenu() ~= nil
        if touchmenu().page_num > 1 then touchmenu():onNextPage() see("library-menu-" .. i .. "-2") end
    end
    check(15, "library menu tabs", ok)
    tab(1) tap("Sort by") see("sort-by")
    tap("name (natural sorting)") local a = G_reader_settings:readSetting("collate") see("sorted")
    if not touchmenu() then menu() tab(1) tap("Sort by") end
    tap("name") check(16, "sort by", a == "natural" and G_reader_settings:readSetting("collate") == "strcoll") base()
    local modes = {}
    for _, m in ipairs({ "Classic", "Mosaic with cover images", "Detailed list with cover images" }) do
        menu() tab(1) tap("Display mode") if m == "Classic" then see("display-mode") end
        tap(m) wait(0.5) base() modes[#modes + 1] = tostring(fm().file_chooser.display_mode_type)
        see("view-" .. #modes)
        tap("Art") wait(6) see("view-books-" .. #modes) tap(nil, "home")
    end
    note("MODES", table.concat(modes, ","))
    check(17, "views", modes[1] == "nil" and modes[2] == "mosaic" and modes[3] == "list")
    menu() tab(#touchmenu().tab_item_table) tap("History") see("history")
    check(18, "history", top() ~= fm() and has("History")) base()
    menu() tab(#touchmenu().tab_item_table) tap("Favorites") see("favorites")
    check(19, "favorites", has("Favorites")) base()
    menu() tab(4) tap("Dictionary lookup") see("dictionary-input") type_in("company") tap("Search dictionary") wait(1.5) see("dictionary-one-word")
    check(20, "dictionary, one word", has("company")) base()
    menu() tab(4) tap("File search") type_in("arranging") tap("Home folder") see("file-search-input")
    if place("Search") then tap("Search") end wait(2) see("file-search")
    check(21, "file search", has("Arranging")) base()
    menu() tab(2) tap("Network") see("wifi-menu")
    ok = has("Wi")
    tap("Wi-Fi connection") wait(3) base() local off = G_reader_settings:nilOrTrue("emulator_fake_wifi_connected") see("wifi-off")
    menu() tab(2) tap("Network") tap("Wi-Fi connection") wait(3) base()
    check(22, "wifi", ok and off == false and G_reader_settings:nilOrTrue("emulator_fake_wifi_connected"))
    menu() tab(2) tap("Screen") see("screen-menu") tap("Sleep screen") see("sleep-screen")
    check(23, "sleep screen", has("Wallpaper") or has("sleep")) base()
    menu() tab(3) touchmenu():onNextPage() wait(0.5) tap("swyr") see("swyr-menu") tap("Send books") wait(1) see("send-books")
    check(24, "send books", has("Wi-Fi has no address yet") or has("swyr-reader.local")) base()
    menu() tab(2) tap("Frontlight") see("light")
    local power, before = Device:getPowerDevice(), nil
    before = power:frontlightIntensity() tap("＋") wait(0.5) see("light-plus")
    note("LIGHT", before .. " to " .. power:frontlightIntensity())
    check(25, "brightness", power:frontlightIntensity() == before + 1) base()
end
local function part2()
    tap("Travel") wait(1) tap("Arranging Your Days") wait(6) see("book")
    if not rd() then tap(fm().file_chooser.item_table[2].text) wait(6) end
    check(26, "open a book", rd() ~= nil)
    rd():handleEvent(Event:new("GotoPage", 30)) wait(1) see("page-30")
    local p = rd():getCurrentPage()
    for _ = 1, 3 do gesture("tap", W * 0.8, H * 0.5) wait(0.4) end see("forward")
    check(27, "forward", rd():getCurrentPage() == p + 3)
    gesture("tap", 20, H * 0.5) wait(0.4) see("back")
    check(28, "back", rd():getCurrentPage() == p + 2)
    menu() local ok = touchmenu() ~= nil
    for i = 1, #touchmenu().tab_item_table do
        if touchmenu().tab_item_table[i].icon ~= "appbar.filebrowser" then
            tab(i) see("book-menu-" .. i) ok = ok and touchmenu() ~= nil
            if touchmenu().page_num > 1 then touchmenu():onNextPage() see("book-menu-" .. i .. "-2") end
        end
    end
    check(29, "menu in the book", ok) base()
    local function config() gesture("tap", W / 2, H * 0.89) wait(0.6) return rd().config.config_dialog end
    local dialog = config() ok = dialog ~= nil
    for i = 1, #dialog.config_options do
        dialog:onShowConfigPanel(i) see("bottom-menu-" .. i)
    end
    check(30, "bottom menu", ok) dialog:closeDialog() wait(0.3)
    dialog = config()
    local size = rd().document.configurable.font_size
    dialog:onShowConfigPanel(4) wait(0.4) local d = place("+")
    if d then gesture("tap", middle(d)) else dialog:onConfigFineTuneChoose({ 12, 44 }, "font_size", "SetFontSize", { 12, 44 }, "+", nil, nil) end
    wait(3) see("bigger")
    check(31, "type size", rd().document.configurable.font_size > size) dialog:closeDialog() wait(0.4)
    menu() tab(2) tap("Font") see("font-menu") tap("Font: ") see("font-list")
    if not place("Inter") then tap("Font") see("font-list-2") end
    tap("Inter") wait(3) base() see("other-font")
    check(32, "font face", rd().font.font_face == "Inter")
    dialog = config() dialog:onShowConfigPanel(2) wait(0.4) see("margins")
    local m = rd().document.configurable.h_page_margins[1]
    dialog:onConfigChoose({ { 30, 30 } }, "h_page_margins", "SetPageHorizMargins", { { 30, 30 } }, 1) wait(3) dialog:closeDialog() see("wider")
    check(33, "margins", rd().document.configurable.h_page_margins[1] ~= m)
    menu() tab(1) tap("Table of contents") see("contents")
    local toc = top().item_table or (top()[1] and top()[1].item_table) or rd().toc.toc_menu.item_table
    p = rd():getCurrentPage() tap(toc[6].text) wait(1) see("chapter")
    check(34, "contents", rd():getCurrentPage() ~= p) base()
    gesture("tap", W - 10, 10) wait(0.5) see("bookmark")
    ok = #rd().annotation.annotations == 1
    menu() tab(1) tap("Bookmarks") see("bookmarks")
    check(35, "bookmark", ok and top() ~= rd()) base()
    rd():handleEvent(Event:new("GotoPage", 40)) wait(2.5)
    gesture("hold", W * 0.4, H * 0.4) wait(0.2) gesture("hold_release", W * 0.4, H * 0.4) for _ = 1, 20 do if top().lookupword then break end wait(0.4) end see("one-word")
    note("WORD", tostring(top().word or top().lookupword))
    check(36, "one word", top().lookupword ~= nil and not has("No results")) base()
    -- two words: from one word to its neighbour on the same line
    local function two()
        local box, x, y = nil, W * 0.3, H * 0.4
        gesture("hold", x, y) wait(0.2)
        for i = 1, 20 do
            x = x + 10
            gesture("hold_pan", x, y, { relative = Geom:new{ x = x - W * 0.3, y = 0 }, direction = "east", distance = x - W * 0.3 }) wait(0.05)
            box = rd().highlight.selected_text and rd().highlight.selected_text.text
            if box and select(2, box:gsub("%S+", "")) >= 2 then break end
        end
        gesture("hold_release", x, y) wait(1)
        note("SELECTED", tostring(box))
        return box
    end
    local pair = two() see("two-words")
    ok = has("Highlight") and has("Dictionary") tap("Dictionary") wait(2) see("two-words-dictionary")
    check(37, "two words", ok and pair and pair:find("%s") and top().lookupword ~= nil and not has("No results")) base()
    if rd().highlight.clear then rd().highlight:clear() end
    two() tap("Highlight") wait(0.7) note("TOP", tostring(top().name) .. " " .. tostring(top() == rd()) .. " " .. table.concat(words(), "|")) base() see("highlighted")
    check(38, "highlight", #rd().annotation.annotations == 2)
    menu() tab(5) tap("Fulltext search") type_in("design") see("search-input") tap("▷") wait(2) see("search")
    p = rd():getCurrentPage() tap("▷") wait(1.5) tap("▷") wait(1.5) see("search-next") base()
    note("SEARCH", p .. " to " .. rd():getCurrentPage())
    check(39, "search", rd():getCurrentPage() > p)
    menu() tab(#touchmenu().tab_item_table) tap("Book status") wait(1) see("book-status")
    check(40, "book status", top() ~= rd()) base()
    menu() tab(1) tap("Go to page") see("go-to-input") type_in("50") tap("Go to page") wait(1) base() see("page-50")
    check(41, "go to page", rd():getCurrentPage() == 50)
    menu() for i = 1, #touchmenu().tab_item_table do
        if touchmenu().tab_item_table[i].icon == "appbar.filebrowser" then
            gesture("tap", middle(touchmenu().bar.icon_widgets[i].dimen)) break
        end
    end
    wait(3) see("library-again")
    check(42, "back to the library", rd() == nil and fm() and fm().file_chooser.path == ROOT .. "/Travel")
    menu() tab(#touchmenu().tab_item_table) tap("History") wait(5) see("history-2")
    local h = top() local first = h.item_table and h.item_table[1]
    gesture("tap", W / 6, H * 0.25) wait(6) see("from-history")
    check(43, "history opens the book", first and first.text:find("Arranging") and rd() and rd():getCurrentPage() == 50)
end
local function part3()
    menu() tab(#touchmenu().tab_item_table)
    if not place("Exit") then touchmenu():onNextPage() wait(0.4) end
    tap("Exit") see("exit-menu")
    local f = io.open(STAGE, "w") f:write("restarted") f:close()
    tap("Restart KOReader") see("restart-question") if place("Restart") then tap("Restart") end
    wait(5) check(44, "restart", false)
end
local function part4()
    see("after-restart")
    check(44, "restart", fm() and #fm().file_chooser.item_table == 7)
    local f = io.open(STAGE, "w") f:write("exiting") f:close()
    menu() tab(#touchmenu().tab_item_table)
    if not place("Exit") then touchmenu():onNextPage() wait(0.4) end
    tap("Exit") wait(0.4) tap("Exit") wait(1) if place("Exit") then tap("Exit") end
    wait(5) check(45, "exit", false)
end

local f = io.open(STAGE) local stage = f and f:read("*a") if f then f:close() end
local job = coroutine.create(function()
    if only == "start" then see("start") UIManager:quit(0) return end
    if stage == "restarted" then return part4() end
    for i, run in ipairs({ part1, part2, part3 }) do if (os.getenv("DRIVE_PARTS") or "123"):find(i) then
        local co = coroutine.create(run)
        while coroutine.status(co) ~= "dead" do
            local ok, delay = coroutine.resume(co)
            if not ok then
                note("ERROR", tostring(delay) .. debug.traceback(co)) failed = failed + 1
                Screen:shot(OUT .. "/error-" .. step_no .. ".png") base()
            elseif delay then wait(delay) end
        end
        base()
    end end
    UIManager:quit(4) -- part 3 has not ended the reader, or was not asked for
end)
local function go()
    local ok, delay = coroutine.resume(job)
    if not ok then note("ERROR", tostring(delay) .. debug.traceback(job)) UIManager:quit(3) return end
    if coroutine.status(job) ~= "dead" then UIManager:scheduleIn(delay or 0.1, go) end
end
UIManager:scheduleIn(3, go)
